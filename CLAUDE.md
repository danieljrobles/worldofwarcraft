# WoW Forever addons

World of Warcraft Forever addons (`## Interface: 16001`, Lua 5.1) by Burro. Each folder in `AddOns/` installs to `_forever_/Interface/AddOns/`.

Several AI agents work on this repo. The full rules are in `.cursor/rules/`. Read them before editing.

@./.cursor/rules/shared-agents.mdc
@./.cursor/rules/session-conduct.mdc
@./.cursor/rules/addon-styling.mdc
@./.cursor/rules/core-lua-200-locals.mdc
@./.cursor/rules/quest-route-addon.mdc
@./.cursor/rules/quest-route-brand.mdc
@./.cursor/rules/wow-addon-limits.mdc

## Quick reference

- Pull `origin/main` before editing. Commit and push to `main` after each change. No force-push.
- Check the live copy for changes missing from `main` before overwriting it.
- `AddOns/QuestRoute/Core.lua` is at Lua's limit of 200 file-scope locals. Add no new ones there. Hang helpers on an existing table such as `COL`.
- The combat log is closed to addons. Check `issecretvalue` before reading a combat value.
- Windowed addons use `BurroSkin` for close, options, header buttons, and resize.
- Lua edits need `/reload`. A new TOC needs a full client restart.
- `quest-route-addon.mdc` and `core-lua-200-locals.mdc` name macOS paths and a Mac SSH key. On Windows, use `C:\Program Files (x86)\World of Warcraft\_forever_\` and the existing git remote.
- Leave `BetterChatLog` uninstalled unless the user asks for it.
- Open pull requests #1, #3, and #4 stay unmerged unless the user asks. #3 and #4 target the retired `Regions` addon.
