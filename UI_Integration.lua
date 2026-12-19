-- ScheduleWoW v0.7: Access points in Blizzard UI (circular masked minimap button with right-click
-- quick menu + Planner button with tooltip on Group Finder / Guild frames).
local _, ns = ...
local L = ns.L

local Integration = {}
ns.Integration = Integration

local GROUP_FRAMES = { "PVEFrame", "LFGParentFrame", "LFGListingFrame" }
local GUILD_FRAMES = { "CommunitiesFrame", "GuildFrame" }
local attached = {}

local function AttachTo(name)
    if attached[name] then return end
    local parent = _G[name]
    if type(parent) ~= "table" or not parent.GetObjectType then return end
    attached[name] = true

    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(120, 24)
    b:SetText(L.TAB)
    b:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", -6, 2)
    b:SetScript("OnClick", function() ns.UI:ShowNextTo(parent) end)
    b:SetScript("OnEnter", function(selfBtn)
        GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
        GameTooltip:AddLine(L.TITLE, 1, 0.82, 0)
        GameTooltip:AddLine(L.TOOLTIP_PLANNER_BTN, 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function Integration:TryAttach()
    for _, n in ipairs(GROUP_FRAMES) do AttachTo(n) end
    for _, n in ipairs(GUILD_FRAMES) do AttachTo(n) end
end

function Integration:OpenMinimapMenu(anchor)
    local Theme = ns.Theme
    if not (Theme and Theme.ContextMenu) then
        if ns.UI then ns.UI:Toggle() end
        return
    end
    local items = {
        { title = L.TITLE },
        { text = L.TAB_EVENTS, func = function()
            if ns.UI then
                ns.UI:Create()
                if not ns.UI.frame:IsShown() then ns.UI:Toggle() end
                ns.UI:SelectTab(2)
            end
        end },
        { text = L.TAB_DISPOS, func = function()
            if ns.UI then
                ns.UI:Create()
                if not ns.UI.frame:IsShown() then ns.UI:Toggle() end
                ns.UI:SelectTab(1)
            end
        end },
        { divider = true },
        { text = L.SYNC_NOW, func = function()
            ns.Feedback(L.SYNCING, "info")
            if ns.Comm then ns.Comm:Hello(true) end
        end },
        { text = (ns.Demo and ns.Demo:IsActive()) and L.HELP_DEMO_EXIT or L.HELP_DEMO, func = function()
            if ns.Demo then ns.Demo:Toggle() end
        end },
        { divider = true },
        { text = L.SHOW_MINIMAP, checkbox = true,
            checked = function() return not (ns.db and ns.db.minimap and ns.db.minimap.hide) end,
            func = function() Integration:ToggleMinimap() end },
    }
    if not Theme.ContextMenu(anchor, items) and ns.UI then
        ns.UI:Toggle()
    end
end

function Integration:SetMinimapShown(show)
    local db = ns.db and ns.db.minimap
    if not db then return end
    db.hide = not show
    if show then
        if not self.minimapButton then
            self:CreateMinimapButton()
        end
        if self.minimapButton then self.minimapButton:Show() end
        ns.Feedback(L.MINIMAP_SHOWN, "info")
    else
        if self.minimapButton then self.minimapButton:Hide() end
        ns.Feedback(L.MINIMAP_HIDDEN, "info")
    end
end

function Integration:ToggleMinimap()
    local db = ns.db and ns.db.minimap
    if not db then return end
    self:SetMinimapShown(db.hide == true)
end

function Integration:CreateMinimapButton()
    local db = ns.db and ns.db.minimap
    if not db or db.hide or not Minimap or self.minimapButton then return end

    local b = CreateFrame("Button", "ScheduleWoWMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ns.LOGO)
    icon:SetSize(22, 22)
    icon:SetPoint("TOPLEFT", 5, -5)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    b:SetScript("OnMouseDown", function() icon:SetPoint("TOPLEFT", 6, -6) end)
    b:SetScript("OnMouseUp", function() icon:SetPoint("TOPLEFT", 5, -5) end)

    local atan2 = math.atan2 or math.atan
    local function Place()
        local a = math.rad(db.angle or 200)
        local r = (Minimap:GetWidth() / 2) + 5
        b:ClearAllPoints()
        b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
    end

    b:SetScript("OnDragStart", function(selfBtn)
        selfBtn:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local s = Minimap:GetEffectiveScale()
            db.angle = math.deg(atan2(cy / s - my, cx / s - mx))
            Place()
        end)
    end)
    b:SetScript("OnDragStop", function(selfBtn) selfBtn:SetScript("OnUpdate", nil) end)
    b:SetScript("OnClick", function(selfBtn, button)
        if button == "RightButton" then
            Integration:OpenMinimapMenu(selfBtn)
        elseif ns.UI then
            ns.UI:Toggle()
        end
    end)
    b:SetScript("OnEnter", function(selfBtn)
        GameTooltip:SetOwner(selfBtn, "ANCHOR_LEFT")
        GameTooltip:AddLine(L.TITLE, 1, 0.82, 0)
        GameTooltip:AddLine(L.TOOLTIP_CLICK, 1, 1, 1)
        GameTooltip:AddLine(L.TOOLTIP_RIGHT_CLICK, 0.9, 0.9, 0.9)
        GameTooltip:AddLine(L.TOOLTIP_DRAG, 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    Place()
    self.minimapButton = b
end

function Integration:Init()
    self:CreateMinimapButton()
    self:TryAttach()
end
