#!/usr/bin/env bash
#
# P06: exit parser and reply lifetime. See README.md and IMPL-0001.
#
# Runs the parser tests in both profiles, then:
#   - each file under refused/ appended to the package, which the compiler
#     must reject with the diagnostic named below;
#   - controls: with one check removed from the parser, the tests must fail.
#
# It needs a C compiler and the Linux UAPI headers. It makes no KVM call.
# The workspace also holds P07's guest program, which is compiled here and
# run by spikes/p07/run.sh.

set -euo pipefail

readonly HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly EXPECT="executed=16 passed=16 failed=0"

# case:diagnostic
readonly REFUSED=(
  "reply_twice:use_after_move"
  "reply_dropped:linear_not_consumed"
  "step_dropped:linear_not_consumed"
  "next_while_owed:live_view"
  "stale_reply_kept:view_escapes"
)

# name|sed expression that removes one check from parser/lib.blood
readonly CONTROLS=(
  "no bound on the data range|s/ || size > len - at / /"
  "no lower bound on the data offset|s/if at < UNION_END || /if /"
  "MMIO length nine accepted|s/len > 8 /len > 9 /"
  "width three accepted|s/width != 1 \&\& width != 2/width != 1 \&\& width != 3 \&\& width != 2/"
  "interrupted run reads the page|s/if entry == .Interrupted { return .Done { event: .Interrupted } }//"
  "wrong-sized reply accepted|s/if data.len() != r.size { return .Err(move r) }//"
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

main() {
  local dir out entry name want expr before

  note "== parser"
  dir="$(stage pos)"
  out="$(blood_in "${dir}" test)"
  expect "dev" "${EXPECT}" "$(counts "${out}")"
  out="$(blood_in "${dir}" test --release)"
  expect "release" "${EXPECT}" "$(counts "${out}")"

  note "== misuse the compiler must refuse"
  for entry in "${REFUSED[@]}"; do
    name="${entry%%:*}"
    want="${entry##*:}"
    dir="$(stage "${name}")"
    cat "${HERE}/refused/${name}.blood" >> "${dir}/parser/lib.blood"
    out="$(blood_in "${dir}" check)"
    expect "${name}" "rejected ${want}" \
      "$(grep -oE "rejected ${want}" <<< "${out}" | head -n 1 || grep -oE 'rejected [a-z_]+' <<< "${out}" | head -n 1 || printf accepted)"
  done

  note "== controls: a removed check must fail the tests"
  for entry in "${CONTROLS[@]}"; do
    name="${entry%%|*}"
    expr="${entry#*|}"
    dir="$(stage "control-${name// /-}")"
    before="$(cksum < "${dir}/parser/lib.blood")"
    sed -i "${expr}" "${dir}/parser/lib.blood"
    if [[ "${before}" == "$(cksum < "${dir}/parser/lib.blood")" ]]; then
      expect "${name}" "edit applied" "edit did not apply"
      continue
    fi
    out="$(blood_in "${dir}" test)"
    if [[ "$(counts "${out}")" == "${EXPECT}" || -z "$(counts "${out}")" ]]; then
      expect "${name}" "tests fail" "$(counts "${out}") $(grep -oE 'rejected [a-z_]+' <<< "${out}" | head -n 1)"
    else
      note "  ok    ${name}: $(counts "${out}")"
    fi
  done

  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P06 PASS"
  else
    note "RESULT P06 FAIL (${failures})"
    return 1
  fi
}

main "$@"
