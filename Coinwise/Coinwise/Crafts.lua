-- Coinwise craft profit (1.7.0).
-- Notes what each craft cost when you make it: the materials at what you really paid for them
-- (your own auction house buys in the 14 days before, from Goldwright's record), vendor price
-- for vendor goods (thread, salt ...), else today's market value. When the item sells, the sale
-- after the auction cut minus that cost (and any deposits lost relisting it) is the real profit.
-- Goldwright's data is only read, never changed. Coinwise.lua shows it (tooltip, mailbox, /cw crafts).

local KEEP = 90 * 86400   -- crafts are kept as long as Goldwright keeps sales
local MAX = 3000
local PAID_DAYS = 14      -- a material bought this long before the craft counts as what it cost
local SLACK = 120         -- record times are rounded; a sale can't be from a craft made after it
local BACKFILL_DAYS = 3   -- on first run, auctions posted this recently of things you can craft count

local GW, db, root
local GREY, GREEN, RED, WHITE, GOLD = "|cff9d9d9d", "|cff7fd36a", "|cffff8a5c", "|cffffffff", "|cffffd200"

local function now() return (GetServerTime and GetServerTime()) or time() end

local function coins(c)
  c = math.floor((c or 0) + 0.5)
  local neg = c < 0
  c = math.abs(c)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if cp > 0 or #out == 0 then out[#out + 1] = cp .. "c" end
  return (neg and "-" or "") .. table.concat(out, " ")
end

local function signed(c)
  if c >= 0 then return GREEN .. "+" .. coins(c) .. "|r" end
  return RED .. "-" .. coins(-c) .. "|r"
end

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

local function baseName(item) return item and (item:gsub(" %(%d+%)$", "")) end

local CODE = { s = "sold", b = "bought", e = "expired", c = "cancelled" }

-- Goldwright's record for this realm type + faction, oldest first.
local function events()
  local d = GoldwrightDB and GoldwrightDB.ledger
  local hk = houseKey()
  local out = {}
  if not d then return out end
  local function keep(e) return not hk or not e.hk or e.hk == hk end
  if d.events then
    for _, e in ipairs(d.events) do if keep(e) then out[#out + 1] = e end end
  else
    for _, line in ipairs(d.packed or {}) do
      local code, t, qty, m, cut, char, item, h =
        line:match("^(%a)%^(%d+)%^(%d+)%^(%d+)%^(%d+)%^[AHN]?%^([^%^]*)%^([^%^]+)%^?([^%^]*)")
      local kind = code and CODE[code:lower()]
      if kind then
        local e = { kind = kind, t = tonumber(t), qty = tonumber(qty), money = tonumber(m), cut = tonumber(cut),
          char = char ~= "" and char or nil, item = item, hk = h ~= "" and h or nil }
        if keep(e) then out[#out + 1] = e end
      end
    end
  end
  table.sort(out, function(a, b) return (a.t or 0) < (b.t or 0) end)
  return out
end

local function nameOf(id)
  if not id then return nil end
  local n
  if GW and GW.ItemNames and GW.ItemNames.Of then
    local ok, r = pcall(GW.ItemNames.Of, id)
    n = ok and type(r) == "string" and r or nil
  end
  if not n and C_Item and C_Item.GetItemNameByID then
    local ok, r = pcall(C_Item.GetItemNameByID, id)
    n = ok and r or nil
  end
  if not n and GetItemInfo then
    local ok, r = pcall(GetItemInfo, id)
    n = ok and r or nil
  end
  return n
end

local function idOf(name)
  if not name then return nil end
  local lower = name:lower()
  if GW and GW.ItemNames and GW.ItemNames.Match then
    local ok, list = pcall(GW.ItemNames.Match, name, 12)
    for _, m in ipairs(ok and list or {}) do
      if type(m.name) == "string" and m.name:lower() == lower then return tonumber(m.key) or tonumber(tostring(m.key):match("^(%d+)")) end
    end
  end
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if getInfo then
    local ok, _, link = pcall(getInfo, name)
    local id = ok and link and tonumber(link:match("item:(%d+)"))
    if id then return id end
  end
  return nil
end

---------------------------------------------------------------------------
-- what a material cost
---------------------------------------------------------------------------

local function cut()
  return (GW and GW.CUT and GW.CUT[houseSide()]) or 0.05
end

local function marketOf(id)
  if not (id and GW and GW.MaterialPrice) then return nil end
  local ok, v = pcall(GW.MaterialPrice, id, houseSide())
  return ok and v or nil
end

local function vendorOf(id)
  if not (id and GW and GW.VendorSellsFor) then return nil end
  local ok, v = pcall(GW.VendorSellsFor, id)
  return ok and v or nil
end

-- `qty` of material `id` used at time `at`, split three ways:
--   paid  = gold spent: your own auction house buys in the 14 days before (newest first), and
--           vendor goods (thread, salt ...) at the vendor price
--   own   = the rest came from your bags (farmed, looted, old stock): what selling it would have
--           brought, at its market value after the auction cut
--   miss  = true when some of it has no price at all
local function materialCost(id, qty, at, list)
  local name = nameOf(id)
  local lower = name and name:lower()
  local paid, left = 0, qty
  if lower then
    for i = #list, 1, -1 do
      local e = list[i]
      if left <= 0 then break end
      if e.kind == "bought" and e.t and e.t <= at + SLACK and e.t >= at - PAID_DAYS * 86400
        and baseName(e.item):lower() == lower and (e.qty or 0) > 0 then
        local n = math.min(left, e.qty)
        paid, left = paid + n * (e.money or 0) / e.qty, left - n
      end
    end
  end
  if left <= 0 then return paid, 0, false end
  local v = vendorOf(id)
  if v then return paid + left * v, 0, false end
  local m = marketOf(id)
  if m then return paid, left * m * (1 - cut()), false end
  return paid, 0, true
end

-- Recipes from Goldwright's built-in table, by the item they make: { reagents = {{id, qty}}, makes }.
local byOutput
local function recipeFor(outputID)
  if not byOutput then
    byOutput = {}
    for line, recipes in pairs(GW and GW.RECIPES or {}) do
      for spell, packed in pairs(recipes) do
        if type(packed) == "string" then
          local f = {}
          for x in (packed .. ","):gmatch("([^,]*),") do f[#f + 1] = x end
          local out, makes = tonumber(f[7]), tonumber(f[8]) or 1
          if out then
            local r = { reagents = {}, makes = makes, line = line, spell = spell }
            for i = 9, #f do
              local rid, n = f[i]:match("^(%d+):(%d+)$")
              if rid then r.reagents[#r.reagents + 1] = { tonumber(rid), tonumber(n) } end
            end
            if not byOutput[out] or line == 165 then byOutput[out] = r end
          end
        end
      end
    end
  end
  return outputID and byOutput[outputID]
end

-- The craft's cost from a reagent list: gold paid, what your own materials would have sold for,
-- and the count of unpriced materials.
local function priceReagents(reagents, at)
  local list = events()
  local paid, own, missing = 0, 0, 0
  for _, rg in ipairs(reagents) do
    local p, o, miss = materialCost(rg[1], rg[2] or 1, at, list)
    paid, own = paid + p, own + o
    if miss then missing = missing + 1 end
  end
  return paid, own, missing
end

---------------------------------------------------------------------------
-- noting crafts
---------------------------------------------------------------------------

local function prune()
  local cut, keep = now() - KEEP, {}
  for _, c in ipairs(db) do if (c.t or 0) >= cut then keep[#keep + 1] = c end end
  while #keep > MAX do table.remove(keep, 1) end
  for i = #db, 1, -1 do db[i] = nil end
  for i, c in ipairs(keep) do db[i] = c end
end

local function add(c)
  c.char = c.char or (UnitName and UnitName("player")) or nil
  c.hk = c.hk or houseKey()
  c.cost = (c.paid or 0) + (c.own or 0)
  local q = (c.qty and c.qty > 0) and c.qty or 1
  c.each, c.paidEach = c.cost / q, (c.paid or 0) / q
  db[#db + 1] = c
end

-- A profession spell just finished. Only recipes that make an item count.
local function onCast(spellID)
  if not (db and spellID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return end
  local ok, s = pcall(C_TradeSkillUI.GetRecipeSchematic, spellID, false)
  if not (ok and type(s) == "table" and s.outputItemID) then return end
  local reagents = {}
  for _, slot in ipairs(s.reagentSlotSchematics or {}) do
    if type(slot) == "table" and slot.required ~= false then
      local first = type(slot.reagents) == "table" and slot.reagents[1]
      if type(first) == "table" and first.itemID then reagents[#reagents + 1] = { first.itemID, slot.quantityRequired or 1 } end
    end
  end
  if #reagents == 0 then return end
  local qty = ((s.quantityMin or 1) + (s.quantityMax or s.quantityMin or 1)) / 2
  local t = now()
  local paid, own, missing = priceReagents(reagents, t)
  local name = nameOf(s.outputItemID)
  if not name then return end
  add({ t = t, id = s.outputItemID, item = name, qty = qty, paid = paid, own = own, missing = missing > 0 or nil })
end

-- Professions this character has, as Goldwright's skill line ids.
local function myLines()
  local out = {}
  if not GetProfessions then return out end
  local ok, a, b, c, d, e = pcall(GetProfessions)
  if not ok then return out end
  for _, i in ipairs({ a, b, c, d, e }) do
    if i and GetProfessionInfo then
      local okI, _, _, _, _, _, _, line = pcall(GetProfessionInfo, i)
      if okI and line then out[line] = true end
    end
  end
  return out
end

-- First run: the auctions you posted in the last few days of things you can make (and didn't
-- buy) were crafted just before, priced the same way. Marked as estimates.
local function backfill()
  if root.craftsBackfilled then return end
  local rdb = CoinwiseRecap and CoinwiseRecap.DB and CoinwiseRecap.DB()
  local posts = rdb and rdb.posts
  if not posts then return end
  local me, hk, lines = UnitName and UnitName("player"), houseKey(), myLines()
  local list = events()
  local bought = {}
  for _, e in ipairs(list) do
    if e.kind == "bought" and (e.t or 0) >= now() - PAID_DAYS * 86400 then bought[baseName(e.item):lower()] = true end
  end
  local n = 0
  for _, p in ipairs(posts) do
    if (p.t or 0) >= now() - BACKFILL_DAYS * 86400 and p.item and (not me or p.char == me) and (not hk or p.hk == hk)
      and not bought[p.item:lower()] then
      local id = p.id or idOf(p.item)
      local r = recipeFor(id)
      if r and lines[r.line] then
        local made = math.max(1, p.qty or 1)
        local crafts = math.ceil(made / (r.makes or 1))
        local reagents = {}
        for _, rg in ipairs(r.reagents) do reagents[#reagents + 1] = { rg[1], rg[2] * crafts } end
        local paid, own, missing = priceReagents(reagents, p.t)
        add({ t = p.t - 1, id = id, item = p.item, qty = made, paid = paid, own = own, missing = missing > 0 or nil, est = true })
        n = n + 1
      end
    end
  end
  root.craftsBackfilled = now()
  return n
end

---------------------------------------------------------------------------
-- profit
---------------------------------------------------------------------------

-- Per item (lower-case name): made, sold, earned (after cut), cost of what sold, deposits lost
-- since the first craft, unsold count and the latest cost each.
local function stats()
  local hk = houseKey()
  local byItem = {}
  local order = {}
  for _, c in ipairs(db) do
    if not hk or not c.hk or c.hk == hk then
      local k = c.item:lower()
      local s = byItem[k]
      if not s then
        s = { name = c.item, id = c.id, crafts = {}, made = 0, sold = 0, earned = 0, costSold = 0, paidSold = 0, lost = 0, first = c.t, est = false }
        byItem[k] = s
        order[#order + 1] = s
      end
      local each = c.each or c.cost
      table.insert(s.crafts, { t = c.t, left = c.qty or 1, each = each, paidEach = c.paidEach or c.paid and c.paid / math.max(1, c.qty or 1) or each })
      s.made = s.made + (c.qty or 1)
      s.each = c.each or c.cost
      s.last = c.t
      if c.est then s.est = true end
      if c.missing then s.missing = true end
      if c.t < s.first then s.first = c.t end
    end
  end
  for _, e in ipairs(events()) do
    if e.kind == "sold" and e.item then
      local s = byItem[baseName(e.item):lower()]
      if s then
        local need, unit = e.qty or 1, ((e.money or 0) - (e.cut or 0)) / math.max(1, e.qty or 1)
        for _, c in ipairs(s.crafts) do
          if need <= 0 then break end
          if c.left > 0 and c.t <= (e.t or 0) + SLACK then
            local n = math.min(need, c.left)
            c.left, need = c.left - n, need - n
            s.sold, s.earned, s.costSold = s.sold + n, s.earned + n * unit, s.costSold + n * c.each
            s.paidSold = s.paidSold + n * c.paidEach
            s.lastSale, s.lastSoldEach, s.lastSoldPaid = e.t, c.each, c.paidEach
          end
        end
      end
    end
  end
  local perItem = {}
  if CoinwiseRecap and CoinwiseRecap.Deposits then
    local ok, _, _, p = pcall(CoinwiseRecap.Deposits)
    perItem = ok and p or {}
  end
  for k, s in pairs(byItem) do
    local pi = perItem[k]
    for _, l in ipairs(pi and pi.lostAt or {}) do
      if (l.t or 0) >= s.first then s.lost = s.lost + (l.dep or 0) end
    end
    s.unsold = math.max(0, s.made - s.sold)
    s.costUnsold = 0
    for _, c in ipairs(s.crafts) do s.costUnsold = s.costUnsold + c.left * c.each end
    s.profit = s.earned - s.costSold - s.lost  -- against selling your own materials instead
    s.gold = s.earned - s.paidSold - s.lost     -- gold in your pocket (own materials cost nothing)
    -- the next unsold one's cost (oldest first), for the break-even price
    for _, c in ipairs(s.crafts) do if c.left > 0 then s.nextEach, s.nextPaid = c.each, c.paidEach; break end end
  end
  table.sort(order, function(a, b) return (a.last or 0) > (b.last or 0) end)
  return byItem, order
end

local function sideData(id)
  if not (id and GW and GW.ItemData) then return nil end
  local ok, d = pcall(GW.ItemData, id)
  return ok and d and (d[houseSide()] or d.N) or nil
end

local function marketNow(id)
  local d = sideData(id)
  if not d then return nil end
  return (d.min and d.min > 0 and d.min) or d.mv or d.avg7
end

-- the lowest price that still pays back what it cost, after the cut
local function breakEven(each) return each and math.ceil(each / (1 - cut())) or nil end

---------------------------------------------------------------------------
-- craft or sell the materials?
---------------------------------------------------------------------------

local function charKey() return ((UnitName and UnitName("player")) or "?") .. "@" .. (houseKey() or "?") end

-- Recipes by spell id, from Goldwright's table: { out, makes, reagents }.
local bySpell
local function recipeBySpell(spell)
  if not bySpell then
    recipeFor(0) -- builds byOutput, and fills bySpell below
    bySpell = {}
    for _, recipes in pairs(GW and GW.RECIPES or {}) do
      for sp, packed in pairs(recipes) do
        if type(packed) == "string" then
          local f = {}
          for x in (packed .. ","):gmatch("([^,]*),") do f[#f + 1] = x end
          local out = tonumber(f[7])
          if out then
            local r = { out = out, makes = tonumber(f[8]) or 1, reagents = {} }
            for i = 9, #f do
              local rid, n = f[i]:match("^(%d+):(%d+)$")
              if rid then r.reagents[#r.reagents + 1] = { tonumber(rid), tonumber(n) } end
            end
            bySpell[sp] = r
          end
        end
      end
    end
  end
  return bySpell[spell]
end

-- The profession window is open: remember which recipes this character knows.
local function learn()
  if not (root and C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) then return end
  local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
  if not (ok and type(ids) == "table") then return end
  root.known = root.known or {}
  local mine = root.known[charKey()] or {}
  for _, id in ipairs(ids) do
    local okI, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
    if okI and type(info) == "table" and info.learned then mine[id] = true end
  end
  root.known[charKey()] = mine
end

local function have(id)
  if not GetItemCount then return 0 end
  local ok, n = pcall(GetItemCount, id, true) -- bags + bank (the bank as last seen)
  return ok and n or 0
end

-- For each recipe you know: what crafting pays over selling the materials you have.
--   ready  = you have every material (vendor goods are bought as needed)
--   short  = up to half the materials missing: worth it even after buying the rest?
local function ideas()
  local mine = root and root.known and root.known[charKey()]
  local ready, short = {}, {}
  if not mine then return nil end
  local k = 1 - cut()
  for spell in pairs(mine) do
    local r = recipeBySpell(spell)
    local d = r and sideData(r.out)
    local sells = d and ((d.boughtPerDay or 0) > 0 or (d.soldPerDay or 0) > 0)
    local price = d and (d.avg7 or d.avg30 or d.mv)
    if sells and price and price > 0 then
      local outNet = price * r.makes * k
      local crafts, raw, vend, buy, needUnits, missUnits, unpriced = math.huge, 0, 0, 0, 0, 0, false
      for _, rg in ipairs(r.reagents) do
        local id, n = rg[1], rg[2]
        local v = vendorOf(id)
        if v then vend = vend + v * n
        else
          local h, m = have(id), marketOf(id)
          if not m then unpriced = true end
          crafts = math.min(crafts, math.floor(h / n))
          needUnits = needUnits + n
          local own = math.min(h, n)
          raw = raw + own * (m or 0) * k             -- selling what you have instead
          missUnits = missUnits + (n - own)
          buy = buy + (n - own) * (m or 0)           -- buying the rest
        end
      end
      if not unpriced then
        local name = nameOf(r.out) or ("item " .. r.out)
        if crafts == math.huge then crafts = 0 end
        local rate = (d.boughtPerDay or 0) > 0 and d.boughtPerDay or d.soldPerDay or 0
        if crafts >= 1 then
          local gain = outNet - raw - vend
          -- no more than about three days of sales: more would only sit on the auction house
          local n = math.min(crafts, math.max(1, math.floor(rate * 3 / r.makes)))
          if gain > 0 then ready[#ready + 1] = { name = name, n = n, can = crafts, gain = gain, rate = rate } end
        elseif needUnits > 0 and missUnits <= needUnits / 2 then
          local gain = outNet - raw - vend - buy
          if gain > 0 then short[#short + 1] = { name = name, gain = gain, buy = buy, miss = missUnits, rate = rate } end
        end
      end
    end
  end
  table.sort(ready, function(a, b) return a.gain * a.n > b.gain * b.n end)
  table.sort(short, function(a, b) return a.gain > b.gain end)
  return ready, short
end

local function ideaLines(maxReady, maxShort)
  local ready, short = ideas()
  if not ready then return nil end
  local out = {}
  for i = 1, math.min(maxReady, #ready) do
    local x = ready[i]
    out[#out + 1] = string.format("%sCraft|r %s%s|r%s: %s more than selling the materials%s %s(sells ~%s/day)|r", GREEN, WHITE, x.name,
      x.n > 1 and (" x" .. x.n) or "", signed(x.gain), x.n > 1 and " each" or "", GREY,
      x.rate >= 10 and tostring(math.floor(x.rate + 0.5)) or string.format("%.1f", x.rate))
  end
  for i = 1, math.min(maxShort, #short) do
    local x = short[i]
    out[#out + 1] = string.format("%sAlmost|r %s%s|r: %d material%s short (about %s to buy), still %s", GOLD, WHITE, x.name,
      x.miss, x.miss == 1 and "" or "s", coins(x.buy), signed(x.gain))
  end
  return out
end

---------------------------------------------------------------------------
-- for Coinwise.lua
---------------------------------------------------------------------------

local cache, cacheAt
local function cached()
  if not cache or now() - (cacheAt or 0) > 30 then cache = { stats() }; cacheAt = now() end
  return cache[1], cache[2]
end

local function parseCoins(s)
  if not s or s == "" then return nil end
  s = s:lower():gsub("%s", "")
  if s:match("^%d+%.?%d*$") then return math.floor(tonumber(s) * 10000 + 0.5) end -- plain number = gold
  local total, any = 0, false
  for n, u in s:gmatch("(%d+%.?%d*)([gsc])") do
    any = true
    total = total + tonumber(n) * (u == "g" and 10000 or u == "s" and 100 or 1)
  end
  return any and math.floor(total + 0.5) or nil
end

local function rgb(v) if v >= 0 then return 0.5, 0.83, 0.42 end return 1, 0.54, 0.36 end

local ideaSaidAt = 0

CoinwiseCrafts = {
  Init = function(r)
    GW = _G.Goldwright
    root = r
    r.crafts = r.crafts or {}
    db = r.crafts
    pcall(prune)
  end,
  Backfill = function() return backfill() end,
  OnCast = function(spellID) cache = nil; return onCast(spellID) end,
  Changed = function() cache = nil end,
  Learn = function() return learn() end,
  Ideas = function(maxReady, maxShort) return ideaLines(maxReady or 6, maxShort or 3) end,

  -- the profession window opened: one short note on what's worth crafting (at most every 10 minutes)
  WindowNote = function(say)
    learn()
    if now() - ideaSaidAt < 600 then return end
    local lines = ideaLines(3, 1)
    if lines and #lines > 0 then
      ideaSaidAt = now()
      say("worth crafting from what you have (/cw craft ideas for more):")
      for _, l in ipairs(lines) do say("  " .. l) end
    end
  end,

  -- tooltip lines: { text, r, g, b }
  TipLines = function(name)
    if not (db and name) then return nil end
    local by = cached()
    local s = by[name:lower()]
    if not s then return nil end
    local lines = {}
    if s.sold > 0 then
      local txt = string.format("Crafted %d, sold %d: profit %s", s.made, s.sold, coins(s.profit))
      if s.gold ~= s.profit then txt = txt .. string.format(" (%s gold, own mats free)", coins(s.gold)) end
      local r, g, b = rgb(s.profit)
      lines[#lines + 1] = { txt, r, g, b }
    end
    local each = s.nextEach or s.each
    if s.unsold > 0 and each then
      local paid = s.nextPaid or each
      local how = paid < 0.5 and " (all your own mats, at what they'd sell for)"
        or paid < each - 0.5 and string.format(" (paid %s, own mats %s)", coins(paid), coins(each - paid)) or ""
      lines[#lines + 1] = { string.format("Cost %s each%s%s", coins(each), how, s.est and " est." or ""), 1, 1, 1 }
      lines[#lines + 1] = { "Break-even " .. coins(breakEven(each)) .. ": list above it to beat selling the mats", 1, 1, 1 }
      local m = marketNow(s.id)
      if m then
        local p = m * (1 - cut()) - each
        local r, g, b = rgb(p)
        lines[#lines + 1] = { string.format("%d unsold: about %s%s each at today's %s", s.unsold, p >= 0 and "+" or "-",
          coins(math.abs(p)), coins(m)), r, g, b }
      end
    end
    return #lines > 0 and lines or nil
  end,

  -- for a sale letter at the mailbox: the profit text, or nil when it wasn't a craft you noted
  LetterProfit = function(item, net, qty)
    if not (db and item and net) then return nil end
    local by = cached()
    local s = by[item:lower()]
    if not s or not s.each then return nil end
    local q = math.max(1, qty or 1)
    local each = s.lastSoldEach or s.nextEach or s.each
    local paid = s.lastSoldPaid or s.nextPaid or each
    local txt = signed(net - each * q)
    if paid < each - 0.5 then txt = txt .. GREY .. " (" .. coins(net - paid * q) .. " gold)|r" end
    return txt
  end,

  -- /cw crafts
  Report = function(say)
    local _, order = stats()
    if #order == 0 then
      say("No crafts noted yet. Coinwise notes each one as you craft it (from 1.7.0 on).")
    else
      local tp, tg, te, tl = 0, 0, 0, 0
      for _, s in ipairs(order) do tp, tg, te, tl = tp + s.profit, tg + s.gold, te + s.earned, tl + s.lost end
      say(string.format("Crafts, last 90 days: sold for %s after the cut, %s gold in your pocket, %s more than selling the materials%s",
        coins(te), signed(tg), signed(tp), tl > 0 and (" (deposits lost " .. coins(tl) .. ")") or ""))
      for i = 1, math.min(12, #order) do
        local s = order[i]
        local paidEach = s.nextPaid or (s.crafts[1] and s.crafts[1].paidEach) or s.each
        local how = paidEach < 0.5 and " (all your own mats)" or paidEach < s.each - 0.5 and string.format(" (paid %s)", coins(paidEach)) or ""
        local parts = { string.format("%s%s|r: made %d at %s each%s%s", WHITE, s.name, s.made, coins(s.each), how, s.est and " est." or "") }
        if s.sold > 0 then parts[#parts + 1] = string.format("sold %d, profit %s", s.sold, signed(s.profit))
        elseif s.lost > 0 then parts[#parts + 1] = "deposits lost " .. RED .. coins(s.lost) .. "|r" end
        if s.unsold > 0 then
          local each = s.nextEach or s.each
          local m = marketNow(s.id)
          local txt = string.format("%d unsold, break-even %s", s.unsold, coins(breakEven(each)))
          if m then txt = txt .. string.format(", about %s each at %s", signed(m * (1 - cut()) - each), coins(m)) end
          parts[#parts + 1] = txt
        end
        say("  " .. table.concat(parts, GREY .. "  ·  |r"))
      end
      if #order > 12 then say(GREY .. "  +" .. (#order - 12) .. " more|r") end
    end
    local lines = ideaLines(3, 2)
    if lines and #lines > 0 then
      say("Worth crafting from what you have:")
      for _, l in ipairs(lines) do say("  " .. l) end
    elseif not lines then
      say(GREY .. "Open your profession window once so Coinwise learns your recipes; then it suggests what's worth crafting.|r")
    end
  end,

  -- /cw craft ideas
  ShowIdeas = function(say)
    local lines = ideaLines(8, 5)
    if not lines then
      say("open your profession window once so Coinwise learns which recipes you know.")
    elseif #lines == 0 then
      say("nothing you can craft from your bags and bank pays more than selling the materials right now.")
    else
      say("crafting vs selling the materials (bags + bank; prices: usual sale price after the cut):")
      for _, l in ipairs(lines) do say("  " .. l) end
    end
  end,

  -- /cw craft add <item> [cost] [count]: a cost given is gold you paid
  AddManual = function(item, costText, count)
    item = item and item:match("%[(.-)%]") or item
    if not item or item == "" then return nil, "name the item: /cw craft add [Item Link] 1g20s 1" end
    local id = idOf(item)
    local name = id and nameOf(id) or item
    count = math.max(1, tonumber(count) or 1)
    local cost = parseCoins(costText)
    local paid, own = 0, 0
    if cost then paid = cost * count
    else
      local r = id and recipeFor(id)
      if not r then return nil, "no recipe known for " .. name .. ": add a cost, e.g. /cw craft add [" .. name .. "] 1g20s" end
      local crafts = math.ceil(count / (r.makes or 1))
      local reagents = {}
      for _, rg in ipairs(r.reagents) do reagents[#reagents + 1] = { rg[1], rg[2] * crafts } end
      paid, own = priceReagents(reagents, now())
    end
    add({ t = now(), id = id, item = name, qty = count, paid = paid, own = own, est = true })
    cache = nil
    return name, count, paid + own
  end,

  -- /cw craft remove <item>: drops the newest one noted
  Remove = function(item)
    item = item and item:match("%[(.-)%]") or item
    if not item then return nil end
    local lower = item:lower()
    for i = #db, 1, -1 do
      if db[i].item:lower() == lower then
        local c = table.remove(db, i)
        cache = nil
        return c
      end
    end
  end,

  -- for the Crafts tab: the items (newest craft first) with totals, and the ideas
  Data = function()
    local _, order = stats()
    local tot = { profit = 0, gold = 0, earned = 0, lost = 0 }
    for _, s in ipairs(order) do
      tot.profit, tot.gold, tot.earned, tot.lost = tot.profit + s.profit, tot.gold + s.gold, tot.earned + s.earned, tot.lost + s.lost
      local each = s.nextEach or s.each
      s.breakEven = breakEven(each)
      s.paidEach = s.nextPaid or (s.crafts[1] and s.crafts[1].paidEach) or s.each
      local m = s.unsold > 0 and marketNow(s.id)
      if m then s.market, s.expect = m, m * (1 - cut()) - each end
    end
    return order, tot
  end,
  IdeasData = function()
    local ready, short = ideas()
    return ready, short
  end,
  Coins = coins,
  BreakEven = breakEven,
}
