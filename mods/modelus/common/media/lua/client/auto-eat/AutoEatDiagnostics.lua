local okCore, Core = pcall(require, "modelus-core/Diagnostics")
local Trace = {}
local state

local function reset()
    state = { poll = 0, lastEmit = 0, lastReason = nil, decisions = {}, asyncCount = 0 }
end
reset()

local function finite(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function queueSnapshot(player)
    local queues = ISTimedActionQueue and ISTimedActionQueue.queues
    if type(queues) ~= "table" then return nil end
    local entry = queues[player]
    if entry == nil then return {} end
    if type(entry) ~= "table" or type(entry.queue) ~= "table" then return nil end
    local queue = entry.queue
    local count = #queue
    if count > 32 then return nil end
    local keys = 0
    for index in pairs(queue) do
        keys = keys + 1
        if keys > 32 or type(index) ~= "number" or index % 1 ~= 0
                or index < 1 or index > count then return nil end
    end
    if keys ~= count then return nil end
    local result = {}
    for index = 1, count do
        if queue[index] == nil then return nil end
        result[index] = queue[index]
    end
    return result
end

local function emit(message)
    if okCore and type(Core) == "table" and type(Core.log) == "function" then
        pcall(Core.log, "AutoEatTrace", "INFO", "autoeat-v1 " .. message)
    end
end

function Trace.reset()
    reset()
end

function Trace.player(player)
    if state.player ~= player then
        reset()
        state.player = player
    end
end

function Trace.beginPoll()
    state.inPoll = true
end

function Trace.can(code, id)
    state.asyncCount = state.asyncCount + 1
    state.async = code
    state.asyncId = id
end

function Trace.dispatch(code)
    state.dispatch = code
end

function Trace.reading(name, value)
    state.readings = state.readings or {}
    if not finite(value) or value < 0 or (name == "hunger" and value > 1)
            or (name == "fullness" and value > 4) then
        state.readings[name] = "anomalous"
    else
        state.readings[name] = "valid"
    end
end

function Trace.before(player, item)
    local okQueue, previous = pcall(queueSnapshot, player)
    if not okQueue then previous = nil end
    local ok, hunger = pcall(function() return item:getHungChange() end)
    return { previous = previous, hunger = ok and finite(hunger) and hunger or nil }
end

function Trace.after(player, item, before)
    if state.pending then Trace.can("observation_busy"); return end
    local okQueue, current = pcall(queueSnapshot, player)
    if not okQueue then current = nil end
    if not before or not before.previous or not current then
        Trace.can("queue_unavailable")
        return
    end
    local previous = {}
    for _, action in ipairs(before.previous) do previous[action] = true end
    local matched, count = nil, 0
    for _, action in ipairs(current) do
        local okAction, matches = pcall(function()
            return action.Type == "ISEatFoodAction" and action.item == item
        end)
        if not okAction then Trace.can("queue_unavailable"); return end
        if not previous[action] and matches then
            matched, count = action, count + 1
        end
    end
    if count > 1 then
        Trace.can("queue_ambiguous")
    elseif count == 0 then
        Trace.can("action_not_observed")
    else
        state.attemptId = (state.attemptId or 0) + 1
        state.pending = { player = player, item = item, action = matched,
            hunger = before.hunger, polls = 0, id = state.attemptId, skip = state.inPoll }
        Trace.can("action_observed", state.attemptId)
    end
end

local function observe(player)
    local pending = state.pending
    if not pending then return end
    if pending.player ~= player then state.pending = nil; return end
    if pending.skip then pending.skip = false; return end
    pending.polls = pending.polls + 1
    local okQueue, queue = pcall(queueSnapshot, player)
    if not okQueue then queue = nil end
    if not queue then
        Trace.can("effect_inconclusive", pending.id)
        state.pending = nil
        return
    end
    for _, action in ipairs(queue) do
        if action == pending.action then
            if pending.polls >= 5 then
                Trace.can("effect_inconclusive", pending.id)
                state.pending = nil
            end
            return
        end
    end
    local ok, present, hunger = pcall(function()
        local inventory = player:getInventory()
        local carried = inventory and inventory:containsRecursive(pending.item)
        if not carried then return false end
        return true, pending.item:getHungChange()
    end)
    if ok and present and finite(hunger) and finite(pending.hunger)
            and pending.hunger < 0 and hunger > pending.hunger and hunger <= 0 then
        Trace.can("effect_partial_compatible", pending.id)
    else
        Trace.can("effect_inconclusive", pending.id)
    end
    state.pending = nil
end

function Trace.poll(player, reason, detail)
    Trace.player(player)
    observe(player)
    state.inPoll = false
    state.poll = state.poll + 1
    local decision = reason .. (detail and (":" .. detail) or "")
    local readings = state.readings or {}
    decision = decision .. ";hunger=" .. (readings.hunger or "not_checked")
        .. ";fullness=" .. (readings.fullness or "not_checked")
    local stages = {
        hunger_unavailable = 0, hunger_below = 0,
        fullness_unavailable = 1, fullness_limit = 1,
        queue_unavailable = 2, queue_busy = 2,
        movement = 3, inventory_unavailable = 4, no_food = 4, no_eligible = 4,
        dispatch = 5,
    }
    local stage = stages[reason] or 0
    decision = decision .. ";q=" .. (stage >= 2 and "yes" or "not_checked")
        .. ";m=" .. (stage >= 3 and "yes" or "not_checked")
        .. ";s=" .. (stage >= 4 and "yes" or "not_checked")
        .. ";d=" .. (stage >= 5 and "yes" or "not_checked")
    state.readings = nil
    local last = state.decisions[#state.decisions]
    if last and last.value == decision then
        last.count = last.count + 1
    else
        state.decisions[#state.decisions + 1] = { value = decision, count = 1 }
    end
    if state.lastReason and state.lastReason ~= decision then state.changed = true end
    state.lastReason = decision
    if reason == "dispatch" then state.activity = true end
    local due = state.poll == 1 or (state.poll - state.lastEmit >= 5
        and (state.changed or state.activity or state.async or state.poll - state.lastEmit >= 20))
    if due then
        local decisions = {}
        for _, entry in ipairs(state.decisions) do
            decisions[#decisions + 1] = entry.value .. (entry.count > 1 and ("*" .. entry.count) or "")
        end
        local message = "poll=" .. state.poll .. " decisions=" .. table.concat(decisions, ",")
        if state.dispatch then message = message .. " dispatch=" .. state.dispatch end
        if state.async then
            message = message .. " event=" .. state.async .. " previous=" .. (state.asyncCount - 1)
            if state.asyncId then message = message .. " attempt=" .. state.asyncId end
        end
        emit(message)
        state.lastEmit, state.decisions, state.changed, state.activity = state.poll, {}, false, false
        state.async, state.asyncCount, state.asyncId = nil, 0, nil
        state.dispatch = nil
    end
end

return Trace
