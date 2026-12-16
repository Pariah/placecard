-- Invite roster: invites every roster name not already in your group, a few at a time.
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

-- Returns how many invites were queued (0 when nobody needs one, nil + why when it can't).
function Inv.Roster()
    if Inv.Busy() then return nil, "already inviting" end
    if not inviteUnit() then return nil, "inviting isn't available" end
    if IsInGroup() and not (UnitIsGroupLeader("player") or (IsInRaid() and UnitIsGroupAssistant("player"))) then
        return nil, "you need to lead the group (or assist in a raid)"
    end
    local names = P.Setups.RosterNames()
    if #names == 0 then return nil, "no roster imported" end
    local here = P.GroupKeys()
    queue, alone, Inv.waited = {}, 0, 0
    for _, name in ipairs(names) do
        if not here[P.Key(name)] then queue[#queue + 1] = name end
    end
    local n = #queue
    if n == 0 then return 0 end
    P.Print(("inviting %d player%s from the roster."):format(n, n == 1 and "" or "s"))
    pump()
    return n
end

function Inv.Stop() finish() end
