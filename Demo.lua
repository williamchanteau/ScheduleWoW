-- ScheduleWoW: Demo mode (/sw demo).
-- Swaps the guild store for an in-memory sample guild (availability slots, events, check-ins)
-- so the addon can be tried solo or screenshotted. Demo data is never written to
-- SavedVariables and never sent: Comm drops all traffic while the demo is active, then a
-- forced sync on exit catches up with anything the real guild posted meanwhile.
local _, ns = ...
local L = ns.L

local Demo = {}
ns.Demo = Demo

ns.DEMO_GUILD_KEY = "ScheduleWoW Demo"

local TANK, HEAL, DPS = ns.ROLE_TANK, ns.ROLE_HEAL, ns.ROLE_DPS
local EXP, DUNG, RAID = ns.CAT_EXP, ns.CAT_DUNGEONS, ns.CAT_RAIDS

-- name, class, level, roles. "HYBRID" is Paladin (Alliance) or Shaman (Horde).
local PLAYERS = {
    { "Aldric",  "WARRIOR", 60, TANK + DPS },
    { "Brynja",  "PRIEST",  60, HEAL },
    { "Caelum",  "MAGE",    60, DPS },
    { "Dorrin",  "HYBRID",  60, HEAL + DPS },
    { "Elowen",  "DRUID",   60, TANK + HEAL + DPS },
    { "Fennick", "ROGUE",   59, DPS },
    { "Gareth",  "HUNTER",  60, DPS },
    { "Isolde",  "WARLOCK", 58, DPS },
    { "Jorund",  "WARRIOR", 56, TANK },
    { "Kaela",   "MAGE",    53, DPS },
    { "Liora",   "PRIEST",  51, HEAL + DPS },
    { "Maelis",  "HUNTER",  44, DPS },
}

local TEXT = {
    enUS = {
        notes = { "Discord OK", "Pre-raid farm", "Need a tank", "Alt welcome" },
        raidNote = "Consumables + Discord required",
        dungNote = "Quick run, attunement",
        meeting = "Guild meeting",
        meetingNote = "Loot rules & next raids",
        leveling = "Leveling party",
        multiNote = "We pick the dungeon on the spot",
    },
    frFR = {
        notes = { "Discord OK", "Farm pré-raid", "Cherche tank", "Reroll bienvenu" },
        raidNote = "Consos + Discord obligatoires",
        dungNote = "Run rapide, harmonisation",
        meeting = "Réunion de guilde",
        meetingNote = "Règles de loot & prochains raids",
        leveling = "Soirée leveling",
        multiNote = "On choisit le donjon sur place",
    },
}

function Demo:IsActive()
    return ns.demoStore ~= nil
end

-- Small deterministic PRNG: the same sample guild every time, independent of math.random.
local seed
local function Rand()
    seed = (seed * 1103515245 + 12345) % 2147483648
    return seed / 2147483648
end
local function Pick(list) return list[math.floor(Rand() * #list) + 1] end

local function BuildStore()
    local Theme = ns.Theme
    local now = GetServerTime()
    local today = Theme.DayStart(now)
    local weekStart = Theme.WeekStart(now)
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local hybrid = (faction == "Horde") and "SHAMAN" or "PALADIN"
    local text = TEXT[ns.locale == "frFR" and "frFR" or "enUS"]
    local myClass, myLevel = ns.GetPlayerMeta()
    local me = ns.me or "Me"

    local store = { slots = {}, events = {}, rsvps = {}, online = {} }
    local rev = now - 100000
    local function NextRev()
        rev = rev + 1
        return rev
    end

    local OFFLINE_DEMO = { Isolde = true, Kaela = true, Maelis = true }
    local players = {}
    for i, p in ipairs(PLAYERS) do
        players[i] = { name = p[1], class = p[2] == "HYBRID" and hybrid or p[2], level = p[3], roles = p[4] }
        store.online[p[1]] = not OFFLINE_DEMO[p[1]]
    end

    local function AddSlot(p, day, startMin, endMin, cats, instances, customText)
        local r = NextRev()
        local id = p.name .. "@" .. r
        store.slots[id] = {
            id = id, author = p.name, class = p.class, level = p.level,
            startTs = ns.WallClock(day, startMin), endTs = ns.WallClock(day, endMin),
            roles = p.roles, cats = cats,
            instances = ns.Instances:FilterByCats(instances or {}, cats),
            customText = customText or "",
            rev = r, deleted = false, updatedAt = r,
        }
    end

    -- Guildmates: mostly evenings, plus weekend afternoons, over this week and the next.
    seed = 4242
    for d = 0, 13 do
        local day = Theme.AddDays(weekStart, d)
        local weekend = (d % 7) >= 5
        for _, p in ipairs(players) do
            if Rand() < (weekend and 0.55 or 0.42) then
                local startMin, len
                if weekend and Rand() < 0.45 then
                    startMin, len = 13 * 60 + 30 * math.floor(Rand() * 5), 120 + 30 * math.floor(Rand() * 5)
                else
                    startMin, len = 18 * 60 + 30 * math.floor(Rand() * 5), 120 + 30 * math.floor(Rand() * 6)
                end
                local cats, instances
                if p.level >= 60 then
                    cats = (Rand() < 0.5) and RAID or (DUNG + RAID)
                    instances = Pick({ {}, { "bd" }, { "hyjal" }, { "ony" }, { "bmh", "st_f" } })
                elseif p.level >= 50 then
                    cats = EXP + DUNG
                    instances = Pick({ {}, { "alcaz" }, { "bmh" }, { "brd", "lbrs" } })
                else
                    cats = EXP + DUNG
                    instances = Pick({ {}, { "krol" }, { "ulda" } })
                end
                local note = (Rand() < 0.25) and Pick(text.notes) or ""
                AddSlot(p, day, startMin, startMin + len, cats, instances, note)
            end
        end
    end

    -- My own slots (editable, draggable) on the next few days.
    local mine = { name = me, class = myClass, level = myLevel, roles = (ns.db and ns.db.lastRoles) or DPS }
    AddSlot(mine, Theme.AddDays(today, 1), 20 * 60, 23 * 60, DUNG + RAID, { "hyjal" }, "")
    AddSlot(mine, Theme.AddDays(today, 2), 19 * 60 + 30, 22 * 60 + 30, DUNG, { "bmh" }, "Discord OK")
    AddSlot(mine, Theme.AddDays(today, 5), 14 * 60, 18 * 60, EXP + DUNG, {}, "")

    local function AddEvent(author, day, startMin, endMin, instanceId, title, note, extraInstances, opts)
        local r = NextRev()
        local id = author.name .. "@" .. r
        opts = opts or {}
        local approval = opts.approval and true or false
        store.events[id] = {
            id = id, author = author.name, class = author.class, level = author.level,
            instanceId = instanceId or "", title = instanceId and "" or title,
            extraInstances = ns.NormalizeExtraInstances(instanceId, extraInstances),
            startTs = ns.WallClock(day, startMin), endTs = ns.WallClock(day, endMin),
            note = note or "",
            approval = approval,
            wantedClasses = ns.NormalizeWantedClasses(opts.wantedClasses),
            accepted = approval and ns.NormalizeAccepted(opts.accepted) or {},
            rev = r, deleted = false, updatedAt = r,
        }
        return id
    end

    local function RSVP(eventId, p, status, roles)
        local r = NextRev()
        local id = eventId .. "|" .. p.name
        store.rsvps[id] = {
            id = id, eventId = eventId, player = p.name, class = p.class, level = p.level,
            status = status, roles = (status == "no") and 0 or (roles or p.roles),
            rev = r, deleted = false, updatedAt = r,
        }
    end

    local P = {}
    for _, p in ipairs(players) do P[p.name] = p end

    -- Tomorrow: Hyjal raid organized by an officer, almost full.
    local raid = AddEvent(P.Aldric, Theme.AddDays(today, 1), 20 * 60 + 30, 23 * 60 + 30, "hyjal", nil, text.raidNote)
    RSVP(raid, P.Aldric, "yes", TANK)
    RSVP(raid, P.Jorund, "yes", TANK)
    RSVP(raid, P.Brynja, "yes", HEAL)
    RSVP(raid, P.Dorrin, "yes", HEAL)
    RSVP(raid, P.Elowen, "yes", HEAL + DPS)
    RSVP(raid, P.Caelum, "yes", DPS)
    RSVP(raid, P.Fennick, "yes", DPS)
    RSVP(raid, P.Gareth, "yes", DPS)
    RSVP(raid, P.Isolde, "maybe", DPS)
    RSVP(raid, P.Kaela, "maybe", DPS)
    RSVP(raid, P.Liora, "no")
    RSVP(raid, mine, "yes", ns.PrimaryRoleBit(mine.roles) ~= 0 and ns.PrimaryRoleBit(mine.roles) or DPS)

    -- In two days: a dungeon I organize with organizer validation & wanted classes.
    local dung = AddEvent(mine, Theme.AddDays(today, 2), 21 * 60, 23 * 60, "bmh", nil, text.dungNote, nil, {
        approval = true,
        wantedClasses = ns.CLASS_BIT.MAGE + ns.CLASS_BIT.PRIEST,
        accepted = { me, P.Jorund.name, P.Liora.name },
    })
    RSVP(dung, mine, "yes", ns.PrimaryRoleBit(mine.roles) ~= 0 and ns.PrimaryRoleBit(mine.roles) or DPS)
    RSVP(dung, P.Jorund, "yes", TANK)
    RSVP(dung, P.Liora, "yes", HEAL)
    RSVP(dung, P.Caelum, "yes", DPS)
    RSVP(dung, P.Fennick, "yes", DPS)
    RSVP(dung, P.Kaela, "maybe", DPS)

    -- Same evening, at the same time: a second group with a choice of dungeons.
    local multi = AddEvent(P.Gareth, Theme.AddDays(today, 2), 21 * 60, 23 * 60 + 30, "brd", nil, text.multiNote, { "lbrs", "st_f" })
    RSVP(multi, P.Gareth, "yes", DPS)
    RSVP(multi, P.Elowen, "yes", TANK + HEAL)
    RSVP(multi, P.Dorrin, "yes", HEAL + DPS)
    RSVP(multi, P.Caelum, "maybe", DPS)

    -- Later this week / next week.
    local meeting = AddEvent(P.Dorrin, Theme.AddDays(today, 3), 19 * 60, 20 * 60, nil, text.meeting, text.meetingNote)
    RSVP(meeting, P.Dorrin, "yes", HEAL)
    RSVP(meeting, P.Aldric, "yes", TANK)
    RSVP(meeting, P.Gareth, "maybe", DPS)

    local ony = AddEvent(P.Elowen, Theme.AddDays(today, 4), 20 * 60, 22 * 60 + 30, "ony", nil, text.raidNote)
    RSVP(ony, P.Elowen, "yes", HEAL)
    RSVP(ony, P.Aldric, "yes", TANK)
    RSVP(ony, P.Caelum, "yes", DPS)
    RSVP(ony, P.Isolde, "yes", DPS)
    RSVP(ony, P.Brynja, "maybe", HEAL)

    local bd = AddEvent(P.Gareth, Theme.AddDays(today, 6), 15 * 60, 18 * 60, "bd", nil, "")
    RSVP(bd, P.Gareth, "yes", DPS)
    RSVP(bd, P.Jorund, "yes", TANK)
    RSVP(bd, P.Liora, "yes", HEAL)

    AddEvent(P.Liora, Theme.AddDays(today, 5), 14 * 60, 17 * 60, nil, text.leveling, "")

    return store
end

-- Dialogs, toasts (Undo) and the selected event hold records of the store being left:
-- close them so nothing from one data set is saved or re-sent into the other.
local function ResetUI()
    local UI = ns.UI
    if UI then
        if UI.CloseDialogs then UI:CloseDialogs() end
        if UI.CancelDrags then UI:CancelDrags() end
        if UI.toast then UI.toast:Hide() end
    end
    if ns.EventsUI then ns.EventsUI.selectedEventId = nil end
end

local savedPrefs

function Demo:Start()
    if self:IsActive() then return end
    ResetUI()
    -- Editing demo slots updates the "last used" roles / activities: restore them on exit.
    savedPrefs = ns.db and { lastRoles = ns.db.lastRoles, lastCats = ns.db.lastCats }
    ns.demoStore = BuildStore()
    ns.Print(L.DEMO_ON)
    -- Open the planner so the sample guild is visible right away.
    if ns.UI and ns.UI.Create and ns.UI.Toggle then
        ns.UI:Create()
        if ns.UI.frame and not ns.UI.frame:IsShown() then
            ns.UI:Toggle()
        elseif ns.UI.Refresh then
            ns.UI:Refresh()
        end
    else
        ns:Refresh()
    end
end

function Demo:Stop()
    if not self:IsActive() then return end
    ResetUI()
    ns.demoStore = nil
    if savedPrefs and ns.db then
        ns.db.lastRoles, ns.db.lastCats = savedPrefs.lastRoles, savedPrefs.lastCats
    end
    savedPrefs = nil
    ns.Print(L.DEMO_OFF)
    if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() and ns.UI.Refresh then
        ns.UI:Refresh()
    else
        ns:Refresh()
    end
    if ns.Comm then ns.Comm:Hello(true) end
end

function Demo:Toggle()
    if self:IsActive() then self:Stop() else self:Start() end
end
