-- Placecard: namespace, saved settings, events, change listeners, slash commands.
--   PlacecardDB (account-wide), shape in CLAUDE.md ("Saved variables"):
--     setups = { { name, groups = { [1..8] = { entry, ... } }, created, used }, ... }
--     roster = { title, t, order = { KEY, ... }, keys = { [KEY] = "First Surname" } }
--     sort   = { seats = true, interval = 0.5, chat = true }
--     classes = { [name key] = class token }  (learned from raid, party and guild)
--     ui     = { classColors = true }, pool = { offline = false }, invite = { convert = true }
local ADDON, P = ...
P.name = ADDON
P.version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or nil

local frame = CreateFrame("Frame")
local handlers = {}

-- P.On(event, fn): fn(event, ...) runs on every fire. Several handlers per event are fine.
function P.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        frame:RegisterEvent(event)
    end
    local list = handlers[event]
    list[#list + 1] = fn
end

frame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event]) do
        local ok, err = pcall(fn, event, ...)
        if not ok then geterrorhandler()(err) end
    end
end)

-- Change listeners: "setups", "roster", "settings", "sort" (sort state or report changed).
local listeners = {}
function P.Listen(what, fn)
    listeners[what] = listeners[what] or {}
    local l = listeners[what]
    l[#l + 1] = fn
end
function P.Notify(what, ...)
    for _, fn in ipairs(listeners[what] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok then geterrorhandler()(err) end
    end
end

-- Our own chat lines. Only ever in answer to something the player did (no chat spam).
P.ACCENT = "ee8fb3"
function P.Print(text)
    print("|cff" .. P.ACCENT .. "Placecard|r " .. text)
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------
P.defaults = {
    sort = { seats = true, interval = 0.5, chat = true },
    ui = { classColors = true },
    pool = { offline = false },
    invite = { convert = true },
}

local function fill(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            fill(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local function prepare(db)
    if type(db) ~= "table" then db = {} end
    if type(db.setups) ~= "table" then db.setups = {} end
    if type(db.roster) ~= "table" then db.roster = {} end
    if type(db.classes) ~= "table" then db.classes = {} end
    fill(db, P.defaults)
    if type(db.ui) == "table" then db.ui.shadow = nil end -- retired option: the shadow is always on
    return db
end

P.db = prepare(nil) -- replaced by the saved table on ADDON_LOADED

P.On("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    PlacecardDB = prepare(PlacecardDB)
    P.db = PlacecardDB
    P.Notify("settings")
end)

-- P.Setting("sort.interval") / P.Set("sort.interval", 0.8)
function P.Setting(path)
    local t = P.db
    for part in path:gmatch("[^.]+") do
        if type(t) ~= "table" then return nil end
        t = t[part]
    end
    return t
end

function P.Set(path, value)
    local t, parts = P.db, {}
    for part in path:gmatch("[^.]+") do parts[#parts + 1] = part end
    for i = 1, #parts - 1 do
        t[parts[i]] = type(t[parts[i]]) == "table" and t[parts[i]] or {}
        t = t[parts[i]]
    end
    t[parts[#parts]] = value
    P.Notify("settings")
end

--------------------------------------------------------------------------------
-- Slash commands: /placecard and /pc open the window.
--------------------------------------------------------------------------------
SLASH_PLACECARD1 = "/placecard"
SLASH_PLACECARD2 = "/pc"
SlashCmdList.PLACECARD = function(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    if msg == "stop" then
        if P.Sort and P.Sort.Busy() then P.Sort.Stop("stopped by you") end
        return
    end
    if P.ToggleWindow then
        P.ToggleWindow()
    else
        P.Print("the window isn't built yet.")
    end
end
