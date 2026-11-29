#!/usr/bin/env bash
# Lint addon folders against the WoW Forever client (interface 16001).
#
#   tools/forever-api/lint.sh addons/ObsoleteMats backports/Scrap ...
#
# 1. luacheck + forever std   -- does every global / C_* function / Enum exist in this client?
# 2. check_names.py           -- events, hooksecurefunc targets and _G lookups passed as strings
# 3. LuaLS + Ketho annotations -- argument counts and types (annotations describe retail, so
#                                existence checks are left to step 1)
#
# Needs luacheck and lua-language-server on PATH or in %LOCALAPPDATA%\Programs, and the
# cache from tools/forever-api/update.sh. Exit status is non-zero if any step reports.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
cache="${FOREVER_API_CACHE:-$HOME/.cache/wow-forever-api}"
programs="${LOCALAPPDATA:-}/Programs"

[ $# -gt 0 ] || { echo "usage: $0 <addon dir>..." >&2; exit 2; }
[ -f "$here/forever_std.lua" ] && [ -d "$cache/bir" ] || { echo "run tools/forever-api/update.sh first" >&2; exit 2; }

find_tool() { # <name> <fallback path>
	command -v "$1" 2>/dev/null || { [ -x "$2" ] && echo "$2"; } || { echo "$1 not found" >&2; exit 2; }
}
luacheck="$(find_tool luacheck "$programs/luacheck/luacheck.exe")"
luals="$(find_tool lua-language-server "$programs/lua-language-server/bin/lua-language-server.exe")"

cd "$root"
status=0

echo "== luacheck (Forever globals)"
"$luacheck" --std lua51+forever --no-color --codes --formatter plain "$@" || status=1

echo; echo "== names passed as strings"
python -I "$here/check_names.py" "$cache/bir/Resources/Events.lua" "$here/forever_std.lua" "$@" || status=1

echo; echo "== LuaLS (types and arguments)"
mixed() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
cfg="$cache/luarc.json"
cat > "$cfg" <<EOF
{
	"runtime.version": "Lua 5.1",
	"workspace.library": ["$(mixed "$cache/wow-api/Annotations/Core")"],
	"workspace.checkThirdParty": false,
	"workspace.ignoreDir": ["Libs"],
	"diagnostics.disable": ["undefined-global", "undefined-field", "lowercase-global", "inject-field", "duplicate-set-field"]
}
EOF
for dir in "$@"; do
	out="$cache/luals-check.json"
	rm -f "$out"
	"$luals" --check="$(mixed "$root/$dir")" --configpath="$(mixed "$cfg")" --checklevel=Warning \
		--check_format=json --check_out_path="$(mixed "$out")" >/dev/null 2>&1
	[ -f "$out" ] || continue
	python -I - "$out" "$root" <<'PY' || status=1
import json, sys
from pathlib import Path
from urllib.parse import unquote, urlparse
data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
if not isinstance(data, dict):  # a clean folder comes back as []
    sys.exit(0)
root = Path(sys.argv[2]).resolve()
n = 0
for uri, diags in sorted(data.items()):
    path = Path(unquote(urlparse(uri).path).lstrip("/")).resolve()
    try:
        path = path.relative_to(root)
    except ValueError:
        pass
    for d in sorted(diags, key=lambda d: d["range"]["start"]["line"]):
        s = d["range"]["start"]
        msg = d["message"].splitlines()[0]
        print(f"{path.as_posix()}:{s['line'] + 1}:{s['character'] + 1}: ({d.get('code')}) {msg}")
        n += 1
sys.exit(1 if n else 0)
PY
done

exit $status
