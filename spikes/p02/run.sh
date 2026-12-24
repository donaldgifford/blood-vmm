#!/usr/bin/env bash
#
# P02: UAPI layout. See README.md and IMPL-0001.
#
# Runs the layout and constant comparisons in both profiles, then two corrupt
# fixtures: two register fields swapped (sizes stay equal, offsets do not) and
# one request number changed. Both must be rejected.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly EXPECT="executed=9 passed=9 failed=0"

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
  local dir="${WORK}/$1"
  mkdir -p "${dir}"
  cp "${HERE}"/*.blood "${HERE}"/fixture.c "${dir}/"
  printf '%s' "${dir}"
}

main() {
  local dir out

  note "== layouts and constants"
  dir="$(stage pos)"
  out="$(cd "${dir}" && blood --db "${WORK}/db-pos" test 2>&1 || true)"
  expect "dev" "${EXPECT}" "$(counts "${out}")"
  out="$(cd "${dir}" && blood --db "${WORK}/db-pos" test --release 2>&1 || true)"
  expect "release" "${EXPECT}" "$(counts "${out}")"

  note "== corrupt fixtures"
  dir="$(stage offset)"
  # Swap rip and rflags in the Blood declaration only.
  sed -i '0,/^    rip: u64$/s//    rflags_tmp: u64/; 0,/^    rflags: u64$/s//    rip: u64/; s/^    rflags_tmp: u64$/    rflags: u64/' "${dir}/lib.blood"
  out="$(cd "${dir}" && blood --db "${WORK}/db-offset" test 2>&1 || true)"
  expect "swapped register fields are rejected" "executed=9 passed=8 failed=1" "$(counts "${out}")"

  dir="$(stage request)"
  sed -i 's/0x4020AE46, \/\/ KVM_SET_USER_MEMORY_REGION/0x4020AE47, \/\/ KVM_SET_USER_MEMORY_REGION/' "${dir}/lib.blood"
  out="$(cd "${dir}" && blood --db "${WORK}/db-request" test 2>&1 || true)"
  expect "a changed request number is rejected" "executed=9 passed=8 failed=1" "$(counts "${out}")"

  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P02 PASS"
  else
    note "RESULT P02 FAIL (${failures})"
    return 1
  fi
}

main "$@"
