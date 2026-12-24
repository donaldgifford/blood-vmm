#!/usr/bin/env bash
#
# P05: live KVM control path. See README.md and IMPL-0001.
#
# Runs the two descriptor error cases, which need no KVM. With an accessible
# /dev/kvm it then compares the Blood probe with the C reference in both
# profiles. Without one it reports BLOCKED and exits 0, so ordinary hosts can
# still run the suite.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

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

main() {
  local db="${WORK}/db"
  local out

  note "== error classification (no KVM needed)"
  out="$(cd "${HERE}" && blood --db "${db}" test 2>&1 || true)"
  expect "dev" "executed=2 passed=2 failed=0" \
    "$(grep -oE 'executed=[0-9]+ passed=[0-9]+ failed=[0-9]+' <<< "${out}" | tail -n 1)"
  out="$(cd "${HERE}" && blood --db "${db}" test --release 2>&1 || true)"
  expect "release" "executed=2 passed=2 failed=0" \
    "$(grep -oE 'executed=[0-9]+ passed=[0-9]+ failed=[0-9]+' <<< "${out}" | tail -n 1)"

  if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
    if [[ "${failures}" -ne 0 ]]; then
      note "RESULT P05 FAIL (${failures})"
      return 1
    fi
    note "RESULT P05 BLOCKED (/dev/kvm absent or inaccessible)"
    return 0
  fi

  note "== live comparison"
  cc -std=gnu11 -Wall -Wextra -Werror "${HERE}/reference.c" -o "${WORK}/reference"
  local want
  want="$("${WORK}/reference")"
  note "${want}" | sed 's/^/  c     /'
  expect "blood dev matches C" "${want}" "$(cd "${HERE}" && blood --db "${db}" run 2> /dev/null)"
  expect "blood release matches C" "${want}" "$(cd "${HERE}" && blood --db "${db}" run --release 2> /dev/null)"
  expect "API version is 12" "api_version=12" "$(head -n 1 <<< "${want}")"

  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P05 PASS"
  else
    note "RESULT P05 FAIL (${failures})"
    return 1
  fi
}

main "$@"
