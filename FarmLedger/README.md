# FarmLedger

A small farm session tracker for WoW Forever / Classic Era (Interface 16001).

It keeps score while you farm: how long you've been at it, where, mobs killed, items looted and
what they're worth, cash looted, quest gold, gold per hour, XP per hour, XP to level, XP from your
last pull, time to level, and how many instances you've entered this hour and today (5/hour, 30/day).

## Loot prices

- With **Goldwright** installed, loot is priced from Goldwright's auction house data
  (its recent market price for your faction's house). If Goldwright has no market price but you've
  sold the item yourself on the realm type you are playing, your own average sale price is used.
- Without Goldwright, or when the vendor pays more, the **vendor price** is used.
- Grey and soulbound items always count at vendor price.

Mobs killed counts kills that give you XP, plus corpses you loot (so grey mobs count once you loot them).
The combat log is closed to add-ons on WoW Forever, so a grey mob you kill and leave unlooted isn't counted.

No Auctionator needed. FarmLedger only reads Goldwright's data and never changes it.

Hover over **Items looted** or **Loot value** to see the session's loot, what each stack is worth and
where the price came from (AH, sold, vendor).

## Install

1. Download **[FarmLedger.zip](https://github.com/Josh-white/WoW-Forever-Addons/raw/main/FarmLedger/FarmLedger.zip)**.
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns\` so you end up with
   `AddOns\FarmLedger\FarmLedger.toc`.
3. Restart the game (or `/reload` if it was already in the folder).

## Commands

| Command | What it does |
| --- | --- |
| `/fl` | show or hide the window |
| `/fl pause` | pause or resume the timer (nothing is counted while paused) |
| `/fl reset` | start a new session (the old one is kept for `/fl last`) |
| `/fl lock` | lock or unlock the window; drag it to move when unlocked |
| `/fl loot` | print everything looted this session with its value |
| `/fl now` | print a summary of this session |
| `/fl last` | print a summary of the previous session |
| `/fl scale 0.9` | make the window bigger or smaller (0.5 to 2) |
| `/fl price ah` / `/fl price vendor` | value loot at auction price (default) or vendor price only |

The **-** button shrinks the window to its title bar, showing just gold per hour.

The session carries on through `/reload` and short breaks. If you've been logged out for more than
30 minutes, the next login starts a fresh session.

## Other add-ons

FarmLedger is part of **[WoW Forever Add-ons](../)**, alongside RPChat and Coinwise.
