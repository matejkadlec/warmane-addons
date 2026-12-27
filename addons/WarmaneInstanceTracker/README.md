# Warmane Instance Tracker

Tracks your dungeon runs and shows which dungeon levels you fastest, for the WotLK 3.3.5a client (made for Warmane).

- **Starts and ends by itself:** from the moment you enter a five player dungeon until its final boss dies. Bosses that die twice, final fights with two bosses and scripted endings of the Dungeon Finder are covered
- **After every run** the chat shows the time against your average and your best, the levels gained, XP, mobs killed and the runs until your next level. A short summary can go to the party chat
- **The table (`/wit`)** lists every character and dungeon with total runs, average and fastest time, levels per minute and levels per run. Search it, filter it by character or level range and sort it by any column
- **Export** as CSV text to copy into a spreadsheet
- A `/reload` in the middle of a run does no harm
- Dungeons you join in progress, or leave early, do not count

Dungeon names are matched on the English client.

## Settings

`Interface -> AddOns -> Warmane AddOns -> Instance Tracker`

- The current run: start, end, pause, continue and reset by hand
- Tracking and the party message on or off
- The table: characters, level range and size

## Commands

- `/wit` opens and closes the table
- `/wit on` and `/wit off` turn the tracking on and off
- `/wit help` lists the commands
