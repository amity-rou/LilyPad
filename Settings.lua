--[[
  LilyPad settings: a single scrolling page, grouped by what you're trying to do.
]]
local ADDON, LP = ...
local UI = LP.UI
local C = UI.C
local Opt, SetOpt, Print = LP.Opt, LP.SetOpt, LP.Print

local config
local controls = {}

---------------------------------------------------------------------------
-- Key bindings: click, press a key; right-click clears; asks before taking a key that's already used
---------------------------------------------------------------------------
local BIND_ACTIONS = {
    { "LILYPAD_TOGGLE", "Open LilyPad" },
    { "LILYPAD_NEW",    "New note" },
    { "LILYPAD_UNIT",   "Note mouseover / target" },
    { "LILYPAD_ITEM",   "Note hovered item" },
    { "LILYPAD_HERE",   "Note at my location" },
}
local MODIFIER_KEYS = {
    LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true, LMETA = true, RMETA = true,
}
local MOUSE_KEYS = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

local function BindingText(action)
    local k = GetBindingKey(action)
    if not k then return "|cff9fb8a8Not bound|r" end
    local ok, text = pcall(GetBindingText, k)
    return ok and text or k
end
local function SaveBinds() SaveBindings(GetCurrentBindingSet and GetCurrentBindingSet() or 1) end

local pendingBind
StaticPopupDialogs["LILYPAD_REBIND"] = {
    text = "%s is already bound to \"%s\".\n\nReplace it with the LilyPad action?",
    button1 = YES, button2 = NO, timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function() if pendingBind then pendingBind(); pendingBind = nil end end,
    OnCancel = function() pendingBind = nil end,
}

local function ApplyBinding(action, key, onDone)
    local function commit()
        for _, k in ipairs({ GetBindingKey(action) }) do SetBinding(k) end
        SetBinding(key, action)
        SaveBinds()
        if onDone then onDone() end
    end
    local old = GetBindingAction(key)
    if old and old ~= "" and old ~= action and not old:find("^LILYPAD") then
        pendingBind = commit
        StaticPopup_Show("LILYPAD_REBIND", key, _G["BINDING_NAME_" .. old] or old)
        return
    end
    commit()
end

local function ClearBinding(action)
    for _, k in ipairs({ GetBindingKey(action) }) do SetBinding(k) end
    SaveBinds()
end

local function BindButton(parent, action)
    local b = UI.Button(parent, "", 190, 26, nil, "ghost")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.listening = false
    local function Stop()
        b.listening = false
        b:EnableKeyboard(false)
        b:SetText(BindingText(action))
    end
    b.Update = Stop
    local function Capture(key)
        if InCombatLockdown() then Print("Can't change key bindings in combat."); Stop(); return end
        local prefix = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "")
        ApplyBinding(action, prefix .. key, Stop)
        Stop()
    end
    b:SetScript("OnClick", function(self, button)
        if self.listening then
            Stop()
        elseif button == "RightButton" then
            if InCombatLockdown() then Print("Can't change key bindings in combat."); return end
            ClearBinding(action); Stop()
        else
            self.listening = true
            self:SetText("|cffffd878Press a key...|r")
            self:EnableKeyboard(true)
            if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end
        end
    end)
    b:SetScript("OnKeyDown", function(self, key)
        if not self.listening or MODIFIER_KEYS[key] then return end
        if key == "ESCAPE" then Stop() else Capture(key) end
    end)
    b:SetScript("OnMouseDown", function(self, button)
        if self.listening and MOUSE_KEYS[button] then Capture(MOUSE_KEYS[button]) end
    end)
    b:SetScript("OnHide", Stop)
    UI.Tip(b, "Click, then press a key", "Right-click to clear. Esc cancels.")
    return b
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
local function Changed(key)
    LP.Fire("SettingsChanged", key)
    LP.Refresh()
end

local function Build()
    local f = UI.Window("LilyPadConfig", 470, 620, "LilyPad", "Settings")
    config = f
    local scroll, content = UI.Scroll(f)
    scroll:SetPoint("TOPLEFT", 14, -54)
    scroll:SetPoint("BOTTOMRIGHT", -24, 54)

    local y = -4
    local function Section(text)
        y = y - 8
        local s = UI.Section(content, text)
        s:SetPoint("TOPLEFT", content, "TOPLEFT", 2, y)
        s:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, y)
        y = y - 28
    end
    local function Label(text)
        local fs = UI.Text(content, "GameFontHighlightSmall", C.cream)
        fs:SetPoint("TOPLEFT", content, "TOPLEFT", 6, y - 6)
        fs:SetText(text)
        return fs
    end
    local function Check(text, key)
        local c = UI.Check(content, text, function() return Opt(key) end, function(v) SetOpt(key, v); Changed(key) end)
        c:SetPoint("TOPLEFT", content, "TOPLEFT", 6, y)
        c:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, y)
        controls[#controls + 1] = c
        y = y - 28
    end
    local function Slider(text, key, minV, maxV, step, fmt)
        Label(text)
        local s = UI.Slider(content, minV, maxV, step, fmt, function(v) SetOpt(key, v); Changed(key) end)
        s:SetPoint("TOPRIGHT", content, "TOPRIGHT", -52, y - 4)
        s:SetWidth(170)
        s.Update = function(self) self:SetValue(Opt(key)) end
        controls[#controls + 1] = s
        y = y - 32
    end
    local function Mod(text, key)
        Label(text)
        local choices = LP.MOD_CHOICES
        local b = UI.Button(content, "", 190, 24, nil, "ghost")
        b:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, y - 2)
        b.Update = function(self) self:SetText(LP.MOD_LABEL[Opt(key)] or "?") end
        b:SetScript("OnClick", function(self)
            local idx = 1
            for i, m in ipairs(choices) do if m == Opt(key) then idx = i; break end end
            SetOpt(key, choices[(idx % #choices) + 1])
            self:Update()
        end)
        controls[#controls + 1] = b
        y = y - 32
    end

    Section("Notes")
    Check("Show notes in tooltips", "tooltips")
    Slider("Notes shown per tooltip", "tooltipLines", 1, 10, 1, "%d")
    Check("Tell me in chat when someone adds or edits a note", "notify")
    Check("Play a sound for new notes and alerts", "sound")
    Check("Greet me when I log in", "loginMessage")

    Section("Map and shortcuts")
    Check("Show note pins on the world map", "mapPins")
    Slider("Pin size", "pinSize", 20, 64, 2, "%d")
    Mod("Add a note: click the world map", "mapMod")
    Mod("Add a note: click the minimap", "minimapMod")
    Mod("Add a note: click an item", "itemMod")

    Section("Alerts")
    Check("Show alerts (off by default)", "toasts")
    Check("When I walk near a pin", "toastPins")
    Check("When I meet a noted NPC or player", "toastNPCs")
    Check("When I loot or see a noted item", "toastItems")
    Slider("Pin distance (yards)", "toastRadius", 10, 100, 5, "%d")
    Slider("Alert stays for (seconds)", "toastSeconds", 3, 15, 1, "%d")
    local test = UI.Button(content, "Preview an alert", 150, 26, function() LP.TestToast() end, "ghost")
    test:SetPoint("TOPLEFT", content, "TOPLEFT", 6, y)
    y = y - 36

    Section("Icons")
    Check("Show lily pad badges on nameplates, target frame and bags", "badges")
    Slider("Badge size", "badgeSize", 14, 32, 1, "%d")
    Slider("Nameplate X offset", "plateOffsetX", -60, 80, 1, "%d")
    Slider("Nameplate Y offset", "plateOffsetY", -40, 40, 1, "%d")
    Slider("Target X offset", "targetOffsetX", -60, 60, 1, "%d")
    Slider("Target Y offset", "targetOffsetY", -60, 60, 1, "%d")
    Check("Show the minimap button", "minimapButton")

    Section("Key bindings")
    for _, a in ipairs(BIND_ACTIONS) do
        Label(a[2])
        local b = BindButton(content, a[1])
        b:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, y - 2)
        controls[#controls + 1] = b
        y = y - 32
    end
    content:SetHeight(math.abs(y) + 10)

    local reset = UI.Button(f, "Reset to defaults", 140, 28, function()
        LilyPadDB.settings = nil
        for _, c in ipairs(controls) do c:Update() end
        LP.Fire("SettingsChanged")
        LP.Refresh()
        Print("Settings reset.")
    end, "ghost")
    reset:SetPoint("BOTTOMLEFT", 14, 14)
    f.replay = UI.Button(f, "Replay the tour", 130, 28, function() f:Hide(); LP.StartTour() end, "ghost")
    f.replay:SetPoint("LEFT", reset, "RIGHT", 8, 0)
    local done = UI.Button(f, "Done", 100, 28, function() f:Hide() end, "primary")
    done:SetPoint("BOTTOMRIGHT", -14, 14)

    f:SetScript("OnShow", function() for _, c in ipairs(controls) do c:Update() end end)
end

function LP.OpenConfig()
    if not config then Build() end
    if config:IsShown() then config:Hide() else config:Show() end
end

function LP.ShowConfig()
    if not config then Build() end
    config:Show()
end

function LP.GetConfigWindow()
    if not config then Build() end
    return config
end