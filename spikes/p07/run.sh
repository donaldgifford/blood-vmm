#!/usr/bin/env bash
#
# P07: the first real guest. See README.md and IMPL-0001.
#
# Builds the C reference and the Blood guest from spikes/p06/ws, then
# compares their traces 100 times in each profile. Each run is bounded to
# five seconds. A reference built with a different payload byte must be
# reported as a mismatch.
#
# Without an accessible /dev/kvm it reports BLOCKED and exits 0.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly WS="${HERE}/../p06/ws"
readonly RUNS=100
readonly LIMIT=5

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

# Runs a binary RUNS times and prints how many traces matched.
matches() {
  local binary="$1" want="$2" good=0 i
  for ((i = 0; i < RUNS; i++)); do
    if [[ "$(timeout "${LIMIT}" "${binary}" 2>&1 || true)" == "${want}" ]]; then
      good=$((good + 1))
    fi
  done
  printf '%s' "${good}"
}

main() {
  if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
    note "RESULT P07 BLOCKED (/dev/kvm absent or inaccessible)"
    return 0
  fi

  local want other mode flag

  note "== C reference"
  cc -std=gnu11 -O2 -Wall -Wextra -Werror "${HERE}/reference.c" -o "${WORK}/reference"
  want="$(timeout "${LIMIT}" "${WORK}/reference")"
  note "${want}" | sed 's/^/  c     /'
  expect "port output of 0x42" "exit=io_out port=233 width=1 count=1 data=66" "$(sed -n 4p <<< "${want}")"
  expect "then halt" "exit=hlt" "$(sed -n 5p <<< "${want}")"
  expect "real mode" "real_mode=1" "$(sed -n 3p <<< "${want}")"
  expect "teardown" "teardown=ok" "$(tail -n 1 <<< "${want}")"
  expect "reference, ${RUNS} runs" "${RUNS}" "$(matches "${WORK}/reference" "${want}")"

  note "== Blood guest"
  cp -r "${WS}" "${WORK}/ws"
  for mode in dev release; do
    flag="--${mode}"
    (cd "${WORK}/ws" && blood --db "${WORK}/db" build guest.main "${flag}" -o "${WORK}/guest-${mode}" > "${WORK}/build-${mode}.log" 2>&1) \
      || { note "  FAIL  build ${mode}"; sed 's/^/        /' "${WORK}/build-${mode}.log" | head -n 20; failures=$((failures + 1)); continue; }
    expect "${mode} matches C, ${RUNS} runs" "${RUNS}" "$(matches "${WORK}/guest-${mode}" "${want}")"
  done

  note "== control: a different payload byte is a mismatch"
  cc -std=gnu11 -O2 -Wall -Wextra -Werror -DP07_BYTE=0x43 "${HERE}/reference.c" -o "${WORK}/reference-other"
  other="$(timeout "${LIMIT}" "${WORK}/reference-other")"
  expect "the other reference prints 67" "exit=io_out port=233 width=1 count=1 data=67" "$(sed -n 4p <<< "${other}")"
  if [[ -x "${WORK}/guest-release" ]]; then
    expect "Blood does not match it" "0" "$(matches "${WORK}/guest-release" "${other}")"
  fi

  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P07 PASS"
  else
    note "RESULT P07 FAIL (${failures})"
    return 1
  fi
}

main "$@"
