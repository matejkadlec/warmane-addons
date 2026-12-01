# Prompts for the next Claude Code session

Paste-ready prompts for continuing the WoW Forever work on another machine. Each one stands on
its own; a new session has none of the earlier conversation, so everything it needs is either in
the prompt or in the files it points to. Run them in order: 1 once per machine, then whichever
fits.

Background a session should know, in one paragraph: this repo is a fork of Warmane (3.3.5a)
addons. On branch `add-obsoletemats-and-scrap-backport`, ObsoleteMats also has a **WoW Forever**
build (interface 16001, codename Camelot), loaded through `addons/ObsoleteMats/ObsoleteMats_Camelot.toc`
from `addons/ObsoleteMats/Forever/`. Forever runs the modern retail API despite its 1.x version.
The research, the port status and the in-game checklist are in `docs/forever-port.md`; the rules
for those files are in the Forever exception at the top of `AGENTS.md`; the lint and test tooling
is in `tools/forever-api/`. As of this writing nothing in the Forever build has run in the real
client yet.

---

## 1. Set up this machine

```
I'm continuing work on the WoW Forever build of ObsoleteMats in this repo, on branch
add-obsoletemats-and-scrap-backport. Read AGENTS.md (the Forever exception near the top),
docs/forever-port.md and tools/forever-api/README.md first.

Then get the tooling working on this machine:
1. Check whether luacheck and lua-language-server are installed (PATH or
   %LOCALAPPDATA%\Programs\luacheck and %LOCALAPPDATA%\Programs\lua-language-server).
   If not, install luacheck.exe v1.2.0 from github.com/lunarmodules/luacheck releases and the
   win32-x64 zip of lua-language-server from github.com/LuaLS/lua-language-server releases
   into those folders. Tell me before downloading anything else.
2. Run tools/forever-api/update.sh. It caches Blizzard's Forever UI source and API dumps in
   ~/.cache/wow-forever-api (outside the repo on purpose: the tree is too deep for Windows path
   limits inside a nested checkout). Check the build it prints against the client's
   .build.info "Version" field in the World of Warcraft folder; if the client is newer, say so.
3. Prove the tooling works:
   - tools/forever-api/lint.sh tools/forever-api/selftest must report exactly 8 problems.
   - tools/forever-api/lint.sh addons/ObsoleteMats/Forever must be clean.
   - lua-language-server tools/forever-api/tests/obsoletemats_forever.lua must report 0 failed.
4. Find my WoW Forever install (default C:\Program Files (x86)\World of Warcraft\_forever_) and
   tell me whether addons/ObsoleteMats is installed in its Interface\AddOns and identical to the
   repo copy. Don't copy anything yet.

Report what passed, what didn't, and any differences from what the docs promise.
```

## 2. Test the port in the real game and fix what breaks

```
The WoW Forever build of ObsoleteMats has only been tested against a mocked API. I'm going to
test it in the real client and paste you what I see. Read AGENTS.md (Forever exception),
docs/forever-port.md (Status checklist and "Still to verify in game") and the files in
addons/ObsoleteMats/Forever/ first.

Rules while fixing:
- Only change ObsoleteMats_Camelot.toc and addons/ObsoleteMats/Forever/*. Never touch the
  3.3.5a files (ObsoleteMats.toc and the top-level .lua files); Recipes.lua is shared.
- Before using any API, confirm it exists in ~/.cache/wow-forever-api (bir/Resources dumps,
  wow-ui-source Blizzard source). Don't guess signatures.
- After every change: tools/forever-api/lint.sh addons/ObsoleteMats/Forever must be clean and
  the mocked test must pass. When a real-client bug slipped past the mock, add a test that
  would have caught it.
- Then copy addons/ObsoleteMats over my install's Interface\AddOns\ObsoleteMats and tell me
  whether /reload is enough or the game needs a full restart (any .toc change or added or
  removed file needs a full exit and relaunch: the client caches the addon list per process).

Walk me through the checklist in docs/forever-port.md one item at a time, starting with
/console scriptErrors 1 and /reload. When something fails, ask me for the exact error text or
the /obsolete output, then fix it. Update docs/forever-port.md as items get confirmed.
Don't commit until I say so.
```

## 3. Review the auction-house numbers after a few days of play

```
ObsoleteMats' Forever build records auction-house order books, demand and my own sales in the
account-wide SavedVariable ObsoleteMats_Market, and gives sell-chance and vendor-vs-auction
advice. The model and its known limits are in docs/forever-port.md under "Money features";
the code is addons/ObsoleteMats/Forever/Market.lua, Auction.lua and Advisor.lua.

I've now played for a few days, run /obsolete scan at the auction house on several visits and
posted some auctions. Read my saved data, read-only, from
<WoW Forever folder>\WTF\Account\<account>\SavedVariables\ObsoleteMats.lua (find it; don't
modify it) and tell me:
1. Which items have enough demand observations to be trusted, and which don't yet.
2. How the predicted sell chances compare with what actually happened to my own posts, by
   price band. Is the model optimistic, as the docs expect, and by how much?
3. Whether anything looks wrong in the data (for example demand spikes that are really
   cancellations, or sale mails not being matched).
Then propose concrete changes to the model or its defaults (the 5% cut, the deposit guesses,
the auction-vs-vendor margin), with the evidence for each. Don't change code until I agree.
If my server's auction house turns out to take a different cut, ask me how I checked.
```

## 4. If Questie disappears from the addon list again

```
On the WoW Forever client, Questie (with QuestieDB and QuestieTrace) is missing from the in-game
addon list, without any error. Known upstream cause: the client caches which TOC file each addon
uses for as long as the game runs, so updating Questie while the game is open (Questie switched
from Questie_Camelot.toc to Questie_Forever.toc in v12.11) hides it until a full restart. See
github.com/Questie/Questie issues 8400, 8569 and 8573.

Check, read-only first:
1. Whether Wow.exe has been running since before the Questie files were last modified
   (compare the process start time with the .toc file times in Interface\AddOns\Questie*).
2. That the installed folders contain Questie_Forever.toc, QuestieDB_Forever.toc and
   QuestieTrace-Forever.toc, and no _Camelot TOC.
3. That Questie's ## X-QuestieDB-Contract is within the range in QuestieDB's src/config.lua.
4. Whether Questie is enabled for the character in WTF\Account\...\AddOns.txt.
Tell me what you found and which of upstream's fixes applies (a full restart; reinstalling the
three folders with the game closed; or, rarely, deleting WTF\SavedVariables\Blizzard_AddOnList.lua
with the game closed). Ask before deleting anything.
```

## 5. Optional: a recipe table that matches Forever's world

```
ObsoleteMats ships a Wrath-era recipe table (addons/ObsoleteMats/Recipes.lua, generated by a
Tools/build_recipes.py that is not in this repo). WoW Forever's world is vanilla-era, so
recipes that don't exist there can keep a reagent marked "still wanted" longer than necessary
(see the note in addons/ObsoleteMats/Forever/Core.lua near Unpack). Investigate, without
changing anything yet:
1. Whether a vanilla-era recipe source with green/grey skill thresholds is available (for
   example data the installed Forever addons already carry, or a public dataset), and how
   reliable it is.
2. How a Forever-only table could load from ObsoleteMats_Camelot.toc without changing the
   table the 3.3.5a build uses.
3. How much it would change in practice: which common reagents the current table keeps
   "wanted" on Forever only because of recipes that don't exist there.
Report back with a recommendation and an estimate of the work.
```
