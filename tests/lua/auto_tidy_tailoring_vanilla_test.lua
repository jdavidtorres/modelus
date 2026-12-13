local sourceRoot = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not sourceRoot then
    print("SKIP Auto Tidy tailoring native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end
assert(sourceRoot ~= "", "Auto Tidy tailoring native-source suite: MODELUS_VANILLA_LUA_DIR is empty")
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
        "Auto Tidy tailoring native-source suite: missing installed native source: " .. sourceRoot .. "/" .. path)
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
function base:setActionAnim() end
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
    triggerEvent = function() end,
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
do
    local basePerformEnvironment = setmetatable({
        ISTimedActionQueue = nativeQueue,
        ISLogSystem = nativeEnv.ISLogSystem,
    }, { __index = nativeEnv })
    local basePerformSource = extractBaseActionMethod("perform")
        :gsub("^function ISBaseTimedAction:perform%(%s*%)", "function(self)")
    local basePerformChunk = assert(load("return " .. basePerformSource))
    setfenv(basePerformChunk, basePerformEnvironment)
    base.perform = basePerformChunk()
end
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
local consolidateEnv = setmetatable({
    require = function() end, ISBaseTimedAction = base, ISTimedActionQueue = nativeQueue,
    isClient = function() return false end, isServer = function() return false end,
    getText = function(key) return key end, math = math, table = table,
}, { __index = nativeEnv })
loadNative("shared/TimedActions/ISConsolidateDrainable.lua", consolidateEnv)
local consolidateClass = consolidateEnv.ISConsolidateDrainable
local removeEnv = setmetatable({
    require = function() end, ISBaseTimedAction = base,
    ISGarmentUI = nativeEnv.ISGarmentUI, Perks = { Tailoring = "Tailoring" },
    ZombRand = function() return 99 end,
    ClothingPatchFabricType = {}, ClothingRecipesDefinitions = { FabricType = {} },
}, { __index = nativeEnv })
loadNative("shared/TimedActions/ISRemovePatch.lua", removeEnv)
local nativeRemoveClass = removeEnv.ISRemovePatch

local root, bags, player, queue
local operationOrder, useCount = {}, 0
local inventoryList
local function move(item, destination)
    if item.container then item.container.items[item] = nil end
    destination.items[item] = true
    item.container = destination
end
local function container(name)
    local value = { name = name, items = {}, allowed = true, room = true }
    function value:contains(item) return self.items[item] == true end
    function value:getItems()
        local out = {}
        for entry in pairs(self.items) do out[#out + 1] = entry end
        return inventoryList(out)
    end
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
inventoryList = function(values)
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
    function value:getOverlaySprite() return nil end
    function value:getFullType() return self.name end
    function value:getType() return self.name end
    function value:getActualWeight() return 0.2 end
    function value:isFavorite() return false end
    function value:hasTag() return false end
    function value:setJobDelta() end
    function value:getIsCraftingConsumed() return false end
    function value:getCurrentUsesFloat() return self.uses end
    function value:getCurrentUses() return self.uses end
    function value:getUseDelta() return self.useDelta or 0.01 end
    function value:canConsolidate() return self.mergeable == true end
    function value:getFluidContainer() return nil end
    function value:isWaterSource() return false end
    function value:setUsedDelta(quantity) self.uses = quantity end
    function value:setJobDelta() end
    function value:setJobType() end
    function value:getConsolidateOption() return nil end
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
        isGhostMode = function() return false end, isPlayerMoving = function() return false end,
        pressedMovement = function() return false end,
        getVariableBoolean = function(_, name) return name == "SitOnFurnitureStarted" end,
        getCurrentActionContextStateName = function() return "sitonfurniture" end,
        isSitOnGround = function() return false end, isSittingOnFurniture = function() return true end,
        isMoving = function() return false end, isAttacking = function() return false end,
        isStrafing = function() return false end, isAiming = function() return false end,
        isTimedActionInstant = function() return false end, getPerkLevel = function() return 0 end,
        getInventory = function() return root end, getPrimaryHandItem = function() return nil end,
        getSecondaryHandItem = function() return nil end, getVehicle = function() return nil end,
        getOverlaySprite = function() return nil end,
        isEquipped = function(self, value)
            return self.modelusFixtureEquipped and self.modelusFixtureEquipped[value] == true
        end,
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
        isEquippedClothing = function(self, garment)
            local worn = self:getWornItems()
            for index = 0, worn:size() - 1 do
                if worn:getItemByIndex(index) == garment then return true end
            end
            return false
        end, resetModel = function() end,
        playSound = function() return nil end, stopOrTriggerSound = function() end,
    }
    player.modelusFixtureEquipped = {}
    root.getParent = function() return player end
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
        return value ~= nil and (value.nativeClass == className
            or (className == "InventoryItem" and value.nativeClass ~= nil))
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
    ISConsolidateDrainable = consolidateClass,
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
        return value ~= nil and (value.nativeClass == className
            or className == "InventoryItem" and value.nativeClass == "Clothing")
    end,
    table = nativeEnv.table, type = type, pairs = pairs, ipairs = ipairs, select = select,
    unpack = unpack or table.unpack,
    pcall = pcall, math = math, tostring = tostring, error = error,
    Events = {
        OnPlayerUpdate = { Add = function() end },
        OnGameStart = { Add = function() end },
    },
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
    if name == "modelus-core/SatchelWear" then
        if not tidyEnv.ModelusTestSatchelWear then
            local chunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/SatchelWear.lua"))
            setfenv(chunk, tidyEnv); tidyEnv.ModelusTestSatchelWear = chunk()
        end
        return tidyEnv.ModelusTestSatchelWear
    end
    if name == "modelus-core/Inventory" or name == "modelus-core/Numbers"
            or name == "modelus-core/Lists" or name == "modelus-core/Varargs" then
        local key = name == "modelus-core/Inventory" and "ModelusTestInventory"
            or name == "modelus-core/Numbers" and "ModelusTestNumbers"
            or name == "modelus-core/Lists" and "ModelusTestLists" or "ModelusTestVarargs"
        if not tidyEnv[key] then
            local relative = name == "modelus-core/Inventory" and "shared/modelus-core/Inventory.lua"
                or name == "modelus-core/Numbers" and "shared/modelus-core/Numbers.lua"
                or name == "modelus-core/Lists" and "shared/modelus-core/Lists.lua"
                or "shared/modelus-core/Varargs.lua"
            local chunk = assert(loadfile("mods/modelus/common/media/lua/" .. relative))
            setfenv(chunk, tidyEnv); tidyEnv[key] = chunk()
        end
        return tidyEnv[key]
    end
    if name == "auto-consolidate/ConsolidationPolicy" then
        if not tidyEnv.ModelusConsolidationPolicy then
            local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/auto-consolidate/ConsolidationPolicy.lua"))
            setfenv(chunk, tidyEnv); tidyEnv.ModelusConsolidationPolicy = chunk()
        end
        return tidyEnv.ModelusConsolidationPolicy
    end
    if name == "TimedActions/ISConsolidateDrainable" then return consolidateClass end
    if name == "TimedActions/ISTimedActionQueue"
            or name == "ISUI/ISInventoryPaneContextMenu" then return end
    if name == "auto-consolidate/AutoConsolidate" then
        if not tidyEnv.ModelusAutoConsolidate then
            local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-consolidate/AutoConsolidate.lua"))
            setfenv(chunk, tidyEnv); tidyEnv.ModelusAutoConsolidate = chunk()
        end
        return tidyEnv.ModelusAutoConsolidate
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
local function newBagHolder(name)
    local contents = newBag(name)
    local holder = item("Base.TestBag", root)
    holder.nativeClass = "InventoryContainer"
    function holder:IsInventoryContainer() return true end
    function holder:getInventory() return contents end
    return contents, holder
end
local function newClothing()
    local clothing = item("Base.TestJacket", root)
    clothing.nativeClass = "Clothing"
    clothing.patch = nil
    clothing.hole = true
    local part = {}
    function clothing:getPatchType() return self.patch end
    function clothing:removePatch() self.patch = nil end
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
for _, contents in ipairs({ autoBag, autoNeedleBag }) do
    local bagItem = item("Base.TestBag", root)
    bagItem.nativeClass = "InventoryContainer"
    bagItem.getInventory = function() return contents end
    contents.getContainingItem = function() return bagItem end
    contents.getParent = function() return bagItem end
    player.modelusFixtureEquipped[bagItem] = true
    bags[#bags + 1] = contents
end
local autoClothing, autoPart = newClothing()
autoPart.toString = function() return "Torso_Upper" end
autoClothing.id = 74001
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
do
    local _, automaticOrigins = tidyEnv.require("modelus-core/Inventory").carriedItemOrigins(player)
    expect(automaticOrigins[autoFabric].container == autoBag and automaticOrigins[autoThread].container == autoBag
            and automaticOrigins[secondFabric].container == autoNeedleBag
            and automaticOrigins[autoNeedle].container == autoNeedleBag,
        "native fixture exposes equipped-bag resources through the 0.19.2 carried-inventory traversal")
end
local wornClothing = autoClothing
player.getWornItems = function()
    return { size = function() return 1 end, getItemByIndex = function(_, index)
        return index == 0 and wornClothing or nil
    end, getLocation = function() return "Torso_Upper" end }
end
autoClothing.getPatchType = function(self) return self.patch end
autoClothing.getCondition = function() return 50 end
autoClothing.getCondLossPerHole = function() return 10 end
autoClothing.getDefForPart = function(self, _, isBite)
    if not self.patch then return 0 end
    local getter = isBite and self.patch.getBiteDefense or self.patch.getScratchDefense
    return getter and getter(self.patch) or 0
end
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
    if name == "modelus-core/Inventory" or name == "modelus-core/Numbers"
            or name == "modelus-core/Lists" or name == "modelus-core/Varargs" then
        return tidyEnv.require(name)
    end
    if name == "modelus-core/Diagnostics" then return diagnostics end
    if name == "auto-tidy/AutoTidyRuntime" then return runtime end
    if name == "auto-tidy/AutoTidyDiagnostics" then return tidyEnv.require(name) end
    error("unexpected AutoTailoring require " .. tostring(name))
end
local autoChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua"))
setfenv(autoChunk, autoEnv)
local autoTailoring = autoChunk()
local candidate = {
    target = { clothing = autoClothing, part = autoPart, partIndex=1, patch = originalPatch,
        oldPatch = originalPatch, before = { scratch = 1, bite = 1 }, hole = false },
    fabric = autoFabric, thread = autoThread, needle = autoNeedle,
    secondFabric = secondFabric, secondThread = secondThread,
    material = { fabricType = "Cotton" }, removePatch = true,
    restoreFallback = true, repairHole = true, fullRestore = false, after={ scratch=5, bite=2 },
}
local scans = 0
local candidatesByScan = { { candidate } }
local automaticJobTrace, automaticStateTrace, automaticResourceTrace = {}, {}, {}
local autoDiagnosticHelper = tidyEnv.ModelusAutoTidyDiagnostics
local autoDiagnosticEmit = autoDiagnosticHelper.emit
autoDiagnosticHelper.emit = function(event, fields)
    if event == "tailoring.job" then
        automaticJobTrace[#automaticJobTrace + 1] = fields
    elseif event == "tailoring.state" then
        automaticStateTrace[#automaticStateTrace + 1] = fields
    elseif event == "tailoring.resource" then
        automaticResourceTrace[#automaticResourceTrace + 1] = fields
    end
    return autoDiagnosticEmit(event, fields)
end
autoTailoring.collectTargets = function() return {} end
autoTailoring.collectResources = function() return {} end
autoTailoring.buildCandidates = function()
    scans = scans + 1
    return candidatesByScan[scans] or {}
end
expect(autoEnv.require("modelus-core/RestWork").canStart(player),
    "native automatic tailoring fixture models the 0.19.2 seated idle state")
autoTailoring.ticks = autoTailoring.POLL_INTERVAL - 1
autoTailoring.onPlayerUpdate(player)
local selectedTrace, queuedTrace
for _, fields in ipairs(automaticJobTrace) do
    if fields.phase == "selected" then selectedTrace = fields end
    if fields.phase == "queued" then queuedTrace = fields end
end
expect(selectedTrace and selectedTrace.item == autoClothing and selectedTrace.target == autoClothing
        and selectedTrace.targetWorn == nil
        and queuedTrace and queuedTrace.item == autoClothing and queuedTrace.target == autoClothing
        and queuedTrace.targetWorn == true,
    "native automatic trace carries protected garment identity and only queued event claims observed worn membership")
local nativeQueuedTrace
for _, line in ipairs(traceOutput) do
    if line:find("event=tailoring.job", 1, true) and line:find("phase=queued", 1, true)
            and line:find("itemId=74001", 1, true) then
        nativeQueuedTrace = line
    end
end
expect(nativeQueuedTrace and nativeQueuedTrace:find("type=Base.TestJacket", 1, true)
        and nativeQueuedTrace:find("targetWorn=true", 1, true),
    "serialized queued trace includes the fixture garment ID/type and the observed worn result")
local autoTransaction = runtime.transactions[player]
expect(autoTransaction and autoTransaction.kind == "tailoring" and autoTailoring.pending,
    "actual AutoTailoring dispatch enters the real Auto Tidy transaction")
actionQueue = nativeQueue.queues[player]
expect(autoTailoring.pending.removeAction and autoTailoring.pending.repairAction == nil
        and #autoTailoring.pending.actions == 1
        and nativeQueue.hasAction(autoTailoring.pending.removeAction),
    "automatic removal starts alone; its dependent repair is not pre-enqueued")
local firstRepair, observedFallback
while actionQueue.queue[1] do
    local action = actionQueue.queue[1]
    if action.isValidStart then expect(action:isValidStart(), "automatic native action start validation succeeds") end
    if action.modelusJob and action.modelusPending.removeAction ~= action and not action.modelusFallback then
        expect(autoClothing.patch == nil and autoFabric:getContainer() == root
                and autoThread.uses == 3,
            "post-removal repair starts against the removed-patch state with reserved materials untouched")
    end
    action:perform()
    if action.modelusJob and action.modelusPending.removeAction == action then
        expect(autoTailoring.pending ~= nil and autoTailoring.pending.repairAction == nil
                and actionQueue.queue[1] == nil and autoClothing.patch == originalPatch,
            "native removal perform advances with old patch intact and no dependent repair to reset the queue")
    end
    if action.modelusJob and action.modelusPending.removeAction ~= action and not action.modelusFallback then
        expect(autoClothing.patch == nil and autoFabric:getContainer() == root
                and autoThread.uses == 3,
            "native primary repair perform leaves garment and reserved resources unchanged before complete")
    end
    if action.complete then expect(action:complete() ~= false, "automatic native action completion succeeds") end
    if action.modelusJob and action.modelusPending.removeAction == action then
        local submittedRepair = autoTailoring.pending and autoTailoring.pending.repairAction
        expect(autoClothing.patch == nil and submittedRepair
                and actionQueue.queue[1] == submittedRepair
                and autoTransaction.tracked[submittedRepair]
                and autoTransaction.collectionClosed == true
                and runtime.transactions[player] == autoTransaction
                and autoTransaction.state == "running",
            "successful removal completion submits one repair under the original live Tidy transaction")
        local queuedCount = #actionQueue.queue
        local repeatedResult = action:complete()
        expect(repeatedResult == true and #actionQueue.queue == queuedCount
                and autoTailoring.pending.repairAction == submittedRepair,
            "repeated native removal completion cannot duplicate effects or its dependent repair")
    end
    if action.modelusJob and action.modelusPending.removeAction ~= action then
        local queuedCount = #actionQueue.queue
        expect(action:complete() == true and #actionQueue.queue == queuedCount,
            "repeated native repair completion cannot duplicate effects or a fallback stage")
        if not action.modelusFallback and autoTailoring.pending
                and autoTailoring.pending.fallbackAction then
            local submittedFallback = autoTailoring.pending.fallbackAction
            expect(actionQueue.queue[1] == submittedFallback
                    and autoTransaction.tracked[submittedFallback]
                    and runtime.transactions[player] == autoTransaction
                    and autoTransaction.state == "running",
                "post-effect padding continuation is queued and tracked under the same transaction")
        end
    end
    if action.modelusJob and not action.modelusFallback
            and action.clothing == autoClothing then
        firstRepair = action
        observedFallback = autoTailoring.pending and autoTailoring.pending.fallbackAction
    end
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
do
    local statesByPhase, resourcesByPhase = {}, {}
    for _, fields in ipairs(automaticStateTrace) do
        if fields.item == autoClothing then statesByPhase[fields.phase] = fields end
    end
    for _, fields in ipairs(automaticResourceTrace) do
        resourcesByPhase[fields.phase] = resourcesByPhase[fields.phase] or {}
        table.insert(resourcesByPhase[fields.phase], fields)
    end
    local selectedState = statesByPhase.selected
    local removedState = statesByPhase["after-remove"]
    local repairedState = statesByPhase["after-repair"]
    local fallbackState = statesByPhase["after-fallback"]
    expect(selectedState and selectedState.hole == false and selectedState.patched == true
            and selectedState.scratch == 1 and selectedState.bite == 1,
        "selected state captures the fixture's pre-native hole, patch, and protection values")
    expect(removedState and removedState.completed == true and removedState.hole == false
            and removedState.patched == false and removedState.scratch == 0 and removedState.bite == 0,
        "post-removal state proves native completion changed patch and observed protection from the selected state")
    expect(repairedState and repairedState.completed == true and repairedState.hole == false
            and repairedState.patched == false and repairedState.scratch == 0 and repairedState.bite == 0
            and repairedState.expectedScratch == 5 and repairedState.expectedBite == 2,
        "post-primary native repair state distinguishes observed protection from expected predictions")
    expect(fallbackState and fallbackState.completed == true and fallbackState.hole == false
            and fallbackState.patched == true and fallbackState.scratch == 5 and fallbackState.bite == 2
            and fallbackState.expectedScratch == 5 and fallbackState.expectedBite == 2,
        "post-fallback native completion reports actual patch defenses separately from matching predictions")

    local afterRemoveTrace, afterRepairTrace, afterFallbackTrace, postRepairResourceTrace
    local garmentTraceRef
    for index, line in ipairs(traceOutput) do
        if line:find("event=tailoring.state", 1, true)
                and line:find("phase=selected", 1, true)
                and line:find("itemId=74001", 1, true)
                and line:find("part=Torso_Upper", 1, true) then
            garmentTraceRef = line:match("item=(%d+)")
        end
        if line:find("event=tailoring.state", 1, true)
                and line:find("phase=after-remove", 1, true)
                and line:find("itemId=74001", 1, true)
                and line:find("part=Torso_Upper", 1, true)
                and line:find("partIndex=1", 1, true)
                and line:find("completed=true", 1, true)
                and line:find("hole=false", 1, true)
                and line:find("patched=false", 1, true)
                and line:find("scratch=0", 1, true)
                and line:find("bite=0", 1, true) then afterRemoveTrace = index end
        if line:find("event=tailoring.state", 1, true)
                and line:find("phase=after-repair", 1, true)
                and line:find("itemId=74001", 1, true)
                and line:find("part=Torso_Upper", 1, true)
                and line:find("completed=true", 1, true)
                and line:find("hole=false", 1, true)
                and line:find("patched=false", 1, true)
                and line:find("scratch=0", 1, true)
                and line:find("bite=0", 1, true)
                and line:find("expectedScratch=5", 1, true)
                and line:find("expectedBite=2", 1, true) then afterRepairTrace = index end
        if line:find("event=tailoring.state", 1, true)
                and line:find("phase=after-fallback", 1, true)
                and line:find("itemId=74001", 1, true)
                and line:find("part=Torso_Upper", 1, true)
                and line:find("completed=true", 1, true)
                and line:find("hole=false", 1, true)
                and line:find("patched=true", 1, true)
                and line:find("scratch=5", 1, true)
                and line:find("bite=2", 1, true)
                and line:find("expectedScratch=5", 1, true)
                and line:find("expectedBite=2", 1, true) then afterFallbackTrace = index end
        if line:find("event=tailoring.resource", 1, true)
                and line:find("phase=after-repair", 1, true)
                and line:find("role=fabric", 1, true)
                and line:find("type=Base.RippedSheets", 1, true) then
            local resourceRef = line:match("item=(%d+)")
            if resourceRef and resourceRef ~= garmentTraceRef then postRepairResourceTrace = index end
        end
    end
    local actualResources = resourcesByPhase["after-repair"] or {}
    local observedFabricResource = false
    for _, resource in ipairs(actualResources) do
        if resource.item == autoFabric then observedFabricResource = true end
    end
    expect(afterRemoveTrace and afterRepairTrace and afterFallbackTrace
            and afterRemoveTrace < afterRepairTrace and afterRepairTrace < afterFallbackTrace
            and garmentTraceRef and postRepairResourceTrace
            and afterRepairTrace < postRepairResourceTrace
            and observedFabricResource,
        "rendered records identify the realistic part, completed native states, and actual fabric resource in lifecycle order")
end
autoDiagnosticHelper.emit = autoDiagnosticEmit

local secondClothing, secondPart = newClothing()
local primaryReservedFabric = item("Base.RippedSheets", autoBag)
local primaryReservedThread = item("Base.Thread", autoBag, 3)
local unusedReservedFabric = item("Base.RippedSheets", autoNeedleBag)
local unusedReservedThread = item("Base.Thread", autoNeedleBag, 2)
wornClothing = secondClothing
local candidateWithoutFallback = {
    target = { clothing = secondClothing, part = secondPart, partIndex=1, patch = nil,
        oldPatch = nil, before = { scratch = 0, bite = 0 }, hole = true },
    fabric = primaryReservedFabric, thread = primaryReservedThread, needle = autoNeedle,
    secondFabric = unusedReservedFabric, secondThread = unusedReservedThread,
    material = { fabricType = "Cotton" }, removePatch = false,
    restoreFallback = false, repairHole = false, fullRestore = false, after={ scratch=5, bite=2 },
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
    action:perform()
    if action.complete then expect(action:complete() ~= false, "reserved-resource native action completes") end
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
assert(load(extractBaseActionMethod("forceStop"), "installed-ISBaseTimedAction-forceStop", "t", nativeEnv))()

-- Source-backed automatic worn guards use the installed removal/repair parents.
do
setup()
tidyEnv.ISRemovePatch = nativeRemoveClass
tidyEnv.ISRepairClothing = repairClass
autoEnv.ModelusAutoTailoring = {}
autoChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua"))
setfenv(autoChunk, autoEnv)
autoTailoring = autoChunk()
local sourceWorn
local function attachWornRegistry()
    player.getWornItems = function()
        local values = sourceWorn and { sourceWorn } or {}
        return { size=function() return #values end, getItemByIndex=function(_, index)
            return values[index + 1]
        end, getLocation=function() return "Torso_Upper" end }
    end
    player.setIsFarming = function() end
end
attachWornRegistry()
local function reloadNativeAutoTailoring()
    tidyEnv.ISRemovePatch = nativeRemoveClass
    tidyEnv.ISRepairClothing = repairClass
    autoEnv.ModelusAutoTailoring = {}
    local sourcePath = os.getenv("MODELUS_AUTO_TAILORING_SOURCE")
        or "mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua"
    autoChunk = assert(loadfile(sourcePath))
    setfenv(autoChunk, autoEnv)
    autoTailoring = autoChunk()
    attachWornRegistry()
end
local function nativeAutomaticJob(removal, fallback)
    local garment, garmentPart = newClothing()
    garment.id = 74100 + (removal and 10 or 0) + (fallback and 1 or 0)
    local patch = {
        getFabricType=function() return "Cotton" end,
        getScratchDefense=function() return 1 end,
        getBiteDefense=function() return 1 end,
    }
    if removal or fallback then garment.patch = patch; garment.hole = false end
    local firstFabric = item("Base.RippedSheets", root)
    local firstThread = item("Base.Thread", root, 3)
    local sourceNeedle = item("Base.Needle", root)
    local secondFabric = item("Base.RippedSheets", root)
    local secondThread = item("Base.Thread", root, 2)
    sourceWorn = garment
    local buildCalls = 0
    local job = {
        player=player, target={ clothing=garment, part=garmentPart, partIndex=1, patch=patch,
            oldPatch=patch, before={ scratch=1, bite=1 }, hole=not removal },
        fabric=firstFabric, thread=firstThread, needle=sourceNeedle,
        secondFabric=secondFabric, secondThread=secondThread,
        reservationItems={ firstFabric, firstThread, sourceNeedle, secondFabric, secondThread },
        material={ fabricType="Cotton" }, removePatch=removal, restoreFallback=fallback,
        repairHole=removal, fullRestore=false, after={ scratch=5, bite=2 },
    }
    autoTailoring.collectTargets = function() return {} end
    autoTailoring.collectResources = function() return {} end
    autoTailoring.buildCandidates = function()
        buildCalls = buildCalls + 1
        return { job }
    end
    autoTailoring.ticks = autoTailoring.POLL_INTERVAL - 1
    autoTailoring.onPlayerUpdate(player)
    local pending = autoTailoring.pending
    local queueForPlayer = nativeQueue.queues[player]
    return garment, job, pending, queueForPlayer, buildCalls
end

if os.getenv("MODELUS_AUTO_TAILORING_SOURCE") then
    setup()
    sourceWorn = nil
    reloadNativeAutoTailoring()
    local garment, _, pending, queueForPlayer = nativeAutomaticJob(true, false)
    local removeAction, prequeuedRepair = queueForPlayer.queue[1], queueForPlayer.queue[2]
    expect(removeAction and prequeuedRepair and pending
            and removeAction.modelusPending == pending
            and prequeuedRepair.modelusPending == pending,
        "baseline control confirms original production queues removal and dependent repair together")
    removeAction:perform()
    expect(#queueForPlayer.queue == 0 and garment.patch ~= nil
            and pending.phase ~= "repair",
        "baseline red: native removal perform validates against the old patch and resets/cancels the queued repair before complete")
    return assertions
end

setup()
sourceWorn = nil
reloadNativeAutoTailoring()
local nativeTraceHelper = tidyEnv.ModelusAutoTidyDiagnostics
local nativeTraceEmit = nativeTraceHelper.emit
nativeTraceHelper.emit = function(event, fields)
    local result = nativeTraceEmit(event, fields)
    if event == "tailoring.job" and fields and fields.phase == "selected" then
        sourceWorn = nil
    end
    return result
end
local rejectedNativeGarment, _, rejectedNativePending, rejectedNativeQueue =
    nativeAutomaticJob(false, false)
nativeTraceHelper.emit = nativeTraceEmit
local rejectedTransaction = runtime.transactions[player]
expect(rejectedNativeGarment and rejectedNativePending == nil and #rejectedNativeQueue.queue == 0
        and rejectedTransaction and rejectedTransaction.kind == "tailoring",
    "native automatic selection that loses worn membership before queueing creates no action or pending")
local rejectedNativeTrace
for _, line in ipairs(traceOutput) do
    if line:find("event=tailoring.job", 1, true)
            and line:find("phase=rejected", 1, true)
            and line:find("reason=target-not-worn", 1, true)
            and line:find("itemId=" .. tostring(rejectedNativeGarment.id), 1, true) then
        rejectedNativeTrace = line
    end
end
expect(rejectedNativeTrace and rejectedNativeTrace:find("type=Base.TestJacket", 1, true)
        and rejectedNativeTrace:find("targetWorn=false", 1, true),
    "native rejected trace records the garment ID/type and fresh negative worn observation")
runtime.update(player)
expect(runtime.transactions[player] == nil,
    "empty native transaction from stale queue rejection retires without actions")

setup()
sourceWorn = nil
reloadNativeAutoTailoring()
local nativeLostRemoval, _, nativeRemovalPending, nativeRemovalQueue, nativeRemovalBuildCalls =
    nativeAutomaticJob(true, false)
local nativeRemoveAction = nativeRemovalQueue.queue[1]
expect(nativeRemoveAction and nativeRemoveAction.modelusJob
        and nativeRemoveAction:isValidStart(),
    "automatic removal is derived from installed ISRemovePatch and validates while currently worn "
        .. tostring(nativeRemoveAction ~= nil) .. "/" .. tostring(nativeRemoveAction and nativeRemoveAction:isValidStart())
        .. "/" .. tostring(nativeRemovalPending ~= nil) .. "/" .. tostring(#nativeRemovalQueue.queue)
        .. "/" .. tostring(sourceWorn ~= nil) .. "/" .. tostring(runtime.transactions[player])
        .. "/" .. tostring(nativeRemovalBuildCalls) .. "/" .. tostring(autoTailoring.suspended)
        .. "/" .. tostring(autoTailoring.ticks))
nativeRemoveAction:start()
sourceWorn = nil
local patchBeforeNativeReject = nativeLostRemoval.patch
expect(nativeRemoveAction:complete() == false and nativeLostRemoval.patch == patchBeforeNativeReject
        and nativeLostRemoval.hole == false and nativeRemovalPending ~= nil
        and autoTailoring.pending == nil,
    "installed ISRemovePatch.complete is suppressed after worn loss without removing its patch")
runtime.abort(player, "native-lost-worn-removal")
nativeRemovalQueue:resetQueue()
runtime.update(player)
expect(runtime.transactions[player] == nil,
    "native lost-worn removal cancellation retires under the existing Runtime abort rules")

setup()
sourceWorn = nil
reloadNativeAutoTailoring()
local nativeLostBeforeStart, _, nativeStartPending, nativeStartQueue =
    nativeAutomaticJob(true, false)
local nativeStartRemoval = nativeStartQueue.queue[1]
expect(nativeStartRemoval and nativeStartRemoval:isValidStart(),
    "native removal action passes start validation before its worn registry changes")
sourceWorn = nil
nativeStartRemoval.action = {
    forceStop = function() nativeStartQueue:resetQueue() end,
}
expect(not nativeStartRemoval:isValidStart(),
    "installed-source-derived removal rejects its exact garment after worn membership is lost")
nativeStartRemoval:start()
local nativeStartTransaction = runtime.transactions[player]
expect(nativeLostBeforeStart.patch ~= nil and nativeLostBeforeStart.hole == false
        and autoTailoring.pending == nil and #nativeStartQueue.queue == 0
        and nativeStartPending ~= nil and nativeStartTransaction ~= nil,
    "native forceStop/reset cancels the stale removal without parent effects or unrelated queue-survival assumptions: "
        .. tostring(nativeLostBeforeStart.patch ~= nil) .. "/" .. tostring(nativeLostBeforeStart.hole == false)
        .. "/" .. tostring(autoTailoring.pending == nil) .. "/" .. tostring(#nativeStartQueue.queue)
        .. "/" .. tostring(nativeStartPending ~= nil) .. "/" .. tostring(nativeStartTransaction ~= nil))
runtime.update(player)
expect(runtime.transactions[player] == nil,
    "native lost-before-start queue reset retires its aborted transaction")

setup()
sourceWorn = nil
reloadNativeAutoTailoring()
local nativeLostRepair, _, nativeRepairPending, nativeRepairQueue =
    nativeAutomaticJob(false, false)
local nativeRepairActionForLoss = nativeRepairQueue.queue[1]
expect(nativeRepairActionForLoss and nativeRepairActionForLoss:isValidStart(),
    "automatic repair is valid with the exact target identity currently worn")
nativeRepairActionForLoss:start()
sourceWorn = nil
local lostRepairFabric, lostRepairThread = nativeRepairActionForLoss.fabric,
    nativeRepairActionForLoss.thread
local lostRepairUses, lostRepairHole, lostRepairPatch = lostRepairThread.uses,
    nativeLostRepair.hole, nativeLostRepair.patch
expect(nativeRepairActionForLoss:complete() == false
        and nativeLostRepair.hole == lostRepairHole and nativeLostRepair.patch == lostRepairPatch
        and lostRepairFabric:getContainer() == root and lostRepairThread.uses == lostRepairUses,
    "installed repair complete effects are suppressed after worn loss without fabric/thread/XP effects")
runtime.abort(player, "native-lost-worn-repair")
nativeRepairQueue:resetQueue()
runtime.update(player)
expect(runtime.transactions[player] == nil and nativeRepairPending ~= nil
        and autoTailoring.pending == nil,
    "native lost-worn repair cancellation retires without synthesizing restoration")

setup()
sourceWorn = nil
reloadNativeAutoTailoring()
local nativeLostFallback, _, nativeFallbackPending, nativeFallbackQueue =
    nativeAutomaticJob(true, true)
local nativeUpgradeRemoval = nativeFallbackQueue.queue[1]
expect(nativeUpgradeRemoval and nativeUpgradeRemoval:isValidStart(),
    "native fallback fixture starts with a valid worn upgrade-removal action")
nativeUpgradeRemoval:start()
nativeUpgradeRemoval:perform()
local nativeRemovalComplete = nativeUpgradeRemoval:complete()
local nativeRemovalLogs = {}
for index = math.max(1, #traceOutput - 6), #traceOutput do
    nativeRemovalLogs[#nativeRemovalLogs + 1] = traceOutput[index]
end
expect(nativeRemovalComplete ~= false and nativeLostFallback.patch == nil,
    "installed removal source completes after perform while worn before testing its repair fallback: result="
        .. tostring(nativeRemovalComplete) .. " patch=" .. tostring(nativeLostFallback.patch)
        .. " pending=" .. tostring(autoTailoring.pending ~= nil)
        .. " suspended=" .. tostring(autoTailoring.suspended)
        .. " logs=" .. table.concat(nativeRemovalLogs, " || "))
local nativePrimaryRepair = nativeFallbackQueue.queue[1]
expect(nativePrimaryRepair and nativePrimaryRepair.modelusJob
        and not nativePrimaryRepair.modelusFallback,
    "native queue advances from removal into the primary repair")
sourceWorn = nil
local nativeQueueSizeBeforeFallbackPerform = #nativeFallbackQueue.queue
local originalNativeAddAfter = nativeQueue.addAfter
local nativeAddAfterCalls = 0
nativeQueue.addAfter = function(...)
    nativeAddAfterCalls = nativeAddAfterCalls + 1
    return originalNativeAddAfter(...)
end
nativePrimaryRepair:perform()
nativeQueue.addAfter = originalNativeAddAfter
local stalePrimaryFabric = nativePrimaryRepair.fabric:getContainer()
local stalePrimaryUses = nativePrimaryRepair.thread.uses
expect(nativePrimaryRepair:complete() == false and nativeFallbackPending.fallbackAction == nil
        and nativeAddAfterCalls == 0 and #nativeFallbackQueue.queue <= nativeQueueSizeBeforeFallbackPerform
        and not nativeFallbackPending.job.target.clothing.patch
        and nativePrimaryRepair.fabric:getContainer() == stalePrimaryFabric
        and nativePrimaryRepair.thread.uses == stalePrimaryUses,
    "native repair completion after worn loss requests no fallback or applies parent effects")
runtime.abort(player, "native-lost-worn-fallback")
nativeFallbackQueue:resetQueue()
runtime.update(player)
expect(runtime.transactions[player] == nil,
    "lost-worn native fallback transaction retires through ordinary cancellation")

end
tidyEnv.ISRemovePatch = removeClass
autoEnv.ModelusAutoTailoring = {}
autoChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua"))
setfenv(autoChunk, autoEnv)
autoTailoring = autoChunk()
autoTailoring.collectTargets = function() return {} end
autoTailoring.collectResources = function() return {} end
autoTailoring.buildCandidates = function()
    scans = scans + 1
    return candidatesByScan[scans] or {}
end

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

do
    setup()
    local source = newBag("batch origin")
    local a, b, c, outsider = item("Base.Nail", source), item("Base.Nail", source),
        item("Base.Nail", source), item("Base.Nail", source)
    for _, value in ipairs({a, b, c, outsider}) do
        function value:getWeight() return 0.05 end
        function value:getCount() return 1 end
        function value:isUnwanted() return false end
    end
    tidyEnv.round = transferEnv.round
    local transfers = tidyEnv.require("modelus-core/InventoryTransfers")
    local function makeBatch(values)
        local index = 1
        local function record(value)
            return {item=value, source=source, destination=root, eligible=function() return true end}
        end
        return transfers.newGuardedBatch(player, record(values[1]), function()
            index = index + 1
            if values[index] then return record(values[index]) end
        end, function() return true end)
    end
    local batch, records = makeBatch({a, b, c})
    expect(batch and #records == 3, "explicit real-native batch admits three original items")
    expect(batch:setOnComplete(function() error("sealed callback") end) == false
        and batch.onCompleteFunc == nil, "sealed batch rejects onComplete registration")
    local tx
    runtime.withOperation(player, "tailoring", nil, nil, function()
        tx = runtime.context
        expect(nativeQueue.add(batch) ~= nil, "transaction submits batch through queue hook")
        runtime.observeAction(batch)
    end)
    b.getWeight = function() return 1 end
    batch:perform()
    expect(batch.item == c and a:getContainer() == root and c:getContainer() == root
        and b:getContainer() == source and outsider:getContainer() == source,
        "invalid middle member does not block the last native transfer")
    expect(tx.origins[a] and tx.origins[a].container == source
        and tx.origins[c] and tx.origins[c].container == source
        and not tx.origins[b] and not tx.origins[outsider],
        "batch commits each moved identity to its physical source, independent of final self.item")
    runtime.update(player)
    local returns = {}
    for _, action in ipairs(tx.restoreActions or {}) do
        returns[action.item] = action
        expect(not action:canMergeAction({}) and action.onCompleteFunc == nil,
            "legacy return remains nonmergeable without an injected onComplete")
    end
    expect(returns[a] and returns[c] and not returns[b] and not returns[outsider],
        "only moved batch members receive guarded returns")
    while queue.queue[1] do
        local action = queue.queue[1]
        action:perform()
        queue:onCompleted(action)
    end
    runtime.update(player)
    expect(a:getContainer() == source and c:getContainer() == source,
        "guarded returns restore both originals to their source")

    setup()
    source = newBag("rejected batch origin")
    local shared, exclusive = item("Base.Nail", source), item("Base.Nail", source)
    for _, value in ipairs({shared, exclusive}) do
        function value:getWeight() return 0.05 end
        function value:getCount() return 1 end
        function value:isUnwanted() return false end
    end
    local rejected = makeBatch({shared, exclusive})
    expect(rejected ~= nil, "rejected fixture constructs a batch")
    local originalAddAfter = runtime.queueOriginals.addAfter
    runtime.queueOriginals.addAfter = function() return nil end
    runtime.withOperation(player, "tailoring", nil, nil, function()
        tx = runtime.context
        local other = nativeTransferUtil.newInventoryTransferAction(player, shared, source, root)
        runtime.observeAction(other)
        expect(tx.pendingOrigins[shared] ~= nil, "other observed action owns a shared pending origin")
        expect(nativeQueue.addAfter(other, rejected) == nil, "first batch addAfter is rejected")
        expect(tx.pendingOrigins[shared] ~= nil and tx.pendingOrigins[exclusive] == nil,
            "rejected batch clears only its exclusive pending origin")
    end)
    runtime.queueOriginals.addAfter = originalAddAfter
    runtime.abort(player, "rejected-batch-cleanup")
    queue.queue = {}
    runtime.update(player)
    expect(not tx.origins[shared] and not tx.origins[exclusive], "aborted observation commits no origins")
end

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
local function runNativeFallback(traceEnabled, loseWornBeforeFallbackStart, rejectFallbackAdd)
    setup()
    autoTailoring.pending = nil
    autoTailoring.suspended = false
    autoTailoring.ticks = 0
    expect(runtime.transactions[player] == nil,
        "fallback characterization begins after the prior native operation retires")
    tidyEnv.ModelusAutoTidyDiagnostics.enabled = traceEnabled
    local traceStart = #traceOutput
    local emitted = {}
    local helper = tidyEnv.ModelusAutoTidyDiagnostics
    local originalEmit = helper.emit
    helper.emit = function(event, fields)
        if event == "tailoring.fallback" or event == "tailoring.stage" or event == "queue.result" then
            emitted[#emitted + 1] = { event=event, fields=fields }
        end
        return originalEmit(event, fields)
    end
    local primaryBag = container("fallback primary resources")
    local reservedBag = container("fallback second resources")
    bags[#bags + 1] = primaryBag
    bags[#bags + 1] = reservedBag
    local clothing, part = newClothing()
    clothing.id = traceEnabled and 74201 or 74202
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
    local currentWorn = clothing
    player.getWornItems = function()
        return { size=function() return 1 end,
            getItemByIndex=function(_, index) return index == 0 and currentWorn or nil end,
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
    removeAction:perform()
    local removalResult = removeAction:complete()
    expect(removalResult ~= false,
        "native removal completion establishes the post-removal primary repair: result="
            .. tostring(removalResult) .. " phase=" .. tostring(autoTailoring.pending and autoTailoring.pending.phase)
            .. " suspended=" .. tostring(autoTailoring.suspended)
            .. " tx=" .. tostring(transaction.state) .. "/" .. tostring(transaction.abortReason)
            .. " queued=" .. tostring(#queue.queue))
    local primaryRepair = queue.queue[1]
    expect(primaryRepair and primaryRepair.modelusJob
        and primaryRepair.modelusJob.target.clothing == clothing
        and clothing.patch == nil and clothing.hole == false,
        "native remove perform advances to the primary repair before its completion")
    local timeline = { "primary-perform" }
    primaryRepair:perform()
    local pending = autoTailoring.pending
    expect(pending and pending.fallbackAction == nil and #queue.queue == 0,
        "primary perform does not enqueue fallback before native primary effects")
    local queueAfterPerform = #queue.queue
    local txAfterPerform = transaction.state
    local effectsBeforeComplete = {
        patch=clothing.patch,
        primaryFabric=primaryFabric:getContainer(),
        primaryUses=primaryThread.uses,
        secondUses=secondThread.uses,
    }
    timeline[#timeline + 1] = "primary-complete"
    local originalNativeAdd
    if rejectFallbackAdd then
        originalNativeAdd = nativeQueue.add
        nativeQueue.add = function(action, ...)
            if action and action.modelusFallback then return nil end
            return originalNativeAdd(action, ...)
        end
    end
    local primaryCompleteResult = primaryRepair:complete()
    if rejectFallbackAdd then nativeQueue.add = originalNativeAdd end
    if rejectFallbackAdd then
        local rejectedReason = false
        for _, record in ipairs(emitted) do
            local fields = record.fields or {}
            if record.event == "tailoring.stage" and fields.phase == "fallback"
                    and fields.accepted == false and fields.reason == "enqueue-rejected" then
                rejectedReason = true
            end
        end
        expect(primaryCompleteResult == false and rejectedReason,
            "rejected continuation reports enqueue-rejected on the stage record itself")
        helper.emit = originalEmit
        runtime.update(player)
        return { rejectedReasonObserved=rejectedReason, completionRejected=primaryCompleteResult == false }
    end
    expect(primaryCompleteResult ~= false,
        "primary native repair completes before fallback eligibility is evaluated")
    local fallback = pending and pending.fallbackAction
    local addAfterAccepted = fallback ~= nil
    local nextAction = queue.queue[1]
    if loseWornBeforeFallbackStart then
        expect(fallback and nextAction == fallback,
            "native fallback is queued while its exact target is still worn")
        local completedPatch = clothing.patch
        local completedSecondFabric = secondFabric:getContainer()
        local completedSecondUses = secondThread.uses
        local completedUseCount = useCount
        currentWorn = nil
        fallback.action = { forceStop = function() queue:resetQueue() end }
        expect(not fallback:isValidStart(),
            "installed-source-derived fallback rejects its exact garment after worn membership is lost")
        fallback:start()
        expect(fallback:complete() == false and clothing.patch == completedPatch
                and secondFabric:getContainer() == completedSecondFabric
                and secondThread.uses == completedSecondUses and useCount == completedUseCount,
            "stale queued native fallback causes no additional patch, fabric, thread, or parent completion effect")
        runtime.update(player)
        expect(runtime.transactions[player] == nil and autoTailoring.pending == nil,
            "stale queued native fallback retires through native reset and ordinary Runtime cancellation")
        helper.emit = originalEmit
        return { rejectedAfterQueue=true }
    end
    local fallbackEventObserved, addAfterResultObserved, fallbackIdentityObserved = false, false, false
    local acceptedReasonObserved = false
    for _, record in ipairs(emitted) do
        local fields = record.fields or {}
        if record.event == "tailoring.stage" and fields.phase == "fallback"
                and fields.accepted == true then
            fallbackEventObserved = true
            fallbackIdentityObserved = fields.item == clothing and fields.targetWorn == true
            if fields.reason == "enqueue-accepted" then acceptedReasonObserved = true end
        end
        if record.event == "queue.result" and fields.method == "add"
                and fields.accepted == true and fields.membership == true then
            addAfterResultObserved = true
        end
    end
    for index = traceStart + 1, #traceOutput do
        local line = traceOutput[index]
        if line:find("event=tailoring.stage", 1, true)
                and line:find("phase=fallback", 1, true)
                and line:find("accepted=true", 1, true) then
            fallbackEventObserved = true
            if line:find("reason=enqueue-accepted", 1, true) then acceptedReasonObserved = true end
            if line:find("itemId=74201", 1, true)
                    and line:find("type=Base.TestJacket", 1, true)
                    and line:find("targetWorn=true", 1, true) then
                fallbackIdentityObserved = true
            end
        end
        if line:find("event=queue.result", 1, true)
                and line:find("method=add", 1, true)
                and line:find("accepted=true", 1, true)
                and line:find("membership=true", 1, true) then
            addAfterResultObserved = true
        end
    end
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
        fallbackIdentityObserved=fallbackIdentityObserved,
        acceptedReasonObserved=acceptedReasonObserved,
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
do
local fallbackTraceOn = runNativeFallback(true)
local fallbackTraceOff = runNativeFallback(false)
local lostQueuedFallback = runNativeFallback(true, true)
local rejectedContinuation = runNativeFallback(true, false, true)
tidyEnv.ModelusAutoTidyDiagnostics.enabled = true
expect(lostQueuedFallback.rejectedAfterQueue,
    "native queued-fallback loss scenario executes independently of the tracing comparisons")
expect(rejectedContinuation.rejectedReasonObserved and rejectedContinuation.completionRejected,
    "rejected enqueue reason is verified independently of queue.result records")
expect(fallbackTraceOn.addAfterAccepted and fallbackTraceOn.fallbackTracked
    and fallbackTraceOn.fallbackQueued and fallbackTraceOn.effectsBeforeComplete
    and fallbackTraceOn.effectsAfterComplete
    and fallbackTraceOn.fallbackEventObserved and fallbackTraceOn.fallbackIdentityObserved
    and fallbackTraceOn.addAfterResultObserved and fallbackTraceOn.acceptedReasonObserved
    and fallbackTraceOn.timeline == "primary-perform,primary-complete",
    "native primary completion submits fallback only after primary native effects: "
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
end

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
expect(unavailableGates == 1 and busyGates == 0,
    "player-unavailable gate is emitted once; RestWork rejects a busy queue before the busy-queue trace gate")

for _, event in ipairs({ "install", "tailoring.gate", "tailoring.job", "tailoring.poll",
        "transaction.begin", "transaction.close", "transaction.wait", "restore.submit" }) do
    local observed = false
    for _, line in ipairs(traceOutput) do
        if line:find("event=" .. event, 1, true) then observed = true; break end
    end
    expect(observed, "tailoring scenarios emit required diagnostic event " .. event)
end

setup()
local threadSourceA = newBagHolder("native repair thread source")
local threadSourceB = newBagHolder("native consolidation target source")
local needleSource = newBagHolder("native repair needle source")
local repairThread = item("Base.Thread", threadSourceA, 1)
repairThread.nativeClass, repairThread.finalUse = "DrainableComboItem", true
local needle = item("Base.Needle", needleSource)
local donor = item("Base.Thread", threadSourceA, 0.25)
local target = item("Base.Thread", threadSourceB, 0.65)
for _, spool in ipairs({ donor, target }) do
    spool.nativeClass, spool.mergeable = "DrainableComboItem", true
    spool.setUsedDelta = function(self, quantity) self.uses = quantity end
    spool.UseAndSync = function(self)
        if self.container then self.container.items[self] = nil end
        self.container, self.uses = nil, 0
    end
end
local cloth, clothPart = newClothing()
local fabric = item("Base.RippedSheets", root)
local repairReturns = { menu.repairClothing(player, cloth, clothPart, fabric, repairThread, needle) }
local repairTransaction = runtime.transactions[player]
expect(repairTransaction and repairTransaction.kind == "tailoring"
        and repairReturns[1] == nil and #queue.queue == 3,
    "installed native manual repair starts a real Tidy transaction with nested thread and needle preparation")
actionQueue = nativeQueue.queues[player]
local repairTransferCount = 0
while actionQueue.queue[1] and actionQueue.queue[1].item do
    local transfer = actionQueue.queue[1]
    transfer:perform()
    actionQueue:onCompleted(transfer)
    repairTransferCount = repairTransferCount + 1
end
expect(repairTransferCount == 2 and repairTransaction.origins[repairThread]
        and repairTransaction.origins[needle],
    "installed transfers commit exact thread and needle origins before repair")
local nativeRepairAction = actionQueue.queue[1]
expect(nativeRepairAction and nativeRepairAction:isValid(),
    "native manual repair remains valid for the unworn test garment")
nativeRepairAction.setActionAnim = function() end
player.playSound = function() return nil end
player.resetModel = function() end
nativeRepairAction:start()
nativeRepairAction:perform()
expect(cloth.patch == nil and repairThread.uses == 1 and needle:getContainer() == root,
    "installed repair perform advances before completion and has no premature garment/material effect")
expect(nativeRepairAction:complete() == true and cloth.patch ~= nil
        and repairThread:getContainer() == nil,
    "installed native completion repairs the unworn garment and consumes its exact one-use thread")
actionQueue:onCompleted(nativeRepairAction)
local consolidation = tidyEnv.require("auto-consolidate/AutoConsolidate")
consolidation.POLL_INTERVAL = 1
consolidation.ticks = 0
local queueBeforeYield, traceBeforeYield = #actionQueue.queue, #traceOutput
consolidation.onPlayerUpdate(player)
expect(#actionQueue.queue == queueBeforeYield and repairTransaction.state == "running"
        and not repairTransaction.superseded,
    "native completion/queue-idle window does not accept an out-of-context consolidation insertion")
runtime.update(player)
expect(repairTransaction.state == "restoring" and #actionQueue.queue == 1,
    "real Runtime submits native needle restoration before consolidation")
consolidation.onPlayerUpdate(player)
expect(#actionQueue.queue == 1 and runtime.transactions[player] == repairTransaction,
    "native consolidation remains blocked while repair restoration action is queued")
local nativeNeedleReturn = actionQueue.queue[1]
nativeNeedleReturn:isValid()
nativeNeedleReturn:perform()
actionQueue:onCompleted(nativeNeedleReturn)
runtime.update(player)
expect(runtime.transactions[player] == nil and needle:getContainer() == needleSource
        and repairThread:getContainer() == nil,
    "native repair retires after returning its surviving needle and does not recreate consumed thread")
local abortsBeforeConsolidation = 0
for index = traceBeforeYield + 1, #traceOutput do
    if traceOutput[index]:find("event=transaction.abort", 1, true) then
        abortsBeforeConsolidation = abortsBeforeConsolidation + 1
    end
end
expect(abortsBeforeConsolidation == 0,
    "no external-insertion abort is emitted for the completed native repair operation")

expect(consolidation.queuePair(player, donor, target),
    "installed-source Auto Consolidate begins after repair restoration retires")
local consolidationTransaction = runtime.transactions[player]
expect(consolidationTransaction and consolidationTransaction.kind == "consolidation"
        and #actionQueue.queue == 3,
    "real native queue owns both preparation transfers and one eager consolidation action "
        .. tostring(consolidationTransaction and consolidationTransaction.kind) .. "/"
        .. tostring(#actionQueue.queue) .. "/" .. tostring(consolidation.pending and consolidation.pending.phase)
        .. "/" .. tostring(consolidationTransaction and consolidationTransaction.abortReason))
local nativeDonorTransfer, nativeTargetTransfer =
    actionQueue.queue[1], actionQueue.queue[2]
nativeDonorTransfer:perform()
actionQueue:onCompleted(nativeDonorTransfer)
nativeTargetTransfer:perform()
actionQueue:onCompleted(nativeTargetTransfer)
expect(consolidationTransaction.origins[donor].container == threadSourceA
        and consolidationTransaction.origins[target].container == threadSourceB,
    "installed native preparation commits each exact spool container")
local nativeConsolidateAction = actionQueue.queue[1]
expect(nativeConsolidateAction and nativeConsolidateAction:isValid(),
    "installed ISConsolidateDrainable remains valid after the final native preparation transfer")
nativeConsolidateAction:start()
nativeConsolidateAction.getJobDelta = function() return 1 end
nativeConsolidateAction:update()
expect(donor.uses == 0 and target.uses == 0.9,
    "installed native update applies the captured quantity transfer, not during enqueue")
nativeConsolidateAction:perform()
expect(nativeConsolidateAction:complete() == true and donor:getContainer() == nil,
    "installed native perform advances before complete and native completion consumes the depleted donor")
actionQueue:onCompleted(nativeConsolidateAction)
runtime.update(player)
expect(consolidationTransaction.state == "restoring" and #actionQueue.queue == 1,
    "native consolidation settles before Runtime submits exact-origin return action")
local nativeTargetReturn = actionQueue.queue[1]
nativeTargetReturn:isValid()
nativeTargetReturn:perform()
actionQueue:onCompleted(nativeTargetReturn)
runtime.update(player)
expect(runtime.transactions[player] == nil and target:getContainer() == threadSourceB
        and donor:getContainer() == nil and needle:getContainer() == needleSource,
    "native restoration returns surviving target and needle without recreating depleted donor")
local managedKindObserved, successfulReturnObserved = false, false
for _, line in ipairs(traceOutput) do
    if line:find("event=operation.entry", 1, true) and line:find("kind=consolidation", 1, true) then
        managedKindObserved = true
    end
    if line:find("event=restore.observed", 1, true)
            and line:find("observation=at-origin", 1, true) then
        successfulReturnObserved = true
    end
end
expect(managedKindObserved and successfulReturnObserved,
    "native-source trace distinguishes consolidation operation and actual at-origin restoration observation")

setup()
local invalidDonorSource = newBagHolder("invalid native donor source")
local invalidTargetSource = newBagHolder("valid native target source")
local invalidDonor = item("Base.Thread", invalidDonorSource, 0.25)
local invalidTarget = item("Base.Thread", invalidTargetSource, 0.65)
for _, spool in ipairs({ invalidDonor, invalidTarget }) do
    spool.nativeClass, spool.mergeable = "DrainableComboItem", true
    spool.setUsedDelta = function(self, quantity) self.uses = quantity end
    spool.UseAndSync = function(self)
        if self.container then self.container.items[self] = nil end
        self.container, self.uses = nil, 0
    end
end
consolidation.pending = nil
consolidation.ticks = 0
expect(consolidation.queuePair(player, invalidDonor, invalidTarget),
    "invalid native preparation fixture submits the managed pair request")
local invalidTransaction = runtime.transactions[player]
actionQueue = nativeQueue.queues[player]
expect(invalidTransaction and invalidTransaction.kind == "consolidation"
        and #actionQueue.queue == 3,
    "invalid native transfer is tracked inside one consolidation operation")
local invalidPreparation = actionQueue.queue[1]
local invalidSourceContainer = invalidPreparation.srcContainer
invalidSourceContainer.items[invalidDonor] = nil
invalidDonor.container = nil
expect(not invalidPreparation:isValid(),
    "installed native transfer validity rejects a donor removed from its captured source")
local invalidTraceStart = #traceOutput
actionQueue:resetQueue()
expect(invalidTransaction.state == "aborted" and invalidTransaction.abortReason ~= nil
        and invalidDonor:getContainer() == nil and invalidTarget:getContainer() == invalidTargetSource
        and invalidTarget.uses == 0.65 and consolidation.pending == nil,
    "native reset after invalid preparation aborts without inventing movement or consolidation effects")
runtime.update(player)
expect(runtime.transactions[player] == nil,
    "invalid-transfer transaction retires under ordinary Runtime cancellation rules")
local invalidRestoreSubmitted = false
for index = invalidTraceStart + 1, #traceOutput do
    if traceOutput[index]:find("event=restore.submit", 1, true) then
        invalidRestoreSubmitted = true
    end
end
expect(not invalidRestoreSubmitted,
    "uncommitted invalid transfer produces no synthetic restoration submission")

;(function()
    local tokens = setmetatable({}, { __index = function(t, key)
        local value = {}; rawset(t, key, value); return value
    end })
    tidyEnv.ItemBodyLocation, tidyEnv.ItemTag = tokens, { WEARABLE = {}, REPLACE_PRIMARY = {} }
    local slot = { multi = false }
    function slot:setMultiItem(value) self.multi = value end
    function slot:isMultiItem() return self.multi end
    local group = {}
    function group:getOrCreateLocation() return slot end
    function group:getLocation() return slot end
    tidyEnv.BodyLocations = { getGroup = function() return group end }
    tidyEnv.Events.OnGameBoot = { Add = function() end, Remove = function() end }
    tidyEnv.Events.OnGameStart.Remove = function() end
    tidyEnv.getSpecificPlayer = function() return nil end
    tidyEnv.getCell = function() return {} end
    tidyEnv.triggerEvent = function() end
    tidyEnv.getPlayerInventory = function() return { refreshBackpacks = function() end } end
    tidyEnv.ISBaseObject = nativeEnv.ISBaseObject
    local priorRequire = tidyEnv.require
    tidyEnv.require = function(name)
        if name == "ISBaseObject" then return end
        return priorRequire(name)
    end
    for _, name in ipairs({ "ISWearClothing", "ISUnequipAction", "ISEquipWeaponAction", "ISTransferAction" }) do
        loadNative("shared/TimedActions/" .. name .. ".lua", tidyEnv)
    end
    local adapter = tidyEnv.require("modelus-core/SatchelWear")
    local specialTypes = {
        ["Base.Bag_Satchel_Medical"] = true, ["Base.Bag_Satchel_Military"] = true,
        ["Base.Bag_Satchel_Fishing"] = true,
    }
    expect(adapter.install({ specialTypes = specialTypes, maxWorn = 2 }),
        "real satchel adapter installs with real timed-action classes")
    tidyEnv.getSpecificPlayer = function(index) return index == 0 and player or nil end
    local origins = tidyEnv.require("auto-tidy/AutoTidyOrigins")
    local actions = tidyEnv.require("auto-tidy/AutoTidyActions")
    local function fixture()
        setup()
        local worn = { entries = {}, unreadable = false }
        function worn:size() if self.unreadable then error("unreadable") end; return #self.entries end
        function worn:getItemByIndex(index) return self.entries[index + 1] and self.entries[index + 1].item end
        function worn:getLocation(value)
            for _, entry in ipairs(self.entries) do if entry.item == value then return entry.location end end
        end
        function worn:getBodyLocationGroup() return group end
        function worn:remove(value)
            for index, entry in ipairs(self.entries) do
                if entry.item == value then table.remove(self.entries, index); return end
            end
        end
        function worn:setItem(location, value)
            self:remove(value)
            if not slot.multi then
                for index = #self.entries, 1, -1 do
                    if self.entries[index].location == location then table.remove(self.entries, index) end
                end
            end
            if value then self.entries[#self.entries + 1] = { location = location, item = value } end
        end
        player.getWornItems = function() return worn end
        player.getWornItem = function(_, location)
            for _, entry in ipairs(worn.entries) do if entry.location == location then return entry.item end end
        end
        player.setWornItem = function(_, location, value) worn:setItem(location, value) end
        player.removeFromHands = function() return true end
        player.onWornItemsChanged = function() end
        player.getCell = function() return { addToProcessItems = function() end } end
        player.getHumanVisual = function() return { getHairModel = function()
            return { contains = function() return false end }
        end } end
        local function bag(name, location)
            local value = item(name, root)
            value.nativeClass = "InventoryContainer"
            value.isBroken = function(self) return self.broken == true end
            value.canBeEquipped = function() return location or tokens.SATCHEL end
            value.IsInventoryContainer = function() return true end
            value.IsClothing = function() return false end
            value.getClothingItem = function() return nil end
            return value
        end
        return worn, bag
    end
    local function transaction(worn, mutation, beforeMutation)
        local tx, operation
        runtime.withOperation(player, "tailoring", nil, nil, function()
            tx = runtime.context
            operation = { character = player, complete = function()
                if mutation then mutation() end
                return true
            end }
            queue.queue, queue.current = { operation }, operation
            runtime.observeAction(operation)
        end)
        if beforeMutation then beforeMutation() end
        operation:complete()
        queue.queue, queue.current = {}, nil
        return tx
    end
    local worn, bag = fixture()
    local a, b = bag("Base.Bag_Satchel_Medical"), bag("Base.Bag_Satchel_Fishing")
    worn:setItem(tokens.SATCHEL, a); worn:setItem(tokens.SATCHEL, b)
    local snap = origins.snapshotEquipment(player)
    expect(snap.worn[tokens.SATCHEL][a] and snap.worn[tokens.SATCHEL][b]
        and snap.wornOrder[1].item == a and snap.wornOrder[2].item == b
        and snap.wornLocations[a] == tokens.SATCHEL and snap.wornLocations[b] == tokens.SATCHEL,
        "snapshot preserves two exact ordered satchel identities")
    local tx = transaction(worn, function() worn:remove(b) end)
    expect(tx.equipment.worn[tokens.SATCHEL] ~= tx.expectedEquipment.worn[tokens.SATCHEL]
        and tx.expectedEquipment.worn[tokens.SATCHEL][a]
        and not tx.expectedEquipment.worn[tokens.SATCHEL][b]
        and tx.equipment.worn[tokens.SATCHEL][b], "owned removal retains A and deep copies original set")
    local restore = actions.buildRestoration(player, tx)
    expect(#restore == 1 and restore[1].item == b, "single missing original queues exact B")
    expect(restore[1]:complete() == true and worn:getLocation(a) == tokens.SATCHEL
        and worn:getLocation(b) == tokens.SATCHEL, "real wear restores B without displacing A")

    worn, bag = fixture()
    a, b = bag("Base.Bag_Satchel_Medical"), bag("Base.Bag_Satchel_Fishing")
    worn:setItem(tokens.SATCHEL, a); worn:setItem(tokens.SATCHEL, b)
    tx = transaction(worn)
    expect(#actions.buildRestoration(player, tx) == 0, "unchanged pair queues no wear")
    tx.expectedEquipment.worn[tokens.SATCHEL][a] = nil
    expect(tx.equipment.worn[tokens.SATCHEL][a], "expected set mutation cannot alter snapshot")

    worn, bag = fixture()
    a, b = bag("Base.Bag_Satchel_Medical"), bag("Base.Bag_Satchel_Fishing")
    worn:setItem(tokens.SATCHEL, a); worn:setItem(tokens.SATCHEL, b)
    tx = transaction(worn, function() worn:remove(a); worn:remove(b) end)
    restore = actions.buildRestoration(player, tx)
    expect(#restore == 2 and restore[1].item == a and restore[2].item == b,
        "two missing originals are queued in snapshot order")
    local priorPerform, preflight = base.perform, false
    base.perform = function()
        preflight = restore[2]:isValid() and not restore[2].modelusGuardSkipped
    end
    restore[1]:perform()
    base.perform = priorPerform
    expect(preflight, "follower preflight during native predecessor perform tolerates pending state")
    expect(restore[1]:complete() == true and restore[2]:complete() == true
        and worn:getLocation(a) == tokens.SATCHEL and worn:getLocation(b) == tokens.SATCHEL,
        "follower completes only after verified predecessor")

    worn, bag = fixture()
    a, b = bag("Base.Bag_Satchel_Medical"), bag("Base.Bag_Satchel_Fishing")
    worn:setItem(tokens.SATCHEL, a); worn:setItem(tokens.SATCHEL, b)
    tx = transaction(worn, function() worn:remove(a); worn:remove(b) end)
    restore = actions.buildRestoration(player, tx)
    restore[1].modelusGuardSkipped = true
    restore[1]:complete()
    worn:setItem(tokens.SATCHEL, a)
    restore[2]:complete()
    expect(restore[2].modelusGuardSkipped and worn:getLocation(b) == nil,
        "failed predecessor plus external A cannot authorize follower")
    worn, bag = fixture()
    a, b = bag("Base.Bag_Satchel_Medical"), bag("Base.Bag_Satchel_Fishing")
    worn:setItem(tokens.SATCHEL, a); worn:setItem(tokens.SATCHEL, b)
    tx = transaction(worn, function() worn:remove(a); worn:remove(b) end)
    local nativeComplete = tidyEnv.ISWearClothing.complete
    tidyEnv.ISWearClothing.complete = function() return false, nil, "sentinel" end
    restore = actions.buildRestoration(player, tx)
    tidyEnv.ISWearClothing.complete = nativeComplete
    local first, middle, last = restore[1]:complete()
    worn:setItem(tokens.SATCHEL, a)
    restore[2]:complete()
    expect(first == false and middle == nil and last == "sentinel"
        and not restore[1].modelusGuardSkipped and restore[2].modelusGuardSkipped
        and not worn:getLocation(b), "false predecessor preserves tagged returns and cannot authorize follower")
    worn, bag = fixture()
    a, b = bag("Base.Bag_Satchel_Medical"), bag("Base.Bag_Satchel_Fishing")
    worn:setItem(tokens.SATCHEL, a); worn:setItem(tokens.SATCHEL, b)
    tx = transaction(worn, function() worn:remove(a); worn:remove(b) end)
    restore = actions.buildRestoration(player, tx)
    restore[2]:complete()
    expect(restore[2].modelusGuardSkipped and not worn:getLocation(b),
        "follower cannot complete before its predecessor")

    local trace = tidyEnv.ModelusAutoTidyDiagnostics
    local oldEmit, reasons = trace.emit, {}
    trace.emit = function(event, fields)
        if event == "restore.exclude" then reasons[#reasons + 1] = fields.reason end
        return oldEmit(event, fields)
    end
    local function hasReason(reason)
        for _, value in ipairs(reasons) do if value == reason then return true end end
        return false
    end
    local function pair()
        local list, make = fixture()
        local first, second = make("Base.Bag_Satchel_Medical"), make("Base.Bag_Satchel_Fishing")
        list:setItem(tokens.SATCHEL, first); list:setItem(tokens.SATCHEL, second)
        reasons = {}
        return list, make, first, second
    end
    worn, bag, a, b = pair()
    tx = transaction(worn)
    expect(#actions.buildRestoration(player, tx) == 0 and not hasReason("worn-state-unreadable")
        and not hasReason("worn-set-diverged") and not hasReason("worn-original-unavailable")
        and not hasReason("worn-slot-not-restorable"),
        "unchanged pair emits no new worn exclusion diagnostics")
    worn, bag, a, b = pair()
    local other = bag("Base.Jacket", tokens.BACK)
    worn:setItem(tokens.BACK, other)
    local primary, secondary
    player.getPrimaryHandItem = function() return primary end
    player.getSecondaryHandItem = function() return secondary end
    tx = transaction(worn, function()
        worn:remove(b); primary = other
    end)
    expect(tx.expectedEquipment.worn[tokens.BACK][other]
        and tx.expectedEquipment.worn[tokens.SATCHEL][a]
        and not tx.expectedEquipment.worn[tokens.SATCHEL][b]
        and tx.expectedEquipment.primary == other and tx.expectedEquipment.secondary == nil,
        "tracked removal preserves other buckets and observes hand delta")
    local added = bag("Base.Other", tokens.BACK)
    tx = nil
    runtime.transactions[player] = nil
    tx = transaction(worn, function() worn:setItem(tokens.BACK, added); secondary = added end)
    expect(tx.expectedEquipment.worn[tokens.BACK][other] and tx.expectedEquipment.worn[tokens.BACK][added]
        and tx.expectedEquipment.worn[tokens.SATCHEL][a] and tx.expectedEquipment.secondary == added,
        "tracked addition merges only the new identity and observes secondary hand delta")

    worn, bag, a, b = pair()
    tx = transaction(worn, function() worn:remove(b); worn.unreadable = true end)
    worn.unreadable = false
    expect(tx.expectedEquipment.wornUnreadable and tx.expectedEquipment.worn[tokens.SATCHEL][b]
        and #actions.buildRestoration(player, tx) == 0 and hasReason("worn-state-unreadable"),
        "unreadable after-state never learns removal or restores worn")
    worn, bag, a, b = pair()
    tx = transaction(worn, function() worn.unreadable = false; worn:remove(b) end,
        function() worn.unreadable = true end)
    expect(tx.expectedEquipment.wornUnreadable and tx.expectedEquipment.worn[tokens.SATCHEL][b]
        and #actions.buildRestoration(player, tx) == 0 and hasReason("worn-state-unreadable"),
        "unreadable before-state never learns removal")

    worn, bag, a, b = pair()
    local clone = bag("Base.Bag_Satchel_Fishing")
    tx = transaction(worn, function() worn:remove(b) end)
    worn:setItem(tokens.SATCHEL, clone)
    expect(#actions.buildRestoration(player, tx) == 0 and hasReason("worn-set-diverged"),
        "same-type foreign clone diverges by identity")
    worn, bag, a, b = pair()
    tx = transaction(worn, function() worn:remove(b) end)
    worn:remove(a)
    expect(#actions.buildRestoration(player, tx) == 0 and hasReason("worn-set-diverged"),
        "missing expected member fails closed")
    worn, bag, a, b = pair()
    local extra = bag("Base.Bag_Satchel_Military")
    tx = transaction(worn, function() worn:remove(b); worn:setItem(tokens.SATCHEL, extra) end)
    expect(#actions.buildRestoration(player, tx) == 0 and hasReason("worn-set-diverged"),
        "tracked foreign variant is not evicted to restore a pair")
    worn, bag, a, b = pair()
    extra = bag("Base.Bag_Satchel_Military")
    tx = transaction(worn, function() worn:remove(b) end, function() worn:setItem(tokens.SATCHEL, extra) end)
    expect(#actions.buildRestoration(player, tx) == 0 and hasReason("worn-set-diverged"),
        "external difference before tracked completion is not learned")
    for _, mode in ipairs({ "moved", "consumed", "broken" }) do
        worn, bag, a, b = pair()
        tx = transaction(worn, function() worn:remove(b) end)
        if mode == "moved" then move(b, container("outside root"))
        elseif mode == "consumed" then root.items[b], b.container = nil, nil
        else b.broken = true end
        expect(#actions.buildRestoration(player, tx) == 0 and hasReason("worn-original-unavailable"),
            mode .. " original is not restored")
    end
    worn, bag, a, b = pair()
    tx = transaction(worn, function() worn:remove(b) end)
    worn:setItem(tokens.BACK, b)
    expect(#actions.buildRestoration(player, tx) == 0 and hasReason("worn-original-unavailable"),
        "original already worn at another location is unavailable")

    worn, bag, a, b = pair()
    tx = transaction(worn, function() worn:remove(b) end)
    restore = actions.buildRestoration(player, tx)
    worn.unreadable = true
    restore[1]:complete()
    worn.unreadable = false
    expect(restore[1].modelusGuardSkipped and not worn:getLocation(b), "guard rejects unreadable live snapshot")
    worn, bag, a, b = pair()
    tx = transaction(worn, function() worn:remove(b) end)
    restore = actions.buildRestoration(player, tx)
    worn:setItem(tokens.SATCHEL, bag("Base.Bag_Satchel_Fishing"))
    restore[1]:complete()
    expect(restore[1].modelusGuardSkipped and not worn:getLocation(b), "guard rejects late foreign identity")
    worn, bag, a, b = pair()
    tx = transaction(worn, function() worn:remove(b) end)
    restore = actions.buildRestoration(player, tx)
    worn:setItem(tokens.SATCHEL, bag("Base.Bag_Satchel_Fishing"))
    restore[1]:start()
    expect(restore[1].modelusGuardSkipped and not worn:getLocation(b),
        "start guard rereads and rejects late foreign identity")

    worn, bag = fixture()
    a, b = bag("Base.Bag_Satchel_Medical"), bag("Base.Bag_Satchel_Military")
    worn:setItem(tokens.SATCHEL, a)
    tx = transaction(worn, function() worn:remove(a); worn:setItem(tokens.SATCHEL, b) end)
    reasons = {}
    expect(#actions.buildRestoration(player, tx) == 0 and hasReason("worn-slot-not-restorable"),
        "special singleton cannot be appended over another special")
    worn, bag = fixture()
    a, b = bag("Base.Bag_Satchel"), bag("Base.Bag_Satchel_Military")
    worn:setItem(tokens.SATCHEL, a)
    tx = transaction(worn, function() worn:remove(a); worn:setItem(tokens.SATCHEL, b) end)
    restore = actions.buildRestoration(player, tx)
    expect(#restore == 1 and restore[1].item == a and restore[1]:complete() == true
        and worn:getLocation(a) == tokens.SATCHEL and not worn:getLocation(b),
        "ordinary singleton replaces exactly expected special using real native wear")
    worn, bag = fixture()
    a, b = bag("Base.Bag_Satchel"), bag("Base.Bag_Satchel_Military")
    worn:setItem(tokens.SATCHEL, a)
    tx = transaction(worn, function() worn:remove(a); worn:setItem(tokens.SATCHEL, b) end)
    restore = actions.buildRestoration(player, tx)
    worn.unreadable = true
    restore[1]:complete()
    worn.unreadable = false
    expect(restore[1].modelusGuardSkipped and worn:getLocation(b) == tokens.SATCHEL,
        "ordinary singleton guard fails closed on unreadable worn state")
    worn, bag = fixture()
    a, b = bag("Base.Bag_Satchel_Medical"), bag("Base.Bag_Satchel")
    worn:setItem(tokens.SATCHEL, a)
    tx = transaction(worn, function() worn:remove(a); worn:setItem(tokens.SATCHEL, b) end)
    restore = actions.buildRestoration(player, tx)
    expect(#restore == 1 and restore[1]:complete() == true and worn:getLocation(a) == tokens.SATCHEL
        and not worn:getLocation(b), "special singleton can replace an expected ordinary satchel")
    worn, bag = fixture()
    a, b = bag("Base.BackpackA", tokens.BACK), bag("Base.BackpackB", tokens.BACK)
    worn:setItem(tokens.BACK, a)
    tx = transaction(worn, function() worn:remove(a); worn:setItem(tokens.BACK, b) end)
    restore = actions.buildRestoration(player, tx)
    expect(#restore == 1 and restore[1].item == a,
        "ordinary singleton retains canRestoreSlot replacement behavior")
    worn, bag = fixture()
    a, b = bag("Base.Bag_Satchel"), bag("Base.Bag_Satchel_Military")
    worn:setItem(tokens.SATCHEL, a)
    tx = transaction(worn)
    worn:remove(a); worn:setItem(tokens.SATCHEL, b)
    reasons = {}
    expect(#actions.buildRestoration(player, tx) == 0 and hasReason("worn-set-diverged"),
        "untracked singleton replacement is not overwritten")
    for _, mode in ipairs({ "aborted", "superseded", "disabled" }) do
        worn, bag, a, b = pair()
        tx = transaction(worn, function() worn:remove(b) end)
        restore = actions.buildRestoration(player, tx)
        if mode == "aborted" then tx.state = "aborted"
        elseif mode == "superseded" then tx.superseded = true
        else tx.enabledCheck = function() return false end end
        restore[1]:complete()
        expect(restore[1].modelusGuardSkipped and not worn:getLocation(b),
            mode .. " transaction vetoes queued restoration")
    end
    do
        local function readDefinitions(filename)
            local path = sourceRoot .. "/../scripts/generated/items/" .. filename
            local file = assert(io.open(path, "r"),
                "Auto Tidy tailoring native-source suite: missing installed item script: " .. path)
            local text = file:read("*a")
            file:close()
            expect(text:match("^%s*module%s+Base%s*{") ~= nil, path .. " declares module Base")
            local result = {}
            for name, body in text:gmatch("item%s+([%w_]+)%s*(%b{})") do
                local function field(key)
                    return body:match("[\r\n]%s*" .. key .. "%s*=%s*([^,%s]+)%s*,")
                end
                result["Base." .. name] = {
                    fullType = "Base." .. name, itemType = field("ItemType"),
                    canBeEquipped = field("CanBeEquipped"), bodyLocation = field("BodyLocation"),
                    tags = field("Tags"),
                }
            end
            return result
        end
        local clothing = readDefinitions("clothing.txt")
        local containers = readDefinitions("container.txt")
        local carriers, specials = {}, {}
        for _, name in ipairs({ "Base.Bag_LeatherWaterBag", "Base.CanteenCowboy" }) do
            local definition = clothing[name]
            expect(definition and definition.fullType == name and definition.itemType == "base:clothing"
                and definition.bodyLocation == "base:satchel" and definition.canBeEquipped == nil
                and not (definition.tags or ""):find("base:wearable", 1, true),
                name .. " is Clothing bound to base:satchel via BodyLocation")
            expect(not adapter.isSpecial(definition.fullType, specialTypes),
                name .. " is not a configured special")
            carriers[#carriers + 1] = definition
        end
        for _, name in ipairs({ "Base.Bag_Satchel_Medical", "Base.Bag_Satchel_Military",
                "Base.Bag_Satchel_Fishing" }) do
            local definition = containers[name]
            expect(definition and definition.fullType == name and definition.itemType == "base:container"
                and definition.canBeEquipped == "base:satchel"
                and adapter.isSpecial(definition.fullType, specialTypes),
                name .. " is a special container bound via CanBeEquipped")
            specials[#specials + 1] = definition
        end
        local function fromScript(make, definition)
            local value = make(definition.fullType)
            if definition.itemType == "base:clothing" then
                value.nativeClass = "Clothing"
                value.getCategory = function() return "Clothing" end
                value.getBodyLocation = function()
                    return definition.bodyLocation == "base:satchel" and tokens.SATCHEL or nil
                end
                value.canBeEquipped = function() return "" end
                value.IsClothing = function() return true end
                value.IsInventoryContainer = function() return false end
            else
                value.canBeEquipped = function()
                    return definition.canBeEquipped == "base:satchel" and tokens.SATCHEL or nil
                end
            end
            return value
        end
        for _, definition in ipairs(carriers) do
            local fullType = definition.fullType
            worn, bag, a, b = pair()
            local water = fromScript(bag, definition)
            tx = transaction(worn, function()
                worn:remove(b)
                local wear = tidyEnv.ISWearClothing:new(player, water)
                local saved = base.perform
                base.perform = function() end
                wear:perform()
                base.perform = saved
                expect(wear:complete() == true,
                    "tracked native wear replaces special with " .. fullType)
            end)
            expect(#actions.buildRestoration(player, tx) == 0 and hasReason("worn-set-diverged")
                and worn:getLocation(water) == tokens.SATCHEL and not worn:getLocation(a),
                "pair restoration does not evict tracked " .. fullType)
            worn, bag = fixture()
            water, b = fromScript(bag, definition), bag("Base.Bag_Satchel_Medical")
            worn:setItem(tokens.SATCHEL, water)
            tx = transaction(worn, function()
                local wear = tidyEnv.ISWearClothing:new(player, b)
                local saved = base.perform
                base.perform = function() end
                wear:perform()
                base.perform = saved
                expect(wear:complete() == true,
                    "tracked native wear replaces " .. fullType .. " with special")
            end)
            restore = actions.buildRestoration(player, tx)
            if restore[1] then
                local saved = base.perform
                base.perform = function() end
                restore[1]:perform()
                base.perform = saved
            end
            expect(#restore == 1 and restore[1].item == water and restore[1]:complete() == true
                and worn:getLocation(water) == tokens.SATCHEL and not worn:getLocation(b),
                "singleton " .. fullType .. " replaces tracked special")
            worn, bag = fixture()
            water, b = fromScript(bag, definition), bag("Base.Bag_Satchel_Medical")
            worn:setItem(tokens.SATCHEL, water)
            tx = transaction(worn)
            worn:remove(water); worn:setItem(tokens.SATCHEL, b)
            reasons = {}
            expect(#actions.buildRestoration(player, tx) == 0 and hasReason("worn-set-diverged"),
                "external special cannot replace original " .. fullType .. " unnoticed")
        end
        for _, definition in ipairs(carriers) do
            local list, make = fixture()
            local water = fromScript(make, definition)
            local medical = fromScript(make, specials[1])
            local military = fromScript(make, specials[2])
            list:setItem(tokens.SATCHEL, water)
            expect(adapter.permitsSingletonRestore(player, tokens.SATCHEL, medical, water)
                and not adapter.permitsSingletonRestore(player, tokens.SATCHEL, medical, military),
                definition.fullType .. " allows singleton restoration unlike a second special")
            local wear = tidyEnv.ISWearClothing:new(player, medical)
            expect(wear:complete() == true and list:getLocation(medical) == tokens.SATCHEL
                and list:getLocation(water) == nil,
                "native wear replaces worn " .. definition.fullType .. " instead of stacking")

            list, make = fixture()
            water = fromScript(make, definition)
            medical, military = fromScript(make, specials[1]), fromScript(make, specials[2])
            list:setItem(tokens.SATCHEL, medical)
            list:setItem(tokens.SATCHEL, military)
            wear = tidyEnv.ISWearClothing:new(player, water)
            expect(wear:complete() == false and list:getLocation(water) == nil
                and list:getLocation(medical) == tokens.SATCHEL
                and list:getLocation(military) == tokens.SATCHEL and list:size() == 2,
                definition.fullType .. " is rejected at cap without displacing either special")
        end
    end
    trace.emit = oldEmit
end)()
return assertions
