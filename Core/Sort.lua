-- Sort: moves the raid into a target layout (Plan.Resolve), groups and seats. Algorithm in CLAUDE.md ("The sort").
--
-- Model of the server (what the planner predicts, and what every step is checked against):
--   * a seat is a raid index slot: seat order inside a group = order of its members' raid indices;
--   * SetRaidSubgroup(i, g) changes the member's group and renumbers them to the end of the raid (they land at the
--     bottom of their new group: seats 1-3 taken -> seat 4; David checked in game 2026-12-16); everyone above them
--     moves down one index, so every other group keeps its seat order;
--   * SwapRaidSubgroup(i, j) across two groups: the two members trade slots (index and group);
--     within one group the server ignores it;
--   * the leader is pinned to their slot (raid index 1): a swap with the leader trades groups only.
--
-- Driver: one API call at a time. After each call it waits for GROUP_ROSTER_UPDATE (or a timeout), reads the raid
-- and compares it with the prediction. Match -> next call, no sooner than sort.interval after the last one.
-- A call that hasn't shown its effect yet is still in flight, whatever else changed: keep waiting for it (or the
-- timeout). Anything else -> a new pass, planned from the raid as it is. Bounded passes and calls; then a report.
-- Combat pauses the sort (sort.resume; off: ends it) and it picks up once nobody has been fighting for a moment.
local _, P = ...

local Sort = {}
P.Sort = Sort

Sort.MAX_PASSES = 8
Sort.MAX_CALLS = 300
Sort.TIMEOUT = 3
Sort.MIN_INTERVAL = 0.2
Sort.PAUSE_MAX = 300 -- combat may hold a sort up this long in all; then it ends
Sort.SETTLE = 2      -- seconds without anyone in combat before a paused sort goes on

--------------------------------------------------------------------------------
-- Model
--------------------------------------------------------------------------------
-- model = { at = { [name] = { index, group } }, size = { [g] = n }, pinned = { [name] = true } }
function Sort.Model(raid)
    local m = { at = {}, size = {}, pinned = {} }
    for g = 1, 8 do m.size[g] = 0 end
    for _, mem in pairs(raid.members) do
        m.at[mem.name] = { index = mem.index, group = mem.group }
        m.size[mem.group] = m.size[mem.group] + 1
        if mem.leader then m.pinned[mem.name] = true end
    end
    return m
end

local function snapshot(model)
    local s = {}
    for name, slot in pairs(model.at) do s[name] = { index = slot.index, group = slot.group } end
    return s
end

local function apply(model, op)
    local at = model.at
    if op.kind == "move" then
        local a = at[op.a]
        model.size[a.group] = model.size[a.group] - 1
        model.size[op.g] = model.size[op.g] + 1
        a.group = op.g
        if not model.pinned[op.a] then
            local from, last = a.index, 0
            for _, slot in pairs(at) do
                if slot.index > from then slot.index = slot.index - 1 end
                if slot.index > last then last = slot.index end
            end
            a.index = last + 1
        end
    else
        local a, b = at[op.a], at[op.b]
        if model.pinned[op.a] or model.pinned[op.b] then
            a.group, b.group = b.group, a.group
        else
            a.index, b.index = b.index, a.index
            a.group, b.group = b.group, a.group
        end
    end
end

-- Members of group g, raid index order.
local function inGroup(model, g)
    local list = {}
    for name, slot in pairs(model.at) do
        if slot.group == g then list[#list + 1] = name end
    end
    table.sort(list, function(a, b) return model.at[a].index < model.at[b].index end)
    return list
end

local function byIndex(model)
    local list = {}
    for name in pairs(model.at) do list[#list + 1] = name end
    table.sort(list, function(a, b) return model.at[a].index < model.at[b].index end)
    return list
end

--------------------------------------------------------------------------------
-- Planner
--------------------------------------------------------------------------------
local function push(ops, model, op)
    apply(model, op)
    op.after = snapshot(model)
    ops[#ops + 1] = op
end

-- Seats off: everyone into their wanted group, seats as they fall. Each call puts at least one member where they
-- belong: a swap that fixes two, else a move into a group with room, else a swap with someone who doesn't belong in
-- the target group (one always exists: a full group holding a member who belongs elsewhere).
local function planGroups(model, target)
    local ops = {}
    local want, at = target.want, model.at
    for _ = 1, 200 do
        local wrong = {}
        for _, name in ipairs(byIndex(model)) do
            if want[name] and at[name].group ~= want[name] then wrong[#wrong + 1] = name end
        end
        if #wrong == 0 then break end
        local op
        for _, x in ipairs(wrong) do
            for _, y in ipairs(inGroup(model, want[x])) do
                if want[y] == at[x].group then op = { kind = "swap", a = x, b = y } break end
            end
            if op then break end
        end
        if not op then
            for _, x in ipairs(wrong) do
                if model.size[want[x]] < 5 then op = { kind = "move", a = x, g = want[x] } break end
            end
        end
        if not op then
            for _, x in ipairs(wrong) do
                for _, y in ipairs(inGroup(model, want[x])) do
                    if want[y] ~= want[x] then op = { kind = "swap", a = x, b = y } break end
                end
                if op then break end
            end
        end
        if not op then break end
        op.phase = 1 -- seats don't matter here: the check compares groups only
        push(ops, model, op)
    end
    return ops
end

-- Phase 1 (sizes): give every group the number of slots it will hold, with moves only, each putting a member into
-- the group they want (a group short of members always has room and someone outside who wants it). The leader
-- goes first: into their group by a move when it has room, else by a swap (which, for the leader, trades groups
-- only). Afterwards each slot's group is final: swaps trade members between slots, and slots keep their group.
local function planSizes(model, target)
    local ops = {}
    local want, at, size = target.want, model.at, model.size
    local need = {}
    for g = 1, 8 do need[g] = 0 end
    for name in pairs(at) do
        if want[name] then need[want[name]] = need[want[name]] + 1 end
    end
    local leader = target.leader
    if leader and at[leader] and want[leader] and at[leader].group ~= want[leader] then
        local g, from = want[leader], at[leader].group
        if size[g] < 5 then
            push(ops, model, { kind = "move", a = leader, g = g, phase = 1 })
        else
            local y
            for _, name in ipairs(inGroup(model, g)) do
                if want[name] == from then y = name break end
                if not y and want[name] ~= g then y = name end
            end
            if y then push(ops, model, { kind = "swap", a = leader, b = y, phase = 1 }) end
        end
    end
    for _ = 1, 80 do
        local g
        for h = 1, 8 do
            if size[h] < need[h] then g = h break end
        end
        if not g then break end
        local pick, pickScore
        for _, name in ipairs(byIndex(model)) do
            local h = at[name].group
            if want[name] == g and h ~= g and not model.pinned[name] then
                local score = size[h] > need[h] and 0 or 1
                if not pick or score < pickScore then pick, pickScore = name, score end
            end
        end
        if not pick then break end
        push(ops, model, { kind = "move", a = pick, g = g, phase = 1 })
    end
    return ops
end

-- Where each member must end: the k-th lowest slot of group g holds the k-th name of Plan.Order. A pinned member
-- keeps their slot and the others fill the rest in order.
local function slotTargets(model, target, notes)
    local at, pinned, tgt = model.at, model.pinned, {}
    for g = 1, 8 do
        local slots = inGroup(model, g)
        local order = P.Plan.Order(target, model, g)
        local free = {}
        for _, name in ipairs(slots) do
            if pinned[name] then tgt[name] = at[name].index else free[#free + 1] = at[name].index end
        end
        local k = 0
        for seat, name in ipairs(order) do
            if pinned[name] then
                local rank = 0
                for _, other in ipairs(slots) do
                    if at[other].index <= at[name].index then rank = rank + 1 end
                end
                if rank ~= seat and notes then
                    notes[#notes + 1] = { kind = "leader", text = ("%s can't leave raid index %d, so sits at seat %d of group %d, not %d"):format(name, at[name].index, rank, g, seat), names = { name } }
                end
            else
                k = k + 1
                tgt[name] = free[k]
            end
        end
    end
    return tgt
end

-- Phase 2 (slots): a permutation sort over raid index slots. A swap between two slots of different groups puts one
-- member into the slot they want (two, when they want each other's). What's left are cycles inside one group, which
-- the server won't swap directly; those go through a hole: a slot outside the group, held by a bridge member from
-- another group. Whoever sits in the hole is swapped into the slot they want, sending that slot's member into the
-- hole; when the hole's own member is back, the next misplaced slot is opened. A cycle of L costs L + 1 swaps.
-- With nobody to bridge through (everyone but the leader is in this group), members are sent out to a group with
-- room and straight back, which puts them at the bottom, in seat order (2 moves each, ends the pass).
-- The leader's slot never moves.
local function planSlots(model, target, notes)
    local ops = {}
    local at, pinned = model.at, model.pinned
    local tgt = slotTargets(model, target, notes)
    local slotOf = {}
    for name, slot in pairs(at) do slotOf[slot.index] = name end
    local function label(i) return at[slotOf[i]].group end
    local function swap(a, b)
        push(ops, model, { kind = "swap", a = a, b = b, phase = 2 })
        slotOf[at[a].index], slotOf[at[b].index] = a, b
    end
    local function misplaced()
        local list = {}
        for _, name in ipairs(byIndex(model)) do
            if not pinned[name] and tgt[name] and at[name].index ~= tgt[name] then list[#list + 1] = name end
        end
        return list
    end

    -- Through a hole: every misplaced member of group g wants a slot of g.
    local function hole(g)
        local bridge
        for _, name in ipairs(byIndex(model)) do
            if at[name].group ~= g and not pinned[name] then
                local placed = at[name].index == tgt[name]
                if not bridge or (placed and not bridge.placed) then bridge = { name = name, placed = placed } end
            end
        end
        if not bridge then return false end
        local bridgeName = bridge.name
        local h = at[bridgeName].index
        local saved = tgt[bridgeName]
        tgt[bridgeName] = h
        for _ = 1, 60 do
            local x = slotOf[h]
            if tgt[x] ~= h then
                swap(x, slotOf[tgt[x]])
            else
                local y
                for _, name in ipairs(inGroup(model, g)) do
                    if not pinned[name] and at[name].index ~= tgt[name] then y = name break end
                end
                if not y then break end
                swap(x, y)
            end
        end
        tgt[bridgeName] = saved
        return true
    end

    -- Out and back: keeps the longest run of the wanted order that is already in index order, re-seats the rest at
    -- the bottom one by one. Indices shift with every move, so the pass ends here and the next one re-plans.
    local function outAndBack(g)
        local order = {}
        for _, name in ipairs(inGroup(model, g)) do
            if not pinned[name] then order[#order + 1] = name end
        end
        table.sort(order, function(a, b) return tgt[a] < tgt[b] end)
        local keep, last = 0, -1
        for k, name in ipairs(order) do
            if at[name].index < last then break end
            last, keep = at[name].index, k
        end
        local room
        for r = 1, 8 do
            if r ~= g and model.size[r] < 5 then room = r break end
        end
        if not room then return false end
        for k = keep + 1, #order do
            push(ops, model, { kind = "move", a = order[k], g = room, phase = 2 })
            push(ops, model, { kind = "move", a = order[k], g = g, phase = 2 })
        end
        return true
    end

    for _ = 1, 200 do
        local list = misplaced()
        if #list == 0 then break end
        local pick
        for _, x in ipairs(list) do
            local a, b = at[x].index, tgt[x]
            if label(a) ~= label(b) and tgt[slotOf[b]] == a then pick = x break end
        end
        if not pick then
            for _, x in ipairs(list) do
                if label(at[x].index) ~= label(tgt[x]) then pick = x break end
            end
        end
        if pick then
            swap(pick, slotOf[tgt[pick]])
        elseif not hole(at[list[1]].group) then
            outAndBack(at[list[1]].group)
            break
        end
    end
    return ops
end

-- Sort.Plan(model, target, seats) -> ops for the first phase that has work (each op carries .after, the predicted
-- raid once it lands). Empty = done. Seats off: phase 2 only fixes groups (planGroups).
function Sort.Plan(model, target, seats, notes)
    local ops = planSizes(model, target)
    if #ops > 0 then return ops end
    if not seats then return planGroups(model, target) end
    return planSlots(model, target, notes)
end

--------------------------------------------------------------------------------
-- Checks
--------------------------------------------------------------------------------
function Sort.CanMove()
    if UnitIsGroupLeader and UnitIsGroupLeader("player") then return true end
    if UnitIsGroupAssistant and UnitIsGroupAssistant("player") then return true end
    return false
end

-- Raiders in combat as text ("A, B, C and 12 more"), or nil.
function Sort.Fighting(raid)
    local list
    for i = 1, 40 do
        local m = raid.members[i]
        if m and UnitAffectingCombat("raid" .. i) then
            list = list or {}
            list[#list + 1] = m.name
        end
    end
    if not list then return nil end
    local text = table.concat(list, ", ", 1, math.min(3, #list))
    return #list > 3 and ("%s and %d more"):format(text, #list - 3) or text
end

-- Who is in the raid and who leads it: when this changes the setup is resolved again.
local function membersKey(raid)
    local names = {}
    for name in pairs(raid.byName) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, "\n") .. "\n\n" .. (raid.leader or "")
end

-- Where the raid is off target: { { name, group, want, seat, wantSeat }, ... }.
function Sort.Misplaced(raid, target, seats)
    local model = Sort.Model(raid)
    local out = {}
    for g = 1, 8 do
        local members = inGroup(model, g)
        local order = P.Plan.Order(target, model, g)
        local seatOf = {}
        for i, name in ipairs(order) do seatOf[name] = i end
        for seat, name in ipairs(members) do
            local want = target.want[name]
            if want and want ~= g then
                out[#out + 1] = { name = name, group = g, want = want }
            elseif seats and target.listed[name] and seatOf[name] ~= seat then
                out[#out + 1] = { name = name, group = g, want = g, seat = seat, wantSeat = seatOf[name] }
            end
        end
    end
    return out
end

--------------------------------------------------------------------------------
-- Driver
--------------------------------------------------------------------------------
local run -- the sort in progress, or nil
Sort.last = nil -- the last report

function Sort.Busy() return run ~= nil end

-- Seconds spent sorting so far, pauses left out.
local function elapsed(r)
    return GetTime() - r.started - r.pausedFor - (r.pausedAt and GetTime() - r.pausedAt or 0)
end

-- The sort in progress: { name, calls, passes, secs, paused = who is fighting (text) or nil }, or nil.
function Sort.Progress()
    if not run then return nil end
    return { name = run.name, calls = run.calls, passes = run.passes, secs = elapsed(run),
        paused = run.pausedAt and run.fighting or nil }
end

local function interval()
    local v = tonumber(P.db.sort.interval) or 0.5
    return math.max(Sort.MIN_INTERVAL, v)
end

local function same(actual, want, withIndex)
    for name, slot in pairs(want) do
        local a = actual.at[name]
        if not a or a.group ~= slot.group or (withIndex and a.index ~= slot.index) then return false end
    end
    for name in pairs(actual.at) do
        if not want[name] then return false end
    end
    return true
end

-- Did the call's own effect happen, whatever else changed? (Members who left can't be moved any more: true.)
local function landed(op, before, now)
    local a, was = now.at[op.a], before.at[op.a]
    if not a or not was then return true end
    if op.kind == "move" then return a.group == op.g end
    local b, wasB = now.at[op.b], before.at[op.b]
    if not b or not wasB then return true end
    return a.group == wasB.group and b.group == was.group
end

local function report(r)
    Sort.last = r
    P.Notify("sort", r)
    if not P.db.sort.chat then return end
    local head
    if r.ok then
        head = ("|cff6fd08c%s sorted|r (%d moves, %.0fs)"):format(r.setup, r.calls, r.secs)
    else
        head = ("|cffff6b6b%s: %s|r (%d moves)"):format(r.setup, r.reason, r.calls)
    end
    P.Print(head)
    -- One line per problem; unlisted raiders as one line; "moved" notes only in the window. Names in class colours
    -- (faded when offline), as everywhere else; lists of players online first, then A to Z.
    local T = P.Theme
    local raid, guild = P.ReadRaid(), P.GuildState()
    for _, n in ipairs(r.notes) do
        if n.kind ~= "moved" then P.Print("  " .. T.NoteText(n, nil, raid, guild)) end
    end
    if #r.misplaced > 0 then
        local parts = {}
        local function nameOf(m) return m.name end
        for i, m in ipairs(T.SortPlayers(r.misplaced, nameOf, raid, guild)) do
            if i > 8 then parts[#parts + 1] = "..." break end
            local name = T.Names(m.name, { m.name }, nil, raid, guild)
            parts[i] = m.wantSeat and ("%s (seat %d, wants %d)"):format(name, m.seat, m.wantSeat)
                or ("%s (group %d, wants %d)"):format(name, m.group, m.want)
        end
        P.Print("  still out of place: " .. table.concat(parts, ", "))
    end
end

local function finish(ok, reason)
    local r = run
    if not r then return end
    run = nil
    if r.timer then r.timer:Cancel() end
    local raid = P.ReadRaid()
    -- someone may have come or gone since the last pass
    if IsInRaid() and membersKey(raid) ~= r.members then
        local fine, target = pcall(P.Plan.Resolve, r.setup, raid)
        if fine then r.target = target end
    end
    local fine, misplaced = pcall(Sort.Misplaced, raid, r.target, r.seats)
    if not fine then misplaced = {} end
    local notes = {}
    for _, n in ipairs(r.target.notes) do notes[#notes + 1] = n end
    for _, n in ipairs(r.extra) do notes[#notes + 1] = n end
    if ok and #misplaced > 0 then ok, reason = false, "not fully sorted" end
    report({ setup = r.name, ok = ok, reason = reason, notes = notes, misplaced = misplaced, calls = r.calls,
        passes = r.passes, secs = elapsed(r), seats = r.seats, unlisted = r.target.unlisted })
end

function Sort.Stop(reason) finish(false, reason or "stopped") end

-- Runs a piece of the driver. A Lua error in it ends the sort with a report instead of leaving it "already sorting".
local function guarded(fn, ...)
    local ok, err = pcall(fn, ...)
    if ok then return end
    geterrorhandler()(err)
    if run then finish(false, "stopped by an error in Placecard") end
end

-- One timer at a time; a stale one finds a different generation and does nothing.
local function later(delay, fn)
    local r = run
    if r.timer then r.timer:Cancel() end
    r.gen = r.gen + 1
    local gen = r.gen
    r.timer = C_Timer.NewTimer(math.max(0, delay), function()
        if run == r and r.gen == gen then
            r.timer = nil
            guarded(fn)
        end
    end)
end

local step, newPass

-- Combat: end the sort, or with sort.resume hold it until nobody has been fighting for SETTLE seconds. The plan is
-- thrown away either way: a resumed sort starts from the raid as it is then.
local function waitOut()
    local r = run
    if not IsInRaid() then return finish(false, "you left the raid") end
    if not Sort.CanMove() then return finish(false, "you lost lead/assist") end
    if P.db.sort.resume == false then return finish(false, "combat started") end
    if r.pausedFor + GetTime() - r.pausedAt > Sort.PAUSE_MAX then return finish(false, "combat went on too long") end
    local fighting = Sort.Fighting(P.ReadRaid())
    if fighting then
        r.quietAt = nil
        if fighting ~= r.fighting then
            r.fighting = fighting
            P.Notify("sort")
        end
    else
        r.quietAt = r.quietAt or GetTime()
        if GetTime() - r.quietAt >= Sort.SETTLE then
            r.pausedFor = r.pausedFor + GetTime() - r.pausedAt
            r.pausedAt, r.quietAt, r.fighting, r.tries = nil, nil, nil, 0
            P.Notify("sort")
            return newPass()
        end
    end
    later(1, waitOut)
end

local function combat(who)
    local r = run
    if r.pausedAt then return end
    if P.db.sort.resume == false then return finish(false, "combat started" .. (who and " (" .. who .. ")" or "")) end
    r.waiting, r.pausedAt, r.quietAt, r.fighting = nil, GetTime(), nil, who or "you"
    if P.db.sort.chat and not r.saidPaused then
        r.saidPaused = true
        P.Print(("%s paused: combat. It goes on when everyone is out; /pc stop cancels it."):format(r.name))
    end
    P.Notify("sort")
    later(1, waitOut)
end

local function guard(raid)
    if not IsInRaid() then finish(false, "you left the raid") return false end
    if not Sort.CanMove() then finish(false, "you lost lead/assist") return false end
    local fighting = Sort.Fighting(raid)
    if fighting then combat(fighting) return false end
    return true
end

newPass = function()
    local r = run
    r.waiting = nil
    local raid = P.ReadRaid()
    if not guard(raid) then return end
    r.passes = r.passes + 1
    r.tries = r.tries + 1
    if membersKey(raid) ~= r.members then
        r.tries = 1 -- people coming and going isn't the raid refusing to settle (MAX_CALLS still bounds it)
        r.members = membersKey(raid)
        r.target = P.Plan.Resolve(r.setup, raid)
    end
    if r.tries > Sort.MAX_PASSES then return finish(false, "the raid didn't settle") end
    r.extra = {}
    r.ops = Sort.Plan(Sort.Model(raid), r.target, r.seats, r.extra)
    r.i = 1
    if #r.ops == 0 then return finish(true) end
    step()
end

step = function()
    local r = run
    if r.i > #r.ops then return newPass() end
    if r.calls >= Sort.MAX_CALLS then return finish(false, "too many moves") end
    local raid = P.ReadRaid()
    if not guard(raid) then return end
    local op = r.ops[r.i]
    local a, b = raid.byName[op.a], op.b and raid.byName[op.b]
    if not a or (op.kind == "swap" and not b) then return newPass() end
    r.before = Sort.Model(raid)
    r.calls = r.calls + 1
    r.sentAt = GetTime()
    r.waiting = op
    if op.kind == "move" then
        SetRaidSubgroup(a.index, op.g)
    else
        SwapRaidSubgroup(a.index, b.index)
    end
    later(Sort.TIMEOUT, function() Sort.Check(true) end)
    P.Notify("sort")
end

-- After GROUP_ROSTER_UPDATE (or the timeout): did the last call land as predicted?
function Sort.Check(timedOut)
    local r = run
    if not r or not r.waiting then return end
    local op = r.waiting
    local raid = P.ReadRaid()
    local now = Sort.Model(raid)
    local wait = r.sentAt + interval() - GetTime()
    if same(now, op.after, op.phase == 2) then
        r.waiting = nil
        r.i = r.i + 1
        later(wait, step)
    elseif not timedOut and not landed(op, r.before, now) then
        -- someone else's roster update (a join, a leave, a move by hand). Planning now would check the next call
        -- against this one's result, and every one after it: keep waiting for ours
        return
    else
        r.waiting = nil
        later(wait, newPass)
    end
end

-- Sort.Start(setup[, name]) -> true, or false + why. The report arrives through P.Notify("sort", report).
function Sort.Start(setup, name)
    if run then return false, "already sorting" end
    if not setup then return false, "no setup" end
    if not IsInRaid() then return false, "you're not in a raid" end
    if not Sort.CanMove() then return false, "you need raid lead or assist" end
    local raid = P.ReadRaid()
    local fighting = Sort.Fighting(raid)
    if fighting then return false, "someone is in combat (" .. fighting .. ")" end
    run = { setup = setup, name = name or setup.name or "Setup", seats = P.db.sort.seats ~= false, calls = 0,
        passes = 0, gen = 0, tries = 0, started = GetTime(), pausedFor = 0, extra = {}, members = membersKey(raid),
        target = P.Plan.Resolve(setup, raid) }
    setup.used = time()
    P.Notify("sort")
    guarded(newPass)
    return true
end

P.On("GROUP_ROSTER_UPDATE", function()
    if run and run.waiting then guarded(Sort.Check, false) end
end)

P.On("PLAYER_REGEN_DISABLED", function()
    if run then guarded(combat) end
end)
