-- Quickbelt's settings window (/qb) and minimap button.
-- Menu, key and look settings are shared by all characters; which icons are on
-- the menus belongs to the character. Changes made in combat apply afterwards.
local _, ns = ...

local PAD, CELL = 14, 34
local SIDE, HEAD, FOOT = 172, 40, 42           -- tab column, title bar, bottom line
local PANE = 368                               -- the page beside the tabs
local LABEL, PER_ROW, LINES = 70, 8, 6         -- icon rows: label width, icons, rows that always fit
local WIDTH, HEIGHT = SIDE + PANE, HEAD + 78 + LINES * CELL + FOOT
local ICON = "Interface\\Icons\\Spell_Fire_Fire"
local win, capture, minimap
local page = "camp" -- the open tab: a menu's id, "setup" or "options"

local function Text(parent, size, dim)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    ns.Font(fs, size)
    fs:SetJustifyH("LEFT")
    if dim then fs:SetTextColor(0.62, 0.62, 0.62) end
    return fs
end

local function Box(parent, w, h, name)
    local b = CreateFrame("Button", name, parent)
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

local function PushButton(parent, w, label, click, name)
    local b = Box(parent, w, 22, name)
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

local function KeyButton(parent)
    local b = PushButton(parent, 110, "")
    b:RegisterForClicks("AnyUp")
    -- Off comes after the script: setting one can switch the keyboard on, and
    -- the button would then swallow every key while the window is open.
    b:SetScript("OnKeyDown", Captured)
    b:EnableKeyboard(false)
    if b.EnableGamePadButton then
        b:SetScript("OnGamePadButtonDown", Captured)
        b:EnableGamePadButton(false)
    end
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            StopCapture()
            ns.SetKey(self.menu, "NONE")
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
    if not action or action == "" then return nil end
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

local function Tab(id, label)
    local b = CreateFrame("Button", nil, win)
    b.id = id
    b:SetSize(SIDE - 1, 28)
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetAllPoints()
    b.bar = b:CreateTexture(nil, "OVERLAY")
    b.bar:SetPoint("TOPLEFT")
    b.bar:SetSize(3, 28)
    b.text = Text(b, 13)
    b.text:SetPoint("LEFT", PAD, 0)
    b.text:SetText(label)
    b.key = Text(b, 10, true)
    b.key:SetPoint("RIGHT", -8, 0)
    b:SetScript("OnEnter", function(self)
        if page ~= self.id then self.fill:SetColorTexture(1, 1, 1, 0.05) end
    end)
    b:SetScript("OnLeave", function(self)
        if page ~= self.id then self.fill:SetColorTexture(0, 0, 0, 0) end
    end)
    b:SetScript("OnClick", function(self)
        StopCapture()
        page = self.id
        ns.RefreshSettings()
    end)
    b:SetPoint("TOPLEFT", 1, -HEAD - 6 - #win.tabs * 29 - (id == "options" and 10 or 0))
    win.tabs[#win.tabs + 1] = b
end

local function Page()
    local f = CreateFrame("Frame", nil, win)
    f:SetPoint("TOPLEFT", SIDE, -HEAD)
    f:SetPoint("BOTTOMRIGHT", 0, FOOT)
    return f
end

local function BuildOptions()
    local f, a, y = win.options, ns.Account(), -14
    local function Option(label, get, set)
        Check(f, label, get, set):SetPoint("TOPLEFT", PAD, y)
        y = y - 28
    end
    Option("Open menus at the mouse, not mid-screen", function() return not a.center end,
        function(on) a.center = not on or nil end)
    Option("Leave out camp items I have none of", function() return a.hideEmpty end,
        function(on) a.hideEmpty = on or nil end)
    Option("Say when a new camp item joins the menu", function() return not a.quiet end,
        function(on) a.quiet = not on or nil end)
    Option("Say when I'm running low on supplies", function() return not a.noLow end,
        function(on)
            a.noLow = not on or nil
            if on then ns.CheckLow() end
        end)
    Option("Say when I can place a camp item again", function() return not a.noCampReady end,
        function(on) a.noCampReady = not on or nil end)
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
    local label = Text(f, 13)
    label:SetPoint("TOPLEFT", PAD, y - 10)
    label:SetText("Menu size")
    local minus, plus = PushButton(f, 22, "-", Size(-10)), PushButton(f, 22, "+", Size(10))
    minus:SetPoint("TOPLEFT", PAD + 90, y - 6)
    win.size = Text(f, 13)
    win.size:SetPoint("CENTER", minus, "CENTER", 41, 0)
    plus:SetPoint("LEFT", minus, "RIGHT", 60, 0)
end

local function BuildSetup()
    local f = win.setup
    local about = Text(f, 12, true)
    about:SetPoint("TOPLEFT", PAD, -56)
    about:SetWidth(PANE - 2 * PAD)
    about:SetWordWrap(true)
    about:SetText("Each press does the next step: your best campfire kit, one camp item, then the sleeping bag. "
        .. "At someone else's fire, press again to skip the campfire.")
    local label = Text(f, 13)
    label:SetPoint("TOPLEFT", PAD, -122)
    label:SetText("Camp item to place")
    -- The best one, or a chosen one. Each click moves on to the next.
    win.pick = PushButton(f, 180, "", function()
        local char, list = ns.Char(), ns.CampObjects()
        local at = 0
        for i, id in ipairs(list) do if id == char.campPick then at = i end end
        char.campPick = list[at + 1]
        ns.RefreshSettings()
    end)
    win.pick:SetPoint("TOPRIGHT", -PAD, -118)
end

local function BuildWindow()
    win = CreateFrame("Frame", "QuickbeltSettings", UIParent)
    win:Hide()
    win.checks, win.icons, win.labels, win.tabs = {}, {}, {}, {}
    win:SetFrameStrata("HIGH")
    win:SetToplevel(true)
    win:SetPoint("CENTER")
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:SetMovable(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    -- Escape presses the X while the window is open. Keys can't be handed out in
    -- combat, so then it's left to the game's own list of windows to close.
    UISpecialFrames[#UISpecialFrames + 1] = "QuickbeltSettings"
    local function Escape(on)
        if InCombatLockdown() then return end
        ClearOverrideBindings(win)
        if on then SetOverrideBindingClick(win, true, "ESCAPE", "QuickbeltSettingsClose", "LeftButton") end
    end
    win:SetScript("OnShow", function() Escape(true) end)
    win:SetScript("OnHide", function()
        StopCapture()
        Escape(false)
    end)
    win:SetScript("OnEvent", function(_, event) Escape(event == "PLAYER_REGEN_ENABLED" and win:IsShown()) end)
    win:RegisterEvent("PLAYER_REGEN_DISABLED")
    win:RegisterEvent("PLAYER_REGEN_ENABLED")

    win.edge = win:CreateTexture(nil, "BACKGROUND")
    win.edge:SetAllPoints()
    local bg = win:CreateTexture(nil, "BORDER")
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    bg:SetColorTexture(0.06, 0.06, 0.07, 1)
    local side = win:CreateTexture(nil, "BORDER", nil, 1)
    side:SetPoint("TOPLEFT", 1, -HEAD)
    side:SetPoint("BOTTOMRIGHT", win, "BOTTOMLEFT", SIDE, 1)
    side:SetColorTexture(0.09, 0.09, 0.10, 1)
    local line = win:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", 1, -HEAD)
    line:SetPoint("BOTTOMRIGHT", win, "TOPRIGHT", -1, -HEAD - 1)
    line:SetColorTexture(0.2, 0.2, 0.22, 1)

    win.title = Text(win, 16)
    win.title:SetPoint("TOPLEFT", PAD, -12)
    win.title:SetText("Quickbelt")
    local version = Text(win, 11, true)
    version:SetPoint("BOTTOMLEFT", win.title, "BOTTOMRIGHT", 8, 1)
    version:SetText(ns.Try(C_AddOns and C_AddOns.GetAddOnMetadata, "Quickbelt", "Version") or "")
    PushButton(win, 22, "X", function() win:Hide() end, "QuickbeltSettingsClose"):SetPoint("TOPRIGHT", -9, -9)

    for _, m in ipairs(ns.KEYED) do
        if ns.HasMenu(m.id) then Tab(m.id, ns.MenuTitle(m)) end
    end
    Tab("options", "Options")

    -- On/off and key, for every page but the options.
    win.top, win.setup, win.options = Page(), Page(), Page()
    local a = ns.Account()
    win.on = Check(win.top, "On", function() return not (a.off and a.off[page]) end,
        function(on)
            a.off = a.off or {}
            a.off[page] = not on or nil
        end)
    win.on:SetPoint("TOPLEFT", PAD, -17)
    win.on:SetHitRectInsets(0, -60, -3, -3)
    win.key = KeyButton(win.top)
    win.key:SetPoint("TOPLEFT", PAD + 84, -14)
    win.key.old = Text(win.key, 11, true)
    win.key.old:SetPoint("LEFT", win.key, "RIGHT", 8, 0)
    win.key.old:SetWidth(PANE - 2 * PAD - 84 - 118)
    win.key.old:SetWordWrap(false)
    BuildSetup()
    BuildOptions()

    win.note = Text(win, 11, true)
    win.note:SetPoint("LEFT", win, "BOTTOMLEFT", SIDE + PAD, FOOT / 2)
    win.note:SetWordWrap(true)
    -- Brings back what was taken off this one menu. /qb reset does all of them.
    win.reset = PushButton(win, 90, "Put all back", function()
        for _, row in ipairs(ns.Content(page, true)) do
            for _, e in ipairs(row[2]) do ns.Char().hidden[e.key] = nil end
        end
        ns.Sync()
    end)
    win.reset:SetPoint("BOTTOMRIGHT", -PAD, 10)
end

-- The open menu's icons, one labelled row per group. Returns the lines used.
local function DrawIcons(isMenu)
    local n, labels, line = 0, 0, 0
    for _, row in ipairs(isMenu and ns.Content(page, true) or {}) do
        if #row[2] > 0 then
            local left = SIDE + PAD
            if row[1] then
                labels = labels + 1
                local fs = win.labels[labels] or Text(win, 12, true)
                win.labels[labels] = fs
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", win, "TOPLEFT", left, -HEAD - 56 - line * CELL - CELL / 2 + 2)
                fs:SetText(row[1])
                fs:Show()
                left = left + LABEL
            end
            for i, e in ipairs(row[2]) do
                local col = (i - 1) % PER_ROW
                if i > 1 and col == 0 then line = line + 1 end
                n = n + 1
                local b = Icon(n)
                b.entry = e
                b.icon:SetTexture(ns.Icon(e))
                b.icon:SetDesaturated(e.off and true or false)
                b.icon:SetAlpha(e.off and 0.3 or 1)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", left + col * CELL, -HEAD - 56 - line * CELL)
                b:Show()
            end
            line = line + 1
        end
    end
    for i = n + 1, #win.icons do win.icons[i]:Hide() end
    for i = labels + 1, #win.labels do win.labels[i]:Hide() end
    return line, n
end

function ns.RefreshSettings()
    if not (win and win:IsShown()) then return end
    local r, g, b = ns.Accent()
    local off = ns.Account().off or {}
    win.edge:SetColorTexture(r, g, b)
    win.title:SetTextColor(r, g, b)
    for _, t in ipairs(win.tabs) do
        local open, dim = t.id == page, off[t.id]
        t.fill:SetColorTexture(1, 1, 1, open and 0.08 or 0)
        t.bar:SetColorTexture(r, g, b, open and 1 or 0)
        t.text:SetTextColor(open and r or dim and 0.45 or 0.9, open and g or dim and 0.45 or 0.9,
            open and b or dim and 0.45 or 0.9)
        t.key:SetText(t.id == "options" and "" or dim and "off" or KeyText(ns.KeyFor(t.id)))
    end

    local isMenu = page ~= "options" and page ~= "setup"
    win.top:SetShown(page ~= "options")
    win.setup:SetShown(page == "setup")
    win.options:SetShown(page == "options")
    if page ~= "options" then
        local key = ns.KeyFor(page)
        win.key.menu = page
        win.key.text:SetText(capture and "press a key..." or KeyText(key))
        win.key.old:SetText(capture and "Escape cancels" or Replaces(key) or "click to change")
    end
    for _, c in ipairs(win.checks) do c:Update() end
    local pick = ns.Char().campPick
    win.pick.text:SetText(pick and ns.ItemName(pick) or "the best I have")
    win.size:SetText((ns.Account().size or 100) .. "%")

    local lines, icons = DrawIcons(isMenu)
    win.reset:SetShown(isMenu and icons > 0)
    win.note:SetWidth(PANE - 2 * PAD - (isMenu and 100 or 0))
    win.note:SetText(InCombatLockdown() and "You're in combat. Changes take effect when it ends."
        or ns.QuickdrawOn() and "EllesmereUI's Quickdraw is on and has the keys. Switch it off to use these menus."
        or isMenu and icons == 0 and "Nothing for this menu right now."
        or isMenu and "Click an icon to take it off " .. UnitName("player") .. "'s menu, or to put it back."
        or page == "setup" and "Click the key to change it, right-click it to clear it."
        or "These are shared by all your characters.")

    local h = HEIGHT + math.max(0, lines - LINES) * CELL
    win:SetSize(WIDTH, h)
    win:SetScale(math.min(1, (UIParent:GetHeight() - 40) / h)) -- small screens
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
    local angle, r = math.rad(ns.Account().minimapAngle or 215), Minimap:GetWidth() / 2 + 8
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
    local wait = ns.CampWaitText()
    if wait then GameTooltip:AddLine(wait, 1, 1, 1) end
    if not ns.Account().noLow then
        for _, l in ipairs(ns.LowSupplies()) do GameTooltip:AddLine("Low: " .. l[2], 1, 0.6, 0.3) end
    end
    GameTooltip:AddLine("Click: settings" .. (EuiMinimap() and "" or "  ·  Drag: move"), 0.62, 0.62, 0.62)
    GameTooltip:Show()
end

local function BuildMinimap()
    local b = CreateFrame("Button", "QuickbeltMinimapButton", Minimap)
    minimap = b
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b.icon = b:CreateTexture(nil, "ARTWORK") -- EllesmereUI looks for .icon
    b.icon:SetTexture(ICON)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    if EuiMinimap() then -- a plain square: EllesmereUI gives it the look of its row
        b:SetSize(28, 28)
        b.icon:SetPoint("TOPLEFT", 1, -1)
        b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    else -- round with the game's gold ring, like the other buttons on the map's edge
        b:SetSize(31, 31)
        local back = b:CreateTexture(nil, "BACKGROUND")
        back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
        back:SetSize(24, 24)
        back:SetPoint("CENTER")
        b.icon:SetSize(20, 20)
        b.icon:SetPoint("CENTER")
        local mask = b:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(b.icon)
        b.icon:AddMaskTexture(mask)
        local ring = b:CreateTexture(nil, "OVERLAY")
        ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
        ring:SetSize(50, 50)
        ring:SetPoint("TOPLEFT")
        b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    end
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
