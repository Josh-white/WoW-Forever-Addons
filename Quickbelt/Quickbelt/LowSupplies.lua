-- Says when this character is running low: ammo and pet food for hunters, poisons
-- for rogues, and campfire kits and camp items for whoever can make them. Once
-- when something runs low, and again on coming into an inn or city.
local _, ns = ...

local AMMO, PET_FOOD, POISON = 200, 10, 5 -- low is below these
local AGAIN = 600 -- seconds between reminders in inns and cities
local AMMO_SLOT = INVSLOT_AMMO or 0
local CAMPFIRES = 3 -- the first entries of ns.CAMP are the campfire kits

local said, lastSaid = {}, 0
local pending, waiting

local function Bags(count)
    local total, seen = 0, {}
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local id = C_Container.GetContainerItemID(bag, slot)
            if id and not seen[id] then
                seen[id] = true
                if count(id) then total = total + C_Item.GetItemCount(id) end
            end
        end
    end
    return total
end

local function PetEats(id) return ns.Try(C_PetInfo and C_PetInfo.CanPetEatItem, id) == true end

-- What to feed the pet: the lowest food it still gets the most out of (at most
-- 5 levels below it), or else the highest there is. So the good food is kept.
function ns.PetFood()
    if not UnitExists("pet") or UnitIsDead("pet") then return nil end
    local want = (UnitLevel("pet") or 0) - 5
    local best, bestLevel
    Bags(function(id)
        if PetEats(id) then
            local level = select(4, C_Item.GetItemInfo(id)) or 0
            local better = not best
            if best and bestLevel >= want then better = level >= want and level < bestLevel
            elseif best then better = level > bestLevel end
            if better then best, bestLevel = id, level end
        end
    end)
    return best
end

-- { { key, text }, ... } of what's low now.
function ns.LowSupplies()
    local low = {}
    local function Low(key, text) low[#low + 1] = { key, text } end
    local _, class = UnitClass("player")

    if class == "HUNTER" then
        local ammo = GetInventoryItemID("player", AMMO_SLOT)
        local n = ammo and C_Item.GetItemCount(ammo)
        if n and n < AMMO then Low("ammo", n .. " " .. (ns.ItemName(ammo) or "ammo")) end
        if UnitExists("pet") and not UnitIsDead("pet") and C_PetInfo and C_PetInfo.CanPetEatItem then
            local food = Bags(PetEats)
            if food < PET_FOOD then
                Low("petfood", (food == 0 and "no" or food) .. " food for " .. (UnitName("pet") or "your pet"))
            end
        end
    elseif class == "ROGUE" and ns.Known(2842) then
        local n = 0
        for _, ranks in ipairs(ns.POISONS) do
            for _, id in ipairs(ranks) do n = n + C_Item.GetItemCount(id) end
        end
        if n < POISON then Low("poison", n == 0 and "no poisons" or n .. (n == 1 and " poison" or " poisons")) end
    end

    local can = ns.CanMake()
    local function Camp(first, last, key, text)
        local makes, have = false, 0
        for i = first, last do
            local id = ns.CAMP[i][1]
            makes = makes or can[id]
            have = have + C_Item.GetItemCount(id)
        end
        if makes and have == 0 then Low(key, text) end
    end
    Camp(1, CAMPFIRES, "campfire", "no campfire kit")
    Camp(CAMPFIRES + 1, #ns.CAMP, "camp", "no camp item")
    return low
end

local function Check()
    pending = nil
    if not ns.Char() or ns.Account().noLow then return end
    if InCombatLockdown() then waiting = true return end
    waiting = nil
    local now, new, parts, still = GetTime(), false, {}, {}
    for i, l in ipairs(ns.LowSupplies()) do
        still[l[1]] = true
        parts[i] = l[2]
        if not said[l[1]] then new = true end
    end
    said = still -- restocked things may warn again
    if #parts > 0 and (new or (IsResting() and now - lastSaid > AGAIN)) then
        lastSaid = now
        ns.Say("running low: " .. table.concat(parts, ", ") .. ".")
    end
end

function ns.CheckLow(delay)
    if pending then return end
    pending = true
    C_Timer.After(delay or 2, Check)
end

local f = CreateFrame("Frame")
f:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" and not waiting then return end
    -- After login the bags and the pet need a moment.
    ns.CheckLow(event == "PLAYER_ENTERING_WORLD" and 8 or 2)
end)
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "PLAYER_UPDATE_RESTING", "UNIT_PET",
    "PLAYER_REGEN_ENABLED" }) do
    pcall(f.RegisterEvent, f, e)
end
