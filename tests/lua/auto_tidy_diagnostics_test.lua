local assertions = 0
local output = {}
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local diagnosticsChunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua"))
local diagnosticsEnv = setmetatable({ print=function(line) output[#output + 1] = line end },
    { __index=_G })
setfenv(diagnosticsChunk, diagnosticsEnv)
local diagnostics = diagnosticsChunk()

local helperChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua"))
local helperEnv = setmetatable({
    require=function(name)
        assert(name == "modelus-core/Diagnostics")
        return diagnostics
    end,
    print=function(line) output[#output + 1] = line end,
}, { __index=_G })
setfenv(helperChunk, helperEnv)
local trace = helperChunk()

do
    local fields = { actions=1, itemType="Base.Nails", objects=20, attempted=19,
        moved=18, units="unknown", movedUnits=18 }
    local start = #output
    trace.emit("routing.batch", fields)
    expect(#output == start + 1 and output[#output]:find("event=routing.batch", 1, true),
        "routing batch emits exactly one record")
    for _, key in ipairs({"actions", "itemType", "objects", "attempted", "moved", "units", "movedUnits"}) do
        expect(output[#output]:match(key .. "=([^%s]+)") == tostring(fields[key]),
            "routing batch exact scalar " .. key)
    end
    trace.enabled = false
    trace.emit("routing.batch", fields)
    expect(#output == start + 1, "disabled tracing suppresses routing batches")
    trace.enabled = true
    trace.emit("tailoring.poll", {resetStandalone=true})
    for i=1,511 do trace.emit("budget.detail", {index=i}) end
    local before = #output
    trace.emit("routing.batch", fields)
    trace.emit("routing.batch", fields)
    expect(#output == before + 1 and output[#output]:find("event=trace.limit", 1, true),
        "routing batches obey the existing standalone budget")
    trace.emit("tailoring.poll", {resetStandalone=true})
end
output = {}

local first = { getID=function() return 11 end, getFullType=function() return "Base.Thread" end }
local second = { getID=function() return 12 end, getFullType=function() return "Base.Thread" end }
expect(trace.item(first) ~= trace.item(second), "same-type item references receive distinct identifiers")
local unprintable = setmetatable({}, { __tostring=function() error("unprintable") end })
local throwingItem = { getID=function() error("getter failure") end }
expect(pcall(trace.emit, "api.error", { error=unprintable, item=throwingItem }),
    "unprintable values and throwing item getters are isolated")

local tx = { state="running", player={ getInventory=function() return {} end }, origins={}, tracked={} }
local txId = trace.begin(tx)
trace.emit("operation.entry", { transaction=tx, resetStandalone=true, kind="tailoring" })
for i=1,520 do trace.emit("detail", { transaction=tx, index=i }) end
trace.finish(tx, "aborted")
local limit, terminal, detail = 0, false, 0
for _, line in ipairs(output) do
    expect(#line <= 1024, "diagnostic record remains within logger bound")
    if line:find("event=trace.limit", 1, true) then
        limit = limit + 1
        expect(line:find("transaction=" .. txId, 1, true) ~= nil,
            "transaction warning is correlated")
    end
    if line:find("event=transaction.end", 1, true) then terminal = true end
    if line:find("event=detail", 1, true) then detail = detail + 1 end
end
expect(limit == 1 and terminal and detail == 512, "budget reports truncation and always retains terminal record")

local actionTx = { player={}, origins={}, tracked={}, state="running" }
trace.begin(actionTx)
local action = { Type="ISRepairClothing", item=first, complete=function() return true end }
trace.associate(actionTx, action)
trace.emit("action.track", { transaction=actionTx, action=action })
trace.emit("action.enter", { transaction=actionTx, action=action, phase="perform" })
trace.emit("action.exit", { transaction=actionTx, action=action, phase="complete",
    result="true", settled=true })
trace.finish(actionTx, "finished")
local actionTrack, actionEnter, actionExit = false, false, false
for _, line in ipairs(output) do
    if line:find("event=action.track", 1, true) and line:find("actionType=ISRepairClothing", 1, true) then
        actionTrack = true
    end
    if line:find("event=action.enter", 1, true) and line:find("phase=perform", 1, true) then
        actionEnter = true
    end
    if line:find("event=action.exit", 1, true) and line:find("phase=complete", 1, true)
            and line:find("settled=true", 1, true) then
        actionExit = true
    end
end
expect(actionTrack and actionEnter and actionExit,
    "real helper emits action identity, callback phase and completion outcome records")

local sourceContainer = {}
local function manualItem(id, fullType)
    return {
        getID=function() return id end,
        getFullType=function() return fullType end,
        getContainer=function() return sourceContainer end,
    }
end
local garment = manualItem(21, "Base.Jacket")
local fabric = manualItem(22, "Base.RippedSheets")
local thread = manualItem(23, "Base.Thread")
local needle = manualItem(24, "Base.Needle")
trace.emit("operation.entry", { kind="manual-single", target=garment, clothing=garment,
    part="Torso_Upper", fabric=fabric, thread=thread, needle=needle })
local manualEntry
for _, line in ipairs(output) do
    if line:find("event=operation.entry", 1, true)
            and line:find("kind=manual-single", 1, true)
            and line:find("part=Torso_Upper", 1, true) then
        manualEntry = line
    end
end
local sourceId = trace.id(sourceContainer)
expect(manualEntry and manualEntry:find("clothingSource=" .. sourceId, 1, true)
    and manualEntry:find("fabricSource=" .. sourceId, 1, true)
    and manualEntry:find("threadSource=" .. sourceId, 1, true)
    and manualEntry:find("needleSource=" .. sourceId, 1, true),
    "manual entry preserves the native part string and protected source-container identities")

local enumPart = { toString=function() return "Torso Upper=Layer" end }
local enumGarment = manualItem(31, "Base.Jacket")
trace.emit("tailoring.state", { job="job-7", item=enumGarment, part=enumPart,
    partIndex=2, phase="after-repair", scratch=4.5, expectedScratch=5 })
local enumLine
for _, line in ipairs(output) do
    if line:find("event=tailoring.state", 1, true) and line:find("job=job-7", 1, true) then enumLine = line end
end
expect(enumLine and enumLine:find("part=Torso_Upper_Layer", 1, true)
        and enumLine:find("partIndex=2", 1, true)
        and enumLine:find("itemId=31", 1, true)
        and enumLine:find("scratch=4.5", 1, true),
    "rendered state keeps enum label, covered-list index, garment identity and observed values")
local longPart = { toString=function() return string.rep("BodyPart", 20) end }
trace.emit("tailoring.resource", { job="job-boundary", phase="after-repair", role="thread",
    item=manualItem(32, string.rep("Base.LongType", 12)), part=longPart,
    partIndex=7, uses=2.5, inInventory=true })
local boundaryLine
for _, line in ipairs(output) do
    if line:find("event=tailoring.resource", 1, true)
            and line:find("job=job-boundary", 1, true) then boundaryLine = line end
end
expect(boundaryLine and #boundaryLine <= 1024
        and boundaryLine:find("partIndex=7", 1, true)
        and boundaryLine:find("itemId=32", 1, true)
        and boundaryLine:find("uses=2.5", 1, true),
    "bounded long-part/resource record retains covered index, item identity and uses")
local throwingEnum = setmetatable({}, { __tostring=function() error("bad enum tostring") end })
throwingEnum.toString = function() error("bad enum method") end
trace.emit("tailoring.state", { part=throwingEnum, partIndex=3 })
local unknownPart, stringPart = false, false
trace.emit("tailoring.state", { part="Torso_Upper", partIndex=4 })
for _, line in ipairs(output) do
    if line:find("event=tailoring.state", 1, true) and line:find("part=unknown", 1, true)
            and line:find("partIndex=3", 1, true) then unknownPart = true end
    if line:find("event=tailoring.state", 1, true) and line:find("part=Torso_Upper", 1, true)
            and line:find("partIndex=4", 1, true) then stringPart = true end
end
expect(unknownPart and stringPart, "throwing enum conversion is isolated and primitive parts remain unchanged")
trace.emit("tailoring.job", { job="part-one", item=garment, part="Torso_Upper", partIndex=1 })
trace.emit("tailoring.job", { job="part-two", item=garment, part="Torso_Lower", partIndex=2 })
trace.emit("tailoring.job", { job="repeat-one", item=garment, part="Torso_Upper", partIndex=1 })
local partOne, partTwo, repeatedPart = false, false, false
for _, line in ipairs(output) do
    if line:find("job=part-one", 1, true) and line:find("itemId=21", 1, true)
            and line:find("partIndex=1", 1, true) then partOne = true end
    if line:find("job=part-two", 1, true) and line:find("itemId=21", 1, true)
            and line:find("partIndex=2", 1, true) then partTwo = true end
    if line:find("job=repeat-one", 1, true) and line:find("itemId=21", 1, true)
            and line:find("partIndex=1", 1, true) then repeatedPart = true end
end
expect(partOne and partTwo and repeatedPart,
    "rendered identity distinguishes different covered positions and separate jobs on one part")
for i=1,520 do trace.emit("standalone.detail", { index=i }) end
trace.emit("tailoring.poll", { resetStandalone=true, materials=6 })
trace.emit("tailoring.job", { phase="selected", job="after-reset" })
local resetPoll, resetSelection = false, false
for _, line in ipairs(output) do
    if line:find("event=tailoring.poll", 1, true) and line:find("materials=6", 1, true) then resetPoll = true end
    if line:find("event=tailoring.job", 1, true) and line:find("job=after-reset", 1, true) then resetSelection = true end
end
expect(resetPoll and resetSelection, "actual poll reset reopens the standalone budget for its selection")

local weakTx = { player={}, origins={}, tracked={}, state="finished" }
trace.begin(weakTx)
local weakObject = {}
local weakRef = setmetatable({ weakObject }, { __mode="v" })
trace.associate(weakTx, weakObject)
weakObject = nil
collectgarbage("collect")
expect(weakRef[1] == nil, "diagnostic correlation map does not retain associated objects")
trace.finish(weakTx, "finished")

local beforeDisabled = #output
trace.enabled = false
trace.emit("operation.entry", {})
expect(#output == beforeDisabled, "disabled tracing emits no records")
trace.enabled = true

local throwing = { log=function() error("sink failure") end }
local throwingChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua"))
local throwingEnv = setmetatable({ require=function() return throwing end }, { __index=_G })
setfenv(throwingChunk, throwingEnv)
local throwingTrace = throwingChunk()
expect(pcall(throwingTrace.emit, "test", {}), "throwing diagnostic sink is swallowed")

local function fixture()
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua"))
    setfenv(chunk, helperEnv)
    local t = chunk()
    local player = {
        getPlayerNum=function() return 0 end, isDead=function() return false end,
        isAsleep=function() return false end, getCharacterActions=function() return nil end,
        getInventory=function() return {} end,
        isGhostMode=function() return false end, isPlayerMoving=function() return false end,
        isDraggingCorpse=function() return false end, pressedMovement=function() return false end,
        getVariableBoolean=function(_, name) return name == "SitOnFurnitureStarted" end,
        getCurrentActionContextStateName=function() return "sitonfurniture" end,
        isSitOnGround=function() return false end, isSittingOnFurniture=function() return true end,
        getVehicle=function() return nil end,
    }
    local queue = { character=player, queue={} }
    local calls = { clearQueue=0, resetQueue=0, add=0, addAfter=0 }
    local api = { queues={[player]=queue} }
    local onAdd
    local function native(method, action)
        calls[method] = calls[method] + 1
        if onAdd then onAdd(); onAdd = nil end
        if action.reject then return nil, nil, "rejected" end
        return "accepted", nil, "tail"
    end
    api.add = function(action) return native("add", action) end
    api.addAfter = function(_, action) return native("addAfter", action) end
    api.clearQueue = function() calls.clearQueue = calls.clearQueue + 1; return "clear" end
    api.resetQueue = function() calls.resetQueue = calls.resetQueue + 1; return "reset" end
    local env = setmetatable({
        ISTimedActionQueue=api,
        ISInventoryPaneContextMenu={ getContainers=function() return {} end },
        ISBaseTimedAction={ perform=function() end },
        ModelusAutoTidy={ isEnabled=function() return true end },
        isClient=function() return false end, isServer=function() return false end,
        getSpecificPlayer=function() return player end,
        require=function(name)
            if name == "TimedActions/ISTimedActionQueue" then return end
            if name == "auto-tidy/AutoTidyDiagnostics" then return t end
            if name == "auto-tidy/AutoTidyOrigins" then
                return { snapshotEquipment=function() return { worn={} } end }
            end
            if name == "auto-tidy/AutoTidyActions" then return { canInstall=function() return true end } end
            if name == "auto-tidy/AutoTidyPolicy" then return {} end
            return require(name)
        end,
    }, { __index=_G })
    local runtimeChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua"))
    setfenv(runtimeChunk, env)
    local runtime = runtimeChunk()
    expect(runtime.install(), "queue fixture installs actual hooks")
    return { trace=t, player=player, queue=queue, api=api, calls=calls, runtime=runtime,
        onAdd=function(fn) onAdd=fn end }
end

local function countSince(start, ...)
    local count = 0
    for i=start + 1,#output do
        local matches = true
        for _, term in ipairs({...}) do
            if not output[i]:find(term, 1, true) then matches = false end
        end
        if matches then count = count + 1 end
    end
    return count
end

local function results(...) return { n=select("#", ...), ... } end
local function insert(f, method, action)
    if method == "add" then return results(f.api.add(action)) end
    return results(f.api.addAfter({}, action))
end
local function open(f, callback)
    local start = #output
    f.runtime.withOperation(f.player, "test", nil, nil, callback or function() end)
    local tx = f.runtime.transactions[f.player]
    for i=start + 1,#output do
        if output[i]:find("event=transaction.begin", 1, true) then
            tx.testTraceId = output[i]:match("transaction=(%d+)")
        end
    end
    return tx
end

do
    local f = fixture()
    local start = #output
    for i=1,1000 do
        expect(f.api.clearQueue(f.queue) == "clear" and f.api.resetQueue(f.queue) == "reset",
            "native clear and reset returns preserved")
    end
    for _, method in ipairs({"add", "addAfter"}) do
        local r = insert(f, method, { character=f.player })
        expect(r.n == 3 and r[1] == "accepted" and r[2] == nil and r[3] == "tail",
            "unrelated insertion preserves tuple")
    end
    expect(#output == start and f.calls.clearQueue == 1000 and f.calls.resetQueue == 1000,
        "idle queue traffic is silent and delegated")
    for _, state in ipairs({"aborted", "finished"}) do
        local tx = open(f)
        tx.state = state
        start = #output
        f.api.clearQueue(f.queue); f.api.resetQueue(f.queue)
        insert(f, "add", { character=f.player }); insert(f, "addAfter", { character=f.player })
        expect(#output == start, "terminal mapped transaction produces no queue records")
        f.runtime.transactions[f.player] = nil
    end
end

for _, method in ipairs({"clearQueue", "resetQueue"}) do
    local f = fixture()
    local tx = open(f, function() f.api.add({ character=f.player }) end)
    local start = #output
    f.api[method](f.queue); f.api[method](f.queue)
    local reason = method == "clearQueue" and "queue-cleared" or "queue-reset"
    expect(countSince(start, "event=queue.request", "method=" .. method) == 1
        and countSince(start, "event=transaction.abort", "reason=" .. reason) == 1
        and tx.state == "aborted" and tx.cancelled and f.calls[method] == 2,
        "clear/reset emits once and preserves cancellation and delegation")
end
do
    local f = fixture()
    local tx = open(f)
    tx.state = "ready"
    local start = #output
    f.api.clearQueue(f.queue)
    expect(countSince(start, "event=queue.request", "method=clearQueue") == 1
        and countSince(start, "event=transaction.abort") == 0 and tx.state == "ready",
        "ready clear is traced without abort")
end

for _, method in ipairs({"add", "addAfter"}) do
    do
        local f = fixture()
        local start = #output
        local r
        local tx = open(f, function() r = insert(f, method, { character=f.player }) end)
        expect(r.n == 3 and r[1] == "accepted" and r[2] == nil and r[3] == "tail",
            "owned enqueue preserves return tuple")
        expect(countSince(start, "event=queue.request", "method=" .. method, "transaction=" .. tx.testTraceId) == 1
            and countSince(start, "event=queue.result", "method=" .. method, "accepted=true",
                "transaction=" .. tx.testTraceId) == 1
            and countSince(start, "event=queue.result", "accepted=true", "transaction=" .. tx.testTraceId) == 2,
            "owned enqueue retains correlated request and results")
    end
    for _, mode in ipairs({"pre", "rejected", "post"}) do
        local f = fixture()
        local tx
        if mode ~= "post" then tx = open(f) else f.onAdd(function() tx = open(f) end) end
        local start = #output
        local r = insert(f, method, { character=f.player, reject=mode == "rejected" })
        expect(r.n == 3 and ((mode == "rejected" and r[1] == nil) or (mode ~= "rejected" and r[1] == "accepted"))
            and r[2] == nil and r[3] == (mode == "rejected" and "rejected" or "tail"),
            "external enqueue preserves native tuple")
        expect(tx.state == "aborted" and tx.superseded and tx.abortReason == "external-queue-insertion"
            and countSince(start, "event=transaction.abort", "reason=external-queue-insertion") == 1
            and countSince(start, "event=queue.request", "reason=external", "transaction=" .. tx.testTraceId) == 1
            and countSince(start, "event=queue.request") == 1
            and countSince(start, "event=queue.result") == 0,
            "external abort is correlated exactly once without generic queue records")
    end
end

do
    local f = fixture()
    local t = f.trace
    local start = #output
    for i=1,512 do t.emit("standalone.detail", { index=i }) end
    t.emit("standalone.detail", {})
    for i=1,3 do
        t.emit("operation.entry", { resetStandalone=true })
        t.emit("standalone.detail", { resetStandalone=true })
    end
    f.runtime.withOperation(nil, "test", nil, nil, function() end)
    f.player.isDead = function() return true end
    f.runtime.withOperation(f.player, "test", nil, nil, function() end)
    f.player.isDead = function() return false end
    f.runtime.withOperation(f.player, "test", nil, nil, function() end)
    t.emit("standalone.detail", {})
    expect(countSince(start, "event=standalone.detail") == 512
        and countSince(start, "event=trace.limit") == 1
        and countSince(start, "event=operation.entry") >= 4
        and countSince(start, "event=operation.bypass") >= 1
        and countSince(start, "resetStandalone") == 0,
        "operation entry and non-poll flags cannot renew saturated budget")
    start = #output
    t.emit("tailoring.poll", { resetStandalone=true })
    t.emit("tailoring.job", { phase="selected" })
    for i=1,511 do t.emit("standalone.detail", {}) end
    expect(countSince(start, "event=tailoring.poll") == 1
        and countSince(start, "event=tailoring.job") == 1
        and countSince(start, "event=standalone.detail") == 510
        and countSince(start, "event=trace.limit") == 1,
        "poll renews one 512-detail window including selection")
end

return assertions
