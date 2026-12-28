-- The window: sidebar (brand, page nav, version + sort status), ruled header (eyebrow, title, subtitle, close),
-- page body, footer (hint left, the page's reset right). Pages register with P.AddPage(def):
--   def = { key, name, icon, title, subtitle, hint, Build(frame, ctx), Refresh(frame), Reset(), resetTip,
--           guild = true (shows guild online state: redrawn on guild updates) }
--   ctx = { width = body width, height = body height, px = one pixel }
-- P.OpenWindow(key), P.ToggleWindow(), P.ShowText(title, text, note) (a copy panel over the page).
local _, P = ...
local T, W = P.Theme, P.W
local C = T.C

local WIN_W, WIN_H, SIDE_W, HEAD_H, FOOT_H = 1440, 860, 210, 96, 52
P.WIN = { W = WIN_W, H = WIN_H, SIDE = SIDE_W, HEAD = HEAD_H, FOOT = FOOT_H }

P.PAGES = {}
function P.AddPage(def) P.PAGES[#P.PAGES + 1] = def end
local function Page(key)
    for _, def in ipairs(P.PAGES) do if def.key == key then return def end end
end

local O -- the window
local px = 1

-- A rule along a sidebar pane's edge that stops one pixel short of the sidebar's right rule (no pixel drawn twice).
local function SideRule(pane, edge)
    local t = pane:CreateTexture(nil, "BORDER")
    t:SetColorTexture(T.RGBA(C.line))
    T.Hairline(t)
    t:SetPoint(edge .. "LEFT")
    t:SetPoint(edge .. "RIGHT", -px, 0)
    return t
end

-- Shrink to fit small screens (never grow past 1).
local function FitScale()
    local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
    if not (sw and sh and sw > 0 and sh > 0) then return 1 end
    local fit = math.min(1, (sw - 40) / WIN_W, (sh - 40) / WIN_H)
    return fit > 0 and fit or 1
end

--------------------------------------------------------------------------------
-- Copy panel: a box over the page body with the text selected, for Ctrl+C.
--------------------------------------------------------------------------------
local function BuildCopy(body)
    local veil = CreateFrame("Frame", nil, body)
    veil:SetAllPoints()
    veil:SetFrameLevel(body:GetFrameLevel() + 40)
    veil:EnableMouse(true)
    T.Fill(veil, { 0, 0, 0, 0.55 })
    local panel = CreateFrame("Frame", nil, veil)
    panel:SetSize(620, 300)
    panel:SetPoint("CENTER")
    T.Box(panel, 10, C.window, C.borderHover)
    panel.title = T.Text(panel, "bold", 15, C.text)
    panel.title:SetPoint("TOPLEFT", 22, -20)
    panel.note = T.Text(panel, "medium", 12, C.dim)
    panel.note:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -6)
    panel.area = W.TextArea(panel, "")
    panel.area:SetPoint("TOPLEFT", 22, -66)
    panel.area:SetPoint("BOTTOMRIGHT", -22, 62)
    panel.close = W.Button(panel, "Close", { style = "ghost", height = 28, onClick = function() veil:Hide() end })
    panel.close:SetPoint("BOTTOMRIGHT", -22, 18)
    panel.select = W.Button(panel, "Select all", { height = 28, onClick = function()
        panel.area.box:SetFocus()
        panel.area.box:HighlightText()
    end })
    panel.select:SetPoint("RIGHT", panel.close, "LEFT", -8, 0)
    panel.area.box:SetScript("OnEscapePressed", function() veil:Hide() end)
    -- the text is for copying: typing puts it back
    panel.area.box:SetScript("OnTextChanged", function(self, user)
        if user and veil.text then self:SetText(veil.text); self:HighlightText() end
    end)
    veil.panel = panel
    veil:Hide()
    return veil
end

function P.ShowText(title, text, note)
    if not (O and O:IsShown()) then P.OpenWindow() end
    local veil = O.copy
    veil.text = text
    veil.panel.title:SetText(title or "")
    veil.panel.note:SetText(note or "Ctrl+C copies the selected text.")
    veil.panel.area:SetText(text or "")
    veil:Show()
    veil.panel.area.box:SetFocus()
    veil.panel.area.box:HighlightText()
end

--------------------------------------------------------------------------------
-- Build
--------------------------------------------------------------------------------
local function Build(scale)
    O = CreateFrame("Frame", "PlacecardWindow", UIParent)
    O:SetScale(scale)
    px = T.Px(O)
    O.builtPx = px
    O:SetSize(WIN_W, WIN_H)
    O:SetPoint("CENTER")
    O:SetFrameStrata("DIALOG")
    O:SetToplevel(true)
    O:SetClampedToScreen(true)
    O:EnableMouse(true)
    O:SetMovable(true)
    O:RegisterForDrag("LeftButton")
    O:SetScript("OnDragStart", O.StartMoving)
    O:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        T.SnapToPixels(self)
    end)
    local listed
    for _, name in ipairs(UISpecialFrames) do listed = listed or name == "PlacecardWindow" end
    if not listed then tinsert(UISpecialFrames, "PlacecardWindow") end
    O.shadow = T.Shadow(O)
    T.Box(O, 10, C.window, C.border)

    -- Sidebar
    local side = CreateFrame("Frame", nil, O)
    side:SetPoint("TOPLEFT", px, -px)
    side:SetPoint("BOTTOMLEFT", px, px)
    side:SetWidth(SIDE_W)
    T.Fill(side, C.sidebar)
    T.Line(side, "RIGHT", C.line)
    local brand = CreateFrame("Frame", nil, side)
    brand:SetPoint("TOPLEFT")
    brand:SetPoint("TOPRIGHT")
    brand:SetHeight(HEAD_H)
    brand:SetClipsChildren(true)
    SideRule(brand, "BOTTOM")
    W.Brand(brand, SIDE_W, HEAD_H, 26)
    local group = T.Text(side, "caps", 9.5, C.dim)
    group:SetPoint("TOPLEFT", 24, -(HEAD_H + 22))
    group:SetText("RAID SETUPS")
    O.nav = {}
    for i, def in ipairs(P.PAGES) do
        local b = CreateFrame("Button", nil, side)
        b:SetSize(SIDE_W - 24, 34)
        b:SetPoint("TOPLEFT", 12, -(HEAD_H + 40 + (i - 1) * 36))
        b.bg = T.Round(b, 6, C.accentSoft)
        b.hover = T.Round(b, 6, C.hover, "BACKGROUND", 2)
        b.hover:SetShown(false)
        b.icon = T.Icon(b, def.icon, 16, C.dim)
        b.icon:SetPoint("LEFT", 12, 0)
        b.text = T.Text(b, "semibold", 13, C.quiet)
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 12, 0)
        b.text:SetText(def.name)
        b.count = T.Text(b, "mono", 10.5, C.dim)
        b.count:SetPoint("RIGHT", -12, 0)
        b.count:SetJustifyH("RIGHT")
        b.key = def.key
        b:SetScript("OnClick", function() O:Open(def.key) end)
        b:SetScript("OnEnter", function(self) if O.page ~= self.key then self.hover:SetShown(true) end end)
        b:SetScript("OnLeave", function(self) self.hover:SetShown(false) end)
        O.nav[i] = b
    end
    local sfoot = CreateFrame("Frame", nil, side)
    sfoot:SetPoint("BOTTOMLEFT")
    sfoot:SetPoint("BOTTOMRIGHT")
    sfoot:SetHeight(FOOT_H)
    SideRule(sfoot, "TOP")
    O.version = T.Text(sfoot, "mono", 11, C.dim)
    O.version:SetPoint("LEFT", 18, 0)
    O.version:SetText(P.version and ("v" .. P.version) or "")
    O.status = T.Text(sfoot, "mono", 11, C.dim)
    O.status:SetPoint("RIGHT", -18, 0)
    O.status:SetJustifyH("RIGHT")

    -- Header: ruled paper with a double rose margin
    local head = CreateFrame("Frame", nil, O)
    head:SetPoint("TOPLEFT", side, "TOPRIGHT", 0, 0)
    head:SetPoint("TOPRIGHT", -px, -px)
    head:SetHeight(HEAD_H)
    head:SetClipsChildren(true)
    T.Fill(head, C.header)
    T.Line(head, "BOTTOM", C.line)
    for _, x in ipairs({ 14, 16 }) do
        local t = head:CreateTexture(nil, "BORDER")
        t:SetColorTexture(T.RGBA(C.accent, 0.30))
        T.Hairline(t, true)
        t:SetPoint("TOPLEFT", x, 0)
        t:SetPoint("BOTTOMLEFT", x, 0)
    end
    for _, y in ipairs({ 21, 43, 65, 87 }) do
        local t = head:CreateTexture(nil, "BORDER")
        t:SetColorTexture(1, 1, 1, 0.035)
        T.Hairline(t)
        t:SetPoint("TOPLEFT", 30, -y)
        t:SetPoint("TOPRIGHT", 0, -y)
    end
    O.eyebrow = T.Text(head, "mono", 10.5, C.dim)
    O.eyebrow:SetPoint("TOPLEFT", 34, -18)
    O.title = T.Text(head, "heavy", 22, C.text)
    O.title:SetPoint("TOPLEFT", O.eyebrow, "BOTTOMLEFT", 0, -6)
    O.subtitle = T.Text(head, "medium", 12.5, C.quiet)
    O.subtitle:SetPoint("TOPLEFT", O.title, "BOTTOMLEFT", 0, -5)
    local close = CreateFrame("Button", nil, head)
    close:SetSize(26, 26)
    close:SetPoint("TOPRIGHT", -12, -10)
    close.icon = T.Icon(close, "Close", 16, C.quiet)
    close.icon:SetPoint("CENTER")
    close:SetScript("OnClick", function() O:Hide() end)
    close:SetScript("OnEnter", function(self) self.icon:SetVertexColor(T.RGBA(C.accent)) end)
    close:SetScript("OnLeave", function(self) self.icon:SetVertexColor(T.RGBA(C.quiet)) end)

    -- Footer
    local foot = CreateFrame("Frame", nil, O)
    foot:SetPoint("BOTTOMLEFT", side, "BOTTOMRIGHT", 0, 0)
    foot:SetPoint("BOTTOMRIGHT", -px, px)
    foot:SetHeight(FOOT_H)
    T.Fill(foot, C.header)
    T.Line(foot, "TOP", C.line)
    O.hint = T.Text(foot, "medium", 12, C.dim)
    O.hint:SetPoint("LEFT", 28, 0)
    O.resetPage = W.Button(foot, "Reset page", { style = "ghost", height = 28 })
    O.resetPage:SetPoint("RIGHT", -28, 0)
    W.Confirm(O.resetPage, "Reset page", "Sure? Reset", function()
        local def = Page(O.page)
        if def and def.Reset then def.Reset() end
    end)
    O.resetPage:SetScript("OnEnter", function(self)
        local def = Page(O.page)
        W.Tip(self, def and def.resetTip)
    end)

    -- Pages
    local bodyW, bodyH = WIN_W - SIDE_W - 2 * px, WIN_H - HEAD_H - FOOT_H - 2 * px
    local body = CreateFrame("Frame", nil, O)
    body:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
    body:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT")
    O.pages = {}
    for _, def in ipairs(P.PAGES) do
        local f = CreateFrame("Frame", nil, body)
        f:SetAllPoints()
        f:SetSize(bodyW, bodyH)
        f:SetClipsChildren(true)
        f:Hide()
        def.Build(f, { width = bodyW, height = bodyH, px = px })
        O.pages[def.key] = f
    end
    O.copy = BuildCopy(body)

    function O:Rebuild()
        if not self:IsShown() then return end
        local key = self.page
        if not Page(key) then return end
        local idx, def
        for i, d in ipairs(P.PAGES) do
            local on = d.key == key
            if on then idx, def = i, d end
            local b = self.nav[i]
            b.bg:SetShown(on)
            b.text:SetTextColor(T.RGBA(on and C.text or C.quiet))
            b.icon:SetVertexColor(T.RGBA(on and C.accent or C.dim))
            b.count:SetText(d.Count and d.Count() or "")
            self.pages[d.key]:SetShown(on)
        end
        self.eyebrow:SetText(("%s%02d|r · Placecard"):format(T.Code(C.accent), idx))
        self.title:SetText(def.title)
        self.subtitle:SetText(def.subtitle)
        self.hint:SetText(def.hint or "")
        self.resetPage:SetShown(def.Reset ~= nil)
        self:Status()
        def.Refresh(self.pages[key])
    end

    function O:Status()
        local s = P.Sort.Progress()
        if s then
            self.status:SetText(("%s%s · %d|r"):format(T.Code(s.paused and C.warn or C.accent), s.paused and "paused" or "sorting", s.calls))
        else
            self.status:SetText("/pc")
        end
    end

    function O:Open(key)
        self.page = Page(key) and key or P.PAGES[1].key
        self.copy:Hide()
        -- pages that show who is offline want a fresh guild roster (the server limits how often it answers)
        if Page(self.page).guild and C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
        self:Rebuild()
    end

    O:SetScript("OnShow", function(self)
        T.Repixel(self)
        self:Rebuild()
    end)
    O:Hide()
    P.window = O
end

-- Data changed: redraw the open page (nav counts included).
for _, what in ipairs({ "setups", "roster", "settings", "draft" }) do
    P.Listen(what, function() if O and O:IsShown() then O:Rebuild() end end)
end
-- The sort reports every call: only the status and the Setups page care.
P.Listen("sort", function()
    if not (O and O:IsShown()) then return end
    O:Status()
    if O.page == "setups" then O:Rebuild() end
end)
P.On("GROUP_ROSTER_UPDATE", function()
    local s = P.Sort.Progress()
    if O and O:IsShown() and (not s or s.paused) then O:Rebuild() end
end)
-- Guild members log in and out: pages that show it follow, at most once a second.
local guildQueued
P.On("GUILD_ROSTER_UPDATE", function()
    if guildQueued or not (O and O:IsShown() and Page(O.page).guild) then return end
    guildQueued = true
    C_Timer.After(1, function()
        guildQueued = false
        if O and O:IsShown() and Page(O.page).guild then O:Rebuild() end
    end)
end)

function P.OpenWindow(key)
    local scale = FitScale()
    if O and (math.abs(O:GetScale() - scale) > 1e-4 or math.abs(T.Px(O) - O.builtPx) > 1e-6) then
        key = key or O.page
        O:Hide()
        T.Forget(O)
        O = nil
    end
    if not O then Build(scale) end
    O:Show()
    O:Raise()
    T.SnapToPixels(O)
    O:Open(key or O.page)
end

function P.ToggleWindow()
    if O and O:IsShown() then O:Hide() else P.OpenWindow() end
end

T.OnRescale(function()
    if O and O:IsShown() then P.OpenWindow(O.page) end
end)
