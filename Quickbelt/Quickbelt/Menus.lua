-- Quickbelt's own menus. Press the key to open one at the mouse, left-click an
-- icon to use it. The same key, right-click or Escape closes it. They work in
-- combat, but what's on them only changes out of combat.
local _, ns = ...

local SIZE, PITCH = 40, 50
local MAX_BUTTONS = 40

ns.MENUS = {
    { id = "camp",        title = "Campfire",    key = "ALT-2" },
    { id = "professions", title = "Professions", key = "ALT-1" },
    { id = "class",       title = "Class",       key = "ALT-3" },
    { id = "supplies",    title = "Travel and supplies", key = "ALT-4" },
}

-- Everything with a key: the menus, and buttons that act at once.
ns.KEYED = { ns.MENUS[1], ns.MENUS[2], ns.MENUS[3], ns.MENUS[4],
    { id = "setup", title = "Camp setup", key = "ALT-5", button = "QuickbeltSetup" } }

-- Class spells by row. Several ids in one entry are ranks, lowest first.
local CLASS = {
    HUNTER = {
        { "Pet", { 883 }, { 982 }, { 136, 3111, 3661, 3662, 13542, 13543, 13544 }, { 6991 }, { 2641 },
            { 1515 }, { 1462 }, { 5149 } },
        { "Track", { 1494 }, { 19883 }, { 19884 }, { 19885 }, { 19880 }, { 19878 }, { 19882 }, { 19879 } },
        { "Aspect", { 13165, 14318, 14319, 14320, 14321, 14322, 25296 }, { 13163 }, { 5118 }, { 13159 },
            { 13161, 1299445, 1299446, 1299447 }, { 20043, 20190 } },
        { "Trap", { 1499, 14310, 14311 }, { 13809 }, { 13795, 14302, 14303, 14304, 14305 },
            { 13813, 14316, 14317 } },
        { "Scout", { 1543 }, { 6197 }, { 1002 }, { 1513, 14326, 14327 } },
    },
    ROGUE = {
        { "Stealth", { 1784, 1785, 1786, 1787 }, { 6770, 2070, 11297 }, { 921 }, { 1725 }, { 1842 } },
        { "Escape", { 1856, 1857 }, { 2983, 8696, 11305 }, { 5277 }, { 2094 } },
        { "Tools", { 1804 }, { 2836 }, { 2842 } },
    },
    DRUID = {
        { "Forms", { 5487, 9634 }, { 768 }, { 783 }, { 1066 }, { 24858 } },
        { "Buffs", { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }, { 21849, 21850 },
            { 467, 782, 1075, 8914, 9756, 9910 }, { 16864 }, { 22812 }, { 29166 } },
        { "Care", { 8946 }, { 2893 }, { 2782 }, { 20484, 20739, 20742, 20747, 20748 } },
        { "Scout", { 5215, 6783, 9913 }, { 5225 }, { 18960 } },
    },
}

-- Racial abilities that are pressed, for every class. Unknown ones are skipped.
local RACIALS = {
    1259705, 1259686, 1259416,      -- Skyborne: Read Leyline or Skysight, Walk on Air
    20589, 1259812,                 -- Gnome: Escape Artist, Eureka!
    20594, 1259718, 20600, 20580,   -- Stoneform, Will to Survive, Perception, Shadowmeld
    20572, 33697, 33702, 7744, 20577, 20549, 20554, -- Blood Fury, Will of the Forsaken, Cannibalize, War Stomp, Berserking
}

-- Rogue poisons are items put on a weapon. Ranks lowest first.
local POISONS = {
    { 6947, 6949, 6950, 8926, 8927, 8928 },  -- Instant
    { 2892, 2893, 8984, 8985, 20844 },       -- Deadly
    { 3775, 3776 },                          -- Crippling
    { 5237, 6951, 9186 },                    -- Mind-numbing
    { 10918, 10920, 10921, 10922 },          -- Wound
}
ns.POISONS = POISONS
local WEAPONS = { { "Main hand", 16 }, { "Off hand", 17 } }

local owner = CreateFrame("Frame", "QuickbeltBindings", UIParent)
local header = CreateFrame("Frame", "QuickbeltHeader", UIParent, "SecureHandlerBaseTemplate")
local frames = {}

local function Menu(id)
    for _, m in ipairs(ns.KEYED) do if m.id == id then return m end end
end

function ns.KeyFor(id)
    local keys = ns.Account().keys
    local k = keys and keys[id]
    if k == nil then k = Menu(id).key end
    return k or nil
end

function ns.SetKey(id, key)
    if not Menu(id) then return false end
    local a = ns.Account()
    a.keys = a.keys or {}
    if key == "NONE" then key = false end
    if key then
        for _, m in ipairs(ns.KEYED) do
            if m.id ~= id and ns.KeyFor(m.id) == key then a.keys[m.id] = false end
        end
    end
    a.keys[id] = key
    return true
end

-------------------------------------------------------------------------------
-- What goes on each menu: a list of rows, each { label, entries }
-------------------------------------------------------------------------------
local function Known(id)
    local book = C_SpellBook
    return ns.Try(book and book.IsSpellKnown, id) == true
        or ns.Try(book and book.IsSpellKnownOrInSpellBook, id) == true
        or ns.Try(IsPlayerSpell, id) == true
end

-- all: keep the entries taken off this character's menu too, marked off.
-- e: more fields for the entry. key names it in the saved settings, cast is what
-- to cast when that isn't the spell id.
local function Entry(list, kind, id, all, e)
    e = e or {}
    e.kind, e.id = kind, id
    e.key = e.key or (kind == "item" and id or ("spell:" .. id))
    e.off = ns.Char().hidden[e.key]
    if all or not e.off then list[#list + 1] = e end
end

local content = {}

function content.camp(all)
    local list = {}
    local skipEmpty = ns.Account().hideEmpty and not all
    for _, id in ipairs(ns.CampItems(all)) do
        if not skipEmpty or ns.IsBag(id) or C_Item.GetItemCount(id) > 0 then Entry(list, "item", id, all) end
    end
    -- With RPChat: sit down and say one of its campfire lines.
    if SlashCmdList.RPCHAT then
        Entry(list, "macro", "rpcamp", all, { key = "macro:rpcamp", name = "Sit and say a camp line",
            icon = "Interface\\Icons\\Ability_Warrior_BattleShout", text = "/sit\n/rp camp" })
    end
    return { { nil, list } }
end

function content.professions(all)
    local list, seen = {}, {}
    local p = GetProfessions and { GetProfessions() } or {}
    local bank = Enum.SpellBookSpellBank.Player
    for _, i in ipairs({ 1, 2, 5, 4, 3, 6 }) do -- the two main ones, then cooking, fishing, first aid
        if p[i] then
            local _, _, _, _, count, offset = GetProfessionInfo(p[i])
            for n = 1, count or 0 do
                local info = ns.Try(C_SpellBook.GetSpellBookItemInfo, n + (offset or 0), bank)
                if info and info.spellID and not info.isPassive and not seen[info.spellID] then
                    seen[info.spellID] = true
                    Entry(list, "spell", info.spellID, all)
                end
            end
        end
    end
    return { { nil, list } }
end

-- Feed Pet with the food picked, so one click does it. Without any it's the
-- plain spell, which asks for the food.
local FEED_PET = 6991
local function FeedPet(list, all)
    local food, spell = ns.PetFood(), ns.Try(C_Spell.GetSpellName, FEED_PET)
    if not (food and spell) then return Entry(list, "spell", FEED_PET, all) end
    Entry(list, "macro", FEED_PET, all, { key = "spell:" .. FEED_PET, count = food,
        name = "Feed " .. (UnitName("pet") or "your pet") .. ": " .. (ns.ItemName(food) or "?"),
        icon = ns.Try(C_Spell.GetSpellTexture, FEED_PET), text = "/cast " .. spell .. "\n/use item:" .. food })
end

function content.class(all)
    local rows = {}
    local _, class = UnitClass("player")
    for _, group in ipairs(CLASS[class] or {}) do
        local list = {}
        for i = 2, #group do
            local ranks = group[i]
            for r = #ranks, 1, -1 do
                if Known(ranks[r]) then
                    if ranks[r] == FEED_PET then FeedPet(list, all) else Entry(list, "spell", ranks[r], all) end
                    break
                end
            end
        end
        if #list > 0 then rows[#rows + 1] = { group[1], list } end
    end
    if class == "ROGUE" then
        for _, weapon in ipairs(WEAPONS) do
            local list = {}
            for _, ranks in ipairs(POISONS) do
                for r = #ranks, 1, -1 do
                    if C_Item.GetItemCount(ranks[r]) > 0 then
                        Entry(list, "item", ranks[r], all, { slot = weapon[2],
                            key = "slot" .. weapon[2] .. ":" .. ranks[1], note = weapon[1] })
                        break
                    end
                end
            end
            if #list > 0 then rows[#rows + 1] = { weapon[1], list } end
        end
    end
    local racials = {}
    for _, id in ipairs(RACIALS) do
        if Known(id) then Entry(racials, "spell", id, all) end
    end
    if #racials > 0 then rows[#rows + 1] = { "Racial", racials } end
    return rows
end

-- For the other files that fill a menu
ns.content, ns.Entry, ns.Known = content, Entry, Known

function ns.Content(id, all) return content[id](all) end

function ns.HasMenu(id)
    local _, class = UnitClass("player")
    return id ~= "class" or CLASS[class] ~= nil or #content.class(true) > 0
end

function ns.MenuTitle(m)
    return m.id == "class" and (UnitClass("player")) or m.title
end

-------------------------------------------------------------------------------
-- Drawing
-------------------------------------------------------------------------------
local function Accent()
    local f = EllesmereUI and EllesmereUI.ResolveActiveAccent
    if f then
        local ok, r, g, b = pcall(f)
        if ok and r then return r, g, b end
    end
    return 0.863, 0.655, 0.498
end

local function Font(fs, size)
    local path = EllesmereUI and ns.Try(EllesmereUI.GetFontPath)
    if not (path and fs:SetFont(path, size, "OUTLINE")) then
        fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    end
end

local function NameOf(e)
    if e.name then return e.name end
    if e.kind == "item" then
        return (ns.ItemName(e.id) or "?") .. (e.note and " (" .. e.note:lower() .. ")" or "")
    end
    return ns.Try(C_Spell.GetSpellName, e.id) or "?"
end

local function Icon(e)
    if e.icon then return e.icon end
    local icon
    if e.kind == "item" then icon = ns.Try(C_Item.GetItemIconByID, e.id)
    else icon = ns.Try(C_Spell.GetSpellTexture, e.id) end
    return icon or 134400
end

-- Counts, cooldowns and greying, each time a menu opens.
local function Paint(b)
    local e = b.entry
    if not e then return end
    b.icon:SetTexture(Icon(e))
    if e.kind == "item" then
        local n = C_Item.GetItemCount(e.id)
        b.count:SetText(n > 1 and n or n == 0 and "0" or "")
        b.icon:SetDesaturated(n == 0)
        b.icon:SetAlpha(n == 0 and 0.5 or 1)
        local start, duration = C_Item.GetItemCooldown(e.id)
        if start and duration then b.cd:SetCooldown(start, duration) else b.cd:Clear() end
    else
        b.count:SetText(e.count and C_Item.GetItemCount(e.count) or "")
        b.icon:SetDesaturated(false)
        b.icon:SetAlpha(1)
        local d = e.kind == "spell" and ns.Try(C_Spell.GetSpellCooldownDuration, e.id)
        if d and b.cd.SetCooldownFromDurationObject then
            pcall(b.cd.SetCooldownFromDurationObject, b.cd, d)
        else
            b.cd:Clear()
        end
    end
end

-- The menu's name, and on the campfire menu the wait for the next camp item.
local function Label(menu)
    local wait = menu.id == "camp" and ns.CampWaitText()
    menu.label:SetText(menu.title .. (wait and "\n|cff999999" .. wait .. "|r" or ""))
end

local CLOSE_ON_CLICK = [[
    if button ~= "LeftButton" then
        self:GetFrameRef("menu"):Hide()
        return false
    end
    return nil, "close"
]]

local function MakeButton(menu, i)
    local b = CreateFrame("Button", menu:GetName() .. "Button" .. i, menu, "SecureActionButtonTemplate")
    b:SetSize(SIZE, SIZE)
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("useOnKeyDown", false)

    b.edge = b:CreateTexture(nil, "BACKGROUND")
    b.edge:SetPoint("TOPLEFT", -2, 2)
    b.edge:SetPoint("BOTTOMRIGHT", 2, -2)
    b.edge:SetColorTexture(0, 0, 0, 0.8)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints()
    b.cd:EnableMouse(false)
    local over = CreateFrame("Frame", nil, b)
    over:SetAllPoints()
    over:SetFrameLevel(b.cd:GetFrameLevel() + 1)
    b.count = over:CreateFontString(nil, "OVERLAY")
    Font(b.count, 12)
    b.count:SetPoint("BOTTOMRIGHT", -1, 2)

    b:SetScript("OnEnter", function(self)
        self.edge:SetColorTexture(Accent())
        local e = self.entry
        if not e then return end
        local needs = e.kind == "item" and C_Item.GetItemCount(e.id) == 0 and ns.Needs(e.id)
        menu.label:SetText(NameOf(e) .. (needs and menu.ring and "\n|cff999999" .. needs .. "|r" or ""))
    end)
    b:SetScript("OnLeave", function(self)
        self.edge:SetColorTexture(0, 0, 0, 0.8)
        Label(menu)
    end)
    b:HookScript("PostClick", function(self, button)
        if button == "LeftButton" and self.entry and self.entry.kind == "item" then ns.Restock(self.entry.id) end
    end)
    -- Shift+right-click takes an entry off this character's menu.
    b:HookScript("OnMouseUp", function(self, button)
        if button ~= "RightButton" or not IsShiftKeyDown() or not self.entry then return end
        if InCombatLockdown() then return ns.Say("try again after combat.") end
        ns.Char().hidden[self.entry.key] = true
        ns.Say("took " .. NameOf(self.entry) .. " off this character's menu. /qb reset brings it back.")
        C_Timer.After(0, ns.Sync)
    end)

    SecureHandlerSetFrameRef(b, "menu", menu)
    SecureHandlerWrapScript(b, "OnClick", header, CLOSE_ON_CLICK, [[ self:GetFrameRef("menu"):Hide() ]])
    menu.buttons[i] = b
    return b
end

local OPEN = [[
    local menu, ui = self:GetFrameRef("menu"), self:GetFrameRef("ui")
    if menu:IsShown() then menu:Hide() return end
    for i = 1, 4 do
        local other = self:GetFrameRef("menu" .. i)
        if other then other:Hide() end
    end
    local x, y = ui:GetMousePosition()
    menu:ClearAllPoints()
    local scale = menu:GetAttribute("qbscale") or 1
    if x and not menu:GetAttribute("qbcenter") then
        menu:SetPoint("CENTER", ui, "BOTTOMLEFT", x * ui:GetWidth() / scale, y * ui:GetHeight() / scale)
    else
        menu:SetPoint("CENTER", ui, "CENTER", 0, 0)
    end
    menu:Show()
]]

local function MakeMenus()
    for i, m in ipairs(ns.MENUS) do
        local f = CreateFrame("Frame", "QuickbeltMenu" .. i, UIParent, "SecureHandlerShowHideTemplate")
        f:Hide()
        f:SetFrameStrata("DIALOG")
        f:SetClampedToScreen(true)
        f.id, f.title, f.buttons, f.rows = m.id, ns.MenuTitle(m), {}, {}

        local toggle = CreateFrame("Button", "QuickbeltToggle" .. i, UIParent, "SecureHandlerClickTemplate")
        toggle:RegisterForClicks("AnyDown")
        toggle:SetAttribute("_onclick", OPEN)
        SecureHandlerSetFrameRef(toggle, "menu", f)
        SecureHandlerSetFrameRef(toggle, "ui", UIParent)
        f.toggle = toggle

        local closer = CreateFrame("Button", "QuickbeltClose" .. i, UIParent, "SecureHandlerClickTemplate")
        closer:RegisterForClicks("AnyDown")
        closer:SetAttribute("_onclick", [[ self:GetFrameRef("menu"):Hide() ]])
        SecureHandlerSetFrameRef(closer, "menu", f)
        SecureHandlerSetFrameRef(f, "closer", closer)
        -- Escape and right-click belong to the menu only while it's open.
        f:SetAttribute("_onshow", [[
            local closer = self:GetFrameRef("closer")
            self:SetBindingClick(true, "ESCAPE", closer, "LeftButton")
            self:SetBindingClick(true, "BUTTON2", closer, "LeftButton")
        ]])
        f:SetAttribute("_onhide", [[ self:ClearBindings() ]])

        f.bg = f:CreateTexture(nil, "BACKGROUND")
        f.bg:SetAllPoints()
        f.bg:SetColorTexture(0.05, 0.05, 0.06, 0.8)
        f.label = f:CreateFontString(nil, "OVERLAY")
        Font(f.label, 14)
        f.label:SetWordWrap(true)
        f:HookScript("OnShow", function(self)
            Label(self)
            self.label:SetTextColor(Accent())
            for _, b in ipairs(self.buttons) do if b:IsShown() then Paint(b) end end
        end)
        frames[m.id] = f
    end
    for _, f in pairs(frames) do
        for i, m in ipairs(ns.MENUS) do SecureHandlerSetFrameRef(f.toggle, "menu" .. i, frames[m.id]) end
    end
end

local function Place(f, used, e, x, y)
    if used >= MAX_BUTTONS then return used end
    used = used + 1
    local b = f.buttons[used] or MakeButton(f, used)
    b.entry = e
    b:SetAttribute("type", e.kind)
    b:SetAttribute("item", e.kind == "item" and ("item:" .. e.id) or nil)
    b:SetAttribute("spell", e.kind == "spell" and (e.cast or e.id) or nil)
    b:SetAttribute("macrotext", e.text)
    b:SetAttribute("target-slot", e.slot) -- the weapon a poison goes on
    b:ClearAllPoints()
    b:SetPoint("CENTER", f, "CENTER", x, y)
    b:Show()
    return used
end

-- One group is a ring round the mouse; several are labelled rows.
local function Layout(f, rows)
    local used = 0
    for _, fs in ipairs(f.rows) do fs:Hide() end
    f.label:ClearAllPoints()
    f.ring = #rows <= 1
    if f.ring then
        local list = rows[1] and rows[1][2] or {}
        local n = #list
        local radius = math.max(80, n * PITCH / (2 * math.pi))
        for i, e in ipairs(list) do
            local a = (i - 1) * 2 * math.pi / n
            used = Place(f, used, e, radius * math.sin(a), radius * math.cos(a))
        end
        f:SetSize(2 * radius + SIZE + 8, 2 * radius + SIZE + 8)
        f.bg:Hide()
        f.label:SetPoint("CENTER")
        f.label:SetWidth(2 * radius - SIZE - 10)
    else
        local wide = 1
        for _, row in ipairs(rows) do wide = math.max(wide, #row[2]) end
        local w, h = 70 + wide * PITCH + 10, 34 + #rows * PITCH + 6
        f:SetSize(w, h)
        f.bg:Show()
        f.label:SetPoint("TOP", 0, -10)
        f.label:SetWidth(w - 20)
        for r, row in ipairs(rows) do
            local y = h / 2 - 34 - (r - 0.5) * PITCH
            local fs = f.rows[r]
            if not fs then
                fs = f:CreateFontString(nil, "OVERLAY")
                Font(fs, 12)
                f.rows[r] = fs
            end
            fs:ClearAllPoints()
            fs:SetPoint("LEFT", f, "LEFT", 10, y)
            fs:SetText(row[1])
            fs:Show()
            for i, e in ipairs(row[2]) do
                used = Place(f, used, e, -w / 2 + 70 + (i - 0.5) * PITCH, y)
            end
        end
    end
    for i = used + 1, #f.buttons do
        f.buttons[i].entry = nil
        f.buttons[i]:Hide()
    end
    return used
end

-- For Settings.lua
ns.Accent, ns.Font, ns.NameOf, ns.Icon = Accent, Font, NameOf, Icon

-- Out of combat only (Sync checks). While Quickdraw is on it keeps the keys.
function ns.Refresh(quickdrawOn)
    if quickdrawOn then
        ClearOverrideBindings(owner)
        for _, f in pairs(frames) do f:Hide() end
        return
    end
    if not next(frames) then MakeMenus() end
    local a = ns.Account()
    local scale = (a.size or 100) / 100
    ClearOverrideBindings(owner)
    for _, m in ipairs(ns.MENUS) do
        local f = frames[m.id]
        f:SetScale(scale)
        f:SetAttribute("qbscale", scale)
        f:SetAttribute("qbcenter", a.center or nil)
        local used = Layout(f, a.off and a.off[m.id] and {} or content[m.id]())
        local key = ns.KeyFor(m.id)
        if used > 0 and key then
            SetOverrideBindingClick(owner, false, key, f.toggle:GetName(), "LeftButton")
        elseif used == 0 then
            f:Hide()
        end
        if f:IsShown() then
            for i = 1, used do Paint(f.buttons[i]) end
        end
    end
    for _, m in ipairs(ns.KEYED) do
        local key = m.button and not (a.off and a.off[m.id]) and ns.KeyFor(m.id)
        if key then SetOverrideBindingClick(owner, false, key, m.button, "LeftButton") end
    end
end
