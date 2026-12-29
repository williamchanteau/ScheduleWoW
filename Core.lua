-- ScheduleWoW v0.7: Core data model, v0.1->v0.2 migration, CRUD, conditional merge,
-- automatic pruning, player metadata, class colors, online tracking, sharing, and safe group invites.
local ADDON, ns = ...
local L = ns.L

ns.VERSION = "1.2.0"
ns.SCHEMA_VERSION = 2
ns.PREFIX = "SchedWoW" -- Addon message prefix (max 16 chars)
ns.LOGO = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Logo" -- 128x128 circular TGA crest (portrait, minimap, addon list)

-- Activity categories bitmask
ns.CAT_EXP = 1
ns.CAT_DUNGEONS = 2
ns.CAT_RAIDS = 4
ns.ALL_CATS = 7
ns.CATS = {
    { bit = ns.CAT_EXP,      label = "EXP",      short = "EXP_SHORT" },
    { bit = ns.CAT_DUNGEONS, label = "DUNGEONS", short = "DUNGEONS_SHORT" },
    { bit = ns.CAT_RAIDS,    label = "RAIDS",    short = "RAIDS_SHORT" },
}

-- Roles bitmask
ns.ROLE_TANK = 1
ns.ROLE_HEAL = 2
ns.ROLE_DPS  = 4
ns.ALL_ROLES = 7
ns.ROLES = {
    {
        bit = ns.ROLE_TANK, key = "TANK", label = "ROLE_TANK", short = "ROLE_TANK_SHORT",
        atlas = "roleicon-tiny-tank",
        texCoords = { 0, 19 / 64, 22 / 64, 41 / 64 },
        inlineCoords = "0:19:22:41",
    },
    {
        bit = ns.ROLE_HEAL, key = "HEAL", label = "ROLE_HEAL", short = "ROLE_HEAL_SHORT",
        atlas = "roleicon-tiny-healer",
        texCoords = { 20 / 64, 39 / 64, 1 / 64, 20 / 64 },
        inlineCoords = "20:39:1:20",
    },
    {
        bit = ns.ROLE_DPS, key = "DPS", label = "ROLE_DPS", short = "ROLE_DPS_SHORT",
        atlas = "roleicon-tiny-dps",
        texCoords = { 20 / 64, 39 / 64, 22 / 64, 41 / 64 },
        inlineCoords = "20:39:22:41",
    },
}

ns.ROLE_TEXTURE = "Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES"

-- Timing & validation limits
ns.QUARTER = 15 * 60
ns.MAX_AHEAD = 30 * 86400
ns.MAX_LEN = 48 * 3600
ns.MAX_EVENT_LEN = 24 * 3600
ns.KEEP_AFTER_END = 3600

-- DST-safe wall-clock helpers: `dayTs + minutes * 60` is off by an hour on the two
-- daylight-saving days, so UI code converts through the calendar table instead.
-- ns.WallClock: timestamp of `minutes` wall-clock minutes after local midnight of dayTs's date
-- (values >= 1440 roll over to the next date).
function ns.WallClock(dayTs, minutes)
    local t = date("*t", dayTs)
    t.hour, t.min, t.sec, t.isdst = 0, math.floor(minutes or 0), 0, nil
    return time(t)
end

-- ns.MinuteOfDay: wall-clock minutes from local midnight of dayTs's date to ts (may be < 0 or >= 1440).
function ns.MinuteOfDay(ts, dayTs)
    local t = date("*t", ts)
    local base = date("*t", dayTs)
    base.hour, base.min, base.sec, base.isdst = 0, 0, 0, nil
    local d0 = time(base)
    local mid = date("*t", ts)
    mid.hour, mid.min, mid.sec, mid.isdst = 0, 0, 0, nil
    local days = math.floor((time(mid) - d0) / 86400 + 0.5)
    return days * 1440 + t.hour * 60 + t.min + ((t.sec or 0) >= 30 and 1 or 0)
end
-- Relayed (third-party) records may not claim a rev further ahead of server time than this:
-- without a cap, one forged far-future rev would beat every later edit by the real owner.
ns.MAX_RELAY_REV_SKEW = 300
-- Storage quotas per author (live records + tombstones, until pruned): a guildmate cannot fill
-- everyone's SavedVariables. Far above normal use (slots only exist up to 30 days ahead).
ns.MAX_SLOTS_PER_AUTHOR = 300
ns.MAX_EVENTS_PER_AUTHOR = 60
ns.MAX_RSVPS_PER_PLAYER = 200
ns.MAX_OWNER_LEN = 64
ns.MAX_GUILD_AUTHORS = 1000 -- relayed records only (WoW guilds cap at 1000 members)
ns.MAX_CUSTOM_TEXT = 40
ns.MAX_TITLE_LEN = 40
ns.MAX_NOTE_LEN = 100
-- Instances one event can offer ("Thanes or Ruins, depending on who comes").
ns.MAX_EVENT_INSTANCES = 4
-- Maximum players an organizer can mark as confirmed on a single event (40-player raid + buffer).
ns.MAX_EVENT_ACCEPTED = 50

local VALID_RSVP_STATUS = { yes = true, maybe = true, no = true }

ns.VALID_CLASSES = {
    WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true,
    PRIEST = true, DEATHKNIGHT = true, SHAMAN = true, MAGE = true,
    WARLOCK = true, MONK = true, DRUID = true, DEMONHUNTER = true, EVOKER = true,
}

-- Playable WoW: Forever classes in display order, with stable bit positions for wire encoding.
ns.CLASSES = {
    { token = "WARRIOR", bit = 1,   label = "CLASS_WARRIOR" },
    { token = "PALADIN", bit = 2,   label = "CLASS_PALADIN", faction = "Alliance" },
    { token = "HUNTER",  bit = 4,   label = "CLASS_HUNTER" },
    { token = "ROGUE",   bit = 8,   label = "CLASS_ROGUE" },
    { token = "PRIEST",  bit = 16,  label = "CLASS_PRIEST" },
    { token = "SHAMAN",  bit = 32,  label = "CLASS_SHAMAN",  faction = "Horde" },
    { token = "MAGE",    bit = 64,  label = "CLASS_MAGE" },
    { token = "WARLOCK", bit = 128, label = "CLASS_WARLOCK" },
    { token = "DRUID",   bit = 256, label = "CLASS_DRUID" },
}
ns.ALL_WANTED_CLASSES = 511
ns.CLASS_BIT = {}
ns.CLASS_INFO = {}
for _, info in ipairs(ns.CLASSES) do
    ns.CLASS_BIT[info.token] = info.bit
    ns.CLASS_INFO[info.token] = info
end

function ns.GetFactionClasses(extraMask)
    local faction = UnitFactionGroup and UnitFactionGroup("player") or nil
    local out = {}
    for _, info in ipairs(ns.CLASSES) do
        local keep = (not info.faction) or (not faction) or (info.faction == faction)
            or (extraMask and ns.HasBit(extraMask, info.bit))
        if keep then out[#out + 1] = info end
    end
    return out
end

function ns.GetClassLabel(token)
    local norm = ns.NormalizeClassToken(token)
    local info = ns.CLASS_INFO[norm]
    if info and L[info.label] then return L[info.label] end
    return norm ~= "" and norm or ""
end

function ns.NormalizeWantedClasses(mask)
    if not ns.IsFiniteInt(mask) or mask <= 0 then return 0 end
    return bit.band(mask, ns.ALL_WANTED_CLASSES)
end

function ns.NormalizeAccepted(list)
    local out, seen = {}, {}
    if type(list) ~= "table" then return out end
    for _, name in ipairs(list) do
        local norm = ns.Normalize(name)
        if norm and ns.ValidOwnerName(norm) and not seen[norm] then
            seen[norm] = true
            out[#out + 1] = norm
            if #out >= ns.MAX_EVENT_ACCEPTED then break end
        end
    end
    table.sort(out)
    return out
end

function ns.IsEventAccepted(ev, playerName)
    if not ev or not ev.accepted or not playerName then return false end
    for _, name in ipairs(ev.accepted) do
        if name == playerName then return true end
    end
    return false
end

-- How a class fits an event's wanted classes: "ok" (wanted), "other" (not among wanted),
-- or nil when the event accepts any class or the player's class is unknown.
function ns.GetEventClassFit(ev, classToken)
    local mask = ev and ns.NormalizeWantedClasses(ev.wantedClasses) or 0
    if mask == 0 then return nil end
    local tok = ns.NormalizeClassToken(classToken)
    if tok == "" then return nil end
    local b = ns.CLASS_BIT[tok]
    if b and ns.HasBit(mask, b) then return "ok" end
    return "other"
end

function ns.FormatWantedClasses(mask, colored)
    mask = ns.NormalizeWantedClasses(mask)
    if mask == 0 then return nil end
    local parts = {}
    for _, info in ipairs(ns.CLASSES) do
        if ns.HasBit(mask, info.bit) then
            local name = L[info.label] or info.token
            if colored then
                parts[#parts + 1] = "|cff" .. ns.GetClassColorHex(info.token) .. name .. "|r"
            else
                parts[#parts + 1] = name
            end
        end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end

function ns.NormalizeClassToken(tok)
    if type(tok) ~= "string" or tok == "" then return "" end
    local u = tok:upper()
    return ns.VALID_CLASSES[u] and u or ""
end

function ns.IsFiniteInt(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge and v == math.floor(v)
end

function ns.ValidOwnerName(name)
    if type(name) ~= "string" or name == "" or #name > ns.MAX_OWNER_LEN then return false end
    if name:find("[|~^=%z\1-\31\127]") then return false end
    return true
end

local FALLBACK_CLASS_COLORS = {
    WARRIOR     = { 0.78, 0.61, 0.43 },
    PALADIN     = { 0.96, 0.55, 0.73 },
    HUNTER      = { 0.67, 0.83, 0.45 },
    ROGUE       = { 1.00, 0.96, 0.41 },
    PRIEST      = { 1.00, 1.00, 1.00 },
    DEATHKNIGHT = { 0.77, 0.12, 0.23 },
    SHAMAN      = { 0.00, 0.44, 0.87 },
    MAGE        = { 0.25, 0.78, 0.92 },
    WARLOCK     = { 0.53, 0.53, 0.93 },
    MONK        = { 0.00, 1.00, 0.59 },
    DRUID       = { 1.00, 0.49, 0.04 },
    DEMONHUNTER = { 0.64, 0.19, 0.79 },
    EVOKER      = { 0.20, 0.58, 0.50 },
}

local interface = GetBuildInfo and select(4, GetBuildInfo()) or 16001
ns.IS_FOREVER = interface >= 16000 and interface < 20000

---------------------------------------------------------------------------
-- Utilities
---------------------------------------------------------------------------
function ns.Print(msg)
    print("|cffd4a74aScheduleWoW|r : " .. tostring(msg))
end

-- Prints to chat and also pops an in-window toast when the planner is open (so messages are not hidden behind it).
function ns.Feedback(msg, kind)
    ns.Print(msg)
    if ns.UI and ns.UI.toast and ns.UI.frame and ns.UI.frame:IsShown() then
        ns.UI.toast:ShowMessage(msg, kind or "info")
    end
end

-- Sync diagnostics (/sw debug): off by default, kept across /reload so login traffic is visible.
function ns.IsDebug()
    return ns.db ~= nil and ns.db.debug == true
end

function ns.Debug(fmt, ...)
    if not ns.IsDebug() then return end
    local ok, text = pcall(string.format, fmt, ...)
    print("|cff8a8a8aSW debug|r " .. (ok and text or tostring(fmt)))
end

function ns.HasBit(mask, b)
    if not mask or not b then return false end
    return bit.band(mask, b) ~= 0
end

function ns.CountBits(mask)
    local n = 0
    if ns.HasBit(mask, 1) then n = n + 1 end
    if ns.HasBit(mask, 2) then n = n + 1 end
    if ns.HasBit(mask, 4) then n = n + 1 end
    return n
end

function ns.PrimaryRoleBit(rolesMask)
    if ns.HasBit(rolesMask, ns.ROLE_TANK) then return ns.ROLE_TANK end
    if ns.HasBit(rolesMask, ns.ROLE_HEAL) then return ns.ROLE_HEAL end
    if ns.HasBit(rolesMask, ns.ROLE_DPS)  then return ns.ROLE_DPS end
    return 0
end

-- UTF-8 safe truncation to maxChars codepoints (drops incomplete trailing multibyte bytes).
function ns.TruncateUTF8(str, maxChars)
    if type(str) ~= "string" then return "" end
    if not maxChars or maxChars <= 0 then return "" end
    local i, len, chars = 1, #str, 0
    while i <= len do
        if chars >= maxChars then
            return str:sub(1, i - 1)
        end
        local b = str:byte(i)
        local step
        if b < 128 then
            step = 1
        elseif b < 192 then
            return str:sub(1, i - 1) -- stray continuation byte
        elseif b < 224 then
            step = 2
        elseif b < 240 then
            step = 3
        else
            step = 4
        end
        if i + step - 1 > len then
            return str:sub(1, i - 1)
        end
        i = i + step
        chars = chars + 1
    end
    return str
end

function ns.SanitizeText(str, maxChars)
    if type(str) ~= "string" then return "" end
    local s = str:gsub("[\r\n\t]+", " ")
    s = s:gsub("[%z\1-\31\127]", "")
    -- Neutralize WoW escape sequences (|T textures, |H links, |c colors...) coming from
    -- peers. EditBoxes return a typed pipe as "||", so collapse any run of pipes first.
    s = s:gsub("|+", "/")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if maxChars then
        s = ns.TruncateUTF8(s, maxChars)
    end
    return s
end

function ns.CatsText(mask, short)
    local parts = {}
    for _, c in ipairs(ns.CATS) do
        if ns.HasBit(mask, c.bit) then
            parts[#parts + 1] = L[short and c.short or c.label]
        end
    end
    return table.concat(parts, ", ")
end

function ns.RolesText(mask, short)
    local parts = {}
    for _, role in ipairs(ns.ROLES) do
        if ns.HasBit(mask, role.bit) then
            parts[#parts + 1] = L[short and role.short or role.label]
        end
    end
    return table.concat(parts, "/")
end

-- Uses Blizzard atlas when available, with safe fallback to LFG role texture sheet.
local atlasChecked, hasRoleAtlas = false, false
function ns.HasRoleAtlas()
    if not atlasChecked then
        atlasChecked = true
        if C_Texture and C_Texture.GetAtlasInfo then
            hasRoleAtlas = C_Texture.GetAtlasInfo("roleicon-tiny-tank") ~= nil
        else
            hasRoleAtlas = false
        end
    end
    return hasRoleAtlas
end

function ns.ApplyRoleTexture(tex, roleBit)
    local info
    for _, r in ipairs(ns.ROLES) do
        if r.bit == roleBit then info = r break end
    end
    if not info then return end
    if ns.HasRoleAtlas() and tex.SetAtlas then
        tex:SetAtlas(info.atlas, false)
    else
        tex:SetTexture(ns.ROLE_TEXTURE)
        local c = info.texCoords
        tex:SetTexCoord(c[1], c[2], c[3], c[4])
    end
end

function ns.RoleIconsInline(rolesMask, size)
    size = size or 14
    local parts = {}
    local useAtlas = ns.HasRoleAtlas()
    for _, r in ipairs(ns.ROLES) do
        if ns.HasBit(rolesMask, r.bit) then
            if useAtlas then
                parts[#parts + 1] = string.format("|A:%s:%d:%d|a", r.atlas, size, size)
            else
                parts[#parts + 1] = string.format("|T%s:%d:%d:0:0:64:64:%s|t", ns.ROLE_TEXTURE, size, size, r.inlineCoords)
            end
        end
    end
    return table.concat(parts, " ")
end

-- Auto-captured player metadata (class token & level)
function ns.GetPlayerMeta()
    local classToken = ""
    if UnitClass then
        local _, token = UnitClass("player")
        if type(token) == "string" then classToken = token:upper() end
    end
    local level = (UnitLevel and tonumber(UnitLevel("player"))) or 0
    if level < 0 then level = 0 end
    return classToken, level
end

function ns.GetClassColorRGB(classToken)
    if type(classToken) == "string" and classToken ~= "" then
        local token = classToken:upper()
        if C_ClassColor and C_ClassColor.GetClassColor then
            local c = C_ClassColor.GetClassColor(token)
            if c then return c.r, c.g, c.b end
        end
        if RAID_CLASS_COLORS and RAID_CLASS_COLORS[token] then
            local c = RAID_CLASS_COLORS[token]
            return c.r, c.g, c.b
        end
        local fb = FALLBACK_CLASS_COLORS[token]
        if fb then return fb[1], fb[2], fb[3] end
    end
    return 0.90, 0.90, 0.90
end

function ns.GetClassColorHex(classToken)
    local r, g, b = ns.GetClassColorRGB(classToken)
    return string.format("%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- levelTag / levelHex: optional replacement for the "[17]" prefix text and its color.
function ns.FormatPlayerName(name, classToken, level, levelTag, levelHex)
    local hex = ns.GetClassColorHex(classToken)
    local colored = "|cff" .. hex .. tostring(name or "?") .. "|r"
    if level and level > 0 then
        return "|cff" .. (levelHex or "c7b88a") .. "[" .. (levelTag or tostring(level)) .. "]|r " .. colored
    end
    return colored
end

-- Character names:
-- Forever (Interface 16001): "First Last" without realm suffix (whispers with realm fail).
-- Retail/other clients: preserve "Name-Realm".
function ns.Normalize(name)
    if not name or name == "" then return nil end
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if ns.IS_FOREVER then
        if realm and realm ~= "" then
            local suffix = "-" .. realm
            if name:sub(-#suffix) == suffix then
                name = name:sub(1, -#suffix - 1)
            end
        end
        return name
    end
    if not name:find("-", 1, true) and realm and realm ~= "" then
        name = name .. "-" .. realm
    end
    return name
end

function ns.ParseOwnedId(id)
    if type(id) ~= "string" then return nil, nil end
    local author, num = id:match("^(.+)@(%d+)$")
    if not author or author == "" then return nil, nil end
    return author, tonumber(num)
end

function ns.ParseRSVPId(id)
    if type(id) ~= "string" then return nil, nil end
    local eventId, player = id:match("^([^|]+)|([^|]+)$")
    if not eventId or not player or eventId == "" or player == "" then return nil, nil end
    return eventId, player
end

-- An event stores its first instance in `instanceId` (the only one older versions know) and the
-- other choices in `extraInstances`. Returns a clean extras list: known ids of the same type as
-- the primary, no duplicates, primary excluded, order kept, capped to MAX_EVENT_INSTANCES - 1.
function ns.NormalizeExtraInstances(primary, extras)
    local out = {}
    local first = ns.Instances:Get(primary)
    if not first or type(extras) ~= "table" then return out end
    local seen = { [primary] = true }
    for _, id in ipairs(extras) do
        local inst = type(id) == "string" and ns.Instances:Get(id)
        if inst and inst.type == first.type and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
            if #out >= ns.MAX_EVENT_INSTANCES - 1 then break end
        end
    end
    return out
end

-- Every instance offered by the event, primary first (empty for a custom event).
function ns.GetEventInstances(ev)
    local list = {}
    if not ev or not ev.instanceId or ev.instanceId == "" then return list end
    list[1] = ev.instanceId
    for _, id in ipairs(ev.extraInstances or {}) do
        list[#list + 1] = id
    end
    return list
end

-- Splits an ordered instance list into (primary, extras); "" and {} when empty or invalid.
local function SplitInstanceList(ids)
    if type(ids) ~= "table" then return "", {} end
    for i, id in ipairs(ids) do
        if type(id) == "string" and ns.Instances:IsValidId(id) then
            local rest = {}
            for j = i + 1, #ids do rest[#rest + 1] = ids[j] end
            return id, ns.NormalizeExtraInstances(id, rest)
        end
    end
    return "", {}
end

-- Generic "any raid" / "any dungeon" events carry no instance and a canonical English title, so
-- v0.4-v0.6 peers see a plain custom event while v0.7+ shows it in each player's language.
ns.GENERIC_EVENT_TITLES = { raid = "Raid", dungeon = "Dungeon" }
local GENERIC_KIND_BY_TITLE = { raid = "raid", dungeon = "dungeon", donjon = "dungeon" }

function ns.GetGenericEventKind(ev)
    if not ev or (ev.instanceId and ev.instanceId ~= "") then return nil end
    local t = type(ev.title) == "string" and ev.title:lower() or ""
    return GENERIC_KIND_BY_TITLE[t]
end

local function GenericEventLabel(kind)
    if kind == "raid" then return L.EVENT_TYPE_RAID end
    if kind == "dungeon" then return L.EVENT_TYPE_DUNGEON end
    return nil
end

function ns.GetEventTitle(ev)
    if not ev then return "" end
    if ev.instanceId and ev.instanceId ~= "" then
        local names = {}
        for i, id in ipairs(ns.GetEventInstances(ev)) do
            names[i] = ns.Instances:GetName(id)
        end
        return table.concat(names, " / ")
    end
    return GenericEventLabel(ns.GetGenericEventKind(ev)) or ev.title or ""
end

function ns.GetEventShortTitle(ev)
    if not ev then return "" end
    if ev.instanceId and ev.instanceId ~= "" then
        local names = {}
        for i, id in ipairs(ns.GetEventInstances(ev)) do
            names[i] = ns.Instances:GetShortName(id)
        end
        return table.concat(names, "/")
    end
    return GenericEventLabel(ns.GetGenericEventKind(ev)) or ev.title or ""
end

-- Largest target group size among the event's instances, or nil for custom events.
function ns.GetEventMaxSize(ev)
    if not ev then return nil end
    local size
    for _, id in ipairs(ns.GetEventInstances(ev)) do
        local inst = ns.Instances:Get(id)
        if inst and (not size or inst.size > size) then size = inst.size end
    end
    if not size and ns.GetGenericEventKind(ev) == "dungeon" then size = 5 end
    return size
end

-- Level range of the event's instances ("15-22", "13-18 / 58-60"), or nil when it has none
-- (custom event, "any dungeon").
function ns.GetEventLevelText(ev)
    local parts = {}
    for i, r in ipairs(ns.Instances:GetLevelRanges(ns.GetEventInstances(ev))) do
        parts[i] = ns.Instances:GetLevelText(r)
    end
    if #parts == 0 then return nil end
    return table.concat(parts, " / ")
end

-- How a level fits a list of instances: "ok" (at least one matches), "low" (below all of them) or
-- "high" (above at least one, none matches). nil when the level or the range is unknown.
-- Also returns the lowest level required.
function ns.GetLevelFit(instanceIds, level)
    local ranges = ns.Instances:GetLevelRanges(instanceIds)
    level = tonumber(level) or 0
    if #ranges == 0 or level <= 0 then return nil end
    local need = ranges[1].minLevel
    if level < need then return "low", need end
    for _, r in ipairs(ranges) do
        if level >= r.minLevel and level <= r.maxLevel then return "ok", need end
    end
    return "high", need
end

function ns.GetEventLevelFit(ev, level)
    return ns.GetLevelFit(ns.GetEventInstances(ev), level)
end

-- Event title followed by its level range, for texts read outside the addon.
local function TitleWithLevel(ev)
    local range = ns.GetEventLevelText(ev)
    return ns.GetEventTitle(ev) .. (range and (" " .. string.format(L.EVENT_LEVEL_TAG, range)) or "")
end

-- Chat messages are capped in BYTES (255), not characters: cut on a UTF-8 boundary.
local ANNOUNCE_MAX_BYTES = 245
local function TruncateBytesUTF8(str, maxBytes)
    if #str <= maxBytes then return str end
    local cut = maxBytes
    while cut > 0 do
        local b = str:byte(cut + 1)
        if not b or b < 128 or b >= 192 then break end -- next byte starts a codepoint
        cut = cut - 1
    end
    return str:sub(1, cut)
end
ns.TruncateBytesUTF8 = TruncateBytesUTF8

-- Plain-text 1-line announcement for guild chat (/g).
function ns.FormatGuildAnnouncement(ev, roster)
    if not ev then return "" end
    roster = roster or ns:GetEventRoster(ev.id)
    local title = TitleWithLevel(ev)
    local when
    if ns.Theme and ns.Theme.LongDate and ns.Theme.HM then
        when = ns.Theme.LongDate(ev.startTs) .. " " .. ns.Theme.HM(ev.startTs) .. "-" .. ns.Theme.HM(ev.endTs)
    else
        when = date("%Y-%m-%d %H:%M", ev.startTs)
    end
    local size = ns.GetEventMaxSize(ev)
    local activeCount = #roster.confirmed
    local countPart = size and string.format("%d/%d", activeCount, size) or tostring(activeCount)
    local rolesPart = string.format("%d%s %d%s %d%s",
        roster.roleCounts[ns.ROLE_TANK] or 0, L.ROLE_TANK_SHORT,
        roster.roleCounts[ns.ROLE_HEAL] or 0, L.ROLE_HEAL_SHORT,
        roster.roleCounts[ns.ROLE_DPS] or 0, L.ROLE_DPS_SHORT)
    local line = string.format("[ScheduleWoW] %s - %s (%s: %s) - %s", title, when, countPart, rolesPart, L.ANNOUNCE_HINT)
    local wantedText = ns.FormatWantedClasses(ev.wantedClasses, false)
    if wantedText then
        local extra = " - " .. string.format(L.ANNOUNCE_CLASSES, wantedText)
        if #line + #extra <= ANNOUNCE_MAX_BYTES then line = line .. extra end
    end
    if ev.note and ev.note ~= "" then
        local extra = " - " .. ev.note -- never "|": SendChatMessage refuses it as an escape code
        if #line + #extra <= ANNOUNCE_MAX_BYTES then line = line .. extra end
    end
    return TruncateBytesUTF8(line, ANNOUNCE_MAX_BYTES)
end

-- Peer-provided text pasted into Discord must never ping (@everyone, @here, <@&role>):
-- a zero-width space after "@" keeps it readable but inert.
local function NoDiscordMentions(str)
    return (str:gsub("@", "@\226\128\139"))
end

-- Markdown block for Discord using native Discord Unix timestamps (<t:ts:F> / <t:ts:R>).
function ns.FormatDiscordExport(ev, roster)
    if not ev then return "" end
    roster = roster or ns:GetEventRoster(ev.id)
    local title = NoDiscordMentions(TitleWithLevel(ev))
    local size = ns.GetEventMaxSize(ev)
    local activeCount = #roster.confirmed
    local head = size and string.format("**%s** (%d/%d)", title, activeCount, size) or string.format("**%s** (%d)", title, activeCount)
    local lines = {
        head,
        string.format("<t:%d:F> - <t:%d:t> (<t:%d:R>)", ev.startTs, ev.endTs, ev.startTs),
    }
    local wantedText = ns.FormatWantedClasses(ev.wantedClasses, false)
    if wantedText then
        lines[#lines + 1] = string.format(L.DISCORD_WANTED_CLASSES, wantedText)
    end
    if ev.note and ev.note ~= "" then
        lines[#lines + 1] = "> " .. NoDiscordMentions(ev.note)
    end
    local function JoinPlayers(list)
        local names = {}
        for _, rv in ipairs(list) do
            local tag = ns.CountBits(rv.roles) > 1 and " [Flex]" or ""
            names[#names + 1] = rv.player .. tag
        end
        return table.concat(names, ", ")
    end
    for _, roleInfo in ipairs(ns.ROLES) do
        local list = roster.byRole[roleInfo.bit]
        if #list > 0 then
            lines[#lines + 1] = string.format("- **%s (%d):** %s", L[roleInfo.label], #list, JoinPlayers(list))
        end
    end
    if ev.approval and #roster.pending > 0 then
        lines[#lines + 1] = string.format("- **%s (%d):** %s", L.STATUS_PENDING, #roster.pending, JoinPlayers(roster.pending))
    end
    if #roster.maybe > 0 then
        lines[#lines + 1] = string.format("- **%s (%d):** %s", L.STATUS_MAYBE, #roster.maybe, JoinPlayers(roster.maybe))
    end
    lines[#lines + 1] = "_ScheduleWoW (/sw)_"
    return table.concat(lines, "\n")
end

-- Anti double-click / anti-spam: at most one guild announcement every few seconds.
local ANNOUNCE_COOLDOWN = 10
local lastAnnounceAt

function ns.AnnounceEventInGuild(eventId)
    if ns.demoStore then
        ns.Feedback(L.DEMO_BLOCKED, "error")
        return false
    end
    if not (IsInGuild and IsInGuild()) then
        ns.Feedback(L.NOT_IN_GUILD, "error")
        return false
    end
    local events = ns:Events()
    local ev = events and events[eventId]
    if not ev or ev.deleted then return false end
    local now = GetTime and GetTime() or 0
    if lastAnnounceAt and now - lastAnnounceAt < ANNOUNCE_COOLDOWN then
        ns.Feedback(L.ANNOUNCE_COOLDOWN, "error")
        return false
    end
    local msg = ns.FormatGuildAnnouncement(ev)
    if msg == "" then return false end
    if SendChatMessage then
        lastAnnounceAt = now
        SendChatMessage(msg, "GUILD")
        ns.Feedback(L.ANNOUNCE_SENT, "success")
        return true
    end
    return false
end

---------------------------------------------------------------------------
-- SavedVariables & v0.1 -> v0.2 Migration
---------------------------------------------------------------------------
local function MigrateSlotV1(key, r)
    if type(r) ~= "table" then return nil, nil end
    local author = r.author
    local cid = r.cid
    if not author or author == "" then
        author, cid = ns.ParseOwnedId(r.id or key)
    end
    if not author or author == "" then return nil, nil end
    local rev = tonumber(r.rev) or 1
    cid = tonumber(cid) or rev
    local id = r.id or (author .. "@" .. cid)
    local startTs = tonumber(r.startTs or r.s)
    local endTs = tonumber(r.endTs or r.e)
    if not startTs or not endTs or endTs <= startTs then return nil, nil end
    local cats = tonumber(r.cats or r.mask) or ns.ALL_CATS
    local roles = tonumber(r.roles) or 0
    local migrated = {
        id = id,
        author = author,
        class = ns.NormalizeClassToken(r.class),
        level = tonumber(r.level) or 0,
        startTs = startTs,
        endTs = endTs,
        roles = roles,
        cats = cats,
        instances = ns.Instances:NormalizeList(r.instances),
        customText = ns.SanitizeText(r.customText, ns.MAX_CUSTOM_TEXT),
        rev = rev,
        deleted = (r.deleted or r.del) and true or false,
        updatedAt = tonumber(r.updatedAt) or rev,
    }
    return id, migrated
end

function ns:InitDB()
    ScheduleWoWDB = ScheduleWoWDB or {}
    local db = ScheduleWoWDB
    db.guilds = db.guilds or {}
    db.lastRev = tonumber(db.lastRev) or 0
    db.minimap = db.minimap or { angle = 200, hide = false }
    if db.locale ~= "enUS" and db.locale ~= "frFR" then db.locale = nil end
    if db.locale and ns.SetLocale then ns.SetLocale(db.locale) end

    local ver = tonumber(db.schemaVersion) or 1
    if ver < ns.SCHEMA_VERSION then
        db.lastCats = tonumber(db.lastCats or db.lastMask) or ns.ALL_CATS
        db.lastRoles = tonumber(db.lastRoles) or ns.ROLE_DPS
        db.lastMask = nil

        for _, g in pairs(db.guilds) do
            if type(g) == "table" then
                local newSlots = {}
                if type(g.slots) == "table" then
                    for k, r in pairs(g.slots) do
                        local id, migrated = MigrateSlotV1(k, r)
                        if id and migrated then
                            local existing = newSlots[id]
                            if not existing or migrated.rev > existing.rev then
                                newSlots[id] = migrated
                            end
                        end
                    end
                end
                g.slots = newSlots
                g.events = type(g.events) == "table" and g.events or {}
                g.rsvps = type(g.rsvps) == "table" and g.rsvps or {}
            end
        end
        db.schemaVersion = ns.SCHEMA_VERSION
    else
        db.lastCats = tonumber(db.lastCats) or ns.ALL_CATS
        db.lastRoles = tonumber(db.lastRoles) or ns.ROLE_DPS
        for _, g in pairs(db.guilds) do
            if type(g) == "table" then
                g.slots = type(g.slots) == "table" and g.slots or {}
                g.events = type(g.events) == "table" and g.events or {}
                g.rsvps = type(g.rsvps) == "table" and g.rsvps or {}
            end
        end
    end

    self.db = db
end

function ns:LegacyGuildKey()
    local fallback = self.demoStore and ns.DEMO_GUILD_KEY or nil
    if not IsInGuild or not IsInGuild() then return fallback end
    local guildName = GetGuildInfo and GetGuildInfo("player")
    if not guildName or guildName == "" then return fallback end
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "?"
    return guildName .. "|" .. faction
end

function ns:GuildKey()
    -- /sw demo works without a guild: the sample store stands in for one.
    local base = self:LegacyGuildKey()
    if not base or base == ns.DEMO_GUILD_KEY then return base end
    -- Guild home realm (4th return, nil when it is the player's own realm): alts from connected
    -- realms in the same guild share one store. Normalized like GetNormalizedRealmName.
    local guildRealm = GetGuildInfo and select(4, GetGuildInfo("player"))
    local realm
    if type(guildRealm) == "string" and guildRealm ~= "" then
        realm = guildRealm:gsub("[%s%-]", "")
    else
        realm = GetNormalizedRealmName and GetNormalizedRealmName()
    end
    if realm and realm ~= "" then
        return base .. "|" .. realm
    end
    return base
end

-- Seamlessly migrates v0.6 "Guild|Faction" store & relayTrust keys to "Guild|Faction|Realm".
local function MigrateGuildKey(self, key)
    if not self.db or not key or key == ns.DEMO_GUILD_KEY then return end
    local legacy = self:LegacyGuildKey()
    if not legacy or legacy == key then return end
    if not self.db.guilds[key] and type(self.db.guilds[legacy]) == "table" then
        self.db.guilds[key] = self.db.guilds[legacy]
        self.db.guilds[legacy] = nil
    end
    if self.db.relayTrust and not self.db.relayTrust[key] and self.db.relayTrust[legacy] then
        self.db.relayTrust[key] = self.db.relayTrust[legacy]
        self.db.relayTrust[legacy] = nil
    end
end

function ns:GuildStore()
    if self.demoStore then return self.demoStore end -- /sw demo: in-memory sample guild (Demo.lua)
    if not self.db then return nil end
    local key = self:GuildKey()
    if not key then return nil end
    MigrateGuildKey(self, key)
    local g = self.db.guilds[key]
    if not g then
        g = { slots = {}, events = {}, rsvps = {} }
        self.db.guilds[key] = g
    else
        g.slots = g.slots or {}
        g.events = g.events or {}
        g.rsvps = g.rsvps or {}
    end
    return g
end

function ns:Slots()
    local g = self:GuildStore()
    return g and g.slots or nil
end

function ns:Events()
    local g = self:GuildStore()
    return g and g.events or nil
end

function ns:RSVPs()
    local g = self:GuildStore()
    return g and g.rsvps or nil
end

-- Monotonically increasing revision based on server time (survives reinstalls).
-- Demo mode uses an isolated counter so /reload during demo never mutates SavedVariables.
function ns:NextRev()
    local r = GetServerTime()
    if self.demoStore then
        local last = self.demoStore._lastRev or 0
        if r <= last then r = last + 1 end
        self.demoStore._lastRev = r
        return r
    end
    if r <= self.db.lastRev then r = self.db.lastRev + 1 end
    self.db.lastRev = r
    return r
end

---------------------------------------------------------------------------
-- Record Validation & Conflict-Free Ingestion
---------------------------------------------------------------------------
local function CountOwned(list, field, owner, limit)
    local n = 0
    for _, rec in pairs(list) do
        if rec[field] == owner then
            n = n + 1
            if n >= limit then return n end
        end
    end
    return n
end

local function CountRelayedTombstones(list, field, owner)
    local n = 0
    for _, rec in pairs(list) do
        if rec[field] == owner and rec.deleted and rec._fromRelay then
            n = n + 1
        end
    end
    return n
end

-- Evicts the oldest tombstone for `owner` (preferring relayed tombstones first) so a malicious
-- relay cannot exhaust a peer's quota with invisible tombstones and silence their authentic records.
local function EvictOldestTombstone(list, field, owner)
    local bestKey, bestRec
    for k, rec in pairs(list) do
        if rec[field] == owner and rec.deleted then
            if not bestRec
                or (rec._fromRelay and not bestRec._fromRelay)
                or ((rec._fromRelay == bestRec._fromRelay) and (rec.rev or 0) < (bestRec.rev or 0))
            then
                bestKey, bestRec = k, rec
            end
        end
    end
    if bestKey then
        list[bestKey] = nil
        return true
    end
    return false
end

local function CanAddOwner(list, field, owner)
    local authors, n = {}, 0
    for _, rec in pairs(list) do
        local a = rec[field]
        if a == owner then return true end
        if a and not authors[a] then
            authors[a] = true
            n = n + 1
            if n >= ns.MAX_GUILD_AUTHORS then return false end
        end
    end
    return true
end

-- New key from `owner` would exceed its quota (updates of existing keys are always allowed).
local function OverQuota(list, field, owner, limit)
    return CountOwned(list, field, owner, limit) >= limit
end

function ns:ValidSlot(r)
    if type(r) ~= "table" then return false end
    local idAuthor, cid = ns.ParseOwnedId(r.id)
    if not idAuthor or not cid or r.author ~= idAuthor then return false end
    if not ns.ValidOwnerName(idAuthor) then return false end
    if not ns.IsFiniteInt(r.rev) or r.rev <= 0 then return false end
    if not ns.IsFiniteInt(r.startTs) or not ns.IsFiniteInt(r.endTs) then return false end
    if r.endTs <= r.startTs or (r.endTs - r.startTs) > ns.MAX_LEN then return false end
    if not ns.IsFiniteInt(r.roles) or r.roles < 0 or r.roles > ns.ALL_ROLES then return false end
    if not ns.IsFiniteInt(r.cats) or r.cats < 0 or r.cats > ns.ALL_CATS then return false end
    if not r.deleted and r.cats == 0 then return false end
    local level = r.level == nil and 0 or r.level
    if not ns.IsFiniteInt(level) or level < 0 or level > 100 then return false end
    if r.class ~= nil and type(r.class) ~= "string" then return false end
    if r.updatedAt ~= nil and (not ns.IsFiniteInt(r.updatedAt) or r.updatedAt < 0) then return false end
    local now = GetServerTime()
    if r.startTs > now + ns.MAX_AHEAD + 86400 then return false end
    if r.endTs < now - ns.KEEP_AFTER_END then return false end
    return true
end

function ns:ValidEvent(ev)
    if type(ev) ~= "table" then return false end
    local idAuthor, eid = ns.ParseOwnedId(ev.id)
    if not idAuthor or not eid or ev.author ~= idAuthor then return false end
    if not ns.ValidOwnerName(idAuthor) then return false end
    if not ns.IsFiniteInt(ev.rev) or ev.rev <= 0 then return false end
    if not ns.IsFiniteInt(ev.startTs) or not ns.IsFiniteInt(ev.endTs) then return false end
    if ev.endTs <= ev.startTs or (ev.endTs - ev.startTs) > ns.MAX_EVENT_LEN then return false end
    local hasInst = type(ev.instanceId) == "string" and ev.instanceId ~= ""
    if hasInst and not ns.Instances:IsValidId(ev.instanceId) then return false end
    local hasTitle = type(ev.title) == "string" and ns.SanitizeText(ev.title, ns.MAX_TITLE_LEN) ~= ""
    if not ev.deleted and not hasInst and not hasTitle then return false end
    local level = ev.level == nil and 0 or ev.level
    if not ns.IsFiniteInt(level) or level < 0 or level > 100 then return false end
    if ev.class ~= nil and type(ev.class) ~= "string" then return false end
    if ev.updatedAt ~= nil and (not ns.IsFiniteInt(ev.updatedAt) or ev.updatedAt < 0) then return false end
    if ev.approval ~= nil and type(ev.approval) ~= "boolean" then return false end
    if ev.wantedClasses ~= nil and (not ns.IsFiniteInt(ev.wantedClasses) or ev.wantedClasses < 0 or ev.wantedClasses > ns.ALL_WANTED_CLASSES) then
        return false
    end
    if ev.accepted ~= nil then
        if type(ev.accepted) ~= "table" or #ev.accepted > ns.MAX_EVENT_ACCEPTED then return false end
        for _, name in ipairs(ev.accepted) do
            if not ns.ValidOwnerName(name) then return false end
        end
    end
    local now = GetServerTime()
    if ev.startTs > now + ns.MAX_AHEAD + 86400 then return false end
    if ev.endTs < now - ns.KEEP_AFTER_END then return false end
    return true
end

function ns:ValidRSVP(rv)
    if type(rv) ~= "table" then return false end
    local idEventId, idPlayer = ns.ParseRSVPId(rv.id)
    if not idEventId or not idPlayer then return false end
    if rv.eventId ~= idEventId or rv.player ~= idPlayer then return false end
    local evAuthor, eid = ns.ParseOwnedId(rv.eventId)
    if not evAuthor or not eid then return false end
    if not ns.ValidOwnerName(idPlayer) or not ns.ValidOwnerName(evAuthor) then return false end
    if not VALID_RSVP_STATUS[rv.status] then return false end
    if not ns.IsFiniteInt(rv.roles) or rv.roles < 0 or rv.roles > ns.ALL_ROLES then return false end
    if not rv.deleted and (rv.status == "yes" or rv.status == "maybe") and rv.roles == 0 then
        return false
    end
    if not ns.IsFiniteInt(rv.rev) or rv.rev <= 0 then return false end
    local level = rv.level == nil and 0 or rv.level
    if not ns.IsFiniteInt(level) or level < 0 or level > 100 then return false end
    if rv.class ~= nil and type(rv.class) ~= "string" then return false end
    if rv.updatedAt ~= nil and (not ns.IsFiniteInt(rv.updatedAt) or rv.updatedAt < 0) then return false end
    local now = GetServerTime()
    local updatedAt = rv.updatedAt or rv.rev
    if updatedAt < now - ns.MAX_AHEAD - 86400 then return false end
    -- Prevent prune/resurrection loops for RSVPs of already-deleted events.
    local events = self:Events()
    local ev = events and events[rv.eventId]
    if ev and ev.deleted and updatedAt < now - ns.KEEP_AFTER_END then return false end
    return true
end

function ns:ApplySlot(r, sender, isRelay)
    local slots = self:Slots()
    if not slots or type(r) ~= "table" then return false, "no guild store" end
    if not isRelay and sender and sender ~= r.author then
        return false, string.format("sender %q ~= author %q", sender, tostring(r.author))
    end
    if not self:ValidSlot(r) then return false, "invalid or expired slot" end
    if isRelay and not self:IsGuildMember(r.author) then return false, "relayed author not in guild" end
    if isRelay and r.rev > GetServerTime() + ns.MAX_RELAY_REV_SKEW then return false, "relayed rev too far ahead" end

    local cur = slots[r.id]
    if cur then
        if cur.author ~= r.author then return false, "author mismatch" end
        if cur.rev >= r.rev then return false, "already up to date" end
    else
        if isRelay and not CanAddOwner(slots, "author", r.author) then return false, "guild author limit reached" end
        if isRelay and r.deleted and CountRelayedTombstones(slots, "author", r.author) >= math.floor(ns.MAX_SLOTS_PER_AUTHOR / 4) then
            return false, "relayed tombstone quota reached"
        end
        if OverQuota(slots, "author", r.author, ns.MAX_SLOTS_PER_AUTHOR) then
            if isRelay or not EvictOldestTombstone(slots, "author", r.author) then
                return false, "author quota reached"
            end
        end
    end

    r.class = ns.NormalizeClassToken(r.class)
    r.level = r.level or 0
    r.instances = ns.Instances:FilterByCats(r.instances, r.cats)
    r.customText = ns.SanitizeText(r.customText, ns.MAX_CUSTOM_TEXT)
    r.deleted = r.deleted and true or false
    r.updatedAt = r.updatedAt or r.rev
    -- A record in my own name that came through a third party is kept (reinstall recovery,
    -- edits from another PC) but never re-sent by me: peers would take it as authentic.
    r.viaRelay = (isRelay and r.author == self.me) or nil
    r._fromRelay = isRelay and true or nil

    slots[r.id] = r
    if not self.demoStore and r.author == self.me and r.rev > self.db.lastRev then
        self.db.lastRev = r.rev
    end
    return true
end

function ns:ApplyEvent(ev, sender, isRelay)
    local events = self:Events()
    if not events or type(ev) ~= "table" then return false, "no guild store" end
    if not isRelay and sender and sender ~= ev.author then
        return false, string.format("sender %q ~= author %q", sender, tostring(ev.author))
    end
    if not self:ValidEvent(ev) then return false, "invalid or expired event" end
    if isRelay and not self:IsGuildMember(ev.author) then return false, "relayed author not in guild" end
    if isRelay and ev.rev > GetServerTime() + ns.MAX_RELAY_REV_SKEW then return false, "relayed rev too far ahead" end

    local cur = events[ev.id]
    if cur then
        if cur.author ~= ev.author then return false, "author mismatch" end
        -- Same revision relayed by an older client loses trailing fields (v0.4 drops extras,
        -- v0.4-v1.1 drop approval / wantedClasses / accepted): a complete copy of that exact
        -- revision may fill them back in, provided the update is direct from the author or the
        -- stored copy itself came via relay.
        if cur.rev == ev.rev and not cur.deleted and not ev.deleted
            and (not isRelay or cur._fromRelay)
            and cur.instanceId == ev.instanceId
            and cur.startTs == ev.startTs and cur.endTs == ev.endTs then
            local repaired = false
            local prev = nil
            local function Snapshot()
                if not prev then
                    prev = {
                        id = cur.id, author = cur.author, instanceId = cur.instanceId,
                        extraInstances = cur.extraInstances, title = cur.title,
                        startTs = cur.startTs, endTs = cur.endTs, deleted = cur.deleted,
                        approval = cur.approval, wantedClasses = cur.wantedClasses, accepted = cur.accepted,
                    }
                end
            end
            if #(cur.extraInstances or {}) == 0 then
                local extras = ns.NormalizeExtraInstances(cur.instanceId, ev.extraInstances)
                if #extras > 0 then
                    Snapshot()
                    cur.extraInstances = extras
                    repaired = true
                end
            end
            local curHasV12 = (cur.approval == true) or ((cur.wantedClasses or 0) > 0) or (#(cur.accepted or {}) > 0)
            local evApproval = ev.approval and true or false
            local evWanted = ns.NormalizeWantedClasses(ev.wantedClasses)
            local evAccepted = evApproval and ns.NormalizeAccepted(ev.accepted) or {}
            local evHasV12 = evApproval or (evWanted > 0) or (#evAccepted > 0)
            if not curHasV12 and evHasV12 then
                Snapshot()
                cur.approval = evApproval
                cur.wantedClasses = evWanted
                cur.accepted = evAccepted
                repaired = true
            end
            if repaired then
                if not isRelay then
                    cur._fromRelay = nil
                    cur.viaRelay = nil
                elseif cur.author == self.me then
                    cur.viaRelay = true
                end
                if prev then ns.Alerts:OnEventChanged(prev, cur) end
                return true
            end
        end
        if cur.rev >= ev.rev then return false, "already up to date" end
    else
        if isRelay and not CanAddOwner(events, "author", ev.author) then return false, "guild author limit reached" end
        if isRelay and ev.deleted and CountRelayedTombstones(events, "author", ev.author) >= math.floor(ns.MAX_EVENTS_PER_AUTHOR / 4) then
            return false, "relayed tombstone quota reached"
        end
        if OverQuota(events, "author", ev.author, ns.MAX_EVENTS_PER_AUTHOR) then
            if isRelay or not EvictOldestTombstone(events, "author", ev.author) then
                return false, "author quota reached"
            end
        end
    end

    ev.class = ns.NormalizeClassToken(ev.class)
    ev.level = ev.level or 0
    ev.instanceId = type(ev.instanceId) == "string" and ev.instanceId or ""
    ev.extraInstances = ns.NormalizeExtraInstances(ev.instanceId, ev.extraInstances)
    ev.title = ns.SanitizeText(ev.title, ns.MAX_TITLE_LEN)
    ev.note = ns.SanitizeText(ev.note, ns.MAX_NOTE_LEN)
    ev.approval = ev.approval and true or false
    ev.wantedClasses = ns.NormalizeWantedClasses(ev.wantedClasses)
    ev.accepted = ev.approval and ns.NormalizeAccepted(ev.accepted) or {}
    ev.deleted = ev.deleted and true or false
    ev.updatedAt = ev.updatedAt or ev.rev
    ev.viaRelay = (isRelay and ev.author == self.me) or nil
    ev._fromRelay = isRelay and true or nil

    events[ev.id] = ev
    if not self.demoStore and ev.author == self.me and ev.rev > self.db.lastRev then
        self.db.lastRev = ev.rev
    end
    if cur then ns.Alerts:OnEventChanged(cur, ev) end
    return true
end

function ns:ApplyRSVP(rv, sender, isRelay)
    local rsvps = self:RSVPs()
    if not rsvps or type(rv) ~= "table" then return false, "no guild store" end
    if not isRelay and sender and sender ~= rv.player then
        return false, string.format("sender %q ~= player %q", sender, tostring(rv.player))
    end
    if not self:ValidRSVP(rv) then return false, "invalid or expired check-in" end
    if isRelay then
        if not self:IsGuildMember(rv.player) then return false, "relayed player not in guild" end
        local evAuthor = ns.ParseOwnedId(rv.eventId)
        local events = self:Events()
        if not self:IsGuildMember(evAuthor) and not (events and events[rv.eventId]) then
            return false, "relayed event author not in guild"
        end
    end
    if isRelay and rv.rev > GetServerTime() + ns.MAX_RELAY_REV_SKEW then return false, "relayed rev too far ahead" end

    local cur = rsvps[rv.id]
    if cur then
        if cur.player ~= rv.player then return false, "player mismatch" end
        if cur.rev >= rv.rev then return false, "already up to date" end
    else
        if isRelay and not CanAddOwner(rsvps, "player", rv.player) then return false, "guild author limit reached" end
        if isRelay and rv.deleted and CountRelayedTombstones(rsvps, "player", rv.player) >= math.floor(ns.MAX_RSVPS_PER_PLAYER / 4) then
            return false, "relayed tombstone quota reached"
        end
        if OverQuota(rsvps, "player", rv.player, ns.MAX_RSVPS_PER_PLAYER) then
            if isRelay or not EvictOldestTombstone(rsvps, "player", rv.player) then
                return false, "player quota reached"
            end
        end
    end

    rv.class = ns.NormalizeClassToken(rv.class)
    rv.level = rv.level or 0
    rv.deleted = rv.deleted and true or false
    rv.updatedAt = rv.updatedAt or rv.rev
    rv.viaRelay = (isRelay and rv.player == self.me) or nil
    rv._fromRelay = isRelay and true or nil
    -- Local receipt time: the orphan grace in Prune counts from arrival, so an old check-in that
    -- arrives before its event (another peer's dump) is not purged before the event lands.
    rv._recvAt = GetServerTime()

    rsvps[rv.id] = rv
    if not self.demoStore and rv.player == self.me and rv.rev > self.db.lastRev then
        self.db.lastRev = rv.rev
    end

    -- A confirmed player who withdraws from my event gives the spot back: signing up again goes
    -- through Pending, or they would take a spot I may have given to someone else.
    if rv.player ~= self.me and (rv.deleted or rv.status == "no") then
        local events = self:Events()
        local ev = events and events[rv.eventId]
        if ev and ev.author == self.me and ev.approval and not ev.deleted and not ev.viaRelay
            and ev.endTs > GetServerTime() and ns.IsEventAccepted(ev, rv.player) then
            self:SetEventAccepted(ev, rv.player, false)
        end
    end
    return true
end

---------------------------------------------------------------------------
-- Alerts for the events I signed up for (local chat only): reminder before the start, notice when
-- the organizer moves or cancels one (db.alertsOff turns them off), and one line at login
-- (db.recapOff, /sw recap).
---------------------------------------------------------------------------
local Alerts = {}
ns.Alerts = Alerts

local REMIND_BEFORE = 15 * 60
local ALERT_DELAY = 10
local WEEK = 7 * 86400
local ALERT_SOUND = SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3 or 12889

function Alerts:PlaySound()
    if PlaySound then PlaySound(ALERT_SOUND) end
end

local function MyAnswer(eventId)
    local rsvps = ns:RSVPs()
    local rv = rsvps and rsvps[eventId .. "|" .. tostring(ns.me)]
    return rv and not rv.deleted and rv or nil
end

local function AlertDate(ts)
    return ns.Theme.DayHeader(ts) .. " " .. ns.Theme.HM(ts)
end

local function IsConfirmedFor(ev, name)
    return (not ev.approval) or ns.IsEventAccepted(ev, name)
end

-- `old` was just replaced by `new` (a live change, or one made while I was offline). Changes made
-- in a row end up in one line: an organizer cannot fill my chat by moving an event back and forth.
local pendingChange = {} -- event id -> the record before the first of these changes
function Alerts:OnEventChanged(old, new)
    if ns.demoStore or old.deleted or new.author == ns.me or pendingChange[new.id] then return end
    -- `old.approval` too: a copy relayed by a v0.4-v1.1 client looks open until the full one lands a
    -- few seconds later. ShowChange then compares that one with what I knew before both.
    local confirmChanged = (not new.deleted) and (old.approval or new.approval)
        and (IsConfirmedFor(old, ns.me) ~= IsConfirmedFor(new, ns.me))
    if not new.deleted and new.startTs == old.startTs and not confirmChanged then return end
    -- Checked now: Prune drops the check-ins of a cancelled event, maybe before the delay ends.
    local rv = MyAnswer(new.id)
    if not rv or rv.status ~= "yes" then return end
    pendingChange[new.id] = old
    C_Timer.After(ALERT_DELAY, function()
        pendingChange[new.id] = nil
        local events = ns:Events()
        local current = events and events[new.id]
        if current then self:ShowChange(old, current) end
    end)
end

function Alerts:ShowChange(old, new)
    if self:IsOff() or old.endTs <= GetServerTime() then return end
    if new.deleted then
        ns.Feedback(string.format(L.ALERT_CANCELLED, ns.GetEventTitle(old), AlertDate(old.startTs), new.author), "error")
        return
    end
    if new.startTs ~= old.startTs then
        ns.Feedback(string.format(L.ALERT_MOVED, ns.GetEventTitle(new), AlertDate(new.startTs), AlertDate(old.startTs)), "info")
    end
    local rv = MyAnswer(new.id)
    if new.approval and rv and rv.status == "yes" then
        local wasConf = IsConfirmedFor(old, ns.me)
        local nowConf = IsConfirmedFor(new, ns.me)
        if not wasConf and nowConf then
            ns.Feedback(string.format(L.ALERT_CONFIRMED, ns.GetEventTitle(new), AlertDate(new.startTs)), "success")
            self:PlaySound()
        elseif wasConf and not nowConf then
            ns.Feedback(string.format(L.ALERT_UNCONFIRMED, ns.GetEventTitle(new), AlertDate(new.startTs)), "info")
        end
    end
end

function Alerts:IsOff()
    return not ns.db or ns.db.alertsOff == true or ns.demoStore ~= nil
end

function Alerts:SetOn(on)
    ns.db.alertsOff = not on or nil
    if on then self:PlaySound() end -- lets the player hear what a reminder sounds like
end

function Alerts:ToggleRecap()
    ns.db.recapOff = not ns.db.recapOff or nil
end

-- Every 30 s. Waits for the guild, and on Forever for my full name (my sign-ups are stored under it).
function Alerts:Tick()
    if not ns.db or ns.demoStore or not ns.me or (ns.IS_FOREVER and not ns.meResolved) then return end
    local events = ns:Events()
    if not events then return end
    local now = GetServerTime()

    -- Reminders already shown, kept across /reload: check-in id -> start time it was shown for.
    local shown = ns.db.reminded or {}
    ns.db.reminded = shown
    for id, startTs in pairs(shown) do
        if startTs <= now then shown[id] = nil end
    end

    local week, open = 0, 0
    for _, ev in pairs(events) do
        local left = ev.startTs - now
        if not ev.deleted and left > 0 then
            local rv = MyAnswer(ev.id)
            if left < WEEK then
                week = week + 1
                if not rv then open = open + 1 end
            end
            if not self:IsOff() and rv and rv.status == "yes" and IsConfirmedFor(ev, ns.me) and left <= REMIND_BEFORE and shown[rv.id] ~= ev.startTs then
                shown[rv.id] = ev.startTs
                if rv.updatedAt < ev.startTs - REMIND_BEFORE then -- not when I have just signed up
                    ns.Feedback(string.format(L.ALERT_SOON, ns.GetEventTitle(ev), math.ceil(left / 60), ns.Theme.HM(ev.startTs)), "info")
                    self:PlaySound()
                end
            end
        end
    end

    if self.loginLine then
        self.loginLine = nil
        if week > 0 and not ns.db.recapOff then
            ns.Print(string.format(L.ALERT_WEEK, week)
                .. (open > 0 and " " .. string.format(L.ALERT_WEEK_OPEN, open) or "")
                .. " " .. L.ALERT_WEEK_HINT)
        end
    end
end

---------------------------------------------------------------------------
-- Automatic Pruning (past slots, past events, and expired/orphan RSVPs)
---------------------------------------------------------------------------
function ns:Prune()
    local counts = { slots = 0, events = 0, rsvps = 0 }
    if not self.db then return counts end
    local now = GetServerTime()
    local limit = now - ns.KEEP_AFTER_END
    local orphanGrace = now - 120

    for _, g in pairs(self.db.guilds) do
        if type(g) == "table" then
            if g.slots then
                for k, r in pairs(g.slots) do
                    if not r.endTs or r.endTs < limit then
                        g.slots[k] = nil
                        counts.slots = counts.slots + 1
                    end
                end
            end
            if g.events then
                for k, ev in pairs(g.events) do
                    if not ev.endTs or ev.endTs < limit then
                        g.events[k] = nil
                        counts.events = counts.events + 1
                    end
                end
            end
            if g.rsvps then
                for k, rv in pairs(g.rsvps) do
                    local ev = g.events and g.events[rv.eventId]
                    local ts = rv.updatedAt or rv.rev or 0
                    local seen = math.max(ts, tonumber(rv._recvAt) or 0)
                    if (not ev and seen < orphanGrace) or (ev and ev.deleted and ts < limit) then
                        g.rsvps[k] = nil
                        counts.rsvps = counts.rsvps + 1
                    end
                end
            end
        end
    end
    return counts
end

---------------------------------------------------------------------------
-- Personal Availability Slots (with strict conditional merge)
---------------------------------------------------------------------------
function ns.SlotsHaveSameCriteria(a, b)
    if (a.roles or 0) ~= (b.roles or 0) then return false end
    if (a.cats or 0) ~= (b.cats or 0) then return false end
    if (a.customText or "") ~= (b.customText or "") then return false end
    return ns.Instances:ListEquals(a.instances, b.instances)
end

-- Pure helper: my live slots (other than `skip`) with identical criteria that chain-overlap
-- [startTs, endTs]. Returns the list and the resulting merged interval; mutates nothing.
function ns:CollectMergeable(slots, skip, criteria, startTs, endTs)
    local list, used = {}, {}
    repeat
        local grew = false
        for _, r in pairs(slots) do
            if r ~= skip and not used[r] and r.author == self.me and not r.deleted
                and r.startTs <= endTs and r.endTs >= startTs
                and ns.SlotsHaveSameCriteria(r, criteria)
            then
                used[r] = true
                list[#list + 1] = r
                startTs = math.min(startTs, r.startTs)
                endTs = math.max(endTs, r.endTs)
                grew = true
            end
        end
    until not grew
    return list, startTs, endTs
end

local function EnsureAuthorReady(self)
    if not self.me then return false end
    if ns.IS_FOREVER and not self.meResolved and not self.demoStore then
        if C_GuildInfo and C_GuildInfo.GuildRoster then
            C_GuildInfo.GuildRoster()
        elseif GuildRoster then
            GuildRoster()
        end
        ns.Feedback(L.ROSTER_LOADING, "error")
        return false
    end
    return true
end

function ns:AddMySlot(startTs, endTs, opts)
    local slots = self:Slots()
    if not slots then
        ns.Feedback(L.NOT_IN_GUILD, "error")
        return nil
    end
    if not EnsureAuthorReady(self) then return nil end
    opts = opts or {}
    local roles = tonumber(opts.roles) or 0
    local cats = tonumber(opts.cats) or 0
    if roles < 1 or roles > ns.ALL_ROLES then
        ns.Print(L.NO_ROLE)
        return nil
    end
    if cats < 1 or cats > ns.ALL_CATS then
        ns.Print(L.NO_CATEGORY)
        return nil
    end
    local now = GetServerTime()
    if not startTs or not endTs or endTs <= startTs then return nil end
    if endTs <= now then
        ns.Print(L.PAST)
        return nil
    end
    if startTs > now + ns.MAX_AHEAD then
        ns.Print(L.TOO_FAR)
        return nil
    end
    if endTs - startTs > ns.MAX_LEN then
        ns.Print(L.SLOT_TOO_LONG)
        return nil
    end
    if OverQuota(slots, "author", self.me, ns.MAX_SLOTS_PER_AUTHOR)
        and not EvictOldestTombstone(slots, "author", self.me) then
        ns.Feedback(L.QUOTA_REACHED, "error")
        return nil
    end

    local instances = ns.Instances:FilterByCats(opts.instances, cats)
    local customText = ns.SanitizeText(opts.customText, ns.MAX_CUSTOM_TEXT)
    local criteria = { roles = roles, cats = cats, instances = instances, customText = customText }
    local changed = {}

    -- Conditional merge: only merge overlapping/touching personal slots whose roles, categories,
    -- selected instances, and custom text are strictly identical. The full merged interval is
    -- computed BEFORE anything is mutated; if it would exceed MAX_LEN the slots stay separate.
    local toMerge, mergedStart, mergedEnd = self:CollectMergeable(slots, nil, criteria, startTs, endTs)
    if mergedEnd - mergedStart > ns.MAX_LEN then
        toMerge, mergedStart, mergedEnd = {}, startTs, endTs
    end
    startTs, endTs = mergedStart, mergedEnd
    for _, r in ipairs(toMerge) do
        r.deleted = true
        r.viaRelay = nil
        r._fromRelay = nil
        r.rev = self:NextRev()
        r.updatedAt = now
        changed[#changed + 1] = r
    end

    local classToken, level = ns.GetPlayerMeta()
    local rev = self:NextRev()
    local id = self.me .. "@" .. rev
    local rec = {
        id = id,
        author = self.me,
        class = classToken,
        level = level,
        startTs = startTs,
        endTs = endTs,
        roles = roles,
        cats = cats,
        instances = instances,
        customText = customText,
        rev = rev,
        deleted = false,
        updatedAt = now,
    }
    slots[id] = rec
    changed[#changed + 1] = rec

    if not self.demoStore and self.db then
        self.db.lastRoles = roles
        self.db.lastCats = cats
    end
    if self.Comm then self.Comm:BroadcastSlots(changed) end
    self:Refresh()
    return rec
end

function ns:UpdateMySlot(recOrId, opts)
    local slots = self:Slots()
    if not slots then return nil end
    -- Always operate on the CURRENT record (sync may have replaced the table a caller still holds)
    local rec = slots[type(recOrId) == "table" and recOrId.id or recOrId]
    if not rec or rec.deleted or rec.author ~= self.me then return nil end

    opts = opts or {}
    local roles = tonumber(opts.roles) or 0
    local cats = tonumber(opts.cats) or 0
    if roles < 1 or roles > ns.ALL_ROLES then
        ns.Print(L.NO_ROLE)
        return nil
    end
    if cats < 1 or cats > ns.ALL_CATS then
        ns.Print(L.NO_CATEGORY)
        return nil
    end

    local instances = ns.Instances:FilterByCats(opts.instances, cats)
    local customText = ns.SanitizeText(opts.customText, ns.MAX_CUSTOM_TEXT)
    local classToken, level = ns.GetPlayerMeta()
    local now = GetServerTime()

    -- Optional time change (editor steppers, drag move / resize). Validated before any mutation.
    local startTs = tonumber(opts.startTs) or rec.startTs
    local endTs = tonumber(opts.endTs) or rec.endTs
    if endTs <= startTs then
        ns.Print(L.EVENT_BAD_TIME)
        return nil
    end
    if endTs <= now then
        ns.Print(L.PAST)
        return nil
    end
    if startTs > now + ns.MAX_AHEAD then
        ns.Print(L.TOO_FAR)
        return nil
    end
    if endTs - startTs > ns.MAX_LEN then
        ns.Print(L.SLOT_TOO_LONG)
        return nil
    end

    -- If the updated criteria now match overlapping/touching personal slots, merge them cleanly.
    -- The merged interval is computed first; past MAX_LEN the slots stay separate (no truncation).
    local criteria = { roles = roles, cats = cats, instances = instances, customText = customText }
    local toMerge, mergedStart, mergedEnd = self:CollectMergeable(slots, rec, criteria, startTs, endTs)
    if mergedEnd - mergedStart > ns.MAX_LEN then
        toMerge, mergedStart, mergedEnd = {}, startTs, endTs
    end

    rec.startTs = mergedStart
    rec.endTs = mergedEnd
    rec.roles = roles
    rec.cats = cats
    rec.instances = instances
    rec.customText = customText
    rec.class = classToken
    rec.level = level

    local changed = {}
    for _, other in ipairs(toMerge) do
        other.deleted = true
        other.viaRelay = nil
        other.rev = self:NextRev()
        other.updatedAt = now
        changed[#changed + 1] = other
    end

    rec.rev = self:NextRev()
    rec.updatedAt = now
    rec.viaRelay = nil
    rec._fromRelay = nil
    changed[#changed + 1] = rec

    if not self.demoStore and self.db then
        self.db.lastRoles = roles
        self.db.lastCats = cats
    end
    if self.Comm then self.Comm:BroadcastSlots(changed) end
    self:Refresh()
    return rec
end

function ns:DeleteMySlot(recOrId)
    local slots = self:Slots()
    if not slots then return false end
    local rec = slots[type(recOrId) == "table" and recOrId.id or recOrId]
    if not rec or rec.deleted or rec.author ~= self.me then return false end

    rec.deleted = true
    rec.viaRelay = nil
    rec._fromRelay = nil
    rec.rev = self:NextRev()
    rec.updatedAt = GetServerTime()
    if self.Comm then self.Comm:BroadcastSlots({ rec }) end
    self:Refresh()
    return true
end

---------------------------------------------------------------------------
-- Guild Events (any member can create; only author can edit or delete)
---------------------------------------------------------------------------
function ns:AddEvent(opts)
    local events = self:Events()
    if not events then
        ns.Feedback(L.NOT_IN_GUILD, "error")
        return nil
    end
    if not EnsureAuthorReady(self) then return nil end
    opts = opts or {}
    -- opts.instances = ordered list of instance ids, or opts.instanceId for a single one.
    local instanceId, extraInstances
    if opts.instances ~= nil then
        instanceId, extraInstances = SplitInstanceList(opts.instances)
    else
        instanceId = type(opts.instanceId) == "string" and opts.instanceId or ""
        if instanceId ~= "" and not ns.Instances:IsValidId(instanceId) then
            instanceId = ""
        end
        extraInstances = {}
    end
    local title = ns.SanitizeText(opts.title, ns.MAX_TITLE_LEN)
    if instanceId == "" and title == "" then
        ns.Print(L.EVENT_NO_TITLE)
        return nil
    end
    local startTs = tonumber(opts.startTs)
    local endTs = tonumber(opts.endTs)
    local now = GetServerTime()
    if not startTs or not endTs or endTs <= startTs then
        ns.Print(L.EVENT_BAD_TIME)
        return nil
    end
    if endTs <= now then
        ns.Print(L.PAST)
        return nil
    end
    if startTs > now + ns.MAX_AHEAD then
        ns.Print(L.TOO_FAR)
        return nil
    end
    if endTs - startTs > ns.MAX_EVENT_LEN then
        endTs = startTs + ns.MAX_EVENT_LEN
    end
    if OverQuota(events, "author", self.me, ns.MAX_EVENTS_PER_AUTHOR)
        and not EvictOldestTombstone(events, "author", self.me) then
        ns.Feedback(L.QUOTA_REACHED, "error")
        return nil
    end

    local classToken, level = ns.GetPlayerMeta()
    local rev = self:NextRev()
    local id = self.me .. "@" .. rev
    local approval = opts.approval and true or false
    local wantedClasses = ns.NormalizeWantedClasses(opts.wantedClasses)
    local accepted = approval and ns.NormalizeAccepted(opts.accepted) or {}
    local ev = {
        id = id,
        author = self.me,
        class = classToken,
        level = level,
        instanceId = instanceId,
        extraInstances = extraInstances,
        title = instanceId == "" and title or "",
        startTs = startTs,
        endTs = endTs,
        note = ns.SanitizeText(opts.note, ns.MAX_NOTE_LEN),
        approval = approval,
        wantedClasses = wantedClasses,
        accepted = accepted,
        rev = rev,
        deleted = false,
        updatedAt = now,
    }
    events[id] = ev
    if self.Comm then self.Comm:BroadcastEvents({ ev }) end
    self:Refresh()
    return ev
end

function ns:UpdateEvent(evOrId, opts)
    local events = self:Events()
    if not events then return nil, "no_guild" end
    -- Always operate on the CURRENT record (sync may have replaced the table a caller still holds).
    local ev = events[type(evOrId) == "table" and evOrId.id or evOrId]
    if not ev or ev.deleted then return nil, "not_found" end
    if ev.author ~= self.me then
        ns.Print(L.EVENT_NOT_AUTHOR)
        return nil, "not_author"
    end

    opts = opts or {}
    local instanceId, extraInstances
    if opts.instances ~= nil then
        instanceId, extraInstances = SplitInstanceList(opts.instances)
    elseif opts.instanceId ~= nil then
        instanceId = tostring(opts.instanceId)
        if instanceId ~= "" and not ns.Instances:IsValidId(instanceId) then
            instanceId = ""
        end
        extraInstances = {}
    else
        instanceId = ev.instanceId
        extraInstances = ns.NormalizeExtraInstances(instanceId, ev.extraInstances)
    end
    local title = opts.title ~= nil and ns.SanitizeText(opts.title, ns.MAX_TITLE_LEN) or ev.title
    if instanceId == "" and title == "" then
        ns.Print(L.EVENT_NO_TITLE)
        return nil, "no_title"
    end

    local startTs = tonumber(opts.startTs) or ev.startTs
    local endTs = tonumber(opts.endTs) or ev.endTs
    local now = GetServerTime()
    if endTs <= startTs then
        ns.Print(L.EVENT_BAD_TIME)
        return nil, "bad_time"
    end
    -- Same rule as AddEvent: peers reject already-ended events, which would desync the edit.
    if endTs <= now then
        ns.Print(L.PAST)
        return nil, "past"
    end
    if startTs > now + ns.MAX_AHEAD then
        ns.Print(L.TOO_FAR)
        return nil, "too_far"
    end
    if endTs - startTs > ns.MAX_EVENT_LEN then
        endTs = startTs + ns.MAX_EVENT_LEN
    end

    local wasApproval = ev.approval and true or false
    local approval = wasApproval
    if opts.approval ~= nil then approval = opts.approval and true or false end
    local wantedClasses = opts.wantedClasses ~= nil
        and ns.NormalizeWantedClasses(opts.wantedClasses)
        or ns.NormalizeWantedClasses(ev.wantedClasses)
    local accepted
    if approval then
        accepted = ns.NormalizeAccepted(opts.accepted ~= nil and opts.accepted or ev.accepted)
        if not wasApproval then
            local rsvps = self:RSVPs()
            local myRv = rsvps and rsvps[ev.id .. "|" .. self.me]
            if myRv and not myRv.deleted and myRv.status == "yes" then
                accepted[#accepted + 1] = self.me
                accepted = ns.NormalizeAccepted(accepted)
            end
        end
    else
        accepted = {}
    end

    local classToken, level = ns.GetPlayerMeta()
    ev.instanceId = instanceId
    ev.extraInstances = extraInstances
    ev.title = instanceId == "" and title or ""
    ev.startTs = startTs
    ev.endTs = endTs
    if opts.note ~= nil then
        ev.note = ns.SanitizeText(opts.note, ns.MAX_NOTE_LEN)
    end
    ev.approval = approval
    ev.wantedClasses = wantedClasses
    ev.accepted = accepted
    ev.class = classToken
    ev.level = level
    ev.rev = self:NextRev()
    ev.updatedAt = now
    ev.viaRelay = nil
    ev._fromRelay = nil

    if self.Comm then self.Comm:BroadcastEvents({ ev }) end
    self:Refresh()
    return ev
end

function ns:SetEventAccepted(evOrId, playerName, isAccepted)
    local events = self:Events()
    if not events then return nil, "no_guild" end
    local ev = events[type(evOrId) == "table" and evOrId.id or evOrId]
    if not ev or ev.deleted then return nil, "not_found" end
    if ev.author ~= self.me then
        ns.Print(L.EVENT_NOT_AUTHOR)
        return nil, "not_author"
    end
    if not ev.approval then return nil, "not_approval" end
    local norm = ns.Normalize(playerName)
    if not norm or not ns.ValidOwnerName(norm) then return nil, "bad_player" end
    local now = GetServerTime()
    if ev.endTs <= now then
        ns.Print(L.PAST)
        return nil, "past"
    end

    local want = isAccepted and true or false
    local cur = ns.IsEventAccepted(ev, norm)
    if cur == want then return ev end

    local list = ns.NormalizeAccepted(ev.accepted)
    if want then
        if #list >= ns.MAX_EVENT_ACCEPTED then
            ns.Feedback(L.QUOTA_REACHED, "error")
            return nil, "quota"
        end
        list[#list + 1] = norm
        ev.accepted = ns.NormalizeAccepted(list)
    else
        local kept = {}
        for _, name in ipairs(list) do
            if name ~= norm then kept[#kept + 1] = name end
        end
        ev.accepted = kept
    end

    ev.rev = self:NextRev()
    ev.updatedAt = now
    ev.viaRelay = nil
    ev._fromRelay = nil
    if self.Comm then self.Comm:BroadcastEventSoon(ev.id) end
    self:Refresh()
    return ev
end

function ns:DeleteEvent(evOrId)
    local events = self:Events()
    if not events then return false, "no_guild" end
    local ev = events[type(evOrId) == "table" and evOrId.id or evOrId]
    if not ev or ev.deleted then return false, "not_found" end
    if ev.author ~= self.me then
        ns.Print(L.EVENT_NOT_AUTHOR)
        return false, "not_author"
    end

    ev.deleted = true
    ev.viaRelay = nil
    ev._fromRelay = nil
    ev.rev = self:NextRev()
    ev.updatedAt = GetServerTime()
    if self.Comm then self.Comm:BroadcastEvents({ ev }) end
    self:Refresh()
    return true
end

---------------------------------------------------------------------------
-- Event Check-ins (RSVPs) — deterministic key eventId .. "|" .. player
---------------------------------------------------------------------------
function ns:SetMyRSVP(eventId, status, roles)
    local events = self:Events()
    local rsvps = self:RSVPs()
    if not events or not rsvps then
        ns.Feedback(L.NOT_IN_GUILD, "error")
        return nil
    end
    if not EnsureAuthorReady(self) then return nil end
    local ev = events[eventId]
    if not ev or ev.deleted then return nil end
    if not VALID_RSVP_STATUS[status] then return nil end

    roles = tonumber(roles) or 0
    if (status == "yes" or status == "maybe") and (roles < 1 or roles > ns.ALL_ROLES) then
        ns.Print(L.NO_ROLE)
        return nil
    end
    if roles < 0 or roles > ns.ALL_ROLES then roles = 0 end

    local id = eventId .. "|" .. self.me
    local prevRv = rsvps[id]
    local wasYes = prevRv and not prevRv.deleted and prevRv.status == "yes"
    if not prevRv and OverQuota(rsvps, "player", self.me, ns.MAX_RSVPS_PER_PLAYER)
        and not EvictOldestTombstone(rsvps, "player", self.me) then
        ns.Feedback(L.QUOTA_REACHED, "error")
        return nil
    end

    local classToken, level = ns.GetPlayerMeta()
    local now = GetServerTime()
    local rev = self:NextRev()
    local rv = {
        id = id,
        eventId = eventId,
        player = self.me,
        class = classToken,
        level = level,
        status = status,
        roles = roles,
        rev = rev,
        deleted = false,
        updatedAt = now,
    }
    rsvps[id] = rv
    if not self.demoStore and self.db and roles > 0 then
        self.db.lastRoles = roles
    end
    if self.Comm then self.Comm:BroadcastRSVPs({ rv }) end
    -- Event creator is auto-confirmed when signing up as "yes" on their own approval event. Not on
    -- a copy that came through a third party: re-sending it would make it authentic (see ApplySlot).
    if status == "yes" and not wasYes and ev.approval and ev.author == self.me and not ev.viaRelay
        and not ns.IsEventAccepted(ev, self.me) and ev.endTs > now then
        local list = ns.NormalizeAccepted(ev.accepted)
        if #list < ns.MAX_EVENT_ACCEPTED then
            list[#list + 1] = self.me
            ev.accepted = ns.NormalizeAccepted(list)
            ev.rev = self:NextRev()
            ev.updatedAt = now
            if self.Comm then self.Comm:BroadcastEvents({ ev }) end
        end
    end
    self:Refresh()
    return rv
end

-- Computes deduplicated roster summary & role grouping for an event.
-- In open mode, every Signed up ("yes") player is confirmed; in approval mode, only players
-- confirmed by the organizer count in `confirmed` / `byRole` / `roleCounts`, while the rest
-- stay in `pending`.
function ns:GetEventRoster(eventId)
    local events = self:Events()
    local ev = events and eventId and events[eventId] or nil
    local approval = (ev and ev.approval == true) or false
    local acceptedSet = {}
    if approval and ev.accepted then
        for _, name in ipairs(ev.accepted) do acceptedSet[name] = true end
    end
    local roster = {
        approval = approval,
        acceptedSet = acceptedSet,
        yes = {},
        confirmed = {},
        pending = {},
        maybe = {},
        no = {},
        byRole = { [ns.ROLE_TANK] = {}, [ns.ROLE_HEAL] = {}, [ns.ROLE_DPS] = {} },
        roleCounts = { [ns.ROLE_TANK] = 0, [ns.ROLE_HEAL] = 0, [ns.ROLE_DPS] = 0 },
        flexCounts = { [ns.ROLE_TANK] = 0, [ns.ROLE_HEAL] = 0, [ns.ROLE_DPS] = 0 },
        capabilityCounts = { [ns.ROLE_TANK] = 0, [ns.ROLE_HEAL] = 0, [ns.ROLE_DPS] = 0 },
        myRsvp = nil,
        myConfirmed = false,
        myPending = false,
    }
    local rsvps = self:RSVPs()
    if not rsvps or not eventId then return roster end

    for _, rv in pairs(rsvps) do
        if rv.eventId == eventId and not rv.deleted then
            if rv.player == self.me then roster.myRsvp = rv end
            if rv.status == "yes" then
                roster.yes[#roster.yes + 1] = rv
                if not approval or acceptedSet[rv.player] then
                    roster.confirmed[#roster.confirmed + 1] = rv
                else
                    roster.pending[#roster.pending + 1] = rv
                end
            elseif rv.status == "maybe" then
                roster.maybe[#roster.maybe + 1] = rv
            elseif rv.status == "no" then
                roster.no[#roster.no + 1] = rv
            end
        end
    end

    local function SortByName(a, b) return a.player < b.player end
    table.sort(roster.yes, SortByName)
    table.sort(roster.confirmed, SortByName)
    table.sort(roster.pending, SortByName)
    table.sort(roster.maybe, SortByName)
    table.sort(roster.no, SortByName)

    if roster.myRsvp and roster.myRsvp.status == "yes" then
        if not approval or acceptedSet[self.me] then
            roster.myConfirmed = true
        else
            roster.myPending = true
        end
    end

    for _, rv in ipairs(roster.confirmed) do
        local primary = ns.PrimaryRoleBit(rv.roles)
        if primary == 0 then primary = ns.ROLE_DPS end
        roster.byRole[primary][#roster.byRole[primary] + 1] = rv
        roster.roleCounts[primary] = roster.roleCounts[primary] + 1

        for _, role in ipairs(ns.ROLES) do
            if ns.HasBit(rv.roles, role.bit) then
                roster.capabilityCounts[role.bit] = roster.capabilityCounts[role.bit] + 1
                if role.bit ~= primary then
                    roster.flexCounts[role.bit] = roster.flexCounts[role.bit] + 1
                end
            end
        end
    end

    return roster
end

---------------------------------------------------------------------------
-- Group Invitation & Automatic ConvertToRaid Controller
---------------------------------------------------------------------------
local GroupInvite = {
    pending = {},
    needRaid = false,
    waitingForRaid = false,
    convertSent = false,
    convertDeadline = 0,
    waitDeadline = 0,
    ticker = nil,
    invitedCount = 0,
}
ns.GroupInvite = GroupInvite

local CONVERT_TIMEOUT = 10 -- Seconds to wait for ConvertToRaid to take effect before giving up

local function DoInviteUnit(name)
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        C_PartyInfo.InviteUnit(name)
    elseif InviteUnit then
        InviteUnit(name)
    end
end

local function DoConvertToRaid()
    if C_PartyInfo and C_PartyInfo.ConvertToRaid then
        C_PartyInfo.ConvertToRaid()
    elseif ConvertToRaid then
        ConvertToRaid()
    end
end

function ns.InvitePlayer(name)
    if not name or name == "" or name == ns.me then return end
    if ns.demoStore then ns.Feedback(L.DEMO_BLOCKED, "error") return end
    DoInviteUnit(name)
end

function ns.WhisperPlayer(name)
    if not name or name == "" then return end
    if ns.demoStore then ns.Feedback(L.DEMO_BLOCKED, "error") return end
    -- SendTell avoids breaking on WoW Forever character names containing spaces.
    if ChatFrameUtil and ChatFrameUtil.SendTell then
        ChatFrameUtil.SendTell(name)
    elseif ChatFrame_SendTell then
        ChatFrame_SendTell(name)
    elseif ChatFrame_OpenChat then
        ChatFrame_OpenChat("/w " .. name .. " ")
    end
end

local function UnitFullName(unit)
    local name
    if GetUnitName then
        name = GetUnitName(unit, true)
    elseif UnitName then
        local n, r = UnitName(unit)
        if n and r and r ~= "" then name = n .. "-" .. r else name = n end
    end
    return ns.Normalize(name)
end

function ns.GetCurrentGroupMembersSet()
    local set = {}
    if ns.me then set[ns.me] = true end
    local num = GetNumGroupMembers and GetNumGroupMembers() or 0
    if num <= 0 then return set, 1 end
    local firstNames = ns.rosterFirstNames
    local function Mark(unit)
        local norm = UnitFullName(unit)
        if not norm then return end
        set[norm] = true
        -- Forever: UnitName("party1"/"raid1") may return first-name-only; map to full roster name when unique.
        if ns.IS_FOREVER and firstNames and firstNames[norm] then
            set[firstNames[norm]] = true
        end
    end
    local inRaid = IsInRaid and IsInRaid()
    if inRaid then
        for i = 1, num do Mark("raid" .. i) end
    else
        for i = 1, 4 do Mark("party" .. i) end
    end
    return set, num
end

function GroupInvite:Stop()
    wipe(self.pending)
    self.needRaid = false
    self.waitingForRaid = false
    self.convertSent = false
    self.convertDeadline = 0
    self.waitDeadline = 0
    self.invitedCount = 0
    if self.ticker then
        self.ticker:Cancel()
        self.ticker = nil
    end
end

function GroupInvite:TryConvertToRaid()
    if not self.needRaid then return false end
    if InCombatLockdown and InCombatLockdown() then return false end
    if IsInRaid and IsInRaid() then
        self.needRaid = false
        self.waitingForRaid = false
        self.convertSent = false
        return true
    end
    local inGroup = IsInGroup and IsInGroup()
    local num = GetNumGroupMembers and GetNumGroupMembers() or 0
    local isLeader = UnitIsGroupLeader and UnitIsGroupLeader("player")
    if inGroup and num >= 2 and isLeader then
        if not self.convertSent then
            self.convertSent = true
            self.convertDeadline = GetTime() + CONVERT_TIMEOUT
            ns.Feedback(L.INVITE_CONVERTING, "info")
            DoConvertToRaid()
        end
        return true
    end
    return false
end

function GroupInvite:Step()
    if #self.pending == 0 then
        self:Stop()
        ns.Feedback(L.INVITE_DONE, "success")
        return
    end
    if InCombatLockdown and InCombatLockdown() then return end

    if self.needRaid then
        if IsInRaid and IsInRaid() then
            self.needRaid = false
            self.waitingForRaid = false
        else
            local num = GetNumGroupMembers and GetNumGroupMembers() or 0
            local isLeader = UnitIsGroupLeader and UnitIsGroupLeader("player")
            if num >= 2 and not isLeader then
                ns.Feedback(L.INVITE_NOT_LEADER, "error")
                self:Stop()
                return
            end
            if num >= 2 and isLeader then
                -- Conversion sent but never landed (rejected, lag, lost lead): stop instead of spinning forever.
                if self.convertSent and GetTime() > self.convertDeadline then
                    ns.Feedback(L.INVITE_CONVERT_FAILED, "error")
                    self:Stop()
                    return
                end
                self:TryConvertToRaid()
                return
            end
            -- Can invite up to 4 players before party reaches 5-player cap; wait for first join to convert.
            local slotsLeftBeforeCap = 5 - math.max(1, num) - self.invitedCount
            if slotsLeftBeforeCap <= 0 then
                if not self.waitingForRaid then
                    self.waitingForRaid = true
                    self.waitDeadline = GetTime() + 60
                    ns.Feedback(L.INVITE_WAIT_RAID, "info")
                elseif GetTime() > self.waitDeadline then
                    ns.Feedback(L.INVITE_TIMEOUT, "error")
                    self:Stop()
                end
                return
            end
        end
    end

    local inGroupSet = ns.GetCurrentGroupMembersSet()
    local nextName
    while #self.pending > 0 do
        local candidate = table.remove(self.pending, 1)
        if not inGroupSet[candidate] then
            nextName = candidate
            break
        end
    end
    if not nextName then
        self:Stop()
        ns.Feedback(L.INVITE_DONE, "success")
        return
    end

    DoInviteUnit(nextName)
    self.invitedCount = self.invitedCount + 1
end

function GroupInvite:OnRosterUpdate()
    if not self.needRaid or #self.pending == 0 then return end
    self:TryConvertToRaid()
end

-- Picks up to `room` players of `candidates` (check-ins) for a 5-player dungeon. Seats are filled in
-- the order tank, healer, 3 DPS by whoever signed up first and can play the role; a flexible player
-- moves to another seat when that lets a specialist in (augmenting paths). `grouped` are the
-- check-ins of players already in the party: they keep their seat. Any room left goes to the
-- remaining sign-ups. "First" is the time of the last answer, the only one stored.
local DUNGEON_SEATS = { ns.ROLE_TANK, ns.ROLE_HEAL, ns.ROLE_DPS, ns.ROLE_DPS, ns.ROLE_DPS }
local function PickDungeonParty(candidates, grouped, room)
    table.sort(candidates, function(a, b)
        if a.rev ~= b.rev then return a.rev < b.rev end
        return a.player < b.player
    end)
    local seatOf, holder = {}, {} -- check-in -> seat index, seat index -> check-in

    local function SeatPlayer(rv, seen)
        for seat, role in ipairs(DUNGEON_SEATS) do
            if not seen[seat] and ns.HasBit(rv.roles, role) then
                seen[seat] = true
                if not holder[seat] or SeatPlayer(holder[seat], seen) then
                    holder[seat], seatOf[rv] = rv, seat
                    return true
                end
            end
        end
        return false
    end
    for _, rv in ipairs(grouped) do SeatPlayer(rv, {}) end

    local pool = {}
    for _, rv in ipairs(grouped) do pool[#pool + 1] = rv end
    for _, rv in ipairs(candidates) do pool[#pool + 1] = rv end
    local function FillSeat(seat, seen)
        -- Move a seated player only when nobody without a seat can take this one.
        for _, seated in ipairs({ false, true }) do
            for _, rv in ipairs(pool) do
                local previous = seatOf[rv]
                if (previous ~= nil) == seated and not seen[rv] and ns.HasBit(rv.roles, DUNGEON_SEATS[seat]) then
                    seen[rv] = true
                    if not previous or FillSeat(previous, seen) then
                        holder[seat], seatOf[rv] = rv, seat
                        return true
                    end
                end
            end
        end
        return false
    end
    local picked = 0
    for seat = 1, #DUNGEON_SEATS do
        if picked >= room then break end
        if not holder[seat] and FillSeat(seat, {}) then picked = picked + 1 end
    end

    local party = {}
    for _, seated in ipairs({ true, false }) do
        for _, rv in ipairs(candidates) do
            if (seatOf[rv] ~= nil) == seated and #party < room then party[#party + 1] = rv end
        end
    end
    return party
end

function GroupInvite:InviteEventPresent(eventId)
    if ns.demoStore then
        ns.Feedback(L.DEMO_BLOCKED, "error")
        return 0
    end
    local events = ns:Events()
    local ev = events and events[eventId]
    local maxSize = ns.GetEventMaxSize(ev)
    local isDungeon = (maxSize ~= nil and maxSize <= 5)
    local approval = (ev and ev.approval == true) or false

    local roster = ns:GetEventRoster(eventId)
    local source = approval and roster.confirmed or roster.yes
    local inGroupSet, currentSize = ns.GetCurrentGroupMembersSet()
    local toInvite = {}
    local skippedOffline = 0
    for _, rv in ipairs(source) do
        if rv.player ~= ns.me and not inGroupSet[rv.player] then
            if ns:IsPlayerOnline(rv.player) == false then
                skippedOffline = skippedOffline + 1
            else
                toInvite[#toInvite + 1] = rv
            end
        end
    end
    if #toInvite == 0 then
        if approval then
            ns.Feedback(skippedOffline > 0 and L.INVITE_CONFIRMED_ALL_OFFLINE or L.INVITE_CONFIRMED_NONE, "info")
        else
            ns.Feedback(skippedOffline > 0 and L.INVITE_ALL_OFFLINE or L.INVITE_NONE, "info")
        end
        return 0
    end

    -- Never auto-convert a 5-player dungeon into a raid when >5 players signed up.
    local inRaid = IsInRaid and IsInRaid()
    local cappedForDungeon = false
    if isDungeon and not inRaid and (currentSize + #toInvite > 5) then
        local room = math.max(0, 5 - currentSize)
        if room == 0 then
            ns.Feedback(L.INVITE_DUNGEON_FULL, "info")
            return 0
        end
        local grouped = {}
        for _, list in ipairs({ source, roster.maybe }) do
            for _, rv in ipairs(list) do
                if inGroupSet[rv.player] then grouped[#grouped + 1] = rv end
            end
        end
        toInvite = PickDungeonParty(toInvite, grouped, room)
        cappedForDungeon = true
    end

    self:Stop()
    local totalToInvite = #toInvite
    self.pending = {}
    for i, rv in ipairs(toInvite) do self.pending[i] = rv.player end
    local total = currentSize + totalToInvite
    self.needRaid = (not isDungeon) and (total > 5) and not inRaid
    if cappedForDungeon then
        ns.Feedback(string.format(L.INVITE_DUNGEON_CAP, totalToInvite), "info")
    elseif skippedOffline > 0 then
        ns.Feedback(string.format(approval and L.INVITE_CONFIRMED_STARTED_OFFLINE or L.INVITE_STARTED_OFFLINE, totalToInvite, skippedOffline), "info")
    else
        ns.Feedback(string.format(approval and L.INVITE_CONFIRMED_STARTED or L.INVITE_STARTED, totalToInvite), "info")
    end

    if self.needRaid then
        self:TryConvertToRaid()
    end

    -- Fire first invite immediately, then throttle remaining invites safely.
    self:Step()
    if #self.pending > 0 and C_Timer and C_Timer.NewTicker then
        self.ticker = C_Timer.NewTicker(0.35, function()
            GroupInvite:Step()
        end)
    end
    return totalToInvite
end

---------------------------------------------------------------------------
-- Relay Trust (whose third-party relays we accept; direct records are always accepted)
--   mode "guild": any guild member (default) | "rank": rank index <= maxRank | "none": no relays
-- Stored per guild (rank indexes are guild specific) in ScheduleWoWDB.relayTrust[GuildKey()].
---------------------------------------------------------------------------
ns.RELAY_MODES = { guild = true, rank = true, none = true }
ns.MAX_GUILD_RANK = 9 -- WoW guilds have at most 10 ranks (indexes 0..9)

function ns:GetRelayTrust()
    local key = self:GuildKey()
    if key then MigrateGuildKey(self, key) end
    local t = key and self.db and self.db.relayTrust and self.db.relayTrust[key]
    if type(t) ~= "table" or not ns.RELAY_MODES[t.mode] then return "guild", nil end
    if t.mode == "rank" then return "rank", t.maxRank end
    return t.mode, nil
end

-- Returns true, or nil + error code ("no_guild" | "bad_mode" | "bad_rank").
function ns:SetRelayTrust(mode, maxRank)
    local key = self:GuildKey()
    if not key or key == ns.DEMO_GUILD_KEY or not self.db then return nil, "no_guild" end
    MigrateGuildKey(self, key)
    if not ns.RELAY_MODES[mode] then return nil, "bad_mode" end
    if mode == "rank" then
        maxRank = tonumber(maxRank)
        if not maxRank or maxRank ~= math.floor(maxRank) or maxRank < 0 or maxRank > ns.MAX_GUILD_RANK then
            return nil, "bad_rank"
        end
    else
        maxRank = nil
    end
    self.db.relayTrust = self.db.relayTrust or {}
    self.db.relayTrust[key] = { mode = mode, maxRank = maxRank }
    return true
end

-- Ordered guild ranks for a picker: { { index = 0, name = "Guild Master" }, ... }
function ns:GetGuildRanks()
    local ranks = {}
    if GuildControlGetNumRanks and GuildControlGetRankName then
        local n = tonumber(GuildControlGetNumRanks()) or 0
        for i = 1, math.min(n, ns.MAX_GUILD_RANK + 1) do
            ranks[#ranks + 1] = { index = i - 1, name = GuildControlGetRankName(i) or tostring(i) }
        end
    end
    if #ranks == 0 then
        for idx = 0, ns.MAX_GUILD_RANK do
            if self.rosterRankName[idx] then
                ranks[#ranks + 1] = { index = idx, name = self.rosterRankName[idx] }
            end
        end
    end
    return ranks
end

function ns:RankName(index)
    for _, r in ipairs(self:GetGuildRanks()) do
        if r.index == index then return r.name end
    end
    return "#" .. tostring((tonumber(index) or 0) + 1)
end

-- Human-readable current setting (chat + UI tooltip).
function ns:DescribeRelayTrust()
    local mode, maxRank = self:GetRelayTrust()
    if mode == "none" then return L.RELAY_MODE_NONE end
    if mode == "rank" then return string.format(L.RELAY_MODE_RANK, self:RankName(maxRank)) end
    return L.RELAY_MODE_GUILD
end

-- Fails closed: in "rank" mode an unknown rank (roster not loaded) is not trusted.
function ns:IsRelayTrusted(sender)
    local mode, maxRank = self:GetRelayTrust()
    if mode == "none" then return false end
    if mode == "rank" then
        local idx = self.rosterRank[sender]
        return idx ~= nil and idx <= maxRank
    end
    return true
end

---------------------------------------------------------------------------
-- Guild Roster Tracking (accept whispers only from guild members)
---------------------------------------------------------------------------
ns.roster = {}
ns.rosterOnline = {}   -- normalized name -> true when currently online in guild roster
ns.rosterRank = {}     -- normalized name -> guild rank index (0 = Guild Master)
ns.rosterLevel = {}    -- normalized name -> current character level
ns.rosterRankName = {} -- rank index -> rank name (fallback when GuildControl API is missing)

-- true = online, false = known guild member confirmed offline, nil = unknown (roster not loaded or not listed)
function ns:IsPlayerOnline(name)
    if not name or name == "" then return nil end
    if name == self.me then return true end
    if self.demoStore then
        return self.demoStore.online and (self.demoStore.online[name] == true) or false
    end
    if not self.roster[name] then return nil end
    return self.rosterOnline[name] == true
end

-- Current level of a player: mine from the game, a guildmate's from the guild roster. `recorded`
-- (the level saved with their sign-up, maybe days ago) is only used when the roster has none.
function ns:GetPlayerLevel(name, recorded)
    if name == self.me then
        local _, level = ns.GetPlayerMeta()
        if level > 0 then return level end
    elseif not self.demoStore and self.rosterLevel[name] then
        return self.rosterLevel[name]
    end
    return recorded or 0
end

local lastRosterCount = -1
-- True when the character left its guild or joined another one since the last call; everything the
-- sync still held for the previous guild is dropped. Compares the guild name alone, ignored while
-- it is not loaded: the realm and faction parts of GuildKey() can be missing on a loading screen.
local function DetectGuildChange()
    local changed
    if not (IsInGuild and IsInGuild()) then
        ns.rosterGuild = nil
        changed = true
    else
        local name = GetGuildInfo and GetGuildInfo("player")
        if not name or name == "" then return false end
        changed = ns.rosterGuild ~= nil and ns.rosterGuild ~= name
        ns.rosterGuild = name
    end
    if changed and ns.Comm then ns.Comm:OnGuildChanged() end
    return changed
end

function ns:UpdateRoster()
    DetectGuildChange() -- this event may come before PLAYER_GUILD_UPDATE
    if ns.IsDebug() then
        local n = GetNumGuildMembers and GetNumGuildMembers() or 0
        if n ~= lastRosterCount then
            lastRosterCount = n
            ns.Debug("guild roster: %d members", n)
        end
    end
    wipe(self.roster)
    wipe(self.rosterOnline)
    wipe(self.rosterRank)
    wipe(self.rosterRankName)
    wipe(self.rosterLevel)
    local myGuid = UnitGUID and UnitGUID("player")
    local short = self.shortMe
    local myLevel = UnitLevel and UnitLevel("player")
    local myClass = UnitClass and select(2, UnitClass("player"))
    local byGuid, anyGuid, byMeta, metaCount = nil, false, nil, 0
    local firstNames = {} -- first name -> full name, or false when several members share it
    local n = GetNumGuildMembers and GetNumGuildMembers() or 0
    for i = 1, n do
        local name, rankName, rankIndex, level, _, _, _, _, isOnline, _, classFile,
            _, _, _, _, _, guid = GetGuildRosterInfo(i)
        local norm = ns.Normalize(name)
        if norm then
            self.roster[norm] = true
            if isOnline then self.rosterOnline[norm] = true end
            local lvl = tonumber(level)
            if lvl and lvl > 0 then self.rosterLevel[norm] = lvl end
            if guid then anyGuid = true end
            if myGuid and guid == myGuid then
                byGuid = norm
            elseif short and isOnline and level == myLevel and classFile == myClass
                and (norm == short or norm:sub(1, #short + 1) == short .. " ") then
                byMeta, metaCount = norm, metaCount + 1
            end
            local first = norm:match("^(%S+) ")
            if first then
                firstNames[first] = (firstNames[first] == nil) and norm or false
            end
            rankIndex = tonumber(rankIndex)
            if rankIndex then
                self.rosterRank[norm] = rankIndex
                if type(rankName) == "string" and rankName ~= "" then
                    self.rosterRankName[rankIndex] = rankName
                end
            end
        end
    end
    self.rosterFirstNames = firstNames
    -- My full name as the guild sees it: GUID match; the look-alike fallback (unique online
    -- member with my first name, level and class) only when the roster carries no GUID at all.
    self.rosterSelf = byGuid or (not anyGuid and metaCount == 1 and byMeta) or nil
    if self.me then self:ResolveMe() end
    self:Refresh()
end

---------------------------------------------------------------------------
-- Full character name. Forever: UnitName("player") is the first name only ("Robin") while
-- addon message senders and the guild roster carry the full name ("Robin Valfort"). Peers
-- only accept records whose author equals the sender, so `ns.me` must be the full name.
-- v0.4.1 and older stored records under first names: they are renamed, never deleted
-- (SavedVariables are shared by every character of the account).
---------------------------------------------------------------------------
local function RekeyOwned(list, old, new)
    local moved, found = {}, {}
    for id, rec in pairs(list) do
        if rec.author == old then found[id] = rec end
    end
    -- Mutate after the traversal: adding keys inside pairs() is undefined in Lua.
    for id, rec in pairs(found) do
        local _, num = ns.ParseOwnedId(id)
        if num then
            list[id] = nil
            local newId = new .. "@" .. num
            local cur = list[newId]
            -- Same author and number = same record: keep the newest revision.
            if not cur or cur.rev < rec.rev then
                rec.id, rec.author = newId, new
                list[newId] = rec
            end
            moved[id] = newId
        end
    end
    return moved
end

-- Renames `old` to `new` in one guild store: authored slots and events, check-ins, and the
-- check-ins of other players on renamed events. `viaRelay` flags are kept as they are.
local function RenameInStore(g, old, new)
    if type(g) ~= "table" or old == new then return 0 end
    local n = 0
    for _ in pairs(RekeyOwned(g.slots or {}, old, new)) do n = n + 1 end
    local evMap = RekeyOwned(g.events or {}, old, new)
    for _ in pairs(evMap) do n = n + 1 end
    for _, ev in pairs(g.events or {}) do
        if type(ev.accepted) == "table" and #ev.accepted > 0 then
            local changed = false
            for i, name in ipairs(ev.accepted) do
                if name == old then
                    ev.accepted[i] = new
                    changed = true
                end
            end
            if changed then
                ev.accepted = ns.NormalizeAccepted(ev.accepted)
                n = n + 1
            end
        end
    end
    local rekeyed = {}
    for id, rv in pairs(g.rsvps or {}) do
        local eventId = evMap[rv.eventId] or rv.eventId
        local player = rv.player == old and new or rv.player
        if eventId ~= rv.eventId or player ~= rv.player then
            g.rsvps[id] = nil
            rv.eventId, rv.player = eventId, player
            rv.id = eventId .. "|" .. player
            rekeyed[#rekeyed + 1] = rv
            n = n + 1
        end
    end
    for _, rv in ipairs(rekeyed) do
        local cur = g.rsvps[rv.id]
        if not cur or cur.rev < rv.rev then g.rsvps[rv.id] = rv end
    end
    return n
end

-- Records under a guildmate's first name only (sent or relayed by v0.4.1 and older) belong to
-- the one member with that first name; ambiguous first names are left alone.
function ns:RenameShortNameGhosts()
    local key = self:GuildKey()
    local g = key and key ~= ns.DEMO_GUILD_KEY and self.db and self.db.guilds[key]
    local firstNames = self.rosterFirstNames
    if not ns.IS_FOREVER or type(g) ~= "table" or not firstNames or next(self.roster) == nil then
        return 0
    end
    local ghosts = {}
    local function Check(name)
        if name and not self.roster[name] and firstNames[name] then ghosts[name] = firstNames[name] end
    end
    for _, r in pairs(g.slots or {}) do Check(r.author) end
    for _, ev in pairs(g.events or {}) do Check(ev.author) end
    for _, rv in pairs(g.rsvps or {}) do Check(rv.player) end
    local n = 0
    for ghost, full in pairs(ghosts) do n = n + RenameInStore(g, ghost, full) end
    return n
end

local NORMALIZE_INTERVAL = 60 -- seconds between two scans for first-name records
function ns:ResolveMe()
    local full = self.rosterSelf
    if not full or not self.me then return end
    -- One character per session: never re-attribute once resolved.
    if self.meResolved and full ~= self.me then return end
    local firstTime = not self.meResolved
    self.meResolved = true
    self.me = full
    local now = GetTime and GetTime() or 0
    if not firstTime and self.lastNormalize and now - self.lastNormalize < NORMALIZE_INTERVAL then return end
    self.lastNormalize = now

    local n = 0
    local short = self.shortMe
    if short and short ~= full and self.db then
        -- Scope to the active guild store only (other guilds on this account may belong to alts).
        local key = self:GuildKey()
        if key and key ~= ns.DEMO_GUILD_KEY then
            MigrateGuildKey(self, key)
            local g = self.db.guilds[key]
            if type(g) == "table" then
                n = RenameInStore(g, short, full)
            end
        end
        if firstTime then ns.Debug("my name: %q -> %q (%d records renamed)", short, full, n) end
    end
    local ghosts = self:RenameShortNameGhosts()
    if ghosts > 0 then ns.Debug("%d records renamed from a guildmate's first name", ghosts) end
    if firstTime or n + ghosts > 0 then self:Refresh() end
end

-- Fails closed: until the guild roster is loaded (or after leaving the guild) nobody is a
-- member, so whispers from outside the guild can neither read nor inject guild data.
function ns:IsGuildMember(name)
    if next(self.roster) == nil then return false end
    return self.roster[name] == true
end

-- Coalesced: bursts of sync frames trigger a single redraw on the next tick.
function ns:Refresh()
    if not ns.UI then return end
    if ns.UI.RequestRefresh then
        ns.UI:RequestRefresh()
    elseif ns.UI.Refresh then
        ns.UI:Refresh()
    end
end

---------------------------------------------------------------------------
-- Game Event Wiring & Slash Commands
---------------------------------------------------------------------------
if CreateFrame then
    local evFrame = CreateFrame("Frame")
    evFrame:RegisterEvent("ADDON_LOADED")
    evFrame:RegisterEvent("PLAYER_LOGIN")
    evFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    evFrame:RegisterEvent("PLAYER_GUILD_UPDATE")
    evFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
    evFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
    evFrame:RegisterEvent("CHAT_MSG_ADDON")

    evFrame:SetScript("OnEvent", function(_, event, ...)
        if event == "ADDON_LOADED" then
            local name = ...
            if name == ADDON then ns:InitDB() end
            if ns.Integration and ns.db then ns.Integration:TryAttach() end

        elseif event == "PLAYER_LOGIN" then
            ns.me = ns.Normalize(UnitName("player"))
            ns.shortMe = ns.me
            ns:ResolveMe() -- full name from the roster when it is already loaded
            if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
                C_ChatInfo.RegisterAddonMessagePrefix(ns.PREFIX)
            end
            ns:Prune()
            if C_GuildInfo and C_GuildInfo.GuildRoster then
                C_GuildInfo.GuildRoster()
            elseif GuildRoster then
                GuildRoster()
            end
            if C_Timer and C_Timer.After then
                C_Timer.After(6, function()
                    if ns.Comm then ns.Comm:Hello() end
                end)
            end
            if C_Timer and C_Timer.NewTicker then
                C_Timer.NewTicker(15 * 60, function()
                    ns:Prune()
                    if ns.Comm then ns.Comm:Hello() end
                    ns:Refresh()
                end)
                C_Timer.NewTicker(30, function() ns.Alerts:Tick() end)
            end
            if ns.Integration then ns.Integration:Init() end
            ns.Print(string.format(L.LOADED, ns.VERSION))

        elseif event == "PLAYER_ENTERING_WORLD" then
            local isLogin = ... -- false on /reload and loading screens
            if isLogin then ns.Alerts.loginLine = true end -- shown by the next Tick, once synced

        elseif event == "PLAYER_GUILD_UPDATE" then
            local unit = ...
            if unit == nil or unit == "player" then
                -- Immediately invalidate the cached roster on a guild change, so former guildmates
                -- cannot whisper or inject relays while the new one is loading. This event also
                -- fires on plain loading screens, where the roster is still good.
                if DetectGuildChange() then
                    wipe(ns.roster)
                    wipe(ns.rosterOnline)
                    wipe(ns.rosterRank)
                    wipe(ns.rosterRankName)
                    wipe(ns.rosterLevel)
                end
                local function RequestRoster()
                    if C_GuildInfo and C_GuildInfo.GuildRoster then
                        C_GuildInfo.GuildRoster()
                    elseif GuildRoster then
                        GuildRoster()
                    end
                end
                RequestRoster()
                -- The client ignores a request made less than 10 s after the previous one, and
                -- without a roster the replies to my hello are refused: ask again, then say hello.
                if next(ns.roster) == nil and IsInGuild and IsInGuild() and C_Timer and C_Timer.After then
                    C_Timer.After(11, function()
                        if next(ns.roster) ~= nil or not IsInGuild() then return end
                        RequestRoster()
                        C_Timer.After(2, function()
                            if ns.Comm then ns.Comm:Hello(true) end
                        end)
                    end)
                end
                if C_Timer and C_Timer.After then
                    C_Timer.After(2, function()
                        if ns.Comm then ns.Comm:Hello() end
                        ns:Refresh()
                    end)
                end
            end

        elseif event == "GUILD_ROSTER_UPDATE" then
            ns:UpdateRoster()

        elseif event == "GROUP_ROSTER_UPDATE" then
            ns.GroupInvite:OnRosterUpdate()

        elseif event == "CHAT_MSG_ADDON" then
            if ns.Comm then ns.Comm:OnMessage(...) end
        end
    end)
end

-- /sw status: everything the sync depends on, to compare the output of two clients.
function ns:PrintStatus()
    local P = ns.Print
    local build = GetBuildInfo and select(4, GetBuildInfo())
    P(string.format("v%s | interface %s | Forever mode %s", ns.VERSION, tostring(build), tostring(ns.IS_FOREVER)))
    local rawName, rawRealm = UnitName and UnitName("player")
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    P(string.format("UnitName=%q realm=%q normRealm=%q -> me=%q (full name from roster: %s)",
        tostring(rawName), tostring(rawRealm), tostring(realm), tostring(self.me),
        self.meResolved and "yes" or "NO"))
    P(string.format("IsInGuild=%s GuildKey=%q demo=%s",
        tostring(IsInGuild and IsInGuild() or false), tostring(self:GuildKey()), tostring(self.demoStore ~= nil)))

    local n, sample = 0, {}
    for name in pairs(self.roster) do
        n = n + 1
        if #sample < 3 then sample[#sample + 1] = string.format("%q", name) end
    end
    local rawFirst = GetGuildRosterInfo and GetNumGuildMembers and GetNumGuildMembers() > 0
        and GetGuildRosterInfo(1) or nil
    P(string.format("roster=%d (me listed: %s) sample: %s | raw roster[1]=%q",
        n, tostring(self.roster[self.me or ""] == true), table.concat(sample, ", "), tostring(rawFirst)))
    P(string.format("relay trust: %s | send queue: %d",
        self:DescribeRelayTrust(), self.Comm and self.Comm:QueueSize() or -1))

    local store = self:GuildStore()
    if not store then
        P("guild store: none (not in a guild yet?)")
        return
    end
    local mine, others, authors = 0, 0, {}
    local function count(list, field)
        for _, rec in pairs(list) do
            if not rec.deleted then
                if rec[field] == self.me then mine = mine + 1 else
                    others = others + 1
                    authors[rec[field]] = true
                end
            end
        end
    end
    count(store.slots, "author")
    count(store.events, "author")
    count(store.rsvps, "player")
    local names = {}
    for a in pairs(authors) do names[#names + 1] = string.format("%q", a) end
    P(string.format("records: mine=%d others=%d from: %s", mine, others,
        #names > 0 and table.concat(names, ", ") or "-"))
    local last = self.lastSyncActivity and GetTime and (GetTime() - self.lastSyncActivity)
    P("last addon message received: " .. (last and string.format("%ds ago", math.floor(last)) or "never"))
end

-- /sw relay [guild | rank <N> | none]; N is 1-based as listed (1 = Guild Master).
function ns:RelaySlash(args)
    if not self:GuildKey() then ns.Print(L.NOT_IN_GUILD) return end
    local function ListRanks()
        for _, r in ipairs(self:GetGuildRanks()) do
            ns.Print(string.format(L.RELAY_RANK_LINE, r.index + 1, r.name))
        end
    end
    local mode, num = args:match("^(%a+)%s*(%d*)$")
    if args == "" then
        ns.Print(string.format(L.RELAY_CURRENT, self:DescribeRelayTrust()))
        ns.Print(L.RELAY_USAGE)
        ListRanks()
        return
    end
    local ok, err
    if mode == "rank" and num ~= "" then
        ok, err = self:SetRelayTrust("rank", tonumber(num) - 1)
    elseif (mode == "guild" or mode == "none") and num == "" then
        ok, err = self:SetRelayTrust(mode)
    else
        err = "bad_mode"
    end
    if ok then
        ns.Print(string.format(L.RELAY_CURRENT, self:DescribeRelayTrust()))
    elseif err == "bad_rank" then
        ns.Print(L.RELAY_INVALID_RANK)
        ListRanks()
    else
        ns.Print(L.RELAY_USAGE)
    end
end

SLASH_SCHEDULEWOW1 = "/sw"
SLASH_SCHEDULEWOW2 = "/schedulewow"
if SlashCmdList then
    SlashCmdList.SCHEDULEWOW = function(msg)
        msg = strtrim and strtrim((msg or ""):lower()) or ((msg or ""):lower())
        if msg == "sync" then
            ns.Print(L.SYNCING)
            if ns.Comm then ns.Comm:Hello(true) end
            return
        end
        if msg == "demo" then
            if ns.Demo then ns.Demo:Toggle() end
            return
        end
        if msg == "debug" then
            if ns.db then
                ns.db.debug = not ns.db.debug or nil
                ns.Print("Sync debug: " .. (ns.db.debug and "ON (/sw debug again to turn off)" or "OFF"))
                if ns.db.debug then ns:PrintStatus() end
            end
            return
        end
        if msg == "status" then
            ns:PrintStatus()
            return
        end
        if msg == "help" or msg == "guide" then
            if ns.UI and ns.UI.OpenHelp then ns.UI:OpenHelp() end
            return
        end
        if msg == "recap" then
            if ns.db then
                ns.Alerts:ToggleRecap()
                ns.Print(ns.db.recapOff and L.RECAP_OFF or L.RECAP_ON)
            end
            return
        end
        if msg == "minimap" then
            if ns.Integration and ns.Integration.ToggleMinimap then
                ns.Integration:ToggleMinimap()
            end
            return
        end
        local langArg = msg:match("^lang%s*(.*)$")
        if langArg then
            local codes = { en = "enUS", fr = "frFR", auto = false }
            local code = codes[langArg]
            if code == nil or not ns.db then
                ns.Print(L.LANG_USAGE)
                return
            end
            ns.db.locale = code or nil
            ns.SetLocale(ns.db.locale)
            ns.Print(string.format(L.LANG_SET, ns.locale))
            return
        end
        local relayArgs = msg:match("^relay%s*(.*)$")
        if relayArgs then
            ns:RelaySlash(relayArgs)
            return
        end
        if ns.UI and ns.UI.Toggle then ns.UI:Toggle() end
    end
end
