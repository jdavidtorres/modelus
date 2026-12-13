local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local events = {}
events.OnPlayerUpdate = { Add = function(callback) events.OnPlayerUpdate.callback = callback end }
events.OnGameStart = { Add = function(callback) events.OnGameStart.callback = callback end }
local queueBusy = false
local queued = {}
local transferred = {}
local diagnosticLines = {}
local mainInventory
local inventoryReads = 0

local base = {}
function base:derive(name)
    return setmetatable({ __index = self, __name = name }, { __index = self })
end
function base:new(character, donor, target)
    return setmetatable({ character = character, drainable = donor, intoItem = target,
        fromStart = donor:getCurrentUsesFloat(), intoStart = target:getCurrentUsesFloat(),
        fromTarget = 0, intoTarget = 1, maxTime = 90 }, { __index = self })
end
function base:start() self.parentStarted = true end
function base:stop() self.parentStopped = true end
function base:perform() self.parentPerformed = true end
function base:forceStop() self:stop() end

local function item(fullType, quantity, useDelta)
    local value = { fullType = fullType, quantity = quantity, useDelta = useDelta, mergeable = true }
    function value:getFullType() return self.fullType end
    function value:getCurrentUsesFloat() return self.quantity end
    function value:getUseDelta() return self.useDelta end
    function value:canConsolidate() return self.mergeable end
    function value:getFluidContainer() return nil end
    function value:isWaterSource() return false end
    function value:getPrimaryHandItem() error("not an item method") end
    function value:getCondition() error("condition must not be read") end
    return value
end

local function container(items)
    local value = { items = items or {} }
    function value:getItems()
        local list = self.items
        return { size = function() return #list end, get = function(_, index) return list[index + 1] end }
    end
    function value:contains(target)
        for _, candidate in ipairs(self.items) do if candidate == target then return true end end
        return false
    end
    return value
end

local bagInventory = container()
local bag = { inventory = bagInventory }
function bag:getInventory() return self.inventory end
local donor = item("Base.Thread", 0.25, 0.01)
local target = item("Base.Thread", 0.65, 0.01)
bagInventory.items = { donor, target }
mainInventory = container({ bag })
local player = {
    getInventory = function() inventoryReads = inventoryReads + 1; return mainInventory end,
    getPlayerNum = function() return 0 end,
    isDead = function() return false end,
    isAsleep = function() return false end,
    isGhostMode = function() return false end,
    isPlayerMoving = function() return false end,
    isDraggingCorpse = function() return false end,
    pressedMovement = function() return false end,
    getVariableBoolean = function(_, name) return name == "SitOnFurnitureStarted" end,
    getCurrentActionContextStateName = function() return "sitonfurniture" end,
    isSitOnGround = function() return false end,
    isSittingOnFurniture = function() return true end,
    isMoving = function() return false end,
    isAttacking = function() return false end,
    isStrafing = function() return false end,
    getVehicle = function() return nil end,
    getPrimaryHandItem = function() return nil end,
    getSecondaryHandItem = function() return nil end
}

local environment
environment = {
    isClient = function() return false end,
    isServer = function() return false end,
    getSpecificPlayer = function() return player end,
    Events = events,
    ISConsolidateDrainable = base,
    ISTimedActionQueue = {
        isPlayerDoingAction = function() return queueBusy end,
        add = function(action) queued[#queued + 1] = action; queueBusy = true; return true end
    },
    ISInventoryPaneContextMenu = {
        transferIfNeeded = function(_, value)
            transferred[#transferred + 1] = value
            for index, held in ipairs(bagInventory.items) do
                if held == value then
                    table.remove(bagInventory.items, index)
                    mainInventory.items[#mainInventory.items + 1] = value
                    break
                end
            end
            queueBusy = true
        end
    },
    instanceof = function(value, className)
        if className == "InventoryContainer" then return value == bag end
        if className == "DrainableComboItem" then return value == donor or value == target end
        if className == "Food" then return false end
        return false
    end,
    print = function(line) diagnosticLines[#diagnosticLines + 1] = line end,
    require = function(name)
        if name == "auto-consolidate/ConsolidationPolicy" then
            local policyEnvironment = { math = math, tostring = tostring, type = type }
            setmetatable(policyEnvironment, { __index = _G })
            local policyChunk = assert(loadfile("mods/modelus/common/media/lua/shared/auto-consolidate/ConsolidationPolicy.lua"))
            setfenv(policyChunk, policyEnvironment)
            local policy = policyChunk()
            environment.ModelusConsolidationPolicy = policy
            return policy
        end
        return true
    end,
    math = math,
    tostring = tostring,
    pcall = pcall,
    error = error,
    table = table,
    assert = assert
}
setmetatable(environment, { __index = _G })
local moduleChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-consolidate/AutoConsolidate.lua"))
setfenv(moduleChunk, environment)
local auto = moduleChunk()

local entries = auto.collectEntries(player)
expect(#entries == 2, "recursive bag scan finds both items once")
local pairDonor, pairTarget = environment.ModelusConsolidationPolicy.choosePair(entries)
expect(pairDonor.item == donor and pairTarget.item == target, "policy selects expected items")

expect(auto.queuePair(player, donor, target), "pair queues")
expect(#transferred == 2 and #queued == 0, "only chosen nested items are transferred first")
expect(not auto.queuePair(player, donor, target), "second operation is refused while pending")
queueBusy = false
auto.onPlayerUpdate(player)
expect(#queued == 1 and auto.pending.phase == "consolidating", "consolidation waits until transfers finish")

local action = queued[1]
donor.quantity = 0.3
target.quantity = 0.6
action:start()
expect(action.fromStart == 0.3 and action.intoStart == 0.6, "action refreshes quantities at start")
donor.quantity = 0
target.quantity = 1
expect(action:isValid(), "started action remains valid at empty/full endpoints")
action:stop()
expect(auto.pending == nil and action.parentStopped, "cancel clears pending state via vanilla stop")
expect(donor.quantity == 0 and target.quantity == 1, "cancel does not restore content")

local activeTransaction = { player = player, state = "collecting" }
environment.ModelusAutoTidyRuntime = {
    installed = true,
    transactions = { [player] = activeTransaction },
    withOperation = function() error("must not start while a transaction exists") end
}
environment.ModelusAutoTidy = { isEnabled = function() return true end }
auto.ticks = 11
auto.pending = { player = player, donor = donor, target = target, phase = "transferring" }
local heldPending = auto.pending
local scannedBefore = #transferred
local stateNames = { "collecting", "running", "ready", "restoring", "aborted" }
for _, state in ipairs(stateNames) do
    activeTransaction.state = state
    local readsBefore = inventoryReads
    auto.onPlayerUpdate(player)
    expect(auto.ticks == 11 and auto.pending == heldPending and #transferred == scannedBefore
            and #queued == 1 and inventoryReads == readsBefore,
        "transaction state " .. state .. " blocks pending update, inventory scan and queue insertion")
    expect(not auto.queuePair(player, donor, target) and auto.pending == heldPending
            and inventoryReads == readsBefore,
        "direct pair request yields during transaction state " .. state)
end
environment.ModelusAutoTidyRuntime.transactions[player] = nil
auto.pending = nil
queueBusy = false
local managedTransaction = { player = player, state = "collecting" }
local managedCalls = 0
environment.ModelusAutoTidyRuntime.withOperation = function(_, kind, subject, openingRecipe, callback,
        callbackPlayer, callbackDonor, callbackTarget, runtime)
    managedCalls = managedCalls + 1
    expect(kind == "consolidation" and subject == target and openingRecipe == nil,
        "managed operation has the consolidation kind, exact target, and no opening recipe")
    runtime.context = managedTransaction
    runtime.transactions[player] = managedTransaction
    local result = callback(callbackPlayer, callbackDonor, callbackTarget, runtime)
    runtime.context = nil
    return result
end
for _, invalidContext in ipairs({ "missing", "wrong-player", "unregistered" }) do
    environment.ModelusAutoTidyRuntime.withOperation = function(_, _, _, _, callback,
            callbackPlayer, callbackDonor, callbackTarget, runtime)
        if invalidContext == "wrong-player" then
            runtime.context = { player = {} }
            runtime.transactions[player] = runtime.context
        elseif invalidContext == "unregistered" then
            runtime.context = { player = player }
            runtime.transactions[player] = {}
        else
            runtime.context = nil
            runtime.transactions[player] = nil
        end
        return callback(callbackPlayer, callbackDonor, callbackTarget, runtime)
    end
    local pendingBefore, transfersBefore, actionsBefore = auto.pending, #transferred, #queued
    expect(not auto.queuePair(player, donor, target) and auto.pending == pendingBefore
            and #transferred == transfersBefore and #queued == actionsBefore,
        "managed callback with " .. invalidContext .. " context has no preparation or action side effects")
end
local bypassReasons = { "queue-busy", "asleep", "dead", "snapshot-unavailable" }
for _, reason in ipairs(bypassReasons) do
    environment.ModelusAutoTidyRuntime.context = nil
    environment.ModelusAutoTidyRuntime.transactions[player] = nil
    environment.ModelusAutoTidyRuntime.withOperation = function(_, _, _, _, callback,
            callbackPlayer, callbackDonor, callbackTarget, runtime)
        if reason == "queue-busy" then queueBusy = true end
        if reason == "asleep" then player.isAsleep = function() return true end end
        if reason == "dead" then player.isDead = function() return true end end
        if reason == "snapshot-unavailable" then
            runtime.context = nil
            runtime.transactions[player] = nil
        end
        if reason == "snapshot-unavailable" then
            return callback(callbackPlayer, callbackDonor, callbackTarget, runtime)
        end
        return false
    end
    local pendingBefore, transfersBefore, actionsBefore = auto.pending, #transferred, #queued
    expect(not auto.queuePair(player, donor, target) and auto.pending == pendingBefore
            and #transferred == transfersBefore and #queued == actionsBefore,
        "managed operation bypass for " .. reason .. " does not fall back to unmanaged work")
    queueBusy = false
    player.isAsleep = function() return false end
    player.isDead = function() return false end
end
environment.ModelusAutoTidyRuntime.context = nil
environment.ModelusAutoTidyRuntime.transactions[player] = nil
environment.ModelusAutoTidyRuntime.withOperation = function(_, kind, subject, openingRecipe, callback,
        callbackPlayer, callbackDonor, callbackTarget, runtime)
    managedCalls = managedCalls + 1
    expect(kind == "consolidation" and subject == target and openingRecipe == nil,
        "managed operation has the consolidation kind, exact target, and no opening recipe")
    runtime.context = managedTransaction
    runtime.transactions[player] = managedTransaction
    local result = callback(callbackPlayer, callbackDonor, callbackTarget, runtime)
    runtime.context = nil
    return result
end
expect(auto.queuePair(player, donor, target), "enabled Tidy submits managed pair")
expect(managedCalls == 1 and auto.pending and auto.pending.phase == "consolidating"
        and #queued == 2, "managed pair eagerly submits one consolidation action")
expect(not auto.queuePair(player, donor, target), "managed pending prevents duplicate submission")
environment.ModelusAutoTidyRuntime.transactions[player] = nil
auto.pending = nil
queueBusy = false
queued = {}
environment.ISTimedActionQueue.add = function() return nil end
environment.ModelusAutoTidyRuntime.withOperation = function(_, _, _, _, callback,
        callbackPlayer, callbackDonor, callbackTarget, runtime)
    runtime.context = managedTransaction
    runtime.transactions[player] = managedTransaction
    local result = callback(callbackPlayer, callbackDonor, callbackTarget, runtime)
    runtime.context = nil
    return result
end
local transfersBeforeRejectedAdd = #transferred
expect(auto.queuePair(player, donor, target) and auto.pending == nil and #queued == 0,
    "native final-action add rejection clears only this managed pair while preserving submitted-request return semantics")
expect(#transferred == transfersBeforeRejectedAdd,
    "rejected final action does not fabricate transfer completion or mutate unrelated transfer history")
environment.ISTimedActionQueue.add = function(action)
    queued[#queued + 1] = action
    queueBusy = true
    return true
end
environment.ModelusAutoTidyRuntime.context = nil
environment.ModelusAutoTidyRuntime.transactions[player] = nil

auto.pending = nil
local function returnPairToBag()
    for _, selected in ipairs({ donor, target }) do
        for index = #mainInventory.items, 1, -1 do
            if mainInventory.items[index] == selected then
                table.remove(mainInventory.items, index)
            end
        end
        local found = false
        for _, held in ipairs(bagInventory.items) do
            if held == selected then found = true end
        end
        if not found then bagInventory.items[#bagInventory.items + 1] = selected end
    end
end
for _, mode in ipairs({ "absent", "uninstalled", "disabled" }) do
    returnPairToBag()
    queueBusy = true
    local callsBefore, transfersBefore, actionsBefore = managedCalls, #transferred, #queued
    if mode == "absent" then
        environment.ModelusAutoTidyRuntime = nil
        environment.ModelusAutoTidy = { isEnabled = function() return true end }
    elseif mode == "uninstalled" then
        environment.ModelusAutoTidyRuntime = {
            installed = false, transactions = {},
            withOperation = function() error("uninstalled Runtime must not be called") end,
        }
        environment.ModelusAutoTidy = { isEnabled = function() return true end }
    else
        environment.ModelusAutoTidyRuntime = {
            installed = true, transactions = {},
            withOperation = function() error("disabled Tidy must not be called") end,
        }
        environment.ModelusAutoTidy = { isEnabled = function() return false end }
    end
    expect(auto.queuePair(player, donor, target) and auto.pending
            and auto.pending.phase == "transferring" and #transferred == transfersBefore + 2
            and #queued == actionsBefore and managedCalls == callsBefore,
        mode .. " integration preserves legacy transfer-first/deferred consolidation scheduling")
    auto.pending = nil
    queueBusy = false
end
environment.ModelusAutoTidyRuntime = nil

auto.suspended = false
auto.pending = nil
queueBusy = false
mainInventory = { getItems = function() error("deliberate traversal failure") end }
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
expect(auto.suspended and auto.pending == nil,
    "Auto Consolidate suspends and clears pending state after traversal failure")
expect(#diagnosticLines == 1
    and diagnosticLines[1]:find("[Modelus] auto-consolidate suspended after error:", 1, true) == 1,
    "Auto Consolidate emits its real failure line through Diagnostics")
auto.suspended = false
auto.pending = { player = player, donor = donor, target = target, phase = "transferring" }
player.getInventory = function() error("deliberate pending update failure") end
auto.onPlayerUpdate(player)
expect(auto.suspended and auto.pending == nil,
    "Auto Consolidate clears an existing pending operation after a caught update failure")

return assertions
