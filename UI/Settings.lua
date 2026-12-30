-- Options page (every behaviour has a switch; changes apply at once) and About page.
local _, P = ...
local T, W = P.Theme, P.W
local C = T.C

local ROW_H, LABEL_W = 64, 460

local INTERVALS = { { 0.3, "0.3 s" }, { 0.5, "0.5 s" }, { 0.8, "0.8 s" }, { 1.2, "1.2 s" } }

local SECTIONS = {
    { title = "Sorting", rows = {
        { path = "sort.seats", title = "Sort seats",
          desc = "Put every player in their seat, not just their group. Off: groups only, with fewer moves." },
        { path = "sort.interval", title = "Time between moves", segments = INTERVALS,
          desc = "How long Placecard waits between moves. Slower is gentler on the server; a 40-man takes about 40 moves." },
        { path = "sort.chat", title = "Chat report",
          desc = "One line in chat when a sort ends, plus a line per problem. The Setups page always has the full report." },
        { path = "sort.resume", title = "Finish after combat",
          desc = "Combat pauses a sort, and it goes on once everyone is out (it gives up after 5 minutes of fighting). Off: combat ends it." },
    } },
    { title = "Builder", rows = {
        { path = "ui.classColors", title = "Class colours",
          desc = "Names in their class colour in the Builder, the roster and the pool." },
        { path = "pool.offline", title = "Offline guild members",
          desc = "List offline guild members in the Builder's Guild pool too." },
        { path = "ui.applyOpens", title = "Open on Apply",
          desc = "Apply on the Setups page also opens that setup in the Builder. Off: you stay on the Setups page." },
    } },
    { title = "Invites", rows = {
        { path = "invite.convert", title = "Convert to raid",
          desc = "Turn your party into a raid as soon as the first invite is accepted, so the whole roster fits." },
        { path = "invite.skipOffline", title = "Skip offline guild members",
          desc = "Don't invite guild members who are offline. The page says who was skipped." },
    } },
}

function P.ResetOptions()
    for _, part in ipairs({ "sort", "ui", "pool", "invite" }) do
        P.db[part] = {}
        for k, v in pairs(P.defaults[part]) do P.db[part][k] = v end
    end
    P.Notify("settings")
end

local function OptionRow(card, i, def, width, px)
    local row = CreateFrame("Button", nil, card)
    row:SetSize(width, ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    if i > 1 then W.RowRule(row, px) end
    row.label = T.Text(row, "semibold", 13, C.label)
    row.label:SetPoint("TOPLEFT", 18, -14)
    row.label:SetText(def.title)
    row.desc = T.Text(row, "medium", 11.5, C.dim)
    row.desc:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -5)
    row.desc:SetWidth(LABEL_W)
    row.desc:SetWordWrap(true)
    row.desc:SetText(def.desc)
    if def.segments then
        local opts = {}
        for j, s in ipairs(def.segments) do opts[j] = { s[1], s[2] } end
        row.seg = W.Segmented(row, opts, function() return P.Setting(def.path) end, function(v) P.Set(def.path, v) end)
        row.seg:SetPoint("RIGHT", -18, 0)
    else
        row.switch = W.Switch(row)
        row.switch:SetPoint("RIGHT", -18, 0)
        row:SetScript("OnClick", function() P.Set(def.path, not P.Setting(def.path)) end)
    end
    row:SetScript("OnEnter", function(self) self.label:SetTextColor(T.RGBA(C.text)) end)
    row:SetScript("OnLeave", function(self) self.label:SetTextColor(T.RGBA(C.label)) end)
    function row:Refresh()
        if self.seg then self.seg:Refresh() else self.switch:SetOn(P.Setting(def.path) and true or false) end
    end
    return row
end

local function BuildOptions(f, ctx)
    local scroll = W.Scroll(f)
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT")
    local body = scroll.content
    body:SetWidth(ctx.width)
    local width = ctx.width - W.PAD_L - W.PAD_R
    f.rows = {}
    local y = -22
    for n, sec in ipairs(SECTIONS) do
        W.Heading(body, n, sec.title):Place(y)
        y = y - 26
        local card = W.Card(body)
        card:SetPoint("TOPLEFT", W.PAD_L, y)
        card:SetSize(width, #sec.rows * ROW_H)
        for i, def in ipairs(sec.rows) do f.rows[#f.rows + 1] = OptionRow(card, i, def, width, ctx.px) end
        y = y - #sec.rows * ROW_H - 30
    end
    scroll:SetContentHeight(-y)
    function f:Refresh()
        for _, row in ipairs(self.rows) do row:Refresh() end
    end
end

local function BuildAbout(f, ctx)
    local scroll = W.Scroll(f)
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT")
    local body = scroll.content
    body:SetWidth(ctx.width)
    local width = ctx.width - W.PAD_L - W.PAD_R
    local L = T.Code(C.label)
    local y = -22
    W.Heading(body, 1, "What it does"):Place(y)
    y = y - 26
    local fs = T.Text(body, "medium", 13, C.quiet)
    fs:SetPoint("TOPLEFT", W.PAD_L, y)
    fs:SetWidth(math.min(width, 680))
    fs:SetWordWrap(true)
    fs:SetSpacing(4)
    fs:SetText("Placecard sorts your raid to match a setup: " .. L .. "every player in their group and in their seat|r. "
        .. "A seat is a player's place in the group's list, top to bottom. The server only lets two players trade places "
        .. "when they're in different groups, so seats inside a group are sorted through someone in another group. "
        .. "One move at a time, each one checked before the next.")
    y = y - 96

    local function Table(entries, mono)
        local card = W.Card(body)
        card:SetPoint("TOPLEFT", W.PAD_L, y)
        card:SetSize(width, #entries * 44)
        for i, e in ipairs(entries) do
            local k = T.Text(card, mono and "mono" or "semibold", mono and 12 or 13, C.text)
            k:SetPoint("TOPLEFT", 18, -(i - 1) * 44 - 15)
            k:SetText(e[1])
            local v = T.Text(card, "medium", 13, C.quiet)
            v:SetPoint("TOPLEFT", 18 + 170, -(i - 1) * 44 - 15)
            v:SetText(e[2])
            if i > 1 then
                local t = card:CreateTexture(nil, "ARTWORK")
                t:SetColorTexture(T.RGBA(C.rowLine))
                T.Hairline(t)
                t:SetPoint("TOPLEFT", ctx.px, -(i - 1) * 44)
                t:SetPoint("TOPRIGHT", -ctx.px, -(i - 1) * 44)
            end
        end
        y = y - #entries * 44 - 30
    end
    W.Heading(body, 2, "Commands"):Place(y)
    y = y - 26
    Table({ { "/placecard", "Opens this window." }, { "/pc", "Same thing." }, { "/pc stop", "Stops a sort or invites in progress." } }, true)
    W.Heading(body, 3, "Good to know"):Place(y)
    y = y - 26
    Table({
        { "Raid leader", "Always sits first in their group: the server keeps them at the top." },
        { "Names", "Full \"First Surname\". A first name alone works when only one raider has it." },
        { "Not in the setup", "Raiders the setup doesn't name stay where they are when there's room." },
        { "Combat", "Nobody is moved while anyone is in combat. A sort waits it out, or ends there (Options)." },
    })
    scroll:SetContentHeight(-y)
    function f:Refresh() end
end

P.AddPage({
    key = "options", name = "Options", icon = "Options",
    title = "Options", subtitle = "How Placecard sorts, builds and invites.",
    hint = "Changes apply at once.",
    Build = BuildOptions,
    Refresh = function(f) f:Refresh() end,
    Reset = P.ResetOptions,
    resetTip = "Every option back to its default. Setups and the roster are kept.",
})

P.AddPage({
    key = "about", name = "About", icon = "About",
    title = "About", subtitle = "Raid setups to the seat.",
    hint = "Placecard · MIT",
    Build = BuildAbout,
    Refresh = function(f) f:Refresh() end,
})
