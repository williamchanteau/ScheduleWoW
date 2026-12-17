-- ScheduleWoW: WoW Forever & Vanilla instances database (dungeons & raids)
-- Short compact IDs are used over the guild addon channel to stay well under 250 bytes.
local _, ns = ...

local Instances = {}
ns.Instances = Instances

local LIST = {
    -----------------------------------------------------------------------
    -- Dungeons (5 players) — New WoW Forever dungeons (forever = true)
    -----------------------------------------------------------------------
    { id = "ht",    type = "dungeon", minLevel = 13, maxLevel = 18, size = 5, forever = true,  upcoming = false, fr = "Salle des Thanes",            en = "Hall of Thanes" },
    { id = "rol",   type = "dungeon", minLevel = 15, maxLevel = 20, size = 5, forever = true,  upcoming = false, fr = "Ruines de Lordaeron",         en = "Ruins of Lordaeron" },
    { id = "exc",   type = "dungeon", minLevel = 24, maxLevel = 31, size = 5, forever = true,  upcoming = false, fr = "Site de fouilles",            en = "Excavation Site" },
    { id = "dal",   type = "dungeon", minLevel = 28, maxLevel = 33, size = 5, forever = true,  upcoming = false, fr = "Cité de Dalaran",             en = "City of Dalaran" },
    { id = "dc",    type = "dungeon", minLevel = 35, maxLevel = 40, size = 5, forever = true,  upcoming = false, fr = "Cité Submergée",              en = "The Drowned City" },
    { id = "krol",  type = "dungeon", minLevel = 40, maxLevel = 45, size = 5, forever = true,  upcoming = false, fr = "Bastion Krol'dok",            en = "Krol'dok Stronghold" },
    { id = "alcaz", type = "dungeon", minLevel = 48, maxLevel = 53, size = 5, forever = true,  upcoming = false, fr = "Prison d'Alcaz",              en = "Alcaz Prison" },
    { id = "bmh",   type = "dungeon", minLevel = 55, maxLevel = 60, size = 5, forever = true,  upcoming = false, fr = "Repaire des Noiregueules",    en = "Blackmaw Hold" },
    { id = "st_f",  type = "dungeon", minLevel = 58, maxLevel = 60, size = 5, forever = true,  upcoming = false, fr = "Terrasse du Façonneur",       en = "Shaper's Terrace" },

    -----------------------------------------------------------------------
    -- Dungeons (5 players) — Vanilla dungeons (forever = false)
    -----------------------------------------------------------------------
    { id = "rfc",   type = "dungeon", minLevel = 13, maxLevel = 18, size = 5, forever = false, upcoming = false, fr = "Gouffre de Ragefeu",          en = "Ragefire Chasm" },
    { id = "dm",    type = "dungeon", minLevel = 15, maxLevel = 22, size = 5, forever = false, upcoming = false, fr = "Mortemines",                  en = "The Deadmines" },
    { id = "wc",    type = "dungeon", minLevel = 15, maxLevel = 22, size = 5, forever = false, upcoming = false, fr = "Cavernes des Lamentations",   en = "Wailing Caverns" },
    { id = "sfk",   type = "dungeon", minLevel = 18, maxLevel = 26, size = 5, forever = false, upcoming = false, fr = "Donjon d'Ombrecroc",          en = "Shadowfang Keep" },
    { id = "stock", type = "dungeon", minLevel = 20, maxLevel = 29, size = 5, forever = false, upcoming = false, fr = "La Prison",                   en = "The Stockade" },
    { id = "bfd",   type = "dungeon", minLevel = 20, maxLevel = 27, size = 5, forever = false, upcoming = false, fr = "Profondeurs de Brassenoire",  en = "Blackfathom Deeps" },
    { id = "gnom",  type = "dungeon", minLevel = 24, maxLevel = 34, size = 5, forever = false, upcoming = false, fr = "Gnomeregan",                  en = "Gnomeregan" },
    { id = "rfk",   type = "dungeon", minLevel = 25, maxLevel = 35, size = 5, forever = false, upcoming = false, fr = "Kraal de Tranchebauge",       en = "Razorfen Kraul" },
    { id = "sm",    type = "dungeon", minLevel = 28, maxLevel = 45, size = 5, forever = false, upcoming = false, fr = "Monastère Écarlate",          en = "Scarlet Monastery" },
    { id = "rfd",   type = "dungeon", minLevel = 35, maxLevel = 44, size = 5, forever = false, upcoming = false, fr = "Souilles de Tranchebauge",    en = "Razorfen Downs" },
    { id = "ulda",  type = "dungeon", minLevel = 35, maxLevel = 45, size = 5, forever = false, upcoming = false, fr = "Uldaman",                     en = "Uldaman" },
    { id = "zf",    type = "dungeon", minLevel = 43, maxLevel = 50, size = 5, forever = false, upcoming = false, fr = "Zul'Farrak",                  en = "Zul'Farrak" },
    { id = "mara",  type = "dungeon", minLevel = 45, maxLevel = 54, size = 5, forever = false, upcoming = false, fr = "Maraudon",                    en = "Maraudon" },
    { id = "st",    type = "dungeon", minLevel = 45, maxLevel = 55, size = 5, forever = false, upcoming = false, fr = "Temple d'Atal'Hakkar",        en = "The Temple of Atal'Hakkar" },
    { id = "brd",   type = "dungeon", minLevel = 52, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Profondeurs de Rochenoire",   en = "Blackrock Depths" },
    { id = "lbrs",  type = "dungeon", minLevel = 55, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Pic de Rochenoire Inférieur", en = "Lower Blackrock Spire" },
    { id = "ubrs",  type = "dungeon", minLevel = 55, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Pic de Rochenoire Supérieur", en = "Upper Blackrock Spire" },
    { id = "strat", type = "dungeon", minLevel = 55, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Stratholme",                  en = "Stratholme" },
    { id = "dml",   type = "dungeon", minLevel = 56, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Hache-Tripes",                en = "Dire Maul" },
    { id = "scholo",type = "dungeon", minLevel = 58, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Scholomance",                 en = "Scholomance" },

    -----------------------------------------------------------------------
    -- Raids (level 60) — Forever launch (upcoming = false)
    -----------------------------------------------------------------------
    { id = "bd",    type = "raid",    minLevel = 60, maxLevel = 60, size = 10, forever = true,  upcoming = false, fr = "Profondeurs des Saisons",    en = "Barrow Deeps" },
    { id = "hyjal", type = "raid",    minLevel = 60, maxLevel = 60, size = 20, forever = true,  upcoming = false, fr = "Sommet d'Hyjal",             en = "Hyjal Summit" },
    { id = "ony",   type = "raid",    minLevel = 60, maxLevel = 60, size = 40, forever = false, upcoming = false, fr = "Repaire d'Onyxia",           en = "Onyxia's Lair" },

    -----------------------------------------------------------------------
    -- Raids (level 60) — Later phases (upcoming = true)
    -----------------------------------------------------------------------
    { id = "mc",    type = "raid",    minLevel = 60, maxLevel = 60, size = 40, forever = false, upcoming = true,  fr = "Cœur du Magma",              en = "Molten Core" },
    { id = "bwl",   type = "raid",    minLevel = 60, maxLevel = 60, size = 40, forever = false, upcoming = true,  fr = "Repaire de l'Aile noire",    en = "Blackwing Lair" },
    { id = "zg",    type = "raid",    minLevel = 60, maxLevel = 60, size = 20, forever = false, upcoming = true,  fr = "Zul'Gurub",                  en = "Zul'Gurub" },
    { id = "aq20",  type = "raid",    minLevel = 60, maxLevel = 60, size = 20, forever = false, upcoming = true,  fr = "Ruines d'Ahn'Qiraj",         en = "Ruins of Ahn'Qiraj" },
    { id = "aq40",  type = "raid",    minLevel = 60, maxLevel = 60, size = 40, forever = false, upcoming = true,  fr = "Temple d'Ahn'Qiraj",         en = "Temple of Ahn'Qiraj" },
    { id = "naxx",  type = "raid",    minLevel = 60, maxLevel = 60, size = 40, forever = false, upcoming = true,  fr = "Naxxramas",                  en = "Naxxramas" },
}

local BY_ID = {}
local ORDER = {}
for idx, inst in ipairs(LIST) do
    BY_ID[inst.id] = inst
    ORDER[inst.id] = idx
end

Instances.LIST = LIST
Instances.BY_ID = BY_ID

local function IsFrench(locale)
    local loc = locale or ns.locale or (GetLocale and GetLocale()) or "enUS"
    return loc == "frFR"
end

function Instances:Get(id)
    if not id or id == "" then return nil end
    return BY_ID[id]
end

function Instances:IsValidId(id)
    return id ~= nil and BY_ID[id] ~= nil
end

function Instances:GetName(id, locale)
    local inst = BY_ID[id]
    if not inst then return id or "" end
    return IsFrench(locale) and inst.fr or inst.en
end

function Instances:GetLevelText(inst)
    if not inst then return "" end
    if inst.minLevel == inst.maxLevel then
        return tostring(inst.minLevel)
    end
    return string.format("%d-%d", inst.minLevel, inst.maxLevel)
end

-- Returns a newly sorted list of instances for the given type ("dungeon" or "raid").
-- Dungeons: sorted by minLevel, maxLevel, Forever first, then localized name.
-- Raids: launch raids (upcoming=false) first sorted by size, then upcoming raids in definition order.
function Instances:GetByType(kind, locale)
    local res = {}
    for _, inst in ipairs(LIST) do
        if inst.type == kind then
            res[#res + 1] = inst
        end
    end
    if kind == "dungeon" then
        local fr = IsFrench(locale)
        table.sort(res, function(a, b)
            if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end
            if a.maxLevel ~= b.maxLevel then return a.maxLevel < b.maxLevel end
            if a.forever ~= b.forever then return a.forever end
            local na = fr and a.fr or a.en
            local nb = fr and b.fr or b.en
            return na < nb
        end)
    else
        table.sort(res, function(a, b)
            if a.upcoming ~= b.upcoming then return not a.upcoming end
            if not a.upcoming and a.size ~= b.size then return a.size < b.size end
            return ORDER[a.id] < ORDER[b.id]
        end)
    end
    return res
end

-- Deduplicates, filters out unknown IDs, and sorts canonically by ID for deterministic
-- comparison (conditional slot merge) and compact wire encoding.
function Instances:NormalizeList(ids)
    local out = {}
    if type(ids) ~= "table" then return out end
    local seen = {}
    for _, id in ipairs(ids) do
        if type(id) == "string" and BY_ID[id] and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    table.sort(out)
    return out
end

-- Filters a list of instance IDs to keep only those matching the active categories bitmask.
function Instances:FilterByCats(ids, catsMask)
    local hasDungeons = ns.HasBit and ns.HasBit(catsMask or 0, ns.CAT_DUNGEONS or 2)
    local hasRaids = ns.HasBit and ns.HasBit(catsMask or 0, ns.CAT_RAIDS or 4)
    local filtered = {}
    if type(ids) ~= "table" then return filtered end
    for _, id in ipairs(ids) do
        local inst = BY_ID[id]
        if inst then
            if (inst.type == "dungeon" and hasDungeons) or (inst.type == "raid" and hasRaids) then
                filtered[#filtered + 1] = id
            end
        end
    end
    return self:NormalizeList(filtered)
end

function Instances:ListEquals(a, b)
    local na = self:NormalizeList(a)
    local nb = self:NormalizeList(b)
    if #na ~= #nb then return false end
    for i = 1, #na do
        if na[i] ~= nb[i] then return false end
    end
    return true
end

function Instances:FormatSlotSummary(catsMask, instanceIds, customText, short)
    local L = ns.L
    local parts = {}
    local dNames, rNames = {}, {}
    for _, id in ipairs(instanceIds or {}) do
        local inst = BY_ID[id]
        if inst then
            local name = self:GetName(id)
            if inst.type == "dungeon" then
                dNames[#dNames + 1] = name
            elseif inst.type == "raid" then
                rNames[#rNames + 1] = name
            end
        end
    end

    if ns.HasBit(catsMask, ns.CAT_EXP) then
        parts[#parts + 1] = short and L.EXP_SHORT or L.EXP
    end
    if ns.HasBit(catsMask, ns.CAT_DUNGEONS) then
        if #dNames > 0 then
            if short and #dNames > 2 then
                parts[#parts + 1] = string.format("%s, %s +%d", dNames[1], dNames[2], #dNames - 2)
            else
                parts[#parts + 1] = table.concat(dNames, ", ")
            end
        else
            parts[#parts + 1] = short and L.DUNGEONS_SHORT or L.DUNGEONS
        end
    end
    if ns.HasBit(catsMask, ns.CAT_RAIDS) then
        if #rNames > 0 then
            if short and #rNames > 2 then
                parts[#parts + 1] = string.format("%s, %s +%d", rNames[1], rNames[2], #rNames - 2)
            else
                parts[#parts + 1] = table.concat(rNames, ", ")
            end
        else
            parts[#parts + 1] = short and L.RAIDS_SHORT or L.RAIDS
        end
    end

    if customText and customText ~= "" then
        parts[#parts + 1] = customText
    end
    return table.concat(parts, " | ")
end
