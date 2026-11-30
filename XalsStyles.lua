-- XalsStyles.lua
-- Xal's addon family - the three styles a player can pick from:
--   bubble   the raised rounded look from Xals3D.lua (the default, unchanged)
--   stone    diamond corners, stone dividers, notched buttons, square sockets
--   scroll   scroll corners, diamond dividers, studded buttons, diamond sockets
-- A style is the SHAPE of things; the skin (XalsSkins.lua) is still the color.
--
-- MASTER COPY: D:\WoW_Addons\Dev\Assets\Skins\XalsStyles.lua  (art: Assets\Skins\Styles\)
-- A WoW addon can't read another addon's files, so every addon ships its OWN copy of
-- this file and of the art in Textures\Styles\. Edit the master, then copy it into each
-- addon - never edit an addon's copy on its own.
--
-- To use it: list XalsStyles.lua in the .toc right after Xals3D.lua, and call
-- Brand.ApplyStyle(db.style) at login, before any window is built. A widget keeps the
-- style it was built in, so changing style means rebuilding the windows (the same way
-- a skin change does).
--
-- It takes over these Brand functions, and hands them back to Xals3D for bubble:
--   Rim, VBar, DrawBorder, DrawDivider, DrawHeaderDivider, MakeButton, MakeSwitch,
--   MakeCheckbox, MakeSlider, MakeDropdown
-- and adds:
--   ApplyStyle(key), IsStyled(), StyleLayout(), STYLE_ORDER, STYLE_LABELS
--   MakeStylePicker(parent, onPick)                 the Bubble / Stone / Scroll cards
--   MakeSkinTile(parent, palette, label, picked)    nil in bubble: keep the addon's own tile
--   MakeStepper(parent)                             nil in bubble: number box with side arrows
--   MakeSwatch(parent)                              nil in bubble: color square in a setting
--   StyleScrollbar(track, slider)                   does nothing in bubble
local addonName, addonTable = ...
local Brand = addonTable.BrandStyle
if not Brand or not Brand.Rim then return end -- needs Xals3D.lua loaded first

local PATH = "Interface\\AddOns\\" .. addonName .. "\\Textures\\Styles\\"
local FLAT = "Interface\\Buttons\\WHITE8x8"
local WHITE, BLACK = { 1, 1, 1 }, { 0, 0, 0 }

Brand.STYLE_ORDER = { "bubble", "stone", "scroll" }
Brand.STYLE_LABELS = { bubble = "Bubble", stone = "Stone", scroll = "Scroll" }
Brand.styleKey = Brand.styleKey or "bubble"

-- The art file names (without .tga) and the few sizes that differ between the two.
local ART = {
    stone = {
        frame = "StoneFrame", title = "StoneTitleBar", bar = "StoneBar", up = "StoneBarUp",
        button = "StoneButton", socketFill = "StoneSocketFill", socketRim = "StoneSocketRim",
        gem = "StoneGem", knob = "StoneKnob", swatch = "StoneSwatch", swatchSize = 32, tabInset = 14,
    },
    scroll = {
        frame = "ScrollFrame", title = "ScrollBar", bar = "ScrollBar", up = "ScrollBarUp",
        button = "ScrollButton", socketFill = "ScrollSocketFill", socketRim = "ScrollSocketRim",
        gem = "ScrollGem", knob = "ScrollKnob", swatch = "ScrollSwatch", swatchSize = 32, tabInset = 22,
    },
}

-- The widgets as Xals3D / BrandStyle made them: bubble goes straight to these.
local Bubble = {}
for _, name in ipairs({ "Rim", "VBar", "DrawBorder", "DrawDivider", "DrawHeaderDivider",
    "MakeButton", "MakeSwitch", "MakeCheckbox", "MakeSlider", "MakeDropdown" }) do
    Bubble[name] = Brand[name]
end

-- The art of the style in use, or nil for bubble.
local function Styled()
    return ART[Brand.styleKey]
end

function Brand.ApplyStyle(key)
    Brand.styleKey = ART[key] and key or "bubble"
    return Brand.styleKey
end

function Brand.IsStyled()
    return Styled() ~= nil
end

-- Extra room the glow and the taller dividers need. All zero (and the old tab
-- inset) in bubble, so a window can always add these without asking which style.
--   cardGap    under a card's header: add above AND below the divider
--   panelDrop  start the settings content panel this much lower (clear of the header divider)
--   bodyDrop   in a small window, move the first card down and grow the window by this
--   tabInset   left padding of a sidebar tab's text
--   topPad     start a scrolling page's first card this much lower, so its glow isn't cut off
function Brand.StyleLayout()
    local art = Styled()
    if not art then return { cardGap = 0, panelDrop = 0, bodyDrop = 0, tabInset = 14, topPad = 0 } end
    return { cardGap = 4, panelDrop = 20, bodyDrop = 11, tabInset = art.tabInset, topPad = 3 }
end

-- ── Colors ─────────────────────────────────────────────────────────────────────
local function Blend(a, b, t)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function ColorsFrom(src)
    local head, win, panel, line, light = src.head, src.win, src.panel, src.line, src.light
    -- Keeps a color bright enough to be seen on a dark skin.
    local function Lift(c, floor)
        if light then return c end
        local l = 0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3]
        if l >= floor then return c end
        return Blend(c, WHITE, (floor - l) / (1 - l))
    end
    local same = math.abs(win[1] - panel[1]) + math.abs(win[2] - panel[2]) + math.abs(win[3] - panel[3]) < 0.01
    local card
    if same then card = Blend(win, WHITE, 0.07)
    else card = Blend(panel, light and BLACK or WHITE, light and 0.12 or 0.08) end
    local glow = Lift(head, 0.4)
    return {
        head = head, win = win, panel = panel, body = src.body, desc = src.desc, light = light,
        card = card, glow = glow,
        outer = Lift(Blend(head, line, 0.3), 0.30),
        tile = glow,
        tileOn = Lift(Blend(head, WHITE, 0.2), 0.55),
        bar = Lift(Blend(line, head, 0.4), 0.28),
        headBar = Lift(Blend(head, line, 0.2), 0.34),
        onFill = Blend(head, win, 0.28),
        onRim = Lift(Blend(head, WHITE, 0.15), 0.45),
        offFill = Blend(win, BLACK, light and 0.05 or 0.35),
        offRim = Lift(line, 0.20),
        gemOn = Blend(Lift(head, 0.5), WHITE, 0.3),
        knob = Blend(head, WHITE, 0.5),
        arrow = Blend(head, WHITE, 0.55),
        buttonFill = Blend(line, win, 0.25),
        buttonRim = Lift(Blend(head, line, 0.35), 0.28),
        pickedFill = Blend(head, win, 0.55),
    }
end

local function Colors()
    return ColorsFrom({
        head = Brand.HEADER_COLOR or Brand.ACCENT,
        win = Brand.WINDOW_BG or Brand.BG,
        panel = Brand.PANEL_COLOR or Brand.WINDOW_BG or Brand.BG,
        line = Brand.DIVIDER_COLOR or { 0.2, 0.2, 0.3 },
        body = Brand.BODY_COLOR or { 0.85, 0.85, 0.85 },
        desc = Brand.DESC_COLOR or { 0.62, 0.62, 0.62 },
        light = Brand.IS_LIGHT,
    })
end

local function Paint(tex, color, alpha)
    tex:SetVertexColor(color[1], color[2], color[3], 1)
    tex:SetAlpha(alpha or 1)
end

local function Art(host, file, layer, sub, color, alpha)
    local tex = host:CreateTexture(nil, layer, nil, sub or 0)
    tex:SetTexture(PATH .. file)
    if color then Paint(tex, color, alpha) end
    return tex
end

local function Solid(host, layer, sub, color, alpha)
    local tex = host:CreateTexture(nil, layer, nil, sub or 0)
    tex:SetTexture(FLAT)
    Paint(tex, color, alpha)
    return tex
end

-- Nine textures around `region`: four corners of `size`, pushed out by `expand`, and the
-- four edges stretched between them. u and v are how much of the picture a corner takes.
local function NinePieces(host, region, file, layer, sub, size, expand, cut, edgeFrom, edgeTo)
    local parts = {}
    local function Piece(l, r, t, b)
        local tex = Art(host, file, layer, sub)
        tex:SetTexCoord(l, r, t, b)
        parts[#parts + 1] = tex
        return tex
    end
    local corners = {}
    for i, spec in ipairs({
        { "TOPLEFT", -1, 1, 0, cut, 0, cut }, { "TOPRIGHT", 1, 1, 1 - cut, 1, 0, cut },
        { "BOTTOMLEFT", -1, -1, 0, cut, 1 - cut, 1 }, { "BOTTOMRIGHT", 1, -1, 1 - cut, 1, 1 - cut, 1 },
    }) do
        local tex = Piece(spec[4], spec[5], spec[6], spec[7])
        corners[i] = { tex = tex, point = spec[1], dx = spec[2], dy = spec[3] }
    end
    local function Place(newSize, newExpand)
        for _, c in ipairs(corners) do
            c.tex:SetSize(newSize, newSize)
            c.tex:ClearAllPoints()
            c.tex:SetPoint(c.point, region, c.point, c.dx * newExpand, c.dy * newExpand)
        end
    end
    Place(size, expand)
    local tl, tr, bl, br = corners[1].tex, corners[2].tex, corners[3].tex, corners[4].tex
    local function Edge(a, aPoint, b, bPoint, ...)
        local tex = Piece(...)
        tex:SetPoint("TOPLEFT", a, aPoint, 0, 0)
        tex:SetPoint("BOTTOMRIGHT", b, bPoint, 0, 0)
    end
    Edge(tl, "TOPRIGHT", tr, "BOTTOMLEFT", edgeFrom, edgeTo, 0, cut)
    Edge(bl, "TOPRIGHT", br, "BOTTOMLEFT", edgeFrom, edgeTo, 1 - cut, 1)
    Edge(tl, "BOTTOMLEFT", bl, "TOPRIGHT", 0, cut, edgeFrom, edgeTo)
    Edge(tr, "BOTTOMLEFT", br, "TOPRIGHT", 1 - cut, 1, edgeFrom, edgeTo)

    local nine = { Place = Place }
    function nine:Paint(color, alpha)
        for _, tex in ipairs(parts) do Paint(tex, color, alpha) end
    end
    function nine:SetShown(shown)
        for _, tex in ipairs(parts) do tex:SetShown(shown) end
    end
    return nine
end

-- A soft glow just outside `region` (nothing inside it). `inner` is how far the corner
-- pictures reach into the region: use 1 for thin lines. `scale` widens the glow.
local function Glow(host, region, color, alpha, inner, scale, layer, sub)
    inner, scale = inner or 8, scale or 1
    local cut = (8 + inner) / 32
    local nine = NinePieces(host, region, "Glow", layer or "ARTWORK", sub or 3,
        (8 + inner) * scale, 8 * scale, cut, 0.45, 0.55)
    nine:Paint(color, alpha)
    return nine
end

-- The window frame. Corners are 64 px, reaching 26 px outside; smaller on small windows.
local function Frame(host, region, file, color)
    local function SizeFor()
        local w, h = region:GetWidth() or 0, region:GetHeight() or 0
        if w < 1 or h < 1 then return 64 end
        return math.max(24, math.min(64, math.min(w, h) * 0.34))
    end
    local size = SizeFor()
    local nine = NinePieces(host, region, file, "ARTWORK", 4, size, size * 26 / 64, 1 / 3, 1 / 3, 2 / 3)
    nine:Paint(color)
    if region.HookScript then
        region:HookScript("OnSizeChanged", function()
            local s = SizeFor()
            nine.Place(s, s * 26 / 64)
        end)
    end
    return nine
end

-- ── Rim(): window frame ("outer") or the glow under panels and cards ─────────────
function Brand.Rim(host, kind, region, expand, size)
    local art = Styled()
    if not art then return Bubble.Rim(host, kind, region, expand, size) end
    region = region or host
    local nine
    if kind == "outer" then
        nine = Frame(host, region, art.frame, Colors().outer)
    else
        nine = Glow(host, region, Colors().glow, 0.64)
    end
    local rim = {}
    function rim:SetKind(newKind)
        local c = Colors()
        if kind == "outer" then
            nine:Paint(newKind == "tileOn" and c.tileOn or c.outer)
        else
            nine:Paint(c.glow, newKind == "tileOn" and 0.8 or 0.64)
        end
    end
    rim:SetKind(kind)
    return rim
end

function Brand.DrawBorder(f, inset)
    if not Styled() then return Bubble.DrawBorder(f, inset) end
    return Brand.Rim(f, "outer", f)
end

-- ── Dividers: two ends, a center piece and two stretches between them ────────────
-- Returns a frame of the same thickness bubble uses, so anchoring doesn't change;
-- the picture is taller than the frame and centered on it.
local CUTS = { 0, 192 / 1024, 416 / 1024, 608 / 1024, 832 / 1024, 1 }

local function Divider(parent, upright, file, color, scale, thick)
    local bar = CreateFrame("Frame", nil, parent)
    if upright then bar:SetWidth(thick) else bar:SetHeight(thick) end
    local host = bar
    if upright then
        -- The side divider starts a little lower and sits a little left of the frame.
        host = CreateFrame("Frame", nil, bar)
        host:SetPoint("TOP", bar, "TOP", -3, -14)
        host:SetPoint("BOTTOM", bar, "BOTTOM", -3, 0)
        host:SetWidth(32 * scale)
    end
    local piece = {}
    for i = 1, 5 do
        piece[i] = Art(host, file, "ARTWORK", 0, color)
        if upright then piece[i]:SetTexCoord(0, 1, CUTS[i], CUTS[i + 1])
        else piece[i]:SetTexCoord(CUTS[i], CUTS[i + 1], 0, 1) end
    end
    local first, stretchA, center, stretchB, last = piece[1], piece[2], piece[3], piece[4], piece[5]
    local across, full = 32 * scale, 48 * scale
    local near, far = upright and "TOP" or "LEFT", upright and "BOTTOM" or "RIGHT"

    local function Layout()
        local length = (upright and host:GetHeight() or host:GetWidth()) or 0
        local short = length > 0 and length < 3 * full
        local finish = short and math.min(full, length * 0.35) or full
        for _, tex in ipairs(piece) do tex:ClearAllPoints() end
        local function Size(tex, along)
            if upright then tex:SetSize(across, along) else tex:SetSize(along, across) end
        end
        Size(first, finish)
        Size(last, finish)
        Size(center, full)
        first:SetPoint(near, host, near)
        last:SetPoint(far, host, far)
        center:SetPoint("CENTER", host, "CENTER")
        center:SetShown(not short)
        for _, tex in ipairs({ stretchA, stretchB }) do
            if upright then tex:SetWidth(across) else tex:SetHeight(across) end
        end
        stretchA:SetPoint(near, first, far)
        stretchB:SetPoint(far, last, near)
        if short then
            stretchA:SetPoint(far, host, "CENTER")
            stretchB:SetPoint(near, host, "CENTER")
        else
            stretchA:SetPoint(far, center, near)
            stretchB:SetPoint(near, center, far)
        end
    end
    Layout()
    host:SetScript("OnSizeChanged", Layout)
    return bar
end

function Brand.VBar(parent, thick)
    local art = Styled()
    if not art then return Bubble.VBar(parent, thick) end
    return Divider(parent, true, art.up, Colors().bar, 0.65, thick or 10)
end

function Brand.DrawDivider(parent, x, y, width)
    local art = Styled()
    if not art then return Bubble.DrawDivider(parent, x, y, width) end
    local bar = Divider(parent, false, art.bar, Colors().bar, 0.75, 10)
    bar:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    bar:SetWidth(width)
    return bar
end

function Brand.DrawHeaderDivider(parent, x, y, width)
    local art = Styled()
    if not art then return Bubble.DrawHeaderDivider(parent, x, y, width) end
    local bar = Divider(parent, false, art.title, Colors().headBar, width > 500 and 1 or 0.85, 13)
    bar:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    bar:SetWidth(width)
    return bar
end

-- ── Buttons ────────────────────────────────────────────────────────────────────
-- A picture cut in three so any width works: the ends keep their shape.
local function ThreeSlice(host, file, sub, height)
    local k = height / 28
    local parts = {}
    for i = 1, 3 do
        parts[i] = Art(host, file, "BACKGROUND", sub)
        parts[i]:SetTexCoord((i - 1) / 3, i / 3, 0, 1)
        parts[i]:SetHeight(32 * k)
    end
    parts[1]:SetPoint("LEFT", host, "LEFT", -2 * k, 0)
    parts[3]:SetPoint("RIGHT", host, "RIGHT", 2 * k, 0)
    parts[2]:SetPoint("LEFT", parts[1], "RIGHT")
    parts[2]:SetPoint("RIGHT", parts[3], "LEFT")
    local function Size(width)
        local finish = math.min(32 * k, (width + 4 * k) / 2 - 0.5) -- keep a sliver of middle
        parts[1]:SetWidth(finish)
        parts[3]:SetWidth(finish)
    end
    return parts, Size
end

-- Same API as Xals3D: SetSelected(bool), SetBorderColor(r, g, b) tints the label,
-- SetPlain(true) shows the button's shape only while selected or hovered.
function Brand.MakeButton(parent, text, w, h, onClick)
    local art = Styled()
    if not art then return Bubble.MakeButton(parent, text, w, h, onClick) end
    local btn = CreateFrame("Button", nil, parent)
    PixelUtil.SetSize(btn, w, h)
    local fill, SizeFill = ThreeSlice(btn, art.button .. "Fill", 0, h)
    local rim, SizeRim = ThreeSlice(btn, art.button .. "Rim", 1, h)
    SizeFill(w)
    SizeRim(w)
    btn:HookScript("OnSizeChanged", function(_, width)
        SizeFill(width)
        SizeRim(width)
    end)

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("CENTER")
    label:SetText(text)
    btn.label = label

    local plain, over, own = false, false, nil
    local function Draw()
        local c = Colors()
        local color = own or c.body
        label:SetTextColor(color[1], color[2], color[3], 1)
        local fillColor = btn.selected and c.pickedFill or c.buttonFill
        local rimColor = btn.selected and c.tileOn or c.buttonRim
        if over and not btn.selected then rimColor = Blend(rimColor, WHITE, 0.3) end
        local alpha = 1
        if plain and not btn.selected then alpha = over and 0.45 or 0 end
        for i = 1, 3 do
            Paint(fill[i], fillColor, alpha)
            Paint(rim[i], rimColor, alpha)
        end
    end
    Draw()

    btn:SetScript("OnEnter", function() over = true; Draw() end)
    btn:SetScript("OnLeave", function() over = false; Draw() end)
    if onClick then btn:SetScript("OnClick", onClick) end

    function btn:SetSelected(selected)
        self.selected = selected
        Draw()
    end
    function btn:SetBorderColor(r, g, b)
        own = { r, g, b }
        Draw()
    end
    function btn:SetPlain(on)
        plain = on
        Draw()
    end
    return btn
end

-- ── Switch: a socket that holds a stone when it is on ───────────────────────────
local FADE_TIME = 0.12

function Brand.MakeSwitch(parent)
    local art = Styled()
    if not art then return Bubble.MakeSwitch(parent) end
    local c = Colors()
    local sw = CreateFrame("Button", nil, parent)
    PixelUtil.SetSize(sw, 40, 20)

    local function Part(file, layer, sub, size, color)
        local tex = Art(sw, file, layer, sub, color)
        tex:SetSize(size, size)
        tex:SetPoint("CENTER", sw, "CENTER", 0, 0)
        return tex
    end
    Part(art.socketFill, "BACKGROUND", 0, 26, c.offFill)
    local offRim = Part(art.socketRim, "BORDER", 0, 26, c.offRim)
    local onRim = Part(art.socketRim, "BORDER", 1, 26, c.onRim)
    local glow = Part("SoftDot", "ARTWORK", 0, 34, c.glow)
    local gem = Part(art.gem, "ARTWORK", 2, 28, c.gemOn)

    local hover = sw:CreateTexture(nil, "HIGHLIGHT")
    hover:SetTexture(PATH .. art.socketFill)
    hover:SetSize(26, 26)
    hover:SetPoint("CENTER")
    hover:SetBlendMode("ADD")
    hover:SetAlpha(0.08)

    sw.checked = false
    local shown = 0 -- 0 = empty, 1 = stone in place
    local function Draw()
        offRim:SetAlpha(1 - shown)
        onRim:SetAlpha(shown)
        gem:SetAlpha(shown)
        glow:SetAlpha(0.7 * shown)
    end
    Draw()

    local function Fade(self, elapsed)
        local goal = self.checked and 1 or 0
        local step = elapsed / FADE_TIME
        shown = goal > shown and math.min(goal, shown + step) or math.max(goal, shown - step)
        Draw()
        if shown == goal then self:SetScript("OnUpdate", nil) end
    end

    function sw:SetChecked(state)
        self.checked = state and true or false
        shown = self.checked and 1 or 0
        self:SetScript("OnUpdate", nil)
        Draw()
    end
    function sw:GetChecked()
        return self.checked
    end
    sw:SetScript("OnClick", function(self)
        self.checked = not self.checked
        self:SetScript("OnUpdate", Fade)
        if self.OnToggle then self.OnToggle(self) end
    end)
    return sw
end

function Brand.MakeCheckbox(parent, size)
    if not Styled() then return Bubble.MakeCheckbox(parent, size) end
    return Brand.MakeSwitch(parent)
end

-- ── Slider: a glowing line up to the knob ───────────────────────────────────────
function Brand.MakeSlider(name, parent, width)
    local art = Styled()
    if not art then return Bubble.MakeSlider(name, parent, width) end
    local c = Colors()
    local slider = CreateFrame("Slider", name, parent)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(width or 220, 18)
    slider:EnableMouse(true)

    local track = Solid(slider, "BACKGROUND", 0, c.offRim)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)

    slider:SetThumbTexture(PATH .. art.knob)
    local thumb = slider:GetThumbTexture()
    thumb:SetSize(21, 21)
    thumb:SetDrawLayer("OVERLAY", 1)
    Paint(thumb, c.knob)

    local lit = Solid(slider, "BORDER", 1, c.glow)
    lit:SetPoint("LEFT", slider, "LEFT", 0, 0)
    lit:SetPoint("RIGHT", thumb, "CENTER", 0, 0)
    lit:SetHeight(4)
    Glow(slider, lit, c.glow, 0.75, 1, 1, "BORDER", 0)

    local shadow = Art(slider, art.knob, "ARTWORK", 6, BLACK, 0.6)
    shadow:SetSize(21, 21)
    shadow:SetPoint("CENTER", thumb, "CENTER", 0, -1.5)
    return slider
end

-- ── Dropdown: a glowing field, a gem arrow, a stone beside the chosen row ────────
local function GemArrow(host, width, rotation, color)
    local tex = Art(host, "GemArrow", "OVERLAY", 2, color)
    tex:SetSize(width * 64 / 56, width * 64 / 56)
    if rotation ~= 0 then tex:SetRotation(rotation) end
    return tex
end

if Bubble.MakeDropdown then
    function Brand.MakeDropdown(parent, width, ...)
        local dd = Bubble.MakeDropdown(parent, width, ...)
        local art = Styled()
        if not art then return dd end
        local c = Colors()

        -- Swap the text "v" for the gem arrow.
        for _, region in ipairs({ dd:GetRegions() }) do
            if region:GetObjectType() == "FontString" and region:GetText() == "v" then region:Hide() end
        end
        local arrow = GemArrow(dd, 14, 0, c.arrow)
        arrow:SetPoint("RIGHT", dd, "RIGHT", -8, 0)

        if dd.SetBackdropColor then
            local function Fill(lift)
                local color = lift > 0 and Blend(c.offFill, WHITE, lift) or c.offFill
                dd:SetBackdropColor(color[1], color[2], color[3], 1)
            end
            Fill(0)
            dd:HookScript("OnEnter", function() Fill(0.06) end)
            dd:HookScript("OnLeave", function() Fill(0) end)
        end

        local function MarkChosen()
            if not dd.rows or not dd.options then return end
            for i, row in ipairs(dd.rows) do
                local opt = dd.options[i]
                if row.text and opt then
                    if not row.styleStone then
                        row.styleStone = Art(row, art.gem, "OVERLAY", 1, c.gemOn)
                        row.styleStone:SetSize(13, 13)
                        row.styleStone:SetPoint("CENTER", row, "LEFT", 10, 0)
                        row.styleBack = Solid(row, "BACKGROUND", 0, c.pickedFill)
                        row.styleBack:SetAllPoints()
                        row.text:ClearAllPoints()
                        row.text:SetPoint("LEFT", 22, 0)
                        row.text:SetPoint("RIGHT", -8, 0)
                    end
                    local chosen = opt.key == dd.value
                    row.styleStone:SetShown(chosen)
                    row.styleBack:SetShown(chosen)
                end
            end
        end
        for _, method in ipairs({ "SetOptions", "SetValue" }) do
            if dd[method] then hooksecurefunc(dd, method, MarkChosen) end
        end
        return dd
    end
end

-- ── Scrollbar: a thin line with a glowing thumb ─────────────────────────────────
-- Call after the track and slider are built. The caller keeps setting the thumb's
-- height (40 or more looks best).
function Brand.StyleScrollbar(track, slider)
    if not Styled() then return end
    local c = Colors()
    if track.SetBackdropColor then track:SetBackdropColor(0, 0, 0, 0) end
    local line = Solid(track, "BACKGROUND", 1, c.offRim)
    line:SetPoint("TOP")
    line:SetPoint("BOTTOM")
    line:SetWidth(4)
    -- Restyles the thumb the caller already made, so its own reference stays good.
    if not slider:GetThumbTexture() then slider:SetThumbTexture(FLAT) end
    local thumb = slider:GetThumbTexture()
    thumb:SetTexture(FLAT)
    thumb:SetDrawLayer("OVERLAY")
    thumb:SetWidth(4)
    Paint(thumb, c.glow)
    Glow(slider, thumb, c.glow, 0.75, 1, 1, "ARTWORK", 0)
end

-- ── Number box with side arrows ─────────────────────────────────────────────────
-- 106 x 26. box.edit is the EditBox, box.nudgeUp the right arrow (more), box.nudgeDown
-- the left arrow (less) - the caller sets their scripts.
function Brand.MakeStepper(parent)
    local art = Styled()
    if not art then return nil end
    local c = Colors()
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(106, 26)

    local field = CreateFrame("Frame", nil, box)
    field:SetPoint("TOPLEFT", box, "TOPLEFT", 28, 0)
    field:SetSize(50, 26)
    local fill = Solid(field, "BACKGROUND", 0, c.offFill)
    fill:SetAllPoints()
    Glow(field, field, c.glow, 0.6)

    local edit = CreateFrame("EditBox", nil, field)
    edit:SetPoint("LEFT", 3, 0)
    edit:SetPoint("RIGHT", -3, 0)
    edit:SetHeight(20)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(6)
    edit:SetFontObject(GameFontHighlightSmall)
    edit:SetTextColor(c.body[1], c.body[2], c.body[3], 1)
    edit:SetJustifyH("CENTER")
    edit:SetScript("OnEscapePressed", edit.ClearFocus)

    local function Side(point, rotation)
        local button = CreateFrame("Button", nil, box)
        button:SetSize(22, 26)
        button:SetPoint(point, box, point, 0, 0)
        local back = Art(button, art.socketFill, "BACKGROUND", 0, c.offFill)
        local rim = Art(button, art.socketRim, "BORDER", 0, c.onRim)
        for _, tex in ipairs({ back, rim }) do
            tex:SetSize(26, 26)
            tex:SetPoint("CENTER")
        end
        GemArrow(button, 10, rotation, c.arrow):SetPoint("CENTER")
        button:SetScript("OnEnter", function() Paint(rim, Blend(c.onRim, WHITE, 0.35)) end)
        button:SetScript("OnLeave", function() Paint(rim, c.onRim) end)
        return button
    end
    box.nudgeDown = Side("LEFT", -math.pi / 2)
    box.nudgeUp = Side("RIGHT", math.pi / 2)
    box.edit = edit
    return box
end

-- ── Color square in a setting ───────────────────────────────────────────────────
-- 30 x 24. swatch:SetColor(r, g, b); the caller sets OnClick.
function Brand.MakeSwatch(parent)
    local art = Styled()
    if not art then return nil end
    local c = Colors()
    local swatch = CreateFrame("Button", nil, parent)
    PixelUtil.SetSize(swatch, 30, 24)
    local fill = swatch:CreateTexture(nil, "BACKGROUND")
    fill:SetTexture(PATH .. art.swatch)
    fill:SetSize(art.swatchSize, art.swatchSize)
    fill:SetPoint("CENTER")
    local rim = Art(swatch, art.socketRim, "BORDER", 0, c.onRim)
    rim:SetSize(32, 32)
    rim:SetPoint("CENTER")
    swatch:SetScript("OnEnter", function() Paint(rim, Blend(c.onRim, WHITE, 0.35)) end)
    swatch:SetScript("OnLeave", function() Paint(rim, c.onRim) end)
    function swatch:SetColor(r, g, b)
        fill:SetVertexColor(r, g, b, 1)
    end
    return swatch
end

-- ── Skin tiles: a little window in the style's frame, in that skin's colors ─────
local function Rgb(hex)
    local h = hex:gsub("#", "")
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
end

-- palette is a Skins.PALETTES entry. 144 x 112; the caller places it and sets OnClick.
function Brand.MakeSkinTile(parent, palette, label, picked)
    local art = Styled()
    if not art then return nil end
    local mine = ColorsFrom({
        head = Rgb(palette.header), win = Rgb(palette.window), panel = Rgb(palette.panel),
        line = Rgb(palette.line), body = Rgb(palette.body), desc = Rgb(palette.desc), light = palette.light,
    })
    local tile = CreateFrame("Button", nil, parent)
    tile:SetSize(144, 112)

    local window = CreateFrame("Frame", nil, tile)
    window:SetPoint("TOPLEFT", tile, "TOPLEFT", 6, -6)
    window:SetSize(132, 100)
    if picked then Glow(tile, window, Colors().glow, 0.85, 8, 1.6, "BACKGROUND", 0) end
    local back = Solid(window, "BACKGROUND", 0, mine.win)
    back:SetAllPoints()
    local frame = NinePieces(window, window, art.frame, "ARTWORK", 4, 32, 13, 1 / 3, 1 / 3, 2 / 3)
    local rest = picked and mine.tileOn or mine.outer
    frame:Paint(rest)

    local function Line(x, y, width, color)
        local line = Solid(window, "ARTWORK", 1, color)
        line:SetPoint("TOPLEFT", window, "TOPLEFT", x, -y)
        line:SetSize(width, 6)
    end
    Line(35, 15, 62, mine.head)
    Line(20, 43, 92, mine.body)
    Line(28, 57, 76, mine.desc)
    local divider = Divider(window, false, art.title, mine.headBar, 0.5, 6)
    divider:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -28)
    divider:SetWidth(104)

    local name = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if Brand.BODY_FONT_PATH_SEMIBOLD then name:SetFont(Brand.BODY_FONT_PATH_SEMIBOLD, 12, "") end
    name:SetPoint("TOP", window, "TOP", 0, -75)
    name:SetText(label)
    name:SetTextColor(mine.body[1], mine.body[2], mine.body[3], 1)

    tile:SetScript("OnEnter", function() frame:Paint(mine.tileOn) end)
    tile:SetScript("OnLeave", function() frame:Paint(rest) end)
    return tile
end

-- ── Style picker: a sample card for each style ──────────────────────────────────
-- 452 x 150. onPick(key) is called when the player clicks a style that isn't in use;
-- the caller saves it, calls Brand.ApplyStyle(key) and rebuilds the windows.
function Brand.MakeStylePicker(parent, onPick)
    local picker = CreateFrame("Frame", nil, parent)
    picker:SetSize(452, 150)
    local current = Brand.styleKey
    for i, key in ipairs(Brand.STYLE_ORDER) do
        local picked = key == current
        local card = CreateFrame("Button", nil, picker)
        card:SetSize(144, 150)
        card:SetPoint("TOPLEFT", picker, "TOPLEFT", (i - 1) * 154, 0)

        -- Build this card's pieces in its own style, then put the real one back.
        Brand.styleKey = key
        local c = Colors()
        local fill = Solid(card, "BACKGROUND", 0, c.card)
        fill:SetAllPoints()
        local rim
        if key == "bubble" then
            rim = Brand.Rim(card, picked and "tileOn" or "tile", card, 3, 14)
        else
            if picked then Glow(card, card, c.glow, 0.9, 8, 1.5, "BACKGROUND", 1) end
            rim = Brand.Rim(card, picked and "tileOn" or "tile", card, 4, 16)
        end

        local name = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        if Brand.TITLE_FONT_PATH then name:SetFont(Brand.TITLE_FONT_PATH, 18, "") end
        name:SetPoint("TOP", card, "TOP", 0, -12)
        name:SetText(Brand.STYLE_LABELS[key])
        local nameColor = picked and c.head or c.desc
        name:SetTextColor(nameColor[1], nameColor[2], nameColor[3], 1)

        Brand.DrawDivider(card, 12, 38, 120)
        local sample = Brand.MakeButton(card, "Button", 100, 26)
        sample:SetPoint("TOPLEFT", card, "TOPLEFT", 22, -66)
        sample:SetSelected(picked)
        sample:EnableMouse(false)
        local switch = Brand.MakeSwitch(card)
        switch:SetPoint("TOPLEFT", card, "TOPLEFT", 52, -112)
        switch:SetChecked(true)
        switch:EnableMouse(false)
        Brand.styleKey = current

        card:SetScript("OnEnter", function() rim:SetKind("tileOn") end)
        card:SetScript("OnLeave", function() rim:SetKind(picked and "tileOn" or "tile") end)
        card:SetScript("OnClick", function()
            if not picked and onPick then onPick(key) end
        end)
    end
    return picker
end
