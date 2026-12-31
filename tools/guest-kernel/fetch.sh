#!/usr/bin/env bash
#
# Print the path of the pinned guest kernel, downloading it first when it is
# not in the cache. The pin is kernel.lock beside this script.
#
# The cache is outside the repository, so worktrees share it:
# $BLOOD_VMM_CACHE, or $XDG_CACHE_HOME/blood-vmm, or ~/.cache/blood-vmm.
#
# Usage: fetch.sh [--offline]
#   With --offline, fails when the kernel is not cached and downloads nothing.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
readonly CACHE="${BLOOD_VMM_CACHE:-${XDG_CACHE_HOME:-${HOME}/.cache}/blood-vmm}/guest"

err() { printf 'guest-kernel: %s\n' "$*" >&2; }

# Succeeds when FILE has the pinned size and hash.
matches() {
  local file="$1" size="$2" sum="$3"
  [[ -f "${file}" ]] || return 1
  [[ "$(stat -c %s "${file}")" == "${size}" ]] || return 1
  [[ "$(sha256sum "${file}" | cut -d' ' -f1)" == "${sum}" ]]
}

main() {
  local name size sum url part
  read -r name size sum url < <(grep -vE '^(#|$)' "${HERE}/kernel.lock")
  if [[ -z "${url:-}" ]]; then
    err "kernel.lock holds no pin"
    return 1
  fi
  if matches "${CACHE}/${name}" "${size}" "${sum}"; then
    printf '%s\n' "${CACHE}/${name}"
    return 0
  fi
  if [[ "${1:-}" == "--offline" ]]; then
    err "${name} is not in ${CACHE}, and --offline was given"
    return 1
  fi
  mkdir -p "${CACHE}"
  part="$(mktemp "${CACHE}/${name}.XXXXXX")"
  # shellcheck disable=SC2064
  trap "rm -f '${part}'" EXIT
  if ! curl --fail --silent --show-error --location --output "${part}" "${url}"; then
    err "could not download ${url}"
    return 1
  fi
  if ! matches "${part}" "${size}" "${sum}"; then
    err "the download is not the pinned file: want ${size} bytes, sha256 ${sum}"
    return 1
  fi
  mv "${part}" "${CACHE}/${name}"
  printf '%s\n' "${CACHE}/${name}"
}

main "$@"
