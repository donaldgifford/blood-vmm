#!/usr/bin/env bash
#
# P13: three structures for the address allocator, compared. See README.md.
#
#   1. app/: a sorted vector, the ordered trees `vm_allocator` is built on,
#      and one AVL tree of free and held ranges as rust-vmm's vm-allocator
#      has it. Its tests give all three the same requests and require the
#      same answer at every step.
#   2. Planted defects in the AVL tree, each of which must fail a test.
#   3. Timings of each engine in four scenarios. The numbers are printed
#      and recorded. Only two wide margins are checked, so that load on the
#      host does not fail the run.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
ROOT="$(cd "${HERE}/../.." && pwd)"
readonly ROOT

readonly LIMIT=300
readonly ENGINES=(vector btree avl)
readonly SCENARIOS=(comb walk ends pools)
readonly SIZES=(30 1000 5000 20000)

# description|sed expression on app/avl.blood
readonly DEFECTS=(
  "the tree is never rebalanced|s/^    if l > r + 1 {\$/    if l > r + 100 {/;s/^    if r > l + 1 {\$/    if r > l + 100 {/"
  "a freed range does not join the free range below|s/if below != NIL \&\& a.nodes\[below\].free {/if below == NIL \&\& a.nodes[below].free {/"
  "an exact request ignores whether its node is held|s/if i == NIL || !a.nodes\[i\].free || last > a.nodes\[i\].last {/if i == NIL || last > a.nodes[i].last {/"
  "first fit takes a node without asking whether it fits|s/if n.free \&\& fit_low(n.base, n.last, len, align) != .None { return i }/if n.free { return i }/"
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

# Copies the allocator package and the app into a fresh workspace.
stage() {
  local dir="${WORK}/$1"
  mkdir -p "${dir}/pkg"
  cp -r "${ROOT}/pkg/vm_allocator" "${dir}/pkg/vm_allocator"
  cp -r "${HERE}/app" "${dir}/app"
  printf 'Workspace {\n    members: ["pkg/vm_allocator", "app"]\n    toolchain: "0.0.30"\n}\n' > "${dir}/workspace.blood"
  printf '%s' "${dir}"
}

# The summary line of the app's tests, or "hung".
counts() {
  local dir="$1" out status=0
  shift
  out="$(cd "${dir}" && timeout "${LIMIT}" blood --db "${dir}.db" test engines "$@" 2>&1)" || status=$?
  if [[ "${status}" -eq 124 ]]; then
    printf 'hung'
    return
  fi
  grep -oE 'picked=[0-9]+ executed=[0-9]+ passed=[0-9]+ failed=[0-9]+ skipped=[0-9]+ refused=[0-9]+' <<< "${out}" | tail -n 1 || true
}

all_passed() { [[ "$1" =~ picked=([0-9]+)\ executed=([0-9]+)\ passed=([0-9]+)\ failed=0\ skipped=0\ refused=0 ]] && [[ "${BASH_REMATCH[1]}" -gt 0 && "${BASH_REMATCH[1]}" == "${BASH_REMATCH[3]}" ]]; }

run_agree() {
  local dir got out
  note "== the three engines agree"
  dir="$(stage app)"
  out="$(cd "${dir}" && blood --db "${dir}.db" check 2>&1 || true)"
  if grep -q '^ok: check' <<< "${out}"; then ok "check"; else bad "check"; fi
  out="$(cd "${dir}" && blood --db "${dir}.db" lint 2>&1 || true)"
  if grep -q ' app/.*warning lint\|^app/.*warning lint' <<< "${out}"; then bad "lint: warnings in app/"; else ok "lint: no warning in app/"; fi
  got="$(counts "${dir}")"
  if all_passed "${got}"; then ok "dev: ${got}"; else bad "dev: ${got:-no summary}"; fi
  got="$(counts "${dir}" --release)"
  if all_passed "${got}"; then ok "release: ${got}"; else bad "release: ${got:-no summary}"; fi
}

run_defects() {
  local entry what expr dir got n=0
  note "== planted defects"
  for entry in "${DEFECTS[@]}"; do
    IFS='|' read -r what expr <<< "${entry}"
    n=$((n + 1))
    dir="$(stage "defect-${n}")"
    sed -i "${expr}" "${dir}/app/avl.blood"
    if cmp -s "${dir}/app/avl.blood" "${HERE}/app/avl.blood"; then
      bad "${what}: the defect was not planted"
      continue
    fi
    got="$(counts "${dir}")"
    if [[ "${got}" == hung ]]; then
      ok "${what}: the tests hung and were stopped"
    elif [[ "${got}" =~ refused=0$ ]] && ! all_passed "${got}"; then
      ok "${what}: ${got}"
    else
      bad "${what}: not caught by a failing test (${got:-no summary})"
    fi
  done
}

# Tenths of a millisecond for the fastest of three runs, or -1.
timed() {
  local best=-1 start end took
  for _ in 1 2 3; do
    start="$(date +%s%N)"
    if ! timeout "${LIMIT}" "${WORK}/engines" "$@" > /dev/null 2>&1; then
      printf -- '-1'
      return
    fi
    end="$(date +%s%N)"
    took=$(((end - start) / 100000))
    if [[ "${best}" -lt 0 || "${took}" -lt "${best}" ]]; then best="${took}"; fi
  done
  printf '%s' "${best}"
}

ms() { printf '%d.%d' "$(($1 / 10))" "$(($1 % 10))"; }

run_timings() {
  local dir scenario size engine t line
  local -A at=()
  note "== timings, release profile, fastest of three runs in ms, process start included"
  dir="$(stage timing)"
  if ! (cd "${dir}" && blood --db "${dir}.db" build engines.main --release -o "${WORK}/engines" > "${WORK}/build.log" 2>&1); then
    bad "the timing program did not build"
    sed 's/^/        /' "${WORK}/build.log" | head -n 20
    return
  fi
  for scenario in "${SCENARIOS[@]}"; do
    for size in "${SIZES[@]}"; do
      line="  ${scenario} n=${size}"
      for engine in "${ENGINES[@]}"; do
        t="$(timed "${engine}" "${scenario}" "${size}")"
        at["${engine}-${scenario}-${size}"]="${t}"
        if [[ "${t}" -lt 0 ]]; then
          bad "${engine} ${scenario} ${size} failed or ran past ${LIMIT} s"
          line="${line} ${engine}=failed"
        else
          line="${line} ${engine}=$(ms "${t}")"
        fi
      done
      note "${line}"
    done
  done
  # Two margins wide enough to hold on a busy host. Measured: 200 and 80 times.
  if [[ "${at[btree-comb-20000]}" -ge 0 && $((at[btree-comb-20000] * 10)) -lt "${at[vector-comb-20000]}" ]]; then
    ok "20,000 ranges: the trees are more than ten times faster than the vector"
  else
    bad "20,000 ranges: the trees are not ten times faster than the vector"
  fi
  if [[ "${at[btree-comb-20000]}" -ge 0 && $((at[btree-comb-20000] * 10)) -lt "${at[avl-comb-20000]}" ]]; then
    ok "20,000 ranges: the trees are more than ten times faster than the AVL tree"
  else
    bad "20,000 ranges: the trees are not ten times faster than the AVL tree"
  fi
}

main() {
  run_agree
  run_defects
  run_timings
  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P13 PASS"
  else
    note "RESULT P13 FAIL (${failures})"
    return 1
  fi
}

main "$@"
