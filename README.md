# World of Warcraft — Forever addons

Personal / Forever (`Interface: 16001`) helpers. Drop each folder under:

`World of Warcraft\_forever_\Interface\AddOns\`

## Try Quest Route

Quest Route orders your active quests so nearby work comes first. These steps are for a friend testing it on WoW Forever.

You need the Forever client. Retail and the other Classic clients will not load these addons.

1. Download the zip: [worldofwarcraft main](https://github.com/danieljrobles/worldofwarcraft/archive/refs/heads/main.zip)
2. Unzip it. The folder is named `worldofwarcraft-main`.
3. Quit WoW.
4. Copy these two folders into the AddOns folder:
   - `worldofwarcraft-main/AddOns/BurroSkin`
   - `worldofwarcraft-main/AddOns/QuestRoute`
5. Install [Questie](https://www.curseforge.com/wow/addons/questie) and [QuestieDB](https://www.curseforge.com/wow/addons/questiedb) from CurseForge. Quest Route uses them for distances and objectives.
6. [TomTom](https://www.curseforge.com/wow/addons/tomtom) and [PathLab](https://www.curseforge.com/wow/addons/pathlab) from CurseForge are optional. TomTom adds the arrow. PathLab draws the path. Quest Route works without them.
7. On the character screen, open **AddOns** and enable **Burro Skin**, **Quest Route**, **Questie**, and **QuestieDB**.
8. Log in and type `/route`.

The AddOns folder:

- Mac: `/Applications/World of Warcraft/_forever_/Interface/AddOns/`
- Windows: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`

Each copied folder must contain its `.toc` file directly. `QuestRoute/QuestRoute/QuestRoute.toc` means the folder was nested one level too deep, and the game will not load it.

The first login can say it is waiting for Questie. That clears once Questie finishes loading. If `/route` does nothing, the addon did not load. Check that both Burro Skin and Quest Route are enabled.

More commands are in [AddOns/QuestRoute/README.md](AddOns/QuestRoute/README.md).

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
