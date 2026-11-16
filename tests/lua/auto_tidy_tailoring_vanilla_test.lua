local sourceRoot = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not sourceRoot or sourceRoot == "" then
    print("SKIP Auto Tidy tailoring native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end
if not setfenv then
    function setfenv(chunk, environment)
        local index = 1
        while true do
            local name = debug.getupvalue(chunk, index)
            if not name then break end
            if name == "_ENV" then debug.setupvalue(chunk, index, environment); break end
            index = index + 1
        end
        return chunk
    end
end

local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function read(path)
    local file = assert(io.open(sourceRoot .. "/" .. path, "r"),
        "missing installed native source: " .. sourceRoot .. "/" .. path)
    local value = file:read("*a")
    file:close()
    return value
end
local menuSource = read("client/ISUI/ISInventoryPaneContextMenu.lua")
local baseActionSource = read("shared/TimedActions/ISBaseTimedAction.lua")
local function extractBaseActionMethod(name)
    local marker = "function ISBaseTimedAction:" .. name .. "("
    local start = assert(baseActionSource:find(marker, 1, true),
        sourceRoot .. "/shared/TimedActions/ISBaseTimedAction.lua: missing " .. name)
    local lineStart = baseActionSource:sub(1, start):match(".*()\n")
    start = lineStart and lineStart + 1 or 1
    local nextStart = baseActionSource:find("\nfunction ISBaseTimedAction:", start + #marker, true)
    local definition = baseActionSource:sub(start, nextStart and nextStart - 1 or #baseActionSource)
    return definition:gsub("%s+$", "")
end
local function assignedFunction(name)
    local marker = "ISInventoryPaneContextMenu." .. name .. " = function"
    local start = assert(menuSource:find(marker, 1, true),
        sourceRoot .. "/client/ISUI/ISInventoryPaneContextMenu.lua: missing " .. name)
    local functionStart = menuSource:find("function", start, true)
    local depth, index = 0, functionStart
    while index <= #menuSource do
        local char, nextChar = menuSource:sub(index, index), menuSource:sub(index + 1, index + 1)
        if char == "'" or char == '"' then
            local quote = char
            index = index + 1
            while index <= #menuSource do
                local current = menuSource:sub(index, index)
                if current == "\\" then index = index + 2
                elseif current == quote then index = index + 1; break
                else index = index + 1 end
            end
        elseif char == "-" and nextChar == "-" then
            local newline = menuSource:find("\n", index + 2, true)
            index = newline and newline + 1 or #menuSource + 1
        elseif char:match("[%a_]") then
            local finish = index
            while menuSource:sub(finish, finish):match("[%w_]") do finish = finish + 1 end
            local word = menuSource:sub(index, finish - 1)
            if word == "function" or word == "if" or word == "do" or word == "repeat" then
                depth = depth + 1
            elseif word == "end" or word == "until" then
                depth = depth - 1
                if depth == 0 then return menuSource:sub(functionStart, finish - 1) end
            end
            index = finish
        else
            index = index + 1
        end
    end
    error("unterminated installed menu callback " .. name)
end
local function declaredFunction(source, marker, label)
    local start = assert(source:find(marker, 1, true), "missing installed function " .. label)
    local functionStart = source:find("function", start, true)
    local depth, index = 0, functionStart
    while index <= #source do
        local char, nextChar = source:sub(index, index), source:sub(index + 1, index + 1)
        if char == "'" or char == '"' then
            local quote = char
            index = index + 1
            while index <= #source do
                local current = source:sub(index, index)
                if current == "\\" then index = index + 2
                elseif current == quote then index = index + 1; break
                else index = index + 1 end
            end
        elseif char == "-" and nextChar == "-" then
            local newline = source:find("\n", index + 2, true)
            index = newline and newline + 1 or #source + 1
        elseif char:match("[%a_]") then
            local finish = index
            while source:sub(finish, finish):match("[%w_]") do finish = finish + 1 end
            local word = source:sub(index, finish - 1)
            if word == "function" or word == "if" or word == "do" or word == "repeat" then
                depth = depth + 1
            elseif word == "end" or word == "until" then
                depth = depth - 1
                if depth == 0 then return source:sub(functionStart, finish - 1) end
            end
            index = finish
        else
            index = index + 1
        end
    end
    error("unterminated installed function " .. label)
end

local function derive(parent)
    local class = {}
    class.__index = class
    function class:derive(name)
        local child = { Type = name }
        child.__index = child
        return setmetatable(child, { __index = self })
    end
    return setmetatable(class, { __index = parent })
end
local base = derive(nil)
function base:new(character) return setmetatable({ character = character }, self) end
function base:begin() self.started = true end
function base:isStarted() return self.started == true end
function base:isValidStart() return true end
function base:perform() end
function base:stop() end
function base:forceCancel() end
local nativeEnv = {
    require = function() end, ISBaseObject = derive(nil),
    Events = { OnTick = { Add = function() end } },
    table = setmetatable({ wipe = function(value) for key in pairs(value) do value[key] = nil end end },
        { __index = table }),
    setmetatable = setmetatable, table_unpack = table.unpack or unpack,
    instanceof = function(value, className)
        return value ~= nil and value.nativeClass == className
    end, ipairs = ipairs, pairs = pairs, type = type,
    tonumber = tonumber, tostring = tostring, select = select, math = math,
    isClient = function() return false end, isServer = function() return false end,
    CharacterTrait = { DEXTROUS = "dexterous", ALL_THUMBS = "thumbs" },
    ISBaseTimedAction = base, ISBaseAction = base,
    ISInventoryPage = {}, ItemPicker = { updateOverlaySprite = function() end },
    DebugType = { Action = { warn = function() end } },
    HaloTextHelper = { addBadText = function() end }, getText = function(key) return key end,
    getTimestampMs = function() return 1 end, removeItemTransaction = function() end,
    ISLogSystem = { logAction = function() end },
    sendRemoveItemFromContainer = function() end, addXp = function() end, syncItemFields = function() end,
    Perks = { Tailoring = "Tailoring" },
    ISGarmentUI = {
        setBodyPartForLastAction = function() end,
        setBodyPartActionForPlayer = function() end,
    },
    ISBaseTimedAction = base,
}
setmetatable(nativeEnv, { __index = _G })
for _, name in ipairs({ "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
        "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState" }) do
    nativeEnv[name] = { instance = function() return {} end }
end
local function loadNative(path, environment)
    local chunk = assert(loadfile(sourceRoot .. "/" .. path),
        "missing installed native source " .. sourceRoot .. "/" .. path)
    setfenv(chunk, environment)
    chunk()
end
loadNative("client/TimedActions/ISTimedActionQueue.lua", nativeEnv)
local nativeQueue = nativeEnv.ISTimedActionQueue
local transferEnv = setmetatable({
    require = function() end, ISBaseTimedAction = base, ISTimedActionQueue = nativeQueue,
    ISInventoryPage = nativeEnv.ISInventoryPage, ItemPicker = nativeEnv.ItemPicker,
    table = nativeEnv.table, ipairs = ipairs, pairs = pairs, type = type, tonumber = tonumber,
    instanceof = function() return false end, isClient = function() return false end,
    isServer = function() return false end,
    round = function(value, precision)
        local scale = 10 ^ (precision or 0)
        return math.floor(value * scale + 0.5) / scale
    end,
    ISTransferAction = {
        transferItem = function(_, character, item, source, destination)
            source.items[item] = nil
            destination.items[item] = true
            item.container = destination
            return item
        end,
    },
}, { __index = nativeEnv })
loadNative("client/TimedActions/ISInventoryTransferAction.lua", transferEnv)
local transferClass = transferEnv.ISInventoryTransferAction
local nativeCheckQueueList = transferClass.checkQueueList
transferClass.checkQueueList = function() end
transferClass.isValid = function(self) return self.srcContainer:contains(self.item) end
transferClass.getNotFullFloorSquare = function() return nil end
transferClass.getJobDelta = function() return 0 end
transferClass.setJobDelta = function() end
local repairEnv = setmetatable({
    require = function() end, ISBaseTimedAction = base, ISGarmentUI = nativeEnv.ISGarmentUI,
    isClient = function() return false end, isServer = function() return false end,
    sendRemoveItemFromContainer = nativeEnv.sendRemoveItemFromContainer,
    addXp = nativeEnv.addXp, syncItemFields = nativeEnv.syncItemFields,
    Perks = nativeEnv.Perks, getText = nativeEnv.getText,
}, { __index = nativeEnv })
loadNative("shared/TimedActions/ISRepairClothing.lua", repairEnv)
local repairClass = repairEnv.ISRepairClothing

local root, bags, player, queue
local operationOrder, useCount = {}, 0
local function move(item, destination)
    if item.container then item.container.items[item] = nil end
    destination.items[item] = true
    item.container = destination
end
local function container(name)
    local value = { name = name, items = {}, allowed = true, room = true }
    function value:contains(item) return self.items[item] == true end
    function value:getParent() return nil end
    function value:getContainingItem() return nil end
    function value:getType() return "inventory" end
    function value:isInCharacterInventory() return true end
    function value:isVehicleSeat() return false end
    function value:getCapacityWeight() return 1 end
    function value:getMaxWeight() return 20 end
    function value:getCapacity() return 100 end
    function value:hasRoomFor() return self.room end
    function value:isItemAllowed() return self.allowed end
    function value:isRemoveItemAllowed() return true end
    function value:isExistYet() return true end
    function value:setDrawDirty() end
    function value:setHasBeenLooted() end
    return value
end
local function inventoryList(values)
    local result = { values = values }
    function result:size() return #self.values end
    function result:get(index) return self.values[index + 1] end
    function result:contains(item)
        for _, value in ipairs(self.values) do if value == item then return true end end
        return false
    end
    return result
end
root = container("player")
local function item(name, source, uses)
        local value = { name = name, id = {}, container = nil, uses = uses or 0,
            nativeClass = "InventoryItem" }
    function value:getID() return self.id end
    function value:getContainer() return self.container end
    function value:getFullType() return self.name end
    function value:getType() return self.name end
    function value:getActualWeight() return 0.2 end
    function value:isFavorite() return false end
    function value:setJobDelta() end
    function value:getIsCraftingConsumed() return false end
    function value:getCurrentUsesFloat() return self.uses end
    function value:getCurrentUses() return self.uses end
    function value:UseAndSync()
        useCount = useCount + 1
        self.uses = self.uses - 1
        if self.finalUse and self.uses <= 0 then
            if self.container then self.container.items[self] = nil end
            self.container = nil
        end
    end
    function value:getFabricType() return "Cotton" end
        function value:getWorldItem() return nil end
        function value:isHumanCorpse() return false end
    function value:setAttachedSlot() end
    function value:setAttachedSlotType() end
    function value:setAttachedToModel() end
    if source then move(value, source) end
    return value
end
local function setup()
    root.items, bags, operationOrder, useCount = {}, {}, {}, 0
    player = {
        nativeClass = "IsoPlayer",
        getPlayerNum = function() return 0 end, isDead = function() return false end,
        isAsleep = function() return false end, isFarming = function() return false end,
        isLocalPlayer = function() return true end, isDraggingCorpse = function() return false end,
        isMoving = function() return false end, isAttacking = function() return false end,
        isStrafing = function() return false end, isAiming = function() return false end,
        isTimedActionInstant = function() return false end, getPerkLevel = function() return 0 end,
        getInventory = function() return root end, getPrimaryHandItem = function() return nil end,
        getSecondaryHandItem = function() return nil end, getVehicle = function() return nil end,
        hasTrait = function() return false end, isWearingAwkwardGloves = function() return false end,
        engineActions = {},
        getCharacterActions = function()
            return {
                isEmpty = function() return #player.engineActions == 0 end,
                contains = function(_, action)
                    for _, active in ipairs(player.engineActions) do if active == action then return true end end
                    return false
                end,
            }
        end,
        setIsFarming = function() end,
        getWornItems = function()
            return { size = function() return 0 end, getItemByIndex = function() end, getLocation = function() end }
        end,
        isEquippedClothing = function() return true end, resetModel = function() end,
    }
    root.getParent = function() return nil end
    root.isInCharacterInventory = function() return true end
    root.Remove = function(self, value) self.items[value] = nil; value.container = nil end
    root.containsID = function(self, id)
        for value in pairs(self.items) do if value:getID() == id then return true end end
        return false
    end
    root.getItemById = function(self, id)
        for value in pairs(self.items) do if value:getID() == id then return value end end
    end
    root.getItemsFromType = function(self, fullType)
        local out = {}
        for value in pairs(self.items) do if value:getType() == fullType then out[#out + 1] = value end end
        for _, bag in ipairs(bags) do
            for value in pairs(bag.items) do if value:getType() == fullType then out[#out + 1] = value end end
        end
        return inventoryList(out)
    end
    root.getItemCount = function(self, fullType) return self:getItemsFromType(fullType):size() end
    queue = nativeQueue.getTimedActionQueue(player)
    queue.queue, queue.current = {}, nil
end
setup()
transferEnv.ISInventoryPaneContextMenu = {}
transferEnv.instanceof = function() return false end
transferClass.new = (function(original)
    return function(self, characterObj, selected, source, destination, ...)
        local action = original(self, characterObj, selected, source, destination, ...)
        action.action = {
            stopTimedActionAnim = function() end, setLoopedAction = function() end,
        }
        action.playTransferCompleteSound = function() end
        action.playSourceContainerCloseSound = function() end
        action.playDestContainerCloseSound = function() end
        action.stopLoopingSound = function() end
        action.getNotFullFloorSquare = function() return nil end
        return action
    end
end)(transferClass.new)
local transferUtilEnv = setmetatable({
    require = function() end,
    ISBaseTimedAction = base,
    ISInventoryTransferAction = transferClass,
    ISGrabCorpseItem = {},
    instanceof = function(value, className)
        return value ~= nil and value.nativeClass == className
    end,
    getSpecificPlayer = function(index) return index == 0 and player or nil end,
}, { __index = nativeEnv })
loadNative("shared/TimedActions/ISInventoryTransferUtil.lua", transferUtilEnv)
local nativeTransferUtil = transferUtilEnv.ISInventoryTransferUtil
local nativeMenuEnvironment = setmetatable({
    ISInventoryPaneContextMenu = transferEnv.ISInventoryPaneContextMenu,
    ISTimedActionQueue = nativeQueue,
    ISInventoryTransferUtil = nativeTransferUtil,
    instanceof = function(value, className)
        return value ~= nil and value.nativeClass == className
    end,
    luautils = { haveToBeTransfered = function(_, selected) return selected:getContainer() ~= root end },
}, { __index = nativeEnv })
local nativeTransferDefinition = declaredFunction(menuSource,
    "function ISInventoryPaneContextMenu.transferIfNeeded(", "transferIfNeeded")
nativeTransferDefinition = nativeTransferDefinition:gsub(
    "^function ISInventoryPaneContextMenu%.transferIfNeeded", "function", 1)
assert(load("ISInventoryPaneContextMenu.transferIfNeeded = " .. nativeTransferDefinition,
    "installed-transferIfNeeded", "t", nativeMenuEnvironment))()
local tidyEnv = {
    ISTimedActionQueue = nativeQueue, ISInventoryPaneContextMenu = transferEnv.ISInventoryPaneContextMenu,
    ISInventoryPage = nativeEnv.ISInventoryPage, ItemPicker = nativeEnv.ItemPicker,
    ISBaseTimedAction = base, ISInventoryTransferAction = transferClass, ISRepairClothing = repairClass,
    ISWearClothing = { new = function() return {} end },
    ISEquipWeaponAction = { new = function() return {} end }, ISUnequipAction = { new = function() return {} end },
    ISDropWorldItemAction = { new = function() return {} end },
    ISInventoryTransferUtil = nativeTransferUtil,
    CharacterTrait = { DISORGANIZED = "Disorganized" },
    ModelusAutoTidy = { isEnabled = function() return true end },
    getSpecificPlayer = function(index) return index == 0 and player or nil end,
    getTimestampMs = nativeEnv.getTimestampMs, isClient = nativeEnv.isClient, isServer = nativeEnv.isServer,
    sendRemoveItemFromContainer = nativeEnv.sendRemoveItemFromContainer,
    addXp = nativeEnv.addXp, syncItemFields = nativeEnv.syncItemFields,
    Perks = nativeEnv.Perks, ISGarmentUI = nativeEnv.ISGarmentUI,
    getText = nativeEnv.getText, removeItemTransaction = nativeEnv.removeItemTransaction,
    ItemPicker = nativeEnv.ItemPicker, instanceof = function(value, className)
        return value ~= nil and value.nativeClass == className
    end,
    table = nativeEnv.table, type = type, pairs = pairs, ipairs = ipairs, select = select,
    pcall = pcall, math = math, tostring = tostring, error = error,
}
local traceOutput = {}
tidyEnv.print = function(line) traceOutput[#traceOutput + 1] = line end
tidyEnv.ModelusAutoTidyDiagnostics = nil
setmetatable(tidyEnv, { __index = _G })
tidyEnv.ISInventoryPaneContextMenu.getContainers = function() return inventoryList(bags) end
tidyEnv.require = function(name)
    if name:match("^TimedActions/") or name == "ISUI/ISInventoryPaneContextMenu" then return end
    if name == "modelus-core/Diagnostics" then
        if not tidyEnv.ModelusCoreDiagnostics then
            local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua"))
            setfenv(chunk, tidyEnv); tidyEnv.ModelusCoreDiagnostics = chunk()
        end
        return tidyEnv.ModelusCoreDiagnostics
    end
    if name == "auto-tidy/AutoTidyDiagnostics" then
        if not tidyEnv.ModelusAutoTidyDiagnostics then
            local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua"))
            setfenv(chunk, tidyEnv); tidyEnv.ModelusAutoTidyDiagnostics = chunk()
        end
        return tidyEnv.ModelusAutoTidyDiagnostics
    end
    if name == "auto-tidy/AutoTidyOrigins" then
        if not tidyEnv.ModelusAutoTidyOrigins then
            local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua"))
            setfenv(chunk, tidyEnv); tidyEnv.ModelusAutoTidyOrigins = chunk()
        end
        return tidyEnv.ModelusAutoTidyOrigins
    end
    if name == "auto-tidy/AutoTidyActions" then
        if not tidyEnv.ModelusAutoTidyActions then
            local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyActions.lua"))
            setfenv(chunk, tidyEnv); tidyEnv.ModelusAutoTidyActions = chunk()
        end
        return tidyEnv.ModelusAutoTidyActions
    end
    if name == "auto-tidy/AutoTidyPolicy" then
        if not tidyEnv.ModelusAutoTidyPolicy then
            local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/auto-tidy/AutoTidyPolicy.lua"))
            setfenv(chunk, tidyEnv); tidyEnv.ModelusAutoTidyPolicy = chunk()
        end
        return tidyEnv.ModelusAutoTidyPolicy
    end
    error("unexpected Modelus require " .. tostring(name))
end
local runtimeChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua"))
setfenv(runtimeChunk, tidyEnv)
local runtime = runtimeChunk()
tidyEnv.ModelusAutoTidyRuntime = runtime
expect(runtime.install(), "real Modelus Runtime installs hooks on installed native queue source")
local restorationOwnerAdds = 0
local nativeAdd = runtime.queueOriginals.add
runtime.queueOriginals.add = function(action, ...)
    restorationOwnerAdds = restorationOwnerAdds + 1
    return nativeAdd(action, ...)
end
local adaptersChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua"))
setfenv(adaptersChunk, tidyEnv)
local adapters = adaptersChunk()

local menu = tidyEnv.ISInventoryPaneContextMenu
for _, name in ipairs({ "onEjectMagazine", "onInsertMagazine", "onRackGun",
        "onLoadBulletsIntoFirearm", "onUnloadBulletsFromFirearm", "onLoadBulletsInMagazine",
        "onUnloadBulletsFromMagazine", "onDrinkFluid", "onDrinkForThirst", "eatItem",
        "onRemoveUpgradeWeapon", "onUpgradeWeapon" }) do
    menu[name] = function() end
end
menu.getContainers = function()
    return inventoryList(bags)
end
assert(load("ISInventoryPaneContextMenu.repairClothing = "
    .. assignedFunction("repairClothing"), "installed-repairClothing", "t", tidyEnv))()
assert(load("ISInventoryPaneContextMenu.repairAllClothing = "
    .. assignedFunction("repairAllClothing"), "installed-repairAllClothing", "t", tidyEnv))()
menu.getContainers = function()
    return inventoryList(bags)
end
expect(adapters.install(runtime), "real Modelus adapters install over extracted native callbacks")
tidyEnv.luautils = { haveToBeTransfered = function(_, selected) return selected:getContainer() ~= root end }

local function newBag(name)
    local bag = container(name)
    bags[#bags + 1] = bag
    return bag
end
local function newClothing()
    local clothing = item("Base.TestJacket", root)
    clothing.patch = nil
    clothing.hole = true
    local part = {}
    function clothing:getPatchType() return self.patch end
    function clothing:getVisual() return { getHole = function() return self.hole and 1 or 0 end } end
    function clothing:addPatch(_, _, fabric)
        operationOrder[#operationOrder + 1] = "repair-complete"
        self.hole = false
        self.patch = { getFabricType = function() return fabric:getFabricType() end,
            getScratchDefense = function() return 5 end, getBiteDefense = function() return 2 end }
    end
    function clothing:getDefForPart() return 0 end
    function clothing:getCondition() return 50 end
    function clothing:getCondLossPerHole() return 10 end
    function clothing:getCoveredParts() return inventoryList({ part }) end
    return clothing, part
end
local function newMultiClothing(parts)
    local clothing = item("Base.TestJacket", root)
    clothing.patchByPart, clothing.holes = {}, {}
    for _, part in ipairs(parts) do clothing.holes[part] = true end
    function clothing:getPatchType(part) return self.patchByPart[part] end
    function clothing:getVisual()
        return { getHole = function(_, part) return self.holes[part] and 1 or 0 end }
    end
    function clothing:addPatch(_, part, fabric)
        operationOrder[#operationOrder + 1] = "repair-complete"
        self.holes[part] = false
        self.patchByPart[part] = { getFabricType = function() return fabric:getFabricType() end,
            getScratchDefense = function() return 5 end, getBiteDefense = function() return 2 end }
    end
    function clothing:getDefForPart() return 0 end
    function clothing:getCondition() return 50 end
    function clothing:getCondLossPerHole() return 10 end
    function clothing:getCoveredParts() return inventoryList(parts) end
    return clothing
end
-- Synthetic complete-first ordering; this driver does not represent installed single-player callback order.
local function completeFirstRepairBatch()
    local actionQueue = nativeQueue.queues[player]
    while actionQueue and actionQueue.queue[1] do
        local action = actionQueue.queue[1]
        if action.complete then
            local result = action:complete()
            expect(result ~= false, "installed native action complete succeeds")
        end
        action:perform()
        actionQueue:onCompleted(action)
        runtime.update(player)
        if action.Type == "ISRepairClothing" then
            expect(actionQueue.queue[1] == nil or actionQueue.queue[1].Type == "ISRepairClothing",
                "native queue advances through repair callbacks")
        end
    end
end

local firstBag, secondBag = newBag("native original thread bag"), newBag("native needle bag")
local clothing, part = newClothing()
local fabric = item("Base.RippedSheets", firstBag)
local thread = item("Base.Thread", firstBag, 4)
local needle = item("Base.Needle", secondBag)
local altSpool = item("Base.Thread", secondBag, 8)
local result = { menu.repairClothing(player, clothing, part, fabric, thread, needle) }
local transaction = runtime.transactions[player]
expect(transaction and transaction.kind == "tailoring" and result[1] == nil,
    "extracted installed repairClothing callback executes under real Modelus operation adapter")
local actionQueue = nativeQueue.queues[player]
expect(actionQueue and #actionQueue.queue == 4,
    "installed callback schedules three native transfers and one native repair")
for index = 1, 3 do
    local transfer = actionQueue.queue[1]
    if transfer.item == thread then
        expect(transaction.origins[thread] == nil and transaction.pendingOrigins[thread] ~= nil
            and transfer:canMergeAction({}) == false,
            "origin remains pending until actual transfer perform and native merging is disabled")
    end
    transfer:perform()
    actionQueue:onCompleted(transfer)
    runtime.update(player)
end
expect(transaction.origins[thread] and transaction.origins[needle]
    and transaction.origins[thread].container == firstBag
    and transaction.origins[needle].container == secondBag,
    "actual native transfer perform commits exact thread and needle origins")
local nativeRepair = actionQueue.queue[1]
expect(nativeRepair:isValid(),
    "installed native repair validity succeeds only after preparation transfers complete")
nativeRepair:complete()
expect(useCount == 1 and fabric:getContainer() == nil and nativeRepair:perform() == nil,
    "installed ISRepairClothing.complete removes exact fabric and uses thread once; perform only advances")
actionQueue:onCompleted(nativeRepair)
expect(runtime.transactions[player] == transaction and transaction.state == "running",
    "native queue completion does not finalize until Runtime observes idle")
local addsBeforeRestoration = restorationOwnerAdds
runtime.update(player)
local threadReturns = 0
for _, action in ipairs(transaction.restoreActions or {}) do
    if action.item == thread then threadReturns = threadReturns + 1 end
end
expect(actionQueue.queue[1] ~= nil and transaction.state == "restoring" and threadReturns == 1,
    "real Runtime schedules the surviving exact thread once after authoritative repair completion "
        .. tostring(transaction.state) .. "/" .. tostring(#actionQueue.queue) .. "/"
        .. tostring(threadReturns) .. "/" .. tostring(thread:getContainer() == root)
        .. "/" .. tostring(transaction.abortReason))
expect(restorationOwnerAdds - addsBeforeRestoration == #transaction.restoreActions
    and not transaction.superseded and transaction.abortReason == nil,
    "Runtime is the sole restoration enqueue owner and never supersedes its own transaction")
while actionQueue.queue[1] do
    local returnAction = actionQueue.queue[1]
    returnAction:isValid()
    returnAction:perform()
    actionQueue:onCompleted(returnAction)
end
runtime.update(player)
expect(runtime.transactions[player] == nil and thread:getContainer() == firstBag
    and needle:getContainer() == secondBag and altSpool:getContainer() == secondBag,
    "real native transfer return actions restore exact sources without touching same-type spool")

setup()
local batchBag, batchNeedleBag = container("native batch fabric/thread bag"), container("native batch needle bag")
bags[#bags + 1] = batchBag
bags[#bags + 1] = batchNeedleBag
local partA, partB = {}, {}
local batchClothing = newMultiClothing({ partA, partB })
local fabricA, fabricB = item("Base.RippedSheets", batchBag), item("Base.RippedSheets", batchBag)
local batchThread = item("Base.Thread", batchBag, 4)
local batchNeedle = item("Base.Needle", batchNeedleBag)
menu.repairAllClothing(player, batchClothing, { partA, partB }, fabricA, batchThread, batchNeedle, true)
local batchTransaction = runtime.transactions[player]
expect(batchTransaction and batchTransaction.kind == "tailoring",
    "installed repairAllClothing creates one outer tailoring transaction")
actionQueue = nativeQueue.queues[player]
local nativeRepairs = 0
while actionQueue.queue[1] do
    local action = actionQueue.queue[1]
    if action.complete then
        expect(action:complete() ~= false, "each installed batch native repair completes")
        nativeRepairs = nativeRepairs + 1
    end
    action:perform()
    actionQueue:onCompleted(action)
    runtime.update(player)
end
expect(nativeRepairs == 2 and useCount == 2 and batchClothing.patchByPart[partA]
    and batchClothing.patchByPart[partB],
    "installed multi-part callback applies two native repair effects and thread uses")
runtime.update(player)
local batchReturnActions = batchTransaction.restoreActions or {}
local batchThreadReturns, batchNeedleReturns = 0, 0
for _, action in ipairs(batchReturnActions) do
    if action.item == batchThread then batchThreadReturns = batchThreadReturns + 1 end
    if action.item == batchNeedle then batchNeedleReturns = batchNeedleReturns + 1 end
end
expect(batchThreadReturns == 1 and batchNeedleReturns == 1,
    "batch returns one surviving thread and needle only after the final native repair")
while actionQueue.queue[1] do
    local action = actionQueue.queue[1]
    action:isValid()
    action:perform()
    actionQueue:onCompleted(action)
end
runtime.update(player)
expect(runtime.transactions[player] == nil and batchThread:getContainer() == batchBag
    and batchNeedle:getContainer() == batchNeedleBag and fabricA:getContainer() == nil
    and fabricB:getContainer() == nil,
    "batch native effects consume exact fabric while returning surviving resources to their own bags")

setup()
local lastUseBag, lastUseNeedleBag = container("native final-use thread bag"), container("native final-use needle bag")
bags[#bags + 1] = lastUseBag
bags[#bags + 1] = lastUseNeedleBag
clothing, part = newClothing()
fabric = item("Base.RippedSheets", lastUseBag)
thread = item("Base.Thread", lastUseBag, 1)
thread.finalUse = true
needle = item("Base.Needle", lastUseNeedleBag)
menu.repairClothing(player, clothing, part, fabric, thread, needle)
transaction = runtime.transactions[player]
actionQueue = nativeQueue.queues[player]
while actionQueue.queue[1] do
    local action = actionQueue.queue[1]
    if action.complete then expect(action:complete() ~= false, "final-use native repair completes") end
    action:perform()
    actionQueue:onCompleted(action)
end
runtime.update(player)
local finalUseReturned = false
for _, action in ipairs(transaction.restoreActions or {}) do
    if action.item == thread then finalUseReturned = true end
end
expect(useCount == 1 and thread.uses == 0 and thread:getContainer() == nil and not finalUseReturned,
    "final native UseAndSync depletion removes the exact spool without replacement or return")
while actionQueue.queue[1] do
    local action = actionQueue.queue[1]
    action:isValid()
    action:perform()
    actionQueue:onCompleted(action)
end
runtime.update(player)
expect(runtime.transactions[player] == nil and needle:getContainer() == lastUseNeedleBag,
    "final-use case still returns the distinct surviving needle safely")

setup()
local autoBag, autoNeedleBag = container("automatic primary resources"), container("automatic reserved resources")
bags[#bags + 1] = autoBag
bags[#bags + 1] = autoNeedleBag
local autoClothing, autoPart = newClothing()
autoClothing.hole = false
local originalPatch = {
    getFabricType = function() return "Cotton" end,
    getScratchDefense = function() return 1 end,
    getBiteDefense = function() return 1 end,
}
autoClothing.patch = originalPatch
local autoFabric, autoThread = item("Base.RippedSheets", autoBag), item("Base.Thread", autoBag, 3)
local secondFabric, secondThread = item("Base.RippedSheets", autoNeedleBag), item("Base.Thread", autoNeedleBag, 2)
local autoNeedle = item("Base.Needle", autoNeedleBag)
local wornClothing = autoClothing
player.getWornItems = function()
    return { size = function() return 1 end, getItemByIndex = function(_, index)
        return index == 0 and wornClothing or nil
    end, getLocation = function() return "Torso_Upper" end }
end
autoClothing.getPatchType = function(self) return self.patch end
autoClothing.getCondition = function() return 50 end
autoClothing.getCondLossPerHole = function() return 10 end
autoClothing.getDefForPart = function() return 0 end
autoClothing.addPatch = function(self, _, _, usedFabric)
    operationOrder[#operationOrder + 1] = "automatic-repair-complete"
    self.hole = false
    if usedFabric == secondFabric then
        self.patch = { getFabricType = function() return "Cotton" end,
            getScratchDefense = function() return 5 end, getBiteDefense = function() return 2 end }
    else
        self.patch = nil
    end
end
local removeClass = derive(base)
function removeClass:new(character, clothingValue, partValue, needleValue)
    return setmetatable({ character = character, clothing = clothingValue, part = partValue,
        needle = needleValue }, self)
end
function removeClass:isValid()
    return root:contains(self.clothing) and root:contains(self.needle)
        and self.clothing:getPatchType(self.part) ~= nil
end
function removeClass:complete()
    self.clothing.patch = nil
    self.clothing.hole = false
    return true
end
function removeClass:perform() base.perform(self) end
function removeClass:start() end
function removeClass:stop() end
function removeClass:forceStop() end
local policy = {
    chooseNext = function(candidates) return candidates[1] end,
    isStrictImprovement = function() return true end,
    replacementFloor = function(_, _, proposed) return proposed end,
}
local diagnosticsChunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua"))
setfenv(diagnosticsChunk, tidyEnv)
local diagnostics = diagnosticsChunk()
tidyEnv.ISRemovePatch = removeClass
tidyEnv.Clothing = {
    getScratchDefenseFromItem = function() return 5 end,
    getBiteDefenseFromItem = function() return 2 end,
}
tidyEnv.ItemTag = { THREAD = "thread", SEWING_NEEDLE = "needle" }
tidyEnv.Events = {
    OnPlayerUpdate = { Add = function() end },
    OnGameStart = { Add = function() end },
}
tidyEnv.getSpecificPlayer = function(index) return index == 0 and player or nil end
tidyEnv.luautils.haveToBeTransfered = function(_, selected) return selected:getContainer() ~= root end
local autoEnv = setmetatable({}, { __index = tidyEnv })
autoEnv.ModelusAutoTailoring = {}
autoEnv.require = function(name)
    if name:match("^TimedActions/") or name:match("^ISUI/") or name == "ISGarmentUI"
            or name == "Definitions/ClothingRecipesDefinitions" then return end
    if name == "auto-tailoring/TailoringPolicy" then return policy end
    if name == "modelus-core/Diagnostics" then return diagnostics end
    if name == "auto-tidy/AutoTidyRuntime" then return runtime end
    if name == "auto-tidy/AutoTidyDiagnostics" then return tidyEnv.require(name) end
    error("unexpected AutoTailoring require " .. tostring(name))
end
local autoChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua"))
setfenv(autoChunk, autoEnv)
local autoTailoring = autoChunk()
local candidate = {
    target = { clothing = autoClothing, part = autoPart, patch = originalPatch,
        oldPatch = originalPatch, before = { scratch = 1, bite = 1 }, hole = false },
    fabric = autoFabric, thread = autoThread, needle = autoNeedle,
    secondFabric = secondFabric, secondThread = secondThread,
    material = { fabricType = "Cotton" }, removePatch = true,
    restoreFallback = true, repairHole = true, fullRestore = false,
}
local scans = 0
local candidatesByScan = { { candidate } }
autoTailoring.collectTargets = function() return {} end
autoTailoring.collectResources = function() return {} end
autoTailoring.buildCandidates = function()
    scans = scans + 1
    return candidatesByScan[scans] or {}
end
autoTailoring.ticks = autoTailoring.POLL_INTERVAL - 1
autoTailoring.onPlayerUpdate(player)
local autoTransaction = runtime.transactions[player]
expect(autoTransaction and autoTransaction.kind == "tailoring" and autoTailoring.pending,
    "actual AutoTailoring dispatch enters the real Auto Tidy transaction")
actionQueue = nativeQueue.queues[player]
local firstRepair, observedFallback
while actionQueue.queue[1] do
    local action = actionQueue.queue[1]
    if action.isValidStart then expect(action:isValidStart(), "automatic native action start validation succeeds") end
    if action.complete then expect(action:complete() ~= false, "automatic native action completion succeeds") end
    action:perform()
    if action.modelusJob and not action.modelusFallback
            and action.clothing == autoClothing then
        firstRepair = action
        observedFallback = autoTailoring.pending and autoTailoring.pending.fallbackAction
    end
    actionQueue:onCompleted(action)
    if observedFallback and action == firstRepair then
        expect(actionQueue.queue[1] == observedFallback and autoTransaction.tracked[observedFallback]
            and not autoTransaction.tracked[observedFallback].settled,
            "perform-added fallback is queued and tracked in the same real Tidy transaction")
        runtime.update(player)
        expect(autoTransaction.state == "running" and autoTransaction.restoreActions == nil,
            "no resource restoration starts before conditional fallback completion")
        local queuedBeforePoll = #actionQueue.queue
        autoTailoring.ticks = autoTailoring.POLL_INTERVAL - 1
        autoTailoring.onPlayerUpdate(player)
        expect(#actionQueue.queue == queuedBeforePoll,
            "AutoTailoring updater yields while fallback remains queued")
    end
end
expect(firstRepair ~= nil and observedFallback ~= nil and autoThread.uses == 2
    and secondThread.uses == 1 and autoFabric:getContainer() == nil and secondFabric:getContainer() == nil,
    "actual AutoTailoring removal, native repair, and conditional second padding consume their reserved resources")
autoTailoring.pending = nil
autoTailoring.ticks = autoTailoring.POLL_INTERVAL - 1
local beforeFinalizationQueue = #actionQueue.queue
autoTailoring.onPlayerUpdate(player)
expect(#actionQueue.queue == beforeFinalizationQueue and runtime.transactions[player] == autoTransaction,
    "AutoTailoring yields in the idle-queue finalization window before Runtime update")
runtime.update(player)
expect(autoTransaction.state == "restoring" and #actionQueue.queue > 0,
    "Runtime waits for fallback, then starts restoration only after the complete job is idle")
beforeFinalizationQueue = #actionQueue.queue
autoTailoring.ticks = autoTailoring.POLL_INTERVAL - 1
autoTailoring.onPlayerUpdate(player)
expect(#actionQueue.queue == beforeFinalizationQueue,
    "AutoTailoring updater yields while Auto Tidy restoration is active")
while actionQueue.queue[1] do
    local action = actionQueue.queue[1]
    action:isValid()
    action:perform()
    actionQueue:onCompleted(action)
end
runtime.update(player)
expect(runtime.transactions[player] == nil and autoNeedle:getContainer() == autoNeedleBag
    and autoThread:getContainer() == autoBag and secondThread:getContainer() == autoNeedleBag
    and scans == 1,
    "actual automated transaction restores surviving resources to exact origins and retires")

local secondClothing, secondPart = newClothing()
local primaryReservedFabric = item("Base.RippedSheets", autoBag)
local primaryReservedThread = item("Base.Thread", autoBag, 3)
local unusedReservedFabric = item("Base.RippedSheets", autoNeedleBag)
local unusedReservedThread = item("Base.Thread", autoNeedleBag, 2)
wornClothing = secondClothing
local candidateWithoutFallback = {
    target = { clothing = secondClothing, part = secondPart, patch = nil,
        oldPatch = nil, before = { scratch = 0, bite = 0 }, hole = true },
    fabric = primaryReservedFabric, thread = primaryReservedThread, needle = autoNeedle,
    secondFabric = unusedReservedFabric, secondThread = unusedReservedThread,
    material = { fabricType = "Cotton" }, removePatch = false,
    restoreFallback = false, repairHole = false, fullRestore = false,
}
candidatesByScan[2] = { candidateWithoutFallback }
autoTailoring.ticks = autoTailoring.POLL_INTERVAL - 1
autoTailoring.onPlayerUpdate(player)
local reservedTransaction = runtime.transactions[player]
expect(scans == 2 and reservedTransaction and autoTailoring.pending,
    "AutoTailoring starts its next job after the previous restoration transaction retires")
actionQueue = nativeQueue.queues[player]
while actionQueue.queue[1] do
    local action = actionQueue.queue[1]
    if action.isValidStart then expect(action:isValidStart(), "reserved-resource action validates at start") end
    if action.complete then expect(action:complete() ~= false, "reserved-resource native action completes") end
    action:perform()
    actionQueue:onCompleted(action)
    if actionQueue.queue[1] then runtime.update(player) end
end
expect(autoTailoring.pending == nil and unusedReservedFabric:getContainer() == root
    and unusedReservedThread:getContainer() == root and unusedReservedThread.uses == 2,
    "second fabric/thread reservations transfer into the job but remain unconsumed without fallback")
autoTailoring.ticks = autoTailoring.POLL_INTERVAL - 1
autoTailoring.onPlayerUpdate(player)
expect(runtime.transactions[player] == reservedTransaction and #actionQueue.queue == 0,
    "automation yields before the second job's idle-queue finalization")
runtime.update(player)
local reservedReturns = reservedTransaction.restoreActions or {}
local unusedFabricReturns, unusedThreadReturns = 0, 0
for _, action in ipairs(reservedReturns) do
    if action.item == unusedReservedFabric then unusedFabricReturns = unusedFabricReturns + 1 end
    if action.item == unusedReservedThread then unusedThreadReturns = unusedThreadReturns + 1 end
end
expect(unusedFabricReturns == 1 and unusedThreadReturns == 1,
    "second reservations each receive one exact-source restoration action")
while actionQueue.queue[1] do
    local action = actionQueue.queue[1]
    action:isValid()
    action:perform()
    actionQueue:onCompleted(action)
end
runtime.update(player)
expect(runtime.transactions[player] == nil and unusedReservedFabric:getContainer() == autoNeedleBag
    and unusedReservedThread:getContainer() == autoNeedleBag and unusedReservedThread.uses == 2,
    "unused second reservations return unchanged to their exact source bags")
autoTailoring.ticks = autoTailoring.POLL_INTERVAL - 1
autoTailoring.onPlayerUpdate(player)
expect(scans == 3, "AutoTailoring resumes candidate evaluation after restoration retirement")

-- Native ordering characterization: installed base perform advances the real Lua queue synchronously.
assert(load(extractBaseActionMethod("perform"), "installed-ISBaseTimedAction-perform", "t", nativeEnv))()
assert(load(extractBaseActionMethod("stop"), "installed-ISBaseTimedAction-stop", "t", nativeEnv))()
setup()
local nativeClothing, nativePart = newClothing()
local nativeFabric = item("Base.RippedSheets", root)
local nativeThread = item("Base.Thread", root, 3)
local nativeNeedle = item("Base.Needle", root)
local callbackTimeline = {}
local current
local operationResult = runtime.withOperation(player, "tailoring", nativeClothing, nil, function()
    nativeQueue.add(repairClass:new(player, nativeClothing, nativePart, nativeFabric, nativeThread, nativeNeedle))
    current = nativeQueue.queues[player].queue[1]
    local invalidNext = {
        character = player, Type = "InvalidNext", started = false,
        isValidStart = function() callbackTimeline[#callbackTimeline + 1] = "next-validation"; return false end,
        forceCancel = function() callbackTimeline[#callbackTimeline + 1] = "next-cancel" end,
        isStarted = function() return false end,
    }
    nativeQueue.add(invalidNext)
    callbackTimeline[#callbackTimeline + 1] = "perform"
    current:perform()
    expect(nativeClothing.patch == nil and nativeThread.uses == 3
        and nativeFabric:getContainer() == root,
        "native repair perform advances queue before complete without applying repair effects")
end)
expect(operationResult == nil and callbackTimeline[1] == "perform"
    and callbackTimeline[2] == "next-validation" and callbackTimeline[3] == "next-cancel",
    "installed perform callback order validates and cancels invalid next action")
local abortedTransaction = runtime.transactions[player]
runtime.update(player)
expect(#nativeQueue.queues[player].queue == 0 and abortedTransaction
    and abortedTransaction.state == "aborted" and abortedTransaction.abortReason ~= nil,
    "native invalid-next reset clears queue and aborts rather than reporting success; queue="
        .. tostring(#nativeQueue.queues[player].queue) .. " transaction=" .. tostring(abortedTransaction)
        .. " state=" .. tostring(abortedTransaction and abortedTransaction.state))
expect(runtime.transactions[player] == nil,
    "Runtime retires the aborted transaction on its next update")
callbackTimeline[#callbackTimeline + 1] = "complete"
expect(current:complete() == true and nativeClothing.patch ~= nil and nativeThread.uses == 2
    and nativeFabric:getContainer() == nil,
    "later native repair complete applies exactly one patch, consumes fabric and thread after perform")
local sawResetAbort, sawDisappearedAbort = false, false
for _, line in ipairs(traceOutput) do
    if line:find("event=transaction.abort", 1, true) and line:find("reason=queue-reset", 1, true) then
        sawResetAbort = true
    end
    if line:find("event=transaction.abort", 1, true)
            and line:find("reason=action-disappeared-before-authoritative-completion", 1, true) then
        sawDisappearedAbort = true
    end
end
expect(sawResetAbort and sawDisappearedAbort,
    "trace records native reset abort and next-update disappeared-action abort")

-- The following cases use the installed transfer methods; only Java-owned action/list APIs are doubles.
transferClass.checkQueueList = nativeCheckQueueList
setup()
local smallBag = container("same bag for native queue merge")
local smallA, smallB = item("Base.Nail", smallBag), item("Base.Nail", smallBag)
function smallA:getWeight() return 0.05 end
function smallB:getWeight() return 0.05 end
local function queueAction(value)
    return setmetatable({
        character=player, item=value, srcContainer=smallBag, destContainer=root,
        Type=transferClass.Type, maxTime=25, allowMissingItems=false,
    }, transferClass)
end
local mergeLeader, mergeFollower = queueAction(smallA), queueAction(smallB)
mergeLeader.queueList = { { items={smallA}, time=25, type="Base.Nail" } }
queue.queue = { mergeLeader, mergeFollower }
transferClass.checkQueueList(mergeLeader)
expect(#mergeLeader.queueList == 1 and #mergeLeader.queueList[1].items == 2
    and mergeLeader.queueList[1].items[1] == smallA
    and mergeLeader.queueList[1].items[2] == smallB and #queue.queue == 1
    and queue.queue[1] == mergeLeader and mergeFollower.item == nil,
    "installed checkQueueList merges matching small items from the same source and destination")

local function runNativeNoCompleteTransfer(moveOnPerform, holdEngineAction)
    setup()
    local source = container("native transfer source")
    bags[#bags + 1] = source
    local borrowed = item("Base.Thread", source, 4)
    function borrowed:getWeight() return 0.05 end
    local action = setmetatable({
        character=player, item=borrowed, srcContainer=source, destContainer=root,
        Type=transferClass.Type, maxTime=25, allowMissingItems=false, selectedContainer=nil,
        queueList={ { items={borrowed}, time=25, type="Base.Thread" } },
        action={
            stopTimedActionAnim=function() end,
            setLoopedAction=function() end,
        },
        playTransferCompleteSound=function() end,
        playSourceContainerCloseSound=function() end,
        playDestContainerCloseSound=function() end,
        stopLoopingSound=function() end,
        resetJobDelta=function() end,
        startActionAnim=function() end,
        getNotFullFloorSquare=function() return nil end,
        transferItem=function(self, value)
            if moveOnPerform then move(value, self.destContainer) end
        end,
    }, transferClass)
    queue.queue, queue.current = {}, nil
    local transaction
    runtime.withOperation(player, "firearm", borrowed, nil, function()
        transaction = runtime.context
        queue.queue, queue.current = { action }, action
        runtime.observeAction(action)
    end)
    if holdEngineAction then player.engineActions = { action.action } end
    expect(action.complete == nil, "installed ISInventoryTransferAction has no complete callback")
    action:perform()
    expect(transaction.tracked[action].settled,
        "native transfer settles on perform when complete is absent")
    if moveOnPerform then
        expect(transaction.origins[borrowed] and borrowed:getContainer() == root,
            "native transfer commits the exact origin only after observed movement")
    else
        expect(transaction.origins[borrowed] == nil and transaction.pendingOrigins[borrowed] ~= nil
            and borrowed:getContainer() == source,
            "delayed native transfer has no committed origin at the post-perform boundary")
    end
    if moveOnPerform then
        local afterPerform = {
            committed=transaction.origins[borrowed] ~= nil,
            settled=transaction.tracked[action].settled,
            queue=#queue.queue,
            container=borrowed:getContainer(),
        }
        runtime.abort(player, "native-transfer-test-cleanup")
        queue.queue = {}
        runtime.update(player)
        afterPerform.retired = runtime.transactions[player] == nil
        return afterPerform
    end
    runtime.update(player)
    if holdEngineAction then
        expect(transaction.state == "running" and #queue.queue == 0,
            "engine action list can remain busy independently after the Lua queue advances")
        player.engineActions = {}
        runtime.update(player)
    end
    if not moveOnPerform then
        expect(runtime.transactions[player] == nil and transaction.origins[borrowed] == nil,
            "unobserved delayed movement is not fabricated into a committed origin")
    end
    return {
        committed=transaction.origins[borrowed] ~= nil,
        settled=transaction.tracked[action].settled,
        queue=#queue.queue,
        container=borrowed:getContainer(),
        retired=runtime.transactions[player] == nil,
        useCount=useCount,
    }
end
local nativeMoved = runNativeNoCompleteTransfer(true, false)
local delayedTraceStart = #traceOutput
local nativeDelayed = runNativeNoCompleteTransfer(false, true)
expect(nativeMoved.committed and nativeMoved.settled and nativeMoved.queue == 0
    and nativeMoved.container == root and nativeMoved.retired,
    "native no-complete transfer moves and commits before transaction retirement: "
        .. tostring(nativeMoved.committed) .. "/" .. tostring(nativeMoved.settled) .. "/"
        .. tostring(nativeMoved.queue) .. "/" .. tostring(nativeMoved.container == root)
        .. "/" .. tostring(nativeMoved.retired))
expect(not nativeDelayed.committed and nativeDelayed.settled and nativeDelayed.queue == 0
    and nativeDelayed.retired,
    "native delayed transfer remains uncommitted and retires only after independent engine idleness")
local pendingOriginExcluded, emptyOriginSummary = false, false
for index = delayedTraceStart + 1, #traceOutput do
    local line = traceOutput[index]
    if line:find("event=restore.exclude", 1, true)
            and line:find("reason=origin-not-committed", 1, true) then
        pendingOriginExcluded = true
    end
    if line:find("event=restore.exclude", 1, true)
            and line:find("reason=no-committed-origins", 1, true) then
        emptyOriginSummary = true
    end
end
expect(pendingOriginExcluded and emptyOriginSummary,
    "restoration decision trace identifies the uncommitted delayed item and empty committed-origin set")
setup()
local returnBag = container("post-perform observation source")
local returnedItem = item("Base.Thread", root, 3)
local returnTransaction, returnAction
local tracedCallbackPhases = {}
local restoreObservation
local originalTraceEmit = tidyEnv.ModelusAutoTidyDiagnostics.emit
tidyEnv.ModelusAutoTidyDiagnostics.emit = function(event, fields)
    if event == "action.track" or event == "action.enter" or event == "action.exit"
            or event == "restore.observed" then
        tracedCallbackPhases[#tracedCallbackPhases + 1] = event .. ":" .. tostring(fields and fields.phase)
    end
    if event == "restore.observed" and fields and fields.phase == "post-native-perform" then
        restoreObservation = fields
    end
    return originalTraceEmit(event, fields)
end
runtime.withOperation(player, "tailoring", nil, nil, function()
    returnTransaction = runtime.context
    returnTransaction.origins[returnedItem] = { item=returnedItem, container=returnBag }
    returnAction = {
        character=player, item=returnedItem, modelusAutoTidyInternal=true,
        perform=function(self) move(self.item, returnBag) end,
    }
    expect(tidyEnv.ModelusAutoTidyDiagnostics.isInternal(returnAction),
        "trace helper recognizes internal return marker")
    runtime.observeAction(returnAction)
end)
returnAction:perform()
expect(restoreObservation and restoreObservation.observation == "at-origin"
    and restoreObservation.destination == returnBag and restoreObservation.item == returnedItem
    and returnedItem:getContainer() == returnBag
    and returnTransaction.tracked[returnAction].settled
    and table.concat(tracedCallbackPhases, ","):find("action.enter:perform", 1, true)
    and table.concat(tracedCallbackPhases, ","):find("restore.observed:post-native-perform", 1, true),
    "internal return action emits its per-action post-perform observation with exact container and settlement")
runtime.update(player)
transferClass.checkQueueList = nativeCheckQueueList
local function runNativeFallback(traceEnabled)
    setup()
    tidyEnv.ModelusAutoTidyDiagnostics.enabled = traceEnabled
    local traceStart = #traceOutput
    local emitted = {}
    local helper = tidyEnv.ModelusAutoTidyDiagnostics
    local originalEmit = helper.emit
    helper.emit = function(event, fields)
        if event == "tailoring.fallback" or event == "queue.result" then
            emitted[#emitted + 1] = { event=event, fields=fields }
        end
        return originalEmit(event, fields)
    end
    local primaryBag = container("fallback primary resources")
    local reservedBag = container("fallback second resources")
    bags[#bags + 1] = primaryBag
    bags[#bags + 1] = reservedBag
    local clothing, part = newClothing()
    local oldPatch = {
        getFabricType=function() return "Cotton" end,
        getScratchDefense=function() return 1 end,
        getBiteDefense=function() return 1 end,
    }
    clothing.patch, clothing.hole = oldPatch, false
    local primaryFabric = item("Base.RippedSheets", root)
    local primaryThread = item("Base.Thread", root, 3)
    local secondFabric = item("Base.RippedSheets", root)
    local secondThread = item("Base.Thread", root, 2)
    local fallbackNeedle = item("Base.Needle", root)
    clothing.addPatch = function(self, _, _, usedFabric)
        self.hole = false
        if usedFabric == primaryFabric then
            self.patch = nil
        else
            self.patch = {
                getFabricType=function() return "Cotton" end,
                getScratchDefense=function() return 5 end,
                getBiteDefense=function() return 2 end,
            }
        end
    end
    clothing.canFullyRestore = function() return true end
    wornClothing = clothing
    player.getWornItems = function()
        return { size=function() return 1 end,
            getItemByIndex=function(_, index) return index == 0 and clothing or nil end,
            getLocation=function() return "Torso_Upper" end }
    end
    local fallbackCandidate = {
        target={ clothing=clothing, part=part, patch=oldPatch, oldPatch=oldPatch,
            before={ scratch=1, bite=1 }, hole=false },
        fabric=primaryFabric, thread=primaryThread, needle=fallbackNeedle,
        secondFabric=secondFabric, secondThread=secondThread,
        material={ fabricType="Cotton" }, removePatch=true,
        restoreFallback=true, repairHole=false, fullRestore=false,
    }
    local scanIndex = scans + 1
    candidatesByScan[scanIndex] = { fallbackCandidate }
    autoTailoring.pending = nil
    autoTailoring.ticks = autoTailoring.POLL_INTERVAL - 1
    autoTailoring.onPlayerUpdate(player)
    local transaction = runtime.transactions[player]
    expect(transaction and transaction.kind == "tailoring" and queue.queue[1],
        "fallback characterization starts a real automatic Tidy transaction")
    local removeAction = queue.queue[1]
    expect(removeAction.complete and removeAction:complete() ~= false,
        "native removal completion establishes the no-patch fallback precondition")
    removeAction:perform()
    local primaryRepair = queue.queue[1]
    expect(primaryRepair and primaryRepair.modelusJob
        and primaryRepair.modelusJob.target.clothing == clothing
        and clothing.patch == nil and clothing.hole == false,
        "native remove perform advances to the primary repair before its completion")
    local timeline = { "primary-perform" }
    primaryRepair:perform()
    local pending = autoTailoring.pending
    local fallback = pending and pending.fallbackAction
    local addAfterAccepted = fallback ~= nil
    local nextAction = queue.queue[1]
    local queueAfterPerform = #queue.queue
    local txAfterPerform = transaction.state
    local fallbackEventObserved, addAfterResultObserved = false, false
    for _, record in ipairs(emitted) do
        local fields = record.fields or {}
        if record.event == "tailoring.fallback" and fields.phase == "request"
                and fields.accepted == true then
            fallbackEventObserved = true
        end
        if record.event == "queue.result" and fields.method == "addAfter"
                and fields.accepted == true and fields.membership == true then
            addAfterResultObserved = true
        end
    end
    for index = traceStart + 1, #traceOutput do
        local line = traceOutput[index]
        if line:find("event=tailoring.fallback", 1, true)
                and line:find("phase=request", 1, true)
                and line:find("accepted=true", 1, true) then
            fallbackEventObserved = true
        end
        if line:find("event=queue.result", 1, true)
                and line:find("method=addAfter", 1, true)
                and line:find("accepted=true", 1, true)
                and line:find("membership=true", 1, true) then
            addAfterResultObserved = true
        end
    end
    local effectsBeforeComplete = {
        patch=clothing.patch,
        primaryFabric=primaryFabric:getContainer(),
        primaryUses=primaryThread.uses,
        secondUses=secondThread.uses,
    }
    timeline[#timeline + 1] = "primary-complete"
    expect(primaryRepair:complete() ~= false,
        "primary repair completion occurs after fallback request and native perform")
    local effectsAfterComplete = {
        patch=clothing.patch,
        primaryFabric=primaryFabric:getContainer(),
        primaryUses=primaryThread.uses,
        secondUses=secondThread.uses,
    }
    local snapshot = {
        addAfterAccepted=addAfterAccepted,
        fallbackTracked=fallback ~= nil and transaction.tracked[fallback] ~= nil,
        fallbackQueued=fallback ~= nil and nextAction == fallback,
        queueAfterPerform=queueAfterPerform,
        transactionAfterPerform=txAfterPerform,
        effectsBeforeComplete=effectsBeforeComplete.patch == nil
            and effectsBeforeComplete.primaryFabric == root and effectsBeforeComplete.primaryUses == 3
            and effectsBeforeComplete.secondUses == 2,
        effectsAfterComplete=effectsAfterComplete.patch == nil
            and effectsAfterComplete.primaryFabric == nil and effectsAfterComplete.primaryUses == 2
            and effectsAfterComplete.secondUses == 2,
        finalPending=autoTailoring.pending ~= nil,
        finalTransaction=transaction.state,
        finalQueue=#queue.queue,
        fallbackEventObserved=fallbackEventObserved,
        addAfterResultObserved=addAfterResultObserved,
        timeline=table.concat(timeline, ","),
    }
    runtime.abort(player, "fallback-characterization-cleanup")
    queue.queue = {}
    runtime.update(player)
    autoTailoring.pending = nil
    helper.emit = originalEmit
    return snapshot
end
local fallbackTraceOn = runNativeFallback(true)
local fallbackTraceOff = runNativeFallback(false)
tidyEnv.ModelusAutoTidyDiagnostics.enabled = true
expect(fallbackTraceOn.addAfterAccepted and fallbackTraceOn.fallbackTracked
    and fallbackTraceOn.fallbackQueued and fallbackTraceOn.effectsBeforeComplete
    and fallbackTraceOn.effectsAfterComplete
    and fallbackTraceOn.fallbackEventObserved and fallbackTraceOn.addAfterResultObserved
    and fallbackTraceOn.timeline == "primary-perform,primary-complete",
    "native primary perform requests and tracks fallback before delayed primary effects: "
        .. tostring(fallbackTraceOn.addAfterAccepted) .. "/" .. tostring(fallbackTraceOn.fallbackTracked)
        .. "/" .. tostring(fallbackTraceOn.fallbackQueued) .. "/" .. tostring(fallbackTraceOn.effectsBeforeComplete)
        .. "/" .. tostring(fallbackTraceOn.effectsAfterComplete) .. "/"
        .. tostring(fallbackTraceOn.fallbackEventObserved) .. "/"
        .. tostring(fallbackTraceOn.addAfterResultObserved) .. "/" .. fallbackTraceOn.timeline)
expect(fallbackTraceOn.addAfterAccepted == fallbackTraceOff.addAfterAccepted
    and fallbackTraceOn.fallbackTracked == fallbackTraceOff.fallbackTracked
    and fallbackTraceOn.fallbackQueued == fallbackTraceOff.fallbackQueued
    and fallbackTraceOn.queueAfterPerform == fallbackTraceOff.queueAfterPerform
    and fallbackTraceOn.transactionAfterPerform == fallbackTraceOff.transactionAfterPerform
    and fallbackTraceOn.effectsBeforeComplete == fallbackTraceOff.effectsBeforeComplete
    and fallbackTraceOn.effectsAfterComplete == fallbackTraceOff.effectsAfterComplete
    and fallbackTraceOn.finalPending == fallbackTraceOff.finalPending
    and fallbackTraceOn.finalTransaction == fallbackTraceOff.finalTransaction
    and fallbackTraceOn.finalQueue == fallbackTraceOff.finalQueue,
    "native fallback state and completion effects are identical with tracing enabled or disabled")

setup()
autoTailoring.pending = nil
autoTailoring.suspended = false
autoTailoring.POLL_INTERVAL = 1
autoTailoring.ticks = 0
local gateStart = #traceOutput
player.isMoving = function() return true end
for _ = 1, 3 do autoTailoring.onPlayerUpdate(player) end
player.isMoving = function() return false end
queue.queue = { {} }
for _ = 1, 3 do autoTailoring.onPlayerUpdate(player) end
player.isMoving = function() return true end
autoTailoring.onPlayerUpdate(player)
local unavailableGates, busyGates = 0, 0
for index = gateStart + 1, #traceOutput do
    local line = traceOutput[index]
    if line:find("event=tailoring.gate", 1, true)
            and line:find("reason=player-unavailable", 1, true) then
        unavailableGates = unavailableGates + 1
    elseif line:find("event=tailoring.gate", 1, true)
            and line:find("reason=busy-queue", 1, true) then
        busyGates = busyGates + 1
    end
end
expect(unavailableGates == 2 and busyGates == 1,
    "player-unavailable and busy-queue gate events deduplicate by reason/player signature")

for _, event in ipairs({ "install", "tailoring.gate", "tailoring.job", "tailoring.poll",
        "transaction.begin", "transaction.close", "transaction.wait", "restore.submit" }) do
    local observed = false
    for _, line in ipairs(traceOutput) do
        if line:find("event=" .. event, 1, true) then observed = true; break end
    end
    expect(observed, "tailoring scenarios emit required diagnostic event " .. event)
end
return assertions
