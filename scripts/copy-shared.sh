#!/usr/bin/env bash
# Copies the files of shared/ into the AddOns that use them (an AddOn uses one when its .toc lists it).
# With --check nothing is copied: the exit code is non-zero when a copy differs from its original.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

check=0
[[ "${1:-}" == "--check" ]] && check=1
status=0

for original in shared/*.lua; do
  file="$(basename "$original")"
  for toc in addons/*/*.toc; do
    tr -d '\r' < "$toc" | grep -qx "$file" || continue
    copy="$(dirname "$toc")/$file"
    if cmp -s "$original" "$copy"; then
      continue
    elif [[ $check -eq 1 ]]; then
      echo "$copy differs from $original: run scripts/copy-shared.sh" >&2
      status=1
    else
      cp "$original" "$copy"
      echo "Copied $original to $copy"
    fi
  done
done

exit $status
