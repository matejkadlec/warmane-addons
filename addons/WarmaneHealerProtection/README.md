# Warmane Healer Protection

Tells your group when enemies attack you, the healer, for the WotLK 3.3.5a client (made for Warmane).

- Sends `Healer Protection: I have aggro!` to the party or raid chat
- Counts the enemies that are really on you: those your group has targeted, and those that just hit you
- One boss is enough for a warning, normal enemies need three (one outside of instances). Both numbers are settings
- A boss that only casts a spell at you does not count
- Only when you heal: the Dungeon Finder role decides, in other groups your talents
- Quiet in battlegrounds and arenas

## Settings

`Interface -> AddOns -> Warmane AddOns -> Healer Protection`

- Inside and outside of instances separately, each with its own
  - warning delay: 5 to 120 seconds
  - number of normal enemies: 1, 2, 3, 5 or 10
  - number of bosses: 1, 2 or 3
- Group sizes: 2, 3, 5, 10 and 25 players. A group counts as the smallest size it fits in, so 4 players use the setting for 5

## Commands

- `/whp on` and `/whp off` turn the AddOn on and off
- `/whp help` lists the commands
