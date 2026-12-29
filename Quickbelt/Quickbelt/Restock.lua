-- Clicking a camp item you've run out of opens its recipe, and says what it needs.
local _, ns = ...

local function Recipe(id)
    for _, c in ipairs(ns.CAMP) do
        if c[1] == id then return c[2], c[3] end
    end
end

-- { { id, need, have }, ... }, or nil when the game doesn't say.
local function Reagents(recipe)
    local api = C_TradeSkillUI
    local schematic = ns.Try(api and api.GetRecipeSchematic, recipe, false)
    if type(schematic) ~= "table" or not schematic.reagentSlotSchematics then return nil end
    local list = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        local id = slot.reagents and slot.reagents[1] and slot.reagents[1].itemID
        if id and slot.required ~= false then
            list[#list + 1] = { id = id, need = slot.quantityRequired or 1, have = C_Item.GetItemCount(id) }
        end
    end
    return #list > 0 and list or nil
end

-- "1 Rough Stone, 1 Copper Bar (have 0)", or nil.
function ns.Needs(id)
    local recipe = Recipe(id)
    local list = recipe and Reagents(recipe)
    if not list then return nil end
    local parts, ready = {}, true
    for i, r in ipairs(list) do
        local short = r.have < r.need
        if short then ready = false end
        parts[i] = r.need .. " " .. (ns.ItemName(r.id) or "?") .. (short and " (have " .. r.have .. ")" or "")
    end
    return table.concat(parts, ", "), ready
end

-- Selecting the recipe's own profession line first lets the window jump to it
-- at once instead of at its next refresh.
local function Select(recipe)
    local api = C_TradeSkillUI
    if api.GetProfessionChildSkillLineID and api.SetProfessionChildSkillLineID and api.GetProfessionInfoByRecipeID
        and api.GetProfessionChildSkillLineID() == 0 then
        local own = api.GetProfessionInfoByRecipeID(recipe)
        local line = own and own.parentProfessionID and own.professionID
        if line and line ~= 0 then api.SetProfessionChildSkillLineID(line) end
    end
    if api.OpenRecipe then api.OpenRecipe(recipe) end
end

function ns.Restock(id)
    local recipe, line = Recipe(id)
    if not recipe or C_Item.GetItemCount(id) > 0 then return end
    local needs, ready = ns.Needs(id)
    ns.Say("you're out of " .. ns.ItemName(id) .. "." .. (needs and " It takes " .. needs .. "."
        .. (ready and " You have everything." or "") or ""))
    if InCombatLockdown() then return end
    ns.Try(C_TradeSkillUI.OpenTradeSkill, line)
    C_Timer.After(0.3, function()
        if not InCombatLockdown() then ns.Try(Select, recipe) end
    end)
end
