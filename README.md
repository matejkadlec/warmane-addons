# Warmane AddOns Collection

![Language](https://img.shields.io/badge/language-Lua-2C2D72.svg)
![WoW Version](https://img.shields.io/badge/WoW-3.3.5a-blue.svg)
![License](https://img.shields.io/badge/license-MIT-green.svg)
![Status](https://img.shields.io/badge/status-active-brightgreen.svg)

Collection of custom World of Warcraft AddOns specifically developed for Warmane's WotLK (3.3.5a) servers.

A big thanks goes to the owner of [`3.3.5-interface-files`](https://github.com/wowgaming/3.3.5-interface-files) GitHub repository, which I'm using a lot during the development.

## 📦 AddOns

| AddOn | Command | What it does |
| ----- | ------- | ------------ |
| [Instance Tracker](addons/WarmaneInstanceTracker/README.md) | `/wit` | Tracks your dungeon runs and shows which dungeon levels you fastest |
| [WG Reminder](addons/WarmaneWGReminder/README.md) | `/wwr` | Reminds you of the next battle for Wintergrasp (level 80) |
| [Chat Copy](addons/WarmaneChatCopy/README.md) | `/wcc` | Copies any chat message with one click |
| [Tracking Aid](addons/WarmaneTrackingAid/README.md) | `/wta` | Switches the tracking of your Hunter to the type of your target |
| [Healer Mana](addons/WarmaneHealerMana/README.md) | `/whm` | Tells your group when you, the healer, run out of mana |
| [Healer Protection](addons/WarmaneHealerProtection/README.md) | `/whp` | Tells your group when enemies attack you, the healer |
| [Not Away](addons/WarmaneNotAway/README.md) | `/wna` | Clears your `<Away>` status as soon as you are active again |

Every AddOn is standalone: install only the ones you want. `/command on`, `off` and `help` work in all of them, the settings are under `Interface -> AddOns -> Warmane AddOns`.

### 🧩 Backported AddOns

Third-party AddOns fixed for the 3.3.5a client. They belong to their authors.

- **MBB (MinimapButtonBag)** by Tunhadil collects the minimap buttons into one pop-out menu. Fixed for this client: it keeps its position per character

## 📸 Screenshots

![Instance Tracker](screenshots/instance-tracker-demo.png)

_Instance Tracker: a table of your dungeon runs to search, filter, sort and export_

![WG Reminder](screenshots/wg-reminder-demo.png)

_WG Reminder: never miss a battle for Wintergrasp again_

![Chat Copy](screenshots/chat-copy-demo.png)

_Chat Copy: the window with the copied messages_

![Tracking Aid](screenshots/tracking-aid-demo.png)

_Tracking Aid: reacting to the enemies in PvP_

![Not Away](screenshots/not-away-demo.png)

_Not Away: no more `<Away>` above your name while you play_

## ⚙️ Installation

1. Download the AddOn's zip from the [releases](https://github.com/matejkadlec/warmane-addons/releases), or this repository as a zip
2. Extract the AddOn folders (from the repository: the folders inside `addons/` and `backports/`) into `World of Warcraft 3.3.5a/Interface/AddOns`
3. Keep the folder names as they are
4. Restart the game if it was running

## 💡 Feedback

- If you encounter a bug or have a feature request for existing AddOn, open a GitHub issue
- If you have an AddOn idea, you can email me on `info@matejkadlec.cz`
  - If I'll find it interesting, there's a good chance I will create it for you for a voluntary donation
  - If I don't find it interesting, I can still do it for a fixed price (I can provide an invoice)
- Feel free to use any of my AddOns in your project, a link back to this repository is appreciated

## 🤝 Contributing

Pull requests are welcome.

- Read [AGENTS.md](AGENTS.md) first: it holds the rules for the code, versions and changelogs, for people and AI agents alike
- `tests/run.sh` must pass (`sudo apt install lua5.1 python3 luarocks`, then `luarocks install luacheck`)
- PascalCase for functions, camelCase for variables
- A new AddOn is named `Warmane{Name}`, stands alone and has a `README.md`, a `CHANGELOG.md` and these lines in its `.toc`:

  ```ini
  ## X-License: MIT
  ## X-Repository: https://github.com/matejkadlec/warmane-addons
  ```

### 🔄️ Development Sync

If you are developing the AddOns, you can sync the `addons/` and `backports/` directories into your WoW client with the helper script:

1. Copy `.env.sync-addons.example` to `.env.sync-addons`
2. Set `SYNC_ADDONS_DEST_DIR` to the absolute path of your `Interface/AddOns` folder
3. Decide whether `SYNC_ADDONS_AUTO_INSTALL_RSYNC` should be `true` or `false`
   - Set it to `true` if you want the script to try installing `rsync` automatically with `apt-get`
   - Set it to `false` if you prefer the script to skip installation attempts and use `cp` fallback when needed
4. Run `./scripts/sync-addons.sh`

Optional variables:

- `SYNC_ADDONS_SOURCE_DIR` if your source `addons/` directory lives somewhere else
- `SYNC_ADDONS_RSYNC_BIN` if you want to point to a specific `rsync` binary

The real `.env.sync-addons` file is ignored by Git, while `.env.sync-addons.example` stays in the repository as the shared template.

---

Made with ❤️ for the Warmane community
