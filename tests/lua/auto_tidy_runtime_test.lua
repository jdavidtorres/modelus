local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local queue = { queue = {}, character = nil }
local queueApi = { queues = {} }
function queueApi.add(action)
    if not action.accept then return nil end
    local wasIdle = #queue.queue == 0
    queue.character = action.character
    queue.queue[#queue.queue + 1] = action
    if wasIdle and action.begin then action:begin() end
    return queue
end
function queueApi.addAfter(previous, action)
    if not action.accept then return nil end
    queue.queue[#queue.queue + 1] = action
    return queue, action
end
function queueApi.resetQueue(self) self.queue = {} end
function queueApi.clearQueue(self) self.queue = {} end

local equipped = {}
local worn = { size = function() return 0 end, getItemByIndex = function() end, getLocation = function() end }
local runtimeInventory = { contains = function(_, candidate) return candidate and candidate.available == true end }
local player = {
    getPlayerNum = function() return 0 end, isDead = function() return false end, isAsleep = function() return false end,
    isGhostMode = function() return false end, isPlayerMoving = function() return false end,
    isDraggingCorpse = function() return false end, pressedMovement = function() return false end,
    getVariableBoolean = function(_, name) return name == "SitOnFurnitureStarted" end,
    getCurrentActionContextStateName = function() return "sitonfurniture" end,
    isSitOnGround = function() return false end, isSittingOnFurniture = function() return true end,
    getVehicle = function() return nil end,
    getPrimaryHandItem = function() return equipped.primary end,
    getSecondaryHandItem = function() return equipped.secondary end,
    getWornItems = function() return worn end,
    getInventory = function() return runtimeInventory end,
    getCharacterActions = function() return { isEmpty = function() return true end } end,
}
queueApi.queues[player] = queue
queue.character = player

local runtime
local traceLines = {}
local diagnosticsChunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua"))
local diagnosticsEnv = setmetatable({ print=function(line) traceLines[#traceLines + 1] = line end }, { __index=_G })
setfenv(diagnosticsChunk, diagnosticsEnv)
local diagnosticLogger = diagnosticsChunk()
local traceChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua"))
local traceEnv = setmetatable({ require=function(name)
    assert(name == "modelus-core/Diagnostics")
    return diagnosticLogger
end }, { __index=_G })
setfenv(traceChunk, traceEnv)
local trace = traceChunk()
local emittedEvents = {}
local originalTraceEmit = trace.emit
trace.emit = function(event, fields)
    emittedEvents[#emittedEvents + 1] = { event=event, fields=fields }
    return originalTraceEmit(event, fields)
end
local snapshotAvailable = true
local originsStub = {
    snapshotEquipment = function()
        if not snapshotAvailable then return nil end
        return { primary=equipped.primary, secondary=equipped.secondary, worn={} }
    end,
    captureOrigin = function(_, item, source)
        return { item=item, itemId=item:getID(), container=source }
    end,
}
local environment = {
    isClient = function() return false end,
    isServer = function() return false end,
    getSpecificPlayer = function() return player end,
    ISTimedActionQueue = queueApi,
    ISInventoryPaneContextMenu = { getContainers = function() return {} end },
    ISBaseTimedAction = { perform = function(self) self.didBasePerform = true end },
    ModelusAutoTidy = { isEnabled = function() return true end },
    require = function(name)
        if name == "TimedActions/ISTimedActionQueue" then return end
        if name == "auto-tidy/AutoTidyDiagnostics" then return trace end
        if name == "auto-tidy/AutoTidyOrigins" then return originsStub end
        if name == "auto-tidy/AutoTidyActions" then return {
            canInstall = function() return true end, buildRestoration = function() return {} end,
        } end
        if name == "auto-tidy/AutoTidyPolicy" then return {
            canFinalize = function() return true end,
            selectOpeningReplacement = function(consumedSubject, outputs)
                local output = outputs and outputs[1]
                return consumedSubject and #outputs == 1 and output.provenance and output.food
                    and output.inInventory and output.item or nil
            end,
        } end
        error("unexpected require " .. tostring(name))
    end,
    table = table, select = select, pairs = pairs, type = type, error = error, pcall = pcall,
    tostring = tostring, ipairs = ipairs, print = function() end,
    instanceof = function(value, className) return className == "Food" and value and value.class == "Food" end,
}
expect(environment.xpcall == nil and environment.next == nil and type(environment.pcall) == "function",
    "Auto Tidy sandbox omits unsupported protected-call and iterator globals")
local source = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua"))
setfenv(source, environment)
runtime = source()
environment.ModelusAutoTidyRuntime = runtime
expect(runtime.install(), "native hooks install with required API doubles")

local function expectBypass(reason, bypassPlayer, configure, cleanup)
    trace.emit("operation.entry", { kind="bypass-test", resetStandalone=true })
    if configure then configure() end
    local calls = 0
    local result = runtime.withOperation(bypassPlayer, "bypass-test", nil, nil, function()
        calls = calls + 1
        return "native-result"
    end)
    expect(result == "native-result" and calls == 1,
        "bypass " .. reason .. " invokes native callback exactly once")
    local observed = false
    for index = #traceLines, 1, -1 do
        local line = traceLines[index]
        if line:find("event=operation.bypass", 1, true) then
            observed = line:find("reason=" .. reason, 1, true) ~= nil
            break
        end
    end
    expect(observed, "operation.bypass records exact reason " .. reason)
    if cleanup then cleanup() end
end

expectBypass("disabled", player, function()
    environment.ModelusAutoTidy.isEnabled = function() return false end
end, function()
    environment.ModelusAutoTidy.isEnabled = function() return true end
end)
player.isDead = function() return true end
expectBypass("dead", player)
player.isDead = function() return false end
player.isAsleep = function() return true end
expectBypass("asleep", player)
player.isAsleep = function() return false end

runtime.withOperation(player, "existing-transaction-setup", nil, nil, function() end)
expectBypass("existing-transaction", player)
runtime.update(player)
expect(runtime.transactions[player] == nil,
    "existing-transaction bypass fixture retires without native work")

queue.queue = { { accept=true } }
expectBypass("queue-busy", player)
queue.queue = {}

snapshotAvailable = false
expectBypass("snapshot-unavailable", player)
snapshotAvailable = true
expectBypass("nonlocal-or-missing-player", nil)
local nonlocalPlayer = { getPlayerNum=function() return 1 end }
expectBypass("nonlocal-or-missing-player", nonlocalPlayer)

local calls = 0
local nestedSame
local action = {
    character = player, accept = true,
    begin = function(self) self:start() end,
    start = function() calls = calls + 1 end,
    perform = function() calls = calls + 1 end,
    complete = function() calls = calls + 1; return true end,
}
runtime.withOperation(player, "test", nil, nil, function()
    runtime.withOperation(player, "nested", nil, nil, function()
        nestedSame = runtime.context.kind == "test"
        queueApi.add(action)
    end)
end)
expect(nestedSame, "nested operation joins outer scope")
expect(calls == 1, "synchronous action start is observed once")
action:complete()
expect(runtime.transactions[player].tracked[action].settled, "authoritative completion settles tracked action")
queue.queue = {}
runtime.update(player)
expect(runtime.transactions[player] == nil, "settled idle transaction finalizes")
local waitingAction = { character=player, accept=true, complete=function() return true end }
local waitingTransaction
runtime.withOperation(player, "wait-observation", nil, nil, function()
    waitingTransaction = runtime.context
    queueApi.add(waitingAction)
end)
runtime.update(player)
local sawQueuedWait = false
for _, line in ipairs(traceLines) do
    if line:find("event=transaction.wait", 1, true)
            and line:find("reason=queued", 1, true) then
        sawQueuedWait = true
    end
end
expect(sawQueuedWait, "unsettled queued action produces a correlated transaction.wait record")
queue.queue = {}
runtime.abort(player, "wait-observation-cleanup")
runtime.update(player)
local traceHasEntry, traceHasTerminal = false, false
local traceHasTrack, traceHasPerformEntry, traceHasCompleteExit = false, false, false
for _, line in ipairs(traceLines) do
    if line:find("event=operation.entry", 1, true) then traceHasEntry = true end
    if line:find("event=transaction.end", 1, true) then traceHasTerminal = true end
    if line:find("event=action.track", 1, true) then traceHasTrack = true end
    if line:find("event=action.enter", 1, true) and line:find("phase=perform", 1, true) then
        traceHasPerformEntry = true
    end
    if line:find("event=action.exit", 1, true) and line:find("phase=complete", 1, true)
            and line:find("settled=true", 1, true) then traceHasCompleteExit = true end
end
for _, record in ipairs(emittedEvents) do
    local fields = record.fields or {}
    if record.event == "action.track" then traceHasTrack = true end
    if record.event == "action.enter" and fields.phase == "perform" then traceHasPerformEntry = true end
    if record.event == "action.exit" and fields.phase == "complete" and fields.settled == true then
        traceHasCompleteExit = true
    end
end
expect(traceHasEntry and traceHasTerminal and traceHasTrack and traceHasCompleteExit,
    "real helper records per-action tracking and settled complete exit: "
        .. tostring(traceHasEntry) .. "/" .. tostring(traceHasTerminal) .. "/"
        .. tostring(traceHasTrack) .. "/" .. tostring(traceHasPerformEntry) .. "/"
        .. tostring(traceHasCompleteExit))

local multiTransaction
local multiResult = { runtime.withOperation(player, "multi-return", nil, nil, function()
    multiTransaction = runtime.context
    expect(runtime.context == multiTransaction, "operation context is active during callback")
    return "first", nil, "third"
end) }
expect(multiResult[1] == "first" and multiResult[2] == nil and multiResult[3] == "third"
    and select("#", runtime.withOperation(player, "arity", nil, nil, function() return "a", nil, "c" end)) == 3,
    "protected operations preserve interior nil return arity")
expect(runtime.context == nil, "operation context restores after successful callback")
runtime.update(player)
expect(runtime.transactions[player] == nil, "operation with no native work finalizes on update")

local nestedError = "distinctive nested callback failure"
local nestedRestored
runtime.withOperation(player, "outer", nil, nil, function()
    local outer = runtime.context
    local ok, err = pcall(runtime.withOperation, player, "inner", nil, nil, function()
        error(nestedError, 0)
    end)
    nestedRestored = not ok and err == nestedError and runtime.context == outer
end)
expect(nestedRestored and runtime.context == nil,
    "nested callback errors propagate exactly while restoring outer and prior contexts")
runtime.update(player)

local operationFailure = "uncaught operation failure"
local failedOperation
local operationOk, operationError = pcall(runtime.withOperation, player, "failing", nil, nil, function()
    failedOperation = runtime.context
    error(operationFailure, 0)
end)
expect(not operationOk and operationError == operationFailure
    and failedOperation.state == "aborted" and failedOperation.abortReason == "native-operation-error"
    and runtime.transactions[player] == nil and runtime.context == nil,
    "uncaught operation failures abort/delete the transaction and restore context")

local trackedResults, trackedContext, trackedTransaction
local trackedSuccess = {
    character = player, accept = true,
    start = function() trackedContext = runtime.context; return "first", nil, "third" end,
    perform = function() return "performed", nil, "tail" end,
    complete = function() return "first", nil, "third" end,
}
runtime.withOperation(player, "tracked-success", nil, nil, function()
    trackedTransaction = runtime.context
    queueApi.add(trackedSuccess)
end)
trackedResults = { trackedSuccess:start() }
expect(trackedContext == trackedTransaction and trackedResults[1] == "first"
    and trackedResults[2] == nil and trackedResults[3] == "third"
    and select("#", trackedSuccess:start()) == 3,
    "tracked native callbacks preserve context identity and interior-nil returns")
local performedResults = { trackedSuccess:perform() }
expect(performedResults[1] == "performed" and performedResults[2] == nil
    and performedResults[3] == "tail",
    "tracked perform callback preserves its original nil-interior return values")
local completionResults = { trackedSuccess:complete() }
expect(completionResults[1] == "first" and completionResults[2] == nil
    and completionResults[3] == "third" and select("#", trackedSuccess:complete()) == 3,
    "tracked successful completion preserves interior-nil return arity")
expect(trackedTransaction.tracked[trackedSuccess].settled,
    "successful tracked completion settles the action")
queue.queue = {}
runtime.update(player)

local actionFailure = "tracked action failure"
local trackedFailure = {
    character = player, accept = true,
    start = function() end,
    complete = function() error(actionFailure, 0) end,
}
local failedActionTransaction
runtime.withOperation(player, "tracked-failure", nil, nil, function()
    failedActionTransaction = runtime.context
    queueApi.add(trackedFailure)
end)
local actionOk, actionError = pcall(trackedFailure.complete, trackedFailure)
expect(not actionOk and actionError == actionFailure
    and failedActionTransaction.state == "aborted"
    and failedActionTransaction.abortReason == "native-action-error"
    and not failedActionTransaction.tracked[trackedFailure].settled
    and runtime.context == nil,
    "tracked native callback errors abort without settlement and propagate exactly")
queue.queue = {}
runtime.update(player)
expect(runtime.transactions[player] == nil, "aborted tracked action transaction is discarded by update")

local external = { character = player, accept = true, start = function() end }
runtime.withOperation(player, "test", nil, nil, function()
    queueApi.add({ character = player, accept = true, start = function() end })
end)
queue.queue = {}
queueApi.add(external)
expect(runtime.transactions[player].state == "aborted", "unscoped queue insertion supersedes pending transaction")
runtime.update(player)
expect(runtime.transactions[player] == nil, "aborted transaction is discarded")
queue.queue = {}

local openingSource = {}
local openingSubject = { getContainer = function() return nil end, getID = function() return 100 end }
local openingRecord = { item = openingSubject, itemId = 100, container = openingSource }
local openedFood = { class = "Food", available = true, getID = function() return 200 end,
    getContainer = function(self) return self.container end }
local consumed = { size = function() return 1 end, get = function(_, index) return index == 0 and openingSubject end }
local created = { size = function() return 1 end, get = function(_, index) return index == 0 and openedFood end }
local openingRecipe = {}
local replacementTransaction
local craftAction = {
    character = player, accept = true, craftRecipe = openingRecipe, begin = function() end,
    logic = { getRecipeData = function() return {
        getAllConsumedItems = function() return consumed end,
        getAllCreatedItems = function() return created end,
    } end },
    performRecipe = function() return true end,
}
runtime.withOperation(player, "eat", openingSubject, openingRecipe, function()
    replacementTransaction = runtime.context
    replacementTransaction.origins[openingSubject] = openingRecord
    queueApi.add(craftAction)
    craftAction:performRecipe()
end)
expect(replacementTransaction.origins[openedFood] ~= nil,
    "exact consumed input and unique created Food output inherit the origin")
expect(replacementTransaction.origins[openedFood].item == openedFood
    and replacementTransaction.origins[openedFood].itemId == 200
    and replacementTransaction.origins[openedFood].container == openingSource,
    "replacement record updates identity while retaining original destination")
local arrayOutput = { class = "Food", available = true, getID = function() return 201 end,
    getContainer = function(self) return self.container end }
local arrayTransaction = replacementTransaction
craftAction.logic = { getRecipeData = function() return {
    getAllConsumedItems = function() return {openingSubject} end,
    getAllCreatedItems = function() return {arrayOutput} end,
} end }
runtime.context = arrayTransaction
queueApi.add(craftAction)
craftAction:performRecipe()
runtime.context = nil
queue.queue = {}
expect(arrayTransaction.origins[arrayOutput] == nil,
    "Auto Tidy Runtime rejects plain-array recipe lists and requires native size/get lists")
local replacementIdentityRecord = replacementTransaction.origins[openedFood]
runtime.abort(player, "test-cleanup")
queue.queue = {}
runtime.update(player)

local borrowedSource = {}
local borrowed = { available = false, container = borrowedSource,
    getID = function() return 300 end,
    getContainer = function(self) return self.container end }
local transferRecord
local transferTransaction
local transferAction = {
    character = player, accept = true, item = borrowed,
    srcContainer = borrowedSource, destContainer = runtimeInventory,
    begin = function() end,
    perform = function(self)
        self.item.available = true
        self.item.container = runtimeInventory
        queue.queue = {}
    end,
}
runtime.withOperation(player, "firearm", borrowed, nil, function()
    transferTransaction = runtime.context
    queueApi.add(transferAction)
    transferAction:perform()
end)
transferRecord = transferTransaction.origins[borrowed]
expect(transferAction.complete == nil, "transfer regression double has no complete method")
expect(transferRecord and transferRecord.item == borrowed and transferRecord.container == borrowedSource,
    "origin commits after perform only when the exact item arrives in player inventory")
runtime.update(player)
expect(runtime.transactions[player] == nil, "performed transfer can finalize after queue drain")

local rejectedItem = { available = false, container = borrowedSource,
    getID = function() return 302 end,
    getContainer = function(self) return self.container end }
local rejectedTransaction
runtime.withOperation(player, "firearm", rejectedItem, nil, function()
    rejectedTransaction = runtime.context
    queueApi.add({ character = player, accept = false, item = rejectedItem,
        srcContainer = borrowedSource, destContainer = runtimeInventory, perform = function() end })
end)
expect(rejectedTransaction.pendingOrigins[rejectedItem] == nil
    and next(rejectedTransaction.transferActions) == nil,
    "rejected native queue insertion rolls back pending origin observation")
runtime.update(player)
queue.queue = {}

local wrongIdentity = { available = false, container = borrowedSource,
    getID = function() return 303 end,
    getContainer = function(self) return self.container end }
local untrackedSubstitute = { available = true, container = runtimeInventory }
local wrongTransaction
local wrongTransfer = {
    character = player, accept = true, item = wrongIdentity,
    srcContainer = borrowedSource, destContainer = runtimeInventory,
    begin = function() end,
    perform = function(self)
        runtimeInventory.contains = function(_, candidate) return candidate == untrackedSubstitute end
        self.item = untrackedSubstitute
        queue.queue = {}
    end,
}
runtime.withOperation(player, "firearm", wrongIdentity, nil, function()
    wrongTransaction = runtime.context
    queueApi.add(wrongTransfer)
    wrongTransfer:perform()
end)
expect(wrongTransaction.origins[wrongIdentity] == nil,
    "transfer of a different item identity never commits the observed origin")
runtime.update(player)
runtimeInventory.contains = function(_, candidate) return candidate and candidate.available == true end

local failedTransferItem = { available = false, container = borrowedSource,
    getID = function() return 301 end,
    getContainer = function(self) return self.container end }
local failedTransfer
local failedTransaction
failedTransfer = {
    character = player, accept = true, item = failedTransferItem,
    srcContainer = borrowedSource, destContainer = runtimeInventory,
    begin = function() end, perform = function() queue.queue = {} end,
}
runtime.withOperation(player, "firearm", failedTransferItem, nil, function()
    failedTransaction = runtime.context
    queueApi.add(failedTransfer)
    failedTransfer:perform()
end)
expect(failedTransaction.origins[failedTransferItem] == nil,
    "origin is not committed when perform leaves the exact item outside player inventory")
runtime.update(player)

local function runTransferBoundary(tracing, moveDuringPerform)
    trace.enabled = tracing
    queue.queue = {}
    local function pack(...) return { n=select("#", ...), ... } end
    local sourceContainer = {}
    local item = {
        available=false, container=sourceContainer, getID=function() return 350 end,
        getContainer=function(self) return self.container end,
    }
    local nativeCalls = 0
    local action = {
        character=player, item=item, srcContainer=sourceContainer,
        destContainer=runtimeInventory, accept=true,
        perform=function(self)
            nativeCalls = nativeCalls + 1
            if moveDuringPerform then
                self.item.available, self.item.container = true, runtimeInventory
            end
            return "native-result", nil, "tail"
        end,
    }
    local transaction
    local returned = pack(runtime.withOperation(player, "transfer-parity", item, nil, function()
        transaction = runtime.context
        queueApi.add(action)
        return action:perform()
    end))
    queue.queue = {}
    runtime.update(player)
    local snapshot = {
        nativeCalls=nativeCalls,
        returnedArity=returned.n,
        returnedFirst=returned[1],
        returnedInteriorNil=returned[2] == nil,
        returnedLast=returned[3],
        committed=transaction.origins[item] ~= nil,
        pending=transaction.pendingOrigins[item] ~= nil,
        itemAtRoot=item.container == runtimeInventory,
        queueLength=#queue.queue,
        retired=runtime.transactions[player] == nil,
        settled=transaction.tracked[action].settled,
    }
    return snapshot
end
local tracingEnabled = runTransferBoundary(true, true)
local tracingDisabled = runTransferBoundary(false, true)
trace.enabled = true
expect(tracingEnabled.nativeCalls == tracingDisabled.nativeCalls
    and tracingEnabled.returnedArity == tracingDisabled.returnedArity
    and tracingEnabled.returnedFirst == tracingDisabled.returnedFirst
    and tracingEnabled.returnedInteriorNil == tracingDisabled.returnedInteriorNil
    and tracingEnabled.returnedLast == tracingDisabled.returnedLast
    and tracingEnabled.committed == tracingDisabled.committed
    and tracingEnabled.pending == tracingDisabled.pending
    and tracingEnabled.itemAtRoot == tracingDisabled.itemAtRoot
    and tracingEnabled.queueLength == tracingDisabled.queueLength
    and tracingEnabled.retired == tracingDisabled.retired
    and tracingEnabled.settled == tracingDisabled.settled,
    "tracing on/off preserves transfer native calls, nil-slot returns and terminal item/queue state")
local delayedEnabled = runTransferBoundary(true, false)
local delayedDisabled = runTransferBoundary(false, false)
trace.enabled = true
expect(delayedEnabled.nativeCalls == delayedDisabled.nativeCalls
    and delayedEnabled.committed == delayedDisabled.committed
    and delayedEnabled.pending == delayedDisabled.pending
    and delayedEnabled.itemAtRoot == delayedDisabled.itemAtRoot
    and delayedEnabled.queueLength == delayedDisabled.queueLength
    and delayedEnabled.retired == delayedDisabled.retired
    and delayedEnabled.settled == delayedDisabled.settled,
    "tracing on/off preserves delayed transfer no-commit and transaction state")
local observedTransferPerform = false
for _, record in ipairs(emittedEvents) do
    if record.event == "action.enter" and record.fields
            and record.fields.phase == "perform" then
        observedTransferPerform = true
    end
end
expect(observedTransferPerform, "runtime trace emits per-action perform entry for observed transfers")

for _, event in ipairs({ "install", "operation.bypass", "origin.pending", "origin.commit",
        "restore.build", "transaction.begin", "transaction.close",
        "transaction.wait" }) do
    local observed = false
    for _, line in ipairs(traceLines) do
        if line:find("event=" .. event, 1, true) then observed = true; break end
    end
    expect(observed, "runtime scenarios emit required diagnostic event " .. event)
end

local menu, originalCalls, scopes = {}, {}, {}
local names = { "onEjectMagazine", "onInsertMagazine", "onRackGun", "onLoadBulletsIntoFirearm",
    "onUnloadBulletsFromFirearm", "onLoadBulletsInMagazine", "onUnloadBulletsFromMagazine",
    "onDrinkFluid", "onDrinkForThirst", "eatItem", "onRemoveUpgradeWeapon", "onUpgradeWeapon" }
for _, name in ipairs(names) do
    local currentName = name
    originalCalls[currentName] = 0
    menu[currentName] = function(...)
        originalCalls[currentName] = originalCalls[currentName] + 1
        return "first", nil, currentName
    end
end
local tailoringCalls = { repairClothing = 0, repairAllClothing = 0 }
menu.repairClothing = function(...)
    tailoringCalls.repairClothing = tailoringCalls.repairClothing + 1
    return "single", nil, "tailoring"
end
menu.repairAllClothing = function(...)
    tailoringCalls.repairAllClothing = tailoringCalls.repairAllClothing + 1
    return "batch", nil, "tailoring"
end
menu.onEatItems = function() end
local originalEatItems = menu.onEatItems
local adapterRuntime = {
    withOperation = function(target, kind, subject, recipe, callback, ...)
        scopes[#scopes + 1] = { player = target, kind = kind, subject = subject, recipe = recipe }
        return callback(...)
    end,
}
local adapterEnvironment = {
    require = function(name)
        if name == "auto-tidy/AutoTidyDiagnostics" then return trace end
        return nil
    end, ModelusAutoTidyAdapters = {}, ISInventoryPaneContextMenu = menu,
    ModelusAutoTidyRuntime = adapterRuntime, getSpecificPlayer = function(index) return index == 0 and player or nil end,
    type = type, ipairs = ipairs, pairs = pairs, unpack = unpack, select = select, pcall = pcall,
}
local adapterChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua"))
setfenv(adapterChunk, adapterEnvironment)
local adapters = adapterChunk()
expect(adapters.canInstall() and adapters.install(adapterRuntime), "supported operation adapters install")
local item, recipe, weapon, magazine, part = {}, {}, {}, {}, {}
local calls = {
    function() return menu.onEjectMagazine(player, weapon) end,
    function() return menu.onInsertMagazine(player, weapon, magazine) end,
    function() return menu.onRackGun(player, weapon) end,
    function() return menu.onLoadBulletsIntoFirearm(player, weapon) end,
    function() return menu.onUnloadBulletsFromFirearm(player, weapon) end,
    function() return menu.onLoadBulletsInMagazine(player, magazine, 4) end,
    function() return menu.onUnloadBulletsFromMagazine(player, magazine) end,
    function() return menu.onDrinkFluid(item, 0.5, player, recipe, item) end,
    function() return menu.onDrinkForThirst(item, player, 0.5, recipe) end,
    function() return menu.eatItem(item, 1, 0, recipe, 0.5) end,
    function() return menu.onRemoveUpgradeWeapon(weapon, part, player) end,
    function() return menu.onUpgradeWeapon(weapon, part, player) end,
}
local function packResults(...) return { n = select("#", ...), ... } end
for index, invoke in ipairs(calls) do
    local values = packResults(invoke())
    expect(values[1] == "first" and values[2] == nil and values[3] == names[index], "adapter preserves native return arity: " .. names[index])
    expect(values.n == 3, "adapter preserves native nil return slot: " .. names[index])
    expect(originalCalls[names[index]] == 1, "native operation executes once: " .. names[index])
    expect(scopes[index].player == player, "adapter selects the expected local player: " .. names[index])
end
expect(scopes[8].recipe == recipe and scopes[9].recipe == recipe and scopes[10].recipe == recipe,
    "food and drink adapters retain opening recipe references")
expect(menu.onEatItems == originalEatItems, "delegating onEatItems remains unwrapped")
local manualClothingSource, manualFabricSource, manualThreadSource, manualNeedleSource = {}, {}, {}, {}
local function manualItem(source)
    return { getContainer=function() return source end }
end
local clothing, part = manualItem(manualClothingSource), "Torso_Upper"
local fabric, thread, needle, parts = manualItem(manualFabricSource),
    manualItem(manualThreadSource), manualItem(manualNeedleSource), {}
local singleValues = packResults(menu.repairClothing(player, clothing, part, fabric, thread, needle))
expect(singleValues.n == 3 and singleValues[1] == "single" and singleValues[2] == nil
    and singleValues[3] == "tailoring" and tailoringCalls.repairClothing == 1,
    "single repair adapter preserves native call count and nil-interior return values")
expect(scopes[#scopes].kind == "tailoring" and scopes[#scopes].subject == clothing,
    "single repair is scoped to the exact clothing reference")
local singleArgs = scopes[#scopes]
expect(singleArgs.player == player and singleArgs.recipe == nil,
    "single repair forwards the player and no opening recipe")
local manualEntry
for _, line in ipairs(traceLines) do
    if line:find("event=operation.entry", 1, true)
            and line:find("kind=manual-single", 1, true)
            and line:find("part=Torso_Upper", 1, true) then
        manualEntry = line
    end
end
expect(manualEntry
    and manualEntry:find("clothingSource=" .. trace.id(manualClothingSource), 1, true)
    and manualEntry:find("fabricSource=" .. trace.id(manualFabricSource), 1, true)
    and manualEntry:find("threadSource=" .. trace.id(manualThreadSource), 1, true)
    and manualEntry:find("needleSource=" .. trace.id(manualNeedleSource), 1, true),
    "manual adapter traces native part name and source containers for garment and all resources")
local batchValues = packResults(menu.repairAllClothing(player, clothing, parts, fabric, thread, needle, true))
expect(batchValues.n == 3 and batchValues[1] == "batch" and batchValues[2] == nil
    and batchValues[3] == "tailoring" and tailoringCalls.repairAllClothing == 1,
    "batch repair adapter preserves native call count and return arity")
expect(scopes[#scopes].kind == "tailoring" and scopes[#scopes].subject == clothing,
    "batch repair is scoped to the exact clothing reference")
local missingMenu = {}
for key, value in pairs(menu) do missingMenu[key] = value end
missingMenu.repairClothing = nil
local missingEnvironment = {}
for key, value in pairs(adapterEnvironment) do missingEnvironment[key] = value end
missingEnvironment.ISInventoryPaneContextMenu = missingMenu
missingEnvironment.ModelusAutoTidyAdapters = {}
local missingChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua"))
setfenv(missingChunk, missingEnvironment)
local missingAdapters = missingChunk()
expect(missingAdapters.canInstall() and missingAdapters.install(adapterRuntime)
    and missingMenu.repairAllClothing ~= nil,
    "missing optional single repair callback does not disable required adapters or available batch callback")
local installedSingle, installedBatch = menu.repairClothing, menu.repairAllClothing
expect(adapters.install(adapterRuntime) and menu.repairClothing == installedSingle
    and menu.repairAllClothing == installedBatch,
    "repeated adapter installation does not double-wrap tailoring callbacks")
local function verifyAdapterHelperFailure(mode)
    local testMenu = {}
    for key, value in pairs(menu) do testMenu[key] = value end
    local nativeCalls = 0
    testMenu.repairClothing = function() nativeCalls = nativeCalls + 1; return "native" end
    local testEnvironment = {}
    for key, value in pairs(adapterEnvironment) do testEnvironment[key] = value end
    testEnvironment.ISInventoryPaneContextMenu = testMenu
    testEnvironment.ModelusAutoTidyAdapters = {}
    testEnvironment.require = function(name)
        if name == "ISUI/ISInventoryPaneContextMenu" then return end
        if name == "auto-tidy/AutoTidyDiagnostics" then
            if mode == "throw" then error("helper initialization failure") end
            if mode == "non-table" then return 7 end
            if mode == "missing-export" then return { emit=function() end } end
            return nil
        end
    end
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua"))
    setfenv(chunk, testEnvironment)
    local loaded = chunk()
    expect(loaded.install(adapterRuntime), "adapter stays available after helper " .. mode)
    expect(testMenu.repairClothing(player, {}, {}, {}, {}, {}) == "native" and nativeCalls == 1,
        "native repair runs once after helper " .. mode)
end
for _, mode in ipairs({ "absent", "throw", "non-table", "missing-export" }) do
    verifyAdapterHelperFailure(mode)
end

local square = { x = 8, y = 9, z = 0 }
function square:getX() return self.x end
function square:getY() return self.y end
function square:getZ() return self.z end
local geometry = { x = 0, y = 0, z = 0, extended = false }
local worldItem
local floor = {
    contains = function(_, value) return value == worldItem end,
    isItemAllowed = function() return true end, hasRoomFor = function() return true end,
}
local placedWorld = {
    getSquare = function() return square end,
    getOffX = function() return geometry.x end,
    getOffY = function() return geometry.y end,
    getOffZ = function() return geometry.z end,
    setOffset = function(_, x, y, z) geometry.x, geometry.y, geometry.z = x, y, z end,
    setExtendedPlacement = function(_, value) geometry.extended = value end,
}
worldItem = {
    getID = function() return 900 end, getContainer = function() return floor end,
    getWorldItem = function() return placedWorld end,
    getWorldXRotation = function() return 15 end,
    getWorldYRotation = function() return 25 end,
    getWorldZRotation = function() return 35 end,
    setWorldXRotation = function(_, value) geometry.rotationX = value end,
    setWorldYRotation = function(_, value) geometry.rotationY = value end,
    setWorldZRotation = function(_, value) geometry.rotationZ = value end,
}
local wornItem, secondWornItem = {}, {}
local wornList = {
    size = function() return 2 end,
    getItemByIndex = function(_, index) return index == 0 and wornItem or index == 1 and secondWornItem or nil end,
    getLocation = function(_, value) return (value == wornItem or value == secondWornItem) and "Mask" or nil end,
}
local floorInventory = {
    contains = function(_, value) return value == worldItem end,
    isRemoveItemAllowed = function() return true end,
}
local sameSquarePlayer = {
    getPrimaryHandItem = function() return item end, getSecondaryHandItem = function() return nil end,
    getWornItems = function() return wornList end, getInventory = function() return floorInventory end,
    getSquare = function() return square end,
    getCell = function() return { getGridSquare = function(_, x, y, z)
        return x == square.x and y == square.y and z == square.z and square or nil
    end } end,
}
local originsEnvironment = {
    ModelusAutoTidyOrigins = {}, ISInventoryPaneContextMenu = { getContainers = function() return {} end },
    require = function(name)
        if name == "auto-tidy/AutoTidyDiagnostics" then return trace end
        error("unexpected origin require " .. tostring(name))
    end,
    type = type, pcall = pcall, pairs = pairs, ipairs = ipairs, math = math,
}
local originsChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua"))
setfenv(originsChunk, originsEnvironment)
local origins = originsChunk()
local equipmentSnapshot = origins.snapshotEquipment(sameSquarePlayer)
expect(equipmentSnapshot.primary == item and equipmentSnapshot.worn.Mask[wornItem]
    and equipmentSnapshot.worn.Mask[secondWornItem]
    and #equipmentSnapshot.wornOrder == 2
    and equipmentSnapshot.wornOrder[1].item == wornItem and equipmentSnapshot.wornOrder[1].location == "Mask"
    and equipmentSnapshot.wornOrder[2].item == secondWornItem and equipmentSnapshot.wornOrder[2].location == "Mask"
    and equipmentSnapshot.wornLocations[wornItem] == "Mask"
    and equipmentSnapshot.wornLocations[secondWornItem] == "Mask",
    "equipment snapshot records exact hand and worn identities")
local origin = origins.captureOrigin(sameSquarePlayer, worldItem, floor)
expect(origin and origin.x == 0 and origin.y == 0 and origin.z == 0,
    "floor origin retains exact zero offsets")
expect(origin.rotationX == 15 and origin.rotationY == 25 and origin.rotationZ == 35,
    "floor origin captures all three rotations")
expect(origins.canReturn(sameSquarePlayer, origin, worldItem), "loaded nearby original square is returnable")
expect(origins.restoreGeometry(worldItem, origin) and geometry.extended
    and geometry.x == 0 and geometry.y == 0 and geometry.z == 0
    and geometry.rotationX == 15 and geometry.rotationY == 25 and geometry.rotationZ == 35,
    "geometry round-trips zero offsets and all rotations")
local external = {
    isExistYet = function() return true end, getParent = function() return {} end,
    getContainingItem = function() return nil end,
    hasRoomFor = function() return true end, isItemAllowed = function() return true end,
}
openingSource.isExistYet = function() return true end
openingSource.getParent = function() return {} end
openingSource.getContainingItem = function() return nil end
openingSource.hasRoomFor = function() return true end
openingSource.isItemAllowed = function() return true end
originsEnvironment.ISInventoryPaneContextMenu.getContainers = function()
    return { contains = function(_, value) return value == external or value == openingSource end }
end
openedFood.container = floorInventory
floorInventory.contains = function(_, value) return value == openedFood end
expect(origins.canReturn(sameSquarePlayer, replacementIdentityRecord, openedFood),
    "runtime-proven replacement passes native origin identity validation")
local bagItem = { getID = function() return 901 end, getContainer = function() return floorInventory end }
floorInventory.contains = function(_, value) return value == bagItem end
floorInventory.isRemoveItemAllowed = function() return true end
expect(origins.canReturn(sameSquarePlayer, { item = bagItem, itemId = 901, container = external }, bagItem),
    "accessible external destination is accepted")
local falseContainsReads = 0
originsEnvironment.ISInventoryPaneContextMenu.getContainers = function()
    return {
        contains = function() return false end,
        size = function() return 1 end,
        get = function(_, index)
            falseContainsReads = falseContainsReads + 1
            return index == 0 and external or nil
        end,
    }
end
expect(not origins.canReturn(sameSquarePlayer,
    { item = bagItem, itemId = 901, container = external }, bagItem)
    and falseContainsReads == 0,
    "successful native contains=false does not fall back to size/get")
originsEnvironment.ISInventoryPaneContextMenu.getContainers = function()
    return {
        contains = function() error("native contains unavailable") end,
        size = function() return 1 end,
        get = function(_, index) return index == 0 and external or nil end,
    }
end
expect(origins.canReturn(sameSquarePlayer,
    { item = bagItem, itemId = 901, container = external }, bagItem),
    "throwing native contains falls back to the legacy native size/get scan")
originsEnvironment.ISInventoryPaneContextMenu.getContainers = function()
    return {
        contains = function() error("native contains unavailable") end,
        size = function() return 1 end,
        get = function() error("raw native get failure") end,
    }
end
local listFailureOk = pcall(origins.canReturn, sameSquarePlayer,
    { item = bagItem, itemId = 901, container = external }, bagItem)
expect(not listFailureOk, "Origins propagates raw list traversal exceptions")
originsEnvironment.ISInventoryPaneContextMenu.getContainers = function()
    return { contains = function(_, value) return value == external or value == openingSource end }
end
local replacementItem = { getID = function() return 200 end,
    getContainer = function() return floorInventory end }
floorInventory.contains = function(_, value) return value == replacementItem end
expect(origins.canReturn(sameSquarePlayer, {
    item = replacementItem, itemId = 200, container = external,
}, replacementItem), "updated replacement identity passes exact-origin return validation")
external.hasRoomFor = function() return false end
floorInventory.contains = function(_, value) return value == bagItem end
expect(not origins.canReturn(sameSquarePlayer, { item = bagItem, itemId = 901, container = external }, bagItem),
    "full destination is rejected")
local capacityLogged = false
for _, line in ipairs(traceLines) do
    if line:find("event=origin.reject", 1, true) and line:find("reason=capacity", 1, true) then
        capacityLogged = true
    end
end
expect(capacityLogged, "origin rejection records the specific capacity decision")
floorInventory.contains = function(_, value) return value == replacementItem end
local alreadyReturned, alreadyReturnedReason = origins.canReturn(sameSquarePlayer, {
    item = replacementItem, itemId = 200, container = floorInventory,
}, replacementItem)
expect(alreadyReturned and alreadyReturnedReason == "already-returned",
    "diagnostic decision preserves already-returned result signature")

local registered = { update = {}, death = {}, context = {} }
local function eventList(key)
    return { Add = function(callback) registered[key][#registered[key] + 1] = callback end }
end
local firstCharacter = { data = {}, getModData = function(self) return self.data end,
    transmitModData = function(self) self.transmitted = true end }
local secondCharacter = { data = {}, getModData = function(self) return self.data end }
local selectedCharacter = firstCharacter
local aborts = {}
local featureRuntime = { transactions = {}, install = function() return true end,
    update = function() end, abort = function(character) aborts[character] = (aborts[character] or 0) + 1 end }
local featureAdapters = { canInstall = function() return true end, install = function() return true end }
local featureEnvironment = {
    require = function(name)
        if name == "ISUI/ISInventoryPaneContextMenu" then return end
        if name == "auto-tidy/AutoTidyRuntime" then return featureRuntime end
        if name == "auto-tidy/AutoTidyAdapters" then return featureAdapters end
        error("unexpected require " .. tostring(name))
    end,
    ModelusAutoTidy = {}, Events = {
        OnPlayerUpdate = eventList("update"), OnPlayerDeath = eventList("death"),
        OnFillInventoryObjectContextMenu = eventList("context"),
    }, getSpecificPlayer = function(index) return index == 0 and selectedCharacter or nil end,
    getText = function(key) return key end, print = function() end,
    type = type, tostring = tostring, pcall = pcall,
}
local featureChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidy.lua"))
setfenv(featureChunk, featureEnvironment)
local feature = featureChunk()
expect(feature.isEnabled(firstCharacter) and feature.isEnabled(secondCharacter), "missing per-character setting defaults on")
expect(feature.setEnabled(firstCharacter, false) and not feature.isEnabled(firstCharacter)
    and feature.isEnabled(secondCharacter), "toggle persistence is isolated by character")
expect(firstCharacter.transmitted, "toggle update is transmitted")
feature.setEnabled(firstCharacter, true)
featureRuntime.transactions[firstCharacter] = {}
aborts[firstCharacter] = nil
feature.setEnabled(firstCharacter, false)
expect(aborts[firstCharacter] == 1, "disabling immediately aborts active transaction")
local checked, optionCount
local context = {
    addOption = function(_, label) optionCount = (optionCount or 0) + 1; return { label = label } end,
    setOptionChecked = function(_, _, value) checked = value end,
}
feature.onFillInventoryObjectContextMenu(0, context)
expect(optionCount == 1 and checked == false, "inventory menu shows one checked-state toggle")
local eventCounts = { #registered.update, #registered.death, #registered.context }
expect(feature.install(), "duplicate feature install is harmless")
expect(#registered.update == eventCounts[1] and #registered.death == eventCounts[2]
    and #registered.context == eventCounts[3], "duplicate install does not duplicate event callbacks")
registered.death[1](firstCharacter)
expect(featureRuntime.transactions[firstCharacter] == nil, "death discards transient transaction")

return assertions
