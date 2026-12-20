-- ScheduleWoW v0.7: Out-of-game multi-client simulation, adversarial security & UI test suite
-- Compatible with Lua 5.1, LuaJIT, Lua 5.3, Lua 5.4, and Fengari.
--
-- Verifies:
--   1. v0.1 -> v0.2 SavedVariables migration (and idempotency)
--   2. Sync of availability slots with multi-roles, class, level, specific instances & custom text
--   3. Conditional merge (merge when strictly identical; stay separate & side-by-side otherwise)
--   4. Event create / edit / delete + author permission enforcement + spoof rejection
--   5. Concurrent check-ins from 3 clients on the same event without overwrite or double-counting
--   6. Automatic pruning of past events, associated RSVPs, past slots, and orphan RSVPs
--   7. Strict <= 250-byte guarantee on EVERY emitted packet (including chunked worst-case records)
--      + combat lockdown queueing
--   8. Instances DB completeness (FR/EN, sorting, Forever & upcoming flags) + GroupInvite auto-raid

local MAX_WIRE_BYTES = 250

---------------------------------------------------------------------------
-- Pure-Lua Bitwise Fallback (for Lua 5.1/5.3/5.4 environments without bit lib)
---------------------------------------------------------------------------
local bitCompat = _G.bit
if not bitCompat then
    bitCompat = {}
    function bitCompat.band(a, b)
        local res, p = 0, 1
        while a > 0 and b > 0 do
            if (a % 2 == 1) and (b % 2 == 1) then res = res + p end
            a = math.floor(a / 2)
            b = math.floor(b / 2)
            p = p * 2
        end
        return res
    end
    function bitCompat.bor(a, b)
        local res, p = 0, 1
        while a > 0 or b > 0 do
            if (a % 2 == 1) or (b % 2 == 1) then res = res + p end
            a = math.floor(a / 2)
            b = math.floor(b / 2)
            p = p * 2
        end
        return res
    end
end

local function strsplitCompat(sep, str)
    local out = {}
    local start = 1
    while true do
        local pos = str:find(sep, start, true)
        if not pos then
            out[#out + 1] = str:sub(start)
            break
        end
        out[#out + 1] = str:sub(start, pos - 1)
        start = pos + 1
    end
    local unpackFn = unpack or table.unpack
    return unpackFn(out)
end

local function strtrimCompat(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function wipeCompat(t)
    for k in pairs(t) do t[k] = nil end
    return t
end

local function ReadAll(path)
    local f, err = io.open(path, "rb")
    assert(f, "Failed to open " .. tostring(path) .. ": " .. tostring(err))
    local data = f:read("*a")
    f:close()
    return data
end

local function LoadInEnv(path, env)
    local code = ReadAll(path)
    if setfenv then
        local fn, err = loadstring(code, "@" .. path)
        assert(fn, "Compile error in " .. path .. ": " .. tostring(err))
        setfenv(fn, env)
        return fn
    else
        local fn, err = load(code, "@" .. path, "t", env)
        assert(fn, "Compile error in " .. path .. ": " .. tostring(err))
        return fn
    end
end

---------------------------------------------------------------------------
-- Simulated WoW Forever Network Bus & Clock
---------------------------------------------------------------------------
local Bus = {
    nowServer = 1764100000, -- fixed deterministic server timestamp
    nowMono = 100.0,        -- GetTime()
    clients = {},
    allSentPackets = {},
    maxPacketBytes = 0,
    guildMembers = {},
    guildRanks = {}, -- name -> rank index (0 = Guild Master), default 3
    guildOnline = {}, -- name -> false when explicitly offline (default true)
}

function Bus:Reset()
    self.nowServer = 1764100000
    self.nowMono = 100.0
    self.clients = {}
    self.allSentPackets = {}
    self.maxPacketBytes = 0
    self.guildMembers = {}
    self.guildRanks = {}
    self.guildOnline = {}
end

function Bus:Advance(sec)
    self.nowServer = self.nowServer + math.floor(sec)
    self.nowMono = self.nowMono + sec
    for _, c in ipairs(self.clients) do
        c:TickTimers()
    end
end

function Bus:Deliver(senderClient, prefix, msg, channel, target)
    assert(type(msg) == "string", "Wire message must be a string")
    local len = #msg
    if len > self.maxPacketBytes then self.maxPacketBytes = len end
    self.allSentPackets[#self.allSentPackets + 1] = {
        from = senderClient.name,
        channel = channel,
        target = target,
        msg = msg,
        bytes = len,
    }
    assert(len <= MAX_WIRE_BYTES,
        string.format("PACKET EXCEEDED %d BYTES (%d bytes): %s", MAX_WIRE_BYTES, len, msg))

    -- Simulate Forever client appending -RealmName to sender on delivery (tested normalization!)
    local wireSender = senderClient.name .. "-ForeverRealm"
    for _, peer in ipairs(self.clients) do
        if peer.online then
            if channel == "GUILD" then
                peer.ns.Comm:OnMessage(prefix, msg, "GUILD", wireSender)
            elseif channel == "WHISPER" and target == peer.name then
                peer.ns.Comm:OnMessage(prefix, msg, "WHISPER", wireSender)
            end
        end
    end
end

function Bus:FlushAll(maxSteps)
    maxSteps = maxSteps or 160
    for _ = 1, maxSteps do
        for _, c in ipairs(self.clients) do
            if c.online then
                c:TickTimers()
            end
        end
        local anyPending = false
        for _, c in ipairs(self.clients) do
            if c.online and (c.ns.Comm:QueueSize() > 0 or #c.afterTimers > 0) then
                anyPending = true
                break
            end
        end
        if not anyPending then break end
        self.nowMono = self.nowMono + 0.5
        self.nowServer = self.nowServer + 1
    end
end

---------------------------------------------------------------------------
-- Isolated Simulated WoW Client Factory
---------------------------------------------------------------------------
local function CreateClient(cfg)
    local client = {
        name = cfg.name,
        class = cfg.class or "WARRIOR",
        level = cfg.level or 60,
        locale = cfg.locale or "frFR",
        guild = cfg.guild or "Les Gardiens",
        faction = cfg.faction or "Alliance",
        online = cfg.online ~= false,
        inCombat = false,
        inGroup = false,
        inRaid = false,
        isLeader = true,
        groupMembers = {},
        invitesSent = {},
        chatSent = {},
        raidConversions = 0,
        logs = {},
        tickers = {},
        afterTimers = {},
        frames = {},
    }

    local ns = {}
    client.ns = ns

    local ALLOWED_GLOBALS = {
        ScheduleWoWDB = true,
        SLASH_SCHEDULEWOW1 = true,
        SLASH_SCHEDULEWOW2 = true,
        BINDING_HEADER_SCHEDULEWOW = true,
        BINDING_NAME_SCHEDULEWOW_TOGGLE = true,
    }
    local rawEnv = {}
    local env = setmetatable(rawEnv, {
        __index = _G,
        __newindex = function(t, k, v)
            if not ALLOWED_GLOBALS[k] and not client._allowMockGlobal then
                local info = debug and debug.getinfo and debug.getinfo(2, "S")
                local src = info and info.source or ""
                if not src:find("test_sync.lua", 1, true) then
                    error("Unexpected global write in addon code (" .. src .. "): " .. tostring(k), 2)
                end
            end
            rawset(t, k, v)
        end,
    })
    client._allowMockGlobal = true
    env._G = env
    env.bit = bitCompat
    env.date = os.date
    env.time = os.time
    env.strsplit = strsplitCompat
    env.strtrim = strtrimCompat
    env.wipe = wipeCompat
    env.ScheduleWoWDB = cfg.initialDB
    env.SlashCmdList = {}
    env.UISpecialFrames = {}
    env.Enum = {
        SendAddonMessageResult = {
            Success = 0,
            InvalidPrefix = 1,
            InvalidMessage = 2,
            AddonMessageThrottle = 3,
            InvalidChatType = 4,
            NotInGroup = 5,
            TargetRequired = 6,
            InvalidChannel = 7,
            ChannelThrottle = 8,
            GeneralError = 9,
            NotInGuild = 10,
        },
    }

    env.print = function(s) client.logs[#client.logs + 1] = tostring(s) end
    env.SendChatMessage = function(msg, chatType)
        client.chatSent[#client.chatSent + 1] = { msg = msg, chatType = chatType }
    end
    env.GetTime = function() return Bus.nowMono end
    env.GetServerTime = function() return Bus.nowServer end
    env.GetLocale = function() return client.locale end
    local iface = cfg.interface or 16001
    env.GetBuildInfo = function() return "1.15.0", tostring(iface), "Nov 2026", iface end
    env.GetNormalizedRealmName = function() return cfg.realm or "ForeverRealm" end
    env.InCombatLockdown = function() return client.inCombat end
    env.IsInGuild = function() return client.guild ~= nil end
    env.GetGuildInfo = function() return client.guild end
    -- Forever: UnitName("player") is the first name only; senders and the roster use the full name.
    env.UnitName = function(unit)
        if unit == "player" then return (client.name:match("^(%S+)")) end
        local idx = unit:match("^party(%d+)$")
        if idx then return client.groupMembers[tonumber(idx)] end
        idx = unit:match("^raid(%d+)$")
        if idx then return client.groupMembers[tonumber(idx)] end
        return nil
    end
    env.UnitClass = function() return client.class, client.class end
    env.UnitLevel = function() return client.level end
    env.UnitFactionGroup = function() return client.faction end
    env.UnitIsGroupLeader = function() return client.isLeader end
    env.IsInGroup = function() return client.inGroup or client.inRaid end
    env.IsInRaid = function() return client.inRaid end
    env.GetNumGroupMembers = function()
        if not client.inGroup and not client.inRaid then return 0 end
        return 1 + #client.groupMembers
    end
    env.GetNumGuildMembers = function() return #Bus.guildMembers end
    local RANK_NAMES = { "Maître", "Officier", "Vétéran", "Membre", "Recrue" }
    env.UnitGUID = function(unit)
        if unit == "player" then return "Player-1-" .. client.name end
        return nil
    end
    env.GetGuildRosterInfo = function(i)
        local name = Bus.guildMembers[i]
        if not name then return nil end
        local idx = Bus.guildRanks[name] or 3
        local isOnline = (Bus.guildOnline[name] ~= false)
        -- Forever roster entries carry the realm suffix like addon message senders.
        return name .. "-ForeverRealm", RANK_NAMES[idx + 1], idx, 60, "", "", "", "", isOnline, 0, "WARRIOR",
            0, 0, false, false, 0, "Player-1-" .. name
    end
    env.GuildControlGetNumRanks = function() return #RANK_NAMES end
    env.GuildControlGetRankName = function(i) return RANK_NAMES[i] end

    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        SendAddonMessage = function(prefix, msg, channel, target)
            Bus:Deliver(client, prefix, msg, channel, target)
            return 0
        end,
    }
    env.C_GuildInfo = { GuildRoster = function() end }
    env.C_PartyInfo = {
        InviteUnit = function(name)
            client.invitesSent[#client.invitesSent + 1] = name
        end,
        ConvertToRaid = function()
            client.raidConversions = client.raidConversions + 1
            client.inRaid = true
        end,
    }
    env.C_Timer = {
        After = function(delay, fn)
            client.afterTimers[#client.afterTimers + 1] = { due = Bus.nowMono + delay, fn = fn }
        end,
        NewTicker = function(interval, fn)
            local tk = { interval = interval, nextRun = Bus.nowMono + interval, fn = fn, cancelled = false }
            function tk:Cancel() self.cancelled = true end
            client.tickers[#client.tickers + 1] = tk
            return tk
        end,
    }
    env.CreateFrame = function()
        local fr = { events = {}, scripts = {} }
        function fr:RegisterEvent(e) self.events[e] = true end
        function fr:SetScript(k, fn) self.scripts[k] = fn end
        client.frames[#client.frames + 1] = fr
        return fr
    end

    function client:FireEvent(event, ...)
        for _, fr in ipairs(self.frames) do
            if fr.events[event] and fr.scripts.OnEvent then
                fr.scripts.OnEvent(fr, event, ...)
            end
        end
    end

    function client:TickTimers()
        local due = {}
        local remain = {}
        for _, t in ipairs(self.afterTimers) do
            if Bus.nowMono >= t.due then
                due[#due + 1] = t.fn
            else
                remain[#remain + 1] = t
            end
        end
        self.afterTimers = remain
        for _, fn in ipairs(due) do fn() end

        for _, tk in ipairs(self.tickers) do
            if not tk.cancelled and Bus.nowMono >= tk.nextRun then
                tk.nextRun = Bus.nowMono + tk.interval
                tk.fn()
            end
        end
    end

    client.env = env
    client._allowMockGlobal = false

    -- Load real addon modules in exact TOC order
    local files = {
        "Locales.lua",
        "Data/Instances.lua",
        "Core.lua",
        "Comm.lua",
        "Demo.lua",
        "UI_Theme.lua",
    }
    for _, file in ipairs(files) do
        local fn = LoadInEnv(file, env)
        fn("ScheduleWoW", ns)
    end

    Bus.clients[#Bus.clients + 1] = client
    local found = false
    for _, m in ipairs(Bus.guildMembers) do
        if m == client.name then found = true break end
    end
    if not found then Bus.guildMembers[#Bus.guildMembers + 1] = client.name end

    -- Simulate addon load & login
    client:FireEvent("ADDON_LOADED", "ScheduleWoW")
    client:FireEvent("GUILD_ROSTER_UPDATE")
    client:FireEvent("PLAYER_LOGIN")
    return client
end

---------------------------------------------------------------------------
-- Test Runner Harness
---------------------------------------------------------------------------
local passed, failed = 0, 0
local function RunTest(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print("[PASS] " .. name)
    else
        failed = failed + 1
        print("[FAIL] " .. name .. "\n  -> " .. tostring(err))
    end
end

local function CountTable(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

local function CountActive(t)
    local n = 0
    for _, v in pairs(t or {}) do
        if not v.deleted then n = n + 1 end
    end
    return n
end

---------------------------------------------------------------------------
-- TEST 1: v0.1 -> v0.2 SavedVariables Migration
---------------------------------------------------------------------------
RunTest("1. Migration v0.1 -> v0.2 SavedVariables", function()
    Bus:Reset()
    local now = Bus.nowServer
    local v1DB = {
        lastMask = 6,
        lastRev = now - 50,
        minimap = { angle = 142, hide = false },
        guilds = {
            ["Les Gardiens|Alliance"] = {
                slots = {
                    ["Arthur Pendragon@1764099900"] = {
                        author = "Arthur Pendragon",
                        cid = 1764099900,
                        rev = 1764099900,
                        s = now + 3600,
                        e = now + 10800,
                        mask = 6,
                    },
                    ["Claire Lumiere@1764099910"] = {
                        author = "Claire Lumiere",
                        cid = 1764099910,
                        rev = 1764099920,
                        s = now + 7200,
                        e = now + 14400,
                        mask = 2,
                        del = true,
                    },
                },
            },
        },
    }

    local c1 = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60, initialDB = v1DB })
    local db = c1.ns.db
    assert(db.schemaVersion == 2, "schemaVersion must be 2")
    assert(db.lastCats == 6, "lastCats must migrate from lastMask=6")
    assert(db.lastMask == nil, "obsolete lastMask must be removed")
    assert(db.lastRoles == 4, "lastRoles must default to DPS (4)")
    assert(db.minimap.angle == 142, "minimap position must be preserved")

    local g = c1.ns:GuildStore()
    assert(c1.ns:GuildKey() == "Les Gardiens|Alliance|ForeverRealm", "GuildKey must include realm")
    assert(db.guilds["Les Gardiens|Alliance"] == nil and db.guilds["Les Gardiens|Alliance|ForeverRealm"] == g,
        "legacy 2-part guild key must migrate seamlessly to realm-qualified key")
    assert(type(g.events) == "table" and type(g.rsvps) == "table", "events and rsvps collections must be created")

    local s1 = g.slots["Arthur Pendragon@1764099900"]
    assert(s1 ~= nil, "active v0.1 slot must survive migration")
    assert(s1.startTs == now + 3600 and s1.endTs == now + 10800, "s/e must map to startTs/endTs")
    assert(s1.cats == 6 and s1.roles == 0, "cats/roles must migrate cleanly")
    assert(s1.deleted == false and s1.customText == "" and #s1.instances == 0, "v2 defaults must exist")

    local s2 = g.slots["Claire Lumiere@1764099910"]
    assert(s2 ~= nil and s2.deleted == true, "tombstone del=true must map to deleted=true")

    -- Idempotency check
    c1.ns:InitDB()
    assert(c1.ns.db.schemaVersion == 2 and c1.ns:Slots()["Arthur Pendragon@1764099900"].cats == 6,
        "InitDB must be idempotent")
end)

---------------------------------------------------------------------------
-- TEST 2: Multi-role, Class, Level, Instances & Custom Text Sync (3 Clients)
---------------------------------------------------------------------------
RunTest("2. 3-Client Sync of Slots (roles, class, level, instances, customText)", function()
    Bus:Reset()
    local c1 = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60 })
    local c2 = CreateClient({ name = "Claire Lumiere",   class = "PRIEST",  level = 60 })
    local c3 = CreateClient({ name = "Vex Ombrelame",    class = "ROGUE",   level = 58, online = false })
    -- Refresh rosters on all clients so everyone recognizes guildmates
    for _, c in ipairs({ c1, c2, c3 }) do c:FireEvent("GUILD_ROSTER_UPDATE") end

    local now = Bus.nowServer
    local s1 = c1.ns:AddMySlot(now + 3600, now + 10800, {
        roles = c1.ns.ROLE_TANK + c1.ns.ROLE_DPS,
        cats = c1.ns.CAT_DUNGEONS + c1.ns.CAT_RAIDS,
        instances = { "bmh", "st_f", "bd", "hyjal" },
        customText = "Vocal ~ 20h30 ^ consos !",
    })
    assert(s1 ~= nil and s1.class == "WARRIOR" and s1.level == 60, "auto-captured class/level on slot")

    local s2 = c2.ns:AddMySlot(now + 7200, now + 14400, {
        roles = c2.ns.ROLE_HEAL,
        cats = c2.ns.CAT_EXP + c2.ns.CAT_DUNGEONS,
        instances = { "alcaz", "krol" },
        customText = "",
    })
    assert(s2 ~= nil and s2.class == "PRIEST" and s2.level == 60)

    Bus:FlushAll()

    -- Verify c2 received c1's slot with all metadata intact
    local c2s1 = c2.ns:Slots()[s1.id]
    assert(c2s1 ~= nil, "c2 must receive c1's slot")
    assert(c2s1.class == "WARRIOR" and c2s1.level == 60, "class/level must sync")
    assert(c2s1.roles == 5 and c2s1.cats == 6, "roles/cats bitmasks must sync")
    assert(c2s1.customText == "Vocal ~ 20h30 ^ consos !", "customText with delimiters must round-trip losslessly")
    assert(c2.ns.Instances:ListEquals(c2s1.instances, { "bd", "bmh", "hyjal", "st_f" }), "instances must sync")

    -- Now Client 3 comes online and syncs via GUILD Hello -> WHISPER relays
    c3.online = true
    c3.ns.Comm:Hello(true)
    Bus:FlushAll()

    assert(c3.ns:Slots()[s1.id] ~= nil, "offline c3 must catch up c1's slot on login")
    assert(c3.ns:Slots()[s2.id] ~= nil, "offline c3 must catch up c2's slot on login")
    assert(c3.ns:Slots()[s1.id].customText == "Vocal ~ 20h30 ^ consos !", "c3 relayed customText must match")
    assert(c3.ns:Slots()[s2.id].class == "PRIEST" and c3.ns:Slots()[s2.id].roles == 2, "c3 relayed metadata must match")
end)

---------------------------------------------------------------------------
-- TEST 3: Conditional Merge & Side-by-Side Lane Layout
---------------------------------------------------------------------------
RunTest("3. Conditional Slot Merge & Side-by-Side Layout", function()
    Bus:Reset()
    local c1 = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60 })
    local c2 = CreateClient({ name = "Claire Lumiere",   class = "PRIEST",  level = 60 })
    for _, c in ipairs({ c1, c2 }) do c:FireEvent("GUILD_ROSTER_UPDATE") end

    local base = Bus.nowServer + 3600

    -- Slot A: [base, base+2h], Tank+DPS, Dungeons, {bmh, st_f}, "speedrun"
    local sA = c1.ns:AddMySlot(base, base + 7200, {
        roles = 5, cats = 2, instances = { "bmh", "st_f" }, customText = "speedrun",
    })
    assert(CountActive(c1.ns:Slots()) == 1)

    -- Slot B: touching [base+2h, base+3h] with STRICTLY IDENTICAL criteria (different instance order!)
    local sB = c1.ns:AddMySlot(base + 7200, base + 10800, {
        roles = 5, cats = 2, instances = { "st_f", "bmh" }, customText = "speedrun",
    })
    assert(CountActive(c1.ns:Slots()) == 1, "identical touching slots MUST merge into 1 active slot")
    assert(sA.deleted == true, "absorbed slot must become tombstone")
    assert(sB.startTs == base and sB.endTs == base + 10800, "merged slot must span 3 hours")

    -- Slot C: overlapping [base+1h, base+3.5h] with DIFFERENT roles (Tank only) -> MUST NOT merge
    c1.ns:AddMySlot(base + 3600, base + 12600, {
        roles = 1, cats = 2, instances = { "bmh", "st_f" }, customText = "speedrun",
    })
    assert(CountActive(c1.ns:Slots()) == 2, "different roles must NOT merge")

    -- Slot D: overlapping with DIFFERENT instances -> MUST NOT merge
    c1.ns:AddMySlot(base, base + 7200, {
        roles = 5, cats = 2, instances = { "scholo" }, customText = "speedrun",
    })
    assert(CountActive(c1.ns:Slots()) == 3, "different instances must NOT merge")

    -- Slot E: overlapping with DIFFERENT customText -> MUST NOT merge
    c1.ns:AddMySlot(base, base + 7200, {
        roles = 5, cats = 2, instances = { "bmh", "st_f" }, customText = "chill",
    })
    assert(CountActive(c1.ns:Slots()) == 4, "different customText must NOT merge")

    -- Verify Theme.LayoutLanes separates all 4 overlapping slots into 4 distinct side-by-side lanes
    local items = {}
    for _, r in pairs(c1.ns:Slots()) do
        if not r.deleted then
            items[#items + 1] = { id = r.id, startTs = r.startTs, endTs = r.endTs, rec = r }
        end
    end
    c1.ns.Theme.LayoutLanes(items)
    local seenLanes = {}
    for _, it in ipairs(items) do
        assert(it.numLanes == 4, "all 4 overlapping slots must report numLanes == 4")
        assert(not seenLanes[it.lane], "overlapping slots must occupy distinct lanes")
        seenLanes[it.lane] = true
    end

    -- Verify sync convergence on Client 2
    Bus:FlushAll()
    assert(CountActive(c2.ns:Slots()) == 4, "c2 must converge to exact 4 active slots")
end)

---------------------------------------------------------------------------
-- TEST 4: Event CRUD + Author Permissions + Spoof Rejection
---------------------------------------------------------------------------
RunTest("4. Event Create/Edit/Delete + Permission & Anti-Spoof Enforcement", function()
    Bus:Reset()
    local c1 = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60 })
    local c2 = CreateClient({ name = "Claire Lumiere",   class = "PRIEST",  level = 60 })
    local c3 = CreateClient({ name = "Vex Ombrelame",    class = "ROGUE",   level = 60 })
    for _, c in ipairs({ c1, c2, c3 }) do c:FireEvent("GUILD_ROSTER_UPDATE") end

    local startTs = Bus.nowServer + 7200
    local endTs = startTs + 10800
    local ev = c1.ns:AddEvent({
        instanceId = "hyjal",
        startTs = startTs,
        endTs = endTs,
        note = "Consos + harmonisation + vocal",
    })
    assert(ev ~= nil and ev.author == "Arthur Pendragon" and ev.instanceId == "hyjal")
    Bus:FlushAll()

    assert(c2.ns:Events()[ev.id] ~= nil and c3.ns:Events()[ev.id] ~= nil, "event must replicate to c2 and c3")

    -- Local permission denial: c2 tries to edit and delete c1's event
    local resEdit, errEdit = c2.ns:UpdateEvent(ev.id, { note = "Hacked!" })
    assert(resEdit == nil and errEdit == "not_author", "non-author edit MUST fail")
    local resDel, errDel = c2.ns:DeleteEvent(ev.id)
    assert(resDel == false and errDel == "not_author", "non-author delete MUST fail")

    -- Network spoof denial: c2 crafts a direct 2V packet pretending to be Arthur Pendragon with huge rev
    local _, eid = c1.ns.ParseOwnedId(ev.id)
    local fakeRev = ev.rev + 500
    local forgedPayload = table.concat({
        "Arthur Pendragon",
        string.format("%s", "zzzz"), -- unused; build exact valid base36 below
    }, "^")
    -- Let's construct a valid-format forged 2V packet directly using Arthur's real eid and higher rev:
    local function toB36(n)
        local chars = "0123456789abcdefghijklmnopqrstuvwxyz"
        local out = {}
        while n > 0 do
            out[#out + 1] = chars:sub((n % 36) + 1, (n % 36) + 1)
            n = math.floor(n / 36)
        end
        local r = {}
        for i = #out, 1, -1 do r[#r + 1] = out[i] end
        return table.concat(r)
    end
    forgedPayload = "2V~" .. table.concat({
        "Arthur Pendragon", toB36(eid), toB36(fakeRev), "WA", "60", "ony", "",
        toB36(startTs), toB36(7200), "Spoofed!", "0", "0",
    }, "^")

    -- Direct spoof on GUILD -> MUST be rejected (sender Claire Lumiere ~= author Arthur Pendragon)
    c3.ns.Comm:OnMessage(c3.ns.PREFIX, forgedPayload, "GUILD", "Claire Lumiere-ForeverRealm")
    assert(c3.ns:Events()[ev.id].instanceId == "hyjal" and c3.ns:Events()[ev.id].note == "Consos + harmonisation + vocal",
        "direct spoofed 2V on GUILD MUST be rejected")

    -- Relay spoof on GUILD -> MUST be rejected (relays forbidden on GUILD)
    local forgedRelay = "2v" .. forgedPayload:sub(3)
    c3.ns.Comm:OnMessage(c3.ns.PREFIX, forgedRelay, "GUILD", "Claire Lumiere-ForeverRealm")
    assert(c3.ns:Events()[ev.id].instanceId == "hyjal", "relayed 2v on GUILD MUST be rejected")

    -- Unsolicited relay spoof on WHISPER outside sync window -> MUST be rejected
    Bus:Advance(120) -- expire any initial login sync window
    c3.ns.Comm:OnMessage(c3.ns.PREFIX, forgedRelay, "WHISPER", "Claire Lumiere-ForeverRealm")
    assert(c3.ns:Events()[ev.id].instanceId == "hyjal", "unsolicited relay 2v outside sync window MUST be rejected")

    -- Legitimate edit by author c1 -> MUST succeed and sync to c2 & c3
    local updated = c1.ns:UpdateEvent(ev.id, { note = "Départ 20h45 pile !" })
    assert(updated ~= nil and updated.note == "Départ 20h45 pile !")
    Bus:FlushAll()
    assert(c2.ns:Events()[ev.id].note == "Départ 20h45 pile !", "c2 must receive author edit")
    assert(c3.ns:Events()[ev.id].note == "Départ 20h45 pile !", "c3 must receive author edit")

    -- Custom event creation + deletion by c2
    local ev2 = c2.ns:AddEvent({ title = "PvP Strangleronce", startTs = startTs + 86400, endTs = endTs + 86400 })
    assert(ev2 ~= nil and c2.ns.GetEventTitle(ev2) == "PvP Strangleronce")
    Bus:FlushAll()
    assert(c1.ns:Events()[ev2.id] ~= nil)

    assert(c2.ns:DeleteEvent(ev2.id) == true, "author c2 must be able to delete own event")
    Bus:FlushAll()
    assert(c1.ns:Events()[ev2.id].deleted == true and c3.ns:Events()[ev2.id].deleted == true,
        "event deletion tombstone must propagate")
end)

---------------------------------------------------------------------------
-- TEST 5: Concurrent 3-Client Check-ins (No Overwrite, No Double-Count)
---------------------------------------------------------------------------
RunTest("5. Concurrent 3-Client Check-ins on Same Event", function()
    Bus:Reset()
    local c1 = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60 })
    local c2 = CreateClient({ name = "Claire Lumiere",   class = "PRIEST",  level = 60 })
    local c3 = CreateClient({ name = "Vex Ombrelame",    class = "ROGUE",   level = 59 })
    for _, c in ipairs({ c1, c2, c3 }) do c:FireEvent("GUILD_ROSTER_UPDATE") end

    local ev = c1.ns:AddEvent({
        instanceId = "bd",
        startTs = Bus.nowServer + 7200,
        endTs = Bus.nowServer + 18000,
        note = "Profondeurs des Saisons 10j",
    })
    Bus:FlushAll()

    -- Simultaneous check-ins BEFORE flushing network
    local r1 = c1.ns:SetMyRSVP(ev.id, "yes", c1.ns.ROLE_TANK + c1.ns.ROLE_DPS) -- Tank + DPS (Flex!)
    local r2 = c2.ns:SetMyRSVP(ev.id, "yes", c2.ns.ROLE_HEAL)                  -- Heal
    local r3 = c3.ns:SetMyRSVP(ev.id, "maybe", c3.ns.ROLE_DPS)                 -- Maybe DPS
    assert(r1 and r2 and r3, "all 3 local RSVPs must succeed")

    -- Now flush all queued messages across all 3 clients
    Bus:FlushAll()

    -- Verify convergence & unique headcounts on ALL 3 clients
    for _, c in ipairs({ c1, c2, c3 }) do
        local roster = c.ns:GetEventRoster(ev.id)
        assert(#roster.yes == 2, c.name .. ": unique Present count must be 2 (no multi-role double-count)")
        assert(#roster.maybe == 1, c.name .. ": Maybe count must be 1")
        assert(#roster.no == 0, c.name .. ": Absent count must be 0")
        assert(roster.roleCounts[c.ns.ROLE_TANK] == 1, "Tank primary count == 1")
        assert(roster.roleCounts[c.ns.ROLE_HEAL] == 1, "Heal primary count == 1")
        assert(roster.roleCounts[c.ns.ROLE_DPS] == 0, "DPS primary count == 0")
        assert(roster.flexCounts[c.ns.ROLE_DPS] == 1, "DPS flex count == 1 (Arthur Tank+DPS)")
        assert(roster.capabilityCounts[c.ns.ROLE_DPS] == 1, "DPS capability == 1")
    end

    -- Concurrent status & role changes + simultaneous author event edit
    c1.ns:UpdateEvent(ev.id, { note = "Mise à jour note pendant check-ins" })
    c1.ns:SetMyRSVP(ev.id, "yes", c1.ns.ROLE_TANK)        -- Arthur switches to Tank only
    c2.ns:SetMyRSVP(ev.id, "no", 0)                       -- Claire switches to Absent
    c3.ns:SetMyRSVP(ev.id, "yes", c3.ns.ROLE_DPS)         -- Vex switches Maybe -> Present DPS
    Bus:FlushAll()

    for _, c in ipairs({ c1, c2, c3 }) do
        assert(c.ns:Events()[ev.id].note == "Mise à jour note pendant check-ins", "event edit must survive concurrent RSVPs")
        local roster = c.ns:GetEventRoster(ev.id)
        assert(#roster.yes == 2 and #roster.maybe == 0 and #roster.no == 1,
            c.name .. ": updated roster counts must be 2 yes / 0 maybe / 1 no")
        assert(roster.roleCounts[c.ns.ROLE_TANK] == 1 and roster.roleCounts[c.ns.ROLE_DPS] == 1,
            "Arthur Tank + Vex DPS")
        assert(roster.flexCounts[c.ns.ROLE_DPS] == 0, "Arthur no longer flex")
    end
end)

---------------------------------------------------------------------------
-- TEST 6: Automatic Pruning of Past Events, Associated RSVPs, Slots & Orphans
---------------------------------------------------------------------------
RunTest("6. Automatic Pruning of Past Events & Associated RSVPs", function()
    Bus:Reset()
    local c1 = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60 })
    local c2 = CreateClient({ name = "Claire Lumiere",   class = "PRIEST",  level = 60 })
    local c3 = CreateClient({ name = "Vex Ombrelame",    class = "ROGUE",   level = 60 })
    for _, c in ipairs({ c1, c2, c3 }) do c:FireEvent("GUILD_ROSTER_UPDATE") end

    local now = Bus.nowServer
    -- Near-term event (ends in 2 hours) + future event (starts in 3 days)
    local nearEv = c1.ns:AddEvent({ instanceId = "ony", startTs = now + 3600, endTs = now + 7200 })
    local futureEv = c1.ns:AddEvent({ instanceId = "hyjal", startTs = now + 3 * 86400, endTs = now + 3 * 86400 + 10800 })
    local nearSlot = c1.ns:AddMySlot(now + 1800, now + 5400, { roles = 1, cats = 2 })
    Bus:FlushAll()

    c1.ns:SetMyRSVP(nearEv.id, "yes", 1)
    c2.ns:SetMyRSVP(nearEv.id, "yes", 2)
    c3.ns:SetMyRSVP(nearEv.id, "maybe", 4)
    c1.ns:SetMyRSVP(futureEv.id, "yes", 1)
    Bus:FlushAll()

    -- Inject an orphan RSVP referencing a nonexistent event
    c1.ns:RSVPs()["Ghost@999|Arthur Pendragon"] = {
        id = "Ghost@999|Arthur Pendragon",
        eventId = "Ghost@999",
        player = "Arthur Pendragon",
        class = "WARRIOR",
        level = 60,
        status = "yes",
        roles = 1,
        rev = now,
        deleted = false,
        updatedAt = now,
    }

    assert(CountTable(c1.ns:Events()) == 2 and CountTable(c1.ns:RSVPs()) == 5)

    -- Advance clock past nearEv.endTs + KEEP_AFTER_END (7200 + 3600 + 120 = 10920s)
    Bus:Advance(11000)

    for _, c in ipairs({ c1, c2, c3 }) do
        c.ns:Prune()
        assert(c.ns:Slots()[nearSlot.id] == nil, c.name .. ": expired slot must be pruned")
        assert(c.ns:Events()[nearEv.id] == nil, c.name .. ": expired event must be pruned")
        assert(c.ns:Events()[futureEv.id] ~= nil, c.name .. ": future event must remain")
        assert(CountTable(c.ns:RSVPs()) == 1, c.name .. ": only future event RSVP must remain (expired & orphan purged)")
        assert(c.ns:RSVPs()[futureEv.id .. "|Arthur Pendragon"] ~= nil, c.name .. ": future RSVP must remain")
    end
end)

---------------------------------------------------------------------------
-- TEST 7: Strict <= 250-Byte Wire Limit (Chunking Stress) + Combat Queue
---------------------------------------------------------------------------
RunTest("7. Strict <= 250-Byte Packet Cap (Chunking Stress) & Combat Queue", function()
    Bus:Reset()
    local c1 = CreateClient({ name = "Jean-Baptiste DeLaRoche", class = "PALADIN", level = 60 })
    local c2 = CreateClient({ name = "Claire Lumiere",          class = "PRIEST",  level = 60 })
    local c3 = CreateClient({ name = "Vex Ombrelame",           class = "ROGUE",   level = 60 })
    for _, c in ipairs({ c1, c2, c3 }) do c:FireEvent("GUILD_ROSTER_UPDATE") end

    -- Worst-case slot: ALL 38 instances selected + 40-char accented customText
    local allIds = {}
    for _, inst in ipairs(c1.ns.Instances.LIST) do allIds[#allIds + 1] = inst.id end
    local longCustom = "Événement spécial donjons & raids été !!"
    local bigSlot = c1.ns:AddMySlot(Bus.nowServer + 3600, Bus.nowServer + 14400, {
        roles = 7, cats = 7, instances = allIds, customText = longCustom,
    })
    assert(bigSlot ~= nil)

    -- Worst-case event: 100-char accented French note
    local longNote = "Consommables obligatoires : élixirs, flacons, potions de protection, vocal Discord prêt dès 20h15 !"
    local bigEv = c2.ns:AddEvent({
        instanceId = "hyjal",
        startTs = Bus.nowServer + 7200,
        endTs = Bus.nowServer + 18000,
        note = longNote,
    })
    assert(bigEv ~= nil)

    Bus:FlushAll()

    -- Verify lossless reassembly on peers
    local recvSlot = c3.ns:Slots()[bigSlot.id]
    assert(recvSlot ~= nil, "chunked worst-case slot must reassemble on c3")
    assert(#recvSlot.instances == 38, "all 38 instance IDs must survive chunking (got " .. #recvSlot.instances .. ")")
    assert(recvSlot.customText == longCustom, "accented customText must survive chunking")

    local recvEv = c3.ns:Events()[bigEv.id]
    assert(recvEv ~= nil and recvEv.note == longNote, "100-char accented note must survive wire transmission")

    -- Combat lockdown queueing test
    local sentBefore = #Bus.allSentPackets
    c1.inCombat = true
    local combatSlot = c1.ns:AddMySlot(Bus.nowServer + 20000, Bus.nowServer + 27200, {
        roles = 2, cats = 1,
    })
    Bus:Advance(5)
    assert(#Bus.allSentPackets == sentBefore, "NO packets may be sent while InCombatLockdown() is true")
    assert(c1.ns.Comm:QueueSize() > 0, "packets must remain queued during combat")

    c1.inCombat = false
    Bus:FlushAll()
    assert(c2.ns:Slots()[combatSlot.id] ~= nil, "queued slot must transmit cleanly after combat ends")

    -- Global assertion across all packets emitted in this test
    assert(Bus.maxPacketBytes <= MAX_WIRE_BYTES,
        "max wire packet must be <= 250 bytes, got " .. Bus.maxPacketBytes)
    print(string.format("       (verified %d packets, max wire size = %d / %d bytes)",
        #Bus.allSentPackets, Bus.maxPacketBytes, MAX_WIRE_BYTES))
end)

---------------------------------------------------------------------------
-- TEST 8: Instances DB Completeness & GroupInvite Auto-ConvertToRaid
---------------------------------------------------------------------------
RunTest("8. Instances Database (FR/EN, Forever/Upcoming) & Auto ConvertToRaid", function()
    Bus:Reset()
    local c1 = CreateClient({ name = "Leader Un", class = "WARRIOR", level = 60, locale = "frFR" })
    local inst = c1.ns.Instances
    assert(#inst.LIST == 38, "Instances DB must contain exactly 38 entries (got " .. #inst.LIST .. ")")

    local dungs = inst:GetByType("dungeon", "frFR")
    local raids = inst:GetByType("raid", "frFR")
    assert(#dungs == 29, "Must have 29 dungeons (9 Forever + 20 Vanilla)")
    assert(#raids == 9, "Must have 9 raids (3 launch + 6 upcoming)")

    -- Verify dungeons sorted by minLevel ascending
    for i = 2, #dungs do
        assert(dungs[i].minLevel >= dungs[i - 1].minLevel, "Dungeons must be sorted by level bracket")
    end
    -- Verify launch raids come before upcoming raids
    assert(raids[1].upcoming == false and raids[2].upcoming == false and raids[3].upcoming == false)
    for i = 4, 9 do
        assert(raids[i].upcoming == true, "Upcoming raids must appear at end of list")
    end
    -- Verify FR & EN localization
    assert(inst:GetName("ht", "frFR") == "Salle des Thanes" and inst:GetName("ht", "enUS") == "Hall of Thanes")
    assert(inst:GetName("bd", "frFR") == "Profondeurs des Saisons" and inst:GetName("bd", "enUS") == "Barrow Deeps")
    assert(inst:GetName("st_f", "frFR") == "Terrasse du Façonneur" and inst:GetName("st_f", "enUS") == "Shaper's Terrace")

    -- Test GroupInvite auto ConvertToRaid when > 5 present players
    local ev = c1.ns:AddEvent({ instanceId = "bd", startTs = Bus.nowServer + 3600, endTs = Bus.nowServer + 10800 })
    local names = { "Joueur Deux", "Joueur Trois", "Joueur Quatre", "Joueur Cinq", "Joueur Six", "Joueur Sept" }
    c1.ns:SetMyRSVP(ev.id, "yes", 1)
    for idx, pname in ipairs(names) do
        c1.ns:ApplyRSVP({
            id = ev.id .. "|" .. pname,
            eventId = ev.id,
            player = pname,
            class = "MAGE",
            level = 60,
            status = "yes",
            roles = 4,
            rev = Bus.nowServer + idx,
            deleted = false,
            updatedAt = Bus.nowServer + idx,
        }, pname, false)
    end

    -- Trigger "Invite all present" while solo: should invite 4 first, pause waiting for first join
    local queued = c1.ns.GroupInvite:InviteEventPresent(ev.id)
    assert(queued == 6, "Must queue 6 non-self present players")
    for _ = 1, 15 do Bus:Advance(0.4) end
    assert(#c1.invitesSent == 4, "Must invite 4 players before party cap (got " .. #c1.invitesSent .. ")")
    assert(c1.raidConversions == 0, "Cannot convert to raid while still solo")

    -- First invited player accepts -> GROUP_ROSTER_UPDATE fires -> auto ConvertToRaid -> remaining 2 invited!
    c1.inGroup = true
    c1.groupMembers = { "Joueur Deux" }
    c1:FireEvent("GROUP_ROSTER_UPDATE")
    assert(c1.raidConversions == 1 and c1.inRaid == true, "Must auto-convert to raid once 1 player joins")

    for _ = 1, 10 do Bus:Advance(0.4) end
    assert(#c1.invitesSent == 6, "Must invite remaining 2 players after raid conversion (got " .. #c1.invitesSent .. ")")
end)

---------------------------------------------------------------------------
-- Lightweight Blizzard widget mock + UI module loading (used by UI tests)
-- The animation mock is strict: unknown AnimationGroup/Animation methods error.
---------------------------------------------------------------------------
local ANIM_COMMON = { SetDuration = true, SetOrder = true, SetStartDelay = true, SetSmoothing = true }
local ANIM_KIND = {
    Alpha = { SetFromAlpha = true, SetToAlpha = true },
    Translation = { SetOffset = true },
}

local function MakeMockAnimGroup()
    local g = { _scripts = {}, _looping = "NONE", _playing = false, plays = 0 }
    function g:CreateAnimation(kind)
        assert(ANIM_KIND[kind], "unexpected animation type " .. tostring(kind))
        local a = {}
        for m in pairs(ANIM_COMMON) do a[m] = function() end end
        for m in pairs(ANIM_KIND[kind]) do a[m] = function() end end
        return a
    end
    function g:SetLooping(v)
        assert(v == "NONE" or v == "BOUNCE" or v == "REPEAT", "bad looping " .. tostring(v))
        self._looping = v
    end
    function g:SetToFinalAlpha() end
    function g:SetScript(k, fn) self._scripts[k] = fn end
    function g:IsPlaying() return self._playing end
    function g:Stop() self._playing = false end
    function g:Play()
        self.plays = self.plays + 1
        if self._looping ~= "NONE" then
            self._playing = true
            return
        end
        if self._scripts.OnFinished then self._scripts.OnFinished(self) end -- finishes instantly
    end
    return g
end

local function InstallUIMock(c)
    -- Minimal Blizzard Frame/Texture/FontString mock
    local function MakeMockWidget(objType, name)
        local w = {
            _type = objType, _name = name, _shown = true, _checked = false,
            _text = "", _scroll = 0, _w = 200, _h = 200, _level = 1, _scripts = {},
        }
        function w:GetObjectType() return self._type end
        function w:SetSize(a, b) self._w, self._h = a, b end
        function w:SetWidth(a) self._w = a end
        function w:SetHeight(b) self._h = b end
        function w:GetWidth() return self._w end
        function w:GetHeight() return self._h end
        function w:GetTop() return 600 end
        function w:GetBottom() return 100 end
        function w:GetRight() return 800 end
        function w:GetCenter() return 100, 100 end
        function w:GetEffectiveScale() return 1 end
        function w:SetPoint() end
        function w:ClearAllPoints() end
        function w:SetAllPoints() end
        function w:SetFrameStrata() end
        function w:SetFrameLevel(l) self._level = l end
        function w:GetFrameLevel() return self._level end
        function w:SetToplevel() end
        function w:SetClampedToScreen() end
        function w:SetMovable() end
        function w:EnableMouse() end
        function w:EnableMouseWheel() end
        function w:RegisterForDrag() end
        function w:RegisterForClicks() end
        function w:SetBackdrop() end
        function w:SetHighlightTexture() end
        function w:SetColorTexture() end
        function w:SetTexture(t) self._tex = t end
        function w:SetTexCoord(l, r, t, b) self._coords = { l, r, t, b } end
        function w:SetAtlas() end
        function w:SetAlpha() end
        function w:SetFontObject() end
        function w:SetNormalFontObject() end
        function w:SetHighlightFontObject() end
        function w:SetDisabledFontObject() end
        function w:SetTextColor() end
        function w:SetJustifyH() end
        function w:SetWordWrap() end
        function w:SetMaxLines() end
        function w:SetAutoFocus() end
        function w:SetMaxLetters() end
        function w:ClearFocus() end
        function w:SetEnabled() end
        function w:SetID() end
        function w:SetScrollChild() end
        -- Like the engine: SetVerticalScroll is clamped to the scroll range (0 until laid out)
        function w:SetVerticalScroll(v) self._scroll = self._range and math.min(v, self._range) or v end
        function w:GetVerticalScroll() return self._scroll end
        function w:GetVerticalScrollRange() return self._range or 100000 end
        function w:SetText(t) self._text = tostring(t or "") end
        function w:GetText() return self._text end
        function w:SetChecked(v) self._checked = v and true or false end
        function w:GetChecked() return self._checked end
        function w:IsShown() return self._shown end
        function w:Show()
            self._shown = true
            if self._scripts.OnShow then self._scripts.OnShow(self) end
        end
        function w:Hide()
            self._shown = false
            if self._scripts.OnHide then self._scripts.OnHide(self) end
        end
        function w:SetShown(v) if v then self:Show() else self:Hide() end end
        function w:SetScript(k, fn) self._scripts[k] = fn end
        function w:HookScript(k, fn)
            local prev = self._scripts[k]
            self._scripts[k] = prev and function(...) prev(...) fn(...) end or fn
        end
        function w:StartMoving() end
        function w:StopMovingOrSizing() end
        function w:CreateTexture() return MakeMockWidget("Texture") end
        function w:CreateFontString() return MakeMockWidget("FontString") end
        function w:CreateAnimationGroup() return MakeMockAnimGroup() end
        function w:SetAlpha(a) self._alpha = a end
        function w:GetAlpha() return self._alpha or 1 end
        function w:SetEnabled(v) self._enabled = v and true or false end
        function w:IsEnabled() return self._enabled ~= false end
        function w:IsMouseOver() return false end
        function w:GetLeft() return 100 end
        function w:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
        function w:GetStringWidth() return #self._text * 5 end
        function w:GetStringHeight() return 12 * math.max(1, math.ceil(#self._text * 5 / math.max(1, self._w or 200))) end
        function w:SetNormalTexture() end
        function w:SetPushedTexture() end
        function w:SetDisabledTexture() end
        function w:SetVertexColor() end
        function w:SetScale(s) self._scale = s end
        function w:GetScale() return self._scale or 1 end
        function w:SetFocus() end
        function w:HighlightText() end
        function w:SetMultiLine() end
        function w:SetShadowColor() end
        function w:SetShadowOffset() end
        function w:CreateMaskTexture() return MakeMockWidget("MaskTexture") end
        function w:AddMaskTexture() end
        if name then rawset(c.env, name, w) end
        return w
    end

    c._allowMockGlobal = true
    c.env.UIParent = MakeMockWidget("Frame", "UIParent")
    c.env.Minimap = MakeMockWidget("Frame", "Minimap")
    c.env.GameTooltip = MakeMockWidget("GameTooltip", "GameTooltip")
    c.env.GameTooltip.SetOwner = function() end
    c.env.GameTooltip.AddLine = function() end
    c.env.CreateFrame = function(t, name) return MakeMockWidget(t, name) end
    c.env.GetCursorPosition = function() return 100, 100 end
    c.env.IsMouseButtonDown = function() return false end
    c._allowMockGlobal = false

    for _, uiFile in ipairs({ "UI_Calendar.lua", "UI_Events.lua", "UI_Integration.lua" }) do
        LoadInEnv(uiFile, c.env)("ScheduleWoW", c.ns)
    end
end

---------------------------------------------------------------------------
-- TEST 9: UI Modules Smoke Test (UI_Calendar, UI_Events, UI_Integration)
--         + Complete FR/EN Localization Key Audit
---------------------------------------------------------------------------
RunTest("9. UI Smoke Test (Dispos, Events, Modals, Integration) & FR/EN Locales Audit", function()
    -- 9a. Audit every L.<KEY> reference across all addon source files in both EN and FR
    local addonFiles = {
        "Data/Instances.lua", "Core.lua", "Comm.lua", "Demo.lua",
        "UI_Theme.lua", "UI_Calendar.lua", "UI_Events.lua", "UI_Integration.lua",
    }
    for _, loc in ipairs({ "enUS", "frFR" }) do
        local env = setmetatable({ GetLocale = function() return loc end }, { __index = _G })
        local lns = {}
        LoadInEnv("Locales.lua", env)("ScheduleWoW", lns)
        for _, path in ipairs(addonFiles) do
            local src = ReadAll(path)
            for key in src:gmatch("[^%w_]L%.([A-Z][A-Z0-9_]+)") do
                assert(lns.L[key] ~= nil, string.format("Missing locale key L.%s in %s (referenced in %s)", key, loc, path))
            end
        end
    end

    -- 9b. Instantiate and exercise full UI with lightweight Blizzard Widget mock
    Bus:Reset()
    local c = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60, locale = "frFR" })
    local c2 = CreateClient({ name = "Claire Lumiere", class = "PRIEST", level = 60, locale = "frFR" })
    for _, cl in ipairs({ c, c2 }) do cl:FireEvent("GUILD_ROSTER_UPDATE") end

    -- Seed realistic slots, event, and RSVPs
    local now = Bus.nowServer
    local mySlot = c.ns:AddMySlot(now + 3600, now + 10800, {
        roles = 5, cats = 6, instances = { "bmh", "bd" }, customText = "Vocal OK",
    })
    c2.ns:AddMySlot(now + 3600, now + 14400, {
        roles = 2, cats = 2, instances = { "st_f" }, customText = "",
    })
    local ev = c.ns:AddEvent({
        instanceId = "hyjal", startTs = now + 7200, endTs = now + 18000, note = "Consos + Discord",
    })
    Bus:FlushAll()
    c.ns:SetMyRSVP(ev.id, "yes", 5)
    c2.ns:SetMyRSVP(ev.id, "maybe", 2)
    Bus:FlushAll()

    InstallUIMock(c)

    -- Exercise Integration, Dispos tab, Slot Editor, Events tab, Event Detail, Event Modal
    c.ns.Integration:Init()
    assert(c.ns.Integration.minimapButton ~= nil, "minimap button must initialize")

    c.ns.UI:Toggle()
    assert(c.ns.UI.frame:IsShown(), "main window must open")
    c.ns.UI:OpenEditor(mySlot)
    assert(c.ns.UI.editor:IsShown(), "slot editor must open for existing slot")
    c.ns.UI.editor:Hide()

    c.ns.UI:SelectTab(2)
    assert(c.ns.UI.activeTab == 2, "must switch to Events tab")
    c.ns.EventsUI.selectedEventId = ev.id
    c.ns.UI:Refresh()
    assert(c.ns.EventsUI.detailPane:IsShown(), "event detail pane must show")
    c.ns.EventsUI:OpenCreateModal()
    assert(c.ns.EventsUI.modal:IsShown(), "create event modal must open")
    c.ns.EventsUI:OpenEditModal(ev)
    assert(c.ns.EventsUI.modal.editEvent == ev, "edit event modal must load author's event")
end)

---------------------------------------------------------------------------
-- TEST 10: Review regressions (v0.2 review fixes)
--   a. WoW escape sequences (|T, |c, ||) neutralized locally and on replication
--   b. Interleaved GUILD + WHISPER summaries from one peer don't trigger a relay dump
--   c. Editing an event into the past is rejected (peers would drop it -> desync)
--   d. Invite-all stops cleanly when ConvertToRaid never lands (no endless ticker)
---------------------------------------------------------------------------
RunTest("10. Review Regressions (escapes, interleaved summaries, past edit, stuck raid convert)", function()
    Bus:Reset()
    local a = CreateClient({ name = "Alice Aube", class = "MAGE", level = 60 })
    local b = CreateClient({ name = "Bruno Brume", class = "DRUID", level = 60 })
    for _, c in ipairs({ a, b }) do c:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()

    -- (a) Escape sequences
    assert(a.ns.SanitizeText("|cffff0000Red|r || x", 40) == "/cffff0000Red/r / x", "pipes must be neutralized")
    local s0 = Bus.nowServer + 3600
    local slot = a.ns:AddMySlot(s0, s0 + 3600, { roles = 1, cats = 1, customText = "|TInterface\\Icons\\X:2000|t ok" })
    assert(slot and not slot.customText:find("|", 1, true), "local customText must not keep pipes")
    Bus:FlushAll()
    local remote = b.ns:Slots()[slot.id]
    assert(remote and remote.customText == slot.customText, "sanitized customText must replicate unchanged")
    local forgedName = "|TInterface\\Icons\\X:2000|t"
    assert(not b.ns:ApplySlot({
        id = forgedName .. "@1", author = forgedName, rev = 1, startTs = s0, endTs = s0 + 600,
        roles = 1, cats = 1, instances = {}, customText = "", level = 60,
    }, "Alice Aube", true), "relayed slot with escape codes in author name must be rejected")
    assert(not b.ns:ApplyEvent({
        id = forgedName .. "@1", author = forgedName, rev = 1, startTs = s0, endTs = s0 + 600,
        title = "x", level = 60,
    }, "Alice Aube", true), "relayed event with escape codes in author name must be rejected")

    -- (b) Interleaved summaries: b reports exactly what a has, on both channels at once
    local function B36(n)
        local digits, out = "0123456789abcdefghijklmnopqrstuvwxyz", ""
        if n <= 0 then return "0" end
        while n > 0 do
            local r = n % 36
            out = digits:sub(r + 1, r + 1) .. out
            n = math.floor(n / 36)
        end
        return out
    end
    local function SummaryFrameOf(c)
        local sum, store = {}, c.ns:GuildStore()
        local function E(o) sum[o] = sum[o] or { 0, 0, 0, 0, 0, 0 } return sum[o] end
        for _, r in pairs(store.slots) do local e = E(r.author) e[2] = e[2] + 1 if r.rev > e[1] then e[1] = r.rev end end
        for _, r in pairs(store.events) do local e = E(r.author) e[4] = e[4] + 1 if r.rev > e[3] then e[3] = r.rev end end
        for _, r in pairs(store.rsvps) do local e = E(r.player) e[6] = e[6] + 1 if r.rev > e[5] then e[5] = r.rev end end
        local parts = { "2S" }
        for o, e in pairs(sum) do
            parts[#parts + 1] = string.format("%s=%s.%d:%s.%d:%s.%d", o, B36(e[1]), e[2], B36(e[3]), e[4], B36(e[5]), e[6])
        end
        return table.concat(parts, "~")
    end
    local frame = SummaryFrameOf(a)
    local wire = "Bruno Brume-ForeverRealm"
    local before = #Bus.allSentPackets
    a.ns.Comm:OnMessage("SchedWoW", frame, "GUILD", wire)
    a.ns.Comm:OnMessage("SchedWoW", frame, "WHISPER", wire)
    a.ns.Comm:OnMessage("SchedWoW", "2E", "WHISPER", wire)
    a.ns.Comm:OnMessage("SchedWoW", "2E", "GUILD", wire)
    Bus:FlushAll()
    for i = before + 1, #Bus.allSentPackets do
        local p = Bus.allSentPackets[i]
        assert(not (p.from == "Alice Aube" and p.msg:match("^2[lvc]~")),
            "in-sync interleaved summaries must not trigger a relay dump: " .. p.msg)
    end

    -- (c) Editing an event so that it has already ended is rejected
    local evStart, evEnd = Bus.nowServer + 3600, Bus.nowServer + 7200
    local ev = a.ns:AddEvent({ title = "Sortie", startTs = evStart, endTs = evEnd })
    assert(ev, "event must be created")
    local res, err = a.ns:UpdateEvent(ev.id, { startTs = Bus.nowServer - 7200, endTs = Bus.nowServer - 3600 })
    assert(res == nil and err == "past", "editing into the past must be rejected (got " .. tostring(err) .. ")")
    assert(a.ns:Events()[ev.id].startTs == evStart and a.ns:Events()[ev.id].endTs == evEnd, "rejected edit must not mutate the event")

    -- (d) ConvertToRaid never takes effect -> invite flow must time out and stop
    a.env.C_PartyInfo.ConvertToRaid = function() a.raidConversions = a.raidConversions + 1 end
    local raid = a.ns:AddEvent({ instanceId = "bd", startTs = Bus.nowServer + 3600, endTs = Bus.nowServer + 10800 })
    for idx = 1, 6 do
        local pname = "Joueur " .. idx
        assert(a.ns:ApplyRSVP({
            id = raid.id .. "|" .. pname, eventId = raid.id, player = pname, class = "MAGE", level = 60,
            status = "yes", roles = 4, rev = Bus.nowServer + idx, deleted = false, updatedAt = Bus.nowServer + idx,
        }, pname, false), "rsvp must apply")
    end
    local inv = a.ns.GroupInvite
    assert(inv:InviteEventPresent(raid.id) == 6, "must queue 6 present players")
    for _ = 1, 15 do Bus:Advance(0.4) end
    assert(#a.invitesSent == 4, "must invite 4 before party cap (got " .. #a.invitesSent .. ")")
    a.inGroup = true
    a.groupMembers = { "Joueur 1" }
    a:FireEvent("GROUP_ROSTER_UPDATE")
    assert(a.raidConversions == 1 and not a.inRaid, "convert sent but must not have landed")
    for _ = 1, 40 do Bus:Advance(0.4) end -- 16s > CONVERT_TIMEOUT
    assert(inv.ticker == nil and #inv.pending == 0, "invite flow must stop instead of spinning forever")
    assert(#a.invitesSent == 4, "no further invites after failed conversion")
    local logged = false
    for _, line in ipairs(a.logs) do
        if line:find(a.ns.L.INVITE_CONVERT_FAILED, 1, true) then logged = true end
    end
    assert(logged, "conversion failure must be reported to the player")
end)

RunTest("11. Relay Forgery Hardening (rev cap, owner reclaim, own-record notice)", function()
    Bus:Reset()
    local a = CreateClient({ name = "Alice Aube", class = "MAGE", level = 60 })
    local b = CreateClient({ name = "Bruno Brume", class = "DRUID", level = 60 })
    for _, c in ipairs({ a, b }) do c:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()

    local s0 = Bus.nowServer + 3600
    local ev = a.ns:AddEvent({ title = "Sortie", startTs = s0, endTs = s0 + 3600 })
    assert(ev, "event must be created")
    Bus:FlushAll()
    assert(b.ns:Events()[ev.id], "event must replicate")
    local function Forged(rev, title)
        return { id = ev.id, author = "Alice Aube", rev = rev, startTs = s0, endTs = s0 + 3600, title = title, level = 60 }
    end

    -- (a) Far-future revs on relays are rejected (slots, events, RSVPs): they would lock the owner out forever
    local far = Bus.nowServer + 10000000
    assert(not b.ns:ApplyEvent(Forged(far, "Pwned"), "Carl Coq", true), "far-future relayed event must be rejected")
    assert(b.ns:Events()[ev.id].title == "Sortie", "rejected forgery must not mutate the event")
    assert(not b.ns:ApplySlot({
        id = "Alice Aube@77", author = "Alice Aube", rev = far, startTs = s0, endTs = s0 + 600,
        roles = 1, cats = 1, instances = {}, customText = "", level = 60,
    }, "Carl Coq", true), "far-future relayed slot must be rejected")
    assert(not a.ns:ApplyRSVP({
        id = ev.id .. "|Bruno Brume", eventId = ev.id, player = "Bruno Brume", class = "DRUID", level = 60,
        status = "no", roles = 0, rev = far, deleted = false, updatedAt = Bus.nowServer,
    }, "Carl Coq", true), "far-future relayed RSVP must be rejected")

    -- (b) Direct records are server-authenticated and stay uncapped
    assert(b.ns:ApplySlot({
        id = "Alice Aube@78", author = "Alice Aube", rev = far, startTs = s0, endTs = s0 + 600,
        roles = 1, cats = 1, instances = {}, customText = "", level = 60,
    }, "Alice Aube", false), "direct record from its owner must not be capped")

    -- (c) An in-margin forgery is accepted, but the owner sees it and its next edit wins everywhere
    local fRev = Bus.nowServer + 200
    assert(b.ns:ApplyEvent(Forged(fRev, "Faux"), "Carl Coq", true), "in-margin relay must be accepted by peers")
    assert(a.ns:ApplyEvent(Forged(fRev, "Faux"), "Carl Coq", true), "in-margin relay about me must be accepted")
    local upd = a.ns:UpdateEvent(ev.id, { title = "Vraie sortie" })
    assert(upd and upd.rev > fRev, "owner's next rev must exceed the forged rev")
    Bus:FlushAll()
    assert(b.ns:Events()[ev.id].title == "Vraie sortie", "owner's edit must override the forgery on peers")

    -- (d) Own records coming back through a relay (other PC / reinstall) are restored;
    -- the notice only shows with /sw debug, exactly once, and never for others' records.
    local expected = string.format(a.ns.L.RELAYED_OWN_RECORDS, 1, "Bruno Brume")
    local frag = a.ns.L.RELAYED_OWN_RECORDS:match("^%%d (.-) %%s")
    assert(frag, "notice format must start with a count")
    local function RestoreAndCount(debugOn)
        a.ns.db.debug = debugOn
        a.ns:Events()[ev.id] = nil
        for k in pairs(a.logs) do a.logs[k] = nil end
        for k in pairs(b.logs) do b.logs[k] = nil end
        a.ns.Comm:Hello(true)
        Bus:FlushAll()
        for _ = 1, 4 do Bus:Advance(1) end
        local restored = a.ns:Events()[ev.id]
        assert(restored and restored.title == "Vraie sortie", "own event must be restored from a guildmate relay")
        for _, line in ipairs(b.logs) do
            assert(not line:find(frag, 1, true), "relays of others' records must not notify: " .. line)
        end
        local hits = 0
        for _, line in ipairs(a.logs) do
            if line:find(expected, 1, true) then hits = hits + 1 end
        end
        return hits
    end
    local quiet = RestoreAndCount(false)
    assert(quiet == 0, "own relayed records must stay silent without /sw debug (got " .. quiet .. ")")
    local loud = RestoreAndCount(true)
    a.ns.db.debug = false
    assert(loud == 1, "own relayed records must be reported exactly once with /sw debug (got " .. loud .. ")")
end)

RunTest("12. Relay Trust Setting (guild / rank / none, direct always accepted, slash)", function()
    Bus:Reset()
    Bus.guildRanks = { ["Alice Aube"] = 3, ["Bruno Brume"] = 1, ["Chloe Cendre"] = 3 }
    local a = CreateClient({ name = "Alice Aube", class = "MAGE", level = 60 })
    local b = CreateClient({ name = "Bruno Brume", class = "DRUID", level = 60 })
    local c = CreateClient({ name = "Chloe Cendre", class = "PRIEST", level = 60 })
    for _, cl in ipairs({ a, b, c }) do cl:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()

    -- Defaults & validation
    local mode = c.ns:GetRelayTrust()
    assert(mode == "guild", "default must stay 'guild' (v0.2 behaviour)")
    assert(c.ns:IsRelayTrusted("Alice Aube") and c.ns:IsRelayTrusted("Bruno Brume"), "guild mode trusts everyone")
    assert(select(2, c.ns:SetRelayTrust("bogus")) == "bad_mode", "unknown mode rejected")
    assert(select(2, c.ns:SetRelayTrust("rank", 10)) == "bad_rank", "rank > 9 rejected")
    assert(select(2, c.ns:SetRelayTrust("rank", -1)) == "bad_rank", "negative rank rejected")
    assert(select(2, c.ns:SetRelayTrust("rank", 1.5)) == "bad_rank", "fractional rank rejected")
    assert(select(2, c.ns:SetRelayTrust("rank")) == "bad_rank", "rank mode needs a rank")
    local ranks = c.ns:GetGuildRanks()
    assert(#ranks == 5 and ranks[1].index == 0 and ranks[1].name == "Maître" and ranks[2].name == "Officier", "rank list for UI")

    -- Rank mode: officer (1) trusted, member (3) not, unknown fails closed
    assert(c.ns:SetRelayTrust("rank", 1), "valid rank setting")
    local m2, r2 = c.ns:GetRelayTrust()
    assert(m2 == "rank" and r2 == 1, "setting must persist")
    assert(c.ns:IsRelayTrusted("Bruno Brume"), "officer trusted at rank<=1")
    assert(not c.ns:IsRelayTrusted("Alice Aube"), "member not trusted at rank<=1")
    assert(not c.ns:IsRelayTrusted("Inconnu Perdu"), "unknown rank must fail closed")
    assert(c.ns:DescribeRelayTrust() == string.format(c.ns.L.RELAY_MODE_RANK, "Officier"), "description uses rank name")

    -- Helper: put a relay frame on the wire from `from` to c, carrying Bruno's/Alice's records
    local s0 = Bus.nowServer + 3600
    local evB = b.ns:AddEvent({ title = "Raid Bruno", startTs = s0, endTs = s0 + 3600 })
    local evA = a.ns:AddEvent({ title = "Donjon Alice", startTs = s0, endTs = s0 + 3600 })
    assert(evB and evA, "events must be created")
    c.online = false
    Bus:FlushAll()
    c.online = true
    assert(not c.ns:Events()[evB.id] and not c.ns:Events()[evA.id], "c was offline")

    local function RelayFrame(author)
        for i = #Bus.allSentPackets, 1, -1 do
            local p = Bus.allSentPackets[i]
            if p.from == author and p.msg:match("^2V~") then return "2v" .. p.msg:sub(3) end
        end
        error("no 2V frame from " .. author)
    end
    c.ns.Comm:SendSummary("GUILD") -- opens c's relay window
    local frameA, frameB = RelayFrame("Alice Aube"), RelayFrame("Bruno Brume")
    -- Alice (member) relays Bruno's event -> rejected in rank mode
    c.ns.Comm:OnMessage("SchedWoW", frameB, "WHISPER", "Alice Aube-ForeverRealm")
    assert(not c.ns:Events()[evB.id], "relay from untrusted rank must be rejected")
    -- Bruno (officer) relays Alice's event -> accepted
    c.ns.Comm:OnMessage("SchedWoW", frameA, "WHISPER", "Bruno Brume-ForeverRealm")
    assert(c.ns:Events()[evA.id], "relay from trusted rank must be accepted")

    -- None mode: even officers' relays are rejected, but owners' own whispers still land
    c.ns:Events()[evA.id] = nil
    assert(c.ns:SetRelayTrust("none"), "none mode")
    c.ns.Comm:OnMessage("SchedWoW", frameA, "WHISPER", "Bruno Brume-ForeverRealm")
    assert(not c.ns:Events()[evA.id], "none mode rejects all relays")
    c.ns.Comm:OnMessage("SchedWoW", frameB, "WHISPER", "Bruno Brume-ForeverRealm")
    assert(c.ns:Events()[evB.id], "owner's own whisper must always be accepted")
    c.ns.Comm:OnMessage("SchedWoW", frameA:gsub("^2v", "2V"), "GUILD", "Alice Aube-ForeverRealm")
    assert(c.ns:Events()[evA.id], "owner's direct broadcast must always be accepted")

    -- Settings are per guild
    assert(c.ns.db.relayTrust[c.ns:GuildKey()].mode == "none", "stored under the guild key")

    -- Slash command: 1-based ranks as listed
    for k in pairs(c.logs) do c.logs[k] = nil end
    c.env.SlashCmdList.SCHEDULEWOW("relay rank 2")
    local m3, r3 = c.ns:GetRelayTrust()
    assert(m3 == "rank" and r3 == 1, "'/sw relay rank 2' = Officier = rank index 1")
    c.env.SlashCmdList.SCHEDULEWOW("relay rank 42")
    local m4, r4 = c.ns:GetRelayTrust()
    assert(m4 == "rank" and r4 == 1, "invalid slash rank must not change the setting")
    c.env.SlashCmdList.SCHEDULEWOW("relay guild")
    assert(c.ns:GetRelayTrust() == "guild", "'/sw relay guild'")
    c.env.SlashCmdList.SCHEDULEWOW("relay")
    local sawInvalid, sawCurrent = false, false
    for _, line in ipairs(c.logs) do
        if line:find(c.ns.L.RELAY_INVALID_RANK, 1, true) then sawInvalid = true end
        if line:find(string.format(c.ns.L.RELAY_CURRENT, c.ns.L.RELAY_MODE_GUILD), 1, true) then sawCurrent = true end
    end
    assert(sawInvalid and sawCurrent, "slash feedback must be printed")
end)

---------------------------------------------------------------------------
-- TEST 13: v0.3 UI/UX behaviours (esc stack, coalesced refresh, slot time edit,
--          drag resize, undo, inline errors, quick check-in, heatmap, settings, 12h clock)
---------------------------------------------------------------------------
RunTest("13. v0.3 UX (esc stack, coalesced refresh, slot time edit, drag resize, undo, inline errors, quick check-in, heatmap, settings, 12h clock)", function()
    Bus:Reset()
    local c = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60, locale = "enUS" })
    local c2 = CreateClient({ name = "Claire Lumiere", class = "PRIEST", level = 60, locale = "enUS" })
    for _, cl in ipairs({ c, c2 }) do cl:FireEvent("GUILD_ROSTER_UPDATE") end
    InstallUIMock(c)

    local ns, UI, EventsUI, Theme = c.ns, c.ns.UI, c.ns.EventsUI, c.ns.Theme
    local env = c.env
    local function InEsc(name)
        for _, n in ipairs(env.UISpecialFrames) do
            if n == name then return true end
        end
        return false
    end
    local function LiveMine(pred)
        for _, r in pairs(ns:Slots()) do
            if r.author == ns.me and not r.deleted and pred(r) then return r end
        end
        return nil
    end
    local function DayAt(n) return Theme.AddDays(Theme.DayStart(Bus.nowServer), n) end

    -- a. Esc stack: only the topmost window is in UISpecialFrames
    ns.db.helpSeen = true -- returning user: the first-launch guide is covered by test 21
    UI:Toggle()
    assert(UI.frame:IsShown(), "main window must open")
    assert(InEsc("ScheduleWoWFrame"), "main window must be Esc-closable")
    local dayA = DayAt(1)
    UI:OpenEditor(nil, dayA + 18 * 3600, dayA + 19 * 3600)
    assert(UI.editor:IsShown(), "editor must open")
    assert(not InEsc("ScheduleWoWFrame"), "main window must leave the Esc list while a dialog is open")
    UI.editor:Hide()
    c:TickTimers()
    assert(InEsc("ScheduleWoWFrame"), "main window must return to the Esc list after the dialog closes")

    -- b. Coalesced refresh: a burst queues exactly one timer
    UI:SelectTab(1)
    Bus:Advance(1) -- flush pending refresh timers
    assert(not UI._refreshPending, "no refresh may be pending after flush")
    local before = #c.afterTimers
    ns:Refresh(); ns:Refresh(); ns:Refresh()
    assert(#c.afterTimers - before == 1,
        "3 refreshes must queue exactly 1 timer, got " .. (#c.afterTimers - before))
    Bus:Advance(1)
    assert(not UI._refreshPending, "pending flag must clear after the timer ran")

    -- c. UpdateMySlot time edit + past/invalid rejection
    local dC = DayAt(5)
    local recC = ns:AddMySlot(dC + 14 * 3600, dC + 16 * 3600, { roles = ns.ROLE_DPS, cats = ns.ALL_CATS })
    assert(recC, "slot must be created")
    local up = ns:UpdateMySlot(recC, {
        roles = ns.ROLE_DPS, cats = ns.ALL_CATS, instances = {}, customText = "",
        startTs = dC + 15 * 3600, endTs = dC + 17 * 3600,
    })
    assert(up and up.startTs == dC + 15 * 3600 and up.endTs == dC + 17 * 3600, "times must be updated")
    local s0, e0, r0 = recC.startTs, recC.endTs, recC.rev
    local past = ns:UpdateMySlot(recC, {
        roles = ns.ROLE_DPS, cats = ns.ALL_CATS, instances = {}, customText = "",
        startTs = Bus.nowServer - 7200, endTs = Bus.nowServer - 3600,
    })
    assert(past == nil, "update ending in the past must be rejected")
    assert(recC.startTs == s0 and recC.endTs == e0 and recC.rev == r0, "rejected update must leave the record unchanged")
    local inverted = ns:UpdateMySlot(recC, {
        roles = ns.ROLE_DPS, cats = ns.ALL_CATS, instances = {}, customText = "",
        startTs = dC + 18 * 3600, endTs = dC + 17 * 3600,
    })
    assert(inverted == nil and recC.startTs == s0 and recC.endTs == e0, "inverted range must be rejected")

    -- d. Drag-resize the bottom edge of a slot to 20:00
    local dD = DayAt(1)
    local slotD = ns:AddMySlot(dD + 10 * 3600, dD + 12 * 3600, { roles = ns.ROLE_HEAL, cats = ns.ALL_CATS })
    assert(slotD, "drag slot must be created")
    UI.weekStart = Theme.WeekStart(slotD.startTs)
    UI:Refresh()
    local block
    for i = 1, UI.blockPool.used do
        local b = UI.blockPool.items[i]
        if b.rec and b.rec.id == slotD.id then block = b break end
    end
    assert(block, "slot block must be rendered")
    UI:BeginSlotDrag(block, "bottom")
    assert(UI.slotDrag, "drag must begin on my own slot")
    env.GetCursorPosition = function() return 100, 600 - 1200 * 0.6 end -- minute 1200
    env.IsMouseButtonDown = function() return true end
    UI:UpdateSlotDrag(0.016)
    assert(UI.slotDrag and UI.slotDrag.activated, "drag must activate after moving")
    env.IsMouseButtonDown = function() return false end
    UI:EndSlotDrag()
    assert(UI.slotDrag == nil, "drag must end")
    local resized = LiveMine(function(r) return r.startTs == dD + 10 * 3600 end)
    assert(resized, "resized slot must still be live")
    assert(resized.endTs == dD + 1200 * 60, "slot must now end at 20:00, got +" .. ((resized.endTs - dD) / 3600) .. "h")
    env.GetCursorPosition = function() return 100, 100 end

    -- e. Delete with Undo
    local dE = DayAt(3)
    local slotE = ns:AddMySlot(dE + 18 * 3600, dE + 19 * 3600, { roles = ns.ROLE_TANK, cats = ns.ALL_CATS, customText = "undo me" })
    assert(slotE, "undo slot must be created")
    local es, ee = slotE.startTs, slotE.endTs
    UI:DeleteSlotWithUndo(slotE)
    assert(slotE.deleted, "slot must be marked deleted")
    assert(not LiveMine(function(r) return r.startTs == es and r.endTs == ee end), "no live slot after delete")
    assert(UI.toast.action._scripts.OnClick, "toast must carry an Undo action")
    UI.toast.action._scripts.OnClick()
    local restored = LiveMine(function(r) return r.startTs == es and r.endTs == ee end)
    assert(restored, "undo must re-create a live slot with the same start/end")
    assert(restored.customText == "undo me" and restored.roles == ns.ROLE_TANK, "undo must restore the slot's content")

    -- f. Inline errors (editor + event modal)
    UI:OpenEditor(nil, dayA + 18 * 3600, dayA + 19 * 3600)
    for _, cb in ipairs(UI.editor.roleChecks) do cb:SetChecked(false) end
    UI:SubmitEditor()
    assert(UI.editor.errorText:IsShown(), "editor must show an inline error when no role is chosen")
    assert(UI.editor:IsShown(), "editor must stay open on error")
    UI.editor:Hide()

    UI:SelectTab(2)
    EventsUI:OpenCreateModal()
    local modal = EventsUI.modal
    assert(modal:IsShown(), "event modal must open")
    modal.mode = "custom"
    modal.titleBox:SetText("")
    EventsUI:SubmitModal()
    assert(modal.errorText:IsShown(), "modal must show an inline error for an empty custom title")
    assert(modal:IsShown(), "modal must stay open on error")
    modal:Hide()

    -- g. Quick check-in + delete confirmation (direct-call fallback)
    local ev = ns:AddEvent({ instanceId = "hyjal", startTs = dD + 20 * 3600, endTs = dD + 23 * 3600, note = "x" })
    assert(ev, "event must be created")
    EventsUI:QuickCheckin(ev.id, "maybe")
    local my = ns:GetEventRoster(ev.id).myRsvp
    assert(my and my.status == "maybe", "quick check-in must record 'maybe'")
    EventsUI:ConfirmDelete(ev)
    local evAfter = ns:Events()[ev.id]
    assert(evAfter == nil or evAfter.deleted, "ConfirmDelete must delete the event")

    -- h. Heatmap: another player's slot colours the grid and the day header badge
    UI:SelectTab(1)
    local slotH = c2.ns:AddMySlot(dD + 14 * 3600, dD + 16 * 3600, { roles = ns.ROLE_DPS, cats = ns.ALL_CATS })
    assert(slotH, "other client's slot must be created")
    Bus:FlushAll()
    assert(ns:Slots()[slotH.id], "slot must have replicated to the main client")
    UI.weekStart = Theme.WeekStart(slotH.startTs)
    UI:Refresh()
    assert(UI.grid.heatPool.used > 0, "heatmap must draw segments for guild availability")
    assert(UI.grid.groupPool.used == 0, "a single DPS is not a full group")
    local di = UI:DayIndexOf(slotH.startTs)
    assert(di, "slot day must be displayed")
    assert(UI.headers[di].badge:GetText() ~= "", "day header must show the player count badge")

    -- i. Settings: animations checkbox toggles reduceMotion
    local cbItem
    for _, it in ipairs(UI:BuildSettingsItems()) do
        if it.checkbox and it.func then cbItem = it break end
    end
    assert(cbItem, "settings must contain a checkbox item")
    local m0 = ns.db.reduceMotion and true or false
    cbItem.func()
    assert((ns.db.reduceMotion and true or false) == (not m0), "checkbox must toggle reduceMotion")
    assert(cbItem.checked() == m0, "checkbox state must reflect reduceMotion")
    cbItem.func()
    assert((ns.db.reduceMotion and true or false) == m0, "second toggle must restore reduceMotion")

    -- j. 12h clock follows the game CVar
    assert(Theme.RefreshClockFormat() == true and Theme.FormatMinutes(20 * 60 + 30) == "20:30", "24h by default")
    env.GetCVarBool = function() return false end
    Theme.RefreshClockFormat()
    assert(Theme.FormatMinutes(20 * 60 + 30) == "8:30pm", "12h format, got " .. Theme.FormatMinutes(20 * 60 + 30))
    assert(Theme.FormatMinutes(0) == "12:00am" and Theme.FormatMinutes(12 * 60) == "12:00pm", "12h midnight/noon")
    env.GetCVarBool = nil
    Theme.RefreshClockFormat()
    assert(Theme.FormatMinutes(20 * 60 + 30) == "20:30", "back to 24h")
end)

---------------------------------------------------------------------------
-- TEST 14: Review fixes
--   a. merges never exceed MAX_LEN (slots stay separate) / over-long requests rejected
--   b. stale record references (editor, delete, drag, undo) resolve by id + rev
--   c. resizing the bottom edge of an ongoing slot keeps its start; move keeps duration
--   d. top-edge resize / editor stepper cannot exceed MAX_LEN
--   e. event modal start stepper never wraps past midnight; wall-clock helpers
---------------------------------------------------------------------------
RunTest("14. Review fixes (merge cap, stale records, ongoing resize, MAX_LEN, event start stepper)", function()
    Bus:Reset()
    local c = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60, locale = "enUS" })
    local c2 = CreateClient({ name = "Claire Lumiere", class = "PRIEST", level = 60, locale = "enUS" })
    for _, cl in ipairs({ c, c2 }) do cl:FireEvent("GUILD_ROSTER_UPDATE") end
    InstallUIMock(c)

    local ns, UI, EventsUI, Theme = c.ns, c.ns.UI, c.ns.EventsUI, c.ns.Theme
    local env = c.env
    local H = 3600
    local CATS = ns.ALL_CATS
    local function DayAt(n) return Theme.AddDays(Theme.DayStart(Bus.nowServer), n) end
    local function Add(s, e, roles, text)
        return ns:AddMySlot(s, e, { roles = roles or ns.ROLE_DPS, cats = CATS, customText = text or "" })
    end
    local function CountLive(s, e)
        local n = 0
        for _, r in pairs(ns:Slots()) do
            if r.author == ns.me and not r.deleted and (not s or (r.startTs == s and r.endTs == e)) then n = n + 1 end
        end
        return n
    end
    -- Simulates a sync that swaps the record table for a newer revision
    local function Replace(rec)
        local copy = {}
        for k, v in pairs(rec) do copy[k] = v end
        copy.instances = {}
        for i, id in ipairs(rec.instances or {}) do copy.instances[i] = id end
        copy.rev = rec.rev + 1
        assert(ns:ApplySlot(copy, nil, false), "replacement must apply")
        assert(ns:Slots()[rec.id] == copy and copy ~= rec, "table must be replaced")
        return copy
    end
    local function FindBlock(id, dayIdx)
        for i = 1, UI.blockPool.used do
            local b = UI.blockPool.items[i]
            if b.rec and b.rec.id == id and (not dayIdx or b.dayIndex == dayIdx) then return b end
        end
    end
    local function Drag(block, mode, minute, hook)
        UI:BeginSlotDrag(block, mode)
        assert(UI.slotDrag, "drag must begin")
        env.GetCursorPosition = function() return 100, 600 - minute * 0.6 end
        env.IsMouseButtonDown = function() return true end
        UI:UpdateSlotDrag(0.016)
        assert(UI.slotDrag and UI.slotDrag.activated, "drag must activate")
        if hook then hook() end
        env.IsMouseButtonDown = function() return false end
        UI:EndSlotDrag()
        env.GetCursorPosition = function() return 100, 100 end
    end
    local function ShowWeekOf(ts)
        UI.weekStart = Theme.WeekStart(ts)
        UI:Refresh()
    end

    UI:Toggle()
    assert(UI.frame:IsShown(), "main window must open")
    assert(UI.activeTab == 2, "the window opens on the Events tab (first tab)")
    UI:SelectTab(1)

    -- wall-clock helpers round-trip
    local dW = DayAt(2)
    assert(ns.MinuteOfDay(ns.WallClock(dW, 750), dW) == 750, "WallClock/MinuteOfDay must round-trip")
    assert(ns.WallClock(dW, 1440) == Theme.AddDays(dW, 1), "minute 1440 is the next midnight")
    assert(ns.MinuteOfDay(dW + 26 * H, dW) == 26 * 60, "slots spanning midnight give minutes >= 1440")

    -- a. Merge cap
    local d = DayAt(2)
    local A = Add(d, d + 30 * H)
    local B = Add(d + 30 * H, d + 60 * H)
    assert(A and B and A ~= B, "both slots must be created")
    assert(not A.deleted and A.startTs == d and A.endTs == d + 30 * H, "first slot must be untouched (no merge past 48h)")
    assert(B.startTs == d + 30 * H and B.endTs == d + 60 * H, "second slot must keep its full range (no truncation)")
    assert(Add(DayAt(10), DayAt(10) + 49 * H) == nil, "a request longer than MAX_LEN must be rejected")

    local C = Add(DayAt(8), DayAt(8) + 30 * H, ns.ROLE_TANK)
    local D2 = Add(DayAt(8) + 30 * H, DayAt(8) + 60 * H, ns.ROLE_HEAL)
    local cEnd = C.endTs
    local upd = ns:UpdateMySlot(D2, { roles = ns.ROLE_TANK, cats = CATS, instances = {}, customText = "" })
    assert(upd == D2, "criteria update must succeed")
    assert(not C.deleted and C.endTs == cEnd, "update must not swallow a neighbour when the union would exceed MAX_LEN")
    assert(D2.startTs == DayAt(8) + 30 * H and D2.endTs == DayAt(8) + 60 * H, "updated slot must keep its range")
    local s0, e0, r0 = D2.startTs, D2.endTs, D2.rev
    assert(ns:UpdateMySlot(D2, { roles = ns.ROLE_TANK, cats = CATS, instances = {}, customText = "",
        startTs = s0 - 20 * H, endTs = e0 }) == nil, "update past MAX_LEN must be rejected, not shortened")
    assert(D2.startTs == s0 and D2.endTs == e0 and D2.rev == r0, "rejected update must leave the record unchanged")

    local E1 = Add(DayAt(15), DayAt(15) + 2 * H)
    local E2 = Add(DayAt(15) + 2 * H, DayAt(15) + 4 * H)
    assert(E1.deleted and E2.startTs == DayAt(15) and E2.endTs == DayAt(15) + 4 * H, "small neighbours must still merge")

    -- b. Stale references
    local S = Add(DayAt(3) + 18 * H, DayAt(3) + 20 * H, ns.ROLE_DPS, "old")
    UI:OpenEditor(S)
    assert(UI.editor:IsShown(), "editor must open")
    local S2 = Replace(S)
    UI.editor.otherBox:SetText("edited")
    UI:SubmitEditor()
    assert(UI.editor.errorText:IsShown(), "saving over a replaced record must show an error")
    assert(ns:Slots()[S.id].customText == "old" and ns:Slots()[S.id].rev == S2.rev, "stale save must not touch the record")
    UI.editor:Hide()

    UI:OpenEditor(S2)
    UI:DeleteSlotWithUndo(S) -- old table reference
    assert(S2.deleted, "delete must resolve the current record by id")
    assert(not UI.editor:IsShown(), "editor must close when its slot is deleted")

    -- undo is one-shot and does not duplicate a slot re-created meanwhile
    local U = Add(DayAt(4) + 10 * H, DayAt(4) + 12 * H, ns.ROLE_TANK, "u")
    local us, ue = U.startTs, U.endTs
    UI:DeleteSlotWithUndo(U)
    local undo = UI.toast.action._scripts.OnClick
    local again = Add(us, ue, ns.ROLE_TANK, "u")
    undo()
    assert(CountLive(us, ue) == 1 and not again.deleted and ns:Slots()[again.id] == again,
        "undo must not duplicate a slot that was re-created meanwhile")
    UI:DeleteSlotWithUndo(again)
    local undo2 = UI.toast.action._scripts.OnClick
    undo2(); undo2()
    assert(CountLive(us, ue) == 1, "undo must restore exactly once")

    -- stale drag
    local G = Add(DayAt(1) + 10 * H, DayAt(1) + 12 * H, ns.ROLE_HEAL)
    ShowWeekOf(G.startTs)
    local blockG = FindBlock(G.id)
    assert(blockG, "slot block must be rendered")
    local G2
    Drag(blockG, "bottom", 1200, function() G2 = Replace(G) end)
    assert(ns:Slots()[G.id].endTs == DayAt(1) + 12 * H and ns:Slots()[G.id].rev == G2.rev,
        "a drag over a replaced record must be rejected")
    ns:DeleteMySlot(G.id)

    -- c. Ongoing slot: bottom resize keeps the start; move keeps the duration
    local now = Bus.nowServer
    local ong = Add(now - H, now + H, ns.ROLE_TANK)
    ShowWeekOf(now)
    local endDay = UI:DayIndexOf(ong.endTs - 1)
    local blockO = FindBlock(ong.id, endDay)
    assert(blockO, "ongoing slot block must be rendered")
    local tgtMin = math.min(1425, math.floor(ns.MinuteOfDay(ong.endTs + 2 * H, UI.days[endDay]) / 15 + 0.5) * 15)
    local origStart = ong.startTs
    Drag(blockO, "bottom", tgtMin)
    assert(ong.startTs == origStart, "bottom resize of an ongoing slot must keep its original start")
    assert(ong.endTs == ns.WallClock(UI.days[endDay], tgtMin), "end must follow the dragged edge")
    ns:DeleteMySlot(ong.id)

    local mv = Add(now - H, now + 2 * H, ns.ROLE_HEAL)
    ShowWeekOf(now)
    local blockM = FindBlock(mv.id, UI:DayIndexOf(mv.startTs))
    assert(blockM, "slot to move must be rendered")
    local ci = blockM.dayIndex
    UI.grid.ColumnAtCursor = function() return ci end
    Drag(blockM, "move", (500 / 864 * 1440) + 30)
    UI.grid.ColumnAtCursor = nil
    assert(mv.startTs == math.ceil(now / ns.QUARTER) * ns.QUARTER, "moved start in the past must clamp to now")
    assert(mv.endTs - mv.startTs == 3 * H, "a move must preserve the duration")
    ns:DeleteMySlot(mv.id)

    -- d. MAX_LEN on the top edge and in the editor
    local T = Add(DayAt(1) + 10 * H, DayAt(1) + 57 * H, ns.ROLE_DPS, "long")
    assert(T, "47h slot must be created")
    ShowWeekOf(T.startTs)
    local blockT = FindBlock(T.id, UI:DayIndexOf(T.startTs))
    assert(blockT, "long slot must be rendered")
    local tEnd = T.endTs
    Drag(blockT, "top", 0)
    assert(T.endTs == tEnd and T.endTs - T.startTs == ns.MAX_LEN, "top resize must clamp the start to end - MAX_LEN")
    assert(T.startTs == DayAt(1) + 9 * H, "start must be end - 48h, got +" .. ((T.startTs - DayAt(1)) / H) .. "h")

    UI:OpenEditor(T)
    assert(UI.editor.startStep.prev:IsEnabled() == false, "start stepper must not extend a 48h slot")
    UI.editor.startStep.prev._scripts.OnClick()
    assert(UI.editor.endMin - UI.editor.startMin <= ns.MAX_LEN / 60, "editor duration must stay within MAX_LEN")
    UI.editor:Hide()

    -- e. Event modal start stepper: no wrap, keeps the duration
    UI:SelectTab(2)
    EventsUI:OpenCreateModal()
    local m = EventsUI.modal
    m.startMin, m.endMin = 1425, 1545
    m.startStep.next._scripts.OnClick()
    assert(m.startMin == 1425 and m.endMin == 1545, "23:45 -> must not wrap to 00:00")
    m.startMin, m.endMin = 0, 120
    m.startStep.prev._scripts.OnClick()
    assert(m.startMin == 0 and m.endMin == 120, "00:00 <- must not wrap to 23:45")
    m.startMin, m.endMin = 1200, 1320
    m.startStep.next._scripts.OnClick()
    assert(m.startMin == 1215 and m.endMin == 1335, "moving the start must shift the end by the same delta")
    m.startStep.prev._scripts.OnClick()
    assert(m.startMin == 1200 and m.endMin == 1320, "duration preserved when stepping back")
    m:Hide()
end)

---------------------------------------------------------------------------
-- TEST 15: Demo mode (/sw demo)
--   sample guild shown, never saved, never sent, real data intact and resynced on exit
---------------------------------------------------------------------------
RunTest("15. Demo mode (sample guild, no save, no traffic, clean exit)", function()
    Bus:Reset()
    local a = CreateClient({ name = "Alice Aube", class = "MAGE", level = 60, locale = "frFR" })
    local b = CreateClient({ name = "Bruno Brume", class = "DRUID", level = 60 })
    for _, cl in ipairs({ a, b }) do cl:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()
    local now = Bus.nowServer
    local real = a.ns:AddMySlot(now + 3600, now + 7200, { roles = 4, cats = 2 })
    Bus:FlushAll()
    assert(b.ns:Slots()[real.id], "baseline sync works")
    InstallUIMock(a)
    local ns = a.ns
    local realStore = ns:GuildStore()

    -- Start via the slash command; the window opens on the sample guild
    a.env.SlashCmdList.SCHEDULEWOW("demo")
    assert(ns.Demo:IsActive() and ns.UI.frame:IsShown(), "/sw demo starts the demo and opens the window")
    assert(ns:Slots() ~= realStore.slots, "demo uses its own store")
    assert(CountActive(ns:Slots()) >= 30, "sample guild has plenty of slots")
    assert(CountActive(ns:Events()) >= 5, "sample guild has events")
    for _, r in pairs(ns:Slots()) do assert(ns:ValidSlot(r) or r.endTs < now, "sample slot must be valid: " .. r.id) end
    for _, ev in pairs(ns:Events()) do assert(ns:ValidEvent(ev), "sample event must be valid: " .. ev.id) end
    for _, rv in pairs(ns:RSVPs()) do assert(ns:ValidRSVP(rv), "sample RSVP must be valid: " .. rv.id) end
    local mine = 0
    for _, r in pairs(ns:Slots()) do if r.author == ns.me then mine = mine + 1 end end
    assert(mine == 3, "demo includes 3 of my own slots")
    assert(next(ns.db.guilds["ScheduleWoW Demo"] or {}) == nil, "demo store is never put in SavedVariables")

    -- UI renders on both tabs and the event detail pane
    ns.UI:SelectTab(1)
    assert(ns.UI.grid.heatPool.used > 0, "demo guild shades the grid")
    assert(ns.UI.grid.groupPool.used > 0, "demo week shows at least one 'full group possible' band")

    -- Full-group detection: 1 tank + 1 healer + 3 DPS, one seat per player
    local T, H, D = ns.ROLE_TANK, ns.ROLE_HEAL, ns.ROLE_DPS
    local Can = ns.Theme.CanFormGroup
    assert(Can({ T, H, D, D, D }), "classic group")
    assert(Can({ D, D, H + D, T + D, D }), "hybrids fill their needed seat")
    assert(Can({ T + H, H + D, D, D, T + D }), "needs reassignment (augmenting path)")
    assert(not Can({ T, T, D, D, D }), "no healer")
    assert(not Can({ T + H + D, D, D, D }), "4 players are not enough")
    assert(not Can({ T + H, T + H, D, D, T + H }), "only 2 DPS-capable players")
    assert(not Can({}), "empty")
    ns.UI:SelectTab(2)
    for id, ev in pairs(ns:Events()) do
        if ev.instanceId == "hyjal" then ns.EventsUI.selectedEventId = id end
    end
    ns.UI:Refresh()
    assert(ns.EventsUI.detailPane:IsShown(), "event detail renders in demo mode")
    ns.UI:SelectTab(1)

    -- Local actions work but emit nothing; incoming traffic is ignored
    local function SentByA()
        local n = 0
        for _, pk in ipairs(Bus.allSentPackets) do if pk.from == a.name then n = n + 1 end end
        return n
    end
    local sentBefore = SentByA()
    local demoSlot = ns:AddMySlot(now + 86400, now + 90000, { roles = 1, cats = 2 })
    assert(demoSlot and ns:Slots()[demoSlot.id], "can add a slot in demo")
    ns.Comm:Hello(true)
    Bus:FlushAll()
    assert(SentByA() == sentBefore, "demo must not send any addon message")
    assert(not b.ns:Slots()[demoSlot.id], "guildmate never receives demo data")
    local bSlot = b.ns:AddMySlot(now + 3600, now + 5400, { roles = 2, cats = 2 })
    Bus:FlushAll()
    assert(not realStore.slots[bSlot.id] and not ns:Slots()[bSlot.id], "incoming sync ignored during demo")
    assert(not realStore.slots[demoSlot.id], "demo slot never reaches the real store")

    -- Invites / whispers blocked, relay setting not stored under the demo key
    local invites = #a.invitesSent
    ns.InvitePlayer("Aldric")
    assert(#a.invitesSent == invites, "no real invite in demo")

    -- Exit: real data back, missed updates resynced
    a.env.SlashCmdList.SCHEDULEWOW("demo")
    assert(not ns.Demo:IsActive() and ns:Slots() == realStore.slots, "demo off restores the real store")
    Bus:FlushAll()
    assert(ns:Slots()[real.id] and ns:Slots()[bSlot.id], "real data intact and missed slot resynced on exit")
    assert(not ns.db.guilds["ScheduleWoW Demo"] and not (ns.db.relayTrust or {})["ScheduleWoW Demo"], "no demo traces in SavedVariables")
end)

---------------------------------------------------------------------------
-- TEST 16: Tab switch keeps the hours in view even on a never-shown grid
--   (engine clamps SetVerticalScroll to 0 until the scroll range is computed)
---------------------------------------------------------------------------
RunTest("16. Scroll sync on first switch to a never laid-out grid", function()
    Bus:Reset()
    local c = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60, locale = "enUS" })
    InstallUIMock(c)
    local ns, UI, Theme = c.ns, c.ns.UI, c.ns.Theme
    UI:Toggle()
    UI:SelectTab(1)
    local eg = ns.EventsUI.grid
    eg.sf._range = 0 -- Events grid never shown yet: no scroll range
    local target = Theme.HOUR_H * 10
    UI.grid:ScrollTo(target)
    UI:SelectTab(2)
    assert(eg:GetScroll() == 0, "engine clamp simulated")
    assert(eg.wantScroll == target, "target kept while the range is unknown")
    eg.sf._range = Theme.CONTENT_H - Theme.VIEW_H
    eg.sf._scripts.OnScrollRangeChanged(eg.sf)
    assert(eg:GetScroll() == target, "target applied once the range is known")
    assert(eg.wantScroll == nil, "applied once only")
    eg.sf._scripts.OnScrollRangeChanged(eg.sf)
    eg:ScrollTo(Theme.HOUR_H * 2)
    UI:SelectTab(1)
    assert(UI.grid:GetScroll() == Theme.HOUR_H * 2, "switching back follows the Events grid")
end)

---------------------------------------------------------------------------
-- TEST 17: Open-source hardening (forged messages from people who read the protocol)
---------------------------------------------------------------------------
RunTest("17. Hardening (roster fail-closed, own relays not re-sent, quotas, reconcile flood, demo undo)", function()
    Bus:Reset()
    local a = CreateClient({ name = "Alice Aube", class = "MAGE", level = 60 })
    local b = CreateClient({ name = "Bruno Brume", class = "DRUID", level = 60 })
    for _, cl in ipairs({ a, b }) do cl:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()
    local now = Bus.nowServer
    local function FramesTo(from, target, tag)
        local n = 0
        for _, pk in ipairs(Bus.allSentPackets) do
            if pk.from == from and pk.target == target and (not tag or pk.msg:sub(1, #tag) == tag) then n = n + 1 end
        end
        return n
    end

    -- a. Whispers are refused while the roster is unknown (outsider cannot pull guild data)
    a.ns:AddMySlot(now + 3600, now + 7200, { roles = 4, cats = 2 })
    Bus:FlushAll()
    local savedRoster = a.ns.roster
    a.ns.roster = {}
    a.ns.Comm:OnMessage("SchedWoW", "2E", "WHISPER", "Zed Outsider-ForeverRealm")
    Bus:FlushAll()
    a.ns.roster = savedRoster
    assert(FramesTo("Alice Aube", "Zed Outsider") == 0, "no data whispered to a non-member")
    assert(not a.ns:IsGuildMember("Zed Outsider"), "outsider is not a member")

    -- b. My own record received through a relay is kept but never re-sent by me
    local s0 = now + 86400
    local forged = {
        id = "Alice Aube@" .. (now - 5), author = "Alice Aube", rev = now - 5, startTs = s0, endTs = s0 + 3600,
        roles = 1, cats = 2, instances = {}, customText = "", level = 60, class = "MAGE",
    }
    assert(a.ns:ApplySlot(forged, "Bruno Brume", true), "relayed own record accepted (reinstall recovery)")
    assert(a.ns:Slots()[forged.id].viaRelay, "flagged as relayed")
    a.ns.Comm:Reconcile("Bruno Brume", {}, false) -- full dump request
    Bus:FlushAll()
    -- Bruno would accept it as direct (sender == author): absence proves Alice never sent it
    assert(not b.ns:Slots()[forged.id], "peer never receives my relayed record from me")
    local upd = a.ns:UpdateMySlot(forged.id, { roles = 1, cats = 2 })
    assert(upd and not upd.viaRelay, "my own edit makes it authentic again")
    Bus:FlushAll()
    assert(b.ns:Slots()[forged.id], "edited record now syncs normally")

    -- c. Reconcile flood: 20 full-dump requests -> at most one immediate + one deferred reply
    local dumpsBefore = FramesTo("Alice Aube", "Bruno Brume", "2l")
    for _ = 1, 20 do a.ns.Comm:OnMessage("SchedWoW", "2E", "WHISPER", "Bruno Brume-ForeverRealm") end
    Bus:FlushAll()
    local frames = FramesTo("Alice Aube", "Bruno Brume", "2l") - dumpsBefore
    local perDump = 0
    for _, r in pairs(a.ns:Slots()) do if r.author == "Alice Aube" and not r.viaRelay then perDump = perDump + 1 end end
    assert(frames <= 2 * math.max(1, perDump), "flood answered at most twice (frames " .. frames .. ")")
    -- Chunk / summary spam does not error
    for i = 1, 200 do
        a.ns.Comm:OnMessage("SchedWoW", "2P~x" .. i .. "~1~9~junk", "WHISPER", "Bruno Brume-ForeverRealm")
        a.ns.Comm:OnMessage("SchedWoW", "2S~Owner" .. i .. "=1.1:1.1:1.1", "GUILD", "Bruno Brume-ForeverRealm")
    end

    -- d. Per-author storage quota (new keys only; updates still allowed)
    local accepted = 0
    for i = 1, a.ns.MAX_SLOTS_PER_AUTHOR + 20 do
        local r = {
            id = "Bruno Brume@" .. (now + i), author = "Bruno Brume", rev = now + i,
            startTs = now + 7200 + i * 60, endTs = now + 7200 + i * 60 + 900,
            roles = 4, cats = 2, instances = {}, customText = "", level = 60,
        }
        if a.ns:ApplySlot(r, "Bruno Brume", false) then accepted = accepted + 1 end
    end
    local owned = 0
    for _, r in pairs(a.ns:Slots()) do if r.author == "Bruno Brume" then owned = owned + 1 end end
    assert(owned == a.ns.MAX_SLOTS_PER_AUTHOR, "slots per author capped (got " .. owned .. ")")
    local any
    for _, r in pairs(a.ns:Slots()) do if r.author == "Bruno Brume" then any = r break end end
    local newer = {}
    for k, v in pairs(any) do newer[k] = v end
    newer.rev = any.rev + 1000
    assert(a.ns:ApplySlot(newer, "Bruno Brume", false), "updates of existing keys pass the quota")

    -- e. Demo: Undo after leaving the demo must not recreate the demo slot in the real guild
    InstallUIMock(a)
    local UI = a.ns.UI
    a.env.SlashCmdList.SCHEDULEWOW("demo")
    local captured
    local origNotify = UI.Notify
    UI.Notify = function(selfUI, msg, kind, actionText, actionFn)
        if actionFn then captured = actionFn end
        return origNotify(selfUI, msg, kind, actionText, actionFn)
    end
    local demoMine
    for _, r in pairs(a.ns:Slots()) do
        if r.author == a.ns.me and not r.deleted and r.startTs > Bus.nowServer then demoMine = r break end
    end
    a.ns.db.lastRoles = 7 -- changed while in demo
    UI:DeleteSlotWithUndo(demoMine)
    UI.Notify = origNotify
    assert(captured, "undo callback captured")
    a.env.SlashCmdList.SCHEDULEWOW("demo")
    assert(a.ns.db.lastRoles ~= 7, "preferences restored after the demo")
    local realBefore = 0
    for _ in pairs(a.ns:Slots()) do realBefore = realBefore + 1 end
    local sent = #Bus.allSentPackets
    captured()
    Bus:FlushAll()
    local realAfter = 0
    for _ in pairs(a.ns:Slots()) do realAfter = realAfter + 1 end
    assert(realAfter == realBefore, "undo after demo exit does not touch the real store")
    for i = sent + 1, #Bus.allSentPackets do
        assert(Bus.allSentPackets[i].msg:sub(1, 2) ~= "2L", "undo after demo exit broadcasts nothing")
    end
end)

---------------------------------------------------------------------------
-- TEST 18: Forever first-name UnitName (v0.4.1 in-game bug)
---------------------------------------------------------------------------
RunTest("18. Full name from roster (first-name UnitName, migration, ghost purge, live sync)", function()
    Bus:Reset()
    local now = Bus.nowServer
    -- SavedVariables written by v0.4.1: my records under "William", a guildmate's relayed
    -- records under "Hotoria", plus a check-in by that guildmate on my event.
    local key = "Les Gardiens|Alliance"
    local db = {
        schemaVersion = 2,
        guilds = {
            [key] = {
                slots = {
                    ["William@11"] = { id = "William@11", author = "William", rev = now - 100,
                        startTs = now + 3600, endTs = now + 7200, roles = 4, cats = 2, instances = {},
                        customText = "", deleted = false, class = "WARRIOR", level = 15 },
                    ["Hotoria@12"] = { id = "Hotoria@12", author = "Hotoria", rev = now - 90,
                        startTs = now + 3600, endTs = now + 7200, roles = 2, cats = 2, instances = {},
                        customText = "", deleted = false, class = "PRIEST", level = 15 },
                    ["Alex@14"] = { id = "Alex@14", author = "Alex", rev = now - 90,
                        startTs = now + 3600, endTs = now + 7200, roles = 2, cats = 2, instances = {},
                        customText = "", deleted = false, class = "MAGE", level = 15 },
                },
                events = {
                    ["William@13"] = { id = "William@13", author = "William", rev = now - 80,
                        startTs = now + 86400, endTs = now + 90000, instanceId = "", title = "Raid",
                        note = "", deleted = false, class = "WARRIOR", level = 15 },
                },
                rsvps = {
                    ["William@13|Hotoria Portsall"] = { id = "William@13|Hotoria Portsall",
                        eventId = "William@13", player = "Hotoria Portsall", status = "yes", roles = 2,
                        rev = now - 70, deleted = false, class = "PRIEST", level = 15 },
                    ["William@13|William"] = { id = "William@13|William", eventId = "William@13",
                        player = "William", status = "yes", roles = 4, rev = now - 60, deleted = false },
                },
            },
        },
    }
    db.guilds["Autre Guilde|Alliance"] = { events = {}, rsvps = {}, slots = {
        ["William@15"] = { id = "William@15", author = "William", rev = now - 50, startTs = now + 3600,
            endTs = now + 7200, roles = 4, cats = 2, instances = {}, customText = "", deleted = false },
    } }
    Bus.guildMembers = { "Hotoria Portsall", "Alex Un", "Alex Deux" }
    local w = CreateClient({ name = "William Grimwell", initialDB = db })
    local h = CreateClient({ name = "Hotoria Portsall", class = "PRIEST" })
    for _, c in ipairs({ w, h }) do c:FireEvent("GUILD_ROSTER_UPDATE") end

    assert(w.ns.me == "William Grimwell" and w.ns.meResolved, "ns.me is the full name from the roster")
    assert(h.ns.me == "Hotoria Portsall", "every client resolves its full name")
    local g = w.ns:GuildStore()
    assert(g.slots["William@11"] == nil and g.slots["William Grimwell@11"], "own slot renamed")
    assert(g.slots["William Grimwell@11"].author == "William Grimwell", "own slot author renamed")
    assert(g.events["William Grimwell@13"] and g.events["William@13"] == nil, "own event renamed")
    assert(g.rsvps["William Grimwell@13|Hotoria Portsall"], "guildmate check-in follows the renamed event")
    assert(g.rsvps["William Grimwell@13|William Grimwell"], "own check-in renamed")
    assert(g.slots["Hotoria@12"] == nil and g.slots["Hotoria Portsall@12"], "guildmate first-name record renamed, not deleted")
    assert(g.slots["Hotoria Portsall@12"].author == "Hotoria Portsall")
    assert(g.slots["Alex@14"], "ambiguous first name (two members) is left alone")
    -- Another guild store of the same account is NOT touched (may belong to a different alt).
    assert(w.ns.db.guilds["Autre Guilde|Alliance"].slots["William@15"]
        and w.ns.db.guilds["Autre Guilde|Alliance"].slots["William Grimwell@15"] == nil,
        "other guild stores on the account must not be renamed by ResolveMe")

    -- Live edits are now accepted by the peer (sender == author), without any resync.
    Bus:FlushAll()
    local sent = #Bus.allSentPackets
    local s = w.ns:AddMySlot(now + 10800, now + 14400, { roles = 1, cats = 2 })
    Bus:FlushAll()
    assert(s and s.author == "William Grimwell", "new slots carry the full name")
    assert(h.ns:Slots()[s.id], "guildmate receives a live slot without /reload")
    assert(h.ns:Events()["William Grimwell@13"], "guildmate got the renamed event through the login sync")
    local rv = h.ns:SetMyRSVP("William Grimwell@13", "maybe", 2)
    Bus:FlushAll()
    assert(rv and w.ns:RSVPs()[rv.id] and w.ns:RSVPs()[rv.id].status == "maybe", "live check-in accepted")
    -- My own GUILD echo is recognized again (no self-processing).
    for i = sent + 1, #Bus.allSentPackets do
        assert(Bus.allSentPackets[i].msg:find("~William~", 1, true) == nil, "nothing sent under the first name")
    end
end)

---------------------------------------------------------------------------
-- TEST 19: Name resolution edge cases (homonym, unresolved, lock)
---------------------------------------------------------------------------
RunTest("19. Name resolution edge cases (homonym GUID, no sync while unresolved, lock)", function()
    Bus:Reset()
    local w = CreateClient({ name = "William Grimwell" })
    local h = CreateClient({ name = "Hotoria Portsall" })
    for _, c in ipairs({ w, h }) do c:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()

    -- Fresh session where only a same-level, same-class homonym is listed (different GUID).
    local ns = w.ns
    ns.meResolved, ns.me, ns.rosterSelf, ns.lastNormalize = nil, "William", nil, nil
    Bus.guildMembers = { "William Autre", "Hotoria Portsall" }
    w:FireEvent("GUILD_ROSTER_UPDATE")
    assert(ns.rosterSelf == nil and ns.me == "William" and not ns.meResolved,
        "a homonym with another GUID is never taken for me")

    local sent = #Bus.allSentPackets
    ns.Comm:Hello(true)
    Bus:Advance(1)
    Bus:FlushAll(4)
    for i = sent + 1, #Bus.allSentPackets do
        assert(Bus.allSentPackets[i].from ~= "William Grimwell", "no sync traffic while my full name is unknown")
    end

    -- Roster now lists me: resolution happens, the pending hello goes out, and the name is locked.
    Bus.guildMembers = { "William Grimwell", "William Autre", "Hotoria Portsall" }
    w:FireEvent("GUILD_ROSTER_UPDATE")
    assert(ns.me == "William Grimwell" and ns.meResolved, "resolved once the roster lists me")
    Bus:Advance(6)
    Bus:FlushAll()
    local hello = false
    for i = sent + 1, #Bus.allSentPackets do
        local p = Bus.allSentPackets[i]
        if p.from == "William Grimwell" and p.channel == "GUILD" and p.msg:sub(1, 2) == "2E" then hello = true end
    end
    assert(hello, "the delayed hello is sent after resolution")
    ns.rosterSelf = "William Autre"
    ns:ResolveMe()
    assert(ns.me == "William Grimwell", "the resolved name is locked for the session")
end)

RunTest("20. Language override (/sw lang en | fr | auto, saved across sessions)", function()
    Bus:Reset()
    local c = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60, locale = "frFR" })
    local ns = c.ns
    assert(ns.locale == "frFR" and ns.L.TODAY == "Aujourd'hui", "follows the French client by default")

    c.env.SlashCmdList.SCHEDULEWOW("lang en")
    assert(ns.db.locale == "enUS" and ns.locale == "enUS", "override saved")
    assert(ns.L.TODAY == "Today" and ns.L.DAYS[1] == "Mon", "strings switched to English in place")
    assert(ns.Instances:GetName("bd") == "Barrow Deeps", "instance names follow the override")

    c.env.SlashCmdList.SCHEDULEWOW("lang xx")
    assert(ns.db.locale == "enUS" and ns.L.TODAY == "Today", "an invalid argument changes nothing")

    c.env.SlashCmdList.SCHEDULEWOW("lang auto")
    assert(ns.db.locale == nil and ns.L.TODAY == "Aujourd'hui", "auto goes back to the client language")

    c.env.SlashCmdList.SCHEDULEWOW("lang fr")
    assert(ns.db.locale == "frFR" and ns.L.TODAY == "Aujourd'hui", "explicit French")

    local c2 = CreateClient({ name = "Claire Lumiere", class = "PRIEST", level = 60, locale = "frFR",
        initialDB = { locale = "enUS" } })
    assert(c2.ns.locale == "enUS" and c2.ns.L.TAB_EVENTS == "Events", "saved override applied at load")
    local c3 = CreateClient({ name = "Vex Ombrelame", class = "ROGUE", level = 60, locale = "enUS",
        initialDB = { locale = "bogus" } })
    assert(c3.ns.locale == "enUS" and c3.ns.db.locale == nil, "a corrupt saved value is dropped")
end)

---------------------------------------------------------------------------
-- TEST 21: v0.5 (several instances per event, older-version wire compatibility,
-- drawing an event over another one, "Signed up" wording, quick guide)
---------------------------------------------------------------------------
RunTest("21. v0.5 (multi-instance events, old-wire compat, draw over an event, sign-up wording, guide)", function()
    Bus:Reset()
    local c1 = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60, locale = "enUS" })
    local c2 = CreateClient({ name = "Claire Lumiere", class = "PRIEST", level = 60, locale = "frFR" })
    for _, c in ipairs({ c1, c2 }) do c:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()
    local ns = c1.ns
    local startTs = Bus.nowServer + 7200

    -- a. Several instances: first pick is the main one, the rest replicate as extras
    local ev = ns:AddEvent({ instances = { "brd", "lbrs", "st_f" }, startTs = startTs, endTs = startTs + 7200 })
    assert(ev and ev.instanceId == "brd", "first pick is the main instance")
    assert(#ev.extraInstances == 2 and ev.extraInstances[1] == "lbrs" and ev.extraInstances[2] == "st_f", "extras kept in order")
    assert(ns.GetEventTitle(ev) == "Blackrock Depths / Lower Blackrock Spire / Shaper's Terrace", "title lists every instance")
    Bus:FlushAll()
    local ev2 = c2.ns:Events()[ev.id]
    assert(ev2 and ev2.instanceId == "brd" and #ev2.extraInstances == 2 and ev2.extraInstances[2] == "st_f",
        "extras must replicate")

    -- b. Wire: the first 12 fields are exactly the old format (main instance in field 6),
    -- extras ride in a 13th field that v0.4 clients ignore (they only check #f >= 12).
    local frame
    for _, p in ipairs(Bus.allSentPackets) do
        if p.msg:find("^2V~") and p.msg:find("Arthur Pendragon^", 1, true) then frame = p.msg end
    end
    assert(frame, "event frame must be sent")
    local fields = {}
    for fld in (frame:sub(4) .. "^"):gmatch("([^%^]*)%^") do fields[#fields + 1] = fld end
    assert(#fields == 13 and fields[6] == "brd" and fields[13] == "lbrs,st_f",
        "13 fields, main instance in field 6, extras in field 13 (got " .. #fields .. ")")

    -- c. A 12-field frame (v0.4 sender) is still accepted, with no extras
    local old = ns:AddEvent({ instanceId = "bmh", startTs = startTs, endTs = startTs + 3600 })
    local _, oldEid = ns.ParseOwnedId(old.id)
    local function toB36(n)
        local chars, out = "0123456789abcdefghijklmnopqrstuvwxyz", ""
        repeat out = chars:sub(n % 36 + 1, n % 36 + 1) .. out; n = math.floor(n / 36) until n == 0
        return out
    end
    local oldFrame = "2V~" .. table.concat({ "Arthur Pendragon", toB36(oldEid), toB36(old.rev + 1), "WA", "60", "bmh", "",
        toB36(startTs), toB36(3600), "v04", "0", "0" }, "^")
    Bus:FlushAll()
    c2.ns.Comm:OnMessage(c2.ns.PREFIX, oldFrame, "GUILD", "Arthur Pendragon-ForeverRealm")
    local got = c2.ns:Events()[old.id]
    assert(got and got.note == "v04" and got.instanceId == "bmh" and #got.extraInstances == 0, "v0.4 frame accepted")

    -- c2. The same revision relayed by a v0.4 client first (12 fields), then the complete copy:
    -- the extras are filled back in instead of being refused as "already up to date".
    local relayed = ns:AddEvent({ instances = { "brd", "ubrs" }, startTs = startTs, endTs = startTs + 3600 })
    local ok = c2.ns:ApplyEvent({ id = relayed.id, author = "Arthur Pendragon", class = "WARRIOR", level = 60,
        instanceId = "brd", title = "", startTs = startTs, endTs = startTs + 3600, note = "",
        rev = relayed.rev, deleted = false, updatedAt = relayed.rev }, "Vex Ombrelame", true)
    assert(ok and #c2.ns:Events()[relayed.id].extraInstances == 0, "stripped relay stored first")
    Bus:FlushAll()
    assert(#c2.ns:Events()[relayed.id].extraInstances == 1, "complete copy of the same rev fills the extras back in")

    -- d. Validation: unknown ids, other types, duplicates dropped; capped to MAX_EVENT_INSTANCES
    local mixed = ns:AddEvent({ instances = { "nope", "brd", "hyjal", "brd", "lbrs", "ubrs", "st_f", "bmh" },
        startTs = startTs, endTs = startTs + 3600 })
    assert(mixed.instanceId == "brd", "first valid id becomes the main one")
    assert(#ns.GetEventInstances(mixed) == ns.MAX_EVENT_INSTANCES, "capped to " .. ns.MAX_EVENT_INSTANCES)
    for _, id in ipairs(mixed.extraInstances) do
        assert(id ~= "hyjal" and id ~= "brd", "raid and duplicate dropped")
    end

    -- e. Edits: a note-only edit keeps the extras, an explicit list replaces them, custom clears them
    ns:UpdateEvent(ev.id, { note = "x" })
    assert(#ev.extraInstances == 2, "note edit keeps extras")
    ns:UpdateEvent(ev.id, { instances = { "lbrs" } })
    assert(ev.instanceId == "lbrs" and #ev.extraInstances == 0, "explicit list replaces")
    ns:UpdateEvent(ev.id, { instances = {}, title = "Soirée" })
    assert(ev.instanceId == "" and #ev.extraInstances == 0 and ns.GetEventTitle(ev) == "Soirée", "custom clears")
    Bus:FlushAll()
    assert(c2.ns:Events()[ev.id].instanceId == "" and c2.ns.GetEventTitle(c2.ns:Events()[ev.id]) == "Soirée", "edit synced")

    -- f. Wording: Present -> Signed up / Inscrit
    assert(ns.L.STATUS_YES == "Signed up" and ns.L.INVITE_ALL == "Invite all signed up", "EN wording")
    assert(c2.ns.L.STATUS_YES == "Inscrit" and c2.ns.L.INVITE_ALL == "Inviter tous les inscrits", "FR wording")

    -- g. Guide: opens once on first launch, on top of the Esc stack; /sw help reopens it
    InstallUIMock(c1)
    local UI, EventsUI, env = ns.UI, ns.EventsUI, c1.env
    assert(not ns.db.helpSeen, "fresh account has not seen the guide")
    UI:Toggle()
    assert(UI.helpDialog and UI.helpDialog:IsShown(), "guide opens on first launch")
    assert(ns.db.helpSeen, "guide marked as seen")
    assert(UI.helpDialog:GetHeight() >= 300, "guide sized to its text")
    UI.helpDialog:Hide()
    UI:Toggle(); UI:Toggle()
    assert(not UI.helpDialog:IsShown(), "guide is not shown again")
    env.SlashCmdList.SCHEDULEWOW("help")
    assert(UI.helpDialog:IsShown(), "/sw help reopens it")
    UI.helpDialog.demoBtn._scripts.OnClick()
    assert(ns.Demo:IsActive() and not UI.helpDialog:IsShown(), "demo button starts the demo")
    ns.Demo:Stop()

    -- h. Modal: nothing forced ("any dungeon"), several dungeons, cap, the last one can be unchecked
    UI:SelectTab(2)
    EventsUI:OpenCreateModal()
    local m = EventsUI.modal
    m.mode = "dungeon"
    m.selectedInsts = {}
    EventsUI:RefreshModalMode()
    assert(#m.selectedInsts == 0, "no dungeon is forced: 'any dungeon' by default")
    local first = "dm"
    EventsUI:ToggleModalInstance(first)
    assert(#m.selectedInsts == 1, "one dungeon picked")
    EventsUI:ToggleModalInstance(first)
    assert(#m.selectedInsts == 0, "the last instance can be unchecked (back to 'any dungeon')")
    EventsUI:ToggleModalInstance(first)
    for _, id in ipairs({ "brd", "lbrs", "ubrs" }) do EventsUI:ToggleModalInstance(id) end
    assert(#m.selectedInsts == 4, "4 picks")
    EventsUI:ToggleModalInstance("st_f")
    assert(#m.selectedInsts == 4 and m.errorText:IsShown(), "5th pick refused with an inline error")
    EventsUI:ToggleModalInstance("ubrs")
    assert(#m.selectedInsts == 3, "unchecking works")
    m.dayTs = c1.ns.Theme.DayStart(Bus.nowServer + 86400)
    EventsUI:SubmitModal()
    local saved = ns:Events()[EventsUI.selectedEventId]
    assert(saved and #ns.GetEventInstances(saved) == 3 and saved.instanceId == first, "modal saves the 3 dungeons, first pick first")
    EventsUI:OpenEditModal(saved)
    assert(#m.selectedInsts == 3 and m.mode == "dungeon", "edit modal reloads the picks")
    m:Hide()

    -- h2. "Any raid" / "any dungeon": an event without a specific instance
    EventsUI:OpenCreateModal()
    assert(m.mode == "raid" and #m.selectedInsts == 0 and m.instAnyBtn, "create modal defaults to 'any raid'")
    m.dayTs = c1.ns.Theme.DayStart(Bus.nowServer + 2 * 86400)
    EventsUI:SubmitModal()
    local anyRaid = ns:Events()[EventsUI.selectedEventId]
    assert(anyRaid and anyRaid.instanceId == "" and anyRaid.title == "Raid", "generic raid saved as a plain titled event (old-client compatible)")
    assert(ns.GetGenericEventKind(anyRaid) == "raid" and ns.GetEventTitle(anyRaid) == ns.L.EVENT_TYPE_RAID, "generic raid shown in the player's language")
    EventsUI:OpenEditModal(anyRaid)
    assert(m.mode == "raid" and #m.selectedInsts == 0, "edit reopens a generic raid in Raid mode with 'any raid' checked")
    m.mode = "dungeon"
    EventsUI:RefreshModalMode()
    EventsUI:SubmitModal()
    local anyDung = ns:Events()[anyRaid.id]
    assert(ns.GetGenericEventKind(anyDung) == "dungeon" and ns.GetEventMaxSize(anyDung) == 5, "generic dungeon = 5-player event")
    assert(ns.GetEventTitle(anyDung) == ns.L.EVENT_TYPE_DUNGEON, "generic dungeon title localized")
    m:Hide()

    -- i. Drawing over an existing event: a drag starting on its card creates a new one;
    -- a plain click on the card still just selects it.
    local Theme = ns.Theme
    UI.weekStart = Theme.WeekStart(saved.startTs)
    EventsUI.selectedEventId = nil
    UI:Refresh()
    local card = EventsUI:FindCard(saved.id)
    assert(card and card.col, "card rendered with its column")
    local grid = EventsUI.grid
    env.GetCursorPosition = function() return 100, 600 - 1200 * 0.6 end
    card._scripts.OnMouseDown(card, "LeftButton")
    assert(grid.drag and grid.drag.fromCard == card, "drag starts from the card")
    env.IsMouseButtonDown = function() return false end
    grid:Update(0.016)
    card._scripts.OnClick(card, "LeftButton")
    assert(EventsUI.selectedEventId == saved.id and not m:IsShown(), "plain click selects, no new event")

    -- A click (with 1-minute jitter) on a card keeps an open dialog: only a real drag closes it.
    EventsUI:OpenEditModal(saved)
    env.GetCursorPosition = function() return 100, 600 - 1200 * 0.6 end
    card._scripts.OnMouseDown(card, "LeftButton")
    env.IsMouseButtonDown = function() return true end
    env.GetCursorPosition = function() return 100, 600 - 1201 * 0.6 end
    grid:Update(0.016)
    assert(m:IsShown() and not grid:IsCreateDragging(card), "jitter is not a drag and keeps the dialog")
    env.IsMouseButtonDown = function() return false end
    grid:Update(0.016)
    assert(m:IsShown() and m.editEvent == saved, "edit dialog still open after a click on a card")
    m:Hide()
    env.GetCursorPosition = function() return 100, 600 - 1200 * 0.6 end

    EventsUI.selectedEventId = nil
    card._scripts.OnMouseDown(card, "LeftButton")
    env.IsMouseButtonDown = function() return true end
    env.GetCursorPosition = function() return 100, 600 - 1320 * 0.6 end
    grid:Update(0.016)
    assert(grid:IsCreateDragging(card), "drag moved")
    card._scripts.OnClick(card, "LeftButton")
    assert(EventsUI.selectedEventId == nil, "release on the card must not select it")
    env.IsMouseButtonDown = function() return false end
    grid:Update(0.016)
    assert(m:IsShown() and m.editEvent == nil, "create modal opens for the drawn range")
    card._scripts.OnClick(card, "LeftButton") -- mouse-up processed after the drag ended
    assert(EventsUI.selectedEventId == nil, "late OnClick right after the drag is ignored too")
    env.GetCursorPosition = function() return 100, 100 end
end)

RunTest("22. v0.6 (Events tab first, dungeon art behind the event detail)", function()
    Bus:Reset()
    local c1 = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60, locale = "enUS" })
    c1:FireEvent("GUILD_ROSTER_UPDATE")
    Bus:FlushAll()
    local ns = c1.ns

    -- a. Every instance has art; unknown ids and custom events have none
    for _, inst in ipairs(ns.Instances.LIST) do
        local art = ns.Instances:GetArt(inst.id)
        assert(art and type(art.file) == "number" and art.aspect > 1 and art.focus >= 0 and art.focus <= 1, "art for " .. inst.id)
        assert(art.l >= 0 and art.r <= 1 and art.t >= 0 and art.b <= 1 and art.l < art.r and art.t < art.b, "art region for " .. inst.id)
    end
    assert(ns.Instances:GetArt("nope") == nil and ns.Instances:GetArt(nil) == nil, "no art for unknown ids")

    -- b. Events tab is first and selected when the window opens
    InstallUIMock(c1)
    ns.db.helpSeen = true
    local UI, EventsUI = ns.UI, ns.EventsUI
    UI:Toggle()
    assert(UI.activeTab == 2 and UI.eventsLeft:IsShown() and not UI.disposLeft:IsShown(), "opens on the Events tab")

    -- c. Detail header shows the first instance's art, cropped without stretching; custom events hide it
    local startTs = Bus.nowServer + 7200
    local ev = ns:AddEvent({ instances = { "alcaz", "brd" }, startTs = startTs, endTs = startTs + 3600 })
    UI.weekStart = ns.Theme.WeekStart(ev.startTs)
    EventsUI:SelectEvent(ev.id)
    local art, shade = EventsUI.detArt, EventsUI.detArtShade
    assert(art:IsShown() and shade:IsShown() and art._tex == ns.Instances:GetArt("alcaz").file, "art of the first instance")
    local hdr = EventsUI.detHeader
    local cc = art._coords
    local shown = (cc[2] - cc[1]) * 2992 / ((cc[4] - cc[3]) * 1684)
    local want = (hdr:GetWidth() - 2) / (hdr:GetHeight() - 2)
    assert(math.abs(shown - want) < 0.01, "crop keeps the header aspect (" .. shown .. " vs " .. want .. ")")
    assert(cc[1] >= 0 and cc[2] <= 1 and cc[3] >= 0 and cc[4] <= 1, "crop stays inside the image")

    local ony = ns:AddEvent({ instanceId = "ony", startTs = startTs, endTs = startTs + 3600 })
    EventsUI:SelectEvent(ony.id)
    assert(art._tex == ns.Instances:GetArt("ony").file and art._coords[2] <= 175 / 256 + 1e-9, "Onyxia crop stays in its art region")

    -- off-center focus: the band follows it but never leaves the painting's region
    local naxxArt = ns.Instances:GetArt("naxx")
    local naxx = ns:AddEvent({ instanceId = "naxx", startTs = startTs, endTs = startTs + 3600 })
    EventsUI:SelectEvent(naxx.id)
    cc = art._coords
    local mid = (cc[3] + cc[4]) / 2
    assert(mid < naxxArt.t + (naxxArt.b - naxxArt.t) * 0.5, "band moved up toward the focus")
    assert(cc[3] >= naxxArt.t - 1e-9 and cc[4] <= naxxArt.b + 1e-9 and cc[1] >= naxxArt.l and cc[2] <= naxxArt.r, "band inside the region")
    for _, h in ipairs({ 66, 92, 96, 122 }) do -- every header height
        hdr:SetHeight(h); EventsUI:LayoutHeaderArt()
        cc = art._coords
        shown = (cc[2] - cc[1]) * 512 / ((cc[4] - cc[3]) * 512)
        assert(math.abs(shown - (hdr:GetWidth() - 2) / (h - 2)) < 0.01 and cc[3] >= naxxArt.t - 1e-9 and cc[4] <= naxxArt.b + 1e-9,
            "crop at height " .. h)
    end

    local custom = ns:AddEvent({ title = "Soirée", startTs = startTs, endTs = startTs + 3600 })
    EventsUI:SelectEvent(custom.id)
    assert(not art:IsShown() and not shade:IsShown(), "no art for a custom event")
end)

---------------------------------------------------------------------------
-- TEST 23: v0.7 Adversarial Security & Wire Fuzzing
---------------------------------------------------------------------------
RunTest("23. v0.7 Security (fake authors, tombstone quota DoS, NaN/float wire, extraInstances relay)", function()
    Bus:Reset()
    local a = CreateClient({ name = "Alice Aube", class = "MAGE", level = 60 })
    local b = CreateClient({ name = "Bruno Brume", class = "DRUID", level = 60 })
    local c = CreateClient({ name = "Carl Coq", class = "ROGUE", level = 60 })
    for _, cl in ipairs({ a, b, c }) do cl:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()
    local now = Bus.nowServer

    -- a. Fake non-guild authors on relays must be rejected (prevents quota bypass & SV bloat)
    a.ns.Comm:Hello(true)
    Bus:FlushAll()
    local fakeSlot = {
        id = "FakeOutsider@999", author = "FakeOutsider", class = "MAGE", level = 60,
        startTs = now + 3600, endTs = now + 7200, roles = 4, cats = 2, instances = {},
        customText = "", rev = now, deleted = false, updatedAt = now,
    }
    local okFake, reasonFake = a.ns:ApplySlot(fakeSlot, "Carl Coq", true)
    assert(not okFake, "relayed slot for non-guild author must be rejected (got " .. tostring(reasonFake) .. ")")
    local okFakeEv = a.ns:ApplyEvent({
        id = "FakeOutsider@998", author = "FakeOutsider", class = "MAGE", level = 60,
        instanceId = "hyjal", title = "", startTs = now + 3600, endTs = now + 7200,
        note = "", rev = now, deleted = false, updatedAt = now,
    }, "Carl Coq", true)
    assert(not okFakeEv, "relayed event for non-guild author must be rejected")

    -- b. Targeted tombstone quota-poisoning DoS: attacker whispers 60 deleted events for Bruno;
    --    relayed tombstones are capped AND Bruno's direct authentic new event still succeeds!
    local poisoned = 0
    for i = 1, a.ns.MAX_EVENTS_PER_AUTHOR + 10 do
        local tomb = {
            id = "Bruno Brume@" .. (now + i), author = "Bruno Brume", class = "DRUID", level = 60,
            instanceId = "bd", title = "", startTs = now + 3600, endTs = now + 7200,
            note = "", rev = now, deleted = true, updatedAt = now,
        }
        if a.ns:ApplyEvent(tomb, "Carl Coq", true) then poisoned = poisoned + 1 end
    end
    assert(poisoned <= math.floor(a.ns.MAX_EVENTS_PER_AUTHOR / 4),
        "relayed tombstones must be capped (got " .. poisoned .. ")")
    -- Even if Bruno hits total quota with tombstones, a direct authentic event evicts oldest tombstone
    for i = 1, a.ns.MAX_EVENTS_PER_AUTHOR do
        a.ns:ApplyEvent({
            id = "Bruno Brume@" .. (now + 5000 + i), author = "Bruno Brume", class = "DRUID", level = 60,
            instanceId = "bd", title = "", startTs = now + 3600, endTs = now + 7200,
            note = "", rev = now + i, deleted = (i <= 5), updatedAt = now + i,
        }, "Bruno Brume", false)
    end
    local realEv = {
        id = "Bruno Brume@" .. (now + 99999), author = "Bruno Brume", class = "DRUID", level = 60,
        instanceId = "hyjal", title = "", startTs = now + 7200, endTs = now + 10800,
        note = "real", rev = now + 99999, deleted = false, updatedAt = now + 99999,
    }
    assert(a.ns:ApplyEvent(realEv, "Bruno Brume", false),
        "direct authentic event must evict oldest tombstone instead of being blocked by quota poisoning")

    -- c. NaN / inf / float / malformed Base36 / arbitrary class / whitespace title wire fuzzing
    local nanVal = 0 / 0
    assert(not a.ns:ValidSlot({
        id = "Alice Aube@1", author = "Alice Aube", rev = now, startTs = now + 3600, endTs = now + 7200,
        roles = nanVal, cats = 2, level = 60,
    }), "NaN roles must fail ValidSlot")
    assert(not a.ns:ValidSlot({
        id = "Alice Aube@2", author = "Alice Aube", rev = now, startTs = now + 3600, endTs = now + 7200,
        roles = 1.5, cats = 2, level = 59.9,
    }), "float roles/level must fail ValidSlot")
    assert(not a.ns:ValidEvent({
        id = "Alice Aube@3", author = "Alice Aube", rev = now, startTs = now + 3600, endTs = now + 7200,
        instanceId = "", title = "   \t  ", level = 60,
    }), "whitespace-only custom title must fail ValidEvent")
    -- Wire-level fuzz frames via OnMessage
    local badFrames = {
        "2L~Bruno Brume^1^1^WA^nan^zz^zz^nan^nan^^ok^0^0",
        "2L~Bruno Brume^1^1^WA^59.9^zz^zz^1.5^2^^ok^0^0",
        "2L~Bruno Brume^-1^1^WA^60^zz^zz^1^2^^ok^0^0",
        "2V~Bruno Brume^1^1^WA^nan^bd^^zz^zz^^0^0^",
        "2E~junk",
        "2LnoTilde",
    }
    local beforeSlots = 0
    for _ in pairs(a.ns:Slots()) do beforeSlots = beforeSlots + 1 end
    for _, msg in ipairs(badFrames) do
        a.ns.Comm:OnMessage("SchedWoW", msg, "GUILD", "Bruno Brume-ForeverRealm")
    end
    local afterSlots = 0
    for _ in pairs(a.ns:Slots()) do afterSlots = afterSlots + 1 end
    assert(afterSlots == beforeSlots, "all fuzzed wire frames must be rejected cleanly")

    -- Arbitrary class string stripped by NormalizeClassToken
    assert(a.ns.NormalizeClassToken("HUGE_BOGUS_CLASS_STRING") == "", "unknown class stripped")
    assert(a.ns.NormalizeClassToken("priest") == "PRIEST", "valid class uppercased")

    -- d. Same-rev extraInstances relay injection must be rejected against direct authentic events
    local directEv = a.ns:AddEvent({ instanceId = "brd", startTs = now + 7200, endTs = now + 10800 })
    Bus:FlushAll()
    local tampered = {
        id = directEv.id, author = "Alice Aube", class = "MAGE", level = 60,
        instanceId = "brd", extraInstances = { "lbrs", "ubrs" }, title = "",
        startTs = directEv.startTs, endTs = directEv.endTs, note = "",
        rev = directEv.rev, deleted = false, updatedAt = directEv.rev,
    }
    assert(not a.ns:ApplyEvent(tampered, "Carl Coq", true),
        "relay must not inject extraInstances into author's own direct event")
    assert(#a.ns:Events()[directEv.id].extraInstances == 0, "author's direct event remains unmodified")
    assert(not b.ns:ApplyEvent(tampered, "Carl Coq", true),
        "relay must not inject extraInstances into a direct event on peers either")
    assert(#b.ns:Events()[directEv.id].extraInstances == 0, "peer's direct event remains unmodified")
end)

---------------------------------------------------------------------------
-- TEST 24: v0.7 Sync Protocol Reliability, Lifecycle & Non-Forever
---------------------------------------------------------------------------
RunTest("24. v0.7 Sync (2D digest blind-spot fix, combat SYNC_WINDOW, priority queue, guild switch, version parity)", function()
    Bus:Reset()
    local a = CreateClient({ name = "Alice Aube", class = "MAGE", level = 60 })
    local b = CreateClient({ name = "Bruno Brume", class = "DRUID", level = 60 })
    for _, cl in ipairs({ a, b }) do cl:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()
    local now = Bus.nowServer

    -- a. 2D digest fixes the (maxRev, count) blind spot!
    --    Alice creates slot 1 (rev R1) and slot 2 (rev R2). Both sync to Bruno.
    local s1 = a.ns:AddMySlot(now + 3600, now + 7200, { roles = 4, cats = 2 })
    Bus:FlushAll()
    local s2 = a.ns:AddMySlot(now + 86400, now + 90000, { roles = 4, cats = 2 })
    Bus:FlushAll()
    assert(b.ns:Slots()[s1.id] and b.ns:Slots()[s2.id], "both slots synced initially")

    -- Simulate Bruno missing an edit to s1 while already holding newer s2 (same count=2, same maxRev after s2 edit!)
    b.online = false
    a.ns:UpdateMySlot(s1.id, { roles = 1, cats = 2, customText = "EditedS1" }) -- rev R3
    Bus:FlushAll()
    b.online = true
    a.ns:UpdateMySlot(s2.id, { roles = 4, cats = 2, customText = "EditedS2" }) -- rev R4 (reaches Bruno!)
    Bus:FlushAll()
    -- Both A and B now have sCnt=2 and sRev=R4, yet Bruno still has the old s1!
    assert(b.ns:Slots()[s1.id].customText ~= "EditedS1", "precondition: Bruno missed s1 edit while matching (maxRev, cnt)")
    -- Trigger sync: 2D digest mismatch MUST detect and repair s1!
    Bus:Advance(35)
    b.ns.Comm:Hello(true)
    Bus:FlushAll()
    assert(b.ns:Slots()[s1.id].customText == "EditedS1", "2D digest must repair missed older edit despite equal (maxRev, cnt)")

    -- b. Combat-safe SYNC_WINDOW: Hello() during 90s combat still accepts replies after combat ends!
    a.inCombat = true
    local s3 = b.ns:AddMySlot(now + 172800, now + 176400, { roles = 2, cats = 2 })
    Bus:FlushAll()
    -- Alice's store drops s3 locally and requests sync while in combat
    a.ns:Slots()[s3.id] = nil
    Bus:Advance(35)
    a.ns.Comm:Hello(true)
    -- Stay in combat for 90s (> 60s SYNC_WINDOW!)
    Bus:Advance(90)
    assert(a.ns.Comm:QueueSize() > 0, "frames stay queued during combat")
    a.inCombat = false
    Bus:FlushAll()
    assert(a.ns:Slots()[s3.id] ~= nil, "SYNC_WINDOW armed on 2E transmit allows catch-up even after >60s combat")

    -- c. Priority queue: live GUILD broadcast drains ahead of queued WHISPER frames
    a.inCombat = true
    a.ns.Comm:Reconcile("Bruno Brume", {}, false) -- queues WHISPER dump frames
    local sLive = a.ns:AddMySlot(now + 259200, now + 262800, { roles = 4, cats = 2 }) -- queues GUILD 2L
    local idxBefore = #Bus.allSentPackets
    a.inCombat = false
    a.ns.Comm:Pump() -- single pump tick!
    assert(Bus.allSentPackets[idxBefore + 1] and Bus.allSentPackets[idxBefore + 1].channel == "GUILD",
        "live GUILD broadcast must jump ahead of queued WHISPER sync frames")
    Bus:FlushAll()
    assert(b.ns:Slots()[sLive.id] ~= nil, "live slot delivered")

    -- d. PLAYER_GUILD_UPDATE clears cached roster immediately
    assert(a.ns:IsGuildMember("Bruno Brume"), "Bruno in roster before guild change")
    a:FireEvent("PLAYER_GUILD_UPDATE", "player")
    assert(not a.ns:IsGuildMember("Bruno Brume"), "roster wiped immediately on PLAYER_GUILD_UPDATE")
    a:FireEvent("GUILD_ROSTER_UPDATE")

    -- e. Permanent SendAddonMessage error drops immediately without 5 retries
    local attempts = 0
    local origSend = a.env.C_ChatInfo.SendAddonMessage
    a.env.C_ChatInfo.SendAddonMessage = function()
        attempts = attempts + 1
        return a.env.Enum.SendAddonMessageResult.InvalidMessage
    end
    a.ns.Comm:BroadcastSlots({ sLive })
    a.ns.Comm:Pump()
    assert(attempts == 1 and a.ns.Comm:QueueSize() == 0, "permanent send error must drop immediately without retries")
    a.env.C_ChatInfo.SendAddonMessage = origSend

    -- f. Offline peer whispers are skipped cleanly (no chat error spam)
    Bus.guildOnline["Bruno Brume"] = false
    a:FireEvent("GUILD_ROSTER_UPDATE")
    assert(a.ns:IsPlayerOnline("Bruno Brume") == false, "offline status tracked from guild roster")
    local pkBefore = #Bus.allSentPackets
    a.ns.Comm:SendSummary("WHISPER", "Bruno Brume")
    Bus:FlushAll()
    local sentToOffline = 0
    for i = pkBefore + 1, #Bus.allSentPackets do
        if Bus.allSentPackets[i].target == "Bruno Brume" then sentToOffline = sentToOffline + 1 end
    end
    assert(sentToOffline == 0, "whispers to known-offline guildmates must be dropped cleanly")
    Bus.guildOnline["Bruno Brume"] = true
    a:FireEvent("GUILD_ROSTER_UPDATE")

    -- g. Non-Forever client preserves Name-Realm normalization & TOC/Core version parity
    local retail = CreateClient({ name = "Thrall", realm = "Hyjal", interface = 110002 })
    assert(not retail.ns.IS_FOREVER, "non-Forever interface sets IS_FOREVER=false")
    assert(retail.ns.Normalize("Jaina") == "Jaina-Hyjal", "non-Forever appends realm")
    assert(retail.ns.Normalize("Jaina-Dalaran") == "Jaina-Dalaran", "non-Forever preserves cross-realm")
    local toc = ReadAll("ScheduleWoW.toc")
    local tocVer = toc:match("## Version:%s*(%S+)")
    assert(tocVer == a.ns.VERSION, "ScheduleWoW.toc version (" .. tostring(tocVer) .. ") must match Core.lua ns.VERSION (" .. tostring(a.ns.VERSION) .. ")")
end)

---------------------------------------------------------------------------
-- TEST 25: v0.7 Gameplay (5p dungeon cap, offline skip), Sharing, Smart Heatmap & UI Polish
---------------------------------------------------------------------------
RunTest("25. v0.7 Gameplay, Sharing (/g & Discord), Smart Heatmap (5p/10p/20p) & UI Polish", function()
    Bus:Reset()
    local c1 = CreateClient({ name = "Arthur Pendragon", class = "WARRIOR", level = 60, locale = "enUS" })
    local c2 = CreateClient({ name = "Claire Lumiere", class = "PRIEST", level = 60, locale = "frFR" })
    Bus.guildMembers = { "Arthur Pendragon", "Claire Lumiere", "Tank Un", "Heal Deux", "Dps Trois", "Dps Quatre", "Dps Cinq", "Offline Six" }
    Bus.guildOnline["Offline Six"] = false
    for _, cl in ipairs({ c1, c2 }) do cl:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()
    local ns = c1.ns
    local now = Bus.nowServer

    -- a. 5-player dungeon with 6+ signed-up players caps invites at 5 and NEVER converts to raid!
    local dung = ns:AddEvent({ instanceId = "bmh", startTs = now + 3600, endTs = now + 7200, note = "Fast run" })
    ns:SetMyRSVP(dung.id, "yes", 1)
    for idx, pname in ipairs({ "Claire Lumiere", "Tank Un", "Heal Deux", "Dps Trois", "Dps Quatre", "Dps Cinq", "Offline Six" }) do
        ns:ApplyRSVP({
            id = dung.id .. "|" .. pname, eventId = dung.id, player = pname, class = "MAGE", level = 60,
            status = "yes", roles = 4, rev = now + idx, deleted = false, updatedAt = now + idx,
        }, pname, false)
    end
    local queued = ns.GroupInvite:InviteEventPresent(dung.id)
    assert(queued == 4, "5-player dungeon while solo must invite at most 4 others (got " .. queued .. ")")
    assert(not ns.GroupInvite.needRaid, "5-player dungeon must NEVER trigger raid conversion")
    for _ = 1, 15 do Bus:Advance(0.4) end
    assert(#c1.invitesSent == 4 and c1.raidConversions == 0, "4 invites sent, 0 raid conversions")
    for _, invName in ipairs(c1.invitesSent) do
        assert(invName ~= "Offline Six", "known-offline player must not be invited")
    end

    -- b. Guild announcement (/g) & Discord export (<t:ts:F>)
    local gLine = ns.FormatGuildAnnouncement(dung)
    assert(gLine:find("Blackmaw Hold", 1, true) and gLine:find("/5", 1, true) and #gLine <= 250, "guild announcement format")
    assert(ns.AnnounceEventInGuild(dung.id) and #c1.chatSent == 1 and c1.chatSent[1].chatType == "GUILD", "announced in GUILD")
    local disc = ns.FormatDiscordExport(dung)
    assert(disc:find("<t:" .. dung.startTs .. ":F>", 1, true) and disc:find("Fast run", 1, true), "Discord native Unix timestamp & note")

    -- c. Smart CanFormGroup (5p / 10p / 20p) & short instance titles
    local T, H, D = ns.ROLE_TANK, ns.ROLE_HEAL, ns.ROLE_DPS
    assert(ns.Theme.CanFormGroup({ T, H, D, D, D }, 5), "5p full group")
    assert(not ns.Theme.CanFormGroup({ T, H, D, D, D }, 10), "5 players cannot fill 10p raid")
    assert(ns.Theme.CanFormGroup({ T, T, H, H, D, D, D, D, D, D }, 10), "10p full raid (2T/2H/6D)")
    assert(ns.GetEventShortTitle(dung) == "BMH", "short title for narrow multi-lane cards")

    -- d. UI Polish checks: Demo badge, past-day click, last-role guard, Discord modal, minimap toggle, searchable picker
    InstallUIMock(c1)
    ns.db.helpSeen = true
    local UI, EventsUI, Theme = ns.UI, ns.EventsUI, ns.Theme
    UI:Toggle()
    assert(UI.demoBanner and not UI.demoBanner:IsShown(), "demo banner hidden outside demo")
    ns.Demo:Start()
    assert(UI.demoBanner:IsShown(), "demo banner visible during demo")
    assert(not ns.AnnounceEventInGuild(dung.id), "guild announce blocked during demo")
    ns.Demo:Stop()
    assert(not UI.demoBanner:IsShown(), "demo banner hidden after demo exit")

    -- Check-in last role uncheck guard
    UI:SelectTab(2)
    EventsUI:SelectEvent(dung.id)
    local tankCb = EventsUI.rsvpRoleChecks[1]
    tankCb:SetChecked(false)
    EventsUI:OnCheckinRoleToggled(tankCb)
    assert(tankCb:GetChecked(), "unchecking last role while signed up snaps back to checked")

    -- Discord copy modal opens with timestamp text
    EventsUI:OpenDiscordExport(dung)
    assert(EventsUI.discordDialog and EventsUI.discordDialog:IsShown(), "Discord copy dialog opens")
    assert(EventsUI.discordDialog.editBox:GetText():find("<t:" .. dung.startTs .. ":F>", 1, true), "Discord box populated")
    EventsUI.discordDialog:Hide()

    -- Availability tab: event markers, smart filter state, Slot Editor search & My level filter
    UI:SelectTab(1)
    assert(UI.grid.eventMarkerPool.used >= 1, "scheduled event marker rendered on Availability grid")
    UI:OpenQuickNewSlot()
    assert(UI.editor and UI.editor:IsShown(), "+ Add Slot opens Slot Editor")
    UI.editor.instSearch:SetText("bmh")
    UI.editor.instSearch._scripts.OnTextChanged(UI.editor.instSearch)
    assert(UI.editor.instCheckPool.used == 2, "search 'bmh' filters to Any/All + Blackmaw Hold (got " .. UI.editor.instCheckPool.used .. ")")
    UI.editor:Hide()

    -- Minimap toggle slash command
    ns.Integration:Init()
    assert(not ns.db.minimap.hide, "minimap visible by default")
    c1.env.SlashCmdList.SCHEDULEWOW("minimap")
    assert(ns.db.minimap.hide == true, "/sw minimap hides minimap button")
    c1.env.SlashCmdList.SCHEDULEWOW("minimap")
    assert(ns.db.minimap.hide == false, "/sw minimap restores minimap button")
end)

---------------------------------------------------------------------------
-- TEST 26: v0.7 review fixes
---------------------------------------------------------------------------
RunTest("26. v0.7 Review fixes (relay-only author cap, transient send errors, /g bytes & cooldown, Discord mentions, orphan grace, guild realm)", function()
    Bus:Reset()
    local a = CreateClient({ name = "Alice Aube", class = "MAGE", level = 60, locale = "enUS" })
    local b = CreateClient({ name = "Bruno Brume", class = "DRUID", level = 60 })
    local c = CreateClient({ name = "Carl Coq", class = "ROGUE", level = 60 })
    for _, cl in ipairs({ a, b, c }) do cl:FireEvent("GUILD_ROSTER_UPDATE") end
    Bus:FlushAll()
    local ns = a.ns
    local now = Bus.nowServer

    local function Slot(author, cid)
        return {
            id = author .. "@" .. cid, author = author, class = "MAGE", level = 60,
            startTs = now + 3600, endTs = now + 7200, roles = 4, cats = 2, instances = {},
            customText = "", rev = now, deleted = false, updatedAt = now,
        }
    end

    -- a. The guild-wide author cap only limits RELAYED records: a member's own broadcast always lands.
    ns:AddMySlot(now + 3600, now + 7200, { roles = 4, cats = 2 })
    local savedCap = ns.MAX_GUILD_AUTHORS
    ns.MAX_GUILD_AUTHORS = 1
    local okDirect, whyDirect = ns:ApplySlot(Slot("Bruno Brume", "901"), "Bruno Brume", false)
    assert(okDirect, "direct record must bypass the relayed author cap (got " .. tostring(whyDirect) .. ")")
    local okRelay, whyRelay = ns:ApplySlot(Slot("Carl Coq", "902"), "Bruno Brume", true)
    assert(not okRelay and whyRelay == "guild author limit reached", "relayed new author over cap rejected (got " .. tostring(whyRelay) .. ")")
    ns.MAX_GUILD_AUTHORS = savedCap
    assert(ns.MAX_GUILD_AUTHORS >= 1000, "relayed author cap covers a full 1000-member guild")

    -- b. Unknown / transient send results keep bounded retries instead of being dropped at once.
    Bus:FlushAll()
    local attempts = 0
    local origSend = a.env.C_ChatInfo.SendAddonMessage
    local E = a.env.Enum.SendAddonMessageResult
    E.AddOnMessageLockdown = 11 -- enum value not in the permanent list (encounter lockdown on newer clients)
    a.env.C_ChatInfo.SendAddonMessage = function()
        attempts = attempts + 1
        return E.AddOnMessageLockdown
    end
    ns.Comm:BroadcastSlots({ Slot("Alice Aube", "903") })
    for _ = 1, 8 do
        Bus:Advance(1.5)
        ns.Comm:Pump()
    end
    a.env.C_ChatInfo.SendAddonMessage = origSend
    assert(attempts >= 2, "transient/unknown send error must be retried (attempts=" .. attempts .. ")")
    assert(ns.Comm:QueueSize() == 0, "retries stay bounded by MAX_TRIES")

    -- c. Guild announcement: byte-safe truncation on UTF-8 boundaries + anti double-click cooldown.
    local cut = ns.TruncateBytesUTF8(string.rep("\195\169", 200), 245)
    assert(#cut <= 245 and #cut % 2 == 0, "byte truncation never splits a 2-byte codepoint (len " .. #cut .. ")")
    assert(ns.TruncateBytesUTF8("short", 245) == "short", "short strings untouched")
    local ev = ns:AddEvent({ title = "Raid night", startTs = now + 7200, endTs = now + 10800, note = "@everyone bring flasks @here" })
    assert(ev, "custom event created")
    assert(#ns.FormatGuildAnnouncement(ev) <= 245, "announcement fits the chat byte cap")
    local sentBefore = #a.chatSent
    assert(ns.AnnounceEventInGuild(ev.id), "first announcement sent")
    assert(not ns.AnnounceEventInGuild(ev.id), "immediate second announcement blocked by cooldown")
    assert(#a.chatSent == sentBefore + 1, "only one guild message sent")
    Bus:Advance(11)
    assert(ns.AnnounceEventInGuild(ev.id), "announcement allowed again after cooldown")

    -- d. Discord export never pings (@everyone / @here neutralized with a zero-width space).
    local disc = ns.FormatDiscordExport(ev)
    assert(not disc:find("@everyone", 1, true) and not disc:find("@here", 1, true), "Discord mentions neutralized")
    assert(disc:find("bring flasks", 1, true), "note text still exported")

    -- e. Orphan check-in grace counts from local receipt, not from its (older) updatedAt.
    local orphanEvId = "Bruno Brume@9099"
    local oldTs = now - 3600
    local okRv, whyRv = ns:ApplyRSVP({
        id = orphanEvId .. "|Carl Coq", eventId = orphanEvId, player = "Carl Coq", class = "ROGUE", level = 60,
        status = "yes", roles = 4, rev = oldTs, deleted = false, updatedAt = oldTs,
    }, "Carl Coq", false)
    assert(okRv, "orphan check-in applied (got " .. tostring(whyRv) .. ")")
    ns:Prune()
    assert(ns:RSVPs()[orphanEvId .. "|Carl Coq"], "freshly received orphan kept during grace even if updatedAt is old")
    Bus:Advance(121)
    ns:Prune()
    assert(ns:RSVPs()[orphanEvId .. "|Carl Coq"] == nil, "orphan purged once the 120 s grace has elapsed")

    -- f. Guild key uses the guild's home realm when it differs from the character's realm.
    local origInfo = a.env.GetGuildInfo
    a.env.GetGuildInfo = function() return "Les Gardiens", "Membre", 3, "Other Realm" end
    local key = ns:GuildKey()
    a.env.GetGuildInfo = origInfo
    assert(key and key:sub(-11) == "|OtherRealm", "guild realm normalized into GuildKey (got " .. tostring(key) .. ")")
    assert(ns:GuildKey():sub(-13) == "|ForeverRealm", "same-realm guild keeps the player's realm")

    -- g. Distinct short tags for Deadmines vs Dire Maul on narrow cards.
    assert(ns.Instances:GetShortName("dm") ~= ns.Instances:GetShortName("dml"), "DM and Dire Maul short tags differ")
end)

---------------------------------------------------------------------------
-- Summary
---------------------------------------------------------------------------
print(string.format("\n=== ScheduleWoW Test Summary: %d passed, %d failed ===", passed, failed))
if failed > 0 then
    os.exit(1)
end
