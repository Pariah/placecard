-- Invites: every roster name (Inv.Roster) or every name in a setup (Inv.Setup) not already in your group, a few at a
-- time.
--   4 invites every 1.2 s. Outside a raid a party holds 5, invites nobody has answered yet included. With
--   invite.convert on, a party you lead is turned into a raid as soon as it exists (someone accepted); while you're
--   still alone, at most 4 invites go out and the rest wait for that. With invite.convert off it fills the party, then
--   says how many didn't fit. With invite.skipOffline on, guild members who are offline aren't invited.
--   The queue ends by itself: done, lead lost, group left, no conversion, nobody answering, raid full. Inv.last keeps
--   how it ended ({ ok, text }), which is what the pages show.
local _, P = ...

local Inv = {}
P.Invite = Inv

local BATCH, EVERY, WAIT_ALONE = 4, 1.2, 60
local EXPIRE = 60       -- an unanswered invite stops counting against the party after this long
local CONVERT_TRIES = 10

-- Looked up when used: the C_PartyInfo versions where they exist, else the old globals.
local function inviteUnit() return C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit end
local function convertToRaid() return C_PartyInfo and C_PartyInfo.ConvertToRaid or ConvertToRaid end

local queue, timer = {}, nil
local r = {}    -- this run: sent, grouped (was in a group), converts, aloneSince
local sent = {} -- name key -> { at = GetTime(), clock = "20:04" }, this session, until they join
local meant = {} -- key of a first name in a setup -> key of the player it was invited as

-- Keys of everyone in your group (you included).
function P.GroupKeys()
    local keys = {}
    for _, m in pairs(P.ReadGroup().members) do keys[m.key] = true end
    return keys
end

function Inv.Busy() return #queue > 0 end

local function finish(ok, text)
    local left = #queue
    queue = {}
    if timer then timer:Cancel() end
    timer = nil
    if ok then
        Inv.last = { ok = true, text = ("Invites sent: %d."):format(r.sent or 0) }
    else
        Inv.last = { ok = false, text = ("Invites stopped: %s. %d not invited."):format(text, left) }
        P.Print(("invites stopped: %s. %d not invited."):format(text, left))
    end
    P.Notify("roster")
end

-- Invites sent and not answered yet, as far as we can tell.
local function pending(here)
    local n = 0
    for key, s in pairs(sent) do
        if not here[key] and GetTime() - s.at < EXPIRE then n = n + 1 end
    end
    return n
end

local function pump()
    timer = nil
    local function again() timer = C_Timer.NewTimer(EVERY, pump) end
    if #queue == 0 then return finish(true) end
    local raid, grouped = IsInRaid(), IsInRaid() or IsInGroup()
    if r.grouped and not grouped then return finish(false, "you left the group") end
    r.grouped = grouped
    if grouped and not (UnitIsGroupLeader("player") or (raid and UnitIsGroupAssistant("player"))) then
        return finish(false, "you no longer lead the group")
    end
    local here = P.GroupKeys()
    local budget = BATCH
    if raid then
        if GetNumGroupMembers() >= 40 then return finish(false, "the raid is full") end
    elseif grouped and P.db.invite.convert and convertToRaid() then
        r.converts = r.converts + 1
        if r.converts > CONVERT_TRIES then return finish(false, "the party didn't turn into a raid") end
        pcall(convertToRaid())
        return again()
    else
        local members = grouped and GetNumGroupMembers() or 1
        if members >= 5 then
            return finish(false, "the party is full (turn on \"Convert to raid\", or make a raid first)")
        end
        budget = math.min(BATCH, 5 - members - pending(here))
        if not grouped and r.sent > 0 and budget <= 0 then
            r.aloneSince = r.aloneSince or GetTime()
        end
        if not grouped and r.aloneSince and GetTime() - r.aloneSince >= WAIT_ALONE - EVERY then
            return finish(false, "nobody accepted")
        end
    end
    local n = 0
    while n < budget and #queue > 0 do
        local name = table.remove(queue, 1)
        local key = P.Key(name)
        if not here[key] then
            pcall(inviteUnit(), name)
            sent[key] = { at = GetTime(), clock = date("%H:%M") }
            r.sent = r.sent + 1
            n = n + 1
        end
    end
    if #queue == 0 then return finish(true) end
    again()
    if n > 0 then P.Notify("roster") end
end

local function canInvite()
    if Inv.Busy() then return nil, "already inviting" end
    if not inviteUnit() then return nil, "inviting isn't available" end
    if IsInGroup() and not (UnitIsGroupLeader("player") or (IsInRaid() and UnitIsGroupAssistant("player"))) then
        return nil, "you need to lead the group (or assist in a raid)"
    end
    return true
end

-- Queues full names; `from` finishes the one chat line ("from the roster"); offline guild members go to `skipped`
-- when the option says so. Returns the count queued.
local function start(names, from, skipped)
    local here = P.GroupKeys()
    local guild = P.db.invite.skipOffline and P.GuildState()
    queue, r = {}, { sent = 0, converts = 0 }
    local seen = {}
    for _, name in ipairs(names) do
        local key = P.Key(name)
        if not here[key] and not seen[key] then
            seen[key] = true
            if guild and P.GuildOffline(guild, name) then
                skipped[#skipped + 1] = { entry = P.Bare(name), why = "offline" }
            else
                queue[#queue + 1] = name
            end
        end
    end
    local n = #queue
    if n == 0 then return 0 end
    Inv.last = nil
    P.Print(("inviting %d player%s %s."):format(n, n == 1 and "" or "s", from))
    pump()
    return n
end

-- Returns how many invites were queued (0 when nobody needs one) + skipped { { entry, why = "offline" } }, or nil +
-- why when it can't.
function Inv.Roster()
    local ok, why = canInvite()
    if not ok then return nil, why end
    local names = P.Setups.RosterNames()
    if #names == 0 then return nil, "no roster imported" end
    local skipped = {}
    return start(names, "from the roster", skipped), skipped
end

-- Everyone a first name may stand for, by full name: your group, the roster, the guild. key -> display name. Not class
-- memory: that holds every stranger you ever grouped with.
local function known()
    local out = {}
    local function add(name)
        name = P.Bare(name or "")
        local key = P.Key(name)
        if key:find(" ", 1, true) and not out[key] then out[key] = name end
    end
    for _, m in pairs(P.ReadGroup().members) do add(m.name) end
    for _, name in ipairs(P.Setups.RosterNames()) do add(name) end
    if GetNumGuildMembers then
        for i = 1, GetNumGuildMembers() do add((GetGuildRosterInfo(i))) end
    end
    return out
end

-- The full "First Surname" an entry stands for: a two-word entry as written; a first name when exactly one known
-- character has it (nil, "clash", count / nil, "unknown" otherwise); a class placeholder is nil, "class".
function Inv.FullName(entry, pool)
    entry = P.Bare(entry or "")
    if entry == "" then return nil, "empty" end
    if P.ClassOf(entry) then return nil, "class" end
    local key = P.Key(entry)
    if key:find(" ", 1, true) then return entry end
    pool = pool or known()
    local found, n = nil, 0
    for k, name in pairs(pool) do
        if P.First(k) == key then found, n = name, n + 1 end
    end
    if n == 1 then return found end
    if n > 1 then return nil, "clash", n end
    return nil, "unknown"
end

-- Invites everyone a setup names (offline guild members are skipped, why = "offline"). A first name that matches exactly one raider counts as that raider (as the sort
-- does), so they're already here. Returns count queued (0 when nobody needs one) + skipped { { entry, why, n } },
-- or nil + why when it can't invite.
function Inv.Setup(setup)
    local ok, why = canInvite()
    if not ok then return nil, why end
    local raid = P.ReadRaid()
    local pool = known()
    local names, skipped = {}, {}
    for g = 1, 8 do
        for _, entry in ipairs(setup.groups[g] or {}) do
            if not P.ClassOf(entry) and not (IsInRaid() and P.Plan.Match(raid, entry)) then
                local full, miss, n = Inv.FullName(entry, pool)
                if full then
                    names[#names + 1] = full
                    meant[P.Key(entry)] = P.Key(full)
                elseif miss ~= "empty" then
                    skipped[#skipped + 1] = { entry = P.Bare(entry), why = miss, n = n }
                end
            end
        end
    end
    if #names == 0 then return 0, skipped end
    return start(names, "from the setup", skipped), skipped
end

-- Ends the queue. Invites already out stay out.
function Inv.Stop(reason)
    if Inv.Busy() then finish(false, reason or "stopped") end
end

-- Where someone stands: "here", "offline", "invited" (+ the time it was sent), or "away". Pass one P.ReadGroup() and
-- one P.GuildState() per redraw.
function Inv.State(entry, group, guild)
    local m = P.Plan.Match(group, entry)
    if m then return m.online == false and "offline" or "here", m end
    if P.GuildOffline(guild, entry) then return "offline" end
    local key = P.Key(entry)
    local s = sent[key] or sent[meant[key] or ""]
    if s then return "invited", s.clock end
    return "away"
end

-- "12 here · 3 invited · 2 offline · 1 not invited" for a list of entries (class seats left out), or nil when there is
-- nothing to follow: you're in no group and nobody was invited.
function Inv.Progress(entries, group, inGroup, guild)
    local n, seen = { here = 0, invited = 0, offline = 0, away = 0 }, {}
    for _, entry in ipairs(entries) do
        local key = P.Key(entry)
        if key ~= "" and not seen[key] and not P.ClassOf(entry) then
            seen[key] = true
            local state = Inv.State(entry, group, guild)
            n[state] = n[state] + 1
        end
    end
    if not inGroup and n.invited == 0 then return nil end
    local parts = {}
    for _, p in ipairs({ { "here", "here" }, { "invited", "invited" }, { "offline", "offline" }, { "away", "not invited" } }) do
        if n[p[1]] > 0 then parts[#parts + 1] = n[p[1]] .. " " .. p[2] end
    end
    return table.concat(parts, " · ")
end

-- Whoever joined is no longer "invited": if they leave again, they read as not here.
P.On("GROUP_ROSTER_UPDATE", function()
    if next(sent) == nil then return end
    for key in pairs(P.GroupKeys()) do sent[key] = nil end
end)
