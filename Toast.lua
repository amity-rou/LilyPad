--[[
  LilyPad alerts: a small card slides in when you walk near a note, meet a noted NPC or player, or loot a
  noted item. Click it to read the note; right-click to dismiss everything.
]]
local ADDON, LP = ...
local UI = LP.UI
local C = UI.C
local Opt, Store, Visible = LP.Opt, LP.Store, LP.Visible

local toast
local toastQueue, toastCooldown, pinInside = {}, {}, {}
local ShowNext

local function Cooldown(key, secs)
    local now = GetTime()
    if toastCooldown[key] and now - toastCooldown[key] < secs then return false end
    toastCooldown[key] = now
    return true
end

local function Build()
    local t = CreateFrame("Button", "LilyPadToast", UIParent, "BackdropTemplate")
    t:SetSize(380, 86)
    t:SetFrameStrata("FULLSCREEN_DIALOG")
    t:SetBackdrop(UI.FLAT)
    t:SetBackdropColor(UI.Color(C.pond))
    t:SetBackdropBorderColor(UI.Color(C.lily))
    t:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    t.accent = t:CreateTexture(nil, "ARTWORK")
    t.accent:SetPoint("TOPLEFT", 1, -1)
    t.accent:SetPoint("BOTTOMLEFT", 1, 1)
    t.accent:SetWidth(4)
    t.accent:SetColorTexture(C.lily[1], C.lily[2], C.lily[3], 1)

    t.badge = UI.Box(t, { 0.04, 0.10, 0.10, 1 }, C.reed)
    t.badge:SetSize(48, 48)
    t.badge:SetPoint("LEFT", 16, 0)
    t.logo = t.badge:CreateTexture(nil, "OVERLAY")
    t.logo:SetSize(40, 40)
    t.logo:SetPoint("CENTER")
    t.logo:SetTexture(LP.Tex("logo"))

    t.title = UI.Text(t, "GameFontNormal", C.lily)
    t.title:SetPoint("TOPLEFT", t.badge, "TOPRIGHT", 12, 0)
    t.title:SetPoint("TOPRIGHT", -12, -12)
    t.title:SetJustifyH("LEFT")
    t.title:SetWordWrap(false)
    t.body = UI.Text(t, "ChatFontNormal", C.cream)
    t.body:SetPoint("TOPLEFT", t.title, "BOTTOMLEFT", 0, -4)
    t.body:SetPoint("TOPRIGHT", t.title, "BOTTOMRIGHT", 0, -4)
    t.body:SetJustifyH("LEFT")
    t.body:SetMaxLines(2)
    t.meta = UI.Text(t, "GameFontDisableSmall", C.mist)
    t.meta:SetPoint("BOTTOMLEFT", t.badge, "BOTTOMRIGHT", 12, -2)
    t.meta:SetPoint("BOTTOMRIGHT", -12, 8)
    t.meta:SetJustifyH("LEFT")
    t.meta:SetWordWrap(false)

    t:SetScript("OnUpdate", function(self, dt)
        if self:IsMouseOver() and not self.closing then return end -- hovering pauses the timer
        self.elapsed = self.elapsed + dt
        local dur, e = Opt("toastSeconds"), self.elapsed
        local slide = 0
        if e < 0.3 then
            self:SetAlpha(e / 0.3)
            slide = (1 - e / 0.3) * 18
        elseif e < dur then
            self:SetAlpha(1)
        elseif e < dur + 0.5 then
            self:SetAlpha(1 - (e - dur) / 0.5)
        else
            self:Hide()
            ShowNext()
            return
        end
        self:ClearAllPoints()
        self:SetPoint("TOP", UIParent, "TOP", 0, -150 + slide)
    end)
    t:SetScript("OnClick", function(self, button)
        if button == "RightButton" then wipe(toastQueue) end
        if button == "LeftButton" and self.noteId then LP.ShowNote(self.noteId) end
        self.closing = true
        self.elapsed = math.max(self.elapsed, Opt("toastSeconds"))
    end)
    t:Hide()
    toast = t
end

ShowNext = function()
    local item = table.remove(toastQueue, 1)
    if not item then return end
    if not toast then Build() end
    local n = item.note
    local def = LP.TYPE_BY_ID[n.type] or LP.TYPE_BY_ID.general
    toast.noteId = n.id
    toast.title:SetText(item.heading)
    toast.body:SetText(n.text)
    local extra = item.more > 0 and string.format("  |cffffd878(+%d more)|r", item.more) or ""
    toast.meta:SetText(string.format("%s  -  click to open%s", LP.AuthorText(n), extra))
    toast.elapsed, toast.closing = 0, false
    toast:SetAlpha(0)
    toast:Show()
    if Opt("sound") and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_QUEST_LIST_OPEN) end
end

function LP.Toast(heading, notes, force)
    if (not force and not Opt("toasts")) or #notes == 0 or #toastQueue >= 5 or (InCombatLockdown() and not force) then return end
    toastQueue[#toastQueue + 1] = { heading = heading, note = notes[1], more = #notes - 1 }
    if not (toast and toast:IsShown()) then ShowNext() end
end

function LP.TestToast()
    LP.Toast("A note is floating nearby", {
        { id = "test", type = "general", text = "This is how a LilyPad alert looks. Click it to open the note.",
          author = LP.MyName() or "You", time = time() },
    }, true)
end

---------------------------------------------------------------------------
-- Detection
---------------------------------------------------------------------------
local function ScanPins()
    if not (Opt("toasts") and Opt("toastPins")) then return end
    local mapID = C_Map.GetBestMapForUnit("player")
    local pos = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    local s = Store()
    if not (pos and s) then return end
    local px, py = pos:GetXY()
    if not px or (px == 0 and py == 0) then return end
    local ww, wh = LP.WorldSize(mapID)
    local radius, mine, now = Opt("toastRadius"), LP.NameOnly(LP.MyName()), time()
    local found = {}
    for id, n in pairs(s.notes) do
        if Visible(n) and n.type == "pin" and n.mapID == mapID and n.x and n.y then
            local d = math.sqrt(((n.x - px) * ww) ^ 2 + ((n.y - py) * wh) ^ 2)
            if d <= radius then
                if not pinInside[id] then
                    pinInside[id] = true
                    -- don't alert for a pin you just dropped yourself
                    if not (LP.NameOnly(n.author) == mine and now - n.time < 120) then found[#found + 1] = n end
                end
            elseif d > radius * 1.5 then
                pinInside[id] = nil
            end
        end
    end
    if #found > 0 then
        table.sort(found, function(a, b) return a.time > b.time end)
        LP.Toast("A note is floating nearby", found)
    end
end

local function CheckUnit(unit)
    if not (Opt("toasts") and Opt("toastNPCs")) or not UnitExists(unit) or UnitIsUnit(unit, "player") then return end
    local key, name = LP.UnitKey(unit)
    -- cooldown first: mouseover/nameplate events fire constantly
    if not key or not Cooldown("u:" .. key, 900) then return end
    local list = LP.NotesFor("unit", key)
    if #list > 0 then LP.Toast(name .. " has a note", list) end
end

local function CheckItemLink(link)
    if not (Opt("toasts") and Opt("toastItems")) then return end
    local key, name = LP.ItemKey(link)
    if not key or not Cooldown("i:" .. key, 30) then return end
    local list = LP.NotesFor("item", key)
    if #list > 0 then LP.Toast(name .. " has a note", list) end
end

function LP.ToastEvent(event, arg1)
    if event == "NAME_PLATE_UNIT_ADDED" then CheckUnit(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" then CheckUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then CheckUnit("mouseover")
    elseif event == "LOOT_OPENED" then
        if not (GetNumLootItems and GetLootSlotLink) then return end
        for i = 1, GetNumLootItems() do
            local link = GetLootSlotLink(i)
            if link then CheckItemLink(link) end
        end
    elseif event == "CHAT_MSG_LOOT" and arg1 and not LP.IsSecret(arg1) then
        for link in tostring(arg1):gmatch("|Hitem:.-|h%[.-%]|h") do CheckItemLink(link) end
    end
end

local ticker
function LP.StartToasts()
    if not ticker then ticker = C_Timer.NewTicker(2, ScanPins) end
end

LP.On("GuildChanged", function() wipe(toastQueue); wipe(toastCooldown); wipe(pinInside) end)
