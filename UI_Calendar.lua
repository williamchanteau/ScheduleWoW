-- ScheduleWoW v0.7: Main window, 2 top sub-tabs (Events / Dispos), Tab 1 weekly availability
-- grid (smart filterable guild heatmap + scheduled event markers), drag to create / move / resize
-- slots, Slot Editor (time steppers, roles, activities, searchable/level-filtered instance picker),
-- Guild Availability side panel (role / type / level / group-goal filters, online/group badges),
-- demo banner, expanded settings menu, and toasts with Undo.
local _, ns = ...
local L = ns.L
local Theme = ns.Theme

local UI = {}
ns.UI = UI

local C = Theme.C
local HOUR_H = Theme.HOUR_H
local TIME_W = Theme.TIME_W
local DAY_W = Theme.DAY_W
local VIEW_H = Theme.VIEW_H
local CONTENT_H = Theme.CONTENT_H
local SIDE_W = Theme.SIDE_W

local f -- main frame

---------------------------------------------------------------------------
-- Refresh scheduling & feedback
---------------------------------------------------------------------------
function UI:IsDragging()
    return (self.slotDrag ~= nil)
        or (self.grid and self.grid.drag ~= nil)
        or (ns.EventsUI and ns.EventsUI.grid and ns.EventsUI.grid.drag ~= nil)
end

-- Coalesces bursts (sync frames, several edits) into one redraw on the next tick.
function UI:RequestRefresh()
    if not f or not f:IsShown() then return end
    if self._refreshPending then return end
    if C_Timer and C_Timer.After then
        self._refreshPending = true
        C_Timer.After(0.05, function()
            UI._refreshPending = false
            UI:Refresh()
        end)
    else
        self:Refresh()
    end
end

function UI:Notify(msg, kind, actionText, actionFn)
    if self.toast and f and f:IsShown() then
        self.toast:ShowMessage(msg, kind, actionText, actionFn)
    else
        ns.Print(msg)
    end
end

function UI:ActiveGrid()
    if self.activeTab == 2 and ns.EventsUI and ns.EventsUI.grid then return ns.EventsUI.grid end
    return self.grid
end

function UI:DayIndexOf(ts)
    for i = 1, 7 do
        local d0 = self.days[i]
        if ts >= d0 and ts < Theme.AddDays(d0, 1) then return i end
    end
    return nil
end

---------------------------------------------------------------------------
-- Tab switching & week navigation
---------------------------------------------------------------------------
function UI:SelectTab(index)
    local prev = self.activeTab
    local fromGrid = self:ActiveGrid()
    local scroll = fromGrid and fromGrid:GetScroll()

    self.activeTab = index
    for i, tab in ipairs(self.tabs) do
        Theme.SetTabSelected(tab, i == index)
    end

    local isDispos = (index == 1)
    self.disposLeft:SetShown(isDispos)
    self.disposSide:SetShown(isDispos)
    if self.eventsLeft then self.eventsLeft:SetShown(not isDispos) end
    if self.eventsSide then self.eventsSide:SetShown(not isDispos) end
    if self.newEventBtn then self.newEventBtn:SetShown(not isDispos) end
    if self.newSlotBtn then self.newSlotBtn:SetShown(isDispos) end
    self.helpText:SetText(isDispos and L.HELP_DISPOS or L.HELP_EVENTS)

    self:CloseDialogs()
    self:CancelDrags()

    local toGrid = self:ActiveGrid()
    if prev and prev ~= index and toGrid then
        if scroll then toGrid:ScrollTo(scroll) end -- keep the same hours in view across tabs
        Theme.FadeIn(toGrid.holder, 0.14)
        Theme.FadeIn(isDispos and self.disposSide or self.eventsSide, 0.14)
    end
    self:Refresh()
end

function UI:CloseDialogs()
    if self.editor then self.editor:Hide() end
    if self.settingsDialog then self.settingsDialog:Hide() end
    if self.helpDialog then self.helpDialog:Hide() end
    if ns.EventsUI and ns.EventsUI.modal then ns.EventsUI.modal:Hide() end
    if ns.EventsUI and ns.EventsUI.discordDialog then ns.EventsUI.discordDialog:Hide() end
end

function UI:CancelDrags()
    if self.slotDrag then
        if self.slotDrag.block then self.slotDrag.block:SetAlpha(1) end
        self.slotDrag = nil
    end
    if self.grid then
        self.grid:CancelDrag()
        self.grid:HideGhost()
    end
    if ns.EventsUI and ns.EventsUI.grid then ns.EventsUI.grid:CancelDrag() end
end

function UI:ChangeWeek(n)
    local today = Theme.DayStart(Theme.Now())
    self.weekStart = Theme.AddDays(self.weekStart, 7 * n)
    self.selectedDay = (n > 0) and self.weekStart or math.max(self.weekStart, today)
    self.filterTime = nil
    self.grid:HideGhost()
    -- Drop the event selection when that event is not in the newly displayed week
    local E = ns.EventsUI
    if E and E.selectedEventId then
        local ev = ns:Events() and ns:Events()[E.selectedEventId]
        local weekEnd = Theme.AddDays(self.weekStart, 7)
        if not ev or ev.deleted or ev.startTs >= weekEnd or ev.endTs <= self.weekStart then
            E.selectedEventId = nil
        end
    end
    self:Refresh()
    local g = self:ActiveGrid()
    if g then Theme.FadeIn(g.sf, 0.15) end
end

function UI:SelectDay(i, seg)
    self.selectedDay = self.days[i]
    self.filterTime = seg and { s = seg.startTs, e = seg.endTs } or nil
    self:Refresh()
    if self.activeTab == 1 then Theme.FadeIn(self.sideContent, 0.15) end
end

---------------------------------------------------------------------------
-- Settings Menu (footer gear): relay trust + animations
---------------------------------------------------------------------------
local function RelayOptions()
    local opts = {
        { label = L.RELAY_MODE_GUILD, mode = "guild" },
    }
    for _, r in ipairs(ns:GetGuildRanks()) do
        opts[#opts + 1] = {
            label = string.format(L.RELAY_MODE_RANK, r.name),
            mode = "rank",
            rank = r.index,
        }
    end
    opts[#opts + 1] = { label = L.RELAY_MODE_NONE, mode = "none" }
    return opts
end

local function ApplyRelaySelection(mode, rank)
    local ok, err = ns:SetRelayTrust(mode, rank)
    if not ok then
        UI:Notify(string.format(L.RELAY_LABEL_FMT, tostring(err)), "error")
        return false
    end
    UI:Notify(string.format(L.RELAY_CURRENT, ns:DescribeRelayTrust()), "success")
    return true
end

local function ToggleMotion()
    ns.db.reduceMotion = not ns.db.reduceMotion
    UI:RequestRefresh()
end

local function ApplyUIScale(scale)
    if ns.db then ns.db.uiScale = scale end
    if f and f.SetScale then f:SetScale(scale) end
end

local function ApplyLanguage(code)
    if not ns.db then return end
    ns.db.locale = code or nil
    if ns.SetLocale then ns.SetLocale(ns.db.locale) end
    UI:Notify(string.format(L.LANG_SET, ns.locale), "info")
end

function UI:BuildSettingsItems()
    local items = {}
    if ns:GuildKey() then
        items[#items + 1] = { title = L.RELAY_SETTING_LABEL }
        for _, opt in ipairs(RelayOptions()) do
            items[#items + 1] = {
                text = opt.label,
                radio = true,
                checked = function()
                    local m, r = ns:GetRelayTrust()
                    if opt.mode == "rank" then return m == "rank" and r == opt.rank end
                    return m == opt.mode
                end,
                func = function() ApplyRelaySelection(opt.mode, opt.rank) end,
            }
        end
        items[#items + 1] = { divider = true }
    end
    items[#items + 1] = { title = L.SETTINGS }
    -- Keep Animations as the first checkbox item in Settings.
    items[#items + 1] = {
        text = L.ANIMATIONS,
        checkbox = true,
        checked = function() return not (ns.db and ns.db.reduceMotion) end,
        func = ToggleMotion,
    }
    items[#items + 1] = {
        text = L.ALERTS,
        checkbox = true,
        checked = function() return not (ns.db and ns.db.alertsOff) end,
        func = function() ns.Alerts:SetOn(ns.db.alertsOff == true) end,
    }
    items[#items + 1] = {
        text = L.RECAP,
        checkbox = true,
        checked = function() return not (ns.db and ns.db.recapOff) end,
        func = function() ns.Alerts:ToggleRecap() end,
    }
    if ns.Integration and ns.Integration.ToggleMinimap then
        items[#items + 1] = {
            text = L.SHOW_MINIMAP,
            checkbox = true,
            checked = function() return not (ns.db and ns.db.minimap and ns.db.minimap.hide) end,
            func = function() ns.Integration:ToggleMinimap() end,
        }
    end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { title = L.UI_SCALE }
    for _, sc in ipairs({ 0.85, 0.95, 1.0, 1.1 }) do
        items[#items + 1] = {
            text = string.format("%d%%", math.floor(sc * 100 + 0.5)),
            radio = true,
            checked = function() return math.abs(((ns.db and ns.db.uiScale) or 1.0) - sc) < 0.01 end,
            func = function() ApplyUIScale(sc) end,
        }
    end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { title = L.LANG_SETTING }
    for _, lo in ipairs({
        { label = L.LANG_AUTO, code = false },
        { label = L.LANG_EN,   code = "enUS" },
        { label = L.LANG_FR,   code = "frFR" },
    }) do
        items[#items + 1] = {
            text = lo.label,
            radio = true,
            checked = function()
                local cur = ns.db and ns.db.locale or false
                return cur == lo.code
            end,
            func = function() ApplyLanguage(lo.code) end,
        }
    end
    items[#items + 1] = { divider = true }
    if ns:GuildKey() and not (ns.Demo and ns.Demo:IsActive()) then
        items[#items + 1] = {
            text = L.SYNC_NOW,
            func = function()
                UI:Notify(L.SYNCING, "info")
                if ns.Comm then ns.Comm:Hello(true) end
            end,
        }
    end
    if ns.Demo then
        items[#items + 1] = {
            text = ns.Demo:IsActive() and L.HELP_DEMO_EXIT or L.HELP_DEMO,
            func = function() ns.Demo:Toggle() end,
        }
    end
    return items
end

function UI:OpenSettingsMenu(anchor)
    if Theme.ContextMenu(anchor, self:BuildSettingsItems()) then return end
    self:OpenSettingsDialog()
end

-- Last-resort settings dialog when neither MenuUtil nor UIDropDownMenu is available.
function UI:OpenSettingsDialog()
    if not self.settingsDialog then
        local dlg = Theme.CreateDialog("ScheduleWoWRelayDialog", f, L.SETTINGS, 340, 180)
        dlg:ClearAllPoints()
        dlg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -Theme.PAD_X, 40)
        dlg.rowPool = Theme.Pool(function() return Theme.Chip(dlg, "", 308, 22, nil, "LEFT") end)
        dlg.headerPool = Theme.Pool(function() return Theme.Font(dlg, "GameFontNormal", C.GOLD) end)
        self.settingsDialog = dlg
    end
    local dlg = self.settingsDialog
    if dlg:IsShown() then
        dlg:Hide()
        return
    end

    Theme.ReleaseAll(dlg.rowPool)
    Theme.ReleaseAll(dlg.headerPool)
    local y = 34
    for _, it in ipairs(self:BuildSettingsItems()) do
        if it.title then
            local h = Theme.Acquire(dlg.headerPool)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", dlg, "TOPLEFT", 18, -y)
            h:SetText(it.title)
            y = y + 20
        elseif it.divider then
            y = y + 6
        else
            local b = Theme.Acquire(dlg.rowPool)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", dlg, "TOPLEFT", 16, -y)
            local on = it.checked and it.checked()
            local mark = on and Theme.Icon(Theme.ICON.CHECK, 14) or "|TInterface\\Buttons\\UI-CheckBox-Up:14:14|t"
            b.txt:SetText(mark .. " " .. it.text)
            Theme.SetChipActive(b, on)
            b:SetScript("OnClick", function()
                it.func()
                if not it.checkbox then dlg:Hide() else dlg:Hide() UI:OpenSettingsDialog() end
            end)
            y = y + 26
        end
    end
    dlg:SetHeight(math.max(110, y + 14))
    dlg:Show()
end

---------------------------------------------------------------------------
-- Quick guide (? button, first opening, /sw help)
---------------------------------------------------------------------------
local HELP_W, HELP_TEXT_W = 460, 420

function UI:CreateHelpDialog()
    local dlg = Theme.CreateDialog("ScheduleWoWHelpDialog", f, L.HELP_TITLE, HELP_W, 460)
    dlg.lines = {}
    local prev
    for _, step in ipairs(L.HELP_STEPS) do
        local head = Theme.Font(dlg, "GameFontNormal", C.GOLD)
        head:SetJustifyH("LEFT")
        head:SetWidth(HELP_TEXT_W)
        head:SetText(step[1])
        if prev then
            head:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -10)
        else
            head:SetPoint("TOPLEFT", dlg, "TOPLEFT", 20, -36)
        end
        local body = Theme.Font(dlg, "GameFontHighlightSmall")
        body:SetJustifyH("LEFT")
        body:SetWidth(HELP_TEXT_W)
        body:SetText(step[2])
        body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -3)
        dlg.lines[#dlg.lines + 1] = head
        dlg.lines[#dlg.lines + 1] = body
        prev = body
    end

    local note = Theme.Font(dlg, "GameFontHighlightSmall", C.TEXT_MUTED)
    note:SetJustifyH("LEFT")
    note:SetWidth(HELP_TEXT_W)
    note:SetText(L.HELP_NOTE)
    note:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -14)
    dlg.lines[#dlg.lines + 1] = note

    dlg.demoBtn = CreateFrame("Button", nil, dlg, "UIPanelButtonTemplate")
    dlg.demoBtn:SetSize(150, 24)
    dlg.demoBtn:SetPoint("BOTTOMLEFT", 18, 16)
    dlg.demoBtn:SetScript("OnClick", function()
        dlg:Hide()
        if ns.Demo then ns.Demo:Toggle() end
    end)

    local closeBtn = CreateFrame("Button", nil, dlg, "UIPanelButtonTemplate")
    closeBtn:SetSize(96, 24)
    closeBtn:SetPoint("BOTTOMRIGHT", -18, 16)
    closeBtn:SetText(L.CLOSE)
    closeBtn:SetScript("OnClick", function() dlg:Hide() end)

    self.helpDialog = dlg
    return dlg
end

-- Fits the dialog to the wrapped text (font metrics differ between clients and languages).
local function FitHelpHeight(dlg)
    local h = 36
    for i, fs in ipairs(dlg.lines) do
        local gap = (i == #dlg.lines) and 14 or ((i % 2 == 1) and 10 or 3)
        h = h + (fs:GetStringHeight() or 0) + gap
    end
    dlg:SetHeight(math.max(300, math.floor(h + 56)))
end

function UI:OpenHelp()
    self:Create()
    if not f:IsShown() then self:Toggle() end
    local dlg = self.helpDialog or self:CreateHelpDialog()
    dlg.demoBtn:SetText((ns.Demo and ns.Demo:IsActive()) and L.HELP_DEMO_EXIT or L.HELP_DEMO)
    FitHelpHeight(dlg)
    dlg:Show()
end

function UI:ToggleHelp()
    if self.helpDialog and self.helpDialog:IsShown() then
        self.helpDialog:Hide()
    else
        self:OpenHelp()
    end
end

function UI:UpdateSettingsButton()
    local btn = self.settingsBtn
    if not btn then return end
    local inGuild = (ns:GuildKey() ~= nil)
    Theme.SetBorderColor(btn.bd, inGuild and C.BORDER or C.BORDER_SOFT, inGuild and 0.80 or 0.55)
end

---------------------------------------------------------------------------
-- Window Creation
---------------------------------------------------------------------------
function UI:Create()
    if f then return end

    f = Theme.CreateMainWindow("ScheduleWoWFrame", L.TITLE, Theme.FRAME_W, Theme.FRAME_H)
    self.frame = f
    self.filterRole = 0      -- 0 = All, or bitmask 1/2/4
    self.filterCat = 0       -- 0 = All, or bitmask 1/2/4
    self.filterLevel = "all" -- "all" | "near" | "60"
    self.groupTarget = 5     -- 5 | 10 | 20
    self.filterTime = nil    -- { s, e } from a clicked heat segment

    if ns.db and ns.db.uiScale and f.SetScale then
        f:SetScale(ns.db.uiScale)
    end

    -- Remembered position (only once the player moved the window)
    local pos = ns.db and ns.db.window
    if pos and pos.point then
        f:ClearAllPoints()
        f:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    end
    f:HookScript("OnDragStop", function(selfF)
        local point, _, relPoint, x, y = selfF:GetPoint(1)
        if point and ns.db then
            ns.db.window = { point = point, relPoint = relPoint, x = x, y = y }
        end
    end)

    -- Top sub-tabs
    local tabBarY = -58
    local tabSep = Theme.Tex(f, "ARTWORK", C.BORDER, 0.85)
    tabSep:SetHeight(1)
    tabSep:SetPoint("TOPLEFT", f, "TOPLEFT", Theme.PAD_X, tabBarY)
    tabSep:SetPoint("TOPRIGHT", f, "TOPRIGHT", -Theme.PAD_X, tabBarY)

    -- Indexes stay 1 = Availability, 2 = Events; only the display order puts Events first.
    self.tabs = {}
    local tab2 = Theme.CreateTopTab(f, "ScheduleWoWTab2", L.TAB_EVENTS, 2, function(i) UI:SelectTab(i) end)
    tab2:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 68, tabBarY)
    local tab1 = Theme.CreateTopTab(f, "ScheduleWoWTab1", L.TAB_DISPOS, 1, function(i) UI:SelectTab(i) end)
    tab1:SetPoint("BOTTOMLEFT", tab2, "BOTTOMRIGHT", 4, 0)
    self.tabs[1], self.tabs[2] = tab1, tab2

    -- "+ New Event" (Events tab) & "+ Add Slot" (Availability tab)
    local newEvBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    newEvBtn:SetSize(176, 22)
    newEvBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -Theme.PAD_X, -32)
    newEvBtn:SetText(L.NEW_EVENT)
    newEvBtn:SetScript("OnClick", function()
        if ns.EventsUI then ns.EventsUI:OpenCreateModal() end
    end)
    newEvBtn:Hide()
    self.newEventBtn = newEvBtn

    local newSlotBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    newSlotBtn:SetSize(176, 22)
    newSlotBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -Theme.PAD_X, -32)
    newSlotBtn:SetText(L.NEW_AVAILABILITY)
    newSlotBtn:SetScript("OnClick", function() UI:OpenQuickNewSlot() end)
    newSlotBtn:Hide()
    self.newSlotBtn = newSlotBtn

    -- Visible [DEMO] pill + Exit button in the header bar while demo mode is active
    local demoBanner = CreateFrame("Frame", nil, f)
    demoBanner:SetSize(134, 22)
    demoBanner:SetPoint("LEFT", tab1, "RIGHT", 14, 1)
    Theme.Tex(demoBanner, "BACKGROUND", { 0.42, 0.28, 0.06, 0.94 }):SetAllPoints()
    Theme.Border(demoBanner, C.BORDER_GOLD, 0.95)
    local demoLbl = Theme.Font(demoBanner, "GameFontNormalSmall", C.GOLD)
    demoLbl:SetPoint("LEFT", 8, 0)
    demoLbl:SetText(L.DEMO_BADGE)
    local demoExit = Theme.Chip(demoBanner, L.DEMO_EXIT_SHORT, 58, 18, function()
        if ns.Demo then ns.Demo:Stop() end
    end)
    demoExit:SetPoint("RIGHT", -2, 0)
    demoBanner:EnableMouse(true)
    demoBanner:SetScript("OnEnter", function(selfB)
        GameTooltip:SetOwner(selfB, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L.DEMO_BADGE_TIP, 1, 0.9, 0.6, true)
        GameTooltip:Show()
    end)
    demoBanner:SetScript("OnLeave", function() GameTooltip:Hide() end)
    demoBanner:Hide()
    self.demoBanner = demoBanner

    -- Week navigation bar (mouse wheel over it changes week)
    local navTopY = -62
    local navBar = CreateFrame("Frame", nil, f)
    navBar:SetPoint("TOPLEFT", f, "TOPLEFT", Theme.PAD_X, navTopY)
    navBar:SetSize(Theme.LEFT_W, 28)
    Theme.Tex(navBar, "BACKGROUND", C.BG_PANEL, 0.92):SetAllPoints()
    Theme.Border(navBar, C.BORDER, 0.85)
    navBar:EnableMouseWheel(true)
    navBar:SetScript("OnMouseWheel", function(_, delta)
        if delta < 0 and UI.nextB:IsEnabled() then
            UI:ChangeWeek(1)
        elseif delta > 0 and UI.prevB:IsEnabled() then
            UI:ChangeWeek(-1)
        end
    end)
    self.navBar = navBar

    self.weekLabel = Theme.Font(navBar, "GameFontNormalLarge", C.GOLD)
    self.weekLabel:SetPoint("LEFT", navBar, "LEFT", 10, 0)

    self.nextB = Theme.ArrowButton(navBar, "next", 26)
    self.nextB:SetPoint("RIGHT", navBar, "RIGHT", -2, 0)
    self.nextB:SetScript("OnClick", function() UI:ChangeWeek(1) end)

    self.prevB = Theme.ArrowButton(navBar, "prev", 26)
    self.prevB:SetPoint("RIGHT", self.nextB, "LEFT", 0, 0)
    self.prevB:SetScript("OnClick", function() UI:ChangeWeek(-1) end)

    local todayB = CreateFrame("Button", nil, navBar, "UIPanelButtonTemplate")
    todayB:SetSize(104, 22)
    todayB:SetText(L.TODAY)
    todayB:SetPoint("RIGHT", self.prevB, "LEFT", -6, 0)
    todayB:SetScript("OnClick", function()
        local changed = UI.weekStart ~= Theme.WeekStart(Theme.Now())
        UI.weekStart = Theme.WeekStart(Theme.Now())
        UI.selectedDay = Theme.DayStart(Theme.Now())
        UI.filterTime = nil
        UI:Refresh()
        if changed then Theme.FadeIn(UI:ActiveGrid().sf, 0.15) end
        UI:ScrollToNow(true)
    end)

    -- Clickable day headers (with guild count / event count badges)
    local headerY = -92
    local dayHeaderBar = CreateFrame("Frame", nil, f)
    dayHeaderBar:SetPoint("TOPLEFT", f, "TOPLEFT", Theme.PAD_X, headerY)
    dayHeaderBar:SetSize(Theme.LEFT_W, 26)
    Theme.Tex(dayHeaderBar, "BACKGROUND", C.BG_PANEL, 0.94):SetAllPoints()
    Theme.Border(dayHeaderBar, C.BORDER, 0.85)

    self.headers = {}
    for i = 1, 7 do
        local h = CreateFrame("Button", nil, dayHeaderBar)
        h:SetSize(DAY_W, 24)
        h:SetPoint("TOPLEFT", dayHeaderBar, "TOPLEFT", 3 + TIME_W + (i - 1) * DAY_W, -1)
        h.bg = Theme.Tex(h, "BACKGROUND", C.BG_CARD, 0.80)
        h.bg:SetAllPoints()
        h.bg:Hide()
        h.hl = Theme.Tex(h, "BACKGROUND", C.BG_CARD_HOVER, 0.45, 1)
        h.hl:SetAllPoints()
        h.hl:SetAlpha(0)
        local sepL = Theme.Tex(h, "BORDER", C.BORDER, 0.60)
        sepL:SetWidth(1)
        sepL:SetPoint("TOPLEFT", 0, 0)
        sepL:SetPoint("BOTTOMLEFT", 0, 0)
        if i == 7 then
            local sepR = Theme.Tex(h, "BORDER", C.BORDER, 0.60)
            sepR:SetWidth(1)
            sepR:SetPoint("TOPRIGHT", 0, 0)
            sepR:SetPoint("BOTTOMRIGHT", 0, 0)
        end
        h.text = Theme.Font(h, "GameFontHighlightSmall")
        h.text:SetPoint("CENTER")
        h.badge = Theme.Font(h, "GameFontNormalSmall", C.GOLD)
        h.badge:SetPoint("RIGHT", -3, 0)
        h.sel = Theme.Tex(h, "OVERLAY", C.GOLD, 0.95)
        h.sel:SetHeight(2)
        h.sel:SetPoint("BOTTOMLEFT", 4, 0)
        h.sel:SetPoint("BOTTOMRIGHT", -4, 0)
        h:SetScript("OnEnter", function(selfH) Theme.HoverIn(selfH.hl) end)
        h:SetScript("OnLeave", function(selfH) Theme.HoverOut(selfH.hl) end)
        h:SetScript("OnClick", function()
            if ns.EventsUI and UI.activeTab == 2 then
                ns.EventsUI.selectedEventId = nil
                ns.EventsUI.filterDay = (ns.EventsUI.filterDay == UI.days[i]) and nil or UI.days[i]
            end
            UI:SelectDay(i)
        end)
        self.headers[i] = h
    end

    -- Left inset (grids) & right inset (side panels)
    local leftInset = Theme.CreateInset(f)
    leftInset:SetPoint("TOPLEFT", f, "TOPLEFT", Theme.PAD_X, headerY - 26)
    leftInset:SetSize(Theme.LEFT_W, VIEW_H + 8)
    self.leftInset = leftInset

    local rightInset = Theme.CreateInset(f)
    rightInset:SetPoint("TOPLEFT", f, "TOPLEFT", Theme.PAD_X + Theme.LEFT_W + Theme.GAP, navTopY)
    rightInset:SetSize(SIDE_W, VIEW_H + 64)
    self.rightInset = rightInset

    self:CreateDisposGrid(leftInset)
    self:CreateDisposSide(rightInset)
    if ns.EventsUI and ns.EventsUI.Create then
        ns.EventsUI:Create(self, leftInset, rightInset)
    end

    -- Footer: help line, sync indicator, settings gear
    local footerSep = Theme.Tex(f, "ARTWORK", C.BORDER_SOFT, 0.65)
    footerSep:SetHeight(1)
    footerSep:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", Theme.PAD_X, 34)
    footerSep:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -Theme.PAD_X, 34)

    local gear = CreateFrame("Button", nil, f)
    gear:SetSize(24, 22)
    gear:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -Theme.PAD_X, 8)
    gear.bg = Theme.Tex(gear, "BACKGROUND", C.BG_CARD, 0.90)
    gear.bg:SetAllPoints()
    gear.hl = Theme.Tex(gear, "ARTWORK", C.HOVER, 0.12)
    gear.hl:SetAllPoints()
    gear.hl:SetAlpha(0)
    gear.bd = Theme.Border(gear, C.BORDER, 0.80)
    gear.icon = gear:CreateTexture(nil, "OVERLAY")
    gear.icon:SetSize(15, 15)
    gear.icon:SetPoint("CENTER")
    gear.icon:SetTexture("Interface\\Buttons\\UI-OptionsButton")
    gear:SetScript("OnClick", function(selfBtn) UI:OpenSettingsMenu(selfBtn) end)
    gear:SetScript("OnEnter", function(selfBtn)
        Theme.HoverIn(selfBtn.hl)
        Theme.SetBorderColor(selfBtn.bd, C.BORDER_GOLD, 0.95)
        GameTooltip:SetOwner(selfBtn, "ANCHOR_TOPLEFT")
        GameTooltip:AddLine(L.SETTINGS, 1, 0.82, 0)
        if ns:GuildKey() then
            GameTooltip:AddLine(string.format(L.RELAY_LABEL_FMT, ns:DescribeRelayTrust()), 1, 1, 1, true)
            GameTooltip:AddLine(L.RELAY_SETTING_HELP, 0.75, 0.78, 0.85, true)
        else
            GameTooltip:AddLine(L.NOT_IN_GUILD, 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", function(selfBtn)
        Theme.HoverOut(selfBtn.hl)
        UI:UpdateSettingsButton()
        GameTooltip:Hide()
    end)
    self.settingsBtn = gear

    -- "?" quick guide, left of the gear
    local helpBtn = CreateFrame("Button", nil, f)
    helpBtn:SetSize(24, 22)
    helpBtn:SetPoint("RIGHT", gear, "LEFT", -4, 0)
    helpBtn.bg = Theme.Tex(helpBtn, "BACKGROUND", C.BG_CARD, 0.90)
    helpBtn.bg:SetAllPoints()
    helpBtn.hl = Theme.Tex(helpBtn, "ARTWORK", C.HOVER, 0.12)
    helpBtn.hl:SetAllPoints()
    helpBtn.hl:SetAlpha(0)
    helpBtn.bd = Theme.Border(helpBtn, C.BORDER, 0.80)
    helpBtn.txt = Theme.Font(helpBtn, "GameFontNormal", C.GOLD)
    helpBtn.txt:SetPoint("CENTER", 0, 0)
    helpBtn.txt:SetText("?")
    helpBtn:SetScript("OnClick", function() UI:ToggleHelp() end)
    helpBtn:SetScript("OnEnter", function(selfBtn)
        Theme.HoverIn(selfBtn.hl)
        Theme.SetBorderColor(selfBtn.bd, C.BORDER_GOLD, 0.95)
        GameTooltip:SetOwner(selfBtn, "ANCHOR_TOPLEFT")
        GameTooltip:AddLine(L.HELP_BUTTON_TIP, 1, 0.82, 0)
        GameTooltip:Show()
    end)
    helpBtn:SetScript("OnLeave", function(selfBtn)
        Theme.HoverOut(selfBtn.hl)
        Theme.SetBorderColor(selfBtn.bd, C.BORDER, 0.80)
        GameTooltip:Hide()
    end)
    self.helpBtn = helpBtn

    self.syncLabel = Theme.Font(f, "GameFontNormalSmall", C.CYAN)
    self.syncLabel:SetPoint("RIGHT", helpBtn, "LEFT", -10, 0)
    self.syncLabel:SetText(L.SYNC_ACTIVE)
    self.syncLabel:Hide()
    self.syncPulse = Theme.Pulse(self.syncLabel, 0.35, 1, 0.6)

    self.helpText = Theme.Font(f, "GameFontHighlightSmall", C.TEXT_MUTED)
    self.helpText:SetPoint("LEFT", f, "BOTTOMLEFT", Theme.PAD_X + 4, 19)
    self.helpText:SetPoint("RIGHT", helpBtn, "LEFT", -96, 0)
    self.helpText:SetJustifyH("LEFT")
    self.helpText:SetWordWrap(false)
    self.helpText:SetText(L.HELP_DISPOS)

    -- Toast (floats above the bottom of the grids)
    self.toast = Theme.CreateToast(f)
    self.toast:SetPoint("BOTTOM", f, "BOTTOM", 0, 48)

    self:UpdateSettingsButton()

    -- Drag driving, sync indicator, periodic refresh
    local acc, syncAcc = 0, 0
    f:SetScript("OnUpdate", function(_, elapsed)
        UI.grid:Update(elapsed)
        if ns.EventsUI and ns.EventsUI.grid then ns.EventsUI.grid:Update(elapsed) end
        if UI.slotDrag then UI:UpdateSlotDrag(elapsed) end
        if UI._deferredRefresh and not UI:IsDragging() then
            UI._deferredRefresh = false
            UI:Refresh()
        end
        syncAcc = syncAcc + elapsed
        if syncAcc > 0.5 then
            syncAcc = 0
            UI:UpdateSyncIndicator()
        end
        acc = acc + elapsed
        if acc > 30 then
            acc = 0
            UI:Refresh()
        end
    end)

    f:SetScript("OnShow", function()
        Theme.PlayEntrance(f, 10)
        UI:Refresh()
        -- First opening on this account: show the quick guide once.
        if ns.db and not ns.db.helpSeen then
            ns.db.helpSeen = true
            UI:OpenHelp()
        end
        if not UI.scrolled then
            UI.scrolled = true
            if C_Timer and C_Timer.After then
                C_Timer.After(0, function() UI:ScrollToNow(false) end)
            end
        end
    end)

    f:SetScript("OnHide", function()
        UI:CloseDialogs()
        UI:CancelDrags()
        if UI.toast then UI.toast:Hide() end
    end)

    self:SelectTab(self.eventsLeft and 2 or 1) -- Events is the first tab
end

function UI:UpdateSyncIndicator()
    local busy = (ns.Comm and ns.Comm.QueueSize and ns.Comm:QueueSize() > 0)
        or (ns.lastSyncActivity and GetTime() - ns.lastSyncActivity < 2)
    if busy then
        if not self.syncLabel:IsShown() then self.syncLabel:Show() end
        self.syncPulse:Start()
    elseif self.syncLabel:IsShown() then
        self.syncPulse:Stop()
        self.syncLabel:Hide()
    end
end

---------------------------------------------------------------------------
-- Tab 1 Left: Weekly Availability Grid
---------------------------------------------------------------------------
function UI:CreateDisposGrid(parent)
    local g = Theme.CreateWeekGrid(parent, {
        minMinutes = 15,
        previewBg = C.SLOT_BG,
        previewBorder = C.SLOT_BORDER,
        heatHint = L.HEAT_HINT,
        onBeginDrag = function()
            if UI.editor and UI.editor:IsShown() then UI.editor:Hide() end
        end,
        onClick = function(i, seg) UI:SelectDay(i, seg) end,
        onCreate = function(i, lo, hi) UI:OnGridCreate(i, lo, hi) end,
    })
    self.grid = g
    self.disposLeft = g.holder
    self.sf, self.content, self.setScroll, self.cols = g.sf, g.content, g.setScroll, g.cols
    self.blockPool = Theme.Pool(function() return UI:CreateSlotBlock() end)
end

-- Opens the slot editor for a sensible default time on the currently selected day.
function UI:OpenQuickNewSlot()
    local now = Theme.Now()
    local d0 = self.selectedDay or Theme.DayStart(now)
    if d0 < Theme.DayStart(now) then d0 = Theme.DayStart(now) end
    local s = ns.WallClock(d0, 20 * 60)
    local e = ns.WallClock(d0, 23 * 60)
    if s <= now then
        s = math.ceil((now + 900) / 900) * 900
        e = s + 2 * 3600
    end
    if s > now + ns.MAX_AHEAD then self:Notify(L.TOO_FAR, "error") return end
    self:OpenEditor(nil, s, e)
end

function UI:DuplicateSlot(rec, days)
    if not rec or rec.deleted then return end
    local now = Theme.Now()
    local d0 = Theme.DayStart(rec.startTs)
    local startMin = ns.MinuteOfDay(rec.startTs, d0)
    local dur = rec.endTs - rec.startTs
    local newStart = ns.WallClock(Theme.AddDays(d0, days), startMin)
    local newEnd = newStart + dur
    if newStart > now + ns.MAX_AHEAD then
        self:Notify(L.TOO_FAR, "error")
        return
    end
    local roles = (rec.roles or 0) > 0 and rec.roles or (ns.db.lastRoles or ns.ROLE_DPS)
    local res = ns:AddMySlot(newStart, newEnd, {
        roles = roles, cats = rec.cats, instances = rec.instances, customText = rec.customText,
    })
    if res then
        -- The copy may be in a week that is not on screen: say where it went.
        self:Notify(string.format(L.SLOT_COPIED, Theme.DayHeader(newStart) .. " " .. Theme.HM(newStart)), "success")
    end
end

function UI:OpenSlotMenu(block)
    local rec = block.rec
    if not rec then return end
    local items = {
        { title = Theme.HM(rec.startTs) .. " - " .. Theme.HM(rec.endTs) },
        { text = L.EDIT, func = function() UI:OpenEditor(rec) end },
        { text = L.DUPLICATE_TOMORROW, func = function() UI:DuplicateSlot(rec, 1) end },
        { text = L.DUPLICATE_NEXT_WEEK, func = function() UI:DuplicateSlot(rec, 7) end },
        { divider = true },
        { text = L.DELETE, func = function() UI:DeleteSlotWithUndo(rec, block) end },
    }
    if not Theme.ContextMenu(block, items) then
        self:OpenEditor(rec)
    end
end

-- Validates a drag-created range and opens the editor in draft mode.
function UI:OnGridCreate(i, lo, hi)
    local d0 = self.days[i]
    local s = ns.WallClock(d0, math.floor(lo + 0.5))
    local e = ns.WallClock(d0, math.floor(hi + 0.5))
    local now = Theme.Now()
    if e <= now then self:Notify(L.PAST, "error") return end
    if s < now then s = math.ceil(now / ns.QUARTER) * ns.QUARTER end
    if e <= s then self:Notify(L.PAST, "error") return end
    if s > now + ns.MAX_AHEAD then self:Notify(L.TOO_FAR, "error") return end
    self.selectedDay = d0
    self:OpenEditor(nil, s, e)
end

local function MakeHandle(block, edge)
    local h = CreateFrame("Frame", nil, block)
    h:SetHeight(5)
    if edge == "top" then
        h:SetPoint("TOPLEFT", 0, 0)
        h:SetPoint("TOPRIGHT", -16, 0)
    else
        h:SetPoint("BOTTOMLEFT", 0, 0)
        h:SetPoint("BOTTOMRIGHT", 0, 0)
    end
    h.line = Theme.Tex(h, "OVERLAY", { 1, 1, 1 }, 0.85)
    h.line:SetHeight(2)
    h.line:SetPoint(edge == "top" and "TOPLEFT" or "BOTTOMLEFT", 4, 0)
    h.line:SetPoint(edge == "top" and "TOPRIGHT" or "BOTTOMRIGHT", -4, 0)
    h.line:SetAlpha(0)
    h:EnableMouse(true)
    h:SetScript("OnEnter", function(selfH) Theme.HoverIn(selfH.line) end)
    h:SetScript("OnLeave", function(selfH) Theme.HoverOut(selfH.line) end)
    h:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then UI:BeginSlotDrag(block, edge) end
    end)
    h:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then UI:EndSlotDrag() end
    end)
    return h
end

function UI:CreateSlotBlock()
    local b = CreateFrame("Button", nil, self.content)
    b:SetFrameLevel(self.grid.baseLevel + 10)
    b.bg = Theme.Tex(b, "BACKGROUND", C.SLOT_BG, C.SLOT_BG[4])
    b.bg:SetAllPoints()
    b.hl = Theme.Tex(b, "ARTWORK", { 1, 1, 1 }, 0.10)
    b.hl:SetAllPoints()
    b.hl:SetAlpha(0)
    b.flash = Theme.Tex(b, "OVERLAY", { 1, 1, 1 }, 0.6)
    b.flash:SetAllPoints()
    b.flash:SetAlpha(0)
    b.bd = Theme.Border(b, C.SLOT_BORDER, 0.92)

    b.time = Theme.Font(b, "GameFontHighlightSmall")
    b.time:SetPoint("TOPLEFT", 4, -3)
    b.time:SetJustifyH("LEFT")
    b.time:SetWordWrap(false)

    b.meta = Theme.Font(b, "GameFontNormalSmall", C.TEXT_LIGHT)
    b.meta:SetPoint("TOPLEFT", b.time, "BOTTOMLEFT", 0, -2)
    b.meta:SetJustifyH("LEFT")
    b.meta:SetWordWrap(false)

    -- Delete (shown on hover only)
    local okX, x = pcall(CreateFrame, "Button", nil, b, "UIPanelCloseButton")
    if not okX or not x then
        x = CreateFrame("Button", nil, b)
        local xt = Theme.Font(x, "GameFontHighlightSmall")
        xt:SetPoint("CENTER")
        xt:SetText("x")
    end
    x:SetSize(16, 16)
    x:SetPoint("TOPRIGHT", 1, 1)
    x:SetScript("OnClick", function()
        if b.rec then UI:DeleteSlotWithUndo(b.rec, b) end
    end)
    x:Hide()
    b.x = x

    b.topH = MakeHandle(b, "top")
    b.botH = MakeHandle(b, "bottom")

    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnMouseDown", function(selfBtn, button)
        selfBtn._suppressClick = false
        if button == "LeftButton" then UI:BeginSlotDrag(selfBtn, "move") end
    end)
    b:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then UI:EndSlotDrag() end
    end)
    b:SetScript("OnClick", function(selfBtn, button)
        if selfBtn._suppressClick then
            selfBtn._suppressClick = false
            return
        end
        if not selfBtn.rec then return end
        if button == "RightButton" then
            UI:OpenSlotMenu(selfBtn)
        else
            UI:OpenEditor(selfBtn.rec)
        end
    end)

    Theme.HoverGroup(b, function(selfBtn)
        Theme.HoverIn(selfBtn.hl)
        selfBtn.x:SetShown(selfBtn.canShowDelete and not UI:IsDragging())
        local r = selfBtn.rec
        if not r or UI:IsDragging() then return end
        GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
        GameTooltip:AddLine(Theme.HM(r.startTs) .. " - " .. Theme.HM(r.endTs), 1, 0.82, 0)
        if r.roles and r.roles > 0 then
            GameTooltip:AddLine(ns.RoleIconsInline(r.roles, 13) .. "  " .. ns.RolesText(r.roles), 0.9, 0.95, 1)
        end
        local summary = ns.Instances:FormatSlotSummary(r.cats, r.instances, r.customText, false)
        if summary ~= "" then
            GameTooltip:AddLine(summary, 1, 1, 1, true)
        end
        GameTooltip:AddLine(L.TOOLTIP_SLOT, 0.6, 0.65, 0.72, true)
        GameTooltip:Show()
    end, function(selfBtn)
        Theme.HoverOut(selfBtn.hl)
        selfBtn.x:Hide()
        GameTooltip:Hide()
    end, { b.x, b.topH, b.botH })
    return b
end

function UI:SetHeaderBadges(counts)
    for i, h in ipairs(self.headers) do
        local n = counts and counts[i] or 0
        h.badge:SetText(n > 0 and n or "")
        local reserve = n > 0 and h.badge:GetStringWidth() + 5 or 0
        h.text:ClearAllPoints()
        h.text:SetPoint("CENTER", -reserve / 2, 0)
        if h.text:GetStringWidth() + reserve > DAY_W - 6 then
            h.text:SetText(L.DAYS[i] .. " " .. date("*t", self.days[i]).day)
        end
    end
end

function UI:RenderSlots()
    Theme.ReleaseAll(self.blockPool)
    local slots = ns:Slots()
    local g = self.grid
    if not slots then
        g:RenderHeat(self.days, nil)
        self:SetHeaderBadges(nil)
        g:SetHint(nil)
        return
    end

    -- "What changed since I last looked": flash new / edited records (not on first draw)
    local seed = (self.seenSlots == nil)
    local seen = self.seenSlots or {}
    self.seenSlots = seen
    local function IsNew(r) return not seed and seen[r.id] ~= r.rev end

    local mine = 0
    for i, col in ipairs(self.cols) do
        local d0 = self.days[i]
        local d1 = Theme.AddDays(d0, 1)
        local len = d1 - d0
        local items = {}
        for _, r in pairs(slots) do
            if not r.deleted and r.author == ns.me and r.startTs < d1 and r.endTs > d0 then
                items[#items + 1] = { id = r.id, startTs = math.max(r.startTs, d0), endTs = math.min(r.endTs, d1), rec = r }
            end
        end

        Theme.LayoutLanes(items)
        local availW = DAY_W - 4
        for _, it in ipairs(items) do
            local r = it.rec
            mine = mine + 1
            local y0 = (it.startTs - d0) / len * CONTENT_H
            local y1 = (it.endTs - d0) / len * CONTENT_H
            local h = math.max(1, y1 - y0)
            local xOff, laneW = Theme.LaneBounds(it, availW)

            local b = Theme.Acquire(self.blockPool)
            b.rec = r
            b.dayIndex = i
            b:SetAlpha(1)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", col, "TOPLEFT", xOff, -y0)
            b:SetSize(laneW, h)
            b.x:Hide()
            b.canShowDelete = h >= 22 and laneW >= 32
            Theme.SetGridTime(b.time, r.startTs, r.endTs, h >= 17 and laneW - (b.canShowDelete and 20 or 7) or 0)
            local roleStr = (r.roles or 0) > 0 and (ns.RoleIconsInline(r.roles, 11) .. " ") or ""
            b.meta:SetWidth(math.max(1, laneW - 7))
            b.meta:SetText(roleStr .. ns.Instances:FormatSlotSummary(r.cats, r.instances, r.customText, true))
            b.meta:SetShown(b.time:IsShown() and h >= 32)
            -- Resize handles only on real edges (not on the midnight cut of a multi-day slot)
            b.topH:SetShown(r.startTs >= d0 and h >= 17 and laneW >= 28)
            b.botH:SetShown(r.endTs <= d1 and h >= 17 and laneW >= 18)
            if IsNew(r) then Theme.Flash(b.flash) end
        end
    end

    local perDay = g:RenderHeat(self.days, slots, {
        exclude = ns.me,
        maxAlpha = 0.26,
        filterRole = self.filterRole,
        filterCat = self.filterCat,
        filterLevel = self.filterLevel,
        groupTarget = self.groupTarget,
        isNew = IsNew,
    })
    g:RenderEventMarkers(self.days, ns:Events())
    self:SetHeaderBadges(perDay)
    -- Remember only what this week actually displays, and forget records that no longer exist
    local wStart, wEnd = self.days[1], Theme.AddDays(self.days[7], 1)
    for id, r in pairs(slots) do
        if not r.deleted and r.startTs < wEnd and r.endTs > wStart then seen[id] = r.rev end
    end
    for id in pairs(seen) do
        if not slots[id] then seen[id] = nil end
    end

    g:SetHint(mine == 0 and L.EMPTY_WEEK_HINT or nil)
end

-- Accepts a record or an id; always resolves the CURRENT record (sync may have replaced the table).
function UI:DeleteSlotWithUndo(recOrId, block)
    local id = type(recOrId) == "table" and recOrId.id or recOrId
    local slots = ns:Slots()
    local rec = slots and slots[id]
    if not rec or rec.deleted or rec.author ~= ns.me then return end
    if block then self.grid:FadeOutRegion(block, C.SLOT_BG) end
    local copy = {
        startTs = rec.startTs,
        endTs = rec.endTs,
        roles = rec.roles,
        cats = rec.cats,
        instances = {},
        customText = rec.customText,
    }
    for i, instId in ipairs(rec.instances or {}) do copy.instances[i] = instId end
    if ns:DeleteMySlot(id) then
        -- The editor must not stay open on a slot that no longer exists
        local ed = self.editor
        if ed and ed.recId == id and ed:IsShown() then ed:Hide() end
        local undone = false
        local store = ns:GuildStore() -- Undo restores into the same data set (demo vs real guild)
        self:Notify(L.SLOT_DELETED, "info", L.UNDO, function()
            if undone or ns:GuildStore() ~= store then return end
            undone = true
            if copy.endTs <= Theme.Now() then
                UI:Notify(L.PAST, "error")
                return
            end
            local roles = (copy.roles or 0) > 0 and copy.roles or (ns.db.lastRoles or ns.ROLE_DPS)
            -- Re-created meanwhile (same time range and content)? Then there is nothing to restore.
            local criteria = { roles = roles, cats = copy.cats, instances = copy.instances, customText = copy.customText }
            for _, r in pairs(ns:Slots() or {}) do
                if r.author == ns.me and not r.deleted and r.startTs <= copy.startTs and r.endTs >= copy.endTs
                    and ns.SlotsHaveSameCriteria(r, criteria)
                then
                    UI:Notify(L.SLOT_SAVED, "success")
                    return
                end
            end
            ns:AddMySlot(copy.startTs, copy.endTs, {
                roles = roles,
                cats = copy.cats,
                instances = copy.instances,
                customText = copy.customText,
            })
        end)
    end
end

---------------------------------------------------------------------------
-- Drag to move / resize my slots (15-min snap on wall-clock minutes; move can change day)
---------------------------------------------------------------------------
function UI:BeginSlotDrag(block, mode)
    local r = block.rec
    if not r or r.author ~= ns.me or self.slotDrag then return end
    local x, y = GetCursorPosition()
    local s = block:GetEffectiveScale()
    -- Day boundaries are cached once per drag (no per-frame date arithmetic)
    local d0s, d1s = {}, {}
    for i = 1, 7 do
        d0s[i] = self.days[i]
        d1s[i] = Theme.AddDays(self.days[i], 1)
    end
    local baseDay = Theme.DayStart(r.startTs)
    self.slotDrag = {
        block = block, rec = r, mode = mode,
        x = x / s, y = y / s, activated = false,
        grabMin = self.grid:CursorMinute(), grabDay = block.dayIndex, lastCol = block.dayIndex,
        origStart = r.startTs, origEnd = r.endTs, origRev = r.rev,
        dur = r.endTs - r.startTs, baseDay = baseDay, origMin = ns.MinuteOfDay(r.startTs, baseDay),
        d0s = d0s, d1s = d1s,
    }
end

function UI:UpdateSlotDrag(elapsed)
    local d = self.slotDrag
    if not d then return end
    if not IsMouseButtonDown("LeftButton") then
        self:EndSlotDrag()
        return
    end
    if not d.activated then
        local x, y = GetCursorPosition()
        local s = d.block:GetEffectiveScale()
        if math.abs(x / s - d.x) < 4 and math.abs(y / s - d.y) < 4 then return end
        d.activated = true
        d.block:SetAlpha(0.35)
        d.block.x:Hide()
        GameTooltip:Hide()
        if self.editor and self.editor:IsShown() then self.editor:Hide() end
    end

    self.grid:AutoScroll(elapsed)
    local m = self.grid:CursorMinute()
    local Q = 15
    local ci, snapped = d.grabDay, nil
    if d.mode == "move" then
        ci = self.grid:ColumnAtCursor() or d.lastCol
        d.lastCol = ci
        snapped = math.floor((m - d.grabMin) / Q + 0.5) * Q -- minutes moved
    else
        snapped = math.floor(m / Q + 0.5) * Q -- wall-clock minute of the dragged edge
    end
    -- Nothing to redo while the snapped cursor position (which already includes any scroll) is unchanged
    if d.lastSnap == snapped and d.lastCi == ci then return end
    d.lastSnap, d.lastCi = snapped, ci

    local newStart, newEnd
    if d.mode == "move" then
        local target = Theme.AddDays(d.baseDay, ci - d.grabDay)
        newStart = ns.WallClock(target, d.origMin + snapped)
        newEnd = newStart + d.dur
    elseif d.mode == "top" then
        newStart = ns.WallClock(d.d0s[d.grabDay], snapped)
        newStart = math.min(newStart, d.origEnd - Q * 60)
        newStart = math.max(newStart, d.origEnd - ns.MAX_LEN)
        newEnd = d.origEnd
    else
        newStart = d.origStart
        newEnd = ns.WallClock(d.d0s[d.grabDay], snapped)
        newEnd = math.max(newEnd, d.origStart + Q * 60)
        newEnd = math.min(newEnd, d.origStart + ns.MAX_LEN)
    end
    d.newStart, d.newEnd = newStart, newEnd

    local probe = (d.mode == "bottom") and (newEnd - 1) or newStart
    local j
    for k = 1, 7 do
        if probe >= d.d0s[k] and probe < d.d1s[k] then j = k break end
    end
    if j then
        local d0, d1 = d.d0s[j], d.d1s[j]
        local lo = ns.MinuteOfDay(math.max(newStart, d0), d0)
        local hi = (newEnd >= d1) and 1440 or ns.MinuteOfDay(newEnd, d0)
        self.grid:ShowPreview(j, lo, hi, Theme.HM(newStart) .. " - " .. Theme.HM(newEnd))
    else
        self.grid:HidePreview()
    end
end

function UI:EndSlotDrag()
    local d = self.slotDrag
    if not d then return end
    self.slotDrag = nil
    self.grid:HidePreview()
    d.block:SetAlpha(1)
    if not d.activated then return end
    d.block._suppressClick = true -- OnClick follows OnMouseUp: don't open the editor after a drag

    local s, e = d.newStart, d.newEnd
    if not s or (s == d.origStart and e == d.origEnd) then return end

    -- The record may have been replaced / deleted by sync while dragging: resolve it by id
    local slots = ns:Slots()
    local r = slots and slots[d.rec.id]
    if not r or r.deleted or r.rev ~= d.origRev then
        self:Notify(L.SLOT_CHANGED, "error")
        return
    end

    local now = Theme.Now()
    if e <= now then self:Notify(L.PAST, "error") return end
    -- Only a moved start is clamped to "now": resizing the bottom edge of an ongoing slot keeps its start
    if d.mode ~= "bottom" and s < now then
        s = math.ceil(now / ns.QUARTER) * ns.QUARTER
        if d.mode == "move" then e = s + d.dur end -- a move preserves the duration
    end
    if e <= s then self:Notify(L.PAST, "error") return end
    if e - s > ns.MAX_LEN then self:Notify(L.SLOT_TOO_LONG, "error") return end
    if s > now + ns.MAX_AHEAD then self:Notify(L.TOO_FAR, "error") return end

    local ok = ns:UpdateMySlot(r, {
        roles = (r.roles or 0) > 0 and r.roles or (ns.db.lastRoles or ns.ROLE_DPS),
        cats = r.cats,
        instances = r.instances,
        customText = r.customText,
        startTs = s,
        endTs = e,
    })
    if ok then self:Notify(L.SLOT_SAVED, "success") end
end

---------------------------------------------------------------------------
-- Tab 1 Right: Guild Availability Side Panel
---------------------------------------------------------------------------
function UI:CreateDisposSide(parent)
    local side = CreateFrame("Frame", nil, parent)
    side:SetPoint("TOPLEFT", 4, -4)
    side:SetPoint("BOTTOMRIGHT", -4, 4)
    self.disposSide = side

    self.sideTitle = Theme.Font(side, "GameFontNormalLarge", C.GOLD)
    self.sideTitle:SetPoint("TOPLEFT", 8, -8)
    self.sideTitle:SetText(L.GUILD_LIST)

    self.sideSummary = Theme.Font(side, "GameFontHighlightSmall")
    self.sideSummary:SetPoint("TOPRIGHT", -8, -11)
    self.sideSummary:SetJustifyH("RIGHT")

    self.sideDate = Theme.Font(side, "GameFontHighlightSmall", C.TEXT_MUTED)
    self.sideDate:SetPoint("TOPLEFT", self.sideTitle, "BOTTOMLEFT", 0, -2)

    self.timeChip = Theme.Chip(side, "", 130, 18, function()
        UI.filterTime = nil
        UI.grid:HideGhost()
        UI:Refresh()
        Theme.FadeIn(UI.sideContent, 0.15)
    end)
    self.timeChip:SetPoint("TOPRIGHT", -8, -26)
    self.timeChip.tooltip = L.TIME_FILTER_TIP
    Theme.SetChipActive(self.timeChip, true, C.GUILD_HEAT)
    self.timeChip:Hide()

    local roleLbl = Theme.Font(side, "GameFontHighlightSmall", C.TEXT_MUTED)
    roleLbl:SetPoint("TOPLEFT", 8, -50)
    roleLbl:SetText(L.FILTER_ROLE)

    local function OnFilterChanged()
        UI:UpdateFilterButtons()
        UI:RenderSlots()
        UI:RenderGuildList()
        Theme.FadeIn(UI.sideContent, 0.15)
    end

    self.roleFilterBtns = {}
    local roleOpts = {
        { bit = 0, label = L.ALL, w = 44 },
        { bit = ns.ROLE_TANK, label = ns.RoleIconsInline(ns.ROLE_TANK, 12) .. " " .. L.ROLE_TANK, w = 64 },
        { bit = ns.ROLE_HEAL, label = ns.RoleIconsInline(ns.ROLE_HEAL, 12) .. " " .. L.ROLE_HEAL, w = 64 },
        { bit = ns.ROLE_DPS,  label = ns.RoleIconsInline(ns.ROLE_DPS, 12)  .. " " .. L.ROLE_DPS,  w = 64 },
    }
    local rx = 48
    for idx, opt in ipairs(roleOpts) do
        local b = Theme.Chip(side, opt.label, opt.w, 20, function()
            UI.filterRole = opt.bit
            OnFilterChanged()
        end)
        b:SetPoint("TOPLEFT", rx, -46)
        b.bit = opt.bit
        self.roleFilterBtns[idx] = b
        rx = rx + opt.w + 4
    end

    local catLbl = Theme.Font(side, "GameFontHighlightSmall", C.TEXT_MUTED)
    catLbl:SetPoint("TOPLEFT", 8, -74)
    catLbl:SetText(L.FILTER_CAT)

    self.catFilterBtns = {}
    local catOpts = {
        { bit = 0, label = L.ALL, w = 44 },
        { bit = ns.CAT_EXP,      label = L.EXP,      w = 66 },
        { bit = ns.CAT_DUNGEONS, label = L.DUNGEONS, w = 72 },
        { bit = ns.CAT_RAIDS,    label = L.RAIDS,    w = 54 },
    }
    local cx = 48
    for idx, opt in ipairs(catOpts) do
        local b = Theme.Chip(side, opt.label, opt.w, 20, function()
            UI.filterCat = opt.bit
            OnFilterChanged()
        end)
        b:SetPoint("TOPLEFT", cx, -70)
        b.bit = opt.bit
        self.catFilterBtns[idx] = b
        cx = cx + opt.w + 4
    end

    -- Row 3: Level bracket filter + full-group target size (5p / 10p / 20p), aligned to x=296
    local lvlLbl = Theme.Font(side, "GameFontHighlightSmall", C.TEXT_MUTED)
    lvlLbl:SetPoint("TOPLEFT", 8, -98)
    lvlLbl:SetText(L.FILTER_LEVEL)

    self.levelFilterBtns = {}
    local lvlOpts = {
        { key = "all",  label = L.LEVEL_ALL,  w = 34 },
        { key = "near", label = L.LEVEL_NEAR, w = 52 },
        { key = "60",   label = L.LEVEL_60,   w = 24 },
    }
    local lx = 48
    for idx, opt in ipairs(lvlOpts) do
        local b = Theme.Chip(side, opt.label, opt.w, 18, function()
            UI.filterLevel = opt.key
            OnFilterChanged()
        end)
        b:SetPoint("TOPLEFT", lx, -95)
        b.key = opt.key
        self.levelFilterBtns[idx] = b
        lx = lx + opt.w + 2
    end

    self.goalBtns = {}
    local gx = 205
    for idx, sz in ipairs({ 5, 10, 20 }) do
        local b = Theme.Chip(side, string.format(L.PLAYERS_SHORT, sz), 29, 18, function()
            UI.groupTarget = sz
            OnFilterChanged()
        end)
        b:SetPoint("TOPLEFT", gx, -95)
        b.size = sz
        self.goalBtns[idx] = b
        gx = gx + 31
    end

    local goalLbl = Theme.Font(side, "GameFontHighlightSmall", C.TEXT_MUTED)
    goalLbl:SetPoint("RIGHT", self.goalBtns[1], "LEFT", -4, 0)
    goalLbl:SetText(L.GROUP_TARGET)

    local sep = Theme.Tex(side, "ARTWORK", C.BORDER, 0.7)
    sep:SetHeight(1)
    sep:SetPoint("TOPLEFT", 6, -118)
    sep:SetPoint("TOPRIGHT", -6, -118)

    local sf, content, sb, setScroll, updateThumb = Theme.CreateScrollArea(side, 56)
    sf:SetPoint("TOPLEFT", 6, -122)
    sf:SetPoint("BOTTOMRIGHT", -22, 6)
    content:SetWidth(SIDE_W - 36)
    sb:SetPoint("TOPRIGHT", side, "TOPRIGHT", -4, -124)
    sb:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -4, 8)
    self.sideSf, self.sideContent, self.sideSetScroll, self.sideUpdateThumb = sf, content, setScroll, updateThumb

    self.sideEmpty = Theme.Font(side, "GameFontDisableSmall")
    self.sideEmpty:SetPoint("TOP", side, "TOP", 0, -160)
    self.sideEmpty:SetWidth(SIDE_W - 36)
    self.sideEmpty:SetJustifyH("CENTER")

    self.guildRowPool = Theme.Pool(function() return UI:CreateGuildRow() end)
    self:UpdateFilterButtons()
end

function UI:UpdateFilterButtons()
    for _, b in ipairs(self.roleFilterBtns or {}) do
        Theme.SetChipActive(b, self.filterRole == b.bit)
    end
    for _, b in ipairs(self.catFilterBtns or {}) do
        Theme.SetChipActive(b, self.filterCat == b.bit)
    end
    for _, b in ipairs(self.levelFilterBtns or {}) do
        Theme.SetChipActive(b, self.filterLevel == b.key)
    end
    for _, b in ipairs(self.goalBtns or {}) do
        Theme.SetChipActive(b, self.groupTarget == b.size, C.GROUP_OK)
    end
end

function UI:CreateGuildRow()
    local row = CreateFrame("Frame", nil, self.sideContent)
    row:SetSize(SIDE_W - 38, 52)
    row.bg = Theme.Tex(row, "BACKGROUND", C.BG_CARD, 0.90)
    row.bg:SetAllPoints()
    row.hl = Theme.Tex(row, "ARTWORK", C.HOVER, 0.09)
    row.hl:SetAllPoints()
    row.hl:SetAlpha(0)
    row.bd = Theme.Border(row, C.BORDER_SOFT, 0.65)
    row:EnableMouse(true)

    row.name = Theme.Font(row, "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", 6, -5)
    row.name:SetWidth(SIDE_W - 148)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.timeAndRoles = Theme.Font(row, "GameFontNormalSmall", C.GOLD)
    row.timeAndRoles:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.timeAndRoles:SetWidth(SIDE_W - 148)
    row.timeAndRoles:SetJustifyH("LEFT")
    row.timeAndRoles:SetWordWrap(false)

    row.details = Theme.Font(row, "GameFontDisableSmall", C.TEXT_MUTED)
    row.details:SetPoint("TOPLEFT", row.timeAndRoles, "BOTTOMLEFT", 0, -2)
    row.details:SetWidth(SIDE_W - 50)
    row.details:SetJustifyH("LEFT")
    row.details:SetWordWrap(false)

    row.inv = Theme.SmallButton(row, L.INVITE, 60, 20)
    row.inv:SetPoint("TOPRIGHT", -44, -5)
    row.inv:SetScript("OnClick", function() ns.InvitePlayer(row.who) end)
    row.inv:SetAlpha(0.80)

    row.inGroupTag = Theme.Font(row, "GameFontNormalSmall", C.SUCCESS)
    row.inGroupTag:SetPoint("TOPRIGHT", -46, -8)
    row.inGroupTag:SetText(L.IN_GROUP_TAG)
    row.inGroupTag:Hide()

    row.msg = Theme.SmallButton(row, L.WHISPER, 38, 20)
    row.msg:SetPoint("LEFT", row.inv, "RIGHT", 2, 0)
    row.msg:SetScript("OnClick", function() ns.WhisperPlayer(row.who) end)
    row.msg:SetAlpha(0.80)

    -- Click: scroll the grid to this player's slot
    row:SetScript("OnMouseUp", function(selfRow, button)
        if button == "LeftButton" and selfRow.rec then UI:ShowRowGhost(selfRow.rec, true) end
    end)

    Theme.HoverGroup(row, function(selfRow)
        Theme.HoverIn(selfRow.hl)
        selfRow.inv:SetAlpha(1)
        selfRow.msg:SetAlpha(1)
        local r = selfRow.rec
        if not r then return end
        UI:ShowRowGhost(r, false)
        GameTooltip:SetOwner(selfRow, "ANCHOR_LEFT")
        GameTooltip:AddLine(ns.FormatPlayerName(r.author, r.class, r.level), 1, 1, 1)
        GameTooltip:AddLine(Theme.HM(r.startTs) .. " - " .. Theme.HM(r.endTs), 1, 0.82, 0)
        if r.roles and r.roles > 0 then
            GameTooltip:AddLine(ns.RoleIconsInline(r.roles, 13) .. "  " .. ns.RolesText(r.roles), 0.9, 0.95, 1)
        end
        local summary = ns.Instances:FormatSlotSummary(r.cats, r.instances, r.customText, false)
        if summary ~= "" then
            GameTooltip:AddLine(summary, 0.85, 0.88, 0.94, true)
        end
        GameTooltip:Show()
    end, function(selfRow)
        Theme.HoverOut(selfRow.hl)
        selfRow.inv:SetAlpha(0.80)
        selfRow.msg:SetAlpha(0.80)
        UI.grid:HideGhost()
        GameTooltip:Hide()
    end, { row.inv, row.msg })
    return row
end

function UI:ShowRowGhost(rec, reveal)
    local i = self:DayIndexOf(self.selectedDay)
    if i then self.grid:ShowGhost(i, self.selectedDay, rec.startTs, rec.endTs, reveal) end
end

function UI:RenderGuildList()
    Theme.ReleaseAll(self.guildRowPool)
    self.sideDate:SetText(Theme.LongDate(self.selectedDay))

    local ft = self.filterTime
    if ft then
        local chip = self.timeChip
        chip.txt:SetText(Theme.Icon(Theme.ICON.CLOCK, 12) .. " " .. Theme.HM(ft.s) .. " - " .. Theme.HM(ft.e) .. "  " .. Theme.Color("MUTED", "x"))
        chip:SetWidth((chip.txt:GetStringWidth() or 110) + 16)
        chip:Show()
    else
        self.timeChip:Hide()
    end

    local slots = ns:Slots()
    if not slots then
        self.sideSummary:SetText("")
        self.sideEmpty:SetText(L.NOT_IN_GUILD)
        self.sideEmpty:Show()
        self.sideContent:SetHeight(10)
        self.sideUpdateThumb()
        return
    end

    local d0 = self.selectedDay
    local d1 = Theme.AddDays(d0, 1)
    local fs, fe = d0, d1
    if ft then fs, fe = ft.s, ft.e end
    local allDay, filtered = 0, {}
    local who = {}
    for _, r in pairs(slots) do
        if not r.deleted and r.author ~= ns.me and r.startTs < d1 and r.endTs > d0 then
            allDay = allDay + 1
            local roleOk = (self.filterRole == 0) or ns.HasBit(r.roles, self.filterRole)
            local catOk = (self.filterCat == 0) or ns.HasBit(r.cats, self.filterCat)
            local lvlOk = Theme.MatchesLevelFilter(r.level, self.filterLevel)
            local timeOk = r.startTs < fe and r.endTs > fs
            if roleOk and catOk and lvlOk and timeOk then
                filtered[#filtered + 1] = r
                who[r.author] = bit.bor(who[r.author] or 0, r.roles or 0)
            end
        end
    end

    -- Summary: distinct players + role capabilities
    local n = 0
    local counts = { [ns.ROLE_TANK] = 0, [ns.ROLE_HEAL] = 0, [ns.ROLE_DPS] = 0 }
    for _, roles in pairs(who) do
        n = n + 1
        for _, role in ipairs(ns.ROLES) do
            if ns.HasBit(roles, role.bit) then counts[role.bit] = counts[role.bit] + 1 end
        end
    end
    local icons = Theme.RoleCountsIcons(counts, 12)
    self.sideSummary:SetText(n > 0 and (string.format(L.SIDE_SUMMARY, n) .. "   " .. icons) or "")
    local available = SIDE_W - 32 - self.sideTitle:GetStringWidth()
    if n > 0 and self.sideSummary:GetStringWidth() > available then
        self.sideSummary:SetText(string.format(L.PLAYERS_SHORT, n) .. "  " .. Theme.RoleCountsIcons(counts, 11, " "))
        if self.sideSummary:GetStringWidth() > available then
            self.sideSummary:SetText(string.format(L.SIDE_SUMMARY, n))
        end
    end

    table.sort(filtered, function(a, b)
        if a.startTs ~= b.startTs then return a.startTs < b.startTs end
        return a.author < b.author
    end)

    local inGroupSet = ns.GetCurrentGroupMembersSet()
    local y = 0
    for _, r in ipairs(filtered) do
        local row = Theme.Acquire(self.guildRowPool)
        row.rec = r
        row.who = r.author
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.sideContent, "TOPLEFT", 0, -y)
        local online = ns:IsPlayerOnline(r.author)
        local dot = ""
        if online == true then
            dot = Theme.Color("ONLINE", "• ")
        elseif online == false then
            dot = Theme.Color("OFFLINE", "• ")
        end
        row.name:SetText(dot .. ns.FormatPlayerName(r.author, r.class, r.level))
        local roleIcons = (r.roles or 0) > 0 and (ns.RoleIconsInline(r.roles, 13) .. "  ") or ""
        row.timeAndRoles:SetText(roleIcons .. Theme.HM(r.startTs) .. " - " .. Theme.HM(r.endTs))
        row.details:SetText(ns.Instances:FormatSlotSummary(r.cats, r.instances, r.customText, false))
        local grouped = inGroupSet[r.author] == true
        row.inGroupTag:SetShown(grouped)
        row.inv:SetShown(not grouped)
        row.inv:SetEnabled(online ~= false)
        row:SetAlpha(online == false and 0.62 or 1)
        y = y + 56
    end

    self.sideContent:SetHeight(math.max(10, y))
    self.sideUpdateThumb()

    if allDay == 0 then
        self.sideEmpty:SetText(L.NOBODY)
        self.sideEmpty:Show()
    elseif #filtered == 0 then
        self.sideEmpty:SetText(L.NOBODY_FILTER)
        self.sideEmpty:Show()
    else
        self.sideEmpty:Hide()
    end
end

---------------------------------------------------------------------------
-- Full Refresh (shared header + active tab only)
---------------------------------------------------------------------------
function UI:Refresh()
    if not f or not f:IsShown() then return end
    if self:IsDragging() then
        self._deferredRefresh = true -- redraw after the drag (pooled frames are in use)
        return
    end

    local use24 = Theme.RefreshClockFormat()
    if self._clock24 ~= use24 then
        self._clock24 = use24
        self.grid:RefreshHourLabels()
        if ns.EventsUI and ns.EventsUI.grid then ns.EventsUI.grid:RefreshHourLabels() end
    end

    local now = Theme.Now()
    local today = Theme.DayStart(now)
    local minWeek = Theme.WeekStart(now)
    if not self.weekStart or self.weekStart < minWeek then self.weekStart = minWeek end
    self.days = self.days or {}
    for i = 1, 7 do self.days[i] = Theme.AddDays(self.weekStart, i - 1) end
    if not self.selectedDay or self.selectedDay < self.days[1] or self.selectedDay > self.days[7] then
        self.selectedDay = (today >= self.days[1] and today <= self.days[7]) and today or self.days[1]
    end
    local ft = self.filterTime
    if ft and (ft.e <= self.selectedDay or ft.s >= Theme.AddDays(self.selectedDay, 1)) then
        self.filterTime = nil
    end

    if self.demoBanner then
        self.demoBanner:SetShown(ns.Demo ~= nil and ns.Demo:IsActive())
    end

    self.weekLabel:SetText(Theme.WeekRange(self.days[1], self.days[7]))
    self.prevB:SetEnabled(self.weekStart > minWeek)
    self.nextB:SetEnabled(Theme.AddDays(self.weekStart, 7) <= now + ns.MAX_AHEAD)

    for i, h in ipairs(self.headers) do
        h.text:SetText(Theme.DayHeader(self.days[i]))
        local isToday = (self.days[i] == today)
        local isSelected = (self.days[i] == self.selectedDay)
        if isToday then
            h.text:SetTextColor(C.GOLD[1], C.GOLD[2], C.GOLD[3])
        elseif isSelected then
            h.text:SetTextColor(1, 1, 1)
        else
            h.text:SetTextColor(C.TEXT_MUTED[1], C.TEXT_MUTED[2], C.TEXT_MUTED[3])
        end
        h.sel:SetShown(isSelected)
        h.bg:SetShown(isSelected)
    end

    self:UpdateSettingsButton()
    local blocked = (ns:GuildKey() == nil) and L.NOT_IN_GUILD or nil
    self.newEventBtn:SetEnabled(not blocked)
    if self.newSlotBtn then self.newSlotBtn:SetEnabled(not blocked) end

    if self.activeTab == 2 and ns.EventsUI and ns.EventsUI.Refresh then
        ns.EventsUI:Refresh(now, today, blocked)
        return
    end
    self.grid:UpdateTimeOverlays(self.days, now, today, self.selectedDay)
    self.grid:SetBlocked(blocked)
    self:RenderSlots()
    self:RenderGuildList()
end

function UI:ScrollToNow(smooth)
    local hour = tonumber(date("%H", Theme.Now())) or 18
    local target = math.max(0, (hour - 2) * HOUR_H)
    if self.grid then self.grid:ScrollTo(target, smooth and self.activeTab == 1) end
    if ns.EventsUI and ns.EventsUI.grid then ns.EventsUI.grid:ScrollTo(target, smooth and self.activeTab == 2) end
end

---------------------------------------------------------------------------
-- Slot Editor (time steppers + roles + activities + instance picker + custom text)
---------------------------------------------------------------------------
local ED_FULL_H, ED_SHORT_H = 576, 304

function UI:CreateEditor()
    local ed = Theme.CreateDialog("ScheduleWoWSlotEditor", f, L.YOUR_SLOT, 404, ED_FULL_H)
    -- Offset cleanly below the main window's Close button so the two red X buttons never collide.
    ed:ClearAllPoints()
    ed:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -42)
    ed.selectedInstances = {}
    ed.instTab = "dungeon"
    ed.instFilterText = ""
    ed.instMyLevelOnly = false

    ed.when = Theme.Font(ed, "GameFontNormal", C.GOLD)
    ed.when:SetPoint("TOP", ed, "TOP", 0, -32)

    -- Time steppers (balanced widths)
    local startLbl = Theme.Font(ed, "GameFontNormalSmall", C.TEXT_MUTED)
    startLbl:SetPoint("TOPLEFT", 18, -58)
    startLbl:SetText(L.EVENT_START)
    ed.startStep = Theme.Stepper(ed, 78, function()
        -- never stretch the slot beyond MAX_LEN by moving the start earlier
        if ed.startMin >= 15 and ed.endMin - (ed.startMin - 15) <= ns.MAX_LEN / 60 then
            ed.startMin = ed.startMin - 15
        end
        UI:RefreshEditorTimes()
    end, function()
        if ed.startMin + 15 <= 1425 then
            ed.startMin = ed.startMin + 15
            if ed.endMin <= ed.startMin then ed.endMin = ed.startMin + 15 end
        end
        UI:RefreshEditorTimes()
    end)
    ed.startStep:SetPoint("LEFT", startLbl, "RIGHT", 6, 0)

    local endLbl = Theme.Font(ed, "GameFontNormalSmall", C.TEXT_MUTED)
    endLbl:SetPoint("LEFT", ed.startStep, "RIGHT", 14, 0)
    endLbl:SetText(L.EVENT_END)
    ed.endStep = Theme.Stepper(ed, 92, function()
        if ed.endMin - 15 > ed.startMin then ed.endMin = ed.endMin - 15 end
        UI:RefreshEditorTimes()
    end, function()
        if ed.endMin + 15 <= ed.startMin + ns.MAX_LEN / 60 then ed.endMin = ed.endMin + 15 end
        UI:RefreshEditorTimes()
    end)
    ed.endStep:SetPoint("LEFT", endLbl, "RIGHT", 6, 0)

    -- Roles section
    local roleTitle = Theme.Font(ed, "GameFontNormal", C.GOLD)
    roleTitle:SetPoint("TOPLEFT", 18, -86)
    roleTitle:SetText(L.ROLES)

    ed.roleChecks = {}
    for k, roleInfo in ipairs(ns.ROLES) do
        local cb = Theme.CreateRoleCheckbox(ed, roleInfo)
        cb:SetPoint("TOPLEFT", 16 + (k - 1) * 118, -104)
        cb:HookScript("OnClick", function() Theme.ClearDialogError(ed) end)
        ed.roleChecks[k] = cb
    end

    -- Activities section
    local catTitle = Theme.Font(ed, "GameFontNormal", C.GOLD)
    catTitle:SetPoint("TOPLEFT", 18, -138)
    catTitle:SetText(L.ACTIVITIES)

    ed.catChecks = {}
    for k, cat in ipairs(ns.CATS) do
        local cb = CreateFrame("CheckButton", nil, ed, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        if cb.SetHitRectInsets then cb:SetHitRectInsets(0, -72, 0, 0) end
        cb:SetPoint("TOPLEFT", 16 + (k - 1) * 118, -156)
        local t = Theme.Font(cb, "GameFontHighlightSmall")
        t:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        t:SetText(L[cat.label])
        cb.bit = cat.bit
        cb:SetScript("OnClick", function()
            Theme.ClearDialogError(ed)
            UI:RebuildInstancePicker()
        end)
        ed.catChecks[k] = cb
    end

    -- Instance multi-selector with Dungeons/Raids sub-tabs, live search, and "My level" toggle
    local instInset = Theme.CreateInset(ed)
    instInset:SetPoint("TOPLEFT", 16, -190)
    instInset:SetPoint("TOPRIGHT", -16, -190)
    instInset:SetHeight(268)
    ed.instInset = instInset

    ed.instTabDung = Theme.Chip(instInset, L.DUNGEONS, 174, 20, function()
        ed.instTab = "dungeon"
        UI:RebuildInstancePicker()
    end)
    ed.instTabDung:SetPoint("TOPLEFT", 8, -7)

    ed.instTabRaid = Theme.Chip(instInset, L.RAIDS, 174, 20, function()
        ed.instTab = "raid"
        UI:RebuildInstancePicker()
    end)
    ed.instTabRaid:SetPoint("LEFT", ed.instTabDung, "RIGHT", 6, 0)

    local searchBox = CreateFrame("EditBox", nil, instInset, "InputBoxTemplate")
    searchBox:SetSize(246, 20)
    searchBox:SetPoint("TOPLEFT", 14, -32)
    searchBox:SetAutoFocus(false)
    searchBox:SetMaxLetters(32)
    searchBox:SetScript("OnEscapePressed", function(sb) sb:ClearFocus() end)
    searchBox:SetScript("OnEnterPressed", function(sb) sb:ClearFocus() end)
    local searchPh = Theme.Font(searchBox, "GameFontDisableSmall", C.TEXT_MUTED)
    searchPh:SetPoint("LEFT", 4, 0)
    searchPh:SetText(L.SEARCH_HINT)
    searchBox:SetScript("OnTextChanged", function(sb)
        local txt = sb:GetText() or ""
        searchPh:SetShown(txt == "")
        ed.instFilterText = txt:lower()
        UI:RebuildInstancePicker()
    end)
    ed.instSearch = searchBox

    ed.instLevelBtn = Theme.Chip(instInset, L.MY_LEVEL_ONLY, 90, 20, function()
        ed.instMyLevelOnly = not ed.instMyLevelOnly
        UI:RebuildInstancePicker()
    end)
    ed.instLevelBtn:SetPoint("LEFT", searchBox, "RIGHT", 8, 0)

    local isf, icontent, isb, isetScroll, iupdateThumb = Theme.CreateScrollArea(instInset, 26)
    isf:SetPoint("TOPLEFT", 6, -58)
    isf:SetPoint("BOTTOMRIGHT", -22, 6)
    icontent:SetWidth(338)
    isb:SetPoint("TOPRIGHT", instInset, "TOPRIGHT", -4, -58)
    isb:SetPoint("BOTTOMRIGHT", instInset, "BOTTOMRIGHT", -4, 6)
    ed.instSf, ed.instContent, ed.instSetScroll, ed.instUpdateThumb = isf, icontent, isetScroll, iupdateThumb

    ed.instHeaderPool = Theme.Pool(function()
        local fs = Theme.Font(icontent, "GameFontNormalSmall", C.GOLD)
        fs:SetJustifyH("LEFT")
        return fs
    end)

    ed.instCheckPool = Theme.Pool(function()
        local cb = CreateFrame("CheckButton", nil, icontent, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        if cb.SetHitRectInsets then cb:SetHitRectInsets(0, -298, 0, 0) end
        cb.lbl = Theme.Font(cb, "GameFontHighlightSmall")
        cb.lbl:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        cb.lbl:SetWidth(295)
        cb.lbl:SetJustifyH("LEFT")
        cb.lbl:SetWordWrap(false)
        return cb
    end)

    -- Custom note
    ed.otherLabel = Theme.Font(ed, "GameFontNormalSmall", C.TEXT_MUTED)
    ed.otherLabel:SetPoint("TOPLEFT", instInset, "BOTTOMLEFT", 2, -10)
    ed.otherLabel:SetText(L.OTHER_LABEL)

    local otherBox = CreateFrame("EditBox", nil, ed, "InputBoxTemplate")
    otherBox:SetSize(360, 24)
    otherBox:SetPoint("TOPLEFT", ed.otherLabel, "BOTTOMLEFT", 6, -4)
    otherBox:SetAutoFocus(false)
    otherBox:SetMaxLetters(ns.MAX_CUSTOM_TEXT)
    otherBox:SetScript("OnEscapePressed", function(selfBox) selfBox:ClearFocus() end)
    otherBox:SetScript("OnEnterPressed", function(selfBox)
        selfBox:ClearFocus()
        UI:SubmitEditor()
    end)
    ed.otherBox = otherBox

    -- Actions: distinct visual hierarchy (Danger Delete, Secondary Cancel, Primary Save)
    ed.delBtn = Theme.DangerButton(ed, L.DELETE, 96, 24, function()
        if ed.recId then UI:DeleteSlotWithUndo(ed.recId) end
        ed:Hide()
    end)
    ed.delBtn:SetPoint("BOTTOMLEFT", 18, 16)

    ed.saveBtn = CreateFrame("Button", nil, ed, "UIPanelButtonTemplate")
    ed.saveBtn:SetSize(96, 24)
    ed.saveBtn:SetPoint("BOTTOMRIGHT", -18, 16)
    ed.saveBtn:SetText(L.SAVE)
    ed.saveBtn:SetScript("OnClick", function() UI:SubmitEditor() end)

    ed.cancelBtn = Theme.SecondaryButton(ed, L.CANCEL, 84, 24, function() ed:Hide() end)
    ed.cancelBtn:SetPoint("RIGHT", ed.saveBtn, "LEFT", -6, 0)

    self.editor = ed
end

function UI:RefreshEditorTimes()
    local ed = self.editor
    ed.when:SetText(Theme.LongDate(ed.dayTs))
    ed.startStep.val:SetText(Theme.FormatMinutes(ed.startMin))
    ed.endStep.val:SetText(Theme.FormatMinutes(ed.endMin))
    ed.startStep.prev:SetEnabled(ed.startMin >= 15 and ed.endMin - (ed.startMin - 15) <= ns.MAX_LEN / 60)
    ed.startStep.next:SetEnabled(ed.startMin + 15 <= 1425)
    ed.endStep.prev:SetEnabled(ed.endMin - 15 > ed.startMin)
    ed.endStep.next:SetEnabled(ed.endMin + 15 <= ed.startMin + ns.MAX_LEN / 60)
    Theme.ClearDialogError(ed)
end

function UI:SubmitEditor()
    local ed = self.editor
    local roles = 0
    for _, cb in ipairs(ed.roleChecks) do
        if cb:GetChecked() then roles = bit.bor(roles, cb.bit) end
    end
    if roles == 0 then
        Theme.DialogError(ed, L.NO_ROLE)
        return
    end
    local cats = 0
    for _, cb in ipairs(ed.catChecks) do
        if cb:GetChecked() then cats = bit.bor(cats, cb.bit) end
    end
    if cats == 0 then
        Theme.DialogError(ed, L.NO_CATEGORY)
        return
    end

    -- Editing: resolve the CURRENT record by id (sync may have replaced it since the editor opened)
    local cur
    if ed.recId then
        cur = ns:Slots() and ns:Slots()[ed.recId]
        if not cur or cur.deleted or cur.rev ~= ed.recRev then
            Theme.DialogError(ed, L.SLOT_CHANGED)
            return
        end
    end

    local now = Theme.Now()
    local s = ns.WallClock(ed.dayTs, ed.startMin)
    local e = ns.WallClock(ed.dayTs, ed.endMin)
    if e <= now then
        Theme.DialogError(ed, L.PAST)
        return
    end
    if s > now + ns.MAX_AHEAD then
        Theme.DialogError(ed, L.TOO_FAR)
        return
    end
    if not cur and s < now then s = math.ceil(now / ns.QUARTER) * ns.QUARTER end
    if e <= s then
        Theme.DialogError(ed, L.PAST)
        return
    end
    if e - s > ns.MAX_LEN then
        Theme.DialogError(ed, L.SLOT_TOO_LONG)
        return
    end

    local chosen = {}
    for id, on in pairs(ed.selectedInstances) do
        if on then chosen[#chosen + 1] = id end
    end
    local opts = {
        roles = roles,
        cats = cats,
        instances = chosen,
        customText = ed.otherBox:GetText() or "",
        startTs = s,
        endTs = e,
    }
    local res
    if cur then
        res = ns:UpdateMySlot(cur, opts)
    else
        res = ns:AddMySlot(s, e, opts)
    end
    if res then
        ed:Hide()
        self:Notify(L.SLOT_SAVED, "success")
    else
        Theme.DialogError(ed, L.SLOT_SAVE_FAILED)
    end
end

function UI:RebuildInstancePicker(keepScroll)
    local ed = self.editor
    if not ed then return end

    local showDungeons = ed.catChecks[2]:GetChecked()
    local showRaids = ed.catChecks[3]:GetChecked()

    Theme.ReleaseAll(ed.instHeaderPool)
    Theme.ReleaseAll(ed.instCheckPool)

    if not showDungeons and not showRaids then
        ed.instInset:Hide()
        ed.otherLabel:ClearAllPoints()
        ed.otherLabel:SetPoint("TOPLEFT", 18, -194)
        ed:SetHeight(ED_SHORT_H)
        return
    end

    ed.instInset:Show()
    ed.otherLabel:ClearAllPoints()
    ed.otherLabel:SetPoint("TOPLEFT", ed.instInset, "BOTTOMLEFT", 2, -10)
    ed:SetHeight(ED_FULL_H)

    -- Pick active sub-tab automatically when only one category is checked.
    if showDungeons and not showRaids then
        ed.instTab = "dungeon"
    elseif showRaids and not showDungeons then
        ed.instTab = "raid"
    elseif ed.instTab ~= "dungeon" and ed.instTab ~= "raid" then
        ed.instTab = "dungeon"
    end

    ed.instTabDung:SetEnabled(showDungeons)
    ed.instTabRaid:SetEnabled(showRaids)
    Theme.SetChipActive(ed.instTabDung, ed.instTab == "dungeon")
    Theme.SetChipActive(ed.instTabRaid, ed.instTab == "raid")
    Theme.SetChipActive(ed.instLevelBtn, ed.instMyLevelOnly)

    local kind = ed.instTab
    local query = ed.instFilterText or ""
    local myLevel = (UnitLevel and tonumber(UnitLevel("player"))) or 60
    local prevScroll = keepScroll and (ed.instSf:GetVerticalScroll() or 0) or 0

    local function CountSelectedOfType(k)
        local n = 0
        for id, on in pairs(ed.selectedInstances) do
            if on then
                local inst = ns.Instances:Get(id)
                if inst and inst.type == k then n = n + 1 end
            end
        end
        return n
    end

    local dCnt, rCnt = CountSelectedOfType("dungeon"), CountSelectedOfType("raid")
    ed.instTabDung.txt:SetText(dCnt > 0 and (L.DUNGEONS .. " (" .. dCnt .. ")") or L.DUNGEONS)
    ed.instTabRaid.txt:SetText(rCnt > 0 and (L.RAIDS .. " (" .. rCnt .. ")") or L.RAIDS)

    local y = 4
    -- "Any / All": checked when no specific instance of this type is selected
    local anyCb = Theme.Acquire(ed.instCheckPool)
    anyCb:ClearAllPoints()
    anyCb:SetPoint("TOPLEFT", ed.instContent, "TOPLEFT", 2, -y)
    anyCb.lbl:SetText(Theme.Color("ANY", L.ANY_INSTANCE))
    anyCb:SetChecked(CountSelectedOfType(kind) == 0)
    anyCb:SetScript("OnClick", function(selfCb)
        if selfCb:GetChecked() then
            for id in pairs(ed.selectedInstances) do
                local inst = ns.Instances:Get(id)
                if inst and inst.type == kind then ed.selectedInstances[id] = nil end
            end
            UI:RebuildInstancePicker(true)
        else
            selfCb:SetChecked(true) -- stays checked until a specific instance is picked
        end
    end)
    y = y + 22

    local upcomingShown = false
    for _, inst in ipairs(ns.Instances:GetByType(kind)) do
        local name = ns.Instances:GetName(inst.id)
        local short = ns.Instances:GetShortName(inst.id)
        local matchSearch = (query == "")
            or name:lower():find(query, 1, true)
            or short:lower():find(query, 1, true)
        local matchLevel = (not ed.instMyLevelOnly)
            or (ed.selectedInstances[inst.id] == true)
            or (kind == "dungeon" and myLevel >= inst.minLevel - 4 and myLevel <= inst.maxLevel + 4)
            or (kind == "raid" and myLevel >= 55)
        if matchSearch and matchLevel then
            if kind == "raid" and inst.upcoming and not upcomingShown then
                upcomingShown = true
                y = y + 4
                local upHdr = Theme.Acquire(ed.instHeaderPool)
                upHdr:ClearAllPoints()
                upHdr:SetPoint("TOPLEFT", ed.instContent, "TOPLEFT", 4, -y)
                upHdr:SetText("— " .. L.UPCOMING .. " —")
                upHdr:SetTextColor(C.TEXT_MUTED[1], C.TEXT_MUTED[2], C.TEXT_MUTED[3])
                y = y + 18
            end

            local cb = Theme.Acquire(ed.instCheckPool)
            cb:ClearAllPoints()
            cb:SetPoint("TOPLEFT", ed.instContent, "TOPLEFT", 2, -y)
            local meta = kind == "dungeon"
                and string.format(" (%s)", ns.Instances:GetLevelText(inst))
                or string.format(" (%s)", string.format(L.PLAYERS_SHORT, inst.size))
            local badge = inst.forever and (" " .. Theme.Color("CYAN", "[" .. L.FOREVER_TAG .. "]")) or ""
            cb.lbl:SetText(Theme.Color(inst.upcoming and "DIM" or "WHITE", name) .. Theme.Color("MUTED", meta) .. badge)
            cb:SetChecked(ed.selectedInstances[inst.id] == true)
            cb:SetScript("OnClick", function(selfCb)
                if selfCb:GetChecked() then
                    ed.selectedInstances[inst.id] = true
                else
                    ed.selectedInstances[inst.id] = nil
                end
                anyCb:SetChecked(CountSelectedOfType(kind) == 0)
                local dc, rc = CountSelectedOfType("dungeon"), CountSelectedOfType("raid")
                ed.instTabDung.txt:SetText(dc > 0 and (L.DUNGEONS .. " (" .. dc .. ")") or L.DUNGEONS)
                ed.instTabRaid.txt:SetText(rc > 0 and (L.RAIDS .. " (" .. rc .. ")") or L.RAIDS)
            end)
            y = y + 22
        end
    end

    ed.instContent:SetHeight(math.max(10, y + 4))
    ed.instSetScroll(prevScroll)
    ed.instUpdateThumb()
end

function UI:OpenEditor(rec, draftStart, draftEnd)
    if rec then
        -- A block may hold a record sync has since replaced: always edit the current one
        local cur = ns:Slots() and ns:Slots()[rec.id]
        if not cur or cur.deleted then return end
        rec = cur
    end
    if not self.editor then self:CreateEditor() end
    local ed = self.editor
    -- Keep only the id + the rev seen now: the record table itself may be replaced by sync
    ed.recId = rec and rec.id or nil
    ed.recRev = rec and rec.rev or nil
    wipe(ed.selectedInstances)

    local s, e, roles, cats, customText
    if rec then
        s, e = rec.startTs, rec.endTs
        roles = (rec.roles and rec.roles > 0) and rec.roles or (ns.db.lastRoles or ns.ROLE_DPS)
        cats = rec.cats or ns.ALL_CATS
        customText = rec.customText or ""
        for _, id in ipairs(rec.instances or {}) do
            ed.selectedInstances[id] = true
        end
        Theme.SetDialogTitle(ed, L.YOUR_SLOT)
        ed.delBtn:Show()
    else
        s, e = draftStart, draftEnd
        roles = ns.db.lastRoles or ns.ROLE_DPS
        cats = ns.db.lastCats or ns.ALL_CATS
        customText = ""
        Theme.SetDialogTitle(ed, L.NEW_SLOT)
        ed.delBtn:Hide()
    end

    ed.dayTs = Theme.DayStart(s)
    ed.startMin = ns.MinuteOfDay(s, ed.dayTs)
    ed.endMin = ns.MinuteOfDay(e, ed.dayTs)
    for _, cb in ipairs(ed.roleChecks) do
        cb:SetChecked(ns.HasBit(roles, cb.bit))
    end
    for _, cb in ipairs(ed.catChecks) do
        cb:SetChecked(ns.HasBit(cats, cb.bit))
    end
    ed.otherBox:SetText(customText)
    ed.otherBox:ClearFocus()
    ed.instFilterText = ""
    if ed.instSearch then
        ed.instSearch:SetText("")
        ed.instSearch:ClearFocus()
    end
    -- Open directly on Raids if only raids are checked (or a raid instance is already picked)
    local hasRaidPick = false
    for id in pairs(ed.selectedInstances) do
        local inst = ns.Instances:Get(id)
        if inst and inst.type == "raid" then hasRaidPick = true break end
    end
    ed.instTab = (hasRaidPick or (not ns.HasBit(cats, ns.CAT_DUNGEONS) and ns.HasBit(cats, ns.CAT_RAIDS)))
        and "raid" or "dungeon"
    self:RebuildInstancePicker()
    ed:Show()
    self:RefreshEditorTimes()
end

---------------------------------------------------------------------------
-- Opening / Toggling
---------------------------------------------------------------------------
function UI:Toggle()
    self:Create()
    f:SetShown(not f:IsShown())
end

-- Opens beside a Blizzard frame, unless the player already placed the window somewhere.
function UI:ShowNextTo(anchor)
    self:Create()
    if anchor and anchor.GetRight and not (ns.db and ns.db.window) then
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 6, 0)
    end
    f:Show()
end
