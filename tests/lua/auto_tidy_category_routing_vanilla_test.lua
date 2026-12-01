local sourceRoot = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not sourceRoot then
    print("SKIP Auto Tidy category native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end
assert(sourceRoot ~= "", "Auto Tidy category native-source fixture: MODELUS_VANILLA_LUA_DIR is empty")

local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local tableLib = {}
for key, value in pairs(table) do tableLib[key] = value end
function tableLib.wipe(value) for key in pairs(value) do value[key] = nil end end
local actor = { asleep=false, dragging=false, engine={} }
local environment = setmetatable({
    require=function() end, table=tableLib,
    Events={ OnTick={ Add=function() end } },
    instanceof=function(value, name)
        return value == actor and (name == "IsoGameCharacter" or name == "IsoPlayer")
    end,
    HaloTextHelper={ addBadText=function() end }, getText=function() return "moving" end,
    DebugType={ Action={ warn=function() end } }, ISInventoryPage={}, ISInventoryPaneContextMenu={},
    isClient=function() return false end, isServer=function() return false end,
    getSpecificPlayer=function() return actor end,
    round=function(value, places) local n = 10 ^ places; return math.floor(value * n + 0.5) / n end,
    getPlayerLoot=function() return {selectButtonForContainer=function() end} end,
    getTimestampMs=function() return 0 end, getTimestamp=function() return 0 end,
    CharacterTrait={ DEXTROUS=1, ALL_THUMBS=2 }, MoodleType={ UNHAPPY=1, DRUNK=2 },
    BodyPartType={ Hand_L=1, ForeArm_R=2, ToIndex=function(x) return x end, FromIndex=function(x) return x end },
    ItemContainer={ chainContainsContainingItem=function() return false end },
    ISLogSystem={ logAction=function() end }, removeItemTransaction=function() end,
    getCell=function() return {getGridSquare=function() return nil end} end,
}, { __index=_G })
for _, name in ipairs({ "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
        "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState" }) do
    environment[name] = { instance=function() return {} end }
end
local function loadNative(path)
    local chunk = assert(loadfile(sourceRoot .. "/" .. path), "Auto Tidy category native-source fixture missing " .. path)
    setfenv(chunk, environment)
    chunk()
end
loadNative("shared/ISBaseObject.lua")
loadNative("shared/TimedActions/ISBaseTimedAction.lua")
loadNative("client/TimedActions/ISTimedActionQueue.lua")
loadNative("shared/TimedActions/ISTransferAction.lua")
loadNative("client/TimedActions/ISInventoryTransferAction.lua")
local api, native = environment.ISTimedActionQueue, environment.ISInventoryTransferAction
local emitter = { playSound=function() return 1 end, isPlaying=function() return false end,
    stopSound=function() end, stopOrTriggerSound=function() end }
function actor:isAsleep() return self.asleep end
function actor:getPlayerNum() return 0 end
function actor:isLocalPlayer() return true end
function actor:isDraggingCorpse() return self.dragging end
function actor:isFarming() return false end
function actor:setIsFarming() end
function actor:setTimedActionToRetrigger() end
function actor:StartAction(action) self.engine[#self.engine + 1] = action end
function actor:getCharacterActions()
    local entries = self.engine
    return {size=function() return #entries end, isEmpty=function() return #entries == 0 end,
        get=function(_, index) return entries[index + 1] end}
end
function actor:getInventory() return self.inventory end
function actor:hasTrait() return false end
function actor:isWearingAwkwardGloves() return false end
function actor:isTimedActionInstant() return false end
function actor:isPlayerMoving() return false end
function actor:getEmitter() return emitter end
function actor:getMoodles() return {getMoodleLevel=function() return 0 end} end
function actor:getBodyDamage() return {getBodyPart=function() return {getPain=function() return 0 end} end} end
function actor:getTimedActionTimeModifier() return 1 end
function actor:getCurrentSquare() return nil end
function actor:getX() return 0 end
function actor:getY() return 0 end
function actor:getZ() return 0 end
function actor:removeAttachedItem() end
function actor:isEquipped() return false end
function actor:clearVariable() end
function actor:reportEvent() end
environment.LuaTimedActionNew = {new=function(owner)
    return { owner=owner, time=owner.maxTime, getTable=function(self) return self.owner end,
        isStarted=function() return true end, setTime=function(self, time) self.time = time end,
        stopTimedActionAnim=function() end, setLoopedAction=function() end,
        setActionAnim=function() end, forceStop=function() error("unexpected forceStop") end }
end}
local mutations = { removed={}, added={} }
local item = { container=nil, setJobDelta=function() end, setJobType=function(self, text) self.job = text end,
    getJobType=function(self) return self.job end, getName=function() return "item" end,
    getIsCraftingConsumed=function() return false end, getActualWeight=function() return 2 end,
    getWeight=function() return 2 end, getFullType=function() return "Base.Test" end,
    getType=function() return "Test" end, getID=function() return 1 end,
    isFavorite=function() return false end }
function item:getContainer() return self.container end
local function container()
    local c = {items={}}
    function c:getItems() local result = {}; for value in pairs(self.items) do result[#result + 1] = value end; return result end
    function c:contains(value) return self.items[value] == true end
    function c:isExistYet() return true end
    function c:getParent() return nil end
    function c:isRemoveItemAllowed() return true end
    function c:isItemAllowed() return true end
    function c:getType() return "inventory" end
    function c:hasRoomFor() return true end
    function c:isInside() return false end
    function c:isInCharacterInventory() return true end
    function c:isVehicleSeat() return false end
    function c:getCapacityWeight() return 5 end
    function c:getMaxWeight() return 10 end
    function c:getContainerPosition() return nil end
    function c:getEffectiveCapacity() return 10 end
    function c:getTakeSound() return nil end
    function c:getPutSound() return nil end
    function c:setDrawDirty() end
    function c:setHasBeenLooted() end
    function c:DoRemoveItem(value)
        mutations.removed[#mutations.removed + 1] = value
        assert(self.items[value]); self.items[value] = nil; value.container = nil
    end
    function c:AddItem(value)
        mutations.added[#mutations.added + 1] = value
        self.items[value] = true; value.container = self
    end
    return c
end
local source, destination = container(), container()
actor.inventory = source
local function reset()
    api.queues[actor] = nil
    actor.engine, mutations.removed, mutations.added = {}, {}, {}
    actor.asleep, actor.dragging = false, false
    source.items, destination.items = {[item]=true}, {}
    item.container = source
    destination.isExistYet = function() return true end
end
reset()
local loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
loader.install(environment, function() end)
local transfers = environment.require("modelus-core/InventoryTransfers")
local enabled = true
local function newRoute()
    return transfers.newGuardedSingle(actor, item, source, destination, function() return enabled end)
end
local function sentinel()
    return {character=actor, started=false, isValidStart=function() return true end,
        begin=function(self) self.started = true end, isStarted=function() return false end,
        forceCancel=function(self) self.cancelled = true end}
end
local function unchanged(message)
    expect(source:contains(item) and not destination:contains(item)
        and #mutations.removed == 0 and #mutations.added == 0, message)
end
for _, mode in ipairs({"ignore", "asleep", "dragging"}) do
    reset(); enabled = true
    local route = assert(newRoute())
    route.ignoreAction, actor.asleep, actor.dragging = mode == "ignore", mode == "asleep", mode == "dragging"
    expect(api.add(route) == nil and not api.hasAction(route) and #actor.engine == 0, mode .. " native admission rejection")
    unchanged(mode .. " leaves inventory unchanged")
end
reset()
local first, invalid = sentinel(), sentinel()
local checked = false
invalid.isValid = function() checked = true; return false end
api.add(first)
expect(api.add(invalid) ~= nil and not checked and not invalid.started, "queued add does not validate or start")
reset(); enabled = true
destination.isExistYet = function() return false end
expect(newRoute() == nil and api.queues[actor] == nil and #actor.engine == 0, "native false preflight does not add")
unchanged("invalid preflight leaves inventory unchanged")
reset()
local plain = native:new(actor, item, source, destination)
local route = assert(newRoute())
expect(route.maxTime == plain.maxTime and route.maxTime == 120, "guarded constructor preserves native weighted duration")
api.add(route)
route:start()
route:perform()
expect(#mutations.removed == 1 and mutations.removed[1] == item and #mutations.added == 1
    and mutations.added[1] == item and not source:contains(item) and destination:contains(item),
    "real perform transfers exact item once via native remove and add")
for _, mode in ipairs({"disabled", "vanished", "native-false", "native-throws"}) do
    reset(); enabled = true
    local guarded = assert(newRoute())
    local manual = sentinel()
    api.add(guarded); api.add(manual)
    if mode == "disabled" then enabled = false end
    if mode == "vanished" then source.items[item] = nil end
    if mode == "native-false" then destination.isExistYet = function() return false end end
    if mode == "native-throws" then destination.isExistYet = function() error("native predicate") end end
    local valid = guarded:isValid()
    if not valid then guarded:stop() end -- engine stops invalid actions
    expect(valid and guarded.action.time == 0 and #guarded.queueList == 0, mode .. " publicly valid and own work skipped")
    guarded:start(); guarded:update(); guarded:perform()
    expect(manual.started and api.queues[actor].current == manual and #api.queues[actor].queue == 1,
        mode .. " preserves and starts following action")
    expect(#mutations.removed == 0 and #mutations.added == 0, mode .. " performs no transfer")
end
for _, guardedFirst in ipairs({true, false}) do
    reset(); enabled = true
    local record = {item=item, source=source, destination=destination, eligible=function() return true end}
    local guarded = assert(transfers.newGuardedBatch(actor, record, function() end, function() return true end))
    local normal = native:new(actor, item, source, destination)
    local firstAction, secondAction = guardedFirst and guarded or normal, guardedFirst and normal or guarded
    api.add(firstAction); api.add(secondAction)
    firstAction:checkQueueList()
    expect(#api.queues[actor].queue == 2 and #firstAction.queueList == 1
        and api.queues[actor].queue[2] == secondAction, "batch and native merge blocked in both orders")
end
reset()
local function light(count)
    local value = setmetatable({container=source, count=count or 1}, {__index=item})
    function value:getWeight() return 0.1 end
    function value:getActualWeight() return 0.1 end
    function value:getCount() return self.count end
    function value:isUnwanted() return false end
    source.items[value] = true
    return value
end
local a, b, denied = light(), light(), light()
local function batchRecord(value)
    return {item=value, source=source, destination=destination, eligible=function() return not value.denied end}
end
denied.denied = true
local followers, pos = {b, denied}, 0
local batch = assert(transfers.newGuardedBatch(actor, batchRecord(a), function()
    pos = pos + 1
    if followers[pos] then return batchRecord(followers[pos]) end
end, function() return true end))
expect(#transfers.batchItems(batch) == 2, "native batch admits valid follower but not denied item")
local behind = native:new(actor, item, source, destination)
api.add(batch); api.add(behind)
batch:start(); batch:perform()
expect(destination:contains(a) and destination:contains(b) and source:contains(denied),
    "native perform moves both admitted originals and leaves denied item")
expect(api.queues[actor].queue[1] == behind, "native action behind batch remains queued")
reset()
local counted = light(100)
batch = assert(transfers.newGuardedBatch(actor, batchRecord(counted), function() end, function() return true end))
api.add(batch); batch:start(); batch:perform()
expect(destination:contains(counted) and counted.count == 100 and transfers.batchSummary(batch).units == 100,
    "native singleton preserves count and original identity")
reset()
local n1, n2 = light(), light()
local nativeFirst, nativeSecond = native:new(actor, n1, source, destination), native:new(actor, n2, source, destination)
api.add(nativeFirst); api.add(nativeSecond)
nativeFirst:checkQueueList()
expect(#api.queues[actor].queue == 1 and #nativeFirst.queueList[1].items == 2,
    "genuine native actions still merge")
reset(); enabled = true
local stopped, following = assert(newRoute()), sentinel()
api.add(stopped); api.add(following)
native.stop(stopped)
expect(#api.queues[actor].queue == 0 and api.queues[actor].current == nil and following.cancelled,
    "negative control: native stop resets queue and cancels following action")
local function read(path)
    local file = assert(io.open(sourceRoot .. "/" .. path, "r"))
    local sourceText = file:read("*a"); file:close(); return sourceText
end
local pane, menu, context = read("client/ISUI/ISInventoryPage.lua"),
    read("client/ISUI/ISInventoryPaneContextMenu.lua"), read("client/ISUI/ISContextMenu.lua")
local itemPane = read("client/ISUI/ISInventoryPane.lua")
expect(pane:find("ISInventoryPaneContextMenu.createMenu", 1, true)
    and menu:find("OnFillInventoryObjectContextMenu", 1, true), "bag menu uses native context event")
expect(itemPane:find("ISInventoryPaneContextMenu.createMenu(self.player, isInInv, contextMenuItems", 1, true)
    and menu:find("OnFillInventoryObjectContextMenu", 1, true),
    "item-row menu uses the same native context event")
expect(context:find("onMouseWheel", 1, true), "native context menu supports wheel scrolling")
environment.ItemTag = {FITS_KEY_RING="fits", LOCK="lock"}
environment.ItemType = {KEY="key"}
loadNative("server/Items/AcceptItemFunction.lua")
local inventory = environment.require("modelus-core/Inventory")
local function nativeItem(category, keyType, fits, lock)
    return {
        getCategory=function() return category end,
        isItemType=function(_, kind) return kind == "key" and keyType end,
        hasTag=function(_, tag) return (tag == "fits" and fits) or (tag == "lock" and lock) or false end,
    }
end
local nativeKey = nativeItem("Key", true, false, false)
local nativeTool = nativeItem("Tool", false, true, false)
local nativeLock = nativeItem("Key", true, false, true)
destination.isItemAllowed = function(self, value) return environment.AcceptItemFunction.KeyRing(self, value) end
expect(destination:isItemAllowed(nativeKey) and inventory.isLooseKey(nativeKey), "stock accepts eligible key")
expect(destination:isItemAllowed(nativeTool) and not inventory.isLooseKey(nativeTool),
    "stock accepts tag-only tool but default filter rejects it")
expect(destination:isItemAllowed(nativeLock) and not inventory.isLooseKey(nativeLock),
    "stock accepts Key-category lock but default filter rejects it")
local keys = read("../scripts/generated/items/key.txt")
local containers = read("../scripts/generated/items/container.txt")
local translation = read("shared/Translate/ES_MX/IG_UI.json")
for _, name in ipairs({"Key1", "Key_Blank", "KeyPadlock", "CarKey"}) do
    local block = keys:match("item%s+" .. name .. "%s*(%b{})")
    expect(block and block:find("DisplayCategory = Security", 1, true)
        and block:find("ItemType = base:key", 1, true), name .. " is a Security key")
end
for _, name in ipairs({"KeyRing", "KeyRing_CarDealer"}) do
    local block = containers:match("item%s+" .. name .. "%s*(%b{})")
    expect(block and block:find("base:keyring", 1, true)
        and block:find("AcceptItemFunction.KeyRing", 1, true), name .. " has native ring tag and acceptance")
end
expect(translation:find('"IGUI_ItemCat_Security": "Seguridad"', 1, true), "Security category localization exists")
return assertions
