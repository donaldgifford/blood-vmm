#!/usr/bin/env bash
#
# P04: descriptor and slot ownership. See README.md and IMPL-0001.
#
# Runs the owner tests against the fake host in both profiles, then:
#   - each file under refused/ appended to the client package, which the
#     compiler must reject with the diagnostic named below;
#   - one case the compiler accepts, recorded as a known limit;
#   - two owner bugs planted on purpose, which the ledger must catch.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly EXPECT="executed=14 passed=14 failed=0"

# case:diagnostic
readonly REFUSED=(
  "copy:live_view"
  "clone:not_copyable"
  "double_close:use_after_move"
  "use_after_close:use_after_move"
  "never_closed:linear_not_consumed"
  "forge:privacy_violation"
  "write_fd:sealed_field_write"
  "raw_host:privacy_violation"
  "private_key:unbound_name"
  "no_key:argument_arity_mismatch"
)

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
  cp -r "${HERE}/ws" "${dir}/ws"
  printf '%s' "${dir}/ws"
}

run_tests() { (cd "$1" && blood --db "$1/../db" test "${@:2}" 2>&1 || true); }

main() {
  local dir out entry name want got

  note "== owners against the fake host"
  dir="$(stage pos)"
  out="$(run_tests "${dir}")"
  expect "dev" "${EXPECT}" "$(counts "${out}")"
  out="$(run_tests "${dir}" --release)"
  expect "release" "${EXPECT}" "$(counts "${out}")"
  expect "depcheck" "depcheck: ok" \
    "$("${HERE}/../../tools/depcheck/depcheck.sh" "${dir}" "${HERE}/allowed-deps.txt" "${dir}/../db-dep" 2>&1 | tail -n 1)"

  note "== misuse the compiler must refuse"
  for entry in "${REFUSED[@]}"; do
    name="${entry%%:*}"
    want="${entry##*:}"
    dir="$(stage "${name}")"
    cat "${HERE}/refused/${name}.blood" >> "${dir}/client/lib_tests.blood"
    out="$(run_tests "${dir}")"
    got="$(grep -oE "rejected ${want}" <<< "${out}" | head -n 1 || true)"
    expect "${name}" "rejected ${want}" "${got}"
  done

  note "== known limit"
  dir="$(stage read_fd)"
  cat "${HERE}/refused/read_fd_ACCEPTED.blood" >> "${dir}/client/lib_tests.blood"
  out="$(run_tests "${dir}")"
  expect "another package can read a private field" "executed=15 passed=15 failed=0" "$(counts "${out}")"

  note "== planted owner bugs"
  dir="$(stage bug-leak)"
  # A failed registration no longer unmaps.
  perl -0pi -e 's/    if rc != 0 \{\n        let _ = Host\.unmap\(key\(\), addr, len\)\n/    if rc != 0 {\n/' "${dir}/owner/lib.blood"
  out="$(run_tests "${dir}")"
  expect "a leak after failed registration is caught" "executed=14 passed=13 failed=1" "$(counts "${out}")"

  dir="$(stage bug-order)"
  # A failed removal unmaps anyway, under a slot that is still live.
  perl -0pi -e 's/(        vm\.spans\[at\.to_u64\(\)\]\.retained = true\n)/$1        let _ = Host.unmap(key(), span.addr, span.len)\n/' "${dir}/owner/lib.blood"
  out="$(run_tests "${dir}")"
  expect "unmapping under a live slot is caught" "executed=14 passed=13 failed=1" "$(counts "${out}")"

  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P04 PASS"
  else
    note "RESULT P04 FAIL (${failures})"
    return 1
  fi
}

main "$@"
