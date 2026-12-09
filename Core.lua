--[[
  LilyPad - shared guild notes for places, NPCs, players, items and anything else.
  Core: data, networking and the note API. Everything visual lives in the other files.
]]
local ADDON, LP = ...
-- Everything stays private to the add-on; Init.lua publishes a tiny table for the key bindings

LP.VERSION = "1.0.0-beta.1"
LP.PREFIX = "LILYPAD1"
local PREFIX, SEP = LP.PREFIX, "\t"
local MAX_TEXT, MAX_SUBJECT, MAX_PARTS = 400, 30, 4
LP.MAX_TEXT, LP.MAX_SUBJECT = MAX_TEXT, MAX_SUBJECT
local MAX_CLOCK_SKEW = 86400

LP.TEXTURES = "Interface\\AddOns\\LilyPad\\Textures\\"
function LP.Tex(name) return LP.TEXTURES .. name end

-- The four kinds of note. `key` ties unit/item notes to the thing they describe.
LP.TYPES = {
    { id = "pin",     label = "Place",        icon = "icon_place",   color = { 0.96, 0.58, 0.72 } },
    { id = "unit",    label = "NPC / Player", icon = "icon_unit",    color = { 0.47, 0.82, 0.38 } },
    { id = "item",    label = "Item",         icon = "icon_item",    color = { 1.00, 0.82, 0.30 } },
    { id = "general", label = "General",      icon = "icon_general", color = { 0.55, 0.80, 0.95 } },
}
LP.TYPE_BY_ID = {}
for _, t in ipairs(LP.TYPES) do LP.TYPE_BY_ID[t.id] = t end

-- Forward declarations / shared state
local db, guildKey, guildGeneration = nil, nil, 0
local sendQueue = {}
local noteIndex, byKey, indexDirty = {}, {}, true
local officers, officersLoaded, officersDirty = {}, false, true
local pendingDeletes, pendingEdits, pendingCount = {}, {}, 0
local partials, partialCount = {}, 0
local stats = { dirty = true, live = 0, tombs = 0, oldTombs = 0, authors = {} }
local lastAnswer, lastNotify = -999, -999
local synced, updateWarned = false, false
LP.sendQueue = sendQueue

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
-- Midnight-era clients can hand add-ons "secret" values that must not be inspected
local function IsSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
LP.IsSecret = IsSecret

-- Names may arrive with or without a realm suffix; compare only the character part
local function NameOnly(n) return (tostring(n or ""):match("^[^-]+")) or "" end
LP.NameOnly = NameOnly

function LP.Print(msg) print("|cff78cd5cLilyPad:|r " .. tostring(msg)) end
local Print = LP.Print

local function MyName() return (UnitName("player")) end
LP.MyName = MyName

-- Longest prefix of s that is at most `max` bytes and never splits a multi-byte character
local function Utf8Head(s, max)
    if #s <= max then return s end
    local cut = max
    while cut > 0 do
        local b = s:byte(cut + 1)
        if b and b >= 0x80 and b < 0xC0 then cut = cut - 1 else break end
    end
    return s:sub(1, cut)
end

-- A number from the network, or nil if it is missing, NaN or infinite
local function Num(v)
    v = tonumber(v)
    if v and v == v and v > -math.huge and v < math.huge then return v end
end
LP.Num = Num

-- Replaces anything that isn't well-formed UTF-8 with "?" and drops invisible / text-direction characters
-- that could be used to disguise who wrote a note or what it says.
local function ScrubUtf8(s)
    if s:find("[\128-\255]") then
        local out, i, n = {}, 1, #s
        while i <= n do
            local b = s:byte(i)
            local len = (b < 0x80 and 1) or (b >= 0xC2 and b <= 0xDF and 2) or (b >= 0xE0 and b <= 0xEF and 3) or (b >= 0xF0 and b <= 0xF4 and 4)
            local ok = len and (i + len - 1 <= n)
            if ok and len > 1 then
                for k = 1, len - 1 do
                    local c = s:byte(i + k)
                    if c < 0x80 or c > 0xBF then ok = false; break end
                end
                if ok then
                    local b2 = s:byte(i + 1)
                    if (b == 0xE0 and b2 < 0xA0) or (b == 0xED and b2 > 0x9F) or (b == 0xF0 and b2 < 0x90) or (b == 0xF4 and b2 > 0x8F) then ok = false end
                end
            end
            if ok then out[#out + 1] = s:sub(i, i + len - 1); i = i + len else out[#out + 1] = "?"; i = i + 1 end
        end
        s = table.concat(out)
        s = s:gsub("\226\128[\139-\143]", "")    -- zero-width space / joiners / direction marks
        s = s:gsub("\226\128[\170-\174]", "")    -- embedding and override controls
        s = s:gsub("\226\129[\166-\169]", "")    -- isolate controls
        s = s:gsub("\239\187\191", "")            -- byte order mark
    end
    return s
end

-- Removes control characters and "|" (so no colour/link escapes), collapses spaces and caps the length
local function Clean(s, max)
    s = tostring(s or ""):gsub("[%c|]", " ")
    s = ScrubUtf8(s)
    s = s:gsub("%s+", " ")
    s = s:gsub("^ ", "")
    s = s:gsub(" $", "")
    if max then
        s = Utf8Head(s, max)
        s = s:gsub(" $", "")
    end
    return s
end
LP.Clean = Clean

-- Like Clean but keeps spacing exactly, because chunks of one note are re-joined afterwards
local function CleanChunk(s) return (tostring(s or ""):gsub("[%c|]", " ")) end

---------------------------------------------------------------------------
-- Versions
---------------------------------------------------------------------------
local function ParseVersion(v)
    if type(v) ~= "string" or #v > 64 then return nil end
    local major, minor, patch, suffix = v:match("^(%d+)%.(%d+)%.(%d+)(.*)$")
    if not major then return nil end
    local pre
    if suffix ~= "" then
        local value = suffix:match("^%-([%w%.%-]+)$")
        if not value or value:sub(1, 1) == "." or value:sub(-1) == "." or value:find("..", 1, true) then return nil end
        pre = {}
        for part in value:gmatch("[^.]+") do pre[#pre + 1] = part end
    end
    return { tonumber(major), tonumber(minor), tonumber(patch), pre }
end

local function VersionIsNewer(candidate, current)
    local a, b = ParseVersion(candidate), ParseVersion(current)
    if not a or not b then return false end
    for i = 1, 3 do
        if a[i] ~= b[i] then return a[i] > b[i] end
    end
    if not a[4] then return b[4] ~= nil end
    if not b[4] then return false end
    for i = 1, math.max(#a[4], #b[4]) do
        local x, y = a[4][i], b[4][i]
        if not x then return false end
        if not y then return true end
        if x ~= y then
            local xn, yn = x:match("^%d+$"), y:match("^%d+$")
            if xn and yn then
                x, y = x:gsub("^0+", ""), y:gsub("^0+", "")
                if #x ~= #y then return #x > #y end
                return x > y
            end
            if xn then return false end
            if yn then return true end
            return x > y
        end
    end
    return false
end
LP.VersionIsNewer = VersionIsNewer

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
LP.MOD_CHOICES = { "CTRL", "ALT", "SHIFT", "CTRL-SHIFT", "CTRL-ALT", "ALT-SHIFT", "OFF" }
LP.MOD_LABEL = {
    CTRL = "Ctrl + click", ALT = "Alt + click", SHIFT = "Shift + click", ["CTRL-SHIFT"] = "Ctrl + Shift + click",
    ["CTRL-ALT"] = "Ctrl + Alt + click", ["ALT-SHIFT"] = "Alt + Shift + click", OFF = "Disabled",
}
local MOD_VALID = {}
for _, m in ipairs(LP.MOD_CHOICES) do MOD_VALID[m] = true end

local DEFAULTS = {
    loginMessage = true, minimapButton = true, minimapAngle = 215,
    tooltips = true, tooltipLines = 5, mapPins = true, pinSize = 34, notify = true, sound = true, badges = true,
    badgeSize = 27, plateOffsetX = 23, plateOffsetY = -7, targetOffsetX = 5, targetOffsetY = 6,
    mapMod = "CTRL", minimapMod = "CTRL", itemMod = "ALT",
    toasts = false, toastPins = true, toastNPCs = true, toastItems = true, toastRadius = 40, toastSeconds = 6,
}
LP.DEFAULTS = DEFAULTS

local SETTING_RULES = {
    loginMessage = "bool", minimapButton = "bool", tooltips = "bool", mapPins = "bool", notify = "bool", sound = "bool",
    badges = "bool", toasts = "bool", toastPins = "bool", toastNPCs = "bool", toastItems = "bool",
    minimapAngle = { 0, 360 }, tooltipLines = { 1, 10 }, pinSize = { 20, 64 },
    badgeSize = { 14, 32 }, plateOffsetX = { -60, 80 }, plateOffsetY = { -40, 40 },
    targetOffsetX = { -60, 60 }, targetOffsetY = { -60, 60 },
    toastRadius = { 10, 100 }, toastSeconds = { 3, 15 },
    mapMod = "mod", minimapMod = "mod", itemMod = "mod",
}
LP.SETTING_RULES = SETTING_RULES

function LP.Opt(k)
    local s = LilyPadDB and LilyPadDB.settings
    if type(s) == "table" and s[k] ~= nil then return s[k] end
    return DEFAULTS[k]
end
local Opt = LP.Opt

function LP.SetOpt(k, v)
    if type(LilyPadDB) ~= "table" then LilyPadDB = {} end
    if type(LilyPadDB.settings) ~= "table" then LilyPadDB.settings = {} end
    LilyPadDB.settings[k] = v
end

-- Settings come from a file that can be edited or corrupted; coerce each one back into range
local function SanitizeTable(st)
    for key, value in pairs(st) do
        local rule = SETTING_RULES[key]
        if rule == nil then
            st[key] = nil
        elseif rule == "bool" then
            if type(value) ~= "boolean" then st[key] = nil end
        elseif rule == "mod" then
            if not MOD_VALID[value] then st[key] = nil end
        else
            local v = tonumber(value)
            if not v or v ~= v then st[key] = nil else st[key] = math.max(rule[1], math.min(rule[2], v)) end
        end
    end
end

function LP.SanitizeSettings()
    if type(LilyPadDB.settings) ~= "table" then LilyPadDB.settings = nil; return end
    SanitizeTable(LilyPadDB.settings)
end

---------------------------------------------------------------------------
-- Tiny event bus so the UI files can react without Core knowing about them
---------------------------------------------------------------------------
local listeners = {}
function LP.On(event, fn)
    listeners[event] = listeners[event] or {}
    table.insert(listeners[event], fn)
end
function LP.Fire(event, ...)
    for _, fn in ipairs(listeners[event] or {}) do fn(...) end
end

---------------------------------------------------------------------------
-- Ignore list and note visibility
---------------------------------------------------------------------------
function LP.IsIgnored(name)
    local list = LilyPadDB and LilyPadDB.ignored
    return type(list) == "table" and list[NameOnly(name):lower()] == true
end
local IsIgnored = LP.IsIgnored

-- A note is shown unless it was deleted or its author is on your ignore list
local function Visible(n) return not n.deleted and not IsIgnored(n.author) end
LP.Visible = Visible

-- Notes whose claimed author differs from who actually sent them are labelled with the relayer
function LP.AuthorText(n)
    if n.via and n.via ~= "" then return n.author .. " |cff9fb8a8(via " .. n.via .. ")|r" end
    return n.author
end

---------------------------------------------------------------------------
-- Guild store (one set of notes per guild, keyed by the guild's club id)
---------------------------------------------------------------------------
local function CurrentGuildKey()
    if not IsInGuild() or not (C_Club and C_Club.GetGuildClubId) then return nil end
    local id = C_Club.GetGuildClubId()
    if not id or id == 0 then return nil end
    return tostring(id)
end

local function NoteStamp(n) return math.max(n.time or 0, n.edited or 0) end
LP.NoteStamp = NoteStamp

-- Saved data can be corrupted or hand-edited, and old versions stored less strictly: keep only well-formed
-- notes and re-clean every text field so nothing loaded from disk can carry escapes or odd characters.
function LP.ValidateStore(st)
    if type(st.notes) ~= "table" then st.notes = {} end
    st.lastSeen = Num(st.lastSeen) or 0
    for id, n in pairs(st.notes) do
        local ok = type(id) == "string" and id ~= "" and Clean(id, 40) == id and type(n) == "table" and n.id == id
            and type(n.author) == "string" and Clean(n.author, 24) ~= "" and (Num(n.time) or 0) > 0 and LP.TYPE_BY_ID[n.type] ~= nil
        if ok and not n.deleted then ok = type(n.text) == "string" and Clean(n.text, MAX_TEXT) ~= "" end
        if ok and not n.deleted and n.type == "pin" then ok = Num(n.x) ~= nil and Num(n.y) ~= nil end
        if not ok then
            st.notes[id] = nil
        else
            -- a clock that was wrong when the note was saved must not poison sync with a future timestamp
            n.time = math.min(Num(n.time), time() + MAX_CLOCK_SKEW)
            n.author = Clean(n.author, 24)
            if n.deleted then
                n.deleted, n.text, n.type = true, "", "general"
                n.key, n.subject, n.via, n.x, n.y, n.edited, n.rev = nil, nil, nil, nil, nil, nil, nil
            else
                n.deleted = nil
                n.text = Clean(n.text, MAX_TEXT)
                n.subject = Clean(type(n.subject) == "string" and n.subject or "", MAX_SUBJECT)
                n.key = Clean(type(n.key) == "string" and n.key or "", 40)
                n.mapID = Num(n.mapID) or 0
                n.x, n.y = Num(n.x), Num(n.y)
                n.rev = math.max(1, math.min(9999, math.floor(Num(n.rev) or 1)))
                n.edited = Num(n.edited)
                if n.edited then n.edited = math.max(n.time, math.min(n.edited, time() + MAX_CLOCK_SKEW)) end
                n.via = (type(n.via) == "string" and Clean(n.via, 24) ~= "") and Clean(n.via, 24) or nil
            end
        end
    end
    stats.dirty = true
end

local function ResetGuildState()
    synced = false
    indexDirty = true
    wipe(pendingDeletes); wipe(pendingEdits); pendingCount = 0
    wipe(partials); partialCount = 0
    wipe(officers); officersLoaded, officersDirty = false, true
    wipe(sendQueue)
    stats.dirty = true
end

function LP.Store()
    local key = CurrentGuildKey()
    if key ~= guildKey then
        local previous = guildKey
        guildKey, db = key, nil
        guildGeneration = guildGeneration + 1
        ResetGuildState()
        LP.Fire("GuildChanged", previous)
    end
    if not key then return nil end
    if db then return db end
    if type(LilyPadDB) ~= "table" then LilyPadDB = {} end
    if type(LilyPadDB.guildsByClubID) ~= "table" then LilyPadDB.guildsByClubID = {} end
    db = LilyPadDB.guildsByClubID[key]
    if type(db) ~= "table" then
        db = { notes = {}, lastSeen = 0 }
        LilyPadDB.guildsByClubID[key] = db
    end
    LP.ValidateStore(db)
    return db
end
local Store = LP.Store

function LP.GuildKey() return guildKey end
function LP.Generation() return guildGeneration end

function LP.CountNotes()
    local s, count = Store(), 0
    if s then for _, n in pairs(s.notes) do if Visible(n) then count = count + 1 end end end
    return count
end

---------------------------------------------------------------------------
-- Permissions: guild officers (rank index 0 = guild master, up to OFFICER_RANK) may delete any note
---------------------------------------------------------------------------
local OFFICER_RANK = 1
function LP.IsOfficer()
    local _, _, rank = GetGuildInfo("player")
    return rank ~= nil and rank <= OFFICER_RANK
end

local function RebuildOfficers()
    wipe(officers)
    local total = GetNumGuildMembers and GetNumGuildMembers() or 0
    for i = 1, total do
        local name, _, rank = GetGuildRosterInfo(i)
        if name and rank and rank <= OFFICER_RANK then officers[NameOnly(name)] = true end
    end
    officersLoaded = total > 0
    officersDirty = false
end

-- Cached officer lookup instead of scanning the whole roster per message
local function SenderIsOfficer(who)
    if officersDirty or not officersLoaded then RebuildOfficers() end
    return officers[NameOnly(who)] == true
end
function LP.MarkRosterDirty() officersDirty = true end

function LP.CanDelete(n) return NameOnly(n.author) == NameOnly(MyName()) or LP.IsOfficer() end
function LP.CanEdit(n) return not n.deleted and NameOnly(n.author) == NameOnly(MyName()) end

---------------------------------------------------------------------------
-- Caps: nobody can bloat everyone's saved data, and deletion records can't lock the guild out
---------------------------------------------------------------------------
local MAX_NOTES, MAX_TOMBSTONES, MAX_PER_AUTHOR = 2000, 3000, 150
local TOMBSTONE_KEEP = 90 * 86400

local function Stats(st)
    if stats.dirty or stats.store ~= st then
        stats.store, stats.dirty = st, false
        stats.live, stats.tombs, stats.oldTombs, stats.authors = 0, 0, 0, {}
        local cutoff = time() - TOMBSTONE_KEEP
        for _, n in pairs(st.notes) do
            if n.deleted then
                stats.tombs = stats.tombs + 1
                if (n.time or 0) < cutoff then stats.oldTombs = stats.oldTombs + 1 end
            else
                stats.live = stats.live + 1
                stats.authors[n.author] = (stats.authors[n.author] or 0) + 1
            end
        end
    end
    return stats
end
LP.Stats = Stats

local function PruneTombstones(st)
    local all, cutoff = {}, time() - TOMBSTONE_KEEP
    for id, n in pairs(st.notes) do
        if n.deleted then
            if (n.time or 0) < cutoff then st.notes[id] = nil else all[#all + 1] = id end
        end
    end
    if #all > MAX_TOMBSTONES then
        table.sort(all, function(a, b) return st.notes[a].time < st.notes[b].time end)
        for i = 1, #all - MAX_TOMBSTONES do st.notes[all[i]] = nil end
    end
    stats.dirty = true
end

-- true, or false plus the reason ("limit" for the guild, "author" for one member)
local function HasRoom(st, author)
    local c = Stats(st)
    if c.tombs > MAX_TOMBSTONES or c.oldTombs > 0 then
        PruneTombstones(st)
        c = Stats(st)
    end
    if c.live >= MAX_NOTES then return false, "limit" end
    if author and (c.authors[author] or 0) >= MAX_PER_AUTHOR then return false, "author" end
    return true
end

---------------------------------------------------------------------------
-- Refresh: bursts (a sync reply can deliver dozens of notes) collapse into one redraw
---------------------------------------------------------------------------
local refreshQueued
function LP.Refresh()
    indexDirty, stats.dirty = true, true
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.25, function()
        refreshQueued = false
        LP.Fire("Refresh")
    end)
end
local Refresh = LP.Refresh

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local registerPrefix = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
local sendAddon = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
function LP.RegisterPrefix() if registerPrefix then registerPrefix(PREFIX) end end

local sender = CreateFrame("Frame")
local acc, pause = 0, 0
local failureWarned = false

-- Trial accounts and some restricted states can't send add-on messages. Say so once instead of failing silently.
local function WarnSendFailed(code)
    if failureWarned then return end
    failureWarned = true
    Print("A note couldn't be sent to the guild" .. (code and (" (code " .. tostring(code) .. ")") or "")
        .. ". Trial accounts can't send add-on messages. Your notes are still saved here.")
end

local function Pump()
    if #sendQueue == 0 then return end
    -- chat lockdown (encounters, etc.): hold everything and try again afterwards
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return end
    local st = Store()
    local entry = sendQueue[1]
    if not (st and entry and entry.guild == guildKey) then table.remove(sendQueue, 1); return end
    local ok, result = pcall(sendAddon, PREFIX, entry.message, "GUILD")
    local E = Enum and Enum.SendAddonMessageResult
    if not ok then
        table.remove(sendQueue, 1)
        pause = 5
        WarnSendFailed()
    elseif E and result ~= nil and (result == E.AddonMessageThrottle or result == E.ChannelThrottle) then
        -- refused, not sent: keep it queued and back off instead of losing it
        entry.tries = (entry.tries or 0) + 1
        pause = 2
        if entry.tries > 5 then table.remove(sendQueue, 1) end
    else
        table.remove(sendQueue, 1)
        if E and result ~= nil and result ~= E.Success and result ~= true then WarnSendFailed(result) end
    end
end

sender:SetScript("OnUpdate", function(_, dt)
    if pause > 0 then pause = pause - dt; return end
    acc = acc + dt
    if acc < 0.15 then return end
    acc = 0
    -- an unexpected error must back off, not repeat on every frame
    if not pcall(Pump) then pause = 5 end
end)

local MAX_QUEUE = 400

-- All-or-nothing: either every body of a multi-part note is queued, or none is
local function QueueBodies(bodies)
    if not Store() or not bodies then return false end
    if #sendQueue + #bodies > MAX_QUEUE then Print("Send queue is full; try again in a moment."); return false end
    for _, b in ipairs(bodies) do
        if #guildKey + 1 + #b > 255 then Print("That note is too long to send."); return false end
    end
    for _, b in ipairs(bodies) do
        sendQueue[#sendQueue + 1] = { guild = guildKey, message = guildKey .. SEP .. b }
    end
    return true
end

-- Drop queued parts of a note another member already broadcast, so sync replies aren't duplicated
local function Unqueue(id)
    local nPrefix, cPrefix = "N" .. SEP .. id .. SEP, "C" .. SEP .. id .. SEP
    for i = #sendQueue, 1, -1 do
        local body = sendQueue[i].message:match("^[^\t]+\t(.*)$")
        if body and (body:sub(1, #nPrefix) == nPrefix or body:sub(1, #cPrefix) == cPrefix) then table.remove(sendQueue, i) end
    end
end

---------------------------------------------------------------------------
-- Wire format. A note is one "N" message (header + first piece of text) followed by "C" messages
-- for the remaining pieces. Everything is re-assembled on arrival before it is trusted.
---------------------------------------------------------------------------
-- Take at most `room` bytes from the front of s, preferring to break after a space
local function TakePiece(s, room)
    if #s <= room then return s, "" end
    local head = Utf8Head(s, room)
    local sp = head:find(" [^ ]*$")
    if sp and #head - sp <= 24 and sp > 1 then head = head:sub(1, sp) end
    return head, s:sub(#head + 1)
end

local function XY(v) return v and string.format("%.4f", v) or 0 end

-- Returns the list of message bodies for a note, or nil if it can't fit
function LP.EncodeNote(n)
    if not guildKey then return nil end
    local rev = string.format("%d", n.rev or 1)
    local header = table.concat({ "N", n.id, n.type, n.key or "", n.mapID or 0, XY(n.x), XY(n.y), n.time,
        n.edited or 0, rev, n.author, n.subject or "" }, SEP)
    local room1 = 255 - #guildKey - 1 - #header - 4          -- SEP count SEP
    local room2 = 255 - #guildKey - 1 - #("C" .. SEP .. n.id .. SEP .. rev .. SEP .. "9" .. SEP)
    if room1 < 20 or room2 < 20 then return nil end
    local pieces = {}
    local piece, rest = TakePiece(n.text, room1)
    pieces[1] = piece
    while rest ~= "" do
        piece, rest = TakePiece(rest, room2)
        pieces[#pieces + 1] = piece
        if #pieces > MAX_PARTS then return nil end
    end
    local bodies = { header .. SEP .. #pieces .. SEP .. pieces[1] }
    for i = 2, #pieces do bodies[i] = table.concat({ "C", n.id, rev, i, pieces[i] }, SEP) end
    return bodies
end

-- Deletions are tombstones whose time is the deletion time, so members who were offline still receive them
local function EncodeDelete(n, relayed)
    return table.concat({ "D", n.id, n.author or "", n.time, relayed and "R" or "" }, SEP)
end

local function Tombstone(id, author, when)
    return { id = id, deleted = true, time = when, author = author, type = "general", text = "" }
end

-- A pin must point at a real map; the id comes from the network so never trust it blindly
local function ValidMap(id)
    if type(id) ~= "number" or id ~= id or id < 1 or id > 100000 or id ~= math.floor(id) then return false end
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, id)
        if ok then return info ~= nil end
    end
    return true
end

-- Deletion timestamps: never in the future, never before the note they delete
local function ToTime(raw, notBefore)
    local t, now = Num(raw), time()
    if not t or t > now then t = now end
    if notBefore and t < notBefore then t = notBefore end
    if t < 0 then t = 0 end
    return t
end

-- Anything that can't be traced to its sender (relayed in a sync reply) must be vouched for by
-- two different members before it may change or remove an existing note.
local function Corroborate(tbl, key, who)
    local now = GetTime()
    local p = tbl[key]
    if not p or now - p.start > 3600 then
        if pendingCount > 500 then wipe(pendingDeletes); wipe(pendingEdits); pendingCount = 0 end
        p = { start = now, by = {}, count = 0 }
        tbl[key] = p
        pendingCount = pendingCount + 1
    end
    local who2 = NameOnly(who)
    if not p.by[who2] then p.by[who2] = true; p.count = p.count + 1 end
    if p.count >= 2 then tbl[key] = nil; return true end
    return false
end

local function ContentHash(text, subject)
    local h = 7
    local s = tostring(subject) .. "\1" .. tostring(text)
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483629 end
    return h
end

local function IsNewerRevision(a, b)
    local ra, rb = a.rev or 1, b.rev or 1
    if ra ~= rb then return ra > rb end
    return (a.edited or 0) > (b.edited or 0)
end

-- Decodes an "N" message into a note plus how many parts to expect and the first piece of text
local function DecodeHeader(parts)
    local n = {
        id = Clean(parts[2], 40), type = parts[3], key = Clean(parts[4], 40), mapID = Num(parts[5]) or 0,
        x = Num(parts[6]), y = Num(parts[7]), time = Num(parts[8]),
        edited = Num(parts[9]) or 0, rev = Num(parts[10]),
        author = Clean(parts[11], 24), subject = Clean(parts[12], MAX_SUBJECT),
    }
    local count = Num(parts[13])
    if n.id == "" or n.author == "" or not LP.TYPE_BY_ID[n.type] or not n.time then return nil end
    if not n.rev or n.rev ~= math.floor(n.rev) or n.rev < 1 or n.rev > 9999 then return nil end
    if not count or count ~= math.floor(count) or count < 1 or count > MAX_PARTS then return nil end
    local now = time()
    -- a bogus future timestamp would otherwise poison sync for the whole guild
    if n.time <= 0 or n.time > now + MAX_CLOCK_SKEW then return nil end
    if n.edited == 0 then
        n.edited = nil
    elseif n.edited < n.time or n.edited > now + MAX_CLOCK_SKEW then
        return nil
    end
    if n.type == "pin" and not (n.x and n.y and n.x >= 0 and n.x <= 1 and n.y >= 0 and n.y <= 1 and ValidMap(n.mapID)) then return nil end
    if n.type ~= "pin" then n.x, n.y, n.mapID = nil, nil, 0 end
    return n, count, CleanChunk(parts[14])
end

local function PartialKey(who, id, rev) return who .. "\1" .. id .. "\1" .. rev end

local function PurgePartials(now)
    for k, p in pairs(partials) do
        if now - p.born > 60 then partials[k] = nil; partialCount = partialCount - 1 end
    end
end

local function StartPartial(who, n, count, first)
    local now = GetTime()
    if partialCount >= 60 then PurgePartials(now) end
    if partialCount >= 60 then return end
    local mine = 0
    for _, p in pairs(partials) do if p.who == who then mine = mine + 1 end end
    if mine >= 5 then return end
    local key = PartialKey(who, n.id, n.rev)
    if not partials[key] then partialCount = partialCount + 1 end
    partials[key] = { who = who, note = n, count = count, parts = { first }, got = 1, born = now }
end

local function AddPart(who, id, rev, index, text)
    local key = PartialKey(who, id, rev)
    local p = partials[key]
    if not p or GetTime() - p.born > 60 then
        if p then partials[key] = nil; partialCount = partialCount - 1 end
        return nil
    end
    if not index or index ~= math.floor(index) or index < 2 or index > p.count or p.parts[index] then return nil end
    p.parts[index] = text
    p.got = p.got + 1
    if p.got < p.count then return nil end
    partials[key] = nil
    partialCount = partialCount - 1
    p.note.text = Clean(table.concat(p.parts, "", 1, p.count), MAX_TEXT)
    return p.note
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function Accept(n)
    local s = Store()
    if not s or s.notes[n.id] or not HasRoom(s, n.author) then return end
    s.notes[n.id] = n
    s.lastSeen = math.max(s.lastSeen or 0, NoteStamp(n))
    if Opt("notify") and n.author ~= MyName() and time() - n.time < 120 then
        -- at most one chat line per few seconds, so one member can't flood your chat window
        local now = GetTime()
        if now - lastNotify >= 3 then
            lastNotify = now
            Print(string.format("|cffffd878%s|r added a note: %s", LP.AuthorText(n), n.text))
            if Opt("sound") and PlaySound and SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_OPEN then PlaySound(SOUNDKIT.IG_QUEST_LIST_OPEN) end
        end
    end
    return true
end

-- A fully assembled note arrived from `who`
local function Receive(n, who)
    local s = Store()
    if not s or n.text == "" or IsIgnored(n.author) then return end
    local old = s.notes[n.id]
    if not old then
        -- The claimed author can't be proven. When the sender isn't that author (sync replies relay
        -- other people's notes) record who actually sent it so it is labelled, not trusted.
        if NameOnly(who) ~= NameOnly(n.author) then n.via = Clean(who, 24) end
        if Accept(n) then Refresh() else Unqueue(n.id) end
        return
    end
    if old.deleted or not IsNewerRevision(n, old) then Unqueue(n.id); return end
    if NameOnly(n.author) ~= NameOnly(old.author) then return end
    -- A newer revision of a note we hold is an edit. Only the author (or an officer) may change a
    -- note live; a relayed edit needs two different members to agree on the exact same content.
    local direct = NameOnly(who) == NameOnly(old.author)
    local allowed = direct or SenderIsOfficer(who)
    if not allowed then
        allowed = Corroborate(pendingEdits, n.id .. ":" .. n.rev .. ":" .. ContentHash(n.text, n.subject), who)
    end
    if not allowed then return end
    old.text, old.subject, old.rev, old.edited = n.text, n.subject, n.rev, n.edited
    if direct then old.via = nil end
    s.lastSeen = math.max(s.lastSeen or 0, NoteStamp(old))
    Unqueue(n.id)
    if direct and Opt("notify") and NameOnly(old.author) ~= NameOnly(MyName()) and time() - (old.edited or 0) < 120 and GetTime() - lastNotify >= 3 then
        lastNotify = GetTime()
        Print(string.format("|cffffd878%s|r edited a note: %s", LP.AuthorText(old), old.text))
    end
    Refresh()
end

local rateWindow, lastRequest, rateWindowCount = {}, {}, 0

-- Per-sender flood guard: at most 300 messages a minute (every part of a note counts)
local function Throttled(who)
    local now = GetTime()
    local r = rateWindow[who]
    if not r or now - r.start > 60 then
        r = { start = now, count = 0 }
        rateWindow[who] = r
        rateWindowCount = rateWindowCount + 1
        if rateWindowCount > 200 then
            for k, v in pairs(rateWindow) do if now - v.start > 60 then rateWindow[k] = nil end end
            rateWindowCount = 0
        end
    end
    r.count = r.count + 1
    return r.count > 300
end

local function AnswerSyncRequest(s, since, generation)
    if not Store() or generation ~= guildGeneration then return end
    local newer = {}
    for _, note in pairs(s.notes) do
        if NoteStamp(note) > since then newer[#newer + 1] = note end
    end
    -- oldest first, so a requester that gets only a partial batch still advances in order
    table.sort(newer, function(a, b) return NoteStamp(a) < NoteStamp(b) end)
    local sent = 0
    for _, note in ipairs(newer) do
        if sent >= 40 or #sendQueue > 250 then break end
        local bodies = note.deleted and { EncodeDelete(note, true) } or LP.EncodeNote(note)
        if bodies and QueueBodies(bodies) then sent = sent + 1 end
    end
end

local function OnMessage(msg, sender_)
    if type(msg) ~= "string" or type(sender_) ~= "string" or IsSecret(msg) or IsSecret(sender_) then return end
    local s = Store()
    if not s then return end
    local messageGuild, body = msg:match("^([^\t]+)\t(.*)$")
    if messageGuild ~= guildKey or not body then return end
    local who = Ambiguate(sender_, "none")
    if IsIgnored(who) or Throttled(who) then return end
    local parts = { strsplit(SEP, body) }
    local kind = parts[1]
    if kind == "N" then
        local n, count, first = DecodeHeader(parts)
        if not n then return end
        if count == 1 then
            n.text = Clean(first, MAX_TEXT)
            Receive(n, who)
        else
            StartPartial(who, n, count, first)
        end
    elseif kind == "C" then
        local id = Clean(parts[2], 40)
        local n = AddPart(who, id, tostring(Num(parts[3]) or ""), Num(parts[4]), CleanChunk(parts[5]))
        if n then Receive(n, who) end
    elseif kind == "D" then
        local id = Clean(parts[2], 40)
        if id == "" then return end
        local by = Clean(parts[3], 24)
        if by == "" then by = who end
        local n = s.notes[id]
        if n and n.deleted then return end
        local owner = n and n.author or by
        local when = ToTime(parts[4], n and n.time)
        local relayed = parts[5] == "R"
        -- A live deletion must come from the author or an officer. A relayed one (sync reply) can't be
        -- verified, so it must be relayed by two different members unless an officer sent it.
        local allowed = NameOnly(who) == NameOnly(owner) or SenderIsOfficer(who)
        if not allowed and relayed and NameOnly(by) == NameOnly(owner) then
            allowed = Corroborate(pendingDeletes, id, who)
        end
        if not allowed then return end
        s.notes[id] = Tombstone(id, owner, when)
        stats.dirty = true
        if Stats(s).tombs > MAX_TOMBSTONES then PruneTombstones(s) end
        s.lastSeen = math.max(s.lastSeen or 0, when)
        Unqueue(id)
        Refresh()
    elseif kind == "V" then
        if VersionIsNewer(parts[2], LP.VERSION) and not updateWarned then
            updateWarned = true
            Print(string.format("|cffff8040A newer version (%s) is in use by %s. You have %s - check your add-on manager for updates.|r",
                Clean(parts[2], 12), who, LP.VERSION))
        end
    elseif kind == "R" and NameOnly(who) ~= NameOnly(MyName()) then
        local now = GetTime()
        if lastRequest[who] and now - lastRequest[who] < 30 then return end
        lastRequest[who] = now
        -- one answer every 20s no matter who asks, so a single request can't make everyone flood the channel
        if now - lastAnswer < 20 then return end
        lastAnswer = now
        QueueBodies({ "V" .. SEP .. LP.VERSION })
        local since, generation = Num(parts[2]) or 0, guildGeneration
        C_Timer.After(1 + math.random() * 5, function() AnswerSyncRequest(s, since, generation) end)
    end
end
LP.OnMessage = OnMessage

function LP.RequestSync()
    local s = Store()
    if synced or not s or not IsInGuild() then return end
    synced = true
    -- officer checks on incoming deletions read the guild roster
    local requestRoster = (C_GuildInfo and C_GuildInfo.GuildRoster) or GuildRoster
    if requestRoster then requestRoster() end
    QueueBodies({ "V" .. SEP .. LP.VERSION })
    QueueBodies({ "R" .. SEP .. (s.lastSeen or 0) })
end
function LP.NeedsSync() return not synced end

---------------------------------------------------------------------------
-- Note API
---------------------------------------------------------------------------
local function NewId() return string.format("%x%04x%04x", time(), math.random(0, 0xFFFF), math.random(0, 0xFFFF)) end

local function RoomError(why)
    Print(why == "author" and "You've reached the per-member note limit. Delete some of your notes first."
        or "Your guild has reached the note limit. Delete some notes first.")
end

-- t = { type, key, subject, text, mapID, x, y }
function LP.AddNote(t)
    local s = Store()
    if not s then Print("Guild identity is unavailable. Join a guild or try again when guild information loads."); return end
    if not LP.TYPE_BY_ID[t.type] then return end
    local n = {
        id = NewId(), type = t.type, key = Clean(t.key, 40), subject = Clean(t.subject, MAX_SUBJECT),
        text = Clean(t.text, MAX_TEXT), mapID = t.mapID or 0, x = t.x, y = t.y,
        time = time(), rev = 1, author = Clean(MyName(), 24),
    }
    if n.text == "" then Print("Note text is empty."); return end
    local room, why = HasRoom(s, n.author)
    if not room then RoomError(why); return end
    local bodies = LP.EncodeNote(n)
    if not bodies then Print("That note is too long to send."); return end
    if not QueueBodies(bodies) then return end
    s.notes[n.id] = n
    s.lastSeen = math.max(s.lastSeen or 0, n.time)
    Refresh()
    return n
end

-- Only the author can edit; type and location stay fixed, text and title can change
function LP.EditNote(id, text, subject)
    local s = Store()
    local n = s and s.notes[id]
    if not n or n.deleted then return end
    if not LP.CanEdit(n) then Print("You can only edit your own notes."); return end
    text = Clean(text, MAX_TEXT)
    if text == "" then Print("Note text is empty."); return end
    subject = Clean(subject ~= nil and subject or n.subject, MAX_SUBJECT)
    if text == n.text and subject == (n.subject or "") then return n end
    local updated = { id = n.id, type = n.type, key = n.key, mapID = n.mapID, x = n.x, y = n.y, time = n.time,
        author = n.author, text = text, subject = subject, rev = (n.rev or 1) + 1, edited = math.max(time(), (n.edited or 0) + 1) }
    local bodies = LP.EncodeNote(updated)
    if not bodies then Print("That note is too long to send."); return end
    Unqueue(n.id)          -- a still-queued older version is now pointless
    if not QueueBodies(bodies) then return end
    n.text, n.subject, n.rev, n.edited = updated.text, updated.subject, updated.rev, updated.edited
    s.lastSeen = math.max(s.lastSeen or 0, n.edited)
    Refresh()
    return n
end

function LP.DeleteNote(id)
    local s = Store()
    local n = s and s.notes[id]
    if not n or n.deleted then return end
    if not LP.CanDelete(n) then Print("You can only delete your own notes (officers can delete any)."); return end
    local deleted = Tombstone(id, n.author, time())
    Unqueue(id)
    if not QueueBodies({ EncodeDelete(deleted) }) then return end
    s.notes[id] = deleted
    s.lastSeen = math.max(s.lastSeen or 0, deleted.time)
    Refresh()
    return true
end

function LP.GetNote(id)
    local s = Store()
    local n = s and s.notes[id]
    if n and not n.deleted then return n end
end

---------------------------------------------------------------------------
-- Indexes
---------------------------------------------------------------------------
local function RebuildIndex()
    wipe(noteIndex); wipe(byKey)
    local st = Store()
    if not st then return end
    for _, n in pairs(st.notes) do
        if Visible(n) and n.key and n.key ~= "" then
            local k = n.type .. "/" .. n.key
            noteIndex[k] = (noteIndex[k] or 0) + 1
            local list = byKey[k]
            if not list then list = {}; byKey[k] = list end
            list[#list + 1] = n
        end
    end
    indexDirty = false
end

function LP.NoteCount(ntype, key)
    if indexDirty then RebuildIndex() end
    return noteIndex[ntype .. "/" .. key] or 0
end

function LP.NotesFor(ntype, key)
    if indexDirty then RebuildIndex() end
    local src, out = byKey[ntype .. "/" .. key], {}
    if src then for i = 1, #src do out[i] = src[i] end end
    table.sort(out, function(a, b) return NoteStamp(a) > NoteStamp(b) end)
    return out
end

-- All visible notes, newest activity first
function LP.AllNotes()
    local out, st = {}, Store()
    if st then for _, n in pairs(st.notes) do if Visible(n) then out[#out + 1] = n end end end
    table.sort(out, function(a, b) return NoteStamp(a) > NoteStamp(b) end)
    return out
end

---------------------------------------------------------------------------
-- What a unit / item is called in the note index
---------------------------------------------------------------------------
function LP.UnitKey(unit)
    if not unit or IsSecret(unit) or not UnitExists(unit) then return end
    local guid = UnitGUID(unit)
    local name = UnitName(unit)
    if not guid or not name or IsSecret(guid) or IsSecret(name) then return end
    local isPlayer = UnitIsPlayer(unit)
    if IsSecret(isPlayer) then return end
    if isPlayer then return "p:" .. name:lower(), name end
    local id = select(6, strsplit("-", guid))
    if id then return "n:" .. id, name end
end

function LP.ItemKey(link)
    if IsSecret(link) then return end
    local id = link and tostring(link):match("item:(%d+)")
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if id then return "i:" .. id, (getInfo and getInfo(link)) or link:match("%[(.-)%]") or id end
end

---------------------------------------------------------------------------
-- Moving over from the old GuildNotes add-on (only possible while both are enabled)
---------------------------------------------------------------------------
function LP.MigrateFromGuildNotes()
    local old = _G.GuildNotesDB
    if type(old) ~= "table" or LilyPadDB.migrated then return end
    local moved = 0
    if type(old.guildsByClubID) == "table" then
        for key, oldStore in pairs(old.guildsByClubID) do
            if type(oldStore) == "table" and type(oldStore.notes) == "table" then
                local target = LilyPadDB.guildsByClubID[tostring(key)]
                if type(target) ~= "table" then target = { notes = {}, lastSeen = 0 }; LilyPadDB.guildsByClubID[tostring(key)] = target end
                for id, n in pairs(oldStore.notes) do
                    if type(n) == "table" and not target.notes[id] then
                        local copy = {}
                        for k, v in pairs(n) do copy[k] = v end
                        copy.rev = 1
                        target.notes[id] = copy
                        if not n.deleted then moved = moved + 1 end
                    end
                end
                target.lastSeen = math.max(tonumber(target.lastSeen) or 0, tonumber(oldStore.lastSeen) or 0)
                LP.ValidateStore(target)
            end
        end
    end
    if type(old.settings) == "table" and type(LilyPadDB.settings) ~= "table" then
        local copy = {}
        for k, v in pairs(old.settings) do copy[k] = v end
        SanitizeTable(copy)
        LilyPadDB.settings = copy
    end
    if type(old.ignored) == "table" and type(LilyPadDB.ignored) ~= "table" then
        LilyPadDB.ignored = {}
        for k, v in pairs(old.ignored) do if v == true and type(k) == "string" then LilyPadDB.ignored[k] = true end end
    end
    LilyPadDB.migrated = true
    Print(string.format("Brought over %d notes from GuildNotes. You can disable GuildNotes now.", moved))
end