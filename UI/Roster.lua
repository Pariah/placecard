-- Roster page: import KEY-Name pairs, see who of them is here, invited or offline, invite the rest, copy it, clear it.
local _, P = ...
local T, W = P.Theme, P.W
local C = T.C
local S = P.Setups

local ROW_H = 30

local function Build(f, ctx)
    local scroll = W.Scroll(f)
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT")
    local body = scroll.content
    body:SetWidth(ctx.width)
    f.scroll, f.body = scroll, body
    local width = ctx.width - W.PAD_L - W.PAD_R

    -- 01 Import
    f.h1 = W.Heading(body, 1, "Import roster")
    f.imp = W.Card(body)
    f.imp:SetSize(width, 10)
    f.title = W.Input(f.imp, 280, "Title (optional)")
    f.title:SetPoint("TOPLEFT", 18, -18)
    f.paste = W.TextArea(f.imp, "PROTWARR1-Midori One,HPALA1-Happyjoe,...")
    f.paste:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -10)
    f.paste:SetPoint("RIGHT", f.imp, "RIGHT", -18, 0)
    f.paste:SetHeight(84)
    f.importB = W.Button(f.imp, "Import roster", { style = "primary", height = 30, onClick = function()
        local n, skipped = S.ImportRoster(f.paste:GetText(), f.title:GetText())
        if n == 0 then
            f.msg = { "Nothing to import. Expected KEY-Name pairs, e.g. PROTWARR1-Midori One.", C.bad }
        else
            f.msg = { ("Roster imported: %d players. It replaces the previous one."):format(n), C.good }
            if #skipped > 0 then
                f.msg = { f.msg[1] .. ("  Skipped %d without a key: %s."):format(#skipped, table.concat(skipped, ", ", 1, math.min(5, #skipped))), C.warn }
            end
            f.paste:SetText("")
            f.title:SetText("")
            f.paste.box:ClearFocus()
        end
        f:Refresh()
    end })
    f.importB:SetPoint("TOPLEFT", f.paste, "BOTTOMLEFT", 0, -12)
    f.help = T.Text(f.imp, "medium", 11.5, C.dim)
    f.help:SetPoint("LEFT", f.importB, "RIGHT", 16, 0)
    f.help:SetText("KEY-Name, separated by commas or one per line. The keys are yours; names are what the Builder offers.")
    f.impMsg = T.Text(f.imp, "medium", 12, C.quiet)
    f.impMsg:SetWordWrap(true)
    f.impMsg:SetPoint("TOPLEFT", f.importB, "BOTTOMLEFT", 0, -12)
    f.impMsg:SetPoint("RIGHT", f.imp, "RIGHT", -18, 0)

    -- 02 Current roster
    f.h2 = W.Heading(body, 2, "Current roster")
    f.clear = W.Button(body, "Clear", { style = "ghost", height = 26 })
    W.Confirm(f.clear, "Clear", "Sure?", S.ClearRoster)
    f.copy = W.Button(body, "Copy", { style = "ghost", height = 26, tip = "The roster as KEY-Name text.",
        onClick = function()
            local r = P.db.roster
            local parts = {}
            for _, k in ipairs(r.order or {}) do parts[#parts + 1] = k .. "-" .. (r.keys[k] or "") end
            P.ShowText("Roster" .. (r.title and (": " .. r.title) or ""), table.concat(parts, ","))
        end })
    f.invite = W.Button(body, "Invite roster", { style = "primary", height = 26,
        tip = "Invite everyone on the roster who isn't in your group yet. Click again to stop.",
        onClick = function() f.listMsg = P.InviteClick(P.Invite.Roster, "Everyone on the roster is already here."); f:Refresh() end })
    f.invite.alt:SetText("Invite the rest") -- the widest of its texts, so changing them moves nothing
    f.clear:SetPoint("RIGHT", body, "TOPRIGHT", -W.PAD_R, 0)
    f.copy:SetPoint("RIGHT", f.clear, "LEFT", -6, 0)
    f.invite:SetPoint("RIGHT", f.copy, "LEFT", -6, 0)

    f.list = W.Card(body)
    f.list:SetSize(width, ROW_H)
    f.info = T.Text(f.list, "semibold", 13, C.label)
    f.info:SetPoint("TOPLEFT", 18, -14)
    f.infoMeta = T.Text(f.list, "mono", 10.5, C.dim)
    f.infoMeta:SetPoint("LEFT", f.info, "RIGHT", 12, 0)
    f.listText = T.Text(f.list, "medium", 12, C.quiet)
    f.listText:SetPoint("TOPRIGHT", -18, -15)
    f.listText:SetJustifyH("RIGHT")
    local cols = { { "KEY", 18 }, { "NAME", 18 + width * 0.26 }, { "STATUS", 18 + width * 0.70 } }
    f.heads = {}
    for i, c in ipairs(cols) do
        local h = T.Text(f.list, "caps", 9.5, C.dim)
        h:SetPoint("TOPLEFT", c[2], -46)
        h:SetText(c[1])
        f.heads[i] = h
    end
    f.rows = {}
    local function Row(i)
        local r = CreateFrame("Frame", nil, f.list)
        r:SetSize(width, ROW_H)
        r:SetPoint("TOPLEFT", 0, -64 - (i - 1) * ROW_H)
        if i % 2 == 0 then
            local s = T.Fill(r, C.stripe, "BACKGROUND", 2)
            s:SetPoint("TOPLEFT", ctx.px, 0)
            s:SetPoint("BOTTOMRIGHT", -ctx.px, 0)
        end
        r.key = T.Text(r, "mono", 11.5, C.accent)
        r.key:SetPoint("LEFT", cols[1][2], 0)
        r.name = T.Text(r, "semibold", 12.5, C.label)
        r.name:SetPoint("LEFT", cols[2][2], 0)
        r.state = T.Text(r, "medium", 12, C.dim)
        r.state:SetPoint("LEFT", cols[3][2], 0)
        return r
    end

    function f:Refresh()
        local m = self.msg
        self.impMsg:SetText(m and m[1] or "")
        self.impMsg:SetTextColor(T.RGBA(m and m[2] or C.quiet))
        local lm = P.InviteMsg(self.listMsg)
        self.listText:SetText(lm and lm[1] or "")
        self.listText:SetTextColor(T.RGBA(lm and lm[2] or C.quiet))
        local r = P.db.roster
        local order = r.order or {}
        local n = #order
        self.info:SetText(n > 0 and (r.title or "Roster") or "No roster yet")
        local group, inGroup = P.ReadGroup()
        local guild = P.GuildState()
        local progress = P.Invite.Progress(S.RosterNames(), group, inGroup, guild)
        self.infoMeta:SetText(n > 0 and (("%d players · %s"):format(n, progress
            or r.t and ("imported " .. date("%d/%m %H:%M", r.t)) or "")) or "Import one above.")
        self.copy:SetActive(n > 0)
        self.clear:SetActive(n > 0)
        local busy = P.Invite.Busy()
        self.invite:SetText(busy and "Stop invites" or progress and "Invite the rest" or "Invite roster")
        self.invite:SetActive(n > 0 or busy)
        for _, h in ipairs(self.heads) do h:SetShown(n > 0) end
        local LOOK = { here = C.good, offline = C.warn, invited = C.accent, away = C.bad }
        for i, key in ipairs(order) do
            local row = self.rows[i] or Row(i)
            self.rows[i] = row
            local name = r.keys[key] or ""
            local state, x = P.Invite.State(name, group, guild)
            local m2 = (state == "here" or state == "offline") and x or nil
            row.key:SetText(key)
            row.name:SetText(name)
            row.name:SetTextColor(T.RGBA(T.Class(m2 and m2.class or P.KnownClass(name))))
            local text, color
            if state == "here" then
                text = m2.group and ("group " .. m2.group) or "in the group"
            elseif state == "offline" then
                text = m2 and m2.group and ("offline, group " .. m2.group) or "offline"
            elseif state == "invited" then
                text = "invited " .. x
            elseif inGroup then
                text = "not here"
            else
                text, color = "–", C.disabled
            end
            row.state:SetText(text)
            row.state:SetTextColor(T.RGBA(color or LOOK[state]))
            row:Show()
        end
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        self:Layout()
        C_Timer.After(0, function() if self:IsShown() then self:Layout() end end)
    end

    function f:Layout()
        local y = -22
        self.h1:Place(y)
        y = y - 26
        self.imp:ClearAllPoints()
        self.imp:SetPoint("TOPLEFT", self.body, "TOPLEFT", W.PAD_L, y)
        local msgH = self.impMsg:GetText() ~= "" and (self.impMsg:GetStringHeight() + 12) or 0
        local impH = 18 + 30 + 10 + 84 + 12 + 30 + msgH + 18
        self.imp:SetHeight(math.ceil(impH))
        y = y - impH - 30
        self.h2:Place(y)
        self.clear:ClearAllPoints()
        self.clear:SetPoint("RIGHT", self.body, "TOPRIGHT", -W.PAD_R, y - 6)
        self.h2:Reserve(self.clear:GetWidth() + self.copy:GetWidth() + self.invite:GetWidth() + 12)
        y = y - 26
        self.list:ClearAllPoints()
        self.list:SetPoint("TOPLEFT", self.body, "TOPLEFT", W.PAD_L, y)
        local n = #(P.db.roster.order or {})
        local listH = n > 0 and (64 + n * ROW_H + 8) or 44
        self.list:SetHeight(listH)
        y = y - listH - 24
        self.scroll:SetContentHeight(-y)
    end
end

P.AddPage({
    key = "roster", name = "Roster", icon = "Roster",
    title = "Roster", subtitle = "Who's signed up: KEY-Name pairs from your sheet.",
    hint = "Invites go out four at a time.", guild = true,
    Build = Build,
    Refresh = function(f) f:Refresh() end,
    Count = function() local n = #(P.db.roster.order or {}); return n > 0 and tostring(n) or "" end,
})
