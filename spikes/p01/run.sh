#!/usr/bin/env bash
#
# P01: direct platform FFI and errno. See README.md and IMPL-0001.
#
# Runs the shape tests in both profiles, then two negative controls: a
# package without the `ioctl` symbol grant, and a wrong expected value.
# With strace on PATH it also prints the ioctl calls the kernel saw.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly EXPECT="executed=7 passed=7 failed=0"

WORK="$(mktemp -d)"
readonly WORK
trap 'rm -rf "${WORK}"' EXIT

failures=0

note() { printf '%s\n' "$*"; }

expect() {
  if [[ "$2" == "$3" ]]; then
    note "  ok    $1"
  else
    note "  FAIL  $1: want '$2' got '$3'"
    failures=$((failures + 1))
  fi
}

counts() { grep -oE 'executed=[0-9]+ passed=[0-9]+ failed=[0-9]+' <<< "$1" | tail -n 1; }

stage() {
  # Copy the spike sources into a fresh directory with its own database.
  local dir="${WORK}/$1"
  mkdir -p "${dir}"
  cp "${HERE}"/*.blood "${HERE}"/fixture.c "${dir}/"
  printf '%s' "${dir}"
}

main() {
  local dir out rc

  note "== shapes"
  dir="$(stage pos)"
  out="$(cd "${dir}" && blood --db "${WORK}/db-pos" test 2>&1 || true)"
  expect "dev" "${EXPECT}" "$(counts "${out}")"
  out="$(cd "${dir}" && blood --db "${WORK}/db-pos" test --release 2>&1 || true)"
  expect "release" "${EXPECT}" "$(counts "${out}")"

  note "== negative controls"
  dir="$(stage nogrant)"
  sed -i 's/"fx_\*", "ioctl", /"fx_*", /' "${dir}/package.blood"
  rc=0
  out="$(cd "${dir}" && blood --db "${WORK}/db-nogrant" test 2>&1)" || rc=$?
  expect "missing symbol grant is refused" "refused" \
    "$([[ ${rc} -ne 0 ]] && grep -q 'does not admit C symbol ioctl' <<< "${out}" && echo refused || echo accepted)"

  dir="$(stage wrong)"
  sed -i 's/assert Fx.last_word() == big/assert Fx.last_word() == 1/' "${dir}/lib_tests.blood"
  rc=0
  out="$(cd "${dir}" && blood --db "${WORK}/db-wrong" test 2>&1)" || rc=$?
  expect "wrong expected word fails" "executed=7 passed=6 failed=1" "$(counts "${out}")"

  if command -v strace > /dev/null 2>&1; then
    note "== native trace (ioctl calls on real descriptors)"
    dir="$(stage trace)"
    (cd "${dir}" && strace -f -qq -e trace=ioctl -o "${WORK}/trace.txt" \
      blood --db "${WORK}/db-pos" test -k "libc ioctl" > /dev/null 2>&1) || true
    grep -E "FIOCLEX|FIONREAD|TCGETS," "${WORK}/trace.txt" | sed -E 's/^[0-9]+ +/  /' | sort -u || true
  fi

  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P01 PASS"
  else
    note "RESULT P01 FAIL (${failures})"
    return 1
  fi
}

main "$@"
