-- Names: how a setup entry is compared with a raider. Rules in CLAUDE.md ("Name matching").
--   P.Key(name)     -> "ben forcer": realm stripped, spaces collapsed, case folded (ASCII + Latin-1 letters)
--   P.First(key)    -> "ben"
--   P.Bare(name)    -> "Ben Forcer": realm stripped and trimmed, case kept (for display)
--   P.ClassOf(word) -> "WARRIOR" when the entry names a class (placeholder slot), else nil
local _, P = ...

local function trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
P.Trim = trim

-- Pasted text (web pages, spreadsheets): odd spaces become plain ones, invisible characters go, every dash is "-".
-- Unlike lookalikes on screen, these would make a right name match nobody.
function P.Clean(s)
    s = s or ""
    if not s:find("[\194\226\239]") then return s end
    return (s:gsub("\194\160", " "):gsub("\226\128[\128-\138\175]", " "):gsub("\226\128[\139-\143]", "")
        :gsub("\239\187\191", ""):gsub("\226\128[\144-\149]", "-"):gsub("\226\136\146", "-"))
end

-- Realm: everything from the first "-". Names on Forever can't contain one.
function P.Bare(name)
    name = trim(P.Clean(name))
    local cut = name:find("-", 1, true)
    if cut then name = trim(name:sub(1, cut - 1)) end
    return (name:gsub("%s+", " "))
end

-- string.lower only folds ASCII. Latin-1 capitals are C3 80..C3 9E in UTF-8 (minus C3 97, the multiplication
-- sign); their small forms sit 0x20 higher in the second byte.
local function foldLatin(b2)
    local n = b2:byte()
    if n >= 0x80 and n <= 0x9E and n ~= 0x97 then return "\195" .. string.char(n + 0x20) end
    return "\195" .. b2
end

function P.Fold(s)
    return (s:lower():gsub("\195([\128-\191])", foldLatin))
end

function P.Key(name)
    return P.Fold(P.Bare(name))
end

function P.First(key)
    return key:match("^(%S+)") or key
end

--------------------------------------------------------------------------------
-- Class words. Built on first use so the localized tables are loaded.
--------------------------------------------------------------------------------
P.CLASS_TOKENS = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID",
    "DEATHKNIGHT", "MONK", "DEMONHUNTER", "EVOKER" }

local classByWord
local function buildClasses()
    classByWord = {}
    local function add(word, token)
        if word and word ~= "" then
            local k = P.Fold(trim(word))
            classByWord[k] = token
            classByWord[k .. "s"] = token
        end
    end
    for _, token in ipairs(P.CLASS_TOKENS) do
        add(token, token)
        add(LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token], token)
        add(LOCALIZED_CLASS_NAMES_FEMALE and LOCALIZED_CLASS_NAMES_FEMALE[token], token)
    end
    add("Death Knight", "DEATHKNIGHT")
    add("Demon Hunter", "DEMONHUNTER")
end

function P.ClassOf(word)
    if not classByWord then buildClasses() end
    return classByWord[P.Fold(trim(word)):gsub("%s+", " ")]
end

-- "Warrior" for display.
function P.ClassName(token)
    local loc = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]
    if loc then return loc end
    if token == "DEATHKNIGHT" then return "Death Knight" end
    if token == "DEMONHUNTER" then return "Demon Hunter" end
    return token:sub(1, 1) .. token:sub(2):lower()
end

--------------------------------------------------------------------------------
-- Class memory: name key -> class token, saved (PlacecardDB.classes), learned from everyone seen in your raid, your
-- party and your guild roster. Colours names that aren't in the raid right now (Builder seats, pool, roster).
--------------------------------------------------------------------------------
local isToken
function P.Remember(name, class)
    if not isToken then
        isToken = {}
        for _, t in ipairs(P.CLASS_TOKENS) do isToken[t] = true end
    end
    if not (name and class and isToken[class]) then return end
    local key = P.Key(name)
    if key ~= "" then P.db.classes[key] = class end
end

-- The class token for a full name (or a first name only one remembered character has), or nil.
function P.KnownClass(name)
    if not name or name == "" then return nil end
    local key = P.Key(name)
    local class = P.db.classes[key]
    if class or key:find(" ") then return class end
    local found
    for k, c in pairs(P.db.classes) do
        if P.First(k) == key then
            if found then return nil end
            found = c
        end
    end
    return found
end

local function learnGroup()
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local n, _, _, _, _, class = GetRaidRosterInfo(i)
            P.Remember(n, class)
        end
    elseif UnitClass then
        for _, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
            local first, surname = UnitName(unit)
            if first then
                local _, class = UnitClass(unit)
                P.Remember(surname and surname ~= "" and (first .. " " .. surname) or first, class)
            end
        end
    end
end

-- The guild roster event comes often while the guild frame is open: one pass every 5 s at most.
local guildSeen = -10
local function learnGuild()
    if not GetNumGuildMembers or GetTime() - guildSeen < 5 then return end
    guildSeen = GetTime()
    for i = 1, GetNumGuildMembers() do
        local n, _, _, _, _, _, _, _, _, _, class = GetGuildRosterInfo(i)
        P.Remember(P.Bare(n or ""), class)
    end
end

-- Online state from the guild roster (P.GuildState() is one pass over it; read it once per redraw).
-- Who in the guild is online: by full-name key, and by first name when only one member has it.
function P.GuildState()
    local g = { key = {}, first = {} }
    if not GetNumGuildMembers then return g end
    for i = 1, GetNumGuildMembers() do
        local n, _, _, _, _, _, _, _, online = GetGuildRosterInfo(i)
        if n then
            local key = P.Key(n)
            g.key[key] = online and true or false
            local first = P.First(key)
            if g.first[first] == nil then g.first[first] = g.key[key] else g.first[first] = "clash" end
        end
    end
    return g
end

-- true = an offline guild member, false = online, nil = not someone the guild roster settles.
function P.GuildOffline(guild, entry)
    local key = P.Key(entry)
    local on
    if key:find(" ", 1, true) then on = guild.key[key] else on = guild.first[key] end
    if on == nil or on == "clash" then return nil end
    return not on
end

P.On("GROUP_ROSTER_UPDATE", learnGroup)
P.On("GUILD_ROSTER_UPDATE", learnGuild)
P.On("PLAYER_ENTERING_WORLD", function()
    learnGroup()
    if IsInGuild and IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
end)
