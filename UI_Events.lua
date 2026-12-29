-- ScheduleWoW v0.7: Tab 2 — Guild Events weekly grid (compact abbreviations on overlapping
-- cards, ended-event dimming), overview linked-hover & day filter, Event Detail panel (high-contrast
-- artwork header, online/in-group roster indicators, 1-click /g announce & Discord export,
-- safe Invite All), and Create/Edit Event modal (searchable dungeons, live duration readout).
local _, ns = ...
local L = ns.L
local Theme = ns.Theme

local EventsUI = {}
ns.EventsUI = EventsUI

local C = Theme.C
local CONTENT_H = Theme.CONTENT_H
local DAY_W = Theme.DAY_W
local SIDE_W = Theme.SIDE_W

---------------------------------------------------------------------------
-- Status Visual Helpers
---------------------------------------------------------------------------
local STATUS = {
    yes       = { bg = C.STATUS_YES_BG,     bd = C.STATUS_YES_BD,     hex = "YES",   label = "STATUS_YES" },
    confirmed = { bg = C.STATUS_YES_BG,     bd = C.STATUS_YES_BD,     hex = "YES",   label = "STATUS_CONFIRMED" },
    pending   = { bg = C.STATUS_PENDING_BG, bd = C.STATUS_PENDING_BD, hex = "CYAN",  label = "STATUS_PENDING" },
    maybe     = { bg = C.STATUS_MAYBE_BG,   bd = C.STATUS_MAYBE_BD,   hex = "MAYBE", label = "STATUS_MAYBE" },
    no        = { bg = C.STATUS_NO_BG,      bd = C.STATUS_NO_BD,      hex = "NO",    label = "STATUS_NO" },
    none      = { bg = C.STATUS_NONE_BG,    bd = C.STATUS_NONE_BD,    hex = "NONE",  label = "STATUS_NONE" },
}

local function StatusOf(status)
    return STATUS[status] or STATUS.none
end

-- Colored label with ready-check icon (status is never conveyed by color alone).
local function StatusText(status, iconSize)
    local s = StatusOf(status)
    local icon = Theme.StatusIcon(status, iconSize or 12)
    return (icon ~= "" and (icon .. " ") or "") .. Theme.Color(s.hex, L[s.label])
end

-- Display status for my own sign-up on an event (splits "yes" into confirmed / pending on approval events).
local function MyVisualStatus(ev, roster)
    local my = roster and roster.myRsvp
    if not my then return "none" end
    if my.status == "yes" and ev and ev.approval then
        return roster.myConfirmed and "confirmed" or "pending"
    end
    return my.status
end

-- Group size of the event (largest of its instances), nil for a custom event.
local function EventSize(ev)
    return ns.GetEventMaxSize(ev)
end

-- Level fit of a player for an event: colors, always paired with words or a sign.
local FIT_HEX = { ok = "YES", low = "NO", high = "MAYBE" }
local FIT_LABEL = { ok = "LEVEL_FIT_OK", low = "LEVEL_FIT_LOW", high = "LEVEL_FIT_HIGH" }
local FIT_SHORT = { low = "LEVEL_SHORT_LOW", high = "LEVEL_SHORT_HIGH" }
local FIT_SIGN = { low = "-", high = "+" }
local FIT_ROSTER = { low = "LEVEL_ROSTER_LOW", high = "LEVEL_ROSTER_HIGH" }

local function MyLevel()
    local _, level = ns.GetPlayerMeta()
    return level
end

local function MyClass()
    local classToken = ns.GetPlayerMeta()
    return classToken
end

local function EventWantedLine(ev)
    local text = ev and ns.FormatWantedClasses(ev.wantedClasses, true) or nil
    if not text then return nil end
    return Theme.Color("MUTED", string.format(L.WANTED_CLASSES_FMT, text))
end

local function AddWantedClassLines(ev)
    local line = EventWantedLine(ev)
    if not line then return end
    GameTooltip:AddLine(line, 1, 1, 1, true)
    local myClass = MyClass()
    local fit = ns.GetEventClassFit(ev, myClass)
    if fit == "ok" then
        GameTooltip:AddLine("  " .. Theme.Color("YES", L.CLASS_FIT_OK), 1, 1, 1)
    elseif fit == "other" then
        GameTooltip:AddLine("  " .. Theme.Color("MAYBE", string.format(L.CLASS_FIT_OTHER, ns.GetClassLabel(myClass))), 1, 1, 1)
    end
end

local function RosterCountsLine(ev, roster)
    if ev and ev.approval then
        return string.format(L.ROSTER_COUNTS_APPROVAL, #roster.confirmed, #roster.pending, #roster.maybe)
    end
    return string.format(L.ROSTER_COUNTS, #roster.yes, #roster.maybe, #roster.no)
end

-- "Lvl 15-22 - your level fits (17)" (short: "Lvl 15-22 - too low"), colored by my own level;
-- nil when the event has no level range.
local function EventLevelLine(ev, short)
    local range = ns.GetEventLevelText(ev)
    if not range then return nil end
    local text = string.format(L.EVENT_LEVEL, range)
    local level = MyLevel()
    local fit = ns.GetEventLevelFit(ev, level)
    if not fit then return text end
    if not short then
        text = text .. " - " .. string.format(L[FIT_LABEL[fit]], level)
    elseif FIT_SHORT[fit] then
        text = text .. " - " .. L[FIT_SHORT[fit]]
    end
    return Theme.Color(FIT_HEX[fit], text)
end

-- Tooltip lines: the event's range, then each instance when there is a choice.
local function AddLevelLines(ev)
    local line = EventLevelLine(ev)
    if not line then return end
    GameTooltip:AddLine(line, 1, 1, 1)
    local ids = ns.GetEventInstances(ev)
    if #ids < 2 then return end
    for _, id in ipairs(ids) do
        local fit = ns.GetLevelFit({ id }, MyLevel())
        local text = ns.Instances:GetLevelText(ns.Instances:Get(id))
        if FIT_SHORT[fit] then text = text .. " - " .. L[FIT_SHORT[fit]] end
        GameTooltip:AddLine("  " .. ns.Instances:GetName(id) .. ": " .. Theme.Color(FIT_HEX[fit] or "WHITE", text), 0.85, 0.88, 0.94)
    end
end

local function ApplyShadow(fs)
    if fs and fs.SetShadowColor then
        fs:SetShadowColor(0, 0, 0, 0.9)
        fs:SetShadowOffset(1, -1)
    end
end

local function FormatDuration(mins)
    mins = math.max(0, math.floor((mins or 0) + 0.5))
    local h, m = math.floor(mins / 60), mins % 60
    if m == 0 then return string.format("%dh", h) end
    return string.format("%dh%02d", h, m)
end

---------------------------------------------------------------------------
-- Creation (attached to Main UI's leftInset and rightInset)
---------------------------------------------------------------------------
function EventsUI:Create(mainUI, leftInset, rightInset)
    self.ui = mainUI
    self.selectedEventId = nil
    self.foldPending = false
    self.foldMaybe = false
    self.foldNo = true
    self._rosters = {}

    self:CreateGrid(leftInset)
    self:CreateSidePanel(rightInset)
end

function EventsUI:Roster(eventId)
    local r = self._rosters[eventId]
    if not r then
        r = ns:GetEventRoster(eventId)
        self._rosters[eventId] = r
    end
    return r
end

function EventsUI:CreateGrid(parent)
    local g = Theme.CreateWeekGrid(parent, {
        minMinutes = 60,
        previewBg = C.STATUS_NONE_BG,
        previewBorder = C.BORDER_GOLD,
        onBeginDrag = function()
            if EventsUI.modal and EventsUI.modal:IsShown() then EventsUI.modal:Hide() end
        end,
        onClick = function(i)
            EventsUI.selectedEventId = nil
            EventsUI.ui:SelectDay(i)
        end,
        onCreate = function(i, lo, hi) EventsUI:OnGridCreate(i, lo, hi) end,
    })
    g.holder:Hide()
    self.grid = g
    self.ui.eventsLeft = g.holder
    self.leftHolder = g.holder
    self.sf, self.content, self.setScroll, self.cols = g.sf, g.content, g.setScroll, g.cols
    self.cardPool = Theme.Pool(function() return EventsUI:CreateEventCard() end)
end

function EventsUI:OnGridCreate(i, lo, hi)
    local d0 = self.ui.days[i]
    local s = ns.WallClock(d0, math.floor(lo + 0.5))
    local e = ns.WallClock(d0, math.floor(hi + 0.5))
    local now = Theme.Now()
    if e <= now then self.ui:Notify(L.PAST, "error") return end
    if s < now then s = math.ceil(now / ns.QUARTER) * ns.QUARTER end
    if e <= s then e = s + 2 * 3600 end
    if s > now + ns.MAX_AHEAD then self.ui:Notify(L.TOO_FAR, "error") return end
    self:OpenCreateModal(s, e)
end

function EventsUI:SelectEvent(id)
    local changed = (self.selectedEventId ~= id)
    self.selectedEventId = id
    self.ui:Refresh()
    if changed then Theme.FadeIn(self.side, 0.15) end
end

function EventsUI:CreateEventCard()
    local card = CreateFrame("Button", nil, self.content)
    card:SetFrameLevel(self.grid.baseLevel + 12)
    card.bg = Theme.Tex(card, "BACKGROUND", C.STATUS_NONE_BG, 0.88)
    card.bg:SetAllPoints()
    card.hl = Theme.Tex(card, "ARTWORK", { 1, 1, 1 }, 0.10)
    card.hl:SetAllPoints()
    card.hl:SetAlpha(0)
    card.flash = Theme.Tex(card, "OVERLAY", { 1, 1, 1 }, 0.55)
    card.flash:SetAllPoints()
    card.flash:SetAlpha(0)
    card.bd = Theme.Border(card, C.STATUS_NONE_BD, 0.92)

    card.stripe = Theme.Tex(card, "ARTWORK", C.STATUS_NONE_BD, 1, 1)
    card.stripe:SetWidth(3)
    card.stripe:SetPoint("TOPLEFT", 1, -1)
    card.stripe:SetPoint("BOTTOMLEFT", 1, 1)

    card.title = Theme.Font(card, "GameFontHighlightSmall")
    card.title:SetPoint("TOPLEFT", 6, -3)
    card.title:SetJustifyH("LEFT")
    card.title:SetWordWrap(false)

    card.time = Theme.Font(card, "GameFontHighlightSmall", C.TEXT_LIGHT)
    card.time:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -1)
    card.time:SetJustifyH("LEFT")
    card.time:SetWordWrap(false)

    card.counts = Theme.Font(card, "GameFontNormalSmall", C.GOLD)
    card.counts:SetPoint("TOPLEFT", card.time, "BOTTOMLEFT", 0, -2)
    card.counts:SetJustifyH("LEFT")
    card.counts:SetWordWrap(false)

    -- Present / group size bar
    card.fillBg = Theme.Tex(card, "ARTWORK", { 0, 0, 0 }, 0.45, 1)
    card.fillBg:SetHeight(2)
    card.fillBg:SetPoint("BOTTOMLEFT", 5, 2)
    card.fillBg:SetPoint("BOTTOMRIGHT", -3, 2)
    card.fill = Theme.Tex(card, "ARTWORK", C.GOLD, 0.95, 2)
    card.fill:SetHeight(2)
    card.fill:SetPoint("BOTTOMLEFT", 5, 2)

    card:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- Dragging from a card draws a new event over the same hours (events can overlap);
    -- a plain click still selects it.
    card:SetScript("OnMouseDown", function(selfCard, button)
        if button == "LeftButton" and selfCard.col then
            EventsUI.grid:BeginCreate(selfCard.col, nil, selfCard)
        end
    end)
    card:SetScript("OnClick", function(selfCard, button)
        if not selfCard.ev then return end
        if button == "LeftButton" and EventsUI.grid:IsCreateDragging(selfCard) then return end
        if button == "RightButton" then
            EventsUI:OpenQuickMenu(selfCard)
        else
            EventsUI:SelectEvent(selfCard.ev.id)
        end
    end)

    card:SetScript("OnEnter", function(selfCard)
        Theme.HoverIn(selfCard.hl)
        local ev = selfCard.ev
        if not ev or EventsUI.ui:IsDragging() then return end
        local roster = EventsUI:Roster(ev.id)
        local myStatus = MyVisualStatus(ev, roster)
        local size = EventSize(ev)

        GameTooltip:SetOwner(selfCard, "ANCHOR_RIGHT")
        local titleLine = ns.GetEventTitle(ev)
        if size then titleLine = titleLine .. " (" .. string.format(L.PLAYERS_SHORT, size) .. ")" end
        GameTooltip:AddLine(titleLine, 1, 0.82, 0)
        GameTooltip:AddLine(Theme.LongDate(ev.startTs) .. ", " .. Theme.HM(ev.startTs) .. " - " .. Theme.HM(ev.endTs), 1, 1, 1)
        GameTooltip:AddLine(string.format(L.EVENT_ORGANIZER, ns.FormatPlayerName(ev.author, ev.class, ev.level)), 0.85, 0.88, 0.94)
        AddLevelLines(ev)
        AddWantedClassLines(ev)
        if ev.approval then
            GameTooltip:AddLine(Theme.Icon(Theme.ICON.CLOCK, 11) .. " " .. Theme.Color("CYAN", L.APPROVAL_HEADER), 1, 1, 1)
        end
        if ev.note and ev.note ~= "" then
            GameTooltip:AddLine(ev.note, 0.92, 0.86, 0.68, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(RosterCountsLine(ev, roster), 0.9, 0.95, 1)
        GameTooltip:AddLine(Theme.RoleCountsIcons(roster.roleCounts, 12), 1, 0.82, 0)
        GameTooltip:AddLine(string.format(L.MY_CHECKIN_FMT, StatusText(myStatus)), 1, 1, 1)
        GameTooltip:AddLine(L.TOOLTIP_EVENT, 0.6, 0.65, 0.72, true)
        GameTooltip:Show()
    end)
    card:SetScript("OnLeave", function(selfCard)
        Theme.HoverOut(selfCard.hl)
        GameTooltip:Hide()
    end)
    return card
end

---------------------------------------------------------------------------
-- Quick actions (right-click on a card)
---------------------------------------------------------------------------
function EventsUI:QuickCheckin(eventId, status)
    local my = ns:GetEventRoster(eventId).myRsvp
    local roles = (my and my.roles and my.roles > 0) and my.roles or (ns.db.lastRoles or ns.ROLE_DPS)
    self:ConfirmLevel(eventId, status, function()
        if ns:SetMyRSVP(eventId, status, roles) then
            local ev = ns:Events() and ns:Events()[eventId]
            local vis = MyVisualStatus(ev, ns:GetEventRoster(eventId))
            self.ui:Notify(string.format(L.CHECKIN_SAVED, StatusText(vis)), "success")
        end
    end)
end

-- Runs `commit`, after a confirmation when I am signing up below the event's level and/or with a
-- class outside its wanted classes. Not asked again while I am signed up (switching yes / maybe).
function EventsUI:ConfirmLevel(eventId, status, commit)
    local events = ns:Events()
    local ev = events and events[eventId]
    local my = ns:GetEventRoster(eventId).myRsvp
    local signedUp = my and (my.status == "yes" or my.status == "maybe")
    if status == "no" or signedUp then
        commit()
        return
    end
    local level = MyLevel()
    local fit, need = ns.GetEventLevelFit(ev, level)
    local lowLevel = (fit == "low")
    local myClass = MyClass()
    local wrongClass = (ns.GetEventClassFit(ev, myClass) == "other")
    if not lowLevel and not wrongClass then
        commit()
        return
    end
    local title = ns.GetEventTitle(ev)
    local msg
    if lowLevel and wrongClass then
        msg = string.format(L.LEVEL_AND_CLASS_CONFIRM, title, need, level,
            ns.FormatWantedClasses(ev.wantedClasses, false) or "", ns.GetClassLabel(myClass))
    elseif lowLevel then
        msg = string.format(L.LEVEL_CONFIRM, title, need, level)
    else
        msg = string.format(L.CLASS_CONFIRM, title,
            ns.FormatWantedClasses(ev.wantedClasses, false) or "", ns.GetClassLabel(myClass))
    end
    Theme.Confirm(msg, commit)
end

function EventsUI:OpenQuickMenu(card)
    local ev = card.ev
    if not ev then return end
    local items = { { title = ns.GetEventTitle(ev) } }
    for _, st in ipairs({ "yes", "maybe", "no" }) do
        items[#items + 1] = {
            text = StatusText(st),
            radio = true,
            checked = function()
                local my = ns:GetEventRoster(ev.id).myRsvp
                return my ~= nil and my.status == st
            end,
            func = function() EventsUI:QuickCheckin(ev.id, st) end,
        }
    end
    items[#items + 1] = { divider = true }
    items[#items + 1] = { text = L.ANNOUNCE_GUILD, func = function() ns.AnnounceEventInGuild(ev.id) end }
    items[#items + 1] = { text = L.COPY_DISCORD, func = function() EventsUI:OpenDiscordExport(ev) end }
    if ev.author == ns.me then
        items[#items + 1] = { divider = true }
        items[#items + 1] = { text = L.EDIT, func = function() EventsUI:OpenEditModal(ev) end }
        items[#items + 1] = { text = L.DELETE, func = function() EventsUI:ConfirmDelete(ev) end }
    end
    if not Theme.ContextMenu(card, items) then
        self:SelectEvent(ev.id)
    end
end

function EventsUI:FindCard(eventId)
    for i = 1, self.cardPool.used do
        local c = self.cardPool.items[i]
        if c.ev and c.ev.id == eventId then return c end
    end
    return nil
end

function EventsUI:ConfirmDelete(ev, onDone)
    if not ev then return end
    Theme.Confirm(string.format(L.CONFIRM_DELETE_EVENT, ns.GetEventTitle(ev)), function()
        self.grid:FadeOutRegion(self:FindCard(ev.id), C.STATUS_NONE_BG)
        if ns:DeleteEvent(ev.id) then
            if self.selectedEventId == ev.id then self.selectedEventId = nil end
            self.ui:Notify(L.EVENT_DELETED, "info")
            if onDone then onDone() end
        end
    end)
end

---------------------------------------------------------------------------
-- Tab 2 Right: Event Overview List OR Selected Event Detail (Check-in & Roster)
---------------------------------------------------------------------------
function EventsUI:CreateSidePanel(parent)
    local side = CreateFrame("Frame", nil, parent)
    side:SetPoint("TOPLEFT", 4, -4)
    side:SetPoint("BOTTOMRIGHT", -4, 4)
    side:Hide()
    self.ui.eventsSide = side
    self.side = side

    -- MODE A: Weekly Overview List (no event selected)
    local ov = CreateFrame("Frame", nil, side)
    ov:SetAllPoints()
    self.overviewPane = ov

    local ovTitle = Theme.Font(ov, "GameFontNormalLarge", C.GOLD)
    ovTitle:SetPoint("TOPLEFT", 8, -8)
    ovTitle:SetText(L.EVENTS_WEEK_LIST)

    self.ovCount = Theme.Font(ov, "GameFontHighlightSmall", C.TEXT_MUTED)
    self.ovCount:SetPoint("TOPRIGHT", -8, -11)

    local ovHint = Theme.Font(ov, "GameFontHighlightSmall", C.TEXT_MUTED)
    ovHint:SetPoint("TOPLEFT", ovTitle, "BOTTOMLEFT", 0, -3)
    ovHint:SetWidth(SIDE_W - 24)
    ovHint:SetJustifyH("LEFT")
    ovHint:SetText(L.EVENT_SELECT_HINT)

    self.dayFilterChip = Theme.Chip(ov, "", 118, 18, function()
        EventsUI.filterDay = nil
        EventsUI:RenderOverviewList()
        Theme.FadeIn(EventsUI.ovContent, 0.14)
    end)
    self.dayFilterChip:SetPoint("TOPRIGHT", -8, -28)
    self.dayFilterChip.tooltip = L.DAY_FILTER_TIP
    Theme.SetChipActive(self.dayFilterChip, true, C.BORDER_GOLD)
    self.dayFilterChip:Hide()

    local ovSf, ovContent, ovSb, ovSetScroll, ovUpdateThumb = Theme.CreateScrollArea(ov, 56)
    ovSf:SetPoint("TOPLEFT", 6, -54)
    ovSf:SetPoint("BOTTOMRIGHT", -22, 6)
    ovContent:SetWidth(SIDE_W - 36)
    ovSb:SetPoint("TOPRIGHT", ov, "TOPRIGHT", -4, -56)
    ovSb:SetPoint("BOTTOMRIGHT", ov, "BOTTOMRIGHT", -4, 8)
    self.ovSf, self.ovContent, self.ovSetScroll, self.ovUpdateThumb = ovSf, ovContent, ovSetScroll, ovUpdateThumb

    self.ovEmpty = Theme.Font(ov, "GameFontDisableSmall")
    self.ovEmpty:SetPoint("TOP", ov, "TOP", 0, -130)
    self.ovEmpty:SetWidth(SIDE_W - 36)
    self.ovEmpty:SetJustifyH("CENTER")
    self.ovEmpty:SetText(L.NO_EVENTS)

    self.ovRowPool = Theme.Pool(function() return EventsUI:CreateOverviewRow() end)

    -- MODE B: Selected Event Detail
    local det = CreateFrame("Frame", nil, side)
    det:SetAllPoints()
    det:Hide()
    self.detailPane = det

    local hdr = CreateFrame("Frame", nil, det)
    hdr:SetPoint("TOPLEFT", 6, -6)
    hdr:SetPoint("TOPRIGHT", -6, -6)
    hdr:SetHeight(118)
    Theme.Tex(hdr, "BACKGROUND", C.BG_CARD, 0.94):SetAllPoints()
    Theme.Border(hdr, C.BORDER, 0.80)
    self.detHeader = hdr

    -- Dungeon art behind the header (first instance of the event), shaded so the text stays readable
    local art = hdr:CreateTexture(nil, "BACKGROUND", nil, 1)
    art:SetPoint("TOPLEFT", 1, -1)
    art:SetPoint("BOTTOMRIGHT", -1, 1)
    art:Hide()
    local shade = hdr:CreateTexture(nil, "BACKGROUND", nil, 2)
    shade:SetAllPoints(art)
    shade:SetColorTexture(1, 1, 1, 1)
    local dark = C.BG_CARD
    local graded = CreateColor and shade.SetGradient and pcall(shade.SetGradient, shade, "HORIZONTAL",
        CreateColor(dark[1] * 0.45, dark[2] * 0.45, dark[3] * 0.45, 0.95), CreateColor(dark[1] * 0.45, dark[2] * 0.45, dark[3] * 0.45, 0.58))
    if not graded then shade:SetColorTexture(dark[1] * 0.45, dark[2] * 0.45, dark[3] * 0.45, 0.78) end
    shade:Hide()
    self.detArt, self.detArtShade = art, shade
    hdr:SetScript("OnSizeChanged", function() EventsUI:LayoutHeaderArt() end)

    local backBtn = Theme.ArrowButton(hdr, "prev", 24)
    backBtn:SetPoint("TOPLEFT", 4, -4)
    backBtn:SetScript("OnClick", function() EventsUI:SelectEvent(nil) end)

    self.detTitle = Theme.Font(hdr, "GameFontNormalLarge", C.GOLD)
    self.detTitle:SetPoint("LEFT", backBtn, "RIGHT", 4, 0)
    self.detTitle:SetWidth(SIDE_W - 60)
    self.detTitle:SetJustifyH("LEFT")
    self.detTitle:SetWordWrap(false)
    ApplyShadow(self.detTitle)

    -- Hovering the title always reveals the full untruncated title (single or multi-instance).
    local titleHover = CreateFrame("Frame", nil, hdr)
    titleHover:SetAllPoints(self.detTitle)
    titleHover:EnableMouse(true)
    titleHover:SetScript("OnEnter", function(selfH)
        if not EventsUI.detTitleFull then return end
        GameTooltip:SetOwner(selfH, "ANCHOR_NONE")
        GameTooltip:SetPoint("TOPLEFT", selfH, "BOTTOMLEFT", -4, -2)
        GameTooltip:AddLine(EventsUI.detTitleFull, 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    titleHover:SetScript("OnLeave", function() GameTooltip:Hide() end)

    self.detWhen = Theme.Font(hdr, "GameFontHighlightSmall")
    self.detWhen:SetPoint("TOPLEFT", 8, -30)
    self.detWhen:SetWidth(SIDE_W - 36)
    self.detWhen:SetJustifyH("LEFT")
    ApplyShadow(self.detWhen)

    -- Level range and whether mine fits (hidden for events without a range)
    self.detLevel = Theme.Font(hdr, "GameFontHighlightSmall")
    self.detLevel:SetPoint("TOPLEFT", self.detWhen, "BOTTOMLEFT", 0, -2)
    self.detLevel:SetWidth(SIDE_W - 36)
    self.detLevel:SetJustifyH("LEFT")
    self.detLevel:SetWordWrap(false)
    ApplyShadow(self.detLevel)

    -- Hover: full text, and the range of each instance when there is a choice.
    local levelHover = CreateFrame("Frame", nil, hdr)
    levelHover:SetAllPoints(self.detLevel)
    levelHover:EnableMouse(true)
    levelHover:SetScript("OnEnter", function(selfH)
        local events = ns:Events()
        local ev = events and events[EventsUI.selectedEventId]
        if not ev then return end
        GameTooltip:SetOwner(selfH, "ANCHOR_NONE")
        GameTooltip:SetPoint("TOPLEFT", selfH, "BOTTOMLEFT", -4, -2)
        AddLevelLines(ev)
        GameTooltip:Show()
    end)
    levelHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.detLevelHover = levelHover

    -- Wanted classes line (hidden when any class is welcome)
    self.detClasses = Theme.Font(hdr, "GameFontHighlightSmall")
    self.detClasses:SetPoint("TOPLEFT", self.detWhen, "BOTTOMLEFT", 0, -2)
    self.detClasses:SetWidth(SIDE_W - 36)
    self.detClasses:SetJustifyH("LEFT")
    self.detClasses:SetWordWrap(false)
    ApplyShadow(self.detClasses)
    self.detClasses:Hide()

    local classesHover = CreateFrame("Frame", nil, hdr)
    classesHover:SetAllPoints(self.detClasses)
    classesHover:EnableMouse(true)
    classesHover:SetScript("OnEnter", function(selfH)
        local events = ns:Events()
        local ev = events and events[EventsUI.selectedEventId]
        if not ev or (ev.wantedClasses or 0) == 0 then return end
        GameTooltip:SetOwner(selfH, "ANCHOR_NONE")
        GameTooltip:SetPoint("TOPLEFT", selfH, "BOTTOMLEFT", -4, -2)
        AddWantedClassLines(ev)
        GameTooltip:Show()
    end)
    classesHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    classesHover:Hide()
    self.detClassesHover = classesHover

    -- Organizer-validated roster badge (hidden on open events)
    self.detApproval = Theme.Font(hdr, "GameFontHighlightSmall", C.CYAN)
    self.detApproval:SetPoint("TOPLEFT", self.detWhen, "BOTTOMLEFT", 0, -2)
    self.detApproval:SetWidth(SIDE_W - 36)
    self.detApproval:SetJustifyH("LEFT")
    self.detApproval:SetWordWrap(false)
    ApplyShadow(self.detApproval)
    self.detApproval:Hide()

    self.detAuthor = Theme.Font(hdr, "GameFontHighlightSmall", { 0.84, 0.86, 0.90 })
    self.detAuthor:SetPoint("TOPLEFT", self.detWhen, "BOTTOMLEFT", 0, -2)
    self.detAuthor:SetWidth(SIDE_W - 36)
    self.detAuthor:SetJustifyH("LEFT")
    self.detAuthor:SetWordWrap(false)
    ApplyShadow(self.detAuthor)

    self.detNote = Theme.Font(hdr, "GameFontHighlightSmall", { 0.94, 0.88, 0.70 })
    self.detNote:SetPoint("TOPLEFT", self.detAuthor, "BOTTOMLEFT", 0, -4)
    self.detNote:SetWidth(SIDE_W - 36)
    self.detNote:SetJustifyH("LEFT")
    self.detNote:SetMaxLines(2)
    ApplyShadow(self.detNote)

    local noteHover = CreateFrame("Frame", nil, hdr)
    noteHover:SetAllPoints(self.detNote)
    noteHover:EnableMouse(true)
    noteHover:SetScript("OnEnter", function(selfH)
        if not EventsUI.detNoteFull or EventsUI.detNoteFull == "" then return end
        GameTooltip:SetOwner(selfH, "ANCHOR_NONE")
        GameTooltip:SetPoint("TOPLEFT", selfH, "BOTTOMLEFT", -4, -2)
        GameTooltip:AddLine(EventsUI.detNoteFull, 0.94, 0.88, 0.70, true)
        GameTooltip:Show()
    end)
    noteHover:SetScript("OnLeave", function() GameTooltip:Hide() end)

    self.detEditBtn = Theme.SmallButton(hdr, L.EDIT, 68, 20)
    self.detEditBtn:SetPoint("BOTTOMRIGHT", -96, 6)
    self.detEditBtn:SetScript("OnClick", function()
        local events = ns:Events()
        local ev = events and events[EventsUI.selectedEventId]
        if ev then EventsUI:OpenEditModal(ev) end
    end)

    self.detDelBtn = Theme.DangerButton(hdr, L.DELETE, 86, 20, function()
        local events = ns:Events()
        EventsUI:ConfirmDelete(events and events[EventsUI.selectedEventId])
    end)
    self.detDelBtn:SetPoint("BOTTOMRIGHT", -6, 6)

    -- My Check-in Card
    local chk = CreateFrame("Frame", nil, det)
    chk:SetPoint("TOPLEFT", hdr, "BOTTOMLEFT", 0, -6)
    chk:SetPoint("TOPRIGHT", hdr, "BOTTOMRIGHT", 0, -6)
    chk:SetHeight(84)
    Theme.Tex(chk, "BACKGROUND", C.BG_CARD, 0.94):SetAllPoints()
    Theme.Border(chk, C.BORDER_GOLD, 0.72)
    self.checkinBox = chk

    local chkTitle = Theme.Font(chk, "GameFontNormal", C.GOLD)
    chkTitle:SetPoint("TOPLEFT", 8, -7)
    chkTitle:SetText(L.MY_CHECKIN)

    self.myStatusLabel = Theme.Font(chk, "GameFontHighlightSmall")
    self.myStatusLabel:SetPoint("TOPRIGHT", -8, -7)

    self.rsvpRoleChecks = {}
    for k, roleInfo in ipairs(ns.ROLES) do
        local cb = Theme.CreateRoleCheckbox(chk, roleInfo)
        cb:SetPoint("TOPLEFT", 6 + (k - 1) * 94, -26)
        cb:SetScript("OnClick", function(selfCb) EventsUI:OnCheckinRoleToggled(selfCb) end)
        self.rsvpRoleChecks[k] = cb
    end

    local btnW = math.floor((SIDE_W - 44) / 3)
    self.btnYes = Theme.Chip(chk, StatusText("yes"), btnW, 22, function() EventsUI:CommitCheckin("yes") end)
    self.btnYes:SetPoint("BOTTOMLEFT", 8, 7)
    self.btnMaybe = Theme.Chip(chk, StatusText("maybe"), btnW, 22, function() EventsUI:CommitCheckin("maybe") end)
    self.btnMaybe:SetPoint("LEFT", self.btnYes, "RIGHT", 4, 0)
    self.btnNo = Theme.Chip(chk, StatusText("no"), btnW, 22, function() EventsUI:CommitCheckin("no") end)
    self.btnNo:SetPoint("LEFT", self.btnMaybe, "RIGHT", 4, 0)
    self.statusBtns = { yes = self.btnYes, maybe = self.btnMaybe, no = self.btnNo }

    self.rosterCountsText = Theme.Font(det, "GameFontHighlightSmall")
    self.rosterCountsText:SetPoint("TOPLEFT", chk, "BOTTOMLEFT", 2, -8)
    self.rosterCountsText:SetPoint("TOPRIGHT", chk, "BOTTOMRIGHT", -2, -8)
    self.rosterCountsText:SetJustifyH("LEFT")

    self.inviteAllBtn = CreateFrame("Button", nil, det, "UIPanelButtonTemplate")
    self.inviteAllBtn:SetHeight(22)
    self.inviteAllBtn:SetPoint("TOPLEFT", self.rosterCountsText, "BOTTOMLEFT", -2, -5)
    self.inviteAllBtn:SetPoint("TOPRIGHT", self.rosterCountsText, "BOTTOMRIGHT", 2, -5)
    self.inviteAllBtn:SetText(L.INVITE_ALL)
    self.inviteAllBtn:SetScript("OnClick", function()
        if EventsUI.selectedEventId then
            ns.GroupInvite:InviteEventPresent(EventsUI.selectedEventId)
        end
    end)

    -- 1-click guild chat announcement & Discord copy bar
    local halfW = math.floor((SIDE_W - 24) / 2)
    self.announceBtn = Theme.Chip(det, L.ANNOUNCE_GUILD, halfW, 20, function()
        if EventsUI.selectedEventId then ns.AnnounceEventInGuild(EventsUI.selectedEventId) end
    end)
    self.announceBtn:SetPoint("TOPLEFT", self.inviteAllBtn, "BOTTOMLEFT", 0, -4)

    self.discordBtn = Theme.Chip(det, L.COPY_DISCORD, halfW, 20, function()
        local events = ns:Events()
        local ev = events and events[EventsUI.selectedEventId]
        if ev then EventsUI:OpenDiscordExport(ev) end
    end)
    self.discordBtn:SetPoint("TOPRIGHT", self.inviteAllBtn, "BOTTOMRIGHT", 0, -4)

    local rsf, rcontent, rsb, rsetScroll, rupdateThumb = Theme.CreateScrollArea(det, 36)
    rsf:SetPoint("TOPLEFT", self.announceBtn, "BOTTOMLEFT", 0, -6)
    rsf:SetPoint("BOTTOMRIGHT", -22, 6)
    rcontent:SetWidth(SIDE_W - 36)
    rsb:SetPoint("TOPRIGHT", self.discordBtn, "BOTTOMRIGHT", 2, -8)
    rsb:SetPoint("BOTTOMRIGHT", det, "BOTTOMRIGHT", -4, 8)
    self.rosterSf, self.rosterContent, self.rosterSetScroll, self.rosterUpdateThumb = rsf, rcontent, rsetScroll, rupdateThumb

    self.rosterHeaderPool = Theme.Pool(function() return EventsUI:CreateRosterSectionHeader() end)
    self.rosterRowPool = Theme.Pool(function() return EventsUI:CreateRosterPlayerRow() end)
end

-- Shows the art of the event's first instance (nil: custom event or no art), cropped to the header.
function EventsUI:SetHeaderArt(instId)
    local spec = ns.Instances:GetArt(instId)
    self.detArtSpec = spec
    if not spec then
        self.detArt:Hide()
        self.detArtShade:Hide()
        return
    end
    self.detArt:SetTexture(spec.file)
    self.detArt:Show()
    self.detArtShade:SetAlpha(spec.shade or 1)
    self.detArtShade:Show()
    self:LayoutHeaderArt()
end

-- Crops the art region to the current header size (no stretching), around the art's focus point.
function EventsUI:LayoutHeaderArt()
    local spec = self.detArtSpec
    if not spec then return end
    local w, h = self.detHeader:GetWidth() - 2, self.detHeader:GetHeight() - 2
    if not w or not h or w <= 0 or h <= 0 then return end
    local l, r, t, b = spec.l, spec.r, spec.t, spec.b
    local target = w / h
    if target > spec.aspect then
        -- wider than the art: keep a horizontal band, centered on the focus but inside the region
        local keep = (b - t) * spec.aspect / target
        local mid = t + (b - t) * (spec.focus or 0.5)
        mid = math.max(t + keep / 2, math.min(b - keep / 2, mid))
        t, b = mid - keep / 2, mid + keep / 2
    else
        local keep = (r - l) * target / spec.aspect -- narrower: keep a centered vertical band
        local mid = l + (r - l) * 0.5
        l, r = mid - keep / 2, mid + keep / 2
    end
    self.detArt:SetTexCoord(l, r, t, b)
end

function EventsUI:CreateOverviewRow()
    local row = CreateFrame("Button", nil, self.ovContent)
    row:SetSize(SIDE_W - 38, 52)
    row.bg = Theme.Tex(row, "BACKGROUND", C.BG_CARD, 0.92)
    row.bg:SetAllPoints()
    row.hl = Theme.Tex(row, "ARTWORK", C.HOVER, 0.09)
    row.hl:SetAllPoints()
    row.hl:SetAlpha(0)
    row.bd = Theme.Border(row, C.BORDER_SOFT, 0.70)
    row.stripe = Theme.Tex(row, "ARTWORK", C.STATUS_NONE_BD, 1, 1)
    row.stripe:SetWidth(3)
    row.stripe:SetPoint("TOPLEFT", 1, -1)
    row.stripe:SetPoint("BOTTOMLEFT", 1, 1)

    row.title = Theme.Font(row, "GameFontNormal", C.GOLD)
    row.title:SetPoint("TOPLEFT", 8, -5)
    row.title:SetWidth(SIDE_W - 138)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)

    row.status = Theme.Font(row, "GameFontHighlightSmall")
    row.status:SetPoint("TOPRIGHT", -6, -6)

    row.when = Theme.Font(row, "GameFontHighlightSmall")
    row.when:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
    row.when:SetJustifyH("LEFT")

    row.counts = Theme.Font(row, "GameFontHighlightSmall", C.TEXT_LIGHT)
    row.counts:SetPoint("BOTTOMRIGHT", -6, 4)

    row.level = Theme.Font(row, "GameFontHighlightSmall", C.TEXT_LIGHT)
    row.level:SetPoint("BOTTOMLEFT", 8, 4)
    row.level:SetPoint("BOTTOMRIGHT", row.counts, "BOTTOMLEFT", -6, 0)
    row.level:SetJustifyH("LEFT")
    row.level:SetWordWrap(false)

    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(selfRow, button)
        if not selfRow.ev then return end
        if button == "RightButton" then
            EventsUI:OpenQuickMenu(selfRow)
        else
            EventsUI:SelectEvent(selfRow.ev.id)
        end
    end)
    row:SetScript("OnEnter", function(selfRow)
        Theme.HoverIn(selfRow.hl)
        local ev = selfRow.ev
        if not ev then return end
        local di = EventsUI.ui:DayIndexOf(ev.startTs)
        if di then EventsUI.grid:ShowGhost(di, EventsUI.ui.days[di], ev.startTs, ev.endTs, false) end
        local roster = EventsUI:Roster(ev.id)
        local myStatus = MyVisualStatus(ev, roster)
        local size = EventSize(ev)
        GameTooltip:SetOwner(selfRow, "ANCHOR_LEFT")
        local titleLine = ns.GetEventTitle(ev)
        if size then titleLine = titleLine .. " (" .. string.format(L.PLAYERS_SHORT, size) .. ")" end
        GameTooltip:AddLine(titleLine, 1, 0.82, 0)
        GameTooltip:AddLine(Theme.LongDate(ev.startTs) .. ", " .. Theme.HM(ev.startTs) .. " - " .. Theme.HM(ev.endTs), 1, 1, 1)
        GameTooltip:AddLine(string.format(L.EVENT_ORGANIZER, ns.FormatPlayerName(ev.author, ev.class, ev.level)), 0.85, 0.88, 0.94)
        AddLevelLines(ev)
        AddWantedClassLines(ev)
        if ev.approval then
            GameTooltip:AddLine(Theme.Icon(Theme.ICON.CLOCK, 11) .. " " .. Theme.Color("CYAN", L.APPROVAL_HEADER), 1, 1, 1)
        end
        if ev.note and ev.note ~= "" then
            GameTooltip:AddLine(ev.note, 0.92, 0.86, 0.68, true)
        end
        GameTooltip:AddLine(RosterCountsLine(ev, roster), 0.9, 0.95, 1)
        GameTooltip:AddLine(string.format(L.MY_CHECKIN_FMT, StatusText(myStatus)), 1, 1, 1)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(selfRow)
        Theme.HoverOut(selfRow.hl)
        EventsUI.grid:HideGhost()
        GameTooltip:Hide()
    end)
    return row
end

-- Selectable copy-paste modal for Discord export (<t:unix:F> timestamps).
function EventsUI:OpenDiscordExport(ev)
    if not ev then return end
    if not self.discordDialog then
        local dlg = Theme.CreateDialog("ScheduleWoWDiscordDialog", self.ui.frame, L.DISCORD_TITLE, 420, 260)
        local hint = Theme.Font(dlg, "GameFontHighlightSmall", C.TEXT_MUTED)
        hint:SetPoint("TOPLEFT", 18, -32)
        hint:SetPoint("TOPRIGHT", -18, -32)
        hint:SetJustifyH("LEFT")
        hint:SetText(L.DISCORD_HINT)

        local boxInset = Theme.CreateInset(dlg)
        boxInset:SetPoint("TOPLEFT", 16, -62)
        boxInset:SetPoint("BOTTOMRIGHT", -16, 48)

        local sf, content, sb, setScroll = Theme.CreateScrollArea(boxInset, 24)
        sf:SetPoint("TOPLEFT", 6, -6)
        sf:SetPoint("BOTTOMRIGHT", -22, 6)
        content:SetSize(356, 140)
        sb:SetPoint("TOPRIGHT", boxInset, "TOPRIGHT", -4, -6)
        sb:SetPoint("BOTTOMRIGHT", boxInset, "BOTTOMRIGHT", -4, 6)

        local eb = CreateFrame("EditBox", nil, content)
        eb:SetPoint("TOPLEFT", 2, -2)
        eb:SetWidth(350)
        eb:SetHeight(140)
        if eb.SetMultiLine then eb:SetMultiLine(true) end
        eb:SetAutoFocus(false)
        if eb.SetFontObject then eb:SetFontObject("GameFontHighlightSmall") end
        eb:SetScript("OnEscapePressed", function() dlg:Hide() end)
        dlg.editBox = eb
        dlg.setScroll = setScroll

        local closeBtn = CreateFrame("Button", nil, dlg, "UIPanelButtonTemplate")
        closeBtn:SetSize(96, 24)
        closeBtn:SetPoint("BOTTOMRIGHT", -18, 14)
        closeBtn:SetText(L.CLOSE)
        closeBtn:SetScript("OnClick", function() dlg:Hide() end)
        self.discordDialog = dlg
    end
    local dlg = self.discordDialog
    local text = ns.FormatDiscordExport(ev, self:Roster(ev.id))
    dlg.editBox:SetText(text)
    if dlg.setScroll then dlg.setScroll(0) end
    dlg:Show()
    if dlg.editBox.SetFocus then dlg.editBox:SetFocus() end
    if dlg.editBox.HighlightText then dlg.editBox:HighlightText() end
end

function EventsUI:CreateRosterSectionHeader()
    local btn = CreateFrame("Button", nil, self.rosterContent)
    btn:SetSize(SIDE_W - 38, 20)
    btn.bg = Theme.Tex(btn, "BACKGROUND", C.BG_CARD_ALT, 0.95)
    btn.bg:SetAllPoints()
    btn.hl = Theme.Tex(btn, "ARTWORK", C.HOVER, 0.09)
    btn.hl:SetAllPoints()
    btn.hl:SetAlpha(0)
    btn.txt = Theme.Font(btn, "GameFontNormalSmall", C.GOLD)
    btn.txt:SetPoint("LEFT", 6, 0)
    btn.txt:SetJustifyH("LEFT")
    btn:SetScript("OnEnter", function(selfB) if selfB.clickable then Theme.HoverIn(selfB.hl) end end)
    btn:SetScript("OnLeave", function(selfB) Theme.HoverOut(selfB.hl) end)
    return btn
end

function EventsUI:CreateRosterPlayerRow()
    local row = CreateFrame("Frame", nil, self.rosterContent)
    row:SetSize(SIDE_W - 38, 26)
    row.bg = Theme.Tex(row, "BACKGROUND", C.BG_CARD, 0.65)
    row.bg:SetAllPoints()
    row.hl = Theme.Tex(row, "ARTWORK", C.HOVER, 0.08)
    row.hl:SetAllPoints()
    row.hl:SetAlpha(0)
    local sep = Theme.Tex(row, "BORDER", C.BORDER_SOFT, 0.35)
    sep:SetHeight(1)
    sep:SetPoint("BOTTOMLEFT")
    sep:SetPoint("BOTTOMRIGHT")
    row:EnableMouse(true)

    row.name = Theme.Font(row, "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", 5, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -108, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.inv = Theme.SmallButton(row, L.INVITE, 60, 20)
    row.inv:SetPoint("RIGHT", -44, 0)
    row.inv:SetScript("OnClick", function() ns.InvitePlayer(row.who) end)
    row.inv:SetAlpha(0.80)

    row.inGroupTag = Theme.Font(row, "GameFontNormalSmall", C.SUCCESS)
    row.inGroupTag:SetPoint("RIGHT", -46, 0)
    row.inGroupTag:SetText(L.IN_GROUP_TAG)
    row.inGroupTag:Hide()

    row.msg = Theme.SmallButton(row, L.WHISPER, 38, 20)
    row.msg:SetPoint("LEFT", row.inv, "RIGHT", 2, 0)
    row.msg:SetScript("OnClick", function() ns.WhisperPlayer(row.who) end)
    row.msg:SetAlpha(0.80)

    -- Organizer-only controls on approval events: Confirm (on pending rows) / Unconfirm (on confirmed rows)
    row.acceptBtn = Theme.Chip(row, Theme.Icon(Theme.ICON.YES, 11) .. " " .. L.ROSTER_CONFIRM_BTN, 60, 20, function()
        if EventsUI.selectedEventId and row.who and ns:SetEventAccepted(EventsUI.selectedEventId, row.who, true) then
            EventsUI.ui:Notify(string.format(L.PLAYER_CONFIRMED_MSG, row.who), "success")
        end
    end)
    Theme.SetChipActive(row.acceptBtn, true, C.STATUS_YES_BD, C.STATUS_YES_BG)
    row.acceptBtn:SetPoint("RIGHT", -44, 0)
    row.acceptBtn.tooltip = L.ROSTER_CONFIRM_TIP
    row.acceptBtn:Hide()

    row.unconfirmBtn = Theme.SmallButton(row, "x", 20, 20)
    row.unconfirmBtn:SetPoint("RIGHT", -106, 0)
    row.unconfirmBtn:SetScript("OnClick", function()
        if EventsUI.selectedEventId and row.who and ns:SetEventAccepted(EventsUI.selectedEventId, row.who, false) then
            EventsUI.ui:Notify(string.format(L.PLAYER_UNCONFIRMED_MSG, row.who), "info")
        end
    end)
    row.unconfirmBtn:SetScript("OnEnter", function(selfB)
        Theme.HoverIn(row.hl)
        selfB:SetAlpha(1)
        GameTooltip:SetOwner(selfB, "ANCHOR_LEFT")
        GameTooltip:AddLine(L.ROSTER_UNCONFIRM_TIP, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.unconfirmBtn:SetScript("OnLeave", function(selfB)
        GameTooltip:Hide()
        selfB:SetAlpha(0.80)
    end)
    row.unconfirmBtn:SetAlpha(0.80)
    row.unconfirmBtn:Hide()

    Theme.HoverGroup(row, function(selfRow)
        Theme.HoverIn(selfRow.hl)
        selfRow.inv:SetAlpha(1)
        selfRow.msg:SetAlpha(1)
        selfRow.unconfirmBtn:SetAlpha(1)
        local onAction = (selfRow.acceptBtn:IsShown() and selfRow.acceptBtn:IsMouseOver())
            or (selfRow.unconfirmBtn:IsShown() and selfRow.unconfirmBtn:IsMouseOver())
        if selfRow.levelTip and not onAction then
            GameTooltip:SetOwner(selfRow, "ANCHOR_LEFT")
            GameTooltip:AddLine(selfRow.levelTip, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end, function(selfRow)
        Theme.HoverOut(selfRow.hl)
        GameTooltip:Hide()
        selfRow.inv:SetAlpha(0.80)
        selfRow.msg:SetAlpha(0.80)
        selfRow.unconfirmBtn:SetAlpha(0.80)
    end, { row.inv, row.msg, row.acceptBtn, row.unconfirmBtn })
    return row
end

---------------------------------------------------------------------------
-- Check-in Interaction Logic
---------------------------------------------------------------------------
function EventsUI:GetCheckedRoles()
    local mask = 0
    for _, cb in ipairs(self.rsvpRoleChecks or {}) do
        if cb:GetChecked() then mask = bit.bor(mask, cb.bit) end
    end
    return mask
end

function EventsUI:CommitCheckin(status)
    if not self.selectedEventId then return end
    local roles = self:GetCheckedRoles()
    if (status == "yes" or status == "maybe") and roles == 0 then
        Theme.Shake(self.checkinBox)
        self.ui:Notify(L.NO_ROLE, "error")
        return
    end
    local eventId = self.selectedEventId
    self:ConfirmLevel(eventId, status, function()
        if ns:SetMyRSVP(eventId, status, roles) then
            self.draftRoles = nil
            local ev = ns:Events() and ns:Events()[eventId]
            local vis = MyVisualStatus(ev, ns:GetEventRoster(eventId))
            Theme.Flash(self.statusBtns[status] and self.statusBtns[status].flash, 0.5)
            self.ui:Notify(string.format(L.CHECKIN_SAVED, StatusText(vis)), "success")
        end
    end)
end

function EventsUI:OnCheckinRoleToggled(clickedCb)
    if not self.selectedEventId then return end
    local my = ns:GetEventRoster(self.selectedEventId).myRsvp
    local roles = self:GetCheckedRoles()
    if my and (my.status == "yes" or my.status == "maybe") then
        if roles == 0 then
            -- Never let UI checkboxes desync from an active sign-up that requires >= 1 role.
            if clickedCb then clickedCb:SetChecked(true) end
            Theme.Shake(self.checkinBox)
            self.ui:Notify(L.NO_ROLE, "error")
            return
        end
        ns:SetMyRSVP(self.selectedEventId, my.status, roles)
    else
        -- Not signed up yet: remember the ticks, or the next refresh would undo them.
        self.draftRoles = { eventId = self.selectedEventId, mask = roles }
    end
end

---------------------------------------------------------------------------
-- Rendering (Grid + Side Panel)
---------------------------------------------------------------------------
function EventsUI:Refresh(now, today, blocked)
    if not self.leftHolder then return end
    self._rosters = {}
    local ui = self.ui
    self.grid:UpdateTimeOverlays(ui.days, now, today, ui.selectedDay)
    self.grid:SetBlocked(blocked)
    -- Light availability heat (everyone, me included) helps pick a time for a new event.
    self.grid:RenderHeat(ui.days, ns:Slots(), { maxAlpha = 0.16 })
    self:RenderGrid()
    self:RenderSide()
end

local function EventSignature(ev, roster)
    -- The sum of every RSVP rev changes whenever anyone's status or roles change
    local my = roster.myRsvp
    local revSum = 0
    for _, list in ipairs({ roster.yes, roster.maybe, roster.no }) do
        for _, rv in ipairs(list) do revSum = revSum + (rv.rev or 0) end
    end
    return table.concat({
        ev.rev, #roster.confirmed, #roster.yes, #roster.maybe, #roster.no,
        ev.approval and 1 or 0, ev.wantedClasses or 0, my and my.rev or 0, revSum,
    }, ":")
end

function EventsUI:RenderGrid()
    Theme.ReleaseAll(self.cardPool)
    local events = ns:Events()
    local counts = {}
    if not events then
        self.ui:SetHeaderBadges(nil)
        return
    end

    local seed = (self.seen == nil)
    local seen = self.seen or {}
    self.seen = seen
    local rendered = {} -- id -> signature; committed to `seen` after ALL segments were drawn

    for i, col in ipairs(self.cols) do
        local d0 = self.ui.days[i]
        local d1 = Theme.AddDays(d0, 1)
        local len = d1 - d0
        local dayItems = {}

        for _, ev in pairs(events) do
            if not ev.deleted and ev.startTs < d1 and ev.endTs > d0 then
                dayItems[#dayItems + 1] = {
                    id = ev.id,
                    startTs = math.max(ev.startTs, d0),
                    endTs = math.min(ev.endTs, d1),
                    ev = ev,
                }
            end
        end
        counts[i] = #dayItems

        Theme.LayoutLanes(dayItems)
        local availW = DAY_W - 4
        for _, it in ipairs(dayItems) do
            local ev = it.ev
            local roster = self:Roster(ev.id)
            local myStatus = MyVisualStatus(ev, roster)
            local st = StatusOf(myStatus)
            local isSel = (ev.id == self.selectedEventId)

            local y0 = (it.startTs - d0) / len * CONTENT_H
            local y1 = (it.endTs - d0) / len * CONTENT_H
            local h = math.max(1, y1 - y0)
            local xOff, laneW = Theme.LaneBounds(it, availW)

            local card = Theme.Acquire(self.cardPool)
            card.ev = ev
            card.col = col
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", col, "TOPLEFT", xOff, -y0)
            card:SetSize(laneW, h)
            local ended = (ev.endTs <= Theme.Now())
            card:SetAlpha(ended and 0.58 or 1)
            card.bg:SetColorTexture(st.bg[1], st.bg[2], st.bg[3], st.bg[4])
            Theme.SetBorderColor(card.bd, isSel and C.BORDER_GOLD or st.bd, 0.98)
            card.stripe:SetColorTexture(st.bd[1], st.bd[2], st.bd[3], 1)
            card.stripe:SetShown(laneW >= 6)

            local icon = Theme.StatusIcon(myStatus, 11)
            local narrow = (laneW < 56)
            local labelTitle = narrow and ns.GetEventShortTitle(ev) or ns.GetEventTitle(ev)
            card.title:SetWidth(math.max(1, laneW - 9))
            card.title:SetText((icon ~= "" and (icon .. " ") or "") .. labelTitle)
            card.title:SetShown(h >= 17 and laneW >= 22)
            Theme.SetGridTime(card.time, ev.startTs, ev.endTs, h >= 35 and laneW - 9 or 0)
            local size = EventSize(ev)
            local activeCount = #roster.confirmed
            if narrow then
                local compact = size and string.format("%d/%d", activeCount, size) or tostring(activeCount)
                card.counts:SetText(compact)
                card.counts:SetShown(h >= 34 and laneW >= 24)
            else
                card.counts:SetText(Theme.RoleCountsIcons(roster.roleCounts, 10, " "))
                card.counts:SetShown(h >= 50 and card.counts:GetStringWidth() <= laneW - 9)
            end

            if size and h >= 24 and laneW >= 14 then
                local frac = math.min(1, activeCount / size)
                card.fill:SetWidth(math.max(1, (laneW - 8) * frac))
                card.fill:SetShown(frac > 0)
                card.fillBg:Show()
            else
                card.fill:Hide()
                card.fillBg:Hide()
            end

            local sig = EventSignature(ev, roster)
            if not seed and seen[ev.id] ~= sig then Theme.Flash(card.flash) end
            rendered[ev.id] = sig
        end
    end
    for id, sig in pairs(rendered) do seen[id] = sig end
    for id in pairs(seen) do
        if not events[id] then seen[id] = nil end
    end
    self.ui:SetHeaderBadges(counts)
end

function EventsUI:RenderSide()
    local events = ns:Events()
    local ev = (events and self.selectedEventId) and events[self.selectedEventId] or nil
    if ev and ev.deleted then
        self.selectedEventId = nil
        ev = nil
    end

    if not ev then
        self.detailPane:Hide()
        self.overviewPane:Show()
        self:RenderOverviewList()
        return
    end

    self.overviewPane:Hide()
    self.detailPane:Show()
    self:RenderEventDetail(ev)
end

function EventsUI:RenderOverviewList()
    Theme.ReleaseAll(self.ovRowPool)
    local events = ns:Events()
    if not events then
        self.ovCount:SetText("")
        self.ovEmpty:SetText(L.NOT_IN_GUILD)
        self.ovEmpty:Show()
        self.ovContent:SetHeight(10)
        self.ovUpdateThumb()
        return
    end

    local w0 = self.ui.days[1]
    local w1 = Theme.AddDays(self.ui.days[7], 1)
    if self.filterDay and (self.filterDay < w0 or self.filterDay >= w1) then
        self.filterDay = nil
    end
    local f0, f1 = w0, w1
    if self.filterDay then
        f0 = self.filterDay
        f1 = Theme.AddDays(self.filterDay, 1)
        self.dayFilterChip.txt:SetText(Theme.LongDate(self.filterDay) .. "  " .. Theme.Color("MUTED", "x"))
        self.dayFilterChip:SetWidth((self.dayFilterChip.txt:GetStringWidth() or 90) + 16)
        self.dayFilterChip:Show()
    else
        self.dayFilterChip:Hide()
    end

    local list = {}
    for _, ev in pairs(events) do
        if not ev.deleted and ev.startTs < f1 and ev.endTs > f0 then
            list[#list + 1] = ev
        end
    end
    table.sort(list, function(a, b)
        if a.startTs ~= b.startTs then return a.startTs < b.startTs end
        return a.id < b.id
    end)
    self.ovCount:SetText(#list > 0 and string.format(L.EVENTS_COUNT, #list) or "")

    local y = 0
    for _, ev in ipairs(list) do
        local roster = self:Roster(ev.id)
        local myStatus = MyVisualStatus(ev, roster)
        local st = StatusOf(myStatus)

        local row = Theme.Acquire(self.ovRowPool)
        row.ev = ev
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.ovContent, "TOPLEFT", 0, -y)
        row.stripe:SetColorTexture(st.bd[1], st.bd[2], st.bd[3], 1)
        row.title:SetText(ns.GetEventTitle(ev))
        row.status:SetText(StatusText(myStatus, 11))
        row.when:SetText(Theme.LongDate(ev.startTs) .. "  " .. Theme.HM(ev.startTs) .. "-" .. Theme.HM(ev.endTs))
        local size = EventSize(ev)
        local activeCount = #roster.confirmed
        local pendTag = (ev.approval and #roster.pending > 0) and Theme.Color("CYAN", " +" .. #roster.pending) or ""
        local present = size and (Theme.Color("GOLD", activeCount .. "/" .. size) .. pendTag .. "   ")
            or (pendTag ~= "" and (Theme.Color("GOLD", activeCount) .. pendTag .. "   ") or "")
        row.counts:SetText(present .. Theme.RoleCountsIcons(roster.roleCounts, 11))
        row.level:SetText(EventLevelLine(ev, true) or "")
        y = y + 56
    end

    self.ovContent:SetHeight(math.max(10, y))
    self.ovUpdateThumb()
    self.ovEmpty:SetText(L.NO_EVENTS)
    self.ovEmpty:SetShown(#list == 0)
end

function EventsUI:RenderEventDetail(ev)
    local roster = self:Roster(ev.id)
    local size = EventSize(ev)
    local instIds = ns.GetEventInstances(ev)

    local titleStr = ns.GetEventTitle(ev)
    if size then
        titleStr = titleStr .. " " .. Theme.Color("MUTED", "(" .. string.format(L.PLAYERS_SHORT, size) .. ")")
        local inst = #instIds == 1 and ns.Instances:Get(instIds[1])
        if inst and inst.forever then
            titleStr = titleStr .. " " .. Theme.Color("CYAN", "[" .. L.FOREVER_TAG .. "]")
        end
    end
    self.detTitle:SetText(titleStr)
    self.detTitleFull = ns.GetEventTitle(ev)
    self.detWhen:SetText(Theme.LongDate(ev.startTs) .. ", " .. Theme.HM(ev.startTs) .. " - " .. Theme.HM(ev.endTs))
    local levelLine = EventLevelLine(ev)
    self.detLevel:SetText(levelLine or "")
    self.detLevel:SetShown(levelLine ~= nil)
    self.detLevelHover:SetShown(levelLine ~= nil)

    local prevLine = levelLine and self.detLevel or self.detWhen
    local wantedLine = EventWantedLine(ev)
    self.detClasses:ClearAllPoints()
    self.detClasses:SetPoint("TOPLEFT", prevLine, "BOTTOMLEFT", 0, -2)
    self.detClasses:SetText(wantedLine or "")
    self.detClasses:SetShown(wantedLine ~= nil)
    self.detClassesHover:SetShown(wantedLine ~= nil)
    if wantedLine then prevLine = self.detClasses end

    self.detApproval:ClearAllPoints()
    self.detApproval:SetPoint("TOPLEFT", prevLine, "BOTTOMLEFT", 0, -2)
    if ev.approval then
        self.detApproval:SetText(Theme.Icon(Theme.ICON.CLOCK, 11) .. " " .. L.APPROVAL_HEADER)
        self.detApproval:Show()
        prevLine = self.detApproval
    else
        self.detApproval:SetText("")
        self.detApproval:Hide()
    end

    self.detAuthor:ClearAllPoints()
    self.detAuthor:SetPoint("TOPLEFT", prevLine, "BOTTOMLEFT", 0, -2)
    self.detAuthor:SetText(string.format(L.EVENT_ORGANIZER, ns.FormatPlayerName(ev.author, ev.class, ev.level)))
    if ev.note and ev.note ~= "" then
        self.detNote:SetText(ev.note)
        self.detNoteFull = ev.note
        self.detNote:Show()
    else
        self.detNote:SetText("")
        self.detNoteFull = nil
        self.detNote:Hide()
    end

    local isAuthor = (ev.author == ns.me)
    self.detHeader:SetHeight(66
        + (levelLine and 14 or 0)
        + (wantedLine and 14 or 0)
        + (ev.approval and 14 or 0)
        + (self.detNote:IsShown() and 30 or 0)
        + (isAuthor and 26 or 0))
    self:SetHeaderArt(instIds[1])
    self.detEditBtn:SetShown(isAuthor)
    self.detDelBtn:SetShown(isAuthor)

    local my = roster.myRsvp
    local myStatus = my and my.status or "none"
    local myVisStatus = MyVisualStatus(ev, roster)
    self.myStatusLabel:SetText(StatusText(myVisStatus))

    local rolesToShow = (my and my.roles and my.roles > 0) and my.roles or (ns.db.lastRoles or ns.ROLE_DPS)
    local draft = self.draftRoles
    if draft and draft.eventId == ev.id and myStatus ~= "yes" and myStatus ~= "maybe" then
        rolesToShow = draft.mask
    end
    for _, cb in ipairs(self.rsvpRoleChecks) do
        cb:SetChecked(ns.HasBit(rolesToShow, cb.bit))
    end

    local yesBd = (myVisStatus == "pending") and C.STATUS_PENDING_BD or C.STATUS_YES_BD
    local yesBg = (myVisStatus == "pending") and C.STATUS_PENDING_BG or C.STATUS_YES_BG
    Theme.SetChipActive(self.btnYes,   myStatus == "yes",   yesBd,            yesBg)
    Theme.SetChipActive(self.btnMaybe, myStatus == "maybe", C.STATUS_MAYBE_BD, C.STATUS_MAYBE_BG)
    Theme.SetChipActive(self.btnNo,    myStatus == "no",    C.STATUS_NO_BD,    C.STATUS_NO_BG)

    local countsLine = RosterCountsLine(ev, roster)
    if size then countsLine = countsLine .. "   " .. Theme.Color("GOLD", #roster.confirmed .. "/" .. size) end
    self.rosterCountsText:SetText(countsLine)
    if ev.approval then
        self.inviteAllBtn:SetText(string.format(L.INVITE_CONFIRMED, #roster.confirmed))
        self.inviteAllBtn:SetEnabled(#roster.confirmed > 0)
    else
        self.inviteAllBtn:SetText(L.INVITE_ALL)
        self.inviteAllBtn:SetEnabled(#roster.yes > 0)
    end

    Theme.ReleaseAll(self.rosterHeaderPool)
    Theme.ReleaseAll(self.rosterRowPool)

    local y = 0
    local function AddHeader(text, color, onClick)
        local h = Theme.Acquire(self.rosterHeaderPool)
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", self.rosterContent, "TOPLEFT", 0, -y)
        h.txt:SetText(text)
        local c = color or C.GOLD
        h.txt:SetTextColor(c[1], c[2], c[3])
        h:SetScript("OnClick", onClick)
        h.clickable = onClick ~= nil
        h:EnableMouse(onClick ~= nil)
        y = y + 22
    end

    local inGroupSet = ns.GetCurrentGroupMembersSet()
    local function AddPlayerRow(rv, rowMode)
        local row = Theme.Acquire(self.rosterRowPool)
        row.who = rv.player
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", self.rosterContent, "TOPLEFT", 0, -y)
        local isMe = (rv.player == ns.me)
        local online = ns:IsPlayerOnline(rv.player)
        local dot = ""
        if not isMe then
            if online == true then
                dot = Theme.Color("ONLINE", "• ")
            elseif online == false then
                dot = Theme.Color("OFFLINE", "• ")
            end
        end
        local icons = rv.roles > 0 and (ns.RoleIconsInline(rv.roles, 13) .. " ") or ""
        local flexTag = ns.CountBits(rv.roles) > 1 and (" " .. Theme.Color("CYAN", "[" .. L.FLEX_TAG .. "]")) or ""
        -- Out-of-range level: red "[12-]" below, yellow "[60+]" above (not for absent players)
        local level = ns:GetPlayerLevel(rv.player, rv.level)
        local fit = rv.status ~= "no" and ns.GetEventLevelFit(ev, level) or nil
        local sign = FIT_SIGN[fit]
        row.levelTip = sign and string.format(L[FIT_ROSTER[fit]], level, ns.GetEventLevelText(ev)) or nil
        row.name:SetText(dot .. icons .. ns.FormatPlayerName(rv.player, rv.class, level,
            sign and (level .. sign), sign and Theme.HEX[FIT_HEX[fit]]) .. flexTag)

        local showAccept = isAuthor and ev.approval and (rowMode == "pending")
        local showUnconfirm = isAuthor and ev.approval and (rowMode == "confirmed")
        local grouped = (not isMe) and (inGroupSet[rv.player] == true)

        row.acceptBtn:ClearAllPoints()
        row.unconfirmBtn:ClearAllPoints()
        row.name:ClearAllPoints()
        row.name:SetPoint("LEFT", 5, 0)

        if showAccept then
            row.inv:Hide()
            row.inGroupTag:Hide()
            row.unconfirmBtn:Hide()
            row.msg:SetShown(not isMe)
            row.acceptBtn:SetPoint("RIGHT", isMe and -4 or -44, 0)
            row.acceptBtn:Show()
            row.name:SetPoint("RIGHT", row, "RIGHT", isMe and -68 or -108, 0)
        elseif showUnconfirm then
            row.acceptBtn:Hide()
            row.inGroupTag:SetShown(grouped)
            row.inv:SetShown((not isMe) and (not grouped))
            row.inv:SetEnabled(online ~= false)
            row.msg:SetShown(not isMe)
            row.unconfirmBtn:SetPoint("RIGHT", isMe and -4 or -106, 0)
            row.unconfirmBtn:Show()
            row.name:SetPoint("RIGHT", row, "RIGHT", isMe and -28 or -130, 0)
        else
            row.acceptBtn:Hide()
            row.unconfirmBtn:Hide()
            row.inGroupTag:SetShown(grouped)
            row.inv:SetShown((not isMe) and (not grouped))
            row.inv:SetEnabled(online ~= false)
            row.msg:SetShown(not isMe)
            row.name:SetPoint("RIGHT", row, "RIGHT", -108, 0)
        end

        row:SetAlpha((not isMe and online == false) and 0.62 or 1)
        y = y + 27
    end

    -- Confirmed (or all Signed up in open mode) grouped by primary role, with flex counts
    if ev.approval and #roster.confirmed == 0 then
        AddHeader(Theme.StatusIcon("confirmed", 12) .. " " .. L.ROSTER_CONFIRMED_EMPTY, C.TEXT_MUTED, nil)
        y = y + 3
    end
    for _, roleInfo in ipairs(ns.ROLES) do
        local list = roster.byRole[roleInfo.bit]
        local flexN = roster.flexCounts[roleInfo.bit] or 0
        if #list > 0 or flexN > 0 then
            local iconPrefix = ns.RoleIconsInline(roleInfo.bit, 13) .. " "
            local title = flexN > 0
                and string.format(L.ROSTER_FLEX_FMT, L[roleInfo.label], #list, flexN)
                or string.format(L.ROSTER_GROUP_FMT, L[roleInfo.label], #list)
            AddHeader(iconPrefix .. title, C.GOLD, nil)
            for _, rv in ipairs(list) do AddPlayerRow(rv, ev.approval and "confirmed" or nil) end
            y = y + 3
        end
    end

    local function FoldIcon(folded) return Theme.Icon(folded and Theme.ICON.PLUS or Theme.ICON.MINUS, 12) .. " " end

    if ev.approval and #roster.pending > 0 then
        AddHeader(FoldIcon(self.foldPending) .. Theme.StatusIcon("pending", 12) .. " " .. L.STATUS_PENDING .. " (" .. #roster.pending .. ")",
            C.STATUS_PENDING_BD, function()
                EventsUI.foldPending = not EventsUI.foldPending
                EventsUI:RenderEventDetail(ev)
            end)
        if not self.foldPending then
            for _, rv in ipairs(roster.pending) do AddPlayerRow(rv, "pending") end
        end
        y = y + 3
    end

    if #roster.maybe > 0 then
        AddHeader(FoldIcon(self.foldMaybe) .. Theme.StatusIcon("maybe", 12) .. " " .. L.STATUS_MAYBE .. " (" .. #roster.maybe .. ")",
            C.STATUS_MAYBE_BD, function()
                EventsUI.foldMaybe = not EventsUI.foldMaybe
                EventsUI:RenderEventDetail(ev)
            end)
        if not self.foldMaybe then
            for _, rv in ipairs(roster.maybe) do AddPlayerRow(rv) end
        end
        y = y + 3
    end

    if #roster.no > 0 then
        AddHeader(FoldIcon(self.foldNo) .. Theme.StatusIcon("no", 12) .. " " .. L.STATUS_NO .. " (" .. #roster.no .. ")",
            C.STATUS_NO_BD, function()
                EventsUI.foldNo = not EventsUI.foldNo
                EventsUI:RenderEventDetail(ev)
            end)
        if not self.foldNo then
            for _, rv in ipairs(roster.no) do AddPlayerRow(rv) end
        end
    end

    self.rosterContent:SetHeight(math.max(10, y))
    self.rosterUpdateThumb()
end

---------------------------------------------------------------------------
-- Create / Edit Event Modal
---------------------------------------------------------------------------
function EventsUI:CreateModal()
    local m = Theme.CreateDialog("ScheduleWoWEventModal", self.ui.frame, L.CREATE_EVENT, 424, 580)
    m:ClearAllPoints()
    m:SetPoint("TOPRIGHT", self.ui.frame, "TOPRIGHT", -16, -42)
    m.mode = "raid"          -- "raid" | "dungeon" | "custom"
    m.selectedInsts = {}     -- ordered: the first pick is the event's main instance; empty = any raid/dungeon
    m.instFilterText = ""
    m.instMyLevelOnly = false
    m.wantedClasses = 0
    m.dayTs = Theme.DayStart(Theme.Now())
    m.startMin = 20 * 60 + 30
    m.endMin = 23 * 60

    local typeLbl = Theme.Font(m, "GameFontNormal", C.GOLD)
    typeLbl:SetPoint("TOPLEFT", 18, -34)
    typeLbl:SetText(L.EVENT_INSTANCE)

    m.multiHint = Theme.Font(m, "GameFontHighlightSmall", C.TEXT_MUTED)
    m.multiHint:SetPoint("TOPRIGHT", -20, -36)
    m.multiHint:SetJustifyH("RIGHT")
    m.multiHint:SetText(string.format(L.EVENT_MULTI_HINT, ns.MAX_EVENT_INSTANCES))

    m.modeBtns = {}
    local modes = {
        { key = "raid",    label = L.EVENT_TYPE_RAID },
        { key = "dungeon", label = L.EVENT_TYPE_DUNGEON },
        { key = "custom",  label = L.EVENT_TYPE_CUSTOM },
    }
    for idx, info in ipairs(modes) do
        local b = Theme.Chip(m, info.label, 122, 22, function()
            if m.mode ~= info.key then
                m.mode = info.key
                EventsUI:RefreshModalMode(true)
                Theme.FadeIn(m.mode == "custom" and m.titleBox or m.instInset, 0.14)
            end
        end)
        b:SetPoint("TOPLEFT", 18 + (idx - 1) * 130, -54)
        b.key = info.key
        m.modeBtns[idx] = b
    end

    local instInset = Theme.CreateInset(m)
    instInset:SetPoint("TOPLEFT", 18, -82)
    instInset:SetPoint("TOPRIGHT", -18, -82)
    instInset:SetHeight(184)
    m.instInset = instInset

    -- Search + "My level" filter bar for the dungeon list
    local searchBox = CreateFrame("EditBox", nil, instInset, "InputBoxTemplate")
    searchBox:SetSize(256, 20)
    searchBox:SetPoint("TOPLEFT", 14, -7)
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
        m.instFilterText = txt:lower()
        EventsUI:RefreshModalMode(true)
    end)
    m.instSearch = searchBox

    m.instLevelBtn = Theme.Chip(instInset, L.MY_LEVEL_ONLY, 92, 20, function()
        m.instMyLevelOnly = not m.instMyLevelOnly
        EventsUI:RefreshModalMode(true)
    end)
    m.instLevelBtn:SetPoint("LEFT", searchBox, "RIGHT", 8, 0)

    local isf, icontent, isb, isetScroll, iupdateThumb = Theme.CreateScrollArea(instInset, 24)
    isf:SetPoint("TOPLEFT", 6, -32)
    isf:SetPoint("BOTTOMRIGHT", -22, 6)
    icontent:SetWidth(354)
    isb:SetPoint("TOPRIGHT", instInset, "TOPRIGHT", -4, -32)
    isb:SetPoint("BOTTOMRIGHT", instInset, "BOTTOMRIGHT", -4, 6)
    m.instSf, m.instContent, m.instSetScroll, m.instUpdateThumb = isf, icontent, isetScroll, iupdateThumb

    m.instHeaderPool = Theme.Pool(function()
        local fs = Theme.Font(icontent, "GameFontNormalSmall", C.TEXT_MUTED)
        fs:SetJustifyH("LEFT")
        return fs
    end)
    m.instBtnPool = Theme.Pool(function() return Theme.Chip(icontent, "", 350, 22, nil, "LEFT") end)

    local titleBox = CreateFrame("EditBox", nil, m, "InputBoxTemplate")
    titleBox:SetSize(376, 26)
    titleBox:SetPoint("TOPLEFT", 24, -92)
    titleBox:SetAutoFocus(false)
    titleBox:SetMaxLetters(ns.MAX_TITLE_LEN)
    titleBox:SetScript("OnEscapePressed", function(sb) sb:ClearFocus() end)
    titleBox:SetScript("OnEnterPressed", function(sb)
        sb:ClearFocus()
        EventsUI:SubmitModal()
    end)
    titleBox:SetScript("OnTabPressed", function()
        if m.noteBox and m.noteBox.SetFocus then m.noteBox:SetFocus() end
    end)
    titleBox:SetScript("OnTextChanged", function() Theme.ClearDialogError(m) end)
    titleBox:Hide()
    m.titleBox = titleBox

    local titleHint = Theme.Font(m, "GameFontDisableSmall")
    titleHint:SetPoint("TOPLEFT", titleBox, "BOTTOMLEFT", -4, -4)
    titleHint:SetText(L.EVENT_TITLE_HINT)
    titleHint:Hide()
    m.titleHint = titleHint

    -- Date & time steppers (mouse wheel over a value steps it)
    -- Keep the date/time, note, approval toggle, and wanted classes together in all modes.
    local fields = CreateFrame("Frame", nil, m)
    fields:SetPoint("BOTTOMLEFT", 0, 72)
    fields:SetPoint("BOTTOMRIGHT", 0, 72)
    fields:SetHeight(232)
    local pickerY = 0
    local function Row(label, y)
        local lbl = Theme.Font(fields, "GameFontNormal", C.GOLD)
        lbl:SetPoint("TOPLEFT", 18, y)
        lbl:SetText(label)
    end

    Row(L.EVENT_DATE, pickerY)
    m.dateStep = Theme.Stepper(fields, 190, function()
        local prevDay = Theme.AddDays(m.dayTs, -1)
        if prevDay >= Theme.DayStart(Theme.Now()) then
            m.dayTs = prevDay
            EventsUI:RefreshModalPickers()
        end
    end, function()
        local nextDay = Theme.AddDays(m.dayTs, 1)
        if nextDay <= Theme.DayStart(Theme.Now() + ns.MAX_AHEAD) then
            m.dayTs = nextDay
            EventsUI:RefreshModalPickers()
        end
    end)
    m.dateStep:SetPoint("TOPLEFT", 110, pickerY + 3)

    Row(L.EVENT_START, pickerY - 30)
    -- Start stays inside the picked day (0:00-23:45, no wrap) and drags the end along (same duration)
    local function ShiftStart(delta)
        local newStart = m.startMin + delta
        if newStart < 0 or newStart > 1425 then return end
        m.startMin = newStart
        m.endMin = m.endMin + delta
        EventsUI:RefreshModalPickers()
    end
    m.startStep = Theme.Stepper(fields, 90, function() ShiftStart(-15) end, function() ShiftStart(15) end)
    m.startStep:SetPoint("TOPLEFT", 110, pickerY - 27)

    Row(L.EVENT_END, pickerY - 60)
    m.endStep = Theme.Stepper(fields, 90, function()
        if m.endMin - 15 > m.startMin then
            m.endMin = m.endMin - 15
            EventsUI:RefreshModalPickers()
        end
    end, function()
        if m.endMin + 15 <= m.startMin + 12 * 60 then
            m.endMin = m.endMin + 15
            EventsUI:RefreshModalPickers()
        end
    end)
    m.endStep:SetPoint("TOPLEFT", 110, pickerY - 57)

    m.durationLabel = Theme.Font(fields, "GameFontHighlightSmall", C.GOLD)
    m.durationLabel:SetPoint("LEFT", m.endStep, "RIGHT", 16, 15)

    local noteLbl = Theme.Font(fields, "GameFontNormalSmall", C.TEXT_MUTED)
    noteLbl:SetPoint("TOPLEFT", 18, pickerY - 90)
    noteLbl:SetText(L.EVENT_NOTE)

    local noteBox = CreateFrame("EditBox", nil, fields, "InputBoxTemplate")
    noteBox:SetSize(376, 24)
    noteBox:SetPoint("TOPLEFT", 24, pickerY - 106)
    noteBox:SetAutoFocus(false)
    noteBox:SetMaxLetters(ns.MAX_NOTE_LEN)
    noteBox:SetScript("OnEscapePressed", function(sb) sb:ClearFocus() end)
    noteBox:SetScript("OnEnterPressed", function(sb)
        sb:ClearFocus()
        EventsUI:SubmitModal()
    end)
    noteBox:SetScript("OnTabPressed", function()
        if m.mode == "custom" and m.titleBox and m.titleBox.SetFocus then m.titleBox:SetFocus() end
    end)
    m.noteBox = noteBox

    -- Approval toggle ("Organizer validates roster")
    local approvalCb = CreateFrame("CheckButton", nil, fields, "UICheckButtonTemplate")
    approvalCb:SetSize(22, 22)
    approvalCb:SetPoint("TOPLEFT", 15, pickerY - 135)
    local approvalLbl = Theme.Font(approvalCb, "GameFontHighlightSmall", C.TEXT_LIGHT)
    approvalLbl:SetPoint("LEFT", approvalCb, "RIGHT", 3, 0)
    approvalLbl:SetText(L.EVENT_APPROVAL)
    approvalCb:SetScript("OnEnter", function(selfCb)
        GameTooltip:SetOwner(selfCb, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.EVENT_APPROVAL, 1, 0.82, 0)
        GameTooltip:AddLine(L.EVENT_APPROVAL_TIP, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    approvalCb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    m.approvalCheck = approvalCb

    -- Wanted classes selector (compact class-colored chips; empty = all classes welcome)
    local classLbl = Theme.Font(fields, "GameFontNormalSmall", C.TEXT_MUTED)
    classLbl:SetPoint("TOPLEFT", 18, pickerY - 163)
    classLbl:SetText(L.EVENT_WANTED_CLASSES)

    m.wantedAllBtn = Theme.Chip(fields, L.EVENT_WANTED_ALL, 54, 16, function()
        m.wantedClasses = 0
        EventsUI:RefreshModalClasses()
    end)
    m.wantedAllBtn:SetPoint("TOPRIGHT", -18, pickerY - 161)

    m.fields = fields
    m.classChipPool = Theme.Pool(function() return Theme.Chip(fields, "", 92, 20, nil, "CENTER") end)
    m.classChips = {}

    m.delBtn = Theme.DangerButton(m, L.DELETE, 96, 24, function()
        local ev = (m.editEventId and ns:Events() and ns:Events()[m.editEventId]) or m.editEvent
        EventsUI:ConfirmDelete(ev, function() m:Hide() end)
    end)
    m.delBtn:SetPoint("BOTTOMLEFT", 18, 16)

    m.saveBtn = CreateFrame("Button", nil, m, "UIPanelButtonTemplate")
    m.saveBtn:SetSize(96, 24)
    m.saveBtn:SetPoint("BOTTOMRIGHT", -18, 16)
    m.saveBtn:SetText(L.SAVE)
    m.saveBtn:SetScript("OnClick", function() EventsUI:SubmitModal() end)

    m.cancelBtn = Theme.SecondaryButton(m, L.CANCEL, 84, 24, function() m:Hide() end)
    m.cancelBtn:SetPoint("RIGHT", m.saveBtn, "LEFT", -6, 0)

    self.modal = m
end

function EventsUI:RefreshModalMode(resetScroll)
    local m = self.modal
    if not m then return end
    for _, b in ipairs(m.modeBtns) do
        Theme.SetChipActive(b, b.key == m.mode)
    end

    if m.mode == "custom" then
        m:SetHeight(450)
        m.instInset:Hide()
        m.multiHint:Hide()
        m.titleBox:Show()
        m.titleHint:Show()
        return
    end

    m:SetHeight(580)
    m.titleBox:Hide()
    m.titleHint:Hide()
    m.instInset:Show()
    m.multiHint:Show()
    local isDungeon = (m.mode == "dungeon")
    m.instSearch:SetShown(isDungeon)
    m.instLevelBtn:SetShown(isDungeon)
    Theme.SetChipActive(m.instLevelBtn, m.instMyLevelOnly)
    m.instSf:ClearAllPoints()
    m.instSf:SetPoint("TOPLEFT", 6, isDungeon and -32 or -6)
    m.instSf:SetPoint("BOTTOMRIGHT", -22, 6)

    Theme.ReleaseAll(m.instHeaderPool)
    Theme.ReleaseAll(m.instBtnPool)

    local list = ns.Instances:GetByType(m.mode)
    -- Keep only the picks of the current type. No pick = "any raid / any dungeon" (decided later).
    local kept, selectedSet = {}, {}
    for _, id in ipairs(m.selectedInsts or {}) do
        local inst = ns.Instances:Get(id)
        if inst and inst.type == m.mode and not selectedSet[id] then
            kept[#kept + 1] = id
            selectedSet[id] = true
        end
    end
    m.selectedInsts = kept

    local query = isDungeon and (m.instFilterText or "") or ""
    local myLevel = (UnitLevel and tonumber(UnitLevel("player"))) or 60
    local y = 4

    -- First row: "Any raid" / "Any dungeon", checked while no specific instance is picked.
    local anySelected = (#kept == 0)
    local anyBtn = Theme.Acquire(m.instBtnPool)
    anyBtn:ClearAllPoints()
    anyBtn:SetPoint("TOPLEFT", m.instContent, "TOPLEFT", 2, -y)
    local anyMark = anySelected and Theme.Icon(Theme.ICON.CHECK, 14)
        or "|TInterface\\Buttons\\UI-CheckBox-Up:14:14|t"
    anyBtn.txt:SetText(anyMark .. " " .. Theme.Color("ANY", isDungeon and L.ANY_DUNGEON or L.ANY_RAID))
    Theme.SetChipActive(anyBtn, anySelected, C.BORDER_GOLD, C.SELECTED_BG)
    anyBtn:SetScript("OnClick", function()
        Theme.ClearDialogError(m)
        m.selectedInsts = {}
        EventsUI:RefreshModalMode()
    end)
    m.instAnyBtn = anyBtn
    y = y + 26
    local upcomingShown = false
    for _, inst in ipairs(list) do
        local name = ns.Instances:GetName(inst.id)
        local short = ns.Instances:GetShortName(inst.id)
        local isSelected = selectedSet[inst.id] == true
        local matchSearch = (query == "")
            or name:lower():find(query, 1, true)
            or short:lower():find(query, 1, true)
        local matchLevel = (not isDungeon) or (not m.instMyLevelOnly) or isSelected
            or (myLevel >= inst.minLevel - 4 and myLevel <= inst.maxLevel + 4)

        if matchSearch and matchLevel then
            if m.mode == "raid" and inst.upcoming and not upcomingShown then
                upcomingShown = true
                y = y + 4
                local hdr = Theme.Acquire(m.instHeaderPool)
                hdr:ClearAllPoints()
                hdr:SetPoint("TOPLEFT", m.instContent, "TOPLEFT", 6, -y)
                hdr:SetText("— " .. L.UPCOMING .. " —")
                y = y + 18
            end

            local b = Theme.Acquire(m.instBtnPool)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", m.instContent, "TOPLEFT", 2, -y)
            local meta = isDungeon
                and string.format(" (%s)", ns.Instances:GetLevelText(inst))
                or string.format(" (%s)", string.format(L.PLAYERS_SHORT, inst.size))
            local badge = inst.forever and (" " .. Theme.Color("CYAN", "[" .. L.FOREVER_TAG .. "]")) or ""
            local mark = isSelected and Theme.Icon(Theme.ICON.CHECK, 14)
                or "|TInterface\\Buttons\\UI-CheckBox-Up:14:14|t"
            b.txt:SetText(mark .. " " .. Theme.Color(inst.upcoming and "DIM" or "WHITE", name) .. Theme.Color("MUTED", meta) .. badge)
            Theme.SetChipActive(b, isSelected, C.BORDER_GOLD, C.SELECTED_BG)
            if not isSelected then b.txt:SetTextColor(1, 1, 1) end

            b:SetScript("OnClick", function()
                EventsUI:ToggleModalInstance(inst.id)
            end)
            y = y + 24
        end
    end

    m.instContent:SetHeight(math.max(10, y + 4))
    if resetScroll then m.instSetScroll(0) end
    m.instUpdateThumb()
end

-- Checks / unchecks an instance. Unchecking the last one falls back to "any raid / any dungeon".
function EventsUI:ToggleModalInstance(id)
    local m = self.modal
    if not m then return end
    Theme.ClearDialogError(m)
    local sel = m.selectedInsts or {}
    for i, cur in ipairs(sel) do
        if cur == id then
            table.remove(sel, i)
            self:RefreshModalMode()
            return
        end
    end
    if #sel >= ns.MAX_EVENT_INSTANCES then
        Theme.DialogError(m, string.format(L.EVENT_MAX_INSTANCES, ns.MAX_EVENT_INSTANCES))
        return
    end
    sel[#sel + 1] = id
    m.selectedInsts = sel
    self:RefreshModalMode()
end

function EventsUI:ToggleModalClass(classBit)
    local m = self.modal
    if not m or not classBit then return end
    local mask = m.wantedClasses or 0
    if ns.HasBit(mask, classBit) then
        m.wantedClasses = mask - classBit
    else
        m.wantedClasses = mask + classBit
    end
    self:RefreshModalClasses()
end

function EventsUI:RefreshModalClasses()
    local m = self.modal
    if not m or not m.classChipPool then return end
    Theme.ReleaseAll(m.classChipPool)
    wipe(m.classChips)
    local mask = ns.NormalizeWantedClasses(m.wantedClasses)
    m.wantedClasses = mask
    Theme.SetChipActive(m.wantedAllBtn, mask == 0, C.BORDER_GOLD, C.SELECTED_BG)

    local list = ns.GetFactionClasses(mask)
    for idx, info in ipairs(list) do
        local col = (idx - 1) % 4
        local row = math.floor((idx - 1) / 4)
        local chip = Theme.Acquire(m.classChipPool)
        chip:ClearAllPoints()
        chip:SetPoint("TOPLEFT", m.fields, "TOPLEFT", 18 + col * 96, -182 - row * 24)
        local active = ns.HasBit(mask, info.bit)
        local r, g, b = ns.GetClassColorRGB(info.token)
        local hex = ns.GetClassColorHex(info.token)
        local mark = active and (Theme.Icon(Theme.ICON.CHECK, 12) .. " ") or ""
        chip.txt:SetText(mark .. "|cff" .. hex .. (L[info.label] or info.token) .. "|r")
        Theme.SetChipActive(chip, active, { r, g, b, 0.95 }, { r * 0.25, g * 0.25, b * 0.25, 0.92 })
        chip:SetAlpha(active and 1 or 0.78)
        chip.classToken = info.token
        chip.classBit = info.bit
        chip:SetScript("OnClick", function() EventsUI:ToggleModalClass(info.bit) end)
        m.classChips[info.token] = chip
    end
end

function EventsUI:RefreshModalPickers()
    local m = self.modal
    if not m then return end
    m.dateStep.val:SetText(Theme.LongDateYear(m.dayTs))
    m.startStep.val:SetText(Theme.FormatMinutes(m.startMin))
    m.endStep.val:SetText(Theme.FormatMinutes(m.endMin))
    if m.durationLabel then
        m.durationLabel:SetText(FormatDuration(m.endMin - m.startMin))
    end
    local now = Theme.Now()
    m.dateStep.prev:SetEnabled(m.dayTs > Theme.DayStart(now))
    m.dateStep.next:SetEnabled(m.dayTs < Theme.DayStart(now + ns.MAX_AHEAD))
    m.startStep.prev:SetEnabled(m.startMin >= 15)
    m.startStep.next:SetEnabled(m.startMin + 15 <= 1425)
    m.endStep.prev:SetEnabled(m.endMin - 15 > m.startMin)
    m.endStep.next:SetEnabled(m.endMin + 15 <= m.startMin + 12 * 60)
    Theme.ClearDialogError(m)
end

function EventsUI:OpenCreateModal(prefillStart, prefillEnd)
    if not self.modal then self:CreateModal() end
    local m = self.modal
    m.editEvent = nil
    m.editEventId = nil
    Theme.SetDialogTitle(m, L.CREATE_EVENT)
    m.delBtn:Hide()

    local now = Theme.Now()
    if prefillStart and prefillEnd and prefillEnd > prefillStart then
        local d0 = Theme.DayStart(prefillStart)
        m.dayTs = d0
        m.startMin = math.min(1425, math.floor(ns.MinuteOfDay(prefillStart, d0) / 15 + 0.5) * 15)
        m.endMin = math.max(m.startMin + 30, math.floor(ns.MinuteOfDay(prefillEnd, d0) / 15 + 0.5) * 15)
    else
        m.dayTs = self.ui.selectedDay or Theme.DayStart(now)
        if m.dayTs < Theme.DayStart(now) then m.dayTs = Theme.DayStart(now) end
        m.startMin = 20 * 60 + 30
        m.endMin = 23 * 60
        if ns.WallClock(m.dayTs, m.startMin) <= now then
            local nextSlot = math.ceil((now + 900) / 900) * 900
            m.dayTs = Theme.DayStart(nextSlot)
            m.startMin = math.min(1425, ns.MinuteOfDay(nextSlot, m.dayTs))
            m.endMin = m.startMin + 150
        end
    end

    m.mode = "raid"
    m.selectedInsts = {}
    m.instFilterText = ""
    if m.instSearch then
        m.instSearch:SetText("")
        m.instSearch:ClearFocus()
    end
    m.titleBox:SetText("")
    m.noteBox:SetText("")
    m.approvalCheck:SetChecked(false)
    m.wantedClasses = 0
    self:RefreshModalMode(true)
    self:RefreshModalClasses()
    self:RefreshModalPickers()
    m:Show()
end

function EventsUI:OpenEditModal(ev)
    if not ev or ev.author ~= ns.me then
        self.ui:Notify(L.EVENT_NOT_AUTHOR, "error")
        return
    end
    if not self.modal then self:CreateModal() end
    local m = self.modal
    m.editEvent = ev
    m.editEventId = ev.id
    Theme.SetDialogTitle(m, L.EDIT_EVENT)
    m.delBtn:Show()

    local d0 = Theme.DayStart(ev.startTs)
    m.dayTs = d0
    m.startMin = math.min(1425, math.floor(ns.MinuteOfDay(ev.startTs, d0) / 15 + 0.5) * 15)
    m.endMin = math.max(m.startMin + 15, math.floor(ns.MinuteOfDay(ev.endTs, d0) / 15 + 0.5) * 15)

    local inst = ns.Instances:Get(ev.instanceId)
    if inst then
        m.mode = inst.type
        m.selectedInsts = ns.GetEventInstances(ev)
        m.titleBox:SetText("")
    elseif ns.GetGenericEventKind(ev) then
        m.mode = ns.GetGenericEventKind(ev)
        m.selectedInsts = {}
        m.titleBox:SetText("")
    else
        m.mode = "custom"
        m.selectedInsts = {}
        m.titleBox:SetText(ev.title or "")
    end
    m.instFilterText = ""
    if m.instSearch then
        m.instSearch:SetText("")
        m.instSearch:ClearFocus()
    end
    m.noteBox:SetText(ev.note or "")
    m.approvalCheck:SetChecked(ev.approval == true)
    m.wantedClasses = ns.NormalizeWantedClasses(ev.wantedClasses)
    self:RefreshModalMode(true)
    self:RefreshModalClasses()
    self:RefreshModalPickers()
    m:Show()
end

function EventsUI:SubmitModal()
    local m = self.modal
    if not m then return end
    local startTs = ns.WallClock(m.dayTs, m.startMin)
    local endTs = ns.WallClock(m.dayTs, m.endMin)
    local title = m.mode == "custom" and ns.SanitizeText(m.titleBox:GetText() or "", ns.MAX_TITLE_LEN) or ""
    local now = Theme.Now()

    -- Inline validation (same rules as Core, shown in the dialog instead of chat)
    if m.mode == "custom" and title == "" then
        Theme.DialogError(m, L.EVENT_NO_TITLE)
        return
    end
    if endTs <= now then
        Theme.DialogError(m, L.PAST)
        return
    end
    if startTs > now + ns.MAX_AHEAD then
        Theme.DialogError(m, L.TOO_FAR)
        return
    end

    local instances = {}
    if m.mode ~= "custom" then
        for i, id in ipairs(m.selectedInsts or {}) do instances[i] = id end
        if #instances == 0 then
            -- "Any raid / any dungeon": a generic event without a specific instance.
            title = ns.GENERIC_EVENT_TITLES[m.mode] or ""
        end
    end

    local opts = {
        instances = instances,
        title = title,
        startTs = startTs,
        endTs = endTs,
        note = m.noteBox:GetText() or "",
        approval = m.approvalCheck and m.approvalCheck:GetChecked() and true or false,
        wantedClasses = m.wantedClasses or 0,
    }

    local res
    if m.editEventId or m.editEvent then
        res = ns:UpdateEvent(m.editEventId or m.editEvent.id, opts)
    else
        res = ns:AddEvent(opts)
    end
    if res then
        self.selectedEventId = res.id
        m:Hide()
        self.ui:Notify(L.EVENT_SAVED, "success")
        self.ui:Refresh()
    else
        Theme.DialogError(m, L.EVENT_SAVE_FAILED)
    end
end
