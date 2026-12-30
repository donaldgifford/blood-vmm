#!/usr/bin/env bash
#
# Package gate: everything `just test-pkg` checks for the packages under pkg/.
#
#   1. Every test passes in the development and release profiles.
#   2. No package uses a package that tests/allowed-deps.txt does not list.
#   3. Each misuse case under tests/refused/PACKAGE is rejected by the
#      compiler with the diagnostic its cases.txt names.
#   4. Each planted defect below makes the tests fail. A defect the tests
#      accept means the tests do not cover it.
#
# The tests marked "linux:" call the host. None of them needs KVM.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
ROOT="$(cd "${HERE}/.." && pwd)"
readonly ROOT

# description|file|sed expression that plants a defect
readonly DEFECTS=(
  "mapping never unmapped|pkg/vmm_sys/mapping.blood|s/^    Os.unmap(key(), span.addr, span.len)\$/    0 * (span.addr + span.len).to_i32()/"
  "descriptor never closed|pkg/vmm_sys/fd.blood|s/^    Os.close(key(), raw)\$/    0 * raw/"
  "write bound ignores the offset|pkg/vmm_sys/mapping.blood|s/data.len() > m.span.len - at/data.len() > m.span.len/"
  "read bound ignores the offset|pkg/vmm_sys/mapping.blood|s/out.len() > m.span.len - at/out.len() > m.span.len/"
  "zero-length mapping reaches the host|pkg/vmm_sys/mapping.blood|s/if len == 0 { fail/if len == 1 { fail/"
  "two register fields swapped|pkg/kvm_bindings/x86_64/abi.blood|0,/^    pub rip: u64\$/s//    pub rflags_tmp: u64/; 0,/^    pub rflags: u64\$/s//    pub rip: u64/; s/^    pub rflags_tmp: u64\$/    pub rflags: u64/"
  "one request number changed|pkg/kvm_bindings/x86_64/abi.blood|s/^pub const KVM_SET_USER_MEMORY_REGION: u64 = 0x4020AE46\$/pub const KVM_SET_USER_MEMORY_REGION: u64 = 0x4020AE47/"
  "one exit reason changed|pkg/kvm_bindings/x86_64/abi.blood|s/^pub const KVM_EXIT_HLT: u32 = 5\$/pub const KVM_EXIT_HLT: u32 = 6/"
  "signal mask set shortened|pkg/kvm_bindings/x86_64/abi.blood|s/^    pub sigset: \\[u8; 8\\]\$/    pub sigset: [u8; 4]/"
)

WORK="$(mktemp -d)"
readonly WORK
trap 'rm -rf "${WORK}"' EXIT

failures=0

note() { printf '%s\n' "$*"; }

ok() { note "  ok    $1"; }

bad() {
  note "  FAIL  $1"
  failures=$((failures + 1))
}

# Copies the workspace, without spikes or documents, into a fresh directory.
stage() {
  local dir="${WORK}/$1"
  mkdir -p "${dir}"
  cp "${ROOT}/workspace.blood" "${dir}/"
  cp -r "${ROOT}/pkg" "${dir}/pkg"
  mkdir -p "${dir}/tests"
  cp -r "${ROOT}/tests/conformance" "${dir}/tests/conformance"
  printf '%s' "${dir}"
}

# Runs the tests in a directory and prints the summary line's counts.
counts() {
  local dir="$1"
  shift
  (cd "${dir}" && blood --db "${dir}.db" test "$@" 2>&1 || true) \
    | grep -oE 'picked=[0-9]+ executed=[0-9]+ passed=[0-9]+ failed=[0-9]+ skipped=[0-9]+ refused=[0-9]+' \
    | tail -n 1
}

all_passed() {
  local picked executed passed
  picked="$(grep -oE 'picked=[0-9]+' <<< "$1" | cut -d= -f2)"
  executed="$(grep -oE 'executed=[0-9]+' <<< "$1" | cut -d= -f2)"
  passed="$(grep -oE 'passed=[0-9]+' <<< "$1" | cut -d= -f2)"
  [[ -n "${picked}" && "${picked}" -gt 0 && "${picked}" == "${executed}" && "${executed}" == "${passed}" ]]
}

run_tests() {
  local dir got profile
  note "== tests"
  dir="$(stage tests)"
  for profile in dev release; do
    if [[ "${profile}" == release ]]; then
      got="$(counts "${dir}" --release)"
    else
      got="$(counts "${dir}")"
    fi
    if all_passed "${got}"; then ok "${profile}: ${got}"; else bad "${profile}: ${got:-no summary}"; fi
  done
}

run_depcheck() {
  local dir
  note "== dependencies"
  dir="$(stage deps)"
  if "${ROOT}/tools/depcheck/depcheck.sh" "${dir}" "${HERE}/allowed-deps.txt" "${dir}.db"; then
    ok "every dependency is in tests/allowed-deps.txt"
  else
    bad "a dependency is not allowed"
  fi
}

# One consumer package per case, in a workspace with the package it misuses.
run_refused() {
  local list pkg name want dir out got
  note "== refused at compile time"
  for list in "${HERE}"/refused/*/cases.txt; do
    pkg="$(basename "$(dirname "${list}")")"
    while read -r name want; do
      [[ -z "${name}" || "${name}" == \#* ]] && continue
      dir="${WORK}/refused-${pkg}-${name}"
      mkdir -p "${dir}/pkg" "${dir}/case"
      cp -r "${ROOT}/pkg/${pkg}" "${dir}/pkg/"
      printf 'Workspace {\n    members: ["pkg/%s", "case"]\n    toolchain: "0.0.26"\n}\n' "${pkg}" > "${dir}/workspace.blood"
      printf 'Package {\n    name: "consumer"\n    version: "0.1.0"\n    deps: [Dep { name: "%s", allow_ffi: true }]\n}\n' "${pkg}" > "${dir}/case/package.blood"
      cp "${HERE}/refused/${pkg}/${name}.blood" "${dir}/case/lib.blood"
      out="$(cd "${dir}" && blood --db "${dir}.db" check 2>&1 || true)"
      if [[ "${want}" == ok ]]; then
        got="$(grep -oE '^ok: check' <<< "${out}" | head -n 1 || true)"
        if [[ "${got}" == "ok: check" ]]; then ok "${pkg}: ${name} is accepted"; else bad "${pkg}: ${name} should be accepted"; fi
      else
        got="$(grep -oE "rejected ${want}" <<< "${out}" | head -n 1 || true)"
        if [[ -n "${got}" ]]; then
          ok "${pkg}: ${name} (${want})"
        else
          bad "${pkg}: ${name}: want ${want}, got $(grep -oE 'rejected [a-z_]+' <<< "${out}" | head -n 1 || printf accepted)"
        fi
      fi
    done < "${list}"
  done
}

run_defects() {
  local entry what file expr dir got n=0
  note "== planted defects"
  for entry in "${DEFECTS[@]}"; do
    IFS='|' read -r what file expr <<< "${entry}"
    n=$((n + 1))
    dir="$(stage "defect-${n}")"
    sed -i "${expr}" "${dir}/${file}"
    if cmp -s "${dir}/${file}" "${ROOT}/${file}"; then
      bad "${what}: the defect was not planted"
      continue
    fi
    got="$(counts "${dir}")"
    if [[ -n "${got}" ]] && ! all_passed "${got}"; then ok "${what}: ${got}"; else bad "${what}: tests still pass (${got:-no summary})"; fi
  done
}

main() {
  run_tests
  run_depcheck
  run_refused
  run_defects
  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT PKG PASS"
  else
    note "RESULT PKG FAIL (${failures})"
    return 1
  fi
}

main "$@"
