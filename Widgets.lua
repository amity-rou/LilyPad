--[[
  LilyPad design kit: one pond-green flat style used by every window.
]]
local ADDON, LP = ...
local UI = {}
LP.UI = UI

---------------------------------------------------------------------------
-- Palette
---------------------------------------------------------------------------
local C = {
    pond    = { 0.04, 0.11, 0.11, 0.97 },   -- window background
    water   = { 0.07, 0.17, 0.16, 1.00 },   -- panels and rows
    waterHi = { 0.11, 0.24, 0.21, 1.00 },   -- hovered rows
    reed    = { 0.24, 0.45, 0.32, 1.00 },   -- borders
    lily    = { 0.47, 0.82, 0.38 },         -- primary green
    lilyDim = { 0.22, 0.46, 0.24 },
    lotus   = { 0.96, 0.58, 0.72 },         -- accent pink
    gold    = { 1.00, 0.85, 0.40 },
    cream   = { 0.96, 0.94, 0.84 },         -- main text
    mist    = { 0.62, 0.74, 0.67 },         -- secondary text
    danger  = { 0.88, 0.36, 0.36 },
}
UI.C = C

local FLAT = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
}
local FILL = { bgFile = "Interface\\Buttons\\WHITE8X8" }
UI.FLAT, UI.FILL = FLAT, FILL

function UI.Color(c, a) return c[1], c[2], c[3], a or c[4] or 1 end

-- Hex colour code ("|cffrrggbb") for inline text
function UI.Hex(c)
    return ("|cff%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

---------------------------------------------------------------------------
-- Fonts: Poppins for headings (bundled, OFL). Notes themselves always use the game's own fonts so
-- every language renders correctly.
---------------------------------------------------------------------------
local function MakeFont(name, file, size, fallback)
    local f = CreateFont(name)
    local ok = f:SetFont("Interface\\AddOns\\LilyPad\\Fonts\\" .. file, size, "")
    if not ok and fallback then f:CopyFontObject(fallback) end
    f:SetTextColor(C.cream[1], C.cream[2], C.cream[3])
    return f
end
UI.FontTitle   = MakeFont("LilyPadFontTitle", "Poppins-Bold.ttf", 17, GameFontNormalLarge)
UI.FontHeading = MakeFont("LilyPadFontHeading", "Poppins-Medium.ttf", 12, GameFontNormal)

---------------------------------------------------------------------------
-- Basics
---------------------------------------------------------------------------
function UI.Box(parent, bg, border)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetBackdrop(FLAT)
    f:SetBackdropColor(UI.Color(bg))
    f:SetBackdropBorderColor(UI.Color(border or C.reed))
    return f
end

function UI.Text(parent, fontObject, color, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY", fontObject or "GameFontHighlightSmall")
    local col = color or C.cream
    fs:SetTextColor(col[1], col[2], col[3])
    return fs
end

-- Hover tooltip for any frame
function UI.Tip(frame, title, text)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(title, C.cream[1], C.cream[2], C.cream[3])
        if text then GameTooltip:AddLine(text, C.mist[1], C.mist[2], C.mist[3], true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- Buttons: "primary" (green), "ghost" (outline) and "danger"
---------------------------------------------------------------------------
function UI.Button(parent, text, w, h, onClick, style)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w, h)
    b:SetBackdrop(FLAT)
    b.style = style or "ghost"
    b.label = UI.Text(b, "GameFontHighlightSmall")
    b.label:SetPoint("CENTER", 0, 0)
    b.label:SetText(text or "")
    b.enabled, b.hover, b.active = true, false, false

    function b:Style()
        local bg, border, txt
        if not self.enabled then
            bg, border, txt = { 0.08, 0.13, 0.12, 0.8 }, { 0.16, 0.24, 0.2, 1 }, { 0.42, 0.5, 0.46 }
        elseif self.style == "primary" then
            bg = self.hover and { 0.40, 0.72, 0.32, 1 } or { 0.30, 0.60, 0.26, 1 }
            border, txt = C.lily, { 0.98, 1, 0.94 }
        elseif self.style == "danger" then
            bg = self.hover and { 0.42, 0.14, 0.14, 1 } or { 0.20, 0.09, 0.09, 1 }
            border, txt = C.danger, { 1, 0.86, 0.84 }
        else
            bg = (self.active and { 0.20, 0.38, 0.26, 1 }) or (self.hover and C.waterHi) or C.water
            border = (self.active and C.lily) or (self.hover and C.lily) or C.reed
            txt = C.cream
        end
        self:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
        self:SetBackdropBorderColor(border[1], border[2], border[3], 1)
        self.label:SetTextColor(txt[1], txt[2], txt[3])
    end
    function b:SetOn(on) self.enabled = on and true or false; self:EnableMouse(self.enabled); self:Style() end
    function b:SetActive(on) self.active = on and true or false; self:Style() end
    function b:SetText(t) self.label:SetText(t) end

    b:SetScript("OnEnter", function(self) self.hover = true; self:Style() end)
    b:SetScript("OnLeave", function(self) self.hover = false; self:Style() end)
    b:SetScript("OnHide", function(self) self.hover = false end)
    if onClick then b:SetScript("OnClick", onClick) end
    b:Style()
    return b
end

-- A small icon-only button (glyph texture tinted by state)
function UI.IconButton(parent, texture, size, onClick, tint)
    local b = UI.Button(parent, "", size, size, onClick, "ghost")
    b.icon = b:CreateTexture(nil, "OVERLAY")
    b.icon:SetPoint("CENTER")
    b.icon:SetSize(size - 8, size - 8)
    b.icon:SetTexture(texture)
    local col = tint or C.cream
    b.icon:SetVertexColor(col[1], col[2], col[3])
    return b
end

---------------------------------------------------------------------------
-- Pills: toggle chips for filters and note types
---------------------------------------------------------------------------
function UI.Pill(parent, text, w, h, onClick, iconTexture, iconColor)
    local p = UI.Button(parent, text, w, h, onClick, "ghost")
    if iconTexture then
        p.icon = p:CreateTexture(nil, "OVERLAY")
        p.icon:SetSize(h - 10, h - 10)
        p.icon:SetPoint("LEFT", 7, 0)
        p.icon:SetTexture(iconTexture)
        local col = iconColor or C.cream
        p.icon:SetVertexColor(col[1], col[2], col[3])
        p.label:ClearAllPoints()
        p.label:SetPoint("LEFT", p.icon, "RIGHT", 5, 0)
        p.label:SetPoint("RIGHT", -6, 0)
        p.label:SetJustifyH("LEFT")
    end
    return p
end

---------------------------------------------------------------------------
-- Check box
---------------------------------------------------------------------------
function UI.Check(parent, text, getFn, setFn)
    local c = CreateFrame("Button", nil, parent)
    c:SetHeight(24)
    c.box = UI.Box(c, { 0.03, 0.07, 0.07, 1 }, C.reed)
    c.box:SetSize(16, 16)
    c.box:SetPoint("LEFT", 0, 0)
    c.check = c.box:CreateTexture(nil, "OVERLAY")
    c.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    c.check:SetDesaturated(true)
    c.check:SetVertexColor(C.lily[1], C.lily[2], C.lily[3])
    c.check:SetPoint("CENTER", 0, 0)
    c.check:SetSize(24, 24)
    c.label = UI.Text(c, "GameFontHighlightSmall")
    c.label:SetPoint("LEFT", c.box, "RIGHT", 8, 0)
    c.label:SetPoint("RIGHT", 0, 0)
    c.label:SetJustifyH("LEFT")
    c.label:SetText(text)
    function c:Update() self.check:SetShown(getFn() and true or false) end
    c:SetScript("OnClick", function(self) setFn(not getFn()); self:Update() end)
    c:SetScript("OnEnter", function(self) self.box:SetBackdropBorderColor(UI.Color(C.lily)) end)
    c:SetScript("OnLeave", function(self) self.box:SetBackdropBorderColor(UI.Color(C.reed)) end)
    return c
end

---------------------------------------------------------------------------
-- Text inputs
---------------------------------------------------------------------------
local function StyleInput(e)
    local border = e.focused and C.lily or C.reed
    e:SetBackdropColor(0.03, 0.07, 0.07, 0.95)
    e:SetBackdropBorderColor(border[1], border[2], border[3], 1)
end

-- Single line. opts: placeholder, maxBytes, maxLetters
function UI.Input(parent, w, h, opts)
    opts = opts or {}
    local e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    e:SetSize(w, h)
    e:SetAutoFocus(false)
    e:SetFontObject("ChatFontNormal")
    e:SetTextInsets(8, 8, 0, 0)
    e:SetBackdrop(FLAT)
    if opts.maxBytes then e:SetMaxBytes(opts.maxBytes) end
    if opts.maxLetters then e:SetMaxLetters(opts.maxLetters) end
    if opts.placeholder then
        e.placeholder = UI.Text(e, "GameFontDisable", C.mist)
        e.placeholder:SetPoint("LEFT", 9, 0)
        e.placeholder:SetText(opts.placeholder)
    end
    local function UpdatePlaceholder(self)
        if self.placeholder then self.placeholder:SetShown(self:GetText() == "" and not self.focused) end
    end
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusGained", function(self) self.focused = true; StyleInput(self); UpdatePlaceholder(self) end)
    e:SetScript("OnEditFocusLost", function(self) self.focused = false; StyleInput(self); UpdatePlaceholder(self) end)
    e:SetScript("OnTextChanged", function(self, user)
        UpdatePlaceholder(self)
        if self.onChange then self.onChange(self, user) end
    end)
    StyleInput(e)
    UpdatePlaceholder(e)
    return e
end

-- Wrapped, multi-line text area inside a bordered box. Returns the box; `.edit` is the EditBox.
function UI.TextArea(parent, w, h, maxBytes)
    local box = UI.Box(parent, { 0.03, 0.07, 0.07, 0.95 }, C.reed)
    box:SetSize(w, h)
    local e = CreateFrame("EditBox", nil, box)
    e:SetMultiLine(true)
    e:SetAutoFocus(false)
    e:SetFontObject("ChatFontNormal")
    e:SetTextInsets(0, 0, 0, 0)
    e:SetPoint("TOPLEFT", 8, -7)
    e:SetPoint("BOTTOMRIGHT", -8, 7)
    if maxBytes then e:SetMaxBytes(maxBytes) end
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusGained", function() box:SetBackdropBorderColor(UI.Color(C.lily)) end)
    e:SetScript("OnEditFocusLost", function() box:SetBackdropBorderColor(UI.Color(C.reed)) end)
    e:SetScript("OnTextChanged", function(self, user) if box.onChange then box.onChange(self, user) end end)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() e:SetFocus() end)
    box.edit = e
    return box
end

---------------------------------------------------------------------------
-- Scroll area with mouse wheel and a slim draggable bar. Returns scrollFrame, content.
---------------------------------------------------------------------------
function UI.Scroll(parent)
    local sf = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(1, 1)
    sf:SetScrollChild(content)
    sf:SetScript("OnSizeChanged", function(_, w) if w and w > 0 then content:SetWidth(w) end end)

    local bar = CreateFrame("Frame", nil, parent)
    bar:SetWidth(6)
    bar:SetPoint("TOPLEFT", sf, "TOPRIGHT", 4, 0)
    bar:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 4, 0)
    bar.track = bar:CreateTexture(nil, "BACKGROUND")
    bar.track:SetAllPoints()
    bar.track:SetColorTexture(0.03, 0.08, 0.08, 0.8)
    local thumb = CreateFrame("Button", nil, bar)
    thumb:SetWidth(6)
    thumb.tex = thumb:CreateTexture(nil, "OVERLAY")
    thumb.tex:SetAllPoints()
    thumb.tex:SetColorTexture(C.lily[1], C.lily[2], C.lily[3], 0.75)
    thumb:Hide()

    local function UpdateThumb()
        local range = sf:GetVerticalScrollRange() or 0
        local trackH = bar:GetHeight()
        if range <= 0.5 or trackH <= 0 then thumb:Hide(); return end
        local viewH = sf:GetHeight()
        local thumbH = math.max(24, trackH * viewH / (viewH + range))
        thumb:SetHeight(thumbH)
        local pos = (sf:GetVerticalScroll() / range) * (trackH - thumbH)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", bar, "TOP", 0, -pos)
        thumb:Show()
    end
    sf:SetScript("OnScrollRangeChanged", UpdateThumb)
    sf:SetScript("OnVerticalScroll", UpdateThumb)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, delta)
        local range = self:GetVerticalScrollRange() or 0
        self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - delta * 40)))
    end)
    thumb:SetScript("OnMouseDown", function(self)
        local scale = self:GetEffectiveScale()
        local startCursor = select(2, GetCursorPosition()) / scale
        local startScroll = sf:GetVerticalScroll()
        self:SetScript("OnUpdate", function(s)
            local cur = select(2, GetCursorPosition()) / scale
            local range = sf:GetVerticalScrollRange() or 0
            local trackH = bar:GetHeight() - s:GetHeight()
            if trackH <= 0 then return end
            sf:SetVerticalScroll(math.max(0, math.min(range, startScroll + (startCursor - cur) / trackH * range)))
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    sf.bar = bar
    return sf, content
end

---------------------------------------------------------------------------
-- Slider (commits on mouse release so dependent redraws don't run on every tick)
---------------------------------------------------------------------------
function UI.Slider(parent, minV, maxV, step, fmt, onCommit)
    local s = CreateFrame("Slider", nil, parent, "BackdropTemplate")
    s:SetHeight(14)
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    s:SetBackdrop(FLAT)
    s:SetBackdropColor(0.03, 0.07, 0.07, 1)
    s:SetBackdropBorderColor(UI.Color(C.reed))
    s:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb = s:GetThumbTexture()
    thumb:SetSize(10, 18)
    thumb:SetColorTexture(C.lily[1], C.lily[2], C.lily[3], 1)
    s.valueText = UI.Text(s, "GameFontNormalSmall", C.lily)
    s.valueText:SetPoint("LEFT", s, "RIGHT", 8, 0)
    s:SetScript("OnValueChanged", function(self, v) self.valueText:SetText((fmt or "%d"):format(math.floor(v + 0.5))) end)
    s:SetScript("OnMouseUp", function(self) onCommit(math.floor(self:GetValue() + 0.5)) end)
    return s
end

---------------------------------------------------------------------------
-- Window: draggable, Esc closes, lily logo + title in the header
---------------------------------------------------------------------------
function UI.Window(name, w, h, title, subtitle)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(w, h)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetBackdrop(FLAT)
    f:SetBackdropColor(UI.Color(C.pond))
    f:SetBackdropBorderColor(UI.Color(C.reed))
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetToplevel(true)        -- clicking a window raises it above other LilyPad windows
    f:Hide()
    if name then tinsert(UISpecialFrames, name) end

    f.accent = f:CreateTexture(nil, "ARTWORK")
    f.accent:SetPoint("TOPLEFT", 1, -1)
    f.accent:SetPoint("TOPRIGHT", -1, -1)
    f.accent:SetHeight(3)
    f.accent:SetColorTexture(C.lily[1], C.lily[2], C.lily[3], 1)

    local drag = CreateFrame("Frame", nil, f)
    drag:SetPoint("TOPLEFT")
    drag:SetPoint("TOPRIGHT", -36, 0)
    drag:SetHeight(46)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() f:StartMoving() end)
    drag:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    f.drag = drag

    f.logo = f:CreateTexture(nil, "OVERLAY")
    f.logo:SetSize(26, 26)
    f.logo:SetPoint("TOPLEFT", 12, -10)
    f.logo:SetTexture(LP.Tex("logo"))
    f.title = f:CreateFontString(nil, "OVERLAY")
    f.title:SetFontObject(UI.FontTitle)
    f.title:SetPoint("LEFT", f.logo, "RIGHT", 8, 1)
    f.title:SetText(title)
    f.subtitle = UI.Text(f, "GameFontDisableSmall", C.mist)
    f.subtitle:SetPoint("LEFT", f.title, "RIGHT", 10, -1)
    f.subtitle:SetText(subtitle or "")

    f.close = UI.Button(f, "x", 22, 22, function() f:Hide() end, "ghost")
    f.close:SetPoint("TOPRIGHT", -8, -9)
    f.close:SetFrameLevel(f:GetFrameLevel() + 10)

    -- Header buttons must sit above the drag strip or the strip swallows their clicks
    function f:Lift(...)
        for _, w in ipairs({ ... }) do w:SetFrameLevel(self:GetFrameLevel() + 10) end
    end
    return f
end

-- A small heading with a lily pad bullet, used to group settings
function UI.Section(parent, text)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetHeight(22)
    holder.icon = holder:CreateTexture(nil, "OVERLAY")
    holder.icon:SetSize(16, 16)
    holder.icon:SetPoint("LEFT", 0, 0)
    holder.icon:SetTexture(LP.Tex("lilypad"))
    holder.label = holder:CreateFontString(nil, "OVERLAY")
    holder.label:SetFontObject(UI.FontHeading)
    holder.label:SetPoint("LEFT", holder.icon, "RIGHT", 6, 0)
    holder.label:SetTextColor(C.lily[1], C.lily[2], C.lily[3])
    holder.label:SetText(text)
    return holder
end

-- "5 minutes ago", "3 days ago", or a date for older notes
function UI.RelativeDate(t)
    local d = time() - (t or 0)
    if d < 60 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. "m ago" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    if d < 7 * 86400 then return math.floor(d / 86400) .. "d ago" end
    return date("%b %d, %Y", t)
end
