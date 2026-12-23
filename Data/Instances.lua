-- ScheduleWoW: WoW Forever & Vanilla instances database (dungeons & raids)
-- Short compact IDs are used over the guild addon channel to stay well under 250 bytes.
local _, ns = ...

local Instances = {}
ns.Instances = Instances

local LIST = {
    -----------------------------------------------------------------------
    -- Dungeons (5 players) — New WoW Forever dungeons (forever = true)
    -----------------------------------------------------------------------
    { id = "ht",    short = "Thanes", type = "dungeon", minLevel = 13, maxLevel = 18, size = 5, forever = true,  upcoming = false, fr = "Salle des Thanes",            en = "Hall of Thanes" },
    { id = "rol",   short = "RoL",    type = "dungeon", minLevel = 15, maxLevel = 20, size = 5, forever = true,  upcoming = false, fr = "Ruines de Lordaeron",         en = "Ruins of Lordaeron" },
    { id = "exc",   short = "Excav",  type = "dungeon", minLevel = 24, maxLevel = 31, size = 5, forever = true,  upcoming = false, fr = "Site de fouilles",            en = "Excavation Site" },
    { id = "dal",   short = "Dal",    type = "dungeon", minLevel = 28, maxLevel = 33, size = 5, forever = true,  upcoming = false, fr = "Cité de Dalaran",             en = "City of Dalaran" },
    { id = "dc",    short = "DC",     type = "dungeon", minLevel = 35, maxLevel = 40, size = 5, forever = true,  upcoming = false, fr = "Cité Submergée",              en = "The Drowned City" },
    { id = "krol",  short = "Krol",   type = "dungeon", minLevel = 40, maxLevel = 45, size = 5, forever = true,  upcoming = false, fr = "Bastion Krol'dok",            en = "Krol'dok Stronghold" },
    { id = "alcaz", short = "Alcaz",  type = "dungeon", minLevel = 48, maxLevel = 53, size = 5, forever = true,  upcoming = false, fr = "Prison d'Alcaz",              en = "Alcaz Prison" },
    { id = "bmh",   short = "BMH",    type = "dungeon", minLevel = 55, maxLevel = 60, size = 5, forever = true,  upcoming = false, fr = "Repaire des Noiregueules",    en = "Blackmaw Hold" },
    { id = "st_f",  short = "Shaper", type = "dungeon", minLevel = 58, maxLevel = 60, size = 5, forever = true,  upcoming = false, fr = "Terrasse du Façonneur",       en = "Shaper's Terrace" },

    -----------------------------------------------------------------------
    -- Dungeons (5 players) — Vanilla dungeons (forever = false)
    -----------------------------------------------------------------------
    { id = "rfc",   short = "RFC",    type = "dungeon", minLevel = 13, maxLevel = 18, size = 5, forever = false, upcoming = false, fr = "Gouffre de Ragefeu",          en = "Ragefire Chasm" },
    { id = "dm",    short = "DM",     type = "dungeon", minLevel = 15, maxLevel = 22, size = 5, forever = false, upcoming = false, fr = "Mortemines",                  en = "The Deadmines" },
    { id = "wc",    short = "WC",     type = "dungeon", minLevel = 15, maxLevel = 22, size = 5, forever = false, upcoming = false, fr = "Cavernes des Lamentations",   en = "Wailing Caverns" },
    { id = "sfk",   short = "SFK",    type = "dungeon", minLevel = 18, maxLevel = 26, size = 5, forever = false, upcoming = false, fr = "Donjon d'Ombrecroc",          en = "Shadowfang Keep" },
    { id = "stock", short = "Stock",  type = "dungeon", minLevel = 20, maxLevel = 29, size = 5, forever = false, upcoming = false, fr = "La Prison",                   en = "The Stockade" },
    { id = "bfd",   short = "BFD",    type = "dungeon", minLevel = 20, maxLevel = 27, size = 5, forever = false, upcoming = false, fr = "Profondeurs de Brassenoire",  en = "Blackfathom Deeps" },
    { id = "gnom",  short = "Gnom",   type = "dungeon", minLevel = 24, maxLevel = 34, size = 5, forever = false, upcoming = false, fr = "Gnomeregan",                  en = "Gnomeregan" },
    { id = "rfk",   short = "RFK",    type = "dungeon", minLevel = 25, maxLevel = 35, size = 5, forever = false, upcoming = false, fr = "Kraal de Tranchebauge",       en = "Razorfen Kraul" },
    { id = "sm",    short = "SM",     type = "dungeon", minLevel = 28, maxLevel = 45, size = 5, forever = false, upcoming = false, fr = "Monastère Écarlate",          en = "Scarlet Monastery" },
    { id = "rfd",   short = "RFD",    type = "dungeon", minLevel = 35, maxLevel = 44, size = 5, forever = false, upcoming = false, fr = "Souilles de Tranchebauge",    en = "Razorfen Downs" },
    { id = "ulda",  short = "Ulda",   type = "dungeon", minLevel = 35, maxLevel = 45, size = 5, forever = false, upcoming = false, fr = "Uldaman",                     en = "Uldaman" },
    { id = "zf",    short = "ZF",     type = "dungeon", minLevel = 43, maxLevel = 50, size = 5, forever = false, upcoming = false, fr = "Zul'Farrak",                  en = "Zul'Farrak" },
    { id = "mara",  short = "Mara",   type = "dungeon", minLevel = 45, maxLevel = 54, size = 5, forever = false, upcoming = false, fr = "Maraudon",                    en = "Maraudon" },
    { id = "st",    short = "ST",     type = "dungeon", minLevel = 45, maxLevel = 55, size = 5, forever = false, upcoming = false, fr = "Temple d'Atal'Hakkar",        en = "The Temple of Atal'Hakkar" },
    { id = "brd",   short = "BRD",    type = "dungeon", minLevel = 52, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Profondeurs de Rochenoire",   en = "Blackrock Depths" },
    { id = "lbrs",  short = "LBRS",   type = "dungeon", minLevel = 55, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Pic de Rochenoire Inférieur", en = "Lower Blackrock Spire" },
    { id = "ubrs",  short = "UBRS",   type = "dungeon", minLevel = 55, maxLevel = 60, size = 10, forever = false, upcoming = false, fr = "Pic de Rochenoire Supérieur", en = "Upper Blackrock Spire" },
    { id = "strat", short = "Strat",  type = "dungeon", minLevel = 55, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Stratholme",                  en = "Stratholme" },
    { id = "dml",   short = "DireM",  type = "dungeon", minLevel = 56, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Hache-Tripes",                en = "Dire Maul" },
    { id = "scholo",short = "Scholo", type = "dungeon", minLevel = 58, maxLevel = 60, size = 5, forever = false, upcoming = false, fr = "Scholomance",                 en = "Scholomance" },

    -----------------------------------------------------------------------
    -- Raids (level 60) — Forever launch (upcoming = false)
    -----------------------------------------------------------------------
    { id = "bd",    short = "BD",     type = "raid",    minLevel = 60, maxLevel = 60, size = 10, forever = true,  upcoming = false, fr = "Profondeurs des Saisons",    en = "Barrow Deeps" },
    { id = "hyjal", short = "Hyjal",  type = "raid",    minLevel = 60, maxLevel = 60, size = 20, forever = true,  upcoming = false, fr = "Sommet d'Hyjal",             en = "Hyjal Summit" },
    { id = "ony",   short = "Ony",    type = "raid",    minLevel = 60, maxLevel = 60, size = 40, forever = false, upcoming = false, fr = "Repaire d'Onyxia",           en = "Onyxia's Lair" },

    -----------------------------------------------------------------------
    -- Raids (level 60) — Later phases (upcoming = true)
    -----------------------------------------------------------------------
    { id = "mc",    short = "MC",     type = "raid",    minLevel = 60, maxLevel = 60, size = 40, forever = false, upcoming = true,  fr = "Cœur du Magma",              en = "Molten Core" },
    { id = "bwl",   short = "BWL",    type = "raid",    minLevel = 60, maxLevel = 60, size = 40, forever = false, upcoming = true,  fr = "Repaire de l'Aile noire",    en = "Blackwing Lair" },
    { id = "zg",    short = "ZG",     type = "raid",    minLevel = 60, maxLevel = 60, size = 20, forever = false, upcoming = true,  fr = "Zul'Gurub",                  en = "Zul'Gurub" },
    { id = "aq20",  short = "AQ20",   type = "raid",    minLevel = 60, maxLevel = 60, size = 20, forever = false, upcoming = true,  fr = "Ruines d'Ahn'Qiraj",         en = "Ruins of Ahn'Qiraj" },
    { id = "aq40",  short = "AQ40",   type = "raid",    minLevel = 60, maxLevel = 60, size = 40, forever = false, upcoming = true,  fr = "Temple d'Ahn'Qiraj",         en = "Temple of Ahn'Qiraj" },
    { id = "naxx",  short = "Naxx",   type = "raid",    minLevel = 60, maxLevel = 60, size = 40, forever = false, upcoming = true,  fr = "Naxxramas",                  en = "Naxxramas" },
}

local BY_ID = {}
local ORDER = {}
for idx, inst in ipairs(LIST) do
    BY_ID[inst.id] = inst
    ORDER[inst.id] = idx
end

Instances.LIST = LIST
Instances.BY_ID = BY_ID

---------------------------------------------------------------------------
-- Background art (event detail header). File IDs that ship with the WoW Forever client:
-- the 16:9 loading screens of the Forever instances, the Encounter Journal lore paintings of the
-- Vanilla ones (their old loading screens carry a logo and a frame; the group finder backgrounds
-- are too dark once shaded).
---------------------------------------------------------------------------
local ART_LOADSCREEN = { -- 16:9
    ht = 7963781, rol = 7963782, exc = 7963777, dal = 7963775, dc = 7963741, krol = 7963780,
    alcaz = 7963734, bmh = 7963784, st_f = 7963783, bd = 7963774, hyjal = 7963778,
}
local ART_LORE = { -- Interface\EncounterJournal\UI-EJ-LOREBG-*: 390x336 painting in a 512x512 file
    rfc = 608250, dm = 526404, wc = 608313, sfk = 526410, stock = 608262, bfd = 608234, gnom = 608241,
    rfk = 608252, sm = 608253, rfd = 608251, ulda = 608264, zf = 608267, mara = 608248, st = 608256,
    brd = 608235, lbrs = 608236, ubrs = 1041990, strat = 608255, dml = 608239, scholo = 608254,
    mc = 1396505, bwl = 1396499, zg = 526416, aq20 = 1396510, aq40 = 1396512, naxx = 1396506,
}
-- Vertical focus of the visible band inside each painting (0 = top, 1 = bottom; default 0.5),
-- picked by eye so the subject stays in view.
local FOCUS = {
    ht = 0.45, dal = 0.45, dc = 0.45, bmh = 0.45, dm = 0.45, wc = 0.45, stock = 0.4, bfd = 0.45,
    gnom = 0.4, rfk = 0.55, rfd = 0.4, ulda = 0.4, zf = 0.45, mara = 0.2, brd = 0.4, lbrs = 0.35,
    ubrs = 0.2, strat = 0.4, scholo = 0.4, mc = 0.55, bwl = 0.4, zg = 0.45, aq20 = 0.45, aq40 = 0.4,
    naxx = 0.25,
}
local ART = {}
local function Region(file, texW, texH, l, r, t, b, shade)
    return { file = file, aspect = ((r - l) * texW) / ((b - t) * texH), l = l, r = r, t = t, b = b, shade = shade }
end
for id, file in pairs(ART_LOADSCREEN) do ART[id] = Region(file, 2992, 1684, 0, 1, 0, 1) end
-- Lore paintings: inset to leave out their torn-paper frame
for id, file in pairs(ART_LORE) do ART[id] = Region(file, 512, 512, 0.043, 0.690, 0.076, 0.573, 0.8) end
-- Onyxia has neither: Encounter Journal button (UI-EJ-DUNGEONBUTTON-Onyxia, 175x95 in a 256x128 file,
-- inset past its rounded corners)
ART.ony = Region(1396589, 256, 128, 0.02, 0.663, 0.022, 0.72, 0.8)
for id, spec in pairs(ART) do spec.focus = FOCUS[id] or 0.5 end

-- { file, aspect, l, r, t, b, focus [, shade] } (aspect of the l..r / t..b region; shade = opacity
-- of the text shade, 1 by default), or nil
function Instances:GetArt(id)
    return id and ART[id] or nil
end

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

function Instances:GetShortName(id)
    local inst = BY_ID[id]
    if not inst then return id or "" end
    return inst.short or id:upper()
end

function Instances:GetLevelText(inst)
    if not inst then return "" end
    if inst.minLevel == inst.maxLevel then
        return tostring(inst.minLevel)
    end
    return string.format("%d-%d", inst.minLevel, inst.maxLevel)
end

-- Level ranges covered by several instances, sorted, with overlapping or adjacent ones merged:
-- a level is inside one of them exactly when it fits at least one instance.
function Instances:GetLevelRanges(ids)
    local all, merged = {}, {}
    for _, id in ipairs(ids or {}) do
        local inst = BY_ID[id]
        if inst then all[#all + 1] = { minLevel = inst.minLevel, maxLevel = inst.maxLevel } end
    end
    table.sort(all, function(a, b) return a.minLevel < b.minLevel end)
    for _, r in ipairs(all) do
        local last = merged[#merged]
        if last and r.minLevel <= last.maxLevel + 1 then
            last.maxLevel = math.max(last.maxLevel, r.maxLevel)
        else
            merged[#merged + 1] = r
        end
    end
    return merged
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
