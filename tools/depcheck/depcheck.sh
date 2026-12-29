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

  local actual
  actual="$(cd "${workspace}" && "${blood[@]}" --json map --deps \
    | jq -r '.deps[] | "\(.from) \(.to)"' | sort -u)"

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
