-- Plan: read the raid; resolve a setup against it into a target layout. Pure apart from P.ReadRaid.
--   raid   = { members = { [index] = member }, byName = { [name] = member }, leader = name }
--   member = { index, name ("First Surname", realm stripped), key, first, rank, group, class, online, leader }
--   target = { want = { [name] = group }, head = { [g] = { name, ... } }, listed = { [name] = { g, seat } },
--              leader = name, unlisted = { name, ... }, notes = { { kind, text, names }, ... } }
-- head[g] is the seat order the setup asks for (leader first when the leader is placed in g). Unlisted raiders
-- kept in a group sit after head[g], in the order they already have.
local _, P = ...

local Plan = {}
P.Plan = Plan

function P.ReadRaid()
    local raid = { members = {}, byName = {} }
    if not IsInRaid() then return raid end
    for i = 1, GetNumGroupMembers() do
        local name, rank, sub, _, _, classFile, _, online = GetRaidRosterInfo(i)
        if name and sub then
            local bare = P.Bare(name)
            local key = P.Key(bare)
            local m = { index = i, name = bare, key = key, first = P.First(key), rank = rank or 0, group = sub,
                class = classFile, online = online, leader = rank == 2 }
            raid.members[i] = m
            raid.byName[bare] = m
            if m.leader then raid.leader = bare end
        end
    end
    return raid
end

-- Your group in the same shape: the raid, else your party (you included), else nobody. Second return: in a group.
function P.ReadGroup()
    if IsInRaid() then return P.ReadRaid(), true end
    local g = { members = {}, byName = {} }
    local inGroup = IsInGroup() and true or false
    for i, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
        if i > 1 and not inGroup then break end
        local first, surname = UnitName(unit)
        if first then
            local name = surname and surname ~= "" and (first .. " " .. surname) or first
            local key = P.Key(name)
            local online = true
            if UnitIsConnected then online = UnitIsConnected(unit) and true or false end
            local m = { index = i, name = name, key = key, first = P.First(key), online = online,
                class = UnitClass and select(2, UnitClass(unit)) or nil,
                leader = inGroup and UnitIsGroupLeader and UnitIsGroupLeader(unit) and true or false }
            g.members[i] = m
            g.byName[name] = m
            if m.leader then g.leader = name end
        end
    end
    return g, inGroup
end

-- names: the players the text mentions, as written in it (the report colours them). prefix: the note is prefix +
-- names, a list the report may reorder (online first, A to Z).
local function note(t, kind, text, names, prefix)
    t.notes[#t.notes + 1] = { kind = kind, text = text, names = names, prefix = prefix }
end

-- Who an entry names: member, or nil + why ("missing" / "clash").
function Plan.Match(raid, entry)
    local key = P.Key(entry)
    if key == "" then return nil, "missing" end
    local hits = {}
    if key:find(" ", 1, true) then
        for _, m in pairs(raid.members) do
            if m.key == key then hits[#hits + 1] = m end
        end
    else
        -- First name only: matches only when exactly one raider has it.
        for _, m in pairs(raid.members) do
            if m.first == key then hits[#hits + 1] = m end
        end
    end
    if #hits == 1 then return hits[1] end
    if #hits == 0 then return nil, "missing" end
    table.sort(hits, function(a, b) return a.index < b.index end)
    return nil, "clash", hits
end

function Plan.Resolve(setup, raid)
    local t = { want = {}, head = {}, listed = {}, notes = {}, unlisted = {}, leader = raid.leader }
    local claimed = {}
    local slots = {} -- slots[g] = { { member } | { class, g, seat } } in setup order
    local missing, clashes = {}, {}

    -- Names first, so class placeholders only take raiders nobody named.
    for g = 1, 8 do
        slots[g] = {}
        for seat, entry in ipairs(setup.groups[g] or {}) do
            local class = P.ClassOf(entry)
            if class then
                slots[g][#slots[g] + 1] = { class = class, seat = seat }
            else
                local m, why, hits = Plan.Match(raid, entry)
                if m and claimed[m.name] then
                    local was = t.listed[m.name]
                    note(t, "dupe", ("%s is listed twice (group %d and group %d): kept the first"):format(m.name, was.g, g), { m.name })
                elseif m then
                    claimed[m.name] = true
                    t.listed[m.name] = { g = g, seat = seat }
                    slots[g][#slots[g] + 1] = { member = m, seat = seat }
                elseif why == "clash" then
                    local names = {}
                    for i, h in ipairs(hits) do names[i] = h.name end
                    clashes[#clashes + 1] = { text = ("%s (%s)"):format(entry, table.concat(names, ", ")), names = names }
                else
                    missing[#missing + 1] = entry
                end
            end
        end
    end

    -- Class placeholders: an unnamed raider of that class, preferring one already in the group, then the lowest
    -- raid index; the leader only when nobody else fits.
    for g = 1, 8 do
        for _, slot in ipairs(slots[g]) do
            if slot.class then
                local best
                for _, m in pairs(raid.members) do
                    if not claimed[m.name] and m.class == slot.class then
                        local score = (m.leader and 2 or 0) + (m.group == g and 0 or 1)
                        if not best or score < best.score or (score == best.score and m.index < best.m.index) then
                            best = { m = m, score = score }
                        end
                    end
                end
                if best then
                    claimed[best.m.name] = true
                    slot.member = best.m
                    t.listed[best.m.name] = { g = g, seat = slot.seat, class = slot.class }
                else
                    note(t, "class", ("group %d seat %d: no unlisted %s left"):format(g, slot.seat, P.ClassName(slot.class)))
                end
            end
        end
    end

    if #missing > 0 then note(t, "missing", "not in the raid: " .. table.concat(missing, ", "), missing, "not in the raid: ") end
    for _, c in ipairs(clashes) do note(t, "clash", "first name clash, not placed: " .. c.text, c.names) end

    -- Heads: listed members in setup order, gaps closed.
    local count = {}
    for g = 1, 8 do
        local head = {}
        for _, slot in ipairs(slots[g]) do
            if slot.member then head[#head + 1] = slot.member.name end
        end
        t.head[g] = head
        count[g] = #head
        for _, name in ipairs(head) do t.want[name] = g end
    end

    -- The leader holds raid index 1, so they are always seat 1 of their group.
    local leader = raid.leader and raid.byName[raid.leader]
    if leader and claimed[leader.name] then
        local g = t.want[leader.name]
        local head = t.head[g]
        if head[1] ~= leader.name then
            local was = t.listed[leader.name].seat
            for i = #head, 1, -1 do
                if head[i] == leader.name then table.remove(head, i) end
            end
            table.insert(head, 1, leader.name)
            note(t, "leader", ("%s leads the raid, so takes seat 1 of group %d (setup says seat %d); the rest of group %d shift down"):format(leader.name, g, was, g), { leader.name })
        end
    end

    -- Unlisted raiders stay in their group while it has room; the rest go where there is room, groups the setup
    -- doesn't use first (lowest first), then the others (highest first). An unlisted leader would push the seats
    -- of a group with listed players, so it prefers a group with none.
    local function roomy(g) return count[g] < 5 end
    local function place(m, g, why)
        t.want[m.name] = g
        count[g] = count[g] + 1
        if g ~= m.group then
            note(t, "moved", ("%s (unlisted) moved from group %d to group %d: %s"):format(m.name, m.group, g, why or "no room"), { m.name })
        end
    end
    local function spare(avoidListed)
        for g = 1, 8 do
            if roomy(g) and #t.head[g] == 0 then return g end
        end
        if avoidListed then return nil end
        for g = 8, 1, -1 do
            if roomy(g) then return g end
        end
    end

    local others = {}
    for i = 1, 40 do
        local m = raid.members[i]
        if m and not claimed[m.name] then
            t.unlisted[#t.unlisted + 1] = m.name
            if not m.leader then others[#others + 1] = m end
        end
    end
    if leader and not claimed[leader.name] then
        local g = (#t.head[leader.group] == 0 and roomy(leader.group)) and leader.group or spare(true)
            or (roomy(leader.group) and leader.group) or spare(false)
        place(leader, g, roomy(leader.group) and "leads the raid, so would take a listed player's seat 1" or nil)
        if #t.head[g] > 0 then
            note(t, "leader", ("%s (unlisted) leads the raid and sits in group %d, so takes its seat 1; listed players there shift down"):format(leader.name, g), { leader.name })
        end
    end
    local overflow = {}
    for _, m in ipairs(others) do
        if roomy(m.group) then
            place(m, m.group)
        else
            overflow[#overflow + 1] = m
        end
    end
    for _, m in ipairs(overflow) do place(m, spare(false)) end

    if #t.unlisted > 0 then note(t, "unlisted", "not in the setup: " .. table.concat(t.unlisted, ", "), t.unlisted, "not in the setup: ") end
    return t
end

-- Seat order a group should end in: the leader (when in g) first, head[g], then the group's unlisted members in the
-- order they have now (raid index), given a model (see Sort.lua) whose members all sit in their wanted group.
function Plan.Order(target, model, g)
    local order, seen = {}, {}
    local leader = target.leader
    if leader and target.want[leader] == g then
        order[1] = leader
        seen[leader] = true
    end
    for _, name in ipairs(target.head[g] or {}) do
        if not seen[name] then
            order[#order + 1] = name
            seen[name] = true
        end
    end
    local rest = {}
    for name, slot in pairs(model.at) do
        if target.want[name] == g and not seen[name] then rest[#rest + 1] = { name = name, index = slot.index } end
    end
    table.sort(rest, function(a, b) return a.index < b.index end)
    for _, r in ipairs(rest) do order[#order + 1] = r.name end
    return order
end
