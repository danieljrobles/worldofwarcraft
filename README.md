# World of Warcraft — Forever addons

Personal / Forever (`Interface: 16001`) helpers. Drop each folder under:

`World of Warcraft\_forever_\Interface\AddOns\`

## AddOns

| Folder | What it does |
| --- | --- |
| **QuestRoute** | Quest order for Forever — clusters, flight hubs, Hard/Skip, priority promote, TomTom arrow, details panel, loot stack totals (optional). Requires Questie (+ QuestieDB); TomTom optional. `/route` |
| **ShadowGuide** | Shadow Priest leveling companion — talent path, ding toast, rotation/mana tips. `/sg` |
| **BetterChatLog** | Correlates “No player named…” spam with the addon that whispered that name. `/bcl` |
| **Sparklines** | Rolling charts for DPS, damage taken, self-healing, gold, XP, and speed. `/sparklines` |
| **BurroSkin** | Shared window style. Required by the windowed addons. |
| **LootValue** | One combined tooltip with creature drops, vendor and auction value, and lines from other addons. `/lootvalue` |
| **GearBetter** | Marks bag upgrades and the quest reward to pick. `/gb` |
| **BagOrganizer** | Files bag items by region, reputation, and what can leave the bags. `/organize` |
| **BagColor** | Keeps bag icons in color when the locked flag cannot be read. |
| **ResourceTracker** | Region items, profession nodes, and cloth. `/resources` |
| **Pivot** | Sortable table over All The Things, with a search for nearby vendors that sell an item. `/pivot` |
| **XpBar** | Experience bar with rested XP, rate, and time to level. `/xpbar` |
| **Irritants** | A list of irritating players, marked in chat and on mouseover. `/irritants` |
| **LootStackTotal** | Older standalone loot totals. The same feature is in QuestRoute. `/loottotal` |

## Install

1. Copy `AddOns/BurroSkin` and any other folders you want into `_forever_\Interface\AddOns\`.
2. Character select → **AddOns** → enable.
3. `/reload` in-game.

## Notes

- **QuestRoute** optional deps: Questie, QuestieDB, TomTom, AllTheThings.
- Loot stack totals live inside QuestRoute (**Options** gear → *Loot stack totals*), off by default.
- Standalone `LootStackTotal` is kept here for characters that still run it.
- AI agents working on this repo: start with `CLAUDE.md` or `.cursor/rules/`.
