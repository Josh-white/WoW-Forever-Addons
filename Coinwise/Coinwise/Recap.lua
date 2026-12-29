-- Coinwise mailbox recap (was the separate MailRecap add-on, folded in at 1.3.0).
-- What sold since your last mailbox visit, what came back unsold with a price to
-- repost at, earnings today / 7 days / this month, and the auction deposits:
-- given back with each sale, lost when an auction comes back unsold or is
-- cancelled. Deposits are noted as you post (Goldwright's record has none).
-- Goldwright's data is only read, never changed. Coinwise.lua draws the panel.

local MAX_ROWS = 8       -- items listed per section before "+N more"
local SAME_LISTING = 120 -- returns of one item this close together are one listing (seconds)
local VENDOR_AFTER = 3   -- came back this many times and never sold: suggest the vendor
local KEEP_POSTS = 90 * 86400 -- deposits noted at posting are kept as long as Goldwright keeps sales
local MAX_POSTS = 4000
local MATCH_SLACK = 120  -- a sale or return can't be from a post made after it (allowing for rounded mail times)

local GW -- Goldwright's namespace (global `Goldwright`), set at login
local db -- CoinwiseDB.recap (was MailRecapDB, copied over once)

---------------------------------------------------------------------------
-- helpers
---------------------------------------------------------------------------

local function money(c)
  c = math.floor((c or 0) + 0.5)
  if GW and GW.Money then
    local ok, s = pcall(GW.Money, c)
    if ok and s then return s end
  end
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if cp > 0 or #out == 0 then out[#out + 1] = cp .. "c" end
  return table.concat(out, " ")
end

-- Sums as the mailbox panel prints them (no copper once there's gold), so the short and full views
-- read the same. Uses Coinwise's own formatter when it's loaded.
local function coins(c)
  local cw = _G.Coinwise and _G.Coinwise.money
  if cw then return cw(c, true) end
  c = math.floor((c or 0) + 0.5)
  local neg = c < 0
  if neg then c = -c end
  if c >= 10000 then c = c - c % 100 end
  return (neg and "-" or "") .. money(c)
end

local function ago(sec)
  if sec < 3600 then return math.max(1, math.floor(sec / 60)) .. "m" end
  if sec < 86400 then return math.floor(sec / 3600) .. "h" end
  return math.floor(sec / 86400) .. "d"
end

local function now() return (GetServerTime and GetServerTime()) or time() end

local function later(sec, fn)
  if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end
end

local GREY, GOLD, GREEN, RED, WHITE = "|cff9d9d9d", "|cffffd200", "|cff40ff40", "|cffff6060", "|cffffffff"

---------------------------------------------------------------------------
-- Goldwright's record, read as it is: packed lines (until Goldwright first uses it in a session) or
-- event tables. Same as SellHints.
---------------------------------------------------------------------------

local CODE = { s = "sold", b = "bought", e = "expired", c = "cancelled" }

-- This character's house as Goldwright keys it ("US_Roleplay:H"), nil when unknown.
local function houseKey()
  if not (GW and GW.LedgerHouseKey) then return nil end
  local ok, hk = pcall(GW.LedgerHouseKey)
  return ok and hk or nil
end

-- "Roleplay Horde", for the panel.
local function houseLabel()
  if not (GW and GW.House) then return nil end
  local ok, h = pcall(GW.House)
  if not (ok and h and h.ruleset) then return nil end
  local side = GW.HOUSE_NAMES and GW.HOUSE_NAMES[h.side] or h.side
  return h.ruleset .. " " .. (side or "")
end

-- Whether to count an event: every realm with /recap all, else only this house's. Old lines with no
-- house tag (from before Goldwright tagged them) are left out, as Goldwright's own Sales tab does.
local function counts(e, hk)
  if (db and db.allRealms) or not hk then return true end
  return e.hk == hk
end

local function allEvents()
  local d = GoldwrightDB and GoldwrightDB.ledger
  if not d then return {} end
  if d.events then return d.events end
  local out = {}
  for _, line in ipairs(d.packed or {}) do
    local code, t, qty, m, cut, char, item, hk =
      line:match("^(%a)%^(%d+)%^(%d+)%^(%d+)%^(%d+)%^[AHN]?%^([^%^]*)%^([^%^]+)%^?([^%^]*)")
    local kind = code and CODE[code:lower()]
    if kind then
      out[#out + 1] = { kind = kind, t = tonumber(t), qty = tonumber(qty), money = tonumber(m),
        cut = tonumber(cut), char = char ~= "" and char or nil, item = item, hk = hk ~= "" and hk or nil }
    end
  end
  return out
end

-- A returned stack is recorded twice: "Tin Ore (10)" with 10 and again with 1. The second is a copy.
local function isCopy(e)
  if e.kind ~= "expired" and e.kind ~= "cancelled" then return false end
  local n = e.item and tonumber(e.item:match(" %((%d+)%)$"))
  return n ~= nil and n > 1 and e.qty == 1
end

-- Goldwright's record, only the events that count (see counts()).
local function events()
  local hk = houseKey()
  local out = {}
  for _, e in ipairs(allEvents()) do
    if counts(e, hk) and not isCopy(e) then out[#out + 1] = e end
  end
  return out
end

-- Returned mail names the stack: "Copper Ore (38)".
local function baseName(item)
  return item and (item:gsub(" %(%d+%)$", ""))
end

local function keyOf(e)
  return table.concat({ e.kind, e.t or 0, e.qty or 0, e.money or 0, e.cut or 0, e.char or "", e.item or "" }, "^")
end

-- What the record held before this mailbox visit, as key -> count.
local before

local function snapshot()
  local counts = {}
  for _, e in ipairs(events()) do
    local k = keyOf(e)
    counts[k] = (counts[k] or 0) + 1
  end
  before = counts
end

-- Events added since the snapshot: the mail Goldwright read on this visit.
local function newEvents()
  if not before then return {} end
  local seen, out = {}, {}
  for _, e in ipairs(events()) do
    if e.kind ~= "bought" then
      local k = keyOf(e)
      seen[k] = (seen[k] or 0) + 1
      if seen[k] > (before[k] or 0) then
        out[#out + 1] = { kind = e.kind, t = e.t, qty = e.qty, money = e.money, cut = e.cut, item = baseName(e.item) }
      end
    end
  end
  return out
end

---------------------------------------------------------------------------
-- prices
---------------------------------------------------------------------------

local byName -- lower-case item name -> Goldwright data key

local function keyFor(name)
  if not (GW and name) then return nil end
  local lower = name:lower()
  if not byName then
    byName = {}
    local data = GW.ItemNames and GW.ItemNames.FromData and GW.ItemNames.FromData()
    for id, n in pairs(data or {}) do
      if type(n) == "string" then byName[n:lower()] = id end
    end
    for id, n in pairs(GoldwrightDB and GoldwrightDB.seenNames or {}) do
      if type(n) == "string" then byName[n:lower()] = id end
    end
  end
  if byName[lower] then return byName[lower] end
  -- random-suffix gear ("... of the Tiger") is kept under "id:bonus"
  if GW.ItemNames and GW.ItemNames.Match then
    local ok, list = pcall(GW.ItemNames.Match, name, 12)
    for _, m in ipairs(ok and list or {}) do
      if type(m.name) == "string" and m.name:lower() == lower then
        byName[lower] = m.key
        return m.key
      end
    end
  end
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if info then
    local ok, _, link = pcall(info, name)
    local id = ok and link and tonumber(link:match("item:(%d+)"))
    if id then return id end
  end
end

-- One short line: what to repost the item at.
local function repostText(name)
  local key = keyFor(name)
  if not key then return GREY .. "no price data" .. "|r" end
  local ok, data = pcall(GW.ItemData, key)
  local side = "A"
  if GW.House then
    local okH, h = pcall(GW.House)
    if okH and h and h.side then side = h.side end
  end
  local d = ok and data and (data[side] or data.N)
  if not d then return GREY .. "no price data" .. "|r" end
  local age = ""
  if d.at and now() - d.at > 6 * 3600 then age = GREY .. " (prices " .. ago(now() - d.at) .. " old)|r" end
  if d.min and d.min > 0 then
    local p = GW.UndercutPrice and GW.UndercutPrice(d.min) or math.max(1, d.min - 1)
    return string.format("%srepost at %s|r %seach, lowest now %s|r%s", GREEN, money(p), GREY, money(d.min), age)
  end
  local typical = d.avg7 or d.avg30 or d.mv
  if typical and typical > 0 then
    return string.format("%snone listed: post at %s|r %seach (usual price)|r%s", GREEN, money(typical), GREY, age)
  end
  return GREY .. "no price data" .. "|r"
end

-- Whole-record history of one item: sales and (deduped) returns.
local function history(name)
  local sales, returns, last = 0, 0, nil
  for _, e in ipairs(events()) do
    if e.item and baseName(e.item) == name then
      if e.kind == "sold" then
        sales = sales + 1
      elseif e.kind == "expired" then
        if not (last and e.t - last < SAME_LISTING) then returns = returns + 1 end
        last = e.t
      end
    end
  end
  return sales, returns
end

---------------------------------------------------------------------------
-- deposits
--   Noted as you post (db.posts: t, item, id, qty, dep, hk, char), then matched to Goldwright's
--   record, oldest first per item: what sold got its deposit back, what came back unsold or was
--   cancelled lost it. A stack that partly sold splits its deposit by quantity.
---------------------------------------------------------------------------

local pending = {} -- posts sent, waiting for the auction house to say they were made

local function locName(loc)
  local n = C_Item and C_Item.GetItemName and select(2, pcall(C_Item.GetItemName, loc))
  return type(n) == "string" and n or nil
end

local function locID(loc)
  local id = C_Item and C_Item.GetItemID and select(2, pcall(C_Item.GetItemID, loc))
  return tonumber(id)
end

local function notePost(commodity, loc, duration, qty)
  if not (db and loc) then return end
  local name, id = locName(loc), locID(loc)
  if not name then return end
  qty = tonumber(qty) or 1
  local dep
  if C_AuctionHouse then
    local ok, d
    if commodity and C_AuctionHouse.CalculateCommodityDeposit and id then
      ok, d = pcall(C_AuctionHouse.CalculateCommodityDeposit, id, duration, qty)
    elseif C_AuctionHouse.CalculateItemDeposit then
      ok, d = pcall(C_AuctionHouse.CalculateItemDeposit, loc, duration, qty)
    end
    dep = ok and tonumber(d) or nil
  end
  pending[#pending + 1] = { at = GetTime(), money = GetMoney and GetMoney() or nil,
    p = { t = now(), item = name, id = id, qty = qty, dep = dep, hk = houseKey(), char = UnitName and UnitName("player") or nil } }
end

local function savePost(p)
  db.posts = db.posts or {}
  table.insert(db.posts, p)
  while #db.posts > MAX_POSTS do table.remove(db.posts, 1) end
end

-- The auction house made the oldest post we sent.
local function postMade()
  while pending[1] and GetTime() - pending[1].at > 30 do table.remove(pending, 1) end -- never answered
  local x = table.remove(pending, 1)
  if not x then return end
  if x.p.dep then return savePost(x.p) end
  -- No deposit figure from the game: read it off the money that left, if this was the only post.
  later(0.6, function()
    local paid = x.money and GetMoney and (x.money - GetMoney())
    if #pending == 0 and paid and paid > 0 then x.p.dep = paid end
    if x.p.dep then savePost(x.p) end
  end)
end

local function postFailed() table.remove(pending, 1) end
-- The auction house wants the price confirmed: the confirm call sends the post again.
local function postHeld() table.remove(pending) end

local function prunePosts()
  if not (db and db.posts) then return end
  local keep, cutoff = {}, now() - KEEP_POSTS
  for _, p in ipairs(db.posts) do
    if (p.t or 0) >= cutoff and p.item then keep[#keep + 1] = p end
  end
  db.posts = keep
end

if hooksecurefunc and C_AuctionHouse then
  -- hooksecurefunc runs after the real call with the same arguments; the post itself is untouched.
  for fn, commodity in pairs({ PostItem = false, ConfirmPostItem = false, PostCommodity = true, ConfirmPostCommodity = true }) do
    if type(C_AuctionHouse[fn]) == "function" then
      hooksecurefunc(C_AuctionHouse, fn, function(loc, duration, qty)
        pcall(notePost, commodity, loc, duration, qty)
      end)
    end
  end
end

local function evKey(kind, t, qty, item)
  return table.concat({ kind, math.floor(t or 0), qty or 0, (item or ""):lower() }, "^")
end

-- Matches every noted post to what became of it. Returns
--   back[evKey] = deposit given back with that sale, lost[evKey] = deposit lost with that return,
--   perItem[lower name] = { sold = net from sales, lost = deposits lost, id = item id },
--   any = whether any post has been noted for this realm.
local function depositBook()
  local hk = houseKey()
  local queue, any, lastDep = {}, false, {}
  for _, p in ipairs(db and db.posts or {}) do
    if p.dep and counts(p, hk) then
      any = true
      local k = p.item:lower()
      queue[k] = queue[k] or {}
      table.insert(queue[k], { t = p.t, left = p.qty or 1, each = p.dep / math.max(1, p.qty or 1), id = p.id })
      lastDep[k] = { t = p.t, dep = p.dep, id = p.id }
    end
  end
  local list = events()
  table.sort(list, function(a, b) return (a.t or 0) < (b.t or 0) end)
  local back, lost, perItem = {}, {}, {}
  for _, e in ipairs(list) do
    if e.kind ~= "bought" and e.item then
      local name = baseName(e.item)
      local k = name:lower()
      local pi = perItem[k]
      if not pi then pi = { name = name, sold = 0, lost = 0, sales = 0 } perItem[k] = pi end
      if e.kind == "sold" then pi.sold, pi.sales = pi.sold + (e.money or 0) - (e.cut or 0), pi.sales + 1 end
      local need, dep = e.qty or 1, 0
      for _, p in ipairs(queue[k] or {}) do
        if need <= 0 then break end
        if p.left > 0 and p.t <= (e.t or 0) + MATCH_SLACK then
          local n = math.min(need, p.left)
          p.left, need, dep = p.left - n, need - n, dep + n * p.each
          pi.id = pi.id or p.id
        end
      end
      if dep > 0 then
        local key = evKey(e.kind, e.t, e.qty, name)
        if e.kind == "sold" then
          back[key] = (back[key] or 0) + dep
        else
          lost[key] = (lost[key] or 0) + dep
          pi.lost = pi.lost + dep
          pi.lostAt = pi.lostAt or {}
          table.insert(pi.lostAt, { t = e.t, dep = dep })
        end
      end
    end
  end
  -- What one more post would cost: the item's latest deposit.
  for k, l in pairs(lastDep) do
    if perItem[k] then perItem[k].nextDep = l.dep; perItem[k].id = perItem[k].id or l.id end
  end
  return back, lost, perItem, any
end

local function vendorPrice(id)
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not (id and info) then return nil end
  local ok, _, _, _, _, _, _, _, _, _, _, sell = pcall(info, id)
  return ok and tonumber(sell) or nil
end

---------------------------------------------------------------------------
-- the recap text
---------------------------------------------------------------------------

-- Today, the last 7 days and this month: what sales earned, and what deposits were lost.
local function totals(perItem)
  local t = now()
  local d = date("*t")
  local midnight = time({ year = d.year, month = d.month, day = d.day, hour = 0 })
  local month = date("%Y-%m")
  local earned, lost = { 0, 0, 0 }, { 0, 0, 0 }
  local function put(into, at, v)
    if at >= midnight then into[1] = into[1] + v end
    if at >= t - 7 * 86400 then into[2] = into[2] + v end
    if date("%Y-%m", at) == month then into[3] = into[3] + v end
  end
  for _, e in ipairs(events()) do
    if e.kind == "sold" and e.t then put(earned, e.t, (e.money or 0) - (e.cut or 0)) end
  end
  for _, pi in pairs(perItem or {}) do
    for _, l in ipairs(pi.lostAt or {}) do put(lost, l.t or 0, l.dep) end
  end
  return earned, lost
end

-- What one item has done overall with its deposits, as data: why = "never" (never sold, deposits
-- already cost more than a vendor pays), "next" (one more unsold try would), "nosales", "behind"
-- (sold, but deposits cost more), "edge" (one more unsold try puts you behind) or "ahead".
-- sell = true when the advice is to vendor it. nil when nothing has been noted about its deposits yet.
local function verdict(pi, qty)
  if not (pi and pi.lost > 0) then return nil end
  local each = vendorPrice(pi.id)
  local v = { lost = pi.lost, sold = pi.sold, net = pi.sold - pi.lost, sales = pi.sales, nextDep = pi.nextDep or 0,
    vendor = each and each > 0 and each * (qty or 1) or nil }
  if pi.sales == 0 then
    if v.vendor and v.lost >= v.vendor then v.why, v.sell = "never", true
    elseif v.vendor and v.nextDep > 0 and v.lost + v.nextDep >= v.vendor then v.why, v.sell = "next", true
    else v.why = "nosales" end
  elseif v.net < 0 then v.why, v.sell = "behind", true
  elseif v.nextDep > 0 and v.net - v.nextDep < 0 then v.why, v.sell = "edge", true
  else v.why = "ahead" end
  return v
end

-- The same verdict as a line under the item in "Came back unsold" (the /recap text).
local function depositLine(pi, qty)
  local v = verdict(pi, qty)
  if not v then return nil end
  local vendorText = v.vendor and (", a vendor pays " .. money(v.vendor)) or ""
  if v.why == "never" then
    return string.format("%sdeposits lost %s and it never sold%s: vendor it|r", RED, money(v.lost), vendorText), true
  elseif v.why == "next" then
    -- One listing early: if the next post also comes back, the deposits will have cost more than a vendor pays.
    return string.format("%sdeposits lost %s, one more try costs %s and a vendor pays %s: vendor it now|r", RED,
      money(v.lost), money(v.nextDep), money(v.vendor)), true
  elseif v.why == "nosales" then
    return string.format("%sdeposits lost so far %s, no sales yet%s|r", GREY, money(v.lost), vendorText)
  elseif v.why == "behind" then
    return string.format("%ssold %s but lost %s in deposits: vendor it%s|r", RED, money(v.sold),
      money(v.lost), vendorText), true
  elseif v.why == "edge" then
    return string.format("%ssold %s, deposits lost %s: one more unsold try puts you behind, vendor it|r", RED,
      money(v.sold), money(v.lost)), true
  end
  return string.format("%ssold %s, deposits lost %s, so %s|r%s ahead|r", GREY, money(v.sold), money(v.lost), GREEN, money(v.net))
end

-- This mail's events grouped by item: sold (best first) and what came back, with their deposits.
local function group(list, depBack, depLost)
  local g = { sold = {}, soldNet = 0, soldCount = 0, backTotal = 0, back = {} }
  local sold, back, lastBack = {}, {}, {}
  for _, e in ipairs(list) do
    if e.kind == "sold" then
      local x = sold[e.item]
      if not x then
        x = { name = e.item, qty = 0, net = 0, n = 0 }
        sold[e.item] = x
        g.sold[#g.sold + 1] = x
      end
      local net = (e.money or 0) - (e.cut or 0)
      x.qty, x.net, x.n = x.qty + (e.qty or 1), x.net + net, x.n + 1
      g.soldNet, g.soldCount = g.soldNet + net, g.soldCount + 1
      g.backTotal = g.backTotal + (depBack[evKey(e.kind, e.t, e.qty, e.item)] or 0)
    elseif e.kind == "expired" or e.kind == "cancelled" then
      local x = back[e.item]
      if not x then
        x = { name = e.item, n = 0, qty = 0, lost = 0, cancelled = true }
        back[e.item] = x
        g.back[#g.back + 1] = x
      end
      if e.kind == "expired" then x.cancelled = false end
      x.qty = math.max(x.qty, e.qty or 1)
      x.lost = x.lost + (depLost[evKey(e.kind, e.t, e.qty, e.item)] or 0)
      local l = lastBack[e.item]
      if not (l and math.abs((e.t or 0) - l) < SAME_LISTING) then x.n = x.n + 1 end
      lastBack[e.item] = e.t or 0
    end
  end
  table.sort(g.sold, function(a, b) return a.net > b.net end)
  -- only what expired: a cancelled auction was your own choice
  local expired = {}
  for _, x in ipairs(g.back) do
    if not x.cancelled then expired[#expired + 1] = x end
  end
  g.expired = expired
  return g
end

local function deposits()
  local ok, a, b, c, d = pcall(depositBook)
  if ok then return a, b, c, d end
  return {}, {}, {}, false
end

local function build(list, when)
  local lines = {}
  local function add(s) lines[#lines + 1] = s end

  local depBack, depLost, perItem, tracked = deposits()
  local g = group(list, depBack, depLost)
  local soldOrder, soldNet, soldCount, backTotal = g.sold, g.soldNet, g.soldCount, g.backTotal

  if when then add(GREY .. "Last mailbox visit, " .. ago(math.max(60, now() - when)) .. " ago|r") end

  if #soldOrder > 0 then
    add(string.format("%sSold:|r %d sale%s for %s%s|r%s", GOLD, soldCount, soldCount == 1 and "" or "s", GREEN, money(soldNet),
      backTotal > 0 and string.format("  %s+ %s deposits back|r", GREY, money(backTotal)) or ""))
    for i = 1, math.min(MAX_ROWS, #soldOrder) do
      local x = soldOrder[i]
      add(string.format("  %s%s|r x%d  %s", WHITE, x.name, x.qty, money(x.net)))
    end
    if #soldOrder > MAX_ROWS then add(GREY .. "  +" .. (#soldOrder - MAX_ROWS) .. " more items|r") end
  end

  local expiredOnly = g.expired
  if #expiredOnly > 0 then
    if #lines > 0 then add(" ") end
    add(string.format("%sCame back unsold:|r %d item%s", GOLD, #expiredOnly, #expiredOnly == 1 and "" or "s"))
    for i = 1, math.min(MAX_ROWS, #expiredOnly) do
      local x = expiredOnly[i]
      add(string.format("  %s%s|r%s%s", WHITE, x.name, x.n > 1 and (" (" .. x.n .. " stacks)") or "",
        x.lost > 0 and string.format("  %sdeposit lost %s|r", RED, money(x.lost)) or ""))
      local sales, returns = history(x.name)
      local dline, sell = depositLine(perItem[x.name:lower()], x.qty)
      if sell then
        add("     " .. dline)
      elseif sales == 0 and returns >= VENDOR_AFTER then
        add(string.format("     %snever sold in %d tries: vendor it|r", RED, returns))
      else
        add("     " .. repostText(x.name))
        if dline then add("     " .. dline) end
      end
    end
    if #expiredOnly > MAX_ROWS then add(GREY .. "  +" .. (#expiredOnly - MAX_ROWS) .. " more items|r") end
  end

  if #lines == 0 or (when and #lines == 1) then
    add(GREY .. "No new sales or returns since your last visit.|r")
  end

  local earned, lost = totals(perItem)
  add(" ")
  local where = (db and db.allRealms) and "all realms" or houseLabel()
  add(string.format("%sEarned%s|r  today %s%s|r  ·  7 days %s%s|r  ·  %s %s%s|r",
    GOLD, where and (" (" .. where .. ")") or "", GREEN, money(earned[1]), GREEN, money(earned[2]), date("%B"), GREEN, money(earned[3])))
  if tracked then
    add(string.format("%sDeposits lost|r  today %s%s|r  ·  7 days %s%s|r  ·  %s %s%s|r",
      GOLD, RED, money(lost[1]), RED, money(lost[2]), date("%B"), RED, money(lost[3])))
    local function net(v) return (v < 0 and RED .. "-" or GREEN) .. money(math.abs(v)) .. "|r" end
    add(string.format("%sAfter deposits|r  today %s  ·  7 days %s  ·  %s %s",
      GOLD, net(earned[1] - lost[1]), net(earned[2] - lost[2]), date("%B"), net(earned[3] - lost[3])))
  else
    add(GREY .. "Deposits: counted from your next auction post on.|r")
  end
  return table.concat(lines, "\n")
end


---------------------------------------------------------------------------
-- the short view: only the auction mail in your mailbox right now
---------------------------------------------------------------------------

-- "Auction successful: %s" -> a pattern that captures the item name
local function subjectPattern(fmt, fallback)
  fmt = type(fmt) == "string" and fmt or fallback
  local pat = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)")
  return "^" .. pat .. "$"
end

local SUBJECTS -- built on first use (the global strings exist by then)
local function subjects()
  if not SUBJECTS then
    SUBJECTS = {
      { "sold", subjectPattern(_G.AUCTION_SOLD_MAIL_SUBJECT, "Auction successful: %s") },
      { "expired", subjectPattern(_G.AUCTION_EXPIRED_MAIL_SUBJECT, "Auction expired: %s") },
      { "cancelled", subjectPattern(_G.AUCTION_REMOVED_MAIL_SUBJECT, "Auction cancelled: %s") },
    }
  end
  return SUBJECTS
end

-- The auction mail in the inbox now: { kind, item, qty, money }.
local function inbox()
  local out = {}
  if not (GetInboxNumItems and GetInboxHeaderInfo) then return out end
  local n = GetInboxNumItems() or 0
  for i = 1, n do
    local _, _, _, subject, gold, _, _, itemCount = GetInboxHeaderInfo(i)
    if subject then
      for _, s in ipairs(subjects()) do
        local name = subject:match(s[2])
        if name then
          local qty = tonumber(name:match(" %((%d+)%)$")) or itemCount or 1
          out[#out + 1] = { kind = s[1], item = baseName(name), qty = qty, money = gold or 0 }
          break
        end
      end
    end
  end
  return out
end

-- What to repost one at: undercut the lowest listing, else the usual price. Second value: the
-- prices are over 6 hours old.
local function repostPrice(name)
  local key = keyFor(name)
  if not key then return nil end
  local ok, data = pcall(GW.ItemData, key)
  local side = "A"
  if GW.House then
    local okH, h = pcall(GW.House)
    if okH and h and h.side then side = h.side end
  end
  local d = ok and data and (data[side] or data.N)
  if not d then return nil end
  local p = d.min and d.min > 0 and (GW.UndercutPrice and GW.UndercutPrice(d.min) or math.max(1, d.min - 1))
    or d.avg7 or d.avg30 or d.mv
  if not (p and p > 0) then return nil end
  return p, (d.at and now() - d.at > 6 * 3600) or false
end

-- What to do with one item that came back, as data: act = "vendor" (vendor = what a vendor pays,
-- tries = returns when it never sold) or "repost" (price, stale, ahead). Both views and /recap's text
-- make the same call (deposits first, then "never sold in N tries"), so they can't disagree.
local function backAction(name, qty, perItem)
  local pi = perItem and perItem[name:lower()]
  local item = {}
  local v = verdict(pi, qty)
  local sales, returns = history(name)
  item.id = pi and pi.id
  if v and v.sell then
    item.act, item.vendor, item.why = "vendor", v.vendor, v.why
  elseif sales == 0 and returns >= VENDOR_AFTER then
    local each = vendorPrice(pi and pi.id or name)
    item.act, item.tries = "vendor", returns
    item.vendor = each and each > 0 and each * (qty or 1) or nil
  else
    item.act = "repost"
    item.price, item.stale = repostPrice(name)
    if v and v.why == "ahead" then item.ahead = v.net end
  end
  return item
end

-- A sale letter holds the sale after the house's cut plus the deposit given back. Splits each
-- letter into those two with Goldwright's record (the same sale the full view counts), so both views
-- show what the item earned. Adds m.net and m.dep; a letter with no matching sale keeps its whole
-- amount as net.
local function splitSales(letters, depBack)
  local byItem, cutoff = {}, now() - 31 * 86400
  for _, e in ipairs(events()) do
    if e.kind == "sold" and e.item and (e.t or 0) >= cutoff then
      local name = baseName(e.item)
      local k = name:lower()
      byItem[k] = byItem[k] or {}
      table.insert(byItem[k], { net = (e.money or 0) - (e.cut or 0), qty = e.qty or 1,
        dep = depBack[evKey(e.kind, e.t, e.qty, name)] or 0 })
    end
  end
  for _, m in ipairs(letters) do
    local gold, best, score = m.money or 0, nil, nil
    for _, c in ipairs(byItem[m.item:lower()] or {}) do
      local left = gold - c.net
      if not c.used and left >= 0 then
        -- exact (sale + deposit back = the letter) beats same stack size beats closest
        local sc = (left == c.dep and 0 or 2) + (c.qty == (m.qty or 1) and 0 or 1) + left / 1e9
        if not score or sc < score then best, score = c, sc end
      end
    end
    if best then best.used = true; m.net, m.dep = best.net, gold - best.net
    else m.net, m.dep = gold, 0 end
  end
end

-- "This visit: +2g 88s from 21 sales": the gold the auction letters in this
-- mailbox visit pay out (what lands in your bags, deposits back included).
local function visitLine(mailList, depBack, tracked)
  local n, gold, dep = 0, 0, 0
  local sold = {}
  for _, m in ipairs(mailList) do
    if m.kind == "sold" then
      n, gold = n + 1, gold + (m.money or 0)
      sold[#sold + 1] = { item = m.item, qty = m.qty, money = m.money }
    end
  end
  if n == 0 then return nil end
  if tracked then
    pcall(splitSales, sold, depBack)
    for _, m in ipairs(sold) do dep = dep + (m.dep or 0) end
  end
  return string.format("%sThis visit:|r %s+%s|r  %sfrom %d sale%s%s|r", GOLD, GREEN, coins(gold), GREY, n, n == 1 and "" or "s",
    dep > 0 and (", incl. " .. coins(dep) .. " deposits back") or "")
end

-- One line per letter, then one summary line. Sales, what to do with what came back and the totals
-- are worked out as in the full view (plan), so the two never disagree.
local function short(mailList)
  local lines = {}
  local depBack, _, perItem, tracked = deposits()
  local head = visitLine(mailList, depBack, tracked)
  if head then lines[1] = head end
  local sold, back, net, dep = {}, {}, 0, 0
  for _, m in ipairs(mailList) do
    if m.kind == "sold" then sold[#sold + 1] = { item = m.item, qty = m.qty, money = m.money }
    else back[#back + 1] = m end
  end
  pcall(splitSales, sold, depBack)
  for _, m in ipairs(sold) do net, dep = net + (m.net or m.money or 0), dep + (m.dep or 0) end
  if not tracked then dep = 0 end -- the full view only counts deposits once it has seen you post
  table.sort(sold, function(a, b) return (a.net or a.money or 0) > (b.net or b.money or 0) end)
  local SHOW = 5
  for i = 1, math.min(SHOW, #sold) do
    local m = sold[i]
    local profit = CoinwiseCrafts and CoinwiseCrafts.LetterProfit and CoinwiseCrafts.LetterProfit(m.item, m.net or m.money, m.qty)
    lines[#lines + 1] = string.format("%sSold|r  %s%s|r%s  %s%s", GOLD, WHITE, m.item, (m.qty or 1) > 1 and (" x" .. m.qty) or "",
      GREEN .. coins(m.net or m.money) .. "|r", profit and ("  " .. GREY .. "profit|r " .. profit) or "")
  end
  if #sold > SHOW then
    lines[#lines + 1] = string.format("%s+%d more sales|r", GREY, #sold - SHOW)
  end
  -- returns grouped by item (several stacks of one item = one line), most first
  local byItem, order = {}, {}
  for _, m in ipairs(back) do
    local x = byItem[m.item]
    if not x then x = { item = m.item, qty = 0, n = 0, expired = false }; byItem[m.item] = x; order[#order + 1] = x end
    x.qty, x.n = x.qty + (m.qty or 1), x.n + 1
    if m.kind == "expired" then x.expired = true end
  end
  for _, x in ipairs(order) do
    if x.expired then
      local ok, a = pcall(backAction, x.item, x.qty, perItem)
      x.act = ok and a or nil
    end
  end
  -- what to vendor first (it's the one thing to do now), then most stacks
  local function vend(x) return x.act and x.act.act == "vendor" and 1 or 0 end
  table.sort(order, function(a, b)
    if vend(a) ~= vend(b) then return vend(a) > vend(b) end
    return a.n > b.n or (a.n == b.n and a.qty > b.qty)
  end)
  local SHOW_BACK = 4
  for i = 1, math.min(SHOW_BACK, #order) do
    local x = order[i]
    local a, todo = x.act, nil
    if a and a.act == "vendor" then
      todo = RED .. "vendor it" .. (a.vendor and (" for " .. coins(a.vendor)) or "") .. "|r"
    elseif a and a.price then
      todo = GREEN .. "repost at " .. coins(a.price) .. "|r" .. GREY .. " each|r"
    end
    lines[#lines + 1] = string.format("%s%s|r  %s%s|r%s%s", GOLD, x.expired and "Came back" or "Cancelled",
      WHITE, x.item, x.qty > 1 and (" x" .. x.qty) or "", todo and ("  " .. todo) or "")
  end
  if #order > SHOW_BACK then
    local rest = {}
    for i = SHOW_BACK + 1, #order do rest[#rest + 1] = order[i].item end
    local names = table.concat(rest, ", ", 1, math.min(3, #rest))
    lines[#lines + 1] = string.format("%s+%d more came back: %s%s|r", GREY, #order - SHOW_BACK, names, #rest > 3 and ", ..." or "")
  end
  local unsold = #order
  if #lines == 0 then lines[1] = GREY .. "No auction mail in your mailbox.|r" end
  -- the same totals as the full view's last line: after deposits once deposits are being noted
  local earned, lost = totals(perItem)
  local function sum(i)
    local v = earned[i] - (tracked and lost[i] or 0)
    return (v < 0 and RED or GREEN) .. coins(v) .. GREY
  end
  lines[#lines + 1] = string.format("%s%s %s  ·  7 days %s%s|r", GREY, tracked and "After deposits: today" or "Today",
    sum(1), sum(2), unsold > 0 and string.format("  ·  %d back unsold", unsold) or "")
  return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- the action-first panel: the same facts as build(), as data Coinwise.lua lays out by what to do
---------------------------------------------------------------------------

-- sold: { name, qty, net } best first; back: what came back unsold, each with backAction's fields.
local function plan(list)
  local depBack, depLost, perItem, tracked = deposits()
  local g = group(list or {}, depBack, depLost)
  local out = { soldCount = g.soldCount, soldNet = g.soldNet, depBack = g.backTotal, sold = g.sold,
    back = {}, backLost = 0, tracked = tracked }
  for _, x in ipairs(g.expired) do
    local item = backAction(x.name, x.qty, perItem)
    item.name, item.qty, item.stacks, item.lost = x.name, x.qty, x.n, x.lost
    out.backLost = out.backLost + x.lost
    out.back[#out.back + 1] = item
  end
  out.earned, out.lost = totals(perItem)
  out.where = (db and db.allRealms) and "all realms" or houseLabel()
  return out
end

-- the items that lost the most in deposits this month, for /recap lost
local function lostThisMonth()
  local _, _, perItem, tracked = depositBook()
  if not tracked then return nil end
  local month, rows = date("%Y-%m"), {}
  for _, pi in pairs(perItem) do
    local m = 0
    for _, l in ipairs(pi.lostAt or {}) do
      if date("%Y-%m", l.t or 0) == month then m = m + l.dep end
    end
    if m > 0 then rows[#rows + 1] = { pi = pi, m = m } end
  end
  table.sort(rows, function(a, b) return a.m > b.m end)
  return rows
end

---------------------------------------------------------------------------
-- for Coinwise.lua
---------------------------------------------------------------------------

local function copy(t)
  if type(t) ~= "table" then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = copy(v) end
  return o
end

CoinwiseRecap = {
  -- root = CoinwiseDB. Copies MailRecap's saved data the first time (posts, settings, last visit).
  Init = function(root)
    GW = _G.Goldwright
    if not root.recap then
      root.recap = copy(_G.MailRecapDB) or {}
      root.recap.migratedAt = _G.MailRecapDB and now() or nil
    end
    db = root.recap
    pcall(prunePosts)
    pcall(snapshot)
  end,
  DB = function() return db end,
  Snapshot = function() return snapshot() end,
  HasSnapshot = function() return before ~= nil end,
  NewEvents = function() return newEvents() end,
  Build = function(list, when) return build(list, when) end,
  Inbox = function() return inbox() end,
  Short = function(mailList) return short(mailList) end,
  VisitLine = function(mailList)
    local depBack, _, _, tracked = deposits()
    return visitLine(mailList, depBack, tracked)
  end,
  Plan = function(list) return plan(list) end,
  Deposits = function() return deposits() end,
  Lost = lostThisMonth,
  Money = money,
  HouseKey = houseKey,
  HouseLabel = houseLabel,
  Colors = { GREY = GREY, GOLD = GOLD, GREEN = GREEN, RED = RED, WHITE = WHITE },
  PostMade = function() return postMade() end,
  PostHeld = function() return postHeld() end,
  PostFailed = function() return postFailed() end,
  AuctionClosed = function()
    later(5, function() if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then wipe(pending) end end)
  end,
}
