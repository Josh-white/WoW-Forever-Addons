-- The camp setup key. Each press does the next step: put down a campfire, place
-- one camp item (the game allows one an hour), then use the sleeping bag.
-- Steps on cooldown or not in the bags are passed over. Pressing again without
-- placing something skips it, for sitting down at someone else's fire.
local _, ns = ...

local CAMPFIRES = 3    -- the first entries of ns.CAMP are the campfire kits
local FORGET = 30      -- seconds until a skipped step is offered again
local lastID, lastAt
local skipped = {}

local function Left(id)
    local start, duration = C_Item.GetItemCooldown(id)
    if not start or (duration or 0) <= 2 then return 0 end -- 2: the global cooldown
    return math.max(0, start + duration - GetTime())
end

local function Have(id) return C_Item.GetItemCount(id) > 0 end

-- The camp items in the bags, best tier first.
function ns.CampObjects()
    local list = {}
    for i = #ns.CAMP, CAMPFIRES + 1, -1 do
        if Have(ns.CAMP[i][1]) then list[#list + 1] = ns.CAMP[i][1] end
    end
    return list
end

local function Steps()
    local steps, objects, pick = {}, ns.CampObjects(), ns.Char().campPick
    for i = CAMPFIRES, 1, -1 do
        if Have(ns.CAMP[i][1]) then steps[1] = ns.CAMP[i][1] break end
    end
    local object = pick and Have(pick) and pick or objects[1]
    if object then steps[#steps + 1] = object end
    if Have(ns.SLEEPING_BAG) then steps[#steps + 1] = ns.SLEEPING_BAG end
    return steps, object
end

local function Tell(msg)
    if UIErrorsFrame then UIErrorsFrame:AddMessage(msg, ns.Accent()) else ns.Say(msg) end
end

local function PreClick(self)
    if InCombatLockdown() then return Tell("Camp setup works after combat.") end
    self:SetAttribute("type", nil)
    if UnitCastingInfo("player") or UnitChannelInfo("player") then return end -- don't interrupt a step

    local now = GetTime()
    if lastID and now - lastAt < FORGET and Left(lastID) == 0 then skipped[lastID] = now end
    lastID = nil

    local steps, object = Steps()
    if #steps == 0 then return Tell("No campfire kit, camp item or sleeping bag in your bags.") end
    for _, id in ipairs(steps) do
        if Left(id) == 0 and not (skipped[id] and now - skipped[id] < FORGET) then
            lastID, lastAt = id, now
            self:SetAttribute("type", "item")
            self:SetAttribute("item", "item:" .. id)
            return Tell(ns.ItemName(id) .. (id ~= ns.SLEEPING_BAG and ": click where you want it" or ""))
        end
    end

    wipe(skipped)
    local wait = object and Left(object) or 0
    ns.Say("that's everything. Sit by the fire for a minute to get the camp's buffs."
        .. (wait > 0 and (" You can place a camp item again in %d min."):format(math.ceil(wait / 60)) or ""))
end

local b = CreateFrame("Button", "QuickbeltSetup", UIParent, "SecureActionButtonTemplate")
b:RegisterForClicks("AnyUp")
b:SetAttribute("useOnKeyDown", false)
b:SetScript("PreClick", PreClick)

-------------------------------------------------------------------------------
-- When the next camp item can be placed. Kept per character in server time, so
-- it carries on through a reload or a night logged out.
-------------------------------------------------------------------------------
local timerFor

-- Seconds until this character can place a camp item again, or nil.
function ns.CampWait()
    local char = ns.Char()
    local left = char and char.campReady and char.campReady - GetServerTime()
    return left and left > 0 and left or nil
end

function ns.CampWaitText()
    local left = ns.CampWait()
    return left and ("Next camp item in %d min"):format(math.ceil(left / 60))
end

local function Ready(at)
    local char = ns.Char()
    if timerFor ~= at then return end -- a newer one is running
    timerFor = nil
    if char.campReady ~= at then return end
    char.campReady = nil
    if not ns.Account().noCampReady then ns.Say("you can place a camp item again.") end
end

local function Watch()
    local char = ns.Char()
    if not char or InCombatLockdown() then return end
    local longest = 0
    for i = CAMPFIRES + 1, #ns.CAMP do longest = math.max(longest, Left(ns.CAMP[i][1])) end
    local now = GetServerTime()
    if longest > 60 then
        local at = math.floor(now + longest + 0.5)
        -- The same cooldown read twice can differ by a second.
        if not char.campReady or math.abs(char.campReady - at) > 5 then char.campReady = at end
    end
    local at = char.campReady
    if not at then return end
    if at <= now then
        if timerFor ~= at then char.campReady = nil end -- ran out while logged out
    elseif timerFor ~= at then
        timerFor = at
        C_Timer.After(at - now + 1, function() Ready(at) end)
    end
end

local w = CreateFrame("Frame")
w:SetScript("OnEvent", Watch)
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_COOLDOWN", "PLAYER_REGEN_ENABLED" }) do
    pcall(w.RegisterEvent, w, e)
end
ns.WatchCamp = Watch
