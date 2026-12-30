-- Placecard: namespace, saved settings, events, change listeners, slash commands.
--   PlacecardDB (account-wide), shape in CLAUDE.md ("Saved variables"):
--     setups = { { name, groups = { [1..8] = { entry, ... } }, created, used }, ... }
--     roster = { title, t, order = { KEY, ... }, keys = { [KEY] = "First Surname" } }
--     sort   = { seats = true, interval = 0.5, chat = true, resume = true }
--     classes = { [name key] = class token }  (learned from raid, party and guild)
--     ui     = { classColors = true, applyOpens = true }, pool = { offline = false }, invite = { convert = true, skipOffline = true }
--     damaged = { ... }  (saved data that couldn't be read, as it was; only when there is some)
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
    sort = { seats = true, interval = 0.5, chat = true, resume = true },
    ui = { classColors = true, applyOpens = true },
    pool = { offline = false },
    invite = { convert = true, skipOffline = true },
}

local function fill(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            fill(dst[k], v)
        elseif type(dst[k]) ~= type(v) then
            dst[k] = v
        end
    end
end

-- Makes the saved setups and roster safe to use after a bad edit or a damaged file. Whatever can't be read, or loses
-- something in the repair, is kept as it was in db.damaged. Returns how many were set aside.
local function repair(db)
    local aside = {}
    local indexes = {}
    for i in pairs(db.setups) do indexes[#indexes + 1] = i end
    table.sort(indexes, function(a, b)
        if type(a) == type(b) and type(a) == "number" then return a < b end
        return tostring(a) < tostring(b)
    end)
    local setups = {}
    for _, i in ipairs(indexes) do
        local s = db.setups[i]
        if type(s) ~= "table" or type(s.groups) ~= "table" then
            aside[#aside + 1] = s
        else
            local groups, lost = {}, false
            for g = 1, 8 do
                groups[g] = {}
                local from = s.groups[g]
                if type(from) == "table" then
                    local seats = {}
                    for k in pairs(from) do if type(k) == "number" then seats[#seats + 1] = k else lost = true end end
                    table.sort(seats)
                    for _, k in ipairs(seats) do
                        if type(from[k]) == "string" and #groups[g] < 5 then
                            groups[g][#groups[g] + 1] = from[k]
                        else
                            lost = true
                        end
                    end
                elseif from ~= nil then
                    lost = true
                end
            end
            if lost then aside[#aside + 1] = { name = s.name, groups = s.groups } end
            s.groups = groups
            if type(s.name) ~= "string" or s.name == "" then s.name = "Setup " .. (#setups + 1) end
            if type(s.created) ~= "number" then s.created = nil end
            if type(s.used) ~= "number" then s.used = nil end
            setups[#setups + 1] = s
        end
    end
    db.setups = setups

    local r = db.roster
    if r.order ~= nil or r.keys ~= nil then
        local order, bad = {}, type(r.order) ~= "table" or type(r.keys) ~= "table"
        if not bad then
            for _, key in ipairs(r.order) do
                if type(key) == "string" and type(r.keys[key]) == "string" then order[#order + 1] = key else bad = true end
            end
        end
        if bad then
            aside[#aside + 1] = { roster = { order = r.order, keys = r.keys } }
            if #order == 0 then db.roster = {} else r.order = order end
        end
        if type(r.title) ~= "string" then r.title = nil end
        if type(r.t) ~= "number" then r.t = nil end
    end
    for key, class in pairs(db.classes) do
        if type(key) ~= "string" or type(class) ~= "string" then db.classes[key] = nil end
    end
    if #aside > 0 then
        if type(db.damaged) ~= "table" then db.damaged = {} end
        for _, x in ipairs(aside) do db.damaged[#db.damaged + 1] = x end
    end
    return #aside
end

local function prepare(db)
    if type(db) ~= "table" then db = {} end
    if type(db.setups) ~= "table" then db.setups = {} end
    if type(db.roster) ~= "table" then db.roster = {} end
    if type(db.classes) ~= "table" then db.classes = {} end
    P.setAside = repair(db)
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
        if P.Sort.Busy() then P.Sort.Stop("stopped by you") end
        if P.Invite.Busy() then P.Invite.Stop("you cancelled") end
        return
    end
    if P.ToggleWindow then
        P.ToggleWindow()
    else
        P.Print("the window isn't built yet.")
    end
end
