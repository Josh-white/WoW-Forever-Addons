# CampDraw

Keeps one [EllesmereUI](https://www.curseforge.com/wow/addons/ellesmereui) Quickdraw menu filled with
the campfire items the character you're playing can make, plus the Cozy Sleeping Bag.

Quickdraw menus are shared by every character on the same EllesmereUI profile, and Quickdraw doesn't
hide items a character can't make, so one campfire menu ends up mixing everyone's items. CampDraw
refills that menu for whoever is logged in. Quickdraw still draws it, with your key and your look.

## Using it

- It uses the menu with "camp" in its name, or one that already holds two or more camp items.
  No such menu? Type `/campdraw add`, then give the new menu a key in EllesmereUI > Quickdraw.
- It lists camp items whose recipe this character has learned, whether or not one is in your bags.
  New recipes join the menu when you learn them.
- Remove, add or reorder entries on Quickdraw's own page and CampDraw remembers that for this
  character. Other things you add, such as a spell, stay on the menu for every character.

| Command | What it does |
| --- | --- |
| `/campdraw` | Lists this character's campfire menu |
| `/campdraw reset` | Forgets your changes on this character |
| `/campdraw add` | Makes a campfire menu if the profile has none |

Needs EllesmereUI with Quickdraw switched on.
