local CoreDiagnostics = require "modelus-core/Diagnostics"
local Diagnostics = {}
ModelusAutoLootDiagnostics = Diagnostics

local MAX_REPORTS, MAX_BLOCKED, MIN_INTERVAL, HEARTBEAT, MAX_BATCH_RESULTS = 20, 4, 120, 600, 32
local MAX_TYPES, MAX_ROOTS, MAX_ERROR, MAX_LINE = 8, 4, 160, 2048
local PREFIX = "[Modelus][AutoLoot][diag] diagnostics=unreleased"
local counterNames = { "containersWalked", "traversed", "eligibilityChecks", "typesObserved",
    "matched", "typeUnobserved", "candidates", "actionsBuilt", "validationFalse",
    "validationError", "baseFalse", "baseError", "addAttempts", "addNil", "addPresent" }
local state = { frame = 0, reports = 0, blocked = 0, batchResults = 0, last = -MIN_INTERVAL, signature = nil,
    primary = nil, pendingPoll = nil, firstSource = nil, readonlyFailure = nil,
    actionFailure = nil, gates = {}, pendingSignature = nil, firstPollReported = false,
    weakTypes = setmetatable({}, { __mode = "k" }) }

local function fresh()
    local result = {}
    for _, key in ipairs(counterNames) do result[key] = 0 end
    result.roots, result.guards, result.detail, result.types, result.typeSet = {}, {}, {}, {}, {}
    return result
end

local function text(value)
    if type(value) ~= "string" then return "unknown" end
    value = value:gsub("[%c]", "?")
    if #value > MAX_ERROR then value = value:sub(1, MAX_ERROR) end
    return value
end

local function scalar(value)
    if type(value) == "string" then return text(value) end
    if type(value) == "boolean" then return value and "true" or "false" end
    if type(value) == "number" then return string.format("%.0f", value) end
    return "unknown"
end

local function observe(kind, fields)
    pcall(function()
        fields = type(fields) == "table" and fields or {}
        if kind == "poll.begin" then state.primary = fresh(); return end
        if kind == "source.scan" then
            if fields.refresh then
                state.primary = state.primary or fresh()
                state.primary.rootsAccepted = fields.roots
                if fields.record then
                    state.primary.rootsSkipped = fields.record.rootsSkipped
                    state.primary.world = fields.record.world
                    state.primary.floor = fields.record.floor
                end
                if fields.rootDetails then state.primary.roots = fields.rootDetails end
            elseif fields.failure then
                state.readonlyFailure = { method = fields.failure.method, broad = fields.failure.broad,
                    failureKind = fields.failure.failureKind,
                    error = type(fields.failure.error) == "string" and text(fields.failure.error) or nil }
            end
            return
        end
        if kind == "source.reject" or kind == "native.failure" then
            local failure = { kind = kind, method = fields.method,
                error = type(fields.error) == "string" and text(fields.error) or nil,
                broad = fields.broad, guard = fields.guard, missing = fields.missing,
                failureKind = fields.failureKind }
            if fields.guard and state.primary and #state.primary.guards < MAX_ROOTS then
                state.primary.guards[#state.primary.guards + 1] = fields.guard
            end
            if fields.refresh then state.firstSource = state.firstSource or failure
            else state.readonlyFailure = failure end
            return
        end
        if kind == "action" and fields.deferred then state.actionFailure = text(fields.outcome); return end
        local rec = state.primary
        if not rec then return end
        if kind == "walk" then
            if fields.containers then rec.containersWalked = rec.containersWalked + fields.containers end
            if fields.traversed then rec.traversed = rec.traversed + fields.traversed end
        elseif kind == "item" then
            rec.eligibilityChecks = rec.eligibilityChecks + 1
            if fields.typeObserved then rec.typesObserved = rec.typesObserved + 1 else rec.typeUnobserved = rec.typeUnobserved + 1 end
            if fields.matched then rec.matched = rec.matched + 1 end
            if fields.candidate then rec.candidates = rec.candidates + 1 end
            if fields.item and fields.fullType and fields.allowed then
                state.weakTypes[fields.item] = text(fields.fullType)
                local fullType = text(fields.fullType)
                if fields.matched and not rec.typeSet[fullType] and #rec.types < MAX_TYPES then
                    rec.typeSet[fullType] = true
                    rec.types[#rec.types + 1] = fullType
                end
            end
            if fields.reason and #rec.detail < MAX_ROOTS then
                local detail = text(fields.reason)
                for _, key in ipairs({ "owned", "unwanted", "broken", "food", "foodClassUnknown",
                    "rotten", "removal", "destination", "capacity" }) do
                    if fields[key] ~= nil then detail = detail .. "," .. key .. "=" .. scalar(fields[key]) end
                end
                rec.detail[#rec.detail + 1] = { reason = detail }
            end
        elseif kind == "action" then
            local key = fields.counter
            if key == "actionsBuilt" or key == "validationFalse" or key == "validationError"
                    or key == "baseFalse" or key == "baseError" or key == "addAttempts"
                    or key == "addNil" or key == "addPresent" then rec[key] = rec[key] + 1 end
            if fields.outcome and #rec.detail < MAX_ROOTS then
                local detail = text(fields.outcome)
                if type(fields.error) == "string" then detail = detail .. ":" .. text(fields.error) end
                if fields.method then detail = text(fields.method) .. "/" .. detail end
                rec.detail[#rec.detail + 1] = { reason = detail }
            end
        elseif kind == "source.scan" then
            if fields.roots then rec.rootsAccepted = fields.roots end
        elseif kind == "guard" then
            if #rec.guards < MAX_ROOTS then rec.guards[#rec.guards + 1] = fields end
        elseif kind == "allowlist" or kind == "unavailable" then
            if kind == "allowlist" then rec.allowlistCount, rec.allowlistStatus = fields.count, fields.status
            else
                rec.unavailable = fields
            end
        elseif kind == "candidate" then rec.candidates = rec.candidates + 1
        elseif kind == "source.reject" then
            state.firstSource = state.firstSource or { broad = fields.broad, method = fields.method,
                error = fields.error, refresh = fields.refresh, guard = fields.guard }
        end
    end)
end

local function renderRecord(rec)
    local parts = {}
    for _, key in ipairs(counterNames) do parts[#parts + 1] = key .. "=" .. scalar(rec[key]) end
    if rec.rootsAccepted ~= nil then parts[#parts + 1] = "roots=" .. scalar(rec.rootsAccepted) end
    if rec.rootsSkipped ~= nil then parts[#parts + 1] = "rootsSkipped=" .. scalar(rec.rootsSkipped) end
    if rec.world ~= nil then parts[#parts + 1] = "world=" .. scalar(rec.world) end
    if rec.floor ~= nil then parts[#parts + 1] = "floor=" .. scalar(rec.floor) end
    if rec.allowlistCount ~= nil then parts[#parts + 1] = "allowlist=" .. scalar(rec.allowlistCount) .. ":" .. text(rec.allowlistStatus) end
    if rec.gates then
        local keys = { "okDead", "dead", "okGhost", "ghost", "okVehicle", "vehiclePresent",
            "okMoving", "moving", "okBusy", "busy" }
        for _, key in ipairs(keys) do
            if rec.gates[key] ~= nil then parts[#parts + 1] = key .. "=" .. scalar(rec.gates[key]) end
        end
    end
    if rec.unavailable then
        for _, key in ipairs({ "okDead", "dead", "okVehicle", "vehiclePresent", "okMoving", "moving",
            "okAttacking", "attacking", "okStrafing", "strafing" }) do
            if rec.unavailable[key] ~= nil then parts[#parts + 1] = "unavailable." .. key .. "=" .. scalar(rec.unavailable[key]) end
        end
    end
    table.sort(rec.types)
    if #rec.types > 0 then parts[#parts + 1] = "matchedTypes=" .. table.concat(rec.types, ",") end
    for index, detail in ipairs(rec.detail) do
        if index <= MAX_ROOTS and detail.reason then parts[#parts + 1] = "reject" .. index .. "=" .. text(detail.reason) end
    end
    for index, root in ipairs(rec.roots) do
        if index <= MAX_ROOTS then parts[#parts + 1] = "root" .. index .. "=" .. scalar(root.index)
            .. ":floor=" .. scalar(root.floor) .. ":" .. text(root.outcome) end
    end
    for index, guard in ipairs(rec.guards) do
        if index <= MAX_ROOTS then
            parts[#parts + 1] = "guard" .. index .. "=" .. text(guard.site) .. "/" .. text(guard.method)
                .. "/" .. text(guard.predicate) .. ":" .. scalar(guard.ok)
        end
    end
    return table.concat(parts, " ")
end

local function gateSignature()
    local keys = { "okDead", "dead", "okGhost", "ghost", "okVehicle", "vehiclePresent",
        "okMoving", "moving", "okBusy", "busy" }
    local values = {}
    for _, key in ipairs(keys) do values[#values + 1] = key .. "=" .. scalar(state.gates[key]) end
    return table.concat(values, ",")
end

local function report(reason, blocked, rec)
    if state.reports >= MAX_REPORTS or (blocked and state.blocked >= MAX_BLOCKED) then return false end
    if state.frame - state.last < MIN_INTERVAL and reason ~= "first-blocked" and reason ~= "first-poll" then return false end
    state.reports, state.blocked, state.last = state.reports + 1, state.blocked + (blocked and 1 or 0), state.frame
    local parts = { PREFIX, "stage=" .. text(reason) }
    if state.firstSource then
        parts[#parts + 1] = "source=" .. text(state.firstSource.broad or state.firstSource.kind)
        if state.firstSource.method then parts[#parts + 1] = "method=" .. text(state.firstSource.method) end
        if type(state.firstSource.error) == "string" then parts[#parts + 1] = "error=" .. text(state.firstSource.error) end
        if state.firstSource.missing then parts[#parts + 1] = "guard=missing-method" end
        if state.firstSource.failureKind then parts[#parts + 1] = "failure=" .. text(state.firstSource.failureKind) end
        if state.firstSource.guard then
            parts[#parts + 1] = "firstGuard=" .. text(state.firstSource.guard.site) .. "/"
                .. text(state.firstSource.guard.method) .. "/" .. text(state.firstSource.guard.predicate)
        end
    end
    local readonlyMethod = state.readonlyFailure and (state.readonlyFailure.method
        or state.readonlyFailure.guard and state.readonlyFailure.guard.method)
    if state.readonlyFailure and type(readonlyMethod) == "string" then
        parts[#parts + 1] = "readonly=" .. text(state.readonlyFailure.broad or "discovery")
            .. "/" .. text(readonlyMethod)
            .. (state.readonlyFailure.failureKind and ":" .. text(state.readonlyFailure.failureKind) or "")
    end
    if state.actionFailure then parts[#parts + 1] = "deferred=" .. text(state.actionFailure); state.actionFailure = nil end
    local rendered = rec or state.primary or fresh()
    if not rendered.gates then rendered.gates = state.gates end
    parts[#parts + 1] = renderRecord(rendered)
    local line = table.concat(parts, " ")
    if #line > MAX_LINE then line = line:sub(1, MAX_LINE) end
    CoreDiagnostics.writeLine(line, MAX_LINE)
    state.firstSource = nil
    return true
end

function Diagnostics.batchResult(summary)
    pcall(function()
        if state.batchResults >= MAX_BATCH_RESULTS or type(summary) ~= "table" then return end
        local parts = { PREFIX, "stage=batch.result" }
        for _, key in ipairs({ "actions", "itemType", "objects", "attempted", "moved", "units", "movedUnits" }) do
            parts[#parts + 1] = key .. "=" .. scalar(summary[key])
        end
        local line = table.concat(parts, " ")
        if #line > MAX_LINE then line = line:sub(1, MAX_LINE) end
        state.batchResults = state.batchResults + 1
        CoreDiagnostics.writeLine(line, MAX_LINE)
    end)
end

function Diagnostics.reset()
    pcall(function()
        state.reports, state.blocked, state.last = 0, 0, -MIN_INTERVAL
        state.batchResults = 0
        state.frame, state.firstPollReported = 0, false
        state.signature, state.primary, state.pendingPoll = nil, nil, nil
        state.firstSource, state.readonlyFailure, state.actionFailure = nil, nil, nil
        state.pendingSignature = nil
        state.blockedSignature = nil
        for key in pairs(state.gates) do state.gates[key] = nil end
        state.weakTypes = setmetatable({}, { __mode = "k" })
    end)
end

function Diagnostics.onFrame(playerNum, fields, accepted)
    pcall(function()
        if playerNum ~= 0 then return end
        state.frame = state.frame + 1
        for _, key in ipairs({ "okDead", "dead", "okGhost", "ghost", "okVehicle", "vehiclePresent",
            "okMoving", "moving", "okBusy", "busy" }) do state.gates[key] = nil end
        if type(fields) == "table" then
            local valueGateKeys = { dead = "okDead", ghost = "okGhost", vehiclePresent = "okVehicle",
                moving = "okMoving", busy = "okBusy" }
            for _, key in ipairs({ "okDead", "dead", "okGhost", "ghost", "okVehicle", "vehiclePresent",
                "okMoving", "moving", "okBusy", "busy" }) do
                local value = fields[key]
                if type(value) == "boolean" then state.gates[key] = value end
                if valueGateKeys[key] and fields[valueGateKeys[key]] ~= nil and type(value) ~= "boolean" then
                    state.gates[key] = "unknown"
                end
            end
        end
        if state.primary then state.primary.gates = state.gates end
        if state.pendingPoll and not state.firstPollReported then
            local rec = state.pendingPoll
            if report("first-poll", false, rec) then
                state.pendingPoll, state.firstPollReported = nil, true
                state.signature = renderRecord(rec)
            end
        end
        if accepted ~= true then
            if state.reports == 0 then
                if report("first-blocked", true, state.primary) then state.blockedSignature = gateSignature() end
            elseif state.blocked < MAX_BLOCKED and state.frame - state.last >= MIN_INTERVAL then
                local signature = gateSignature()
                if signature ~= state.blockedSignature and report("blocked-changed", true, state.primary) then
                    state.blockedSignature = signature
                end
            end
            return
        end
        if state.pendingPoll and state.frame - state.last >= MIN_INTERVAL then
            local rec = state.pendingPoll
            local signature = state.pendingSignature or renderRecord(rec)
            local changed = signature ~= state.signature
            local due = changed or not changed and state.frame - state.last >= HEARTBEAT
            if due then
                local reason = changed and "changed" or "heartbeat"
                if report(reason, false, rec) then state.pendingPoll = nil; state.signature = signature end
            end
        elseif state.actionFailure then report("deferred-action", false, state.primary)
        elseif state.firstSource then report("source-failure", false, state.primary)
        elseif state.frame - state.last >= HEARTBEAT and state.primary then
            local signature = renderRecord(state.primary)
            if signature == state.signature then report("heartbeat", false, state.primary)
            elseif state.frame - state.last >= MIN_INTERVAL then report("changed", false, state.primary) end
            state.signature = signature
        end
    end)
end

function Diagnostics.observe(kind, fields) observe(kind, fields) end

function Diagnostics.finishPoll(outcome)
    pcall(function()
        local rec = state.primary or fresh()
        rec.outcome = text(outcome)
        if not state.pendingPoll or state.firstPollReported then
            state.pendingPoll = rec
            state.pendingSignature = renderRecord(rec)
        end
    end)
end

return Diagnostics
