-- Builder page: an 8x5 grid of seats and a pool of names (Raid / Roster / Guild sources, class chips).
-- Drag a name onto a seat; drag a seat onto another to swap them, onto the pool to clear it. Click a pool name to
-- fill the selected seat (or the first empty one); double-click a seat to type; right-click a seat to clear it.
-- Seats keep their class colours and show who isn't in your group yet (a coral wash on the left edge, only while
-- you're in one), who is offline (the colour faded: group status, else the guild roster's) and a player seated twice
-- (warn colour on every seat after the first, as the sort keeps the first). Invite asks everyone in the grid who isn't in the group yet.
-- The draft (P.Draft) is session state: { name, src = the saved setup it edits or nil, groups[g][s] = entry or "" }.
-- src is the setup itself, never its row: rows move when others are deleted.
local _, P = ...
local T, W = P.Theme, P.W
local C = T.C
local S = P.Setups

--------------------------------------------------------------------------------
-- Draft
--------------------------------------------------------------------------------
local D = {}
P.Draft = D

local function empty()
    local d = { name = "", groups = {} }
    for g = 1, 8 do d.groups[g] = { "", "", "", "", "" } end
    return d
end

function D.Ensure()
    if not D.cur then D.cur = empty() end
    return D.cur
end

-- What the draft holds, as text; D.Dirty compares it with what was loaded or saved last.
local function fingerprint(d)
    local parts = { P.Trim(d.name) }
    for g = 1, 8 do
        for k = 1, 5 do parts[#parts + 1] = P.Trim(d.groups[g][k]) end
    end
    return table.concat(parts, "\n")
end
local clean = fingerprint(empty())

-- Unsaved work: something would be lost if the draft were replaced now.
function D.Dirty()
    return D.cur ~= nil and fingerprint(D.cur) ~= clean
end

function D.New()
    D.cur = empty()
    clean = fingerprint(D.cur)
    P.Notify("draft")
end

function D.Load(i)
    local s = S.Get(i)
    local d = empty()
    if s then
        d.name, d.src = s.name, s
        for g = 1, 8 do
            for k, n in ipairs(s.groups[g] or {}) do if k <= 5 then d.groups[g][k] = n end end
        end
    end
    D.cur = d
    clean = fingerprint(d)
    P.Notify("draft")
end

function D.FromRaid()
    local s = S.FromRaid()
    if not s then return false end
    local d = D.Ensure()
    for g = 1, 8 do
        for k = 1, 5 do d.groups[g][k] = s.groups[g][k] or "" end
    end
    P.Notify("draft")
    return true
end

function D.Clear()
    local d = D.Ensure()
    for g = 1, 8 do d.groups[g] = { "", "", "", "", "" } end
    P.Notify("draft")
end

function D.Set(g, k, entry)
    D.Ensure().groups[g][k] = S.Entry(entry)
    P.Notify("draft")
end

function D.Swap(g1, k1, g2, k2)
    local gs = D.Ensure().groups
    gs[g1][k1], gs[g2][k2] = gs[g2][k2], gs[g1][k1]
    P.Notify("draft")
end

-- The draft as a setup: empty seats close up (seat order is the order of the filled seats).
function D.ToSetup()
    local d = D.Ensure()
    local s = S.New(P.Trim(d.name) ~= "" and P.Trim(d.name) or nil)
    for g = 1, 8 do
        for k = 1, 5 do
            local n = P.Trim(d.groups[g][k])
            if n ~= "" then s.groups[g][#s.groups[g] + 1] = n end
        end
    end
    return s
end

-- Save: over the setup it was loaded from (renamed if the title changed and the name is free), else as a new one.
-- Returns true, or false + why.
function D.Save()
    local d = D.Ensure()
    local s = D.ToSetup()
    if S.Count(s) == 0 then return false, "the grid is empty" end
    local i = d.src and S.Index(d.src)
    if i then
        local title = s.name
        d.src = s -- before Replace: it redraws the page, which drops a src that's no longer saved
        S.Replace(i, s) -- keeps the old name
        if title and title ~= s.name and not S.Rename(i, title) then
            return false, "another setup is called \"" .. title .. "\" (the players were saved under \"" .. s.name .. "\")"
        end
        d.name = s.name
    else
        return D.SaveAs()
    end
    clean = fingerprint(d)
    P.Notify("draft")
    return true
end

-- Save as new: the setup it was loaded from stays as it was. A taken title gets a number.
function D.SaveAs()
    local d = D.Ensure()
    local s = D.ToSetup()
    if S.Count(s) == 0 then return false, "the grid is empty" end
    s.name = s.name or "Setup"
    d.src = s
    S.Add(s)
    d.name = s.name
    clean = fingerprint(d)
    P.Notify("draft")
    return true
end

-- The raid leader's seat in the grid when it isn't the first filled one of its group (the server seats the leader
-- first): g, k, name. nil when it is, or when the leader isn't in the grid or isn't known (you're not in a group).
function D.LeaderSeat(group)
    if not group.leader then return nil end
    local gs = D.Ensure().groups
    for g = 1, 8 do
        local before = 0
        for k = 1, 5 do
            local entry = gs[g][k]
            if entry ~= "" then
                local m = not P.ClassOf(entry) and P.Plan.Match(group, entry)
                if m and m.name == group.leader then
                    if before == 0 then return nil end
                    return g, k, m.name
                end
                before = before + 1
            end
        end
    end
end

-- Invite buttons (Builder, Roster). A click starts the queue, or stops the one running. The message is worked out
-- when it's shown (P.InviteMsg), so it always says how the queue really ended.
local function Skipped(list)
    if #list == 0 then return nil end
    local parts, full = {}, false
    for i, s in ipairs(list) do
        full = full or s.why ~= "offline"
        if i <= 4 then
            parts[#parts + 1] = s.entry .. (s.why == "clash" and (" (%d share it)"):format(s.n)
                or s.why == "offline" and " (offline)" or " (not known)")
        end
    end
    if #list > 4 then parts[#parts + 1] = ("%d more"):format(#list - 4) end
    return "Skipped " .. table.concat(parts, ", ") .. (full and ": use the full name." or ".")
end

function P.InviteClick(ask, allHere)
    if P.Invite.Busy() then
        P.Invite.Stop("you cancelled")
        return { queue = true, n = 0 }
    end
    local n, skipped = ask()
    if not n then return { "Can't invite: " .. skipped .. ".", C.bad } end
    local skip = Skipped(skipped)
    if n == 0 then return { skip and ("Nobody invited. " .. skip) or allHere, skip and C.warn or C.good } end
    return { queue = true, n = n, skip = skip }
end

-- A message from P.InviteClick -> { text, colour }, or nil.
function P.InviteMsg(m)
    if not (m and m.queue) then return m end
    if P.Invite.Busy() then return { ("Inviting %d player%s…"):format(m.n, m.n == 1 and "" or "s"), C.accent } end
    local last = P.Invite.last
    if not last then return nil end
    return { m.skip and (last.text .. " " .. m.skip) or last.text, (last.ok and not m.skip) and C.good or C.warn }
end

--------------------------------------------------------------------------------
-- Page
--------------------------------------------------------------------------------
local SLOT_H, SLOT_GAP, CARD_HEAD, GAP, POOL_W, NAME_H = 30, 3, 34, 10, 240, 22
-- Not in your group: a coral (bad) wash on the seat's left edge, gone by the seat number. Offline: the name's
-- colour faded.
local GLOW_W, GLOW_A, OFFLINE_A = 14, 0.55, 0.42
local page

-- How a seat's entry reads: { text, color, tip, away (you're in a group and they aren't), offline (group status,
-- else the guild's), id (who it is, for spotting the same player twice) }. Names keep their class colour throughout.
local function Describe(entry, group, inGroup, guild)
    if entry == "" then return { text = "", color = C.disabled } end
    local class = P.ClassOf(entry)
    if class then
        return { text = "Any " .. P.ClassName(class), color = T.Class(class),
            tip = "A seat for any unlisted " .. P.ClassName(class) .. "." }
    end
    local offline = P.GuildOffline(guild, entry)
    local color = T.Class(P.KnownClass(entry))
    if not inGroup then
        return { text = entry, color = color, offline = offline, id = P.Key(entry),
            tip = entry .. (offline and "\nOffline." or "") }
    end
    local m, why, hits = P.Plan.Match(group, entry)
    if m then
        local off = m.online == false
        return { text = m.name, color = T.Class(m.class or P.KnownClass(m.name)), offline = off, id = m.key,
            tip = ("%s\nIn the %s%s"):format(m.name, m.group and ("raid, group " .. m.group) or "group",
                off and ", offline." or ".") }
    end
    if why == "clash" then
        local names = {}
        for i, h in ipairs(hits) do names[i] = h.name end
        return { text = entry, color = C.warn,
            tip = "More than one raider is called " .. entry .. ": " .. table.concat(names, ", ") .. ". Use the full name." }
    end
    return { text = entry, color = color, away = true, offline = offline, id = P.Key(entry),
        tip = "Not in the " .. (IsInRaid() and "raid" or "group") .. "." .. (offline and " Offline." or "") }
end

-- Names for the pool, minus those already in the grid.
local function PoolNames(source)
    local out, seen = {}, {}
    local d = D.Ensure()
    for g = 1, 8 do
        for k = 1, 5 do
            local n = d.groups[g][k]
            if n ~= "" and not P.ClassOf(n) then seen[P.Key(n)] = true end
        end
    end
    local function add(name, class, note, offline)
        name = P.Bare(name or "")
        if name == "" or seen[P.Key(name)] then return end
        seen[P.Key(name)] = true
        out[#out + 1] = { name = name, class = class or P.KnownClass(name), note = note, offline = offline }
    end
    if source == "raid" then
        if IsInRaid() then
            for i = 1, GetNumGroupMembers() do
                local n, _, _, _, _, class = GetRaidRosterInfo(i)
                add(n, class)
            end
        end
    elseif source == "roster" then
        local r = P.db.roster
        for _, key in ipairs(r.order or {}) do add(r.keys[key], nil, key) end
    elseif GetNumGuildMembers then
        local offline = P.db.pool.offline
        for i = 1, GetNumGuildMembers() do
            local n, _, _, _, _, _, _, _, online, _, class = GetGuildRosterInfo(i)
            if n and (online or offline) then add(n, class, nil, not online) end
        end
    end
    -- online first, then offline (guild); alphabetical within each
    table.sort(out, function(a, b)
        if (a.offline or false) ~= (b.offline or false) then return not a.offline end
        return a.name < b.name
    end)
    return out
end

local function Build(f, ctx)
    page = f
    local width = ctx.width - W.PAD_L - W.PAD_R
    local gridW = width - POOL_W - 16
    local cardW = math.floor((gridW - 3 * GAP) / 4)
    local cardH = CARD_HEAD + 5 * (SLOT_H + SLOT_GAP) + 8
    f.source = "raid"
    f.slots = {}

    -- Top bar: title, From raid, New, Clear | Save, Apply
    f.name = W.Input(f, 230, "Setup title")
    f.name:SetPoint("TOPLEFT", W.PAD_L, -20)
    f.name.box:HookScript("OnTextChanged", function(self) D.Ensure().name = self:GetText() end)
    f.name.box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    f.fromRaid = W.Button(f, "From raid", { tip = "Fill the grid with the raid's groups and seats as they are now. Asks first when there are unsaved changes." })
    W.Confirm(f.fromRaid, "From raid", "Discard?", D.FromRaid, D.Dirty)
    f.fromRaid:SetPoint("LEFT", f.name, "RIGHT", 8, 0)
    f.new = W.Button(f, "New", { style = "ghost", tip = "Start a new, empty setup. Asks first when there are unsaved changes." })
    W.Confirm(f.new, "New", "Discard?", D.New, D.Dirty)
    f.new:SetPoint("LEFT", f.fromRaid, "RIGHT", 6, 0)
    f.clear = W.Button(f, "Clear", { style = "ghost", tip = "Empty the grid (keeps the title)." })
    W.Confirm(f.clear, "Clear", "Sure?", D.Clear)
    f.clear:SetPoint("LEFT", f.new, "RIGHT", 6, 0)
    f.apply = W.Button(f, "Apply", { style = "primary", width = 84, tip = "Sort the raid to match the grid.",
        onClick = function()
            local s = D.ToSetup()
            s.name = s.name or "Builder"
            local ok, why = P.Sort.Start(s)
            f.msg = not ok and { "Can't sort: " .. why .. ".", C.bad } or nil
            f:Refresh()
        end })
    f.apply:SetPoint("TOPRIGHT", f, "TOPRIGHT", -W.PAD_R, -20)
    local function Saved(ok, why)
        f.msg = ok and { "Saved \"" .. D.cur.name .. "\".", C.good } or { "Not saved: " .. why .. ".", C.bad }
        f:Refresh()
    end
    f.save = W.Button(f, "Save", { width = 72, tip = "Saves over the setup you're editing, title included.",
        onClick = function() Saved(D.Save()) end })
    f.save:SetPoint("RIGHT", f.apply, "LEFT", -8, 0)
    f.saveAs = W.Button(f, "Save as new", { tip = "Saves the grid as another setup. The one you opened stays as it was.",
        onClick = function() Saved(D.SaveAs()) end })
    f.saveAs:SetPoint("RIGHT", f.save, "LEFT", -8, 0)
    f.invite = W.Button(f, "Invite", { style = "ghost",
        tip = "Invite everyone in the grid who isn't in your group yet. A first name alone needs exactly one character "
            .. "with it in your group, roster or guild. Click again to stop.",
        onClick = function()
            f.msg = P.InviteClick(function() return P.Invite.Setup(D.ToSetup()) end, "Everyone in the grid is already here.")
            f:Refresh()
        end })
    f.invite.alt:SetText("Invite the rest") -- the widest of its texts, so changing them moves nothing
    f.invite:SetPoint("RIGHT", f.saveAs, "LEFT", -8, 0)
    f.editing = T.Text(f, "mono", 10.5, C.dim)
    f.editing:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 2, -8)
    f.msgText = T.Text(f, "medium", 12, C.quiet)
    f.msgText:SetPoint("TOPRIGHT", f.apply, "BOTTOMRIGHT", 0, -9)
    f.msgText:SetJustifyH("RIGHT")

    -- Drag ghost
    local ghost = CreateFrame("Frame", nil, UIParent)
    ghost:SetFrameStrata("TOOLTIP")
    ghost:SetSize(150, 24)
    ghost:Hide()
    T.Box(ghost, 5, C.control, C.accentLine)
    ghost.text = T.Text(ghost, "semibold", 12, C.text)
    ghost.text:SetPoint("LEFT", 9, 0)
    ghost:SetScript("OnUpdate", function(self)
        local x, y = GetCursorPosition()
        local s = UIParent:GetEffectiveScale()
        self:ClearAllPoints()
        self:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / s + 12, y / s - 12)
    end)
    f.ghost = ghost

    local function SlotUnderMouse()
        for _, sl in ipairs(f.slots) do
            if sl:IsVisible() and sl:IsMouseOver() then return sl end
        end
    end
    local function StartDrag(drag, text, color)
        f.drag = drag
        ghost.text:SetText(text)
        ghost.text:SetTextColor(T.RGBA(color or C.text))
        ghost:Show()
    end
    function f:FinishDrag()
        ghost:Hide()
        local drag = self.drag
        self.drag = nil
        if not drag then return end
        local target = SlotUnderMouse()
        if target then
            if drag.slot then
                if drag.slot ~= target then D.Swap(drag.slot.g, drag.slot.k, target.g, target.k) end
            else
                D.Set(target.g, target.k, drag.name)
            end
        elseif drag.slot and self.pool:IsMouseOver() then
            D.Set(drag.slot.g, drag.slot.k, "")
        end
    end
    local function Finish() f:FinishDrag() end

    -- Seat editor (double-click)
    local editor = W.Input(f, 100, "")
    editor:Hide()
    editor.box:SetScript("OnEnterPressed", function(self)
        local sl = editor.slot
        editor:Hide()
        if sl then D.Set(sl.g, sl.k, self:GetText()) end
    end)
    editor.box:SetScript("OnEscapePressed", function() editor:Hide() end)
    editor.box:SetScript("OnEditFocusLost", function() editor:Hide() end)
    f.editor = editor

    -- Grid
    for g = 1, 8 do
        local card = W.Card(f)
        card:SetSize(cardW, cardH)
        card:SetPoint("TOPLEFT", f, "TOPLEFT", W.PAD_L + ((g - 1) % 4) * (cardW + GAP),
            -84 - math.floor((g - 1) / 4) * (cardH + GAP))
        local title = T.Text(card, "caps", 10, C.quiet)
        title:SetPoint("TOPLEFT", 12, -13)
        title:SetText("GROUP " .. g)
        card.count = T.Text(card, "mono", 10.5, C.dim)
        card.count:SetPoint("TOPRIGHT", -12, -12)
        card.count:SetJustifyH("RIGHT")
        f["card" .. g] = card
        for k = 1, 5 do
            local sl = CreateFrame("Button", nil, card)
            sl.g, sl.k = g, k
            sl:SetHeight(SLOT_H)
            sl:SetPoint("TOPLEFT", 6, -CARD_HEAD - (k - 1) * (SLOT_H + SLOT_GAP))
            sl:SetPoint("RIGHT", card, "RIGHT", -6, 0)
            sl.box = T.Box(sl, 5, C.field, C.cardBorder)
            local px = T.Px(sl)
            sl.glow = T.Glow(sl, math.max(5 - px, 1), px, GLOW_W, C.bad, GLOW_A)
            sl.glow:SetShown(false)
            sl.seat = T.Text(sl, "mono", 10, C.disabled)
            sl.seat:SetPoint("LEFT", 8, 0)
            sl.seat:SetText(tostring(k))
            sl.text = T.Text(sl, "semibold", 11.5, C.label)
            sl.text:SetPoint("LEFT", 22, 0)
            sl.text:SetPoint("RIGHT", -6, 0)
            sl:RegisterForDrag("LeftButton")
            sl:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            sl:SetScript("OnDragStart", function(self)
                local n = D.Ensure().groups[self.g][self.k]
                if n == "" then return end
                StartDrag({ slot = self }, self.text:GetText(), self.color)
            end)
            sl:SetScript("OnDragStop", Finish)
            sl:SetScript("OnReceiveDrag", Finish)
            sl:SetScript("OnClick", function(self, button)
                if button == "RightButton" then
                    D.Set(self.g, self.k, "")
                    return
                end
                f.selected = f.selected ~= self and self or nil
                f:Paint()
            end)
            sl:SetScript("OnDoubleClick", function(self)
                -- the double-click's first click selected the seat: typing is the action, not selecting
                f.selected = nil
                f:Paint()
                editor.slot = self
                editor:ClearAllPoints()
                editor:SetAllPoints(self)
                editor:SetFrameLevel(self:GetFrameLevel() + 5)
                editor:Show()
                editor:SetText(D.Ensure().groups[self.g][self.k])
                editor.box:SetFocus()
                editor.box:HighlightText()
            end)
            sl:SetScript("OnEnter", function(self)
                self.hover = true
                f:Paint()
                if self.tip then W.Tip(self, self.tip) end
            end)
            sl:SetScript("OnLeave", function(self)
                self.hover = false
                f:Paint()
                W.HideTip()
            end)
            f.slots[#f.slots + 1] = sl
        end
    end
    f.legend = T.Text(f, "medium", 11.5, C.dim)
    f.legend:SetPoint("TOPLEFT", W.PAD_L, -84 - 2 * cardH - GAP - 14)
    f.legend:SetText("Seats run top to bottom. Empty seats close up. The raid leader always sits first in their group.")
    f.progress = T.Text(f, "mono", 11, C.quiet)
    f.progress:SetPoint("TOPLEFT", f.legend, "BOTTOMLEFT", 0, -8)

    -- Pool
    local pool = W.Card(f)
    pool:SetPoint("TOPLEFT", f, "TOPLEFT", W.PAD_L + gridW + 16, -84)
    pool:SetSize(POOL_W, ctx.height - 84 - 24)
    f.pool = pool
    pool:EnableMouse(true)
    pool:SetScript("OnReceiveDrag", Finish)
    f.sources = W.Segmented(pool, { { "raid", "Raid" }, { "roster", "Roster" }, { "guild", "Guild" } },
        function() return f.source end,
        function(v)
            f.source = v
            f:Refresh()
        end)
    f.sources.minPill = 64
    f.sources:SetPoint("TOPLEFT", 8, -8)
    local chipW = math.floor((POOL_W - 16 - 4) / 3)
    f.chips = {}
    local classes = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
    -- alphabetical by the name shown (so also in other languages), reading left to right, row by row
    table.sort(classes, function(a, b) return P.ClassName(a) < P.ClassName(b) end)
    for i, class in ipairs(classes) do
        local ch = CreateFrame("Button", nil, pool)
        ch:SetSize(chipW, 22)
        ch:SetPoint("TOPLEFT", 8 + ((i - 1) % 3) * (chipW + 2), -46 - math.floor((i - 1) / 3) * 24)
        ch.bg = T.Round(ch, 4, C.hover)
        ch.text = T.Text(ch, "semibold", 11, T.Class(class))
        ch.text:SetPoint("CENTER")
        ch.text:SetText(P.ClassName(class))
        ch.class = class
        ch:RegisterForDrag("LeftButton")
        ch:SetScript("OnDragStart", function(self)
            StartDrag({ name = P.ClassName(self.class) }, "Any " .. P.ClassName(self.class), T.Class(self.class))
        end)
        ch:SetScript("OnDragStop", Finish)
        ch:SetScript("OnClick", function(self) f:Place(P.ClassName(self.class)) end)
        ch:SetScript("OnEnter", function(self)
            W.Tip(self, "A seat for any unlisted " .. P.ClassName(self.class) .. ". Drag it in, or click to fill the selected seat.")
        end)
        ch:SetScript("OnLeave", W.HideTip)
        f.chips[i] = ch
    end
    local listTop = 46 + 3 * 24 + 8
    local rule = pool:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(T.RGBA(C.rowLine))
    T.Hairline(rule)
    rule:SetPoint("TOPLEFT", ctx.px, -listTop + 4)
    rule:SetPoint("TOPRIGHT", -ctx.px, -listTop + 4)
    f.list = W.Scroll(pool, 66)
    f.list:SetPoint("TOPLEFT", 4, -listTop)
    f.list:SetPoint("BOTTOMRIGHT", -4, 6)
    f.list.content:SetWidth(POOL_W - 8)
    f.listEmpty = T.Text(f.list.content, "medium", 12, C.dim)
    f.listEmpty:SetPoint("TOPLEFT", 8, -6)
    f.names = {}

    -- Put a name in the selected seat, else the first empty one.
    function f:Place(name)
        local target = self.selected
        if not target then
            local d = D.Ensure()
            for _, sl in ipairs(self.slots) do
                if d.groups[sl.g][sl.k] == "" then target = sl break end
            end
        end
        if not target then
            self.msg = { "Every seat is taken.", C.warn }
            self:Refresh()
            return
        end
        self.selected = nil
        D.Set(target.g, target.k, name)
    end

    local function NameRow(i)
        local r = CreateFrame("Button", nil, f.list.content)
        r:SetHeight(NAME_H)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * NAME_H)
        r:SetPoint("RIGHT", f.list.content, "RIGHT", -8, 0)
        r.hover = T.Round(r, 4, C.hover)
        r.hover:SetShown(false)
        r.text = T.Text(r, "semibold", 12, C.label)
        r.note = T.Text(r, "mono", 9.5, C.disabled)
        r.note:SetPoint("RIGHT", -6, 0)
        r.note:SetJustifyH("RIGHT")
        -- the name ends where the note (a roster key) starts: a long name truncates instead of running under it
        r.text:SetPoint("LEFT", 8, 0)
        r.text:SetPoint("RIGHT", r.note, "LEFT", -8, 0)
        r:RegisterForDrag("LeftButton")
        r:SetScript("OnDragStart", function(self) StartDrag({ name = self.name }, self.name, self.color) end)
        r:SetScript("OnDragStop", Finish)
        r:SetScript("OnClick", function(self) f:Place(self.name) end)
        r:SetScript("OnEnter", function(self) self.hover:SetShown(true) end)
        r:SetScript("OnLeave", function(self) self.hover:SetShown(false) end)
        return r
    end

    -- Seats: colour, selection, hover. Cheap; runs on hover too.
    function f:Paint()
        local d = D.Ensure()
        local group, inGroup = self.group, self.inGroup
        if not group then group, inGroup = P.ReadGroup() end
        local guild = self.guild or P.GuildState()
        local leadG, leadK = D.LeaderSeat(group)
        local seen = {} -- id -> the first seat with that player (slots run group by group, seat by seat: setup order)
        for _, sl in ipairs(self.slots) do
            local entry = d.groups[sl.g][sl.k]
            local s = Describe(entry, group, inGroup, guild)
            local first = s.id and seen[s.id]
            if first then
                -- the sort keeps the first and flags this one (dupe), so say it here
                s.color = C.warn
                s.tip = ("%s\nAlso in group %d, seat %d: the sort keeps that one and skips this seat."):format(s.text, first.g, first.k)
            elseif s.id then
                seen[s.id] = sl
            end
            if s.away or not inGroup and s.id then
                local state, at = P.Invite.State(entry, group, guild)
                if state == "invited" then s.tip = s.tip .. "\nInvited " .. at .. "." end
            end
            if leadG == sl.g and leadK == sl.k then s.tip = s.tip .. "\nLeads the raid, so will sit first in this group." end
            sl.text:SetText(s.text)
            sl.text:SetTextColor(T.RGBA(s.color, s.offline and OFFLINE_A or nil))
            sl.color, sl.tip = s.color, s.tip
            sl.away, sl.offline, sl.dupe = s.away or false, s.offline or false, first and true or false
            sl.glow:SetShown(sl.away)
            if self.selected == sl then
                -- accent edge only: the fill stays dark so class colours keep their contrast
                sl.box:SetBorder(C.accent)
                sl.box:SetFill(C.control)
            else
                sl.box:SetBorder(sl.hover and C.borderHover or C.cardBorder)
                sl.box:SetFill(sl.hover and C.control or C.field)
            end
        end
        for g = 1, 8 do
            local n = 0
            for k = 1, 5 do if d.groups[g][k] ~= "" then n = n + 1 end end
            self["card" .. g].count:SetText(n .. "/5")
        end
    end

    function f:Refresh()
        local d = D.Ensure()
        if self.draft ~= d then self.draft, self.msg = d, nil end -- another setup: the last one's message is stale
        if not self.name.box:HasFocus() then self.name:SetText(d.name) end
        if d.src and not S.Index(d.src) then d.src = nil end
        local src = d.src
        self.editing:SetText(src and ("editing saved setup · " .. src.name) or "new setup, not saved yet")
        local m = P.InviteMsg(self.msg)
        self.msgText:SetText(m and m[1] or "")
        self.msgText:SetTextColor(T.RGBA(m and m[2] or C.quiet))
        local inRaid = IsInRaid()
        self.fromRaid:SetActive(inRaid)
        self.apply:SetActive(inRaid and not P.Sort.Busy())
        self.saveAs:SetActive(src ~= nil)
        local named, entries = false, {}
        for g = 1, 8 do
            for k = 1, 5 do
                local n = d.groups[g][k]
                if n ~= "" and not P.ClassOf(n) then named = true; entries[#entries + 1] = n end
            end
        end
        self.group, self.inGroup = P.ReadGroup()
        self.guild = P.GuildState()
        local busy = P.Invite.Busy()
        local progress = P.Invite.Progress(entries, self.group, self.inGroup, self.guild)
        self.invite:SetText(busy and "Stop invites" or progress and "Invite the rest" or "Invite")
        self.invite:SetActive(named or busy)
        self.progress:SetText(named and progress or "")
        local lg, lk, leader = D.LeaderSeat(self.group)
        self.legend:SetText(lg and ("%s leads the raid, so will sit first in group %d, not in seat %d. The others shift down."):format(leader, lg, lk)
            or "Seats run top to bottom. Empty seats close up. The raid leader always sits first in their group.")
        self.legend:SetTextColor(T.RGBA(lg and C.warn or C.dim))
        self:Paint()
        self.sources:Refresh()
        for _, ch in ipairs(self.chips) do ch.text:SetTextColor(T.RGBA(T.Class(ch.class))) end
        local names = PoolNames(self.source)
        for i, p in ipairs(names) do
            local r = self.names[i] or NameRow(i)
            self.names[i] = r
            r.name = p.name
            r.color = T.Class(p.class)
            r.text:SetText(p.name)
            -- offline: the class colour, strongly faded (still tells the class apart, clearly not here)
            r.text:SetTextColor(T.RGBA(r.color, p.offline and 0.42 or 1))
            r.offline = p.offline
            r.note:SetText(p.note or "")
            r:Show()
        end
        for i = #names + 1, #self.names do self.names[i]:Hide() end
        self.listEmpty:SetShown(#names == 0)
        self.listEmpty:SetText(self.source == "roster" and (#(P.db.roster.order or {}) == 0 and "No roster imported." or "Everyone on the roster is placed.")
            or self.source == "guild" and "Nobody left online." or (inRaid and "Everyone in the raid is placed." or "You're not in a raid."))
        self.list:SetContentHeight(#names * NAME_H + 6)
    end
    f:SetScript("OnHide", function(self)
        self.ghost:Hide()
        self.drag = nil
        self.editor:Hide()
    end)
end

P.AddPage({
    key = "builder", name = "Builder", icon = "Builder",
    title = "Builder", subtitle = "Lay out groups and seats by hand, then save or apply.",
    hint = "Drag names into seats. Double-click a seat to type, right-click to clear.", guild = true,
    Build = Build,
    Refresh = function(f) f:Refresh() end,
})
