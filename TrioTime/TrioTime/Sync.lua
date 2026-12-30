-- How hours travel between the three of you. The game only delivers add-on
-- messages to players who are online, so every copy keeps everyone's hours and
-- passes on whatever the other side doesn't have yet.
--
-- H~trio~digest   here is what I have      Q~trio~digest   send me what's newer
-- R~trio~player   one player's hours       L~trio~lock     the locked time
-- P~trio~run      a suggested run          A~trio~answer   one player's answer to one
-- X~trio~run      a run that's called off
-- D~trio~sums     here are my runs         E~trio~sums     the same, in reply to D
-- I~trio~name     join my trio?            F~trio          no room, sorry
local _, ns = ...

local PREFIX = "TrioTime"
local live = {}    -- who has answered since you logged in: key -> { kind, to }
local greeted = {} -- who was already greeted since they came online
local queue, sending = {}, false
local joining      -- the trio you just said yes to

local function Secret(v) return issecretvalue and issecretvalue(v) end

-------------------------------------------------------------------------------
-- Sending, a few messages a second at most
-------------------------------------------------------------------------------
local function Post(peer, text)
    if peer.kind == "BN" then
        local send = C_BattleNet and C_BattleNet.SendGameData or BNSendGameData
        return ns.Try(send, peer.to, PREFIX, text)
    end
    return ns.Try(C_ChatInfo.SendAddonMessage, PREFIX, text, peer.kind, peer.to)
end

local function Pump()
    local m = table.remove(queue, 1)
    if not m then
        sending = false
        return
    end
    local result, wait = Post(m.peer, m.text), 0.25
    if result == 3 or result == 8 or result == 11 then -- too fast, or not allowed right now
        m.tries = (m.tries or 0) + 1
        if m.tries < 30 then table.insert(queue, 1, m) end
        wait = result == 11 and 20 or 2
    elseif result == 12 then -- went offline
        live[m.peer.key], greeted[m.peer.key] = nil, nil
    end
    C_Timer.After(wait, Pump)
end

local function Send(peer, op, ...)
    local text = table.concat({ op, ns.DB().gid, ... }, "~")
    for _, m in ipairs(queue) do
        if m.peer.key == peer.key and m.text == text then return end
    end
    queue[#queue + 1] = { peer = peer, text = text }
    if not sending then
        sending = true
        C_Timer.After(0.1, Pump)
    end
end

local function Peer(kind, to)
    return { kind = kind, to = to, key = kind .. ":" .. tostring(to or "") }
end

local function SendAll(op, body, except)
    for key, peer in pairs(live) do
        if key ~= except then Send(peer, op, body) end
    end
end

-------------------------------------------------------------------------------
-- Digests: "id:version" for each player, then the lock's version. In front of that,
-- "m:1" says the runs come separately. Older versions take it for a player they don't
-- know and ask back, which is how we learn they're there. "p=version" and
-- "a.id=version" are the newest suggestion and the answers to it, all that 0.2.0 knows.
-------------------------------------------------------------------------------
local function NewestPlan()
    local newest
    for _, p in ipairs(ns.AllPlans()) do if not p.off then newest = p end end
    return newest
end

local function Digest()
    local list, p = {}, NewestPlan()
    for id, m in pairs(ns.DB().members) do list[#list + 1] = m end
    table.sort(list, function(a, b) return a.rev > b.rev end)
    local out = { "m:1", "p=" .. string.format("%d", p and p.rev or 0) }
    for _, m in ipairs(p and ns.Members() or {}) do
        local a = p.replies[m.id]
        if a then out[#out + 1] = "a." .. m.id .. "=" .. string.format("%d", a.rev) end
    end
    for i = 1, math.min(#list, 6) do out[#out + 1] = list[i].id .. ":" .. string.format("%d", list[i].rev) end
    return table.concat(out, ",") .. "," .. string.format("%d", ns.DB().lock and ns.DB().lock.rev or 0)
end

local function SendPlan(peer, p)
    Send(peer, p.off and "X" or "P", ns.PackPlan(p))
    for _, m in ipairs(ns.Members()) do
        if p.replies[m.id] and not p.off then Send(peer, "A", ns.PackReply(m.id, p)) end
    end
end

-- For 0.2.0, which holds one suggestion: gives it the newest and picks up its own.
-- Returns true if it has something newer.
local function AnswerOld(peer, digest)
    local plan, p, newer = tonumber(digest:match("p=(%d+)")), NewestPlan(), false
    if not plan then return false end -- 0.1 knows no suggestions at all
    if plan > (p and p.rev or 0) then return true end
    if not p then return false end
    if p.rev > plan then
        SendPlan(peer, p)
        return false
    end
    local answers = {}
    for id, rev in digest:gmatch("a%.(%w+)=(%d+)") do
        answers[id] = tonumber(rev)
        local m, a = ns.DB().members[id], p.replies[id]
        if m and not m.gone and (not a or a.rev < answers[id]) then newer = true end
    end
    for _, m in ipairs(ns.Members()) do
        local a = p.replies[m.id]
        if a and a.rev > (answers[m.id] or 0) then Send(peer, "A", ns.PackReply(m.id, p)) end
    end
    return newer
end

-- Sends what the other side lacks. Returns true if they have something newer.
local function Answer(peer, digest)
    local db, theirs, newer = ns.DB(), {}, false
    for id, rev in digest:gmatch("(%w+):(%d+)") do
        theirs[id] = tonumber(rev)
        local mine = db.members[id]
        if id ~= "m" and (not mine or mine.rev < theirs[id]) then newer = true end
    end
    local lock = tonumber(digest:match("(%d+)$")) or 0
    for id, m in pairs(db.members) do
        if m.rev > (theirs[id] or 0) then Send(peer, "R", ns.PackMember(m)) end
    end
    local mine = db.lock and db.lock.rev or 0
    if mine > lock then Send(peer, "L", ns.PackLock(db.lock)) end
    if not theirs.m and AnswerOld(peer, digest) then newer = true end
    return newer or lock > mine
end

local function Checksum(s)
    local n = 0
    for i = 1, #s do n = (n * 31 + s:byte(i)) % 999983 end
    return n
end

-- One 12-digit sum per run: which one it is, then the answers to it.
local function PlanSum(p)
    local state = p.off and "off" or ""
    if not p.off then
        local ids = {}
        for _, m in ipairs(ns.Members()) do ids[#ids + 1] = m.id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            if p.replies[id] then state = state .. ns.PackReply(id, p) .. "," end
        end
    end
    return string.format("%06d", Checksum(ns.PlanKey(p))), string.format("%06d", Checksum(state))
end

local function PlanDigest()
    local out = {}
    for _, p in ipairs(ns.AllPlans()) do
        local key, state = PlanSum(p)
        out[#out + 1] = key .. state
    end
    return table.concat(out, ",", 1, math.min(#out, 17))
end

-- Sends the runs that they lack or have other answers to.
local function AnswerPlans(peer, digest)
    local theirs = {}
    for key, state in digest:gmatch("(%d%d%d%d%d%d)(%d%d%d%d%d%d)") do theirs[key] = state end
    for _, p in ipairs(ns.AllPlans()) do
        local key, state = PlanSum(p)
        if theirs[key] ~= state then SendPlan(peer, p) end
    end
end

local function Hello(peer)
    Send(peer, "H", Digest())
    Send(peer, "D", PlanDigest())
end

-------------------------------------------------------------------------------
-- Joining and leaving
-------------------------------------------------------------------------------
local function Join(gid)
    ns.Leave(true)
    ns.StartNewTrio(gid)
    joining = gid
    ns.Refresh()
end

-- Tells the others you're out, then starts an empty trio of your own.
function ns.Leave(quiet)
    if #ns.Members() > 1 then
        local me = ns.Me()
        local gone = { id = me.id, name = me.name, rev = math.max(me.rev + 1, time()), gone = true, free = {} }
        SendAll("R", ns.PackMember(gone))
        me.rev = gone.rev
    end
    live, greeted = {}, {}
    ns.StartNewTrio()
    if not quiet then ns.Say("You left the trio. Your own hours are kept.") end
    ns.Refresh()
end

local asked = {}
local function AskToJoin(name, gid, yes)
    if asked[gid] and asked[gid] > time() - 60 then return end
    asked[gid] = time()
    local text = name .. " wants to plan three-man runs with you in TrioTime."
    if #ns.Members() > 1 then text = text .. "\n\nYou'll leave the trio you're in now." end
    ns.Ask("join", text, ACCEPT or "Accept", yes, DECLINE or "Decline")
end

function ns.Invite(kind, to)
    if #ns.Members() >= 3 then return ns.Say("Your trio already has three players.") end
    Send(Peer(kind, to), "I", ns.Me().name)
    ns.Say("Invite sent. They need TrioTime too, and have to be online.")
end

-------------------------------------------------------------------------------
-- Receiving
-------------------------------------------------------------------------------
local function Remember(peer, tag)
    live[peer.key], greeted[peer.key] = peer, true
    if tag then ns.DB().tags[tag] = true end
    if peer.kind == "WHISPER" then ns.DB().chars[peer.to] = true end
end

local function TakeMember(m, from)
    local result = ns.MergeMember(m)
    if result == "removed" then
        live, greeted = {}, {}
        ns.Say("You were taken off the trio. Your own hours are kept.")
    elseif result == "new" then
        joining = nil
        SendAll("R", ns.PackMember(ns.DB().members[m.id]), from)
    end
    return result
end

local function TakeLock(l, from)
    if not ns.MergeLock(l) then return end
    SendAll("L", ns.PackLock(l), from)
    if l.len == 0 then
        ns.Say(l.by .. " unlocked the planned time.")
    elseif l.slot + l.len > ns.NowSlot() then
        ns.Say(l.by .. " locked in " .. ns.When(l.slot, l.len) .. ".")
    end
end

local function TakePlan(p, from)
    if ns.MergePlan(p) then SendAll(p.off and "X" or "P", ns.PackPlan(p), from) end
end

local function TakeOldCancel(p, from)
    p = ns.MergeOldCancel(p)
    if p then SendAll("X", ns.PackPlan(p), from) end
end

local function TakeReply(rest, from)
    local id, key, a = ns.UnpackReply(rest)
    local p = id and ns.MergeReply(id, key, a)
    if p then SendAll("A", ns.PackReply(id, p), from) end
end

local function Receive(peer, text, tag)
    local op, gid, rest = text:match("^(%u)~(%w+)~?(.*)$")
    if not op then return end
    if op == "I" then
        if gid == ns.DB().gid then return end
        return AskToJoin(ns.CleanName(rest), gid, function()
            Join(gid)
            Remember(peer, tag)
            Hello(peer)
        end)
    end
    if gid ~= ns.DB().gid then return end
    if op == "F" then
        if joining ~= gid then return end
        joining, live = nil, {}
        ns.StartNewTrio()
        ns.Say("That trio already has three players.")
        return ns.Refresh()
    end
    Remember(peer, tag)
    if op == "H" then
        if Answer(peer, rest) then Send(peer, "Q", Digest()) end
    elseif op == "Q" then
        Answer(peer, rest)
    elseif op == "R" then
        local m = ns.UnpackMember(rest)
        if m and TakeMember(m, peer.key) == "full" then
            live[peer.key] = nil
            Send(peer, "F")
        end
    elseif op == "L" then
        local l = ns.UnpackLock(rest)
        if l then TakeLock(l, peer.key) end
    elseif op == "P" or op == "X" then
        local p = ns.UnpackPlan(rest)
        if p and p.off and op == "P" then TakeOldCancel(p, peer.key) elseif p then TakePlan(p, peer.key) end
    elseif op == "A" then
        TakeReply(rest, peer.key)
    elseif op == "D" then
        -- Always answered, also when nothing differs: after a /reload the other side
        -- only sends its changes to players it has heard from.
        AnswerPlans(peer, rest)
        Send(peer, "E", PlanDigest())
    elseif op == "E" then
        AnswerPlans(peer, rest)
    end
    ns.Refresh()
end

-------------------------------------------------------------------------------
-- Finding the others when they come online
-------------------------------------------------------------------------------
-- Battle.net friends who are in this game right now.
function ns.BNetFriends()
    local list = {}
    if not (C_BattleNet and C_BattleNet.GetFriendAccountInfo and BNGetNumFriends) then return list end
    for i = 1, ns.Try(BNGetNumFriends) or 0 do
        local acc = ns.Try(C_BattleNet.GetFriendAccountInfo, i)
        local n = acc and ns.Try(C_BattleNet.GetFriendNumGameAccounts, i) or 0
        for j = 1, n do
            local g = ns.Try(C_BattleNet.GetFriendGameAccountInfo, i, j)
            if g and g.isOnline and g.gameAccountID and g.wowProjectID == WOW_PROJECT_ID and g.characterName then
                list[#list + 1] = { id = g.gameAccountID, tag = acc.battleTag, name = g.characterName }
            end
        end
    end
    return list
end

local function Greet(peer)
    if greeted[peer.key] then return end
    greeted[peer.key] = true
    Hello(peer)
end

local function ShortName(name) return ns.Try(Ambiguate, name, "none") or name end

local partySize = 0
local function Discover()
    local db = ns.DB()
    local size = IsInGroup and IsInGroup(LE_PARTY_CATEGORY_HOME or 1) and GetNumGroupMembers() or 0
    if size == 0 then live["PARTY:"] = nil end
    if size > partySize then greeted["PARTY:"] = nil end
    partySize = size
    if #ns.Members() < 2 and joining == nil then return end

    local online = {}
    for _, f in ipairs(ns.BNetFriends()) do
        local peer = Peer("BN", f.id)
        online[peer.key] = true
        if f.tag and db.tags[f.tag] then Greet(peer) end
    end
    for key, peer in pairs(live) do
        if peer.kind == "BN" and not online[key] then live[key] = nil end
    end
    for key in pairs(greeted) do
        if key:sub(1, 3) == "BN:" and not online[key] then greeted[key] = nil end
    end

    local known = {}
    for name in pairs(db.chars) do known[ShortName(name)] = name end
    for i = 1, C_FriendList and ns.Try(C_FriendList.GetNumFriends) or 0 do
        local f = ns.Try(C_FriendList.GetFriendInfoByIndex, i)
        local name = f and f.name and known[ShortName(f.name)]
        if name then
            local peer = Peer("WHISPER", name)
            if f.connected then
                Greet(peer)
            else
                live[peer.key], greeted[peer.key] = nil, nil
            end
        end
    end
    if size > 1 then Greet(Peer("PARTY")) end
end

local waiting
local function DiscoverSoon(delay)
    if waiting then return end
    waiting = true
    C_Timer.After(delay, function()
        waiting = nil
        Discover()
    end)
end

-------------------------------------------------------------------------------
-- The code for Discord: everyone's hours in one line of text
-------------------------------------------------------------------------------
function ns.Code()
    local db = ns.DB()
    local parts = { db.gid, db.lock and ns.PackLock(db.lock) or "none" }
    for _, m in pairs(db.members) do parts[#parts + 1] = ns.PackMember(m) end
    for _, p in ipairs(ns.AllPlans()) do
        parts[#parts + 1] = (p.off and "X;" or "P;") .. ns.PackPlan(p)
        for _, m in ipairs(ns.Members()) do
            if p.replies[m.id] and not p.off then parts[#parts + 1] = "A;" .. ns.PackReply(m.id, p) end
        end
    end
    local body = table.concat(parts, "!")
    return "TRIO1!" .. body .. "!" .. Checksum(body)
end

function ns.ReadCode(text)
    local body, sum = text:gsub("[%s`]", ""):match("TRIO1!(.+)!(%d+)$")
    if not body or Checksum(body) ~= tonumber(sum) then
        return ns.Say("That code isn't complete. Copy the whole line and try again.")
    end
    local parts = {}
    for p in body:gmatch("[^!]+") do parts[#parts + 1] = p end
    local gid, lock, members, others = parts[1], ns.UnpackLock(parts[2]), {}, 0
    local mine = false
    for i = 3, #parts do
        local m = ns.UnpackMember(parts[i])
        if m then
            members[#members + 1] = m
            if m.id == ns.DB().id then mine = true elseif not m.gone then others = others + 1 end
        end
    end
    local function Take()
        local removed
        for _, m in ipairs(members) do
            local result = TakeMember(m)
            if result == "full" then ns.Say("There's no room for " .. m.name .. ". A trio is three players.") end
            if result == "removed" then removed = true break end
        end
        joining = nil
        if lock and not removed then TakeLock(lock) end
        for i = 3, removed and 0 or #parts do
            local kind, rest = parts[i]:match("^([PXA]);(.+)$")
            if kind == "A" then
                TakeReply(rest)
            elseif kind then
                local p = ns.UnpackPlan(rest)
                if p and p.off == (kind == "X" or nil) then TakePlan(p) end
            end
        end
        if not removed then ns.Say("Got everyone's hours from the code.") end
        DiscoverSoon(1)
        ns.Refresh()
    end
    if gid == ns.DB().gid then return Take() end
    if not mine and others >= 3 then return ns.Say("That trio already has three players.") end
    local from = members[1]
    for _, m in ipairs(members) do if not m.gone and m.id ~= ns.DB().id then from = m end end
    if not from then return ns.Say("There's nobody in that code.") end
    asked[gid] = nil
    AskToJoin(from.name, gid, function()
        Join(gid)
        Take()
    end)
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local pending
function ns.Changed(what, p)
    if what == "lock" then
        SendAll("L", ns.PackLock(ns.DB().lock))
    elseif what == "plan" then
        SendAll(p.off and "X" or "P", ns.PackPlan(p))
        local old = p.off and ns.OldCancel(p)
        if old then SendAll("P", old) end
    elseif what == "reply" then
        SendAll("A", ns.PackReply(ns.DB().id, p))
    elseif what == "me" then
        -- Wait until you've stopped clicking.
        pending = (pending or 0) + 1
        local mine = pending
        C_Timer.After(2, function()
            if pending == mine then SendAll("R", ns.PackMember(ns.Me())) end
        end)
    else
        SendAll("R", ns.PackMember(ns.DB().members[what]))
    end
    ns.Refresh()
end

-- Keeps the last few actions the game blocked TrioTime from, in the saved file:
-- the game itself only shows a pop-up.
local function NoteBlocked(event, addon, action)
    if addon ~= "TrioTime" then return end
    local list = ns.DB().blocked or {}
    ns.DB().blocked = list
    list[#list + 1] = date("%m-%d %H:%M:%S") .. " " .. event .. " " .. tostring(action)
        .. (InCombatLockdown() and " in combat" or "")
    if #list > 10 then table.remove(list, 1) end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(_, event, prefix, text, channel, sender)
    if event == "PLAYER_LOGIN" then
        ns.Load()
        ns.Try(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
        for _, e in ipairs({ "CHAT_MSG_ADDON", "BN_CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "FRIENDLIST_UPDATE",
            "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_ACCOUNT_OFFLINE",
            "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED" }) do
            pcall(f.RegisterEvent, f, e)
        end
        if C_FriendList then ns.Try(C_FriendList.ShowFriends) end
        ns.UpdateMinimap()
        DiscoverSoon(8)
        C_Timer.After(8, ns.StartReminders)
        if ns.fresh then ns.Say("Type /trio to mark the hours you're free and add your buddies.") end
    elseif event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then
        NoteBlocked(event, prefix, text)
    elseif event == "CHAT_MSG_ADDON" or event == "BN_CHAT_MSG_ADDON" then
        if Secret(prefix) or Secret(text) or Secret(sender) or prefix ~= PREFIX then return end
        if event == "BN_CHAT_MSG_ADDON" then
            local tag
            for _, friend in ipairs(ns.BNetFriends()) do if friend.id == sender then tag = friend.tag end end
            Receive(Peer("BN", sender), text, tag)
        elseif channel == "PARTY" then
            local me = UnitName("player")
            if sender == me or ShortName(sender) == me then return end
            Receive(Peer("PARTY"), text)
        elseif channel == "WHISPER" then
            Receive(Peer("WHISPER", sender), text)
        end
    else
        DiscoverSoon(3)
    end
end)
