-- ScheduleWoW v0.7: Native modern WoW UI theme helpers, layout utilities, date/time helpers,
-- lane packing, scrollable containers, shared week grid (with smart guild heatmap & event markers),
-- chips, toasts, context menus, confirmation popups and a lightweight animation layer.
local _, ns = ...
local L = ns.L

local Theme = {}
ns.Theme = Theme

---------------------------------------------------------------------------
-- Shared Layout Constants
---------------------------------------------------------------------------
Theme.HOUR_H = 36
Theme.TIME_W = 46
Theme.DAY_W = 80
Theme.GRID_W = Theme.DAY_W * 7         -- 560
Theme.SCROLLBAR_W = 18
Theme.LEFT_W = Theme.TIME_W + Theme.GRID_W + Theme.SCROLLBAR_W + 6 -- 630
Theme.VIEW_H = 474
Theme.CONTENT_H = Theme.HOUR_H * 24    -- 864
Theme.SIDE_W = 314
Theme.GAP = 10
Theme.PAD_X = 14
Theme.FRAME_W = Theme.PAD_X + Theme.LEFT_W + Theme.GAP + Theme.SIDE_W + Theme.PAD_X -- 982
Theme.FRAME_H = 640

---------------------------------------------------------------------------
-- Native Dark WoW Palette
---------------------------------------------------------------------------
Theme.C = {
    BG_DARK       = { 0.055, 0.063, 0.082, 0.94 },
    BG_PANEL      = { 0.075, 0.085, 0.112, 0.94 },
    BG_CARD       = { 0.110, 0.125, 0.160, 0.94 },
    BG_CARD_ALT   = { 0.095, 0.108, 0.140, 0.94 },
    BG_CARD_HOVER = { 0.160, 0.180, 0.230, 0.96 },
    BORDER        = { 0.260, 0.290, 0.360, 0.70 },
    BORDER_SOFT   = { 0.220, 0.245, 0.305, 0.38 },
    BORDER_GOLD   = { 0.800, 0.640, 0.220, 0.92 },
    GOLD          = { 1.000, 0.820, 0.000 },
    TEXT_LIGHT    = { 0.930, 0.940, 0.960 },
    TEXT_MUTED    = { 0.620, 0.650, 0.720 },
    CYAN          = { 0.380, 0.820, 0.960 },
    ERROR         = { 1.000, 0.400, 0.400 },
    SUCCESS       = { 0.300, 0.860, 0.420 },
    PAST_DIM      = { 0.015, 0.018, 0.025, 0.56 },
    TODAY_TINT    = { 0.900, 0.720, 0.200, 0.07 },
    SELECTED_TINT = { 0.380, 0.820, 0.960, 0.05 },
    NOW_RED       = { 0.920, 0.200, 0.180, 0.95 },
    SELECTED_BG   = { 0.180, 0.340, 0.480, 0.96 },
    CHIP_ACTIVE   = { 0.220, 0.340, 0.480, 0.95 },
    HOVER         = { 1.000, 1.000, 1.000, 0.07 },

    SLOT_BG       = { 0.080, 0.320, 0.420, 0.94 },
    SLOT_BORDER   = { 0.320, 0.780, 0.920, 0.95 },
    GUILD_HEAT    = { 0.550, 0.640, 0.820 },
    -- Distinct teal-cyan for full-group readiness (never collides with green STATUS_YES event cards)
    GROUP_OK      = { 0.240, 0.840, 0.900 },
    EVENT_MARKER  = { 0.920, 0.740, 0.240 },
    ONLINE        = { 0.300, 0.880, 0.420 },
    OFFLINE       = { 0.480, 0.500, 0.560 },
    DANGER_BG     = { 0.340, 0.110, 0.120, 0.94 },
    DANGER_BD     = { 0.780, 0.280, 0.280, 0.92 },

    -- Event status colors
    STATUS_YES_BG     = { 0.090, 0.330, 0.170, 0.88 },
    STATUS_YES_BD     = { 0.250, 0.840, 0.380, 0.98 },
    STATUS_PENDING_BG = { 0.080, 0.250, 0.340, 0.88 },
    STATUS_PENDING_BD = { 0.340, 0.780, 0.960, 0.98 },
    STATUS_MAYBE_BG   = { 0.380, 0.270, 0.070, 0.88 },
    STATUS_MAYBE_BD   = { 0.960, 0.720, 0.160, 0.98 },
    STATUS_NO_BG      = { 0.250, 0.120, 0.140, 0.84 },
    STATUS_NO_BD      = { 0.950, 0.510, 0.510, 0.96 },
    STATUS_NONE_BG    = { 0.130, 0.180, 0.290, 0.88 },
    STATUS_NONE_BD    = { 0.420, 0.580, 0.860, 0.92 },
}
local C = Theme.C

-- Inline text color codes (single source for every |cff... used by the UI)
Theme.HEX = {
    CYAN = "5ce1e6", MUTED = "9ca3b0", DIM = "9096a4", ANY = "88d8ff", GOLD = "ffd100",
    WHITE = "ffffff", YES = "62f080", MAYBE = "ffcf55", NO = "ff8989", NONE = "adc2e8",
    ONLINE = "4de06a", OFFLINE = "7c8290",
}

function Theme.Color(key, text)
    return "|cff" .. (Theme.HEX[key] or "ffffff") .. tostring(text) .. "|r"
end

Theme.ICON = {
    YES   = "Interface\\RaidFrame\\ReadyCheck-Ready",
    MAYBE = "Interface\\RaidFrame\\ReadyCheck-Waiting",
    NO    = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    PLUS  = "Interface\\Buttons\\UI-PlusButton-Up",
    MINUS = "Interface\\Buttons\\UI-MinusButton-Up",
    CHECK = "Interface\\Buttons\\UI-CheckBox-Check",
    CLOCK = "Interface\\Icons\\INV_Misc_PocketWatch_01",
}

function Theme.Icon(path, size)
    size = size or 14
    return string.format("|T%s:%d:%d|t", path, size, size)
end

function Theme.StatusIcon(status, size)
    if status == "yes" or status == "confirmed" then return Theme.Icon(Theme.ICON.YES, size) end
    if status == "pending" then return Theme.Icon(Theme.ICON.CLOCK, size) end
    if status == "maybe" then return Theme.Icon(Theme.ICON.MAYBE, size) end
    if status == "no" then return Theme.Icon(Theme.ICON.NO, size) end
    return ""
end

-- Animations are on unless the player turned them off in the settings menu.
function Theme.Motion()
    return not (ns.db and ns.db.reduceMotion)
end

---------------------------------------------------------------------------
-- Date / Time Helpers (stored in GetServerTime(), rendered in local time)
---------------------------------------------------------------------------
local use24 = true

-- Follows the game clock setting (12h / 24h); refreshed on every UI redraw.
function Theme.RefreshClockFormat()
    use24 = true
    if GetCVarBool then
        local ok, v = pcall(GetCVarBool, "timeMgrUseMilitaryTime")
        if ok and v ~= nil then use24 = v and true or false end
    elseif GetCVar then
        local ok, v = pcall(GetCVar, "timeMgrUseMilitaryTime")
        if ok and v ~= nil then use24 = (v == "1") end
    end
    return use24
end

function Theme.Now()
    return GetServerTime()
end

function Theme.DayStart(ts)
    local t = date("*t", ts)
    t.hour, t.min, t.sec, t.isdst = 0, 0, 0, nil
    return time(t)
end

function Theme.AddDays(ts, n)
    local t = date("*t", ts)
    t.day = t.day + n
    t.hour, t.min, t.sec, t.isdst = 0, 0, 0, nil
    return time(t)
end

function Theme.WeekStart(ts)
    local d = Theme.DayStart(ts)
    local wd = tonumber(date("%w", d)) -- 0 = Sunday
    return Theme.AddDays(d, -((wd + 6) % 7))
end

-- Minutes since midnight -> "20:30" / "8:30pm" (slots can span two midnights).
function Theme.FormatMinutes(m)
    m = math.floor((m or 0) + 0.5)
    local extra = ""
    if m >= 1440 then
        extra = string.format(" (+%d)", math.floor(m / 1440))
        m = m % 1440
    end
    local h, mi = math.floor(m / 60), m % 60
    if use24 then
        return string.format("%02d:%02d", h, mi) .. extra
    end
    local h12 = h % 12
    if h12 == 0 then h12 = 12 end
    return string.format("%d:%02d%s", h12, mi, h < 12 and "am" or "pm") .. extra
end

function Theme.HM(ts)
    local t = date("*t", ts)
    return Theme.FormatMinutes(t.hour * 60 + t.min)
end

-- Grid labels have no fixed width: prefer a whole start time over a clipped range.
function Theme.SetGridTime(label, startTs, endTs, width)
    local start = Theme.HM(startTs)
    label:SetText(start .. "-" .. Theme.HM(endTs))
    if label:GetStringWidth() > width then label:SetText(start) end
    label:SetShown(label:GetStringWidth() <= width)
end

function Theme.HourLabel(h)
    if use24 then return string.format("%02d:00", h) end
    local h12 = h % 12
    if h12 == 0 then h12 = 12 end
    return h12 .. (h < 12 and "am" or "pm")
end

function Theme.DayIndex(ts) -- 1 = Monday ... 7 = Sunday
    return (date("*t", ts).wday + 5) % 7 + 1
end

function Theme.DayHeader(ts)
    local t = date("*t", ts)
    local day = L.DAYS[Theme.DayIndex(ts)]
    if L.MONTH_FIRST then
        return string.format("%s %d/%d", day, t.month, t.day)
    end
    return string.format("%s %d/%d", day, t.day, t.month)
end

function Theme.LongDate(ts)
    local t = date("*t", ts)
    local day = L.DAYS[Theme.DayIndex(ts)]
    if L.MONTH_FIRST then
        return string.format("%s, %s %d", day, L.MONTHS[t.month], t.day)
    end
    return string.format("%s %d %s", day, t.day, L.MONTHS[t.month])
end

function Theme.LongDateYear(ts)
    local t = date("*t", ts)
    if L.MONTH_FIRST then
        return string.format("%s, %d", Theme.LongDate(ts), t.year)
    end
    return string.format("%s %d", Theme.LongDate(ts), t.year)
end

function Theme.WeekRange(firstTs, lastTs)
    local a, b = date("*t", firstTs), date("*t", lastTs)
    if L.MONTH_FIRST then
        if a.month == b.month then
            return string.format("%s %d - %d, %d", L.MONTHS[a.month], a.day, b.day, b.year)
        end
        return string.format("%s %d - %s %d, %d", L.MONTHS[a.month], a.day, L.MONTHS[b.month], b.day, b.year)
    end
    if a.month == b.month then
        return string.format("%d - %d %s %d", a.day, b.day, L.MONTHS[b.month], b.year)
    end
    return string.format("%d %s - %d %s %d", a.day, L.MONTHS[a.month], b.day, L.MONTHS[b.month], b.year)
end

---------------------------------------------------------------------------
-- Interval Lane Packing (side-by-side non-overlapping column layout)
-- items: array of { startTs, endTs, rec = ... }
-- returns items enriched with .lane (0-based) and .numLanes (>= 1)
---------------------------------------------------------------------------
function Theme.LayoutLanes(items)
    if #items <= 1 then
        if items[1] then
            items[1].lane = 0
            items[1].numLanes = 1
        end
        return items
    end

    table.sort(items, function(a, b)
        if a.startTs ~= b.startTs then return a.startTs < b.startTs end
        if a.endTs ~= b.endTs then return a.endTs > b.endTs end
        return tostring(a.id or "") < tostring(b.id or "")
    end)

    -- Partition into connected overlap clusters
    local i = 1
    while i <= #items do
        local cluster = { items[i] }
        local maxEnd = items[i].endTs
        local j = i + 1
        while j <= #items and items[j].startTs < maxEnd do
            cluster[#cluster + 1] = items[j]
            if items[j].endTs > maxEnd then maxEnd = items[j].endTs end
            j = j + 1
        end

        local laneEnds = {}
        for _, it in ipairs(cluster) do
            local placed = false
            for lane = 1, #laneEnds do
                if laneEnds[lane] <= it.startTs then
                    it.lane = lane - 1
                    laneEnds[lane] = it.endTs
                    placed = true
                    break
                end
            end
            if not placed then
                laneEnds[#laneEnds + 1] = it.endTs
                it.lane = #laneEnds - 1
            end
        end
        local totalLanes = #laneEnds
        for _, it in ipairs(cluster) do
            it.numLanes = totalLanes
        end
        i = j
    end

    return items
end

-- Keep dense clusters inside their day, even when individual lanes are only stripes.
function Theme.LaneBounds(item, available)
    local step = available / item.numLanes
    local gap = item.numLanes > 1 and math.min(2, step / 6) or 0
    local width = (available + gap) / item.numLanes - gap
    return 2 + item.lane * (width + gap), width
end

---------------------------------------------------------------------------
-- Frame & Texture Primitives
---------------------------------------------------------------------------
function Theme.Tex(parent, layer, c, a, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
    t:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
    return t
end

function Theme.SetTexColor(t, c, a)
    t:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
end

function Theme.Border(frame, c, a)
    local sides = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = Theme.Tex(frame, "OVERLAY", c, a)
        if side == "TOP" or side == "BOTTOM" then
            t:SetHeight(1)
            t:SetPoint(side .. "LEFT")
            t:SetPoint(side .. "RIGHT")
        else
            t:SetWidth(1)
            t:SetPoint("TOP" .. side)
            t:SetPoint("BOTTOM" .. side)
        end
        sides[side] = t
    end
    return sides
end

function Theme.SetBorderColor(sides, c, a)
    if not sides then return end
    for _, t in pairs(sides) do
        t:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
    end
end

function Theme.Font(parent, fontObject, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", fontObject or "GameFontHighlightSmall")
    if color then
        fs:SetTextColor(color[1], color[2], color[3], color[4] or 1)
    end
    return fs
end

function Theme.SmallButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w or 54, h or 20)
    b:SetText(text or "")
    b:SetNormalFontObject("GameFontNormalSmall")
    b:SetHighlightFontObject("GameFontHighlightSmall")
    b:SetDisabledFontObject("GameFontDisableSmall")
    return b
end

-- Native page-arrow button (prev / next) used by week navigation and steppers.
function Theme.ArrowButton(parent, dir, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size or 24, size or 24)
    local base = (dir == "prev") and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage"
        or "Interface\\Buttons\\UI-SpellbookIcon-NextPage"
    b:SetNormalTexture(base .. "-Up")
    b:SetPushedTexture(base .. "-Down")
    b:SetDisabledTexture(base .. "-Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    return b
end

-- "< value >" stepper; mouse wheel over the value steps too (up = next).
function Theme.Stepper(parent, valueWidth, onPrev, onNext)
    local s = CreateFrame("Frame", nil, parent)
    s:SetSize(valueWidth + 2 * 22 + 8, 22)
    s.prev = Theme.ArrowButton(s, "prev", 22)
    s.prev:SetPoint("LEFT", 0, 0)
    s.prev:SetScript("OnClick", onPrev)
    s.val = Theme.Font(s, "GameFontHighlight")
    s.val:SetPoint("LEFT", s.prev, "RIGHT", 4, 0)
    s.val:SetWidth(valueWidth)
    s.val:SetJustifyH("CENTER")
    s.val:SetWordWrap(false)
    s.next = Theme.ArrowButton(s, "next", 22)
    s.next:SetPoint("LEFT", s.val, "RIGHT", 4, 0)
    s.next:SetScript("OnClick", onNext)
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(_, delta)
        if delta > 0 and s.next:IsEnabled() then onNext()
        elseif delta < 0 and s.prev:IsEnabled() then onPrev() end
    end)
    return s
end

---------------------------------------------------------------------------
-- Animation Layer (AnimationGroups; every helper is a no-op when unsupported
-- or when the player disabled animations)
---------------------------------------------------------------------------
-- Capability check, done once on a throwaway frame: every animation API the helpers rely on
-- must exist (older/odd clients may lack some). When unsupported, NewGroup returns nil and
-- all helpers degrade to no-ops, so no code path ever touches a missing animation method.
local animSupported
local function AnimSupported()
    if animSupported ~= nil then return animSupported end
    animSupported = false
    local ok, res = pcall(function()
        local f = CreateFrame("Frame")
        if not f or not f.CreateAnimationGroup then return false end
        local g = f:CreateAnimationGroup()
        if not (g and g.CreateAnimation and g.SetLooping and g.SetScript and g.Play and g.Stop and g.IsPlaying) then
            return false
        end
        local a = g:CreateAnimation("Alpha")
        if not (a and a.SetFromAlpha and a.SetToAlpha and a.SetDuration and a.SetOrder
            and a.SetSmoothing and a.SetStartDelay) then
            return false
        end
        local t = g:CreateAnimation("Translation")
        return (t and t.SetOffset and t.SetDuration and t.SetOrder and t.SetSmoothing) and true or false
    end)
    animSupported = ok and res == true
    return animSupported
end

local function NewGroup(region)
    if not region or not region.CreateAnimationGroup or not AnimSupported() then return nil end
    local ok, g = pcall(region.CreateAnimationGroup, region)
    return ok and g or nil
end

local function AddAlpha(g, from, to, dur, order, delay)
    local a = g:CreateAnimation("Alpha")
    a:SetFromAlpha(from)
    a:SetToAlpha(to)
    a:SetDuration(dur)
    a:SetOrder(order or 1)
    if delay then a:SetStartDelay(delay) end
    a:SetSmoothing("OUT")
    return a
end

local function AddMove(g, x, y, dur, order)
    local a = g:CreateAnimation("Translation")
    a:SetOffset(x, y)
    a:SetDuration(dur)
    a:SetOrder(order or 1)
    a:SetSmoothing("OUT")
    return a
end

-- Fade + short upward slide. Used for windows, dialogs and new panels.
function Theme.PlayEntrance(frame, dy)
    if not Theme.Motion() then return end
    local g = frame._swEntrance
    if g == nil then
        g = NewGroup(frame) or false
        if g then
            dy = dy or 8
            AddAlpha(g, 0, 0, 0.001, 1)
            AddMove(g, 0, -dy, 0.001, 1)
            AddAlpha(g, 0, 1, 0.16, 2)
            AddMove(g, 0, dy, 0.18, 2)
        end
        frame._swEntrance = g
    end
    if g then
        g:Stop()
        g:Play()
    end
end

function Theme.FadeIn(region, dur)
    if not Theme.Motion() then return end
    local g = region._swFadeIn
    if g == nil then
        g = NewGroup(region) or false
        if g then AddAlpha(g, 0, 1, dur or 0.14, 1) end
        region._swFadeIn = g
    end
    if g then
        g:Stop()
        g:Play()
    end
end

-- One-shot highlight on a texture whose resting alpha is 0 (new / changed items).
function Theme.Flash(tex, peak)
    if not tex or not Theme.Motion() then return end
    local g = tex._swFlash
    if g == nil then
        g = NewGroup(tex) or false
        if g then
            AddAlpha(g, 0, peak or 0.38, 0.10, 1)
            AddAlpha(g, peak or 0.38, 0, 0.20, 2)
        end
        tex._swFlash = g
    end
    if g then
        g:Stop()
        g:Play()
    end
end

-- Horizontal shake: invalid input feedback.
function Theme.Shake(frame)
    if not frame or not Theme.Motion() then return end
    local g = frame._swShake
    if g == nil then
        g = NewGroup(frame) or false
        if g then
            AddMove(g, 5, 0, 0.05, 1)
            AddMove(g, -10, 0, 0.07, 2)
            AddMove(g, 9, 0, 0.07, 3)
            AddMove(g, -4, 0, 0.05, 4)
        end
        frame._swShake = g
    end
    if g then
        g:Stop()
        g:Play()
    end
end

-- Looping breathing alpha (now line glow, drag ghost border, hints).
-- Returns a controller with :Start() / :Stop(); static when animations are off.
function Theme.Pulse(region, minA, maxA, dur)
    local ctl = { region = region }
    local g = NewGroup(region)
    if g then
        g:SetLooping("BOUNCE")
        AddAlpha(g, maxA or 1, minA or 0.35, dur or 0.9, 1)
    end
    function ctl:Start()
        if g and Theme.Motion() then
            if not g:IsPlaying() then g:Play() end
        elseif g then
            g:Stop()
        end
    end
    function ctl:Stop()
        if g then g:Stop() end
    end
    return ctl
end

-- Smooth alpha transition for hover overlays (resting alpha 0, hovered 1).
function Theme.FadeTo(tex, to, dur)
    if not tex then return end
    local g = tex._swFadeTo
    if g == nil and Theme.Motion() then
        g = NewGroup(tex) or false
        if g then
            g.anim = AddAlpha(g, 0, 1, 0.10, 1)
            if g.SetToFinalAlpha then g:SetToFinalAlpha(true) end
            g:SetScript("OnFinished", function(selfG) tex:SetAlpha(selfG.target or 0) end)
        end
        tex._swFadeTo = g
    end
    if not g or not Theme.Motion() then
        if g then g:Stop() end
        tex:SetAlpha(to)
        return
    end
    local from = tex:GetAlpha() or 0
    g:Stop()
    tex:SetAlpha(from)
    g.target = to
    g.anim:SetFromAlpha(from)
    g.anim:SetToAlpha(to)
    g.anim:SetDuration(dur or 0.10)
    g:Play()
end

function Theme.HoverIn(tex) Theme.FadeTo(tex, 1, 0.10) end
function Theme.HoverOut(tex) Theme.FadeTo(tex, 0, 0.16) end

-- Keeps an owner's hover state while the cursor moves onto its child buttons
-- (otherwise OnLeave fires on the owner and the row flickers).
function Theme.HoverGroup(owner, onEnter, onLeave, children)
    owner:SetScript("OnEnter", function(self) onEnter(self) end)
    owner:SetScript("OnLeave", function(self)
        if self:IsMouseOver() then return end
        onLeave(self)
    end)
    for _, child in ipairs(children or {}) do
        child:HookScript("OnEnter", function() onEnter(owner) end)
        child:HookScript("OnLeave", function()
            if not owner:IsMouseOver() then onLeave(owner) end
        end)
    end
end

---------------------------------------------------------------------------
-- Chips (flat toggle buttons: filters, status buttons, list rows)
---------------------------------------------------------------------------
function Theme.Chip(parent, text, w, h, onClick, justify)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h or 20)
    b.bg = Theme.Tex(b, "BACKGROUND", C.BG_CARD, 0.90)
    b.bg:SetAllPoints()
    b.hl = Theme.Tex(b, "ARTWORK", C.HOVER, C.HOVER[4])
    b.hl:SetAllPoints()
    b.hl:SetAlpha(0)
    b.flash = Theme.Tex(b, "OVERLAY", { 1, 1, 1 }, 0.35)
    b.flash:SetAllPoints()
    b.flash:SetAlpha(0)
    b.bd = Theme.Border(b, C.BORDER, 0.65)
    b.txt = Theme.Font(b, "GameFontHighlightSmall")
    b._justify = justify or "CENTER"
    local function PlaceText(dx, dy)
        b.txt:ClearAllPoints()
        if b._justify == "LEFT" then
            b.txt:SetPoint("LEFT", 8 + dx, dy)
            b.txt:SetPoint("RIGHT", -8 + dx, dy)
            b.txt:SetJustifyH("LEFT")
            b.txt:SetWordWrap(false)
        else
            b.txt:SetPoint("LEFT", 4 + dx, dy)
            b.txt:SetPoint("RIGHT", -4 + dx, dy)
            b.txt:SetJustifyH("CENTER")
            b.txt:SetWordWrap(false)
        end
    end
    PlaceText(0, 0)
    b.txt:SetText(text or "")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnMouseDown", function() PlaceText(1, -1) end)
    b:SetScript("OnMouseUp", function() PlaceText(0, 0) end)
    b:SetScript("OnEnter", function(self)
        Theme.HoverIn(self.hl)
        if self.tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(self.tooltip, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        Theme.HoverOut(self.hl)
        if self.tooltip then GameTooltip:Hide() end
    end)
    b:SetScript("OnDisable", function(self) self:SetAlpha(0.45) end)
    b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    return b
end

-- active: selected look (fill + colored border); colors default to the gold/blue filter style.
function Theme.SetChipActive(b, active, borderColor, fillColor)
    if active then
        local fill = fillColor or C.CHIP_ACTIVE
        b.bg:SetColorTexture(fill[1], fill[2], fill[3], fill[4] or 0.95)
        Theme.SetBorderColor(b.bd, borderColor or C.BORDER_GOLD, 0.98)
        b.txt:SetTextColor(1, 0.92, 0.60)
    else
        b.bg:SetColorTexture(C.BG_CARD[1], C.BG_CARD[2], C.BG_CARD[3], 0.90)
        Theme.SetBorderColor(b.bd, C.BORDER, 0.65)
        b.txt:SetTextColor(0.76, 0.79, 0.85)
    end
end

-- Distinct secondary ("Cancel") and danger ("Delete") buttons for clear modal CTA hierarchy.
function Theme.SecondaryButton(parent, text, w, h, onClick)
    local b = Theme.Chip(parent, text, w or 84, h or 24, onClick)
    b.txt:SetTextColor(0.85, 0.87, 0.92)
    return b
end

-- Native WoW red panel button (same look as "Edit" / "Save"); the action stays behind a confirmation.
function Theme.DangerButton(parent, text, w, h, onClick)
    local b = Theme.SmallButton(parent, text, w or 96, h or 24)
    if (h or 24) >= 24 then
        -- Dialog footers: same font as the native Save button next to it.
        b:SetNormalFontObject("GameFontNormal")
        b:SetHighlightFontObject("GameFontHighlight")
        b:SetDisabledFontObject("GameFontDisable")
    end
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

---------------------------------------------------------------------------
-- Toast (transient message with optional action, e.g. "Deleted - Undo")
---------------------------------------------------------------------------
local TOAST_KIND = {
    info = C.CYAN,
    success = C.SUCCESS,
    error = C.ERROR,
}

function Theme.CreateToast(parent)
    local t = CreateFrame("Frame", nil, parent)
    t:SetHeight(28)
    t:SetFrameLevel(parent:GetFrameLevel() + 60)
    t.bg = Theme.Tex(t, "BACKGROUND", C.BG_CARD_HOVER, 0.98)
    t.bg:SetAllPoints()
    t.bd = Theme.Border(t, C.BORDER_GOLD, 0.85)
    t.stripe = Theme.Tex(t, "ARTWORK", C.CYAN, 1)
    t.stripe:SetWidth(3)
    t.stripe:SetPoint("TOPLEFT", 1, -1)
    t.stripe:SetPoint("BOTTOMLEFT", 1, 1)
    t.txt = Theme.Font(t, "GameFontHighlight")
    t.txt:SetPoint("LEFT", 12, 0)
    t.txt:SetJustifyH("LEFT")
    t.txt:SetWordWrap(false)
    t.action = Theme.Chip(t, "", 70, 20)
    t.action:SetPoint("RIGHT", -5, 0)
    t:EnableMouse(true)
    t:Hide()

    local g = NewGroup(t)
    if g then
        AddAlpha(g, 0, 0, 0.001, 1)
        AddMove(g, 0, -10, 0.001, 1)
        AddAlpha(g, 0, 1, 0.16, 2)
        AddMove(g, 0, 10, 0.20, 2)
        t.hold = AddAlpha(g, 1, 1, 3.5, 3)
        AddAlpha(g, 1, 0, 0.30, 4)
        g:SetScript("OnFinished", function()
            if not t._hovered then t:Hide() end
        end)
    end
    t.anim = g
    t.token = 0
    t._hovered = false
    t._hold = 3.5

    local function ScheduleHide(selfT, delay)
        selfT.token = selfT.token + 1
        local myToken = selfT.token
        if C_Timer and C_Timer.After then
            C_Timer.After(delay, function()
                if selfT.token == myToken and not selfT._hovered then selfT:Hide() end
            end)
        end
    end

    Theme.HoverGroup(t, function(selfT)
        selfT._hovered = true
        if selfT.anim then selfT.anim:Stop() end
        selfT:SetAlpha(1)
    end, function(selfT)
        selfT._hovered = false
        if selfT:IsShown() then ScheduleHide(selfT, 1.5) end
    end, { t.action })

    function t:ShowMessage(msg, kind, actionText, actionFn)
        self.token = self.token + 1
        local myToken = self.token
        local col = TOAST_KIND[kind or "info"] or C.CYAN
        Theme.SetTexColor(self.stripe, col, 1)
        self.txt:SetWidth(0)
        self.txt:SetText(msg or "")
        local actionW = 0
        if actionText and actionFn then
            self.action.txt:SetText(actionText)
            actionW = math.max(60, (self.action.txt:GetStringWidth() or 40) + 20)
            self.action:SetWidth(actionW)
            self.action:SetScript("OnClick", function()
                self._hovered = false
                self:Hide()
                actionFn()
            end)
            self.action:Show()
            actionW = actionW + 10
        else
            self.action:Hide()
        end
        local maxTextW = 460 - actionW - 28
        local textW = math.min(maxTextW, self.txt:GetStringWidth() or 200)
        self.txt:SetWidth(textW + 4)
        local w = textW + 28 + actionW
        self:SetWidth(math.max(160, math.min(460, w)))
        local hold = actionText and 6 or 3.5
        self._hold = hold
        self:SetAlpha(1)
        self:Show()
        if self.anim and Theme.Motion() and not self._hovered then
            self.hold:SetDuration(hold)
            self.anim:Stop()
            self.anim:Play()
        elseif not self._hovered then
            if self.anim then self.anim:Stop() end
            if C_Timer and C_Timer.After then
                C_Timer.After(hold, function()
                    if self.token == myToken and not self._hovered then self:Hide() end
                end)
            end
        end
    end
    return t
end

---------------------------------------------------------------------------
-- Confirmation popup. Fails closed: onAccept only runs after the player clicked "Yes".
-- The one exception is a client with no StaticPopup system at all (StaticPopupDialogs /
-- StaticPopup_Show both absent, e.g. the offline test harness): there is nothing to ask
-- with, so onAccept runs directly. If the popup system exists but cannot show the dialog
-- (error, no free popup slot), nothing happens and the player is told.
-- Returns true when the confirmation was shown (or bypassed), false when it was refused.
---------------------------------------------------------------------------
function Theme.Confirm(text, onAccept)
    if not (StaticPopupDialogs and StaticPopup_Show) then
        onAccept()
        return true
    end
    if not StaticPopupDialogs.SCHEDULEWOW_CONFIRM then
        StaticPopupDialogs.SCHEDULEWOW_CONFIRM = {
            text = "%s",
            button1 = L.YES_BTN or YES or "Yes",
            button2 = L.NO_BTN or NO or "No",
            OnAccept = function(_, data)
                if data and data.fn then data.fn() end
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            showAlert = true,
            preferredIndex = 3,
        }
    else
        -- Keep labels aligned with /sw lang overrides.
        StaticPopupDialogs.SCHEDULEWOW_CONFIRM.button1 = L.YES_BTN or YES or "Yes"
        StaticPopupDialogs.SCHEDULEWOW_CONFIRM.button2 = L.NO_BTN or NO or "No"
    end
    local ok, popup = pcall(StaticPopup_Show, "SCHEDULEWOW_CONFIRM", text, nil, { fn = onAccept })
    if ok and popup then return true end
    if ns.Print then ns.Print(L.CONFIRM_UNAVAILABLE) end
    return false
end

---------------------------------------------------------------------------
-- Context menu: MenuUtil (modern) -> UIDropDownMenu (legacy). Returns true if shown.
-- items: { title = "" } | { divider = true } | { text, func, radio|checkbox, checked = fn, disabled }
---------------------------------------------------------------------------
local legacyMenuFrame
function Theme.ContextMenu(anchor, items)
    if MenuUtil and MenuUtil.CreateContextMenu then
        local ok = pcall(MenuUtil.CreateContextMenu, anchor, function(_, root)
            for _, it in ipairs(items) do
                if it.title then
                    root:CreateTitle(it.title)
                elseif it.divider then
                    root:CreateDivider()
                elseif it.radio then
                    root:CreateRadio(it.text, function() return it.checked() end, function() it.func() end)
                elseif it.checkbox then
                    root:CreateCheckbox(it.text, function() return it.checked() end, function() it.func() end)
                else
                    local btn = root:CreateButton(it.text, function() it.func() end)
                    if it.disabled and btn and btn.SetEnabled then btn:SetEnabled(false) end
                end
            end
        end)
        if ok then return true end
    end

    if UIDropDownMenu_Initialize and UIDropDownMenu_CreateInfo and UIDropDownMenu_AddButton and ToggleDropDownMenu then
        if not legacyMenuFrame then
            local ok, dd = pcall(CreateFrame, "Frame", "ScheduleWoWContextMenu", UIParent, "UIDropDownMenuTemplate")
            if ok then legacyMenuFrame = dd end
        end
        if legacyMenuFrame then
            local ok = pcall(function()
                UIDropDownMenu_Initialize(legacyMenuFrame, function(_, level)
                    if level ~= 1 then return end
                    for _, it in ipairs(items) do
                        if it.divider then
                            if UIDropDownMenu_AddSeparator then UIDropDownMenu_AddSeparator(level) end
                        else
                            local info = UIDropDownMenu_CreateInfo()
                            info.text = it.title or it.text
                            if it.title then
                                info.isTitle = true
                                info.notCheckable = true
                            elseif it.radio or it.checkbox then
                                info.checked = it.checked()
                                info.isNotRadio = it.checkbox and true or nil
                                info.keepShownOnClick = it.checkbox and true or nil
                                info.func = function() it.func() end
                            else
                                info.notCheckable = true
                                info.disabled = it.disabled
                                info.func = function() it.func() end
                            end
                            UIDropDownMenu_AddButton(info, level)
                        end
                    end
                end, "MENU")
                ToggleDropDownMenu(1, nil, legacyMenuFrame, anchor, 0, 0)
            end)
            if ok then return true end
        end
    end
    return false
end

---------------------------------------------------------------------------
-- Escape handling: Esc closes only the topmost window. CloseSpecialWindows hides every
-- listed frame in a single pass, so per owner window we keep a stack of its open dialogs
-- and list only ONE name in UISpecialFrames: the topmost open dialog, or the owner itself
-- when no dialog is open. Dialogs register on show and leave the list on hide; anything
-- that changes the list as a result of a hide is deferred to the next frame so it never
-- mutates UISpecialFrames mid-pass nor lets the owner close in the same Esc press.
---------------------------------------------------------------------------
local function RemoveSpecial(name)
    if InCombatLockdown and InCombatLockdown() then return end
    for i = #UISpecialFrames, 1, -1 do
        if UISpecialFrames[i] == name then table.remove(UISpecialFrames, i) end
    end
end

local function AddSpecial(name)
    if InCombatLockdown and InCombatLockdown() then return end
    for _, n in ipairs(UISpecialFrames) do
        if n == name then return end
    end
    UISpecialFrames[#UISpecialFrames + 1] = name
end

-- Runs fn on the next frame: C_Timer when present, else a hidden one-shot OnUpdate frame.
local deferFrame
local deferQueue = {}
local function Defer(fn)
    if C_Timer and C_Timer.After then
        C_Timer.After(0, fn)
        return
    end
    deferQueue[#deferQueue + 1] = fn
    if not deferFrame then
        deferFrame = CreateFrame("Frame")
        deferFrame:Hide()
        deferFrame:SetScript("OnUpdate", function(self)
            self:Hide()
            local q = deferQueue
            deferQueue = {}
            for _, f in ipairs(q) do f() end
        end)
    end
    deferFrame:Show()
end

local escStacks = setmetatable({}, { __mode = "k" }) -- owner (or ROOT_KEY) -> { list, names }
local ROOT_KEY = {}

local function StackOf(owner)
    local key = owner or ROOT_KEY
    local st = escStacks[key]
    if not st then
        st = { owner = owner, list = {}, names = {} }
        escStacks[key] = st
    end
    return st
end

-- Makes UISpecialFrames match the stack: only the top dialog, else only the owner.
local function SyncEsc(st)
    local top = st.list[#st.list]
    local topName = top and top._escName
    for name in pairs(st.names) do
        if name ~= topName then RemoveSpecial(name) end
    end
    local ownerName = st.owner and st.owner._escName
    if topName then
        if ownerName then RemoveSpecial(ownerName) end
        AddSpecial(topName)
    elseif ownerName then
        AddSpecial(ownerName)
    end
end

local function SetDialogOpen(owner, dlg, open)
    local st = StackOf(owner)
    local idx
    for i, d in ipairs(st.list) do
        if d == dlg then idx = i break end
    end
    if open then
        if idx then table.remove(st.list, idx) end
        st.list[#st.list + 1] = dlg -- most recently shown = topmost
        if dlg._escName then st.names[dlg._escName] = true end
        SyncEsc(st)
        return
    end
    if not idx then return end
    table.remove(st.list, idx)
    Defer(function() SyncEsc(st) end)
end

local function EnsureNineSlice(frame, fallbackLayout)
    local nsFrame = frame and frame.NineSlice
    if not nsFrame then return false end
    nsFrame:Show()
    if NineSliceUtil and NineSliceUtil.ApplyLayoutByName and not nsFrame.TopEdge and not nsFrame.TopLeftCorner then
        pcall(NineSliceUtil.ApplyLayoutByName, nsFrame, frame.layoutType or fallbackLayout)
    end
    return (nsFrame.TopEdge ~= nil or nsFrame.TopLeftCorner ~= nil)
end

local DIALOG_BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
}

-- Creates a native Blizzard window with PortraitFrameTemplate -> ButtonFrameTemplate -> Backdrop fallback.
function Theme.CreateMainWindow(name, titleText, w, h)
    local templateUsed
    local ok, frame = pcall(CreateFrame, "Frame", name, UIParent, "PortraitFrameTemplate")
    if ok and frame then
        templateUsed = "PortraitFrameTemplate"
    else
        ok, frame = pcall(CreateFrame, "Frame", name, UIParent, "ButtonFrameTemplate")
        if ok and frame then
            templateUsed = "ButtonFrameTemplate"
        end
    end

    if not ok or not frame then
        templateUsed = "BackdropTemplate"
        frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
        if frame.SetBackdrop then
            frame:SetBackdrop(DIALOG_BACKDROP)
        else
            local bg = Theme.Tex(frame, "BACKGROUND", C.BG_DARK, 0.96, -8)
            bg:SetAllPoints()
            Theme.Border(frame, C.BORDER, 0.95)
        end
        local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
        local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        title:SetPoint("TOP", 0, -10)
        title:SetText(titleText)
        local titleSep = Theme.Tex(frame, "ARTWORK", C.BORDER, 0.80)
        titleSep:SetHeight(1)
        titleSep:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -28)
        titleSep:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -28)
    else
        if frame.SetTitle then
            frame:SetTitle(titleText)
        elseif frame.TitleContainer and frame.TitleContainer.TitleText then
            frame.TitleContainer.TitleText:SetText(titleText)
        elseif frame.TitleText then
            frame.TitleText:SetText(titleText)
        end
        local portraitTex = ns.LOGO or Theme.ICON.CLOCK
        if frame.PortraitContainer and frame.PortraitContainer.portrait and frame.PortraitContainer.portrait.SetTexture then
            frame.PortraitContainer.portrait:SetTexture(portraitTex)
        elseif frame.SetPortraitToAsset then
            frame:SetPortraitToAsset(portraitTex)
        elseif frame.portrait and frame.portrait.SetTexture then
            frame.portrait:SetTexture(portraitTex)
        end
        if frame.Inset then
            frame.Inset:Hide()
        end
        if templateUsed == "ButtonFrameTemplate" and ButtonFrameTemplate_HideButtonBar then
            pcall(ButtonFrameTemplate_HideButtonBar, frame)
        end
        local hasNineSlice = EnsureNineSlice(frame, templateUsed)
        if frame.Bg then
            frame.Bg:Show()
        else
            local bg = Theme.Tex(frame, "BACKGROUND", C.BG_DARK, 0.96, -8)
            bg:SetPoint("TOPLEFT", 3, -22)
            bg:SetPoint("BOTTOMRIGHT", -3, 3)
        end
        local hasNativeBorder = hasNineSlice or frame.TopBorder ~= nil or frame.TopLeftCorner ~= nil
        if not hasNativeBorder then
            Theme.Border(frame, C.BORDER, 0.92)
        end
    end

    frame._escName = name
    frame:SetSize(w, h)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    AddSpecial(name)
    return frame
end

-- Creates a native dialog (BasicFrameTemplateWithInset with Backdrop fallback), with inline
-- error line (Theme.DialogError), entrance animation and topmost-only Escape behavior.
function Theme.CreateDialog(name, parent, titleText, w, h)
    local ok, dlg = pcall(CreateFrame, "Frame", name, parent or UIParent, "BasicFrameTemplateWithInset")
    if not ok or not dlg then
        dlg = CreateFrame("Frame", name, parent or UIParent, "BackdropTemplate")
        if dlg.SetBackdrop then
            dlg:SetBackdrop(DIALOG_BACKDROP)
        else
            local bg = Theme.Tex(dlg, "BACKGROUND", C.BG_DARK, 0.96, -8)
            bg:SetAllPoints()
            Theme.Border(dlg, C.BORDER, 0.95)
        end
        local close = CreateFrame("Button", nil, dlg, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
        dlg.TitleText = dlg:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        dlg.TitleText:SetPoint("TOP", 0, -10)
    else
        local hasNineSlice = EnsureNineSlice(dlg, "BasicFrameTemplateWithInset")
        -- Hide Blizzard's noisy marble/rock backdrop so modals match the matte main window.
        if dlg.Bg then dlg.Bg:Hide() end
        if dlg.InsetBg then dlg.InsetBg:Hide() end
        local bg = Theme.Tex(dlg, "BACKGROUND", C.BG_DARK, 0.97, -4)
        bg:SetPoint("TOPLEFT", 4, -22)
        bg:SetPoint("BOTTOMRIGHT", -4, 4)
        dlg.darkBg = bg
        if not hasNineSlice and dlg.TopBorder == nil and dlg.TopLeftCorner == nil then
            Theme.Border(dlg, C.BORDER, 0.92)
        end
    end
    Theme.SetDialogTitle(dlg, titleText)

    dlg.errorText = Theme.Font(dlg, "GameFontNormalSmall", C.ERROR)
    dlg.errorText:SetPoint("BOTTOMLEFT", 18, 46)
    dlg.errorText:SetPoint("BOTTOMRIGHT", -18, 46)
    dlg.errorText:SetJustifyH("CENTER")
    dlg.errorText:Hide()

    dlg:SetSize(w, h)
    dlg:SetPoint("CENTER", parent or UIParent, "CENTER", 0, 0)
    dlg:SetFrameStrata("DIALOG")
    dlg:SetToplevel(true)
    dlg:SetClampedToScreen(true)
    dlg:SetMovable(true)
    dlg:EnableMouse(true)
    dlg:RegisterForDrag("LeftButton")
    dlg:SetScript("OnDragStart", dlg.StartMoving)
    -- Re-anchor by TOPLEFT after drag so dynamic height changes expand downward without jumping up.
    dlg:SetScript("OnDragStop", function(selfDlg)
        selfDlg:StopMovingOrSizing()
        -- GetLeft/GetTop and SetPoint offsets share the dialog's own (scaled) coordinate space;
        -- UIParent's BOTTOMLEFT is the screen origin in every scale, so this stays exact at any UI scale.
        local l, t = selfDlg:GetLeft(), selfDlg:GetTop()
        if l and t and UIParent then
            selfDlg:ClearAllPoints()
            selfDlg:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
        end
    end)
    local owner = (parent and parent ~= UIParent) and parent or nil
    dlg._escName = name
    dlg:SetScript("OnShow", function(self)
        Theme.ClearDialogError(self)
        Theme.PlayEntrance(self, 6)
        SetDialogOpen(owner, self, true)
    end)
    dlg:SetScript("OnHide", function(self)
        SetDialogOpen(owner, self, false)
    end)
    dlg:Hide() -- not listed in UISpecialFrames until shown (see SetDialogOpen)
    return dlg
end

function Theme.SetDialogTitle(dlg, titleText)
    if dlg.SetTitle then
        dlg:SetTitle(titleText or "")
    elseif dlg.TitleContainer and dlg.TitleContainer.TitleText then
        dlg.TitleContainer.TitleText:SetText(titleText or "")
    elseif dlg.TitleText then
        dlg.TitleText:SetText(titleText or "")
    end
end

function Theme.DialogError(dlg, msg)
    dlg.errorText:SetText(msg or "")
    dlg.errorText:Show()
    Theme.Shake(dlg)
end

function Theme.ClearDialogError(dlg)
    if dlg.errorText then dlg.errorText:Hide() end
end

-- Creates a dark native InsetFrameTemplate container (with guaranteed dark fill and crisp border).
function Theme.CreateInset(parent)
    local ok, inset = pcall(CreateFrame, "Frame", nil, parent, "InsetFrameTemplate")
    if not ok or not inset then
        inset = CreateFrame("Frame", nil, parent)
    end
    if inset.Bg then
        inset.Bg:Hide()
    end
    local hasNineSlice = EnsureNineSlice(inset, "InsetFrameTemplate")
    -- Sublevel -4 sits above any template -5 Bg and below borders/content.
    local bg = Theme.Tex(inset, "BACKGROUND", C.BG_DARK, 0.94, -4)
    bg:SetPoint("TOPLEFT", 2, -2)
    bg:SetPoint("BOTTOMRIGHT", -2, 2)
    inset.darkBg = bg
    if hasNineSlice then
        -- Subtle inner hairline reinforces the recessed NineSlice bevel on dark backgrounds.
        local rim = CreateFrame("Frame", nil, inset)
        rim:SetPoint("TOPLEFT", 2, -2)
        rim:SetPoint("BOTTOMRIGHT", -2, 2)
        inset.border = Theme.Border(rim, C.BORDER, 0.60)
    else
        inset.border = Theme.Border(inset, C.BORDER, 0.90)
    end
    return inset
end

local function HasBlizzardTabArt(tab, name)
    if tab.Left or tab.LeftActive or tab.LeftDisabled then return true end
    if name and (_G[name .. "Left"] or _G[name .. "LeftDisabled"]) then return true end
    return false
end

-- Creates a native top sub-tab button (PanelTopTabButtonTemplate with clean bordered fallback).
function Theme.CreateTopTab(parent, name, label, index, onClick)
    local ok, tab = pcall(CreateFrame, "Button", name, parent, "PanelTopTabButtonTemplate")
    if ok and tab and HasBlizzardTabArt(tab, name) and (tab.SetTabSelected or PanelTemplates_SelectTab) then
        tab:SetID(index)
        tab:SetText(label)
        if PanelTemplates_TabResize then
            pcall(PanelTemplates_TabResize, tab, 12)
        else
            tab:SetSize(118, 28)
        end
        tab._isBlizzardTab = true
    else
        if not ok or not tab then
            tab = CreateFrame("Button", name, parent)
        end
        tab:SetID(index)
        tab:SetSize(118, 26)
        tab.bg = Theme.Tex(tab, "BACKGROUND", C.BG_CARD, 0.92)
        tab.bg:SetAllPoints()
        tab.bd = Theme.Border(tab, C.BORDER, 0.85)
        tab.accent = Theme.Tex(tab, "OVERLAY", C.GOLD, 1)
        tab.accent:SetHeight(2)
        tab.accent:SetPoint("BOTTOMLEFT", 2, 0)
        tab.accent:SetPoint("BOTTOMRIGHT", -2, 0)
        tab.accent:Hide()
        tab.label = Theme.Font(tab, "GameFontNormal")
        tab.label:SetPoint("CENTER")
        tab.label:SetText(label)
        tab._isBlizzardTab = false
    end
    tab:SetScript("OnClick", function()
        if onClick then onClick(index) end
    end)
    return tab
end

function Theme.SetTabSelected(tab, selected)
    if tab._isBlizzardTab then
        if tab.SetTabSelected then
            tab:SetTabSelected(selected)
        elseif selected and PanelTemplates_SelectTab then
            PanelTemplates_SelectTab(tab)
        elseif not selected and PanelTemplates_DeselectTab then
            PanelTemplates_DeselectTab(tab)
        end
        if tab.GetParent then
            local p = tab:GetParent()
            if p and p.GetFrameLevel then
                tab:SetFrameLevel(p:GetFrameLevel() + (selected and 4 or 2))
            end
        end
        return
    end
    if selected then
        tab.bg:SetColorTexture(C.BG_CARD_HOVER[1], C.BG_CARD_HOVER[2], C.BG_CARD_HOVER[3], 1)
        Theme.SetBorderColor(tab.bd, C.BORDER_GOLD, 0.95)
        tab.accent:Show()
        tab.label:SetFontObject("GameFontHighlight")
    else
        tab.bg:SetColorTexture(C.BG_PANEL[1], C.BG_PANEL[2], C.BG_PANEL[3], 0.9)
        Theme.SetBorderColor(tab.bd, C.BORDER, 0.7)
        tab.accent:Hide()
        tab.label:SetFontObject("GameFontNormal")
    end
end

-- Creates a ScrollFrame paired with MinimalScrollBar (or clean fallback scrollbar).
-- Returns: scrollFrame, contentFrame, scrollBar, setScrollFn, updateThumbFn
-- sf.SmoothScrollTo(px) eases to a target (mouse wheel uses it too).
function Theme.CreateScrollArea(parent, stepPx)
    stepPx = stepPx or 36
    local sf = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, sf)
    sf:SetScrollChild(content)
    sf:EnableMouseWheel(true)

    local sb
    local useMinimal = false
    if ScrollUtil and ScrollUtil.InitScrollFrameWithScrollBar then
        local ok, minimal = pcall(CreateFrame, "EventFrame", nil, parent, "MinimalScrollBar")
        if ok and minimal then
            sb = minimal
            local initOk = pcall(ScrollUtil.InitScrollFrameWithScrollBar, sf, sb)
            if initOk then
                useMinimal = true
            else
                sb:Hide()
                sb = nil
            end
        end
    end

    local fallbackThumb
    if not useMinimal then
        sb = CreateFrame("Frame", nil, parent)
        sb:SetWidth(10)
        Theme.Tex(sb, "BACKGROUND", { 0.04, 0.05, 0.07, 0.85 }):SetAllPoints()
        Theme.Border(sb, C.BORDER_SOFT, 0.7)
        fallbackThumb = Theme.Tex(sb, "ARTWORK", { 0.45, 0.48, 0.56, 0.85 })
        fallbackThumb:SetPoint("TOPLEFT", 1, -1)
        fallbackThumb:SetPoint("TOPRIGHT", -1, -1)
        fallbackThumb:SetHeight(36)
    end

    local function UpdateFallbackThumb()
        if useMinimal or not fallbackThumb then return end
        local viewH = sf:GetHeight() or 1
        local totalH = content:GetHeight() or viewH
        local maxScroll = math.max(0, totalH - viewH)
        if maxScroll <= 1 then
            fallbackThumb:Hide()
            return
        end
        fallbackThumb:Show()
        local trackH = math.max(20, (sb:GetHeight() or viewH) - 2)
        local thumbH = math.max(24, math.floor(trackH * (viewH / totalH)))
        local cur = sf:GetVerticalScroll() or 0
        local ratio = math.max(0, math.min(1, cur / maxScroll))
        local offset = math.floor((trackH - thumbH) * ratio)
        fallbackThumb:ClearAllPoints()
        fallbackThumb:SetPoint("TOPLEFT", sb, "TOPLEFT", 1, -1 - offset)
        fallbackThumb:SetPoint("TOPRIGHT", sb, "TOPRIGHT", -1, -1 - offset)
        fallbackThumb:SetHeight(thumbH)
    end

    local function Clamp(v)
        local viewH = sf:GetHeight() or 1
        local totalH = content:GetHeight() or viewH
        return math.max(0, math.min(math.max(0, totalH - viewH), v))
    end

    local function RawSetScroll(v)
        sf:SetVerticalScroll(Clamp(v))
        UpdateFallbackThumb()
    end

    -- Smooth scrolling driver (only runs while easing toward a target)
    local target = 0
    local driver = CreateFrame("Frame", nil, sf)
    driver:Hide()
    driver:SetScript("OnUpdate", function(selfD, elapsed)
        -- The scrollable range can shrink while easing: re-clamp every tick, and stop when
        -- close enough or when a step no longer moves (target unreachable).
        target = Clamp(target)
        local cur = sf:GetVerticalScroll() or 0
        local diff = target - cur
        if math.abs(diff) < 0.5 then
            RawSetScroll(target)
            selfD:Hide()
            return
        end
        RawSetScroll(cur + diff * math.min(1, (elapsed or 0) * 20))
        if math.abs((sf:GetVerticalScroll() or 0) - cur) < 1e-6 then
            selfD:Hide()
        end
    end)

    local function SetScroll(v)
        driver:Hide()
        RawSetScroll(v)
    end

    local function SmoothScrollTo(v)
        if not Theme.Motion() then
            SetScroll(v)
            return
        end
        target = Clamp(v)
        driver:Show()
    end
    sf.SmoothScrollTo = SmoothScrollTo

    sf:SetScript("OnMouseWheel", function(_, delta)
        local base = driver:IsShown() and target or (sf:GetVerticalScroll() or 0)
        SmoothScrollTo(base - delta * stepPx)
    end)
    -- HookScript, not SetScript: ScrollUtil.InitScrollFrameWithScrollBar installs its own
    -- OnScrollRangeChanged (MinimalScrollBar thumb extent); replacing it breaks the thumb.
    sf:HookScript("OnScrollRangeChanged", function()
        if driver:IsShown() then target = Clamp(target) end
        UpdateFallbackThumb()
    end)

    return sf, content, sb, SetScroll, UpdateFallbackThumb
end

-- Role checkbox with native role icon
function Theme.CreateRoleCheckbox(parent, roleInfo)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    if cb.SetHitRectInsets then cb:SetHitRectInsets(0, -52, 0, 0) end
    cb.bit = roleInfo.bit
    local icon = cb:CreateTexture(nil, "ARTWORK")
    icon:SetSize(15, 15)
    icon:SetPoint("LEFT", cb, "RIGHT", 1, 0)
    ns.ApplyRoleTexture(icon, roleInfo.bit)
    local label = Theme.Font(cb, "GameFontHighlightSmall")
    label:SetPoint("LEFT", icon, "RIGHT", 4, 0)
    label:SetText(L[roleInfo.label])
    cb.icon = icon
    cb.label = label
    return cb
end

-- "[T]2  [H]1  [D]3" from a { [roleBit] = count } table
function Theme.RoleCountsIcons(counts, size, sep)
    local parts = {}
    for _, r in ipairs(ns.ROLES) do
        parts[#parts + 1] = ns.RoleIconsInline(r.bit, size or 11) .. (counts[r.bit] or 0)
    end
    return table.concat(parts, sep or "  ")
end

-- Generic simple object pool
function Theme.Pool(createFn)
    return { items = {}, used = 0, create = createFn }
end

function Theme.Acquire(pool)
    pool.used = pool.used + 1
    local it = pool.items[pool.used]
    if not it then
        it = pool.create()
        pool.items[pool.used] = it
    end
    it:Show()
    return it
end

-- Releasing hides every item and clears hover leftovers: a hidden frame never gets OnLeave,
-- so its overlay (`hl`) would stay lit on the next Acquire and a tooltip it owns would linger.
-- Items may define an optional :OnRelease() for extra cleanup.
function Theme.ReleaseAll(pool)
    for i = 1, #pool.items do
        local it = pool.items[i]
        if i <= pool.used or it:IsShown() then
            local hl = it.hl
            if hl and hl.SetAlpha then
                local g = hl._swFadeTo
                if g then g:Stop() end
                hl:SetAlpha(0)
            end
            if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == it then
                GameTooltip:Hide()
            end
            if it.OnRelease then it:OnRelease() end
        end
        it:Hide()
    end
    pool.used = 0
end

---------------------------------------------------------------------------
-- Shared Week Grid (Availability + Events tabs)
--   opts.minMinutes   minimum drag-created length (15 / 60)
--   opts.previewBg / previewBorder  drag preview colors
--   opts.onBeginDrag()                     a create-drag starts (close dialogs...)
--   opts.onClick(dayIndex, seg)            press + release without moving (seg = heat segment or nil)
--   opts.onCreate(dayIndex, loMin, hiMin)  drag-created range in minutes of that day
---------------------------------------------------------------------------
local Grid = {}
Grid.__index = Grid

local HOUR_H, TIME_W, DAY_W, GRID_W = Theme.HOUR_H, Theme.TIME_W, Theme.DAY_W, Theme.GRID_W
local VIEW_H, CONTENT_H = Theme.VIEW_H, Theme.CONTENT_H

function Theme.CreateWeekGrid(parent, opts)
    local g = setmetatable({ opts = opts or {} }, Grid)
    opts = g.opts

    local holder = CreateFrame("Frame", nil, parent)
    holder:SetPoint("TOPLEFT", 3, -4)
    holder:SetPoint("BOTTOMRIGHT", -3, 4)
    g.holder = holder

    local sf, content, sb, setScroll = Theme.CreateScrollArea(holder, HOUR_H)
    sf:SetPoint("TOPLEFT", 0, 0)
    sf:SetSize(TIME_W + GRID_W, VIEW_H)
    content:SetSize(TIME_W + GRID_W, CONTENT_H)
    sb:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -2, -2)
    sb:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -2, 2)
    g.sf, g.content, g.setScroll = sf, content, setScroll
    sf:HookScript("OnScrollRangeChanged", function()
        local want = g.wantScroll
        if want and (sf:GetVerticalScrollRange() or 0) > 0 then
            g.wantScroll = nil
            setScroll(want)
        end
    end)
    local baseLevel = content:GetFrameLevel()
    g.baseLevel = baseLevel

    -- Hourly & half-hourly lines + hour labels
    g.hourLabels = {}
    for hour = 0, 24 do
        local line = Theme.Tex(content, "BORDER", C.BORDER, 0.50)
        line:SetHeight(1)
        line:SetPoint("TOPLEFT", TIME_W - 4, -hour * HOUR_H)
        line:SetPoint("TOPRIGHT", 0, -hour * HOUR_H)
        if hour < 24 then
            local half = Theme.Tex(content, "BORDER", C.BORDER_SOFT, 0.25)
            half:SetHeight(1)
            half:SetPoint("TOPLEFT", TIME_W, -(hour + 0.5) * HOUR_H)
            half:SetPoint("TOPRIGHT", 0, -(hour + 0.5) * HOUR_H)
            local lbl = Theme.Font(content, "GameFontHighlightSmall", C.TEXT_MUTED)
            lbl:SetPoint("TOPRIGHT", content, "TOPLEFT", TIME_W - 6, -hour * HOUR_H - 3)
            lbl:SetText(Theme.HourLabel(hour))
            g.hourLabels[hour] = lbl
        end
    end

    g.cols = {}
    for i = 1, 7 do
        local col = CreateFrame("Frame", nil, content)
        col:SetSize(DAY_W, CONTENT_H)
        col:SetPoint("TOPLEFT", TIME_W + (i - 1) * DAY_W, 0)
        col:EnableMouse(true)
        col.index = i

        col.todayTint = Theme.Tex(col, "BACKGROUND", C.TODAY_TINT, C.TODAY_TINT[4], -4)
        col.todayTint:SetAllPoints()
        col.todayTint:Hide()
        col.selTint = Theme.Tex(col, "BACKGROUND", C.SELECTED_TINT, C.SELECTED_TINT[4], -3)
        col.selTint:SetAllPoints()
        col.selTint:Hide()

        local vline = Theme.Tex(col, "BORDER", C.BORDER, 0.50)
        vline:SetWidth(1)
        vline:SetPoint("TOPLEFT")
        vline:SetPoint("BOTTOMLEFT")

        col.past = Theme.Tex(col, "BACKGROUND", C.PAST_DIM, C.PAST_DIM[4], -2)
        col.past:SetPoint("TOPLEFT")
        col.past:SetPoint("TOPRIGHT")

        col:SetScript("OnMouseDown", function(selfCol, button)
            if button == "LeftButton" then g:BeginCreate(selfCol, nil) end
        end)
        g.cols[i] = col
    end

    -- Top layer (now line + label): above cards/blocks, never takes the mouse
    local top = CreateFrame("Frame", nil, content)
    top:SetAllPoints()
    top:SetFrameLevel(baseLevel + 16)
    g.nowGlow = Theme.Tex(top, "ARTWORK", C.NOW_RED, 0.30)
    g.nowGlow:SetHeight(6)
    g.nowGlowPulse = Theme.Pulse(g.nowGlow, 0.15, 0.9, 1.1)
    g.nowLine = Theme.Tex(top, "OVERLAY", C.NOW_RED, 0.95)
    g.nowLine:SetHeight(2)
    g.nowDot = Theme.Tex(top, "OVERLAY", C.NOW_RED, 1)
    g.nowDot:SetSize(6, 6)
    g.nowLabelBg = Theme.Tex(top, "ARTWORK", C.BG_DARK, 1)
    g.nowLabel = Theme.Font(top, "GameFontNormalSmall", C.ERROR)
    g.nowLabelBg:SetPoint("TOPLEFT", g.nowLabel, "TOPLEFT", -2, 1)
    g.nowLabelBg:SetPoint("BOTTOMRIGHT", g.nowLabel, "BOTTOMRIGHT", 2, -1)

    -- Drag preview rectangle (create / move / resize)
    local p = CreateFrame("Frame", nil, content)
    p:SetFrameLevel(baseLevel + 20)
    p.bg = Theme.Tex(p, "BACKGROUND", opts.previewBg or C.SLOT_BG, 0.55)
    p.bg:SetAllPoints()
    p.edge = CreateFrame("Frame", nil, p)
    p.edge:SetAllPoints()
    Theme.Border(p.edge, opts.previewBorder or C.SLOT_BORDER, 0.95)
    p.edgePulse = Theme.Pulse(p.edge, 0.35, 1, 0.45)
    -- Floating readout: even a 15-minute drag or a 12-hour range stays legible.
    local caption = CreateFrame("Frame", nil, p)
    caption:SetAllPoints()
    caption:SetFrameLevel(p.edge:GetFrameLevel() + 1)
    p.text = Theme.Font(caption, "GameFontHighlightSmall")
    local readout = Theme.Tex(caption, "ARTWORK", C.BG_DARK, 0.98)
    readout:SetPoint("TOPLEFT", p.text, "TOPLEFT", -4, 3)
    readout:SetPoint("BOTTOMRIGHT", p.text, "BOTTOMRIGHT", 4, -3)
    p:Hide()
    g.preview = p

    -- Linked-hover ghost (side list row -> its range on the grid)
    local gh = CreateFrame("Frame", nil, content)
    gh:SetFrameLevel(baseLevel + 18)
    Theme.Tex(gh, "BACKGROUND", C.GUILD_HEAT, 0.22):SetAllPoints()
    Theme.Border(gh, C.BORDER_GOLD, 1)
    gh.pulse = Theme.Pulse(gh, 0.55, 1, 0.6)
    gh:Hide()
    g.ghost = gh

    -- Overlay (empty-week hint / not-in-guild blocker), anchored to the viewport
    local ov = CreateFrame("Frame", nil, holder)
    ov:SetAllPoints(sf)
    ov:SetFrameLevel(baseLevel + 40)
    ov.block = Theme.Tex(ov, "BACKGROUND", C.BG_DARK, 0.80)
    ov.block:SetAllPoints()
    ov.block:Hide()
    ov.msg = Theme.Font(ov, "GameFontNormal", C.TEXT_MUTED)
    ov.msg:SetPoint("CENTER")
    ov.msg:SetWidth(GRID_W - 80)
    ov.msg:Hide()
    local hint = CreateFrame("Frame", nil, ov)
    hint:SetSize(10, 30)
    hint:SetPoint("BOTTOM", ov, "BOTTOM", TIME_W / 2, 18)
    hint.bg = Theme.Tex(hint, "BACKGROUND", C.BG_CARD, 0.92)
    hint.bg:SetAllPoints()
    Theme.Border(hint, C.SLOT_BORDER, 0.70)
    hint.txt = Theme.Font(hint, "GameFontHighlight")
    hint.txt:SetPoint("CENTER")
    hint.pulse = Theme.Pulse(hint, 0.65, 1, 1.4)
    hint:Hide()
    ov.hint = hint
    g.overlay = ov

    -- Fade-out ghosts for deleted items
    g.fxFree = {}

    -- Guild heat segments, full-group bands, and scheduled event markers
    g.heatPool = Theme.Pool(function() return g:CreateHeatSegment() end)
    g.groupPool = Theme.Pool(function() return g:CreateGroupBand() end)
    g.eventMarkerPool = Theme.Pool(function() return g:CreateEventMarker() end)
    return g
end

function Grid:RefreshHourLabels()
    for hour, lbl in pairs(self.hourLabels) do
        lbl:SetText(Theme.HourLabel(hour))
    end
end

function Grid:GetScroll()
    return self.sf:GetVerticalScroll() or 0
end

function Grid:ScrollTo(px, smooth)
    self.wantScroll = nil
    if smooth and self.sf.SmoothScrollTo then
        self.sf.SmoothScrollTo(px)
        return
    end
    self.setScroll(px)
    -- A scroll frame that was never laid out (the Events grid until its tab is first shown)
    -- has a 0 scroll range and the engine clamps SetVerticalScroll to 0: keep the target and
    -- apply it once the range is known (OnScrollRangeChanged hook in CreateWeekGrid).
    local expected = math.max(0, math.min(px, CONTENT_H - VIEW_H))
    if math.abs(self:GetScroll() - expected) > 1 then self.wantScroll = expected end
end

-- Minute of day (float, 0..1439) under the cursor for any column (all share the same top).
function Grid:CursorMinute(col)
    col = col or self.cols[1]
    local _, y = GetCursorPosition()
    y = y / col:GetEffectiveScale()
    local top = col:GetTop()
    if not top then return 0 end
    local m = (top - y) / CONTENT_H * 1440
    return math.max(0, math.min(1439, m))
end

function Grid:ColumnAtCursor()
    local x = GetCursorPosition()
    for i, col in ipairs(self.cols) do
        local l, r = col:GetLeft(), col:GetRight()
        if l and r then
            local s = col:GetEffectiveScale()
            if x / s >= l and x / s < r then return i end
        end
    end
    return nil
end

function Grid:AutoScroll(elapsed)
    local _, cy = GetCursorPosition()
    cy = cy / self.sf:GetEffectiveScale()
    local top, bottom = self.sf:GetTop(), self.sf:GetBottom()
    if top and cy > top - 16 then
        self.setScroll(self:GetScroll() - HOUR_H * 6 * elapsed)
    elseif bottom and cy < bottom + 16 then
        self.setScroll(self:GetScroll() + HOUR_H * 6 * elapsed)
    end
end

-- Preview / ghost rectangles in minutes of a given column (clamped to the day).
function Grid:PlaceRange(frame, colIndex, loMin, hiMin, inset)
    local col = self.cols[colIndex]
    if not col then
        frame:Hide()
        return
    end
    loMin = math.max(0, loMin)
    hiMin = math.min(1440, hiMin)
    local w = DAY_W - (inset or 0)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", col, "TOPLEFT", 2, -loMin / 1440 * CONTENT_H)
    frame:SetSize(w - 4, math.max(10, (hiMin - loMin) / 1440 * CONTENT_H))
    frame:Show()
end

function Grid:ShowPreview(colIndex, loMin, hiMin, text)
    local p = self.preview
    self:PlaceRange(p, colIndex, loMin, hiMin, 0)
    local side = colIndex < 6 and "LEFT" or "RIGHT"
    local top = loMin / 1440 * CONTENT_H - self:GetScroll()
    local y = math.max(12, math.min(VIEW_H - 12, top + 11))
    p.text:ClearAllPoints()
    p.text:SetPoint(side, p, "TOP" .. side, side == "LEFT" and 5 or -5, top - y)
    p.text:SetText(text or "")
    if self.overlay.hint:IsShown() then
        self.overlay.hint:Hide()
        self.restoreHint = true
    end
    if p:IsShown() then p.edgePulse:Start() end
end

function Grid:HidePreview()
    if self.restoreHint then
        self.restoreHint = nil
        self.overlay.hint:Show()
        self.overlay.hint.pulse:Start()
    end
    self.preview.edgePulse:Stop()
    self.preview:Hide()
end

-- Highlights [startTs, endTs) on the column of day d0 (index i); reveal = scroll into view if hidden.
function Grid:ShowGhost(i, d0, startTs, endTs, reveal)
    local d1 = Theme.AddDays(d0, 1)
    local s, e = math.max(startTs, d0), math.min(endTs, d1)
    if e <= s then
        self:HideGhost()
        return
    end
    local lo, hi = (s - d0) / (d1 - d0) * 1440, (e - d0) / (d1 - d0) * 1440
    local gh = self.ghost
    gh:ClearAllPoints()
    gh:SetPoint("TOPLEFT", self.cols[i], "TOPLEFT", 1, -lo / 1440 * CONTENT_H)
    gh:SetSize(DAY_W - 1, math.max(6, (hi - lo) / 1440 * CONTENT_H))
    gh:Show()
    gh.pulse:Start()
    local y0, y1 = lo / 1440 * CONTENT_H, hi / 1440 * CONTENT_H
    local cur = self:GetScroll()
    if reveal and (y0 < cur or y1 > cur + VIEW_H) then
        self:ScrollTo(math.max(0, y0 - 2 * HOUR_H), true)
    end
end

function Grid:HideGhost()
    self.ghost.pulse:Stop()
    self.ghost:Hide()
end

-- Fades out a copy of a region's rectangle (deleted slot / card). Purely cosmetic.
function Grid:FadeOutRegion(region, color)
    if not Theme.Motion() or not AnimSupported() or not region or not region:IsShown() then return end
    local l, t = region:GetLeft(), region:GetTop()
    local cl, ct = self.content:GetLeft(), self.content:GetTop()
    if not (l and t and cl and ct) then return end
    local fx = table.remove(self.fxFree)
    if not fx then
        local frame = CreateFrame("Frame", nil, self.content)
        local g = NewGroup(frame)
        if not g then return end
        fx = frame
        fx:SetFrameLevel(self.baseLevel + 14)
        fx.tex = Theme.Tex(fx, "ARTWORK", C.SLOT_BG, 0.9)
        fx.tex:SetAllPoints()
        AddAlpha(g, 1, 0, 0.30, 1)
        AddMove(g, 0, -6, 0.30, 1)
        -- Back to the free list exactly once, whichever of finish / stop / hide comes first.
        local function Recycle()
            if fx.recycled then return end
            fx.recycled = true
            fx:Hide()
            table.insert(self.fxFree, fx)
        end
        g:SetScript("OnFinished", Recycle)
        g:SetScript("OnStop", Recycle)
        fx.anim = g
    end
    fx.recycled = false
    Theme.SetTexColor(fx.tex, color or C.SLOT_BG, 0.9)
    fx:ClearAllPoints()
    fx:SetPoint("TOPLEFT", self.content, "TOPLEFT", l - cl, t - ct)
    fx:SetSize(region:GetWidth(), region:GetHeight())
    fx:Show()
    fx.anim:Play()
end

-- text = nil hides. Blocked overlay captures the mouse (not in a guild).
function Grid:SetBlocked(text)
    local ov = self.overlay
    ov.block:SetShown(text ~= nil)
    ov.msg:SetShown(text ~= nil)
    ov.msg:SetText(text or "")
    ov:EnableMouse(text ~= nil)
end

function Grid:SetHint(text)
    local h = self.overlay.hint
    if not text then
        h.pulse:Stop()
        h:Hide()
        return
    end
    h.txt:SetText(text)
    h:SetWidth((h.txt:GetStringWidth() or 300) + 28)
    if not h:IsShown() then
        h:Show()
        Theme.FadeIn(h, 0.3)
    end
    h.pulse:Start()
end

function Grid:UpdateTimeOverlays(days, now, today, selectedDay)
    if self.coveredHours then
        for _, lbl in ipairs(self.coveredHours) do lbl:Show() end
    end
    self.coveredHours = {}
    self.nowLine:Hide()
    self.nowGlow:Hide()
    self.nowDot:Hide()
    self.nowLabel:Hide()
    self.nowLabelBg:Hide()
    self.nowGlowPulse:Stop()
    for i, col in ipairs(self.cols) do
        local d0 = days[i]
        local d1 = Theme.AddDays(d0, 1)
        col.todayTint:SetShown(d0 == today)
        col.selTint:SetShown(d0 == selectedDay)
        if d1 <= now then
            col.past:SetHeight(CONTENT_H)
            col.past:Show()
        elseif d0 <= now then
            local y = (now - d0) / (d1 - d0) * CONTENT_H
            col.past:SetHeight(math.max(1, y))
            col.past:Show()
            self.nowLine:ClearAllPoints()
            self.nowLine:SetPoint("TOPLEFT", col, "TOPLEFT", 0, -y + 1)
            self.nowLine:SetPoint("TOPRIGHT", col, "TOPRIGHT", 0, -y + 1)
            self.nowGlow:ClearAllPoints()
            self.nowGlow:SetPoint("LEFT", col, "TOPLEFT", 0, -y)
            self.nowGlow:SetPoint("RIGHT", col, "TOPRIGHT", 0, -y)
            self.nowDot:ClearAllPoints()
            self.nowDot:SetPoint("CENTER", col, "TOPLEFT", 1, -y)
            self.nowLabel:ClearAllPoints()
            local labelY = math.max(8, math.min(CONTENT_H - 8, y))
            self.nowLabel:SetPoint("RIGHT", self.content, "TOPLEFT", TIME_W - 4, -labelY)
            self.nowLabel:SetText(Theme.HM(now))
            if self.nowLabel:GetStringWidth() > TIME_W - 6 then
                self.nowLabel:SetText((Theme.HM(now):gsub("m$", "")))
            end
            local hour = math.floor(labelY / HOUR_H)
            if self.hourLabels[hour] and labelY - hour * HOUR_H < 20 then
                self.hourLabels[hour]:Hide()
                self.coveredHours[#self.coveredHours + 1] = self.hourLabels[hour]
            end
            if self.hourLabels[hour + 1] and (hour + 1) * HOUR_H - labelY < 14 then
                self.hourLabels[hour + 1]:Hide()
                self.coveredHours[#self.coveredHours + 1] = self.hourLabels[hour + 1]
            end
            self.nowLine:Show()
            self.nowGlow:Show()
            self.nowDot:Show()
            self.nowLabel:Show()
            self.nowLabelBg:Show()
            self.nowGlowPulse:Start()
        else
            col.past:Hide()
        end
    end
end

-- Create-drag (empty grid area, heat segment, or an event card so a second event can be drawn
-- over the same hours). Driven by Grid:Update from the window OnUpdate.
function Grid:BeginCreate(col, seg, fromCard)
    GameTooltip:Hide()
    -- From a card, a plain click only selects the event: dialogs close once the drag really moves.
    if not fromCard and self.opts.onBeginDrag then self.opts.onBeginDrag() end
    local m = self:CursorMinute(col)
    self.drag = { col = col, anchor = math.floor(m / 15) * 15, start = m, cur = m, moved = false, seg = seg, fromCard = fromCard }
end

-- True while a create-drag started on `card` has really moved, or just ended: the mouse-up can
-- reach the card's OnClick after Grid:Update already finished the drag, and must not select it.
function Grid:IsCreateDragging(card)
    local d = self.drag
    if d ~= nil then return d.moved and d.fromCard == card end
    return self.dragEndedCard == card and GetTime() - (self.dragEndedAt or 0) < 0.15
end

function Grid:DragRange()
    local d = self.drag
    local minLen = self.opts.minMinutes or 15
    local lo, hi
    if d.cur >= d.anchor then
        lo = d.anchor
        hi = math.max(d.anchor + minLen, math.floor(d.cur / 15 + 0.5) * 15)
    else
        lo = math.floor(d.cur / 15) * 15
        hi = math.max(lo + minLen, d.anchor + 15)
    end
    return lo, math.min(1440, hi)
end

function Grid:Update(elapsed)
    local d = self.drag
    if not d then return end
    if not IsMouseButtonDown("LeftButton") then
        self:FinishCreate()
        return
    end
    local m = self:CursorMinute(d.col)
    if not d.moved then
        if d.fromCard then
            -- Real travel from the press point (a 1 px jitter on a card stays a click).
            if math.abs(m - d.start) >= 7.5 then
                d.moved = true
                if self.opts.onBeginDrag then self.opts.onBeginDrag() end
            end
        elseif math.abs(m - (d.anchor + 7.5)) > 7.5 then
            d.moved = true
        end
    end
    if d.moved then
        -- A plain click near the viewport edge must not scroll the grid: only a real drag does.
        self:AutoScroll(elapsed)
        m = self:CursorMinute(d.col)
    end
    if math.abs(m - d.cur) >= 1 then
        d.cur = m
        if d.moved then
            local lo, hi = self:DragRange()
            self:ShowPreview(d.col.index, lo, hi, Theme.FormatMinutes(lo) .. " - " .. Theme.FormatMinutes(hi))
        end
    end
end

function Grid:CancelDrag()
    self.drag = nil
    self:HidePreview()
end

function Grid:FinishCreate()
    local d = self.drag
    if not d then return end
    local lo, hi = self:DragRange()
    self.drag = nil
    self:HidePreview()
    if not d.moved then
        -- A plain click on a card is the card's own OnClick (select the event).
        if not d.fromCard and self.opts.onClick then self.opts.onClick(d.col.index, d.seg) end
        return
    end
    self.dragEndedAt = GetTime()
    self.dragEndedCard = d.fromCard
    if self.opts.onCreate then self.opts.onCreate(d.col.index, lo, hi) end
end

function Grid:CreateHeatSegment()
    local g = self
    local s = CreateFrame("Frame", nil, self.content)
    s:SetFrameLevel(self.baseLevel + 4)
    s.tint = Theme.Tex(s, "BACKGROUND", C.GUILD_HEAT, 0.1)
    s.tint:SetAllPoints()
    s.hl = Theme.Tex(s, "BORDER", C.HOVER, 0.10)
    s.hl:SetAllPoints()
    s.hl:SetAlpha(0)
    s.flash = Theme.Tex(s, "OVERLAY", C.GUILD_HEAT, 0.8)
    s.flash:SetAllPoints()
    s.flash:SetAlpha(0)
    s:EnableMouse(true)
    s:SetScript("OnMouseDown", function(selfSeg, button)
        if button == "LeftButton" and selfSeg.col then g:BeginCreate(selfSeg.col, selfSeg) end
    end)
    -- Tooltip text is built here, on hover, from the cached segment record (s.data).
    s:SetScript("OnEnter", function(selfSeg)
        if g.drag or not selfSeg.data then return end
        local d = selfSeg.data
        Theme.HoverIn(selfSeg.hl)
        GameTooltip:SetOwner(selfSeg, "ANCHOR_RIGHT")
        GameTooltip:AddLine(string.format(L.HEAT_HEADER_FMT,
            Theme.HM(d.startTs), Theme.HM(d.endTs), d.n, L.AVAILABLE), 1, 0.82, 0)
        GameTooltip:AddLine(Theme.RoleCountsIcons(d.roleCounts, 12), 0.9, 0.95, 1)
        if d.full then
            local fullText = (d.target == 20 and L.FULL_GROUP_20)
                or (d.target == 10 and L.FULL_GROUP_10)
                or L.FULL_GROUP_5
            GameTooltip:AddLine(fullText, C.GROUP_OK[1], C.GROUP_OK[2], C.GROUP_OK[3])
        end
        -- Deduplicate authors with multiple overlapping slots and cap to 12 lines so large guilds never overflow.
        local shownAuthors, shownCount, totalAuthors = {}, 0, 0
        for _, r in ipairs(d.list) do
            if not shownAuthors[r.author] then
                shownAuthors[r.author] = true
                totalAuthors = totalAuthors + 1
                if shownCount < 12 then
                    shownCount = shownCount + 1
                    local name = ns.FormatPlayerName(r.author, r.class, r.level)
                    local icons = (r.roles or 0) > 0 and (ns.RoleIconsInline(r.roles, 12) .. " ") or ""
                    local info = ns.Instances:FormatSlotSummary(r.cats, r.instances, r.customText, true)
                    GameTooltip:AddLine(string.format("%s%s  (%s)", icons, name, info), 1, 1, 1, true)
                end
            end
        end
        if totalAuthors > shownCount then
            GameTooltip:AddLine(string.format(L.HEAT_MORE, totalAuthors - shownCount), 0.72, 0.78, 0.88)
        end
        if g.opts.heatHint then GameTooltip:AddLine(g.opts.heatHint, 0.6, 0.65, 0.72) end
        GameTooltip:Show()
    end)
    s:SetScript("OnLeave", function(selfSeg)
        Theme.HoverOut(selfSeg.hl)
        GameTooltip:Hide()
    end)
    return s
end

-- "Full group possible" overlay: teal-cyan outline + target badge (5p/10p/20p), distinct from green events.
function Grid:CreateGroupBand()
    local b = CreateFrame("Frame", nil, self.content)
    b:SetFrameLevel(self.baseLevel + 5) -- above the heat, below slots and event cards
    b:EnableMouse(false)                -- heat segments underneath keep tooltip / click / drag
    b.fill = Theme.Tex(b, "BACKGROUND", C.GROUP_OK, 0.06)
    b.fill:SetAllPoints()
    local function Edge(p1, p2, horizontal)
        local t = Theme.Tex(b, "BORDER", C.GROUP_OK, 0.82)
        t:SetPoint(p1)
        t:SetPoint(p2)
        if horizontal then t:SetHeight(1) else t:SetWidth(1) end
    end
    Edge("TOPLEFT", "TOPRIGHT", true)
    Edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
    Edge("TOPLEFT", "BOTTOMLEFT", false)
    Edge("TOPRIGHT", "BOTTOMRIGHT", false)
    b.icons = Theme.Font(b, "GameFontNormalSmall", C.GROUP_OK)
    b.icons:SetPoint("TOPLEFT", 3, -2)
    b.icons:SetText(ns.RoleIconsInline(ns.ALL_ROLES, 10))
    return b
end

-- Subtle gold stripe on the right edge of the Availability grid showing scheduled guild events.
function Grid:CreateEventMarker()
    local m = CreateFrame("Button", nil, self.content)
    m:SetFrameLevel(self.baseLevel + 11)
    m:SetWidth(4)
    m.bar = Theme.Tex(m, "ARTWORK", C.EVENT_MARKER, 0.85)
    m.bar:SetAllPoints()
    m.hl = Theme.Tex(m, "OVERLAY", { 1, 1, 1 }, 0.35)
    m.hl:SetAllPoints()
    m.hl:SetAlpha(0)
    m:SetScript("OnEnter", function(selfM)
        Theme.HoverIn(selfM.hl)
        local ev = selfM.ev
        if not ev then return end
        GameTooltip:SetOwner(selfM, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L.EVENT_MARKER_TIP, C.GOLD[1], C.GOLD[2], C.GOLD[3])
        GameTooltip:AddLine(ns.GetEventTitle(ev), 1, 1, 1)
        GameTooltip:AddLine(Theme.HM(ev.startTs) .. " - " .. Theme.HM(ev.endTs), 0.85, 0.88, 0.94)
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", function(selfM)
        Theme.HoverOut(selfM.hl)
        GameTooltip:Hide()
    end)
    m:SetScript("OnClick", function(selfM)
        if selfM.ev and ns.UI and ns.EventsUI then
            ns.UI:SelectTab(2)
            ns.EventsUI:SelectEvent(selfM.ev.id)
        end
    end)
    return m
end

function Grid:RenderEventMarkers(days, events)
    Theme.ReleaseAll(self.eventMarkerPool)
    if not events then return end
    for i = 1, #days do
        local d0 = days[i]
        local d1 = Theme.AddDays(d0, 1)
        local len = d1 - d0
        for _, ev in pairs(events) do
            if not ev.deleted and ev.startTs < d1 and ev.endTs > d0 then
                local s = math.max(ev.startTs, d0)
                local e = math.min(ev.endTs, d1)
                local y0 = (s - d0) / len * CONTENT_H
                local y1 = (e - d0) / len * CONTENT_H
                local m = Theme.Acquire(self.eventMarkerPool)
                m.ev = ev
                m:ClearAllPoints()
                m:SetPoint("TOPRIGHT", self.cols[i], "TOPRIGHT", -1, -y0)
                m:SetSize(4, math.max(8, y1 - y0))
            end
        end
    end
end

-- Target compositions for "full group possible" detection:
--   5p:  1 Tank, 1 Heal, 3 DPS
--   10p: 2 Tanks, 2 Heals, 6 DPS
--   20p: 2 Tanks, 4 Heals, 14 DPS
local T, H, D = ns.ROLE_TANK, ns.ROLE_HEAL, ns.ROLE_DPS
Theme.GROUP_NEEDS = { T, H, D, D, D }
Theme.GROUP_NEEDS_BY_SIZE = {
    [5]  = Theme.GROUP_NEEDS,
    [10] = { T, T, H, H, D, D, D, D, D, D },
    [20] = { T, T, H, H, H, H, D, D, D, D, D, D, D, D, D, D, D, D, D, D },
}

-- True when distinct players (role bitmasks) can fill every seat of the target composition,
-- each player taking one seat (bipartite matching, augmenting paths).
function Theme.CanFormGroup(rolesList, targetSize)
    local needs = Theme.GROUP_NEEDS_BY_SIZE[targetSize] or Theme.GROUP_NEEDS
    if #rolesList < #needs then return false end
    local owner = {} -- seat index -> player index
    local function Try(p, seen)
        for seat, role in ipairs(needs) do
            if not seen[seat] and ns.HasBit(rolesList[p], role) then
                seen[seat] = true
                if not owner[seat] or Try(owner[seat], seen) then
                    owner[seat] = p
                    return true
                end
            end
        end
        return false
    end
    local filled = 0
    for p = 1, #rolesList do
        if Try(p, {}) then
            filled = filled + 1
            if filled == #needs then return true end
        end
    end
    return false
end

local function GroupKey(list)
    local keys = {}
    for i, r in ipairs(list) do keys[i] = r.id end
    table.sort(keys)
    return table.concat(keys, ",")
end

-- Cheap fingerprint of the slot table (count, deleted count, sum and max of revisions):
-- any add / edit / delete / prune changes at least one of them.
local function SlotsSignature(slots)
    local n, dn, sum, max = 0, 0, 0, 0
    for _, r in pairs(slots) do
        n = n + 1
        if r.deleted then dn = dn + 1 end
        local rev = tonumber(r.rev) or 0
        sum = sum + rev
        if rev > max then max = rev end
    end
    return n, dn, sum, max
end

function Theme.MatchesLevelFilter(slotLevel, filterLevel, myLevel)
    if not filterLevel or filterLevel == "all" then return true end
    local lvl = tonumber(slotLevel) or 0
    if filterLevel == "60" then return lvl >= 58 end
    if filterLevel == "near" then
        if lvl <= 0 then return true end
        local meLvl = tonumber(myLevel) or (UnitLevel and tonumber(UnitLevel("player"))) or 60
        return math.abs(lvl - meLvl) <= 6
    end
    return true
end

-- Groups the live slots of the shown week into 15-minute runs with the same set of players.
-- Respects optional filterRole, filterCat, filterLevel, and groupTarget (5 / 10 / 20).
local function ComputeHeat(days, slots, cfg)
    local Q = ns.QUARTER
    local exclude = cfg.exclude
    local filterRole = cfg.filterRole or 0
    local filterCat = cfg.filterCat or 0
    local filterLevel = cfg.filterLevel or "all"
    local myLevel = cfg.myLevel or (UnitLevel and tonumber(UnitLevel("player"))) or 60
    local groupTarget = cfg.groupTarget or 5

    local segs, perDay = {}, {}
    for i = 1, #days do
        local d0 = days[i]
        local d1 = Theme.AddDays(d0, 1)
        local len = d1 - d0
        local nq = math.floor(len / Q)
        local quarters, authors, nAuthors = {}, {}, 0
        for _, r in pairs(slots) do
            if not r.deleted and r.startTs < d1 and r.endTs > d0 and r.author ~= exclude then
                local roleOk = (filterRole == 0) or ns.HasBit(r.roles, filterRole)
                local catOk = (filterCat == 0) or ns.HasBit(r.cats, filterCat)
                local lvlOk = Theme.MatchesLevelFilter(r.level, filterLevel, myLevel)
                if roleOk and catOk and lvlOk then
                    if not authors[r.author] then
                        authors[r.author] = true
                        nAuthors = nAuthors + 1
                    end
                    local s = math.max(r.startTs, d0)
                    local e = math.min(r.endTs, d1)
                    local q0 = math.floor((s - d0) / Q)
                    local q1 = math.min(nq - 1, math.ceil((e - d0) / Q) - 1)
                    for q = q0, q1 do
                        quarters[q] = quarters[q] or {}
                        table.insert(quarters[q], r)
                    end
                end
            end
        end
        perDay[i] = nAuthors

        local keys = {}
        for q, list in pairs(quarters) do keys[q] = GroupKey(list) end
        local q = 0
        while q < nq do
            local list = quarters[q]
            if list then
                local q2 = q
                while q2 + 1 < nq and keys[q2 + 1] == keys[q] do q2 = q2 + 1 end

                -- Distinct players and their combined role capabilities
                local who, n = {}, 0
                local roleCounts = { [ns.ROLE_TANK] = 0, [ns.ROLE_HEAL] = 0, [ns.ROLE_DPS] = 0 }
                for _, r in ipairs(list) do
                    local prev = who[r.author]
                    if not prev then
                        n = n + 1
                        who[r.author] = r.roles or 0
                    else
                        who[r.author] = bit.bor(prev, r.roles or 0)
                    end
                end
                local rolesList = {}
                for _, roles in pairs(who) do
                    rolesList[#rolesList + 1] = roles
                    for _, role in ipairs(ns.ROLES) do
                        if ns.HasBit(roles, role.bit) then roleCounts[role.bit] = roleCounts[role.bit] + 1 end
                    end
                end
                table.sort(list, function(a, b) return a.author < b.author end)

                segs[#segs + 1] = {
                    dayIndex = i,
                    startTs = d0 + q * Q,
                    endTs = d0 + (q2 + 1) * Q,
                    y0 = q * Q / len * CONTENT_H,
                    y1 = (q2 + 1) * Q / len * CONTENT_H,
                    n = n,
                    roleCounts = roleCounts,
                    target = groupTarget,
                    full = Theme.CanFormGroup(rolesList, groupTarget),
                    list = list,
                }
                q = q2 + 1
            else
                q = q + 1
            end
        end
    end
    return segs, perDay
end

-- Heat tint steps: 1 player, 2-3, 4-6, 7+. Few steps keep the column calm (no seam at
-- every arrival / departure); the exact count is in the tooltip and the day header.
local function HeatLevel(n)
    if n >= 7 then return 4 elseif n >= 4 then return 3 elseif n >= 2 then return 2 end
    return 1
end

-- Draws guild availability density per 15-min run, plus a teal-cyan outline where a full
-- group (5p / 10p / 20p) is possible. cfg:
--   exclude      optional author to skip
--   maxAlpha     heat tint ceiling
--   filterRole   optional role bitmask filter (0 = all)
--   filterCat    optional category bitmask filter (0 = all)
--   filterLevel  "all" | "near" | "60"
--   groupTarget  5 | 10 | 20 (default 5)
--   isNew(rec) -> true flashes the segment once
-- Returns per-day distinct player counts (header badges).
function Grid:RenderHeat(days, slots, cfg)
    Theme.ReleaseAll(self.heatPool)
    Theme.ReleaseAll(self.groupPool)
    local perDay = {}
    if not slots then return perDay end
    cfg = cfg or {}

    local fRole = cfg.filterRole or 0
    local fCat = cfg.filterCat or 0
    local fLvl = cfg.filterLevel or "all"
    local gTarget = cfg.groupTarget or 5
    local myLvl = (fLvl == "near") and ((UnitLevel and tonumber(UnitLevel("player"))) or 60) or 0
    local n, dn, sum, max = SlotsSignature(slots)
    local cache = self.heatCache
    if not (cache and cache.first == days[1] and cache.last == days[#days] and cache.exclude == cfg.exclude
        and cache.fRole == fRole and cache.fCat == fCat and cache.fLvl == fLvl
        and cache.myLvl == myLvl and cache.gTarget == gTarget
        and cache.n == n and cache.dn == dn and cache.sum == sum and cache.max == max) then
        local segs, counts = ComputeHeat(days, slots, {
            exclude = cfg.exclude, filterRole = fRole, filterCat = fCat,
            filterLevel = fLvl, myLevel = myLvl, groupTarget = gTarget,
        })
        cache = {
            first = days[1], last = days[#days], exclude = cfg.exclude,
            fRole = fRole, fCat = fCat, fLvl = fLvl, myLvl = myLvl, gTarget = gTarget,
            n = n, dn = dn, sum = sum, max = max, segs = segs, perDay = counts,
        }
        self.heatCache = cache
    end
    for i, v in ipairs(cache.perDay) do perDay[i] = v end

    for _, d in ipairs(cache.segs) do
        local fresh = false
        if cfg.isNew then
            for _, r in ipairs(d.list) do
                if cfg.isNew(r) then
                    fresh = true
                    break
                end
            end
        end
        local h = math.max(3, d.y1 - d.y0)
        local seg = Theme.Acquire(self.heatPool)
        seg.data = d
        seg.col = self.cols[d.dayIndex]
        seg.dayIndex = d.dayIndex
        seg.startTs = d.startTs
        seg.endTs = d.endTs
        seg:ClearAllPoints()
        seg:SetPoint("TOPLEFT", seg.col, "TOPLEFT", 1, -d.y0)
        seg:SetSize(DAY_W - 1, h)
        seg.tint:SetAlpha(1)
        local maxAlpha = cfg.maxAlpha or 0.22
        Theme.SetTexColor(seg.tint, C.GUILD_HEAT, maxAlpha * HeatLevel(d.n) / 4)
        if fresh then Theme.Flash(seg.flash, 0.45) end
    end

    -- Merge back-to-back "full group" runs of the same day into one outlined band.
    local band
    local bandLabel = string.format(L.PLAYERS_SHORT, gTarget) .. " " .. ns.RoleIconsInline(ns.ALL_ROLES, 10)
    local function FlushBand()
        if not band then return end
        local b = Theme.Acquire(self.groupPool)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", self.cols[band.dayIndex], "TOPLEFT", 1, -band.y0)
        local h = math.max(3, band.y1 - band.y0)
        b:SetSize(DAY_W - 1, h)
        b.icons:SetText(bandLabel)
        b.icons:SetShown(h >= 16)
        band = nil
    end
    for _, d in ipairs(cache.segs) do
        if d.full and band and band.dayIndex == d.dayIndex and math.abs(band.y1 - d.y0) < 0.5 then
            band.y1 = d.y1
        else
            FlushBand()
            if d.full then band = { dayIndex = d.dayIndex, y0 = d.y0, y1 = d.y1 } end
        end
    end
    FlushBand()
    return perDay
end
