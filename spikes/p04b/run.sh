#!/usr/bin/env bash
#
# P04b: borrowed slots, lent RAM, a machine scope and worker access.
# See README.md.
#
# Runs the design variants in both profiles, then:
#   - each file under refused/ appended to the app package, which the
#     compiler must reject with the diagnostic named below;
#   - two rules of stateful layers, shown by editing the kvm package;
#   - one control: without its seal a span can be copied out of its mapping.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly EXPECT="executed=8 passed=8 failed=0"

# case:diagnostic
readonly REFUSED=(
  "a1_free_ram_early:live_view"
  "a1_close_vm_early:live_view"
  "a1_forget_slot:linear_not_consumed"
  "a1_return_slot:view_escapes"
  "a1_store_together:view_escapes"
  "a2_free_before_close:live_view"
  "a2_drop_returned_pin:linear_not_consumed"
  "a2_forge_proof:privacy_violation"
  "a2_remove_after_close:use_after_move"
  "a2_grow_while_pinned:live_view"
  "b_change_while_lent:live_view"
  "b_close_while_lent:live_view"
  "b_return_region:view_escapes"
  "d_fork_borrows_linear:worker_violation"
  "d_free_while_worker:live_view"
  "d_copy_span_out:not_copyable"
  "e_free_while_reserved:live_view"
  "e_forget_reservation:linear_not_consumed"
  "e_pins_in_mutex:type_argument"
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

blood_in() { (cd "$1" && blood --db "$1/../db" "${@:2}" 2>&1 || true); }

# First diagnostic code the compiler reports, or "accepted".
verdict() {
  local code
  code="$(grep -oE 'rejected [a-z_]+' <<< "$1" | head -n 1 || true)"
  printf '%s' "${code:-accepted}"
}

main() {
  local dir out entry name want

  note "== the variants"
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
    cat "${HERE}/refused/${name}.blood" >> "${dir}/app/lib.blood"
    out="$(blood_in "${dir}" check)"
    # A case may draw more than one diagnostic. The named one must be there.
    expect "${name}" "rejected ${want}" \
      "$(grep -oE "rejected ${want}" <<< "${out}" | head -n 1 || verdict "${out}")"
  done

  note "== rules of a stateful layer"
  dir="$(stage layer-no-defer)"
  sed -i '/    defer guest_drop(move guest)/d' "${dir}/kvm/guest.blood"
  out="$(blood_in "${dir}" check)"
  expect "a layer must end its own linear state" "rejected linear_not_consumed" "$(verdict "${out}")"

  dir="$(stage layer-mutate)"
  sed -i 's/    fn slots() -> u64 { guest.count() }/    fn slots() -> u64 { guest.adopt(9, Ram.new(0, 4096)); guest.count() }/' "${dir}/kvm/guest.blood"
  out="$(blood_in "${dir}" check)"
  expect "a layer operation cannot change plain layer state" "rejected cannot_mutate_immutable_borrow" "$(verdict "${out}")"

  note "== control"
  dir="$(stage no-seal)"
  sed -i 's/, priv seal: std.sync.Atomic<u8> }/ }/; s/, seal: std.sync.Atomic.new(0) }/ }/' "${dir}/kvm/span.blood"
  cat "${HERE}/refused/d_copy_span_out.blood" >> "${dir}/app/lib.blood"
  out="$(blood_in "${dir}" check)"
  expect "without the seal a span can be copied out of its mapping" "accepted" "$(verdict "${out}")"

  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P04b PASS"
  else
    note "RESULT P04b FAIL (${failures})"
    return 1
  fi
}

main "$@"
