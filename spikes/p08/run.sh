#!/usr/bin/env bash
#
# P08: native thread ownership and cancellation. See README.md and IMPL-0001.
#
# Builds the spike in both profiles and runs 1,002 stop trials in each, under
# an external watchdog. Then two controls, each with one line removed:
#   - without the KVM signal mask the guest cannot be stopped, and the
#     watchdog has to kill the process;
#   - without blocking the signal first, the signal kills the process.
#
# Without an accessible /dev/kvm it reports BLOCKED and exits 0.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly WATCHDOG=120
readonly JOIN_LIMIT_US=2000000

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

field() { grep -oE "(^| )$2=[0-9]+" <<< "$1" | head -n 1 | cut -d= -f2; }

stage() {
  local dir="${WORK}/$1"
  mkdir -p "${dir}/pkg"
  cp "${HERE}"/*.blood "${dir}/pkg/"
  printf '%s' "${dir}/pkg"
}

build() {
  (cd "$1" && blood --db "$1/../db" build p08.main "--$2" -o "$1/../p08-$2" > "$1/../build-$2.log" 2>&1)
}

# Edits main.blood and fails loudly when the edit does not apply.
remove_line() {
  local file="$1/main.blood" before
  before="$(cksum < "${file}")"
  sed -i "$2" "${file}"
  [[ "${before}" != "$(cksum < "${file}")" ]]
}

main() {
  local dir out status mode

  note "== constants against the kernel and libc headers"
  if cc -std=gnu11 -Wall -Wextra -Werror "${HERE}/abi_check.c" -o "${WORK}/abi_check"; then
    note "  ok    abi_check.c compiles"
  else
    note "  FAIL  abi_check.c"
    failures=$((failures + 1))
  fi

  if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
    if [[ "${failures}" -ne 0 ]]; then
      note "RESULT P08 FAIL (${failures})"
      return 1
    fi
    note "RESULT P08 BLOCKED (/dev/kvm absent or inaccessible)"
    return 0
  fi

  dir="$(stage pos)"
  for mode in dev release; do
    note "== ${mode}"
    if ! build "${dir}" "${mode}"; then
      note "  FAIL  build ${mode}"
      sed 's/^/        /' "${dir}/../build-${mode}.log" | head -n 20
      failures=$((failures + 1))
      continue
    fi
    status=0
    out="$(timeout "${WATCHDOG}" "${dir}/../p08-${mode}" 2>&1)" || status=$?
    sed 's/^/        /' <<< "${out}"
    expect "no watchdog kill" "0" "${status}"
    expect "no failed trial" "0" "$(field "${out}" bad)"
    expect "all six kinds ran" "before=167 race=167 during=167 twice=167 after_io=167 flag=167" "$(sed -n 4p <<< "${out}")"
    expect "worker stayed on one thread" "0" "$(field "${out}" worker_moved_threads)"
    expect "worker is not the controller thread" "0" "$(field "${out}" worker_on_controller_thread)"
    expect "no signal left pending" "0" "$(field "${out}" leftover_signals)"
    if [[ "$(grep '^join_us' <<< "${out}" | grep -oE 'max=[0-9]+' | cut -d= -f2)" -lt "${JOIN_LIMIT_US}" ]]; then
      note "  ok    slowest join under two seconds"
    else
      note "  FAIL  slowest join under two seconds"
      failures=$((failures + 1))
    fi
  done

  note "== control: no KVM signal mask"
  dir="$(stage no-mask)"
  if remove_line "${dir}" '/Sys.ioctl_sigmask(vcpu, KVM_SET_SIGNAL_MASK, none)?/d' && build "${dir}" release; then
    status=0
    timeout 5 "${dir}/../p08-release" > /dev/null 2>&1 || status=$?
    expect "the watchdog has to kill it" "124" "${status}"
  else
    expect "edit and build" "ok" "failed"
  fi

  note "== control: signal not blocked"
  dir="$(stage no-block)"
  if remove_line "${dir}" '/Sys.pthread_sigmask(SIG_BLOCK, sigset_usr1(), mut old)/d' && build "${dir}" release; then
    # The subshell keeps the shell's "User defined signal" notice off the log.
    status="$( (timeout 20 "${dir}/../p08-release" > /dev/null 2>&1; printf '%s' "$?") 2> /dev/null)"
    expect "SIGUSR1 kills the process" "138" "${status}"
  else
    expect "edit and build" "ok" "failed"
  fi

  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P08 PASS"
  else
    note "RESULT P08 FAIL (${failures})"
    return 1
  fi
}

main "$@"
