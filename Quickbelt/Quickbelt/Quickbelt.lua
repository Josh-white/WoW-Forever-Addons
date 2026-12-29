-- Quickbelt: menus of the things the logged-in character can do.
--
-- This file knows the camp items a character can make, and fills EllesmereUI
-- Quickdraw's campfire menu with them while Quickdraw is on. Menus.lua draws
-- Quickbelt's own menus, which take over when Quickdraw is off.
--
-- Quickdraw menus belong to the EllesmereUI profile, which characters share, and
-- Quickdraw never hides items a character can't make. So this rewrites the
-- campfire menu's entries for whoever is logged in. Quickdraw still draws the
-- menu, owns its key and fires it; none of its files are touched.

local _, ns = ...
local SLEEPING_BAG = 211527

-- item, recipe spell, profession skill line, name, faction (nil = both).
-- In menu order: campfires, then the starter camp items, then the later ones.
local CAMP = {
    { 279981, 1229737, 185, "Basic Campfire Kit", basic = true },
    { 279961, 1283400, 185, "Journeyman Campfire Kit" },
    { 279974, 1291341, 185, "Expert Campfire Kit" },

    { 279956, 1230564, 171, "Mana Well" },
    { 279944, 1230171, 164, "Sharpening Wheel" },
    { 279976, 1230643, 333, "Enchanted Lute" },
    { 279950, 1230656, 202, "Reagent Bot" },
    { 279962, 1229705, 182, "Incense Candle" },
    { 279978, 1229432, 165, "Camp Tent" },
    { 279960, 1230161, 186, "Lodestone" },
    { 279979, 1229517, 393, "Camp Chair" },
    { 279972, 1229504, 197, "Faction Banner", faction = "Horde" },
    { 279973, 1263425, 197, "Faction Banner", faction = "Alliance" },
    { 279968, 1230117, 129, "First Aid Kit" },
    { 279967, 1229745, 356, "Fish Bowl" },

    { 279970, 1263005, 171, "Fermenter" },
    { 279988, 1263041, 164, "Anvil" },
    { 279985, 1263056, 333, "Arcane Salvager" },
    { 279949, 1263034, 202, "Repair Bot" },
    { 279964, 1262980, 182, "Greenhouse" },
    { 279941, 1263031, 165, "Tanning Rack" },
    { 279948, 1262975, 186, "Rock Garden" },
    { 279969, 1262985, 393, "Field Guide" },
    { 279943, 1263032, 197, "Spinning Wheel" },
    { 279957, 1262978, 185, "Cookie's Feast" },
    { 279940, 1262996, 129, "Toxin Study" },
    { 279965, 1262990, 356, "Fishing Rack" },

    { 279990, 1263078, 171, "Alchemy Laboratory" },
    { 279955, 1263073, 164, "Master Forge" },
    { 279987, 1263082, 333, "Arcane Forge" },
    { 279989, 1263083, 202, "Anarchist's Workbench" },
    { 279947, 1263070, 182, "Seed Hybridizer" },
    { 279945, 1263079, 165, "Sewing Machine" },
    { 279952, 1263071, 186, "Molten Foundry" },
    { 279938, 1262982, 393, "Trapper's Workbench" },
    { 279959, 1263080, 197, "Loom" },
    { 279982, 1263067, 185, "Iron Oven" },
    { 279951, 1263001, 129, "Plague Doctor's Laboratory" },
    { 279966, 1262998, 356, "Fishing Hut" },
}

local NAME = { [SLEEPING_BAG] = "Cozy Sleeping Bag" }
for _, c in ipairs(CAMP) do NAME[c[1]] = c[4] end

local account, char          -- saved: account-wide, this character
local lastPalette, lastKeys  -- the menu as this add-on last left it
local wrote                  -- lastKeys as one string
local pending, waitCombat

local function Say(msg) print("|cffd9a05bQuickbelt|r: " .. msg) end

local function ItemName(id)
    return (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or NAME[id]
end

-------------------------------------------------------------------------------
-- What this character can make
-------------------------------------------------------------------------------
local function Try(f, ...)
    if not f then return nil end
    local ok, v = pcall(f, ...)
    if ok then return v end
end

local function Professions()
    local lines = {}
    if not GetProfessions then return lines end
    local p = { GetProfessions() }
    for i = 1, 6 do
        if p[i] then
            local line = select(7, GetProfessionInfo(p[i]))
            if line then lines[line] = true end
        end
    end
    return lines
end

local function RecipeLearned(recipe, line)
    local spells = Try(C_TradeSkillUI and C_TradeSkillUI.GetProfessionSpells, line)
    if type(spells) == "table" then
        for _, id in ipairs(spells) do if id == recipe then return true end end
    end
    if Try(IsPlayerSpell, recipe) == true then return true end
    if Try(C_SpellBook and C_SpellBook.IsSpellKnown, recipe) == true then return true end
    local info = Try(C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo, recipe)
    return type(info) == "table" and info.learned == true
end

local canMake -- the last answer, until something but the bags changes
local function CanMake()
    if canMake then return canMake end
    local lines, faction, can = Professions(), UnitFactionGroup("player"), {}
    for _, c in ipairs(CAMP) do
        local id, recipe, line = c[1], c[2], c[3]
        if lines[line] and (not c.faction or c.faction == faction) then
            -- The client can be slow to answer for a profession that hasn't been
            -- opened yet, so a yes is remembered while the profession is kept.
            if c.basic or char.learned[recipe] or RecipeLearned(recipe, line) then
                char.learned[recipe] = true
                can[id] = true
            end
        end
    end
    canMake = can
    return can
end

-------------------------------------------------------------------------------
-- The Quickdraw menu
-------------------------------------------------------------------------------
local function Profile()
    local db = _G._EQD_AceDB
    local p = db and db.profile
    if p and p.enabled and type(p.palettes) == "table" then return p end
end

local function CampID(slot)
    return slot.kind == "item" and NAME[slot.id] and slot.id or nil
end

-- The menu to fill: the one filled before, else one with "camp" in its name,
-- else one already holding two or more camp items.
local function FindPalette(p)
    local named, holds
    for i = 1, p.paletteCount or 1 do
        local pal = p.palettes[i]
        if type(pal) == "table" and type(pal.slots) == "table" then
            if pal.quickbelt then return pal end
            if not named and type(pal.name) == "string" and pal.name:lower():find("camp", 1, true) then
                named = pal
            end
            local n = 0
            for _, s in pairs(pal.slots) do if CampID(s) then n = n + 1 end end
            if not holds and n >= 2 then holds = pal end
        end
    end
    return named or holds
end

local function Key(slot)
    local id = CampID(slot)
    if id then return id end
    return table.concat({ tostring(slot.kind), tostring(slot.id or slot.key or slot.token
        or slot.palette or slot.index or slot.name or slot.macrotext), tostring(slot.extra) }, ":")
end

local function Read(pal)
    local keys, default = {}, nil
    for _, s in ipairs(pal.slots) do
        keys[#keys + 1] = Key(s)
        if s.isDefault then default = Key(s) end
    end
    return keys, default
end

local function Sig(keys, default)
    local t = {}
    for i, k in ipairs(keys) do t[i] = tostring(k) end
    return table.concat(t, ",") .. "|" .. tostring(default)
end

-- The menu changed since we wrote it, so the player edited it on Quickdraw's own page.
-- Keep that for this character: removed stays removed, added stays, and so do
-- the order and the default action.
local function LearnEdits(pal, can)
    if pal ~= lastPalette then return end
    local keys, default = Read(pal)
    if Sig(keys, default) == wrote then return end
    local now, before = {}, {}
    for _, k in ipairs(keys) do now[k] = true end
    for _, k in ipairs(lastKeys) do before[k] = true end
    for id in pairs(NAME) do
        if before[id] and not now[id] then
            char.hidden[id], char.pinned[id] = true, nil
        elseif now[id] and not before[id] then
            char.hidden[id] = nil
            if id ~= SLEEPING_BAG and not can[id] then char.pinned[id] = true end
        end
    end
    char.order, char.default = keys, default or false
    lastKeys, wrote = keys, Sig(keys, default)
end

-- all: also the ones taken off the menu, for the settings window.
local function Wanted(can, all)
    local list = {}
    local function Add(id, ok)
        if (ok or char.pinned[id]) and (all or not char.hidden[id]) then list[#list + 1] = id end
    end
    Add(SLEEPING_BAG, true)
    for _, c in ipairs(CAMP) do Add(c[1], can[c[1]]) end
    return list
end

local function Copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

local function Build(pal, can)
    local have, extras = {}, {}
    for _, s in ipairs(pal.slots) do
        local id = CampID(s)
        if id then
            have[id] = have[id] or s
            -- Labels typed on an entry survive it leaving the menu.
            local keep = Copy(s)
            keep.isDefault = nil
            account.slots[id] = keep
        else
            extras[#extras + 1] = s
        end
    end

    local list = {}
    for _, id in ipairs(Wanted(can)) do
        local s = have[id] or (account.slots[id] and Copy(account.slots[id]))
            or { kind = "item", id = id, name = NAME[id] }
        list[#list + 1] = s
    end
    for _, s in ipairs(extras) do list[#list + 1] = s end

    local rank = {}
    for i, k in ipairs(char.order or {}) do rank[k] = rank[k] or i end
    local at = {}
    for i, s in ipairs(list) do at[s] = rank[Key(s)] or (1000 + i) end
    table.sort(list, function(a, b) return at[a] < at[b] end)

    if char.default ~= nil then
        for _, s in ipairs(list) do s.isDefault = (Key(s) == char.default) or nil end
    end
    return list
end

local function Names(ids)
    local t = {}
    for i, id in ipairs(ids) do t[i] = ItemName(id) end
    return table.concat(t, ", ")
end

-- Say so when the character learns something new, and once at the start.
local function Announce(can)
    local new = {}
    for _, c in ipairs(CAMP) do
        if can[c[1]] and not char.announced[c[1]] then
            char.announced[c[1]] = true
            new[#new + 1] = c[1]
        end
    end
    if #new > 0 and not account.quiet then
        Say((char.started and "added to your campfire menu: " or "your campfire menu now has: ") .. Names(new))
    end
    char.started = true
end

local function SyncMenus()
    if not char then return end
    -- Quickdraw can't take new entries in combat.
    if InCombatLockdown() then waitCombat = true return end
    waitCombat = nil
    local p = Profile()
    ns.Refresh(p ~= nil)
    if not p then return Announce(CanMake()) end
    local pal = FindPalette(p)
    if not pal then
        if not char.toldNoMenu then
            char.toldNoMenu = true
            Say("no campfire menu in this Quickdraw profile yet. Type /qb add to make one.")
        end
        return
    end

    local can = CanMake()
    LearnEdits(pal, can)
    local oldKeys, oldDefault = Read(pal)
    local list = Build(pal, can)
    local max = 20 -- Quickdraw's own limit per menu
    for i = #list, max + 1, -1 do list[i] = nil end

    pal.quickbelt = true
    local before = Sig(oldKeys, oldDefault)
    pal.slots = list
    local keys, default = Read(pal)
    lastPalette, lastKeys, wrote = pal, keys, Sig(keys, default)
    if wrote ~= before and _G._EQD_Apply then _G._EQD_Apply() end

    Announce(can)
end

local function Sync()
    SyncMenus()
    if char then ns.OnSync() end
end

local function Request(delay, bagsOnly)
    if not bagsOnly then canMake = nil end
    if pending then return end
    pending = true
    C_Timer.After(delay or 1, function()
        pending = nil
        Sync()
    end)
end

-------------------------------------------------------------------------------
-- /qb
-------------------------------------------------------------------------------
local function AddMenu()
    local p = Profile()
    if not p then return Say("turn Quickdraw on in EllesmereUI first.") end
    if FindPalette(p) then return Say("this profile already has a campfire menu.") end
    local n = (p.paletteCount or 1) + 1
    if n > 16 then return Say("Quickdraw is at its limit of 16 menus.") end
    p.palettes[n] = { name = "Campfire", slots = {}, quickbelt = true,
        appearance = { toggleMode = (p.confirmKey or "") ~= "" } }
    p.paletteCount = n
    Sync()
    Say("made Action Menu " .. n .. ", \"Campfire\". Give it a key in EllesmereUI > Quickdraw.")
end

local function Status()
    local p = Profile()
    if p then
        local pal = FindPalette(p)
        Say("Quickdraw is on, so it draws the campfire menu" .. (pal and " (\"" .. tostring(pal.name) .. "\")"
            or ", but this profile has none. /qb add makes one") .. ". Switch Quickdraw off to use Quickbelt's own menus.")
    else
        Say("your menus:")
        for _, m in ipairs(ns.KEYED) do print("   " .. m.title .. ": " .. (ns.KeyFor(m.id) or "no key")) end
    end
    print("  Camp items on " .. UnitName("player") .. ":")
    for _, id in ipairs(Wanted(CanMake())) do
        local n = C_Item.GetItemCount(id)
        print("   " .. ItemName(id) .. (n > 0 and "" or "  |cff999999(none in your bags)|r"))
    end
    if next(char.hidden) then print("  You've taken some things off on this character. /qb reset brings them back.") end
end

local HELP = "/qb opens the settings. /qb list shows your menus and camp items. /qb button shows or hides the minimap button. /qb key camp ALT-2 sets a key (camp, professions, class, supplies or setup; "
    .. "'none' clears it). /qb reset undoes your changes on this character. /qb add makes a campfire menu in Quickdraw."

function ns.Reset()
    char.hidden, char.pinned, char.order, char.default = {}, {}, nil, false
    lastPalette = nil
    Sync()
end

SLASH_QUICKBELT1, SLASH_QUICKBELT2 = "/qb", "/quickbelt"
SlashCmdList.QUICKBELT = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if not char then return end
    local menu, key = msg:match("^key%s+(%S+)%s+(%S+)$")
    if msg == "" then return ns.ToggleSettings() end
    if InCombatLockdown() then return Say("try again after combat.") end
    if menu then
        if not ns.SetKey(menu, key:upper()) then return Say(HELP) end
        Sync()
        Say(menu .. " menu: " .. (ns.KeyFor(menu) or "no key") .. ".")
    elseif msg == "add" then
        AddMenu()
    elseif msg == "reset" then
        ns.Reset()
        Say("this character's menus are back to everything it can use.")
    elseif msg == "button" then
        account.noButton = not account.noButton or nil
        ns.UpdateMinimap()
        Say("minimap button " .. (account.noButton and "hidden." or "shown."))
    elseif msg == "list" then
        Sync()
        Status()
    else
        Say(HELP)
    end
end

-- For Menus.lua and Settings.lua
function ns.CampItems(all) return Wanted(CanMake(), all) end
ns.CanMake = CanMake
ns.CAMP, ns.SLEEPING_BAG = CAMP, SLEEPING_BAG
function ns.IsBag(id) return id == SLEEPING_BAG end
function ns.QuickdrawOn() return Profile() ~= nil end
function ns.ItemName(id) return ItemName(id) end
function ns.Char() return char end
function ns.Account() return account end
function ns.Sync() Sync() end
ns.Say, ns.Try = Say, Try

-- What sits on the hotbars, kept in the saved file: the game doesn't write bar
-- contents to disk itself, so this is what makes them readable outside it.
-- Copied while playing: by the time the game logs out the slots read empty.
local savingBars
local function SaveBars()
    savingBars = nil
    if not (char and GetActionInfo) or InCombatLockdown() then return end
    local bars = {}
    for slot = 1, 180 do
        local kind, id = GetActionInfo(slot)
        if kind then
            local name
            if kind == "spell" then name = Try(C_Spell and C_Spell.GetSpellName, id)
            elseif kind == "item" then name = ItemName(id)
            elseif kind == "macro" then name = Try(GetActionText, slot) end
            bars[slot] = kind .. ":" .. tostring(id) .. " " .. tostring(name or "")
        end
    end
    if next(bars) then char.bars = bars end
end
local function QueueBars()
    if savingBars then return end
    savingBars = true
    C_Timer.After(3, SaveBars)
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_LOGIN" then
        QuickbeltDB = QuickbeltDB or {}
        QuickbeltCharDB = QuickbeltCharDB or {}
        account, char = QuickbeltDB, QuickbeltCharDB
        account.slots = account.slots or {}
        for _, k in ipairs({ "learned", "hidden", "pinned", "announced" }) do char[k] = char[k] or {} end
        for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "SKILL_LINES_CHANGED",
            "NEW_RECIPE_LEARNED", "TRADE_SKILL_LIST_UPDATE", "PLAYER_REGEN_ENABLED", "ACTIONBAR_SLOT_CHANGED",
            "BAG_UPDATE_DELAYED", "UNIT_PET" }) do
            pcall(f.RegisterEvent, f, e)
        end
        -- Runs after Quickdraw's own refresh: a profile switch, or an edit on
        -- its settings page.
        if _G._EQD_Apply then
            hooksecurefunc("_EQD_Apply", function() Request(0) end)
        end
        ns.UpdateMinimap()
        Request(2)
        QueueBars()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if waitCombat then Request(0.5) end
        QueueBars()
    elseif event == "ACTIONBAR_SLOT_CHANGED" then
        QueueBars()
    elseif event == "UNIT_PET" then
        if unit == "player" and not Profile() then Request(1, true) end
    elseif event == "BAG_UPDATE_DELAYED" then
        if not Profile() then Request(0.5, true) end
    else
        Request(1)
    end
end)
