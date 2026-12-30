-- Setups page: import (one or many via #Title), the saved list (Apply, Edit, Duplicate, Export, Rename, Delete), Save current raid,
-- and the last sort (progress while it runs, then the report).
local _, P = ...
local T, W = P.Theme, P.W
local C = T.C
local S = P.Setups

local ROW_H = 56
local SHOWN, MORE_H = 5, 46 -- rows before "More", and the height of its line
local page, ctx

local function when(t) return t and date("%d/%m %H:%M", t) or nil end

local function Meta(setup)
    local parts = { ("%d players"):format(S.Count(setup)) }
    local groups = 0
    for g = 1, 8 do if #(setup.groups[g] or {}) > 0 then groups = groups + 1 end end
    parts[#parts + 1] = ("%d groups"):format(groups)
    if setup.used then parts[#parts + 1] = "used " .. when(setup.used) end
    return table.concat(parts, " · ")
end

-- The saved list as shown: Z to A by name, so setups named by date (2026-12-30) run newest first. A copy: the saved
-- order itself stays as it is.
local function Sorted()
    local out, key = {}, {}
    for i, s in ipairs(S.List()) do out[i], key[s] = s, P.Fold(s.name) end
    table.sort(out, function(a, b)
        if key[a] ~= key[b] then return key[a] > key[b] end
        return a.name > b.name
    end)
    return out
end

-- A wrapped text block that lays out by its measured height.
local function Para(parent, face, size, color)
    local fs = T.Text(parent, face, size, color)
    fs:SetWordWrap(true)
    fs:SetSpacing(3)
    return fs
end

--------------------------------------------------------------------------------
-- Saved setup rows
--------------------------------------------------------------------------------
local function CloseRename(row)
    row.renaming = false
    row.rename.box:ClearFocus()
    row.rename:Hide()
    row.name:Show()
    row.meta:Show()
end

local function EndRename(row, save)
    if not row.renaming then return end
    local i = S.Index(row.setup)
    if save and i then
        local name = row.rename:GetText()
        if not S.Rename(i, name) then
            local taken = P.Trim(name) ~= "" and P.Trim(name) ~= row.setup.name
            page.notice = { taken and ("A setup called \"" .. P.Trim(name) .. "\" already exists.") or "A setup needs a name.", C.bad }
        end
    end
    CloseRename(row)
    page:Refresh()
end

local function StartRename(row)
    for _, other in ipairs(page.rows) do if other ~= row then EndRename(other, false) end end
    row.renaming = true
    row.name:Hide()
    row.meta:Hide()
    row.rename:SetText(row.setup.name)
    row.rename:Show()
    row.rename.box:SetFocus()
    row.rename.box:HighlightText()
end

local function Row(parent, i)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_H)
    if i > 1 then W.RowRule(row, ctx.px) end
    row.name = T.Text(row, "semibold", 13.5, C.label)
    row.name:SetPoint("TOPLEFT", 18, -12)
    row.meta = T.Text(row, "mono", 10.5, C.dim)
    row.meta:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -5)
    row.rename = W.Input(row, 360, "Setup name")
    row.rename:SetPoint("LEFT", 12, 0)
    row.rename:Hide()
    row.rename.box:SetScript("OnEnterPressed", function() EndRename(row, true) end)
    row.rename.box:SetScript("OnEscapePressed", function() EndRename(row, false) end)

    local function setup() return row.setup end
    row.apply = W.Button(row, "Apply", { style = "primary", height = 28,
        tip = "Sort the raid to match this setup, and open it in the Builder (Options). Asks first when the Builder holds unsaved changes." })
    W.Confirm(row.apply, "Apply", "Discard?", function()
        local s = setup()
        page.notice = nil
        local ok, why = P.Sort.Start(s)
        if ok and P.db.ui.applyOpens then
            P.Draft.Load(S.Index(s))
            return P.OpenWindow("builder")
        end
        -- refused: stay here with the reason, the draft untouched
        if not ok then page.notice = { "Can't sort: " .. why .. ".", C.bad } end
        page:Refresh()
    end, function() return P.db.ui.applyOpens and P.Draft.Dirty() end)
    row.edit = W.Button(row, "Edit", { height = 28,
        tip = "Open it in the Builder. Asks first when the Builder holds unsaved changes." })
    W.Confirm(row.edit, "Edit", "Discard?", function()
        P.Draft.Load(S.Index(row.setup))
        P.OpenWindow("builder")
    end, function() return P.Draft.Dirty() end)
    row.dup = W.Button(row, "Duplicate", { style = "ghost", height = 28,
        tip = "Makes a copy, ready to rename. This one stays as it is.",
        onClick = function()
            local copy = S.Duplicate(S.Index(row.setup))
            for _, other in ipairs(page.rows) do
                if copy and other.setup == copy and other:IsShown() then StartRename(other) end
            end
        end })
    row.export = W.Button(row, "Export", { style = "ghost", height = 28,
        onClick = function()
            local s = setup()
            P.ShowText("Export: " .. s.name, S.Export(s, true), "Ctrl+C copies it. Import it anywhere Placecard runs.")
        end })
    row.renameB = W.Button(row, "Rename", { style = "ghost", height = 28,
        onClick = function() StartRename(row) end })
    row.delete = W.Button(row, "Delete", { style = "ghost", height = 28, tip = "Click twice to delete." })
    W.Confirm(row.delete, "Delete", "Sure?", function() S.Delete(S.Index(row.setup)) end)
    row.delete:SetPoint("RIGHT", -14, 0)
    row.renameB:SetPoint("RIGHT", row.delete, "LEFT", -6, 0)
    row.export:SetPoint("RIGHT", row.renameB, "LEFT", -6, 0)
    row.dup:SetPoint("RIGHT", row.export, "LEFT", -6, 0)
    row.edit:SetPoint("RIGHT", row.dup, "LEFT", -6, 0)
    row.apply:SetPoint("RIGHT", row.edit, "LEFT", -6, 0)
    row.name:SetPoint("TOPRIGHT", row.apply, "TOPLEFT", -12, 2) -- level with its TOPLEFT, so a long name truncates
    function row:Set(s)
        if self.setup ~= s then
            -- the list moved: an open rename or a "Sure?" was about another setup
            if self.renaming then CloseRename(self) end
            self.delete:Disarm()
            self.edit:Disarm()
            self.apply:Disarm()
        end
        self.setup = s
        self.name:SetText(s.name)
        self.meta:SetText(Meta(s))
        self.apply:SetActive(not P.Sort.Busy())
    end
    return row
end

--------------------------------------------------------------------------------
-- Build
--------------------------------------------------------------------------------
local function Build(f, c)
    page, ctx = f, c
    local scroll = W.Scroll(f)
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT")
    local body = scroll.content
    body:SetWidth(c.width)
    f.scroll, f.body = scroll, body
    local width = c.width - W.PAD_L - W.PAD_R
    f.cardW = width

    -- 01 Import
    f.h1 = W.Heading(body, 1, "Import")
    local imp = W.Card(body)
    imp:SetSize(width, 10)
    f.imp = imp
    f.title = W.Input(imp, 280, "Title (optional)")
    f.title:SetPoint("TOPLEFT", 18, -18)
    f.paste = W.TextArea(imp, "1-Ben Forcer,Pariah Xlsx,Vai Pink,...,2-Blayne Ashbringer,...")
    f.paste:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -10)
    f.paste:SetPoint("RIGHT", imp, "RIGHT", -18, 0)
    f.paste:SetHeight(104)
    f.importB = W.Button(imp, "Import", { style = "primary", height = 30, width = 96, onClick = function()
        local added, replaced, warn = S.Import(f.paste:GetText(), f.title:GetText())
        local msg
        if added + replaced == 0 then
            msg = { "Nothing to import. Expected 1-Name,Name,2-Name,...", C.bad }
        else
            local what = ("Imported %d setup%s"):format(added + replaced, added + replaced == 1 and "" or "s")
            if replaced > 0 then what = what .. (" (%d replaced a saved one of the same name)"):format(replaced) end
            msg = { what .. ".", C.good }
            f.paste:SetText("")
            f.title:SetText("")
            f.paste.box:ClearFocus()
        end
        if #warn > 0 then msg = { msg[1] .. "  " .. table.concat(warn, "; ") .. ".", C.warn } end
        f.importMsg = msg
        f:Refresh()
    end })
    f.importB:SetPoint("TOPLEFT", f.paste, "BOTTOMLEFT", 0, -12)
    f.help = Para(imp, "medium", 11.5, C.dim)
    f.help:SetPoint("TOPLEFT", f.importB, "TOPRIGHT", 16, -1)
    f.help:SetPoint("RIGHT", imp, "RIGHT", -18, 0)
    f.help:SetText("\"N-\" starts group N; up to 5 names per group, in seat order. A class name (Warrior) is a seat "
        .. "for any unlisted raider of that class. #Title starts another setup, so one paste can hold several.")
    f.impMsg = Para(imp, "medium", 12, C.quiet)
    f.impMsg:SetPoint("TOPLEFT", f.importB, "BOTTOMLEFT", 0, -12)
    f.impMsg:SetPoint("RIGHT", imp, "RIGHT", -18, 0)

    -- 02 Saved setups
    f.h2 = W.Heading(body, 2, "Saved setups")
    f.saveRaid = W.Button(body, "Save current raid", { style = "ghost", height = 26,
        tip = "Saves the raid's groups and seats as they are now.",
        onClick = function()
            if not S.SaveRaid() then page.notice = { "You're not in a raid.", C.bad } end
            page:Refresh()
        end })
    f.saved = W.Card(body)
    f.saved:SetSize(width, ROW_H)
    f.empty = T.Text(f.saved, "medium", 12.5, C.dim)
    f.empty:SetPoint("LEFT", 18, 0)
    f.empty:SetText("No setups yet. Paste one above, or save the current raid.")
    f.rows = {}
    f.more = W.Button(f.saved, "More", { style = "ghost", height = 28, onClick = function()
        f.showAll = not f.showAll
        f:Refresh()
    end })
    f.more:SetPoint("BOTTOM", 0, (MORE_H - 28) / 2)
    f.notice = (P.setAside or 0) > 0 and { ("%d saved item%s couldn't be read and %s set aside (kept in PlacecardDB.damaged)."):format(
        P.setAside, P.setAside == 1 and "" or "s", P.setAside == 1 and "was" or "were"), C.warn } or nil

    -- 03 Last sort
    f.h3 = W.Heading(body, 3, "Last sort")
    f.last = W.Card(body)
    f.last:SetSize(width, 60)
    f.lastHead = T.Text(f.last, "bold", 13.5, C.label)
    f.lastHead:SetPoint("TOPLEFT", 18, -16)
    f.lastMeta = T.Text(f.last, "mono", 10.5, C.dim)
    f.lastMeta:SetPoint("TOPLEFT", f.lastHead, "BOTTOMLEFT", 0, -6)
    f.lastBody = Para(f.last, "medium", 12, C.quiet)
    f.lastBody:SetPoint("TOPLEFT", f.lastMeta, "BOTTOMLEFT", 0, -10)
    f.lastBody:SetPoint("RIGHT", f.last, "RIGHT", -18, 0)
    f.stop = W.Button(f.last, "Stop", { style = "ghost", height = 28, onClick = function() P.Sort.Stop("stopped by you") end })
    f.stop:SetPoint("TOPRIGHT", -14, -14)

    function f:Refresh()
        -- import message
        local m = self.importMsg
        self.impMsg:SetText(m and m[1] or "")
        self.impMsg:SetTextColor(T.RGBA(m and m[2] or C.quiet))

        -- saved rows
        local list = Sorted()
        local n = self.showAll and #list or math.min(#list, SHOWN)
        self.shown = n
        for i = 1, n do
            local row = self.rows[i]
            if not row then
                row = Row(self.saved, i)
                self.rows[i] = row
            end
            row:Set(list[i])
            row:Show()
        end
        for i = n + 1, #self.rows do
            CloseRename(self.rows[i])
            self.rows[i].delete:Disarm()
            self.rows[i].edit:Disarm()
            self.rows[i].apply:Disarm()
            self.rows[i].setup = nil
            self.rows[i]:Hide()
        end
        self.empty:SetShown(#list == 0)
        self.more:SetShown(#list > SHOWN)
        self.more:SetText(self.showAll and "Show less" or ("More (%d)"):format(#list - n))
        self.saveRaid:SetActive(IsInRaid())

        -- last sort
        local busy, r = P.Sort.Progress(), P.Sort.last
        self.stop:SetShown(busy ~= nil)
        local notice = self.notice
        if busy then
            self.lastHead:SetText((busy.paused and "Paused: %s" or "Sorting %s"):format(busy.name))
            self.lastHead:SetTextColor(T.RGBA(busy.paused and C.warn or C.accent))
            self.lastMeta:SetText(("%d moves · pass %d · %.0fs"):format(busy.calls, busy.passes, busy.secs))
            self.lastBody:SetText(busy.paused and ("In combat: %s. It goes on when everyone is out. Stop cancels it."):format(busy.paused)
                or P.db.sort.resume == false and "Groups first, then seats. It stops if anyone enters combat."
                or "Groups first, then seats. It pauses while anyone is in combat.")
        elseif r then
            self.lastHead:SetText(r.ok and (r.setup .. " is sorted") or (r.setup .. ": " .. r.reason))
            self.lastHead:SetTextColor(T.RGBA(r.ok and C.good or C.bad))
            self.lastMeta:SetText(("%d moves · %.0fs%s"):format(r.calls, r.secs, r.seats and "" or " · groups only"))
            local lines = {}
            if notice then lines[#lines + 1] = T.Code(notice[2]) .. notice[1] .. "|r" end
            -- names in class colours (faded when offline), the rest of the line in its own colour; players online
            -- first, then A to Z (not setup order)
            local raid, guild = P.ReadRaid(), P.GuildState()
            local function nameOf(mp) return mp.name end
            for _, mp in ipairs(T.SortPlayers(r.misplaced, nameOf, raid, guild)) do
                lines[#lines + 1] = T.Names(mp.wantSeat
                    and ("%s is in seat %d, wants seat %d"):format(mp.name, mp.seat, mp.wantSeat)
                    or ("%s is in group %d, wants group %d"):format(mp.name, mp.group, mp.want), { mp.name },
                    T.Code(C.bad), raid, guild)
            end
            for _, n in ipairs(r.notes) do
                local col = (n.kind == "unlisted" or n.kind == "moved") and C.quiet or C.warn
                lines[#lines + 1] = T.NoteText(n, T.Code(col), raid, guild)
            end
            self.lastBody:SetText(#lines > 0 and table.concat(lines, "\n") or "Nothing to report.")
        else
            self.lastHead:SetText("Nothing sorted yet")
            self.lastHead:SetTextColor(T.RGBA(C.label))
            self.lastMeta:SetText("Apply a setup to sort the raid. You need raid lead or assist.")
            self.lastBody:SetText(notice and (T.Code(notice[2]) .. notice[1] .. "|r") or "")
        end
        self:Layout()
        C_Timer.After(0, function() if self:IsShown() then self:Layout() end end)
    end

    -- Stack sections from measured text.
    function f:Layout()
        local y = -22
        self.h1:Place(y)
        y = y - 26
        self.imp:ClearAllPoints()
        self.imp:SetPoint("TOPLEFT", self.body, "TOPLEFT", W.PAD_L, y)
        local msgH = self.impMsg:GetText() ~= "" and (self.impMsg:GetStringHeight() + 12) or 0
        local helpH = math.max(30, self.help:GetStringHeight())
        local impH = 18 + 30 + 10 + 104 + 12 + helpH + msgH + 18
        self.imp:SetHeight(math.ceil(impH))
        y = y - impH - 30

        self.h2:Place(y)
        self.saveRaid:ClearAllPoints()
        self.saveRaid:SetPoint("RIGHT", self.body, "TOPRIGHT", -W.PAD_R, y - 6)
        self.h2:Reserve(self.saveRaid:GetWidth())
        y = y - 26
        self.saved:ClearAllPoints()
        self.saved:SetPoint("TOPLEFT", self.body, "TOPLEFT", W.PAD_L, y)
        local n = self.shown
        for i = 1, n do
            local row = self.rows[i]
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", self.saved, "TOPLEFT", 0, -(i - 1) * ROW_H)
            row:SetWidth(self.cardW)
        end
        local savedH = math.max(1, n) * ROW_H + (self.more:IsShown() and MORE_H or 0)
        self.saved:SetHeight(savedH)
        y = y - savedH - 30

        self.h3:Place(y)
        y = y - 26
        self.last:ClearAllPoints()
        self.last:SetPoint("TOPLEFT", self.body, "TOPLEFT", W.PAD_L, y)
        local bodyH = self.lastBody:GetText() ~= "" and (self.lastBody:GetStringHeight() + 10) or 0
        local lastH = 16 + 18 + 6 + 14 + bodyH + 18
        self.last:SetHeight(math.ceil(lastH))
        y = y - lastH - 24
        self.scroll:SetContentHeight(-y)
    end
end

P.AddPage({
    key = "setups", name = "Setups", icon = "Setups",
    title = "Setups", subtitle = "Import a setup, then apply it: every player to their group and seat.",
    hint = "Apply needs raid lead or assist, and nobody in combat.",
    Build = Build,
    Refresh = function(f) f:Refresh() end,
    Count = function() return tostring(#S.List()) end,
})
