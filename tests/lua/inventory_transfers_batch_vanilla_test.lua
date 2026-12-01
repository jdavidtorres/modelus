local sourceRoot = os.getenv("MODELUS_VANILLA_LUA_DIR")
if sourceRoot == nil then
    print("SKIP guarded batch native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end
assert(sourceRoot ~= "", "guarded batch fixture: MODELUS_VANILLA_LUA_DIR is empty")
local assertions = 0
local function expect(value, message) assertions = assertions + 1; assert(value, message) end
local tableLib = {}
for key, value in pairs(table) do tableLib[key] = value end
function tableLib.wipe(value) for key in pairs(value) do value[key] = nil end end
tableLib.unpack = nil
local actor = { engine = {} }
local env = setmetatable({
    require = function() end, table = tableLib, Events = { OnTick = { Add = function() end } },
    instanceof = function(value, class) return value ~= nil and value.drainable == true and class == "DrainableComboItem" end,
    isClient = function() return false end, isServer = function() return false end,
    getSpecificPlayer = function() return actor end,
    getPlayerLoot = function() return { selectButtonForContainer = function() end } end,
    getTimestampMs = function() return 0 end, getTimestamp = function() return 0 end,
    removeItemTransaction = function() end,
    round = function(value, places) local n = 10 ^ places; return math.floor(value * n + 0.5) / n end,
    CharacterTrait = { DEXTROUS = 1, ALL_THUMBS = 2 }, MoodleType = { UNHAPPY = 1, DRUNK = 2 },
    BodyPartType = { Hand_L = 1, ForeArm_R = 2, ToIndex = function(x) return x end,
        FromIndex = function(x) return x end },
    ISInventoryPage = {}, ISInventoryPaneContextMenu = {}, ItemContainer = { chainContainsContainingItem = function() return false end },
    ISLogSystem = { logAction = function() end }, DebugType = { Action = { warn = function() end } },
    HaloTextHelper = { addBadText = function() end }, getText = function() return "moving" end,
    getCell = function() return { getGridSquare = function() return nil end } end,
}, { __index = function(_, key)
    if key == "next" or key == "xpcall" then return nil end
    return _G[key]
end })
for _, name in ipairs({ "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
        "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState" }) do
    env[name] = { instance = function() return {} end }
end
local function loadNative(path)
    local chunk, err = loadfile(sourceRoot .. "/" .. path)
    assert(chunk, "guarded batch fixture missing " .. path .. ": " .. tostring(err))
    setfenv(chunk, env); chunk()
end
loadNative("shared/ISBaseObject.lua")
loadNative("shared/TimedActions/ISBaseTimedAction.lua")
loadNative("client/TimedActions/ISTimedActionQueue.lua")
loadNative("shared/TimedActions/ISTransferAction.lua")
loadNative("client/TimedActions/ISInventoryTransferAction.lua")
local native, queue = env.ISInventoryTransferAction, env.ISTimedActionQueue
assert(native and native.new and native.perform and native.transferItem and queue, "guarded batch fixture native symbols missing")
function actor:getPlayerNum() return 0 end
function actor:getInventory() return self.inventory end
function actor:hasTrait() return false end
function actor:isWearingAwkwardGloves() return false end
function actor:isTimedActionInstant() return false end
function actor:isAsleep() return false end
function actor:isDraggingCorpse() return false end
function actor:isFarming() return false end
function actor:setIsFarming() end
function actor:setTimedActionToRetrigger() end
function actor:StartAction(action) self.engine[#self.engine + 1] = action end
function actor:getCharacterActions()
    local entries = self.engine
    return { size = function() return #entries end, isEmpty = function() return #entries == 0 end,
        get = function(_, index) return entries[index + 1] end }
end
function actor:isPlayerMoving() return false end
function actor:getEmitter() return { playSound = function() return 1 end, isPlaying = function() return false end,
    stopSound = function() end, stopOrTriggerSound = function() end } end
function actor:getMoodles() return { getMoodleLevel = function() return 0 end } end
function actor:getBodyDamage() return { getBodyPart = function() return { getPain = function() return 0 end } end } end
function actor:getTimedActionTimeModifier() return 1 end
function actor:getCurrentSquare() return nil end
function actor:getX() return 0 end
function actor:getY() return 0 end
function actor:getZ() return 0 end
function actor:removeAttachedItem() end
function actor:clearVariable() end
function actor:reportEvent() end
function actor:isEquipped() return false end
env.LuaTimedActionNew = { new = function(owner)
    return { owner = owner, time = owner.maxTime, getTable = function(self) return self.owner end,
        isStarted = function() return true end, setTime = function(self, time) self.time = time end,
        stopTimedActionAnim = function() end, setLoopedAction = function() end, setActionAnim = function() end,
        setAnimVariable = function() end,
        setOverrideHandModelsObject = function() end,
        clearVariable = function() end,
        forceStop = function() error("unexpected forceStop") end }
end }
local function container(inCharacter)
    local c = { items = {}, inCharacter = inCharacter, limit = 1000 }
    function c:contains(value) return self.items[value] == true end
    function c:getItems() local list = {}; for value in pairs(self.items) do list[#list + 1] = value end; return list end
    function c:isExistYet() return true end
    function c:getParent() return nil end
    function c:getContainingItem() return nil end
    function c:isRemoveItemAllowed(value) return not value.denyRemove end
    function c:isItemAllowed(value) return not value.denyAdd end
    function c:getType() return "inventory" end
    function c:getContainerPosition() return nil end
    function c:hasRoomFor(_, value) local n = 0; for _ in pairs(self.items) do n = n + 1 end; return n < self.limit and not value.noRoom end
    function c:isInside() return false end
    function c:isInCharacterInventory() return self.inCharacter end
    function c:isVehicleSeat() return false end
    function c:getCapacityWeight() return 5 end
    function c:getMaxWeight() return 10 end
    function c:getEffectiveCapacity() return 10 end
    function c:getTakeSound() return nil end
    function c:getPutSound() return nil end
    function c:setDrawDirty() end
    function c:setHasBeenLooted() end
    function c:DoRemoveItem(value) assert(self.items[value]); self.items[value] = nil; value.container = nil end
    function c:AddItem(value) self.items[value] = true; value.container = self end
    return c
end
local function item(source)
    local value = { container = source, weight = 0.1, count = 1, fullType = "Base.Nails" }
    function value:getContainer() return self.container end
    function value:getWeight() return self.weight end
    function value:getActualWeight() return 0.1 end
    function value:getUnequippedWeight() return 0.2 end
    function value:getFullType() return self.fullType end
    function value:getType() return "Nails" end
    function value:getID() return 1 end
    function value:getCount() if self.unknownCount then error("count unavailable") end; return self.count end
    function value:getIsCraftingConsumed() return false end
    function value:isFavorite() return self.favorite == true end
    function value:isUnwanted() return self.unwanted == true end
    function value:setJobDelta() end
    function value:setJobType(text) self.job = text end
    function value:getJobType() return self.job end
    function value:getName() return "item" end
    source.items[value] = true
    return value
end
local loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
loader.install(env, function() end)
local transfers = env.require("modelus-core/InventoryTransfers")
local source, destination = container(false), container(true)
actor.inventory = destination
local items, candidates = {}, {}
for i = 1, 21 do items[i] = item(source) end
local function record(value) return { item = value, source = source, destination = destination, eligible = function() return true end } end
for i = 2, 21 do candidates[#candidates + 1] = record(items[i]) end
local index = 0
local route, accepted = assert(transfers.newGuardedBatch(actor, record(items[1]), function()
    index = index + 1; return candidates[index]
end, function() return true end))
local vanilla = native:new(actor, items[1], source, destination)
expect(#accepted == 20 and #route.queueList == 1 and #route.queueList[1].items == 20, "one native group holds 20 originals")
expect(route.maxTime == vanilla.maxTime and route.queueList[1].time == vanilla.queueList[1].time, "native seed timing unchanged")
expect(route:setOnComplete(function() end) == false and route.onCompleteFunc == nil, "batch rejects callbacks")
expect(not route:canMergeAction(vanilla) and not vanilla:canMergeAction(route), "batch type isolates both merge orders")
for i = 1, 20 do expect(transfers.batchItems(route)[i] == items[i], "original order preserved") end
queue.add(route)
expect(#queue.queues[actor].queue == 1, "one native add for the whole group")
route:start()
route:perform()
local summary = transfers.batchSummary(route)
expect(summary.objects == 20 and summary.attempted == 20 and summary.moved == 20 and summary.units == 20
    and summary.movedUnits == 20, "twenty original transfers observed")
expect(source:contains(items[21]), "twenty-first remains in source")
for i = 1, 20 do expect(destination:contains(items[i]) and transfers.batchMoved(route, items[i]), "original moved") end
local function setup(count)
    queue.queues[actor], actor.engine = nil, {}
    source, destination = container(false), container(true)
    actor.inventory = destination
    local values = {}
    for i = 1, count do values[i] = item(source) end
    return values
end
local function build(values, common)
    local i = 1
    return transfers.newGuardedBatch(actor, record(values[1]), function()
        i = i + 1
        if values[i] then return record(values[i]) end
    end, common or function() return true end)
end
local values = setup(1)
values[1].count = 100
route = assert(build(values))
queue.add(route); route:perform()
summary = transfers.batchSummary(route)
expect(summary.objects == 1 and summary.units == 100 and summary.movedUnits == 100
    and values[1].count == 100 and destination:contains(values[1]), "count-100 object remains intact")
for _, stackIndex in ipairs({1, 10}) do
    values = setup(20)
    values[stackIndex].count = 100
    vanilla = native:new(actor, values[1], source, destination)
    route, accepted = assert(build(values))
    expect(#accepted == 20 and #transfers.batchItems(route) == 20,
        "count-100 " .. (stackIndex == 1 and "anchor" or "follower") .. " joins nineteen originals")
    for i = 1, 20 do
        expect(accepted[i].item == values[i] and transfers.batchItems(route)[i] == values[i],
            "count does not alter admission order or identity")
    end
    expect(route.maxTime == vanilla.maxTime and route.queueList[1].time == vanilla.queueList[1].time,
        "count-100 member does not change native anchor duration")
    queue.add(route)
    expect(#queue.queues[actor].queue == 1, "mixed-count group uses exactly one action")
    route:perform()
    summary = transfers.batchSummary(route)
    expect(summary.objects == 20 and summary.attempted == 20 and summary.moved == 20
        and summary.units == 119 and summary.movedUnits == 119,
        "mixed-count group reports twenty original objects and 119 intact units")
    for i = 1, 20 do
        expect(destination:contains(values[i]) and not source:contains(values[i])
            and transfers.batchMoved(route, values[i]) and values[i].count == (i == stackIndex and 100 or 1),
            "each exact original moves once with its count unchanged")
    end
    expect(#destination:getItems() == 20, "mixed-count group creates no extra or cloned original")
end
values = setup(3)
values[2].count, values[3].unknownCount = 100, true
route, accepted = assert(build(values))
expect(#accepted == 3 and accepted[2].item == values[2] and accepted[3].item == values[3],
    "count-100 and unreadable-count followers are admitted in discovery order")
queue.add(route); route:perform()
summary = transfers.batchSummary(route)
expect(summary.objects == 3 and summary.moved == 3 and summary.units == "unknown"
    and summary.movedUnits == "unknown" and values[2].count == 100 and destination:contains(values[2]),
    "unreadable member count yields unknown mixed-group units without affecting movement")
values = setup(1)
values[1].unknownCount = true
route = assert(build(values))
queue.add(route); route:perform()
summary = transfers.batchSummary(route)
expect(summary.units == "unknown" and summary.movedUnits == "unknown" and summary.moved == 1,
    "unknown count does not prevent movement")
values = setup(10)
values[2].weight, values[3].weight = 0.1004, 0.1006
values[4].fullType, values[5].drainable = "Base.Other", true
values[6].favorite, values[7].unwanted = true, true
values[8].denyRemove, values[9].denyAdd, values[10].noRoom = true, true, true
route, accepted = assert(build(values))
expect(#accepted == 2 and accepted[2].item == values[2], "rounded weight and protected/native admission gates")
values = setup(1)
values[1].drainable = true
local consumed = false
route, accepted = transfers.newGuardedBatch(actor, record(values[1]), function() consumed = true end, function() return true end)
expect(route and #accepted == 1 and not consumed, "nonbulk anchor never consumes iterator")
values = setup(3)
route = assert(build(values))
destination.limit = 1
queue.add(route); route:perform()
summary = transfers.batchSummary(route)
expect(summary.attempted == 1 and summary.moved == 1 and source:contains(values[2]) and source:contains(values[3]),
    "native capacity checked independently after each move")
values = setup(3)
route = assert(build(values))
local add = destination.AddItem
function destination:AddItem(value)
    add(self, value)
    if value == values[1] then values[2].noRoom = true end
end
local foreign = item(source)
route.queueList[1].items[2] = foreign
queue.add(route); route:perform()
expect(destination:contains(values[1]) and not destination:contains(values[2]) and destination:contains(values[3])
    and not destination:contains(foreign) and not transfers.batchAttempted(route, values[2]),
    "invalid middle skipped; injected outsider ignored")
values = setup(2)
local common = true
route = assert(build(values, function() return common end))
queue.add(route)
common = false; route:update(); common = true; route:perform()
summary = transfers.batchSummary(route)
expect(summary.attempted == 0 and summary.moved == 0 and source:contains(values[1]) and source:contains(values[2]),
    "common cancellation is latched")
values = setup(2)
actor.inventory, source.inCharacter = source, true
route = assert(build(values))
vanilla = native:new(actor, values[1], source, destination)
expect(route.maxTime == vanilla.maxTime and route.queueList[1].time == vanilla.queueList[1].time,
    "inventory to partially filled carried container preserves native timing")
values = setup(2)
local differentSource, differentDestination = container(false), container(true)
local records = {
    record(values[1]), { item = values[2], source = differentSource, destination = destination, eligible = function() return true end },
    { item = values[2], source = source, destination = differentDestination, eligible = function() return true end },
    record(values[2]),
}
index = 0
route, accepted = transfers.newGuardedBatch(actor, record(values[1]), function()
    index = index + 1; return records[index]
end, function() return true end)
expect(#accepted == 2 and accepted[2].item == values[2], "duplicate and different physical route excluded")
local originalArray = transfers.batchItems(route)
originalArray[1] = values[2]
expect(transfers.batchItems(route)[1] == values[1] and transfers.batchItems({}) == nil
    and not transfers.batchMoved({}, values[1]) and not transfers.batchAttempted(route, {}),
    "batch observations are fresh and identity-bound")
values = setup(2)
route = assert(build(values))
source.items[values[1]] = nil
queue.add(route); route:start()
expect(route.item == values[2], "start chooses a valid follower when head is stale")
route:perform()
expect(destination:contains(values[2]) and not transfers.batchAttempted(route, values[1]),
    "stale head does not suppress follower")
values = setup(2)
route = assert(build(values))
queue.add(route); route:start()
source.items[values[1]] = nil
route:update(); route:perform()
expect(destination:contains(values[2]), "stale display does not stop followers during update")
values = setup(1)
route = assert(build(values))
route.onCompleteFunc = function() error("unexpected callback") end
queue.add(route); route:perform()
expect(source:contains(values[1]) and not transfers.batchAttempted(route, values[1]),
    "unexpected callback mutation cancels without callback or move")
local function sentinel()
    return { character = actor, started = false, isValidStart = function() return true end,
        begin = function(self) self.started = true end, isStarted = function() return false end,
        forceCancel = function(self) self.cancelled = true end }
end
values = setup(2)
common = true
route = assert(build(values, function() return common end))
local following = sentinel()
queue.add(route); queue.add(following)
common = false; route:update(); common = true; route:perform()
expect(following.started and queue.queues[actor].current == following and not following.cancelled,
    "latched cancellation advances normally to unrelated action")
values = setup(1)
route = assert(build(values))
queue.add(route)
native.stop(route)
expect(not transfers.batchMoved(route, values[1]) and source:contains(values[1]),
    "native cancellation does not report movement")
for _, batchFirst in ipairs({ true, false }) do
    values = setup(2)
    route = assert(build({values[1]}))
    local single = assert(transfers.newGuardedSingle(actor, values[2], source, destination, function() return true end))
    local callbacks = 0
    single:setOnComplete(function() callbacks = callbacks + 1 end)
    local firstAction, secondAction = batchFirst and route or single, batchFirst and single or route
    queue.add(firstAction); queue.add(secondAction)
    firstAction:checkQueueList()
    expect(#queue.queues[actor].queue == 2 and queue.queues[actor].queue[2] == secondAction,
        "callback singleton and batch do not absorb each other")
    firstAction:perform(); secondAction:perform()
    expect(callbacks == 1 and destination:contains(values[1]) and destination:contains(values[2]),
        "singleton callback fires once independently")
end
values = setup(3)
route = assert(build(values))
local transferItem = env.ISTransferAction.transferItem
env.ISTransferAction.transferItem = function(self, character, value, from, to, square)
    if value == values[1] then return value end
    return transferItem(self, character, value, from, to, square)
end
values[3].noRoom = true
queue.add(route); route:perform()
env.ISTransferAction.transferItem = transferItem
summary = transfers.batchSummary(route)
expect(transfers.batchAttempted(route, values[1]) and not transfers.batchMoved(route, values[1])
    and transfers.batchMoved(route, values[2]) and not transfers.batchAttempted(route, values[3])
    and summary.objects == 3 and summary.attempted == 2 and summary.moved == 1,
    "native no-op, actual move and ignored member have distinct outcomes")
values = setup(2)
route = assert(build(values))
queue.add(route)
source.items[values[1]], source.items[values[2]] = nil, nil
route:start()
expect(route.action.time == 0, "no valid display item completes with zero time")
route:perform()
expect(transfers.batchSummary(route).attempted == 0 and transfers.batchSummary(route).movedUnits == 0,
    "no valid member finalizes without attempted movement")
for _, mutation in ipairs({"weight", "drainable"}) do
    values = setup(3)
    route = assert(build(values))
    queue.add(route); route:start()
    if mutation == "weight" then values[2].weight = 0.5 else values[2].drainable = true end
    route:perform()
    expect(destination:contains(values[1]) and source:contains(values[2]) and destination:contains(values[3])
        and not transfers.batchAttempted(route, values[2]), mutation .. " rechecked after start")
    route.item = values[2]; route:transferItem(values[2])
    expect(source:contains(values[2]) and not transfers.batchAttempted(route, values[2]),
        mutation .. " remains blocked outside successful perform")
end
values = setup(2)
route = assert(build(values))
transferItem = env.ISTransferAction.transferItem
env.ISTransferAction.transferItem = function() error("injected native transfer failure") end
queue.add(route)
local ok, err = pcall(function() route:perform() end)
env.ISTransferAction.transferItem = transferItem
expect(not ok and tostring(err):find("injected native transfer failure", 1, true)
    and transfers.batchAttempted(route, values[1]) and not transfers.batchMoved(route, values[1]),
    "native exception propagates without recording moved")
route.item = values[2]; route:transferItem(values[2])
expect(source:contains(values[2]) and not transfers.batchAttempted(route, values[2]),
    "perform phase cleared after native exception")
values = setup(2)
common = true
route = assert(build(values, function() return common end))
queue.add(route); common = false; route:update(); common = true; route:perform()
route.item = values[2]; route:transferItem(values[2])
expect(source:contains(values[2]) and not transfers.batchAttempted(route, values[2]),
    "perform phase cleared after cancellation")
values = setup(3)
route = assert(build(values))
local sounds = 0
local emitter = actor.getEmitter
actor.getEmitter = function() return { playSound = function() sounds = sounds + 1 end,
    isPlaying = function() return false end, stopSound = function() end, stopOrTriggerSound = function() end } end
route.getTransferCompleteSoundName = function() return "fixture-transfer" end
values[2].noRoom = true
queue.add(route); route:perform()
actor.getEmitter = emitter
expect(sounds == 4 and transfers.batchMoved(route, values[1]) and transfers.batchMoved(route, values[3])
    and not transfers.batchAttempted(route, values[2]), "only delegated members produce native completion sound")
values = setup(2)
actor.inventory, source.inCharacter = source, true
local hasTrait = actor.hasTrait
actor.hasTrait = function(_, trait) return trait == env.CharacterTrait.DEXTROUS end
route = assert(build(values))
vanilla = native:new(actor, values[1], source, destination)
expect(route.maxTime == vanilla.maxTime and route.queueList[1].time == vanilla.queueList[1].time
    and vanilla.maxTime == 3, "non-default trait and fill preserve exact native anchor duration")
actor.hasTrait = hasTrait
print("inventory_transfers_batch_vanilla_test: " .. assertions .. " assertions")
return assertions
