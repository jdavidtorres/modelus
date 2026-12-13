local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function loadDiagnostics(env)
    local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua"))
    setfenv(chunk, env)
    return chunk()
end

local events = {}
local traceOutput = {}
events.OnPlayerUpdate = { Add = function(callback) events.OnPlayerUpdate.callback = callback end }
events.OnGameStart = { Add = function(callback) events.OnGameStart.callback = callback end }

local function list(values)
    return {
        size = function() return #values end,
        get = function(_, index) return values[index + 1] end,
        getItemByIndex = function(_, index) return values[index + 1] end
    }
end

local function derive(parent)
    local class = {}
    class.__index = class
    setmetatable(class, { __index = parent })
    return class
end

local inventory = { items = {} }
function inventory:getItems() return list(self.items) end
function inventory:contains(item)
    for index = 1, #self.items do if self.items[index] == item then return true end end
    return false
end
function inventory:addItem(item)
    self.items[#self.items + 1] = item
    item.container = self
end
function inventory:Remove(item)
    for index = 1, #self.items do
        if self.items[index] == item then
            table.remove(self.items, index)
            item.container = nil
            return
        end
    end
end

local queue = { queue = {} }
local queueBusy = false
local startedActions = setmetatable({}, { __mode = "k" })
local queueAddCount = 0
local function removeQueued(action)
    for index = 1, #queue.queue do
        if queue.queue[index] == action then
            table.remove(queue.queue, index)
            break
        end
    end
    queueBusy = #queue.queue > 0
end
local startQueueHead

local patchStates = setmetatable({}, { __mode = "k" })
local function makePatch(state)
    local patch = {}
    patchStates[patch] = state
    function patch:getFabricType() return patchStates[self].fabricType end
    function patch:getScratchDefense() return patchStates[self].scratch end
    function patch:getBiteDefense() return patchStates[self].bite end
    return setmetatable(patch, { __index = function(_, key)
        if key == "hasHole" or key == "conditionGain" or key == "neckProtectionModifier" then
            error("unexposed game field must not be read: " .. key)
        end
    end })
end

local TimedAction = {}
TimedAction.__index = TimedAction
function TimedAction:derive() return derive(self) end
function TimedAction:new(character)
    return setmetatable({ character = character, maxTime = 10 }, self)
end
function TimedAction:isValidStart() return true end
function TimedAction:isValid() return true end
function TimedAction:start()
    self.started = true
    startedActions[self] = true
end
function TimedAction:complete() return true end
function TimedAction:stop() removeQueued(self) end
function TimedAction:perform()
    removeQueued(self)
    if startQueueHead then startQueueHead() end
end
function TimedAction:forceCancel() removeQueued(self) end
function TimedAction:forceStop()
    self.forceStopped = true
    if self.stop then self:stop() end
end

local ISRemovePatch = derive(TimedAction)
function ISRemovePatch:new(player, clothing, part, needle)
    return setmetatable({ character = player, clothing = clothing, part = part, needle = needle }, self)
end
function ISRemovePatch:isValid()
    return inventory:contains(self.clothing) and inventory:contains(self.needle)
        and self.clothing:getPatchType(self.part) ~= nil
end
function ISRemovePatch:start() self.started = true end
function ISRemovePatch:complete()
    local patch = self.clothing:getPatchType(self.part)
    local state = patchStates[patch]
    self.clothing.patch = nil
    if state.hasHole then
        self.clothing.hole = true
        self.clothing.condition = self.clothing.condition - state.conditionGain
    end
    return true
end
function ISRemovePatch:stop() TimedAction.stop(self) end
function ISRemovePatch:perform() TimedAction.perform(self) end

local ISRepairClothing = derive(TimedAction)
function ISRepairClothing:new(player, clothing, part, fabric, thread, needle)
    return setmetatable({ character = player, clothing = clothing, part = part,
        fabric = fabric, thread = thread, needle = needle }, self)
end
function ISRepairClothing:isValid()
    return inventory:contains(self.clothing) and inventory:contains(self.fabric)
        and inventory:contains(self.thread) and inventory:contains(self.needle)
        and self.clothing:getPatchType(self.part) == nil
end
function ISRepairClothing:start() self.started = true end
function ISRepairClothing:complete()
    if self.clothing:canFullyRestore(self.character, self.part, self.fabric) then
        self.clothing.hole = false
        self.clothing.condition = math.min(self.clothing.conditionMax,
            self.clothing.condition + self.clothing.conditionLossPerHole)
    else
        local isHole = self.clothing.hole
        self.clothing.hole = false
        self.clothing.patch = makePatch({ hasHole = isHole, scratch = self.fabric.scratch,
            bite = self.fabric.bite, fabricType = self.fabric.fabricType,
            conditionGain = isHole and self.clothing.conditionLossPerHole or 0 })
        if isHole then
            self.clothing.condition = math.min(self.clothing.conditionMax,
                self.clothing.condition + self.clothing.conditionLossPerHole)
        end
    end
    inventory:Remove(self.fabric)
    self.thread.uses = self.thread.uses - 1
    return true
end
function ISRepairClothing:stop() TimedAction.stop(self) end
function ISRepairClothing:perform() TimedAction.perform(self) end

local bagInventory = { items = {} }
setmetatable(bagInventory, { __index = inventory })
local bag = { inventory = bagInventory }
function bag:getInventory() return self.inventory end
function bag:getFullType() return "Base.TestBag" end
function bag:getType() return "TestBag" end
function bag:hasTag() return false end

local function makeItem(fullType, itemType, options)
    options = options or {}
    local item = { fullType = fullType, itemType = itemType or fullType:match("[^%.]+$"),
        fabricType = options.fabricType, scratch = options.scratch or 0, bite = options.bite or 0,
        uses = options.uses or 0, condition = 10, tags = options.tags or {} }
    function item:getFullType() return self.fullType end
    function item:getType() return self.itemType end
    function item:getFabricType() return self.fabricType end
    function item:getCurrentUses() return self.uses end
    function item:hasTag(tag) return self.tags[tag] == true end
    function item:getID() return self end
    function item:getContainer() return self.container end
    return item
end

local function makeClothing(options)
    options = options or {}
    local part = { toString = function() return "Torso_Upper" end }
    local clothing = makeItem("Base.TestJacket", "TestJacket", { fabricType = options.fabricType or "Cotton" })
    clothing.condition = options.condition or 50
    clothing.conditionMax = 100
    clothing.conditionLossPerHole = options.conditionLossPerHole or 10
    clothing.hole = options.hole == true
    clothing.patch = options.patch and makePatch(options.patch) or nil
    clothing.parts = { part }
    function clothing:getCoveredParts() return list(self.parts) end
    function clothing:getVisual()
        return { getHole = function() return self.hole and 1 or 0 end }
    end
    function clothing:getPatchType() return self.patch end
    function clothing:getFabricType() return self.fabricType end
    function clothing:getDefForPart(_, isBite)
        if self.hole then return 0 end
        local base = isBite and 4 or 8
        if self.patch then
            local state = patchStates[self.patch]
            if state.hasHole then return isBite and state.bite or state.scratch end
            return base + (isBite and state.bite or state.scratch)
        end
        return base
    end
    function clothing:getCondition() return self.condition end
    function clothing:getCondLossPerHole() return self.conditionLossPerHole end
    function clothing:canFullyRestore(_, _, fabric)
        return self.hole and self.tailoring >= 8 and fabric.fabricType == self.fabricType
    end
    clothing.tailoring = options.tailoring or 0
    return clothing, part
end

local player = {}
function player:getPlayerNum() return 0 end
function player:isDead() return false end
function player:isAsleep() return false end
function player:isGhostMode() return false end
function player:isPlayerMoving() return false end
function player:pressedMovement() return false end
function player:getVariableBoolean(name) return name == "SitOnFurnitureStarted" end
function player:getCurrentActionContextStateName() return "sitonfurniture" end
function player:isSitOnGround() return false end
function player:isSittingOnFurniture() return true end
function player:isMoving() return false end
function player:isAttacking() return false end
function player:isStrafing() return false end
function player:isAiming() return false end
function player:getVehicle() return nil end
function player:isDraggingCorpse() return false end
function player:getInventory() return inventory end
function player:getPrimaryHandItem() return self.primary end
function player:getSecondaryHandItem() return self.secondary end
function player:getWornItems() return list(self.worn or {}) end
function player:getPerkLevel() return self.tailoring or 0 end
function player:getCharacterActions()
    return { isEmpty=function() return #queue.queue == 0 end,
        size=function() return #queue.queue end, get=function(_, index) return queue.queue[index + 1] end }
end

local function getTimedQueue() return queue end
local function addAction(action)
    queueAddCount = queueAddCount + 1
    queue.queue[#queue.queue + 1] = action
    queueBusy = true
end
startQueueHead = function()
    local nextAction = queue.queue[1]
    if not nextAction or startedActions[nextAction] then return end
    if nextAction.isValidStart and not nextAction:isValidStart() then
        if nextAction.forceCancel then nextAction:forceCancel() end
        for _, queuedAction in ipairs(queue.queue) do
            if queuedAction ~= nextAction and queuedAction.forceCancel then queuedAction:forceCancel() end
        end
        queue.queue = {}
        queueBusy = false
        return
    end
    if nextAction.start then nextAction:start() end
    if nextAction.isValid and not nextAction:isValid() then
        if nextAction.forceCancel then nextAction:forceCancel() end
        queue.queue = {}
        queueBusy = false
    end
end
local addAfterCalls = 0
local environment
environment = {
    isClient = function() return false end,
    isServer = function() return false end,
    getSpecificPlayer = function() return player end,
    Events = events,
    ISRemovePatch = ISRemovePatch,
    ISRepairClothing = ISRepairClothing,
    ISTimedActionQueue = {
        queues = { [player] = queue },
        add = addAction,
        addAfter = function(previous, action)
            addAfterCalls = addAfterCalls + 1
            environment.addAfterCalls = addAfterCalls
            for index = 1, #queue.queue do
                if queue.queue[index] == previous then
                    table.insert(queue.queue, index + 1, action)
                    return queue, action
                end
            end
            return nil
        end,
        hasAction = function(action)
            for index = 1, #queue.queue do if queue.queue[index] == action then return true end end
            return false
        end,
        getTimedActionQueue = getTimedQueue,
        isPlayerDoingAction = function() return queueBusy end
    },
    ISInventoryPaneContextMenu = {
        transferIfNeeded = function(_, item)
            local source = item.container
            if source then source:Remove(item) end
            inventory:addItem(item)
            local transfer = setmetatable({ character = player, item = item }, derive(TimedAction))
            addAction(transfer)
        end
    },
    luautils = {
        haveToBeTransfered = function(_, item) return item.container ~= inventory end
    },
    Clothing = {
        getScratchDefenseFromItem = function(_, fabric) return fabric.scratch end,
        getBiteDefenseFromItem = function(_, fabric) return fabric.bite end
    },
    ItemTag = { THREAD = "thread", SEWING_NEEDLE = "needle" },
    instanceof = function(item, className)
        if className == "InventoryContainer" then return item == bag end
        if className == "Clothing" then return item and item.fullType == "Base.TestJacket" end
        if className == "DrainableComboItem" then return item and item.isDrainable == true end
        return false
    end,
    logs = {},
    otherFeature = { state = "unchanged" },
    print = function(message)
        traceOutput[#traceOutput + 1] = message
        if not message:find("[AutoTidyTrace]", 1, true) then
            environment.logs[#environment.logs + 1] = message
        end
    end,
    require = function(name)
        if name == "modelus-core/Diagnostics" then
            if not environment.ModelusCoreDiagnostics then
                environment.ModelusCoreDiagnostics = loadDiagnostics(environment)
            end
            return environment.ModelusCoreDiagnostics
        end
        if name == "auto-tidy/AutoTidyDiagnostics" then
            if not environment.ModelusAutoTidyDiagnostics then
                local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua"))
                setfenv(chunk, environment)
                environment.ModelusAutoTidyDiagnostics = chunk()
            end
            return environment.ModelusAutoTidyDiagnostics
        end
        if name == "auto-tailoring/TailoringPolicy" then
            local policyEnvironment = { math = math, type = type, ModelusTailoringPolicy = {} }
            setmetatable(policyEnvironment, { __index = _G })
            local policyChunk = assert(loadfile("mods/modelus/common/media/lua/shared/auto-tailoring/TailoringPolicy.lua"))
            setfenv(policyChunk, policyEnvironment)
            local policy = policyChunk()
            environment.ModelusTailoringPolicy = policy
            return policy
        end
        if name == "auto-tidy/AutoTidyRuntime" then
            if environment.failTidyRuntimeRequire then error("optional runtime unavailable") end
            return environment.tidyRuntime
        end
        return nil
    end,
    table = table,
    math = math,
    pcall = pcall,
    tostring = tostring,
    assert = assert
}
setmetatable(environment, { __index = _G })
environment.tidyRuntime = { installed = false, transactions = {},
    withOperation = function(_, _, _, _, callback, ...)
        environment.tidyRuntime.calls = (environment.tidyRuntime.calls or 0) + 1
        return callback(...)
    end }

local auto
local function reset()
    for index = #traceOutput, 1, -1 do traceOutput[index] = nil end
    inventory.items = { bag }
    bagInventory.items = {}
    queue.queue = {}
    startedActions = setmetatable({}, { __mode = "k" })
    queueAddCount = 0
    queueBusy = false
    addAfterCalls = 0
    environment.addAfterCalls = 0
    player.worn = {}
    player.primary, player.secondary = nil, nil
    player.tailoring = 0
    auto.pending = nil
    auto.suspended = false
    auto.ticks = 0
end

local function fabric(fullType, fabricType, scratch, bite)
    return makeItem(fullType, fullType:match("[^%.]+$"), { fabricType = fabricType, scratch = scratch, bite = bite })
end

local function thread(uses, itemType)
    local fullType = "Base." .. (itemType or "Thread")
    local value = makeItem(fullType, itemType or "Thread", { uses = uses, tags = { thread = true } })
    value.isDrainable = true
    function value:UseAndSync() self.uses = self.uses - 1 end
    return value
end

local function runQueue()
    local guard = 0
    while #queue.queue > 0 do
        guard = guard + 1
        assert(guard < 30, "timed-action queue did not drain")
        local action = queue.queue[1]
        if action.isValidStart then assert(action:isValidStart(), "queued action start validation failed") end
        if action.start and not startedActions[action] then action:start() end
        if action.isValid then assert(action:isValid(), "running action validation failed") end
        if action.perform then action:perform() else removeQueued(action) end
        if action.complete then assert(action:complete() ~= false, "action completion validation failed") end
    end
end

local moduleChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua"))
setfenv(moduleChunk, environment)
auto = moduleChunk()
expect(auto ~= nil, "tailoring loads with an uninstalled optional Tidy runtime")
local retainedRepairAction
local otherFeatureSentinel = environment.otherFeature

local reserveMaterials = {
    materials = { ["Base.RippedSheets"] = {
        fabric("Base.RippedSheets", "Cotton", 5, 0),
        fabric("Base.RippedSheets", "Cotton", 5, 0)
    } },
    threads = { thread(1), thread(1) },
    needles = { makeItem("Base.Needle_Bone", "Needle_Bone", { tags = { needle = true } }) }
}
local splitReservation = auto.reserveResources(reserveMaterials, "Base.RippedSheets", 2)
expect(splitReservation and splitReservation.materials[1] ~= splitReservation.materials[2],
    "two-strip reservations use distinct fabric objects")
expect(splitReservation.threads[1] ~= splitReservation.threads[2],
    "two thread uses may be reserved across partially used spools")

reset()
local worn, part = makeClothing({ hole = true })
local outerLayer = makeClothing({ hole = true })
local reserve = makeClothing({ hole = true })
local nestedReserve = makeClothing({ hole = true })
local primaryHeld = makeClothing({ hole = true })
local secondaryHeld = makeClothing({ hole = true })
player.worn = { worn, outerLayer }
player.primary, player.secondary = primaryHeld, secondaryHeld
inventory:addItem(worn)
inventory:addItem(outerLayer)
inventory:addItem(reserve)
inventory:addItem(primaryHeld)
inventory:addItem(secondaryHeld)
bagInventory:addItem(nestedReserve)
local leather = fabric("Base.LeatherStrips", "Leather", 20, 10)
local sewingThread = thread(2, "FishingLine")
local needle = makeItem("Base.Needle_Bone", "Needle_Bone", { tags = { needle = true } })
bagInventory.addItem = inventory.addItem
bagInventory.Remove = inventory.Remove
bagInventory:addItem(leather)
bagInventory:addItem(sewingThread)
bagInventory:addItem(needle)
local targets = auto.collectTargets(player)
local restWork = environment.require("modelus-core/RestWork")
expect(restWork.canStart(player), "tailoring fixture models a seated, idle local player")
expect(#targets == 2 and targets[1].clothing == worn and targets[2].clothing == outerLayer,
    "all worn layers are targeted while root, nested, and hand-held reserves are excluded")
local resources = auto.collectResources(player)
local candidates = auto.buildCandidates(player, targets, resources)
expect(#candidates == 2 and candidates[1].fabric == leather, "clean carried material becomes candidates for worn layers")
expect(environment.ModelusTailoringPolicy.chooseNext(candidates) ~= nil,
    "tailoring policy selects a candidate from the eligible fixture")
for _, item in ipairs({ leather, sewingThread, needle }) do
    bagInventory:Remove(item)
    inventory:addItem(item)
end
local selectedDuringPoll
local chooseNext = environment.ModelusTailoringPolicy.chooseNext
environment.ModelusTailoringPolicy.chooseNext = function(values)
    selectedDuringPoll = chooseNext(values)
    return selectedDuringPoll
end
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
expect(selectedDuringPoll ~= nil, "automatic polling invokes the loaded tailoring policy")
expect(auto.pending ~= nil, "eligible worn hole queues a job")
retainedRepairAction = auto.pending.repairAction
runQueue()
expect(worn.hole == false and worn.patch ~= nil, "native repair action patches the worn hole")
expect(reserve.hole == true and reserve.patch == nil, "unworn reserve clothing remains untouched")
expect(nestedReserve.hole and primaryHeld.hole and secondaryHeld.hole
        and nestedReserve.patch == nil and primaryHeld.patch == nil and secondaryHeld.patch == nil,
    "nested and hand-held same-type reserves remain unmodified")
expect(sewingThread.uses == 1 and leather.container == nil, "one patch consumes one strip and one thread use")
expect(auto.pending == nil and not auto.suspended, "completed repair clears pending state")
player.worn = { reserve }
inventory:addItem(fabric("Base.LeatherStrips", "Leather", 20, 10))
inventory:addItem(thread(1))
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
runQueue()
expect(reserve.patch ~= nil and reserve.hole == false,
    "exact reserve object becomes eligible after it enters the worn registry")

reset()
local staleTarget = makeClothing({ hole = true })
player.worn = { staleTarget }
inventory:addItem(staleTarget)
local staleFabric = fabric("Base.RippedSheets", "Cotton", 5, 0)
local staleThread = thread(1)
local staleNeedle = makeItem("Base.Needle_Bone", "Needle_Bone", { tags = { needle = true } })
bagInventory:addItem(staleFabric)
bagInventory:addItem(staleThread)
bagInventory:addItem(staleNeedle)
local buildCandidates = auto.buildCandidates
auto.buildCandidates = function(...)
    local result = buildCandidates(...)
    player.worn = {}
    return result
end
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
auto.buildCandidates = buildCandidates
expect(auto.pending == nil and #queue.queue == 0,
    "target unequipped after candidate selection is rejected before pending or action creation")
expect(staleTarget.hole and staleTarget.patch == nil and staleFabric.container == bagInventory
        and staleThread.uses == 1,
    "stale target rejection makes no garment or material changes")

local function queueOneAutomaticJob(clothing, materialType)
    player.worn = { clothing }
    inventory:addItem(clothing)
    inventory:addItem(fabric("Base.RippedSheets", materialType or "Cotton", 5, 0))
    inventory:addItem(fabric("Base.RippedSheets", materialType or "Cotton", 5, 0))
    inventory:addItem(thread(3))
    inventory:addItem(makeItem("Base.Needle_Bone", "Needle_Bone", { tags = { needle = true } }))
    auto.ticks = auto.POLL_INTERVAL - 1
    auto.onPlayerUpdate(player)
    local pending = auto.pending
    local action = pending and (pending.removeAction or pending.repairAction)
    while queue.queue[1] and not queue.queue[1].modelusJob do
        queue.queue[1]:perform()
    end
    return pending, action
end

reset()
local lostBeforeStart = makeClothing({ hole = true })
local startPending, startAction = queueOneAutomaticJob(lostBeforeStart)
expect(startAction ~= nil, "automatic action is retained for lost-before-start check")
local sameTypeReplacement = makeClothing({ hole = true })
player.worn = { sameTypeReplacement }
inventory:addItem(sameTypeReplacement)
expect(not startAction:isValidStart(), "lost-worn automatic action fails start validation")
startAction:start()
expect(startAction.forceStopped and auto.pending == nil and lostBeforeStart.hole
        and lostBeforeStart.patch == nil and sameTypeReplacement.patch == nil,
    "same-type replacement does not validate the stale target; lost-before-start forceStops without parent effects")

reset()
local lostBeforeComplete = makeClothing({ hole = true })
local completePending, completeAction = queueOneAutomaticJob(lostBeforeComplete)
completeAction:start()
player.worn = {}
local beforeLostCompleteUses = completeAction.thread.uses
local replacementPending = { job = { target = { clothing = sameTypeReplacement } } }
auto.pending = replacementPending
expect(completeAction:complete() == false and auto.pending == replacementPending
        and lostBeforeComplete.hole and lostBeforeComplete.patch == nil
        and completeAction.fabric.container == inventory
        and completeAction.thread.uses == beforeLostCompleteUses,
    "lost-before-complete repair skips parent effects and clears only its matching pending job")

for _, invalidation in ipairs({ "depleted-thread", "moved-fabric", "changed-patch" }) do
    reset()
    local invalidatedClothing = makeClothing({ hole = true })
    local invalidatedPending, invalidatedAction = queueOneAutomaticJob(invalidatedClothing)
    invalidatedAction:start()
    local invalidatedFabric, invalidatedThread = invalidatedAction.fabric, invalidatedAction.thread
    local initialUses = invalidatedThread.uses
    local initialFabricContainer = invalidatedFabric:getContainer()
    local replacementPatch
    if invalidation == "depleted-thread" then
        invalidatedThread.uses = 0
    elseif invalidation == "moved-fabric" then
        local movedContainer = setmetatable({ items = {} }, { __index = inventory })
        inventory:Remove(invalidatedFabric)
        movedContainer:addItem(invalidatedFabric)
    else
        replacementPatch = makePatch({ hasHole=false, scratch=2, bite=1,
            fabricType="Cotton", conditionGain=0 })
        invalidatedClothing.patch = replacementPatch
    end
    expect(invalidatedAction:complete() == false
            and invalidatedClothing.hole == true
            and invalidatedThread.uses == (invalidation == "depleted-thread" and 0 or initialUses)
            and (invalidation == "moved-fabric"
                and invalidatedFabric:getContainer() ~= initialFabricContainer
                or invalidation ~= "moved-fabric" and invalidatedFabric:getContainer() == initialFabricContainer)
            and (invalidation ~= "changed-patch" or invalidatedClothing.patch == replacementPatch)
            and auto.pending == nil and invalidatedPending ~= nil,
        invalidation .. " at authoritative completion prevents native repair effects and dependent continuation")
end

reset()
local lostRemoval = makeClothing({ hole = false, patch = {
    hasHole = false, scratch = 1, bite = 0, fabricType = "Cotton", conditionGain = 0
}, condition = 50 })
player.worn = { lostRemoval }
inventory:addItem(lostRemoval)
bagInventory:addItem(fabric("Base.RippedSheets", "Cotton", 5, 0))
bagInventory:addItem(fabric("Base.RippedSheets", "Cotton", 5, 0))
bagInventory:addItem(thread(3))
bagInventory:addItem(makeItem("Base.Needle_Bone", "Needle_Bone", { tags = { needle = true } }))
expect(#auto.buildCandidates(player, auto.collectTargets(player), auto.collectResources(player)) == 1,
    "lost-removal fixture has an otherwise valid patch-upgrade candidate")
reset()
lostRemoval = makeClothing({ hole = false, patch = {
    hasHole = false, scratch = 1, bite = 0, fabricType = "Cotton", conditionGain = 0
}, condition = 50 })
local removalPending, removalAction = queueOneAutomaticJob(lostRemoval)
expect(removalAction == removalPending.removeAction,
    "patch-upgrade job queues native removal before repair")
removalAction:start()
player.worn = {}
local patchBeforeRejectedRemoval = lostRemoval.patch
expect(removalAction:complete() == false and lostRemoval.patch == patchBeforeRejectedRemoval
        and auto.pending == nil,
    "lost-before-complete removal skips parent removal effects and releases matching pending")

reset()
local lostBeforeFallback = makeClothing({ hole = false, patch = {
    hasHole = false, scratch = 1, bite = 0, fabricType = "Cotton", conditionGain = 0
}, condition = 50 })
player.worn = { lostBeforeFallback }
inventory:addItem(lostBeforeFallback)
local primaryFabric = fabric("Base.RippedSheets", "Cotton", 5, 0)
local secondFabric = fabric("Base.RippedSheets", "Cotton", 5, 0)
local primaryThread = thread(2)
local secondThread = thread(2)
local fallbackNeedle = makeItem("Base.Needle_Bone", "Needle_Bone", { tags = { needle = true } })
for _, item in ipairs({ primaryFabric, secondFabric, primaryThread, secondThread, fallbackNeedle }) do
    inventory:addItem(item)
end
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
local fallbackPending = auto.pending
while queue.queue[1] and not queue.queue[1].modelusJob do queue.queue[1]:perform() end
local removeForFallback = queue.queue[1]
removeForFallback:start()
removeQueued(removeForFallback)
expect(removeForFallback:complete() ~= false, "upgrade removal completes while target is worn")
removeForFallback:perform()
local primaryRepair = queue.queue[1]
expect(primaryRepair and primaryRepair.modelusJob and not primaryRepair.modelusFallback,
    "upgrade removal advances to its primary repair action")
local addAfterBeforeLostFallback = environment.addAfterCalls or 0
player.worn = {}
primaryRepair:perform()
primaryRepair:complete()
expect((environment.addAfterCalls or 0) == addAfterBeforeLostFallback
        and fallbackPending.fallbackAction == nil and auto.pending == nil,
    "target unequipped before fallback perform creates no addAfter or fallback action")

reset()
local weakPatch, weakPart = makeClothing({ hole = false, patch = {
    hasHole = false, scratch = 1, bite = 0, fabricType = "Cotton", conditionGain = 0
}, tailoring = 0 })
player.worn = { weakPatch }
inventory:addItem(weakPatch)
inventory:addItem(fabric("Base.LeatherStrips", "Leather", 20, 10))
local weakThread = thread(2)
local weakNeedle = makeItem("Base.Needle", "Needle")
inventory:addItem(weakThread)
inventory:addItem(weakNeedle)
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
while queue.queue[1] and not queue.queue[1].modelusJob do
    local preparation = queue.queue[1]
    if preparation.start and not startedActions[preparation] then preparation:start() end
    if preparation.perform then preparation:perform() else removeQueued(preparation) end
    if preparation.complete then assert(preparation:complete() ~= false) end
end
local weakRemoval = queue.queue[1]
local initialWeakPatch = weakPatch.patch
expect(weakRemoval == auto.pending.removeAction and queue.queue[2] == nil,
    "strictly better-material weak-patch job queues removal without an eager dependent repair")
if weakRemoval.start and not startedActions[weakRemoval] then weakRemoval:start() end
weakRemoval:perform()
expect(queue.queue[1] == nil and weakPatch.patch == initialWeakPatch and auto.pending ~= nil,
    "native removal perform sees no repair to invalidate and leaves patch effects pending")
local weakAddsBeforeComplete = queueAddCount
expect(weakRemoval:complete() ~= false and weakPatch.patch == nil
        and queue.queue[1] == auto.pending.repairAction
        and queueAddCount == weakAddsBeforeComplete + 1,
    "removal complete removes the weak patch and submits exactly one valid repair")
local weakRepair = queue.queue[1]
local weakRepairPatchBefore = weakPatch.patch
local weakFabric = weakRepair.fabric
local weakUsesBefore = weakThread.uses
weakRepair:perform()
expect(weakPatch.patch == weakRepairPatchBefore and weakFabric:getContainer() == inventory
        and weakThread.uses == weakUsesBefore and auto.pending ~= nil,
    "repair perform alone has no native completion effect and retains pending state")
expect(weakRepair:complete() ~= false and weakPatch.patch ~= nil
        and weakPatch.patch:getScratchDefense() == 20 and weakThread.uses == weakUsesBefore - 1
        and weakFabric:getContainer() == nil,
    "repair complete applies the better patch and consumes only its fabric and one thread use")
local weakCompleteAdds, weakCompleteUses, weakCompletePatch = queueAddCount, weakThread.uses, weakPatch.patch
expect(weakRepair:complete() ~= false and queueAddCount == weakCompleteAdds
        and weakThread.uses == weakCompleteUses and weakPatch.patch == weakCompletePatch,
    "repeated repair complete does not repeat native effects or submit another stage")
runtime = nil

reset()
local upgradePatch = { hasHole = true, scratch = 2, bite = 1, fabricType = "Cotton", conditionGain = 2 }
local upgradeClothing, upgradePart = makeClothing({ fabricType = "Cotton", patch = upgradePatch,
    condition = 50, conditionLossPerHole = 10, tailoring = 8 })
player.worn = { upgradeClothing }
inventory:addItem(upgradeClothing)
local cottonOne = fabric("Base.RippedSheets", "Cotton", 5, 2)
local cottonTwo = fabric("Base.RippedSheets", "Cotton", 5, 2)
local upgradeThread = thread(2)
local upgradeNeedle = makeItem("Base.Needle", "Needle")
inventory:addItem(cottonOne)
inventory:addItem(cottonTwo)
inventory:addItem(upgradeThread)
inventory:addItem(upgradeNeedle)
targets = auto.collectTargets(player)
resources = auto.collectResources(player)
candidates = auto.buildCandidates(player, targets, resources)
expect(#candidates == 1 and candidates[1].secondFabric ~= nil
        and candidates[1].secondFabric ~= candidates[1].fabric,
    "matching-material patch upgrade reserves two distinct strips")
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
runQueue()
expect(upgradeClothing.patch ~= nil and not upgradeClothing.hole,
    "restoring patch upgrade queues the reserved follow-up padding")
expect(upgradeThread.uses == 0 and cottonOne.container == nil and cottonTwo.container == nil,
    "restoration upgrade consumes two strips and two thread uses")
expect(upgradeClothing.patch:getScratchDefense() == 5 and upgradeClothing.patch:getBiteDefense() == 2,
    "conditional second application creates the reserved padding patch")
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
expect(#queue.queue == 0 and auto.pending == nil,
    "a completed upgrade cannot immediately queue an equivalent replacement")
local unavailableEnvironment = {}
for key, value in pairs(environment) do unavailableEnvironment[key] = value end
unavailableEnvironment.ModelusAutoTailoring = {}
setmetatable(unavailableEnvironment, { __index = _G })
local availableRequire = environment.require
unavailableEnvironment.require = function(name)
    if name == "auto-tidy/AutoTidyRuntime" then error("optional runtime unavailable") end
    return availableRequire(name)
end
local unavailableChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua"))
setfenv(unavailableChunk, unavailableEnvironment)
local standaloneAuto = unavailableChunk()
expect(standaloneAuto ~= nil,
    "standalone tailoring loads when optional Tidy runtime require fails")

reset()
local standaloneUnworn = makeClothing({ hole = true })
local standaloneFabric = fabric("Base.RippedSheets", "Cotton", 5, 0)
local standaloneThread = thread(1)
local standaloneNeedle = makeItem("Base.Needle_Bone", "Needle_Bone", { tags = { needle = true } })
local standaloneWorn = makeClothing({ hole = true })
player.worn = { standaloneWorn }
inventory:addItem(standaloneUnworn)
inventory:addItem(standaloneWorn)
inventory:addItem(standaloneFabric)
inventory:addItem(standaloneThread)
inventory:addItem(standaloneNeedle)
standaloneAuto.pending, standaloneAuto.suspended = nil, false
standaloneAuto.ticks = standaloneAuto.POLL_INTERVAL - 1
standaloneAuto.onPlayerUpdate(player)
expect(standaloneAuto.pending ~= nil and #queue.queue > 0
        and standaloneUnworn.hole and standaloneUnworn.patch == nil,
    "optional Tidy absence preserves automatic repair eligibility only for the exact currently worn garment")
runQueue()
expect(not standaloneWorn.hole and standaloneWorn.patch ~= nil
        and standaloneUnworn.hole and standaloneUnworn.patch == nil,
    "standalone automatic repair mutates the worn garment but leaves the carried same-type reserve untouched")

reset()
local nearBroken, brokenPart = makeClothing({ patch = {
    hasHole = true, scratch = 1, bite = 1, fabricType = "Cotton", conditionGain = 2
}, condition = 10, conditionLossPerHole = 10 })
player.worn = { nearBroken }
inventory:addItem(nearBroken)
inventory:addItem(fabric("Base.LeatherStrips", "Leather", 20, 10))
inventory:addItem(thread(2))
inventory:addItem(makeItem("Base.Needle", "Needle"))
targets = auto.collectTargets(player)
resources = auto.collectResources(player)
expect(#auto.buildCandidates(player, targets, resources) == 0,
    "patch removal is refused when condition equals the hole-loss bound")
nearBroken.condition = 11
expect(#auto.buildCandidates(player, targets, resources) == 1,
    "patch removal is allowed above the hole-loss bound")

reset()
local guardedClothing = makeClothing({ hole = true })
player.worn = { guardedClothing }
inventory:addItem(guardedClothing)
inventory:addItem(fabric("Base.LeatherStrips", "Leather", 20, 10))
inventory:addItem(thread(2))
inventory:addItem(makeItem("Base.Needle", "Needle"))
environment.tidyRuntime.installed = true
environment.tidyRuntime.transactions[player] = { state = "restoring" }
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
expect(#queue.queue == 0 and auto.pending == nil,
    "active Auto Tidy transaction prevents a new automated tailoring job")
environment.tidyRuntime.transactions[player] = nil
auto.ticks = auto.POLL_INTERVAL - 1
local callsBeforeTidyOperation = environment.tidyRuntime.calls or 0
auto.onPlayerUpdate(player)
expect(auto.pending ~= nil and (environment.tidyRuntime.calls or 0) == callsBeforeTidyOperation + 1,
    "installed Auto Tidy encloses the complete automated job dispatch")
runQueue()
environment.tidyRuntime.installed = false

reset()
local unpatched, cleanPart = makeClothing({ hole = false })
player.worn = { unpatched }
inventory:addItem(unpatched)
bagInventory:addItem(fabric("Base.DenimStripsDirty", "Denim", 50, 50))
targets = auto.collectTargets(player)
resources = auto.collectResources(player)
expect(#resources.materials["Base.DenimStrips"] == 0,
    "dirty material variants are excluded by exact full type")
expect(#auto.buildCandidates(player, targets, resources) == 0,
    "no sewing candidate exists without clean fabric, thread and needle")

reset()
local holedPadding, paddingPart = makeClothing({ hole = true, patch = {
    hasHole = false, scratch = 2, bite = 1, fabricType = "Cotton", conditionGain = 0
}, condition = 50 })
player.worn = { holedPadding }
inventory:addItem(holedPadding)
local patchFabric = fabric("Base.LeatherStrips", "Leather", 20, 10)
inventory:addItem(patchFabric)
inventory:addItem(thread(1))
inventory:addItem(makeItem("Base.Needle", "Needle"))
targets = auto.collectTargets(player)
resources = auto.collectResources(player)
candidates = auto.buildCandidates(player, targets, resources)
expect(#candidates == 1 and candidates[1].after.scratch == 20,
    "a new visible hole over an old patch is evaluated from zero effective defense")
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
runQueue()
expect(not holedPadding.hole and holedPadding.patch ~= nil,
    "a new hole over an old patch is removed and patched using vanilla actions")

reset()
local cancelClothing = makeClothing({ hole = true })
player.worn = { cancelClothing }
inventory:addItem(cancelClothing)
inventory:addItem(fabric("Base.LeatherStrips", "Leather", 20, 10))
inventory:addItem(thread(1))
inventory:addItem(makeItem("Base.Needle", "Needle"))
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
expect(auto.pending ~= nil and #queue.queue == 1 and queue.queue[1] == auto.pending.repairAction,
    "repair action queues for cancellation")
for index = #queue.queue, 1, -1 do
    local action = queue.queue[index]
    if action.forceCancel then action:forceCancel() end
end
queue.queue = {}
queueBusy = false
expect(auto.pending == nil, "cancelling queued work clears the pending guard")

local function assertUpdateFailure(marker, printFailure)
    auto.onGameStart()
    auto.pending = { sentinel = marker }
    local previousGetPlayerNum = player.getPlayerNum
    player.getPlayerNum = function() error(marker, 0) end
    local before = #environment.logs
    local previousPrint = environment.print
    if printFailure then
        environment.print = function() error("sink failure") end
    end
    local ok = pcall(auto.onPlayerUpdate, player)
    auto.onPlayerUpdate(player)
    player.getPlayerNum = previousGetPlayerNum
    environment.print = previousPrint
    expect(ok and auto.suspended and auto.pending == nil
        and environment.otherFeature == otherFeatureSentinel
        and otherFeatureSentinel.state == "unchanged",
        "update exception suspends and clears pending despite diagnostic failure")
    if printFailure then
        expect(#environment.logs == before, "throwing print sink does not escape or append a diagnostic")
    else
        expect(#environment.logs == before + 1
            and environment.logs[#environment.logs] == "[Modelus][AutoTailoring] [ERROR] "
                .. (type(marker) == "string" and marker or "<unprintable>"),
            "update failure logs one feature-attributed error")
        expect(#environment.logs == before + 1, "suspension reports only once")
    end
end

assertUpdateFailure("unique update failure")
assertUpdateFailure(setmetatable({}, {__tostring = function() error("unprintable") end}))
expect(environment.logs[#environment.logs] == "[Modelus][AutoTailoring] [ERROR] <unprintable>",
    "unprintable update error uses logger fallback")
assertUpdateFailure("throwing sink failure", true)

expect(retainedRepairAction ~= nil, "successful repair fixture retained a derived action")
auto.onGameStart()
auto.pending = retainedRepairAction.modelusPending
local originalRepairStop = ISRepairClothing.stop
ISRepairClothing.stop = function() error("unique action stop failure", 0) end
local beforeActionFailure = #environment.logs
local actionOk, actionResult = pcall(function() return retainedRepairAction:stop() end)
ISRepairClothing.stop = originalRepairStop
expect(actionOk and actionResult == nil and auto.suspended and auto.pending == nil,
    "derived repair stop contains native error, preserves nil fallback, and clears pending")
expect(environment.otherFeature == otherFeatureSentinel
    and otherFeatureSentinel.state == "unchanged",
    "derived action failure does not alter unrelated feature sentinel")
expect(#environment.logs == beforeActionFailure + 1
    and environment.logs[#environment.logs] == "[Modelus][AutoTailoring] [ERROR] unique action stop failure",
    "derived action failure is feature-attributed")
 auto.onGameStart()

reset()
auto.suspended, auto.pending = false, nil
local originalGetWornItems = player.getWornItems
player.getWornItems = function()
    return { size = function() error("raw worn-list traversal failure", 0) end }
end
auto.ticks = auto.POLL_INTERVAL - 1
local beforeTraversalFailure = #environment.logs
local traversalOk = pcall(auto.onPlayerUpdate, player)
player.getWornItems = originalGetWornItems
expect(player.getWornItems == originalGetWornItems,
    "Auto Tailoring fixture restores the original worn-list getter after failure injection")
expect(traversalOk and auto.suspended and auto.pending == nil,
    "raw Auto Tailoring worn-list failure suspends and clears pending inside update boundary")
expect(#environment.logs == beforeTraversalFailure + 1
    and environment.logs[#environment.logs]:find("[Modelus][AutoTailoring] [ERROR] raw worn-list traversal failure", 1, true) == 1,
    "raw Auto Tailoring traversal failure is logged through Diagnostics")

do
local realCollectTargets, realCollectResources, realBuildCandidates =
    auto.collectTargets, auto.collectResources, auto.buildCandidates
environment.Perks = { Tailoring = "Tailoring" }
player.getPerkLevel = function(_, perk)
    assert(perk == environment.Perks.Tailoring, "diagnostics use Perks.Tailoring")
    return 7
end

reset()
local diagnosticClothing, diagnosticPart = makeClothing({ hole=true })
diagnosticClothing.id = 74001
diagnosticClothing.getID = function(self) return self.id end
player.worn = { diagnosticClothing }
inventory:addItem(diagnosticClothing)
for _, entry in ipairs({
    { "Base.RippedSheets", "Cotton" }, { "Base.RippedSheets", "Cotton" },
    { "Base.DenimStrips", "Denim" },
    { "Base.LeatherStrips", "Leather" }, { "Base.LeatherStrips", "Leather" },
    { "Base.LeatherStrips", "Leather" },
}) do
    inventory:addItem(fabric(entry[1], entry[2], 5, 1))
end
inventory:addItem(thread(10))
inventory:addItem(makeItem("Base.Needle", "Needle"))
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
local pollLine, selectedLine, queuedLine
for _, line in ipairs(traceOutput) do
    if line:find("event=tailoring.poll", 1, true) then pollLine = line end
    if line:find("event=tailoring.job", 1, true) and line:find("phase=selected", 1, true) then selectedLine = line end
    if line:find("event=tailoring.job", 1, true) and line:find("phase=queued", 1, true) then queuedLine = line end
end
expect(pollLine and pollLine:find("materials=6", 1, true)
        and pollLine:find("cotton=2", 1, true) and pollLine:find("denim=1", 1, true)
        and pollLine:find("leather=3", 1, true),
    "real poll reports material array totals rather than the parent dictionary length")
expect(selectedLine and queuedLine
        and selectedLine:match("job=([%w_]+)") == queuedLine:match("job=([%w_]+)")
        and selectedLine:find("partIndex=1", 1, true)
        and queuedLine:find("partIndex=1", 1, true)
        and selectedLine:find("itemId=", 1, true) and queuedLine:find("itemId=", 1, true),
    "selected and queued rendered records correlate one job, garment identity and covered-list index")
runQueue()
local stateAfterRepair, resourceAfterRepair = false, false
for _, line in ipairs(traceOutput) do
    if line:find("event=tailoring.state", 1, true)
            and line:find("phase=after-repair", 1, true)
            and line:find("partIndex=1", 1, true) then stateAfterRepair = true end
    if line:find("event=tailoring.resource", 1, true)
            and line:find("phase=after-repair", 1, true)
            and line:find("role=fabric", 1, true) then resourceAfterRepair = true end
end
expect(stateAfterRepair and resourceAfterRepair
        and diagnosticClothing.patch ~= nil and diagnosticClothing.hole == false,
    "completion trace observes post-repair garment and resource state")

reset()
auto.collectTargets = function() return {} end
auto.collectResources = function()
    return { materials={
        ["Base.RippedSheets"]={}, ["Base.DenimStrips"]={}, ["Base.LeatherStrips"]={}
    } }
end
auto.buildCandidates = function() return {} end
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
local emptyMaterials = false
for _, line in ipairs(traceOutput) do
    if line:find("event=tailoring.poll", 1, true) and line:find("materials=0", 1, true)
            and line:find("cotton=0", 1, true) then emptyMaterials = true end
end
expect(emptyMaterials, "empty but available material arrays report zero counts")
auto.collectResources = function() return nil end
auto.ticks = auto.POLL_INTERVAL - 1
auto.onPlayerUpdate(player)
local unavailableMaterials = false
for _, line in ipairs(traceOutput) do
    if line:find("event=tailoring.poll", 1, true)
            and line:find("materials=unknown", 1, true) then unavailableMaterials = true end
end
expect(unavailableMaterials and not auto.suspended,
    "unavailable material diagnostic input reports unknown without suspending gameplay")

local function configureParts(clothing, parts, states)
    clothing.parts = parts
    function clothing:getCoveredParts() return list(self.parts) end
    function clothing:getVisual()
        return { getHole=function(_, part) return states[part].hole and 1 or 0 end }
    end
    function clothing:getPatchType(part) return states[part].patch end
    function clothing:getDefForPart(part, isBite)
        return states[part][isBite and "bite" or "scratch"]
    end
    function clothing:canFullyRestore() return false end
    return states
end
local function addSewingResources()
    inventory:addItem(fabric("Base.RippedSheets", "Cotton", 5, 1))
    inventory:addItem(fabric("Base.RippedSheets", "Cotton", 5, 1))
    inventory:addItem(thread(8))
    inventory:addItem(makeItem("Base.Needle", "Needle"))
end
local function strongPatch()
    return {
        getFabricType=function() return "Cotton" end,
        getScratchDefense=function() return 50 end,
        getBiteDefense=function() return 50 end,
    }
end
local function pollRealPipeline()
    auto.collectTargets, auto.collectResources, auto.buildCandidates =
        realCollectTargets, realCollectResources, realBuildCandidates
    auto.ticks = auto.POLL_INTERVAL - 1
    auto.onPlayerUpdate(player)
end
local function retireDiagnosticSelection()
    queue.queue = {}
    queueBusy = false
    auto.pending = nil
end
local function selectedRecord(itemId, partIndex, from)
    for index = from or 1, #traceOutput do
        local line = traceOutput[index]
        if line:find("event=tailoring.job", 1, true)
                and line:find("phase=selected", 1, true)
                and line:find("itemId=" .. tostring(itemId), 1, true)
                and line:find("partIndex=" .. tostring(partIndex), 1, true) then
            return line, line:match("job=([%w_]+)")
        end
    end
end

reset()
auto.collectTargets, auto.collectResources, auto.buildCandidates =
    realCollectTargets, realCollectResources, realBuildCandidates
local multiGarment = makeClothing()
multiGarment.id = 74101
multiGarment.getID = function(self) return self.id end
local upperPart, lowerPart = { toString=function() return "Upper" end },
    { toString=function() return "Lower" end }
local multiStates = configureParts(multiGarment, { upperPart, lowerPart }, {
    [upperPart]={ hole=true, patch=nil, scratch=0, bite=0 },
    [lowerPart]={ hole=true, patch=nil, scratch=0, bite=0 },
})
player.worn = { multiGarment }
inventory:addItem(multiGarment)
addSewingResources()
for index=1,520 do environment.ModelusAutoTidyDiagnostics.emit("budget.fill", { index=index }) end
pollRealPipeline()
local pollReopened, firstPart, firstJob = false, selectedRecord(74101, 1)
for _, line in ipairs(traceOutput) do
    if line:find("event=tailoring.poll", 1, true) then pollReopened = true end
end
expect(pollReopened and firstPart and firstJob,
    "a real AutoTailoring poll reopens an exhausted standalone trace budget and emits its selection")
local actualPerkObserved = false
for _, line in ipairs(traceOutput) do
    if line:find("event=tailoring.state", 1, true)
            and line:find("phase=selected", 1, true)
            and line:find("itemId=74101", 1, true)
            and line:find("tailoring=7", 1, true) then actualPerkObserved = true end
end
expect(actualPerkObserved,
    "state diagnostics read the fixture's real Perks.Tailoring key and player perk level")
retireDiagnosticSelection()
multiStates[upperPart].hole, multiStates[upperPart].scratch, multiStates[upperPart].bite,
    multiStates[upperPart].patch = false, 20, 20, strongPatch()
pollRealPipeline()
local secondPart, secondJob = selectedRecord(74101, 2)
expect(secondPart and secondJob and secondJob ~= firstJob,
    "real target/resource/candidate pipeline selects the other covered part with a new job identity")
retireDiagnosticSelection()
local repeatStart = #traceOutput + 1
pollRealPipeline()
local repeatPart, repeatJob = selectedRecord(74101, 2, repeatStart)
expect(repeatPart and repeatJob and repeatJob ~= secondJob,
    "repeated unchanged garment/part selection preserves its key but receives a distinct job identity")
retireDiagnosticSelection()

reset()
auto.collectTargets, auto.collectResources, auto.buildCandidates =
    realCollectTargets, realCollectResources, realBuildCandidates
local sameTypeFirst = makeClothing()
local sameTypeSecond = makeClothing()
sameTypeFirst.id, sameTypeSecond.id = 74201, 74202
for _, garment in ipairs({ sameTypeFirst, sameTypeSecond }) do
    garment.getID = function(self) return self.id end
end
local firstPart, secondPart = { toString=function() return "First" end },
    { toString=function() return "Second" end }
local firstState = configureParts(sameTypeFirst, { firstPart }, {
    [firstPart]={ hole=true, patch=nil, scratch=0, bite=0 },
})
local secondState = configureParts(sameTypeSecond, { secondPart }, {
    [secondPart]={ hole=true, patch=nil, scratch=0, bite=0 },
})
player.worn = { sameTypeFirst, sameTypeSecond }
inventory:addItem(sameTypeFirst)
inventory:addItem(sameTypeSecond)
addSewingResources()
pollRealPipeline()
local firstGarmentRecord, firstGarmentJob = selectedRecord(74201, 1)
retireDiagnosticSelection()
firstState[firstPart].hole, firstState[firstPart].scratch, firstState[firstPart].bite,
    firstState[firstPart].patch = false, 20, 20, strongPatch()
pollRealPipeline()
local secondGarmentRecord, secondGarmentJob = selectedRecord(74202, 1)
expect(firstGarmentRecord and secondGarmentRecord and firstGarmentJob ~= secondGarmentJob
        and secondGarmentRecord:find("type=Base.TestJacket", 1, true),
    "same-fullType garments remain distinct by native itemId through real candidate selection")
retireDiagnosticSelection()
local unchangedStart = #traceOutput + 1
pollRealPipeline()
local unchangedRecord, unchangedJob = selectedRecord(74202, 1, unchangedStart)
expect(unchangedRecord and unchangedJob ~= secondGarmentJob
        and unchangedRecord:find("itemId=74202", 1, true),
    "same garment and part on a repeated poll keep itemId/partIndex but get a new job identity")
retireDiagnosticSelection()

local function runGetterParity(throwing, enabled)
    reset()
    environment.ModelusAutoTidyDiagnostics.enabled = enabled
    auto.collectTargets, auto.collectResources, auto.buildCandidates =
        realCollectTargets, realCollectResources, realBuildCandidates
    local clothing = makeClothing({ hole=true })
    clothing.id = 74301
    clothing.getID = function(self) return self.id end
    if throwing then
        clothing.getCondition = function() error("diagnostic condition getter failed") end
    end
    local resourceThread = thread(1)
    player.worn = { clothing }
    inventory:addItem(clothing)
    inventory:addItem(fabric("Base.RippedSheets", "Cotton", 5, 1))
    inventory:addItem(resourceThread)
    inventory:addItem(makeItem("Base.Needle", "Needle"))
    local callsBefore = queueAddCount
    pollRealPipeline()
    local unknown = false
    for _, line in ipairs(traceOutput) do
        if line:find("event=tailoring.state", 1, true)
                and line:find("itemId=74301", 1, true)
                and line:find("condition=unknown", 1, true) then unknown = true end
    end
    runQueue()
    return { unknown=unknown, actionAdds=queueAddCount-callsBefore,
        hole=clothing.hole, patched=clothing.patch ~= nil, threadUses=resourceThread.uses,
        suspended=auto.suspended, pending=auto.pending }
end
local normalGetter = runGetterParity(false, true)
local throwingGetter = runGetterParity(true, true)
local disabledTrace = runGetterParity(false, false)
environment.ModelusAutoTidyDiagnostics.enabled = true
expect(throwingGetter.unknown
        and normalGetter.actionAdds == throwingGetter.actionAdds
        and normalGetter.actionAdds == disabledTrace.actionAdds
        and normalGetter.hole == throwingGetter.hole and normalGetter.hole == disabledTrace.hole
        and normalGetter.patched == throwingGetter.patched and normalGetter.patched == disabledTrace.patched
        and normalGetter.threadUses == throwingGetter.threadUses
        and normalGetter.threadUses == disabledTrace.threadUses
        and not throwingGetter.suspended and not disabledTrace.suspended
        and throwingGetter.pending == nil and disabledTrace.pending == nil,
    "throwing and disabled diagnostics preserve native actions, garment effects, material use and retirement")

auto.collectTargets, auto.collectResources, auto.buildCandidates =
    realCollectTargets, realCollectResources, realBuildCandidates
end

return assertions
