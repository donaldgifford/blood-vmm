#!/usr/bin/env bash
#
# Fail when a Blood workspace package uses another package that the allowlist
# does not permit.
#
# Blood refuses a call into a package the manifest does not declare (since
# 0.0.26; 0.0.21 accepted it). It does not know which dependencies the design
# allows. This script enforces the dependency table in DESIGN-0002.
#
# Usage: depcheck.sh WORKSPACE_DIR ALLOWLIST [BLOOD_DB_DIR]
#   ALLOWLIST holds one "from to" pair per line. Blank lines and # comments
#   are ignored.

set -euo pipefail

# Prints the package that holds PATH: the last component of the longest
# workspace member that PATH lies in, or PATH itself when none does.
member_of() {
  local path="$1"
  shift
  local best="" member
  for member in "$@"; do
    if [[ "${path}" == "${member}" || "${path}" == "${member}/"* ]] && [[ "${#member}" -gt "${#best}" ]]; then
      best="${member}"
    fi
  done
  if [[ -n "${best}" ]]; then
    basename "${best}"
  else
    printf '%s' "${path}"
  fi
}

main() {
  if [[ $# -lt 2 ]]; then
    echo "usage: depcheck.sh WORKSPACE_DIR ALLOWLIST [BLOOD_DB_DIR]" >&2
    return 2
  fi
  local workspace="$1"
  local allowlist="$2"
  local db="${3:-}"
  local -a blood=(blood)
  if [[ -n "${db}" ]]; then
    blood+=(--db "${db}")
  fi

  # The map names directories. A member such as pkg/kvm_bindings may be
  # reported as pkg/kvm_bindings/x86_64, so each side is cut back to the
  # workspace member that holds it and named by that member's directory.
  local -a members=()
  if [[ -f "${workspace}/workspace.blood" ]]; then
    mapfile -t members < <(grep -oE '"[A-Za-z0-9_./-]+"' "${workspace}/workspace.blood" \
      | tr -d '"' | grep -vE '^[0-9]+\.[0-9]+\.[0-9]+$' || true)
  fi

  local raw from to
  raw="$(cd "${workspace}" && "${blood[@]}" --json map --deps \
    | jq -r '.deps[] | "\(.from) \(.to)"')"
  local actual=""
  while read -r from to; do
    [[ -z "${from}" ]] && continue
    from="$(member_of "${from}" "${members[@]}")"
    to="$(member_of "${to}" "${members[@]}")"
    [[ "${from}" == "${to}" ]] && continue
    actual+="${from} ${to}"$'\n'
  done <<< "${raw}"
  actual="$(sort -u <<< "${actual}")"

  local status=0
  local pair
  while IFS= read -r pair; do
    [[ -z "${pair}" ]] && continue
    if ! grep -qxF -- "${pair}" <(grep -vE '^\s*(#|$)' "${allowlist}"); then
      echo "depcheck: forbidden dependency: ${pair}" >&2
      status=1
    fi
  done <<< "${actual}"

  if [[ "${status}" -eq 0 ]]; then
    echo "depcheck: ok"
  fi
  return "${status}"
}

main "$@"
