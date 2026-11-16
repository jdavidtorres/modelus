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

local sourceRoot = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not sourceRoot or sourceRoot == "" then
    print("SKIP Change Bandage native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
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
local function derive(name)
    local class = { Type = name }
    class.__index = class
    function class:derive(childName)
        local derived = { Type = childName }
        derived.__index = derived
        return setmetatable(derived, { __index = self })
    end
    return class
end

local healthSource = read("client/XpSystem/ISUI/ISHealthPanel.lua")
local baseSource = read("shared/TimedActions/ISBaseTimedAction.lua")
local medicalSource = read("shared/TimedActions/ISApplyBandage.lua")
local contextSource = read("client/ISUI/ISContextMenu.lua")
local queueSource = read("client/TimedActions/ISTimedActionQueue.lua")
expect(healthSource:find("function HealthPanelAction:perform%(%)[%s%S]-self%.handler:perform%([%s%S]-ISBaseTimedAction%.perform", 1)
    ~= nil, "installed native dispatcher invokes handler while queued before base perform")
expect(contextSource:find("ISContextMenu%.get%s*=%s*function%([%s%S]-context:clear%(%s*%)", 1) ~= nil,
    "installed native context getter clears existing options")
expect(queueSource:find("return queue,action", 1) ~= nil,
    "installed native addAfter returns both queue and exact inserted action")
expect(medicalSource:find("function ISApplyBandage:complete%(%)[%s%S]-return true", 1) ~= nil,
    "installed native medical completion body is available for execution")
expect(baseSource:find("function ISBaseTimedAction:perform%(%)[%s%S]-ISLogSystem%.logAction", 1) ~= nil,
    "installed native base timed-action completion body is available for execution")

local function executeSourceBlock(text, startText, nextText, environment, label)
    local first = assert(text:find(startText, 1, true), "missing installed native declaration: " .. label)
    local nextStart = assert(text:find(nextText, first + #startText, true),
        "missing installed native end boundary: " .. label)
    local compiler = loadstring or load
    local chunk = assert(compiler(text:sub(first, nextStart - 1), label))
    setfenv(chunk, environment)
    chunk()
end

local nativeObjectBase = derive("ISBaseObject")
function nativeObjectBase:new(character) return setmetatable({ character = character }, self) end
local baseLifecycle = {}
local nativeBaseEnvironment = setmetatable({
    require = function() end,
    ISBaseObject = nativeObjectBase,
    ISTimedActionQueue = { getTimedActionQueue = function()
        return { onCompleted = function() baseLifecycle[#baseLifecycle + 1] = "queue-completed" end }
    end },
    ISLogSystem = { logAction = function() baseLifecycle[#baseLifecycle + 1] = "logged" end },
    setmetatable = setmetatable,
}, { __index = _G })
local nativeBaseChunk = assert(loadfile(sourceRoot .. "/shared/TimedActions/ISBaseTimedAction.lua"))
setfenv(nativeBaseChunk, nativeBaseEnvironment)
nativeBaseChunk()
local nativeBaseClass = nativeBaseEnvironment.ISBaseTimedAction
local baseCharacter = { setIsFarming = function(_, value)
    baseLifecycle[#baseLifecycle + 1] = value == false and "farming-cleared" or "farming-set"
end }
local baseInstance = nativeBaseClass:new(baseCharacter)
expect(nativeBaseClass.isValidStart(baseInstance), "actual native base action retains permissive start default")
nativeBaseClass.perform(baseInstance)
expect(baseLifecycle[1] == "queue-completed" and baseLifecycle[2] == "logged"
    and baseLifecycle[3] == "farming-cleared",
    "actual native base perform completes queue, logs action and clears farming state")

local baseAction = derive("ISBaseTimedAction")
local dispatchOrder = {}
function baseAction:new(character) return setmetatable({ character = character }, self) end
function baseAction:isValidStart() return true end
function baseAction:isValid() return true end
function baseAction:perform() dispatchOrder[#dispatchOrder + 1] = "base-perform" end
local healthPanel = {
    DidPatientMove = function() return false end,
    setBodyPartActionForPlayer = function() end,
}
local vanillaEnvironment = setmetatable({
    require = function() end, ISBaseTimedAction = nativeBaseClass, ISHealthPanel = healthPanel,
    isClient = function() return false end, isServer = function() return false end,
    setmetatable = setmetatable, string = string,
}, { __index = _G })
local medicalChunk = assert(loadfile(sourceRoot .. "/shared/TimedActions/ISApplyBandage.lua"))
setfenv(medicalChunk, vanillaEnvironment)
medicalChunk()
local nativeApply = vanillaEnvironment.ISApplyBandage

local dispatcherEnvironment = setmetatable({
    ISBaseTimedAction = baseAction,
    setmetatable = setmetatable,
}, { __index = _G })
executeSourceBlock(healthSource, "HealthPanelAction = ISBaseTimedAction:derive(\"HealthPanelAction\")",
    "local BaseHandler = ISBaseObject:derive(\"BaseHandler\")", dispatcherEnvironment, "HealthPanelAction declaration")
executeSourceBlock(healthSource, "function HealthPanelAction:perform()",
    "function HealthPanelAction:new(", dispatcherEnvironment, "HealthPanelAction:perform")
executeSourceBlock(healthSource, "function HealthPanelAction:new(",
    "local BaseHandler = ISBaseObject:derive(\"BaseHandler\")", dispatcherEnvironment, "HealthPanelAction:new")
local nativeDispatcher = dispatcherEnvironment.HealthPanelAction
local handlerDuringDispatch = {}
function handlerDuringDispatch:perform(previous)
    dispatchOrder[#dispatchOrder + 1] = previous and previous.handler == self
        and "handler-perform" or "handler-before-base"
end
local dispatcher = { character = {}, handler = handlerDuringDispatch, args = { "selected" } }
nativeDispatcher.perform(dispatcher)
expect(dispatchOrder[1] == "handler-perform" and dispatchOrder[2] == "base-perform",
    "actual HealthPanelAction.perform invokes handler before native base queue advancement")

local events = {}
local bandaged = true
local oldBandageLife, oldOutputReusable = 2, true
local selectedBandageType, selectedBandageInfected = "Bandage", false
local doctorLevel, instantAction = 0, false
local lastAppliedLife, partInfected, eligibleXp = nil, false, false
local part = {
    getIndex = function() return 0 end,
    HasInjury = function() return true end,
    stitched = function() return false end,
    getSplintFactor = function() return 0 end,
    bandaged = function() return bandaged end,
    getBleedingTime = function() return 0 end,
    isGetBandageXp = function() return eligibleXp end,
    getBandageType = function() return "Base.OldBandage" end,
    getBandageLife = function() return oldBandageLife end,
    isAlcoholic = function() return false end,
    setManipulatingUsername = function() end,
    manipulatingUsername = function() return "" end,
    SetInfected = function(_, value) partInfected = value; events[#events + 1] = "infected" end,
}
local oldOutput = {
    hasTag = function() return oldOutputReusable end,
    UseAndSync = function() events[#events + 1] = "destroy-old-output" end,
}
local newBandage = {
    getBandagePower = function() return 1 end,
    getType = function() return selectedBandageType end,
    isAlcoholic = function() return false end,
    getModule = function() return "Base" end,
    isInfected = function() return selectedBandageInfected end,
    setJobDelta = function() end,
}
local inventory = { entries = {} }
function inventory:contains(value) return self.entries[value] == true end
function inventory:Remove(value) events[#events + 1] = "consume-replacement"; self.entries[value] = nil end
function inventory:AddItem(value) events[#events + 1] = "native-old-output"; self.entries[value] = true end
local bodyList = { part }
local patient
local character = {
    getInventory = function() return inventory end,
    getBodyDamage = function() return {
        getBodyParts = function() return bodyList end,
        SetBandaged = function(_, _, value, life)
            bandaged = value
            if value then lastAppliedLife = life end
            events[#events + 1] = value and "native-apply" or "native-remove"
        end,
    } end,
    isLocalPlayer = function() return true end,
    getX = function() return 1 end, getY = function() return 2 end,
    getPerkLevel = function() return doctorLevel end, isTimedActionInstant = function() return instantAction end,
    hasTrait = function() return false end, getUsername = function() return "local" end,
    setIsFarming = function() end,
}
patient = character
vanillaEnvironment.CharacterTrait = { HEMOPHOBIC = "Hemophobic" }
vanillaEnvironment.CharacterStat = { PANIC = "Panic" }
vanillaEnvironment.Perks = { Doctor = "Doctor" }
vanillaEnvironment.BodyPartType = { Groin = 0, ToIndex = function(value) return value end }
vanillaEnvironment.ItemTag = { REUSABLE_BANDAGE = "Reusable" }
vanillaEnvironment.ZombRandFloat = function() return 1 end
vanillaEnvironment.addXp = function() events[#events + 1] = "xp" end
vanillaEnvironment.syncBodyPart = function() events[#events + 1] = "sync" end
vanillaEnvironment.instanceItem = function() return oldOutput end
vanillaEnvironment.syncPlayerStats = function() end
inventory.entries[newBandage] = true
local policy = {
    isMaterial = function(value) return value == newBandage end,
    hasTreatableCondition = function(value) return value == part and value:HasInjury() end,
}
local actionEnvironment = setmetatable({
    require = function(name)
        if name == "TimedActions/ISApplyBandage" then return end
        if name == "change-bandage/ChangeBandagePolicy" then return policy end
        error("unexpected require " .. name)
    end,
    ISApplyBandage = nativeApply,
    isClient = vanillaEnvironment.isClient, isServer = vanillaEnvironment.isServer,
    getSpecificPlayer = function() return patient end,
    setmetatable = setmetatable,
}, { __index = vanillaEnvironment })
local actionChunk = assert(loadfile("mods/modelus/common/media/lua/client/change-bandage/ChangeBandageAction.lua"))
setfenv(actionChunk, actionEnvironment)
local GuardedAction = actionChunk()
local operation = { doctor = character, patient = patient, bodyPart = part, item = newBandage, armed = true }
local remove = GuardedAction:new(operation, false)
local apply = GuardedAction:new(operation, true)
expect(remove:isValidStart() and remove:isValid(), "guarded removal passes actual native validity on an eligible part")
expect(remove:complete() and not bandaged, "actual native removal completion clears the dressing")
expect(apply:isValidStart() and apply:isValid(), "guarded application passes only after native removal")
expect(apply:complete() and bandaged, "actual native application completion reapplies the selected dressing")
expect(events[1] == "native-old-output" and events[2] == "native-remove"
    and events[3] == "sync" and events[4] == "native-apply"
    and events[5] == "consume-replacement" and events[6] == "sync",
    "native removal/output precedes native application and consumes exact replacement once")
expect(not inventory:contains(newBandage), "native application consumes replacement")
expect(oldOutputReusable and oldBandageLife > 0 and not table.concat(events, ","):find("destroy-old-output", 1, true),
    "native clean reusable old dressing output is retained")

events = {}
oldBandageLife, oldOutputReusable = 0, false
inventory.entries[newBandage] = true
local expiredRemoval = GuardedAction:new(operation, false)
expect(expiredRemoval:complete() and events[1] == "native-old-output"
    and events[2] == "destroy-old-output" and events[3] == "native-remove",
    "actual native removal destroys expired non-reusable old dressing output")

events = {}
selectedBandageType, selectedBandageInfected, eligibleXp = "DirtyBandage", true, true
local dirtyInfectedApply = GuardedAction:new(operation, true)
expect(dirtyInfectedApply:complete() and lastAppliedLife == 0 and partInfected,
    "actual native completion gives dirty replacement zero life and applies infection")
expect(not table.concat(events, ","):find("xp", 1, true),
    "native dirty zero-life replacement does not grant dressing XP")

events = {}
bandaged = true
oldBandageLife, oldOutputReusable = 2, true
inventory.entries[newBandage] = true
local xpRemoval = GuardedAction:new(operation, false)
expect(xpRemoval:complete(), "native removal completes before XP scenario")
events = {}
selectedBandageType, selectedBandageInfected, eligibleXp = "Bandage", false, true
inventory.entries[newBandage] = true
local xpApply = GuardedAction:new(operation, true)
expect(xpApply:complete() and lastAppliedLife > 0
    and table.concat(events, ","):find("xp", 1, true) ~= nil,
    "eligible native clean application retains native Doctor XP effect")

events = {}
bandaged = false
inventory.entries[newBandage] = true
local performOnly = GuardedAction:new(operation, true)
performOnly:perform()
expect(not bandaged and inventory:contains(newBandage) and lastAppliedLife > 0,
    "actual native perform advances the action without applying health or consuming material")
instantAction = true
bandaged = true
inventory.entries[newBandage] = true
local instantApply = GuardedAction:new(operation, true)
expect(instantApply.maxTime == 1 and not instantApply:isValidStart() and not instantApply:complete(),
    "instant native duration still cannot bypass the already-bandaged application guard")
instantAction = false

local nativePolicyEnvironment
nativePolicyEnvironment = setmetatable({ require = function(name)
    if name == "modelus-core/Lists" then
        local listsChunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Lists.lua"))
        setfenv(listsChunk, nativePolicyEnvironment)
        return listsChunk()
    end
    return require(name)
end }, { __index = _G })
local nativePolicyChunk = assert(loadfile("mods/modelus/common/media/lua/shared/change-bandage/ChangeBandagePolicy.lua"))
setfenv(nativePolicyChunk, nativePolicyEnvironment)
local nativePolicy = nativePolicyChunk()
local nativeRoot = { items = { newBandage } }
function nativeRoot:getItems() return self.items end
function nativeRoot:contains(value) return value == newBandage and inventory:contains(value) end
newBandage.IsInventoryContainer = function() return false end
newBandage.getFullType = function() return "Base.Bandage" end
newBandage.getName = function() return "Bandage" end
newBandage.getContainer = function() return nativeRoot end
inventory.entries[newBandage] = true
character.getInventory = function() return nativeRoot end
character.getPlayerNum = function() return 0 end
character.getBodyDamage = function() return { getBodyParts = function() return bodyList end } end
part.bandaged = function() return bandaged end
part.getSplintFactor = function() return 0 end
part.stitched = function() return false end

local submenu = { options = {} }
function submenu:addOption(label, target, callback, argument)
    local option = { label = label, target = target, callback = callback, argument = argument }
    self.options[#self.options + 1] = option
    return option
end
local context = {
    options = { { label = "stale-option" } }, visible = false, subMenuPool = {},
}
function context:hideAndChildren() end
function context:setVisible(value) self.visible = value end
function context:clear() self.options = {} end
function context:setFontFromOption() end
function context:setSlideGoalX() end
function context:setSlideGoalY() end
function context:bringToTop() end
function context:setForceCursorVisible() end
function context:addOption(label, target, callback, argument)
    local option = { label = label, target = target, callback = callback, argument = argument }
    self.options[#self.options + 1] = option
    return option
end
function context:getNew() return submenu end
function context:addSubMenu(option, child) option.submenu = child end
function context:isEmpty() return false end
function context:getIsVisible() return self.visible end
local contextGetterCalls, contextLookupCalls = 0, 0
local nativeContextEnvironment = setmetatable({
    ISContextMenu = {}, getPlayerContextMenu = function()
        contextLookupCalls = contextLookupCalls + 1
        return context
    end,
    table = setmetatable({ wipe = function(value) for key in pairs(value) do value[key] = nil end end },
        { __index = table }),
    pairs = pairs, SLIDEY = 0,
}, { __index = _G })
executeSourceBlock(contextSource, "ISContextMenu.get = function(player, x, y)",
    "function ISContextMenu:getNew(parentContext)", nativeContextEnvironment, "ISContextMenu.get")
local nativeGet = nativeContextEnvironment.ISContextMenu.get
nativeContextEnvironment.ISContextMenu.get = function(...)
    contextGetterCalls = contextGetterCalls + 1
    return nativeGet(...)
end

local handlerNames = {
    "HRemoveBandage", "HApplyPlantain", "HApplyComfrey", "HApplyGarlic", "HApplyBandage",
    "HDisinfect", "HStitch", "HRemoveStitch", "HRemoveGlass", "HSplint", "HRemoveSplint",
    "HRemoveBullet", "HCleanBurn",
}
local nativeHealth = {
    DidPatientMove = function() return false end,
    cheat = false,
}
local nativeHealthEnvironment = setmetatable({
    ISHealthPanel = nativeHealth,
    ISContextMenu = nativeContextEnvironment.ISContextMenu,
    JoypadState = { players = { {} } },
    ISInventoryPaneContextMenu = { getContainers = function() return { nativeRoot } end },
    getPlayerContextMenu = nativeContextEnvironment.getPlayerContextMenu,
    getText = function(key) return key end,
    table = table,
    ipairs = ipairs,
    insert = table.insert,
    updateJoypadFocus = function() end,
}, { __index = _G })
for _, handlerName in ipairs(handlerNames) do
    local capturedHandlerName = handlerName
    nativeHealthEnvironment[handlerName] = {
        new = function()
            return {
                checkItem = function() end,
                addToMenu = function(_, menu)
                    local label = capturedHandlerName == "HRemoveBandage" and "ContextMenu_Remove_Bandage"
                        or "native-" .. capturedHandlerName
                    menu:addOption(label, nil)
                end,
            }
        end,
    }
end
executeSourceBlock(healthSource, "function ISHealthPanel:doBodyPartContextMenu(bodyPart, x, y)",
    "function ISHealthPanel:wasRemotePlayerRecreated()", nativeHealthEnvironment,
    "ISHealthPanel:doBodyPartContextMenu")
nativeHealth.doBodyPartContextMenu = nativeHealthEnvironment.ISHealthPanel.doBodyPartContextMenu
local nativePanel = {
    character = character,
    getAbsoluteX = function() return 0 end,
    getAbsoluteY = function() return 0 end,
    checkItems = function() end,
}
local nativeFeatureEnvironment
nativeFeatureEnvironment = setmetatable({
    require = function(name)
        if name == "XpSystem/ISUI/ISHealthPanel" or name == "ISUI/ISInventoryPaneContextMenu"
                or name == "TimedActions/ISInventoryTransferUtil" then return end
        if name == "change-bandage/ChangeBandagePolicy" then return nativePolicy end
        if name == "change-bandage/ChangeBandageAction" then return GuardedAction end
        error("unexpected native integration require " .. tostring(name))
    end,
    ISHealthPanel = nativeHealth,
    ISContextMenu = nativeContextEnvironment.ISContextMenu,
    ISInventoryPaneContextMenu = { getContainers = function() return { nativeRoot } end },
    getPlayerContextMenu = nativeContextEnvironment.getPlayerContextMenu,
    getSpecificPlayer = function() return character end,
    getText = function(key) return key end,
    isClient = function() return false end,
    isServer = function() return false end,
    HealthPanelAction = nativeDispatcher,
    ISInventoryTransferUtil = {},
    ISTimedActionQueue = { add = function() return {} end, addAfter = function() return {}, {} end },
    setmetatable = setmetatable,
}, { __index = _G })
local featureChunk = assert(loadfile("mods/modelus/common/media/lua/client/change-bandage/ChangeBandage.lua"))
setfenv(featureChunk, nativeFeatureEnvironment)
local nativeFeature = featureChunk()
nativeFeature.install()
local focus = nativeHealthEnvironment.JoypadState.players[1]
nativeHealth.doBodyPartContextMenu(nativePanel, part, 10, 20)
local nativeLabels = {}
for _, option in ipairs(context.options) do nativeLabels[option.label] = option end
expect(contextGetterCalls == 1 and contextLookupCalls == 2 and nativeLabels["stale-option"] == nil,
    "actual native getter clears stale options once and feature uses existing context without clearing again")
expect(nativeLabels.ContextMenu_Remove_Bandage ~= nil and nativeLabels["native-HApplyBandage"] ~= nil
    and nativeLabels.ContextMenu_ModelusChangeBandage ~= nil and #submenu.options == 1,
    "actual native Remove Bandage and sentinel options survive additive feature append")
expect(submenu.options[1].label == "Bandage" and submenu.options[1].itemForTexture == newBandage
    and submenu.options[1].argument == "Base.Bandage",
    "native context shows first native name/icon and exact full-type callback argument")
expect(context.visible and nativeHealthEnvironment.JoypadState.players[1].focus == context
    and focus.focus == context,
    "feature preserves visibility and native joypad focus established by health menu")
nativePanel.blockingMessage = true
local oldFeatureOption = nativeLabels.ContextMenu_ModelusChangeBandage
nativeHealth.doBodyPartContextMenu(nativePanel, part, 10, 20)
local featureAddedWhileBlocked = false
for _, option in ipairs(context.options) do
    if option.label == "ContextMenu_ModelusChangeBandage" then featureAddedWhileBlocked = true end
end
expect(contextGetterCalls == 2 and not featureAddedWhileBlocked and not context.visible,
    "blocking-message native menu hides normally and receives no feature option")

local nativeBase = derive("ISBaseObject")
local states = {}
for _, name in ipairs({ "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
        "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState" }) do
    states[name] = { instance = function() return {} end }
end
local queueEnvironment = setmetatable({
    require = function() end, ISBaseObject = nativeBase, setmetatable = setmetatable,
    table = table, ipairs = ipairs, pairs = pairs, tonumber = tonumber, type = type,
    instanceof = function() return false end,
    Events = { OnTick = { Add = function() end } },
}, { __index = _G })
for name, value in pairs(states) do queueEnvironment[name] = value end
local queueChunk = assert(loadfile(sourceRoot .. "/client/TimedActions/ISTimedActionQueue.lua"))
setfenv(queueChunk, queueEnvironment)
queueChunk()
local nativeQueue = queueEnvironment.ISTimedActionQueue
local queuedRemoval = { character = character }
local queuedApply = { character = character }
local followingAction = { character = character }
local queue
local gateHandler = {
    perform = function(_, previous)
        dispatchOrder[#dispatchOrder + 1] = "handler-perform"
        expect(queue:indexOf(previous) == 1, "dispatcher remains queued while handler inserts successors")
        local firstQueue, firstAction = nativeQueue.addAfter(previous, queuedRemoval)
        local secondQueue, secondAction = nativeQueue.addAfter(queuedRemoval, queuedApply)
        expect(firstQueue == queue and firstAction == queuedRemoval and secondQueue == queue
            and secondAction == queuedApply, "native addAfter returns queue and exact inserted actions")
    end,
}
local gate = nativeDispatcher:new(character, gateHandler, "Base.Bandage")
gate.begin = function() end
queue = nativeQueue.add(gate)
nativeQueue.addAfter(gate, followingAction)
nativeDispatcher.perform(gate)
expect(queue.queue[1] == gate and queue.queue[2] == queuedRemoval and queue.queue[3] == queuedApply
    and queue.queue[4] == followingAction,
    "actual dispatcher inserts contiguous native successors ahead of existing queued work")
expect(dispatchOrder[#dispatchOrder - 1] == "handler-perform"
    and dispatchOrder[#dispatchOrder] == "base-perform",
    "actual native dispatcher performs handler work before native queue advancement")
expect(nativeQueue.addAfter({}, { character = character }) == nil,
    "actual native queue refuses insertion when predecessor is absent")

local transferSource = { items = {} }
local transferDestination = { items = {} }
function transferSource:contains(value) return self.items[value] == true end
function transferDestination:contains(value) return self.items[value] == true end
for _, containerValue in ipairs({ transferSource, transferDestination }) do
    function containerValue:getType() return "inventory" end
    function containerValue:getParent() return nil end
    function containerValue:isExistYet() return true end
    function containerValue:isInCharacterInventory() return self == transferDestination end
    function containerValue:isVehicleSeat() return false end
    function containerValue:setDrawDirty() end
    function containerValue:setHasBeenLooted() end
    function containerValue:isRemoveItemAllowed() return true end
    function containerValue:isItemAllowed() return true end
    function containerValue:isInside() return false end
    function containerValue:hasRoomFor() return true end
end
function transferDestination:getCapacityWeight() return 0 end
function transferDestination:getMaxWeight() return 10 end
local transferItem = {
    container = transferSource,
    getContainer = function(self) return self.container end,
    getIsCraftingConsumed = function() return false end,
    isFavorite = function() return false end,
    setJobDelta = function() end,
    getActualWeight = function() return 1 end,
    getType = function() return "Bandage" end,
    getFullType = function() return "Base.Bandage" end,
    getName = function() return "Bandage" end,
}
local transferBase = derive("ISBaseTimedAction")
function transferBase:perform() end
local transferEnvironment = setmetatable({
    require = function() end,
    ISBaseTimedAction = transferBase,
    ISInventoryPage = {},
    ISTimedActionQueue = nativeQueue,
    ItemPicker = { updateOverlaySprite = function() end },
    ISTransferAction = {
        transferItem = function(_, _, selected, source, destination)
            source.items[selected] = nil
            destination.items[selected] = true
            selected.container = destination
            return selected
        end,
    },
    table = table, ipairs = ipairs, pairs = pairs, type = type, tonumber = tonumber,
    instanceof = function() return false end,
    isClient = function() return false end, isServer = function() return false end,
    getTimestampMs = function() return 1 end,
    CharacterTrait = { DEXTROUS = "Dextrous", ALL_THUMBS = "AllThumbs" },
}, { __index = _G })
local transferChunk = assert(loadfile(sourceRoot .. "/client/TimedActions/ISInventoryTransferAction.lua"))
setfenv(transferChunk, transferEnvironment)
transferChunk()
local transferClass = transferEnvironment.ISInventoryTransferAction
local utilityEnvironment = setmetatable({
    require = function() end,
    ISInventoryTransferAction = transferClass,
    ISGrabCorpseItem = {},
    instanceof = function() return false end,
}, { __index = _G })
local utilityChunk = assert(loadfile(sourceRoot .. "/shared/TimedActions/ISInventoryTransferUtil.lua"))
setfenv(utilityChunk, utilityEnvironment)
utilityChunk()
local nativeUtility = utilityEnvironment.ISInventoryTransferUtil
local transferActor = {
    getInventory = function() return transferDestination end,
    isTimedActionInstant = function() return false end,
    hasTrait = function() return false end,
    isWearingAwkwardGloves = function() return false end,
}
local nativeTransfer = nativeUtility.newInventoryTransferAction(transferActor, transferItem,
    transferSource, transferDestination)
nativeTransfer.queueList = { { items = { transferItem } } }
nativeTransfer.checkQueueList = function() end
nativeTransfer.isAlreadyTransferred = function() return false end
nativeTransfer.getNotFullFloorSquare = function() return nil end
nativeTransfer.playTransferCompleteSound = function() end
nativeTransfer.playSourceContainerCloseSound = function() end
nativeTransfer.playDestContainerCloseSound = function() end
nativeTransfer.stopLoopingSound = function() end
nativeTransfer.action = {
    stopTimedActionAnim = function() end,
    setLoopedAction = function() end,
}
transferSource.items[transferItem] = true
nativeTransfer:perform()
expect(transferDestination:contains(transferItem) and transferItem:getContainer() == transferDestination,
    "actual native transfer perform moves the exact item instance into the root inventory")

transferDestination.items[transferItem] = nil
transferItem.container = transferSource
local noOpSource = { items = {}, contains = function() return false end }
for key, method in pairs({
    getType = function() return "inventory" end,
    isVehicleSeat = function() return false end,
    isInCharacterInventory = function() return false end,
}) do noOpSource[key] = method end
local noOpTransfer = nativeUtility.newInventoryTransferAction(transferActor, transferItem,
    noOpSource, transferDestination)
noOpTransfer.queueList = { { items = { transferItem } } }
noOpTransfer.checkQueueList = function() end
noOpTransfer.isAlreadyTransferred = function() return false end
noOpTransfer.getNotFullFloorSquare = function() return nil end
noOpTransfer.playTransferCompleteSound = function() end
noOpTransfer.playSourceContainerCloseSound = function() end
noOpTransfer.playDestContainerCloseSound = function() end
noOpTransfer.stopLoopingSound = function() end
noOpTransfer.action = { stopTimedActionAnim = function() end, setLoopedAction = function() end }
noOpTransfer:perform()
expect(noOpTransfer.dontAdd and not transferDestination:contains(transferItem),
    "actual native missing-source transfer is a successful no-op and does not fabricate destination presence")
bandaged = true
inventory.entries[newBandage] = false
local nativeNoOpOperation = {
    doctor = character, patient = character, bodyPart = part, item = newBandage, armed = true,
}
expect(not GuardedAction:new(nativeNoOpOperation, false):complete() and bandaged,
    "native no-op transfer cannot authorize guarded removal")

local tidyEnabled = false
local tidyEnvironment = setmetatable({
    ISTimedActionQueue = nativeQueue,
    ISInventoryPaneContextMenu = { getContainers = function() return {} end },
    ModelusAutoTidy = { isEnabled = function() return tidyEnabled end },
    require = function(name)
        if name == "TimedActions/ISTimedActionQueue" then return end
        if name == "auto-tidy/AutoTidyOrigins" then
            return { snapshotEquipment = function() return { primary = nil, secondary = nil, worn = {} } end }
        end
        if name == "auto-tidy/AutoTidyActions" then return { canInstall = function() return true end } end
        if name == "auto-tidy/AutoTidyPolicy" then
            return { canFinalize = function() return false end, selectOpeningReplacement = function() return nil end }
        end
        error("unexpected Auto Tidy require " .. tostring(name))
    end,
    setmetatable = setmetatable,
}, { __index = _G })
local tidyChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua"))
setfenv(tidyChunk, tidyEnvironment)
local tidyRuntime = tidyChunk()
expect(tidyRuntime.install(), "actual Auto Tidy queue wrappers install around native queue APIs")
for _, enabled in ipairs({ false, true }) do
    tidyEnabled = enabled
    local tidyPlayer = {
        getPlayerNum = function() return 0 end,
        isAsleep = function() return false end,
        isFarming = function() return false end,
    }
    local prior = { character = tidyPlayer, begin = function() end }
    local originalNativeQueue = tidyRuntime.queueOriginals
    local playerQueue = nativeQueue.add(prior)
    local medicalForwarded = setmetatable({ character = tidyPlayer }, { __index = GuardedAction })
    local returnedQueue, returnedAction = nativeQueue.addAfter(prior, medicalForwarded)
    expect(playerQueue and returnedQueue == playerQueue and returnedAction == medicalForwarded
        and playerQueue.queue[2] == medicalForwarded
        and getmetatable(medicalForwarded).__index == GuardedAction,
        "Auto Tidy " .. (enabled and "enabled" or "disabled") .. " forwards medical addAfter to the native queue")
    expect(tidyRuntime.context == nil and tidyRuntime.transactions[tidyPlayer] == nil
        and nativeQueue.addAfter ~= originalNativeQueue.addAfter,
        "medical insertion does not create a tidy operation context or medical adapter")
end

print("PASS tests/lua/change_bandage_vanilla_test.lua (" .. assertions .. " assertions; installed native Lua with engine doubles)")
return assertions
