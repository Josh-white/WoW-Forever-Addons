# Coinwise

Gold insights for World of Warcraft: Forever, built from your own auction house sales.
Coinwise reads the sales record that **Goldwright** keeps (it never changes it) and turns it into:

- **Report**: this week's sales (Monday to Sunday), your best sellers and what you earned.
- **Farm vs AH**: which zones you farmed, valued by the gold that actually sold.
- **Best Time**: a heatmap of when your auctions sell.
- **Alerts**: items listed on the AH well below your usual sale price.
- **Mailbox panel**: opens with the mailbox, leads with what this visit pays out ("This visit: +93s from 3 sales"), shows what sold and what came back in this mail,
  whether to repost or vendor each item that came back, and today's and this week's earnings
  (after lost auction deposits, once Coinwise has seen you post). The short view and **Show more**
  count sales and make the vendor-or-repost call the same way, so their figures always agree. **Show more** gives the full
  view, action first: one line per item, grouped by what to do next (**Vendor now**, **Post from
  bags**, **Bank trip**, **Farm**), then this mail's sales and your totals after lost auction
  deposits in a line each. An item that came back unsold and is also on the restock list shows once.
  (This used to be the separate MailRecap add-on, which is now built in. If you had MailRecap,
  Coinwise copies its history over and turns the old add-on off for you.)
- **Craft profit**: every time you craft an item, Coinwise notes what it cost: the materials at what
  you really paid for them on the auction house in the 14 days before, vendor price for vendor goods
  (thread, salt), else today's market value. When it sells, you see the real profit (after the
  auction cut and any deposits lost relisting it): on the mailbox's sale line ("profit +2g 1s"), in
  the item's tooltip (with a **break-even** price: list above it and you can't lose), and in
  `/cw crafts`. The first time you load it, things you crafted and posted in the last 3 days are
  added as estimates. Materials you farmed (not bought in the last 14 days) cost no gold, so you see
  two numbers: the **gold** you made, and the profit **against selling those materials** instead.
- **Craft or sell the mats?** Open your profession window once so Coinwise learns your recipes. From
  then on it compares, for each recipe you know, crafting with what's in your bags and bank against
  selling those materials, and lists the crafts that pay more (no more than about 3 days of sales of
  each), plus ones you're a few materials short of that still pay after buying the rest. It says so
  when you open the profession window, and `/cw craft ideas` shows the full list.
- **Sell list**: every item the mailbox panel says to vendor (**Vendor now**) goes on a list for
  that character. Open any merchant and a small panel beside the vendor names each one and what it
  sells for, the items glow in the default bags (with a bag add-on, their tooltip says
  "On your sell list" instead), and **Sell these** sells them all after you confirm. It only sells
  items on the list, never a quest item or one a vendor won't buy, and never more of a stackable
  item than came back (a bigger stack you merged it into is left for you). An item drops off once
  it's sold, by the button or by hand. Right-click an item in the panel to keep it.
- A reminder when your auction prices are old and it's time for a fresh Goldwright scan.

It follows your **EllesmereUI** theme when EllesmereUI is installed, and adds a minimap button.

## Needs

- **Goldwright** (required): Coinwise reads its sales and price data.
- EllesmereUI (optional): for the matching look.

## Install

1. Download **[Coinwise.zip](https://github.com/Josh-white/WoW-Forever-Addons/raw/main/Coinwise/Coinwise.zip)**.
2. Close the game.
3. Unzip it into `World of Warcraft\_forever_\Interface\AddOns\` so you end up with
   `AddOns\Coinwise\Coinwise.toc`.
4. Start the game and make sure **Coinwise** and **Goldwright** are ticked under **AddOns**.

## Commands

| Command | What it does |
| --- | --- |
| `/cw` | open or close the window (or click the minimap button) |
| `/cw report` / `farm` / `time` / `alerts` | open a tab directly |
| `/cw here` / `/cw all` | count only this realm (default) or every realm |
| `/cw scan 2h` | how old auction prices can get before the scan reminder (default 4h; `90m` works too) |
| `/cw mail on\|off` | the mailbox panel |
| `/cw tips on\|off` | the extra tooltip lines |
| `/cw chat on\|off` | the chat notes |
| `/cw button on\|off` | the minimap button |
| `/cw scan on\|off` | the old-scan reminder |
| `/cw sell` | show the sell list in chat |
| `/cw sell clear` | empty the sell list |
| `/cw sell on\|off` | the sell list and its merchant panel |
| `/cw crafts` | opens the Crafts tab: each crafted item's cost, sales, profit, break-even for the unsold ones, and what's worth crafting from your bags and bank |
| `/cw crafts chat` | the same, printed in chat |
| `/cw craft ideas` | what pays more crafted than selling the materials you have |
| `/cw craft add [Item] 1g20s 2` | note a craft by hand (shift-click the item; cost and count are optional, without a cost it prices the recipe) |
| `/cw craft remove [Item]` | drop the newest craft of that item |
| `/cw reset` | move the windows back to where they started |
| `/recap` | open the mailbox recap anywhere |
| `/recap lost` | auction deposits lost this month, per item |
| `/recap here` / `/recap all` | recap for this realm or every realm |
| `/recap off` / `/recap on` | stop or start the recap opening at the mailbox |
| `/cw help` | list the commands in game |

Drag a window by its title bar to move it. Drag the bottom-right corner of the Coinwise window to resize it; every tab uses the same size, and `/cw reset` puts position and size back.

## Other add-ons

Coinwise is part of **[WoW Forever Add-ons](../)**, alongside RPChat and FarmLedger.
