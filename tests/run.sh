#!/usr/bin/env bash
# Runs every check that needs no game client: Lua 5.1 syntax, luacheck (when it is installed), the copies of shared/,
# the Lua tests and the tests of the release script. The exit code is non-zero when any of them fails.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
status=0

echo "== Lua 5.1 syntax"
while IFS= read -r file; do
  luac5.1 -p "$file" || status=1
done < <(find addons backports shared tests -name '*.lua')

echo "== luacheck"
if command -v luacheck >/dev/null 2>&1; then
  luacheck --quiet addons shared || status=1
else
  echo "luacheck is not installed (luarocks install luacheck): skipped"
fi

echo "== Copies of shared/"
scripts/copy-shared.sh --check || status=1

echo "== Lua tests"
for test in tests/*_test.lua; do
  lua5.1 tests/run.lua "$test" || status=1
done

echo "== Release script"
python3 -B tests/test_release_addon.py || status=1

[[ $status -eq 0 ]] && echo "All checks passed" || echo "Some checks failed" >&2
exit $status
