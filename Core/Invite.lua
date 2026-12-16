-- Invites: every roster name (Inv.Roster) or every name in a setup (Inv.Setup) not already in your group, a few at a
-- time.
--   4 invites every 1.2 s. Outside a raid a party holds 5, so: with invite.convert on, a party you lead is turned
--   into a raid as soon as it exists (someone accepted); while you're still alone, at most 4 invites go out and the
--   rest wait for that. With invite.convert off it stops at a full party and says so.
local _, P = ...

local Inv = {}
P.Invite = Inv

local BATCH, EVERY, WAIT_ALONE = 4, 1.2, 60

-- Looked up when used: the C_PartyInfo versions where they exist, else the old globals.
local function inviteUnit() return C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit end
local function convertToRaid() return C_PartyInfo and C_PartyInfo.ConvertToRaid or ConvertToRaid end

local queue, timer, alone = {}, nil, 0

-- Keys of everyone in your group (you included). Party names come from UnitName's two returns (first, surname).
function P.GroupKeys()
    local keys = {}
    if IsInRaid() then
        for name in pairs(P.ReadRaid().byName) do keys[P.Key(name)] = true end
    else
        for _, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
            local first, surname = UnitName(unit)
            if first then keys[P.Key(surname and surname ~= "" and (first .. " " .. surname) or first)] = true end
        end
    end
    return keys
end

function Inv.Busy() return #queue > 0 end

local function finish(text)
    queue = {}
    if timer then timer:Cancel() end
    timer = nil
    if text then P.Print(text) end
    P.Notify("roster")
end

local function pump()
    timer = nil
    if #queue == 0 then return finish() end
    local here = P.GroupKeys()
    local raid = IsInRaid()
    local leader = UnitIsGroupLeader and UnitIsGroupLeader("player")
    if not raid and IsInGroup() then
        if not P.db.invite.convert then
            if GetNumGroupMembers() >= 5 then
                return finish(("party full: %d still to invite. Turn on \"Convert to raid\" or make a raid first."):format(#queue))
            end
        elseif leader and convertToRaid() then
            convertToRaid()()
            timer = C_Timer.NewTimer(EVERY, pump)
            return
        end
    end
    local budget = BATCH
    if not raid then
        local members = IsInGroup() and GetNumGroupMembers() or 1
        budget = math.min(BATCH, 5 - members - (IsInGroup() and 0 or alone))
        if not IsInGroup() then
            if alone >= BATCH then
                -- waiting for someone to accept so the party exists and can become a raid
                Inv.waited = (Inv.waited or 0) + EVERY
                if Inv.waited > WAIT_ALONE then return finish("nobody accepted an invite; stopped.") end
                timer = C_Timer.NewTimer(EVERY, pump)
                return
            end
        end
    end
    local sent = 0
    while sent < budget and #queue > 0 do
        local name = table.remove(queue, 1)
        if not here[P.Key(name)] then
            pcall(inviteUnit(), name)
            sent = sent + 1
            if not IsInGroup() then alone = alone + 1 end
        end
    end
    if #queue == 0 then return finish() end
    timer = C_Timer.NewTimer(EVERY, pump)
    P.Notify("roster")
end

local function canInvite()
    if Inv.Busy() then return nil, "already inviting" end
    if not inviteUnit() then return nil, "inviting isn't available" end
    if IsInGroup() and not (UnitIsGroupLeader("player") or (IsInRaid() and UnitIsGroupAssistant("player"))) then
        return nil, "you need to lead the group (or assist in a raid)"
    end
    return true
end

-- Queues full names; `from` finishes the one chat line ("from the roster"). Returns the count queued.
local function start(names, from)
    local here = P.GroupKeys()
    queue, alone, Inv.waited = {}, 0, 0
    local seen = {}
    for _, name in ipairs(names) do
        local key = P.Key(name)
        if not here[key] and not seen[key] then
            seen[key] = true
            queue[#queue + 1] = name
        end
    end
    local n = #queue
    if n == 0 then return 0 end
    P.Print(("inviting %d player%s %s."):format(n, n == 1 and "" or "s", from))
    pump()
    return n
end

-- Returns how many invites were queued (0 when nobody needs one, nil + why when it can't).
function Inv.Roster()
    local ok, why = canInvite()
    if not ok then return nil, why end
    local names = P.Setups.RosterNames()
    if #names == 0 then return nil, "no roster imported" end
    return start(names, "from the roster")
end

-- Every character Placecard knows by full name: your group, the roster, the guild, class memory. key -> display name.
local function known()
    local out = {}
    local function add(name)
        name = P.Bare(name or "")
        local key = P.Key(name)
        if key:find(" ", 1, true) and not out[key] then out[key] = name end
    end
    if IsInRaid() then
        for name in pairs(P.ReadRaid().byName) do add(name) end
    end
    for _, name in ipairs(P.Setups.RosterNames()) do add(name) end
    if GetNumGuildMembers then
        for i = 1, GetNumGuildMembers() do add((GetGuildRosterInfo(i))) end
    end
    -- class memory keeps folded keys only: capitalise each word (the server takes names in any case)
    for key in pairs(P.db.classes) do
        if key:find(" ", 1, true) and not out[key] then
            out[key] = (key:gsub("(%S)(%S*)", function(a, b) return a:upper() .. b end))
        end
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

-- Invites everyone a setup names. A first name that matches exactly one raider counts as that raider (as the sort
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
                elseif miss ~= "empty" then
                    skipped[#skipped + 1] = { entry = P.Bare(entry), why = miss, n = n }
                end
            end
        end
    end
    if #names == 0 then return 0, skipped end
    return start(names, "from the setup"), skipped
end

function Inv.Stop() finish() end
