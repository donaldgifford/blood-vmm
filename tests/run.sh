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
# Tests named "linux:" call the host. Tests tagged `kvm` need a /dev/kvm this
# user can open. Without one they are left out, the defects that only they
# can catch are skipped, and the result says so.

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
  "API version not checked|pkg/kvm/lib.blood|s/if got != kvm_bindings.x86_64.KVM_API_VERSION {/if got == -77 {/"
  "slot never removed|pkg/kvm/lib.blood|s/if Host.set_slot(key(), p.vm_fd, p.slot, 0, 0, 0) != 0 {/if p.slot == 4096 {/"
  "pin accepts any VM|pkg/kvm/lib.blood|s/if p.vm_fd != vm.fd.raw() { return .Err(move p) }/if p.slot == 4096 { return .Err(move p) }/"
  "pin accepts any proof|pkg/kvm/lib.blood|s/if p.vm_fd != proof.fd { return .Err(move p) }/if p.slot == 4096 { return .Err(move p) }/"
  "interrupted run treated as a failure|pkg/kvm/vcpu.blood|s/if code == vmm_sys.EINTR { return/if code == -4 { return/"
  "I/O data may lie inside the exit record|pkg/kvm/exit.blood|s/if at < kvm_bindings.x86_64.RUN_EXIT_END || at > len/if at > len/"
  "I/O data may run off the page|pkg/kvm/exit.blood|s/ || size > len - at { fail/ { fail/"
  "I/O count of zero accepted|pkg/kvm/exit.blood|s/if count == 0 { fail/if count == 99999 { fail/"
  "I/O width of three accepted|pkg/kvm/exit.blood|s/if width != 1 \&\& width != 2 \&\& width != 4 { fail/if width > 4 { fail/"
  "MMIO length of nine accepted|pkg/kvm/exit.blood|s/if len == 0 || len > 8 { fail/if len == 0 || len > 9 { fail/"
  "too-long reply written|pkg/kvm/exit.blood|s/if data.len() != r.size { return .Err(move r) }/if data.len() < r.size { return .Err(move r) }/"
  "stop signal number unchecked|pkg/kvm/vcpu.blood|s/if number < 1 || number > 64 { fail/if number > 640 { fail/"
  "kvm:stop signal stays masked in KVM_RUN|pkg/kvm/host.blood|s/let word = now.bits\[0\] \& ~(1u64 << (signal.to_u64() - 1))/let word = now.bits[0] | (1u64 << (signal.to_u64() - 1))/"
  "kvm:immediate_exit never set|pkg/kvm/vcpu.blood|s/let value: u8 = if on { 1 } else { 0 }/let value: u8 = if on { 0 } else { 0 }/"
  "overlap check ignores where a region ends|pkg/vm_memory/memory.blood|s/if gpa < m.regions\[i\].end() \&\& m.regions/if m.regions/"
  "unaligned length accepted|pkg/vm_memory/region.blood|s/if gpa % PAGE != 0 || len % PAGE != 0 { fail/if gpa % PAGE != 0 { fail/"
  "wrapping range accepted|pkg/vm_memory/region.blood|s/if len > MAX - gpa { fail/if len > MAX { fail/"
  "range check ignores the length|pkg/vm_memory/region.blood|s/ \&\& len <= r.map.len() - (gpa - r.gpa)$//"
  "write goes to the first region|pkg/vm_memory/memory.blood|s/m.regions\[find(m, gpa, data.len())?\].write(gpa, data)?/let _ = find(m, gpa, data.len())?; m.regions[0].write(gpa, data)?/"
)

# Seconds one test run may take. A planted defect can make a guest unstoppable.
readonly LIMIT=300

if [[ -r /dev/kvm && -w /dev/kvm ]]; then
  readonly HAVE_KVM=1
  readonly TAGS=()
else
  readonly HAVE_KVM=0
  readonly TAGS=(--skip-tag kvm)
fi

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
  local out status=0
  out="$(cd "${dir}" && timeout "${LIMIT}" blood --db "${dir}.db" test "${TAGS[@]}" "$@" 2>&1)" || status=$?
  if [[ "${status}" -eq 124 ]]; then
    printf 'hung'
    return
  fi
  grep -oE 'picked=[0-9]+ executed=[0-9]+ passed=[0-9]+ failed=[0-9]+ skipped=[0-9]+ refused=[0-9]+' <<< "${out}" | tail -n 1 || true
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
  if [[ "${HAVE_KVM}" -eq 0 ]]; then note "  no usable /dev/kvm: tests tagged kvm are left out"; fi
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
  # Control: with one allowed pair removed, the check has to fail.
  grep -vxF 'kvm vmm_sys' "${HERE}/allowed-deps.txt" > "${WORK}/short-deps.txt"
  if "${ROOT}/tools/depcheck/depcheck.sh" "${dir}" "${WORK}/short-deps.txt" "${dir}.db" > /dev/null 2>&1; then
    bad "a dependency missing from the list was accepted"
  else
    ok "a dependency missing from the list is refused"
  fi
}

# One consumer package per case, in a workspace with every package under
# pkg/. A case passes when the compiler reports the named diagnostic, no
# other kind of diagnostic, and the text the case asks for.
run_refused() {
  local list group name want text dir out kinds members deps
  note "== refused at compile time"
  members="$(grep -oE '"pkg/[a-z_]+"' "${ROOT}/workspace.blood" | paste -sd, - | sed 's/,/, /g')"
  deps="$(grep -oE '"pkg/[a-z_]+"' "${ROOT}/workspace.blood" | sed -E 's|"pkg/([a-z_]+)"|Dep { name: "\1", allow_ffi: true }|' | paste -sd, - | sed 's/,/, /g')"
  for list in "${HERE}"/refused/*/cases.txt; do
    group="$(basename "$(dirname "${list}")")"
    while read -r name want text; do
      [[ -z "${name}" || "${name}" == \#* ]] && continue
      dir="${WORK}/refused-${group}-${name}"
      mkdir -p "${dir}/case"
      cp -r "${ROOT}/pkg" "${dir}/pkg"
      printf 'Workspace {\n    members: [%s, "case"]\n    toolchain: "0.0.26"\n}\n' "${members}" > "${dir}/workspace.blood"
      printf 'Package {\n    name: "consumer"\n    version: "0.1.0"\n    deps: [%s]\n}\n' "${deps}" > "${dir}/case/package.blood"
      cp "${HERE}/refused/${group}/${name}.blood" "${dir}/case/lib.blood"
      out="$(cd "${dir}" && blood --db "${dir}.db" check 2>&1 || true)"
      kinds="$(grep -oE 'rejected [a-z_]+' <<< "${out}" | cut -d' ' -f2 | sort -u | paste -sd, - || true)"
      if [[ "${want}" == ok ]]; then
        if grep -q '^ok: check' <<< "${out}"; then ok "${group}: ${name} is accepted"; else bad "${group}: ${name} should be accepted, got ${kinds}"; fi
      elif [[ "${kinds}" != "${want}" ]]; then
        bad "${group}: ${name}: want ${want}, got ${kinds:-accepted}"
      elif [[ -n "${text}" ]] && ! grep -qF -- "${text}" <<< "${out}"; then
        bad "${group}: ${name}: ${want} does not mention: ${text}"
      else
        ok "${group}: ${name} (${want})"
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
    if [[ "${what}" == kvm:* ]]; then
      what="${what#kvm:}"
      if [[ "${HAVE_KVM}" -eq 0 ]]; then
        note "  skip  ${what}: only a KVM test can catch it"
        continue
      fi
    fi
    dir="$(stage "defect-${n}")"
    sed -i "${expr}" "${dir}/${file}"
    if cmp -s "${dir}/${file}" "${ROOT}/${file}"; then
      bad "${what}: the defect was not planted"
      continue
    fi
    got="$(counts "${dir}")"
    if [[ "${got}" == hung ]]; then
      ok "${what}: the tests hung and were stopped after ${LIMIT} s"
    elif [[ -n "${got}" ]] && ! all_passed "${got}"; then
      ok "${what}: ${got}"
    else
      bad "${what}: tests still pass (${got:-no summary})"
    fi
  done
}

main() {
  run_tests
  run_depcheck
  run_refused
  run_defects
  if [[ "${failures}" -eq 0 && "${HAVE_KVM}" -eq 0 ]]; then
    note "RESULT PKG PASS (no usable /dev/kvm: KVM tests left out)"
  elif [[ "${failures}" -eq 0 ]]; then
    note "RESULT PKG PASS"
  else
    note "RESULT PKG FAIL (${failures})"
    return 1
  fi
}

main "$@"
