-- Coinwise: gold insights from your own auction sales.
--   Report    this week's gold after the AH cut and lost deposits, gold by day, best sellers,
--             and what to stop posting
--   Farm      each zone you loot in, priced at market value AND by what its loot really sold for,
--             so you can see which farm spot pays per hour once the loot sells
--   Time      when your auctions sell (day x time of day), the best window, and whether now is slow
--   Alerts    items you sell whose auction price is well above or below what you usually get
--   Mailbox   one panel beside the mailbox: what sold and came back since your last visit, your
--             earnings and lost deposits (the old MailRecap, now part of Coinwise), and a
--             restock list. Its full view leads with what to do: vendor, post, bank trip, farm
--   Sell list the mailbox's Vendor now items, remembered: at a merchant a panel lists them with what
--             they sell for, and "Sell these" sells them after you confirm
--   Tooltips  a couple of Coinwise lines on items you sell; chat notes at login; minimap button
--
-- Sales, returns and prices come from Goldwright (GoldwrightDB.ledger and its price data), only read.
-- Deposits are noted as you post (Recap.lua, CoinwiseDB.recap.posts). Only the realm house
-- you're playing on counts (e.g. Roleplay Horde) unless you type /cw all.
--
-- With EllesmereUI installed, every window is skinned through its public skinning API and follows
-- your theme: accent color, background and font, live.
--
-- /cw            open or close the window        /cw report|farm|time|alerts   open a tab
-- /cw all|here   count every realm / only this one
-- /cw mail on|off, /cw tips on|off, /cw chat on|off, /cw button on|off, /cw sell on|off
-- /cw sell       the sell list in chat; /cw sell clear empties it
-- /recap         the mailbox panel again; /recap off|on, /recap lost, /recap all|here

local ADDON = ...
local CW = {}
_G.Coinwise = CW

local SAME_LISTING = 120   -- returns of one item this close together are one listing (seconds)
local MATCH_SLACK = 120    -- a sale can't be from a post made after it (allowing for rounded mail times)
local KEEP_LOOT = 30 * 86400
local MAX_LOOT = 20000
local FARM_GAP = 300       -- loot this close together in one zone counts as farming time between them
local FARM_MIN = 10 * 60   -- zones farmed less than this are left off the Farm tab

local db       -- CoinwiseDB
local GW       -- Goldwright's namespace
local skin     -- EllesmereUI skinning facade, when EllesmereUI is installed and skinning is on

---------------------------------------------------------------------------
-- small helpers
---------------------------------------------------------------------------

local function now() return (GetServerTime and GetServerTime()) or time() end
local function later(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end end

local GREY, GOLD, GREEN, RED, WHITE, ORANGE = "|cff9d9d9d", "|cffffd200", "|cff7fd36a", "|cffff8a5c", "|cffffffff", "|cffe8a06a"
local DIM = "|cff8c8c8c"

-- 12345 copper -> "1g 23s" with WoW's coin colors (copper only shown under 1 gold).
local function money(c, plain)
  c = math.floor((c or 0) + 0.5)
  local neg = c < 0
  if neg then c = -c end
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  local G, S, C = "|cffffd100", "|cffd4d4dc", "|cffe08a4f"
  if plain then G, S, C = "", "", "" end
  local E = plain and "" or "|r"
  if g > 0 then out[#out + 1] = G .. g .. "g" .. E end
  if s > 0 then out[#out + 1] = S .. s .. "s" .. E end
  if g == 0 and (cp > 0 or #out == 0) then out[#out + 1] = C .. cp .. "c" .. E end
  return (neg and "-" or "") .. table.concat(out, " ")
end
CW.money = money

local function ago(sec)
  if sec < 3600 then return math.max(1, math.floor(sec / 60)) .. "m" end
  if sec < 86400 then return math.floor(sec / 3600) .. "h" end
  return math.floor(sec / 86400) .. "d"
end

local function dur(sec)
  sec = math.floor(sec or 0)
  local h, m = math.floor(sec / 3600), math.floor(sec / 60) % 60
  if h > 0 then return string.format("%dh %02dm", h, m) end
  return m .. "m"
end

local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local function itemInfo(x)
  if not (x and getInfo) then return nil end
  local ok, name, link, quality, _, _, _, _, _, _, _, sell, _, _, bind = pcall(getInfo, x)
  if ok and name then return name, link, quality, sell, bind end
end

local function qualityColor(q)
  local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c and c.hex then return c.hex end
  if q == 0 then return "|cff9d9d9d" elseif q == 2 then return "|cff1eff00" elseif q == 3 then return "|cff0070dd"
  elseif q == 4 then return "|cffa335ee" end
  return WHITE
end

-- An item name coloured by its quality, when the game has the item cached.
local function itemText(name)
  local _, _, q = itemInfo(name)
  return qualityColor(q) .. name .. "|r"
end

local function count(name, id)
  local x = id or name
  if not (x and GetItemCount) then return 0, 0 end
  local okB, bags = pcall(GetItemCount, x, false)
  local okA, all = pcall(GetItemCount, x, true)
  bags = okB and tonumber(bags) or 0
  all = okA and tonumber(all) or bags
  return bags, math.max(0, all - bags)
end

-- Monday 00:00 (local time) of the week that holds t.
local function weekStart(t)
  local d = date("*t", t)
  local back = (d.wday + 5) % 7 -- days since Monday
  return time({ year = d.year, month = d.month, day = d.day - back, hour = 0, min = 0, sec = 0 })
end
CW.weekStart = weekStart

-- Day of week, Monday = 1 .. Sunday = 7.
local function weekday(t) return (date("*t", t).wday + 5) % 7 + 1 end

-- Time of day in six blocks starting at 6 AM: 6-10a, 10a-2p, 2-6p, 6-10p, 10p-2a, 2-6a.
local BLOCKS = { "6-10a", "10a-2p", "2-6p", "6-10p", "10p-2a", "2-6a" }
local BLOCK_LONG = { "6-10 AM", "10 AM-2 PM", "2-6 PM", "6-10 PM", "10 PM-2 AM", "2-6 AM" }
local DAYS = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
local function block(t)
  local h = date("*t", t).hour
  return math.floor(((h - 6) % 24) / 4) + 1
end

---------------------------------------------------------------------------
-- Goldwright's sales record (read-only)
---------------------------------------------------------------------------

local CODE = { s = "sold", b = "bought", e = "expired", c = "cancelled" }

local function houseKey()
  if not (GW and GW.LedgerHouseKey) then return nil end
  local ok, hk = pcall(GW.LedgerHouseKey)
  return ok and hk or nil
end

local function houseSide()
  if GW and GW.House then
    local ok, h = pcall(GW.House)
    if ok and h and h.side then return h.side end
  end
  return "A"
end

local function houseLabel()
  if db and db.allRealms then return "all realms" end
  if not (GW and GW.House) then return nil end
  local ok, h = pcall(GW.House)
  if not (ok and h and h.ruleset) then return nil end
  local side = GW.HOUSE_NAMES and GW.HOUSE_NAMES[h.side] or h.side
  return h.ruleset .. " " .. (side or "")
end

local function counts(e, hk)
  if (db and db.allRealms) or not hk then return true end
  return e.hk == hk
end

local function rawEvents()
  local d = GoldwrightDB and GoldwrightDB.ledger
  if not d then return {}, 0 end
  if d.events then return d.events, #d.events end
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
  return out, #(d.packed or {})
end

-- A returned stack is recorded twice: "Tin Ore (10)" with 10 and again with 1. The second is a copy.
local function isCopy(e)
  if e.kind ~= "expired" and e.kind ~= "cancelled" then return false end
  local n = e.item and tonumber(e.item:match(" %((%d+)%)$"))
  return n ~= nil and n > 1 and e.qty == 1
end

local function baseName(item) return item and (item:gsub(" %(%d+%)$", "")) end

---------------------------------------------------------------------------
-- prices (Goldwright's market data)
---------------------------------------------------------------------------

local byName

local function keyFor(name)
  if not (GW and name) then return nil end
  local lower = name:lower()
  if not byName then
    byName = {}
    local ok, data = pcall(function() return GW.ItemNames and GW.ItemNames.FromData and GW.ItemNames.FromData() end)
    for id, n in pairs(ok and data or {}) do
      if type(n) == "string" then byName[n:lower()] = id end
    end
    for id, n in pairs(GoldwrightDB and GoldwrightDB.seenNames or {}) do
      if type(n) == "string" then byName[n:lower()] = id end
    end
  end
  if byName[lower] then return byName[lower] end
  if GW.ItemNames and GW.ItemNames.Match then
    local ok, list = pcall(GW.ItemNames.Match, name, 12)
    for _, m in ipairs(ok and list or {}) do
      if type(m.name) == "string" and m.name:lower() == lower then
        byName[lower] = m.key
        return m.key
      end
    end
  end
  local _, link = itemInfo(name)
  local id = link and tonumber(link:match("item:(%d+)"))
  if id then byName[lower] = id end
  return id
end

-- Goldwright's data for an item on this side: { min = lowest listing, mv, avg7, at = scan time }.
local function market(name, key)
  key = key or keyFor(name)
  if not (key and GW and GW.ItemData) then return nil end
  local ok, data = pcall(GW.ItemData, key)
  local d = ok and data and (data[houseSide()] or data.N)
  return d, key
end

-- What to post one at: undercut the lowest listing, else the usual price.
local function postPrice(name)
  local d = market(name)
  if not d then return nil end
  if d.min and d.min > 0 then
    return (GW.UndercutPrice and select(2, pcall(GW.UndercutPrice, d.min))) or math.max(1, d.min - 1), d
  end
  local p = d.avg7 or d.avg30 or d.mv
  if p and p > 0 then return p, d end
end

-- Market value of one, for pricing farm loot.
local function marketValue(name, id)
  local d = market(name, id)
  if not d then return nil end
  local p = d.mv or d.avg7 or d.avg30 or d.min
  if GW.RecentPrice and id then
    local ok, r = pcall(GW.RecentPrice, id, houseSide())
    if ok and r and r > 0 then p = r end
  end
  return p
end

---------------------------------------------------------------------------
-- the model: everything the tabs show, rebuilt when the record changes
---------------------------------------------------------------------------

local model, modelSize, modelAt, modelHK

-- Deposits noted at posting (Recap.lua), matched oldest first to what became of each post.
-- Fills item.lost / lostAt, and saleWait (seconds from posting to selling) per item.
local function matchDeposits(list, items, hk)
  local rdb = CoinwiseRecap and CoinwiseRecap.DB()
  local posts = rdb and rdb.posts
  if type(posts) ~= "table" or #posts == 0 then return false end
  local queue, any = {}, false
  for _, p in ipairs(posts) do
    if p.item and p.t and counts(p, hk) then
      any = true
      local k = p.item:lower()
      queue[k] = queue[k] or {}
      table.insert(queue[k], { t = p.t, left = p.qty or 1, each = (p.dep or 0) / math.max(1, p.qty or 1), id = p.id })
    end
  end
  for _, e in ipairs(list) do
    if e.kind ~= "bought" and e.name then
      local it = items[e.name:lower()]
      local need, dep, firstPost = e.qty or 1, 0, nil
      for _, p in ipairs(queue[e.name:lower()] or {}) do
        if need <= 0 then break end
        if p.left > 0 and p.t <= (e.t or 0) + MATCH_SLACK then
          local n = math.min(need, p.left)
          p.left, need, dep = p.left - n, need - n, dep + n * p.each
          firstPost = firstPost or p.t
          if it then it.id = it.id or p.id end
        end
      end
      if it and dep > 0 and e.kind ~= "sold" then
        it.lost = it.lost + dep
        it.lostAt[#it.lostAt + 1] = { t = e.t, dep = dep }
      end
      if it and e.kind == "sold" and firstPost then
        it.waits[#it.waits + 1] = math.max(0, e.t - firstPost)
      end
    end
  end
  -- What's still up: posted in the last 2 days and not sold or back yet.
  for k, q in pairs(queue) do
    local it = items[k]
    if it then
      it.listed = 0
      for _, p in ipairs(q) do
        if p.left > 0 and now() - p.t < 2 * 86400 then it.listed = it.listed + p.left end
      end
    end
  end
  return any
end

local function buildModel()
  local hk = houseKey()
  local raw = rawEvents()
  local list = {}
  for _, e in ipairs(raw) do
    if e.t and counts(e, hk) and not isCopy(e) and e.kind ~= "bought" then
      list[#list + 1] = { kind = e.kind, t = e.t, qty = e.qty or 1, money = e.money or 0, cut = e.cut or 0,
        name = baseName(e.item) }
    end
  end
  table.sort(list, function(a, b) return a.t < b.t end)

  local items = {}
  local lastBack = {}
  for _, e in ipairs(list) do
    local k = e.name:lower()
    local it = items[k]
    if not it then
      it = { name = e.name, sales = 0, soldQty = 0, net = 0, returns = 0, lost = 0, lostAt = {}, waits = {},
        each = {}, saleTimes = {} }
      items[k] = it
    end
    if e.kind == "sold" then
      e.net = e.money - e.cut
      it.sales, it.soldQty, it.net = it.sales + 1, it.soldQty + e.qty, it.net + e.net
      it.each[#it.each + 1] = { t = e.t, p = e.money / math.max(1, e.qty) }
      it.saleTimes[#it.saleTimes + 1] = e.t
      it.lastSale = e.t
    elseif e.kind == "expired" then
      local l = lastBack[k]
      if not (l and e.t - l < SAME_LISTING) then
        it.returns = it.returns + 1
        e.listing = true
      end
      lastBack[k] = e.t
    end
  end
  local tracked = matchDeposits(list, items, hk)
  model = { list = list, items = items, tracked = tracked, hk = hk }
  return model
end

local function getModel()
  local d = GoldwrightDB and GoldwrightDB.ledger
  local size = d and (d.events and #d.events or #(d.packed or {})) or 0
  local rdb = CoinwiseRecap and CoinwiseRecap.DB()
  local posts = rdb and rdb.posts and #rdb.posts or 0
  local hk = houseKey()
  if not model or size + posts * 100000 ~= modelSize or hk ~= modelHK or now() - (modelAt or 0) > 120
    or (db and db.allRealms) ~= model.all then
    buildModel()
    model.all = db and db.allRealms
    modelSize, modelAt, modelHK = size + posts * 100000, now(), hk
  end
  return model
end
CW.getModel = getModel

-- Typical gross price of one, from your own sales (median of the last 60 days, else all time).
local function usualEach(it)
  local cutoff = now() - 60 * 86400
  local ps = {}
  for _, x in ipairs(it.each) do if x.t >= cutoff then ps[#ps + 1] = x.p end end
  if #ps < 2 then ps = {} for _, x in ipairs(it.each) do ps[#ps + 1] = x.p end end
  if #ps == 0 then return nil, 0 end
  table.sort(ps)
  local n = #ps
  local med = (n % 2 == 1) and ps[(n + 1) / 2] or (ps[n / 2] + ps[n / 2 + 1]) / 2
  return med, n
end

local function median(t)
  if #t == 0 then return nil end
  local c = {}
  for i, v in ipairs(t) do c[i] = v end
  table.sort(c)
  local n = #c
  return (n % 2 == 1) and c[(n + 1) / 2] or (c[n / 2] + c[n / 2 + 1]) / 2
end

---------------------------------------------------------------------------
-- Report: one week (Monday to Sunday)
---------------------------------------------------------------------------

function CW.Report(offset)
  local m = getModel()
  local start = weekStart(now()) + (offset or 0) * 7 * 86400
  -- DST-safe: snap to the Monday that holds start + 12h
  start = weekStart(start + 43200)
  local stop = weekStart(start + 7 * 86400 + 43200)
  local prevStart = weekStart(start - 7 * 86400 + 43200)
  local r = { start = start, stop = stop, days = { 0, 0, 0, 0, 0, 0, 0 }, earned = 0, lost = 0, sold = 0,
    returned = 0, prevEarned = 0, prevLost = 0, best = {}, stop = stop, tracked = m.tracked }
  local per = {}
  for _, e in ipairs(m.list) do
    if e.t >= start and e.t < stop then
      if e.kind == "sold" then
        r.earned, r.sold = r.earned + e.net, r.sold + 1
        local d = weekday(e.t)
        r.days[d] = r.days[d] + e.net
        local p = per[e.name] or { name = e.name, net = 0, qty = 0, n = 0 }
        p.net, p.qty, p.n = p.net + e.net, p.qty + e.qty, p.n + 1
        per[e.name] = p
      elseif e.kind == "expired" and e.listing then
        r.returned = r.returned + 1
      end
    elseif e.kind == "sold" and e.t >= prevStart and e.t < start then
      r.prevEarned = r.prevEarned + e.net
    end
  end
  for _, it in pairs(m.items) do
    for _, l in ipairs(it.lostAt) do
      if l.t >= start and l.t < stop then r.lost = r.lost + l.dep
      elseif l.t >= prevStart and l.t < start then r.prevLost = r.prevLost + l.dep end
    end
  end
  for _, p in pairs(per) do r.best[#r.best + 1] = p end
  table.sort(r.best, function(a, b) return a.net > b.net end)
  r.kept = r.earned - r.lost
  r.prevKept = r.prevEarned - r.prevLost
  local listings = r.sold + r.returned
  r.rate = listings > 0 and r.sold / listings or nil

  -- Stop posting: the last 30 days, items that keep coming back or cost more in deposits than they made.
  local cutoff = now() - 30 * 86400
  local stopList = {}
  local recent = {}
  for _, e in ipairs(m.list) do
    if e.t >= cutoff then
      local x = recent[e.name] or { sales = 0, back = 0, net = 0 }
      if e.kind == "sold" then x.sales, x.net = x.sales + 1, x.net + e.net
      elseif e.kind == "expired" and e.listing then x.back = x.back + 1 end
      recent[e.name] = x
    end
  end
  for _, it in pairs(m.items) do
    local x = recent[it.name] or { sales = 0, back = 0, net = 0 }
    local sales, back, net, lost = x.sales, x.back, x.net, 0
    for _, l in ipairs(it.lostAt) do if l.t >= cutoff then lost = lost + l.dep end end
    local why
    if sales == 0 and back >= 2 then
      why = string.format("0 sold, back %d times", back) .. (lost > 0 and (", " .. money(lost, true) .. " lost") or "")
    elseif lost > 0 and net - lost < 0 then
      why = net == 0 and string.format("0 sold, %s lost in deposits", money(lost, true))
        or string.format("deposits %s, more than its sales (%s)", money(lost, true), money(net, true))
    elseif back >= 3 and sales > 0 and sales / (sales + back) < 0.25 then
      why = string.format("%d of %d sold", sales, sales + back)
    end
    if why then stopList[#stopList + 1] = { name = it.name, why = why, score = back - sales + lost / 100 } end
  end
  table.sort(stopList, function(a, b) return a.score > b.score end)
  r.stopPosting = stopList

  -- The best day, for the note under the chart.
  local bd, bv = nil, 0
  for i = 1, 7 do if r.days[i] > bv then bd, bv = i, r.days[i] end end
  r.bestDay = bd
  if bd then
    local top, tv = nil, 0
    for _, e in ipairs(m.list) do
      if e.kind == "sold" and e.t >= start and e.t < stop and weekday(e.t) == bd and e.net > tv then top, tv = e.name, e.net end
    end
    r.bestDayItem = top
  end
  return r
end

---------------------------------------------------------------------------
-- Farm: loot noted by zone, valued at market and by what really sold
---------------------------------------------------------------------------

local function noteLoot(entry)
  if not db then return end
  db.loot = db.loot or {}
  local l = db.loot
  l[#l + 1] = entry
  if #l > MAX_LOOT then table.remove(l, 1) end
end

local function pruneLoot()
  if not (db and db.loot) then return end
  local keep, cutoff = {}, now() - KEEP_LOOT
  for _, x in ipairs(db.loot) do if (x.t or 0) >= cutoff then keep[#keep + 1] = x end end
  db.loot = keep
end

function CW.Farm()
  local m = getModel()
  local loot = {}
  for i, x in ipairs(db and db.loot or {}) do loot[i] = x end
  table.sort(loot, function(a, b) return (a.t or 0) < (b.t or 0) end)
  local hk = m.hk
  local zones, order = {}, {}
  local since
  local looted = {} -- lower name -> units looted (all zones)
  local lastT = {}  -- zone -> time of last loot
  for _, x in ipairs(loot) do
    if x.t and x.z and ((db and db.allRealms) or not hk or x.hk == hk or not x.hk) then
      since = since and math.min(since, x.t) or x.t
      local z = zones[x.z]
      if not z then
        z = { zone = x.z, time = 0, priced = 0, cash = 0, items = {} }
        zones[x.z] = z
        order[#order + 1] = z
      end
      local lt = lastT[x.z]
      if lt and x.t - lt <= FARM_GAP then z.time = z.time + (x.t - lt) else z.time = z.time + 30 end
      lastT[x.z] = x.t
      if x.c then
        z.cash = z.cash + x.c
      elseif x.n then
        local k = x.n:lower()
        local zi = z.items[k] or { name = x.n, id = x.id, q = 0, vendorOnly = x.v0, vendor = x.vp or 0 }
        zi.q = zi.q + (x.q or 1)
        z.items[k] = zi
        looted[k] = (looted[k] or 0) + (x.q or 1)
      end
    end
  end
  -- What one looted unit really turned into: sales of it since farming started, less deposits lost,
  -- spread over every unit looted (or sold, if you sold more than you looted here).
  local realEach = {}
  for k, n in pairs(looted) do
    local it = m.items[k]
    if it and since then
      local net, units, lost = 0, 0, 0
      for _, e in ipairs(m.list) do
        if e.kind == "sold" and e.t >= since and e.name:lower() == k then net, units = net + e.net, units + e.qty end
      end
      for _, l in ipairs(it.lostAt) do if l.t >= since then lost = lost + l.dep end end
      realEach[k] = math.max(0, net - lost) / math.max(n, units)
    else
      realEach[k] = 0
    end
  end
  local out = {}
  for _, z in ipairs(order) do
    local real, priced, unsold = z.cash, z.cash, 0
    for k, zi in pairs(z.items) do
      local each
      if zi.vendorOnly then
        each = zi.vendor
        real = real + zi.q * zi.vendor -- greys and soulbound go to a vendor
      else
        each = marketValue(zi.name, zi.id) or zi.vendor or 0
        local r = realEach[k] or 0
        -- nothing sold yet and it's cheap: it was probably vendored, count the vendor price
        if r == 0 and (m.items[k] == nil) and each <= (zi.vendor or 0) * 1.5 then r = zi.vendor or 0 end
        real = real + zi.q * r
      end
      priced = priced + zi.q * (each or 0)
    end
    z.priced, z.real = priced, real
    z.unsold = math.max(0, priced - real)
    local hrs = math.max(z.time, 60) / 3600
    z.pricedHr, z.realHr = priced / hrs, real / hrs
    local top, tq = nil, 0
    for _, zi in pairs(z.items) do
      local v = zi.q * (zi.vendorOnly and zi.vendor or (marketValue(zi.name, zi.id) or 0))
      if v > tq then top, tq = zi.name, v end
    end
    z.top = top
    if z.time >= FARM_MIN then out[#out + 1] = z end
  end
  table.sort(out, function(a, b) return a.realHr > b.realHr end)
  local total = 0
  for _, z in ipairs(out) do total = total + z.time end
  return { zones = out, since = since, total = total }
end

---------------------------------------------------------------------------
-- Time: when sales happen
---------------------------------------------------------------------------

function CW.Times()
  local m = getModel()
  local cutoff = now() - 30 * 86400
  local grid, n = {}, 0
  for d = 1, 7 do grid[d] = { 0, 0, 0, 0, 0, 0 } end
  local perItem = {}
  for _, e in ipairs(m.list) do
    if e.kind == "sold" and e.t >= cutoff then
      local d, b = weekday(e.t), block(e.t)
      grid[d][b] = grid[d][b] + 1
      n = n + 1
      local p = perItem[e.name] or { name = e.name, n = 0, blocks = { 0, 0, 0, 0, 0, 0 }, wkend = 0 }
      p.n = p.n + 1
      p.blocks[b] = p.blocks[b] + 1
      if d >= 6 then p.wkend = p.wkend + 1 end
      perItem[e.name] = p
    end
  end
  local max, bestD, bestB = 0, nil, nil
  for d = 1, 7 do for b = 1, 6 do if grid[d][b] > max then max, bestD, bestB = grid[d][b], d, b end end end
  -- the best block across the week, and weekend vs weekday for it
  local byBlock = { 0, 0, 0, 0, 0, 0 }
  for d = 1, 7 do for b = 1, 6 do byBlock[b] = byBlock[b] + grid[d][b] end end
  local topB, topBN = 1, -1
  for b = 1, 6 do if byBlock[b] > topBN then topB, topBN = b, byBlock[b] end end
  local wkend = grid[6][topB] + grid[7][topB]
  local cur = { d = weekday(now()), b = block(now()) }
  cur.n = grid[cur.d][cur.b]
  local nonzero, sum = 0, 0
  for d = 1, 7 do for b = 1, 6 do sum = sum + grid[d][b]; if grid[d][b] > 0 then nonzero = nonzero + 1 end end end
  local avg = nonzero > 0 and sum / 42 or 0
  cur.state = (n < 15 and "few") or (cur.n >= avg * 1.4 and "busy") or (cur.n <= avg * 0.6 and "slow") or "normal"
  local items = {}
  for _, p in pairs(perItem) do items[#items + 1] = p end
  table.sort(items, function(a, b) return a.n > b.n end)
  for _, p in ipairs(items) do
    local bb, bn = 1, -1
    for b = 1, 6 do if p.blocks[b] > bn then bb, bn = b, p.blocks[b] end end
    p.bestBlock = bb
    p.weekend = p.wkend * 7 >= p.n * 2 * 1.3 -- clearly more than its share on Sat/Sun
    local it = m.items[p.name:lower()]
    p.wait = it and median(it.waits)
  end
  return { grid = grid, n = n, max = max, bestD = bestD, bestB = bestB, topBlock = topB, topBlockN = topBN,
    weekendShare = topBN > 0 and wkend / topBN or 0, cur = cur, items = items }
end

---------------------------------------------------------------------------
-- Alerts: auction prices vs what you usually get
---------------------------------------------------------------------------

function CW.Alerts()
  local m = getModel()
  local thr = (db and db.alertPct or 40) / 100
  local up, down, newest = {}, {}, nil
  for _, it in pairs(m.items) do
    local usual, n = usualEach(it)
    if usual and n >= 2 and usual >= 5 then
      local d, key = market(it.name)
      if d and d.min and d.min > 0 and (not d.at or now() - d.at < 3 * 86400) then
        if d.at then newest = math.max(newest or 0, d.at) end
        local change = d.min / usual - 1
        -- One silly listing can set the AH minimum (a 30c feather posted at 15s).
        -- A big jump only counts when Goldwright's market value agrees, and a
        -- rise has to be worth at least 50c a piece.
        local mv = d.avg7 or d.mv
        if change >= 3 and not (mv and mv / usual - 1 >= thr) then change = 0 end
        if change >= thr and d.min - usual < 50 then change = 0 end
        local id = type(key) == "number" and key or nil
        local bags, bank = count(it.name, id)
        local row = { name = it.name, usual = usual, now = d.min, change = change, bags = bags, bank = bank, at = d.at }
        if change >= thr then
          if not (db and db.alertOwned) or bags + bank > 0 then up[#up + 1] = row end
        elseif change <= -math.min(thr, 0.25) then
          down[#down + 1] = row
        end
      end
    end
  end
  table.sort(up, function(a, b) return a.change > b.change end)
  table.sort(down, function(a, b) return a.change < b.change end)
  for _, r in ipairs(up) do
    if r.bags > 0 then r.todo = string.format("post now: %d in bags", r.bags)
    elseif r.bank > 0 then r.todo = string.format("post your %d in the bank", r.bank)
    else r.todo = "farm it: you have none" end
  end
  for _, r in ipairs(down) do
    r.todo = (r.bags + r.bank > 0) and "hold yours for now" or "don't farm it this week"
  end
  return { up = up, down = down, scanned = newest, thr = thr }
end

---------------------------------------------------------------------------
-- Restock: what sold recently and what you have left to post
---------------------------------------------------------------------------

function CW.Restock()
  local m = getModel()
  local cutoff = now() - 7 * 86400
  local rows = {}
  local weekNet = {}
  for _, e in ipairs(m.list) do
    if e.kind == "sold" and e.t >= cutoff then weekNet[e.name] = (weekNet[e.name] or 0) + e.net end
  end
  for _, it in pairs(m.items) do
    if it.lastSale and it.lastSale >= cutoff then
      local _, link = itemInfo(it.name)
      local id = it.id or (link and tonumber(link:match("item:(%d+)")))
      local bags, bank = count(it.name, id)
      local week = weekNet[it.name] or 0
      local price = postPrice(it.name)
      local n7 = 0
      for _, t in ipairs(it.saleTimes) do if t >= cutoff then n7 = n7 + 1 end end
      -- something you can post again, or something that keeps selling (worth farming more)
      if bags + bank > 0 or n7 >= 2 then
        rows[#rows + 1] = { name = it.name, bags = bags, bank = bank, listed = it.listed, week = week, price = price,
          soldOut = it.listed == 0 }
      end
    end
  end
  -- sold out and you have more: first; then the rest of what sold, by what it earned
  local function rank(x)
    local have = x.bags + x.bank > 0
    if x.soldOut and have then return 3 elseif have then return 2 elseif x.soldOut then return 1 end
    return 0
  end
  table.sort(rows, function(a, b)
    local ra, rb = rank(a), rank(b)
    if ra ~= rb then return ra > rb end
    return a.week > b.week
  end)
  return rows
end

-- Earned (net) since a time, all items.
local function earnedSince(t)
  local m = getModel()
  local s = 0
  for _, e in ipairs(m.list) do if e.kind == "sold" and e.t >= t then s = s + e.net end end
  return s
end
CW.earnedSince = earnedSince

local function todayStart()
  local d = date("*t")
  return time({ year = d.year, month = d.month, day = d.day, hour = 0 })
end

---------------------------------------------------------------------------
-- looks: EllesmereUI's theme when it's there, a matching dark look when it isn't
---------------------------------------------------------------------------

local ACC = { 0.863, 0.655, 0.498 }  -- EllesmereUI Forever's soft bronze, the default
local DARK = { 0.110, 0.098, 0.082 }
local accentMarks = {} -- { tex = texture, f = 0..1 mix with DARK, a = alpha }
local FONT, FLAG

local function font()
  if not FONT then
    if skin and skin.GetFont then
      local ok, p, f = pcall(skin.GetFont)
      if ok and p then FONT, FLAG = p, f or "" end
    end
    if not FONT then FONT, FLAG = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", "" end
  end
  return FONT, FLAG
end

local function accentColor()
  if skin and skin.GetAccentColor then
    local ok, r, g, b = pcall(skin.GetAccentColor)
    if ok and r then return r, g, b end
  end
  return ACC[1], ACC[2], ACC[3]
end

local function paintMark(m)
  local r, g, b = accentColor()
  local f = m.f or 1
  m.tex:SetColorTexture(DARK[1] + (r - DARK[1]) * f, DARK[2] + (g - DARK[2]) * f, DARK[3] + (b - DARK[3]) * f, m.a or 1)
end

local function paintAccent()
  for _, m in ipairs(accentMarks) do paintMark(m) end
end

-- A texture that takes the accent color (f < 1 mixes it toward the dark panel color).
local function accentTex(parent, layer, f, a)
  local t = parent:CreateTexture(nil, layer or "ARTWORK")
  local m = { tex = t, f = f, a = a }
  accentMarks[#accentMarks + 1] = m
  paintMark(m)
  t.mark = m
  return t
end

local function setMix(t, f)
  if t.mark then t.mark.f = f; paintMark(t.mark) end
end

local function text(parent, size, color, justify, wrap)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  local p, fl = font()
  if not fs:SetFont(p, size or 12, fl) then fs:SetFont(STANDARD_TEXT_FONT, size or 12, "") end
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(0, 0, 0, 0.8)
  local c = color or { 1, 1, 1 }
  fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetJustifyV("TOP")
  if fs.SetWordWrap then fs:SetWordWrap(wrap and true or false) end
  return fs
end

local C_DIM = { 1, 1, 1, 0.55 }
local C_LABEL = { 1, 1, 1, 0.5 }
local C_WHITE = { 1, 1, 1 }
local C_GREEN = { 0.5, 0.83, 0.42 }
local C_RED = { 1, 0.54, 0.36 }

local function label(parent, s, color)
  local fs = text(parent, 11, color or C_LABEL)
  fs:SetText(s:upper())
  return fs
end

local function flatBackdrop(f, r, g, b, a, ba)
  if not f.SetBackdrop then return end
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  f:SetBackdropColor(r, g, b, a)
  f:SetBackdropBorderColor(1, 1, 1, ba or 0.07)
end

-- Drag a window by an invisible handle over its title bar. The handle sits above
-- the EllesmereUI shell and the window's contents, so the drag always lands.
local function dragBar(f, h, onStop)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  local d = CreateFrame("Frame", nil, f)
  d:SetPoint("TOPLEFT", 0, 0); d:SetPoint("TOPRIGHT", -28, 0); d:SetHeight(h or 26)
  d:SetFrameLevel((f:GetFrameLevel() or 1) + 20)
  d:EnableMouse(true)
  d:RegisterForDrag("LeftButton")
  d:SetScript("OnDragStart", function() f:StartMoving() end)
  d:SetScript("OnDragStop", function()
    f:StopMovingOrSizing()
    local pt, _, rp, x, y = f:GetPoint()
    if pt then onStop({ pt, rp, x, y }) end
  end)
  d:SetScript("OnEnter", function()
    if SetCursor then pcall(SetCursor, "UI_MOVE_CURSOR") end
  end)
  d:SetScript("OnLeave", function() if ResetCursor then pcall(ResetCursor) end end)
  f.dragBar = d
  return d
end

local function box(parent)
  local f = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  flatBackdrop(f, 0.086, 0.075, 0.063, 1)
  if skin and skin.Panel then pcall(skin.Panel, f, { inset = true }) end
  return f
end

local function button(parent, txt, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 80, h or 22)
  b:SetText(txt)
  if skin and skin.Button then pcall(skin.Button, b); if skin.WhiteButtonLabel then pcall(skin.WhiteButtonLabel, b) end end
  return b
end

local function checkbox(parent, txt, get, set)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  local l = text(parent, 12, C_WHITE)
  l:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  l:SetText(txt)
  cb.label = l
  cb:SetScript("OnShow", function(self) self:SetChecked(get()) end)
  cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
  cb:SetChecked(get())
  if skin and skin.Checkbox then pcall(skin.Checkbox, cb) end
  return cb
end

---------------------------------------------------------------------------
-- the main window
---------------------------------------------------------------------------

-- one size for every tab; drag the bottom-right corner to resize (remembered in db.size)
local MIN_W, MIN_H, MAX_W, MAX_H = 920, 486, 1600, 1000
local W, H = MIN_W, MIN_H
local CW_W = W - 28 -- content width (tabs lay themselves out from this when built)
local main, tabs, pages, current = nil, {}, {}, 1
local weekOffset = 0
local TAB_NAMES = { "Report", "Farm vs AH", "Best Time", "Alerts", "Crafts" }
local builders, fillers = {}, {}

local function header(page, left)
  local l = text(page, 14, C_WHITE)
  l:SetPoint("TOPLEFT", page, "TOPLEFT", left or 0, 0)
  local r = text(page, 12, C_DIM, "RIGHT")
  r:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -2)
  return l, r
end

-- One row of columns: { x, width, justify } each; returns the font strings.
local function columns(parent, y, cols, size, color)
  local out = {}
  for i, c in ipairs(cols) do
    local fs = text(parent, size or 12, color or C_WHITE, c[3] or "LEFT")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", c[1], y)
    fs:SetWidth(c[2])
    fs:SetHeight((size or 12) + 4)
    out[i] = fs
  end
  return out
end

-- Report -----------------------------------------------------------------

builders[1] = function(p)
  local hdr, realm = header(p, 58)
  p.week, p.realm = hdr, realm
  hdr:SetPoint("TOPLEFT", p, "TOPLEFT", 30, -2)
  local prev = button(p, "<", 24, 20)
  prev:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
  prev:SetScript("OnClick", function() weekOffset = weekOffset - 1; fillers[1](p) end)
  local nextB = button(p, ">", 24, 20)
  nextB:SetPoint("LEFT", hdr, "RIGHT", 8, 1)
  nextB:SetScript("OnClick", function() if weekOffset < 0 then weekOffset = weekOffset + 1; fillers[1](p) end end)
  p.nextB = nextB

  p.tiles = {}
  local tw = (CW_W - 24) / 4
  for i, name in ipairs({ "Earned (after AH cut)", "Deposits lost", "Kept this week", "Sell-through" }) do
    local b = box(p)
    b:SetSize(tw, 64)
    b:SetPoint("TOPLEFT", p, "TOPLEFT", (i - 1) * (tw + 8), -30)
    local l = label(b, name); l:SetPoint("TOPLEFT", 10, -8)
    b.value = text(b, 20, C_WHITE); b.value:SetPoint("TOPLEFT", 10, -22)
    b.sub = text(b, 11, C_DIM); b.sub:SetPoint("TOPLEFT", 10, -46); b.sub:SetWidth(tw - 16)
    if i == 3 then
      -- the kept tile carries an accent edge
      local e = accentTex(b, "OVERLAY"); e:SetPoint("BOTTOMLEFT", 1, 1); e:SetPoint("BOTTOMRIGHT", -1, 1); e:SetHeight(2)
    end
    p.tiles[i] = b
  end

  local half = (CW_W - 8) / 2
  local chart = box(p)
  chart:SetSize(half, 222)
  chart:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -102)
  label(chart, "Gold by day"):SetPoint("TOPLEFT", 10, -8)
  chart.bars = {}
  local cw = (half - 20) / 7
  for i = 1, 7 do
    local x = 10 + (i - 1) * cw
    local bar = accentTex(chart, "ARTWORK")
    bar:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", x + 5, 62)
    bar:SetWidth(cw - 10)
    bar:SetHeight(1)
    local v = text(chart, 11, { 1, 0.82, 0 }, "CENTER")
    v:SetPoint("BOTTOM", bar, "TOP", 0, 3)
    v:SetWidth(cw + 4)
    local d = text(chart, 12, C_DIM, "CENTER")
    d:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", x, 58)
    d:SetWidth(cw)
    d:SetText(DAYS[i])
    chart.bars[i] = { bar = bar, v = v }
  end
  local base = chart:CreateTexture(nil, "ARTWORK")
  base:SetColorTexture(1, 1, 1, 0.12)
  base:SetPoint("BOTTOMLEFT", 10, 61); base:SetPoint("BOTTOMRIGHT", -10, 61); base:SetHeight(1)
  chart.note = text(chart, 11, C_DIM, "LEFT", true)
  chart.note:SetPoint("BOTTOMLEFT", 10, 8)
  chart.note:SetWidth(half - 20)
  chart.note:SetHeight(28)
  p.chart = chart

  local best = box(p)
  best:SetSize(half, 222)
  best:SetPoint("TOPLEFT", chart, "TOPRIGHT", 8, 0)
  label(best, "Best sellers"):SetPoint("TOPLEFT", 10, -8)
  best.rows = {}
  for i = 1, 7 do
    best.rows[i] = columns(best, -28 - (i - 1) * 26, { { 10, half - 150 }, { half - 136, 56, "RIGHT" }, { half - 76, 66, "RIGHT" } }, 13)
    best.rows[i][2]:SetTextColor(1, 1, 1, 0.55)
  end
  p.best = best

  local stop = box(p)
  stop:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -8)
  stop:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
  label(stop, "Stop posting", C_RED):SetPoint("TOPLEFT", 10, -8)
  stop.rows = {}
  for i = 1, 4 do
    local col = (i - 1) % 2
    local row = math.floor((i - 1) / 2)
    local fs = text(stop, 12, C_WHITE)
    fs:SetPoint("TOPLEFT", stop, "TOPLEFT", 10 + col * (CW_W / 2), -28 - row * 22)
    fs:SetWidth(CW_W / 2 - 20)
    stop.rows[i] = fs
  end
  p.stop = stop
end

fillers[1] = function(p)
  local r = CW.Report(weekOffset)
  local s, e = date("*t", r.start), date("*t", r.stop - 3600)
  local wk = (s.month == e.month) and string.format("Week of %s %d - %d", date("%b", r.start), s.day, e.day)
    or string.format("Week of %s %d - %s %d", date("%b", r.start), s.day, date("%b", r.stop - 3600), e.day)
  if weekOffset == 0 then wk = wk .. "  (this week)" end
  p.week:SetText(wk)
  p.realm:SetText(houseLabel() or "")
  if weekOffset < 0 then p.nextB:Enable() else p.nextB:Disable() end

  local t = p.tiles
  t[1].value:SetText(money(r.earned))
  if r.prevEarned > 0 then
    local ch = (r.earned - r.prevEarned) / r.prevEarned
    t[1].sub:SetText(string.format("%s%s %d%% on last week|r", ch >= 0 and GREEN or RED, ch >= 0 and "up" or "down", math.floor(math.abs(ch) * 100 + 0.5)))
  else
    t[1].sub:SetText(DIM .. r.sold .. " sale" .. (r.sold == 1 and "" or "s") .. "|r")
  end
  if r.tracked then
    t[2].value:SetText(r.lost > 0 and money(r.lost) or (GREEN .. "none|r"))
    t[2].sub:SetText(DIM .. r.returned .. " listing" .. (r.returned == 1 and "" or "s") .. " came back|r")
  else
    t[2].value:SetText(DIM .. "-|r")
    t[2].sub:SetText(DIM .. "counts from your next post" .. "|r")
  end
  t[3].value:SetText(money(r.kept))
  t[3].sub:SetText(DIM .. "earned minus deposits|r")
  t[4].value:SetText(r.rate and (math.floor(r.rate * 100 + 0.5) .. "%") or (DIM .. "-|r"))
  t[4].sub:SetText(DIM .. r.sold .. " sold · " .. r.returned .. " returned|r")

  local max = 0
  for i = 1, 7 do max = math.max(max, r.days[i]) end
  for i = 1, 7 do
    local b = p.chart.bars[i]
    local v = r.days[i]
    b.bar:SetHeight(math.max(1, max > 0 and v / max * 118 or 1))
    b.bar:SetAlpha(v > 0 and 1 or 0.25)
    b.v:SetText(v > 0 and (v >= 10000 and string.format("%.1fg", v / 10000) or money(v, true)) or "")
  end
  if r.bestDay and r.days[r.bestDay] > 0 then
    local names = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" }
    p.chart.note:SetText(string.format("%s was best: %s%s",
      names[r.bestDay], money(r.days[r.bestDay], true), r.bestDayItem and (", led by " .. r.bestDayItem .. ".") or "."))
  else
    p.chart.note:SetText("No sales this week yet.")
  end

  for i, row in ipairs(p.best.rows) do
    local x = r.best[i]
    if x then
      row[1]:SetText(itemText(x.name))
      row[2]:SetText(x.qty .. " sold")
      row[3]:SetText(money(x.net))
    else
      row[1]:SetText(i == 1 and (DIM .. "Nothing sold this week.|r") or "")
      row[2]:SetText(""); row[3]:SetText("")
    end
  end

  for i, fs in ipairs(p.stop.rows) do
    local x = r.stopPosting[i]
    fs:SetText(x and (itemText(x.name) .. "  " .. DIM .. x.why .. "|r") or (i == 1 and (DIM .. "Nothing to drop: everything you post is selling.|r") or ""))
  end
end

-- Farm vs AH ---------------------------------------------------------------

local FARM_COLS
builders[2] = function(p)
  p.hdr, p.realm = header(p)
  local v = box(p)
  v:SetSize(CW_W, 46)
  v:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -26)
  v.text = text(v, 13, C_WHITE, "LEFT", true)
  v.text:SetPoint("TOPLEFT", 10, -8)
  v.text:SetWidth(CW_W - 20)
  v.text:SetHeight(32)
  local ve = accentTex(v, "OVERLAY"); ve:SetPoint("TOPLEFT", 1, -1); ve:SetPoint("BOTTOMLEFT", 1, 1); ve:SetWidth(2)
  p.verdict = v

  local tbl = box(p)
  tbl:SetSize(CW_W, 206)
  tbl:SetPoint("TOPLEFT", v, "BOTTOMLEFT", 0, -8)
  FARM_COLS = { { 10, 188 }, { 200, 64 }, { 266, 84, "RIGHT" }, { 352, 84, "RIGHT" }, { 438, 84, "RIGHT" }, { 526, CW_W - 536, "RIGHT" } }
  local h = columns(tbl, -8, FARM_COLS, 11, C_LABEL)
  for i, s in ipairs({ "FARM SPOT", "TIME", "PRICED AT", "SOLD FOR", "NOT SOLD YET", "REAL GOLD / HR" }) do h[i]:SetText(s) end
  local line = tbl:CreateTexture(nil, "ARTWORK"); line:SetColorTexture(1, 1, 1, 0.1)
  line:SetPoint("TOPLEFT", 8, -24); line:SetPoint("TOPRIGHT", -8, -24); line:SetHeight(1)
  tbl.rows = {}
  for i = 1, 6 do
    local y = -30 - (i - 1) * 29
    local row = columns(tbl, y, FARM_COLS, 13)
    row.sub = text(tbl, 10, C_DIM)
    row.sub:SetPoint("TOPLEFT", tbl, "TOPLEFT", 10, y - 15)
    row.sub:SetWidth(188)
    row[2]:SetTextColor(1, 1, 1, 0.8)
    tbl.rows[i] = row
  end
  p.tbl = tbl

  local bars = box(p)
  bars:SetPoint("TOPLEFT", tbl, "BOTTOMLEFT", 0, -8)
  bars:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
  label(bars, "Priced vs real, per hour"):SetPoint("TOPLEFT", 10, -8)
  local key = text(bars, 11, C_DIM, "RIGHT")
  key:SetPoint("TOPRIGHT", -10, -8)
  key:SetText("pale: priced at market   bright: what really sold")
  bars.rows = {}
  for i = 1, 4 do
    local y = -28 - (i - 1) * 24
    local n = text(bars, 12, C_WHITE)
    n:SetPoint("TOPLEFT", 10, y)
    n:SetWidth(120)
    local a = bars:CreateTexture(nil, "ARTWORK"); a:SetColorTexture(1, 1, 1, 0.22)
    a:SetPoint("TOPLEFT", bars, "TOPLEFT", 136, y - 1); a:SetHeight(7)
    local b = accentTex(bars, "ARTWORK")
    b:SetPoint("TOPLEFT", bars, "TOPLEFT", 136, y - 10); b:SetHeight(7)
    local w = text(bars, 11, C_DIM, "RIGHT")
    w:SetPoint("TOPRIGHT", bars, "TOPRIGHT", -10, y)
    w:SetWidth(150)
    bars.rows[i] = { n = n, a = a, b = b, w = w }
  end
  p.bars = bars
end

fillers[2] = function(p)
  local f = CW.Farm()
  p.realm:SetText(houseLabel() or "")
  local zs = f.zones
  p.hdr:SetText(#zs > 0 and string.format("Last 30 days · %d farm spot%s · %s farmed", #zs, #zs == 1 and "" or "s", dur(f.total))
    or "Farm spots")
  local v = p.verdict.text
  if #zs == 0 then
    v:SetText(f.since and "Not enough farming yet: spend 10 minutes or more looting in a zone and it shows up here."
      or "Coinwise notes what you loot in each zone from now on. Farm for a bit, sell the loot, and this tab shows which spot really pays.")
  elseif #zs == 1 then
    v:SetText(string.format("%s%s|r: %s an hour once the loot sells (%s if it all sold at market).", GREEN, zs[1].zone,
      money(zs[1].realHr), money(zs[1].pricedHr)))
  else
    local a, b = zs[1], zs[2]
    local more = b.realHr > 0 and math.floor((a.realHr / b.realHr - 1) * 100 + 0.5) or nil
    v:SetText(string.format("%sGo back to %s.|r It really earns %s an hour%s once the loot sells.", GREEN, a.zone,
      money(a.realHr), more and more > 0 and string.format(", %d%% more than %s", more, b.zone) or ""))
  end
  local maxHr = 1
  for i = 1, math.min(4, #zs) do maxHr = math.max(maxHr, zs[i].pricedHr, zs[i].realHr) end
  for i, row in ipairs(p.tbl.rows) do
    local z = zs[i]
    if z then
      row[1]:SetText(z.zone)
      row.sub:SetText(z.top and ("mostly " .. z.top) or "")
      row[2]:SetText(dur(z.time))
      row[3]:SetText(money(z.priced))
      row[4]:SetText(money(z.real))
      row[5]:SetText(z.unsold > 0 and (ORANGE .. money(z.unsold, true) .. "|r") or (DIM .. "-|r"))
      row[6]:SetText(money(z.realHr))
    else
      for j = 1, 6 do row[j]:SetText("") end
      row.sub:SetText("")
    end
  end
  local barW = CW_W - 136 - 170
  for i, row in ipairs(p.bars.rows) do
    local z = zs[i]
    if z then
      row.n:SetText(z.zone)
      row.a:SetWidth(math.max(1, z.pricedHr / maxHr * barW)); row.a:Show()
      row.b:SetWidth(math.max(1, z.realHr / maxHr * barW)); row.b:Show()
      local pct = z.priced > 0 and math.floor(z.real / z.priced * 100 + 0.5) or 0
      row.w:SetText(pct .. "% of its market value")
    else
      row.n:SetText(""); row.w:SetText(""); row.a:Hide(); row.b:Hide()
    end
  end
end

-- Best Time -----------------------------------------------------------------

builders[3] = function(p)
  p.hdr, p.realm = header(p)
  local g = box(p)
  g:SetSize(410, 300)
  g:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -26)
  local cw, ch = 56, 30
  for b = 1, 6 do
    local l = text(g, 11, C_DIM, "CENTER")
    l:SetPoint("TOPLEFT", g, "TOPLEFT", 46 + (b - 1) * (cw + 4), -10)
    l:SetWidth(cw)
    l:SetText(BLOCKS[b])
  end
  g.cells = {}
  for d = 1, 7 do
    local dl = text(g, 12, C_WHITE)
    dl:SetPoint("TOPLEFT", g, "TOPLEFT", 10, -32 - (d - 1) * (ch + 4) - 8)
    dl:SetText(DAYS[d])
    g.cells[d] = {}
    for b = 1, 6 do
      local t = accentTex(g, "ARTWORK", 0, 1)
      t:SetSize(cw, ch)
      t:SetPoint("TOPLEFT", g, "TOPLEFT", 46 + (b - 1) * (cw + 4), -28 - (d - 1) * (ch + 4))
      local n = text(g, 12, C_WHITE, "CENTER")
      n:SetPoint("CENTER", t, "CENTER", 0, 0)
      g.cells[d][b] = { t = t, n = n }
    end
  end
  local lg = text(g, 11, C_DIM)
  lg:SetPoint("BOTTOMLEFT", 46, 10)
  lg:SetText("fewer sales")
  for i = 0, 4 do
    local t = accentTex(g, "ARTWORK", i == 0 and 0 or (0.1 + i * 0.225))
    t:SetSize(18, 10)
    t:SetPoint("LEFT", lg, "RIGHT", 8 + i * 22, 0)
  end
  local lg2 = text(g, 11, C_DIM)
  lg2:SetPoint("LEFT", lg, "RIGHT", 8 + 5 * 22, 0)
  lg2:SetText("more sales")
  p.grid = g

  local rw = CW_W - 418
  local best = box(p)
  best:SetSize(rw, 150)
  best:SetPoint("TOPLEFT", g, "TOPRIGHT", 8, 0)
  label(best, "Best window"):SetPoint("TOPLEFT", 10, -8)
  best.big = text(best, 18, C_WHITE, "LEFT", true)
  best.big:SetPoint("TOPLEFT", 10, -26); best.big:SetWidth(rw - 20)
  best.sub = text(best, 12, C_DIM, "LEFT", true)
  best.sub:SetPoint("TOPLEFT", 10, -52); best.sub:SetWidth(rw - 20); best.sub:SetHeight(90)
  local be = accentTex(best, "OVERLAY"); be:SetPoint("BOTTOMLEFT", 1, 1); be:SetPoint("BOTTOMRIGHT", -1, 1); be:SetHeight(2)
  p.bestBox = best

  local nowB = box(p)
  nowB:SetPoint("TOPLEFT", best, "BOTTOMLEFT", 0, -8)
  nowB:SetPoint("BOTTOMRIGHT", g, "BOTTOMRIGHT", rw + 8, 0)
  nowB.title = label(nowB, "Right now")
  nowB.title:SetPoint("TOPLEFT", 10, -8)
  nowB.text = text(nowB, 12, C_WHITE, "LEFT", true)
  nowB.text:SetPoint("TOPLEFT", 10, -26); nowB.text:SetWidth(rw - 20); nowB.text:SetHeight(110)
  p.nowBox = nowB

  local it = box(p)
  it:SetPoint("TOPLEFT", g, "BOTTOMLEFT", 0, -8)
  it:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
  label(it, "By item"):SetPoint("TOPLEFT", 10, -8)
  it.cols = {}
  local w3 = (CW_W - 20) / 3
  for i = 1, 3 do
    local a = text(it, 13, C_WHITE)
    a:SetPoint("TOPLEFT", 10 + (i - 1) * w3, -28); a:SetWidth(w3 - 10)
    local b = text(it, 12, C_DIM, "LEFT", true)
    b:SetPoint("TOPLEFT", 10 + (i - 1) * w3, -46); b:SetWidth(w3 - 10)
    it.cols[i] = { a = a, b = b }
  end
  p.items = it
end

fillers[3] = function(p)
  local t = CW.Times()
  p.realm:SetText(houseLabel() or "")
  p.hdr:SetText(string.format("When your auctions sell · last 30 days · %d sale%s", t.n, t.n == 1 and "" or "s"))
  for d = 1, 7 do
    for b = 1, 6 do
      local c = p.grid.cells[d][b]
      local n = t.grid[d][b]
      local f = (t.max > 0 and n > 0) and (0.2 + 0.8 * n / t.max) or 0
      setMix(c.t, f)
      c.n:SetText(n > 0 and n or "")
      if f > 0.6 then c.n:SetTextColor(0.07, 0.06, 0.05) else c.n:SetTextColor(1, 1, 1, n > 0 and 1 or 0.4) end
      if d == t.cur.d and b == t.cur.b then c.n:SetText((n > 0 and n or "") .. "*") end
    end
  end
  if t.n == 0 then
    p.bestBox.big:SetText("No sales yet")
    p.bestBox.sub:SetText("Sell a few things and Coinwise learns when your buyers are online.")
  else
    local tb = t.topBlock
    local wk = t.weekendShare >= 0.45 and "Sat & Sun, " or ""
    p.bestBox.big:SetText(wk .. BLOCK_LONG[tb])
    local share = math.floor(t.topBlockN / t.n * 100 + 0.5)
    p.bestBox.sub:SetText(string.format("%d%% of your sales land %s. Busiest single slot: %s %s (%d).",
      share, wk ~= "" and "in weekend " .. BLOCK_LONG[tb] or ("between " .. BLOCK_LONG[tb]),
      DAYS[t.bestD], BLOCK_LONG[t.bestB], t.max))
  end
  local cur = t.cur
  local title = { busy = "Right now: busy", slow = "Right now: slow", normal = "Right now: normal", few = "Right now" }
  p.nowBox.title:SetText(title[cur.state]:upper())
  if cur.state == "slow" then
    p.nowBox.title:SetTextColor(1, 0.54, 0.36)
    p.nowBox.text:SetText(string.format("%s %s has been quiet (%d sale%s). Hold your posts until %s, or use a long listing.",
      DAYS[cur.d], BLOCK_LONG[cur.b], cur.n, cur.n == 1 and "" or "s", BLOCK_LONG[t.topBlock]))
  elseif cur.state == "busy" then
    p.nowBox.title:SetTextColor(0.5, 0.83, 0.42)
    p.nowBox.text:SetText(string.format("%s %s is one of your best times (%d sales). Good time to post.", DAYS[cur.d], BLOCK_LONG[cur.b], cur.n))
  elseif cur.state == "normal" then
    p.nowBox.title:SetTextColor(1, 1, 1, 0.5)
    p.nowBox.text:SetText(string.format("%s %s is an average time for your sales (%d).", DAYS[cur.d], BLOCK_LONG[cur.b], cur.n))
  else
    p.nowBox.title:SetTextColor(1, 1, 1, 0.5)
    p.nowBox.text:SetText("Not enough sales yet to say. The * marks now on the grid.")
  end
  for i, c in ipairs(p.items.cols) do
    local x = t.items[i]
    if x then
      c.a:SetText(itemText(x.name))
      local when = (x.weekend and "weekends, " or "") .. BLOCK_LONG[x.bestBlock]
      c.b:SetText(when .. (x.wait and (" · sells in ~" .. ago(x.wait)) or "") .. " · " .. x.n .. " sold")
    else
      c.a:SetText(""); c.b:SetText("")
    end
  end
end

-- Alerts -----------------------------------------------------------------------

local ALERT_COLS
builders[4] = function(p)
  p.hdr, p.scan = header(p)
  ALERT_COLS = { { 10, 180 }, { 194, 96, "RIGHT" }, { 294, 96, "RIGHT" }, { 394, 60, "RIGHT" }, { 468, CW_W - 478 } }
  local function section(title, color, n, h)
    local b = box(p)
    b:SetSize(CW_W, h)
    label(b, title, color):SetPoint("TOPLEFT", 10, -8)
    local hd = columns(b, -26, ALERT_COLS, 11, C_LABEL)
    for i, s in ipairs({ "ITEM", "YOU USUALLY GET", "AH NOW", "CHANGE", "WHAT TO DO" }) do hd[i]:SetText(s) end
    local line = b:CreateTexture(nil, "ARTWORK"); line:SetColorTexture(1, 1, 1, 0.1)
    line:SetPoint("TOPLEFT", 8, -42); line:SetPoint("TOPRIGHT", -8, -42); line:SetHeight(1)
    b.rows = {}
    for i = 1, n do b.rows[i] = columns(b, -48 - (i - 1) * 22, ALERT_COLS, 13) end
    return b
  end
  p.up = section("Prices up: post or farm these", C_GREEN, 6, 186)
  p.up:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -26)
  p.down = section("Prices down: hold these", C_RED, 3, 120)
  p.down:SetPoint("TOPLEFT", p.up, "BOTTOMLEFT", 0, -8)

  local s = box(p)
  s:SetPoint("TOPLEFT", p.down, "BOTTOMLEFT", 0, -8)
  s:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
  label(s, "Alert me when"):SetPoint("TOPLEFT", 10, -10)
  local a = text(s, 12, C_WHITE); a:SetPoint("TOPLEFT", 120, -10); a:SetText("price is")
  local eb = CreateFrame("EditBox", nil, s, "InputBoxTemplate")
  eb:SetSize(36, 20); eb:SetPoint("LEFT", a, "RIGHT", 10, 0); eb:SetAutoFocus(false); eb:SetNumeric(true); eb:SetMaxLetters(3)
  eb:SetScript("OnShow", function(self) self:SetText(tostring(db.alertPct or 40)) end)
  local function save(self)
    local v = tonumber(self:GetText())
    if v and v >= 5 and v <= 500 then db.alertPct = v end
    self:SetText(tostring(db.alertPct or 40)); self:ClearFocus(); fillers[4](p)
  end
  eb:SetScript("OnEnterPressed", save)
  eb:SetScript("OnEditFocusLost", save)
  eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  eb:SetText(tostring(db.alertPct or 40))
  if skin and skin.EditBox then pcall(skin.EditBox, eb) end
  local b = text(s, 12, C_WHITE); b:SetPoint("LEFT", eb, "RIGHT", 6, 0); b:SetText("% above usual")
  local c1 = checkbox(s, "tell me at login", function() return db.alertLogin ~= false end, function(v) db.alertLogin = v end)
  c1:SetPoint("TOPLEFT", s, "TOPLEFT", 10, -34)
  local c2 = checkbox(s, "when I open the AH", function() return db.alertAH ~= false end, function(v) db.alertAH = v end)
  c2:SetPoint("LEFT", c1.label, "RIGHT", 18, 0)
  local c3 = checkbox(s, "only items I have", function() return db.alertOwned and true or false end,
    function(v) db.alertOwned = v; fillers[4](p) end)
  c3:SetPoint("LEFT", c2.label, "RIGHT", 18, 0)
end

fillers[4] = function(p)
  local a = CW.Alerts()
  p.hdr:SetText("Auction prices vs what you usually get")
  p.scan:SetText(a.scanned and ("last AH scan " .. ago(now() - a.scanned) .. " ago") or "scan the AH with Goldwright for prices")
  local function fill(b, list, up)
    for i, row in ipairs(b.rows) do
      local x = list[i]
      if x then
        row[1]:SetText(itemText(x.name))
        row[2]:SetText(money(x.usual))
        row[3]:SetText(money(x.now))
        row[4]:SetText(string.format("%s%+d%%|r", up and GREEN or RED, math.floor(x.change * 100 + 0.5)))
        row[5]:SetText(x.todo)
      else
        for j = 1, 5 do row[j]:SetText("") end
        if i == 1 then row[1]:SetText(DIM .. "None right now.|r") end
      end
    end
  end
  fill(p.up, a.up, true)
  fill(p.down, a.down, false)
end

---------------------------------------------------------------------------
-- tab 5: crafts (what /cw crafts and /cw craft ideas say, as a page)
---------------------------------------------------------------------------

-- number columns sit at the right edge; the item name gets whatever width is left
local function craftCols()
  local widths = { 56, 56, 110, 110, 50, 100, 96 }
  local cols, x = {}, CW_W - 10
  for i = #widths, 1, -1 do x = x - widths[i]; cols[i + 1] = { x, widths[i], "RIGHT" }; x = x - 6 end
  cols[1] = { 10, x - 10 - 8 }
  return cols
end
local function ideaCols()
  local item = math.max(250, math.floor((CW_W - 20) * 0.32))
  return { { 10, item }, { item + 18, 90, "RIGHT" }, { item + 114, 110, "RIGHT" }, { item + 240, CW_W - item - 250 } }
end

builders[5] = function(p)
  p.hdr, p.sum = header(p)
  -- rows to fit the window's height: about two thirds crafts, the rest ideas
  local rowsFit = math.max(8, math.floor((H - 48 - 26 - 64 - 8 - 54 - 40) / 22))
  local IDEA_ROWS = math.max(4, math.floor(rowsFit * 0.35))
  local CRAFT_ROWS = rowsFit - IDEA_ROWS
  local function section(title, color, cols, heads, n, h)
    local b = box(p)
    b:SetSize(CW_W, h)
    b.title = label(b, title, color)
    b.title:SetPoint("TOPLEFT", 10, -8)
    local hd = columns(b, -26, cols, 11, C_LABEL)
    for i, t in ipairs(heads) do hd[i]:SetText(t) end
    local line = b:CreateTexture(nil, "ARTWORK"); line:SetColorTexture(1, 1, 1, 0.1)
    line:SetPoint("TOPLEFT", 8, -42); line:SetPoint("TOPRIGHT", -8, -42); line:SetHeight(1)
    b.rows = {}
    for i = 1, n do b.rows[i] = columns(b, -48 - (i - 1) * 22, cols, 13) end
    return b
  end
  p.crafts = section("Your crafts, last 90 days", C_WHITE, craftCols(),
    { "ITEM", "MADE", "SOLD", "COST EACH", "PROFIT", "LEFT", "BREAK-EVEN", "AT AH NOW" }, CRAFT_ROWS, 48 + CRAFT_ROWS * 22 + 10)
  p.crafts:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -26)
  p.ideas = section("Craft or sell the materials?", C_GREEN, ideaCols(),
    { "CRAFT", "MAKE", "MORE EACH", "" }, IDEA_ROWS, 48 + IDEA_ROWS * 22 + 6)
  p.ideas:SetPoint("TOPLEFT", p.crafts, "BOTTOMLEFT", 0, -8)
  p.note = text(p, 11, C_DIM, "LEFT", true)
  p.note:SetPoint("TOPLEFT", p.ideas, "BOTTOMLEFT", 2, -6)
  p.note:SetWidth(CW_W - 4)
end

fillers[5] = function(p)
  local C = CoinwiseCrafts
  p.hdr:SetText("Profit on what you craft")
  if not C then p.sum:SetText(""); return end
  local list, tot = C.Data()
  local function signed(v) return (v >= 0 and GREEN .. "+" or RED .. "-") .. money(math.abs(v), true) .. "|r" end
  p.sum:SetText(#list > 0 and string.format("sold %s after the cut  ·  gold %s  ·  vs selling the mats %s",
    money(tot.earned, true), signed(tot.gold), signed(tot.profit)) or "")
  for i, row in ipairs(p.crafts.rows) do
    local s = list[i]
    if s then
      row[1]:SetText(itemText(s.name))
      row[2]:SetText(tostring(s.made))
      row[3]:SetText(tostring(s.sold))
      local own = s.paidEach < s.each - 0.5
      row[4]:SetText(money(s.each, true) .. (own and (DIM .. "*|r") or ""))
      if s.sold > 0 then row[5]:SetText(signed(s.profit))
      elseif s.lost > 0 then row[5]:SetText(RED .. "-" .. money(s.lost, true) .. "|r")
      else row[5]:SetText(DIM .. "not sold yet|r") end
      if s.unsold > 0 then
        -- round the break-even up to the silver, so listing at it still beats selling the mats
        row[6]:SetText(tostring(s.unsold))
        row[7]:SetText(money(math.ceil((s.breakEven or 0) / 100) * 100, true))
        row[8]:SetText(s.expect and signed(s.expect) or (DIM .. "no price|r"))
      else
        row[6]:SetText(DIM .. "0|r"); row[7]:SetText(""); row[8]:SetText("")
      end
    else
      for j = 1, 8 do row[j]:SetText("") end
      if i == 1 then row[1]:SetText(DIM .. "Nothing crafted yet. Each craft is noted as you make it.|r") end
    end
  end
  local CRAFT_ROWS, IDEA_ROWS = #p.crafts.rows, #p.ideas.rows
  if #list > CRAFT_ROWS then
    p.crafts.title:SetText(string.format("YOUR CRAFTS, LAST 90 DAYS  (newest %d of %d)", CRAFT_ROWS, #list))
  end
  local ready, short = C.IdeasData()
  local rows = {}
  if ready then
    for _, x in ipairs(ready) do rows[#rows + 1] = { itemText(x.name), x.n > 1 and ("x" .. x.n) or "1", signed(x.gain),
      DIM .. string.format("sells ~%s/day", x.rate >= 10 and tostring(math.floor(x.rate + 0.5)) or string.format("%.1f", x.rate)) .. "|r" } end
    for _, x in ipairs(short) do rows[#rows + 1] = { itemText(x.name), GOLD .. "almost|r", signed(x.gain),
      DIM .. string.format("%d mat%s short, about %s to buy", x.miss, x.miss == 1 and "" or "s", money(x.buy, true)) .. "|r" } end
  end
  -- ready ones first, but keep room for the best "almost" ones
  local shown, nShort = {}, 0
  for _, r in ipairs(rows) do if r[2]:find("almost") then nShort = nShort + 1 end end
  local nReady = #rows - nShort
  local takeShort = math.min(nShort, math.max(IDEA_ROWS - nReady, math.min(2, nShort)))
  local takeReady = math.min(nReady, IDEA_ROWS - takeShort)
  for i = 1, takeReady do shown[#shown + 1] = rows[i] end
  for i = 1, takeShort do shown[#shown + 1] = rows[nReady + i] end
  for i, row in ipairs(p.ideas.rows) do
    local r = shown[i]
    for j = 1, 4 do row[j]:SetText(r and r[j] or "") end
    if not r and i == 1 then
      row[1]:SetText(DIM .. (ready and "Nothing in your bags and bank pays more crafted right now." or
        "Open your profession window once so Coinwise learns your recipes.") .. "|r")
    end
  end
  p.note:SetText("* part of the cost is your own (farmed) materials, at what they'd sell for.  Break-even: list above it to beat selling the materials.  At AH now: profit each if one sells at today's lowest price.  Suggestions use your bags + bank and each item's usual price; /cw craft ideas lists them all.")
end

local function showTab(i)
  current = i
  for j, pg in pairs(pages) do pg:SetShown(j == i) end
  if not pages[i] then
    local pg = CreateFrame("Frame", nil, main)
    pg:SetPoint("TOPLEFT", main, "TOPLEFT", 14, -36)
    pg:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", -14, 12)
    builders[i](pg)
    pages[i] = pg
  end
  pages[i]:Show()
  local ok, err = pcall(fillers[i], pages[i])
  if not ok then print("|cffffd200Coinwise|r error: " .. tostring(err)) end
  if PanelTemplates_SetTab then pcall(PanelTemplates_SetTab, main, i) end
  if skin and skin.SetTabSelection then
    for j, t in ipairs(tabs) do pcall(skin.SetTabSelection, t, j == i) end
  end
  db.tab = i
end

-- after a resize: lay every tab out again at the new size (pages are rebuilt the next time they show)
local function relayout()
  if not main then return end
  local w, h = main:GetSize()
  W = math.floor(math.max(MIN_W, math.min(MAX_W, w or MIN_W)) + 0.5)
  H = math.floor(math.max(MIN_H, math.min(MAX_H, h or MIN_H)) + 0.5)
  CW_W = W - 28
  db.size = { W, H }
  for j, pg in pairs(pages) do pg:Hide(); pg:ClearAllPoints(); pg:SetParent(nil); pages[j] = nil end
  if main:IsShown() then showTab(current or 1) end
end

local function buildMain()
  main = CreateFrame("Frame", "CoinwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  if type(db.size) == "table" and tonumber(db.size[1]) and tonumber(db.size[2]) then
    W = math.max(MIN_W, math.min(MAX_W, tonumber(db.size[1])))
    H = math.max(MIN_H, math.min(MAX_H, tonumber(db.size[2])))
    CW_W = W - 28
  end
  main:SetSize(W, H)
  -- resize from the bottom-right corner, never smaller than the columns need
  main:SetResizable(true)
  if main.SetResizeBounds then main:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
  else
    if main.SetMinResize then main:SetMinResize(MIN_W, MIN_H) end
    if main.SetMaxResize then main:SetMaxResize(MAX_W, MAX_H) end
  end
  local grip = CreateFrame("Button", nil, main)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -2, 2)
  grip:SetFrameLevel((main:GetFrameLevel() or 1) + 20)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function(_, btn) if btn == "LeftButton" then main:StartSizing("BOTTOMRIGHT") end end)
  grip:SetScript("OnMouseUp", function()
    main:StopMovingOrSizing()
    local pt, _, rp, x, y = main:GetPoint()
    if pt then db.pos = { pt, rp, x, y } end
    relayout()
  end)
  main.grip = grip
  main:SetFrameStrata("HIGH")
  main:SetToplevel(true)
  main:SetClampedToScreen(true)
  main:SetMovable(true)
  main:EnableMouse(true)
  main:RegisterForDrag("LeftButton")
  main:SetScript("OnDragStart", main.StartMoving)
  main:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local pt, _, rp, x, y = self:GetPoint()
    db.pos = { pt, rp, x, y }
  end)
  if db.pos then main:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4]) else main:SetPoint("CENTER", 0, 40) end
  flatBackdrop(main, 0.071, 0.059, 0.047, 0.97, 0.09)
  local top = main:CreateTexture(nil, "BACKGROUND", nil, 1)
  top:SetColorTexture(0, 0, 0, 0.5); top:SetPoint("TOPLEFT", 1, -1); top:SetPoint("TOPRIGHT", -1, -1); top:SetHeight(25)
  main.topBar = top
  local title = text(main, 13, C_WHITE, "CENTER")
  title:SetPoint("TOP", 0, -7)
  title:SetText("COINWISE")
  local close = CreateFrame("Button", nil, main, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function() main:Hide() end)
  tinsert(UISpecialFrames, "CoinwiseFrame")

  for i, name in ipairs(TAB_NAMES) do
    local ok, t = pcall(CreateFrame, "Button", "CoinwiseFrameTab" .. i, main, "PanelTabButtonTemplate")
    if not ok then t = CreateFrame("Button", "CoinwiseFrameTab" .. i, main, "UIPanelButtonTemplate"); t:SetSize(110, 24) end
    t:SetID(i)
    t:SetText(name)
    if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, t, 0) end
    if i == 1 then t:SetPoint("TOPLEFT", main, "BOTTOMLEFT", 10, 2) else t:SetPoint("LEFT", tabs[i - 1], "RIGHT", 4, 0) end
    t:SetScript("OnClick", function() showTab(i) end)
    tabs[i] = t
  end
  main.Tabs = tabs
  main.numTabs = #tabs
  if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, main, #tabs) end

  dragBar(main, 28, function(pos) db.pos = pos end)
  if skin then
    if skin.Shell then pcall(skin.Shell, main) ; top:Hide() end
    if skin.CloseButton then pcall(skin.CloseButton, close) end
    if skin.Tab then for _, t in ipairs(tabs) do pcall(skin.Tab, t) end end
  end
  main:SetScript("OnShow", function() showTab(current) end)
  main:Hide()
end

function CW.Toggle(tab)
  if not db then return end
  if not main then buildMain() end
  if tab then
    current = tab
    if main:IsShown() then showTab(tab) else main:Show() end
  elseif main:IsShown() then
    main:Hide()
  else
    main:Show()
  end
end

---------------------------------------------------------------------------
-- the mailbox panel: restock list
---------------------------------------------------------------------------

local quietOldMailRecap, retireOldMailRecap  -- below, near the events
local mail        -- the restock section (lower half of the panel)
local box         -- the mailbox panel itself: recap on top, restock below
local fillMail, layoutBox, showBox  -- defined below; the "Show list" button uses them
local sectionH = 0
local visit = { open = false, shut = false, list = {}, shown = false, mail = {}, seen = {} }  -- this mailbox visit
local SL = { rows = {}, seen = {}, glows = {}, open = false, busy = false, shut = false } -- the sell list (below)

local function closeBox()
  if box then box:Hide() end
end
local MAIL_W, MAIL_ROWS = 360, 7  -- 360 = MailRecap's panel width, so the two line up

local function buildMail()
  -- the panel: a title bar, the recap text, then the restock section
  box = CreateFrame("Frame", "CoinwiseMailbox", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  box:SetWidth(MAIL_W)
  box:SetFrameStrata("HIGH")
  box:SetClampedToScreen(true)
  flatBackdrop(box, 0.071, 0.059, 0.047, 0.97, 0.09)
  local top = box:CreateTexture(nil, "BACKGROUND", nil, 1)
  top:SetColorTexture(0, 0, 0, 0.5); top:SetPoint("TOPLEFT", 1, -1); top:SetPoint("TOPRIGHT", -1, -1); top:SetHeight(25)
  local title = text(box, 12, C_WHITE, "CENTER")
  title:SetPoint("TOP", 0, -7)
  title:SetText("MAILBOX · COINWISE")
  local close = CreateFrame("Button", nil, box, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function() visit.shut = true; box:Hide() end)
  if skin and skin.CloseButton then pcall(skin.CloseButton, close) end
  -- drag the title bar to move it; it stays where you put it (/cw reset puts it back by the mail)
  dragBar(box, 26, function(pos) db.mailPos = pos end)
  box.recap = text(box, 12, C_WHITE, "LEFT", true)
  box.recap:SetPoint("TOPLEFT", 12, -34)
  box.recap:SetWidth(MAIL_W - 24)
  if box.recap.SetSpacing then box.recap:SetSpacing(2) end
  box:Hide()

  mail = CreateFrame("Frame", nil, box)
  mail:SetWidth(MAIL_W)
  local div = mail:CreateTexture(nil, "ARTWORK")
  div:SetColorTexture(1, 1, 1, 0.08)
  div:SetPoint("TOPLEFT", 10, 0); div:SetPoint("TOPRIGHT", -10, 0); div:SetHeight(1)
  local head = label(mail, "Restock")
  head:SetPoint("TOPLEFT", 12, -12)
  mail.div, mail.head = div, head
  mail.week = text(mail, 12, C_WHITE)
  mail.week:SetPoint("TOPLEFT", 12, -34)
  mail.week:SetWidth(MAIL_W - 24)
  mail.sub = label(mail, "Sold this week, and what you have")
  mail.sub:SetPoint("TOPLEFT", 12, -56)
  mail.rows = {}
  for i = 1, MAIL_ROWS do
    local y = -74 - (i - 1) * 36
    local a = text(mail, 13, C_WHITE); a:SetPoint("TOPLEFT", 12, y); a:SetWidth(MAIL_W - 110)
    local tag = text(mail, 11, C_WHITE, "RIGHT"); tag:SetPoint("TOPRIGHT", -12, y - 1); tag:SetWidth(96)
    local b = text(mail, 11, C_DIM); b:SetPoint("TOPLEFT", 12, y - 16); b:SetWidth(MAIL_W / 2 - 6)
    local c = text(mail, 11, C_DIM, "RIGHT"); c:SetPoint("TOPRIGHT", -12, y - 16); c:SetWidth(MAIL_W / 2 - 18)
    local sep = mail:CreateTexture(nil, "ARTWORK"); sep:SetColorTexture(1, 1, 1, 0.05)
    sep:SetPoint("TOPLEFT", 10, y - 31); sep:SetPoint("TOPRIGHT", -10, y - 31); sep:SetHeight(1)
    mail.rows[i] = { a = a, tag = tag, b = b, c = c, sep = sep }
  end
  mail.alert = text(mail, 12, C_WHITE, "LEFT", true)
  mail.alert:SetWidth(MAIL_W - 24)
  mail.when = text(mail, 11, C_DIM, "LEFT", true)
  mail.when:SetWidth(MAIL_W - 24)
  mail.open = button(mail, "Open Coinwise", 120, 22)
  mail.open:SetScript("OnClick", function()
    -- the full window replaces the mailbox panel for the rest of this visit
    visit.shut = true
    closeBox()
    CW.Toggle(1)
  end)
  -- short by default: one summary line; "Show list" expands it (remembered)
  mail.summary = text(mail, 12, C_WHITE, "LEFT", true)
  mail.summary:SetWidth(MAIL_W - 24)
  mail.more = button(mail, "Show more", 90, 22)
  mail.more:SetScript("OnClick", function()
    db.mailFull = not db.mailFull or nil
    pcall(showBox, not visit.open)
  end)
end

-- Short view: the restock part shows only what you can post right now
-- (stock in your bags or bank), or nothing but the buttons.
local function fillCompact(rows)
  for _, r in ipairs(mail.rows) do
    for _, k in ipairs({ "a", "tag", "b", "c", "sep" }) do r[k]:Hide() end
  end
  mail.week:Hide(); mail.sub:Hide(); mail.when:Hide(); mail.alert:Hide()
  local names, have = {}, 0
  for _, x in ipairs(rows) do
    if x.bags + x.bank > 0 then
      have = have + 1
      if #names < 3 then
        names[#names + 1] = itemText(x.name) .. DIM .. " (" .. (x.bags > 0 and ("bags " .. x.bags) or ("bank " .. x.bank)) .. ")|r"
      end
    end
  end
  local y
  if #names > 0 then
    mail.div:Show(); mail.head:Show()
    mail.summary:SetText("Ready to repost: " .. table.concat(names, ", ") .. (have > #names and (DIM .. " +" .. (have - #names) .. " more|r") or ""))
    mail.summary:ClearAllPoints(); mail.summary:SetPoint("TOPLEFT", 12, -34); mail.summary:Show()
    y = -34 - mail.summary:GetStringHeight() - 10
  else
    mail.div:Hide(); mail.head:Hide(); mail.summary:Hide()
    y = -4
  end
  mail.more:SetText("Show more")
  mail.more:ClearAllPoints(); mail.more:SetPoint("TOPLEFT", 12, y)
  mail.open:ClearAllPoints(); mail.open:SetPoint("LEFT", mail.more, "RIGHT", 6, 0)
  mail:SetHeight(-y + 34)
  sectionH = -y + 30
end

-- Full view, action first: what came back and the restock list merged into one list per item,
-- grouped by what to do next (vendor, post from bags, bank trip, farm), then this mail's sales and
-- the totals in a line each. list/when: the mail events shown (this visit, or the last for /recap).
local TEAL = "|cff5fd0e6"
local GROUP_ROWS = 6 -- items per group before "+N more"
local pool = {}      -- one left/right text pair and a rule per line, made as needed

local function poolLine(i)
  local p = pool[i]
  if not p then
    p = { l = text(mail, 12, C_WHITE, "LEFT", true), r = text(mail, 12, C_WHITE, "RIGHT") }
    p.rule = mail:CreateTexture(nil, "ARTWORK")
    p.rule:SetColorTexture(1, 1, 1, 0.08)
    p.rule:SetHeight(1)
    pool[i] = p
  end
  return p
end

local function hidePool(from)
  for i = from, #pool do pool[i].l:Hide(); pool[i].r:Hide(); pool[i].rule:Hide() end
end

local function fillAction(rows, list, when)
  for _, r in ipairs(mail.rows) do
    for _, k in ipairs({ "a", "tag", "b", "c", "sep" }) do r[k]:Hide() end
  end
  mail.week:Hide(); mail.sub:Hide(); mail.summary:Hide(); mail.head:Hide(); mail.div:Hide()
  mail.alert:Hide(); mail.when:Hide()
  local p = CoinwiseRecap.Plan(list or {})
  local lines = {}
  local function add(l, r, head) lines[#lines + 1] = { l = l, r = r, head = head } end
  local function m(c, color) return (color or "") .. money(c, true) .. (color and "|r" or "") end
  local function net(v) return v < 0 and m(v, RED) or m(v, GREEN) end

  -- what came back and what's in stock, merged by item: nothing shows twice
  local byName, seen = {}, {}
  for _, x in ipairs(rows) do byName[x.name:lower()] = x end
  local vendor, post, bank, farm = {}, {}, {}, {}
  for _, x in ipairs(p.back) do
    local k = x.name:lower()
    seen[k] = true
    if x.act == "vendor" then
      local l = WHITE .. x.name .. "|r" .. (x.tries and (DIM .. "  never sold in " .. x.tries .. " tries|r") or "")
      local lost = x.lost > 0 and (DIM .. "lost " .. money(x.lost, true) .. " · |r") or ""
      vendor[#vendor + 1] = { l, lost .. (x.vendor and ("vendor " .. money(x.vendor, true)) or (RED .. "vendor it|r")) }
    else
      local st = byName[k]
      local bags = st and st.bags or select(1, count(x.name))
      local note = {}
      if bags > 0 then note[#note + 1] = tostring(bags) end
      note[#note + 1] = "came back"
      if st and st.listed and st.listed > 0 then note[#note + 1] = st.listed .. " up" end
      local price = x.price or (st and st.price)
      post[#post + 1] = { WHITE .. x.name .. "|r  " .. DIM .. table.concat(note, " · ") .. "|r",
        price and (m(price, GREEN) .. (x.stale and (DIM .. " (old)|r") or "")) or (DIM .. "no price|r") }
    end
  end
  for _, x in ipairs(rows) do
    local k = x.name:lower()
    if not seen[k] then
      local up = (x.listed and x.listed > 0) and (" · " .. x.listed .. " up") or ""
      if x.bags > 0 then
        post[#post + 1] = { WHITE .. x.name .. "|r  " .. DIM .. x.bags .. (x.bank > 0 and (" +" .. x.bank .. " bank") or "") .. up .. "|r",
          x.price and m(x.price, GREEN) or "" }
      elseif x.bank > 0 then
        bank[#bank + 1] = { WHITE .. x.name .. "|r  " .. DIM .. x.bank .. up .. "|r", x.price and m(x.price, GREEN) or "" }
      else
        farm[#farm + 1] = { WHITE .. x.name .. "|r  " .. DIM .. "keeps selling, none left|r",
          x.price and (DIM .. "AH " .. money(x.price, true) .. "|r") or "" }
      end
    end
  end
  local alert = {}
  local okA, a = pcall(CW.Alerts)
  local top = okA and a and a.up[1]
  if top then
    local pct = string.format("%s%+d%%|r · %s", TEAL, math.floor(top.change * 100 + 0.5), money(top.now, true))
    if top.bags + top.bank == 0 then
      table.insert(farm, 1, { WHITE .. top.name .. "|r  " .. DIM .. "you have none|r", pct })
    else
      alert[1] = { WHITE .. top.name .. "|r  " .. DIM .. top.todo .. "|r", pct }
    end
  end

  -- the top: this mail in two lines, then the count of each thing to do
  if when then add(DIM .. "Last mailbox visit, " .. ago(math.max(60, now() - when)) .. " ago|r") end
  local today = p.tracked and ("Net today " .. net(p.earned[1] - p.lost[1])) or ("Today " .. m(p.earned[1], GREEN))
  -- at the mailbox: what this visit's letters pay out, same line as the short view
  local head = visit.open and not when and CoinwiseRecap.VisitLine and CoinwiseRecap.VisitLine(visit.mail)
  if head then
    add(head)
  elseif p.soldCount > 0 then
    add(GOLD .. "Sold|r " .. p.soldCount .. " for " .. m(p.soldNet, GREEN),
      p.depBack > 0 and (DIM .. "+" .. money(p.depBack, true) .. " deposits back|r") or nil)
  end
  if #p.back > 0 then
    add(GOLD .. "Came back|r " .. #p.back .. (p.backLost > 0 and (", lost " .. m(p.backLost, RED)) or ""), today)
  elseif p.soldCount > 0 then
    lines[#lines].r = lines[#lines].r or today
  else
    add(DIM .. "No new sales or returns.|r", today)
  end
  local todo = {}
  local function count_(n, color, word) if n > 0 then todo[#todo + 1] = color .. word .. " " .. n .. "|r" end end
  count_(#vendor, RED, "Vendor"); count_(#post, GREEN, "Post"); count_(#bank, GOLD, "Bank trip")
  count_(#farm, TEAL, "Farm"); count_(#alert, TEAL, "Alert")
  add(#todo > 0 and table.concat(todo, DIM .. "  ·  |r") or (DIM .. "Nothing to vendor, post or restock.|r"))

  local function section(title, color, note, items)
    if #items == 0 then return end
    add(color .. title .. "|r", note and (DIM .. note .. "|r") or nil, true)
    for i = 1, math.min(GROUP_ROWS, #items) do add(items[i][1], items[i][2]) end
    if #items > GROUP_ROWS then add(DIM .. "+" .. (#items - GROUP_ROWS) .. " more|r") end
  end
  section("VENDOR NOW", RED, "costs more to list than it pays", vendor)
  section("POST FROM BAGS", GREEN, "post at", post)
  section("BANK TRIP", GOLD, "in your bank", bank)
  section("FARM", TEAL, nil, farm)
  section("PRICE ALERT", TEAL, nil, alert)

  if #p.sold > 0 then
    local names = {}
    for i = 1, math.min(3, #p.sold) do names[i] = WHITE .. p.sold[i].name .. "|r " .. money(p.sold[i].net, true) end
    add(DIM .. "SOLD THIS MAIL|r", nil, true)
    add(table.concat(names, DIM .. " · |r") .. (#p.sold > 3 and (DIM .. " · +" .. (#p.sold - 3) .. " more|r") or ""))
  end
  local okT, t = pcall(CW.Times)
  local busy = okT and t and t.n >= 15 and ("busiest " .. (t.weekendShare >= 0.45 and "weekends, " or "") .. BLOCK_LONG[t.topBlock]) or nil
  local mon = date("%b")
  if p.tracked then
    add(DIM .. "AFTER DEPOSITS|r", busy and (DIM .. busy .. "|r") or nil, true)
    add("Today " .. net(p.earned[1] - p.lost[1]) .. DIM .. "  ·  |r7 days " .. net(p.earned[2] - p.lost[2]) ..
      DIM .. "  ·  |r" .. mon .. " " .. net(p.earned[3] - p.lost[3]))
  else
    add(DIM .. "EARNED|r", busy and (DIM .. busy .. "|r") or nil, true)
    add("Today " .. m(p.earned[1], GREEN) .. DIM .. "  ·  |r7 days " .. m(p.earned[2], GREEN) ..
      DIM .. "  ·  |r" .. mon .. " " .. m(p.earned[3], GREEN))
  end

  -- lay the lines out: left text wraps beside the right-hand figure
  local y = -6
  for i, ln in ipairs(lines) do
    local pl = poolLine(i)
    if ln.head then
      y = y - 6
      pl.rule:ClearAllPoints(); pl.rule:SetPoint("TOPLEFT", 10, y); pl.rule:SetPoint("TOPRIGHT", -10, y); pl.rule:Show()
      y = y - 6
    else
      pl.rule:Hide()
    end
    pl.r:SetText(ln.r or "")
    local rw = ln.r and (pl.r:GetStringWidth() + 10) or 0
    pl.r:ClearAllPoints(); pl.r:SetPoint("TOPRIGHT", -12, y); pl.r:SetShown(ln.r ~= nil)
    pl.l:SetWidth(MAIL_W - 24 - rw)
    pl.l:SetText(ln.l)
    pl.l:ClearAllPoints(); pl.l:SetPoint("TOPLEFT", 12, y); pl.l:Show()
    y = y - math.max(pl.l:GetStringHeight(), 13) - 4
  end
  hidePool(#lines + 1)
  mail.more:SetText("Show less")
  mail.more:ClearAllPoints(); mail.more:SetPoint("TOPLEFT", 12, y - 6)
  mail.open:ClearAllPoints()
  mail.open:SetPoint("LEFT", mail.more, "RIGHT", 6, 0)
  mail:SetHeight(-y + 38)
  sectionH = -y + 34
end

-- The mail list the panel shows: this visit's, or the last visit's for /recap away from the mailbox.
local function recapSource(lastVisit)
  local R = CoinwiseRecap
  if not R then return {}, nil end
  if lastVisit then
    local rdb = R.DB()
    local last = rdb.last
    local hk = R.HouseKey()
    if last and last.list and (rdb.allRealms or not hk or last.hk == hk) then return last.list, last.at end
    return {}, nil
  end
  return visit.list, nil
end

-- src: { list, when } when the recap is on, so the full view leads with this mail; nil leaves it out.
function fillMail(src)
  hidePool(1)
  local rows = CW.Restock()
  if not db.mailFull then return fillCompact(rows) end
  return fillAction(rows, src and src[1], src and src[2])
end

-- Stack the parts: recap text, then the restock section, and size the panel.
function layoutBox()
  local recapOn = box.recap:IsShown()
  local h = recapOn and (box.recap:GetStringHeight() + 12) or 0
  mail:ClearAllPoints()
  mail:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -(30 + h))
  mail:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, -(30 + h))
  local restock = mail:IsShown() and sectionH or 0
  box:SetHeight(30 + h + restock + (restock == 0 and 6 or 0))
end

-- The recap text for this visit (or the last one, for /recap away from the mailbox).
local function recapText(lastVisit)
  local R = CoinwiseRecap
  local rdb = R.DB()
  if lastVisit then
    local last = rdb.last
    local hk = R.HouseKey()
    if last and last.list and (rdb.allRealms or not hk or last.hk == hk) then return R.Build(last.list, last.at) end
    return R.Build({}, nil)
  end
  if db.mailFull then
    -- the full report, with this visit's payout on top as in the short view
    local head = R.VisitLine and R.VisitLine(visit.mail)
    return (head and (head .. "\n \n") or "") .. R.Build(visit.list, nil)
  end
  return R.Short(visit.mail)
end

-- Remember every auction letter seen this visit, so taking one out of the
-- mailbox doesn't drop it from the panel.
local function collectInbox()
  if not (CoinwiseRecap and CoinwiseRecap.Inbox) then return end
  local ok, list = pcall(CoinwiseRecap.Inbox)
  if not ok or not list then return end
  local count, first = {}, {}
  for _, m in ipairs(list) do
    local k = m.kind .. "^" .. m.item .. "^" .. (m.qty or 1) .. "^" .. (m.money or 0)
    count[k] = (count[k] or 0) + 1
    first[k] = first[k] or m
  end
  local seen = visit.seen
  for k, n in pairs(count) do
    for _ = (seen[k] or 0) + 1, n do visit.mail[#visit.mail + 1] = first[k] end
    if n > (seen[k] or 0) then seen[k] = n end
  end
end

-- Draw the whole panel in one pass. lastVisit: /recap away from the mailbox.
function showBox(lastVisit)
  if not db then return end
  local rdb = CoinwiseRecap and CoinwiseRecap.DB()
  local recapOn = rdb and (lastVisit or rdb.auto ~= false)
  local restockOn = db.mail ~= false
  if not (recapOn or restockOn) then return end
  if not box then buildMail() end
  local action = db.mailFull and restockOn and CoinwiseRecap and CoinwiseRecap.Plan
  if recapOn and not action then
    local ok, t = pcall(recapText, lastVisit)
    box.recap:SetText(ok and t or ("error: " .. tostring(t)))
    box.recap:Show()
  else
    box.recap:Hide()
  end
  if restockOn then
    local src = recapOn and { recapSource(lastVisit) } or nil
    local ok, err = pcall(fillMail, src)
    if ok then mail:Show() else mail:Hide(); print("|cffffd200Coinwise|r error: " .. tostring(err)) end
  else
    mail:Hide()
  end
  layoutBox()
  if not box:IsShown() then
    box:ClearAllPoints()
    local p = db.mailPos
    if p then
      box:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    elseif MailFrame and MailFrame:IsShown() then
      box:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 6, 0)
    else
      box:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end
    box:Show()
  end
end

-- New mail read: add it to this visit's list and redraw in place.
local function refreshVisit()
  if visit.open and visit.shut and CoinwiseRecap then
    -- the panel was closed for this visit: the sell list still takes in the new mail
    local ok, list = pcall(CoinwiseRecap.NewEvents)
    if ok and list then pcall(SL.Note, list) end
    return
  end
  if not (visit.open and not visit.shut and CoinwiseRecap) then return end
  collectInbox()
  local ok, list = pcall(CoinwiseRecap.NewEvents)
  if ok and list then
    visit.list = list
    pcall(SL.Note, list)
    local rdb = CoinwiseRecap.DB()
    if #list > 0 then rdb.last = { at = now(), list = list, hk = CoinwiseRecap.HouseKey() } end
  end
  model = nil
  showBox(false)
end

CW.ShowRecap = function()
  if box and box:IsShown() then box:Hide() return end
  visit.shut = false
  showBox(not visit.open)
end

---------------------------------------------------------------------------
-- minimap button
---------------------------------------------------------------------------

local mm
local ICON = "Interface\\AddOns\\Coinwise\\Media\\Coinwise"

-- EllesmereUI's minimap module gathers every named minimap button into its
-- "Addon Buttons" group. Coinwise asks it, once, to keep this one on the row
-- beside the map (like BugSack) so it can be seen; regrouping it in
-- EllesmereUI's options afterwards is respected.
local function euiMinimap()
  local edb = _G._EMM_DB
  return edb and edb.profile and edb.profile.minimap
end

local function euiUngroup()
  local mp = euiMinimap()
  if not mp or db.euiPlaced then return end
  mp.ungroupedButtons = mp.ungroupedButtons or {}
  if not mp.ungroupedButtons[mm:GetName()] then
    local top = 0
    for _, n in pairs(mp.ungroupedButtons) do
      if type(n) == "number" and n > top then top = n end
    end
    mp.ungroupedButtons[mm:GetName()] = top + 1
  end
  db.euiPlaced = true
  -- re-run EllesmereUI's layout once its own login pass is done
  later(1, function() if _G._EMM_ApplyMinimap then pcall(_G._EMM_ApplyMinimap) end end)
end

local function placeMinimap()
  if euiMinimap() then return end  -- EllesmereUI lays the row out itself
  local a = math.rad(db.mmAngle or 200)
  local r = (Minimap:GetWidth() / 2) + 6
  mm:ClearAllPoints()
  mm:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

local function minimapTooltip(owner)
  GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
  GameTooltip:AddLine("Coinwise")
  pcall(function()
    GameTooltip:AddDoubleLine("Today", money(earnedSince(todayStart())), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("This week", money(earnedSince(weekStart(now()))), 1, 1, 1, 1, 1, 1)
    local a = CW.Alerts()
    if #a.up > 0 then GameTooltip:AddLine(#a.up .. " price alert" .. (#a.up == 1 and "" or "s"), 0.5, 0.83, 0.42) end
  end)
  GameTooltip:AddLine("Click: report  ·  Right-click: alerts" .. (euiMinimap() and "" or "  ·  Drag: move"), 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

local function buildMinimap()
  if mm or not Minimap then return end
  local eui = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("EllesmereUIMinimap")
  mm = CreateFrame("Button", "CoinwiseMinimapButton", Minimap)
  mm:SetSize(28, 28)
  mm:SetFrameStrata("MEDIUM")
  mm:SetFrameLevel(8)
  if not eui then
    -- our own framed look; under EllesmereUI its row draws the box instead
    local bg = mm:CreateTexture(nil, "BACKGROUND")
    bg:SetColorTexture(0.071, 0.059, 0.047, 0.95)
    bg:SetAllPoints()
    local ring = accentTex(mm, "BORDER")
    ring:SetPoint("TOPLEFT", -1, 1); ring:SetPoint("BOTTOMRIGHT", 1, -1)
    local inner = mm:CreateTexture(nil, "BORDER", nil, 1)
    inner:SetColorTexture(0.071, 0.059, 0.047, 1)
    inner:SetPoint("TOPLEFT", 1, -1); inner:SetPoint("BOTTOMRIGHT", -1, 1)
  end
  local icon = mm:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(ICON)
  icon:SetPoint("TOPLEFT", 2, -2); icon:SetPoint("BOTTOMRIGHT", -2, 2)
  mm.icon = icon  -- EllesmereUI (and LibDBIcon-style skins) look for .icon
  local hl = mm:CreateTexture(nil, "HIGHLIGHT")
  hl:SetColorTexture(1, 1, 1, 0.12)
  hl:SetAllPoints(icon)
  mm:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  mm:SetScript("OnClick", function(_, btn) CW.Toggle(btn == "RightButton" and 4 or nil) end)
  if not eui then
    mm:RegisterForDrag("LeftButton")
    mm:SetScript("OnDragStart", function(self)
      self:SetScript("OnUpdate", function()
        local mx, my = Minimap:GetCenter()
        local x, y = GetCursorPosition()
        local s = Minimap:GetEffectiveScale()
        db.mmAngle = math.deg(math.atan2(y / s - my, x / s - mx))
        placeMinimap()
      end)
    end)
    mm:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  end
  mm:SetScript("OnEnter", minimapTooltip)
  mm:SetScript("OnLeave", function() GameTooltip:Hide() end)
  placeMinimap()
  mm:SetShown(db.button ~= false)
  if eui then
    pcall(euiUngroup)                                   -- before EllesmereUI's first layout
    later(2, function() pcall(euiUngroup) end)          -- in case its settings weren't ready yet
  end
end

-- Blizzard's addon compartment (the list button by the minimap), from the .toc
function Coinwise_OnCompartmentClick(_, button)
  CW.Toggle(button == "RightButton" and 4 or nil)
end
function Coinwise_OnCompartmentEnter(_, frame)
  if frame then minimapTooltip(frame) end
end
function Coinwise_OnCompartmentLeave()
  GameTooltip:Hide()
end

---------------------------------------------------------------------------
-- sell list: the mailbox's "Vendor now" items, kept for the next merchant
---------------------------------------------------------------------------
-- Each mailbox visit adds what Coinwise says to vendor (the same call as Vendor now, made in
-- Recap.lua) to this character's list. At a merchant a small panel beside the vendor names each
-- item and what it sells for, the items glow in the default bags (and get a tooltip line, which bag
-- add-ons show too), and "Sell these" sells them after you confirm. Only items on the list are
-- ever sold, and never a quest item or one a vendor won't buy. An item drops off once it's sold
-- (by the button or by hand), when no vendor will buy it, or a week after it was last added if it
-- isn't in your bags.

do
  local KEEP = 7 * 86400
  local GAP = 0.25     -- seconds between two sales
  local ROWS = 10      -- items shown before "+N more"
  local SELL_W = 300
  local QUEST = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12
  local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local useItem = (C_Container and C_Container.UseContainerItem) or UseContainerItem

  local function charKey()
    local n = UnitName and UnitName("player") or "?"
    local r = GetRealmName and GetRealmName() or "?"
    return n .. "-" .. r
  end

  -- this character's list: [lower name] = { name, id, qty, each = vendor copper per item, at }
  function SL.List(create)
    if not db then return nil end
    local k = charKey()
    if create then
      db.sellList = db.sellList or {}
      db.sellList[k] = db.sellList[k] or {}
    end
    return db.sellList and db.sellList[k]
  end

  function SL.Count()
    local n = 0
    for _ in pairs(SL.List() or {}) do n = n + 1 end
    return n
  end

  function SL.Has(name)
    local list = SL.List()
    return list and name and list[name:lower()] ~= nil
  end

  -- At the start of a mailbox visit: what the list holds before this visit's mail is read, so the
  -- panel redrawing many times in one visit doesn't count the same returned item twice.
  function SL.VisitStart()
    local base = {}
    for k, e in pairs(SL.List() or {}) do base[k] = e.qty or 1 end
    visit.sellBase = base
  end

  -- After mail is read: add this visit's vendor items (list = the mail events the panel shows).
  function SL.Note(list)
    if db.sell == false or not (CoinwiseRecap and CoinwiseRecap.Plan) then return end
    local p = CoinwiseRecap.Plan(list or {})
    local items, base = nil, visit.sellBase or {}
    for _, x in ipairs(p.back or {}) do
      if x.act == "vendor" and x.name then
        items = items or SL.List(true)
        local k, qty = x.name:lower(), math.max(1, x.qty or 1)
        local e = items[k] or { name = x.name }
        e.id = e.id or x.id
        e.qty = (base[k] or 0) + qty
        if x.vendor and x.vendor > 0 then e.each = math.floor(x.vendor / qty + 0.5) end
        e.at = now()
        items[k] = e
      end
    end
  end

  local function slotInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
      local i = C_Container.GetContainerItemInfo(bag, slot)
      if not (i and i.hyperlink) then return nil end
      return { link = i.hyperlink, count = i.stackCount or 1, locked = i.isLocked, noValue = i.hasNoValue }
    elseif GetContainerItemInfo then
      local _, n, locked, _, _, _, link, _, noValue = GetContainerItemInfo(bag, slot)
      if not link then return nil end
      return { link = link, count = n or 1, locked = locked, noValue = noValue }
    end
  end

  -- Where each listed item sits in your bags, and which stacks "Sell these" would sell: whole
  -- stacks only, never more than the amount that came back (a bigger merged stack is left alone).
  -- found[k] = { have, sell = { {bag, slot, count, value} }, value, big, unsellable }
  function SL.Scan()
    local items, found = SL.List() or {}, {}
    if not (numSlots and next(items)) then return found end
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, last do
      local okN, n = pcall(numSlots, bag)
      for slot = 1, (okN and tonumber(n)) or 0 do
        local okS, s = pcall(slotInfo, bag, slot)
        local name = okS and s and s.link:match("%[(.-)%]")
        local k = name and name:lower()
        local e = k and items[k]
        if e then
          local f = found[k] or { have = 0, stacks = {}, sell = {}, value = 0, sellable = 0 }
          found[k] = f
          f.have = f.have + s.count
          local ok, _, _, _, _, _, _, _, _, _, _, price, classID = pcall(getInfo, s.link)
          price = ok and tonumber(price) or nil
          local each = (price and price > 0) and price or (price == nil and e.each) or 0
          if not s.noValue and each > 0 and classID ~= QUEST then
            f.sellable = f.sellable + s.count
            f.stacks[#f.stacks + 1] = { bag = bag, slot = slot, count = s.count, each = each, locked = s.locked }
          end
        end
      end
    end
    for k, f in pairs(found) do
      local left = items[k].qty or 1
      table.sort(f.stacks, function(a, b) return a.count < b.count end)
      for _, st in ipairs(f.stacks) do
        if st.count <= left and not st.locked then
          left = left - st.count
          st.value = st.each * st.count
          f.value = f.value + st.value
          f.sell[#f.sell + 1] = st
        elseif st.count > left and left > 0 then
          f.big = true
        end
      end
      f.unsellable = f.have > 0 and f.sellable == 0
    end
    return found
  end

  -- Keep the list honest: count what left your bags at the merchant as sold, drop what no vendor
  -- buys, and forget, after a week, what isn't in your bags.
  -- track: at (or just after) a merchant, where what leaves your bags was sold.
  function SL.Settle(found, track)
    local items = SL.List()
    if not items then return end
    for k, e in pairs(items) do
      local f = found[k]
      local have = f and f.have or 0
      if track and SL.seen[k] and have < SL.seen[k] then
        e.qty = (e.qty or 1) - (SL.seen[k] - have)
      end
      if track then SL.seen[k] = have end
      if (e.qty or 1) <= 0 or (f and f.unsellable) or (have == 0 and now() - (e.at or 0) > KEEP) then
        items[k] = nil
        SL.seen[k] = nil
      end
    end
  end

  ---------------------------------------------------------------- bag glow

  -- The default bag windows only (bag add-ons draw their own buttons; the tooltip line covers them).
  local function eachBagButton(fn)
    local frames = {}
    if ContainerFrameCombinedBags then frames[#frames + 1] = ContainerFrameCombinedBags end
    for i = 1, (NUM_CONTAINER_FRAMES or 13) do
      local f = _G["ContainerFrame" .. i]
      if f then frames[#frames + 1] = f end
    end
    for _, f in ipairs(frames) do
      if f:IsShown() then
        if f.EnumerateValidItems then
          for _, b in f:EnumerateValidItems() do
            local bag = b.GetBagID and b:GetBagID() or (b:GetParent() and b:GetParent():GetID())
            fn(b, bag, b:GetID())
          end
        else
          local name = f:GetName()
          for j = 1, 40 do
            local b = name and _G[name .. "Item" .. j]
            if not b then break end
            fn(b, f:GetID(), b:GetID())
          end
        end
      end
    end
  end

  function SL.Glow(found)
    for _, g in pairs(SL.glows) do g:Hide() end
    if not found then return end
    local want = {}
    for _, f in pairs(found) do
      for _, st in ipairs(f.sell) do want[st.bag .. ":" .. st.slot] = true end
    end
    if not next(want) then return end
    eachBagButton(function(b, bag, slot)
      if bag and slot and want[bag .. ":" .. slot] and b:IsShown() then
        local g = SL.glows[b]
        if not g then
          g = b:CreateTexture(nil, "OVERLAY", nil, 7)
          g:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
          g:SetBlendMode("ADD")
          g:SetVertexColor(1, 0.45, 0.25)
          g:SetPoint("CENTER")
          local w = b:GetWidth() or 37
          g:SetSize(w * 1.8, w * 1.8)
          SL.glows[b] = g
        end
        g:Show()
      end
    end)
  end

  ---------------------------------------------------------------- the panel

  local function confirmText(n, value)
    local s = string.format("Sell %d item%s from your Coinwise sell list for %s?", n, n == 1 and "" or "s", money(value))
    if n > 12 then s = s .. "\n\nOnly the last 12 can be bought back." end
    return s
  end

  local function buildPanel()
    local f = CreateFrame("Frame", "CoinwiseSellList", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetWidth(SELL_W)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    flatBackdrop(f, 0.071, 0.059, 0.047, 0.97, 0.09)
    local top = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    top:SetColorTexture(0, 0, 0, 0.5); top:SetPoint("TOPLEFT", 1, -1); top:SetPoint("TOPRIGHT", -1, -1); top:SetHeight(25)
    local title = text(f, 12, C_WHITE, "CENTER")
    title:SetPoint("TOP", 0, -7)
    title:SetText("SELL LIST · COINWISE")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function() SL.shut = true; f:Hide(); SL.Glow(nil) end)
    if skin and skin.CloseButton then pcall(skin.CloseButton, close) end
    dragBar(f, 26, function(pos) db.sellPos = pos end)
    f.note = text(f, 11, C_DIM, "LEFT", true)
    f.note:SetPoint("TOPLEFT", 12, -34)
    f.note:SetWidth(SELL_W - 24)
    f.note:SetText("From the mailbox's Vendor now. Right-click an item to keep it.")
    f.extra = text(f, 11, C_DIM, "LEFT", true)
    f.extra:SetWidth(SELL_W - 24)
    f.total = text(f, 12, C_WHITE, "LEFT")
    f.go = button(f, "Sell these", 120, 22)
    f.go:SetScript("OnClick", function() SL.Ask() end)
    f:Hide()
    SL.panel = f
    if StaticPopupDialogs then
      StaticPopupDialogs.COINWISE_SELL = {
        text = "%s",
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function() SL.Run() end,
        timeout = 0,
        whileDead = false,
        hideOnEscape = true,
        preferredIndex = 3,
      }
    end
    return f
  end

  local function row(i)
    local f = SL.panel
    local r = SL.rows[i]
    if not r then
      r = CreateFrame("Button", nil, f)
      r:SetHeight(18)
      r:RegisterForClicks("RightButtonUp")
      local hl = r:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.06)
      r.l = text(r, 12, C_WHITE, "LEFT")
      r.l:SetPoint("LEFT", 0, 0)
      r.r = text(r, 12, C_WHITE, "RIGHT")
      r.r:SetPoint("RIGHT", 0, 0)
      r:SetScript("OnEnter", function(self)
        if not (GameTooltip and self.key) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.bag and GameTooltip.SetBagItem then GameTooltip:SetBagItem(self.bag, self.slot)
        else GameTooltip:SetText(self.name or "") end
        GameTooltip:AddLine("Right-click to keep it (takes it off the sell list)", 0.6, 0.6, 0.6)
        GameTooltip:Show()
      end)
      r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      r:SetScript("OnClick", function(self)
        local items = SL.List()
        if items and self.key then items[self.key] = nil end
        if GameTooltip then GameTooltip:Hide() end
        SL.Show()
      end)
      SL.rows[i] = r
    end
    return r
  end

  -- Draw (or hide) the panel at an open merchant. It only shows when something on the list is in
  -- your bags and can be sold.
  function SL.Show()
    if not (db and SL.open) or db.sell == false then return end
    local found = SL.Scan()
    SL.Settle(found, true)
    local items = SL.List() or {}
    local shown, n, value, notes, away = {}, 0, 0, {}, {}
    for k, e in pairs(items) do
      local f = found[k]
      if f and #f.sell > 0 then
        local c = 0
        for _, st in ipairs(f.sell) do c = c + st.count end
        shown[#shown + 1] = { key = k, name = e.name, count = c, value = f.value, at = f.sell[1] }
        n, value = n + c, value + f.value
        if f.big then notes[#notes + 1] = e.name end
      elseif f and f.big then
        notes[#notes + 1] = e.name
      elseif not f then
        away[#away + 1] = e.name
      end
    end
    SL.found = found
    if #shown == 0 or SL.shut then
      if SL.panel then SL.panel:Hide() end
      SL.Glow(nil)
      return
    end
    table.sort(shown, function(a, b) return a.value > b.value end)
    local p = SL.panel or buildPanel()
    local y = -34 - p.note:GetStringHeight() - 8
    for i = 1, math.min(ROWS, #shown) do
      local x, r = shown[i], row(i)
      r.key, r.name, r.bag, r.slot = x.key, x.name, x.at.bag, x.at.slot
      r.l:SetText(itemText(x.name) .. (x.count > 1 and (DIM .. " x" .. x.count .. "|r") or ""))
      r.r:SetText(money(x.value))
      r.l:SetWidth(SELL_W - 24 - r.r:GetStringWidth() - 8)
      r:ClearAllPoints(); r:SetPoint("TOPLEFT", 12, y); r:SetPoint("TOPRIGHT", -12, y)
      r:Show()
      y = y - 20
    end
    for i = math.min(ROWS, #shown) + 1, #SL.rows do SL.rows[i]:Hide() end
    local extra = {}
    if #shown > ROWS then extra[#extra + 1] = "+" .. (#shown - ROWS) .. " more on the list (the button sells them too)" end
    if #notes > 0 then extra[#extra + 1] = "In a stack bigger than what came back, sell by hand: " .. table.concat(notes, ", ") end
    if #away > 0 then extra[#extra + 1] = "Not in your bags: " .. table.concat(away, ", ", 1, math.min(3, #away)) .. (#away > 3 and ", ..." or "") end
    if #extra > 0 then
      p.extra:SetText(table.concat(extra, "\n"))
      p.extra:ClearAllPoints(); p.extra:SetPoint("TOPLEFT", 12, y - 2); p.extra:Show()
      y = y - 2 - p.extra:GetStringHeight() - 6
    else
      p.extra:Hide()
    end
    p.total:SetText(string.format("%d item%s for %s", n, n == 1 and "" or "s", money(value)))
    p.total:ClearAllPoints(); p.total:SetPoint("TOPLEFT", 12, y - 6)
    p.go:SetText(SL.busy and "Selling..." or "Sell these")
    p.go:SetEnabled(not SL.busy)
    p.go:ClearAllPoints(); p.go:SetPoint("TOPRIGHT", -12, y - 2)
    p:SetHeight(-y + 34)
    SL.pending = { n = n, value = value }
    if not p:IsShown() then
      p:ClearAllPoints()
      local pos = db.sellPos
      if pos then p:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
      elseif MerchantFrame then p:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", 6, 0)
      else p:SetPoint("CENTER", UIParent, "CENTER", 0, 120) end
      p:Show()
    end
    SL.Glow(found)
  end

  function SL.Ask()
    local pend = SL.pending
    if SL.busy or not (pend and pend.n > 0) then return end
    if StaticPopup_Show and StaticPopupDialogs and StaticPopupDialogs.COINWISE_SELL then
      StaticPopup_Show("COINWISE_SELL", confirmText(pend.n, pend.value))
    end
  end

  local function merchantUp()
    return SL.open and not (MerchantFrame and not MerchantFrame:IsShown())
  end

  -- Sell the listed stacks one at a time, checking before each one that the merchant is still open
  -- and the slot still holds the same item (so nothing else is ever used or sold).
  function SL.Run()
    if SL.busy or not merchantUp() then return end
    local queue = {}
    for k, f in pairs(SL.Scan()) do
      for _, st in ipairs(f.sell) do queue[#queue + 1] = { key = k, bag = st.bag, slot = st.slot, count = st.count } end
    end
    if #queue == 0 or not useItem then return end
    SL.busy = true
    local start = GetMoney and GetMoney() or nil
    local done = 0
    local function finish()
      SL.busy = false
      later(0.6, function()
        local got = start and GetMoney and (GetMoney() - start) or nil
        if done > 0 then
          print("|cffdca77f[Coinwise]|r " .. string.format("sold %d item%s from your sell list%s.", done, done == 1 and "" or "s",
            got and got > 0 and (" for " .. money(got)) or ""))
        end
        pcall(SL.Show)
      end)
    end
    local i = 0
    local function step()
      i = i + 1
      local q = queue[i]
      if not q or not merchantUp() then return finish() end
      local okS, s = pcall(slotInfo, q.bag, q.slot)
      local name = okS and s and s.link:match("%[(.-)%]")
      if name and name:lower() == q.key and s.count == q.count and not s.locked and not s.noValue then
        if pcall(useItem, q.bag, q.slot) then done = done + q.count end
      end
      later(GAP, step)
    end
    if SL.panel then SL.panel.go:SetText("Selling..."); SL.panel.go:SetEnabled(false) end
    step()
  end

  function SL.MerchantShow()
    SL.open, SL.shut, SL.seen = true, false, {}
    later(0.3, function() pcall(SL.Show) end) -- after the default UI opens the bags
  end

  function SL.MerchantClosed()
    SL.open = false
    if SL.panel then SL.panel:Hide() end
    SL.Glow(nil)
    if StaticPopup_Hide then pcall(StaticPopup_Hide, "COINWISE_SELL") end
    -- the last sale's bag update can land just after the window closes: count it, then stop tracking
    later(1, function()
      if SL.open then return end
      pcall(SL.Settle, SL.Scan(), true)
      SL.seen = {}
    end)
  end

  function SL.BagsChanged()
    if not SL.open or SL.pendingBags then return end
    SL.pendingBags = true
    later(0.2, function() SL.pendingBags = false; pcall(SL.Show) end)
  end
end

---------------------------------------------------------------------------
-- tooltips
---------------------------------------------------------------------------

local tipCache, tipCacheAt = {}, 0

local function tipInfo(name)
  if now() - tipCacheAt > 60 then tipCache, tipCacheAt = {}, now() end
  local c = tipCache[name]
  if c ~= nil then return c end
  local m = getModel()
  local it = m.items[name:lower()]
  if not it or it.sales == 0 then tipCache[name] = false; return false end
  local ws = weekStart(now())
  local wq, wn = 0, 0
  for _, e in ipairs(m.list) do
    if e.kind == "sold" and e.t >= ws and e.name == it.name then wq, wn = wq + e.qty, wn + e.net end
  end
  local usual = usualEach(it)
  local d = market(name)
  local lines = {}
  if wq > 0 then
    lines[#lines + 1] = { string.format("You sold %d this week, avg %s each", wq, money(wn / wq)), 1, 1, 1 }
  else
    lines[#lines + 1] = { string.format("%d sale%s, usually %s each", it.sales, it.sales == 1 and "" or "s", money(usual or 0)), 1, 1, 1 }
  end
  if usual and d and d.min and d.min > 0 then
    local ch = d.min / usual - 1
    local thr = (db.alertPct or 40) / 100
    if ch >= thr then
      lines[#lines + 1] = { string.format("AH now %s, +%d%%: post it", money(d.min), math.floor(ch * 100 + 0.5)), 0.5, 0.83, 0.42 }
    elseif ch <= -0.25 then
      lines[#lines + 1] = { string.format("AH now %s, %d%%: hold it", money(d.min), math.floor(ch * 100 + 0.5)), 1, 0.54, 0.36 }
    end
  end
  tipCache[name] = lines
  return lines
end

local function tipName(tt, data)
  local name, link
  if tt.GetItem then name, link = tt:GetItem() end
  if name and name ~= "" then return name end
  link = link or (data and data.hyperlink)
  name = link and link:match("%[(.-)%]")
  if name and name ~= "" then return name end
  local id = data and data.id
  return id and (itemInfo(id))
end

local tipError
local function addTip(tt, data)
  if not db then return end
  if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
  local ok, err = pcall(function()
    local name = tipName(tt, data)
    if not name then return end
    -- on the sell list (by the full name in the link, so "of Stamina" and the like count)
    local link = tt.GetItem and select(2, tt:GetItem()) or (data and data.hyperlink)
    local full = link and link:match("%[(.-)%]")
    local onList = db.sell ~= false and (SL.Has(full) or SL.Has(name))
    local lines = db.tips ~= false and tipInfo(name)
    local craft = db.tips ~= false and CoinwiseCrafts and CoinwiseCrafts.TipLines(name)
    if not (lines or onList or craft) then return end
    local r, g, b = accentColor()
    tt:AddLine("Coinwise", r, g, b)
    if onList then tt:AddLine("  On your sell list: vendor it", 1, 0.54, 0.36) end
    for _, l in ipairs(lines or {}) do tt:AddLine("  " .. l[1], l[2], l[3], l[4]) end
    for _, l in ipairs(craft or {}) do tt:AddLine("  " .. l[1], l[2], l[3], l[4]) end
  end)
  if not ok and not tipError then
    tipError = true
    print("|cffffd200Coinwise|r tooltip error (shown once): " .. tostring(err))
  end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, addTip)
elseif GameTooltip and GameTooltip.HookScript then
  GameTooltip:HookScript("OnTooltipSetItem", function(tt) addTip(tt) end)
end

---------------------------------------------------------------------------
-- chat notes
---------------------------------------------------------------------------

local function say(s) print("|cffdca77f[Coinwise]|r " .. s) end

-- Old auction prices: a nudge to scan when you're in a city with an auction house.
-- Prices older than this count as old: 4 hours by default, /cw scan 2h to change.
-- The city reminder comes at most once per that same stretch (never more than hourly).
local function scanOld() return (db and db.scanSecs) or 4 * 3600 end
local AH_CITIES = {
  ["Orgrimmar"] = true, ["Thunder Bluff"] = true, ["Undercity"] = true,
  ["Stormwind City"] = true, ["Stormwind"] = true, ["Ironforge"] = true, ["Darnassus"] = true,
  ["Booty Bay"] = true, ["Gadgetzan"] = true, ["Everlook"] = true,
}

-- Seconds since Goldwright last scanned this realm type + faction's AH (nil = never).
local function scanAge()
  local S = _G.GoldwrightScans
  if type(S) ~= "table" then return nil end
  local rs, side
  if GW and GW.House then
    local ok, h = pcall(GW.House)
    if ok and h then rs = h.ruleset; side = GW.HOUSE_NAMES and GW.HOUSE_NAMES[h.side] or h.side end
  end
  local best
  for _, e in ipairs(S.history or {}) do
    local hs = e.house or ""
    if e.at and (not rs or hs:find(rs, 1, true)) and (not side or hs:find(side, 1, true)) then
      if not best or e.at > best then best = e.at end
    end
  end
  best = best or S.lastDataAt
  return best and (now() - best) or nil
end
CW.ScanAge = scanAge

local function inAHCity()
  local zone = GetRealZoneText and GetRealZoneText() or (GetZoneText and GetZoneText())
  local sub = GetSubZoneText and GetSubZoneText()
  local named = (zone and AH_CITIES[zone]) or (sub and AH_CITIES[sub])
  -- Forever's Skyborne cities aren't in the list: any capital rest area counts too
  return named or (IsResting and IsResting() and zone and zone:find("City", 1, true)), zone
end

local function scanText(age)
  return age and ("Auction prices are " .. ago(age) .. " old") or "No auction scan yet for this realm"
end

-- In a city: remind once (then not again for 6 hours).
local function scanCityNote()
  if db.scan == false or db.chat == false then return end
  local age = scanAge()
  if age and age < scanOld() then return end
  local city, zone = inAHCity()
  if not city then return end
  if db.scanNagAt and now() - db.scanNagAt < math.max(3600, scanOld()) then return end
  db.scanNagAt = now()
  say(scanText(age) .. ". You're in " .. (zone or "town") .. ": stop by the auction house and run a Goldwright scan so prices and alerts are up to date. (/cw scan off to stop these)")
end

-- At the auction house: say it right there (once per 30 minutes).
local function scanAHNote()
  if db.scan == false or db.chat == false then return end
  local age = scanAge()
  if age and age < scanOld() then return end
  if db.scanAHAt and now() - db.scanAHAt < 1800 then return end
  db.scanAHAt = now()
  say(scanText(age) .. ". Run a Goldwright scan now to refresh them.")
end

local function loginNotes()
  if db.chat == false then return end
  local ws = weekStart(now())
  if db.lastWeekNote ~= ws then
    local r = CW.Report(-1)
    if r.earned > 0 then
      local ch = ""
      if r.prevKept > 0 then
        local c = (r.kept - r.prevKept) / r.prevKept
        ch = string.format(", %s %d%%", c >= 0 and "up" or "down", math.floor(math.abs(c) * 100 + 0.5))
      end
      say(string.format("Last week you kept %s%s. Type /cw for the report.", money(r.kept), ch))
    end
    db.lastWeekNote = ws
  end
  if db.alertLogin ~= false and db.lastAlertDay ~= date("%Y-%m-%d") then
    local a = CW.Alerts()
    for i = 1, math.min(3, #a.up) do
      local x = a.up[i]
      say(string.format("%sPrice alert:|r %s is %s, %d%% above what you usually get. %s.", GREEN, itemText(x.name),
        money(x.now), math.floor(x.change * 100 + 0.5), x.todo:gsub("^%l", string.upper)))
    end
    db.lastAlertDay = date("%Y-%m-%d")
  end
end

---------------------------------------------------------------------------
-- loot notes (for the Farm tab)
---------------------------------------------------------------------------

local function toPattern(fmt)
  if not fmt then return nil end
  local p = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
  p = p:gsub("%%%d?%$?s", "(.+)")
  p = p:gsub("%%%d?%$?d", "(%%d+)")
  return "^" .. p .. "$"
end
local LOOT_MULTI = toPattern(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.")
local LOOT_ONE = toPattern(LOOT_ITEM_SELF or "You receive loot: %s.")
local COIN = {
  { pat = (GOLD_AMOUNT or "%d Gold"):gsub("%%d", "(%%d+)"), mul = 10000 },
  { pat = (SILVER_AMOUNT or "%d Silver"):gsub("%%d", "(%%d+)"), mul = 100 },
  { pat = (COPPER_AMOUNT or "%d Copper"):gsub("%%d", "(%%d+)"), mul = 1 },
}

local function zone()
  local z = GetRealZoneText and GetRealZoneText() or ""
  return z ~= "" and z or nil
end

local function inCity()
  return IsResting and IsResting()
end

local function onLoot(msg)
  local link, qty = msg:match(LOOT_MULTI)
  if not link then link = msg:match(LOOT_ONE); qty = 1 end
  if not link or not link:find("|Hitem:") then return end
  local z = zone()
  if not z or inCity() then return end
  local id = tonumber(link:match("item:(%d+)"))
  local name, _, q, sell, bind = itemInfo(link)
  name = name or link:match("%[(.-)%]")
  if not name then return end
  noteLoot({ t = now(), z = z, n = name, id = id, q = tonumber(qty) or 1, vp = sell or 0,
    v0 = (q == 0 or bind == 1 or bind == 4) and true or nil, hk = houseKey() })
end

local function onMoney(msg)
  local c = 0
  for _, k in ipairs(COIN) do
    local n = msg:match(k.pat)
    if n then c = c + tonumber(n) * k.mul end
  end
  local z = zone()
  if c > 0 and z and not inCity() then noteLoot({ t = now(), z = z, c = c, hk = houseKey() }) end
end

---------------------------------------------------------------------------
-- EllesmereUI: skin through its public API and follow live theme changes
---------------------------------------------------------------------------

if EllesmereUI and EllesmereUI.RegisterSkin then
  EllesmereUI.RegisterSkin("Coinwise", function(S)
    skin = S
    FONT = nil -- take EllesmereUI's font for anything built from now on
    paintAccent()
    if S.OnLooksChanged then
      S.OnLooksChanged(function()
        paintAccent()
        if main and main:IsShown() then showTab(current) end
      end)
    end
  end)
end

---------------------------------------------------------------------------
-- events and commands
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- the old MailRecap add-on: its saved data was copied in (Recap.lua); turn it
-- off so there's one panel, and take over /recap
---------------------------------------------------------------------------

local function isLoaded(name)
  local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  return f and f(name)
end

function quietOldMailRecap()
  local p = _G.MailRecapPanel
  if not p then return end
  p:Hide()
  if not p.cwQuiet then
    p.cwQuiet = true
    p:HookScript("OnShow", function(self) self:Hide() end)
  end
end

function retireOldMailRecap()
  if not isLoaded("MailRecap") then return end
  local off = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
  if off then pcall(off, "MailRecap") end
  if not db.saidRecapMoved then
    db.saidRecapMoved = true
    print("|cffdca77f[Coinwise]|r MailRecap is part of Coinwise now (your deposit history came along). " ..
      "The old MailRecap add-on is switched off from your next login; /recap still works.")
  end
end

local function recapSlash(msg)
  msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local R = CoinwiseRecap
  if not (db and R and R.DB()) then return end
  local rdb, C = R.DB(), R.Colors
  local tag = "|cffdca77f[Coinwise]|r "
  if msg == "off" then
    rdb.auto = false
    print(tag .. "the recap won't open at the mailbox. /recap on to turn it back on.")
  elseif msg == "on" then
    rdb.auto = nil
    print(tag .. "the recap will open at the mailbox.")
  elseif msg == "all" then
    rdb.allRealms = true; pcall(R.Snapshot)
    print(tag .. "the recap counts every realm. /recap here to count only this one.")
  elseif msg == "here" then
    rdb.allRealms = nil; pcall(R.Snapshot)
    print(tag .. "the recap counts only " .. (R.HouseLabel() or "this realm") .. ".")
  elseif msg == "lost" or msg == "deposits" then
    local ok, rows = pcall(R.Lost)
    if not ok then print(tag .. "error: " .. tostring(rows)) return end
    if not rows then print(tag .. "no auction posts noted on this realm yet: deposits count from your next post.") return end
    if #rows == 0 then print(tag .. "no deposits lost in " .. date("%B") .. " so far.") return end
    print(tag .. "deposits lost in " .. date("%B") .. ":")
    for i = 1, math.min(10, #rows) do
      local pi = rows[i].pi
      local net = pi.sold - pi.lost
      print(string.format("  %s%s|r  lost %s%s|r  ·  sold %s  ·  %s", C.WHITE, pi.name, C.RED, R.Money(rows[i].m), R.Money(pi.sold),
        net < 0 and (C.RED .. "behind " .. R.Money(-net) .. "|r") or (C.GREEN .. "ahead " .. R.Money(net) .. "|r")))
    end
  else
    CW.ShowRecap()
  end
end

SLASH_MAILRECAP1 = "/recap"
SLASH_MAILRECAP2 = "/mailrecap"
SlashCmdList.MAILRECAP = recapSlash

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return end
    CoinwiseDB = CoinwiseDB or {}
    db = CoinwiseDB
    if db.alertPct == nil then db.alertPct = 40 end
  elseif event == "PLAYER_LOGIN" then
    GW = _G.Goldwright
    if CoinwiseRecap then
      local ok, err = pcall(CoinwiseRecap.Init, db)
      if not ok then print("|cffffd200Coinwise|r recap error: " .. tostring(err)) end
    end
    if CoinwiseCrafts then
      local ok, err = pcall(CoinwiseCrafts.Init, db)
      if not ok then print("|cffffd200Coinwise|r crafts error: " .. tostring(err)) end
      later(6, function()
        local okB, n = pcall(CoinwiseCrafts.Backfill)
        if okB and n and n > 0 then
          say(string.format("now tracks profit on what you craft. Added %d item%s you crafted and posted in the last few days. /cw crafts to see them.",
            n, n == 1 and "" or "s"))
        end
      end)
      pcall(self.RegisterEvent, self, "UNIT_SPELLCAST_SUCCEEDED")
      pcall(self.RegisterEvent, self, "TRADE_SKILL_SHOW")
      pcall(self.RegisterEvent, self, "TRADE_SKILL_LIST_UPDATE")
    end
    pcall(retireOldMailRecap)
    pcall(pruneLoot)
    pcall(buildMinimap)
    for _, e in ipairs({ "AUCTION_HOUSE_AUCTION_CREATED", "AUCTION_HOUSE_POST_WARNING", "AUCTION_HOUSE_SHOW_ERROR",
      "AUCTION_HOUSE_CLOSED" }) do
      pcall(self.RegisterEvent, self, e)
    end
    self:RegisterEvent("CHAT_MSG_LOOT")
    self:RegisterEvent("CHAT_MSG_MONEY")
    self:RegisterEvent("MAIL_SHOW")
    self:RegisterEvent("MAIL_INBOX_UPDATE")
    self:RegisterEvent("MAIL_CLOSED")
    self:RegisterEvent("MERCHANT_SHOW")
    self:RegisterEvent("MERCHANT_CLOSED")
    if not pcall(self.RegisterEvent, self, "BAG_UPDATE_DELAYED") then self:RegisterEvent("BAG_UPDATE") end
    pcall(self.RegisterEvent, self, "AUCTION_HOUSE_SHOW")
    later(8, function()
      local ok, err = pcall(loginNotes)
      if not ok then print("|cffffd200Coinwise|r error: " .. tostring(err)) end
      pcall(scanCityNote)
    end)
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    self:RegisterEvent("PLAYER_UPDATE_RESTING")
  elseif event == "TRADE_SKILL_SHOW" then
    if CoinwiseCrafts then later(1.5, function() pcall(CoinwiseCrafts.WindowNote, say) end) end
  elseif event == "TRADE_SKILL_LIST_UPDATE" then
    if CoinwiseCrafts and not self.learnPending then
      self.learnPending = true
      later(2, function() self.learnPending = false; pcall(CoinwiseCrafts.Learn) end)
    end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, spellID = ...
    if unit == "player" and CoinwiseCrafts then
      local ok, added = pcall(CoinwiseCrafts.OnCast, spellID)
      -- keep the Crafts tab current while it's open
      if main and main:IsShown() and current == 5 and pages[5] then pcall(fillers[5], pages[5]) end
    end
  elseif event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_UPDATE_RESTING" then
    if not self.scanPending then
      self.scanPending = true
      later(3, function() self.scanPending = false; pcall(scanCityNote) end)
    end
  elseif event == "CHAT_MSG_LOOT" then
    local msg = ...
    pcall(onLoot, msg)
  elseif event == "CHAT_MSG_MONEY" then
    local msg = ...
    pcall(onMoney, msg)
  elseif event == "MAIL_SHOW" then
    if not self.mailHooked and MailFrame then
      -- closing the mailbox window closes the panel too, even when the game
      -- doesn't send MAIL_CLOSED straight away
      self.mailHooked = true
      MailFrame:HookScript("OnHide", function() if visit.open then closeBox() end end)
    end
    pcall(quietOldMailRecap)
    pcall(SL.VisitStart)
    visit.open, visit.shut, visit.list = true, false, {}
    visit.mail, visit.seen = {}, {}
    pcall(collectInbox)
    if CoinwiseRecap and not CoinwiseRecap.HasSnapshot() then pcall(CoinwiseRecap.Snapshot) end
    model = nil
    pcall(showBox, false) -- straight away; new mail fills in as Goldwright reads it
  elseif event == "MAIL_INBOX_UPDATE" then
    if visit.open and not self.mailPending then
      self.mailPending = true
      later(0.8, function()
        self.mailPending = false
        pcall(refreshVisit)
      end)
    end
  elseif event == "MAIL_CLOSED" then
    if visit.open then
      visit.open = false
      closeBox()
      if CoinwiseRecap then pcall(CoinwiseRecap.Snapshot) end -- what's been read is old news next visit
    end
  elseif event == "MERCHANT_SHOW" then
    pcall(SL.MerchantShow)
  elseif event == "MERCHANT_CLOSED" then
    pcall(SL.MerchantClosed)
  elseif event == "BAG_UPDATE_DELAYED" or event == "BAG_UPDATE" then
    pcall(SL.BagsChanged)
  elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
    if CoinwiseRecap then pcall(CoinwiseRecap.PostMade) end
  elseif event == "AUCTION_HOUSE_POST_WARNING" then
    if CoinwiseRecap then pcall(CoinwiseRecap.PostHeld) end
  elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
    if CoinwiseRecap then pcall(CoinwiseRecap.PostFailed) end
  elseif event == "AUCTION_HOUSE_CLOSED" then
    if CoinwiseRecap then pcall(CoinwiseRecap.AuctionClosed) end
  elseif event == "AUCTION_HOUSE_SHOW" then
    pcall(scanAHNote)
    if db.alertAH ~= false and db.chat ~= false then
      local ok = pcall(function()
        local a = CW.Alerts()
        if #a.up > 0 then
          local names = {}
          for i = 1, math.min(4, #a.up) do names[i] = itemText(a.up[i].name) .. GREEN .. string.format(" +%d%%", math.floor(a.up[i].change * 100 + 0.5)) .. "|r" end
          say("Prices up: " .. table.concat(names, ", ") .. ". /cw alerts for more.")
        end
      end)
    end
  end
end)

local TAB_CMD = { report = 1, farm = 2, time = 3, times = 3, alerts = 4, alert = 4, crafts = 5 }
SLASH_COINWISE1 = "/cw"
SLASH_COINWISE2 = "/coinwise"
local function craftSlash(rest)
  local C = CoinwiseCrafts
  if not C then return end
  local sub, more = rest:match("^(%S*)%s*(.-)$")
  sub = sub:lower()
  if sub == "add" then
    -- the item (a link or a name), then an optional cost (1g20s, 85s, 1.5 = gold) and count
    local item, tail
    if more:find("|H") then
      item, tail = more:match("^(.-|h|r)%s*(.-)$")
      item = item or more
    else
      local n, c, k = more:match("^(.-)%s+(%d[%d%.]*[gsc]?[%d%.gsc]*)%s*(%d*)$")
      if n and n ~= "" then item, tail = n, c .. " " .. (k or "") else item, tail = more, "" end
    end
    local cost, count = (tail or ""):match("^(%S*)%s*(%d*)")
    if cost and cost:match("^%d+$") and (count == nil or count == "") and not (tail or ""):find("[gsc%.]") then
      -- a lone whole number after the item: the count when there's no coin letter
      cost, count = nil, cost
    end
    local name, n, total = C.AddManual(item, cost ~= "" and cost or nil, count)
    if not name then say(n) return end
    say(string.format("noted %d %s, cost %s in all. /cw crafts to see it.", n, itemText(name), C.Coins(total)))
  elseif sub == "ideas" or sub == "idea" then
    C.ShowIdeas(say)
  elseif sub == "remove" or sub == "del" then
    local c = C.Remove(more)
    say(c and ("removed the newest " .. itemText(c.item) .. " craft.") or "no craft of that name noted.")
  else
    say("/cw crafts  ·  /cw craft ideas (what pays more crafted than selling the mats)  ·  /cw craft add [Item] 1g20s 1  (cost and count optional: without a cost it prices the recipe)  ·  /cw craft remove [Item]")
  end
end

SlashCmdList.COINWISE = function(msg)
  if not db then return end
  local raw = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local first, rest = raw:match("^(%S*)%s*(.-)$")
  if first:lower() == "craft" then return craftSlash(rest) end
  if first:lower() == "crafts" and rest:lower() == "chat" then
    if CoinwiseCrafts then CoinwiseCrafts.Report(say) end
    return
  end
  msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, arg = msg:match("^(%S*)%s*(.-)$")
  if TAB_CMD[cmd] then return CW.Toggle(TAB_CMD[cmd]) end
  if cmd == "all" then db.allRealms = true; model = nil; say("now counts every realm. /cw here for only this one.")
  elseif cmd == "here" then db.allRealms = nil; model = nil; say("counts only " .. (houseLabel() or "this realm") .. ".")
  elseif cmd == "scan" and arg:match("^%d") then
    -- /cw scan 2h | 90m | 3 (hours)
    local n, unit = arg:match("^(%d+%.?%d*)%s*([hm]?)")
    local secs = tonumber(n) and tonumber(n) * (unit == "m" and 60 or 3600)
    if secs and secs >= 600 then
      db.scanSecs = secs; db.scan = nil; db.scanNagAt = nil
      say("auction prices count as old after " .. (secs % 3600 == 0 and (secs / 3600 .. "h") or (math.floor(secs / 60) .. "m")) .. ".")
    else
      say("try /cw scan 2h or /cw scan 90m (10 minutes at least).")
    end
    return
  elseif cmd == "sell" and (arg == "" or arg == "list") then
    local names = {}
    for _, e in pairs(SL.List() or {}) do names[#names + 1] = itemText(e.name) .. ((e.qty or 1) > 1 and (" x" .. e.qty) or "") end
    table.sort(names)
    say(#names > 0 and ("sell list: " .. table.concat(names, ", ") .. ". It shows at the next merchant. /cw sell clear empties it.")
      or "your sell list is empty. The mailbox's Vendor now items go on it.")
    return
  elseif cmd == "sell" and arg == "clear" then
    if db.sellList then db.sellList[(UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")] = nil end
    if SL.panel then SL.panel:Hide() end
    pcall(SL.Glow, nil)
    say("sell list emptied.")
    return
  elseif cmd == "mail" or cmd == "tips" or cmd == "chat" or cmd == "button" or cmd == "scan" or cmd == "sell" then
    local on = arg ~= "off"
    db[cmd] = on and nil or false
    if cmd == "button" and mm then
      mm:SetShown(on)
      if on and euiMinimap() and _G._EMM_ApplyMinimap then pcall(_G._EMM_ApplyMinimap) end
    end
    if cmd == "sell" and not on then
      if SL.panel then SL.panel:Hide() end
      pcall(SL.Glow, nil)
    end
    say(cmd .. " " .. (on and "on" or "off") .. ".")
  elseif cmd == "reset" then
    db.pos, db.mailPos, db.size = nil, nil, nil
    if main then main:ClearAllPoints(); main:SetPoint("CENTER", 0, 40); main:SetSize(MIN_W, MIN_H); relayout() end
    if box and box:IsShown() then
      box:ClearAllPoints()
      if MailFrame and MailFrame:IsShown() then box:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 6, 0)
      else box:SetPoint("CENTER", UIParent, "CENTER", 0, 120) end
    end
    say("windows moved back to where they started.")
    return
  elseif cmd == "help" or cmd == "?" then
    say("/cw  open the window  ·  /cw report|farm|time|alerts  ·  /cw all|here  ·  /cw mail|tips|chat|button|scan|sell on|off  ·  /cw sell (the sell list) | sell clear  ·  /cw scan 2h (when prices count as old, default 4h)  ·  /cw crafts (the Crafts tab; crafts chat prints it) | craft add [Item] 1g20s  ·  /cw reset (window positions and size)  ·  drag a title bar to move a window, its bottom-right corner to resize")
  else
    CW.Toggle()
  end
  if main and main:IsShown() then showTab(current) end
end
