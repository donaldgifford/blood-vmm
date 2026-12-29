#!/usr/bin/env bash
#
# P00: toolchain and two-runner baseline. See README.md and IMPL-0001.
#
# Builds the two-member workspace from two clean compiler databases, runs it
# in both profiles, and checks four negative controls. Prints an environment
# report and one RESULT line. Exits non-zero unless every expectation holds.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly ROOT="$(cd "${HERE}/../.." && pwd)"
readonly EXPECT_OUT="hello from helper"
readonly EXPECT_TESTS="executed=2 passed=2 failed=0"

WORK="$(mktemp -d)"
readonly WORK
trap 'rm -rf "${WORK}"' EXIT

failures=0

note() { printf '%s\n' "$*"; }

expect() {
  # expect DESCRIPTION WANT GOT
  if [[ "$2" == "$3" ]]; then
    note "  ok    $1"
  else
    note "  FAIL  $1: want '$2' got '$3'"
    failures=$((failures + 1))
  fi
}

report_environment() {
  note "== environment"
  note "  machine: $(uname -m)"
  note "  kernel:  $(uname -r)"
  note "  blood:   $(blood --version)"
  note "  cc:      $(cc --version | head -n 1)"
  if command -v clang > /dev/null 2>&1; then
    note "  clang:   $(clang --version | head -n 1)"
  else
    note "  clang:   not on PATH"
  fi
  if [[ -e /dev/kvm ]]; then
    note "  kvm:     $(stat -c '%A %U:%G' /dev/kvm)"
  else
    note "  kvm:     absent"
  fi
}

# Run the full positive path against one fresh database.
build_once() {
  local n="$1"
  local db="${WORK}/db${n}"
  local ws="${WORK}/ws${n}"
  cp -r "${HERE}/ws" "${ws}"
  note "== clean build ${n}"

  local out
  (cd "${ws}" && blood --db "${db}" check > /dev/null)
  expect "check" "0" "$?"

  out="$(cd "${ws}" && blood --db "${db}" test 2>&1 | tail -n 1)"
  expect "test dev counts" "${EXPECT_TESTS}" \
    "$(grep -oE 'executed=[0-9]+ passed=[0-9]+ failed=[0-9]+' <<< "${out}")"

  out="$(cd "${ws}" && blood --db "${db}" test --release 2>&1 | tail -n 1)"
  expect "test release counts" "${EXPECT_TESTS}" \
    "$(grep -oE 'executed=[0-9]+ passed=[0-9]+ failed=[0-9]+' <<< "${out}")"

  expect "run dev" "${EXPECT_OUT}" \
    "$(cd "${ws}/app" && blood --db "${db}" run 2> /dev/null)"
  expect "run release" "${EXPECT_OUT}" \
    "$(cd "${ws}/app" && blood --db "${db}" run --release 2> /dev/null)"

  (cd "${ws}" && blood --db "${db}" build app.main -o "${WORK}/app${n}" > /dev/null)
  expect "built binary" "${EXPECT_OUT}" "$("${WORK}/app${n}")"

  expect "depcheck" "depcheck: ok" \
    "$("${ROOT}/tools/depcheck/depcheck.sh" "${ws}" "${ws}/allowed-deps.txt" "${db}" 2>&1)"
}

# Each negative control must be rejected by the named step.
negative_controls() {
  note "== negative controls"
  local ws rc

  ws="${WORK}/neg-missing"
  cp -r "${HERE}/ws" "${ws}"
  sed -i 's/Dep { name: "helper" }/Dep { name: "missing" }/' "${ws}/app/package.blood"
  rc=0
  (cd "${ws}" && blood --db "${WORK}/dbn1" check > /dev/null 2>&1) || rc=$?
  expect "missing dependency fails check" "nonzero" "$([[ ${rc} -ne 0 ]] && echo nonzero || echo zero)"

  ws="${WORK}/neg-assert"
  cp -r "${HERE}/ws" "${ws}"
  sed -i 's/assert greet() == /assert greet() != /' "${ws}/helper/lib.blood"
  rc=0
  (cd "${ws}" && blood --db "${WORK}/dbn2" test > /dev/null 2>&1) || rc=$?
  expect "failing assertion fails test" "nonzero" "$([[ ${rc} -ne 0 ]] && echo nonzero || echo zero)"

  # An undeclared use of a workspace member. Blood 0.0.21 accepted it. Since
  # 0.0.26 the compiler refuses it, and depcheck still rejects it.
  ws="${WORK}/neg-undeclared"
  cp -r "${HERE}/ws" "${ws}"
  sed -i '/deps: \[Dep { name: "helper" }\]/d' "${ws}/app/package.blood"
  : > "${ws}/allowed-deps.txt"
  rc=0
  (cd "${ws}" && blood --db "${WORK}/dbn3" check > /dev/null 2>&1) || rc=$?
  expect "undeclared dependency fails check" "nonzero" "$([[ ${rc} -ne 0 ]] && echo nonzero || echo zero)"
  rc=0
  "${ROOT}/tools/depcheck/depcheck.sh" "${ws}" "${ws}/allowed-deps.txt" "${WORK}/dbn3" > /dev/null 2>&1 || rc=$?
  expect "undeclared dependency fails depcheck" "nonzero" "$([[ ${rc} -ne 0 ]] && echo nonzero || echo zero)"

  # A package outside any workspace cannot reach a sibling at all.
  ws="${WORK}/neg-solo"
  cp -r "${HERE}/ws/app" "${ws}"
  sed -i '/deps: \[Dep { name: "helper" }\]/d' "${ws}/package.blood"
  rc=0
  (cd "${ws}" && blood --db "${WORK}/dbn4" check > /dev/null 2>&1) || rc=$?
  expect "standalone package cannot reach helper" "nonzero" "$([[ ${rc} -ne 0 ]] && echo nonzero || echo zero)"
}

main() {
  report_environment
  build_once 1
  build_once 2
  expect "both binaries identical" \
    "$(sha256sum < "${WORK}/app1" | cut -d' ' -f1)" \
    "$(sha256sum < "${WORK}/app2" | cut -d' ' -f1)"
  negative_controls
  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P00 PASS"
  else
    note "RESULT P00 FAIL (${failures})"
    return 1
  fi
}

main "$@"
