local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local path = "mods/modelus/common/media/lua/client/auto-loot/AutoLootDiagnostics.lua"
local function freshSink(throwing)
    local lines = {}
    local env = setmetatable({ print = function(line)
        if throwing then error("logger failure") end
        lines[#lines + 1] = line
    end }, { __index = _G })
    local chunk = assert(loadfile(path)); setfenv(chunk, env); chunk()
    return env.ModelusAutoLootDiagnostics, lines
end
local function frames(diagnostics, count, accepted, fields)
    for _ = 1, count do diagnostics.onFrame(0, fields or {}, accepted ~= false) end
end

local diagnostics, lines = freshSink()
do
    local batch, captured = freshSink()
    local cases = {
        { actions=1, itemType="Base.Nails", objects=20, attempted=20, moved=20, units=20, movedUnits=20 },
        { actions=1, itemType="Base.Nails", objects=1, attempted=1, moved=1, units=100, movedUnits=100 },
        { actions=1, itemType="Base.Nails", objects=3, attempted=2, moved=1, units="unknown", movedUnits=1 },
        { actions=0, itemType="Base.Nails", objects=2, attempted=0, moved=0, units=2, movedUnits=0 },
    }
    for index, summary in ipairs(cases) do
        batch.batchResult(summary)
        expect(#captured == index and captured[index]:find("stage=batch.result", 1, true),
            "one terminal batch line per outcome")
        for _, key in ipairs({"actions", "itemType", "objects", "attempted", "moved", "units", "movedUnits"}) do
            local actual = captured[index]:match(key .. "=([^%s]+)")
            expect(actual == tostring(summary[key]), "exact batch field " .. key)
        end
    end
    for _ = 1, 40 do batch.batchResult(cases[1]) end
    expect(#captured == 32, "batch results have a separate 32-line budget")
    batch.observe("poll.begin", {}); batch.finishPoll("first"); batch.onFrame(0, {}, true)
    for index = 1, 20 do
        batch.observe("poll.begin", {}); batch.observe("walk", {containers=index}); batch.finishPoll("change")
        frames(batch, 120)
    end
    local polls, batches = 0, 0
    for _, line in ipairs(captured) do
        if line:find("stage=batch.result", 1, true) then batches = batches + 1 else polls = polls + 1 end
    end
    expect(batches == 32 and polls == 20, "batch budget does not consume the 20-line poll budget")
    batch.reset()
    batch.batchResult(cases[1])
    expect(#captured == 53 and captured[#captured]:find("stage=batch.result", 1, true),
        "reset renews the batch budget")
end
expect(type(diagnostics.reset) == "function" and type(diagnostics.onFrame) == "function"
    and type(diagnostics.observe) == "function" and type(diagnostics.finishPoll) == "function",
    "four protected public recorder functions are available")
diagnostics.onFrame(0, { okDead = true, dead = true, okGhost = true, ghost = false,
    okVehicle = true, vehiclePresent = false, okMoving = true, moving = false, okBusy = true, busy = false }, false)
expect(#lines == 1 and lines[1]:find("stage=first%-blocked") and lines[1]:find("dead=true"),
    "first blocked idle gate reports immediately with existing values")
diagnostics.observe("poll.begin", {})
diagnostics.observe("walk", { containers = 2, traversed = 3 })
diagnostics.finishPoll("snapshot-nil")
diagnostics.onFrame(0, {}, true)
expect(#lines == 2 and lines[2]:find("stage=first%-poll") and lines[2]:find("containersWalked=2")
    and lines[2]:find("traversed=3"), "first completed poll survives the blocked report and includes observation counters")
diagnostics.onFrame(1, {}, false)
expect(#lines == 2, "non-local player callback does not consume recorder frame or report budget")

local throttled, throttleLines = freshSink()
throttled.observe("poll.begin", {}); throttled.finishPoll("nil")
throttled.onFrame(0, {}, true)
throttled.observe("poll.begin", {}); throttled.observe("walk", { containers = 1 }); throttled.finishPoll("exhausted")
frames(throttled, 119)
expect(#throttleLines == 1, "changed poll waits for 120 local callbacks")
throttled.onFrame(0, {}, true)
expect(#throttleLines == 2 and throttleLines[2]:find("containersWalked=1"),
    "changed poll reports on the 120th callback without losing its evidence")
throttled.observe("poll.begin", {}); throttled.observe("walk", { containers = 1 }); throttled.finishPoll("exhausted")
frames(throttled, 599)
expect(#throttleLines == 2, "unchanged poll waits for 600 callbacks")
throttled.onFrame(0, {}, true)
expect(#throttleLines == 3 and throttleLines[3]:find("stage=heartbeat"), "unchanged state emits 600-callback heartbeat")

local blocked, blockedLines = freshSink()
local gates = { okDead = true, dead = true }
blocked.onFrame(0, gates, false)
for index = 1, 6 do
    gates.dead = index % 2 == 0
    frames(blocked, 120, false, gates)
end
expect(#blockedLines == 4, "blocked diagnostics stop at the four-report episode quota")
blocked.observe("poll.begin", {}); blocked.finishPoll("nil"); blocked.onFrame(0, {}, true)
expect(#blockedLines == 5, "blocked quota leaves budget for the first idle poll")

local capped, capLines = freshSink()
capped.observe("poll.begin", {}); capped.finishPoll("first"); capped.onFrame(0, {}, true)
for index = 1, 19 do
    capped.observe("poll.begin", {}); capped.observe("walk", { containers = index }); capped.finishPoll("change")
    frames(capped, 120)
end
capped.observe("poll.begin", {}); capped.observe("walk", { containers = 999 }); capped.finishPoll("over-cap")
frames(capped, 120)
expect(#capLines == 20, "episode enforces a hard 20-line report ceiling")

local privacy, privacyLines = freshSink()
privacy.observe("poll.begin", {})
privacy.observe("item", { typeObserved = true, fullType = "Base.UnselectedSentinel", allowed = false, matched = false })
privacy.observe("item", { typeObserved = true, fullType = "Base.Disinfectant", allowed = true, matched = true, item = {} })
privacy.observe("item", { typeObserved = false, reason = "source_validation" })
privacy.observe("candidate", {})
privacy.finishPoll("exhausted"); privacy.onFrame(0, {}, true)
expect(privacyLines[1]:find("Base.Disinfectant", 1, true) ~= nil
    and privacyLines[1]:find("Base.UnselectedSentinel", 1, true) == nil,
    "only exact allowlisted item types may appear in diagnostics")
expect(privacyLines[1]:find("typesObserved=2") and privacyLines[1]:find("matched=1")
    and privacyLines[1]:find("typeUnobserved=1") and privacyLines[1]:find("candidates=1"),
    "type observation, match, unobserved type, and candidates have distinct counters")
expect(privacyLines[1]:find("containersWalked=") < privacyLines[1]:find("matched="),
    "counter keys render in stable order")

local bounded, boundedLines = freshSink()
bounded.observe("poll.begin", {})
for index = 1, 10 do
    bounded.observe("item", { typeObserved = true, fullType = "Base.Type" .. tostring(index),
        allowed = true, matched = true, item = {} })
end
local roots = {}
for index = 1, 10 do roots[index] = { index = index, floor = index % 2 == 0, outcome = "accepted" } end
local scanRecord = { rootsAccepted = 10, rootsSkipped = 0, roots = roots, guards = {}, detail = {}, types = {}, typeSet = {} }
bounded.observe("source.scan", { refresh = true, roots = 10, rootDetails = roots, record = scanRecord })
bounded.finishPoll("bounded"); bounded.onFrame(0, {}, true)
expect(boundedLines[1]:find("Base.Type8", 1, true) and not boundedLines[1]:find("Base.Type9", 1, true),
    "matched type details are capped at eight")
expect(boundedLines[1]:find("root4=") and not boundedLines[1]:find("root5="),
    "anonymous root details are capped at four")

local lineBounded, lineBoundedLines = freshSink()
lineBounded.observe("poll.begin", {})
local oversizedRecord = { rootsAccepted = 4, rootsSkipped = 4, world = 4, floor = true,
    roots = {}, guards = {}, detail = {}, types = {}, typeSet = {} }
for index = 1, 4 do
    oversizedRecord.roots[index] = { index = index, floor = true, outcome = string.rep("r", 160) }
    oversizedRecord.guards[index] = { site = string.rep("s", 160), method = string.rep("m", 160),
        predicate = "mismatch", ok = false }
    oversizedRecord.detail[index] = { reason = string.rep("d", 160) }
end
for index = 1, 8 do
    local fullType = "Base." .. string.rep("T", 150) .. tostring(index)
    oversizedRecord.types[index] = fullType
    oversizedRecord.typeSet[fullType] = true
end
lineBounded.observe("source.scan", { refresh = true, roots = 4, rootDetails = oversizedRecord.roots,
    record = nil })
for index = 1, 4 do
    lineBounded.observe("item", { typeObserved = true, reason = string.rep("d", 160) })
    lineBounded.observe("guard", oversizedRecord.guards[index])
end
for index = 1, 8 do
    lineBounded.observe("item", { typeObserved = true, fullType = "Base." .. string.rep("T", 150) .. tostring(index),
        allowed = true, matched = true, item = {} })
end
lineBounded.finishPoll("bounded-line")
lineBounded.onFrame(0, {}, true)
expect(#lineBoundedLines[1] <= 2048 and lineBoundedLines[1]:find("containersWalked=0"),
    "long diagnostic details truncate at 2048 bytes after stage and main counters")

local failure, failureLines = freshSink()
failure.observe("poll.begin", {})
failure.observe("source.reject", { refresh = true, broad = "discovery", method = "getGridSquare",
    error = string.rep("bad\r\n", 80), failureKind = "call_threw",
    guard = { site = "snapshot", method = "getGridSquare", predicate = "value", ok = false } })
failure.observe("source.scan", { refresh = false, success = true })
failure.finishPoll("snapshot-nil"); failure.onFrame(0, {}, true)
expect(failureLines[1]:find("method=getGridSquare", 1, true)
    and failureLines[1]:find("failure=call_threw", 1, true),
    "earliest refresh failure survives a nested successful readonly scan")
expect(not failureLines[1]:find("\r") and not failureLines[1]:find("\n")
    and #failureLines[1] <= 2048, "error controls and physical output length are bounded")
local errorStart = failureLines[1]:find("error=", 1, true)
local errorEnd = failureLines[1]:find(" ", errorStart or 1, true) or (#failureLines[1] + 1)
expect(errorStart and errorEnd - errorStart - #"error=" <= 160,
    "source exception payload is limited to 160 characters")

local deferred, deferredLines = freshSink()
deferred.observe("poll.begin", {})
deferred.observe("action", { counter = "baseFalse", outcome = "base_false", method = "base.isValid" })
deferred.observe("action", { counter = "baseError", outcome = "base_error", error = "native\rerror" })
deferred.observe("action", { deferred = true, outcome = "transfer_rejected" })
expect(#deferredLines == 0, "action failure is not printed from the action callback")
deferred.onFrame(0, {}, true)
expect(#deferredLines == 1 and deferredLines[1]:find("deferred=transfer_rejected", 1, true)
    and deferredLines[1]:find("baseFalse=1") and deferredLines[1]:find("baseError=1"),
    "base false/error are distinct and deferred rejection prints on a later frame")

local throwing = freshSink(true)
expect(pcall(function()
    throwing.observe("poll.begin", {}); throwing.finishPoll("nil"); throwing.onFrame(0, {}, true)
    throwing.observe("unexpected", setmetatable({}, { __index = function() error("field access") end }))
end), "diagnostic sink and unexpected fields cannot throw into mod behavior")
local resetEpisode, resetLines = freshSink()
resetEpisode.onFrame(0, {}, false)
resetEpisode.reset()
resetEpisode.onFrame(0, {}, false)
expect(#resetLines == 2, "valid toggle reset starts a fresh report episode")

local baselineDirectory = os.getenv("MODELUS_AUTOLOOT_BASELINE_DIR")
local parityScenarios = {
    { "idle-dead", { dead = true } }, { "idle-ghost", { ghost = true } },
    { "idle-vehicle", { vehicle = true } }, { "idle-moving", { moving = true } },
    { "idle-busy", { busy = true } }, { "idle-dead-pcall-error", { errorGate = "dead" } },
    { "idle-ghost-pcall-error", { errorGate = "ghost" } },
    { "idle-vehicle-pcall-error", { errorGate = "vehicle" } },
    { "idle-moving-pcall-error", { errorGate = "moving" } },
    { "idle-busy-pcall-error", { errorGate = "busy" } }, { "nonlocal-player", { playerNum = 1 } },
    { "snapshot-invalid-coordinates", { badCoordinates = true } }, { "zero-roots", { noRoots = true } },
    { "source-getter-missing", { sourceFailure = "missing" } },
    { "source-getter-throws", { sourceFailure = "throw" } },
    { "source-getter-success-nil", { sourceFailure = "nil" } },
    { "policy-reject", { unallowlisted = true } }, { "invalid-type", { invalidType = true } },
    { "early-membership-reject-before-type", { membershipLost = true, directItem = true } },
    { "remove-permission-short-circuit", { removeDenied = true } },
    { "destination-short-circuit", { destinationDenied = true } },
    { "capacity-short-circuit", { capacityDenied = true } },
    { "nested-walk-five-candidate-cap", { extraCandidates = 6 } },
    { "queue-add-nil", { queueReturn = false } }, { "queue-add-present", { queueReturn = true } },
    { "base-validation-false", { baseFalse = true, skipInitialQueue = true } },
    { "base-validation-error", { baseError = true, skipInitialQueue = true } },
    { "action-validation-false", { validationFalse = true } },
    { "action-validation-error", { validationError = true } },
}
local parityCount = 0
if baselineDirectory and type(ModelusAutoLootIsolatedRace) == "function" then
    local function runScenario(directory, options)
        local scenarioOptions = {}
        for key, value in pairs(options) do scenarioOptions[key] = value end
        scenarioOptions.skipInitialQueue = true
        local fixture = ModelusAutoLootIsolatedRace(directory, scenarioOptions)
        fixture.resetTrace()
        fixture.stats.queueAdds = 0
        fixture.stats.queuedIds = {}
        for _ = 1, 61 do fixture.update(fixture.actor) end
        return fixture
    end
    for _, scenario in ipairs(parityScenarios) do
        local baselineOk, baseline = pcall(runScenario, baselineDirectory, scenario[2])
        expect(baselineOk, "baseline fixture execution: " .. scenario[1] .. " / " .. tostring(baseline))
        local instrumentedOk, instrumented = pcall(runScenario, nil, scenario[2])
        expect(instrumentedOk, "instrumented fixture execution: " .. scenario[1] .. " / " .. tostring(instrumented))
        expect(table.concat(baseline.trace, "\n") == table.concat(instrumented.trace, "\n"),
            "native method trace parity: " .. scenario[1])
        expect(#baseline.trace == #instrumented.trace, "native method call count parity: " .. scenario[1])
        expect(baseline.stats.queueAdds == instrumented.stats.queueAdds
            and table.concat(baseline.stats.queuedIds, ",") == table.concat(instrumented.stats.queuedIds, ",")
            and baseline.auto._ticks == instrumented.auto._ticks,
            "outputs, candidates, queue effects, and ticks parity: " .. scenario[1])
        if scenario[2].sourceFailure then
            local diagnosticLine = ""
            for _, line in ipairs(instrumented.diagnostics) do
                if line:find("[Modelus][AutoLoot][diag]", 1, true) then diagnosticLine = line end
            end
            if scenario[2].sourceFailure == "missing" then
                expect(diagnosticLine:find("guard=missing%-method") and diagnosticLine:find("failure=not_function"),
                    "missing source getter is distinguished from false/nil and exceptions: " .. diagnosticLine)
            elseif scenario[2].sourceFailure == "throw" then
                expect(diagnosticLine:find("method=getCell", 1, true) and diagnosticLine:find("failure=call_threw", 1, true),
                    "throwing source getter retains method and exception category")
            else
                expect(diagnosticLine:find("firstGuard=snapshot/discovery/value", 1, true)
                    and not diagnosticLine:find("failure=call_threw", 1, true),
                    "successful nil source getter is recorded as a value guard, not a throw: " .. diagnosticLine)
            end
        end
        local scenarioLine = ""
        for _, line in ipairs(instrumented.diagnostics) do
            if line:find("[Modelus][AutoLoot][diag]", 1, true) then scenarioLine = line end
        end
        if scenario[1] == "early-membership-reject-before-type" then
            expect(scenarioLine:find("typesObserved=0") and scenarioLine:find("typeUnobserved=1")
                and not table.concat(instrumented.trace, "\n"):find("item-1.getFullType", 1, true),
                "source validation rejection is counted as unobserved without another full-type getter: "
                    .. scenarioLine .. " TRACE=" .. table.concat(instrumented.trace, ","))
        elseif scenario[1] == "remove-permission-short-circuit" then
            expect(not table.concat(instrumented.trace, "\n"):find("container-1.isItemAllowed", 1, true)
                and not table.concat(instrumented.trace, "\n"):find("container-1.hasRoomFor", 1, true),
                "remove rejection does not evaluate destination or capacity gates")
        elseif scenario[1] == "destination-short-circuit" then
            expect(table.concat(instrumented.trace, "\n"):find("container-1.isItemAllowed", 1, true)
                and not table.concat(instrumented.trace, "\n"):find("container-1.hasRoomFor", 1, true),
                "destination rejection does not evaluate capacity")
        elseif scenario[1] == "capacity-short-circuit" then
            expect(table.concat(instrumented.trace, "\n"):find("container-1.isItemAllowed", 1, true)
                and table.concat(instrumented.trace, "\n"):find("container-1.hasRoomFor", 1, true),
                "capacity is evaluated only after removal and destination acceptance")
        elseif scenario[1] == "nested-walk-five-candidate-cap" then
            expect(scenarioLine:find("candidates=5"), "walker counter observes the unchanged five-candidate cap")
        elseif scenario[1] == "queue-add-nil" then
            expect(scenarioLine:find("addAttempts=1") and scenarioLine:find("addNil=1")
                and scenarioLine:find("addPresent=0"), "nil queue-add return is observed without changing success behavior")
        elseif scenario[1] == "queue-add-present" then
            expect(scenarioLine:find("addAttempts=1") and scenarioLine:find("addPresent=1"),
                "present queue-add return is observed")
        elseif scenario[1] == "base-validation-false" then
            expect(scenarioLine:find("baseFalse=1") and scenarioLine:find("baseError=0"),
                "native base false is distinct from native base exception")
        elseif scenario[1] == "base-validation-error" then
            expect(scenarioLine:find("baseFalse=0") and scenarioLine:find("baseError=1"),
                "native base exception is distinct from native base false")
        elseif scenario[1] == "action-validation-false" then
            expect(scenarioLine:find("validationFalse=1"), "action revalidation false counter is observed")
        elseif scenario[1] == "action-validation-error" then
            expect(scenarioLine:find("validationError=1"), "action revalidation exception counter is observed")
        end
        parityCount = parityCount + 1
    end
    local productionEvidence = ModelusAutoLootIsolatedRace(nil, {
        skipInitialQueue = true, allowlist = "Base.Disinfectant", itemType = "Base.Disinfectant",
        extraCandidates = 2, extraTypes = { [2] = "Base.UnselectedSentinel" },
    })
    productionEvidence.resetTrace()
    for _ = 1, 61 do productionEvidence.update(productionEvidence.actor) end
    local productionLine = table.concat(productionEvidence.diagnostics, "\n")
    local matchedCount = tonumber(productionLine:match("matched=(%d+)")) or 0
    expect(productionLine:find("matchedTypes=Base.Disinfectant", 1, true) ~= nil
        and matchedCount > 0, "real AutoLoot fixture emits a matched allowlisted type and positive matched count")
    expect(productionLine:find("Base.UnselectedSentinel", 1, true) == nil,
        "real AutoLoot fixture never emits a nonallowlisted raw item type")

    local rejectedEvidence = ModelusAutoLootIsolatedRace(nil, {
        skipInitialQueue = true, allowlist = "Base.Disinfectant", itemType = "Base.Disinfectant",
        directItem = true, membershipLost = true,
    })
    rejectedEvidence.resetTrace()
    for _ = 1, 61 do rejectedEvidence.update(rejectedEvidence.actor) end
    local rejectedLine = table.concat(rejectedEvidence.diagnostics, "\n")
    expect(not table.concat(rejectedEvidence.trace, "\n"):find("item%-1%.getFullType")
        and not rejectedLine:find("matchedTypes=", 1, true),
        "source-rejected item gets no extra full-type getter or raw-name evidence")
    parityCount = parityCount + 2
    for _, rejectTransfer in ipairs({ false, true }) do
        local baseline = ModelusAutoLootIsolatedRace(baselineDirectory, { skipInitialQueue = true })
        local instrumented = ModelusAutoLootIsolatedRace(nil, { skipInitialQueue = true })
        baseline.resetTrace(); instrumented.resetTrace()
        baseline.action:start(); instrumented.action:start()
        if rejectTransfer then
            baseline.item.container = baseline.box({})
            instrumented.item.container = instrumented.box({})
        end
        baseline.action:transferItem(baseline.item)
        instrumented.action:transferItem(instrumented.item)
        expect(table.concat(baseline.trace, "\n") == table.concat(instrumented.trace, "\n"),
            "start/transfer revalidation native trace parity: " .. tostring(rejectTransfer))
        expect(baseline.stats.starts == instrumented.stats.starts
            and baseline.stats.transfers == instrumented.stats.transfers
            and baseline.stats.stops == instrumented.stats.stops
            and #baseline.source.items == #instrumented.source.items
            and #baseline.inventory.items == #instrumented.inventory.items,
            "start/transfer revalidation effects parity: " .. tostring(rejectTransfer))
        parityCount = parityCount + 1
    end
else
    print("PARITY SKIPPED: MODELUS_AUTOLOOT_BASELINE_DIR or isolated fixture factory unavailable")
end

expect(parityCount == 0 or parityCount == #parityScenarios + 4, "parity executes the complete declared scenario matrix")
print("Auto Loot diagnostics assertions: " .. tostring(assertions) .. "; parity scenarios: " .. tostring(parityCount))
return assertions
