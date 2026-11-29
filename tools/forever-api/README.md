# WoW Forever API lint

Checks addon code against the **WoW Forever** client (product `wowf`, interface `16001`,
Blizzard codename *Camelot*). Forever reports a 1.x version but runs the modern retail
codebase: `C_TradeSkillUI`, `C_Container`, `C_Item`, the Dragonflight-style Professions UI
and the tabbed bank. None of the 3.3.5a trade-skill or container globals exist there.

## Setup (once, and after every client patch)

Install [luacheck](https://github.com/lunarmodules/luacheck/releases) (`luacheck.exe`) and
[lua-language-server](https://github.com/LuaLS/lua-language-server/releases), either on `PATH`
or in `%LOCALAPPDATA%\Programs\luacheck\` and `%LOCALAPPDATA%\Programs\lua-language-server\`.
Then run:

```sh
tools/forever-api/update.sh
```

This clones the `forever` branches of
[Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source) (Blizzard's UI code for the
exact client build) and [Ketho/BlizzardInterfaceResources](https://github.com/Ketho/BlizzardInterfaceResources)
(in-game dumps of every global, event and enum), plus
[Ketho/vscode-wow-api](https://github.com/Ketho/vscode-wow-api) annotations. They go into
`~/.cache/wow-forever-api` (override with `FOREVER_API_CACHE`); Blizzard's tree is too deep to
live inside a nested checkout on Windows. It then generates `forever_std.lua`, which is
git-ignored. Check that the printed build matches the client's `.build.info`.

## Lint

```sh
tools/forever-api/lint.sh addons/ObsoleteMats backports/Scrap
```

| Step | Tool | Catches |
|---|---|---|
| 1 | luacheck + `forever_std.lua` | Globals, `C_*` functions and `Enum` values the client does not have (W113, W143). `C_*` and `Enum` are strict. |
| 2 | `check_names.py` | Names passed as strings: `RegisterEvent("…")` (E001), event-named handlers (E002), `hooksecurefunc("…")` (E003), `_G["…"]` (E004). |
| 3 | LuaLS + Ketho annotations | Wrong argument counts and types, nil checks. The annotations describe retail, so existence is left to step 1. |

`tools/forever-api/selftest/Probe.lua` holds valid Forever code, which must stay silent, and
one planted mistake per check. Running `lint.sh tools/forever-api/selftest` must report exactly 8
problems.

Most of this repo still targets 3.3.5a, so the `forever` std is opt-in. Plain `luacheck`
uses only `lua51`.
