-- Quickbelt's settings window (/qb) and minimap button.
-- Menu, key and look settings are shared by all characters; which icons are on
-- the menus belongs to the character. Changes made in combat apply afterwards.
local _, ns = ...

local WIDTH, PAD, CELL, PER_ROW = 440, 16, 34, 12
local ICON = "Interface\\Icons\\Spell_Fire_Fire"
local win, capture, minimap

local function Text(parent, size, dim)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    ns.Font(fs, size)
    fs:SetJustifyH("LEFT")
    if dim then fs:SetTextColor(0.62, 0.62, 0.62) end
    return fs
end

local function Box(parent, w, h)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    b.edge = b:CreateTexture(nil, "BACKGROUND")
    b.edge:SetAllPoints()
    b.edge:SetColorTexture(0.32, 0.32, 0.34, 1)
    b.fill = b:CreateTexture(nil, "BORDER")
    b.fill:SetPoint("TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    b.fill:SetColorTexture(0.10, 0.10, 0.11, 1)
    b:SetScript("OnEnter", function(self) self.edge:SetColorTexture(ns.Accent()) end)
    b:SetScript("OnLeave", function(self) self.edge:SetColorTexture(0.32, 0.32, 0.34, 1) end)
    return b
end

local function PushButton(parent, w, label, click)
    local b = Box(parent, w, 22)
    b.text = Text(b, 12)
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b:SetScript("OnClick", click)
    return b
end

-- get returns the state, set stores it. Redrawn by Refresh.
local function Check(parent, label, get, set)
    local b = Box(parent, 16, 16)
    b.mark = b:CreateTexture(nil, "ARTWORK")
    b.mark:SetPoint("TOPLEFT", 3, -3)
    b.mark:SetPoint("BOTTOMRIGHT", -3, 3)
    b.text = Text(b, 13)
    b.text:SetPoint("LEFT", b, "RIGHT", 8, 0)
    b.text:SetText(label)
    b:SetHitRectInsets(0, -190, -3, -3)
    b:SetScript("OnClick", function()
        set(not get())
        ns.Sync()
    end)
    b.Update = function(self)
        self.mark:SetColorTexture(ns.Accent())
        self.mark:SetShown(get() and true or false)
    end
    win.checks[#win.checks + 1] = b
    return b
end

-------------------------------------------------------------------------------
-- Choosing a key: click the key, then press the new one
-------------------------------------------------------------------------------
local MODIFIER = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
    LMETA = true, RMETA = true, UNKNOWN = true }
local MOUSE = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

local function KeyText(key)
    if not key then return "no key" end
    return ns.Try(GetBindingText, key) or key
end

local function StopCapture()
    if not capture then return end
    capture:EnableKeyboard(false)
    if capture.EnableGamePadButton then capture:EnableGamePadButton(false) end
    capture = nil
end

local function StartCapture(b)
    StopCapture()
    capture = b
    b:EnableKeyboard(true)
    if b.EnableGamePadButton then b:EnableGamePadButton(true) end
    ns.RefreshSettings()
end

local function Captured(b, key)
    if capture ~= b or MODIFIER[key] then return end
    StopCapture()
    if key == "ESCAPE" then return ns.RefreshSettings() end
    if IsShiftKeyDown() then key = "SHIFT-" .. key end
    if IsControlKeyDown() then key = "CTRL-" .. key end
    if IsAltKeyDown() then key = "ALT-" .. key end
    ns.SetKey(b.menu, key)
    ns.Sync()
end

local function KeyButton(parent, id)
    local b = PushButton(parent, 120, "")
    b.menu = id
    b:RegisterForClicks("AnyUp")
    b:EnableKeyboard(false)
    b:SetScript("OnKeyDown", Captured)
    if b.EnableGamePadButton then
        b:EnableGamePadButton(false)
        b:SetScript("OnGamePadButtonDown", Captured)
    end
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            StopCapture()
            ns.SetKey(id, "NONE")
            ns.Sync()
        elseif capture == self then
            if MOUSE[button] then return Captured(self, MOUSE[button]) end
            StopCapture()
            ns.RefreshSettings()
        elseif button == "LeftButton" then
            StartCapture(self)
        end
    end)
    return b
end

-- What the key does without Quickbelt, so taking it over is no surprise.
local function Replaces(key)
    local action = key and ns.Try(GetBindingAction, key)
    if not action or action == "" then return "" end
    return "instead of " .. (_G["BINDING_NAME_" .. action] or action)
end

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------
local function Icon(i)
    local b = win.icons[i]
    if b then return b end
    b = Box(win, CELL - 4, CELL - 4)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(ns.NameOf(self.entry))
        GameTooltip:AddLine(self.entry.off and "Off this character's menu. Click to put it back."
            or "On the menu. Click to take it off.", 0.62, 0.62, 0.62)
        GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self)
        ns.Char().hidden[self.entry.key] = not self.entry.off or nil
        GameTooltip:Hide()
        ns.Sync()
    end)
    win.icons[i] = b
    return b
end

local function BuildWindow()
    win = CreateFrame("Frame", "QuickbeltSettings", UIParent)
    win:Hide()
    win.checks, win.icons, win.labels, win.menus = {}, {}, {}, {}
    win:SetFrameStrata("HIGH")
    win:SetToplevel(true)
    win:SetPoint("CENTER")
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:SetMovable(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    win:SetScript("OnHide", StopCapture)
    UISpecialFrames[#UISpecialFrames + 1] = "QuickbeltSettings" -- Escape closes it

    win.edge = win:CreateTexture(nil, "BACKGROUND")
    win.edge:SetAllPoints()
    local bg = win:CreateTexture(nil, "BORDER")
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    bg:SetColorTexture(0.06, 0.06, 0.07, 1)

    win.title = Text(win, 16)
    win.title:SetPoint("TOPLEFT", PAD, -14)
    win.title:SetText("Quickbelt")
    PushButton(win, 22, "X", function() win:Hide() end):SetPoint("TOPRIGHT", -10, -10)
    win.note = Text(win, 12, true)
    win.note:SetPoint("TOPLEFT", PAD, -38)
    win.note:SetWidth(WIDTH - 2 * PAD)
    win.note:SetWordWrap(true)

    local a, y = ns.Account(), -76
    for _, m in ipairs(ns.KEYED) do
        if ns.HasMenu(m.id) then
            local id = m.id
            local c = Check(win, ns.MenuTitle(m), function() return not (a.off and a.off[id]) end,
                function(on)
                    a.off = a.off or {}
                    a.off[id] = not on or nil
                end)
            c:SetPoint("TOPLEFT", PAD, y - 3)
            c:SetHitRectInsets(0, -130, -3, -3)
            local k = KeyButton(win, id)
            k:SetPoint("TOPLEFT", PAD + 160, y)
            k.old = Text(k, 11, true)
            k.old:SetPoint("LEFT", k, "RIGHT", 8, 0)
            k.old:SetWidth(WIDTH - PAD * 2 - 290)
            k.old:SetWordWrap(false)
            win.menus[#win.menus + 1] = k
            y = y - 27
        end
    end

    -- Which camp item the setup key places: the best one, or a chosen one.
    win.pick = PushButton(win, 200, "", function()
        local char, list = ns.Char(), ns.CampObjects()
        local at = 0
        for i, id in ipairs(list) do if id == char.campPick then at = i end end
        char.campPick = list[at + 1]
        ns.RefreshSettings()
    end)
    win.pick:SetPoint("TOPLEFT", PAD + 160, y)
    local label = Text(win, 13)
    label:SetPoint("TOPLEFT", PAD, y - 4)
    label:SetText("Camp setup places")
    y = y - 35

    local function Option(label, get, set)
        Check(win, label, get, set):SetPoint("TOPLEFT", PAD, y)
        y = y - 23
    end
    Option("Open menus at the mouse (otherwise mid-screen)", function() return not a.center end,
        function(on) a.center = not on or nil end)
    Option("Leave out camp items I have none of", function() return a.hideEmpty end,
        function(on) a.hideEmpty = on or nil end)
    Option("Say in chat when a new camp item joins the menu", function() return not a.quiet end,
        function(on) a.quiet = not on or nil end)
    Option("Say in chat when I'm running low on supplies", function() return not a.noLow end,
        function(on)
            a.noLow = not on or nil
            if on then ns.CheckLow() end
        end)
    Option("Minimap button", function() return not a.noButton end,
        function(on)
            a.noButton = not on or nil
            ns.UpdateMinimap()
        end)

    local function Size(step)
        return function()
            a.size = math.max(70, math.min(150, (a.size or 100) + step))
            ns.Sync()
        end
    end
    local minus, plus = PushButton(win, 22, "-", Size(-10)), PushButton(win, 22, "+", Size(10))
    minus:SetPoint("TOPLEFT", PAD, y)
    win.size = Text(win, 13)
    win.size:SetPoint("LEFT", minus, "RIGHT", 8, 0)
    plus:SetPoint("LEFT", minus, "RIGHT", 124, 0)

    win.iconTop = y - 38
    win.who = Text(win, 14)
    win.who:SetPoint("TOPLEFT", PAD, win.iconTop)
    win.reset = PushButton(win, 120, "Put everything back", function() ns.Reset() end)
    win.reset:SetPoint("TOPRIGHT", -PAD, win.iconTop + 4)
end

function ns.RefreshSettings()
    if not (win and win:IsShown()) then return end
    win.edge:SetColorTexture(ns.Accent())
    win.title:SetTextColor(ns.Accent())
    win.who:SetTextColor(ns.Accent())
    win.note:SetText(InCombatLockdown() and "You're in combat. Changes take effect when it ends."
        or ns.QuickdrawOn() and "EllesmereUI's Quickdraw is on, so it draws the campfire menu and keeps the keys. "
            .. "Switch Quickdraw off to use Quickbelt's own menus."
        or "Click a key to change it, right-click to clear it. In a menu, left-click uses an icon.")
    for _, c in ipairs(win.checks) do c:Update() end
    for _, k in ipairs(win.menus) do
        local key = ns.KeyFor(k.menu)
        k.text:SetText(capture == k and "press a key..." or KeyText(key))
        k.old:SetText(capture == k and "Escape cancels" or Replaces(key))
    end
    local pick = ns.Char().campPick
    win.pick.text:SetText(pick and ns.ItemName(pick) or "the best I have")
    win.size:SetText("Icon size " .. (ns.Account().size or 100) .. "%")
    win.who:SetText("On " .. UnitName("player") .. "'s menus")

    local n, rows, y = 0, 0, win.iconTop - 26
    for _, m in ipairs(ns.MENUS) do
        for _, row in ipairs(ns.Content(m.id, true)) do
            if #row[2] > 0 then
                rows = rows + 1
                local fs = win.labels[rows] or Text(win, 11, true)
                win.labels[rows] = fs
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", PAD, y)
                fs:SetText(row[1] or ns.MenuTitle(m))
                fs:Show()
                y = y - 15
                for i, e in ipairs(row[2]) do
                    n = n + 1
                    local b, col = Icon(n), (i - 1) % PER_ROW
                    if i > 1 and col == 0 then y = y - CELL end
                    b.entry = e
                    b.icon:SetTexture(ns.Icon(e))
                    b.icon:SetDesaturated(e.off and true or false)
                    b.icon:SetAlpha(e.off and 0.3 or 1)
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", PAD + col * CELL, y)
                    b:Show()
                end
                y = y - CELL - 4
            end
        end
    end
    for i = n + 1, #win.icons do win.icons[i]:Hide() end
    for i = rows + 1, #win.labels do win.labels[i]:Hide() end
    local h = -y + 10
    win:SetSize(WIDTH, h)
    win:SetScale(math.min(1, (UIParent:GetHeight() - 40) / h)) -- small screens, such as the Deck
end

function ns.ToggleSettings()
    if not win then BuildWindow() end
    if win:IsShown() then return win:Hide() end
    win:Show()
    ns.Sync()
end

-------------------------------------------------------------------------------
-- Minimap button
-------------------------------------------------------------------------------
-- EllesmereUI's minimap tucks add-on buttons into a group. Quickbelt asks each
-- EllesmereUI profile once to keep its button on the row beside the map;
-- grouping it again in EllesmereUI's options is respected.
local function EuiMinimap()
    local db = _G._EMM_DB
    local mp = db and db.profile and db.profile.minimap
    return mp and mp.enabled ~= false and mp or nil
end

local function EuiApply()
    if _G._EMM_ApplyMinimap and not InCombatLockdown() then pcall(_G._EMM_ApplyMinimap) end
end

local function EuiPlace()
    local mp = EuiMinimap()
    if not (minimap and mp) or mp.quickbeltPlaced or ns.Account().noButton or InCombatLockdown() then return end
    mp.quickbeltPlaced = true
    mp.ungroupedButtons = mp.ungroupedButtons or {}
    if not mp.ungroupedButtons.QuickbeltMinimapButton then
        local top = 0
        for _, n in pairs(mp.ungroupedButtons) do
            if type(n) == "number" and n > top then top = n end
        end
        mp.ungroupedButtons.QuickbeltMinimapButton = top + 1
    end
    EuiApply()
end

local function Place()
    if EuiMinimap() then return end -- EllesmereUI lays the row out itself
    local angle, r = math.rad(ns.Account().minimapAngle or 215), Minimap:GetWidth() / 2 + 6
    minimap:ClearAllPoints()
    minimap:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function Tooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Quickbelt")
    if ns.QuickdrawOn() then
        GameTooltip:AddLine("EllesmereUI's Quickdraw has the keys", 1, 1, 1)
    else
        local off = ns.Account().off or {}
        for _, m in ipairs(ns.KEYED) do
            if ns.HasMenu(m.id) and not off[m.id] then
                GameTooltip:AddDoubleLine(ns.MenuTitle(m), KeyText(ns.KeyFor(m.id)), 1, 1, 1, 1, 1, 1)
            end
        end
    end
    if not ns.Account().noLow then
        for _, l in ipairs(ns.LowSupplies()) do GameTooltip:AddLine("Low: " .. l[2], 1, 0.6, 0.3) end
    end
    GameTooltip:AddLine("Click: settings" .. (EuiMinimap() and "" or "  ·  Drag: move"), 0.62, 0.62, 0.62)
    GameTooltip:Show()
end

local function BuildMinimap()
    local b = CreateFrame("Button", "QuickbeltMinimapButton", Minimap)
    minimap = b
    b:SetSize(28, 28)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    if not EuiMinimap() then
        local edge = b:CreateTexture(nil, "BACKGROUND")
        edge:SetAllPoints()
        edge:SetColorTexture(ns.Accent())
    end
    b.icon = b:CreateTexture(nil, "ARTWORK") -- EllesmereUI looks for .icon
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexture(ICON)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function() ns.ToggleSettings() end)
    b:SetScript("OnEnter", Tooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if not EuiMinimap() then
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", function(self)
            self:SetScript("OnUpdate", function()
                local mx, my = Minimap:GetCenter()
                local x, y = GetCursorPosition()
                local s = Minimap:GetEffectiveScale()
                ns.Account().minimapAngle = math.deg(math.atan2(y / s - my, x / s - mx))
                Place()
            end)
        end)
        b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    end
    Place()
end

function ns.UpdateMinimap()
    if not Minimap then return end
    local show = not ns.Account().noButton
    if not minimap then
        if not show then return end
        BuildMinimap()
    end
    if show then minimap:Show() else minimap:Hide() end
    if EuiMinimap() then
        EuiPlace()
        C_Timer.After(1, EuiApply)
    end
end

-- The add-on list button by the minimap
function Quickbelt_OnCompartmentClick() ns.ToggleSettings() end

-- After every sync
function ns.OnSync()
    EuiPlace()
    ns.RefreshSettings()
end
