# Quest Route

Quest pathing helper for **WoW Forever** (Classic-era client). Orders your active quests so you finish nearby work before bouncing to town, prefers objective clusters, and can set a TomTom arrow on the next stop.

## About

Quest Route is by Burro, for the Forever client.

Source: https://github.com/danieljrobles/worldofwarcraft

## Requirements

Install these alongside Quest Route.

- **Questie** — distances, objectives, and the route. https://www.curseforge.com/wow/addons/questie
- **QuestieDB** — the database Questie reads. Install it with Questie. https://www.curseforge.com/wow/addons/questiedb
- **TomTom** — the arrow. The list still works without it. https://www.curseforge.com/wow/addons/tomtom
- **All The Things** — item names the client has not seen yet. https://www.curseforge.com/wow/addons/all-the-things

## Install

1. Close WoW.
2. Copy the `QuestRoute` folder into:
   `World of Warcraft\_forever_\Interface\AddOns\`
3. Enable **Quest Route** on the character select AddOns list.
4. Log in and type `/route`.

## Usage

| Action | How |
|--------|-----|
| Open / refresh route | `/route` |
| Pin arrow to a row | Right-click the row (or `/route go 2`) |
| Clear pin → auto #1 | Right-click again, or **Auto** |
| Too hard / skip | **H** / **S** columns (Hard offers Abandon or Hide) |
| Quest details | Click a row |
| Flight points | Open any flight master map once — new FPs are learned quietly |

Slash help: `/route help`

## Notes

- First login may say “waiting for Questie” until Questie finishes loading.
- Flight estimates improve after you talk to flight masters (SavedVariables remembers them).
- Default is UI-only chat; `/route chat on` also prints the list to chat.

## Version

1.8.32

## Options

Gear on the route window → **Route** (columns / pathing), **Extras** (opt-in; off by default), **About**.

Extras today: loot stack totals, rep standing in chat (`/route rep`), map level-range outlines (`/route levels`), junk vendor value on bags (`/route junk`), fishing skill on map (`/route fishing`), auction create/sold chat (`/route auction`).
