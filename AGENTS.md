# Warmane Addons

## Context

- This project contains multiple WoW addons for **Wrath of the Lich King 3.3.5a**
- Target server: **Warmane**
- This is a **strict 3.3.5a environment** (NOT retail, NOT classic 3.4.x)
- First-party AddOns live in `addons/`; third-party backported AddOns live in `backports/`

### Exception: WoW Forever build of ObsoleteMats

- `addons/ObsoleteMats/ObsoleteMats_Camelot.toc` and everything under `addons/ObsoleteMats/Forever/` target **WoW Forever** (interface 16001, codename Camelot). Forever runs the **modern retail API** (`C_TradeSkillUI`, `C_Container`, `C_Item`) despite its 1.x version number.
- The 3.3.5a rules in this file do NOT apply there. Inverted: there the 3.3.5a API does not exist.
- Source of truth for those files: the Forever API cache from `tools/forever-api/update.sh` (Blizzard UI source and in-game dumps for the exact client build), not `3.3.5-interface-files/`. `docs/forever-port.md` records the API mapping and what is still unverified in game.
- After changing them, run both of these, and both must pass:
  - `tools/forever-api/lint.sh addons/ObsoleteMats/Forever`
  - `lua-language-server tools/forever-api/tests/obsoletemats_forever.lua` (the LuaLS binary runs plain Lua scripts)
- `Recipes.lua` is shared by both builds. The 3.3.5a `ObsoleteMats.toc` and its files stay untouched by Forever work.
- The money advice lives in `Forever/Market.lua` (prices, deposit, order books, demand, sell chance, verdicts), `Forever/Auction.lua` (book capture, `/obsolete scan`, post and mail tracking) and `Forever/Advisor.lua` (`/obsolete profit|level|process|market`, tooltip lines).
  - Its data is the account-wide SavedVariable `ObsoleteMats_Market`, keyed by realm and faction.
  - Recipe records gain `id`, `made`, `parts`, `ups` and `grey`. Never rename the pinned `rank`, `makes` and `eats` fields.

---

## Core Rules (VERY IMPORTANT)

- ALWAYS prefer functions from: `3.3.5-interface-files/`
- Treat this folder as the **primary source of truth**
- IMPORTANT: Keep this file and `README.md` updated when AddOns are added, removed, renamed, backported, or when user-facing behavior, slash commands, installation/sync behavior, screenshots, or documentation-relevant details change

## Communication Rules

- When making code or file changes, summarize the changes you did at the end of the response
  - Only mention core/bigger changes (for smaller changes overall, mention the small change)
  - Do not include a summary when only answering a question and making no changes to any files
    (but if even one change was done to ANY file, then include it)
- After changing any AddOn files inside `addons/` or `backports/`, run `scripts/sync-addons.sh` before replying to the user
  - The script loads developer-specific paths from `.env.sync-addons`
  - The template file `.env.sync-addons.example` shows the required variables
  - The script syncs each top-level AddOn folder in `addons/` and `backports/` that contains a `.toc` file, including all nested files and subfolders inside it
- After syncing changed addon files, tell the user what was updated and whether `/reload` or a full restart is needed
  - If sync succeeds: "I updated {AddOn Name} for you. Please {run "/reload"}/{restart the game} for these changes to take effect in-game."
  - If sync fails or is unavailable: explain that the sync did not complete and tell the user to update the AddOn manually
  - Use **restart the game** when a `.toc` file changed or Lua files were added/removed
  - Use **run "/reload"** only for changes where a UI reload is enough
  - Whole message bold

### Interpretation Rules

- If a function is present there → it **exists and is valid**
- If a function is NOT present there → assume:
  - it does NOT exist in 3.3.5a
  - OR is implemented differently

- Do NOT use modern (retail / classic 3.4+) API unless explicitly confirmed compatible
  - You are allowed to break this rule if you run out of all other options

---

## Allowed Sources (priority order)

1. `3.3.5-interface-files/` (PRIMARY, most reliable)
2. Existing 3.3.5a addons (pattern reference)
3. Trusted WotLK-era documentation
4. https://www.wowhead.com/wotlk (LOW priority, may differ - 3.4.3)

---

## Coding Rules

- Prefer **existing patterns** from FrameXML over inventing new solutions
- Reuse Blizzard-style structures (frames, events, handlers)
- Avoid unnecessary abstractions
- Split large addon main files into folders/modules when adding a substantial subsystem, but avoid tiny one-off files
- Keep code simple and compatible with Lua used in 3.3.5a
- Add simple yet descriptive one line comments to the code

---

## Current AddOn Inventory

### First-Party AddOns (`addons/`)

| AddOn | Shortname | Slash command | Notes |
| ----- | --------- | ------------- | ----- |
| WarmaneInstanceTracker | WIT | `/wit` | Instance run tracking, dungeon name alias normalization, level-normalized stats table, Interface Options config, manual tracking, debug tools |
| WarmaneWGReminder | WWR | `/wwr` | Wintergrasp timing reminders; level 80 only |
| WarmaneChatCopy | WCC | `/wcc` | Click chat messages/channel names to copy text |
| WarmaneTrackingAid | WTA | `/wta` | Hunter tracking switcher; Hunters only |
| WarmaneHealerMana | WHM | `/whm` | Healer low-mana group warning inside instances or while grouped outside; manual role fallback; delayed first shout after enabling |
| WarmaneHealerProtection | WHP | `/whp` | Healer aggro group warning inside instances or while grouped outside; manual role fallback; direct-attack aggro fallback; configurable boss/non-boss aggro thresholds |
| WarmaneNotAway | WNA | `/wna` | Automatically re-enables/uses Blizzard AFK auto-clear |

### Backported AddOns (`backports/`)

| AddOn | Slash command | Notes |
| ----- | ------------- | ----- |
| MBB (MinimapButtonBag) | `/mmbb`, `/minimapbuttonbag` | Third-party minimap button bag, backported for Warmane/3.3.5a; persists button position per character |

---

## Backported AddOn Rules

- Treat `backports/` as separate from first-party `addons/`
- Backported AddOns are third-party AddOns being fixed for Warmane/3.3.5a compatibility
- Keep fixes conservative and focused on compatibility, bug fixes, and robustness
- Preserve the original AddOn name, folder name, slash commands, chat style, and user-facing behavior unless a bug requires changing them
- Do not apply first-party Warmane AddOn naming, shortname, slash command, or chat formatting rules to `backports/` unless the backported AddOn already follows them
- Do not move backported AddOns into `addons/` or make first-party AddOns depend on them
- When adding or updating a backported AddOn `.toc`, keep original attribution and mark the backport:
  - `## Author: Original Author (backported by Matej Kadlec)`
  - `## X-Repository: https://github.com/matejkadlec/warmane-addons`
- Document each maintained backported AddOn in the README under `Backported AddOns`

---

## WoW Chat Message Rules

- These rules apply to first-party Warmane AddOns in `addons/`
- Backported AddOns in `backports/` keep their original chat/message style unless intentionally fixed
- All addon chat messages use a `[SHORTNAME]` prefix
- Prefix `[SHORTNAME]` is **all orange** (`|cFFFF8000`)
  - Format: `|cFFFF8000[PREFIX]`
- Regular message text: **yellow** (`|cFFFFFF00`)
- Important values (instance names, creature types, numbers): **orange** (`|cFFFF8000`)
- Error text: **red** (`|cFFFF0000`) with same orange prefix
- Loading messages use: `FormatMessage("PREFIX", "AddonFullName loaded")`

---

## Interface Options Rules

- First-party AddOns with settings register under `Interface -> AddOns -> Warmane AddOns`
- Use one child panel per AddOn with the short display name, for example `Instance Tracker`, `Chat Copy`, or `Healer Mana`
- Clicking the shared `Warmane AddOns` parent should open the default child panel, currently `Instance Tracker`

---

## Slash Command Rules

- These rules apply to first-party Warmane AddOns in `addons/` that expose slash commands
- Backported AddOns in `backports/` keep their original slash commands and parser behavior unless the user asks to normalize them
- Register using Blizzard pattern: `SLASH_NAME1 = "/cmd"` + `SlashCmdList["NAME"]`
- Command name is the AddOn shortname in lowercase (e.g. `/wwr`, `/wit`, `/whm`)
- Typing `/cmd` with no arguments shows help (list of available subcommands)
  - Exception: `/wit` with no arguments opens or closes the stats table; `/wit help` shows help
  - Exception: `/wwr` with no arguments prints when the next Wintergrasp battle starts
- `help` subcommand also shows the same help output
- All first-party slash commands include `on` and `off` subcommands that enable/disable the AddOn without requiring a UI reload
- First-party slash commands should stay intentionally small: bare `/cmd`, `/cmd on`, `/cmd off`, and `/cmd help`
- Detailed settings belong in Interface Options, not slash subcommands
- In help output, `on` and `off` are listed immediately after the bare `/cmd` entry
- Help format: one line per subcommand, indented with two spaces:
  - `  |cFFFF8000/cmd subcommand |cFFFFFF00- Description of the subcommand|r`
- Unknown subcommand → error: `"find subcommand 'X'. Use /cmd help to see available commands"`
- Wrong argument count → error: `"execute command. Wrong number of arguments for 'X' (expected N)"`
- Error messages use `FormatErrorMessage` (orange prefix, red body)
- Input is trimmed and lowercased before command lookup; preserve raw argument text where case or spacing matters, such as quoted instance names
- Define subcommands in a `SUBCOMMANDS` table with `handler` and `args` fields
- Current first-party slash commands:
  - `/wit`: bare command opens/closes stats table; `on`, `off`, `help`
  - `/wwr`: bare command prints when the next Wintergrasp battle starts; `on`, `off`, `help`
  - `/wcc`: bare command behaves like `help`; `on`, `off`, `help`
  - `/wta`: bare command behaves like `help`; `on`, `off`, `help`
  - `/whm`: bare command behaves like `help`; `on`, `off`, `help`
  - `/whp`: bare command behaves like `help`; `on`, `off`, `help`
  - `/wna`: bare command behaves like `help`; `on`, `off`, `help`

---

## API Safety Rules

- NEVER hallucinate API functions
- NEVER assume retail API exists
- If unsure:
  - search in `3.3.5-interface-files/`
  - search in https://github.com/widxwer/Questie
  - if not found → say it's unsupported

---

## Development Workflow

When implementing features:

1. Search for similar implementation in `3.3.5-interface-files/`
2. Reuse structure/pattern
3. Adapt minimally
4. Keep compatibility over elegance
5. Update `AGENTS.md` and `README.md` in the same change when the work changes AddOn inventory, commands, setup/sync behavior, or documented user-facing behavior

---

## External Sources

- https://github.com/widxwer/Questie
- https://www.wowhead.com/wotlk
- https://wowpedia.fandom.com/wiki/
- https://us.forums.blizzard.com/en/wow/
