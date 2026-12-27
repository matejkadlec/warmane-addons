# WOTLK AddOns

AddOns for **Wrath of the Lich King 3.3.5a** (Interface 30300). This is the original client of 2010: neither Retail nor Wrath Classic (3.4.x).

| Path | What it holds |
| ---- | ------------- |
| `addons/` | First-party AddOns, each standalone and released on its own |
| `backports/` | Third-party AddOns fixed for 3.3.5a, with their own rules (below) |
| `shared/` | The originals of the files several first-party AddOns share |
| `3.3.5-interface-files/` | Blizzard's interface code of the client: the reference for the API. Never change it |
| `tests/` | Checks that run without the game |
| `docs/` | API notes and the [release guide](docs/releasing.md) |

## Rules that matter most

- **API:** use only what exists in 3.3.5a. Search `3.3.5-interface-files/` before you call a function: when Blizzard's own code calls it, it exists and you see its arguments. When it is not there, look into other 3.3.5a AddOns (for example https://github.com/widxwer/Questie) or WotLK-era documentation. Still unsure: say so, never guess. Wowhead shows 3.4.3 and can differ
- Every global an AddOn reads is listed in `.luacheckrc`. Adding a name there means you have verified it
- **Patterns:** follow FrameXML and the other AddOns of this repository. Simple code over abstractions
- **Trust your own code:** check what comes from the game or from saved variables, not whether your own functions exist. `type(x) == "function"` around an API of 3.3.5a is noise
- **Globals:** an AddOn creates none, except its saved variables, its slash command and named frames. All of them carry the AddOn's name or shortname
- One line comments that say why, not what

## Every change

1. Run `tests/run.sh`: syntax (Lua 5.1), luacheck, the copies of `shared/`, the Lua tests and the release script. It needs `lua5.1`, `python3` and, for luacheck, `luarocks install luacheck`
2. A fixed bug gets a test that fails without the fix. `tests/lib/wow.lua` stands in for the client: extend it when a test needs more API
3. A changed AddOn gets a new `## Version:` in its `.toc` and a section in its `CHANGELOG.md`, written for players (the pre-commit hook checks the version; switch it on with `git config core.hooksPath .githooks`)
4. Update the AddOn's `README.md` when players notice the change (it is also the description on CurseForge), the root `README.md` and the table below when an AddOn is added, renamed or removed
5. Sync into the game with `scripts/sync-addons.sh` (needs `.env.sync-addons`, see `.env.sync-addons.example`) and end your answer with what changed and, in bold, whether the player needs `/reload` or a **restart of the game** (a changed `.toc`, a new or removed file). When the sync is not possible, say so

The tests know the game only as far as `wow.lua` does. Say what still has to be tried in the game.

## AddOns

| AddOn | Shortname | Command | What it does |
| ----- | --------- | ------- | ------------ |
| WOTLKInstanceTracker | WIT | `/wit` | Tracks dungeon runs, table with statistics and CSV export |
| WOTLKWGReminder | WWR | `/wwr` | Reminders of the Wintergrasp battle, level 80 only |
| WOTLKChatCopy | WCC | `/wcc` | Copies chat messages by a click |
| WOTLKTrackingAid | WTA | `/wta` | Switches the Hunter's tracking to the type of the target |
| WOTLKHealerMana | WHM | `/whm` | Warns the group when its healer is low on mana |
| WOTLKHealerProtection | WHP | `/whp` | Warns the group when its healer has aggro |
| WOTLKNotAway | WNA | `/wna` | Clears the Away status automatically |

- **Files:** small AddOns have one main file; logic without game API and larger parts get files of their own (`MessageLinks.lua`, `Aggro.lua`, the folders of WOTLKInstanceTracker)
- **Shared code:** edit `shared/*.lua`, then run `scripts/copy-shared.sh`; never edit a copy in an AddOn. An AddOn uses a shared file when its `.toc` lists it
- **License:** All Rights Reserved ([`LICENSE`](LICENSE)); every first-party `.toc` says so in `## X-License:`. Take no code from elsewhere without a license that allows it
- **Saved variables:** never rename one, or an AddOn's folder, after its first release: the game finds the player's data by both names

### Chat messages

`shared.CreateChat("WCC")` makes them: orange `[WCC]`, yellow text, orange values; errors are red and start with "Failed to". After loading an AddOn prints `{FullName} loaded`, or nothing when the character cannot use it.

### Slash commands

`shared.RegisterSlashCommand` makes them: the shortname in lower case with only `on`, `off` and `help`. Everything else belongs into the settings. The bare command shows the help, except `/wit` (the table) and `/wwr` (the next battle). `on` and `off` work without a reload.

### Settings

`shared.CreateOptionsPanel` puts one panel per AddOn under `Interface -> AddOns -> WOTLK AddOns`, named without "WOTLK". A click on the category opens the Instance Tracker.

## Backports

| AddOn | Command | Notes |
| ----- | ------- | ----- |
| MBB (MinimapButtonBag) | `/mmbb`, `/minimapbuttonbag` | Collects the minimap buttons, keeps its position per character |

- Fix only what 3.3.5a needs, and bugs. Name, folder, commands, chat style and behavior stay the original's
- No first-party rule on names, commands, chat or `shared/` applies here, and no first-party AddOn depends on a backport
- The `.toc` names the original author, `## Author: Original Author (backported by Matej Kadlec)`, and `## X-Repository: https://github.com/matejkadlec/wotlk-addons`
- They are never released on CurseForge from here

## Releases

A pushed tag `<AddOnFolder>-v<version>` goes to every player ([docs/releasing.md](docs/releasing.md)). Never push one, or start anything that uploads, without the maintainer asking for that release.
