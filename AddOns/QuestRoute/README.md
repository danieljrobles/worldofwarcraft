# Quest Route

Quest pathing helper for **WoW Forever** (Classic-era client). Orders your active quests so you finish nearby work before bouncing to town, prefers objective clusters, and can set a TomTom arrow on the next stop.

## About

Quest Route is by Burro, for the Forever client.

Source: https://github.com/danieljrobles/worldofwarcraft

## Requirements

Install these alongside Quest Route.

- **Burro Skin** — required. It draws the window. It is the `BurroSkin` folder in this repo.
- **Questie** — distances, objectives, and the route. https://www.curseforge.com/wow/addons/questie
- **QuestieDB** — the database Questie reads. Install it with Questie. https://www.curseforge.com/wow/addons/questiedb
- **TomTom** — the arrow. The list still works without it. https://www.curseforge.com/wow/addons/tomtom
- **All The Things** — item names the client has not seen yet. https://www.curseforge.com/wow/addons/all-the-things

## Install

A zip of this repo is at https://github.com/danieljrobles/worldofwarcraft/archive/refs/heads/main.zip

1. Close WoW.
2. Copy the `BurroSkin` and `QuestRoute` folders into the AddOns folder:
   - Mac: `/Applications/World of Warcraft/_forever_/Interface/AddOns/`
   - Windows: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`
3. Enable **Burro Skin** and **Quest Route** on the character select AddOns list.
4. Log in and type `/route`.

Each folder must contain its `.toc` file directly. A folder nested inside another folder of the same name will not load.

## Usage

| Action | How |
|--------|-----|
| Open / refresh route | `/route` |
| Pin arrow to a row | Right-click the row (or `/route go 2`) |
| Clear pin → auto #1 | Right-click again, or **Auto** |
| Too hard / skip | **H** / **S** columns (Hard offers Abandon or Hide) |
| Quest details | Click a row |
| Minimize | **−** left of the gear. One row: the top quest and its columns. Drag the grip beside **x** to move it. **+** restores the list |
| Flight points | Open any flight master map once — new FPs are learned quietly |

Slash help: `/route help`

## Notes

- First login may say “waiting for Questie” until Questie finishes loading.
- Flight estimates improve after you talk to flight masters (SavedVariables remembers them).
- Default is UI-only chat; `/route chat on` also prints the list to chat.
- If login chat never mentions Quest Route, the addon did not load. Read `Logs/FrameXML.log` and `Logs/General.log`. A red error in chat is not guaranteed.

## Version

1.9.10

## Options

Gear on the route window → **Route** (columns / pathing), **Extras**, **About**.

Extras: loot stack totals, rep standing in chat (`/route rep`), map level-range outlines (`/route levels`), junk vendor value on bags (`/route junk`), fishing skill on map (`/route fishing`), auction create/sold chat (`/route auction`). Auction chat turns on the first time the new code loads. The others stay off until checked.

## Editing

WoW Forever runs Lua 5.1. `Core.lua` is one chunk, and that chunk is at the **200 local** cap. This has already stopped the addon from loading twice: the client rejects the file, login chat stays silent, and `Logs/FrameXML.log` says `main function has more than 200 local variables`.

- Do not add `local`, `local function`, or another name on a `local a, b` line at file scope in `Core.lua`.
- Put a new helper inside an existing function, or hang it on a frame (`f.DoThing = function`). Locals inside functions do not count.
- `local function Foo` is nil until that line runs. A later `local Foo` makes earlier calls in the same chunk see nil.
- Lua 5.1 has no `continue`, no `//`, and no `goto`.
- There is one TOC, `QuestRoute.toc`, `## Interface: 16001`. Do not add a second TOC. A new file on the TOC list needs a full client restart. Any other Lua edit needs `/reload`.
- `WTF/.../AddOns.txt` stays CRLF, with no blank line. A new addon left out of that file does not load.

The author line is Burro. Icon font is RPG Awesome (SIL OFL 1.1, Daniela Howe). `Fonts/OFL.txt` stays beside `Fonts/rpgawesome-webfont.ttf`. Do not rename or edit the font file.
