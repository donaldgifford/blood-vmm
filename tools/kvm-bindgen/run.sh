#!/usr/bin/env bash
#
# Generate pkg/kvm_bindings/x86_64/abi.blood from the Linux UAPI headers, or
# check that the committed copy is what the generator prints.
#
# The generator is gen.c in this directory. It is the allowlist of what the
# package exports, and it stops when a declared field does not match the
# headers.
#
# Usage: run.sh [--check]
#   With no argument, writes abi.blood and manifest.txt.
#   With --check, writes nothing. It fails when two runs differ, when the
#   committed abi.blood differs from a run, when manifest.txt was written by
#   another gen.c, or when a planted wrong field does not stop the generator.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly HERE
ROOT="$(cd "${HERE}/../.." && pwd)"
readonly ROOT
readonly TARGET="${ROOT}/pkg/kvm_bindings/x86_64"
readonly CC="${CC:-cc}"
readonly CFLAGS=(-std=gnu11 -O1 -Wall -Wextra -Werror)

err() { printf 'kvm-bindgen: %s\n' "$*" >&2; }

# The SHA-256 of a file, alone.
digest() { sha256sum "$1" | cut -d' ' -f1; }

# The KVM headers the generator reads, as the compiler resolves them.
headers() {
  "${CC}" "${CFLAGS[@]}" -H -fsyntax-only "${HERE}/gen.c" 2>&1 \
    | grep -oE '/[^ ]*/(linux|asm|asm-generic)/kvm[a-z_]*\.h' | sort -u || true
}

# The inputs of a run. Paths are cut to the part after include/, so two
# hosts with the same headers print the same lines.
manifest() {
  local file version
  version="$(printf '#include <linux/version.h>\nLINUX_VERSION_CODE\n' | "${CC}" -E -P - | tail -n 1)"
  printf '# Inputs of the committed abi.blood. Written by tools/kvm-bindgen/run.sh.\n'
  printf 'generator sha256 %s\n' "$(digest "${HERE}/gen.c")"
  printf 'target %s\n' "$("${CC}" -dumpmachine)"
  printf 'compiler %s\n' "$("${CC}" --version | head -n 1)"
  printf 'flags %s\n' "${CFLAGS[*]}"
  printf 'linux_version_code %s\n' "${version}"
  while read -r file; do
    [[ -z "${file}" ]] && continue
    printf 'header %s sha256 %s\n' "${file##*/include/}" "$(digest "${file}")"
  done < <(headers)
}

main() {
  local work status=0
  work="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '${work}'" EXIT

  "${CC}" "${CFLAGS[@]}" "${HERE}/gen.c" -o "${work}/gen"
  "${work}/gen" > "${work}/first.blood"

  if [[ "${1:-}" != "--check" ]]; then
    cp "${work}/first.blood" "${TARGET}/abi.blood"
    manifest > "${TARGET}/manifest.txt"
    printf 'wrote %s and manifest.txt\n' "${TARGET}/abi.blood"
    return 0
  fi

  "${work}/gen" > "${work}/second.blood"
  if ! cmp -s "${work}/first.blood" "${work}/second.blood"; then
    err "two runs printed different declarations"
    status=1
  fi
  if ! diff -u "${TARGET}/abi.blood" "${work}/first.blood" > "${work}/diff.txt"; then
    err "the committed abi.blood is not what the generator prints:"
    head -n 40 "${work}/diff.txt" >&2
    status=1
  fi
  if ! grep -qxF "generator sha256 $(digest "${HERE}/gen.c")" "${TARGET}/manifest.txt"; then
    err "manifest.txt was written by another gen.c: run tools/kvm-bindgen/run.sh"
    status=1
  fi
  # A wrong field has to stop the generator and print nothing.
  "${CC}" "${CFLAGS[@]}" -DPLANT_MISMATCH "${HERE}/gen.c" -o "${work}/gen-bad"
  if "${work}/gen-bad" > "${work}/bad.blood" 2> "${work}/bad.err"; then
    err "a planted wrong field did not stop the generator"
    status=1
  elif [[ -s "${work}/bad.blood" ]]; then
    err "the generator printed declarations after a wrong field"
    status=1
  fi
  return "${status}"
}

main "$@"
