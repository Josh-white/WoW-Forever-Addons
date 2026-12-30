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
    db.lock, db.plans = nil, {}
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
    db.tags, db.chars = db.tags or {}, db.chars or {}
    ns.LoadPlans()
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
-- Reminders for the runs that are on
-------------------------------------------------------------------------------
local function CheckReminder()
    C_Timer.After(30, CheckReminder)
    ns.AskAboutPlans() -- a question that couldn't be shown earlier, in combat for example
    for _, p in ipairs(ns.Runs()) do
        local left = p.slot * 3600 - time()
        if left <= 15 * 60 and not p.reminded and ns.IsOn(p) then
            p.reminded = true
            local run = p.lock and "Your three-man" or ns.DungeonName(p.what)
            local text = left > 60 and run .. " starts in " .. math.ceil(left / 60) .. " minutes."
                or "It's time: " .. run .. "."
            ns.Say(text)
            if UIErrorsFrame then UIErrorsFrame:AddMessage(text, 0.88, 0.65, 0.49) end
            if PlaySound and SOUNDKIT then ns.Try(PlaySound, SOUNDKIT.RAID_WARNING) end
        end
    end
end

function ns.StartReminders()
    for _, p in ipairs(ns.Runs()) do
        if ns.IsOn(p) then
            ns.Say("Next three-man: " .. ns.PlanText(p) .. ".")
            break
        end
    end
    CheckReminder()
end

-------------------------------------------------------------------------------
-- Planned runs: one player names a dungeon and a time, the others say if they're in.
-- There can be several at once. A run is known by its version and who suggested it,
-- and never changes: it's called off, or it passes. Everyone's answer travels on its
-- own, so two answers given at once can't overwrite each other.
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
-- Text form (the same as in 0.2.0, which knew one run at a time)
-------------------------------------------------------------------------------
function ns.PackPlan(p, rev)
    return string.format("%d;%d;%s;%s;%s;%d;%d", p.slot, p.len, p.what, p.by, p.name, rev or p.rev, p.off and 1 or 0)
end

function ns.UnpackPlan(s)
    local slot, len, what, by, name, rev, off = s:match("^(%d+);(%d+);(%w+);(%w+);([^;]+);(%d+);([01])$")
    slot, len, rev = tonumber(slot), tonumber(len), tonumber(rev)
    if not slot or len < 1 or len > 12 or #what > 12 or #by > 12 or rev > time() + 7 * 86400
        or slot > ns.NowSlot() + 14 * 24 then return nil end
    return { slot = slot, len = len, what = what, by = by, name = ns.CleanName(name), rev = rev,
        off = off == "1" or nil, replies = {} }
end

function ns.PackReply(id, p)
    local a = p.replies[id]
    return string.format("%s;%d;%s;%d;%d", id, p.rev, p.by, a.yes and 1 or 0, a.rev)
end

-- Returns who answered, which run it's about, and the answer.
function ns.UnpackReply(s)
    local id, plan, by, yes, rev = s:match("^(%w+);(%d+);(%w+);([01]);(%d+)$")
    rev = tonumber(rev)
    if not id or #id > 12 or rev > time() + 7 * 86400 then return nil end
    return id, by .. plan, { yes = yes == "1", rev = rev }
end

-------------------------------------------------------------------------------
-- State
-------------------------------------------------------------------------------
ns.MAX_RUNS = 7
local KEEP = 17 -- with the ones called off; what fits in one message

function ns.PlanKey(p) return p.by .. string.format("%d", p.rev) end

-- Every run that isn't over, also the ones called off, oldest suggestion first.
function ns.AllPlans()
    local list = {}
    for key, p in pairs(db.plans) do
        if p.slot + p.len > ns.NowSlot() then list[#list + 1] = p else db.plans[key] = nil end
    end
    table.sort(list, function(a, b)
        if a.rev ~= b.rev then return a.rev < b.rev end
        return a.by < b.by
    end)
    return list
end

-- The runs that still count, soonest first. A time locked in with an older version
-- is one of them, with lock = true.
function ns.Runs()
    local list = {}
    for _, p in ipairs(ns.AllPlans()) do if not p.off then list[#list + 1] = p end end
    local l = db.lock
    if l and l.len > 0 and l.slot + l.len > ns.NowSlot() then
        l.lock, l.what, l.name = true, "ANY", l.by
        list[#list + 1] = l
    end
    table.sort(list, function(a, b)
        if a.slot ~= b.slot then return a.slot < b.slot end
        return a.rev < b.rev
    end)
    return list
end

-- "yes", "no" or nil when they haven't answered.
function ns.ReplyOf(p, id)
    local a = p.replies[id]
    return a and (a.yes and "yes" or "no") or nil
end

function ns.Unanswered(p) return not p.lock and not ns.ReplyOf(p, db.id) end

-- Settled: everyone is in. Also returns how many are in.
function ns.IsOn(p)
    if p.lock then return true, 0 end
    local members, n = ns.Members(), 0
    for _, m in ipairs(members) do if ns.ReplyOf(p, m.id) == "yes" then n = n + 1 end end
    return #members > 1 and n == #members, n
end

-- The run that overlaps these hours, a settled one if there is one.
function ns.RunAt(slot, len, runs)
    local found
    for _, p in ipairs(runs or ns.Runs()) do
        if p.slot < slot + (len or 1) and slot < p.slot + p.len then
            if ns.IsOn(p) then return p, true end
            found = found or p
        end
    end
    return found, false
end

function ns.RunName(p) return p.lock and "Three-man" or ns.DungeonName(p.what) end

function ns.PlanText(p)
    return ns.RunName(p) .. ", " .. ns.When(p.slot, p.len)
end

-- Always newer than any suggestion seen so far: 0.2.0 only takes those.
local function NextRev()
    db.planRev = math.max((db.planRev or 0) + 1, time())
    return db.planRev
end

-- Says it once, on each player's screen, when the last yes comes in.
local function CheckOn()
    for _, p in ipairs(ns.Runs()) do
        if not p.lock then
            local on = ns.IsOn(p)
            if on and not p.announced then ns.Say("It's on! " .. ns.PlanText(p) .. ".") end
            p.announced = on or nil
        end
    end
end

-- Moves the one suggestion that 0.2.0 kept into the list.
function ns.LoadPlans()
    local p, old = db.plan, db.replies or {}
    db.plan, db.replies, db.announced = nil, nil, nil
    if db.plans then return end
    db.plans = {}
    if not p or p.off then return end
    p.replies, db.planRev = {}, p.rev
    for id, a in pairs(old) do
        if a.plan == p.rev and a.by == p.by then p.replies[id] = { yes = a.yes, rev = a.rev } end
    end
    p.announced = ns.IsOn(p) or nil
    p.reminded = db.reminded == p.rev or nil
    db.plans[ns.PlanKey(p)] = p
end

-------------------------------------------------------------------------------
-- What you do
-------------------------------------------------------------------------------
local function AskKind(p) return "plan" .. ns.PlanKey(p) end

function ns.Reply(p, yes)
    if p.off or p.lock then return end
    local old = p.replies[db.id]
    p.replies[db.id] = { yes = yes, rev = math.max((old and old.rev or 0) + 1, time()) }
    ns.HideAsk(AskKind(p))
    ns.Changed("reply", p)
    -- Saying yes means you're free then.
    if yes then for slot = p.slot, p.slot + p.len - 1 do ns.SetFree(slot, true) end end
    CheckOn()
    ns.AskAboutPlans()
end

-- Returns the new run, or nil when it can't be suggested.
function ns.Suggest(what, slot, len)
    if #ns.Members() < 2 then return ns.Say("Add a buddy first, so there's someone to ask.") end
    if slot < ns.NowSlot() then return ns.Say("That time has already started. Pick a later one.") end
    for _, p in ipairs(ns.Runs()) do
        if p.what == what and p.slot == slot then return ns.Say(ns.PlanText(p) .. " is already suggested.") end
    end
    if #ns.Runs() >= ns.MAX_RUNS then
        return ns.Say("You already have " .. ns.MAX_RUNS .. " runs planned. Call one off first.")
    end
    local p = { slot = slot, len = len, what = what, by = db.id, name = ns.Me().name, rev = NextRev(), replies = {} }
    db.plans[ns.PlanKey(p)] = p
    ns.Changed("plan", p)
    ns.Reply(p, true)
    ns.Say("You suggested " .. ns.PlanText(p) .. ". The others are asked when they're online.")
    return p
end

function ns.CancelRun(p)
    if p.lock then return ns.SetLock(0, 0) end
    if p.off then return end
    local runs = ns.AllPlans()
    p.newest = runs[#runs] == p
    p.off, p.name = true, ns.Me().name
    ns.HideAsk(AskKind(p))
    ns.Changed("plan", p)
end

-- What 0.2.0 needs to hear when a run is called off: a newer version of it. That
-- replaces whatever it shows, so only when it's likely showing this one.
function ns.OldCancel(p)
    if not p.newest then return nil end
    p.newest = nil
    return ns.PackPlan(p, NextRev())
end

-------------------------------------------------------------------------------
-- What the others did
-------------------------------------------------------------------------------
local shown = {} -- asked about since you logged in

-- One question at a time; the next one comes after you answer.
function ns.AskAboutPlans()
    if InCombatLockdown() then return end
    for _, p in ipairs(ns.Runs()) do
        if ns.Unanswered(p) and not shown[ns.PlanKey(p)] then
            local function Answer(yes)
                return function() if not p.off and db.plans[ns.PlanKey(p)] == p then ns.Reply(p, yes) end end
            end
            if ns.Ask(AskKind(p), p.name .. " suggests a three-man:\n\n" .. ns.PlanText(p),
                "I'm in", Answer(true), "Can't make it", Answer(false)) then shown[ns.PlanKey(p)] = true end
            return
        end
    end
end

local function TakeOff(old, name)
    old.off, old.name = true, name
    ns.HideAsk(AskKind(old))
    ns.Say(name .. " called off " .. ns.PlanText(old) .. ".")
end

-- Returns the run if this is news.
function ns.MergePlan(p)
    if p.slot + p.len <= ns.NowSlot() then return nil end
    local key = ns.PlanKey(p)
    local old = db.plans[key]
    db.planRev = math.max(db.planRev or 0, p.rev)
    if old then
        if old.off or not p.off then return nil end
        TakeOff(old, p.name)
        return old
    end
    if #ns.AllPlans() >= KEEP then return nil end
    db.plans[key] = p
    if not p.off and ns.Unanswered(p) then
        ns.Say(p.name .. " suggests " .. ns.PlanText(p) .. ". Answer in /trio.")
        ns.AskAboutPlans()
    end
    return p
end

-- 0.2.0 calls a run off by sending it again with a newer version.
function ns.MergeOldCancel(p)
    db.planRev = math.max(db.planRev or 0, p.rev)
    for _, old in ipairs(ns.AllPlans()) do
        if not old.off and old.by == p.by and old.slot == p.slot and old.len == p.len and old.what == p.what
            and old.rev < p.rev then
            TakeOff(old, p.name)
            return old
        end
    end
end

-- Returns the run if this is news.
function ns.MergeReply(id, key, a)
    local p, m = db.plans[key], db.members[id]
    if not p or not m or m.gone or (p.replies[id] and p.replies[id].rev >= a.rev) then return nil end
    p.replies[id] = a
    if not p.off and id ~= db.id and id ~= p.by then
        ns.Say(m.name .. (a.yes and " is in for " or " can't make ") .. ns.PlanText(p) .. ".")
    end
    if id == db.id then ns.HideAsk(AskKind(p)) end
    CheckOn()
    return p
end
