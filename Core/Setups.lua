-- Setups: the text format, the saved list, the KEY-Name roster, saving the current raid.
--   Setup text: "1-Ben Forcer,Pariah Xlsx,...,2-Blayne Ashbringer,..." ; "N-" (also "N.", "N:", "N)", "GN-")
--   starts group N, entries split on commas, semicolons, "|" or new lines, order inside a group = seat order,
--   at most 5 per group. "#Title" starts a new setup (several setups in one paste). Entries before any group
--   marker go to group 1.
--   Roster text: "PROTWARR1-Midori One,HPALA1-Happyjoe" (or one per line, or KEY<tab>Name).
local _, P = ...
local trim = P.Trim

local S = {}
P.Setups = S

function S.New(name)
    local s = { name = name, groups = {} }
    for g = 1, 8 do s.groups[g] = {} end
    return s
end

function S.Count(setup)
    local n = 0
    for g = 1, 8 do n = n + #(setup.groups[g] or {}) end
    return n
end

-- S.Parse(text) -> setups, warnings. Pure: does not touch the saved list.
function S.Parse(text)
    text = (text or ""):gsub("\r", ""):gsub("[\n;|]", ",")
    local out, warn = {}, {}
    local cur, g
    local function start(title)
        cur = S.New(title)
        out[#out + 1] = cur
        g = 1
    end
    for token in (text .. ","):gmatch("([^,]*),") do
        local t = trim(token)
        if t:sub(1, 1) == "#" then
            local title = trim(t:sub(2))
            start(title ~= "" and title or nil)
        elseif t ~= "" then
            if not cur then start(nil) end
            local num, rest = t:match("^[Gg]?(%d+)%s*[%-%.:%)]%s*(.*)$")
            if num then
                num = tonumber(num)
                if num >= 1 and num <= 8 then
                    g = num
                else
                    g = nil
                    warn[#warn + 1] = ("group %d isn't 1-8: its names were skipped"):format(num)
                end
                t = trim(rest)
            end
            if t ~= "" and g then
                local grp = cur.groups[g]
                if #grp < 5 then
                    grp[#grp + 1] = t:gsub("%s+", " ")
                else
                    warn[#warn + 1] = ("%s skipped: group %d already has 5"):format(t, g)
                end
            end
        end
    end
    local kept = {}
    for _, s in ipairs(out) do
        if S.Count(s) > 0 then kept[#kept + 1] = s end
    end
    return kept, warn
end

-- "1-A,B,C,2-D,..." (with "#Title," first when withTitle).
function S.Export(setup, withTitle)
    local parts = {}
    if withTitle and setup.name then parts[1] = "#" .. setup.name end
    for g = 1, 8 do
        for i, entry in ipairs(setup.groups[g] or {}) do
            parts[#parts + 1] = (i == 1 and (g .. "-") or "") .. entry
        end
    end
    return table.concat(parts, ",")
end

--------------------------------------------------------------------------------
-- The saved list
--------------------------------------------------------------------------------
function S.List() return P.db.setups end
function S.Get(i) return P.db.setups[i] end

local function uniqueName(base)
    local taken = {}
    for _, s in ipairs(P.db.setups) do taken[s.name] = true end
    if not taken[base] then return base end
    local n = 2
    while taken[base .. " " .. n] do n = n + 1 end
    return base .. " " .. n
end

local function untitled()
    return uniqueName("Setup " .. (#P.db.setups + 1))
end

-- Import: a setup whose title matches a saved one replaces it; untitled ones get "Setup N".
-- Returns added, replaced, warnings.
function S.Import(text, name)
    local setups, warn = S.Parse(text)
    local added, replaced = 0, 0
    name = trim(name)
    for i, s in ipairs(setups) do
        if not s.name then
            s.name = name ~= "" and (i == 1 and name or (name .. " " .. i)) or untitled()
        end
        s.created = time()
        local list, done = P.db.setups, false
        for j, old in ipairs(list) do
            if old.name == s.name then
                list[j] = s
                done = true
                break
            end
        end
        if done then replaced = replaced + 1 else list[#list + 1] = s; added = added + 1 end
    end
    if added + replaced > 0 then P.Notify("setups") end
    return added, replaced, warn
end

function S.Add(setup)
    setup.name = uniqueName(trim(setup.name) ~= "" and trim(setup.name) or "Setup")
    setup.created = setup.created or time()
    local list = P.db.setups
    list[#list + 1] = setup
    P.Notify("setups")
    return #list
end

function S.Replace(i, setup)
    local old = P.db.setups[i]
    if not old then return end
    setup.name = old.name
    setup.created, setup.used = old.created, old.used
    P.db.setups[i] = setup
    P.Notify("setups")
end

function S.Delete(i)
    if P.db.setups[i] then
        table.remove(P.db.setups, i)
        P.Notify("setups")
    end
end

-- Rename refuses an empty name and a name another setup already has.
function S.Rename(i, name)
    local s = P.db.setups[i]
    name = trim(name)
    if not s or name == "" then return false end
    for j, other in ipairs(P.db.setups) do
        if j ~= i and other.name == name then return false end
    end
    s.name = name
    P.Notify("setups")
    return true
end

-- The current raid as a setup: groups by subgroup, seats in raid index order (which is seat order).
function S.FromRaid()
    if not IsInRaid() then return nil end
    local s = S.New(nil)
    for i = 1, GetNumGroupMembers() do
        local name, _, sub = GetRaidRosterInfo(i)
        if name and sub and #s.groups[sub] < 5 then
            local grp = s.groups[sub]
            grp[#grp + 1] = P.Bare(name)
        end
    end
    return s
end

function S.SaveRaid(name)
    local s = S.FromRaid()
    if not s then return nil end
    name = trim(name)
    s.name = name ~= "" and name or date("Raid %d/%m %H:%M")
    return S.Add(s)
end

--------------------------------------------------------------------------------
-- Roster: KEY-Name pairs (PROTWARR1-Midori One). Keys are upper-cased; the last name given for a key wins.
--------------------------------------------------------------------------------
function S.ParseRoster(text)
    text = (text or ""):gsub("\r", "")
    local found, skipped = {}, {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local tokens = {}
        if line:find("\t") and not line:find(",") then
            tokens[1] = line
        else
            for token in (line .. ","):gmatch("([^,;|]*)[,;|]") do tokens[#tokens + 1] = token end
        end
        for _, token in ipairs(tokens) do
            local t = trim(token)
            if t ~= "" then
                local key, name = t:match("^([%w_]+)%s*[%-:=\t]%s*(.-)%s*$")
                if key and name ~= "" then
                    found[#found + 1] = { key:upper(), (name:gsub("%s+", " ")) }
                else
                    skipped[#skipped + 1] = t
                end
            end
        end
    end
    return found, skipped
end

function S.ImportRoster(text, title)
    local found, skipped = S.ParseRoster(text)
    if #found == 0 then return 0, skipped end
    local r = { keys = {}, order = {}, t = time() }
    title = trim(title)
    r.title = title ~= "" and title or nil
    for _, pair in ipairs(found) do
        if not r.keys[pair[1]] then r.order[#r.order + 1] = pair[1] end
        r.keys[pair[1]] = pair[2]
    end
    P.db.roster = r
    P.Notify("roster")
    return #r.order, skipped
end

function S.ClearRoster()
    P.db.roster = {}
    P.Notify("roster")
end

-- Roster names, unique, in import order.
function S.RosterNames()
    local r, out, seen = P.db.roster, {}, {}
    for _, key in ipairs(r.order or {}) do
        local name = r.keys[key]
        if name and not seen[P.Key(name)] then
            seen[P.Key(name)] = true
            out[#out + 1] = name
        end
    end
    return out
end
