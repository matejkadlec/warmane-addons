#!/usr/bin/env bash
# Fetch (or refresh) the WoW Forever API sources and regenerate forever_std.lua.
# Re-run after a client patch. Sources are cached outside the repo (Blizzard's UI
# tree is deep enough to break Windows path limits inside a nested checkout).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
cache="${FOREVER_API_CACHE:-$HOME/.cache/wow-forever-api}"
mkdir -p "$cache"

fetch() { # <repo> <dir>
	local dir="$cache/$2"
	if [ -d "$dir/.git" ]; then
		git -C "$dir" -c core.longpaths=true fetch -q --depth 1 origin forever
		git -C "$dir" -c core.longpaths=true reset -q --hard FETCH_HEAD
	else
		git -c core.longpaths=true clone -q --depth 1 -b forever "https://github.com/$1.git" "$dir"
		git -C "$dir" config core.longpaths true
	fi
	echo "$1@forever: $(git -C "$dir" log -1 --format='%cs %s')"
}

fetch Ketho/BlizzardInterfaceResources bir
fetch Gethe/wow-ui-source wow-ui-source

# LuaLS type annotations (signatures, widget methods). They describe retail, so
# lint.sh leaves "does this exist" to luacheck and uses LuaLS for types only.
ann="$cache/wow-api"
if [ -d "$ann/.git" ]; then
	git -C "$ann" -c core.longpaths=true pull -q --depth 1
else
	git -c core.longpaths=true clone -q --depth 1 --filter=blob:none --sparse https://github.com/Ketho/vscode-wow-api.git "$ann"
	git -C "$ann" config core.longpaths true
	git -C "$ann" sparse-checkout set Annotations
fi
echo "Ketho/vscode-wow-api: $(git -C "$ann" log -1 --format='%cs %h')"

python -I "$here/gen_std.py" "$cache/bir" "$cache/wow-ui-source" "$here/forever_std.lua"
