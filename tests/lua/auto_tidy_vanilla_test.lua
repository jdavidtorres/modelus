local sourceRoot = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not sourceRoot or sourceRoot == "" then
    print("SKIP Auto Tidy native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end

local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function read(path)
    local file = assert(io.open(sourceRoot .. "/" .. path, "r"), "missing vanilla source: " .. path)
    local text = file:read("*a")
    file:close()
    return text
end

local queueSource = read("client/TimedActions/ISTimedActionQueue.lua")
local menuSource = read("client/ISUI/ISInventoryPaneContextMenu.lua")
local handcraftSource = read("shared/Entity/TimedActions/ISHandcraftAction.lua")
local dropSource = read("shared/TimedActions/ISDropWorldItemAction.lua")
for _, name in ipairs({ "onEjectMagazine", "onInsertMagazine", "onRackGun", "onLoadBulletsIntoFirearm",
        "onUnloadBulletsFromFirearm", "onLoadBulletsInMagazine", "onUnloadBulletsFromMagazine",
        "onDrinkFluid", "onDrinkForThirst", "eatItem", "onRemoveUpgradeWeapon", "onUpgradeWeapon" }) do
    expect(menuSource:find("ISInventoryPaneContextMenu%." .. name .. "%s*=%s*function") ~= nil,
        "installed native matrix entrypoint exists: " .. name)
end
expect(queueSource:find("action:begin%(%s*%)") ~= nil, "native queue begins the first action synchronously")
expect(queueSource:find("return queue,action") ~= nil, "native addAfter returns both queue and action")
expect(handcraftSource:find("getCreatedOutputItems%(") ~= nil
    and handcraftSource:find("getAllConsumedItems%(%s*%)") ~= nil
    and handcraftSource:find("Actions%.addOrDropItem%(") ~= nil,
    "native handcraft action exposes and applies exact created and consumed instances")
expect(dropSource:find("AddWorldInventoryItem%(") ~= nil and dropSource:find("worldItem:getWorldItem%(%s*%)") ~= nil,
    "native floor action obtains the world object through the returned inventory item")

local class = {}
function class:derive()
    local derived = {}
    derived.__index = derived
    return setmetatable(derived, { __index = self })
end
local states = {}
for _, name in ipairs({ "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState", "ClimbState",
        "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState" }) do
    states[name] = { instance = function() return {} end }
end
local event = { Add = function() end }
local tableLib = setmetatable({ wipe = function(value) for key in pairs(value) do value[key] = nil end end }, { __index = table })
local environment = {
    require = function() end, ISBaseObject = class, Events = { OnTick = event }, table = tableLib,
    setmetatable = setmetatable, pairs = pairs, ipairs = ipairs, type = type, tonumber = tonumber,
    select = select, math = math, table_unpack = table.unpack or unpack,
    instanceof = function() return false end,
    DebugType = { Action = { warn = function() end } },
    HaloTextHelper = { addBadText = function() end }, getText = function() return "" end,
}
for name, value in pairs(states) do environment[name] = value end
local nativeChunk = assert(loadfile(sourceRoot .. "/client/TimedActions/ISTimedActionQueue.lua"))
setfenv(nativeChunk, environment)
nativeChunk()
local nativeQueue = environment.ISTimedActionQueue
local character = { isAsleep = function() return false end, isFarming = function() return false end }
local starts = 0
local function makeAction()
    return { character = character, begin = function(self) starts = starts + 1; self.started = true end,
        isStarted = function(self) return self.started end, forceCancel = function() end,
        isValidStart = function() return true end }
end
local first, second = makeAction(), makeAction()
local actualQueue = nativeQueue.add(first)
expect(actualQueue ~= nil and starts == 1, "actual native add starts its first action immediately")
local addQueue, added = nativeQueue.addAfter(first, second)
expect(addQueue == actualQueue and added == second, "actual native addAfter preserves both return values")
actualQueue:resetQueue()
expect(#actualQueue.queue == 0, "actual native reset empties the queue")

local baseTimedAction = setmetatable({
    perform = function() end,
}, { __index = class })
local transferEnvironment = {
    require = function() end, ISBaseTimedAction = baseTimedAction, ISInventoryPage = {},
    ISTimedActionQueue = {}, ItemPicker = { updateOverlaySprite = function() end },
    ISTransferAction = { transferItem = function(_, characterObj, item, source, destination)
        source.items[item] = nil
        destination.items[item] = true
        item.container = destination
        return item
    end },
    table = table, ipairs = ipairs, pairs = pairs, type = type, instanceof = function() return false end,
    isClient = function() return false end, isServer = function() return false end,
}
local transferChunk = assert(loadfile(sourceRoot .. "/client/TimedActions/ISInventoryTransferAction.lua"))
setfenv(transferChunk, transferEnvironment)
transferChunk()
local transferClass = transferEnvironment.ISInventoryTransferAction
local nativeSource, nativeDestination = { items = {} }, { items = {} }
local nativeItem = { container = nativeSource }
nativeItem.setJobDelta = function() end
nativeItem.isFavorite = function() return false end
nativeItem.getContainer = function(self) return self.container end
nativeSource.contains = function(self, value) return self.items[value] == true end
nativeDestination.contains = function(self, value) return self.items[value] == true end
for _, container in ipairs({ nativeSource, nativeDestination }) do
    container.setDrawDirty = function() end
    container.setHasBeenLooted = function() end
    container.getParent = function() return nil end
    container.getType = function() return "inventory" end
end
local nativeAction = setmetatable({
    character = {}, item = nativeItem, srcContainer = nativeSource, destContainer = nativeDestination,
    queueList = { { items = { nativeItem } } },
    action = { stopTimedActionAnim = function() end, setLoopedAction = function() end },
    checkQueueList = function() end, isValid = function() return true end,
    getNotFullFloorSquare = function() return nil end,
    playTransferCompleteSound = function() end, playSourceContainerCloseSound = function() end,
    playDestContainerCloseSound = function() end, stopLoopingSound = function() end,
}, { __index = transferClass })
expect(nativeAction.complete == nil, "native inventory transfer action has no complete method")
nativeAction:perform()
expect(nativeItem:getContainer() == nativeDestination and nativeDestination:contains(nativeItem),
    "actual native perform path transfers the original item without complete")

return assertions
