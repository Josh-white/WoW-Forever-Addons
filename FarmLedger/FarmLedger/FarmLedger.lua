-- FarmLedger: a small window that keeps score while you farm.
--   time farmed, where, mobs killed, items looted and what they're worth, cash looted, quest gold,
--   gold per hour, XP per hour, XP to level, XP from the last pull, time to level, instances entered.
--
-- Loot is priced from Goldwright (auction house market data, or your own sales from its ledger)
-- when Goldwright is installed. Without it, or for items it has no price for, the vendor price is
-- used. Grey and soulbound items always count at vendor price. Goldwright's data is only read.
--
-- /fl              show or hide the window
-- /fl pause        pause or resume the timer
-- /fl reset        start a new session
-- /fl lock         lock or unlock the window (drag it when unlocked)
-- /fl loot         print what you looted this session and what it's worth
-- /fl last         print the summary of the previous session
-- /fl scale 0.9    window size
-- /fl price ah|vendor   count loot at auction value (default) or vendor value only

local ADDON = ...
local NEW_SESSION_AFTER = 30 * 60 -- logged out longer than this: the next login starts a new session
local MATCH_WINDOW = 180          -- seconds an XP kill can be paired with the corpse you loot
local PRICE_CACHE = 60            -- seconds an item's price is reused before it's looked up again

local db, cdb  -- FarmLedgerDB (account: window), FarmLedgerCharDB (this character: session)
local S        -- the current session (cdb.session)
local GW       -- Goldwright's namespace when it's loaded

local GREY, GOLD, GREEN, WHITE, ORANGE = "|cff9d9d9d", "|cffffd200", "|cff7cff7c", "|cffffffff", "|cffffa040"

---------------------------------------------------------------------------
-- formatting
---------------------------------------------------------------------------

local function now() return time() end

local function money(c)
  c = math.floor((c or 0) + 0.5)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then
    return string.format("%s%d|cffffd200g|r %s%d|cffc7c7cfs|r %s%d|cffeda55fc|r", WHITE, g, WHITE, s, WHITE, cp)
  elseif s > 0 then
    return string.format("%s%d|cffc7c7cfs|r %s%d|cffeda55fc|r", WHITE, s, WHITE, cp)
  end
  return string.format("%s%d|cffeda55fc|r", WHITE, cp)
end

local function plainMoney(c)
  c = math.floor((c or 0) + 0.5)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("%dg %ds %dc", g, s, cp) end
  if s > 0 then return string.format("%ds %dc", s, cp) end
  return cp .. "c"
end

local function short(n)
  n = n or 0
  if n >= 1e6 then return string.format("%.1fm", n / 1e6) end
  if n >= 1e4 then return string.format("%.1fk", n / 1e3) end
  if n >= 1e3 then return string.format("%.2fk", n / 1e3) end
  return tostring(math.floor(n + 0.5))
end

local function clock(sec)
  sec = math.floor(sec or 0)
  return string.format("%d:%02d:%02d", math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60)
end

local function duration(sec)
  if not sec or sec ~= sec or sec == math.huge then return "-" end
  sec = math.floor(sec)
  if sec >= 86400 then return string.format("%dd %dh", math.floor(sec / 86400), math.floor(sec / 3600) % 24) end
  if sec >= 3600 then return string.format("%dh %02dm", math.floor(sec / 3600), math.floor(sec / 60) % 60) end
  return string.format("%dm", math.max(1, math.floor(sec / 60)))
end

-- A game format string ("You receive loot: %sx%d.") as a Lua pattern with captures.
local function toPattern(fmt)
  if not fmt then return nil end
  local p = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
  p = p:gsub("%%%d?%%?%$?s", "(.+)")
  p = p:gsub("%%%d?%%?%$?d", "(%%d+)")
  return "^" .. p .. "$"
end

---------------------------------------------------------------------------
-- session
---------------------------------------------------------------------------

local function newSession()
  return {
    started = now(),
    elapsed = 0,        -- seconds counted before runningSince
    runningSince = now(),
    kills = 0,
    lootCount = 0,
    loot = {},          -- itemString -> { link, qty }
    cash = 0,
    quest = 0,
    xp = 0,
    lastPull = 0,
  }
end

local function elapsed()
  if not S then return 0 end
  return S.elapsed + (S.runningSince and (now() - S.runningSince) or 0)
end

local function paused() return S and not S.runningSince end

local function setPaused(p)
  if p and S.runningSince then
    S.elapsed = S.elapsed + (now() - S.runningSince)
    S.runningSince = nil
  elseif not p and not S.runningSince then
    S.runningSince = now()
  end
end

---------------------------------------------------------------------------
-- prices
---------------------------------------------------------------------------

local priceCache = {} -- itemString -> { at, price, source }
local mySales         -- lower-case item name -> net copper per unit (Goldwright ledger, last 60 days)

local function getInfo(x)
  local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  return f(x)
end

-- Average net price per unit of your own auction sales, from Goldwright's ledger.
local function buildSales()
  mySales = {}
  local d = GoldwrightDB and GoldwrightDB.ledger
  if not d then return end
  local cutoff = now() - 60 * 86400
  -- only sales from the realm you're on (Goldwright tags each with its house, e.g. "US_Roleplay:H")
  local hk
  if GW and GW.LedgerHouseKey then
    local ok, k = pcall(GW.LedgerHouseKey)
    hk = ok and k or nil
  end
  local sum, qty = {}, {}
  local function add(item, t, q, m, cut, ehk)
    if hk and ehk ~= hk then return end
    if not (item and t and t >= cutoff and q and q > 0 and m) then return end
    local name = item:gsub(" %(%d+%)$", ""):lower()
    sum[name] = (sum[name] or 0) + (m - (cut or 0))
    qty[name] = (qty[name] or 0) + q
  end
  if d.events then
    for _, e in ipairs(d.events) do
      if e.kind == "sold" then add(e.item, e.t, e.qty, e.money, e.cut, e.hk) end
    end
  else
    for _, line in ipairs(d.packed or {}) do
      local code, t, q, m, cut, item, ehk =
        line:match("^(%a)%^(%d+)%^(%d+)%^(%d+)%^(%d+)%^[AHN]?%^[^%^]*%^([^%^]+)%^?([^%^]*)")
      if code and code:lower() == "s" then add(item, tonumber(t), tonumber(q), tonumber(m), tonumber(cut), ehk) end
    end
  end
  for name, s in pairs(sum) do mySales[name] = s / qty[name] end
end

-- Goldwright's market price for one of this item, or nil.
local function marketPrice(link, itemID)
  if not (GW and GW.ItemData and GW.House) then return nil end
  local okH, h = pcall(GW.House)
  local side = okH and h and h.side or "A"
  local keys = {}
  if GW.SuffixKey then
    local ok, k = pcall(GW.SuffixKey, link, itemID)
    if ok and k then keys[#keys + 1] = k end
  end
  keys[#keys + 1] = itemID
  for _, key in ipairs(keys) do
    local p
    if GW.RecentPrice then
      local ok, r = pcall(GW.RecentPrice, key, side)
      if ok then p = r end
    end
    if not (p and p > 0) then
      local ok, data = pcall(GW.ItemData, key)
      local d = ok and data and data[side]
      p = d and (d.mv or d.avg7 or d.avg30 or d.min)
    end
    if p and p > 0 then return p end
  end
end

-- Price of one item and where it came from ("ah", "sales", "vendor"), or nil while the game
-- hasn't loaded the item yet.
local function priceOf(link)
  local c = priceCache[link]
  if c and now() - c.at < PRICE_CACHE then return c.price, c.source end
  local name, _, quality, _, _, _, _, _, _, _, sell, _, _, bindType = getInfo(link)
  if not name then return nil end
  local itemID = tonumber(link:match("item:(%d+)"))
  local vendor = sell or 0
  local price, source = vendor, "vendor"
  local tradable = quality ~= 0 and bindType ~= 1 and bindType ~= 4
  if tradable and db.priceMode ~= "vendor" then
    local p = itemID and marketPrice(link, itemID)
    if p and p > vendor then
      price, source = p, "ah"
    else
      if not mySales then buildSales() end
      local s = mySales[name:lower()]
      if s and s > vendor then price, source = s, "sales" end
    end
  end
  priceCache[link] = { at = now(), price = price, source = source }
  return price, source
end

local function lootValue()
  local total, pending = 0, 0
  for _, x in pairs(S.loot) do
    local p = priceOf(x.link)
    if p then total = total + p * x.qty else pending = pending + 1 end
  end
  return total, pending
end

---------------------------------------------------------------------------
-- instances (the game allows only so many new ones per hour and per day)
---------------------------------------------------------------------------

local function pruneInstances()
  local keep, t = {}, now()
  for _, e in ipairs(cdb.instances) do
    if t - e.t < 86400 then keep[#keep + 1] = e end
  end
  cdb.instances = keep
end

local function instanceCounts()
  pruneInstances()
  local hour, t = 0, now()
  for _, e in ipairs(cdb.instances) do
    if t - e.t < 3600 then hour = hour + 1 end
  end
  return hour, #cdb.instances
end

local wasInside = false

local function checkInstance()
  local inside, kind = IsInInstance()
  inside = inside and (kind == "party" or kind == "raid")
  if inside and not wasInside then
    local name, _, _, _, _, _, _, mapID = GetInstanceInfo()
    local last = cdb.lastInstance
    local fresh = not (last and last.map == mapID and now() - last.t < 3600 and not (cdb.resetAt and cdb.resetAt > last.t))
    if fresh then
      cdb.instances[#cdb.instances + 1] = { t = now(), name = name }
    end
    cdb.lastInstance = { map = mapID, t = now() }
  elseif inside and cdb.lastInstance then
    cdb.lastInstance.t = now()
  end
  wasInside = inside
end

---------------------------------------------------------------------------
-- the window
---------------------------------------------------------------------------

local frame, rows, footer = nil, {}, nil
local ROWS = {
  { key = "where",    label = "" },
  { key = "time",     label = "Farming for" },
  { key = "kills",    label = "Mobs killed" },
  { key = "looted",   label = "Items looted" },
  { key = "items",    label = "Loot value" },
  { key = "cash",     label = "Cash looted" },
  { key = "quest",    label = "Quest gold" },
  { key = "total",    label = "Total earned" },
  { key = "gph",      label = "Gold / hour" },
  { key = "xph",      label = "XP / hour" },
  { key = "xpleft",   label = "XP to level" },
  { key = "pull",     label = "XP last pull" },
  { key = "ttl",      label = "Time to level" },
  { key = "inst",     label = "Instances (1h / 24h)" },
}

local refresh

local function lootTooltip(owner)
  GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
  GameTooltip:AddLine("Loot this session")
  local list = {}
  for _, x in pairs(S.loot) do
    local p, src = priceOf(x.link)
    list[#list + 1] = { link = x.link, qty = x.qty, value = (p or 0) * x.qty, src = src }
  end
  table.sort(list, function(a, b) return a.value > b.value end)
  if #list == 0 then GameTooltip:AddLine("Nothing yet", 0.6, 0.6, 0.6) end
  for i = 1, math.min(15, #list) do
    local x = list[i]
    local tag = x.src == "ah" and " AH" or x.src == "sales" and " sold" or x.src == "vendor" and " vendor" or " ?"
    GameTooltip:AddDoubleLine(x.link .. " x" .. x.qty, money(x.value) .. GREY .. tag .. "|r")
  end
  if #list > 15 then GameTooltip:AddLine("+" .. (#list - 15) .. " more (/fl loot)", 0.6, 0.6, 0.6) end
  GameTooltip:AddLine(" ")
  if GW then
    GameTooltip:AddLine("AH = Goldwright market price, sold = your own sales, vendor = vendor price", 0.6, 0.6, 0.6, true)
  else
    GameTooltip:AddLine("Vendor prices (install Goldwright for auction prices)", 0.6, 0.6, 0.6, true)
  end
  GameTooltip:Show()
end

local function savePosition()
  local p, _, rp, x, y = frame:GetPoint(1)
  db.pos = { p, rp, x, y }
end

local function makeButton(parent, text, w, onClick, tip)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, 16)
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetPoint("CENTER")
  fs:SetText(text)
  b.text = fs
  b:SetScript("OnClick", onClick)
  b:SetScript("OnEnter", function(self)
    fs:SetTextColor(1, 1, 1)
    if tip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(tip, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function()
    fs:SetTextColor(1, 0.82, 0)
    GameTooltip:Hide()
  end)
  return b
end

local function applyLock()
  if not frame then return end
  frame.lockBtn.text:SetText(db.locked and "unlock" or "lock")
end

local function build()
  frame = CreateFrame("Frame", "FarmLedgerFrame", UIParent, "BackdropTemplate")
  frame:SetSize(236, 34 + #ROWS * 14 + 20)
  frame:SetFrameStrata("MEDIUM")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
  frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePosition() end)
  frame:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
  })
  frame:SetBackdropColor(0.06, 0.09, 0.07, 0.88)
  frame:SetBackdropBorderColor(0.55, 0.45, 0.2, 0.9)

  -- title strip
  local strip = frame:CreateTexture(nil, "ARTWORK")
  strip:SetPoint("TOPLEFT", 1, -1)
  strip:SetPoint("TOPRIGHT", -1, -1)
  strip:SetHeight(20)
  strip:SetColorTexture(0.2, 0.28, 0.16, 0.95)

  local icon = frame:CreateTexture(nil, "OVERLAY")
  icon:SetSize(16, 16)
  icon:SetPoint("TOPLEFT", 4, -3)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_07")
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("LEFT", icon, "RIGHT", 5, 0)
  title:SetText("FarmLedger")
  frame.title = title

  local close = makeButton(frame, "x", 16, function() frame:Hide(); db.shown = false end, "Hide (/fl to show)")
  close:SetPoint("TOPRIGHT", -3, -3)
  local min = makeButton(frame, "-", 16, function()
    db.collapsed = not db.collapsed
    refresh()
  end, "Shrink to the title bar")
  min:SetPoint("RIGHT", close, "LEFT", -1, 0)
  frame.minBtn = min

  -- rows
  for i, r in ipairs(ROWS) do
    local hit = CreateFrame("Frame", nil, frame)
    hit:SetPoint("TOPLEFT", 8, -24 - (i - 1) * 14)
    hit:SetPoint("TOPRIGHT", -8, -24 - (i - 1) * 14)
    hit:SetHeight(14)
    local l = hit:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l:SetPoint("LEFT")
    l:SetText(r.label)
    l:SetTextColor(0.78, 0.86, 0.72)
    local v = hit:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    v:SetPoint("RIGHT")
    v:SetJustifyH("RIGHT")
    rows[r.key] = { frame = hit, label = l, value = v }
    if r.key == "looted" or r.key == "items" then
      hit:EnableMouse(true)
      hit:SetScript("OnEnter", lootTooltip)
      hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
  end
  rows.where.label:SetTextColor(0.5, 0.9, 0.5)

  -- footer
  footer = CreateFrame("Frame", nil, frame)
  footer:SetPoint("BOTTOMLEFT", 4, 3)
  footer:SetPoint("BOTTOMRIGHT", -4, 3)
  footer:SetHeight(16)
  local pause = makeButton(footer, "pause", 44, function() setPaused(not paused()); refresh() end, "Pause or resume the timer")
  pause:SetPoint("LEFT")
  frame.pauseBtn = pause
  local reset = makeButton(footer, "new", 34, function() StaticPopup_Show("FARMLEDGER_RESET") end, "Start a new session")
  reset:SetPoint("LEFT", pause, "RIGHT", 4, 0)
  local lock = makeButton(footer, "lock", 44, function() db.locked = not db.locked; applyLock() end, "Lock the window in place")
  lock:SetPoint("RIGHT")
  frame.lockBtn = lock

  frame:SetScale(db.scale or 1)
  frame:ClearAllPoints()
  if db.pos then
    frame:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
  else
    frame:SetPoint("RIGHT", UIParent, "RIGHT", -260, 80)
  end
  applyLock()

  local acc = 0
  frame:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc >= 1 then acc = 0; refresh() end
  end)
end

refresh = function()
  if not (frame and frame:IsShown() and S) then return end
  local secs = elapsed()
  local hours = secs / 3600

  -- collapsed: just the title bar with gold/hour
  local collapsed = db.collapsed
  for _, r in pairs(rows) do r.frame:SetShown(not collapsed) end
  footer:SetShown(not collapsed)
  frame:SetHeight(collapsed and 22 or (34 + #ROWS * 14 + 20))
  frame.minBtn.text:SetText(collapsed and "+" or "-")

  local items, pending = lootValue()
  local total = items + S.cash + S.quest
  local gph = hours >= 1 / 60 and total / hours or nil

  if collapsed then
    frame.title:SetText("FarmLedger " .. GREY .. (gph and (plainMoney(gph) .. "/h") or clock(secs)) .. "|r")
    return
  end
  frame.title:SetText("FarmLedger")

  local zone, sub = GetRealZoneText() or "", GetSubZoneText() or ""
  rows.where.label:SetText(zone)
  rows.where.value:SetText(sub ~= "" and sub ~= zone and (GREEN .. sub .. "|r") or "")

  rows.time.value:SetText((paused() and (ORANGE .. "paused  ") or GOLD) .. clock(secs) .. "|r")
  rows.kills.value:SetText(WHITE .. S.kills .. "|r")
  rows.looted.value:SetText(WHITE .. S.lootCount .. "|r")
  rows.items.value:SetText(money(items) .. (pending > 0 and (GREY .. " +?|r") or ""))
  rows.cash.value:SetText(money(S.cash))
  rows.quest.value:SetText(money(S.quest))
  rows.total.value:SetText(money(total))
  rows.gph.value:SetText(gph and money(gph) or (GREY .. "-|r"))

  local xph = hours >= 1 / 60 and S.xp / hours or nil
  local maxXP = UnitXPMax("player") or 0
  local atCap = (GetMaxPlayerLevel and UnitLevel("player") >= GetMaxPlayerLevel()) or maxXP == 0
  if atCap then
    rows.xph.value:SetText(GREY .. "max level|r")
    rows.xpleft.value:SetText(GREY .. "-|r")
    rows.ttl.value:SetText(GREY .. "-|r")
  else
    local left = maxXP - (UnitXP("player") or 0)
    local rested = GetXPExhaustion and GetXPExhaustion()
    rows.xph.value:SetText(WHITE .. (xph and short(xph) or "-") .. "|r")
    rows.xpleft.value:SetText(WHITE .. short(left) .. "|r" .. (rested and rested > 0 and (" |cff6fb4ff(" .. short(rested) .. " rested)|r") or ""))
    rows.ttl.value:SetText(WHITE .. ((xph and xph > 0) and duration(left / xph * 3600) or "-") .. "|r")
  end
  rows.pull.value:SetText(WHITE .. short(S.lastPull) .. "|r")

  local h, d = instanceCounts()
  rows.inst.value:SetText(string.format("%s%d|r%s/5|r  %s%d|r%s/30|r", h >= 5 and ORANGE or WHITE, h, GREY, d >= 30 and ORANGE or WHITE, d, GREY))

  frame.pauseBtn.text:SetText(paused() and "resume" or "pause")
end

local function show(on)
  if not frame then build() end
  frame:SetShown(on)
  db.shown = on
  if on then refresh() end
end

---------------------------------------------------------------------------
-- summaries
---------------------------------------------------------------------------

local function summary(s, label)
  local items = 0
  for _, x in pairs(s.loot) do
    local p = priceOf(x.link)
    items = items + (p or 0) * x.qty
  end
  local secs = s.elapsed + (s.runningSince and (now() - s.runningSince) or 0)
  local total = items + s.cash + s.quest
  local hours = math.max(secs, 60) / 3600
  print(string.format("%sFarmLedger|r %s: %s, %d mobs, %d items", GOLD, label, duration(secs), s.kills, s.lootCount))
  print(string.format("  earned %s (loot %s, cash %s, quests %s), %s/hour, %s XP (%s/hour)",
    plainMoney(total), plainMoney(items), plainMoney(s.cash), plainMoney(s.quest), plainMoney(total / hours),
    short(s.xp), short(s.xp / hours)))
end

local function printLoot()
  local list = {}
  for _, x in pairs(S.loot) do
    local p, src = priceOf(x.link)
    list[#list + 1] = { link = x.link, qty = x.qty, value = (p or 0) * x.qty, src = src or "?" }
  end
  table.sort(list, function(a, b) return a.value > b.value end)
  print(GOLD .. "FarmLedger|r loot this session (" .. #list .. " kinds):")
  for _, x in ipairs(list) do
    print(string.format("  %s x%d  %s (%s)", x.link, x.qty, plainMoney(x.value), x.src))
  end
end

local function startNew()
  if S and (S.kills > 0 or S.lootCount > 0 or S.xp > 0 or S.cash > 0) then
    if S.runningSince then S.elapsed = S.elapsed + (now() - S.runningSince); S.runningSince = nil end
    cdb.previous = S
  end
  S = newSession()
  cdb.session = S
  priceCache = {}
  refresh()
end

StaticPopupDialogs["FARMLEDGER_RESET"] = {
  text = "Start a new FarmLedger session? The current one is kept as the last session (/fl last).",
  button1 = YES or "Yes",
  button2 = NO or "No",
  OnAccept = function() startNew() end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
}

---------------------------------------------------------------------------
-- events
---------------------------------------------------------------------------

local LOOT_MULTI = toPattern(LOOT_ITEM_SELF_MULTIPLE)
local LOOT_ONE = toPattern(LOOT_ITEM_SELF)
local RESET_PAT = toPattern(INSTANCE_RESET_SUCCESS)
local COIN = {
  { pat = (GOLD_AMOUNT or "%d Gold"):gsub("%%d", "(%%d+)"), mul = 10000 },
  { pat = (SILVER_AMOUNT or "%d Silver"):gsub("%%d", "(%%d+)"), mul = 100 },
  { pat = (COPPER_AMOUNT or "%d Copper"):gsub("%%d", "(%%d+)"), mul = 1 },
}

local function parseCoins(msg)
  local c = 0
  for _, k in ipairs(COIN) do
    local n = msg:match(k.pat)
    if n then c = c + tonumber(n) * k.mul end
  end
  return c
end

local lastXP, lastMax, lastLevel
local inCombat, pullXP = false, 0

-- Kills. The combat log is closed to add-ons on Forever, so a kill is counted from the
-- "X dies, you gain N experience" message, or from looting a corpse for mobs that give no XP
-- (grey mobs, max level). A looted corpse that already gave an XP kill isn't counted twice.
local KILL_XP = (COMBATLOG_XPGAIN_FIRSTPERSON or "%s dies, you gain %d experience."):match("^%%s(.-)%%d") or " dies, "
local looted = {}       -- corpse GUID -> time looted
local unmatched, unmatchedAt = 0, 0 -- XP kills not yet paired with a looted corpse

local function onXPKill(msg)
  if paused() or not (msg and msg:find(KILL_XP, 1, true)) then return end
  S.kills = S.kills + 1
  if now() - unmatchedAt > MATCH_WINDOW then unmatched = 0 end
  unmatched, unmatchedAt = unmatched + 1, now()
end

local function onLootReady()
  if paused() or not GetLootSourceInfo or not GetNumLootItems then return end
  local seen = {}
  for slot = 1, GetNumLootItems() do
    local ok, guid = pcall(GetLootSourceInfo, slot)
    if ok and type(guid) == "string" and guid:match("^Creature") and not looted[guid] and not seen[guid] then
      seen[guid] = true
      looted[guid] = now()
      if unmatched > 0 and now() - unmatchedAt <= MATCH_WINDOW then
        unmatched = unmatched - 1
      else
        S.kills = S.kills + 1
      end
    end
  end
end

local function pruneLooted()
  local t = now()
  for g, at in pairs(looted) do
    if t - at > 1800 then looted[g] = nil end
  end
end

local function onXP()
  local xp, max, level = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
  if lastXP then
    local gain
    if level > lastLevel then
      gain = (lastMax - lastXP) + xp
    else
      gain = xp - lastXP
    end
    if gain > 0 and not paused() then
      S.xp = S.xp + gain
      if inCombat then
        pullXP = pullXP + gain
      else
        -- kill XP lands just after combat ends: it belongs to the pull that just finished
        S.lastPull = (S.pullEndedAt and now() - S.pullEndedAt <= 3) and (S.lastPull + gain) or S.lastPull
      end
    end
  end
  lastXP, lastMax, lastLevel = xp, max, level
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_LOGOUT")

ev:SetScript("OnEvent", function(self, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if name == "Goldwright" then GW = _G.Goldwright end
    if name ~= ADDON then return end
    FarmLedgerDB = FarmLedgerDB or {}
    FarmLedgerCharDB = FarmLedgerCharDB or {}
    db, cdb = FarmLedgerDB, FarmLedgerCharDB
    if db.shown == nil then db.shown = true end
    db.priceMode = db.priceMode or "ah"
    cdb.instances = cdb.instances or {}

  elseif event == "PLAYER_LOGIN" then
    GW = _G.Goldwright
    -- continue the last session after a /reload or a short break; otherwise start fresh
    S = cdb.session
    if S and S.loot then
      if S.wasRunning and not S.runningSince then
        if cdb.logoutAt and now() - cdb.logoutAt > NEW_SESSION_AFTER then
          startNew()
        else
          S.runningSince = now()
        end
      end
      S.wasRunning = nil
    else
      S = newSession()
      cdb.session = S
    end
    lastXP, lastMax, lastLevel = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")

    self:RegisterEvent("CHAT_MSG_LOOT")
    self:RegisterEvent("CHAT_MSG_MONEY")
    self:RegisterEvent("QUEST_TURNED_IN")
    self:RegisterEvent("PLAYER_XP_UPDATE")
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    self:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
    self:RegisterEvent("LOOT_READY")
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    self:RegisterEvent("CHAT_MSG_SYSTEM")
    C_Timer.NewTicker(60, pruneLooted)
    if db.shown then show(true) end

  elseif event == "PLAYER_ENTERING_WORLD" then
    if cdb then checkInstance() end

  elseif event == "ZONE_CHANGED_NEW_AREA" then
    checkInstance()

  elseif event == "PLAYER_LOGOUT" then
    if S and S.runningSince then
      S.elapsed = S.elapsed + (now() - S.runningSince)
      S.runningSince = nil
      S.wasRunning = true
    end
    cdb.logoutAt = now()

  elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
    onXPKill((...))
    refresh()

  elseif event == "LOOT_READY" then
    onLootReady()

  elseif event == "CHAT_MSG_LOOT" then
    if paused() then return end
    local msg = ...
    local link, qty = msg:match(LOOT_MULTI)
    if not link then link = msg:match(LOOT_ONE); qty = 1 end
    if not link then return end
    local itemString = link:match("(item:[%-%d:]+)")
    if not itemString then return end
    qty = tonumber(qty) or 1
    local x = S.loot[itemString]
    if x then x.qty = x.qty + qty else S.loot[itemString] = { link = link, qty = qty } end
    S.lootCount = S.lootCount + qty
    refresh()

  elseif event == "CHAT_MSG_MONEY" then
    if paused() then return end
    local c = parseCoins((...))
    if c > 0 then S.cash = S.cash + c; refresh() end

  elseif event == "QUEST_TURNED_IN" then
    if paused() then return end
    local _, _, moneyReward = ...
    if moneyReward and moneyReward > 0 then S.quest = S.quest + moneyReward; refresh() end

  elseif event == "PLAYER_XP_UPDATE" then
    onXP()
    refresh()

  elseif event == "PLAYER_REGEN_DISABLED" then
    inCombat, pullXP = true, 0

  elseif event == "PLAYER_REGEN_ENABLED" then
    -- XP from the last kill often arrives a moment after combat ends; onXP adds it for 3 seconds
    inCombat = false
    S.lastPull, S.pullEndedAt, pullXP = pullXP, now(), 0

  elseif event == "CHAT_MSG_SYSTEM" then
    local msg = ...
    if RESET_PAT and msg:match(RESET_PAT) then cdb.resetAt = now() end
  end
end)

---------------------------------------------------------------------------
-- slash command
---------------------------------------------------------------------------

SLASH_FARMLEDGER1 = "/fl"
SLASH_FARMLEDGER2 = "/farmledger"
SlashCmdList.FARMLEDGER = function(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "" or cmd == "show" or cmd == "toggle" then
    show(not (frame and frame:IsShown()))
  elseif cmd == "pause" or cmd == "resume" then
    setPaused(not paused())
    print(GOLD .. "FarmLedger|r " .. (paused() and "paused." or "running."))
    refresh()
  elseif cmd == "reset" or cmd == "new" then
    startNew()
    print(GOLD .. "FarmLedger|r new session started.")
  elseif cmd == "lock" or cmd == "unlock" then
    db.locked = not db.locked
    applyLock()
    print(GOLD .. "FarmLedger|r window " .. (db.locked and "locked." or "unlocked: drag it to move."))
  elseif cmd == "loot" then
    printLoot()
  elseif cmd == "last" then
    if cdb.previous then summary(cdb.previous, "last session") else print(GOLD .. "FarmLedger|r no previous session yet.") end
  elseif cmd == "now" or cmd == "summary" then
    summary(S, "this session")
  elseif cmd == "scale" then
    local n = tonumber(arg)
    if n and n >= 0.5 and n <= 2 then
      db.scale = n
      if frame then frame:SetScale(n) end
    else
      print(GOLD .. "FarmLedger|r /fl scale 0.5 to 2 (now " .. (db.scale or 1) .. ")")
    end
  elseif cmd == "price" then
    if arg == "vendor" or arg == "ah" then
      db.priceMode = arg
      priceCache = {}
      refresh()
    end
    print(GOLD .. "FarmLedger|r loot is valued at " .. (db.priceMode == "vendor" and "vendor price only." or
      (GW and "Goldwright auction prices (vendor when higher or no data)." or "vendor price (Goldwright isn't loaded).")))
  else
    print(GOLD .. "FarmLedger|r commands: /fl (show/hide), /fl pause, /fl reset, /fl lock, /fl loot, /fl now, /fl last, /fl scale 0.9, /fl price ah|vendor")
  end
end
