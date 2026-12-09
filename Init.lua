--[[
  LilyPad startup: events, the login greeting and slash commands.
]]
local ADDON, LP = ...
local UI = LP.UI
local Opt, Print = LP.Opt, LP.Print

-- Key binding labels (the bindings themselves live in Bindings.xml)
BINDING_HEADER_LILYPAD = "LilyPad"
BINDING_NAME_LILYPAD_TOGGLE = "Open LilyPad"
BINDING_NAME_LILYPAD_NEW = "New note"
BINDING_NAME_LILYPAD_UNIT = "Note mouseover / target"
BINDING_NAME_LILYPAD_ITEM = "Note hovered item"
BINDING_NAME_LILYPAD_HERE = "Note at my location"

-- The only thing published globally: what the key bindings (Bindings.xml) need. The rest of the add-on is private.
_G.LilyPad = {
    Toggle = function() LP.Toggle() end,
    New = function() LP.OpenCompose({}) end,
    NoteUnit = function() LP.NoteMouseoverUnit() end,
    NoteItem = function() LP.NoteHoveredItem() end,
    NoteHere = function() LP.NoteHere() end,
}

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
local handlers = {}
local loaded = false

local function LoginMessage()
    if not Opt("loginMessage") then return end
    local n = LP.CountNotes()
    Print(string.format("v%s ready - %d %s. Type |cffffffff/lp|r to open, |cffffffff/lp help|r for commands.",
        LP.VERSION, n, n == 1 and "note" or "notes"))
end

function handlers.ADDON_LOADED(name)
    if name == "Blizzard_WorldMap" then LP.HookMap(); return end
    if name ~= ADDON then return end

    if type(LilyPadDB) ~= "table" then LilyPadDB = {} end
    if type(LilyPadDB.guildsByClubID) ~= "table" then LilyPadDB.guildsByClubID = {} end
    if type(LilyPadDB.tourDone) ~= "boolean" then LilyPadDB.tourDone = nil end
    -- ignore list: only short lowercase names mapped to true, and no more than 500 of them
    if type(LilyPadDB.ignored) ~= "table" then
        LilyPadDB.ignored = nil
    else
        local kept = 0
        for k, v in pairs(LilyPadDB.ignored) do
            if type(k) ~= "string" or v ~= true or #k > 24 or kept >= 500 then LilyPadDB.ignored[k] = nil else kept = kept + 1 end
        end
    end
    LP.SanitizeSettings()
    LP.RegisterPrefix()
    LP.MigrateFromGuildNotes()
    LP.HookAll()
    LP.HookMap()
    LP.UpdateMinimapButton()
    loaded = true

    for _, e in ipairs({
        "PLAYER_ENTERING_WORLD", "PLAYER_GUILD_UPDATE", "GUILD_ROSTER_UPDATE", "CHAT_MSG_ADDON",
        "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
        "LOOT_OPENED", "CHAT_MSG_LOOT", "BAG_UPDATE_DELAYED",
    }) do pcall(ev.RegisterEvent, ev, e) end   -- one unknown event on this client must not stop the rest
end

function handlers.PLAYER_ENTERING_WORLD()
    LP.StartToasts()
    LP.UpdateMinimapButton()
    LP.HookMap()
    C_Timer.After(6, LoginMessage)
    C_Timer.After(8, LP.RequestSync)
    C_Timer.After(10, LP.MaybeStartTour)
end

function handlers.PLAYER_GUILD_UPDATE()
    LP.Store()
    LP.Refresh()
    C_Timer.After(3, LP.RequestSync)
end

function handlers.GUILD_ROSTER_UPDATE()
    LP.MarkRosterDirty()
    if LP.NeedsSync() then LP.RequestSync() end
end

function handlers.CHAT_MSG_ADDON(prefix, text, channel, sender)
    if prefix == LP.PREFIX and channel == "GUILD" then LP.OnMessage(text, sender) end
end

function handlers.PLAYER_TARGET_CHANGED()
    LP.Fire("Target")
    LP.BadgeEvent("PLAYER_TARGET_CHANGED")
    LP.ToastEvent("PLAYER_TARGET_CHANGED")
end
function handlers.UPDATE_MOUSEOVER_UNIT() LP.ToastEvent("UPDATE_MOUSEOVER_UNIT") end
function handlers.NAME_PLATE_UNIT_ADDED(unit)
    LP.BadgeEvent("NAME_PLATE_UNIT_ADDED", unit)
    LP.ToastEvent("NAME_PLATE_UNIT_ADDED", unit)
end
function handlers.NAME_PLATE_UNIT_REMOVED(unit) LP.BadgeEvent("NAME_PLATE_UNIT_REMOVED", unit) end
function handlers.LOOT_OPENED() LP.ToastEvent("LOOT_OPENED") end
function handlers.CHAT_MSG_LOOT(text) LP.ToastEvent("CHAT_MSG_LOOT", text) end
function handlers.BAG_UPDATE_DELAYED() LP.BadgeEvent("BAG_UPDATE_DELAYED") end

ev:SetScript("OnEvent", function(_, event, ...)
    local h = handlers[event]
    if not h then return end
    if event ~= "ADDON_LOADED" and not loaded then return end
    h(...)
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local HELP = {
    "/lp  -  open or close your notes",
    "/lp new  -  write a note (picks the type from your target)",
    "/lp say <text>  -  quick general note for the guild",
    "/lp target <text>  -  quick note about your target",
    "/lp here <text>  -  drop a pin where you're standing",
    "/lp item [item link] <text>  -  note an item",
    "/lp settings  -  open settings      /lp minimap  -  show or hide the minimap button",
    "/lp tour  -  replay the guided tour",
    "/lp ignore <name>  /  unignore <name>  /  ignored  -  hide someone's notes",
    "/lp toast  -  preview an alert      /lp status  -  counts and sync state",
}

SLASH_LILYPAD1 = "/lilypad"
SLASH_LILYPAD2 = "/lp"
SlashCmdList.LILYPAD = function(msg)
    if not loaded then return end
    local cmd, rest = strmatch(strtrim(msg or ""), "^(%S*)%s*(.-)$")
    cmd = strlower(cmd or "")

    if cmd == "" then
        LP.Toggle()
    elseif cmd == "new" then
        LP.OpenCompose({})
    elseif cmd == "tour" or cmd == "tutorial" then
        LP.StartTour()
    elseif cmd == "settings" or cmd == "config" or cmd == "options" then
        LP.OpenConfig()
    elseif cmd == "minimap" then
        LP.SetOpt("minimapButton", not Opt("minimapButton"))
        LP.UpdateMinimapButton()
    elseif cmd == "toast" or cmd == "test" then
        LP.TestToast()
    elseif cmd == "say" then
        if rest == "" then Print("Usage: /lp say <text>"); return end
        LP.QuickNote(rest, true)
    elseif cmd == "target" then
        if rest == "" then Print("Usage: /lp target <text>"); return end
        local key, name = LP.UnitKey("target")
        if not key then Print("Select a target first."); return end
        LP.AddNote({ type = "unit", key = key, subject = name, text = rest })
    elseif cmd == "here" then
        if rest == "" then Print("Usage: /lp here <text>"); return end
        local mapID, x, y = LP.PlayerPosition()
        if not mapID then Print("Could not determine your location."); return end
        LP.AddNote({ type = "pin", subject = "", mapID = mapID, x = x, y = y, text = rest })
    elseif cmd == "item" then
        local link, text = rest:match("^(|c.-|r)%s*(.*)$")
        if not link then Print("Usage: /lp item [shift-click an item] <text>"); return end
        local key, name = LP.ItemKey(link)
        if not key then Print("That doesn't look like an item."); return end
        if text == "" then
            LP.NoteForItem(link)
        else
            LP.AddNote({ type = "item", key = key, subject = name, text = text })
        end
    elseif cmd == "ignore" or cmd == "unignore" then
        local who = LP.NameOnly(rest):lower()
        if who == "" then Print("Usage: /lp " .. cmd .. " <player name>"); return end
        if type(LilyPadDB.ignored) ~= "table" then LilyPadDB.ignored = {} end
        LilyPadDB.ignored[who] = (cmd == "ignore") or nil
        Print((cmd == "ignore" and "Ignoring notes and messages from " or "No longer ignoring ") .. who .. ".")
        LP.Refresh()
    elseif cmd == "ignored" then
        local names = {}
        for name in pairs(LilyPadDB.ignored or {}) do names[#names + 1] = name end
        table.sort(names)
        Print(#names > 0 and ("Ignored: " .. table.concat(names, ", ")) or "No one is ignored.")
    elseif cmd == "status" then
        local st = LP.Store()
        if not st then
            Print("No guild store loaded (are you in a guild?).")
        else
            local c = LP.Stats(st)
            Print(string.format("%d notes, %d deletion records, %d messages queued.", c.live, c.tombs, #LP.sendQueue))
        end
    else
        Print("Commands:")
        for _, line in ipairs(HELP) do print("  " .. line) end
    end
end
