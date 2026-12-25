#!/usr/bin/env bash
#
# Fetch the upstream Blood docs, agent skill and release notes for one
# toolchain version into docs/blood/VERSION/. That directory is not committed.
#
# Usage: sync.sh VERSION [--skill]
#
# With --skill, also replace .claude/skills/blood with that version's skill.
# The skill is committed, so review the diff.

set -euo pipefail

readonly REPO_URL="https://github.com/anomalyco/blood"
readonly ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

err() { printf '%s\n' "$*" >&2; }

main() {
  if [[ $# -lt 1 || ! "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    err "usage: sync.sh VERSION [--skill]   (VERSION like 0.0.22)"
    return 2
  fi
  local version="$1" with_skill="${2:-}"
  local tag="v${version}" dest="${ROOT}/docs/blood/${version}"
  local work
  work="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '${work}'" EXIT

  git clone --quiet --depth 1 --branch "${tag}" --filter=blob:none --sparse \
    "${REPO_URL}" "${work}/src" 2> /dev/null
  git -C "${work}/src" sparse-checkout set docs skills > /dev/null 2>&1
  local commit
  commit="$(git -C "${work}/src" rev-parse HEAD)"

  mkdir -p "${work}/out"
  cp -R "${work}/src/docs" "${work}/src/skills" "${work}/out/"
  cp "${work}/src/AGENTS.md" "${work}/src/LICENSE" "${work}/out/"

  # Release notes. Older releases may lack one or both.
  local asset
  for asset in api-diff.txt UPGRADE.md; do
    curl -fsSL "${REPO_URL}/releases/download/${tag}/${asset}" \
      -o "${work}/out/${asset}" || err "note: ${tag} has no ${asset}"
  done

  printf 'tag: %s\ncommit: %s\nsource: %s\n' "${tag}" "${commit}" "${REPO_URL}" \
    > "${work}/out/UPSTREAM"

  rm -rf "${dest}"
  mkdir -p "$(dirname "${dest}")"
  mv "${work}/out" "${dest}"
  printf 'synced %s to docs/blood/%s\n' "${tag}" "${version}"

  if [[ "${with_skill}" == "--skill" ]]; then
    local skill="${ROOT}/.claude/skills/blood"
    rm -rf "${skill}"
    mkdir -p "${skill}"
    # The skill's text only. Upstream's generator scripts need the compiler
    # checkout, so they are left in docs/blood.
    cp -R "${dest}/skills/blood/SKILL.md" "${dest}/skills/blood/references" \
      "${dest}/skills/blood/examples" "${skill}/"
    cp "${dest}/LICENSE" "${dest}/UPSTREAM" "${skill}/"
    printf 'replaced .claude/skills/blood with %s\n' "${tag}"
  fi
}

main "$@"
