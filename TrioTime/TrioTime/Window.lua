-- TrioTime's window (/trio) and minimap button.
local _, ns = ...

local PAD, HEAD, FOOT = 14, 40, 40
local HOURS, CW, CH, LEFT = 7, 62, 34, 50      -- rows shown, cell size, hour labels
local GRID = PAD + LEFT + 7 * CW + PAD
local SIDE = 252                               -- the column on the right
local WIDTH, TOP = GRID + SIDE, HEAD + 66      -- TOP: where the first row starts
local HEIGHT = TOP + HOURS * CH + FOOT
local ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"
local BUDDY = { { 0.35, 0.65, 0.90 }, { 0.90, 0.87, 0.98 } }
local win, minimap
local page, chosen = "best", 1
local painting -- while dragging over hours: true marks them, false clears them

local function Accent()
    local ok, r, g, b = pcall(EllesmereUI and EllesmereUI.ResolveActiveAccent or error)
    if ok and r then return r, g, b end
    return 0.863, 0.655, 0.498
end

local function Font(fs, size, plain)
    local path = EllesmereUI and ns.Try(EllesmereUI.GetFontPath)
    local flags = plain and "" or "OUTLINE"
    if not (path and fs:SetFont(path, size, flags)) then
        fs:SetFont(STANDARD_TEXT_FONT, size, flags)
    end
end

local function ColorOf(i)
    if i == 1 then return Accent() end
    return unpack(BUDDY[i - 1])
end

local function Text(parent, size, dim)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    Font(fs, size)
    fs:SetJustifyH("LEFT")
    if dim then fs:SetTextColor(0.66, 0.66, 0.66) end
    return fs
end

local function Fill(parent, layer, r, g, b, a, sub)
    local t = parent:CreateTexture(nil, layer, nil, sub)
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

local function Box(parent, w, h, name)
    local b = CreateFrame("Button", name, parent)
    b:SetSize(w, h)
    b.edge = Fill(b, "BACKGROUND", 0.32, 0.32, 0.34)
    b.edge:SetAllPoints()
    b.fill = Fill(b, "BORDER", 0.10, 0.10, 0.11)
    b.fill:SetPoint("TOPLEFT", 1, -1)
    b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    return b
end

local function PushButton(parent, w, label, click, name)
    local b = Box(parent, w, 24, name)
    b.text = Text(b, 12)
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b:SetScript("OnEnter", function(self) self.edge:SetColorTexture(Accent()) end)
    b:SetScript("OnLeave", function(self) self.edge:SetColorTexture(0.32, 0.32, 0.34, 1) end)
    b:SetScript("OnClick", click)
    return b
end

local function Input(parent, w, enter)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(w, 24)
    e:SetAutoFocus(false)
    e:SetMaxLetters(0)
    e:SetTextInsets(6, 6, 0, 0)
    Font(e, 12)
    local edge = Fill(e, "BACKGROUND", 0.32, 0.32, 0.34)
    edge:SetAllPoints()
    local fill = Fill(e, "BORDER", 0.05, 0.05, 0.06)
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    e:SetScript("OnEscapePressed", e.ClearFocus)
    e:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if enter then enter(self) end
    end)
    return e
end

-------------------------------------------------------------------------------
-- Questions: an invite, or a suggested dungeon. TrioTime draws its own: touching
-- the game's shared pop-ups (StaticPopupDialogs) makes it blame the add-on for
-- what the Escape key does, and block it.
-------------------------------------------------------------------------------
local ask
function ns.Ask(kind, text, yesText, yes, noText, no)
    -- An invite can't be found again; a suggestion waits in the window.
    if kind == "plan" and ask and ask:IsShown() and ask.kind ~= "plan" then return end
    if not ask then
        ask = CreateFrame("Frame", "TrioTimeAsk", UIParent)
        ask:SetFrameStrata("DIALOG")
        ask:SetSize(340, 130)
        ask:SetPoint("TOP", 0, -150)
        ask:EnableMouse(true)
        ask.edge = ask:CreateTexture(nil, "BACKGROUND")
        ask.edge:SetAllPoints()
        local bg = Fill(ask, "BORDER", 0.06, 0.06, 0.07)
        bg:SetPoint("TOPLEFT", 1, -1)
        bg:SetPoint("BOTTOMRIGHT", -1, 1)
        ask.text = Text(ask, 13)
        ask.text:SetPoint("TOPLEFT", 18, -18)
        ask.text:SetWidth(276)
        ask.text:SetWordWrap(true)
        ask.yes = PushButton(ask, 146, "", function()
            ask:Hide()
            if ask.onYes then ask.onYes() end
        end)
        ask.yes:SetPoint("BOTTOMLEFT", 18, 14)
        ask.no = PushButton(ask, 146, "", function()
            ask:Hide()
            if ask.onNo then ask.onNo() end
        end)
        ask.no:SetPoint("BOTTOMRIGHT", -18, 14)
        -- Puts it off: a suggestion can still be answered in the window.
        ask.later = PushButton(ask, 24, "X", function() ask:Hide() end)
        ask.later:SetPoint("TOPRIGHT", -8, -8)
    end
    ask.edge:SetColorTexture(Accent())
    ask.text:SetText(text)
    ask.yes.text:SetText(yesText)
    ask.no.text:SetText(noText)
    ask.kind, ask.onYes, ask.onNo = kind, yes, no
    ask:Show()
end

function ns.HideAsk(kind)
    if ask and ask.kind == kind then ask:Hide() end
end

-------------------------------------------------------------------------------
-- The grid
-------------------------------------------------------------------------------
local function FirstHour() return math.max(0, math.min(20, ns.DB().start or 17)) end

local function Scroll(step)
    ns.DB().start = math.max(0, math.min(20, FirstHour() + step))
    ns.Refresh()
end

local function CellTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ns.When(self.slot, 1))
    for _, m in ipairs(ns.Members()) do
        local free = m.free[self.slot]
        GameTooltip:AddDoubleLine(m.name, free and "free" or "not marked", 1, 1, 1,
            free and 0.4 or 0.66, free and 0.9 or 0.66, free and 0.4 or 0.66)
    end
    local p = ns.Plan()
    if p and self.slot >= p.slot and self.slot < p.slot + p.len then
        GameTooltip:AddLine((ns.PlanIsOn() and "Planned: " or "Suggested: ") .. ns.DungeonName(p.what), Accent())
    end
    GameTooltip:Show()
end

local function Cell(c, r)
    local b = Box(win, CW - 4, CH - 4)
    b.day, b.row = c, r
    b:SetPoint("TOPLEFT", PAD + LEFT + c * CW, -TOP - r * CH)
    b.bars = {}
    for i = 1, 3 do b.bars[i] = b:CreateTexture(nil, "ARTWORK") end
    b.text = Text(b, 12)
    b.text:SetPoint("CENTER")
    b:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" or self.slot < ns.NowSlot() then return end
        painting = not ns.Me().free[self.slot]
        ns.SetFree(self.slot, painting)
        CellTooltip(self)
    end)
    b:SetScript("OnEnter", CellTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function DrawGrid(members)
    local now, first, lock, n = ns.NowSlot(), FirstHour(), ns.Lock(), #members
    local plan = ns.Plan()
    for c = 0, 6 do
        win.days[c]:SetText(date("%a %d", ns.SlotAt(c, 12) * 3600))
    end
    for r = 0, HOURS - 1 do win.hours[r]:SetText(ns.HourText(first + r)) end
    for _, b in ipairs(win.cells) do
        b.slot = ns.SlotAt(b.day, first + b.row)
        local free = ns.FreeAt(b.slot, members)
        local all, past = n > 1 and free == n, b.slot < now
        local locked = lock and b.slot >= lock.slot and b.slot < lock.slot + lock.len
        if all then b.fill:SetColorTexture(Accent()) else b.fill:SetColorTexture(0.10, 0.10, 0.11, 1) end
        local asked = plan and b.slot >= plan.slot and b.slot < plan.slot + plan.len
        if locked or asked then b.edge:SetColorTexture(1, 1, 1, 1) else b.edge:SetColorTexture(0.26, 0.26, 0.28, 1) end
        b.text:SetText(locked and "Locked" or all and (n == 2 and "Both" or "All 3") or "")
        Font(b.text, 12, all) -- an outline makes dark letters unreadable
        if all then b.text:SetTextColor(0.08, 0.06, 0.04) else b.text:SetTextColor(1, 1, 1) end
        local w = (CW - 4 - 6 - (n - 1) * 3) / n
        for i, bar in ipairs(b.bars) do
            bar:SetShown(i <= n and not all and not locked)
            if i <= n then
                bar:ClearAllPoints()
                bar:SetPoint("TOPLEFT", 3 + (i - 1) * (w + 3), -3)
                bar:SetSize(w, CH - 10)
                if members[i].free[b.slot] then bar:SetColorTexture(ColorOf(i))
                else bar:SetColorTexture(0.17, 0.17, 0.19, 1) end
            end
        end
        b:SetAlpha(past and 0.35 or 1)
    end
    for i, l in ipairs(win.legend) do
        l:SetShown(members[i] ~= nil)
        if members[i] then
            l.dot:SetColorTexture(ColorOf(i))
            l.text:SetText(i == 1 and "You" or members[i].name)
            l:SetWidth(l.text:GetStringWidth() + 34)
        end
    end
end

-------------------------------------------------------------------------------
-- Right column: best times
-------------------------------------------------------------------------------
local function Pane(id)
    local f = CreateFrame("Frame", nil, win)
    f:SetPoint("TOPLEFT", GRID, -HEAD - 36)
    f:SetPoint("BOTTOMRIGHT", -1, 1)
    win.panes[id] = f
    return f
end

local function BuildBest()
    local f = Pane("best")
    f.rows = {}
    for i = 1, 4 do
        local b = Box(f, SIDE - 2 * PAD, 42)
        b:SetPoint("TOPLEFT", PAD, -4 - (i - 1) * 46)
        b.when = Text(b, 13)
        b.when:SetPoint("TOPLEFT", 10, -7)
        b.note = Text(b, 11, true)
        b.note:SetPoint("BOTTOMLEFT", 10, 7)
        b:SetScript("OnClick", function()
            chosen = i
            ns.Refresh()
        end)
        f.rows[i] = b
    end
    f.empty = Text(f, 12, true)
    f.empty:SetPoint("TOPLEFT", PAD, -8)
    f.empty:SetWidth(SIDE - 2 * PAD)
    f.empty:SetWordWrap(true)
    f.status = Text(f, 12)
    f.status:SetPoint("BOTTOMLEFT", PAD, 42)
    f.status:SetWidth(SIDE - 2 * PAD)
    f.status:SetWordWrap(true)
    f.go = PushButton(f, SIDE - 2 * PAD, "", function()
        if ns.Lock() then return ns.Unlock() end
        local best = ns.BestTimes(4)[chosen]
        if best then ns.SetLock(best.slot, best.len) end
    end)
    f.go:SetPoint("BOTTOMLEFT", PAD, 10)
end

local function DrawBest(members)
    local f, lock, best = win.panes.best, ns.Lock(), ns.BestTimes(4)
    if not best[chosen] then chosen = 1 end
    for i, b in ipairs(f.rows) do
        local t = best[i]
        -- The bottom row makes way for the line about the locked time.
        b:SetShown(t ~= nil and not (lock and i == 4))
        if t then
            b.when:SetText(ns.When(t.slot, t.len))
            local hours = t.len == 1 and "1 hour" or t.len .. " hours"
            b.note:SetText((t.missing == members[1] and "Only you are missing"
                or t.missing and "Without " .. t.missing.name
                or #members == 2 and "Both free" or "All three free") .. ", " .. hours)
            if i == chosen and not lock then b.edge:SetColorTexture(Accent())
            else b.edge:SetColorTexture(0.2, 0.2, 0.22, 1) end
        end
    end
    f.empty:SetShown(#best == 0)
    f.empty:SetText(#members < 2 and "Mark the hours you're free on the left, then add your buddies on the Buddies tab."
        or "No shared hours this week yet. Mark more of yours, or ask the others to.")
    local text = ""
    if lock then
        text = "Locked: " .. ns.When(lock.slot, lock.len)
        if lock.what then text = text .. "\n" .. ns.DungeonName(lock.what) end
        for i, m in ipairs(members) do
            for slot = math.max(lock.slot, ns.NowSlot()), lock.slot + lock.len - 1 do
                if not m.free[slot] then
                    text = text .. "\n" .. (i == 1 and "You haven't" or m.name .. " hasn't") .. " marked all of it."
                    break
                end
            end
        end
    end
    f.status:SetText(text)
    f.status:SetTextColor(Accent())
    f.go.text:SetText(lock and "Unlock" or "Lock in this time")
    f.go:SetShown(lock ~= nil or #best > 0)
end

-------------------------------------------------------------------------------
-- Right column: suggest a dungeon and a time
-------------------------------------------------------------------------------
local ROWS = 5
local form -- what you're about to suggest: { what, day, hour, len, top }

local function StartForm()
    local best = ns.BestTimes(4)[chosen]
    local slot = best and best.slot or ns.NowSlot() + 1
    local top = math.min(ns.DungeonForLevel(UnitLevel and UnitLevel("player") or 1), #ns.DUNGEONS - ROWS + 1)
    form = { slot = slot, len = best and math.min(best.len, 3) or 2, top = top, what = ns.DUNGEONS[top][1] }
end

local function ScrollDungeons(step)
    form.top = math.max(1, math.min(#ns.DUNGEONS - ROWS + 1, form.top + step))
    ns.Refresh()
end

-- "label  [<] value [>]"
local function Stepper(parent, y, label, step)
    local t = Text(parent, 12, true)
    t:SetPoint("TOPLEFT", PAD, y - 5)
    t:SetText(label)
    local less = PushButton(parent, 24, "<", function() step(-1) ns.Refresh() end)
    less:SetPoint("TOPLEFT", PAD + 62, y)
    local more = PushButton(parent, 24, ">", function() step(1) ns.Refresh() end)
    more:SetPoint("TOPRIGHT", -PAD + 1, y)
    local value = Text(parent, 12)
    value:SetPoint("CENTER", parent, "TOPLEFT", PAD + 62 + (SIDE - 2 * PAD - 61) / 2, y - 12)
    return value
end

local function BuildSuggest()
    local pane = Pane("suggest")
    local f = CreateFrame("Frame", nil, pane)
    f:SetAllPoints()
    pane.form = f
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) ScrollDungeons(-delta) end)
    f.rows = {}
    for i = 1, ROWS do
        local b = Box(f, SIDE - 2 * PAD, 24)
        b:SetPoint("TOPLEFT", PAD, -4 - (i - 1) * 25)
        b.name = Text(b, 12)
        b.name:SetPoint("LEFT", 8, 0)
        b.levels = Text(b, 11, true)
        b.levels:SetPoint("RIGHT", -8, 0)
        b:SetScript("OnClick", function(self)
            form.what = self.what
            ns.Refresh()
        end)
        f.rows[i] = b
    end
    PushButton(f, 109, "Lower level", function() ScrollDungeons(-ROWS) end):SetPoint("TOPLEFT", PAD, -131)
    PushButton(f, 109, "Higher level", function() ScrollDungeons(ROWS) end):SetPoint("TOPRIGHT", -PAD + 1, -131)
    -- A slot is an hour, so a day is 24 of them. Never earlier than the next hour.
    local function Move(hours)
        local slot = form.slot + hours
        if slot > ns.NowSlot() and slot < ns.SlotAt(7, 0) then form.slot = slot end
    end
    f.day = Stepper(f, -164, "Day", function(d) Move(24 * d) end)
    f.hour = Stepper(f, -192, "Start", Move)
    f.len = Stepper(f, -220, "Length", function(d) form.len = math.max(1, math.min(6, form.len + d)) end)
    f.free = Text(f, 11, true)
    f.free:SetPoint("BOTTOMLEFT", PAD, 41)
    f.go = PushButton(f, SIDE - 2 * PAD, "Suggest it", function()
        ns.Suggest(form.what, form.slot, form.len)
        form = nil
        ns.Refresh()
    end)
    f.go:SetPoint("BOTTOMLEFT", PAD, 10)

    local a = CreateFrame("Frame", nil, pane)
    a:SetAllPoints()
    pane.answer = a
    local function Line(y, size, dim)
        local t = Text(a, size, dim)
        t:SetPoint("TOPLEFT", PAD, y)
        t:SetWidth(SIDE - 2 * PAD)
        return t
    end
    a.who, a.what, a.when = Line(-8, 12, true), Line(-28, 15), Line(-50, 13)
    a.names, a.replies = {}, {}
    for i = 1, 3 do
        a.names[i] = Text(a, 13)
        a.names[i]:SetPoint("TOPLEFT", PAD, -82 - (i - 1) * 22)
        a.replies[i] = Text(a, 13)
        a.replies[i]:SetPoint("TOPRIGHT", -PAD, -82 - (i - 1) * 22)
    end
    a.on = Line(-156, 13)
    a.yes = PushButton(a, 109, "I'm in", function() ns.Reply(true) end)
    a.yes:SetPoint("BOTTOMLEFT", PAD, 66)
    a.no = PushButton(a, 109, "Can't make it", function() ns.Reply(false) end)
    a.no:SetPoint("BOTTOMRIGHT", -PAD + 1, 66)
    a.other = PushButton(a, SIDE - 2 * PAD, "Suggest something else", function()
        StartForm()
        ns.Refresh()
    end)
    a.other:SetPoint("BOTTOMLEFT", PAD, 38)
    a.off = PushButton(a, SIDE - 2 * PAD, "Call it off", ns.CancelPlan)
    a.off:SetPoint("BOTTOMLEFT", PAD, 10)
end

local function DrawSuggest(members)
    local pane, p = win.panes.suggest, ns.Plan()
    if not p and not form then StartForm() end
    pane.form:SetShown(form ~= nil)
    pane.answer:SetShown(form == nil)
    if form then
        local f = pane.form
        if form.slot <= ns.NowSlot() then form.slot = ns.NowSlot() + 1 end
        for i, b in ipairs(f.rows) do
            local d = ns.DUNGEONS[form.top + i - 1]
            b.what = d[1]
            b.name:SetText(d[2])
            b.levels:SetText(d[4] > 0 and d[3] .. "-" .. d[4] or "")
            if d[1] == form.what then
                b.edge:SetColorTexture(Accent())
                b.name:SetTextColor(Accent())
            else
                b.edge:SetColorTexture(0.2, 0.2, 0.22, 1)
                b.name:SetTextColor(1, 1, 1)
            end
        end
        f.day:SetText(date("%a %d", form.slot * 3600))
        f.hour:SetText(ns.HourText(tonumber(date("%H", form.slot * 3600))))
        f.len:SetText(form.len == 1 and "1 hour" or form.len .. " hours")
        local n = 0
        for _, m in ipairs(members) do
            local free = true
            for slot = form.slot, form.slot + form.len - 1 do free = free and m.free[slot] end
            if free then n = n + 1 end
        end
        f.free:SetText(n .. " of " .. #members .. " marked this time as free")
        return
    end
    local a, mine = pane.answer, ns.ReplyOf(ns.DB().id)
    a.who:SetText(p.by == ns.DB().id and "You suggested" or p.name .. " suggests")
    a.what:SetText(ns.DungeonName(p.what))
    a.what:SetTextColor(Accent())
    a.when:SetText(ns.When(p.slot, p.len))
    for i = 1, 3 do
        local m = members[i]
        a.names[i]:SetShown(m ~= nil)
        a.replies[i]:SetShown(m ~= nil)
        if m then
            local r = ns.ReplyOf(m.id)
            a.names[i]:SetText(i == 1 and "You" or m.name)
            a.names[i]:SetTextColor(ColorOf(i))
            a.replies[i]:SetText(r == "yes" and "in" or r == "no" and "can't make it" or "no answer yet")
            local c = r == "yes" and 1 or 0.66
            a.replies[i]:SetTextColor(c, c, c)
        end
    end
    a.on:SetText(ns.PlanIsOn() and "It's on!" or "")
    a.yes:SetShown(mine ~= "yes")
    a.no:SetShown(mine ~= "no")
end

-------------------------------------------------------------------------------
-- Right column: buddies
-------------------------------------------------------------------------------
local function BuildBuddies()
    local f = Pane("buddies")
    f.members, f.online = {}, {}
    for i = 1, 2 do
        local r = CreateFrame("Frame", nil, f)
        r:SetSize(SIDE - 2 * PAD, 24)
        r:SetPoint("TOPLEFT", PAD, -4 - (i - 1) * 28)
        r.name = Text(r, 13)
        r.name:SetPoint("LEFT")
        r.off = PushButton(r, 64, "Remove", function() ns.RemoveMember(r.id) end)
        r.off:SetPoint("RIGHT")
        f.members[i] = r
    end
    f.add = Text(f, 12, true)
    f.add:SetWidth(SIDE - 2 * PAD)
    f.add:SetWordWrap(true)
    for i = 1, 4 do
        local b = PushButton(f, SIDE - 2 * PAD, "", function(self) ns.Invite(self.kind, self.to) end)
        f.online[i] = b
    end
    f.name = Input(f, SIDE - 2 * PAD - 66, function(self)
        local name = self:GetText():match("^%s*(.-)%s*$")
        if name ~= "" then ns.Invite("WHISPER", name) end
        self:SetText("")
    end)
    f.invite = PushButton(f, 60, "Invite", function() f.name:GetScript("OnEnterPressed")(f.name) end)
    f.name:SetPoint("BOTTOMLEFT", PAD, 10)
    f.invite:SetPoint("BOTTOMRIGHT", -PAD + 1, 10)
    f.leave = PushButton(f, SIDE - 2 * PAD, "Leave this trio", function() ns.Leave() end)
    f.leave:SetPoint("BOTTOMLEFT", PAD, 10)
end

local function DrawBuddies(members)
    local f, n = win.panes.buddies, #members
    for i, r in ipairs(f.members) do
        local m = members[i + 1]
        r:SetShown(m ~= nil)
        if m then
            r.id = m.id
            r.name:SetText(m.name)
            r.name:SetTextColor(ColorOf(i + 1))
        end
    end
    local full, y = n >= 3, -8 - (n - 1) * 28
    local choices = {}
    if not full then
        for u = 1, 4 do
            local unit = "party" .. u
            if UnitExists(unit) and UnitIsPlayer(unit) then
                local name, realm = (UnitFullName or UnitName)(unit)
                choices[#choices + 1] = { "WHISPER", realm and realm ~= "" and name .. "-" .. realm or name, name }
            end
        end
        for _, p in ipairs(ns.BNetFriends()) do choices[#choices + 1] = { "BN", p.id, p.name } end
    end
    f.add:ClearAllPoints()
    f.add:SetPoint("TOPLEFT", PAD, y)
    f.add:SetText(full and "Your trio is complete."
        or #choices > 0 and "Click a friend to invite them, or type a character's name below."
        or "None of your Battle.net friends are in the game. Type a character's name below, or use a code.")
    for i, b in ipairs(f.online) do
        -- With two of you there's one line less room.
        local c = i <= 5 - n and choices[i] or nil
        b:SetShown(c ~= nil)
        if c then
            b.kind, b.to = c[1], c[2]
            b.text:SetText("Invite " .. c[3])
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", PAD, y - 38 - (i - 1) * 28)
        end
    end
    f.name:SetShown(not full)
    f.invite:SetShown(not full)
    f.leave:SetShown(n > 1)
    f.leave:ClearAllPoints()
    f.leave:SetPoint("BOTTOMLEFT", PAD, full and 10 or 40)
end

-------------------------------------------------------------------------------
-- Right column: the code for Discord
-------------------------------------------------------------------------------
local function BuildCode()
    local f = Pane("code")
    local function Note(y, text)
        local t = Text(f, 12, true)
        t:SetPoint("TOPLEFT", PAD, y)
        t:SetWidth(SIDE - 2 * PAD)
        t:SetWordWrap(true)
        t:SetText(text)
    end
    Note(-8, "Never online together? Click the box, press Ctrl+C and paste it in Discord. It has everyone's hours.")
    f.out = Input(f, SIDE - 2 * PAD)
    f.out:SetPoint("TOPLEFT", PAD, -62)
    f.out:SetScript("OnEditFocusGained", function(self)
        self:SetText(ns.Code())
        self:HighlightText()
    end)
    f.out:SetScript("OnTextChanged", function(self, typed)
        if typed then
            self:SetText(ns.Code())
            self:HighlightText()
        end
    end)
    Note(-104, "Got a code from a buddy? Paste it here. It can also add you to their trio.")
    f.paste = Input(f, SIDE - 2 * PAD - 66, function(self)
        if self:GetText() ~= "" then ns.ReadCode(self:GetText()) end
        self:SetText("")
    end)
    f.paste:SetPoint("TOPLEFT", PAD, -144)
    PushButton(f, 60, "Read", function() f.paste:GetScript("OnEnterPressed")(f.paste) end)
        :SetPoint("TOPRIGHT", -PAD + 1, -144)
end

local function DrawCode()
    local out = win.panes.code.out
    if not out:HasFocus() then
        out:SetText(ns.Code())
        out:SetCursorPosition(0)
    end
end

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------
local function BuildWindow()
    win = CreateFrame("Frame", "TrioTimeWindow", UIParent)
    win:Hide()
    win:SetSize(WIDTH, HEIGHT)
    win:SetFrameStrata("HIGH")
    win:SetToplevel(true)
    win:SetPoint("CENTER")
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:SetMovable(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", function(_, delta) Scroll(-delta) end)
    win:SetScript("OnUpdate", function()
        if painting == nil then return end
        if not IsMouseButtonDown("LeftButton") then
            painting = nil
            return
        end
        for _, b in ipairs(win.cells) do
            if b:IsMouseOver() then ns.SetFree(b.slot, painting) end
        end
    end)
    -- Escape presses the X while the window is open. Keys can't be handed out in
    -- combat, so then it's left to the game's own list of windows to close.
    UISpecialFrames[#UISpecialFrames + 1] = "TrioTimeWindow"
    local function Escape(on)
        if InCombatLockdown() then return end
        ClearOverrideBindings(win)
        if on then SetOverrideBindingClick(win, true, "ESCAPE", "TrioTimeClose", "LeftButton") end
    end
    win:SetScript("OnShow", function() Escape(true) end)
    win:SetScript("OnHide", function()
        painting = nil
        Escape(false)
    end)
    win:SetScript("OnEvent", function(_, event) Escape(event == "PLAYER_REGEN_ENABLED" and win:IsShown()) end)
    win:RegisterEvent("PLAYER_REGEN_DISABLED")
    win:RegisterEvent("PLAYER_REGEN_ENABLED")

    win.edge = win:CreateTexture(nil, "BACKGROUND")
    win.edge:SetAllPoints()
    local bg = Fill(win, "BORDER", 0.06, 0.06, 0.07)
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)
    local side = Fill(win, "BORDER", 0.09, 0.09, 0.10, 1, 1)
    side:SetPoint("TOPLEFT", GRID, -HEAD)
    side:SetPoint("BOTTOMRIGHT", -1, 1)
    local line = Fill(win, "ARTWORK", 0.2, 0.2, 0.22)
    line:SetPoint("TOPLEFT", 1, -HEAD)
    line:SetPoint("BOTTOMRIGHT", win, "TOPRIGHT", -1, -HEAD - 1)

    win.title = Text(win, 16)
    win.title:SetPoint("TOPLEFT", PAD, -12)
    win.title:SetText("TrioTime")
    local sub = Text(win, 12, true)
    sub:SetPoint("BOTTOMLEFT", win.title, "BOTTOMRIGHT", 10, 1)
    sub:SetText("The next 7 days, on your own clock")
    PushButton(win, 24, "X", function() win:Hide() end, "TrioTimeClose"):SetPoint("TOPRIGHT", -8, -8)

    win.legend, win.days, win.hours, win.cells = {}, {}, {}, {}
    for i = 1, 3 do
        local l = CreateFrame("Frame", nil, win)
        l:SetSize(80, 16)
        if i == 1 then l:SetPoint("TOPLEFT", PAD, -HEAD - 12)
        else l:SetPoint("LEFT", win.legend[i - 1], "RIGHT") end
        l.dot = l:CreateTexture(nil, "ARTWORK")
        l.dot:SetPoint("LEFT")
        l.dot:SetSize(11, 11)
        l.text = Text(l, 12)
        l.text:SetPoint("LEFT", 17, 0)
        win.legend[i] = l
    end
    for c = 0, 6 do
        win.days[c] = Text(win, 12)
        win.days[c]:SetPoint("BOTTOM", win, "TOPLEFT", PAD + LEFT + c * CW + (CW - 4) / 2, -TOP + 6)
    end
    for r = 0, HOURS - 1 do
        win.hours[r] = Text(win, 12, true)
        win.hours[r]:SetPoint("LEFT", win, "TOPLEFT", PAD, -TOP - r * CH - (CH - 4) / 2)
        for c = 0, 6 do win.cells[#win.cells + 1] = Cell(c, r) end
    end
    local earlier = PushButton(win, 60, "Earlier", function() Scroll(-3) end)
    earlier:SetPoint("BOTTOMLEFT", PAD, 9)
    local later = PushButton(win, 60, "Later", function() Scroll(3) end)
    later:SetPoint("LEFT", earlier, "RIGHT", 6, 0)
    local copy = PushButton(win, 130, "Same as last week", function()
        if ns.CopyLastWeek() == 0 then
            ns.Say("Nothing to copy: you had no hours last week on the days that are still empty.")
        end
    end)
    copy:SetPoint("BOTTOMRIGHT", win, "BOTTOMLEFT", GRID - PAD - 4, 9)
    local hint = Text(win, 11, true)
    hint:SetPoint("LEFT", later, "RIGHT", 12, 0)
    hint:SetText("Click or drag to mark your hours")

    win.tabs, win.panes = {}, {}
    for i, t in ipairs({ { "best", "Times" }, { "suggest", "Suggest" }, { "buddies", "Buddies" }, { "code", "Code" } }) do
        local b = PushButton(win, 53, t[2], function()
            page = t[1]
            form = nil
            ns.Refresh()
        end)
        b.id = t[1]
        b:SetPoint("TOPLEFT", GRID + PAD + (i - 1) * 57, -HEAD - 8)
        b:SetScript("OnLeave", ns.Refresh)
        win.tabs[i] = b
    end
    BuildBest()
    BuildSuggest()
    BuildBuddies()
    BuildCode()
end

function ns.Refresh()
    if not (win and win:IsShown()) then return end
    local members = ns.Members()
    win.edge:SetColorTexture(Accent())
    win.title:SetTextColor(Accent())
    for _, t in ipairs(win.tabs) do
        if t.id == page then
            t.edge:SetColorTexture(Accent())
            t.text:SetTextColor(Accent())
        else
            t.edge:SetColorTexture(0.32, 0.32, 0.34, 1)
            t.text:SetTextColor(1, 1, 1)
        end
    end
    DrawGrid(members)
    for id, p in pairs(win.panes) do p:SetShown(id == page) end
    if page == "best" then DrawBest(members) elseif page == "suggest" then DrawSuggest(members) elseif page == "buddies" then DrawBuddies(members) else DrawCode() end
end

function ns.Toggle()
    if not win then BuildWindow() end
    if win:IsShown() then return win:Hide() end
    win:SetScale(math.min(1, (UIParent:GetHeight() - 40) / HEIGHT, (UIParent:GetWidth() - 40) / WIDTH))
    -- A suggestion waiting for your answer comes first.
    if ns.Plan() and not ns.ReplyOf(ns.DB().id) then page = "suggest" end
    form = nil
    win:Show()
    ns.Refresh()
end

SLASH_TRIOTIME1, SLASH_TRIOTIME2 = "/trio", "/triotime"
SlashCmdList.TRIOTIME = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "" then
        ns.Toggle()
    elseif cmd == "invite" and rest ~= "" then
        ns.Invite("WHISPER", rest)
    elseif cmd == "name" and rest ~= "" then
        ns.SetName(rest)
        ns.Say("The others now see you as " .. ns.Me().name .. ".")
    elseif cmd == "leave" then
        ns.Leave()
    elseif cmd == "button" then
        ns.DB().noButton = not ns.DB().noButton or nil
        ns.UpdateMinimap()
    else
        ns.Say("/trio opens the window. Also: /trio invite Name, /trio name Name, /trio leave, /trio button.")
    end
end

-------------------------------------------------------------------------------
-- Minimap button
-------------------------------------------------------------------------------
-- EllesmereUI's minimap tucks add-on buttons into a group. TrioTime asks once to
-- keep its button on the row beside the map; grouping it again is respected.
local function EuiMinimap()
    local db = _G._EMM_DB
    local mp = db and db.profile and db.profile.minimap
    return mp and mp.enabled ~= false and mp or nil
end

local function EuiPlace()
    local mp = EuiMinimap()
    if InCombatLockdown() or not mp then return end
    if not mp.trioTimePlaced and not ns.DB().noButton then
        mp.trioTimePlaced = true
        mp.ungroupedButtons = mp.ungroupedButtons or {}
        local top = 0
        for _, n in pairs(mp.ungroupedButtons) do
            if type(n) == "number" and n > top then top = n end
        end
        mp.ungroupedButtons.TrioTimeMinimapButton = mp.ungroupedButtons.TrioTimeMinimapButton or top + 1
    end
    if _G._EMM_ApplyMinimap then pcall(_G._EMM_ApplyMinimap) end
end

local function Place()
    if EuiMinimap() then return end -- EllesmereUI lays the row out itself
    local angle, r = math.rad(ns.DB().minimapAngle or 250), Minimap:GetWidth() / 2 + 8
    minimap:ClearAllPoints()
    minimap:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function BuildMinimap()
    local b = CreateFrame("Button", "TrioTimeMinimapButton", Minimap)
    minimap = b
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b.icon = b:CreateTexture(nil, "ARTWORK") -- EllesmereUI looks for .icon
    b.icon:SetTexture(ICON)
    if EuiMinimap() then -- a plain square: EllesmereUI gives it the look of its row
        b:SetSize(28, 28)
        b.icon:SetPoint("TOPLEFT", 1, -1)
        b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
        b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    else -- round with the game's gold ring, like the other buttons on the map's edge
        b:SetSize(31, 31)
        local back = b:CreateTexture(nil, "BACKGROUND")
        back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
        back:SetSize(24, 24)
        back:SetPoint("CENTER")
        b.icon:SetSize(20, 20)
        b.icon:SetPoint("CENTER")
        b.icon:SetTexCoord(0.17, 0.91, 0.22, 0.96) -- the watch sits low in its picture
        local mask = b:CreateMaskTexture()
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(b.icon)
        b.icon:AddMaskTexture(mask)
        local ring = b:CreateTexture(nil, "OVERLAY")
        ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
        ring:SetSize(50, 50)
        ring:SetPoint("TOPLEFT")
        b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", function(self)
            self:SetScript("OnUpdate", function()
                local mx, my = Minimap:GetCenter()
                local x, y = GetCursorPosition()
                local s = Minimap:GetEffectiveScale()
                ns.DB().minimapAngle = math.deg(math.atan2(y / s - my, x / s - mx))
                Place()
            end)
        end)
        b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    end
    b:SetScript("OnClick", ns.Toggle)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("TrioTime")
        local lock, best = ns.Lock(), ns.BestTimes(1)[1]
        if lock then
            GameTooltip:AddLine("Locked: " .. (lock.what and ns.PlanText(lock) or ns.When(lock.slot, lock.len)), 1, 1, 1)
        elseif ns.Plan() then
            GameTooltip:AddLine("Suggested: " .. ns.PlanText(ns.Plan()), 1, 1, 1)
        elseif best and not best.missing then
            GameTooltip:AddLine("Best time: " .. ns.When(best.slot, best.len), 1, 1, 1)
        end
        GameTooltip:AddLine("Click to open", 0.66, 0.66, 0.66)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    Place()
end

function ns.UpdateMinimap()
    if not Minimap then return end
    local show = not ns.DB().noButton
    if not minimap then
        if not show then return end
        BuildMinimap()
    end
    minimap:SetShown(show)
    if EuiMinimap() then C_Timer.After(1, EuiPlace) end
end

-- The add-on list button by the minimap
function TrioTime_OnCompartmentClick() ns.Toggle() end
