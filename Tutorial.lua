--[[
  LilyPad tour: a short, skippable walkthrough that opens each window in turn, highlights what it's
  talking about, and lets you flip the major options on the spot. Starts once on first login;
  replay it any time from Settings or with /lp tour.
]]
local ADDON, LP = ...
local UI = LP.UI
local C = UI.C
local Opt, SetOpt, Print = LP.Opt, LP.SetOpt, LP.Print

local card, glow
local current = 0
LP.tourActive = false

local function Changed(key)
    LP.Fire("SettingsChanged", key)
    LP.Refresh()
end
local function CheckOf(label, key) return { check = label, key = key } end

-- Each step: title, text, uses = which window should be open ("browser" | "compose" | "config" | nil),
-- target() = what to highlight (one frame, or two to span between), around() = what the card should sit beside
local STEPS = {
    { title = "Welcome to LilyPad", art = true, first = true,
      text = "LilyPad lets your guild share notes about places, NPCs, players, items and anything else, and shows them right where you need them.\n\nThis tour takes about a minute. You can skip it now and replay it any time from Settings." },

    { title = "Your notes window", uses = "browser",
      target = function() return LP.browser end,
      text = "This is where every note lives. Open it any time with /lp or the minimap button." },

    { title = "Search and filters", uses = "browser",
      target = function() return LP.browser.search, LP.browser.pills.general end,
      around = function() return LP.browser end,
      text = "Search across titles, text and authors, then narrow the list: Places, People, Items, General, or just your own notes." },

    { title = "Reading notes", uses = "browser",
      target = function() return LP.browser.listBox end,
      around = function() return LP.browser end,
      text = "Each row is one note. Click it to read the whole thing below. Your own notes can be edited or deleted, and officers can delete any note." },

    { title = "The detail pane", uses = "browser",
      target = function() return LP.browser.detail end,
      around = function() return LP.browser end,
      text = "The full text, who wrote it and when. Edit, Delete and Show on map appear here when they apply." },

    { title = "Quick notes", uses = "browser",
      target = function() return LP.browser.quick end,
      around = function() return LP.browser end,
      text = "The fastest way to share something: type here and press Enter. It's about your target if you have one, otherwise it's a general note. Click the button on the left to switch." },

    { title = "New note", uses = "browser",
      target = function() return LP.browser.new end,
      around = function() return LP.browser end,
      text = "For anything more detailed, press + New note. LilyPad picks the type from what you're doing." },

    { title = "Choose what it's about", uses = "compose",
      target = function() return LP.compose.pills.pin, LP.compose.pills.general end,
      around = function() return LP.compose end,
      text = "Place drops a pin on the map. NPC / Player attaches to your target. Item attaches to an item you shift-click in. General is for the whole guild." },

    { title = "Write and share", uses = "compose",
      target = function() return LP.compose.text end,
      around = function() return LP.compose end,
      text = "Notes can be up to 400 characters; longer ones are sent in several parts automatically. Press Enter to share and Esc to close." },

    { title = "Pins and shortcuts", uses = nil,
      target = function() local b = _G.LilyPadMinimapButton; return b and b:IsShown() and b or nil end,
      text = "Ctrl+click the world map or the minimap to drop a pin. Alt+click an item to note it. Pins you place bloom as lotus flowers. All shortcuts can be changed in Settings.",
      extras = { CheckOf("Show the minimap button", "minimapButton"), CheckOf("Show note pins on the world map", "mapPins") } },

    { title = "Tooltips and badges", uses = nil,
      text = "Notes appear in tooltips for NPCs, players and items, and a small lily pad badge marks anything that has a note.",
      extras = { CheckOf("Show notes in tooltips", "tooltips"), CheckOf("Show lily pad badges", "badges") } },

    { title = "Alerts", uses = nil,
      text = "LilyPad can slide a small card in when you walk near a pin, meet a noted NPC or player, or loot a noted item. Alerts are off by default, so turn them on if you'd like them.",
      extras = { CheckOf("Show alerts", "toasts"), { button = "Preview an alert", onClick = function() LP.TestToast() end } } },

    { title = "Chat and sound", uses = nil,
      text = "LilyPad can tell you in chat when someone adds or edits a note, and play a small sound.",
      extras = { CheckOf("Tell me in chat about new and edited notes", "notify"), CheckOf("Play sounds", "sound"), CheckOf("Greet me when I log in", "loginMessage") } },

    { title = "Settings", uses = "config",
      target = function() return LP.GetConfigWindow().replay end,
      around = function() return LP.GetConfigWindow() end,
      text = "Every option lives here, grouped by what you're trying to do, including key bindings. You can replay this tour from the button we're pointing at." },

    { title = "You're all set", art = true, last = true,
      text = "That's LilyPad. Type /lp to open your notes, /lp new to write one, and /lp help for every command. Have fun!" },
}

---------------------------------------------------------------------------
-- Building the card
---------------------------------------------------------------------------
local CARD_W = 400

local function Build()
    glow = CreateFrame("Frame", "LilyPadTourGlow", UIParent, "BackdropTemplate")
    glow:SetFrameStrata("TOOLTIP")
    glow:SetFrameLevel(90)
    glow:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 3 })
    glow:SetBackdropBorderColor(C.lotus[1], C.lotus[2], C.lotus[3], 1)
    glow:EnableMouse(false)
    glow:Hide()
    glow:SetScript("OnUpdate", function(self)
        self:SetAlpha(0.55 + 0.45 * math.sin(GetTime() * 4))
    end)

    local f = UI.Box(UIParent, C.pond, C.lily)
    f:SetSize(CARD_W, 240)
    f:SetFrameStrata("TOOLTIP")
    f:SetFrameLevel(100)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    card = f
    _G.LilyPadTour = f
    tinsert(UISpecialFrames, "LilyPadTour")   -- Esc skips the tour

    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetPoint("TOPLEFT", 1, -1)
    f.accent:SetPoint("TOPRIGHT", -1, -1)
    f.accent:SetHeight(3)
    f.accent:SetColorTexture(C.lotus[1], C.lotus[2], C.lotus[3], 1)

    f.logo = f:CreateTexture(nil, "OVERLAY")
    f.logo:SetSize(24, 24)
    f.logo:SetPoint("TOPLEFT", 14, -14)
    f.logo:SetTexture(LP.Tex("logo"))
    f.title = f:CreateFontString(nil, "OVERLAY")
    f.title:SetFontObject(UI.FontHeading)
    f.title:SetPoint("LEFT", f.logo, "RIGHT", 8, 0)
    f.title:SetTextColor(C.lily[1], C.lily[2], C.lily[3])
    f.counter = UI.Text(f, "GameFontDisableSmall", C.mist)
    f.counter:SetPoint("TOPRIGHT", -14, -20)

    f.spacer = CreateFrame("Frame", nil, f)
    f.spacer:SetPoint("TOPLEFT", 14, -46)
    f.spacer:SetPoint("TOPRIGHT", -14, -46)
    f.spacer:SetHeight(1)
    f.art = f.spacer:CreateTexture(nil, "ARTWORK")
    f.art:SetSize(112, 112)
    f.art:SetPoint("TOP", 0, 0)
    f.art:SetTexture(LP.Tex("pads_big"))

    f.body = UI.Text(f, "GameFontHighlight", C.cream)
    f.body:SetPoint("TOPLEFT", f.spacer, "BOTTOMLEFT", 0, -6)
    f.body:SetWidth(CARD_W - 28)
    f.body:SetJustifyH("LEFT")
    f.body:SetJustifyV("TOP")
    f.body:SetSpacing(2)

    f.checks, f.buttons = {}, {}

    f.skip = UI.Button(f, "Skip tour", 84, 28, function() LP.EndTour(false) end, "ghost")
    f.skip:SetPoint("BOTTOMLEFT", 14, 14)
    f.back = UI.Button(f, "Back", 70, 28, function() LP.TourGo(current - 1) end, "ghost")
    f.back:SetPoint("LEFT", f.skip, "RIGHT", 8, 0)
    f.next = UI.Button(f, "Next", 120, 28, function() LP.TourGo(current + 1) end, "primary")
    f.next:SetPoint("BOTTOMRIGHT", -14, 14)

    f:SetScript("OnHide", function()
        if LP.tourActive then LP.EndTour(false) end
    end)
end

---------------------------------------------------------------------------
-- Placement
---------------------------------------------------------------------------
local function Bounds(a, b)
    local l, r, t, bt = a:GetLeft(), a:GetRight(), a:GetTop(), a:GetBottom()
    if not (l and r and t and bt) then return end
    if b then
        local l2, r2, t2, b2 = b:GetLeft(), b:GetRight(), b:GetTop(), b:GetBottom()
        if l2 and r2 and t2 and b2 then
            l, r, t, bt = math.min(l, l2), math.max(r, r2), math.max(t, t2), math.min(bt, b2)
        end
    end
    return l, r, t, bt
end

local function PlaceCard(around)
    card:ClearAllPoints()
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    local l, r, t, b
    if around then l, r, t, b = Bounds(around) end
    if not l then
        card:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
        return
    end
    local cw, ch = card:GetWidth(), card:GetHeight()
    if (t - b) > sh * 0.35 or (r - l) > sw * 0.4 then
        -- big thing (a whole window): sit beside it
        if r + 14 + cw <= sw then
            card:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", r + 14, t)
        elseif l - 14 - cw >= 0 then
            card:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", l - 14, t)
        else
            card:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
        end
    elseif (t + b) / 2 > sh / 2 then
        card:SetPoint("TOP", UIParent, "BOTTOMLEFT", (l + r) / 2, b - 16)     -- target is high up: card goes below
    else
        card:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", (l + r) / 2, t + 16)  -- target is low: card goes above
    end
end

---------------------------------------------------------------------------
-- Windows: exactly the one the current step talks about is open
---------------------------------------------------------------------------
local function ShowOnly(which)
    local compose, config = LP.compose, LP.GetConfigWindow and LP.GetConfigWindow()
    if which ~= "browser" and LP.browser and LP.browser:IsShown() then LP.browser:Hide() end
    if which ~= "compose" and compose and compose:IsShown() then compose:Hide() end
    if which ~= "config" and config and config:IsShown() then config:Hide() end
    if which == "browser" then
        LP.OpenBrowser()
    elseif which == "compose" then
        if not (LP.compose and LP.compose:IsShown()) then LP.OpenCompose({ type = "general" }) end
    elseif which == "config" then
        LP.ShowConfig()
    end
end

---------------------------------------------------------------------------
-- Extras: option toggles and buttons inside the card
---------------------------------------------------------------------------
local function BuildExtras(step)
    for _, c in ipairs(card.checks) do c:Hide() end
    for _, b in ipairs(card.buttons) do b:Hide() end
    local rows, ci, bi = 0, 0, 0
    local anchor, gap = card.body, -10
    for _, ex in ipairs(step.extras or {}) do
        local w
        if ex.check then
            ci = ci + 1
            w = card.checks[ci]
            if not w then
                local c
                c = UI.Check(card, "", function() return Opt(c.key) end, function(v) SetOpt(c.key, v); Changed(c.key) end)
                card.checks[ci] = c
                w = c
            end
            w.key = ex.key
            w.label:SetText(ex.check)
            w:SetPoint("RIGHT", card, "RIGHT", -14, 0)
            w:Update()
            rows = rows + 1
        elseif ex.button then
            bi = bi + 1
            w = card.buttons[bi]
            if not w then
                w = UI.Button(card, "", 150, 26, nil, "ghost")
                card.buttons[bi] = w
            end
            w:SetText(ex.button)
            w:SetScript("OnClick", ex.onClick)
            rows = rows + 1.2
        end
        if w then
            w:ClearAllPoints()
            w:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, gap)
            if ex.check then w:SetPoint("RIGHT", card, "RIGHT", -14, 0) end
            w:Show()
            anchor, gap = w, -4
        end
    end
    return rows
end

---------------------------------------------------------------------------
-- Moving through the steps
---------------------------------------------------------------------------
function LP.TourGo(n)
    if n < 1 then n = 1 end
    if n > #STEPS then LP.EndTour(true); return end
    current = n
    local step = STEPS[n]

    ShowOnly(step.uses)

    card.title:SetText(step.title)
    card.counter:SetText(("%d / %d"):format(n, #STEPS))
    card.art:SetShown(step.art and true or false)
    card.spacer:SetHeight(step.art and 116 or 1)
    card.body:SetText(step.text)
    local extraRows = BuildExtras(step)

    card.back:SetOn(n > 1)
    card.back:SetShown(not step.first)
    card.skip:SetShown(not step.last)
    card.next:SetText(step.first and "Start the tour" or (step.last and "Finish" or "Next"))
    card:SetHeight(46 + (step.art and 116 or 1) + 6 + (card.body:GetStringHeight() or 60) + 10 + extraRows * 30 + 58)

    local ta, tb
    if step.target then ta, tb = step.target() end
    PlaceCard(step.around and step.around() or ta)
    card:Show()
    card:Raise()

    if ta and ta:IsVisible() then
        glow:ClearAllPoints()
        glow:SetPoint("TOPLEFT", ta, "TOPLEFT", -5, 5)
        glow:SetPoint("BOTTOMRIGHT", tb or ta, "BOTTOMRIGHT", 5, -5)
        glow:Show()
    else
        glow:Hide()
    end
end

function LP.StartTour()
    if not card then Build() end
    LP.tourActive = true
    LP.TourGo(1)
end

function LP.EndTour(completed)
    local wasActive = LP.tourActive
    LP.tourActive = false
    if card then card:Hide() end
    if glow then glow:Hide() end
    ShowOnly(nil)
    if type(LilyPadDB) == "table" then LilyPadDB.tourDone = true end
    if wasActive then
        Print(completed and "Tour finished. Replay it any time with |cffffffff/lp tour|r or from Settings."
            or "Tour skipped. Replay it any time with |cffffffff/lp tour|r or from Settings.")
    end
end

-- First login: offer the tour once, when nothing else is going on
function LP.MaybeStartTour()
    if type(LilyPadDB) ~= "table" or LilyPadDB.tourDone or LP.tourActive then return end
    if InCombatLockdown() then C_Timer.After(10, LP.MaybeStartTour); return end
    LP.StartTour()
end
