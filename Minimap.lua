--[[
  LilyPad minimap button: left-click opens the notes, right-click opens settings, drag to move it around the edge.
]]
local ADDON, LP = ...
local UI = LP.UI
local C = UI.C

local btn = CreateFrame("Button", "LilyPadMinimapButton", Minimap)
btn:SetSize(32, 32)
btn:SetFrameStrata("MEDIUM")
btn:SetFrameLevel(8)
btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
btn:RegisterForDrag("LeftButton")
btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

local border = btn:CreateTexture(nil, "OVERLAY")
border:SetSize(53, 53)
border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
border:SetPoint("TOPLEFT")
local bg = btn:CreateTexture(nil, "BACKGROUND")
bg:SetSize(20, 20)
bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
bg:SetPoint("TOPLEFT", 7, -5)
local icon = btn:CreateTexture(nil, "ARTWORK")
icon:SetSize(21, 21)
icon:SetTexture(LP.Tex("logo"))
icon:SetPoint("TOPLEFT", 6, -5)

local function UpdatePosition()
    local angle = math.rad(LP.Opt("minimapAngle"))
    local radius = (Minimap:GetWidth() / 2) + 5
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

btn:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
        local mx, my = Minimap:GetCenter()
        if not mx then return end
        local cx, cy = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        local angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
        LP.SetOpt("minimapAngle", (angle + 360) % 360)
        UpdatePosition()
    end)
end)
btn:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

btn:SetScript("OnClick", function(_, button)
    if button == "RightButton" then LP.OpenConfig() else LP.Toggle() end
end)
btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("LilyPad", C.lily[1], C.lily[2], C.lily[3])
    local guild = GetGuildInfo and GetGuildInfo("player")
    if guild then
        GameTooltip:AddLine(string.format("%s  -  %d notes", guild, LP.CountNotes()), C.cream[1], C.cream[2], C.cream[3])
    else
        GameTooltip:AddLine("Join a guild to share notes.", C.mist[1], C.mist[2], C.mist[3])
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: open notes", C.mist[1], C.mist[2], C.mist[3])
    GameTooltip:AddLine("Right-click: settings", C.mist[1], C.mist[2], C.mist[3])
    GameTooltip:AddLine("Drag: move this button", C.mist[1], C.mist[2], C.mist[3])
    GameTooltip:Show()
end)
btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

function LP.UpdateMinimapButton()
    btn:SetShown(LP.Opt("minimapButton"))
    UpdatePosition()
end
LP.On("SettingsChanged", LP.UpdateMinimapButton)
