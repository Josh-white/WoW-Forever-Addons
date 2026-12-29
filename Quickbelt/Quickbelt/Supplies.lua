-- The travel and supplies menu: ways to get around, and the food, water, potions
-- and bandages in this character's bags, best first.
local _, ns = ...

local HEARTHSTONE = 6948
local CONSUMABLE, POTION, FOOD_AND_DRINK, BANDAGE = 0, 1, 5, 7 -- item class and subclasses
local MISC, MOUNT = 15, 5
local DRINK_SPELL = 430
local RIDING = 762 -- skill line
local APPRENTICE, JOURNEYMAN = 33388, 33391 -- riding spells
local PER_ROW = 6

-- Teleports first, then portals, then the other classes' own ways home.
local TRAVEL = { 3561, 3562, 3565, 3563, 3567, 3566, 10059, 11416, 11419, 11417, 11418, 11420, 18960, 556, 698 }

-- { travel, mounts, food, water, potions, bandages }: item ids, best first.
local function Scan()
    local kinds = { hearth = {}, mount = {}, food = {}, water = {}, potion = {}, bandage = {} }
    local seen, need = {}, {}
    local drink = ns.Try(C_Spell.GetSpellName, DRINK_SPELL)
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local id = C_Container.GetContainerItemID(bag, slot)
            if id and not seen[id] then
                seen[id] = true
                local _, _, _, _, _, class, sub = C_Item.GetItemInfoInstant(id)
                local kind
                if id == HEARTHSTONE then kind = "hearth"
                elseif class == MISC and sub == MOUNT then kind = "mount"
                elseif class == CONSUMABLE and sub == POTION then kind = "potion"
                elseif class == CONSUMABLE and sub == BANDAGE then kind = "bandage"
                elseif class == CONSUMABLE and sub == FOOD_AND_DRINK then
                    local use = C_Item.GetItemSpell(id)
                    kind = use and (use == drink and "water" or "food")
                end
                if kind then
                    need[id] = select(5, C_Item.GetItemInfo(id)) or 0
                    if need[id] <= UnitLevel("player") then table.insert(kinds[kind], id) end
                end
            end
        end
    end
    for _, list in pairs(kinds) do
        table.sort(list, function(a, b)
            if need[a] ~= need[b] then return need[a] > need[b] end
            return a > b
        end)
    end
    return kinds
end

-- The journal lists the whole account's mounts, and the game calls each of them a
-- known spell on every character. So riding decides: nobody without the skill
-- gets any, and each mount may ask for more ("Requires Journeyman Riding skill").
local function CanRide()
    if ns.Known(APPRENTICE) or ns.Known(JOURNEYMAN) then return true end
    local info = ns.Try(C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID, RIDING)
    return type(info) == "table" and (info.rank or 0) > 0
end

local function Names(text, spell)
    local name = ns.Try(C_Spell.GetSpellName, spell)
    return type(text) == "string" and name and text:find(name, 1, true) ~= nil
end

local function CanRideThis(id, spell)
    -- The reason the game gives now. It can be another one, such as swimming, so
    -- the mount's own text is read as well.
    local ok, usable, why = pcall(C_MountJournal.GetMountUsabilityByID, id, false)
    if ok and not usable and (Names(why, APPRENTICE) or Names(why, JOURNEYMAN)) then return false end
    if ns.Known(JOURNEYMAN) then return true end
    local tip = ns.Try(C_TooltipInfo and C_TooltipInfo.GetMountBySpellID, spell)
    for _, line in ipairs(type(tip) == "table" and tip.lines or {}) do
        if Names(line.leftText, JOURNEYMAN) then return false end
    end
    return true
end

-- Mounts from the journal, favorites first.
local function Mounts()
    local list = {}
    local journal = C_MountJournal
    for _, id in ipairs(ns.Try(journal and journal.GetMountIDs) or {}) do
        local name, spell, _, _, _, _, favorite, _, _, hide, collected = journal.GetMountInfoByID(id)
        if collected and not hide and spell and CanRideThis(id, spell) then
            list[#list + 1] = { name = ns.Try(C_Spell.GetSpellName, spell) or name, spell = spell, favorite = favorite }
        end
    end
    table.sort(list, function(a, b)
        if a.favorite ~= b.favorite then return a.favorite and true or false end
        return a.name < b.name
    end)
    return list
end

function ns.content.supplies(all)
    local bags, rows = Scan(), {}
    local function Row(label, ids)
        local list = {}
        for _, id in ipairs(ids) do
            if #list < PER_ROW then ns.Entry(list, "item", id, all) end
        end
        if #list > 0 then rows[#rows + 1] = { label, list } end
    end

    local travel = {}
    for _, id in ipairs(bags.hearth) do ns.Entry(travel, "item", id, all) end
    for _, id in ipairs(TRAVEL) do
        if ns.Known(id) then ns.Entry(travel, "spell", id, all) end
    end
    if #travel > 0 then rows[1] = { "Travel", travel } end

    local mounts, rides = {}, CanRide()
    for _, m in ipairs(rides and Mounts() or {}) do
        -- Mounts aren't in the spellbook, so they only cast by name.
        if #mounts < PER_ROW then ns.Entry(mounts, "spell", m.spell, all, { cast = m.name }) end
    end
    for _, id in ipairs(bags.mount) do
        if rides and #mounts < PER_ROW then ns.Entry(mounts, "item", id, all) end
    end
    if #mounts > 0 then rows[#rows + 1] = { "Mounts", mounts } end

    Row("Food", bags.food)
    Row("Water", bags.water)
    Row("Potions", bags.potion)
    Row("Bandages", bags.bandage)
    return rows
end
