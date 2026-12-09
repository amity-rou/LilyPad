--[[
  LilyPad main window: browse and search every note, read one in full, edit or delete your own,
  and jot a quick note without opening any dialog.
]]
local ADDON, LP = ...
local UI = LP.UI
local C = UI.C
local Print = LP.Print
local NameOnly = LP.NameOnly

local ROW_H, POOL = 56, 8
local browser, content
local rows, list = {}, {}
local filter, search, selectedId = "all", "", nil
local quickGeneral = false

local FILTERS = {
    { id = "all",     label = "All" },
    { id = "mine",    label = "Mine" },
    { id = "pin",     label = "Places" },
    { id = "unit",    label = "People" },
    { id = "item",    label = "Items" },
    { id = "general", label = "General" },
}

local function Matches(n, me)
    if filter == "mine" then
        if NameOnly(n.author) ~= me then return false end
    elseif filter ~= "all" and n.type ~= filter then
        return false
    end
    if search ~= "" then
        local hay = ((n.subject or "") .. " " .. (n.text or "") .. " " .. (n.author or "")):lower()
        if not hay:find(search, 1, true) then return false end
    end
    return true
end

local function TitleOf(n)
    local def = LP.TYPE_BY_ID[n.type]
    local t = (n.subject and n.subject ~= "") and n.subject or def.label
    return t
end

---------------------------------------------------------------------------
-- Delete confirmation (deleting is broadcast to the whole guild)
---------------------------------------------------------------------------
StaticPopupDialogs["LILYPAD_DELETE"] = {
    text = "Delete this note for everyone in the guild?\n\n|cffffd878%s|r",
    button1 = YES, button2 = NO, timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function() if LP.pendingDelete then LP.DeleteNote(LP.pendingDelete); LP.pendingDelete = nil end end,
    OnCancel = function() LP.pendingDelete = nil end,
}
function LP.ConfirmDelete(id)
    local n = LP.GetNote(id)
    if not n then return end
    LP.pendingDelete = id
    StaticPopup_Show("LILYPAD_DELETE", n.text)
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function SelectRow(id)
    selectedId = id
    LP.selected = id
    LP.UpdateBrowser()
end

local function CreateRow()
    local row = CreateFrame("Button", nil, content, "BackdropTemplate")
    row:SetHeight(ROW_H - 4)
    row:SetBackdrop(UI.FLAT)

    row.tile = UI.Box(row, { 0.04, 0.10, 0.10, 1 }, C.reed)
    row.tile:SetSize(32, 32)
    row.tile:SetPoint("LEFT", 10, 0)
    row.icon = row.tile:CreateTexture(nil, "OVERLAY")
    row.icon:SetSize(20, 20)
    row.icon:SetPoint("CENTER")

    row.title = UI.Text(row, "GameFontNormal", C.cream)
    row.title:SetPoint("TOPLEFT", row.tile, "TOPRIGHT", 10, 1)
    row.title:SetPoint("RIGHT", -118, 0)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)

    row.preview = UI.Text(row, "GameFontHighlightSmall", C.mist)
    row.preview:SetPoint("BOTTOMLEFT", row.tile, "BOTTOMRIGHT", 10, 1)
    row.preview:SetPoint("RIGHT", -118, 0)
    row.preview:SetJustifyH("LEFT")
    row.preview:SetWordWrap(false)

    row.author = UI.Text(row, "GameFontHighlightSmall", C.lily)
    row.author:SetPoint("TOPRIGHT", -10, -8)
    row.author:SetWidth(104)
    row.author:SetJustifyH("RIGHT")
    row.author:SetWordWrap(false)
    row.when = UI.Text(row, "GameFontDisableSmall", C.mist)
    row.when:SetPoint("BOTTOMRIGHT", -10, 8)
    row.when:SetWidth(104)
    row.when:SetJustifyH("RIGHT")

    row:SetScript("OnEnter", function(self) self.hover = true; self:Paint() end)
    row:SetScript("OnLeave", function(self) self.hover = false; self:Paint() end)
    row:SetScript("OnClick", function(self) if self.note then SelectRow(self.note.id) end end)

    function row:Paint()
        local selected = self.note and self.note.id == selectedId
        local bg = (selected and { 0.16, 0.32, 0.24, 1 }) or (self.hover and C.waterHi) or C.water
        self:SetBackdropColor(bg[1], bg[2], bg[3], 1)
    end

    function row:Fill(n)
        self.note = n
        local def = LP.TYPE_BY_ID[n.type]
        self.icon:SetTexture(LP.Tex(def.icon))
        self.icon:SetVertexColor(def.color[1], def.color[2], def.color[3])
        self.title:SetText(TitleOf(n) .. (n.edited and "  |cff9fb8a8(edited)|r" or ""))
        self.preview:SetText(n.text)
        self.author:SetText(LP.NameOnly(n.author))
        self.when:SetText(UI.RelativeDate(math.max(n.time, n.edited or 0)))
        self:Paint()
    end
    return row
end

-- Only a handful of row frames exist; they are re-pointed to whichever notes are in view
local function LayoutRows()
    if not browser then return end
    local offset = browser.scroll:GetVerticalScroll() or 0
    local first = math.max(1, math.floor(offset / ROW_H) + 1)
    for i = 1, POOL do
        local row = rows[i]
        if not row then row = CreateRow(); rows[i] = row end
        local idx = first + i - 1
        local n = list[idx]
        if n then
            local y = -(idx - 1) * ROW_H - 2
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
            row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, y)
            row:Fill(n)
            row:Show()
        else
            row:Hide()
        end
    end
end

---------------------------------------------------------------------------
-- Detail pane
---------------------------------------------------------------------------
local function UpdateDetail()
    local d = browser.detail
    local n = selectedId and LP.GetNote(selectedId)
    if selectedId and not n then selectedId, LP.selected = nil, nil end
    if not n then
        d.empty:Show()
        d.title:SetText(""); d.body:SetText(""); d.meta:SetText("")
        d.tag:Hide(); d.icon:Hide()
        d.edit:Hide(); d.delete:Hide(); d.map:Hide()
        return
    end
    local def = LP.TYPE_BY_ID[n.type]
    d.empty:Hide()
    d.icon:Show(); d.tag:Show()
    d.icon:SetTexture(LP.Tex(def.icon))
    d.icon:SetVertexColor(def.color[1], def.color[2], def.color[3])
    d.title:SetText(TitleOf(n))
    d.tag:SetText(def.label)
    d.tag:SetTextColor(def.color[1], def.color[2], def.color[3])
    d.body:SetText(n.text)
    local when = date("%b %d, %Y", n.time)
    d.meta:SetText(("%s  -  %s%s"):format(LP.AuthorText(n), when, n.edited and ("  -  edited " .. UI.RelativeDate(n.edited)) or ""))
    d.edit:SetShown(LP.CanEdit(n))
    d.delete:SetShown(LP.CanDelete(n))
    d.map:SetShown(n.type == "pin")
end

local function ShowOnMap(n)
    if not (n and n.type == "pin" and WorldMapFrame) then return end
    if InCombatLockdown() then Print("Can't open the map in combat."); return end
    ShowUIPanel(WorldMapFrame)
    pcall(WorldMapFrame.SetMapID, WorldMapFrame, n.mapID)
end

---------------------------------------------------------------------------
-- Quick note bar
---------------------------------------------------------------------------
local function UpdateQuick()
    local q = browser.quick
    local key, name = LP.UnitKey("target")
    local about = key and not quickGeneral
    q.chip:SetText(about and ("About: " .. LP.Clean(name, 14)) or "General note")
    q.chip:SetOn(key ~= nil)
    q.input.placeholder:SetText(about and ("Quick note about " .. name .. " - press Enter") or "Write a quick note for the guild - press Enter")
end

local function SendQuick()
    local q = browser.quick
    local text = LP.Clean(q.input:GetText(), LP.MAX_TEXT)
    if text == "" then return end
    if LP.QuickNote(text, quickGeneral) then
        q.input:SetText("")
        q.input:ClearFocus()
    end
end

---------------------------------------------------------------------------
-- Refreshing
---------------------------------------------------------------------------
function LP.UpdateBrowser()
    if not browser or not browser:IsShown() then return end
    local me = NameOnly(LP.MyName())
    wipe(list)
    for _, n in ipairs(LP.AllNotes()) do
        if Matches(n, me) then list[#list + 1] = n end
    end
    local total = LP.CountNotes()
    local guildName = (GetGuildInfo and GetGuildInfo("player")) or ""
    browser.subtitle:SetText(guildName ~= "" and (guildName .. "  -  " .. total .. (total == 1 and " note" or " notes")) or "no guild")
    content:SetHeight(math.max(1, #list * ROW_H + 4))

    local empty = browser.empty
    empty:SetShown(#list == 0)
    if #list == 0 then
        if total == 0 then
            empty.text:SetText("The pond is quiet. Drop the first note!\nCtrl+click the world map, or write one below.")
        else
            empty.text:SetText("Nothing matches that. Try a different search or filter.")
        end
    end
    for _, f in ipairs(FILTERS) do browser.pills[f.id]:SetActive(f.id == filter) end
    browser.clear:SetShown(search ~= "")
    LayoutRows()
    UpdateDetail()
    UpdateQuick()
end

local function ResetList()
    browser.scroll:SetVerticalScroll(0)
    LP.UpdateBrowser()
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
local function Build()
    local f = UI.Window("LilyPadBrowser", 500, 650, "LilyPad", "")
    browser = f
    LP.browser = f

    f.new = UI.Button(f, "+ New note", 104, 26, function() LP.OpenCompose({}) end, "primary")
    f.new:SetPoint("TOPRIGHT", -40, -10)
    f.settings = UI.Button(f, "Settings", 72, 26, function() LP.OpenConfig() end, "ghost")
    f.settings:SetPoint("RIGHT", f.new, "LEFT", -6, 0)
    -- keep the drag strip clear of the header buttons, and lift the buttons above it
    f.drag:ClearAllPoints()
    f.drag:SetPoint("TOPLEFT")
    f.drag:SetPoint("TOPRIGHT", f.settings, "TOPLEFT", -6, 10)
    f:Lift(f.new, f.settings)

    f.search = UI.Input(f, 472, 28, { placeholder = "Search notes, places, NPCs, items...", maxLetters = 60 })
    f.search:SetPoint("TOPLEFT", 14, -54)
    f.search.onChange = function(self)
        search = LP.Clean(self:GetText(), 60):lower()
        ResetList()
    end
    f.clear = UI.Button(f, "x", 20, 20, function() f.search:SetText(""); search = ""; ResetList() end, "ghost")
    f.clear:SetPoint("RIGHT", f.search, "RIGHT", -5, 0)
    f.clear:Hide()

    f.pills = {}
    for i, def in ipairs(FILTERS) do
        local pill = UI.Pill(f, def.label, 74, 26, function() filter = def.id; ResetList() end)
        pill:SetPoint("TOPLEFT", 14 + (i - 1) * 80, -90)
        f.pills[def.id] = pill
    end

    -- list
    f.listBox = UI.Box(f, { 0.03, 0.08, 0.08, 0.6 }, C.reed)
    f.listBox:SetPoint("TOPLEFT", 14, -124)
    f.listBox:SetPoint("TOPRIGHT", -14, -124)
    f.listBox:SetHeight(318)
    f.scroll, content = UI.Scroll(f.listBox)
    f.scroll:SetPoint("TOPLEFT", 3, -3)
    f.scroll:SetPoint("BOTTOMRIGHT", -14, 3)
    f.scroll:HookScript("OnVerticalScroll", LayoutRows)

    f.empty = CreateFrame("Frame", nil, f.listBox)
    f.empty:SetAllPoints(f.scroll)
    f.empty.art = f.empty:CreateTexture(nil, "ARTWORK")
    f.empty.art:SetSize(120, 120)
    f.empty.art:SetPoint("CENTER", 0, 24)
    f.empty.art:SetTexture(LP.Tex("pads_big"))
    f.empty.text = UI.Text(f.empty, "GameFontNormal", C.mist)
    f.empty.text:SetPoint("TOP", f.empty.art, "BOTTOM", 0, -6)
    f.empty.text:SetWidth(360)
    f.empty.text:SetJustifyH("CENTER")
    f.empty:Hide()

    -- detail pane
    local d = UI.Box(f, C.water, C.reed)
    d:SetPoint("TOPLEFT", f.listBox, "BOTTOMLEFT", 0, -8)
    d:SetPoint("TOPRIGHT", f.listBox, "BOTTOMRIGHT", 0, -8)
    d:SetHeight(150)
    f.detail = d
    d.icon = d:CreateTexture(nil, "OVERLAY")
    d.icon:SetSize(18, 18)
    d.icon:SetPoint("TOPLEFT", 12, -12)
    d.title = UI.Text(d, "GameFontNormalLarge", C.cream)
    d.title:SetPoint("LEFT", d.icon, "RIGHT", 8, 0)
    d.title:SetPoint("RIGHT", -100, 0)
    d.title:SetJustifyH("LEFT")
    d.title:SetWordWrap(false)
    d.tag = UI.Text(d, "GameFontNormalSmall", C.lily)
    d.tag:SetPoint("TOPRIGHT", -12, -14)
    d.body = UI.Text(d, "ChatFontNormal", C.cream)
    d.body:SetPoint("TOPLEFT", 14, -38)
    d.body:SetPoint("TOPRIGHT", -14, -38)
    d.body:SetJustifyH("LEFT")
    d.body:SetJustifyV("TOP")
    d.body:SetHeight(64)
    d.meta = UI.Text(d, "GameFontDisableSmall", C.mist)
    d.meta:SetPoint("BOTTOMLEFT", 14, 40)
    d.meta:SetPoint("BOTTOMRIGHT", -14, 40)
    d.meta:SetJustifyH("LEFT")
    d.meta:SetWordWrap(false)
    d.edit = UI.Button(d, "Edit", 70, 24, function() if selectedId then LP.OpenCompose({ edit = selectedId }) end end, "ghost")
    d.edit:SetPoint("BOTTOMLEFT", 12, 10)
    d.map = UI.Button(d, "Show on map", 100, 24, function() ShowOnMap(LP.GetNote(selectedId)) end, "ghost")
    d.map:SetPoint("LEFT", d.edit, "RIGHT", 6, 0)
    d.delete = UI.Button(d, "Delete", 70, 24, function() if selectedId then LP.ConfirmDelete(selectedId) end end, "danger")
    d.delete:SetPoint("BOTTOMRIGHT", -12, 10)
    d.empty = UI.Text(d, "GameFontDisable", C.mist)
    d.empty:SetPoint("CENTER")
    d.empty:SetText("Pick a note to read it in full.")

    -- quick note bar
    local q = CreateFrame("Frame", nil, f)
    q:SetPoint("BOTTOMLEFT", 14, 14)
    q:SetPoint("BOTTOMRIGHT", -14, 14)
    q:SetHeight(30)
    f.quick = q
    q.chip = UI.Button(q, "General note", 132, 30, function() quickGeneral = not quickGeneral; UpdateQuick() end, "ghost")
    q.chip:SetPoint("LEFT", 0, 0)
    UI.Tip(q.chip, "What the quick note is about", "Click to switch between your target and a general note.")
    q.input = UI.Input(q, 330, 30, { placeholder = "Write a quick note", maxBytes = LP.MAX_TEXT })
    q.input:SetPoint("LEFT", q.chip, "RIGHT", 6, 0)
    q.input:SetPoint("RIGHT", 0, 0)
    q.input:SetScript("OnEnterPressed", SendQuick)

    f:SetScript("OnShow", function() LP.UpdateBrowser() end)
end

function LP.OpenBrowser()
    if not browser then Build() end
    browser:Show()
    LP.UpdateBrowser()
end

function LP.Toggle()
    if not browser then Build() end
    if browser:IsShown() then browser:Hide() else browser:Show() end
end

-- Open the window with one note selected (used by map pins and alerts)
function LP.ShowNote(id)
    if not LP.GetNote(id) then return end
    if not browser then Build() end
    filter, search = "all", ""
    browser.search:SetText("")
    selectedId, LP.selected = id, id
    browser:Show()
    LP.UpdateBrowser()
    for i, n in ipairs(list) do
        if n.id == id then
            local y = math.max(0, (i - 1) * ROW_H - ROW_H)
            browser.scroll:SetVerticalScroll(y)
            LayoutRows()
            break
        end
    end
end

LP.On("Refresh", function() LP.UpdateBrowser() end)
LP.On("GuildChanged", function() selectedId, LP.selected = nil, nil; if browser then LP.UpdateBrowser() end end)
LP.On("Target", function() if browser and browser:IsShown() then UpdateQuick() end end)
