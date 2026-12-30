#!/usr/bin/env bash
#
# P11: repeated lifecycle and fault injection. See README.md and IMPL-0001.
#
# Without KVM:
#   - the fault-injection tests against the fake host, in both profiles;
#   - the dependency check;
#   - each file under refused/ appended to the app package, which the
#     compiler must reject with the diagnostic named below;
#   - two controls: a planted leak must fail the tests.
# With KVM:
#   - 1,000 lifecycles in one process, in both profiles, with no growth in
#     descriptors or mappings;
#   - one lifecycle whose slot removal fails, in a process of its own;
#   - the same two planted leaks must show as growth.
#
# Without an accessible /dev/kvm the second half is skipped and the result
# is BLOCKED.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly EXPECT="executed=9 passed=9 failed=0"
readonly WATCHDOG=300

# case:diagnostic
readonly REFUSED=(
  "free_ram_while_pinned:live_view"
  "return_board_without_ram:view_escapes"
  "forge_closed_proof:privacy_violation"
  "call_host_directly:privacy_violation"
  "call_os_directly:privacy_violation"
  "copy_span_out:not_copyable"
  "drop_vcpu:linear_not_consumed"
  "machine_in_fork_block:worker_violation"
)

# name|file|sed expression that plants a leak
readonly LEAKS=(
  "vCPU descriptor never closed|kvm/lib.blood|s/    let closed = Host.close(key(), fd)\$/    let closed = 0 * fd/"
  "mapping never unmapped|sys/mapping.blood|s/    Os.unmap(key(), span.addr, span.len)\$/    0 * (span.addr + span.len).to_i32()/"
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

field() { grep -E "^$2=" <<< "$1" | head -n 1 | cut -d= -f2-; }

stage() {
  local dir="${WORK}/$1"
  mkdir -p "${dir}"
  cp -r "${HERE}/ws" "${dir}/ws"
  printf '%s' "${dir}/ws"
}

blood_in() { (cd "$1" && blood --db "$1/../db" "${@:2}" 2>&1 || true); }

build() { (cd "$1" && blood --db "$1/../db" build app.main "--$2" -o "$1/../app-$2" > "$1/../build-$2.log" 2>&1); }

# Applies a sed edit and fails when it changes nothing.
plant() {
  local file="$1/$2" before
  before="$(cksum < "${file}")"
  sed -i "$3" "${file}"
  [[ "${before}" != "$(cksum < "${file}")" ]]
}

main() {
  local dir out entry name want file expr mode status kvm=1

  [[ -r /dev/kvm && -w /dev/kvm ]] || kvm=0

  note "== fault injection against the fake host"
  dir="$(stage pos)"
  out="$(blood_in "${dir}" test)"
  expect "dev" "${EXPECT}" "$(counts "${out}")"
  out="$(blood_in "${dir}" test --release)"
  expect "release" "${EXPECT}" "$(counts "${out}")"
  expect "depcheck" "depcheck: ok" \
    "$("${HERE}/../../tools/depcheck/depcheck.sh" "${dir}" "${HERE}/allowed-deps.txt" "${dir}/../db-dep" 2>&1 | tail -n 1)"

  note "== misuse the compiler must refuse"
  for entry in "${REFUSED[@]}"; do
    name="${entry%%:*}"
    want="${entry##*:}"
    dir="$(stage "${name}")"
    cat "${HERE}/refused/${name}.blood" >> "${dir}/app/machine.blood"
    out="$(blood_in "${dir}" check)"
    expect "${name}" "rejected ${want}" \
      "$(grep -oE "rejected ${want}" <<< "${out}" | head -n 1 || grep -oE 'rejected [a-z_]+' <<< "${out}" | head -n 1 || printf accepted)"
  done

  if [[ "${kvm}" -eq 1 ]]; then
    dir="$(stage real)"
    for mode in dev release; do
      note "== real KVM, ${mode}: 1,000 lifecycles in one process"
      if ! build "${dir}" "${mode}"; then
        note "  FAIL  build ${mode}"
        sed 's/^/        /' "${dir}/../build-${mode}.log" | head -n 20
        failures=$((failures + 1))
        continue
      fi
      status=0
      out="$(timeout "${WATCHDOG}" "${dir}/../app-${mode}" cycles 2>&1)" || status=$?
      sed 's/^/        /' <<< "${out}"
      expect "no watchdog kill" "0" "${status}"
      expect "no failed cycle" "0" "$(field "${out}" bad)"
      expect "no cleanup failure" "0" "$(field "${out}" cleanup_failures)"
      expect "every worker joined" "500" "$(field "${out}" workers_joined)"
      expect "no descriptor growth" "0" "$(field "${out}" fd_growth)"
      expect "no mapping growth" "0" "$(field "${out}" map_growth)"
      expect "no signal left pending" "0" "$(field "${out}" leftover_signals)"
    done

    note "== real KVM: a failed slot removal, in its own process"
    status=0
    out="$(timeout 20 "${dir}/../app-release" failed-removal 2>&1)" || status=$?
    sed 's/^/        /' <<< "${out}"
    expect "exit status" "0" "${status}"
    expect "the guest still ran" "66" "$(field "${out}" byte)"
    expect "the failure was reported" "FAILED_remove_slot:1" "$(field "${out}" trace)"
    expect "RAM was not unmapped under a live slot" "0" "$(field "${out}" dangling)"
    expect "nothing left open" "0 0 0" "$(field "${out}" open_fds) $(field "${out}" live_maps) $(field "${out}" live_slots)"
  fi

  note "== controls: a planted leak must be seen"
  for entry in "${LEAKS[@]}"; do
    IFS='|' read -r name file expr <<< "${entry}"
    dir="$(stage "leak-${name// /-}")"
    if ! plant "${dir}" "${file}" "${expr}"; then
      expect "${name}" "edit applied" "edit did not apply"
      continue
    fi
    out="$(blood_in "${dir}" test)"
    if [[ "$(counts "${out}")" == "${EXPECT}" || -z "$(counts "${out}")" ]]; then
      expect "${name}: fake tests" "tests fail" "$(counts "${out}") $(grep -oE 'rejected [a-z_]+' <<< "${out}" | head -n 1)"
    else
      note "  ok    ${name}: fake tests, $(counts "${out}")"
    fi
    if [[ "${kvm}" -eq 1 ]] && build "${dir}" release; then
      out="$(timeout "${WATCHDOG}" "${dir}/../app-release" cycles 2>&1 || true)"
      if [[ "$(field "${out}" bad)" != "0" && ( "$(field "${out}" fd_growth)" != "0" || "$(field "${out}" map_growth)" != "0" ) ]]; then
        note "  ok    ${name}: real run, bad=$(field "${out}" bad) fd_growth=$(field "${out}" fd_growth) map_growth=$(field "${out}" map_growth)"
      else
        expect "${name}: real run" "growth and failed cycles" "bad=$(field "${out}" bad) fd_growth=$(field "${out}" fd_growth) map_growth=$(field "${out}" map_growth)"
      fi
    fi
  done

  if [[ "${failures}" -ne 0 ]]; then
    note "RESULT P11 FAIL (${failures})"
    return 1
  fi
  if [[ "${kvm}" -eq 0 ]]; then
    note "RESULT P11 BLOCKED (/dev/kvm absent or inaccessible; fake-host half passed)"
    return 0
  fi
  note "RESULT P11 PASS"
}

main "$@"
