-- ScheduleWoW v0.2: Access points in Blizzard UI (minimap button + Planner button).
-- Note: Direct tab hooking via /fstack is intentionally out of scope for v0.2.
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
end

function Integration:TryAttach()
    for _, n in ipairs(GROUP_FRAMES) do AttachTo(n) end
    for _, n in ipairs(GUILD_FRAMES) do AttachTo(n) end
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

    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture(ns.LOGO)
    icon:SetSize(20, 20)
    icon:SetPoint("TOPLEFT", 7, -5)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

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
    b:SetScript("OnClick", function() ns.UI:Toggle() end)
    b:SetScript("OnEnter", function(selfBtn)
        GameTooltip:SetOwner(selfBtn, "ANCHOR_LEFT")
        GameTooltip:AddLine(L.TITLE, 1, 0.82, 0)
        GameTooltip:AddLine(L.TOOLTIP_CLICK, 1, 1, 1)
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
