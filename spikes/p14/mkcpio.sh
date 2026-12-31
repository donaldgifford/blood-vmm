#!/usr/bin/env bash
# Writes a newc cpio archive holding FILE as /init, with fixed metadata so
# the same file always gives the same archive.
set -euo pipefail
entry() {  # name mode size
  printf '070701%08X%08X%08X%08X%08X%08X%08X%08X%08X%08X%08X%08X%08X' 1 "$2" 0 0 1 0 "$3" 0 0 0 0 "$((${#1} + 1))" 0
  printf '%s\0' "$1"
  pad "$((110 + ${#1} + 1))"
}
pad() { local n=$(( (4 - $1 % 4) % 4 )); [[ "${n}" -eq 0 ]] || head -c "${n}" /dev/zero; }
size="$(stat -c %s "$1")"
entry init "$((0100755))" "${size}"
cat "$1"
pad "${size}"
entry 'TRAILER!!!' 0 0
