local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local files = {
    Origins = "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua",
    Actions = "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyActions.lua",
    Policy = "mods/modelus/common/media/lua/shared/auto-tidy/AutoTidyPolicy.lua",
    Runtime = "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua",
    Adapters = "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua",
    Trace = "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua",
    Inventory = "mods/modelus/common/media/lua/shared/modelus-core/Inventory.lua",
    SatchelWear = "mods/modelus/common/media/lua/client/modelus-core/SatchelWear.lua",
    Numbers = "mods/modelus/common/media/lua/shared/modelus-core/Numbers.lua",
    ConsolidationPolicy = "mods/modelus/common/media/lua/shared/auto-consolidate/ConsolidationPolicy.lua",
    AutoConsolidate = "mods/modelus/common/media/lua/client/auto-consolidate/AutoConsolidate.lua",
}
local environment, modules = {}, {}
setmetatable(environment, { __index = _G })
environment.isClient = function() return false end
environment.isServer = function() return false end
local traceLines = {}
environment.print = function(line) traceLines[#traceLines + 1] = line end
local diagnosticsChunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua"))
local diagnosticsEnvironment = setmetatable({
    print=function(line) traceLines[#traceLines + 1] = line end,
}, { __index=_G })
setfenv(diagnosticsChunk, diagnosticsEnvironment)
local diagnosticLogger = diagnosticsChunk()
environment.ModelusCoreDiagnostics = diagnosticLogger
local function loadModule(name)
    if modules[name] then return modules[name] end
    local path = files[name]
    assert(path, "unexpected real Modelus module " .. tostring(name))
    environment.ModelusAutoTidyOrigins = environment.ModelusAutoTidyOrigins or {}
    environment.ModelusAutoTidyActions = environment.ModelusAutoTidyActions or {}
    environment.ModelusAutoTidyPolicy = environment.ModelusAutoTidyPolicy or {}
    local chunk = assert(loadfile(path))
    setfenv(chunk, environment)
    modules[name] = chunk()
    return modules[name]
end
environment.require = function(name)
    if name == "TimedActions/ISTimedActionQueue"
        or name == "TimedActions/ISConsolidateDrainable"
        or name == "TimedActions/ISEquipWeaponAction"
        or name == "TimedActions/ISUnequipAction"
        or name == "TimedActions/ISWearClothing"
        or name == "TimedActions/ISInventoryTransferUtil"
        or name == "TimedActions/ISDropWorldItemAction"
        or name == "ISUI/ISInventoryPaneContextMenu" then return end
    if name == "modelus-core/Inventory" then return loadModule("Inventory") end
    if name == "modelus-core/SatchelWear" then return loadModule("SatchelWear") end
    if name == "modelus-core/Numbers" then return loadModule("Numbers") end
    if name == "auto-consolidate/ConsolidationPolicy" then
        environment.ModelusConsolidationPolicy = environment.ModelusConsolidationPolicy or {}
        return loadModule("ConsolidationPolicy")
    end
    if name == "auto-consolidate/AutoConsolidate" then return loadModule("AutoConsolidate") end
    local mapped = {
        ["auto-tidy/AutoTidyOrigins"] = "Origins",
        ["auto-tidy/AutoTidyActions"] = "Actions",
        ["auto-tidy/AutoTidyPolicy"] = "Policy",
        ["auto-tidy/AutoTidyRuntime"] = "Runtime",
        ["auto-tidy/AutoTidyAdapters"] = "Adapters",
        ["auto-tidy/AutoTidyDiagnostics"] = "Trace",
    }
    if name == "modelus-core/Diagnostics" then return diagnosticLogger end
    if mapped[name] then return loadModule(mapped[name]) end
    error("unexpected require " .. tostring(name))
end
local player, root, queue, bags, enabled, disorganized
local rawAdds, nativeUses = 0, 0
local installMenu
local function contains(container, item) return container.items[item] == true end
local function move(item, destination)
    if item.container then item.container.items[item] = nil end
    destination.items[item] = true
    item.container = destination
end
local function newContainer(name)
    local container = { name = name, items = {}, allowed = true, room = true, exists = true }
    function container:getItems()
        local values = {}
        for item in pairs(self.items) do values[#values + 1] = item end
        return {
            size=function() return #values end,
            get=function(_, index) return values[index + 1] end,
        }
    end
    function container:contains(item) return contains(self, item) end
    function container:isExistYet() return self.exists end
    function container:hasRoomFor() return self.room end
    function container:isItemAllowed() return self.allowed end
    function container:isRemoveItemAllowed() return true end
    function container:getParent() return nil end
    function container:getContainingItem() return nil end
    return container
end
local function list(values)
    return {
        size = function() return #values end,
        get = function(_, index) return values[index + 1] end,
        getItemByIndex = function(_, index) return values[index + 1] end,
        getLocation = function(_, item) return item.location end,
    }
end
root = newContainer("player")
local function reset()
    root.items, bags = {}, {}
    enabled, disorganized, rawAdds, nativeUses = true, false, 0, 0
    player = {
        getPlayerNum = function() return 0 end,
        isDead = function() return false end,
        isAsleep = function() return false end,
        isGhostMode = function() return false end,
        isPlayerMoving = function() return false end,
        isMoving = function() return false end,
        isDraggingCorpse = function() return false end,
        pressedMovement = function() return false end,
        getVariableBoolean = function(_, name) return name == "SitOnFurnitureStarted" end,
        getCurrentActionContextStateName = function() return "sitonfurniture" end,
        isSitOnGround = function() return false end,
        isSittingOnFurniture = function() return true end,
        isAttacking = function() return false end,
        isStrafing = function() return false end,
        getVehicle = function() return nil end,
        getInventory = function() return root end,
        getPrimaryHandItem = function() return nil end,
        getSecondaryHandItem = function() return nil end,
        getWornItems = function() return list({}) end,
        getCharacterActions = function()
            return { isEmpty = function() return not player.engineBusy end }
        end,
        hasTrait = function(_, trait) return trait == "Disorganized" and disorganized end,
        isTimedActionInstant = function() return false end,
        hasTraitTag = function() return false end,
    }
    environment.getSpecificPlayer = function() return player end
    queue = { queue = {}, executing = {}, character = player }
    local queueApi = {
        queues = { [player] = queue },
        add = function(action)
            if action.reject then return nil end
            rawAdds = rawAdds + 1
            queue.queue[#queue.queue + 1] = action
            return queue
        end,
        addAfter = function(previous, action)
            if action.reject then return nil end
            rawAdds = rawAdds + 1
            for index, candidate in ipairs(queue.queue) do
                if candidate == previous then
                    table.insert(queue.queue, index + 1, action)
                    return queue, action
                end
            end
            return nil
        end,
        resetQueue = function(target) target.queue = {} end,
        clearQueue = function(target) target.queue = {} end,
        isPlayerDoingAction = function()
            return #queue.queue > 0
        end,
    }
    environment.ISTimedActionQueue = queueApi
    environment.ModelusAutoTidy = { isEnabled = function() return enabled end }
    environment.ISInventoryPaneContextMenu = {
        getContainers = function() return bags end,
        transferIfNeeded = function(character, item)
            local action = environment.ISInventoryTransferUtil.newInventoryTransferAction(
                character, item, item:getContainer(), root)
            environment.ISTimedActionQueue.add(action)
        end,
    }
    for _, name in ipairs({ "onEjectMagazine", "onInsertMagazine", "onRackGun",
            "onLoadBulletsIntoFirearm", "onUnloadBulletsFromFirearm", "onLoadBulletsInMagazine",
            "onUnloadBulletsFromMagazine", "onDrinkFluid", "onDrinkForThirst", "eatItem",
            "onRemoveUpgradeWeapon", "onUpgradeWeapon" }) do
        environment.ISInventoryPaneContextMenu[name] = function() end
    end
    environment.CharacterTrait = { DISORGANIZED = "Disorganized" }
    environment.ISBaseTimedAction = { perform = function() end }
    environment.ISEquipWeaponAction = { new = function() return {} end }
    environment.ISUnequipAction = { new = function() return {} end }
    environment.ISWearClothing = { new = function() return {} end }
    environment.ISDropWorldItemAction = { new = function() return {} end }
    environment.ISInventoryTransferUtil = {
        newInventoryTransferAction = function(character, item, source, destination)
            return {
                character = character, item = item, srcContainer = source, destContainer = destination,
                reject = item.rejectTransfer,
                canMergeAction = function() return true end,
                perform = function(self) move(self.item, self.destContainer) end,
            }
        end,
    }
    environment.ModelusAutoTidyRuntime = nil
    environment.ModelusAutoTidyActions = {}
    environment.ModelusAutoTidyOrigins = {}
    environment.ModelusAutoTidyPolicy = {}
    environment.ModelusConsolidationPolicy = {}
    environment.ModelusAutoConsolidate = {}
    environment.Events = {
        OnPlayerUpdate = { Add = function() end },
        OnGameStart = { Add = function() end },
    }
    environment.instanceof = function(value, className)
        return value ~= nil and value.nativeClass == className
    end
    local consolidateBase = {}
    function consolidateBase:derive()
        return setmetatable({}, { __index=self })
    end
    function consolidateBase:new(character, donor, target)
        return setmetatable({ character=character, drainable=donor, intoItem=target },
            { __index=self })
    end
    function consolidateBase:start() self.parentStarted = true end
    function consolidateBase:stop() self.parentStopped = true end
    function consolidateBase:perform() self.parentPerformed = true end
    function consolidateBase:complete()
        if self.drainable and self.drainable:getCurrentUsesFloat() <= 0.0001 then
            self.drainable:UseAndSync()
            self.drainable = nil
        end
        return true
    end
    environment.ISConsolidateDrainable = consolidateBase
    modules = {}
    local adapters = loadModule("Adapters")
    local runtime = loadModule("Runtime")
    expect(runtime.install(), "real Modelus Runtime installs over queue and Actions prerequisites")
    expect(adapters.install(runtime), "real Modelus Adapters install")
    environment.ModelusAutoTidyRuntime = runtime
    installMenu()
    return runtime, adapters
end
local function newItem(name, container, uses)
    local item = { name = name, uses = uses or 0, id = {}, container = nil }
    function item:getID() return self.id end
    function item:getContainer() return self.container end
    function item:getWorldItem() return nil end
    function item:getFullType() return self.name end
    function item:getType() return self.name end
    function item:UseAndSync() nativeUses = nativeUses + 1; self.uses = self.uses - 1 end
    function item:getCurrentUsesFloat() return self.uses end
    function item:getUseDelta() return self.useDelta or 0.01 end
    function item:canConsolidate() return self.mergeable == true end
    function item:getFluidContainer() return nil end
    function item:isWaterSource() return false end
    if container then move(item, container) end
    return item
end
local function addBag(name)
    local bag = newContainer(name)
    bags[#bags + 1] = bag
    return bag
end
local function nativeRepairCallback(playerObj, clothing, part, fabric, thread, needle)
    local function prepare(item)
        if item:getContainer() ~= root then
            environment.ISTimedActionQueue.add(environment.ISInventoryTransferUtil
                .newInventoryTransferAction(playerObj, item, item:getContainer(), root))
        end
    end
    prepare(fabric); prepare(thread); prepare(needle); prepare(clothing)
    environment.ISTimedActionQueue.add({
        character = playerObj, clothing = clothing, fabric = fabric, thread = thread, needle = needle,
        complete = function(self)
            root.items[self.fabric] = nil
            self.fabric.container = nil
            self.thread:UseAndSync()
            if self.thread.uses <= 0 then
                root.items[self.thread] = nil
                self.thread.container = nil
            end
            return true
        end,
        perform = function() end,
        stop = function() end,
    })
    return "native", nil, clothing
end
installMenu = function(callbacks)
    local menu = environment.ISInventoryPaneContextMenu
    for key, value in pairs(callbacks or {}) do menu[key] = value end
    menu.repairClothing = nativeRepairCallback
    menu.repairAllClothing = function(playerObj, clothing, parts, fabric, thread, needle, onlyHoles)
        local out
        for _, part in ipairs(parts) do
            out = menu.repairClothing(playerObj, clothing, part, fabric, thread, needle)
        end
        return out
    end
    local adapters = loadModule("Adapters")
    adapters.installed = false
    adapters.originals = {}
    adapters.install(environment.ModelusAutoTidyRuntime)
end
local function removeFirst()
    table.remove(queue.queue, 1)
end
-- Synthetic compatibility driver: intentionally preserves the historical complete-first contract.
local function executeAction(action, complete)
    if action.isValid then action:isValid() end
    if action.start then action:start() end
    if complete and action.complete then
        local result = action:complete()
        expect(result ~= false, "authoritative complete succeeds")
    end
    if action.perform then action:perform() end
    removeFirst()
end
local function executeNativeOrderAction(action)
    expect(queue.queue[1] == action, "native-order action begins as the queued head")
    if action.isValidStart then expect(action:isValidStart(), "native-order action passes start validation") end
    if action.start then action:start() end
    if action.isValid then expect(action:isValid(), "native-order action passes running validation") end
    queue.executing[action] = true
    if action.perform then action:perform() end
    for index, queued in ipairs(queue.queue) do
        if queued == action then table.remove(queue.queue, index); break end
    end
    queue.executing[action] = nil
    local stillQueued = false
    for _, queued in ipairs(queue.queue) do
        if queued == action then stillQueued = true; break end
    end
    expect(not stillQueued,
        "native perform removes the action from queued membership before complete")
    if action.complete then
        local result = action:complete()
        expect(result ~= false or action.expectRejectedComplete,
            "native-order authoritative completion succeeds unless rejection is expected")
    end
end
local function queued(action)
    for _, candidate in ipairs(queue.queue) do
        if candidate == action then return true end
    end
    return false
end
local function drainTransfers()
    while queue.queue[1] and not queue.queue[1].complete do
        executeAction(queue.queue[1], false)
    end
end
local function restoreAndFinish(runtime)
    runtime.update(player)
    local transaction = runtime.transactions[player]
    expect(transaction ~= nil and transaction.state == "restoring",
        "Runtime.update enters restoration only after all native actions settle and queues drain")
    local restorationCount = #queue.queue
    expect(restorationCount > 0, "surviving borrowed resources produce guarded return actions")
    for _ = 1, restorationCount do executeAction(queue.queue[1], false) end
    runtime.update(player)
    expect(runtime.transactions[player] == nil, "Runtime retires transaction after return actions settle")
end

local runtime = reset()
local firstBag, secondBag = addBag("nested original bag"), addBag("same-type spool bag")
local fabric = newItem("Base.RippedSheets", firstBag)
local thread = newItem("Base.Thread", firstBag, 4)
local alternate = newItem("Base.Thread", secondBag, 7)
local needle = newItem("Base.Needle", secondBag)
local clothing = newItem("Base.Jacket", root)
local callResults = { environment.ISInventoryPaneContextMenu.repairClothing(
    player, clothing, {}, fabric, thread, needle) }
local transaction = runtime.transactions[player]
expect(transaction and transaction.kind == "tailoring" and callResults[1] == "native"
    and callResults[2] == nil and callResults[3] == clothing,
    "real adapter opens one tailoring transaction and preserves native returns")
drainTransfers()
expect(transaction.origins[thread] and transaction.origins[thread].container == firstBag
    and transaction.origins[needle] and transaction.origins[needle].container == secondBag,
    "real Runtime captures exact nested thread and separate needle origins before transfer")
local repair = queue.queue[1]
repair:perform()
expect(transaction.tracked[repair] and not transaction.tracked[repair].settled,
    "perform alone does not settle native repair without authoritative complete")
runtime.update(player)
expect(transaction.state == "running" and queue.queue[1] == repair,
    "no restoration occurs before native complete")
executeAction(repair, true)
expect(nativeUses == 1 and thread.uses == 3 and fabric:getContainer() == nil,
    "native repair effects consume one use and remove exact fabric once")
local addsBeforeReturn = rawAdds
restoreAndFinish(runtime)
expect(rawAdds - addsBeforeReturn == 2 and thread:getContainer() == firstBag
    and needle:getContainer() == secondBag and alternate:getContainer() == secondBag,
    "Runtime schedules each exact survivor once to its own source without substituting same-type items")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag, secondBag = addBag("batch first bag"), addBag("batch second bag")
clothing = newItem("Base.Jacket", root)
local threadA, threadB = newItem("Base.Thread", firstBag, 3), newItem("Base.Thread", secondBag, 6)
local fabricA, fabricB = newItem("Base.RippedSheets", firstBag), newItem("Base.RippedSheets", secondBag)
needle = newItem("Base.Needle", secondBag)
local nestedTx
local priorCallback = environment.ISInventoryPaneContextMenu.repairClothing
environment.ISInventoryPaneContextMenu.repairClothing = function(...)
    nestedTx = environment.ModelusAutoTidyRuntime.context
    return priorCallback(...)
end
environment.ISInventoryPaneContextMenu.repairAllClothing(player, clothing, { {}, {} },
    fabricA, threadA, needle, true)
transaction = runtime.transactions[player]
expect(nestedTx == transaction and transaction.kind == "tailoring",
    "repeated native single callbacks inside all-parts repair reuse one outer transaction")
drainTransfers()
while queue.queue[1] do executeAction(queue.queue[1], true) end
restoreAndFinish(runtime)
expect(nativeUses == 2 and threadA.uses == 1 and threadA:getContainer() == firstBag
    and threadB:getContainer() == secondBag and fabricB:getContainer() == secondBag,
    "batch completion returns surviving spool and unused same-type reservations to exact sources")
local reservedTransaction
runtime.withOperation(player, "tailoring", clothing, nil, function()
    reservedTransaction = runtime.context
    for _, item in ipairs({ fabricB, threadB }) do
        local action = environment.ISInventoryTransferUtil
            .newInventoryTransferAction(player, item, item:getContainer(), root)
        expect(action:canMergeAction({}), "portable native legacy transfer fixture is mergeable")
        environment.ISTimedActionQueue.add(action)
        expect(not action:canMergeAction({}), "observed legacy borrow cannot merge")
    end
end)
while queue.queue[1] do executeAction(queue.queue[1], false) end
runtime.update(player)
for _, action in ipairs(reservedTransaction.restoreActions or {}) do
    expect(not action:canMergeAction({}), "guarded legacy return cannot merge")
end
restoreAndFinish(runtime)
expect(reservedTransaction.origins[fabricB] and reservedTransaction.origins[threadB]
    and fabricB:getContainer() == secondBag and threadB:getContainer() == secondBag
    and fabricB.name == "Base.RippedSheets" and threadB.uses == 6,
    "unused reserved second fabric and thread are captured on transfer and returned unchanged")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("cancel bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
drainTransfers()
repair = queue.queue[1]
repair:stop()
runtime.update(player)
expect(transaction.state == "aborted" and transaction.cancelled and runtime.transactions[player] == nil
    and rawAdds == 4 and thread:getContainer() == root,
    "cancellation/reset policy aborts and does not synthesize returns")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("root thread origin")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", root, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
drainTransfers()
expect(transaction.origins[thread] == nil, "initial root thread receives no inferred origin")
while queue.queue[1] do executeAction(queue.queue[1], true) end
restoreAndFinish(runtime)
expect(thread:getContainer() == root and nativeUses == 1,
    "root thread remains in root inventory after use without an inferred return destination")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("denied bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
drainTransfers()
while queue.queue[1] do executeAction(queue.queue[1], true) end
firstBag.allowed = false
restoreAndFinish(runtime)
expect(runtime.transactions[player] == nil and thread:getContainer() == root and needle:getContainer() == root,
    "denied original container is not bypassed or replaced by another destination "
        .. tostring(runtime.transactions[player]) .. "/" .. tostring(thread:getContainer() == root)
        .. "/" .. tostring(needle:getContainer() == root) .. "/"
        .. tostring(runtime.transactions[player] and runtime.transactions[player].state) .. "/"
        .. tostring(#queue.queue))

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("disorganized bag")
disorganized = true
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
drainTransfers()
while queue.queue[1] do executeAction(queue.queue[1], true) end
runtime.update(player)
expect(runtime.transactions[player] == nil and thread:getContainer() == root
    and needle:getContainer() == root and nativeUses == 1,
    "Disorganized preserves native repair effects but suppresses borrowed-item returns")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag, secondBag = addBag("original bag"), addBag("manual relocation destination")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
drainTransfers()
while queue.queue[1] do executeAction(queue.queue[1], true) end
move(thread, secondBag)
local movedDecisionStart = #traceLines
restoreAndFinish(runtime)
expect(runtime.transactions[player] == nil and thread:getContainer() == secondBag
    and needle:getContainer() == firstBag,
    "externally relocated item is not pulled back while other valid origins restore")
local movedDecisionLogged = false
for index = movedDecisionStart + 1, #traceLines do
    if traceLines[index]:find("event=restore.exclude", 1, true)
            and traceLines[index]:find("reason=item-moved", 1, true) then
        movedDecisionLogged = true
    end
end
expect(movedDecisionLogged, "per-item restoration decision records an externally moved committed item")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("busy engine bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
drainTransfers()
executeAction(queue.queue[1], true)
player.engineBusy = true
runtime.update(player)
expect(transaction.state == "running" and #queue.queue == 0,
    "engine activity prevents restoration even after native completion and queue drain")
player.engineBusy = false
restoreAndFinish(runtime)
expect(thread:getContainer() == firstBag and needle:getContainer() == firstBag,
    "restoration resumes when the action engine becomes idle")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("fallback lifecycle bag")
-- Synthetic compatibility contract: generic actions may schedule an addAfter during perform.
local fallbackAction
runtime.withOperation(player, "tailoring", nil, nil, function()
    local firstAction
    fallbackAction = {
        character = player,
        complete = function() return true end,
        perform = function() end,
    }
    firstAction = {
        character = player,
        complete = function() return true end,
        perform = function(self)
            environment.ISTimedActionQueue.addAfter(self, fallbackAction)
        end,
    }
    environment.ISTimedActionQueue.add(firstAction)
    transaction = runtime.context
end)
local primaryRepair = queue.queue[1]
executeAction(primaryRepair, true)
runtime.update(player)
expect(transaction.tracked[fallbackAction] and not transaction.tracked[fallbackAction].settled
    and transaction.state == "running",
    "fallback action added during perform is tracked under the same repair transaction")
executeAction(fallbackAction, true)
runtime.update(player)
expect(runtime.transactions[player] == nil,
    "transaction retires only after fallback authoritative completion")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag, secondBag = addBag("owned continuation thread"), addBag("owned continuation needle")
local ownedFabric = newItem("Base.RippedSheets", firstBag)
local ownedThread = newItem("Base.Thread", firstBag, 2)
local ownedNeedle = newItem("Base.Needle", secondBag)
local originalFabric, originalThreadBag, originalNeedleBag = ownedFabric:getContainer(),
    ownedThread:getContainer(), ownedNeedle:getContainer()
local firstStage, dependentStage, ownedTransaction
runtime.withOperation(player, "tailoring", nil, nil, function()
    ownedTransaction = runtime.context
    for _, item in ipairs({ ownedFabric, ownedThread, ownedNeedle }) do
        environment.ISTimedActionQueue.add(environment.ISInventoryTransferUtil
            .newInventoryTransferAction(player, item, item:getContainer(), root))
    end
    firstStage = {
        character = player,
        perform = function(self)
            self.performed = true
        end,
        complete = function(self)
            expect(runtime.context == ownedTransaction,
                "wrapped first-stage complete restores the original Runtime.context")
            root.items[ownedFabric] = nil
            ownedFabric.container = nil
            ownedThread:UseAndSync()
            dependentStage = {
                character = player,
                perform = function(self) self.performed = true end,
                complete = function(self) self.completed = true; return true end,
            }
            environment.ISTimedActionQueue.add(dependentStage)
            return true
        end,
    }
    environment.ISTimedActionQueue.add(firstStage)
end)
expect(ownedTransaction.collectionClosed and ownedTransaction.state == "running"
        and runtime.context == nil and not queue.executing[firstStage],
    "owned continuation setup closes collection and retains a running original transaction")
while queue.queue[1] ~= firstStage do
    executeNativeOrderAction(queue.queue[1])
end
executeNativeOrderAction(firstStage)
expect(firstStage.performed and not queue.executing[firstStage]
        and not queued(firstStage)
        and dependentStage and queue.queue[1] == dependentStage
        and ownedTransaction.tracked[dependentStage]
        and ownedTransaction.tracked[dependentStage].action == dependentStage
        and runtime.transactions[player] == ownedTransaction
        and ownedTransaction.state == "running" and not ownedTransaction.allActionsSettled
        and not ownedTransaction.superseded and ownedTransaction.abortReason == nil,
    "post-perform continuation is added under closed collection, tracked by original transaction, without premature finalization")
runtime.update(player)
expect(runtime.transactions[player] == ownedTransaction and ownedTransaction.state == "running"
        and ownedFabric:getContainer() == nil
        and ownedThread:getContainer() == root and ownedNeedle:getContainer() == root,
    "Runtime does not restore or recreate consumed fabric before dependent and original work settles")
executeNativeOrderAction(dependentStage)
runtime.update(player)
expect(ownedTransaction.state == "restoring" and runtime.transactions[player] == ownedTransaction,
    "successful owned dependent completion advances original transaction to restoration")
while queue.queue[1] do executeNativeOrderAction(queue.queue[1]) end
runtime.update(player)
expect(runtime.transactions[player] == nil
        and ownedThread:getContainer() == originalThreadBag
        and ownedNeedle:getContainer() == originalNeedleBag
        and ownedFabric:getContainer() == nil
        and ownedFabric:getContainer() ~= originalFabric,
    "guarded returns restore exact surviving thread and needle identities while consumed fabric is not recreated")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("aborted first stage bag")
local abortedMaterial = newItem("Base.Thread", firstBag, 2)
local abortedTransaction, abortedFirst, forbiddenDependent
runtime.withOperation(player, "tailoring", nil, nil, function()
    abortedTransaction = runtime.context
    abortedFirst = {
        character = player,
        perform = function() end,
        complete = function()
            if abortedTransaction.state == "aborted" then return false end
            forbiddenDependent = { character=player, perform=function() end, complete=function() return true end }
            environment.ISTimedActionQueue.add(forbiddenDependent)
            return true
        end,
    }
    abortedFirst.expectRejectedComplete = true
    environment.ISTimedActionQueue.add(abortedFirst)
end)
runtime.abort(player, "tracked-action-cancelled")
local abortedAdds = rawAdds
executeNativeOrderAction(abortedFirst)
expect(abortedTransaction.state == "aborted" and runtime.transactions[player] == abortedTransaction
        and forbiddenDependent == nil and rawAdds == abortedAdds and #queue.queue == 0,
    "already-aborted first-stage completion creates neither a dependent action nor a new transaction")
runtime.update(player)
expect(runtime.transactions[player] == nil
        and abortedMaterial:getContainer() == firstBag,
    "aborted first-stage completion retires without a new transaction or material movement")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("final-use thread bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 1)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
drainTransfers()
while queue.queue[1] do executeAction(queue.queue[1], true) end
local consumedDecisionStart = #traceLines
runtime.update(player)
local threadScheduledForReturn = false
for _, action in ipairs(transaction.restoreActions or {}) do
    if action.item == thread then threadScheduledForReturn = true end
end
restoreAndFinish(runtime)
expect(nativeUses == 1 and thread:getContainer() == nil and thread.uses == 0
    and runtime.transactions[player] == nil and not threadScheduledForReturn,
    "final native thread use removes the spool without fabricating a return")
local consumedDecisionLogged = false
for index = consumedDecisionStart + 1, #traceLines do
    if traceLines[index]:find("event=restore.exclude", 1, true)
            and traceLines[index]:find("reason=item-unavailable", 1, true) then
        consumedDecisionLogged = true
    end
end
expect(consumedDecisionLogged, "per-item restoration decision records the consumed final-use spool")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("missing original bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
drainTransfers()
while queue.queue[1] do executeAction(queue.queue[1], true) end
firstBag.exists = false
restoreAndFinish(runtime)
expect(thread:getContainer() == root and needle:getContainer() == root,
    "missing original container is not replaced by another destination")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("full original bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
drainTransfers()
while queue.queue[1] do executeAction(queue.queue[1], true) end
firstBag.room = false
restoreAndFinish(runtime)
expect(thread:getContainer() == root and needle:getContainer() == root,
    "full original container is not bypassed or replaced")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("rejected transfer bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
thread.rejectTransfer = true
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
expect(transaction.pendingOrigins[thread] == nil and transaction.origins[thread] == nil,
    "rejected source transfer rolls back its pending origin and never infers a return")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("queue reset bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
environment.ISTimedActionQueue.resetQueue(queue)
expect(transaction.state == "aborted" and transaction.cancelled,
    "native queue reset cancels unfinished tailoring lifecycle")
runtime.update(player)
expect(runtime.transactions[player] == nil and #queue.queue == 0,
    "reset transaction retires without restoration")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("disabled native bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
enabled = false
local beforeDisabledQueue = #queue.queue
local disabledResults = { environment.ISInventoryPaneContextMenu.repairClothing(
    player, clothing, {}, fabric, thread, needle) }
expect(runtime.transactions[player] == nil and #queue.queue > beforeDisabledQueue
    and disabledResults[1] == "native",
    "disabled Auto Tidy leaves native callback and preparation actions intact")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("external insertion bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
environment.ISTimedActionQueue.add({ character = player })
expect(transaction.state == "aborted" and transaction.superseded,
    "external queue insertion supersedes an in-flight tailoring transaction")
runtime.update(player)
drainTransfers()
expect(runtime.transactions[player] == nil and thread:getContainer() == root,
    "superseded transaction retires without borrowed-resource restoration")

reset()
runtime = environment.ModelusAutoTidyRuntime
firstBag = addBag("disabled bag")
clothing = newItem("Base.Jacket", root)
fabric = newItem("Base.RippedSheets", firstBag)
thread = newItem("Base.Thread", firstBag, 2)
needle = newItem("Base.Needle", firstBag)
environment.ISInventoryPaneContextMenu.repairClothing(player, clothing, {}, fabric, thread, needle)
transaction = runtime.transactions[player]
drainTransfers()
enabled = false
runtime.update(player)
expect(transaction.state == "aborted" and runtime.transactions[player] == nil,
    "disabling Auto Tidy aborts active restoration tracking")

local origins = modules.Origins
local function decisionTableCase(name, expectedReason, configure)
    local decisionRoot = newContainer("decision root")
    local decisionBag = newContainer("decision origin")
    local candidate = newItem("Base.Thread", decisionRoot, 3)
    local calls = { capacity=0, acceptance=0, removal=0 }
    local decisionPlayer = { getInventory=function() return decisionRoot end }
    decisionRoot.isRemoveItemAllowed = function()
        calls.removal = calls.removal + 1
        return calls.removeAllowed ~= false
    end
    decisionBag.getParent = function() return nil end
    decisionBag.getContainingItem = function() return nil end
    decisionBag.isExistYet = function() return decisionBag.exists end
    decisionBag.hasRoomFor = function()
        calls.capacity = calls.capacity + 1
        return calls.room ~= false
    end
    decisionBag.isItemAllowed = function()
        calls.acceptance = calls.acceptance + 1
        return calls.allowed ~= false
    end
    decisionBag.exists, calls.room, calls.allowed, calls.removeAllowed = true, true, true, true
    bags = { decisionBag }
    local record = { item=candidate, itemId=candidate:getID(), container=decisionBag }
    if configure then configure(candidate, record, decisionBag, decisionRoot, calls) end
    local start = #traceLines
    local canReturn, reason = origins.canReturn(decisionPlayer, record, candidate)
    expect(canReturn == (expectedReason == "allowed"),
        name .. " preserves canReturn's boolean result")
    if expectedReason ~= "allowed" then
        local observed = false
        for index = start + 1, #traceLines do
            if traceLines[index]:find("event=origin.reject", 1, true)
                    and traceLines[index]:find("reason=" .. expectedReason, 1, true) then
                observed = true
            end
        end
        expect(observed, name .. " emits exact reason " .. expectedReason)
        expect(reason == nil, name .. " retains false-only rejection return signature")
    end
    return calls, start, reason
end

local calls = decisionTableCase("wrong reference", "wrong-item-reference", function(_, record)
    record.item = {}
end)
expect(calls.capacity == 0 and calls.acceptance == 0 and calls.removal == 0,
    "wrong reference short-circuits before destination/source validation")
calls = decisionTableCase("missing source", "origin-unavailable", function(_, record)
    record.container = nil
end)
expect(calls.capacity == 0 and calls.acceptance == 0 and calls.removal == 0,
    "missing origin short-circuits before destination and removal APIs")
calls = decisionTableCase("missing origin container", "origin-does-not-exist", function(_, _, destination)
    destination.exists = false
end)
expect(calls.capacity == 0 and calls.acceptance == 0 and calls.removal == 0,
    "nonexistent origin short-circuits before accessibility and capacity")
calls = decisionTableCase("inaccessible origin", "container-not-accessible", function()
    bags = {}
end)
expect(calls.capacity == 0 and calls.acceptance == 0 and calls.removal == 0,
    "inaccessible origin short-circuits before capacity and item acceptance")
calls = decisionTableCase("full origin", "capacity", function(_, _, _, _, state)
    state.room = false
end)
expect(calls.capacity == 1 and calls.acceptance == 0 and calls.removal == 0,
    "full origin preserves capacity-before-acceptance-before-removal call order")
calls = decisionTableCase("item rejected", "item-acceptance", function(_, _, _, _, state)
    state.allowed = false
end)
expect(calls.capacity == 1 and calls.acceptance == 1 and calls.removal == 0,
    "item rejection stops before removal permission")
calls = decisionTableCase("source removal denied", "removal-permission", function(_, _, _, _, state)
    state.removeAllowed = false
end)
expect(calls.capacity == 1 and calls.acceptance == 1 and calls.removal == 1,
    "removal denial occurs after destination checks")
local _, _, alreadyReason = decisionTableCase("already returned", "allowed",
    function(candidate, _, destination) move(candidate, destination) end)
expect(alreadyReason == "already-returned",
    "already-returned remains a successful decision with its existing second return value")
decisionTableCase("externally moved item", "not-in-root-inventory",
    function(candidate) move(candidate, newContainer("external destination")) end)
decisionTableCase("consumed item", "not-in-root-inventory", function(candidate)
    candidate.container.items[candidate] = nil
    candidate.container = nil
end)
local apiUnavailableStart = #traceLines
local apiCalls = decisionTableCase("missing item getter", "not-in-root-inventory", function(candidate)
    candidate.getContainer = nil
end)
local unavailableObserved = false
for index = apiUnavailableStart + 1, #traceLines do
    if traceLines[index]:find("event=api.unavailable", 1, true)
            and traceLines[index]:find("method=getContainer", 1, true) then
        unavailableObserved = true
    end
end
expect(unavailableObserved and apiCalls.capacity == 0,
    "missing getter is distinguished from an explicit false destination decision")
local apiErrorStart = #traceLines
decisionTableCase("throwing item getter", "not-in-root-inventory", function(candidate)
    candidate.getContainer = function() error("container getter failure") end
end)
local apiErrorObserved = false
for index = apiErrorStart + 1, #traceLines do
    if traceLines[index]:find("event=api.error", 1, true)
            and traceLines[index]:find("method=getContainer", 1, true) then
        apiErrorObserved = true
    end
end
expect(apiErrorObserved, "throwing getter is distinguished from missing and false API values")

local guardCalls = { valid=0, start=0, complete=0, perform=0, base=0 }
local basePerform = environment.ISBaseTimedAction.perform
environment.ISBaseTimedAction.perform = function() guardCalls.base = guardCalls.base + 1 end
local guardTransaction = { player=player, origins={}, tracked={}, state="running" }
modules.Trace.begin(guardTransaction)
local predicateSkipped = {
    isValid=function() guardCalls.valid = guardCalls.valid + 1; return false end,
    start=function() guardCalls.start = guardCalls.start + 1 end,
    complete=function() guardCalls.complete = guardCalls.complete + 1; return false end,
    perform=function() guardCalls.perform = guardCalls.perform + 1 end,
}
local guardStart = #traceLines
modules.Actions.guardAction(predicateSkipped, guardTransaction, function() return false end)
expect(predicateSkipped:isValid() == true and predicateSkipped:start() == nil
    and predicateSkipped:complete() == true and predicateSkipped:perform() == nil,
    "predicate guard preserves the safe skip return shape across validity/start/complete/perform")
expect(guardCalls.valid == 0 and guardCalls.start == 0 and guardCalls.complete == 0
    and guardCalls.perform == 0 and guardCalls.base == 1,
    "predicate guard suppresses native effects and advances through native base perform once")
local predicateGuardLogged, validityGuardLogged = false, false
for index = guardStart + 1, #traceLines do
    local line = traceLines[index]
    if line:find("event=restore.guard-skip", 1, true)
            and line:find("phase=valid", 1, true) and line:find("reason=predicate", 1, true) then
        predicateGuardLogged = true
    end
end
local nativeInvalid = {
    isValid=function() guardCalls.valid = guardCalls.valid + 1; return false end,
    start=function() guardCalls.start = guardCalls.start + 1 end,
}
modules.Actions.guardAction(nativeInvalid, guardTransaction, function() return true end)
nativeInvalid:isValid()
for index = guardStart + 1, #traceLines do
    local line = traceLines[index]
    if line:find("event=restore.guard-skip", 1, true)
            and line:find("reason=native-invalid", 1, true) then
        validityGuardLogged = true
    end
end
expect(predicateGuardLogged and validityGuardLogged,
    "guard traces distinguish predicate rejection from native false validity")
environment.ISBaseTimedAction.perform = basePerform

reset()
runtime = environment.ModelusAutoTidyRuntime
local function nestedBag(name)
    local contents = addBag(name)
    local holder = newItem("Base.TestBag", root)
    holder.nativeClass = "InventoryContainer"
    function holder:IsInventoryContainer() return true end
    function holder:getInventory() return contents end
    return contents
end
local needleBag = nestedBag("repair needle source")
local firstSpoolBag = nestedBag("consolidation donor source")
local secondSpoolBag = nestedBag("consolidation target source")
local repairNeedle = newItem("Base.Needle", needleBag)
local donorSpool = newItem("Base.Thread", firstSpoolBag, 0.25)
local targetSpool = newItem("Base.Thread", secondSpoolBag, 0.65)
for _, spool in ipairs({ donorSpool, targetSpool }) do
    spool.nativeClass = "DrainableComboItem"
    spool.mergeable = true
    function spool:setUsedDelta(quantity) self.uses = quantity end
    function spool:UseAndSync()
        if self.container then self.container.items[self] = nil end
        self.container = nil
        self.uses = 0
    end
end
local consolidation = loadModule("AutoConsolidate")
consolidation.POLL_INTERVAL = 1
consolidation.ticks = 0
local function enqueueTransfer(item)
    local action = environment.ISInventoryTransferUtil.newInventoryTransferAction(
        player, item, item:getContainer(), root)
    environment.ISTimedActionQueue.add(action)
    return action
end
local repairAction = {
    character = player,
    complete = function() return true end,
    perform = function() end,
}
runtime.withOperation(player, "tailoring", nil, nil, function()
    enqueueTransfer(repairNeedle)
    environment.ISTimedActionQueue.add(repairAction)
end)
local repairTransaction = runtime.transactions[player]
expect(repairTransaction and repairTransaction.kind == "tailoring" and #queue.queue == 2,
    "real Runtime captures repair preparation and repair in one operation")
queue.queue[1]:perform()
removeFirst()
expect(repairTransaction.origins[repairNeedle]
        and repairTransaction.origins[repairNeedle].container == needleBag,
    "real Runtime commits the needle's exact nested-bag origin")
repairAction:complete()
repairAction:perform()
removeFirst()
local ticksBeforeYield, addsBeforeYield = consolidation.ticks, rawAdds
consolidation.onPlayerUpdate(player)
expect(consolidation.ticks == ticksBeforeYield and rawAdds == addsBeforeYield
        and #queue.queue == 0 and repairTransaction.state == "running",
    "consolidation update yields in the completed-repair, pre-restoration window")
expect(not consolidation.queuePair(player, donorSpool, targetSpool)
        and #queue.queue == 0 and rawAdds == addsBeforeYield,
    "direct consolidation request yields during another operation")
runtime.update(player)
expect(repairTransaction.state == "restoring" and #queue.queue == 1,
    "real Runtime starts needle restoration after repair settles")
consolidation.onPlayerUpdate(player)
expect(consolidation.ticks == ticksBeforeYield and #queue.queue == 1,
    "consolidation remains blocked after restoration begins")
queue.queue[1]:perform()
removeFirst()
runtime.update(player)
expect(runtime.transactions[player] == nil and repairNeedle:getContainer() == needleBag,
    "repair retirement returns the needle to its exact source")

runtime.withOperation(player, "tailoring", nil, nil, function()
    enqueueTransfer(repairNeedle)
    environment.ISTimedActionQueue.add({
        character = player, complete = function() return true end, perform = function() end,
    })
end)
local updateFirstTransaction = runtime.transactions[player]
queue.queue[1]:perform()
removeFirst()
queue.queue[1]:complete()
queue.queue[1]:perform()
removeFirst()
runtime.update(player)
expect(updateFirstTransaction.state == "restoring" and #queue.queue == 1,
    "alternate callback ordering lets Runtime begin restoration before consolidation polls")
local updateFirstTicks, updateFirstQueueSize = consolidation.ticks, #queue.queue
consolidation.onPlayerUpdate(player)
expect(consolidation.ticks == updateFirstTicks and #queue.queue == updateFirstQueueSize
        and updateFirstTransaction.abortReason == nil,
    "consolidation still yields when Runtime.update precedes the due poll")
queue.queue[1]:perform()
removeFirst()
runtime.update(player)
expect(runtime.transactions[player] == nil and repairNeedle:getContainer() == needleBag,
    "alternate ordering retires cleanly after exact needle restoration")

consolidation.ticks = 0
expect(environment.require("modelus-core/RestWork").canStart(player),
    "Auto Consolidate fixture is seated and idle before its polling tick")
consolidation.onPlayerUpdate(player)
local consolidationTransaction = runtime.transactions[player]
expect(consolidationTransaction and consolidationTransaction.kind == "consolidation"
        and consolidation.pending and consolidation.pending.phase == "consolidating"
        and #queue.queue == 3,
    "enabled Auto Consolidate eagerly queues two transfers and one action in one managed operation")
expect(consolidationTransaction.pendingOrigins[donorSpool]
        and consolidationTransaction.pendingOrigins[targetSpool],
    "managed transfer requests capture both exact origins before movement")
local donorTransfer, targetTransfer = queue.queue[1], queue.queue[2]
donorTransfer:perform()
removeFirst()
targetTransfer:perform()
removeFirst()
expect(consolidationTransaction.origins[donorSpool].container == firstSpoolBag
        and consolidationTransaction.origins[targetSpool].container == secondSpoolBag,
    "performed managed transfers commit their own source containers")
local consolidateAction = queue.queue[1]
expect(consolidateAction and consolidateAction:isValid(),
    "eager action is valid after both preparation transfers")
consolidateAction:start()
donorSpool.uses = consolidateAction.fromTarget
targetSpool.uses = consolidateAction.intoTarget
consolidateAction:perform()
removeFirst()
consolidateAction:complete()
expect(donorSpool:getContainer() == nil and targetSpool:getContainer() == root,
    "native-effect fixture consumes the depleted donor without replacing its identity")
runtime.update(player)
expect(consolidationTransaction.state == "restoring" and #queue.queue == 1,
    "settled consolidation submits guarded restoration for its surviving target")
queue.queue[1]:perform()
removeFirst()
runtime.update(player)
expect(runtime.transactions[player] == nil and targetSpool:getContainer() == secondSpoolBag
        and donorSpool:getContainer() == nil and repairNeedle:getContainer() == needleBag,
    "consolidation returns its surviving target, does not recreate consumed donor, and preserves needle")
local sawManagedOperation, sawRestoreSubmission, sawAtOrigin = false, false, false
for _, line in ipairs(traceLines) do
    if line:find("event=operation.entry", 1, true) and line:find("kind=consolidation", 1, true) then
        sawManagedOperation = true
    elseif line:find("event=restore.submit", 1, true) and line:find("accepted=true", 1, true) then
        sawRestoreSubmission = true
    elseif line:find("event=restore.observed", 1, true)
            and line:find("observation=at-origin", 1, true) then
        sawAtOrigin = true
    end
end
expect(sawManagedOperation and sawRestoreSubmission and sawAtOrigin,
    "trace records managed operation, actual return submission, and observed at-origin outcome")

return assertions
