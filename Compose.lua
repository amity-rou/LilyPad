--[[
  LilyPad compose dialog: write a new note or edit one of your own.
  The type is picked for you from context (target, item, clicked spot) so most notes are two keystrokes.
]]
local ADDON, LP = ...
local UI = LP.UI
local C = UI.C
local Print, Clean = LP.Print, LP.Clean
local MAX_TEXT, MAX_SUBJECT = LP.MAX_TEXT, LP.MAX_SUBJECT

local compose
-- State: compose.mode = "new" | "edit"; compose.kind = "pin" | "unit" | "item" | "general";
-- compose.pending = fixed context from a click shortcut; compose.editId = note being edited

local HINTS = {
    pin = "Drops a pin on the map.",
    unit = "Attaches to your current target.",
    item = "Shift-click an item link into the box below.",
    general = "A note for the whole guild.",
}

local function Pending() return compose.pending end

-- Rough number of addon messages the note will need (the first one carries the header)
local function PartsFor(bytes)
    if bytes <= 100 then return 1 end
    return 1 + math.ceil((bytes - 100) / 190)
end

local function UpdateCounter()
    local bytes = #compose.text.edit:GetText()
    local parts = PartsFor(bytes)
    local near = bytes >= MAX_TEXT - 20
    compose.counter:SetTextColor(near and C.danger[1] or C.mist[1], near and C.danger[2] or C.mist[2], near and C.danger[3] or C.mist[3])
    compose.counter:SetText(("%d / %d%s"):format(bytes, MAX_TEXT, parts > 1 and ("  -  sent in %d parts"):format(parts) or ""))
end

-- Refresh everything that depends on the chosen type
local function UpdateLayout()
    local f = compose
    local kind, editing, p = f.kind, f.mode == "edit", Pending()
    local locked = editing or p ~= nil
    for _, def in ipairs(LP.TYPES) do
        local pill = f.pills[def.id]
        pill:SetActive(def.id == kind)
        pill:SetOn(not locked or def.id == kind)
    end

    -- context line
    local hint = HINTS[kind]
    if editing then
        hint = "Editing your note. Everyone's copy updates."
    elseif p then
        hint = "Attached to: " .. (p.label or p.subject or "your selection")
    elseif kind == "unit" then
        local key, name = LP.UnitKey("target")
        hint = key and ("Attaches to your target: " .. name) or "Select a target first, or click a unit and choose Add LilyPad Note."
    end
    f.hint:SetText(hint)

    -- place sub-mode (only for brand-new pins with no click context)
    local showWhere = kind == "pin" and not locked
    f.here:SetShown(showWhere)
    f.onMap:SetShown(showWhere)
    f.here:SetActive(f.pick ~= true)
    f.onMap:SetActive(f.pick == true)

    -- subject field: item link, optional title, or read-only name
    local subjectEditable = (kind == "item" and not locked) or kind == "pin" or kind == "general"
    if editing and (kind == "unit" or kind == "item") then subjectEditable = false end
    f.subject:SetEnabled(subjectEditable)
    f.subject:SetAlpha(subjectEditable and 1 or 0.55)
    f.subject.placeholder:SetText(kind == "item" and "Item link (shift-click an item here)" or "Title (optional)")
    if kind == "unit" and not editing and not p then
        local _, name = LP.UnitKey("target")
        f.subject:SetText(name or "")
    end
    f.subject.placeholder:SetShown(f.subject:GetText() == "" and not f.subject.focused)

    f.save:SetText(editing and "Save changes" or "Share with guild")
    f.subtitle:SetText(editing and "Edit note" or "New note")
    UpdateCounter()
end

local function Close() compose:Hide() end

local function Save()
    local f = compose
    local text = Clean(f.text.edit:GetText(), MAX_TEXT)
    if text == "" then Print("Write something first."); f.text.edit:SetFocus(); return end

    if f.mode == "edit" then
        local n = LP.GetNote(f.editId)
        if not n then Close(); return end
        local subject = (n.type == "pin" or n.type == "general") and f.subject:GetText() or nil
        if LP.EditNote(f.editId, text, subject) then Close() end
        return
    end

    local kind, p, added = f.kind, Pending(), nil
    local title = Clean(f.subject:GetText(), MAX_SUBJECT)
    if p then
        added = LP.AddNote({ type = p.type, key = p.key, subject = p.type == "pin" and title or p.subject,
            mapID = p.mapID, x = p.x, y = p.y, text = text })
    elseif kind == "unit" then
        local key, name = LP.UnitKey("target")
        if not key then Print("Select a target first."); return end
        added = LP.AddNote({ type = "unit", key = key, subject = name, text = text })
    elseif kind == "item" then
        local key, name = LP.ItemKey(f.subject:GetText())
        if not key then Print("Shift-click an item link into the title box."); return end
        added = LP.AddNote({ type = "item", key = key, subject = name, text = text })
    elseif kind == "pin" then
        if f.pick then
            Close()
            LP.StartPlacing({ text = text, subject = title })
            return
        end
        local mapID, x, y = LP.PlayerPosition()
        if not mapID then Print("Could not determine your location. Try 'On the map'."); return end
        added = LP.AddNote({ type = "pin", subject = title, mapID = mapID, x = x, y = y, text = text })
    else
        added = LP.AddNote({ type = "general", key = "g", subject = title ~= "" and title or "General", text = text })
    end
    if added then Close() end
end

local function Build()
    local f = UI.Window("LilyPadCompose", 410, 352, "LilyPad", "New note")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f.kind, f.mode = "general", "new"

    -- type pills
    f.pills = {}
    local x = 14
    for _, def in ipairs(LP.TYPES) do
        local pill = UI.Pill(f, def.label, 92, 28, function()
            if f.pending or f.mode == "edit" then return end
            f.kind = def.id
            UpdateLayout()
            if def.id == "item" then f.subject:SetFocus() else f.text.edit:SetFocus() end
        end, LP.Tex(def.icon), def.color)
        pill:SetPoint("TOPLEFT", x, -54)
        f.pills[def.id] = pill
        x = x + 96
    end

    f.hint = UI.Text(f, "GameFontHighlightSmall", C.mist)
    f.hint:SetPoint("TOPLEFT", 16, -92)
    f.hint:SetPoint("TOPRIGHT", -16, -92)
    f.hint:SetJustifyH("LEFT")
    f.hint:SetWordWrap(false)

    f.here = UI.Button(f, "My location", 110, 22, function() f.pick = false; UpdateLayout() end, "ghost")
    f.here:SetPoint("TOPLEFT", 14, -112)
    f.onMap = UI.Button(f, "Pick on the map", 120, 22, function() f.pick = true; UpdateLayout() end, "ghost")
    f.onMap:SetPoint("LEFT", f.here, "RIGHT", 6, 0)

    f.subject = UI.Input(f, 382, 28, { placeholder = "Title (optional)", maxLetters = 200 })
    f.subject:SetPoint("TOPLEFT", 14, -142)
    f.subject:SetScript("OnEnterPressed", function() f.text.edit:SetFocus() end)

    f.text = UI.TextArea(f, 382, 118, MAX_TEXT)
    f.text:SetPoint("TOPLEFT", 14, -178)
    f.text.onChange = UpdateCounter
    f.text.edit:SetScript("OnEnterPressed", Save)

    f.counter = UI.Text(f, "GameFontDisableSmall", C.mist)
    f.counter:SetPoint("TOPRIGHT", f.text, "BOTTOMRIGHT", -2, -5)

    f.save = UI.Button(f, "Share with guild", 150, 30, Save, "primary")
    f.save:SetPoint("BOTTOMRIGHT", -14, 14)
    f.cancel = UI.Button(f, "Cancel", 80, 30, Close, "ghost")
    f.cancel:SetPoint("RIGHT", f.save, "LEFT", -8, 0)
    f.tip = UI.Text(f, "GameFontDisableSmall", C.mist)
    f.tip:SetPoint("BOTTOMLEFT", 16, 24)
    f.tip:SetText("Enter saves  -  Esc closes")

    -- shift-clicking an item link while the title box is focused drops the link in
    local function insertLink(link)
        if f:IsShown() and f.subject:HasFocus() and link and not LP.IsSecret(link) then f.subject:Insert(link) end
    end
    if type(ChatEdit_InsertLink) == "function" then
        hooksecurefunc("ChatEdit_InsertLink", insertLink)
    elseif ChatFrameUtil and type(ChatFrameUtil.InsertLink) == "function" then
        hooksecurefunc(ChatFrameUtil, "InsertLink", insertLink)
    end

    f:SetScript("OnShow", UpdateLayout)
    f:SetScript("OnHide", function(self) self.pending, self.editId, self.mode, self.pick = nil, nil, "new", nil end)
    compose = f
    LP.compose = f
end

-- opts: type, pending, edit (note id), text, pick, subject
function LP.OpenCompose(opts)
    opts = opts or {}
    if not compose then Build() end
    local f = compose
    f.pending, f.editId, f.pick = opts.pending, opts.edit, opts.pick
    f.mode = opts.edit and "edit" or "new"
    f.text.edit:SetText(opts.text or "")
    f.subject:SetText(opts.subject or "")

    if opts.edit then
        local n = LP.GetNote(opts.edit)
        if not n then return end
        f.kind = n.type
        f.text.edit:SetText(n.text)
        f.subject:SetText(n.subject or "")
    elseif opts.pending then
        f.kind = opts.pending.type
        f.subject:SetText("")
    else
        f.kind = opts.type
        if not f.kind then
            -- smart default: a target if you have one, otherwise a general note
            f.kind = LP.UnitKey("target") and "unit" or "general"
        end
    end

    if LP.browser and LP.browser:IsShown() then
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", LP.browser, "TOPRIGHT", 8, 0)
    else
        f:ClearAllPoints()
        f:SetPoint("CENTER")
    end
    f:Show()
    UpdateLayout()
    f.text.edit:SetFocus()
end

---------------------------------------------------------------------------
-- Shortcuts used by click hooks, the unit menu, bindings and slash commands
---------------------------------------------------------------------------
function LP.NoteForUnit(unit, name)
    local key, uname = LP.UnitKey(unit)
    if not key and name then key, uname = "p:" .. name:lower(), name end
    if not key then Print("Can't note that unit."); return end
    LP.OpenCompose({ pending = { type = "unit", key = key, subject = uname, label = uname } })
end

function LP.NoteForItem(link)
    local key, name = LP.ItemKey(link)
    if not key then Print("No item to note."); return end
    LP.OpenCompose({ pending = { type = "item", key = key, subject = name, label = name } })
end

-- Key binding: note the item currently shown in the game tooltip
function LP.NoteHoveredItem()
    local link
    if GameTooltip:IsShown() and GameTooltip.GetItem then link = select(2, GameTooltip:GetItem()) end
    if not link and ItemRefTooltip:IsShown() and ItemRefTooltip.GetItem then link = select(2, ItemRefTooltip:GetItem()) end
    if not link then Print("Hover over an item and press the key again."); return end
    LP.NoteForItem(link)
end

function LP.NoteMouseoverUnit()
    if UnitExists("mouseover") then LP.NoteForUnit("mouseover")
    elseif UnitExists("target") then LP.NoteForUnit("target")
    else Print("No unit under the mouse or targeted.") end
end

-- One-step note from the browser's quick bar or /lp say: about your target, or general
function LP.QuickNote(text, general)
    if not general then
        local key, name = LP.UnitKey("target")
        if key then return LP.AddNote({ type = "unit", key = key, subject = name, text = text }) end
    end
    return LP.AddNote({ type = "general", key = "g", subject = "General", text = text })
end
