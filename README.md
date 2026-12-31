# WoW Forever Add-ons

Add-ons for **World of Warcraft: Forever** (game version 1.60, `Interface: 16001`).
Each add-on has its own folder with a README, the add-on itself and a ready-to-install zip.

| Add-on | What it does | Version | Download |
| --- | --- | --- | --- |
| **[RPChat](RPChat/)** | Turns what you type into role-play speech in your race's voice (gnome tinker, dwarf, orc, troll and more), with class flavour and `/rp` banter lines. | 0.34.0 | [RPChat.zip](https://github.com/Josh-white/WoW-Forever-Addons/raw/main/RPChat/RPChat.zip) |
| **[FarmLedger](FarmLedger/)** | Farm session tracker: gold per hour, XP per hour, loot value (Goldwright or vendor prices), kills and instance lockout count. | 1.0.2 | [FarmLedger.zip](https://github.com/Josh-white/WoW-Forever-Addons/raw/main/FarmLedger/FarmLedger.zip) |
| **[Coinwise](Coinwise/)** | Gold insights from your auction sales: weekly report, farm spots by gold that sold, best time to post, price alerts, a mailbox recap (MailRecap is built in), profit on what you craft and a sell list at merchants. Needs Goldwright. | 1.7.2 | [Coinwise.zip](https://github.com/Josh-white/WoW-Forever-Addons/raw/main/Coinwise/Coinwise.zip) |
| **[Quickbelt](Quickbelt/)** | Pop-up menus for what this character can do: camp items its professions can make plus the sleeping bag, its professions, and hunter, rogue and druid class tools, and travel and supplies. Works alone or alongside EllesmereUI Quickdraw. | 1.12.2 | [Quickbelt.zip](https://github.com/Josh-white/WoW-Forever-Addons/raw/main/Quickbelt/Quickbelt.zip) |
| **[TrioTime](TrioTime/)** | Finds a time for your three-man runs: each of you marks the hours you're free on a week grid, and it lists the best times for all three. You can plan several dungeon runs for the week, and each of you says which ones you're in for. Everyone needs the add-on. | 0.3.0 | [TrioTime.zip](https://github.com/Josh-white/WoW-Forever-Addons/raw/main/TrioTime/TrioTime.zip) |

## Installing any of them

1. Download the add-on's zip from the table above.
2. Close the game.
3. Unzip it into `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`
   (create `Interface\AddOns` if it isn't there yet). You should end up with
   `AddOns\<AddOn>\<AddOn>.toc`, for example `AddOns\RPChat\RPChat.toc`, not a folder inside a folder.
4. Start the game, click **AddOns** on the character screen and make sure the add-on is ticked.

To update, download the zip again and copy the new folder over the old one. Your settings are kept.
For RPChat, keep your own `CustomWords.lua` if you've edited it.

## Quick commands

- **RPChat**: `/rp` on or off · `/rp test <text>` preview · `/rp style` voices · `/rp camp`, `/rp silly`, `/rp party` banter · `/rp add hi = well met` your own swaps · `/rp help`
- **FarmLedger**: `/fl` window · `/fl pause` · `/fl reset` new session · `/fl loot` · `/fl now` / `/fl last` summaries · `/fl price ah|vendor`
- **Coinwise**: `/cw` window · `/cw report|farm|time|alerts|crafts` · `/cw here|all` realms · `/cw scan 2h` scan reminder · `/recap` mailbox recap · `/recap lost` lost deposits · `/cw sell` sell list · `/cw help`
- **Quickbelt**: `/qb` settings · `/qb list` your menus and camp items · `/qb key camp ALT-2` set a key · `/qb reset` undo your changes · `/qb add` make a campfire menu in Quickdraw
- **TrioTime**: `/trio` window · `/trio invite Name` · `/trio name Name` · `/trio leave` · `/trio button` minimap button

Each add-on's README has the full list.

## Releases

`releases.json` lists the released version of each add-on with its zip's sha256.
`tools/build-zips.py` rebuilds the zips and that file from the add-on folders.

Add-ons with a project ID in `tools/curseforge.json` are also uploaded to CurseForge when a new version is merged.
Those need notes for the version in the add-on's `CHANGELOG.md`, and the repository secret `CF_API_KEY`.

> The old [RPChat repo](https://github.com/Josh-white/RPChat) still works, but new versions land here.
