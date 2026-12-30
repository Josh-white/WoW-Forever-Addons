# TrioTime

Finds a time for your three-man runs. Each of you marks the hours you're free on a week grid, and TrioTime
lists the best times for all three. You can also plan several dungeon runs for the week: one of you suggests a dungeon and a time, and the others say if they're in.

## Install

All three of you need TrioTime.

1. **[Download TrioTime.zip](https://github.com/Josh-white/WoW-Forever-Addons/raw/main/TrioTime/TrioTime.zip)**
   (you don't need a GitHub account).
2. Close the game.
3. Open the zip and copy the `TrioTime` folder inside it into your AddOns folder. That's usually
   `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns`.
   If there's no `Interface` or `AddOns` folder yet, create it.
4. Check that you ended up with `AddOns\TrioTime\TrioTime.toc`, not a `TrioTime` folder inside another one.
5. Start the game, click **AddOns** on the character screen and make sure TrioTime is ticked.
6. Log in and type `/trio`.

**Can't find the folder?** In the Battle.net app, pick WoW Forever, click the gear next to **Play** and choose
**Show in Explorer**. Then open `_forever_`, `Interface`, `AddOns`.

**To update**, download the zip again and copy the folder over the old one. Your hours and your trio are kept.

## Getting started

Trial accounts can't send add-on messages, so they need the code (below).

1. Type `/trio`, or click the pocket watch on the minimap.
2. Click or drag over the hours you're free. **Earlier** and **Later**, or the mouse wheel, show other hours.
3. Open **Buddies** and click a friend to invite them. They get a pop-up to accept.

When all three of you are free, the hour lights up. **Times** lists those times, longest first, then the
ones where only one of you is missing. Pick one and click **Suggest a run then** to ask the others.

## Planning runs

Open **Runs** and click **Suggest a run**. Pick a dungeon, day, start and length, then click **Suggest it**. It
starts on your best shared time that has no run yet, and on dungeons around your level.

The others get a pop-up with **I'm in** and **Can't make it**, right away or when they next log in. Each run has its
own answers, and up to seven can be planned at once. **Runs** lists them all: click one to see who has answered,
change your answer, or call it off for everyone.

Once all of you are in, the run is on: its hours show as **Locked** on the grid, and everyone gets a reminder 15
minutes before. Saying yes also marks those hours as free.

Everyone should have version 0.3.0 or newer. With 0.2.0 you only see the newest suggestion, and older versions
don't show runs at all.

## Good to know

**Same as last week** fills the days you haven't marked yet with last week's hours.

Everyone sees the grid on their own clock. Time zones that are half an hour off are rounded to the hour.

## How hours are shared

The game only delivers add-on messages to players who are online. So each copy keeps everyone's hours and
passes them on: if you and one buddy are never on together, the third one carries your hours over.

TrioTime finds your buddies when they're Battle.net friends, on your character's friends list, or in your party.

Never online together? Open **Code**, copy the line and paste it in Discord. Your buddy pastes it into the same
tab. A code can also add someone to your trio, so only share it with your buddies.

## Commands

| Command | What it does |
| --- | --- |
| `/trio` | Opens the window |
| `/trio invite Name` | Invites a character by name |
| `/trio name Name` | Changes the name the others see |
| `/trio leave` | Leaves the trio; your own hours are kept |
| `/trio button` | Shows or hides the minimap button |

Your hours are shared by all your characters. TrioTime uses EllesmereUI's font and accent color when it's
installed, but doesn't need it.
