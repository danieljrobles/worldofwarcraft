# World of Warcraft — Forever addons

Personal / Forever (`Interface: 16001`) helpers. Drop each folder under:

`World of Warcraft\_forever_\Interface\AddOns\`

## AddOns

| Folder | What it does |
| --- | --- |
| **QuestRoute** | Quest order for Forever — clusters, flight hubs, Hard/Skip, priority promote, TomTom arrow, details panel, loot stack totals (optional). Requires Questie (+ QuestieDB); TomTom optional. `/route` |
| **ShadowGuide** | Shadow Priest leveling companion — talent path, ding toast, rotation/mana tips. `/sg` |
| **BetterChatLog** | Correlates “No player named…” spam with the addon that whispered that name. `/bcl` |
| **Sparklines** | Rolling charts. Starts with your DPS from the damage meter. `/sparklines` |

## Install

1. Copy `AddOns/QuestRoute`, `AddOns/ShadowGuide`, `AddOns/BetterChatLog`, and/or `AddOns/Sparklines` into `_forever_\Interface\AddOns\`.
2. Character select → **AddOns** → enable.
3. `/reload` in-game.

## Notes

- **QuestRoute** optional deps: Questie, QuestieDB, TomTom, AllTheThings.
- Loot stack totals live inside QuestRoute (**Options** gear → *Loot stack totals*), off by default.
- Standalone `LootStackTotal` was retired in favor of that option.
