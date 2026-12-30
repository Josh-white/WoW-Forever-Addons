-- TrioTime: three friends mark the hours they're free, and it finds the overlap.
-- This file holds the trio, everyone's hours and the best times. Hours are saved
-- as whole hours since 1970 (UTC), so each player sees them in their own time zone.
local _, ns = ...

local SIZE = 3
local AHEAD = 192 -- hours shared from now on: 8 days, 32 letters
local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+-"
local VALUE = {}
for i = 1, 64 do VALUE[ALPHABET:sub(i, i)] = i - 1 end
local db

function ns.Say(msg) print("|cffe0a57cTrioTime|r: " .. msg) end
function ns.Try(f, ...)
    if not f then return nil end
    local ok, v = pcall(f, ...)
    if ok then return v end
end
function ns.DB() return db end
function ns.NowSlot() return math.floor(time() / 3600) end

local function RandomId(n)
    local s = ""
    for _ = 1, n do
        local i = math.random(1, 62)
        s = s .. ALPHABET:sub(i, i)
    end
    return s
end

-- One word, without the characters the messages use as separators.
function ns.CleanName(name)
    name = tostring(name or ""):match("^[^%s%-]+") or ""
    name = name:gsub("[;!~,:|%%%c]", "")
    return name ~= "" and name:sub(1, 24) or "Friend"
end

function ns.Me() return db.members[db.id] end

-- You first, then the others in an order every copy agrees on.
function ns.Members()
    local list = {}
    for id, m in pairs(db.members) do
        if id ~= db.id and not m.gone then list[#list + 1] = m end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    table.insert(list, 1, ns.Me())
    return list
end

local function Touch(m) m.rev = math.max((m.rev or 0) + 1, time()) end

function ns.StartNewTrio(gid)
    local me = ns.Me()
    me.gone = nil
    Touch(me)
    db.gid = gid or RandomId(10)
    db.members = { [db.id] = me }
    db.lock, db.reminded, db.plan, db.announced = nil, nil, nil, nil
    db.replies = {}
    db.tags, db.chars = {}, {}
end

function ns.Load()
    TrioTimeDB = TrioTimeDB or {}
    db = TrioTimeDB
    ns.fresh = not db.id
    db.id = db.id or RandomId(8)
    db.members = db.members or {}
    db.members[db.id] = db.members[db.id]
        or { id = db.id, name = ns.CleanName(UnitName("player")), rev = 0, free = {} }
    if not db.gid then ns.StartNewTrio() end
    db.tags, db.chars, db.replies = db.tags or {}, db.chars or {}, db.replies or {}
    -- Two weeks back is enough for "Same as last week".
    local old = ns.NowSlot() - 14 * 24
    for _, m in pairs(db.members) do
        for slot in pairs(m.free) do if slot < old then m.free[slot] = nil end end
    end
end

-------------------------------------------------------------------------------
-- Text form of a player's hours and of a locked time
-------------------------------------------------------------------------------
function ns.PackMember(m)
    local base, bits = ns.NowSlot(), {}
    for i = 0, AHEAD / 6 - 1 do
        local v = 0
        for b = 0, 5 do
            if m.free[base + i * 6 + b] then v = v + 2 ^ b end
        end
        bits[#bits + 1] = ALPHABET:sub(v + 1, v + 1)
    end
    return table.concat({ m.id, m.name, string.format("%d", m.rev), m.gone and 1 or 0, base,
        (table.concat(bits):gsub("A+$", "")) }, ";")
end

function ns.UnpackMember(s)
    local id, name, rev, gone, base, bits = s:match("^(%w+);([^;]+);(%d+);([01]);(%d+);([%w%+%-]*)$")
    rev, base = tonumber(rev), tonumber(base)
    -- A clock that is far ahead would win every comparison from then on.
    if not id or #id > 12 or #bits > AHEAD / 6 or rev > time() + 7 * 86400 then return nil end
    local m = { id = id, name = ns.CleanName(name), rev = rev, gone = gone == "1" or nil, free = {}, base = base }
    for i = 1, #bits do
        local v = VALUE[bits:sub(i, i)]
        for b = 0, 5 do
            if v % 2 == 1 then m.free[base + (i - 1) * 6 + b] = true end
            v = math.floor(v / 2)
        end
    end
    return m
end

function ns.PackLock(l)
    return string.format("%d;%d;%s;%d", l.slot, l.len, l.by, l.rev)
end

function ns.UnpackLock(s)
    local slot, len, by, rev = s:match("^(%d+);(%d+);([^;]+);(%d+)$")
    slot, len, rev = tonumber(slot), tonumber(len), tonumber(rev)
    if not slot or len > 24 or rev > time() + 7 * 86400 then return nil end
    return { slot = slot, len = len, by = ns.CleanName(by), rev = rev }
end

-------------------------------------------------------------------------------
-- Taking in what the others sent: the newest version of each player wins
-------------------------------------------------------------------------------
-- Returns "new", "old", "full" (no room for this player) or "removed" (you were taken off).
function ns.MergeMember(m)
    local old = db.members[m.id]
    if old and old.rev >= m.rev then return "old" end
    if m.id == db.id then
        if m.gone then
            ns.StartNewTrio()
            return "removed"
        end
    elseif not m.gone and (not old or old.gone) and #ns.Members() >= SIZE then
        return "full"
    end
    -- What was sent starts at the hour it was sent; keep the hours before that.
    for slot in pairs(old and old.free or {}) do
        if slot < m.base then m.free[slot] = true end
    end
    m.base = nil
    db.members[m.id] = m
    return "new"
end

function ns.MergeLock(l)
    if db.lock and db.lock.rev >= l.rev then return false end
    db.lock = l
    return true
end

-------------------------------------------------------------------------------
-- Changes you make
-------------------------------------------------------------------------------
function ns.SetFree(slot, on)
    local me = ns.Me()
    if (me.free[slot] or false) == on or slot < ns.NowSlot() then return end
    me.free[slot] = on or nil
    Touch(me)
    ns.Changed("me")
end

function ns.SetName(name)
    ns.Me().name = ns.CleanName(name)
    Touch(ns.Me())
    ns.Changed("me")
end

-- The hour h (24 and up is after midnight) of the day c days from now, on your clock.
function ns.SlotAt(c, h)
    local t = date("*t")
    return math.floor(time({ year = t.year, month = t.month, day = t.day + c, hour = h, min = 0, sec = 0 }) / 3600)
end

-- Fills the days you haven't marked with what you had on that day last week.
function ns.CopyLastWeek()
    local me, now, added = ns.Me(), ns.NowSlot(), 0
    for c = 0, 6 do
        local blank = true
        for h = 0, 23 do if me.free[ns.SlotAt(c, h)] and ns.SlotAt(c, h) >= now then blank = false end end
        for h = 0, blank and 23 or -1 do
            local slot = ns.SlotAt(c, h)
            if slot >= now and me.free[ns.SlotAt(c - 7, h)] then
                me.free[slot] = true
                added = added + 1
            end
        end
    end
    if added > 0 then
        Touch(me)
        ns.Changed("me")
    end
    return added
end

function ns.RemoveMember(id)
    local m = db.members[id]
    if not m or id == db.id then return end
    m.gone, m.free = true, {}
    Touch(m)
    ns.Changed(id)
end

function ns.SetLock(slot, len)
    db.lock = { slot = slot, len = len, by = ns.Me().name, rev = math.max((db.lock and db.lock.rev or 0) + 1, time()) }
    ns.Changed("lock")
end

-- The time that's settled: one somebody locked in, or a suggestion everyone said
-- yes to, whichever is newer.
function ns.Lock()
    local l, p = db.lock, ns.PlanIsOn() and ns.Plan() or nil
    if not (l and l.len > 0 and l.slot + l.len > ns.NowSlot()) then l = nil end
    if l and p then return p.rev >= l.rev and p or l end
    return l or p
end

function ns.Unlock()
    local l = db.lock
    if ns.PlanIsOn() then ns.CancelPlan() end
    if l and l.len > 0 and l.slot + l.len > ns.NowSlot() then ns.SetLock(0, 0) end
end

-------------------------------------------------------------------------------
-- Best times
-------------------------------------------------------------------------------
-- Who is free in an hour: the count, and the first one who isn't.
function ns.FreeAt(slot, members)
    local n, missing = 0, nil
    for _, m in ipairs(members or ns.Members()) do
        if m.free[slot] then n = n + 1 else missing = missing or m end
    end
    return n, missing
end

-- Times in the next week when everyone is free, longest first, then times when
-- only one of three is missing.
function ns.BestTimes(limit)
    local members, list = ns.Members(), {}
    local all, run = #members, nil
    if all < 2 then return list end
    local stop = ns.SlotAt(7, 0)
    for slot = ns.NowSlot(), stop do
        local n, missing = ns.FreeAt(slot, members)
        local use = slot < stop and (n == all or (all == SIZE and n == all - 1))
        if run and not (use and run.missing == missing) then
            list[#list + 1] = run
            run = nil
        end
        if use then
            run = run or { slot = slot, len = 0, missing = missing }
            run.len = run.len + 1
        end
    end
    table.sort(list, function(a, b)
        if (not a.missing) ~= (not b.missing) then return not a.missing end
        if a.len ~= b.len then return a.len > b.len end
        return a.slot < b.slot
    end)
    for i = #list, (limit or 4) + 1, -1 do list[i] = nil end
    return list
end

function ns.HourText(h)
    h = h % 24
    if GetCVarBool and GetCVarBool("timeMgrUseMilitaryTime") then return string.format("%02d:00", h) end
    if h == 0 then return "12 am" end
    return (h > 12 and h - 12 or h) .. (h >= 12 and " pm" or " am")
end

local function HourOf(slot) return tonumber(date("%H", slot * 3600)) end

function ns.When(slot, len)
    local stop = HourOf(slot + len)
    return date("%a", slot * 3600) .. " " .. ns.HourText(HourOf(slot)) .. " to "
        .. (stop == 0 and "midnight" or ns.HourText(stop))
end

-------------------------------------------------------------------------------
-- Reminders for the locked time
-------------------------------------------------------------------------------
local function CheckReminder()
    C_Timer.After(30, CheckReminder)
    local l = ns.Lock()
    if not l or db.reminded == l.rev then return end
    local left = l.slot * 3600 - time()
    if left > 15 * 60 then return end
    db.reminded = l.rev
    local run = l.what and ns.DungeonName(l.what) or "Your three-man"
    local text = left > 60 and run .. " starts in " .. math.ceil(left / 60) .. " minutes."
        or "It's time: " .. run .. "."
    ns.Say(text)
    if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 0.88, 0.65, 0.49) end
    if PlaySound and SOUNDKIT then ns.Try(PlaySound, SOUNDKIT.RAID_WARNING) end
end

function ns.StartReminders()
    local l = ns.Lock()
    if l then ns.Say("Next three-man: " .. (l.what and ns.PlanText(l) or ns.When(l.slot, l.len)) .. ".") end
    ns.AskAboutPlan()
    CheckReminder()
end

-------------------------------------------------------------------------------
-- Suggestions: one player names a dungeon and a time, the others say if they're in.
-- The trio has one suggestion at a time; the newest one wins. Everyone's answer
-- travels on its own, so two answers given at once can't overwrite each other.
-------------------------------------------------------------------------------
-- code, name, levels. The code is what gets sent, so never change one.
local DUNGEONS = {
    { "RFC", "Ragefire Chasm", 13, 18 }, { "HOT", "Hall of Thanes", 13, 18 },
    { "ROL", "Ruins of Lordaeron", 15, 20 }, { "WC", "Wailing Caverns", 15, 25 },
    { "DM", "The Deadmines", 18, 23 }, { "SFK", "Shadowfang Keep", 22, 30 },
    { "STOCK", "The Stockade", 22, 30 }, { "BFD", "Blackfathom Deeps", 24, 32 },
    { "WET", "Excavation Site: Wetlands", 24, 29 }, { "DAL", "City of Dalaran", 28, 33 },
    { "SMG", "Scarlet Graveyard", 28, 38 }, { "GNOM", "Gnomeregan", 29, 38 },
    { "SML", "Scarlet Library", 29, 39 }, { "RFK", "Razorfen Kraul", 30, 40 },
    { "SMA", "Scarlet Armory", 32, 42 }, { "TDC", "The Drowned City", 35, 40 },
    { "SMC", "Scarlet Cathedral", 35, 45 }, { "RFD", "Razorfen Downs", 37, 46 },
    { "KROL", "Krol'dok Stronghold", 40, 45 }, { "ULDA", "Uldaman", 42, 52 },
    { "ZF", "Zul'Farrak", 44, 54 }, { "MARA", "Maraudon", 45, 57 },
    { "ALCAZ", "Alcaz Prison", 48, 53 }, { "ST", "Sunken Temple", 50, 60 },
    { "BRD", "Blackrock Depths", 52, 60 }, { "LBRS", "Lower Blackrock Spire", 55, 60 },
    { "BMH", "Blackmaw Hold", 55, 60 }, { "DME", "Dire Maul East", 58, 60 },
    { "DMW", "Dire Maul West", 58, 60 }, { "DMN", "Dire Maul North", 58, 60 },
    { "SHAPER", "Shaper's Terrace", 58, 60 }, { "SCHOLO", "Scholomance", 58, 60 },
    { "STRATL", "Stratholme (living side)", 58, 60 }, { "STRATU", "Stratholme (undead side)", 58, 60 },
    { "UBRS", "Upper Blackrock Spire", 58, 60 }, { "ANY", "Any dungeon", 0, 0 },
}
ns.DUNGEONS = DUNGEONS

function ns.DungeonName(code)
    for _, d in ipairs(DUNGEONS) do if d[1] == code then return d[2] end end
    return code -- added in a newer version
end

-- Where the list should open: the first dungeon you haven't outleveled.
function ns.DungeonForLevel(level)
    for i, d in ipairs(DUNGEONS) do if level <= d[4] - 2 then return i end end
    return #DUNGEONS - 9
end

-------------------------------------------------------------------------------
-- Text form
-------------------------------------------------------------------------------
function ns.PackPlan(p)
    return string.format("%d;%d;%s;%s;%s;%d;%d", p.slot, p.len, p.what, p.by, p.name, p.rev, p.off and 1 or 0)
end

function ns.UnpackPlan(s)
    local slot, len, what, by, name, rev, off = s:match("^(%d+);(%d+);(%w+);(%w+);([^;]+);(%d+);([01])$")
    slot, len, rev = tonumber(slot), tonumber(len), tonumber(rev)
    if not slot or len < 1 or len > 12 or #what > 12 or #by > 12 or rev > time() + 7 * 86400 then return nil end
    return { slot = slot, len = len, what = what, by = by, name = ns.CleanName(name), rev = rev, off = off == "1" or nil }
end

function ns.PackReply(id, a)
    return string.format("%s;%d;%s;%d;%d", id, a.plan, a.by, a.yes and 1 or 0, a.rev)
end

function ns.UnpackReply(s)
    local id, plan, by, yes, rev = s:match("^(%w+);(%d+);(%w+);([01]);(%d+)$")
    plan, rev = tonumber(plan), tonumber(rev)
    if not id or #id > 12 or #by > 12 or rev > time() + 7 * 86400 then return nil end
    return id, { plan = plan, by = by, yes = yes == "1", rev = rev }
end

-------------------------------------------------------------------------------
-- State
-------------------------------------------------------------------------------
-- The suggestion that still counts, if any.
function ns.Plan()
    local p = ns.DB().plan
    return p and not p.off and p.slot + p.len > ns.NowSlot() and p or nil
end

-- An answer names the suggestion's version and who made it: two made in the same
-- second share a version.
local function IsFor(a, p) return a.plan == p.rev and a.by == p.by end

-- "yes", "no" or nil when they haven't answered.
function ns.ReplyOf(id)
    local p, a = ns.Plan(), ns.DB().replies[id]
    if not (p and a and IsFor(a, p)) then return nil end
    return a.yes and "yes" or "no"
end

function ns.PlanIsOn()
    local members = ns.Members()
    if not ns.Plan() or #members < 2 then return false end
    for _, m in ipairs(members) do if ns.ReplyOf(m.id) ~= "yes" then return false end end
    return true
end

function ns.PlanText(p) return ns.DungeonName(p.what) .. ", " .. ns.When(p.slot, p.len) end

-- Says it once, on each player's screen, when the last yes comes in.
local function CheckOn()
    local db = ns.DB()
    if ns.PlanIsOn() and db.announced ~= db.plan.rev then
        db.announced = db.plan.rev
        ns.Say("It's on! " .. ns.PlanText(db.plan) .. ".")
    end
end

-------------------------------------------------------------------------------
-- What you do
-------------------------------------------------------------------------------
function ns.Reply(yes)
    local db, p = ns.DB(), ns.Plan()
    if not p then return end
    local old = db.replies[db.id]
    db.replies[db.id] = { plan = p.rev, by = p.by, yes = yes, rev = math.max((old and old.rev or 0) + 1, time()) }
    ns.HideAsk("plan")
    ns.Changed("reply")
    -- Saying yes means you're free then.
    if yes then for slot = p.slot, p.slot + p.len - 1 do ns.SetFree(slot, true) end end
    CheckOn()
end

function ns.Suggest(what, slot, len)
    local db = ns.DB()
    if #ns.Members() < 2 then return ns.Say("Add a buddy first, so there's someone to ask.") end
    if slot < ns.NowSlot() then return ns.Say("That time has already started. Pick a later one.") end
    db.plan = { slot = slot, len = len, what = what, by = db.id, name = ns.Me().name,
        rev = math.max((db.plan and db.plan.rev or 0) + 1, time()) }
    ns.Changed("plan")
    ns.Reply(true)
    ns.Say("You suggested " .. ns.PlanText(db.plan) .. ". The others are asked when they're online.")
end

function ns.CancelPlan()
    local p = ns.Plan()
    if not p then return end
    p.off, p.name = true, ns.Me().name
    p.rev = math.max(p.rev + 1, time())
    ns.HideAsk("plan")
    ns.Changed("plan")
end

-------------------------------------------------------------------------------
-- What the others did
-------------------------------------------------------------------------------
function ns.AskAboutPlan()
    local p = ns.Plan()
    if not p or ns.ReplyOf(ns.DB().id) or InCombatLockdown() then return end
    ns.Ask("plan", p.name .. " suggests a three-man:\n\n" .. ns.PlanText(p),
        "I'm in", function() if ns.Plan() == p then ns.Reply(true) end end,
        "Can't make it", function() if ns.Plan() == p then ns.Reply(false) end end)
end

function ns.MergePlan(p)
    local db = ns.DB()
    local old = db.plan
    if old and (old.rev > p.rev or (old.rev == p.rev and old.by >= p.by)) then return false end
    local wasActive = ns.Plan()
    db.plan = p
    ns.HideAsk("plan")
    if p.off then
        if wasActive then ns.Say(p.name .. " called off " .. ns.PlanText(p) .. ".") end
    elseif ns.Plan() and not ns.ReplyOf(db.id) then
        ns.Say(p.name .. " suggests " .. ns.PlanText(p) .. ". Answer in /trio.")
        ns.AskAboutPlan()
    end
    CheckOn()
    return true
end

function ns.MergeReply(id, a)
    local db = ns.DB()
    local old, m = db.replies[id], db.members[id]
    if not m or m.gone or (old and old.rev >= a.rev) then return false end
    db.replies[id] = a
    local p = ns.Plan()
    if p and IsFor(a, p) and id ~= db.id and id ~= p.by then
        ns.Say(m.name .. (a.yes and " is in for " or " can't make ") .. ns.PlanText(p) .. ".")
    end
    CheckOn()
    return true
end
