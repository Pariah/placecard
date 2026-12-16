-- Names: how a setup entry is compared with a raider. Rules in CLAUDE.md ("Name matching").
--   P.Key(name)     -> "ben forcer": realm stripped, spaces collapsed, case folded (ASCII + Latin-1 letters)
--   P.First(key)    -> "ben"
--   P.Bare(name)    -> "Ben Forcer": realm stripped and trimmed, case kept (for display)
--   P.ClassOf(word) -> "WARRIOR" when the entry names a class (placeholder slot), else nil
local _, P = ...

local function trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
P.Trim = trim

-- Realm: everything from the first "-". Names on Forever can't contain one.
function P.Bare(name)
    name = trim(name)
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
