# Warmane Healer Mana

Tells your group when you, the healer, run out of mana, for the WotLK 3.3.5a client (made for Warmane).

- Sends `Healer Mana: I'm out of mana!` to the party or raid chat when your mana drops to the limit (10% by default)
- Only when you heal: the Dungeon Finder role decides, in other groups your talents
- At most one warning per delay (60 seconds by default), none while you are dead
- Quiet in battlegrounds and arenas

## Settings

`Interface -> AddOns -> Warmane AddOns -> Healer Mana`

- Inside and outside of instances separately
- Warning delay: 30 to 180 seconds
- Mana threshold: 5 to 25%
- Group sizes: 2, 3, 5, 10 and 25 players. A group counts as the smallest size it fits in, so 4 players use the setting for 5

## Commands

- `/whm on` and `/whm off` turn the AddOn on and off
- `/whm help` lists the commands
