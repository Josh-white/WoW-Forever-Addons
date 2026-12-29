# Quickbelt

Pop-up menus that only show what the character you're playing can do.

| Menu | Key | What's on it |
| --- | --- | --- |
| Campfire | Alt-2 | The Cozy Sleeping Bag, and every camp item whose recipe this character has learned |
| Professions | Alt-1 | This character's profession windows and abilities |
| Class | Alt-3 | Hunters: pet care (Feed Pet picks a suitable food from your bags), tracking, aspects, traps and scouting. Rogues: stealth, escapes, tools, and the poisons in your bags for each weapon. Druids: forms, buffs, care and scouting. Every class also gets its racial abilities |
| Travel and supplies | Alt-4 | Hearthstone, teleports, mounts once this character can ride, and the best food, water, potions and bandages in your bags |

Press the key to open a menu at your mouse and left-click an icon to use it. The same key, right-click
or Escape closes it. Menus work in combat.

- A gray camp item with a 0 is one you can make but have none of. Point at it to see what it needs, and
  click it to open its recipe.
- Shift+right-click an icon to take it off this character's menu.
- With [RPChat](../RPChat/) installed, the campfire menu also has a button that sits you down and says one
  of its camp lines in your voice.
- New recipes and spells join the menus when you learn them.

## Camp setup key

Press **Alt-5** to set up camp one step at a time: your best campfire kit, then one camp item, then the
sleeping bag. Click the ground to place each one. At someone else's fire, press again to skip the campfire.
The game lets you place one camp item an hour, so the settings let you choose which one it uses.

After you place one, the campfire menu and the minimap button's tooltip show how long until the next, and a
chat message says when it's ready.

## Running low

Quickbelt says in chat when a character is short of something, and reminds you when you come into an inn
or city: under 200 ammo or 10 pet food (hunters), under 5 poisons (rogues), and no campfire kit or camp item
when you can make one. The minimap button's tooltip lists it too.

## Settings

Type `/qb` or click the campfire button on the minimap. Escape or the X closes the window.

Each menu has its own tab, and the options shared by everything are on the last one.

- Switch a menu on or off, and click its key to choose another (right-click clears it).
- Click an icon to take it off this character's menu, or to put it back.
- Leave out camp items you have none of, change the icon size, or open menus mid-screen instead of at the mouse.
- Turn the minimap button, the low supply warnings, the camp item reminder and the chat messages on or off.

Keys and looks are shared by all your characters. What's on the menus is saved per character.

## With EllesmereUI

Quickbelt picks up EllesmereUI's font and accent color, but doesn't need it. While EllesmereUI's
Quickdraw is switched on, Quickdraw keeps the keys and Quickbelt only fills its campfire menu (the one
with "camp" in its name) for each character. Switch Quickdraw off and Quickbelt's own menus take over.

| Command | What it does |
| --- | --- |
| `/qb` | Opens the settings |
| `/qb list` | Lists your menus, their keys and this character's camp items |
| `/qb key camp ALT-2` | Sets a menu's key: `camp`, `professions`, `class`, `supplies` or `setup`; `none` clears it |
| `/qb button` | Shows or hides the minimap button |
| `/qb reset` | Brings back everything you took off on this character |
| `/qb add` | Makes a campfire menu in Quickdraw if the profile has none |
