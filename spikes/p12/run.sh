#!/usr/bin/env bash
#
# P12: a vCPU that lasts across pause and resume. See README.md.
#
#   1. shapes/: ways a machine layer could keep a vCPU between calls, as
#      stand-in types. Each must get the verdict cases.txt names.
#   2. app/: the shape that needs no new language rule, on real KVM and the
#      real packages. One call owns the vCPU for its whole life, and another
#      thread pauses, resumes and stops it through a control value. One
#      guest exits on every pass and one never exits.
#   3. Planted defects in the app, each of which must make a run fail.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
ROOT="$(cd "${HERE}/../.." && pwd)"
readonly ROOT

# Seconds one run of the app may take. A planted defect can leave it waiting.
readonly LIMIT=60
readonly DEFECT_LIMIT=15

# description|mode|file|sed expression
readonly DEFECTS=(
  "a request sends no signal|spin|app/session.blood|s/if tid != 0 { let _ = c.signal.send(tid) }/if tid == -1 { let _ = c.signal.send(tid) }/"
  "resume does not wake a parked worker|pauses|app/session.blood|s/if what != PAUSE { let _ = wake.send(what) }/if what == STOP { let _ = wake.send(what) }/"
  "stop does not wake a parked worker|parked|app/session.blood|s/if what != PAUSE { let _ = wake.send(what) }/if what == RUN { let _ = wake.send(what) }/"
  "a pause is acknowledged and the guest goes on|pauses|app/session.blood|s/^            c.parked.store(n, .SeqCst)\$/            c.parked.store(n, .SeqCst); c.word.store(RUN.to_u64(), .SeqCst); continue/"
  "a worker that parks does not acknowledge|pauses|app/session.blood|s/c.parked.store(n, .SeqCst)/c.parked.store(0, .SeqCst)/"
  "the session ends on the first interrupted run|spin|app/session.blood|s/.Interrupted => { let _ = c.signal.take() }/.Interrupted => return UNEXPECTED/"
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
    note "  FAIL  $1: want '$2', got '$3'"
    failures=$((failures + 1))
  fi
}

field() { grep -oE "^$2=.*" <<< "$1" | head -n 1 | cut -d= -f2- || true; }

# Copies the packages the app uses and the app into a fresh workspace.
stage() {
  local dir="${WORK}/$1"
  mkdir -p "${dir}"
  cp -r "${ROOT}/pkg" "${dir}/pkg"
  cp -r "${HERE}/app" "${dir}/app"
  printf 'Workspace {\n    members: ["pkg/vmm_sys", "pkg/kvm_bindings", "pkg/kvm", "app"]\n    toolchain: "0.0.29"\n}\n' > "${dir}/workspace.blood"
  printf '%s' "${dir}"
}

build() { (cd "$1" && blood --db "$1.db" build app.main "--$2" -o "$1/app-$2" > "$1/build-$2.log" 2>&1); }

run_shapes() {
  local name want dir out kinds
  note "== shapes: what the compiler says to each way of keeping a vCPU"
  while read -r name want; do
    [[ -z "${name}" || "${name}" == \#* ]] && continue
    dir="${WORK}/shape-${name}"
    mkdir -p "${dir}"
    printf 'Package {\n    name: "shapes"\n    version: "0.1.0"\n}\n' > "${dir}/package.blood"
    cat "${HERE}/shapes/base.blood" "${HERE}/shapes/${name}.blood" > "${dir}/lib.blood"
    out="$(cd "${dir}" && blood --db "${dir}.db" check 2>&1 || true)"
    if grep -q '^ok: check' <<< "${out}"; then
      kinds=ok
    else
      kinds="$(grep -oE 'rejected [a-z_]+' <<< "${out}" | cut -d' ' -f2 | sort -u | paste -sd, - || true)"
    fi
    expect "${name}" "${want}" "${kinds:-no verdict}"
  done < "${HERE}/shapes/cases.txt"
}

run_app() {
  local dir out status profile maps threads
  note "== app: check and lint against the real packages"
  dir="$(stage app)"
  out="$(cd "${dir}" && blood --db "${dir}.db" check 2>&1 || true)"
  expect "check" "ok: check" "$(grep -E '^ok: check|rejected' <<< "${out}" | head -n 1)"
  out="$(cd "${dir}" && blood --db "${dir}.db" lint 2>&1 || true)"
  expect "no lint warning in the app" "0" "$(grep -cE '^app/.*warning' <<< "${out}" || true)"

  if [[ ! -r /dev/kvm || ! -w /dev/kvm ]]; then
    note "RESULT P12 BLOCKED (/dev/kvm absent or inaccessible; shapes ${failures} failed)"
    exit 0
  fi

  for profile in dev release; do
    note "== real KVM, ${profile}"
    if ! build "${dir}" "${profile}"; then
      note "  FAIL  build ${profile}"
      sed 's/^/        /' "${dir}/build-${profile}.log" | head -n 20
      failures=$((failures + 1))
      continue
    fi

    status=0
    out="$(timeout "${LIMIT}" "${dir}/app-${profile}" pauses 2>&1)" || status=$?
    expect "200 pauses: exit status and session code" "0 0" "${status} $(field "${out}" code)"
    expect "200 pauses: every pause acknowledged, every resume made progress" "200 200" "$(field "${out}" paused) $(field "${out}" resumed)"
    expect "200 pauses: the guest never ran while paused" "0 0" "$(field "${out}" ran_while_paused) $(field "${out}" entered_while_paused)"

    status=0
    out="$(timeout "${LIMIT}" "${dir}/app-${profile}" spin 2>&1)" || status=$?
    expect "a guest that never exits: 50 pauses, each acknowledged and resumed" "0 0 50 50 0" \
      "${status} $(field "${out}" code) $(field "${out}" paused) $(field "${out}" resumed) $(field "${out}" entered_while_paused)"

    status=0
    out="$(timeout "${LIMIT}" "${dir}/app-${profile}" parked 2>&1)" || status=$?
    expect "a stop reaches a parked worker" "0 0" "${status} $(field "${out}" code)"

    status=0
    out="$(timeout "${LIMIT}" "${dir}/app-${profile}" lifecycles 2>&1)" || status=$?
    expect "50 sessions: exit status and failed sessions" "0 0" "${status} $(field "${out}" bad)"
    expect "50 sessions: no descriptor growth" "0" "$(field "${out}" fd_growth)"
    # A session that leaked would leave two mappings each, 100 in all. The
    # pool may start a thread, which adds a few mappings once.
    maps="$(field "${out}" map_growth)"
    threads="$(field "${out}" thread_growth)"
    if [[ "${maps}" == 0 ]]; then
      expect "50 sessions: no mapping growth" "0" "${maps}"
    else
      expect "50 sessions: mapping growth of ${maps} came with ${threads} new threads and is under one per session" "1" \
        "$(( threads > 0 && maps < 50 ? 1 : 0 ))"
    fi
    expect "50 sessions: at most one late signal each, none left" "1 0" \
      "$(( $(field "${out}" most_late_in_one) <= 1 ? 1 : 0 )) $(field "${out}" leftover_signals)"
    note "        late signals in 50 sessions: $(field "${out}" late_signals)"
  done
}

run_defects() {
  local entry what mode file expr dir out status n=0 verdict
  note "== planted defects"
  for entry in "${DEFECTS[@]}"; do
    IFS='|' read -r what mode file expr <<< "${entry}"
    n=$((n + 1))
    dir="$(stage "defect-${n}")"
    sed -i "${expr}" "${dir}/${file}"
    if cmp -s "${dir}/${file}" "${HERE}/${file}"; then
      expect "${what}" "defect planted" "the edit changed nothing"
      continue
    fi
    if ! build "${dir}" release; then
      expect "${what}" "builds" "build failed"
      sed 's/^/        /' "${dir}/build-release.log" | head -n 10
      continue
    fi
    status=0
    out="$(timeout "${DEFECT_LIMIT}" "${dir}/app-release" "${mode}" 2>&1)" || status=$?
    if [[ "${status}" -eq 124 ]]; then
      verdict="caught: the run hung and was stopped after ${DEFECT_LIMIT} s"
    elif [[ "$(field "${out}" code)" != 0 || "$(field "${out}" ran_while_paused)" != 0 || "$(field "${out}" entered_while_paused)" != 0 \
      || "$(field "${out}" paused)" != "$(field "${out}" resumed)" ]]; then
      verdict="caught: code=$(field "${out}" code) paused=$(field "${out}" paused) resumed=$(field "${out}" resumed) ran=$(field "${out}" ran_while_paused) entered=$(field "${out}" entered_while_paused)"
    else
      verdict="not caught"
      failures=$((failures + 1))
    fi
    note "  $([[ "${verdict}" == caught* ]] && printf 'ok   ' || printf 'FAIL ') ${what}: ${verdict}"
  done
}

main() {
  run_shapes
  run_app
  run_defects
  if [[ "${failures}" -eq 0 ]]; then
    note "RESULT P12 PASS"
  else
    note "RESULT P12 FAIL (${failures})"
    return 1
  fi
}

main "$@"
