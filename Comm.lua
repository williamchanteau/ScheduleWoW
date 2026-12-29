-- ScheduleWoW v0.7: Conflict-free P2P Guild Synchronization
--
-- Wire protocol v2 (prefix "SchedWoW", every emitted frame strictly <= 250 bytes):
--   Direct broadcasts (authoritative: sender MUST match owner):
--     2L~slot~slot...      Personal availability slots
--     2V~event~event...    Guild events
--     2C~rsvp~rsvp...      Event check-ins (RSVPs)
--   Sync relays (WHISPER only from guild members during active sync reconciliation):
--     2l~slot~slot...      Relayed availability slots
--     2v~event~event...    Relayed guild events
--     2c~rsvp~rsvp...      Relayed event check-ins
--   Summary & reconciliation:
--     2S~owner=sRev.sCnt:eRev.eCnt:rRev.rCnt~...
--     2D~owner=sDig.eDig.rDig~...   (v0.7 optional per-owner digests; ignored by v0.4-v0.6)
--     2N                   (v1.0, before 2E) I refuse relays: only send me your own records
--     2E                   End of summary
--   Multi-part chunking (automatically splits any logical frame > 250 bytes):
--     2P~msgId~idx~total~slice
local _, ns = ...

local Comm = {}
ns.Comm = Comm

local MAX_MSG = 250       -- Hard limit below WoW's 255-byte addon message cap
local MAX_TOKENS = 6      -- Short burst capacity, then 1 message / second
local MAX_TRIES = 5
local SYNC_WINDOW = 60    -- Seconds a client accepts sync relay whispers after transmitting 2E
local SYNC_WINDOW_MAX = 180 -- Ceiling when extending an active sync window during large transfers
local CHUNK_TTL = 45      -- Seconds before incomplete multi-part buffers expire
-- Abuse limits (the protocol is public): bounded memory and bounded replies per peer.
local MAX_QUEUE_WHISPER = 400   -- Outbound whisper frames above which sync replies are dropped
local MAX_CHUNK_BUFFERS = 64    -- Open multi-part buffers, all senders
local MAX_CHUNK_PER_SENDER = 6  -- Open multi-part buffers per sender
local SUMMARY_TTL = 60          -- Seconds a summary may stay idle without another 2S/2D/2E frame
local MAX_SUMMARY_OWNERS = 500  -- Owners accepted in one peer summary
local RECONCILE_COOLDOWN = 15   -- Seconds between two reconciliations for the same peer
local MAX_SEEN_SENDERS = 200
local DIGEST_MOD = 60466175     -- 36^5 - 1: <= 5 base36 chars, exact integer math in Lua 5.1 doubles

-- Two O(1) FIFO ring queues: live GUILD broadcasts always drain ahead of best-effort WHISPER dumps.
local guildQ = { head = 1, tail = 0 }
local whisperQ = { head = 1, tail = 0 }
local function QSize(q) return q.tail - q.head + 1 end
local function QPush(q, item)
    q.tail = q.tail + 1
    q[q.tail] = item
end
local function QPeek(q)
    return q.head <= q.tail and q[q.head] or nil
end
local function QPop(q)
    if q.head > q.tail then return nil end
    local item = q[q.head]
    q[q.head] = nil
    q.head = q.head + 1
    if q.head > q.tail then q.head, q.tail = 1, 0 end
    return item
end

local tokens = MAX_TOKENS
local lastRefill = GetTime and GetTime() or 0
local msgSeq = 0
local partialSummary = {}   -- key -> { ts, firstTs, n, sum, noRelay }
local chunkBuffers = {}
local lastReconcile = {}    -- sender -> GetTime() of the last reconciliation
local pendingReconcile = {} -- sender -> { theirs, fromGuild, noRelay } deferred to the end of the cooldown
local globalSyncUntil = -1
local globalSyncCap = -1
local peerSyncUntil = {}
local peerSyncCap = {}
local guildEpoch = 0        -- bumped on a guild change: delayed replies of the old guild are void

local function Dbg(...) ns.Debug(...) end
local seenSenders, seenSendersCount = {}, 0 -- raw sender names already reported by /sw debug
local function Where(channel, target)
    return target and (channel .. " " .. string.format("%q", target)) or channel
end

---------------------------------------------------------------------------
-- Compact Base36, Strict Decoders & Escaping Helpers
---------------------------------------------------------------------------
local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"

local function ToB36(n)
    n = tonumber(n)
    if not n or n ~= n or n == math.huge or n == -math.huge or n <= 0 then return "0" end
    n = math.floor(n)
    local out = {}
    while n > 0 do
        local rem = n % 36
        out[#out + 1] = B36:sub(rem + 1, rem + 1)
        n = math.floor(n / 36)
    end
    local rev = {}
    for i = #out, 1, -1 do rev[#rev + 1] = out[i] end
    return table.concat(rev)
end

local function FromB36(s)
    if type(s) ~= "string" or #s < 1 or #s > 10 then return nil end
    if not s:match("^[0-9a-zA-Z]+$") then return nil end
    local v = tonumber(s, 36)
    if not v or v ~= v or v == math.huge or v < 0 then return nil end
    return v
end

local function FromDecInt(s)
    if type(s) ~= "string" or #s < 1 or #s > 6 then return nil end
    if not s:match("^%d+$") then return nil end
    return tonumber(s)
end

-- Pure-Lua 5.1 order-independent record hash (safe in 53-bit IEEE-754 doubles: 60466175 * 131 < 8e9).
local function HashRec(id, rev)
    local h = 5381
    for i = 1, #id do
        h = (h * 131 + id:byte(i)) % DIGEST_MOD
    end
    h = (h * 131 + ((rev or 0) % DIGEST_MOD)) % DIGEST_MOD
    return h == 0 and 1 or h
end

local function Esc(s)
    if not s or s == "" then return "" end
    return (s:gsub("%%", "%%25"):gsub("~", "%%7E"):gsub("%^", "%%5E"))
end

local function Unesc(s)
    if not s or s == "" then return "" end
    return (s:gsub("%%5E", "^"):gsub("%%7E", "~"):gsub("%%25", "%%"))
end

local function EscListItem(s)
    if not s or s == "" then return "" end
    return (Esc(s):gsub(",", "%%2C"))
end

local function UnescListItem(s)
    if not s or s == "" then return "" end
    return Unesc((s:gsub("%%2C", ",")))
end

-- Compact 2-character class codes (passthrough for unknown tokens)
local CLASS_TO_CODE = {
    WARRIOR = "WA", PALADIN = "PA", HUNTER = "HU", ROGUE = "RO",
    PRIEST = "PR", DEATHKNIGHT = "DK", SHAMAN = "SH", MAGE = "MA",
    WARLOCK = "WL", MONK = "MO", DRUID = "DR", DEMONHUNTER = "DH", EVOKER = "EV",
}
local CODE_TO_CLASS = {}
for k, v in pairs(CLASS_TO_CODE) do CODE_TO_CLASS[v] = k end

local function EncodeClass(tok)
    if not tok or tok == "" then return "" end
    local u = tok:upper()
    return CLASS_TO_CODE[u] or u
end

local function DecodeClass(code)
    if not code or code == "" then return "" end
    local tok = CODE_TO_CLASS[code] or code
    return ns.NormalizeClassToken and ns.NormalizeClassToken(tok) or ""
end

local STATUS_TO_CODE = { yes = "y", maybe = "m", no = "n" }
local CODE_TO_STATUS = { y = "yes", m = "maybe", n = "no" }

-- Safe split keeping empty trailing/interior fields (unlike gmatch)
local function SplitFields(str, sep)
    local res = {}
    local start = 1
    while true do
        local pos = str:find(sep, start, true)
        if not pos then
            res[#res + 1] = str:sub(start)
            break
        end
        res[#res + 1] = str:sub(start, pos - 1)
        start = pos + 1
    end
    return res
end

---------------------------------------------------------------------------
-- Record Codecs (Slots, Events, RSVPs)
---------------------------------------------------------------------------
local function EncodeSlot(r)
    local _, cid = ns.ParseOwnedId(r.id)
    if not cid then return nil end
    local dur = math.max(1, (r.endTs or 0) - (r.startTs or 0))
    local instStr = table.concat(r.instances or {}, ",")
    local updDelta = math.max(0, (r.updatedAt or r.rev) - r.rev)
    return table.concat({
        r.author,
        ToB36(cid),
        ToB36(r.rev),
        EncodeClass(r.class),
        tostring(r.level or 0),
        ToB36(r.startTs),
        ToB36(dur),
        tostring(r.roles or 0),
        tostring(r.cats or 0),
        instStr,
        Esc(r.customText or ""),
        r.deleted and "1" or "0",
        ToB36(updDelta),
    }, "^")
end

local function DecodeSlot(str)
    local f = SplitFields(str, "^")
    if #f < 13 then return nil end
    local author = f[1]
    local cid = FromB36(f[2])
    local rev = FromB36(f[3])
    local classToken = DecodeClass(f[4])
    local level = FromDecInt(f[5])
    local startTs = FromB36(f[6])
    local dur = FromB36(f[7])
    local roles = FromDecInt(f[8])
    local cats = FromDecInt(f[9])
    local instStr = f[10]
    local customText = Unesc(f[11])
    local deleted = (f[12] == "1")
    local updDelta = FromB36(f[13]) or 0
    if not (author and author ~= "" and cid and rev and level and startTs and dur and roles and cats) then
        return nil
    end
    local instances = {}
    if instStr and instStr ~= "" then
        for id in instStr:gmatch("[^,]+") do
            instances[#instances + 1] = id
            if #instances >= 64 then break end
        end
    end
    return {
        id = author .. "@" .. cid,
        author = author,
        class = classToken,
        level = level,
        startTs = startTs,
        endTs = startTs + dur,
        roles = roles,
        cats = cats,
        instances = instances,
        customText = customText,
        rev = rev,
        deleted = deleted,
        updatedAt = rev + updDelta,
    }
end

local function EncodeEvent(ev)
    local _, eid = ns.ParseOwnedId(ev.id)
    if not eid then return nil end
    local dur = math.max(1, (ev.endTs or 0) - (ev.startTs or 0))
    local updDelta = math.max(0, (ev.updatedAt or ev.rev) - ev.rev)
    local fields = {
        ev.author,
        ToB36(eid),
        ToB36(ev.rev),
        EncodeClass(ev.class),
        tostring(ev.level or 0),
        ev.instanceId or "",
        Esc(ev.title or ""),
        ToB36(ev.startTs),
        ToB36(dur),
        Esc(ev.note or ""),
        ev.deleted and "1" or "0",
        ToB36(updDelta),
        -- v0.5: extra instances. Older versions only read 12 fields and keep the first instance.
        table.concat(ev.extraInstances or {}, ","),
    }
    -- v1.2: approval mode, wanted classes bitmask, and confirmed player names.
    -- Omitted when all default/empty so open events stay 13 fields (0 extra bytes).
    local approval = ev.approval and true or false
    local wanted = ns.NormalizeWantedClasses and ns.NormalizeWantedClasses(ev.wantedClasses) or 0
    local accepted = (approval and type(ev.accepted) == "table") and ev.accepted or {}
    if approval or wanted > 0 or #accepted > 0 then
        local encAccepted = {}
        for i, name in ipairs(accepted) do
            encAccepted[i] = EscListItem(name)
        end
        fields[14] = approval and "1" or "0"
        fields[15] = ToB36(wanted)
        fields[16] = table.concat(encAccepted, ",")
    end
    return table.concat(fields, "^")
end

local function DecodeEvent(str)
    local f = SplitFields(str, "^")
    if #f < 12 then return nil end
    local author = f[1]
    local eid = FromB36(f[2])
    local rev = FromB36(f[3])
    local classToken = DecodeClass(f[4])
    local level = FromDecInt(f[5])
    local instanceId = f[6]
    local title = Unesc(f[7])
    local startTs = FromB36(f[8])
    local dur = FromB36(f[9])
    local note = Unesc(f[10])
    local deleted = (f[11] == "1")
    local updDelta = FromB36(f[12]) or 0
    if not (author and author ~= "" and eid and rev and level and startTs and dur) then
        return nil
    end
    local extraInstances = {}
    if f[13] and f[13] ~= "" then
        for id in f[13]:gmatch("[^,]+") do
            extraInstances[#extraInstances + 1] = id
            if #extraInstances >= 8 then break end -- ApplyEvent validates and caps further
        end
    end
    local approval = false
    if f[14] ~= nil and f[14] ~= "" then
        if f[14] == "1" then
            approval = true
        elseif f[14] ~= "0" then
            return nil
        end
    end
    local wantedClasses = 0
    if f[15] ~= nil and f[15] ~= "" then
        local w = FromB36(f[15])
        if not w or w > ns.ALL_WANTED_CLASSES then return nil end
        wantedClasses = w
    end
    local accepted = {}
    if f[16] ~= nil and f[16] ~= "" then
        local items = SplitFields(f[16], ",")
        if #items > ns.MAX_EVENT_ACCEPTED then return nil end
        for _, raw in ipairs(items) do
            local name = UnescListItem(raw)
            if not ns.ValidOwnerName(name) then return nil end
            accepted[#accepted + 1] = name
        end
    end
    return {
        id = author .. "@" .. eid,
        author = author,
        class = classToken,
        level = level,
        instanceId = instanceId,
        extraInstances = extraInstances,
        title = title,
        startTs = startTs,
        endTs = startTs + dur,
        note = note,
        approval = approval,
        wantedClasses = wantedClasses,
        accepted = accepted,
        rev = rev,
        deleted = deleted,
        updatedAt = rev + updDelta,
    }
end

local function EncodeRSVP(rv)
    local evAuthor, eid = ns.ParseOwnedId(rv.eventId)
    if not evAuthor or not eid then return nil end
    local sCode = STATUS_TO_CODE[rv.status]
    if not sCode then return nil end
    local updDelta = math.max(0, (rv.updatedAt or rv.rev) - rv.rev)
    return table.concat({
        evAuthor,
        ToB36(eid),
        rv.player,
        ToB36(rv.rev),
        EncodeClass(rv.class),
        tostring(rv.level or 0),
        sCode,
        tostring(rv.roles or 0),
        rv.deleted and "1" or "0",
        ToB36(updDelta),
    }, "^")
end

local function DecodeRSVP(str)
    local f = SplitFields(str, "^")
    if #f < 10 then return nil end
    local evAuthor = f[1]
    local eid = FromB36(f[2])
    local player = f[3]
    local rev = FromB36(f[4])
    local classToken = DecodeClass(f[5])
    local level = FromDecInt(f[6])
    local status = CODE_TO_STATUS[f[7]]
    local roles = FromDecInt(f[8])
    local deleted = (f[9] == "1")
    local updDelta = FromB36(f[10]) or 0
    if not (evAuthor and evAuthor ~= "" and eid and player and player ~= "" and rev and level and status and roles) then
        return nil
    end
    local eventId = evAuthor .. "@" .. eid
    return {
        id = eventId .. "|" .. player,
        eventId = eventId,
        player = player,
        class = classToken,
        level = level,
        status = status,
        roles = roles,
        rev = rev,
        deleted = deleted,
        updatedAt = rev + updDelta,
    }
end

---------------------------------------------------------------------------
-- Outbound Queue (rate-limited, combat-safe, strict <= 250 bytes per frame)
---------------------------------------------------------------------------
local function EnqueueRaw(msg, channel, target, onSent)
    if ns.demoStore then return end -- /sw demo: sample data never leaves this client
    local q = (channel == "WHISPER") and whisperQ or guildQ
    -- Sync replies are best effort: under flood, drop them rather than grow the queue forever.
    if channel == "WHISPER" and QSize(whisperQ) >= MAX_QUEUE_WHISPER then
        Dbg("queue full, whisper to %q dropped", tostring(target))
        return
    end
    if #msg > MAX_MSG then
        -- Split oversized logical frame into multi-part 2P chunks guaranteed <= 250 bytes.
        msgSeq = msgSeq + 1
        local idStr = ToB36(msgSeq)
        -- Reserve space for worst-case header: "2P~<id>~99~99~"
        local chunkMax = MAX_MSG - (#idStr + 12)
        if chunkMax < 40 then chunkMax = 40 end
        local total = math.ceil(#msg / chunkMax)
        for idx = 1, total do
            local slice = msg:sub((idx - 1) * chunkMax + 1, idx * chunkMax)
            local frame = string.format("2P~%s~%d~%d~%s", idStr, idx, total, slice)
            QPush(q, { msg = frame, channel = channel, target = target, tries = 0, onSent = (idx == total) and onSent or nil })
        end
    else
        QPush(q, { msg = msg, channel = channel, target = target, tries = 0, onSent = onSent })
    end
end

-- Only failures that can never succeed on retry are dropped at once. Anything else (throttles,
-- encounter lockdown, values added by future clients) keeps the bounded MAX_TRIES retries.
local PERMANENT_SEND_ERRORS = {
    "InvalidPrefix", "InvalidMessage", "InvalidChatType", "NotInGroup",
    "TargetRequired", "InvalidChannel", "NotInGuild", "TargetOffline",
}
local function IsTransientSendError(result)
    local E = Enum and Enum.SendAddonMessageResult
    if E then
        for _, key in ipairs(PERMANENT_SEND_ERRORS) do
            if E[key] ~= nil and result == E[key] then return false end
        end
    end
    return true
end

function Comm:Pump()
    local now = GetTime()
    tokens = math.min(MAX_TOKENS, tokens + (now - lastRefill))
    lastRefill = now
    if (QSize(guildQ) == 0 and QSize(whisperQ) == 0) or tokens < 1 or (InCombatLockdown and InCombatLockdown()) then
        return
    end

    -- Priority: drain live GUILD broadcasts before best-effort WHISPER sync dumps.
    local q = QSize(guildQ) > 0 and guildQ or whisperQ
    local item = QPeek(q)
    if not item then return end

    if item.channel == "GUILD" and not (IsInGuild and IsInGuild()) then
        Dbg("not in a guild, GUILD frame dropped")
        QPop(q)
        return
    end
    if item.channel == "WHISPER" and item.target and ns:IsPlayerOnline(item.target) == false then
        Dbg("peer %q offline, WHISPER frame dropped", tostring(item.target))
        QPop(q)
        return
    end
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then
        QPop(q)
        return
    end

    local result = C_ChatInfo.SendAddonMessage(ns.PREFIX, item.msg, item.channel, item.target)
    local ok = result == nil or result == true or result == 0
        or (Enum and Enum.SendAddonMessageResult and result == Enum.SendAddonMessageResult.Success)
    if ok then
        QPop(q)
        tokens = tokens - 1
        Dbg("sent %s -> %s (%d bytes)", item.msg:sub(1, 2), Where(item.channel, item.target), #item.msg)
        if item.onSent then item.onSent() end
    elseif not IsTransientSendError(result) then
        Dbg("send PERMANENT error %s -> %s, result=%s (dropped)", item.msg:sub(1, 2),
            Where(item.channel, item.target), tostring(result))
        QPop(q)
    else
        item.tries = item.tries + 1
        tokens = 0
        Dbg("send FAILED %s -> %s, result=%s (try %d/%d)", item.msg:sub(1, 2),
            Where(item.channel, item.target), tostring(result), item.tries, MAX_TRIES)
        if item.tries >= MAX_TRIES then
            QPop(q)
        end
    end
end

function Comm:QueueSize()
    return QSize(guildQ) + QSize(whisperQ)
end

if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(0.2, function() Comm:Pump() end)
end

---------------------------------------------------------------------------
-- Sending Batched Records & Summaries
---------------------------------------------------------------------------
local function SendBatch(header, encodeFn, list, channel, target)
    if not list or #list == 0 then return end
    local buf = header
    for _, rec in ipairs(list) do
        local enc = encodeFn(rec)
        if enc then
            if #header + 1 + #enc > MAX_MSG then
                -- Flush current buffer first, then send oversized single record (auto-chunked by EnqueueRaw).
                if buf ~= header then
                    EnqueueRaw(buf, channel, target)
                    buf = header
                end
                EnqueueRaw(header .. "~" .. enc, channel, target)
            else
                if #buf + 1 + #enc > MAX_MSG and buf ~= header then
                    EnqueueRaw(buf, channel, target)
                    buf = header
                end
                buf = buf .. "~" .. enc
            end
        end
    end
    if buf ~= header then
        EnqueueRaw(buf, channel, target)
    end
end

function Comm:BroadcastSlots(list)
    if IsInGuild and IsInGuild() then
        SendBatch("2L", EncodeSlot, list, "GUILD")
    end
end

function Comm:BroadcastEvents(list)
    if IsInGuild and IsInGuild() then
        SendBatch("2V", EncodeEvent, list, "GUILD")
    end
end

-- Confirming a roster is one click per player, and each full copy of a raid takes several frames:
-- send the latest state once per window instead of once per click.
local EVENT_COALESCE = 3
local eventSoon = {}
function Comm:BroadcastEventSoon(eventId)
    if eventSoon[eventId] then return end
    eventSoon[eventId] = true
    local epoch = guildEpoch
    C_Timer.After(EVENT_COALESCE, function()
        eventSoon[eventId] = nil
        local events = epoch == guildEpoch and ns:Events()
        local ev = events and events[eventId]
        if ev then Comm:BroadcastEvents({ ev }) end
    end)
end

function Comm:BroadcastRSVPs(list)
    if IsInGuild and IsInGuild() then
        SendBatch("2C", EncodeRSVP, list, "GUILD")
    end
end

-- My own records that reached me through a third party are never re-sent (see ApplySlot). They
-- are still counted in my summary, or every peer would send them back to me at each hello.
local function Sendable(rec, owner)
    return not (rec.viaRelay and owner == ns.me)
end

-- A guildmate who got my event while running v0.4-v1.1, or through one, holds the right revision
-- without its approval / wanted classes, and summaries (id + rev) cannot tell. Only I can be sure
-- of the full copy, so I send it at each login, mine or theirs. Open events have nothing to lose.
local function MustResend(ev)
    return ev.author == ns.me and not ev.deleted and Sendable(ev, ev.author)
        and (ev.approval or (ev.wantedClasses or 0) > 0) and ev.endTs > GetServerTime()
end

-- Per-owner summary across all 3 collections:
-- entry = { sRev, sCnt, sDig, eRev, eCnt, eDig, rRev, rCnt, rDig }
local function EnsureSummaryEntry(sum, owner)
    local e = sum[owner]
    if not e then
        e = { sRev = 0, sCnt = 0, sDig = 0, eRev = 0, eCnt = 0, eDig = 0, rRev = 0, rCnt = 0, rDig = 0 }
        sum[owner] = e
    end
    return e
end

local function BuildSummary()
    -- Peers prune at different times: a leftover expired record would change the digest of its
    -- author and make everyone re-send all of that author's records.
    ns:Prune()
    local sum = {}
    local store = ns:GuildStore()
    if not store then return sum end

    for _, r in pairs(store.slots) do
        local e = EnsureSummaryEntry(sum, r.author)
        e.sCnt = e.sCnt + 1
        if r.rev > e.sRev then e.sRev = r.rev end
        e.sDig = (e.sDig + HashRec(r.id, r.rev)) % DIGEST_MOD
    end
    for _, ev in pairs(store.events) do
        local e = EnsureSummaryEntry(sum, ev.author)
        e.eCnt = e.eCnt + 1
        if ev.rev > e.eRev then e.eRev = ev.rev end
        e.eDig = (e.eDig + HashRec(ev.id, ev.rev)) % DIGEST_MOD
    end
    for _, rv in pairs(store.rsvps) do
        local e = EnsureSummaryEntry(sum, rv.player)
        e.rCnt = e.rCnt + 1
        if rv.rev > e.rRev then e.rRev = rv.rev end
        e.rDig = (e.rDig + HashRec(rv.id, rv.rev)) % DIGEST_MOD
    end
    return sum
end

function Comm:SendSummary(channel, target)
    local summary = BuildSummary()
    local buf = "2S"
    local dbuf = "2D"
    for owner, e in pairs(summary) do
        local enc = string.format("%s=%s.%d:%s.%d:%s.%d",
            owner,
            ToB36(e.sRev), e.sCnt,
            ToB36(e.eRev), e.eCnt,
            ToB36(e.rRev), e.rCnt)
        if #buf + 1 + #enc > MAX_MSG and buf ~= "2S" then
            EnqueueRaw(buf, channel, target)
            buf = "2S"
        end
        buf = buf .. "~" .. enc

        local denc = string.format("%s=%s.%s.%s", owner, ToB36(e.sDig), ToB36(e.eDig), ToB36(e.rDig))
        if #dbuf + 1 + #denc > MAX_MSG and dbuf ~= "2D" then
            EnqueueRaw(dbuf, channel, target)
            dbuf = "2D"
        end
        dbuf = dbuf .. "~" .. denc
    end
    if buf ~= "2S" then
        EnqueueRaw(buf, channel, target)
    end
    if dbuf ~= "2D" then
        EnqueueRaw(dbuf, channel, target)
    end
    -- Arm SYNC_WINDOW when 2E is actually transmitted (not queued) so combat lockdown never expires it.
    local function ArmSyncWindow()
        local t = GetTime()
        if channel == "GUILD" then
            globalSyncUntil = math.max(globalSyncUntil, t + SYNC_WINDOW)
            globalSyncCap = math.max(globalSyncCap, t + SYNC_WINDOW_MAX)
        elseif channel == "WHISPER" and target then
            peerSyncUntil[target] = math.max(peerSyncUntil[target] or 0, t + SYNC_WINDOW)
            peerSyncCap[target] = math.max(peerSyncCap[target] or 0, t + SYNC_WINDOW_MAX)
        end
    end
    -- Unknown to v0.7 and older, which ignore it and keep sending relays that I refuse.
    if ns:GetRelayTrust() == "none" then EnqueueRaw("2N", channel, target) end
    EnqueueRaw("2E", channel, target, ArmSyncWindow)
end

local lastHello = -1000
local helloWaiting = false
function Comm:Hello(force)
    if not (IsInGuild and IsInGuild()) or not ns.me then
        Dbg("hello skipped: not in a guild or player unknown")
        return
    end
    if not ns:GuildKey() then
        if helloWaiting then return end
        helloWaiting = true
        Dbg("hello delayed: guild name not available yet")
        if C_Timer and C_Timer.After then
            C_Timer.After(5, function()
                helloWaiting = false
                Comm:Hello(force)
            end)
        end
        return
    end
    -- Forever: no sync before the guild roster gives my full name, or peers would reject
    -- everything I send under the first-name-only UnitName(). Keep asking for the roster.
    if ns.IS_FOREVER and not ns.meResolved then
        if helloWaiting then return end
        helloWaiting = true
        Dbg("hello delayed: waiting for my full name from the guild roster")
        if C_GuildInfo and C_GuildInfo.GuildRoster then
            C_GuildInfo.GuildRoster()
        elseif GuildRoster then
            GuildRoster()
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(5, function()
                helloWaiting = false
                Comm:Hello(force)
            end)
        end
        return
    end
    local now = GetTime()
    if not force and (now - lastHello) < 30 then return end
    lastHello = now
    Dbg("hello: sending my summary to GUILD")
    self:SendSummary("GUILD")
    local resend = {}
    for _, ev in pairs(ns:Events() or {}) do
        if MustResend(ev) then resend[#resend + 1] = ev end
    end
    self:BroadcastEvents(resend)
end

-- Nothing queued, pending or half received from the previous guild may reach the new one.
function Comm:OnGuildChanged()
    guildEpoch = guildEpoch + 1
    guildQ = { head = 1, tail = 0 }
    whisperQ = { head = 1, tail = 0 }
    for _, t in ipairs({ partialSummary, chunkBuffers, lastReconcile, pendingReconcile, peerSyncUntil, peerSyncCap }) do
        wipe(t)
    end
    globalSyncUntil, globalSyncCap = -1, -1
    lastHello = -1000 -- the new guild gets its hello right away
end

---------------------------------------------------------------------------
-- Reconciliation
---------------------------------------------------------------------------
local function SortByRev(a, b) return a.rev < b.rev end

function Comm:Reconcile(sender, theirs, fromGuild, noRelay)
    if ns.IS_FOREVER and not ns.meResolved then return end
    local store = ns:GuildStore()
    if not store then return end

    -- One reconciliation per peer per cooldown across channels: prevents dual GUILD+WHISPER
    -- dump floods while still deferring legitimate resyncs to the end of the cooldown.
    local now = GetTime()
    local rkey = sender
    local last = lastReconcile[rkey]
    if last and now - last < RECONCILE_COOLDOWN then
        Dbg("summary from %q deferred (cooldown)", sender)
        local pend = pendingReconcile[rkey]
        if pend then
            pend.theirs = theirs
            pend.fromGuild = pend.fromGuild or fromGuild
            pend.noRelay = noRelay
            return
        end
        pendingReconcile[rkey] = { theirs = theirs, fromGuild = fromGuild, noRelay = noRelay }
        if C_Timer and C_Timer.After then
            C_Timer.After(RECONCILE_COOLDOWN - (now - last), function()
                local p = pendingReconcile[rkey]
                pendingReconcile[rkey] = nil
                if p then
                    lastReconcile[rkey] = nil
                    Comm:Reconcile(sender, p.theirs, p.fromGuild, p.noRelay)
                end
            end)
        end
        return
    end
    lastReconcile[rkey] = now
    for k, t in pairs(lastReconcile) do
        if now - t >= RECONCILE_COOLDOWN then lastReconcile[k] = nil end
    end

    local mine = BuildSummary()
    local slotsToSend, eventsToSend, rsvpsToSend = {}, {}, {}
    local function CanSend(rec, owner)
        return Sendable(rec, owner) and (not noRelay or owner == ns.me)
    end

    for _, r in pairs(store.slots) do
        local t = theirs[r.author]
        local m = mine[r.author]
        local tRev = t and t.sRev or 0
        local tCnt = t and t.sCnt or 0
        local digDiff = t and t.sDig ~= nil and m and m.sDig ~= t.sDig
        if CanSend(r, r.author) and (r.rev > tRev or (m and tCnt < m.sCnt) or digDiff) then
            slotsToSend[#slotsToSend + 1] = r
        end
    end

    for _, ev in pairs(store.events) do
        local t = theirs[ev.author]
        local m = mine[ev.author]
        local tRev = t and t.eRev or 0
        local tCnt = t and t.eCnt or 0
        local digDiff = t and t.eDig ~= nil and m and m.eDig ~= t.eDig
        if CanSend(ev, ev.author) and (ev.rev > tRev or (m and tCnt < m.eCnt) or digDiff
            or (fromGuild and MustResend(ev))) then
            eventsToSend[#eventsToSend + 1] = ev
        end
    end

    for _, rv in pairs(store.rsvps) do
        local t = theirs[rv.player]
        local m = mine[rv.player]
        local tRev = t and t.rRev or 0
        local tCnt = t and t.rCnt or 0
        local digDiff = t and t.rDig ~= nil and m and m.rDig ~= t.rDig
        if CanSend(rv, rv.player) and (rv.rev > tRev or (m and tCnt < m.rCnt) or digDiff) then
            rsvpsToSend[#rsvpsToSend + 1] = rv
        end
    end

    Dbg("summary from %q (%s): I send %d slots, %d events, %d check-ins", sender,
        fromGuild and "GUILD" or "WHISPER", #slotsToSend, #eventsToSend, #rsvpsToSend)
    if #slotsToSend > 0 or #eventsToSend > 0 or #rsvpsToSend > 0 then
        table.sort(slotsToSend, SortByRev)
        table.sort(eventsToSend, SortByRev)
        table.sort(rsvpsToSend, SortByRev)

        local epoch = guildEpoch
        local function Dispatch()
            if epoch ~= guildEpoch or ns:IsPlayerOnline(sender) == false then return end
            -- Order matters: send slots & events before RSVPs so events exist before check-ins.
            SendBatch("2l", EncodeSlot, slotsToSend, "WHISPER", sender)
            SendBatch("2v", EncodeEvent, eventsToSend, "WHISPER", sender)
            SendBatch("2c", EncodeRSVP, rsvpsToSend, "WHISPER", sender)
        end

        local delay = fromGuild and (1 + math.random() * 4) or 0
        if delay > 0 and C_Timer and C_Timer.After then
            C_Timer.After(delay, Dispatch)
        else
            Dispatch()
        end
    end

    -- If the sender has data we lack (higher rev, higher count, or different digest), whisper our summary once.
    if fromGuild then
        local needFromThem = false
        local trusted = ns:IsRelayTrusted(sender) -- otherwise I would refuse all but its own records
        for owner, t in pairs(theirs) do
            local m = mine[owner]
            if (trusted or owner == sender) and (not m
                or m.sRev < t.sRev or m.sCnt < t.sCnt or (t.sDig ~= nil and m.sDig ~= t.sDig)
                or m.eRev < t.eRev or m.eCnt < t.eCnt or (t.eDig ~= nil and m.eDig ~= t.eDig)
                or m.rRev < t.rRev or m.rCnt < t.rCnt or (t.rDig ~= nil and m.rDig ~= t.rDig))
            then
                needFromThem = true
                break
            end
        end
        if needFromThem then
            Dbg("%q has data I lack: whispering my summary", sender)
            self:SendSummary("WHISPER", sender)
        end
    end
end

---------------------------------------------------------------------------
-- Reception & Strict Ownership Enforcement
---------------------------------------------------------------------------
local function IsRelayAllowed(channel, sender)
    if channel ~= "WHISPER" then return false end
    -- Until my full name is known I cannot tell my own relayed records from others'.
    if ns.IS_FOREVER and not ns.meResolved then return false end
    if not ns:IsGuildMember(sender) then return false end
    if not ns:IsRelayTrusted(sender) then return false end
    local now = GetTime()
    if now <= globalSyncUntil then return true end
    local peerUntil = peerSyncUntil[sender]
    if peerUntil and now <= peerUntil then return true end
    return false
end

-- Relayed records in the player's own name are kept (edits from another PC, reinstall
-- recovery); /sw debug surfaces them so a forgery made by a third party can be spotted.
local ownRelayCounts = {}
local function NoteOwnRelayed(sender, count)
    if count <= 0 or not ns.IsDebug() then return end
    local pending = ownRelayCounts[sender]
    ownRelayCounts[sender] = (pending or 0) + count
    if pending then return end
    local function Flush()
        local n = ownRelayCounts[sender]
        ownRelayCounts[sender] = nil
        if n and n > 0 then ns.Debug(ns.L.RELAYED_OWN_RECORDS, n, sender) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(2, Flush) else Flush() end
end

local function ExtendSyncWindowOnProgress(sender)
    local now = GetTime()
    if now <= globalSyncUntil and globalSyncUntil < globalSyncCap then
        globalSyncUntil = math.min(globalSyncCap, math.max(globalSyncUntil, now + 20))
    end
    local pu = peerSyncUntil[sender]
    local pc = peerSyncCap[sender]
    if pu and pc and now <= pu and pu < pc then
        peerSyncUntil[sender] = math.min(pc, math.max(pu, now + 20))
    end
end

local function CleanupStaleChunks(now)
    for key, buf in pairs(chunkBuffers) do
        if now - buf.ts > CHUNK_TTL then
            chunkBuffers[key] = nil
        end
    end
    for key, ps in pairs(partialSummary) do
        if now - ps.ts > SUMMARY_TTL or now - (ps.firstTs or ps.ts) > SUMMARY_TTL * 3 then
            partialSummary[key] = nil
        end
    end
    for peer, untilTs in pairs(peerSyncUntil) do
        if now > untilTs then
            peerSyncUntil[peer] = nil
            peerSyncCap[peer] = nil
        end
    end
end

local RECORD_KINDS = {
    ["2L"] = { decode = DecodeSlot, apply = "ApplySlot", owner = "author" },
    ["2V"] = { decode = DecodeEvent, apply = "ApplyEvent", owner = "author" },
    ["2C"] = { decode = DecodeRSVP, apply = "ApplyRSVP", owner = "player" },
    ["2l"] = { decode = DecodeSlot, apply = "ApplySlot", owner = "author", relay = true },
    ["2v"] = { decode = DecodeEvent, apply = "ApplyEvent", owner = "author", relay = true },
    ["2c"] = { decode = DecodeRSVP, apply = "ApplyRSVP", owner = "player", relay = true },
}

-- Keyed per channel: a peer's GUILD hello and WHISPER reply can interleave; sharing
-- one buffer made the second "2E" reconcile against an empty summary (full dump).
local function OpenSummary(sender, channel)
    local key = sender .. "|" .. channel
    local now = GetTime()
    CleanupStaleChunks(now)
    local ps = partialSummary[key]
    if not ps then
        ps = { ts = now, firstTs = now, n = 0, sum = {} }
        partialSummary[key] = ps
    else
        ps.ts = now
    end
    return ps
end

function Comm:ProcessFrame(msg, channel, sender)
    if msg == "2E" then
        local key = sender .. "|" .. channel
        local ps = partialSummary[key]
        local theirs = ps and ps.sum or {}
        partialSummary[key] = nil
        self:Reconcile(sender, theirs, channel == "GUILD", ps and ps.noRelay)
        return
    end
    if msg == "2N" then
        OpenSummary(sender, channel).noRelay = true
        return
    end
    if #msg < 3 or msg:sub(3, 3) ~= "~" then return end
    local tag = msg:sub(1, 2)
    local body = msg:sub(4)

    -- Direct authoritative records (2L/2V/2C): sender MUST equal author/player.
    -- Sync relay records (2l/2v/2c): WHISPER only, from guild member, inside active sync window.
    local kind = RECORD_KINDS[tag]
    if kind then
        local relayOk = kind.relay and IsRelayAllowed(channel, sender) or false
        local changed, ownRelayed = false, 0
        local applied, rejected, firstReason = 0, 0, nil
        for chunk in body:gmatch("[^~]+") do
            local rec = kind.decode(chunk)
            local ok, reason = false, "undecodable record"
            if rec then
                local owner = rec[kind.owner]
                -- Always allow if sender is the owner themselves; otherwise require relay permission.
                local allowRelay = relayOk and (sender ~= owner)
                if kind.relay and sender ~= owner and not allowRelay then
                    ok, reason = false, string.format("relay of %q refused (no sync window or untrusted)", tostring(owner))
                else
                    ok, reason = ns[kind.apply](ns, rec, sender, allowRelay)
                    if ok and allowRelay and owner == ns.me then ownRelayed = ownRelayed + 1 end
                end
            end
            if ok then
                changed = true
                applied = applied + 1
            else
                rejected = rejected + 1
                firstReason = firstReason or reason
            end
        end
        Dbg("recv %s from %q via %s: %d applied, %d ignored%s", tag, sender, channel, applied, rejected,
            firstReason and (" (" .. tostring(firstReason) .. ")") or "")
        if kind.relay and applied > 0 then ExtendSyncWindowOnProgress(sender) end
        if kind.relay then NoteOwnRelayed(sender, ownRelayed) end
        if changed then ns:Refresh() end
        return
    end

    if tag == "2S" or tag == "2D" then
        local ps = OpenSummary(sender, channel)
        local sum = ps.sum
        if tag == "2S" then
            for pair in body:gmatch("[^~]+") do
                local owner, sR, sC, eR, eC, rR, rC = pair:match("^(.+)=([%w]+)%.(%d+):([%w]+)%.(%d+):([%w]+)%.(%d+)$")
                if owner and not sum[owner] and ps.n >= MAX_SUMMARY_OWNERS then owner = nil end
                if owner then
                    local e = sum[owner]
                    if not e then
                        ps.n = ps.n + 1
                        e = {}
                        sum[owner] = e
                    end
                    e.sRev = FromB36(sR) or 0
                    e.sCnt = FromDecInt(sC) or 0
                    e.eRev = FromB36(eR) or 0
                    e.eCnt = FromDecInt(eC) or 0
                    e.rRev = FromB36(rR) or 0
                    e.rCnt = FromDecInt(rC) or 0
                end
            end
        else -- "2D": optional per-owner digests from v0.7+ peers
            for pair in body:gmatch("[^~]+") do
                local owner, sD, eD, rD = pair:match("^(.+)=([%w]+)%.([%w]+)%.([%w]+)$")
                if owner and not sum[owner] and ps.n >= MAX_SUMMARY_OWNERS then owner = nil end
                if owner then
                    local e = sum[owner]
                    if not e then
                        ps.n = ps.n + 1
                        e = { sRev = 0, sCnt = 0, eRev = 0, eCnt = 0, rRev = 0, rCnt = 0 }
                        sum[owner] = e
                    end
                    e.sDig = FromB36(sD)
                    e.eDig = FromB36(eD)
                    e.rDig = FromB36(rD)
                end
            end
        end
    end
end

function Comm:OnMessage(prefix, msg, channel, sender)
    if prefix ~= ns.PREFIX or not ns.me or type(msg) ~= "string" then return end
    if ns.demoStore then return end -- real guild data resyncs when the demo ends
    local rawSender = sender
    sender = ns.Normalize(sender)
    if not sender or sender == ns.me then return end
    if ns.IsDebug() and not seenSenders[rawSender] then
        if seenSendersCount >= MAX_SEEN_SENDERS then
            wipe(seenSenders)
            seenSendersCount = 0
        end
        seenSenders[rawSender] = true
        seenSendersCount = seenSendersCount + 1
        Dbg("first message from raw sender %q -> %q (me=%q, channel %s)",
            tostring(rawSender), sender, tostring(ns.me), tostring(channel))
    end
    if channel ~= "GUILD" and channel ~= "WHISPER" then return end
    if channel == "WHISPER" and not ns:IsGuildMember(sender) then
        Dbg("whisper from %q ignored: not in my guild roster (%s)", sender,
            next(ns.roster) == nil and "roster not loaded yet" or "name not found")
        return
    end
    -- Proof of presence: the cached roster can lag behind a login, and replies to a guildmate
    -- listed offline are dropped. The next roster update stays authoritative.
    if ns.roster[sender] then ns.rosterOnline[sender] = true end
    if msg:sub(1, 1) ~= "2" then return end -- Ignore legacy v0.1 frames cleanly
    ns.lastSyncActivity = GetTime() -- footer "Syncing..." indicator

    if msg:sub(1, 3) == "2P~" then
        local idStr, idxStr, totalStr, slice = msg:match("^2P~([^~]+)~(%d+)~(%d+)~(.*)$")
        local idx, total = tonumber(idxStr), tonumber(totalStr)
        if not (idStr and idx and total and slice) then return end
        if total < 2 or total > 16 or idx < 1 or idx > total then return end

        local now = GetTime()
        CleanupStaleChunks(now)
        local key = sender .. "|" .. channel .. "|" .. idStr
        local buf = chunkBuffers[key]
        if not buf then
            -- Bounded reassembly memory: few open buffers per sender and overall.
            local all, mine = 0, 0
            local prefix = sender .. "|"
            for k in pairs(chunkBuffers) do
                all = all + 1
                if k:sub(1, #prefix) == prefix then mine = mine + 1 end
            end
            if all >= MAX_CHUNK_BUFFERS or mine >= MAX_CHUNK_PER_SENDER then return end
        end
        if not buf or buf.total ~= total then
            buf = { total = total, parts = {}, received = 0, ts = now }
            chunkBuffers[key] = buf
        end
        if not buf.parts[idx] then
            buf.parts[idx] = slice
            buf.received = buf.received + 1
            buf.ts = now
        end
        if buf.received == buf.total then
            local assembled = table.concat(buf.parts)
            chunkBuffers[key] = nil
            self:ProcessFrame(assembled, channel, sender)
        end
        return
    end

    self:ProcessFrame(msg, channel, sender)
end
