--[[
  LilyPad map support: pins on the world map, click-to-place, and the map/minimap shortcuts.
]]
local ADDON, LP = ...
local UI = LP.UI
local C = UI.C
local Opt, Store, Visible = LP.Opt, LP.Store, LP.Visible
local Print = LP.Print

---------------------------------------------------------------------------
-- Where am I? How big is this map?
---------------------------------------------------------------------------
function LP.PlayerPosition()
    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID then return end
    local pos = C_Map.GetPlayerMapPosition(mapID, "player")
    if not pos then return end
    local x, y = pos:GetXY()
    if not x or (x == 0 and y == 0) then return end
    return mapID, x, y
end

-- Map size in yards; some clients lack C_Map.GetMapWorldSize, so fall back to a typical zone size
function LP.WorldSize(mapID)
    if C_Map.GetMapWorldSize then
        local ok, w, h = pcall(C_Map.GetMapWorldSize, mapID)
        if ok and w and h and w > 0 and h > 0 then return w, h end
    end
    return 4000, 2667
end

-- Minimap diameters in yards per zoom level (outdoor / indoor)
local MM_OUTDOOR = { 450, 395, 326, 264, 198, 128 }
local MM_INDOOR = { 300, 240, 180, 120, 80, 50 }
local function MinimapClickToMap()
    local mapID = C_Map.GetBestMapForUnit("player")
    local pos = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    if not pos then return end
    local px, py = pos:GetXY()
    if not px then return end
    local ww, wh = LP.WorldSize(mapID)
    local cx, cy = Minimap:GetCenter()
    if not cx then return end
    local scale = Minimap:GetEffectiveScale()
    local mx, my = GetCursorPosition()
    local dx, dy = mx / scale - cx, my / scale - cy
    local radius = Minimap:GetWidth() / 2
    if dx * dx + dy * dy > radius * radius then return end
    local indoors = IsIndoors and IsIndoors()
    local diameter = (indoors and MM_INDOOR or MM_OUTDOOR)[Minimap:GetZoom() + 1]
    if not diameter then return end
    local yards = diameter / (radius * 2)
    if GetCVar("rotateMinimap") == "1" and GetPlayerFacing then
        local f = GetPlayerFacing() or 0
        local c, s = math.cos(f), math.sin(f)
        dx, dy = dx * c + dy * s, -dx * s + dy * c
    end
    local x = px + dx * yards / ww
    local y = py - dy * yards / wh
    if x < 0 or x > 1 or y < 0 or y > 1 then return end
    return mapID, x, y
end

function LP.NoteAtMinimapClick()
    local mapID, x, y = MinimapClickToMap()
    if not mapID then Print("Couldn't work out that minimap spot."); return end
    LP.OpenCompose({ pending = { type = "pin", mapID = mapID, x = x, y = y, label = "the spot you clicked" } })
end

function LP.NoteAtMapClick()
    local sc = WorldMapFrame.ScrollContainer
    local x, y = sc:GetNormalizedCursorPosition()
    local mapID = WorldMapFrame:GetMapID()
    if mapID and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        LP.OpenCompose({ pending = { type = "pin", mapID = mapID, x = x, y = y, label = "the spot you clicked" } })
    end
end

function LP.NoteHere()
    local mapID, x, y = LP.PlayerPosition()
    if not mapID then Print("Could not determine your location."); return end
    LP.OpenCompose({ pending = { type = "pin", mapID = mapID, x = x, y = y, label = "where you're standing" } })
end

---------------------------------------------------------------------------
-- Pins
---------------------------------------------------------------------------
local pins, pinState = {}, {}
local PIN_NEW_AGE = 600 -- notes newer than this ripple

local function GetPin(i)
    local canvas = WorldMapFrame:GetCanvas()
    local p = pins[i]
    if p then return p end
    p = CreateFrame("Button", nil, canvas)
    p:SetFrameStrata("HIGH")
    p:SetFrameLevel(canvas:GetFrameLevel() + 200)

    p.ripple = p:CreateTexture(nil, "BACKGROUND")
    p.ripple:SetTexture(LP.Tex("ripple"))
    p.ripple:SetPoint("CENTER")
    p.ripple:SetAlpha(0)
    p.pulse = p.ripple:CreateAnimationGroup()
    p.pulse:SetLooping("BOUNCE")
    local a = p.pulse:CreateAnimation("Alpha")
    a:SetFromAlpha(0.15)
    a:SetToAlpha(0.95)
    a:SetDuration(0.9)

    p.pad = p:CreateTexture(nil, "ARTWORK")
    p.pad:SetAllPoints()

    p.label = UI.Text(p, "GameFontHighlightSmall", C.cream)
    p.label:SetPoint("TOP", p, "BOTTOM", 0, 2)
    p.label:SetShadowOffset(1, -1)

    p:SetScript("OnEnter", function(self)
        local n = self.note
        if not n then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(n.subject ~= "" and n.subject or "Note", C.lily[1], C.lily[2], C.lily[3])
        GameTooltip:AddLine(n.text, C.cream[1], C.cream[2], C.cream[3], true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format("%s  -  %s%s", LP.AuthorText(n), date("%b %d, %Y", n.time), n.edited and " (edited)" or ""),
            C.mist[1], C.mist[2], C.mist[3])
        GameTooltip:AddLine("Click to open", C.lotus[1], C.lotus[2], C.lotus[3])
        GameTooltip:Show()
        self.ripple:SetAlpha(0.9)
        self.pulse:Stop()
    end)
    p:SetScript("OnLeave", function(self) GameTooltip:Hide(); self.ripple:SetAlpha(0) end)
    p:RegisterForClicks("LeftButtonUp")
    p:SetScript("OnClick", function(self) if self.note then LP.ShowNote(self.note.id) end end)
    pins[i] = p
    return p
end

local function Preview(n)
    local t = n.subject ~= "" and n.subject or n.text
    local clipped = LP.Clean(t, 24)
    return clipped .. (#t > #clipped and "..." or "")
end

local function RefreshPins()
    if not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
    for _, p in ipairs(pins) do p:Hide(); p.pulse:Stop() end
    if not WorldMapFrame:IsShown() or not Opt("mapPins") then return end
    local mapID = WorldMapFrame:GetMapID()
    local s = Store()
    if not (mapID and s) then return end
    local canvas = WorldMapFrame:GetCanvas()
    local w, h = canvas:GetWidth(), canvas:GetHeight()
    local scale = WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale() or canvas:GetScale() or 1
    scale = math.max(scale, 0.1)
    pinState.mapID, pinState.scale, pinState.w = mapID, scale, w
    local size, i, mine = Opt("pinSize"), 0, LP.NameOnly(LP.MyName())
    for _, n in pairs(s.notes) do
        if Visible(n) and n.type == "pin" and n.mapID == mapID and n.x and n.y then
            i = i + 1
            local p = GetPin(i)
            p.note = n
            p:SetSize(size, size)
            p.ripple:SetSize(size * 1.9, size * 1.9)
            p:SetScale(1 / scale)
            p:ClearAllPoints()
            p:SetPoint("CENTER", canvas, "TOPLEFT", n.x * w * scale, -n.y * h * scale)
            -- your own notes bloom as lotus flowers, everyone else's are plain lily pads
            local own = LP.NameOnly(n.author) == mine
            p.pad:SetTexture(LP.Tex(own and "lotus" or "lilypad"))
            p.ripple:SetVertexColor(C.lotus[1], C.lotus[2], C.lotus[3])
            p.label:SetText(Preview(n))
            p:Show()
            if time() - n.time < PIN_NEW_AGE then p.pulse:Play() end
        end
    end
end
LP.RefreshPins = RefreshPins
LP.On("Refresh", RefreshPins)

---------------------------------------------------------------------------
-- Click-to-place
---------------------------------------------------------------------------
local placing, overlay
local function StopPlacing()
    placing = nil
    if overlay then overlay:Hide() end
end
function LP.IsPlacing() return placing ~= nil end

-- draft = { text, subject }
function LP.StartPlacing(draft)
    if not (WorldMapFrame and WorldMapFrame.ScrollContainer) then Print("World map unavailable."); return end
    if InCombatLockdown() then Print("Can't open the map in combat."); return end
    placing = draft
    if not overlay then
        overlay = CreateFrame("Frame", nil, WorldMapFrame.ScrollContainer)
        overlay:SetAllPoints()
        overlay:SetFrameStrata("DIALOG")
        overlay:EnableMouse(true)
        local banner = UI.Box(overlay, C.pond, C.lily)
        banner:SetSize(380, 40)
        banner:SetPoint("TOP", 0, -14)
        local logo = banner:CreateTexture(nil, "OVERLAY")
        logo:SetSize(28, 28)
        logo:SetPoint("LEFT", 8, 0)
        logo:SetTexture(LP.Tex("logo"))
        local fs = UI.Text(banner, "GameFontNormal", C.cream)
        fs:SetPoint("LEFT", logo, "RIGHT", 8, 0)
        fs:SetPoint("RIGHT", -8, 0)
        fs:SetJustifyH("LEFT")
        fs:SetText("Left-click to place your note  |  Right-click to cancel")
        overlay:SetScript("OnMouseUp", function(_, button)
            if button == "LeftButton" and placing then
                local x, y = WorldMapFrame.ScrollContainer:GetNormalizedCursorPosition()
                local mapID = WorldMapFrame:GetMapID()
                if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                    LP.AddNote({ type = "pin", text = placing.text, subject = placing.subject, mapID = mapID, x = x, y = y })
                end
            end
            StopPlacing()
        end)
    end
    ShowUIPanel(WorldMapFrame)
    overlay:Show()
end

---------------------------------------------------------------------------
-- Hooking the world map (it loads on demand on some clients)
---------------------------------------------------------------------------
local mapHooked, mapClickHooked

local function HookMapClick()
    if mapClickHooked or not (WorldMapFrame and WorldMapFrame.ScrollContainer) then return end
    mapClickHooked = true
    local downX, downY
    WorldMapFrame.ScrollContainer:HookScript("OnMouseDown", function() downX, downY = GetCursorPosition() end)
    WorldMapFrame.ScrollContainer:HookScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" or placing or not LP.ModDown("mapMod") then return end
        local x, y = GetCursorPosition()
        -- the end of a drag-pan is not a click
        if downX and (math.abs(x - downX) > 6 or math.abs(y - downY) > 6) then return end
        LP.NoteAtMapClick()
    end)
end

function LP.HookMap()
    if mapHooked or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
    mapHooked = true
    HookMapClick()
    WorldMapFrame:HookScript("OnShow", RefreshPins)
    WorldMapFrame:HookScript("OnHide", StopPlacing)
    -- Re-place pins whenever the shown map or zoom changes
    local driver, elapsed = CreateFrame("Frame", nil, WorldMapFrame), 0
    driver:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.2 then return end
        elapsed = 0
        local canvas = WorldMapFrame:GetCanvas()
        local scale = WorldMapFrame.GetCanvasScale and WorldMapFrame:GetCanvasScale() or canvas:GetScale() or 1
        if WorldMapFrame:GetMapID() ~= pinState.mapID or math.abs(scale - (pinState.scale or 0)) > 0.001
            or canvas:GetWidth() ~= pinState.w then
            RefreshPins()
        end
    end)
    if WorldMapFrame:IsShown() then RefreshPins() end
    if WorldMapFrame.OnMapChanged then hooksecurefunc(WorldMapFrame, "OnMapChanged", RefreshPins) end
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("MapCanvas.MapSet", RefreshPins, LP)
    end

    -- A LilyPad button on the map frame: add a note by clicking the map
    local b = UI.Button(WorldMapFrame, "LilyPad", 92, 24, function() LP.OpenCompose({ type = "pin", pick = true }) end, "ghost")
    b:SetPoint("TOPRIGHT", WorldMapFrame.BorderFrame or WorldMapFrame, "TOPRIGHT", -80, -4)
    b:SetFrameStrata("HIGH")
    b.logo = b:CreateTexture(nil, "OVERLAY")
    b.logo:SetSize(16, 16)
    b.logo:SetPoint("LEFT", 6, 0)
    b.logo:SetTexture(LP.Tex("logo"))
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT", b.logo, "RIGHT", 4, 0)
    UI.Tip(b, "Add a note to the map", "Write a note, then click the map to place it. Or hold the shortcut key and click.")
end
