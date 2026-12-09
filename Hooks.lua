--[[
  LilyPad hooks into the game UI: tooltips, badges on nameplates / target frame / bags,
  click shortcuts and the unit menu. Everything here is defensive: a missing frame or API is skipped, never an error.
]]
local ADDON, LP = ...
local UI = LP.UI
local C = UI.C
local Opt, Print, IsSecret = LP.Opt, LP.Print, LP.IsSecret

---------------------------------------------------------------------------
-- Modifier-click settings: the modifiers must match exactly ("Ctrl" does not fire for Ctrl+Shift)
---------------------------------------------------------------------------
function LP.ModDown(setting)
    local m = Opt(setting)
    if type(m) ~= "string" or m == "OFF" then return false end
    local ctrl, alt, shift = IsControlKeyDown(), IsAltKeyDown(), IsShiftKeyDown()
    return (m:find("CTRL", 1, true) ~= nil) == (ctrl and true or false)
        and (m:find("ALT", 1, true) ~= nil) == (alt and true or false)
        and (m:find("SHIFT", 1, true) ~= nil) == (shift and true or false)
end
local ModDown = LP.ModDown

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------
local LOGO = "|T" .. LP.Tex("logo") .. ":14:14|t"

local function AddToTooltipImpl(tt, ntype, key)
    if not Opt("tooltips") or not key then return end
    local list = LP.NotesFor(ntype, key)
    if #list == 0 then return end
    tt:AddLine(" ")
    tt:AddLine(LOGO .. " LilyPad (" .. #list .. ")", C.lily[1], C.lily[2], C.lily[3])
    for i = 1, math.min(#list, Opt("tooltipLines")) do
        local n = list[i]
        local text = LP.Clean(n.text, 160)
        tt:AddLine(text .. (#n.text > #text and "..." or ""), C.cream[1], C.cream[2], C.cream[3], true)
        tt:AddLine("  - " .. LP.AuthorText(n), C.mist[1], C.mist[2], C.mist[3])
    end
    if #list > Opt("tooltipLines") then
        tt:AddLine(string.format("+%d more in LilyPad", #list - Opt("tooltipLines")), C.lotus[1], C.lotus[2], C.lotus[3])
    end
    tt:Show()
end
-- A bad value must never break Blizzard's tooltip pipeline
local function AddToTooltip(...) pcall(AddToTooltipImpl, ...) end

local function HookTooltips()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt)
            if tt ~= GameTooltip or not tt.GetUnit then return end
            local _, unit = tt:GetUnit()
            if IsSecret(unit) then return end
            AddToTooltip(tt, "unit", (LP.UnitKey(unit)))
        end)
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt)
            if (tt ~= GameTooltip and tt ~= ItemRefTooltip) or not tt.GetItem then return end
            local _, link = tt:GetItem()
            if link and not IsSecret(link) then AddToTooltip(tt, "item", (LP.ItemKey(link))) end
        end)
    else
        GameTooltip:HookScript("OnTooltipSetUnit", function(tt)
            local _, unit = tt:GetUnit()
            AddToTooltip(tt, "unit", (LP.UnitKey(unit)))
        end)
        for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
            tt:HookScript("OnTooltipSetItem", function(self)
                local _, link = self:GetItem()
                if link then AddToTooltip(self, "item", (LP.ItemKey(link))) end
            end)
        end
    end
end

---------------------------------------------------------------------------
-- Badges: a little lily pad next to anything that has a note
---------------------------------------------------------------------------
local badges = {}   -- kept in our own table so we never write onto Blizzard's frames
local function GetBadge(parent, size, level)
    local b = badges[parent]
    if b then return b end
    b = CreateFrame("Frame", nil, parent)
    b:SetSize(size, size)
    b:SetFrameStrata("HIGH")
    b:SetFrameLevel((level or parent:GetFrameLevel()) + 20)

    -- Matching lilypad silhouette tinted dark as a clean outline/backing (no separate moving shadow)
    b.outline = b:CreateTexture(nil, "ARTWORK")
    b.outline:SetTexture(LP.Tex("lilypad"))
    b.outline:SetVertexColor(0.02, 0.05, 0.03, 0.95)
    b.outline:SetPoint("TOPLEFT", -1.5, 1.5)
    b.outline:SetPoint("BOTTOMRIGHT", 1.5, -1.5)

    b.tex = b:CreateTexture(nil, "OVERLAY")
    b.tex:SetAllPoints()
    b.tex:SetTexture(LP.Tex("lilypad"))
    b.tex:SetVertexColor(0.62, 0.96, 0.46, 1)
    b:EnableMouse(false)
    b:Hide()
    badges[parent] = b
    return b
end

local function SetBadge(parent, size, show, anchor, point, rel, x, y, level)
    local b = GetBadge(parent, size, level)
    b:SetSize(size, size)
    if level then b:SetFrameLevel(level + 20) end
    if show and Opt("badges") then
        b:ClearAllPoints()
        b:SetPoint(point, anchor or parent, rel, x, y)
        b:Show()
    else
        b:Hide()
    end
end

local function UpdatePlate(unit)
    if not C_NamePlate or not C_NamePlate.GetNamePlateForUnit then return end
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate then return end
    local key = LP.UnitKey(unit)
    local lvl = plate:GetFrameLevel() or 1
    local size = tonumber(Opt("badgeSize")) or 27
    local ox = tonumber(Opt("plateOffsetX"))
    if ox == nil then ox = 23 end
    local oy = tonumber(Opt("plateOffsetY"))
    if oy == nil then oy = -7 end
    pcall(SetBadge, plate, size, key ~= nil and LP.NoteCount("unit", key) > 0, plate, "LEFT", "RIGHT", ox, oy, lvl)
end

local function UpdateTargetBadge()
    if not TargetFrame then return end
    local key = LP.UnitKey("target")
    local anchor = TargetFrame.portrait or TargetFramePortrait or TargetFrame
    local isPortrait = anchor ~= TargetFrame
    local lvl = TargetFrame:GetFrameLevel() or 1
    local size = tonumber(Opt("badgeSize")) or 27
    local ox = tonumber(Opt("targetOffsetX"))
    if ox == nil then ox = isPortrait and 5 or -6 end
    local oy = tonumber(Opt("targetOffsetY"))
    if oy == nil then oy = isPortrait and 6 or -3 end
    pcall(
        SetBadge,
        TargetFrame,
        size,
        key ~= nil and LP.NoteCount("unit", key) > 0,
        anchor,
        "TOPRIGHT",
        "TOPRIGHT",
        ox,
        oy,
        lvl
    )
end

local function UpdateBagFrame(frame)
    if not (frame and frame.EnumerateValidItems and frame:IsShown()) then return end
    for _, button in frame:EnumerateValidItems() do
        local link
        if C_Container and C_Container.GetContainerItemLink and button.GetBagID then
            link = C_Container.GetContainerItemLink(button:GetBagID(), button:GetID())
        end
        local key = link and LP.ItemKey(link)
        SetBadge(button, 16, key ~= nil and key ~= false and LP.NoteCount("item", key) > 0, button, "TOPLEFT", "TOPLEFT", 2, -2)
    end
end

local bagFrames
local function UpdateAllBags()
    if not bagFrames then
        bagFrames = {}
        for i = 1, 13 do bagFrames[#bagFrames + 1] = _G["ContainerFrame" .. i] end
        bagFrames[#bagFrames + 1] = _G.ContainerFrameCombinedBags
    end
    for _, f in ipairs(bagFrames) do pcall(UpdateBagFrame, f) end
end

function LP.UpdateBadges()
    if C_NamePlate and C_NamePlate.GetNamePlates then
        for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
            local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
            if unit then UpdatePlate(unit) end
        end
    end
    UpdateTargetBadge()
    UpdateAllBags()
end
LP.On("Refresh", LP.UpdateBadges)
LP.On("SettingsChanged", LP.UpdateBadges)

function LP.BadgeEvent(event, arg1)
    if event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
        if event == "NAME_PLATE_UNIT_ADDED" then UpdatePlate(arg1) end
    elseif event == "PLAYER_TARGET_CHANGED" then
        UpdateTargetBadge()
    elseif event == "BAG_UPDATE_DELAYED" then
        UpdateAllBags()
    end
end

local function HookBags()
    if _G.ContainerFrame_Update then hooksecurefunc("ContainerFrame_Update", function(frame) pcall(UpdateBagFrame, frame) end) end
    local list = {}
    for i = 1, 13 do list[#list + 1] = _G["ContainerFrame" .. i] end
    list[#list + 1] = _G.ContainerFrameCombinedBags
    for _, f in ipairs(list) do
        if f and f.HookScript then f:HookScript("OnShow", function(self) pcall(UpdateBagFrame, self) end) end
    end
end

---------------------------------------------------------------------------
-- Click shortcuts and the unit menu
---------------------------------------------------------------------------
local function HookShortcuts()
    -- Modified click on the minimap
    Minimap:HookScript("OnMouseUp", function(_, button)
        if button == "LeftButton" and ModDown("minimapMod") then LP.NoteAtMinimapClick() end
    end)

    -- Modified click on an item in a bag
    if type(HandleModifiedItemClick) == "function" then
        hooksecurefunc("HandleModifiedItemClick", function(link)
            if link and not IsSecret(link) and ModDown("itemMod") and tostring(link):find("item:", 1, true) then LP.NoteForItem(link) end
        end)
    end

    -- Modified click on an item link in chat
    if type(SetItemRef) == "function" then
        hooksecurefunc("SetItemRef", function(link)
            if type(link) == "string" and not IsSecret(link) and ModDown("itemMod") and link:match("^item:") then
                local _, itemLink = ItemRefTooltip:GetItem()
                if itemLink then LP.NoteForItem(itemLink) end
            end
        end)
    end
end

-- "Add LilyPad note" in right-click unit menus
local MENU_TAGS = {
    "MENU_UNIT_SELF", "MENU_UNIT_PLAYER", "MENU_UNIT_TARGET", "MENU_UNIT_FOCUS", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER",
    "MENU_UNIT_RAID", "MENU_UNIT_ENEMY_PLAYER", "MENU_UNIT_FRIEND", "MENU_UNIT_GUILD", "MENU_UNIT_PET", "MENU_UNIT_OTHERPET",
    "MENU_UNIT_COMMUNITIES_GUILD_MEMBER", "MENU_UNIT_COMMUNITIES_MEMBER", "MENU_UNIT_BN_FRIEND", "MENU_UNIT_NPC",
}
local function OnUnitMenu(_, root, ctx)
    if not ctx then return end
    local unit, name = ctx.unit, ctx.name
    if not (unit or name) then return end
    root:CreateDivider()
    root:CreateButton("Add LilyPad note", function() LP.NoteForUnit(unit, name) end)
end

local function HookUnitMenu()
    if not (Menu and Menu.ModifyMenu) then return end
    for _, tag in ipairs(MENU_TAGS) do pcall(Menu.ModifyMenu, tag, OnUnitMenu) end
end

function LP.HookAll()
    HookTooltips()
    HookShortcuts()
    HookUnitMenu()
    HookBags()
end