#!/usr/bin/env bash
#
# P14: boot the pinned Linux kernel to userspace from a C reference. See
# README.md.
#
#   1. reference.c loads the kernel and an initramfs holding init.c, sets up
#      one vCPU in long mode and runs it. The guest must print the marker on
#      COM1 and ask the keyboard controller for a reset, every time.
#   2. Controls: an initramfs with no init, and a kernel image cut short,
#      must not pass.
#   3. Planted defects in the boot setup must each keep the marker from
#      appearing.
#
# The kernel is downloaded once by tools/guest-kernel/fetch.sh and checked
# against tools/guest-kernel/kernel.lock.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
ROOT="$(cd "${HERE}/../.." && pwd)"
readonly ROOT

readonly MARKER="blood-vmm: userspace is up, marker 7f3a9c51"
readonly BOOTS=10
readonly LIMIT=30
readonly DEFECT_LIMIT=8
readonly CFLAGS=(-std=gnu11 -O2 -Wall -Wextra -Werror)

# description|macro that breaks the boot
readonly DEFECTS=(
  "the kernel is not told where the boot parameters are|PLANT_NO_ZERO_PAGE"
  "the kernel is given no memory map|PLANT_NO_E820"
)

WORK="$(mktemp -d)"
readonly WORK
trap 'rm -rf "${WORK}"' EXIT

failures=0

note() { printf '%s\n' "$*"; }
ok() { note "  ok    $*"; }
bad() {
  note "  FAIL  $*"
  failures=$((failures + 1))
}

# Boots KERNEL with INITRAMFS using the reference at BIN. The console goes
# to NAME.out and the result line to NAME.err. Never fails.
boot() {
  local bin="$1" kernel="$2" initramfs="$3" name="$4" limit="$5"
  timeout "$((limit + 5))" "${bin}" "${kernel}" "${initramfs}" "${limit}" > "${WORK}/${name}.out" 2> "${WORK}/${name}.err" || true
}

# The value after KEY= in a result line.
field() { grep -oE "$2=[^ ]+" "$1" | tail -n 1 | cut -d= -f2 || true; }

# Succeeds when the boot NAME printed the marker once and ended in a reset.
# The console ends each line with a carriage return and a line feed.
passed() {
  [[ "$(tr -d '\r' < "${WORK}/$1.out" | grep -cxF "${MARKER}" || true)" == 1 ]] && [[ "$(field "${WORK}/$1.err" result)" == reset ]]
}

build() {
  gcc -static -nostdlib -ffreestanding -fno-stack-protector -fno-pie -no-pie -O2 -Wall -Wextra -Werror \
    -Wl,--build-id=none "${HERE}/init.c" -o "${WORK}/init"
  "${HERE}/mkcpio.sh" "${WORK}/init" > "${WORK}/initramfs.cpio"
  gcc "${CFLAGS[@]}" "${HERE}/reference.c" -o "${WORK}/reference"
}

run_boots() {
  local kernel="$1" i good=0 exits least="" most="" start end
  note "== ${BOOTS} boots to the userspace marker"
  start="$(date +%s%N)"
  for ((i = 1; i <= BOOTS; i++)); do
    boot "${WORK}/reference" "${kernel}" "${WORK}/initramfs.cpio" "boot-${i}" "${LIMIT}"
    if passed "boot-${i}"; then good=$((good + 1)); fi
    exits="$(field "${WORK}/boot-${i}.err" exits)"
    exits="${exits:-0}"
    if [[ -z "${least}" || "${exits}" -lt "${least}" ]]; then least="${exits}"; fi
    if [[ -z "${most}" || "${exits}" -gt "${most}" ]]; then most="${exits}"; fi
  done
  end="$(date +%s%N)"
  if [[ "${good}" -eq "${BOOTS}" ]]; then
    ok "${good} of ${BOOTS} printed the marker once and reset"
  else
    bad "${good} of ${BOOTS} printed the marker once and reset"
    tail -n 5 "${WORK}/boot-1.out" | sed 's/^/        /'
    sed 's/^/        /' "${WORK}/boot-1.err"
  fi
  note "  info  exits per boot ${least} to ${most}, $(((end - start) / BOOTS / 1000000)) ms a boot, $(wc -l < "${WORK}/boot-1.out") console lines"
  if grep -qF 'Run /init as init process' "${WORK}/boot-1.out" && grep -qF 'reboot: machine restart' "${WORK}/boot-1.out"; then
    ok "the kernel ran /init from the initramfs and restarted the machine"
  else
    bad "the console does not show /init running and the machine restarting"
  fi
  if grep -qE 'Kernel panic|BUG:|Oops|Call Trace' "${WORK}/boot-1.out"; then
    bad "the console shows a panic, a bug or a trace"
  else
    ok "the console shows no panic, bug or trace"
  fi
}

run_controls() {
  local kernel="$1"
  note "== controls"
  : > "${WORK}/empty"
  "${HERE}/mkcpio.sh" "${WORK}/empty" > "${WORK}/no-init.cpio"
  boot "${WORK}/reference" "${kernel}" "${WORK}/no-init.cpio" no-init "${LIMIT}"
  if passed no-init; then
    bad "an initramfs with an empty init passed"
  else
    ok "an initramfs with an empty init does not pass (result=$(field "${WORK}/no-init.err" result))"
  fi
  head -c 4194304 "${kernel}" > "${WORK}/short-kernel"
  boot "${WORK}/reference" "${WORK}/short-kernel" "${WORK}/initramfs.cpio" short "${LIMIT}"
  if passed short || ! grep -q 'kernel segment' "${WORK}/short.err"; then
    bad "a kernel image cut short was not refused before the guest ran"
  else
    ok "a kernel image cut short is refused before the guest runs"
  fi
}

run_defects() {
  local kernel="$1" entry what macro n=0
  note "== planted defects"
  for entry in "${DEFECTS[@]}"; do
    IFS='|' read -r what macro <<< "${entry}"
    n=$((n + 1))
    gcc "${CFLAGS[@]}" "-D${macro}" "${HERE}/reference.c" -o "${WORK}/reference-${n}"
    boot "${WORK}/reference-${n}" "${kernel}" "${WORK}/initramfs.cpio" "defect-${n}" "${DEFECT_LIMIT}"
    if passed "defect-${n}"; then
      bad "${what}: the guest still reached the marker"
    else
      ok "${what}: no marker (result=$(field "${WORK}/defect-${n}.err" result))"
    fi
  done
}

main() {
  local kernel
  if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
    note "RESULT P14 FAIL (no usable /dev/kvm)"
    return 1
  fi
  if ! kernel="$("${ROOT}/tools/guest-kernel/fetch.sh")"; then
    note "RESULT P14 FAIL (no guest kernel)"
    return 1
  fi
  build
  run_boots "${kernel}"
  run_controls "${kernel}"
  run_defects "${kernel}"
  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P14 PASS"
  else
    note "RESULT P14 FAIL (${failures})"
    return 1
  fi
}

main "$@"
