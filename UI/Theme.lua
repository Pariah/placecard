-- Placecard's look: the suite's Ledger conventions (warm charcoal, hairline rules, Manrope + IBM Plex Mono) with its own
-- accent, rose #EE8FB3, used only on the logo, section numbers, focus, the current choice and the main action.
-- Media/ holds Placecard's own copies: Manrope and IBM Plex Mono (SIL OFL, licences beside them, Plex unmodified), and
-- its own icons, logo, corner disc and shadow (drawn by _dev/raster.py and _dev/shadow.py).
local _, P = ...

local T = {}
P.Theme = T

local MEDIA = "Interface\\AddOns\\Placecard\\Media\\"
T.MEDIA = MEDIA
T.CIRCLE = MEDIA .. "Textures\\Circle32"
T.LOGO = MEDIA .. "Textures\\Logo64"
T.LOGO_BIG = MEDIA .. "Textures\\Logo256"

local function Hex(h, a)
    return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255, a or 1 }
end
T.Hex = Hex

T.C = {
    sidebar = Hex("0F0F0E"), inset = Hex("121110"), window = Hex("151413"), header = Hex("171615"),
    card = Hex("1A1918"), field = Hex("1B1A18"), control = Hex("201F1D"), controlHover = Hex("292725"),
    text = Hex("ECE8E1"), label = Hex("E2DDD4"), quiet = Hex("A39E95"), dim = Hex("8A857B"), disabled = Hex("6B665E"),
    bone = Hex("D9D2C3"), track = Hex("34322F"), toggleOff = Hex("2E2C29"),
    line = { 1, 1, 1, 0.07 }, border = { 1, 1, 1, 0.10 }, borderHover = { 1, 1, 1, 0.18 },
    rowLine = { 1, 1, 1, 0.045 }, cardBorder = { 1, 1, 1, 0.06 }, hover = { 1, 1, 1, 0.05 }, stripe = { 1, 1, 1, 0.022 },
    accent = Hex("EE8FB3"), accentSoft = Hex("EE8FB3", 0.10), accentLine = Hex("EE8FB3", 0.45),
    good = Hex("7CCB8E"), warn = Hex("E3B460"), bad = Hex("E07A5F"),
}
local C = T.C

function T.RGBA(c, a) return c[1], c[2], c[3], a or c[4] or 1 end

-- "|cffRRGGBB" for a token.
function T.Code(c)
    return ("|cff%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- A class's colour as a token (label colour when unknown or when class colours are off).
function T.Class(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c and P.db.ui.classColors ~= false then return { c.r, c.g, c.b, 1 } end
    return C.label
end

-- Offline names: the class colour at this strength. Font strings take it as alpha; inline |c codes ignore alpha, so
-- text with codes (report lines, chat) gets T.Fade's blend toward the card instead, which reads the same.
T.OFFLINE = 0.42
function T.Fade(c, a)
    local bg = C.card
    return { c[1] * a + bg[1] * (1 - a), c[2] * a + bg[2] * (1 - a), c[3] * a + bg[3] * (1 - a), 1 }
end

-- A player's class token and whether they're offline (true / false / nil = unknown): from the raid, else class memory
-- and the guild roster. raid and guild are optional (P.ReadRaid / P.GuildState: read once per redraw and pass them).
function T.NameState(name, raid, guild)
    raid = raid or P.ReadRaid()
    local m = IsInRaid() and (raid.byName[P.Bare(name)] or P.Plan.Match(raid, name))
    if m then return m.class, m.online == false end
    return P.KnownClass(name), P.GuildOffline(guild or P.GuildState(), name)
end

-- The colour a player's name shows in: their class colour, faded when offline.
function T.NameColor(name, raid, guild)
    local class, offline = T.NameState(name, raid, guild)
    local c = T.Class(class)
    return offline and T.Fade(c, T.OFFLINE) or c
end

-- A sorted copy of a list of players for a report: online (or unknown) first, then offline; A to Z within each.
-- nameOf(item) gives an item's name (default: the item is the name).
function T.SortPlayers(list, nameOf, raid, guild)
    nameOf = nameOf or function(x) return x end
    raid, guild = raid or P.ReadRaid(), guild or P.GuildState()
    local out, off, key = {}, {}, {}
    for i, x in ipairs(list) do
        out[i] = x
        local n = nameOf(x)
        local _, o = T.NameState(n, raid, guild)
        off[x], key[x] = o and true or false, P.Key(n)
    end
    table.sort(out, function(a, b)
        if off[a] ~= off[b] then return not off[a] end
        return key[a] < key[b]
    end)
    return out
end

-- text with each of names in its class colour. Flat: every run of colour opens and closes on its own (WoW stops
-- applying colour codes nested too deep, seen in game on a long list); the text between names is wrapped in base
-- (a |c code; nil leaves it uncoloured). Longest names first, so "Ben Forcer" is never half-coloured as "Ben".
function T.Names(text, names, base, raid, guild)
    local function plain(s)
        if s == "" or not base then return s end
        return base .. s .. "|r"
    end
    if not names or #names == 0 then return plain(text) end
    raid, guild = raid or P.ReadRaid(), guild or P.GuildState()
    local list = {}
    for _, n in ipairs(names) do if n ~= "" then list[#list + 1] = n end end
    table.sort(list, function(a, b) return #a > #b end)
    local codes = {}
    for i, n in ipairs(list) do
        codes[i] = T.Code(T.NameColor(n, raid, guild)) .. n .. "|r"
        text = text:gsub(n:gsub("%p", "%%%0"), "\001" .. i .. "\002")
    end
    local out, pos = {}, 1
    for s, i, e in text:gmatch("()\001(%d+)\002()") do
        out[#out + 1] = plain(text:sub(pos, s - 1))
        out[#out + 1] = codes[tonumber(i)]
        pos = e
    end
    out[#out + 1] = plain(text:sub(pos))
    return table.concat(out)
end

-- A report note as shown: a note with a list of players (prefix set: "not in the raid: ", "not in the setup: ")
-- lists them online first, then A to Z, not in setup or raid order; names coloured as above.
function T.NoteText(n, base, raid, guild)
    local text = n.text
    if n.prefix and n.names then text = n.prefix .. table.concat(T.SortPlayers(n.names, nil, raid, guild), ", ") end
    return T.Names(text, n.names, base, raid, guild)
end

T.UI = {
    medium = MEDIA .. "Fonts\\Manrope-Medium.ttf",
    semibold = MEDIA .. "Fonts\\Manrope-SemiBold.ttf",
    bold = MEDIA .. "Fonts\\Manrope-Bold.ttf",
    heavy = MEDIA .. "Fonts\\Manrope-ExtraBold.ttf",
    caps = MEDIA .. "Fonts\\Manrope-BoldTracked.ttf", -- letter-spaced, for small all-caps labels
    mono = MEDIA .. "Fonts\\IBMPlexMono-Medium.ttf",
}

-- A flat font string in one of the T.UI faces. Left-aligned, single line, no shadow.
function T.Text(parent, face, size, color, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(T.UI[face] or T.UI.medium, size, "")
    fs:SetTextColor(T.RGBA(color or C.text))
    fs:SetShadowOffset(0, 0)
    fs:SetWordWrap(false)
    fs:SetJustifyH("LEFT")
    return fs
end

-- One screen pixel in a region's own units: the pixel-to-UI factor over the effective scale. Exactly one pixel
-- (PixelUtil.GetNearestPixelSize(1, ...) gives two once a UI unit covers more than 1.5 pixels).
function T.Px(region)
    local factor = PixelUtil and PixelUtil.GetPixelToUIUnitFactor and PixelUtil.GetPixelToUIUnitFactor()
    if type(factor) ~= "number" or factor <= 0 or factor == math.huge then
        local h = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
        factor = type(h) == "number" and h > 0 and 768 / h or nil
    end
    local scale = region:GetEffectiveScale()
    if not factor or type(scale) ~= "number" or scale <= 0 then return 1 end
    return factor / scale
end

--------------------------------------------------------------------------------
-- Pixel-true parts: every hairline and text shadow is filed under its top-level window and sized again by
-- T.Repixel(window) after that window's scale changes (fit-to-screen, the game's UI scale, a new resolution).
--------------------------------------------------------------------------------
local tracked = {} -- window -> { [region] = "row" | "column" | "shadow" }

local function TopOf(region)
    local r = region
    while true do
        local up = r:GetParent()
        if not up or up == UIParent then return r end
        r = up
    end
end

local function Fit(region, kind)
    local px = T.Px(region)
    if kind == "row" then
        region:SetHeight(px)
    elseif kind == "column" then
        region:SetWidth(px)
    else
        region:SetShadowOffset(px, -px)
    end
end

local function Track(region, kind)
    local top = TopOf(region)
    local set = tracked[top]
    if not set then
        set = setmetatable({}, { __mode = "k" })
        tracked[top] = set
    end
    set[region] = kind
    Fit(region, kind)
end

-- Makes tex a one-pixel line (one tall, or one wide with column): edges rounded to whole pixels, grid snapping off,
-- so a solid line neither fades nor doubles.
function T.Hairline(tex, column)
    if tex.SetRoundLayoutToNearestPixel then tex:SetRoundLayoutToNearestPixel(true) end
    if tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(false) end
    if tex.SetTexelSnappingBias then tex:SetTexelSnappingBias(0) end
    Track(tex, column and "column" or "row")
    return tex
end

-- A text shadow exactly one pixel down-right, kept there through scale changes.
function T.TextShadow(fs, alpha)
    fs:SetShadowColor(0, 0, 0, alpha or 0.5)
    Track(fs, "shadow")
    return fs
end

function T.Repixel(window)
    for top, set in pairs(tracked) do
        if not window or top == window then
            for region, kind in pairs(set) do Fit(region, kind) end
        end
    end
end

function T.Forget(window) tracked[window] = nil end

-- Puts a window on whole pixels: rounds its size, then moves its one anchor by however far its left and top edges are
-- off the pixel grid.
function T.SnapToPixels(frame)
    if frame:GetNumPoints() ~= 1 then return end
    local px = T.Px(frame)
    local function Grid(v) return math.floor(v / px + 0.5) * px end
    local w, h = frame:GetSize()
    if w and h and w > 0 and h > 0 then
        local gw, gh = Grid(w), Grid(h)
        if math.abs(gw - w) + math.abs(gh - h) > 1e-4 then frame:SetSize(gw, gh) end
    end
    local left, top = frame:GetLeft(), frame:GetTop()
    if not left or not top then return end
    local dx, dy = Grid(left) - left, Grid(top) - top
    if math.abs(dx) + math.abs(dy) < 1e-4 then return end
    local point, rel, relPoint, x, y = frame:GetPoint(1)
    frame:SetPoint(point, rel, relPoint, (x or 0) + dx, (y or 0) + dy)
end

-- T.OnRescale(fn): fn runs once after the UI scale or the resolution changes (next frame), before every window is
-- repixelled.
local rescaleHooks = {}
function T.OnRescale(fn) rescaleHooks[#rescaleHooks + 1] = fn end
do
    local watch = CreateFrame("Frame")
    watch:RegisterEvent("UI_SCALE_CHANGED")
    watch:RegisterEvent("DISPLAY_SIZE_CHANGED")
    local queued
    watch:SetScript("OnEvent", function()
        if queued then return end
        queued = true
        C_Timer.After(0, function()
            queued = false
            for _, fn in ipairs(rescaleHooks) do fn() end
            T.Repixel()
        end)
    end)
end

--------------------------------------------------------------------------------
-- Drop shadow baked by _dev/shadow.py: eight slices, no middle; numbers match the bake (128px image, window edge 32px
-- in, 60px corner slices, half a UI unit per image pixel).
--------------------------------------------------------------------------------
local SHADOW_OUT, SHADOW_CORNER, SHADOW_CUT = 16, 30, 60 / 128

local Shadow = {}
Shadow.__index = Shadow
function Shadow:SetShown(on) for _, t in ipairs(self) do t:SetShown(on) end end

function T.Shadow(frame)
    local file = MEDIA .. "Textures\\Shadow128"
    local lo, hi = SHADOW_CUT, 1 - SHADOW_CUT
    local o, c = SHADOW_OUT, SHADOW_CORNER
    local s = setmetatable({}, Shadow)
    local function Slice(l, r, t, b)
        local tex = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        tex:SetTexture(file, nil, nil, "LINEAR")
        tex:SetTexCoord(l, r, t, b)
        s[#s + 1] = tex
        return tex
    end
    local function Corner(point, l, r, t, b, x, y)
        local tex = Slice(l, r, t, b)
        tex:SetSize(c, c)
        tex:SetPoint(point, frame, point, x, y)
        return tex
    end
    local tl = Corner("TOPLEFT", 0, lo, 0, lo, -o, o)
    local tr = Corner("TOPRIGHT", hi, 1, 0, lo, o, o)
    local bl = Corner("BOTTOMLEFT", 0, lo, hi, 1, -o, -o)
    local br = Corner("BOTTOMRIGHT", hi, 1, hi, 1, o, -o)
    local function Edge(l, r, t, b, a, aPoint, z, zPoint)
        local tex = Slice(l, r, t, b)
        tex:SetPoint("TOPLEFT", a, aPoint)
        tex:SetPoint("BOTTOMRIGHT", z, zPoint)
    end
    Edge(lo, hi, 0, lo, tl, "TOPRIGHT", tr, "BOTTOMLEFT")
    Edge(lo, hi, hi, 1, bl, "TOPRIGHT", br, "BOTTOMLEFT")
    Edge(0, lo, lo, hi, tl, "BOTTOMLEFT", bl, "TOPRIGHT")
    Edge(hi, 1, lo, hi, tr, "BOTTOMLEFT", br, "TOPRIGHT")
    return s
end

function T.Icon(parent, name, size, color, layer)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetTexture(MEDIA .. "Icons\\" .. name, nil, nil, "TRILINEAR")
    t:SetSize(size, size)
    t:SetVertexColor(T.RGBA(color or C.quiet))
    return t
end

function T.Fill(frame, c, layer, sub)
    local tex = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    tex:SetColorTexture(T.RGBA(c))
    return tex
end

-- A 1-pixel rule along one edge of a frame.
function T.Line(frame, edge, c, layer)
    local tex = frame:CreateTexture(nil, layer or "BORDER")
    tex:SetColorTexture(T.RGBA(c or C.line))
    if edge == "TOP" or edge == "BOTTOM" then
        tex:SetPoint(edge .. "LEFT")
        tex:SetPoint(edge .. "RIGHT")
        T.Hairline(tex)
    else
        tex:SetPoint("TOP" .. edge)
        tex:SetPoint("BOTTOM" .. edge)
        T.Hairline(tex, true)
    end
    return tex
end

--------------------------------------------------------------------------------
-- Rounded rectangles: four corners cut from the disc plus three bands, never overlapping (translucent colours stay
-- even). T.Box adds a 1-pixel border: the border shape, then a fill one pixel inside it. That pixel is baked in when
-- the box is made, so a window must have its final scale before it builds boxes.
--------------------------------------------------------------------------------
local Shape = {}
Shape.__index = Shape
function Shape:SetColor(r, g, b, a)
    for _, t in ipairs(self.round) do t:SetVertexColor(r, g, b, a or 1) end
    for _, t in ipairs(self.flat) do t:SetColorTexture(r, g, b, a or 1) end
end
function Shape:SetShown(on)
    for _, t in ipairs(self.round) do t:SetShown(on) end
    for _, t in ipairs(self.flat) do t:SetShown(on) end
end

local CORNERS = {
    { "TOPLEFT", 1, -1, 0, 0.5, 0, 0.5 },
    { "TOPRIGHT", -1, -1, 0.5, 1, 0, 0.5 },
    { "BOTTOMLEFT", 1, 1, 0, 0.5, 0.5, 1 },
    { "BOTTOMRIGHT", -1, 1, 0.5, 1, 0.5, 1 },
}

function T.Round(parent, radius, color, layer, sub, inset)
    inset, layer, sub = inset or 0, layer or "BACKGROUND", sub or 0
    local r = radius
    local s = setmetatable({ round = {}, flat = {} }, Shape)
    for _, c in ipairs(CORNERS) do
        local t = parent:CreateTexture(nil, layer, nil, sub)
        t:SetSize(r, r)
        t:SetPoint(c[1], parent, c[1], c[2] * inset, c[3] * inset)
        t:SetTexture(T.CIRCLE, nil, nil, "TRILINEAR")
        t:SetTexCoord(c[4], c[5], c[6], c[7])
        s.round[#s.round + 1] = t
    end
    local function Band(p1, x1, y1, p2, x2, y2)
        local t = parent:CreateTexture(nil, layer, nil, sub)
        t:SetPoint("TOPLEFT", parent, p1, x1, y1)
        t:SetPoint("BOTTOMRIGHT", parent, p2, x2, y2)
        s.flat[#s.flat + 1] = t
    end
    Band("TOPLEFT", inset + r, -inset, "BOTTOMRIGHT", -inset - r, inset)
    Band("TOPLEFT", inset, -inset - r, "BOTTOMLEFT", inset + r, inset + r)
    Band("TOPRIGHT", -inset - r, -inset - r, "BOTTOMRIGHT", -inset, inset + r)
    s:SetColor(T.RGBA(color))
    return s
end

-- A wash of colour along a rounded box's left edge that fades to nothing `width` in: two left corners and a band at
-- full strength (radius wide), then a horizontal gradient. Give it the box's fill radius and inset so it sits inside
-- the border. :SetColor(c, alpha), :SetShown(on).
local Glow = {}
Glow.__index = Glow
function Glow:SetColor(c, a)
    for _, t in ipairs(self.solid) do t:SetVertexColor(c[1], c[2], c[3], a) end
    self.band:SetColorTexture(c[1], c[2], c[3], a)
    self.fade:SetGradient("HORIZONTAL", CreateColor(c[1], c[2], c[3], a), CreateColor(c[1], c[2], c[3], 0))
end
function Glow:SetShown(on)
    for _, t in ipairs(self.solid) do t:SetShown(on) end
    self.band:SetShown(on)
    self.fade:SetShown(on)
end

function T.Glow(parent, radius, inset, width, c, a, layer, sub)
    layer, sub = layer or "BACKGROUND", sub or 2
    local r = radius
    local g = setmetatable({ solid = {} }, Glow)
    for i = 1, 3, 2 do
        local cn = CORNERS[i]
        local t = parent:CreateTexture(nil, layer, nil, sub)
        t:SetSize(r, r)
        t:SetPoint(cn[1], parent, cn[1], cn[2] * inset, cn[3] * inset)
        t:SetTexture(T.CIRCLE, nil, nil, "TRILINEAR")
        t:SetTexCoord(cn[4], cn[5], cn[6], cn[7])
        g.solid[#g.solid + 1] = t
    end
    g.band = parent:CreateTexture(nil, layer, nil, sub)
    g.band:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset - r)
    g.band:SetPoint("BOTTOMRIGHT", parent, "BOTTOMLEFT", inset + r, inset + r)
    g.fade = parent:CreateTexture(nil, layer, nil, sub)
    g.fade:SetColorTexture(1, 1, 1, 1)
    g.fade:SetPoint("TOPLEFT", parent, "TOPLEFT", inset + r, -inset)
    g.fade:SetPoint("BOTTOMRIGHT", parent, "BOTTOMLEFT", inset + math.max(width, r + 1), inset)
    g:SetColor(c, a)
    return g
end

local Box = {}
Box.__index = Box
function Box:SetFill(c) self.fill:SetColor(T.RGBA(c)) end
function Box:SetBorder(c) self.edge:SetColor(T.RGBA(c)) end
function Box:SetShown(on) self.fill:SetShown(on); self.edge:SetShown(on) end

function T.Box(parent, radius, fill, border, layer, sub)
    local px = T.Px(parent)
    sub = sub or 0
    return setmetatable({
        edge = T.Round(parent, radius, border or C.border, layer, sub, 0),
        fill = T.Round(parent, math.max(radius - px, 1), fill, layer, sub + 1, px),
    }, Box)
end
