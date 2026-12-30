-- The window: Xlibris's shared frame with Placecard's pages and the sort's status in the sidebar's foot. Pages register
-- with P.AddPage(def):
--   def = { key, name, icon, title, subtitle, hint, Build(frame, ctx), Refresh(frame), Reset(), resetTip,
--           guild = true (shows guild online state: redrawn on guild updates) }
--   ctx = { width = body width, height = body height, px = one pixel }
-- P.OpenWindow(key), P.ToggleWindow(), P.ShowText(title, text, note) (a copy panel over the page).
local ADDON, P = ...
local T, W = P.Theme, P.W
local C = T.C

local WIN_W, WIN_H = 1440, 860

P.PAGES = {}
function P.AddPage(def) P.PAGES[#P.PAGES + 1] = def end
local function Page(key)
    for _, def in ipairs(P.PAGES) do if def.key == key then return def end end
end

local O -- the window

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
local function Build(window, ctx)
    O = window
    W.Confirm(O.resetPage, "Reset page", "Sure? Reset", function()
        local def = Page(O.page)
        if def and def.Reset then def.Reset() end
    end)
    O.resetPage:HookScript("OnEnter", function(self)
        local def = Page(O.page)
        W.Tip(self, def and def.resetTip)
    end)
    for _, def in ipairs(P.PAGES) do def.Build(O.pages[def.key], ctx) end
    O.copy = BuildCopy(O.body)

    function O:Rebuild()
        if not self:IsShown() then return end
        local key = self.page
        if not Page(key) then return end
        local def = Page(key)
        local idx = self:Paint(key)
        for i, d in ipairs(P.PAGES) do self.nav[i].count:SetText(d.Count and d.Count() or "") end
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
    P.window = O
end

local win
local function Window()
    -- made on first use: every page has registered by then
    win = win or W.Window({
        global = "PlacecardWindow", width = WIN_W, height = WIN_H, group = "RAID SETUPS", version = P.version,
        pages = P.PAGES, build = Build, reopen = function(page) P.OpenWindow(page) end,
    })
    return win:Get()
end

-- Data changed: redraw the open page (nav counts included).
for _, what in ipairs({ "setups", "roster", "settings", "draft" }) do
    P.Listen(what, function() if O and O:IsShown() then O:Rebuild() end end)
end
-- The sort reports every call: only the status and the Setups page care. The Builder redraws at the end (its Apply is
-- off while a sort runs).
P.Listen("sort", function(report)
    if not (O and O:IsShown()) then return end
    O:Status()
    if O.page == "setups" or (report and O.page == "builder") then O:Rebuild() end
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
    Window()
    O:Show()
    O:Raise()
    T.SnapToPixels(O)
    O:Open(key or O.page)
end

function P.ToggleWindow()
    if O and O:IsShown() then O:Hide() else P.OpenWindow() end
end

Xlibris.Register(ADDON, { open = function() P.OpenWindow() end })
