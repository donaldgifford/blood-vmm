#!/usr/bin/env bash
#
# P03: mapping lifetime and address stability. See README.md and IMPL-0001.
#
# Runs the mapping tests in both profiles, then two negative controls: a
# mapping that is never released, which the compiler must refuse, and a wrong
# expectation, which must fail.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly EXPECT="executed=8 passed=8 failed=0"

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
  cp "${HERE}"/*.blood "${dir}/"
  printf '%s' "${dir}"
}

main() {
  local dir out

  note "== mappings"
  dir="$(stage pos)"
  out="$(cd "${dir}" && blood --db "${WORK}/db-pos" test 2>&1 || true)"
  expect "dev" "${EXPECT}" "$(counts "${out}")"
  out="$(cd "${dir}" && blood --db "${WORK}/db-pos" test --release 2>&1 || true)"
  expect "release" "${EXPECT}" "$(counts "${out}")"

  note "== negative controls"
  dir="$(stage leak)"
  cat >> "${dir}/lib_tests.blood" << 'BLOOD'

test "a mapping that is never released" {
    provide { Sys } {
        let m = Mapping.anonymous(PAGE)?
        assert m.len() == PAGE
    }
}
BLOOD
  out="$(cd "${dir}" && blood --db "${WORK}/db-leak" test 2>&1 || true)"
  expect "an unreleased mapping is refused by the compiler" "refused" \
    "$(grep -q 'linear_not_consumed' <<< "${out}" && echo refused || echo accepted)"

  dir="$(stage wrong)"
  sed -i 's/assert !is_mapped(base, 2 \* PAGE)/assert is_mapped(base, 2 * PAGE)/' "${dir}/lib_tests.blood"
  out="$(cd "${dir}" && blood --db "${WORK}/db-wrong" test 2>&1 || true)"
  expect "expecting a released range to stay mapped fails" "executed=8 passed=7 failed=1" "$(counts "${out}")"

  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P03 PASS"
  else
    note "RESULT P03 FAIL (${failures})"
    return 1
  fi
}

main "$@"
