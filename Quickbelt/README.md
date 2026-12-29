# Quickbelt

Pop-up menus that only show what the character you're playing can do.

| Menu | Key | What's on it |
| --- | --- | --- |
| Campfire | Alt-2 | The Cozy Sleeping Bag, and every camp item whose recipe this character has learned |
| Professions | Alt-1 | This character's profession windows and abilities |
| Class | Alt-3 | Hunters only for now: pet care, tracking, aspects, traps and scouting spells |

Press the key to open a menu at your mouse and left-click an icon to use it. The same key, right-click
or Escape closes it. Menus work in combat.

- A gray camp item with a 0 is one you can make but have none of.
- Shift+right-click an icon to take it off this character's menu.
- New recipes and spells join the menus when you learn them.

## With EllesmereUI

Quickbelt picks up EllesmereUI's font and accent color, but doesn't need it. While EllesmereUI's
Quickdraw is switched on, Quickdraw keeps the keys and Quickbelt only fills its campfire menu (the one
with "camp" in its name) for each character. Switch Quickdraw off and Quickbelt's own menus take over.

| Command | What it does |
| --- | --- |
| `/qb` | Lists your menus, their keys and this character's camp items |
| `/qb key camp ALT-2` | Sets a menu's key: `camp`, `professions` or `class`; `none` clears it |
| `/qb reset` | Brings back everything you took off on this character |
| `/qb add` | Makes a campfire menu in Quickdraw if the profile has none |
