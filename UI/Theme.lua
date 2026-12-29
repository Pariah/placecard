-- Placecard's look: the Ledger theme from Xlibris in its own accent, rose #EE8FB3 (set in the TOC), used only on the
-- logo, section numbers, focus, the current choice and the main action. Here: how player names are coloured.
-- Media/ holds its own icons and logo (drawn by _dev/raster.py).
local ADDON, P = ...

local T = Xlibris.Theme(ADDON)
P.Theme = T
local C = T.C
C.bad = C.low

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
