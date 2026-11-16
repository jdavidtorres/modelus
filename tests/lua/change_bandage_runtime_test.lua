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

local function item(fullType, power, container, name)
    return {
        fullType = fullType, power = power, container = container, name = name or fullType,
        IsInventoryContainer = function(self) return self.child ~= nil end,
        getInventory = function(self) return self.child end,
        getBandagePower = function(self) return self.power end,
        getFullType = function(self) return self.fullType end,
        getName = function(self) return self.name end,
        getContainer = function(self) return self.container end,
    }
end
local function container(items)
    local value = { items = items or {} }
    value.getItems = function(self) return self.items end
    return value
end
local function loadModule(path, environment)
    local chunk = assert(loadfile(path))
    setfenv(chunk, environment)
    return chunk()
end

local policyEnvironment
policyEnvironment = setmetatable({ require = function(name)
    if name == "modelus-core/Lists" then
        local listsChunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Lists.lua"))
        setfenv(listsChunk, policyEnvironment)
        return listsChunk()
    end
    return require(name)
end }, { __index = _G })
local policyChunk = assert(loadfile("mods/modelus/common/media/lua/shared/change-bandage/ChangeBandagePolicy.lua"))
setfenv(policyChunk, policyEnvironment)
local Policy = policyChunk()
local childDeep = container()
local child = container()
local root = container()
local typeA = item("Base.Bandage", 1, root, "Bandage")
local duplicate = item("Base.Bandage", 2, root, "Other Bandage")
local dirty = item("Base.DirtyBandage", 1, root)
local infected = item("Base.Infected", 1, child)
local unknown = item("Mod.Unknown", 0.1, child)
local excluded = item("Base.Bag", 0, root)
excluded.child = child
local deepBag = item("Base.DeepBag", 0, child)
deepBag.child = childDeep
local deeper = item("Base.DeepMaterial", 1, childDeep)
childDeep.items = { deeper }
root.items = { typeA, duplicate, dirty, excluded, typeA }
child.items = { infected, unknown, deepBag }
local seen = Policy.scan({ root, root })
expect(#seen == 5 and seen[1] == typeA and seen[2] == duplicate and seen[3] == dirty
    and seen[4] == infected and seen[5] == unknown,
    "root and one-child reach deduplicates in encounter order and excludes deeper")
local javaRoots = { root }
function javaRoots:size() return #self end
function javaRoots:get(index) return self[index + 1] end
expect(#Policy.scan(javaRoots) == 5 and Policy.firstOfType(seen, "Base.DeepMaterial") == nil,
    "Java-list roots are supported and deeper-only materials stay outside native reach")
expect(not Policy.isMaterial(excluded) and not Policy.isMaterial(deepBag),
    "inventory-container items are excluded from material candidates")
expect(Policy.isMaterial(dirty) and Policy.isMaterial(infected) and Policy.isMaterial(unknown),
    "positive-power dirty, infected and unfamiliar full types remain eligible")
expect(not Policy.isMaterial(item("Base.Zero", 0, root)) and not Policy.isMaterial(item("Base.Neg", -1, root)),
    "zero and negative power are excluded")
local groups = Policy.group(seen)
expect(#groups == 4 and groups[1].fullType == "Base.Bandage" and groups[1].item == typeA
    and groups[2].fullType == "Base.DirtyBandage" and groups[4].fullType == "Mod.Unknown",
    "groups preserve first type order and first item")
expect(Policy.firstOfType(seen, "Base.Bandage") == typeA and Policy.firstOfType(seen, "Missing") == nil,
    "firstOfType resolves only an existing exact type")
local condition = { HasInjury = function() return false end, stitched = function() return false end,
    getSplintFactor = function() return 0 end }
expect(not Policy.hasTreatableCondition(condition), "healed body part is not treatable")
condition.stitched = function() return true end
expect(Policy.hasTreatableCondition(condition), "stitched body part is treatable")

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
local base = derive("ISApplyBandage")
local nativeCalls = { valid = 0, start = 0, complete = 0 }
local player
local actionClient, actionServer = false, false
local constructorArgs
function base:new(doctor, patient, selected, bodyPart, doIt)
    constructorArgs = { doctor, patient, selected, bodyPart, doIt }
    return setmetatable({ character = doctor, otherPlayer = patient, item = selected,
        bodyPart = bodyPart, doIt = doIt, maxTime = 99 }, self)
end
function base:isValid() nativeCalls.valid = nativeCalls.valid + 1; return true end
function base:isValidStart() nativeCalls.start = nativeCalls.start + 1; return true end
function base:complete()
    nativeCalls.complete = nativeCalls.complete + 1
    if self.modelusOperation and self.modelusOperation.testEffect then
        self.modelusOperation.testEffect(self.doIt)
    end
    return true
end

local function loadAction()
    local env = setmetatable({
        require = function(name)
            if name == "TimedActions/ISApplyBandage" then return end
            if name == "change-bandage/ChangeBandagePolicy" then return Policy end
            error("unexpected require " .. name)
        end,
        ISApplyBandage = base, isClient = function() return actionClient end,
        isServer = function() return actionServer end,
        getSpecificPlayer = function() return player end,
    }, { __index = _G })
    local action = loadModule("mods/modelus/common/media/lua/client/change-bandage/ChangeBandageAction.lua", env)
    return action
end

local rootInventory = { contents = {} }
function rootInventory:contains(value) return self.contents[value] == true end
local bodyPart = {
    injured = true, bandagedNow = true,
    HasInjury = function(self) return self.injured end,
    stitched = function() return false end, getSplintFactor = function() return 0 end,
    bandaged = function(self) return self.bandagedNow end,
}
local bodyParts = { bodyPart }
player = {
    getInventory = function() return rootInventory end,
    getBodyDamage = function() return { getBodyParts = function() return bodyParts end } end,
    isLocalPlayer = function() return true end,
}
rootInventory.contents[typeA] = true
local Action = loadAction()
local operation = { doctor = player, patient = player, bodyPart = bodyPart, item = typeA, armed = true }
local removeAction = Action:new(operation, false)
expect(removeAction.item == nil and removeAction.maxTime == 99, "native removal constructor shape and inherited duration retained")
expect(constructorArgs[1] == player and constructorArgs[2] == player and constructorArgs[3] == nil
    and constructorArgs[4] == bodyPart and constructorArgs[5] == false,
    "removal passes the exact native doctor/patient/item/bodyPart/doIt constructor arguments")
expect(removeAction:isValidStart() and removeAction:isValid(), "valid guarded removal admits native start and running checks")
expect(removeAction:complete() and nativeCalls.complete == 1, "valid removal delegates native completion once")
bodyPart.bandagedNow = false
expect(not removeAction:isValid() and not removeAction:complete() and nativeCalls.complete == 1,
    "removal rejects an uncovered part without native completion")
bodyPart.bandagedNow = true
operation.armed = false
expect(not removeAction:isValidStart(), "disarmed partial chain cannot start removal")
operation.armed = true
rootInventory.contents[typeA] = nil
expect(not removeAction:isValid() and not removeAction:complete(), "missing selected root item prevents native removal")
rootInventory.contents[typeA] = true
local applyAction = Action:new(operation, true)
expect(applyAction.item == typeA, "application uses the selected exact instance")
bodyPart.bandagedNow = true
expect(not applyAction:isValidStart() and not applyAction:complete(), "already-bandaged target blocks apply")
bodyPart.bandagedNow = false
expect(applyAction:isValidStart() and applyAction:complete(), "unbandaged target admits native application")
bodyParts = {
    contains = function(_, value) return value == bodyPart end,
    size = function() return 1 end,
    get = function(_, index) return index == 0 and bodyPart end,
}
expect(applyAction:isValid(), "Change Bandage Action accepts identity through native contains")
bodyParts = {
    size = function() return 1 end,
    get = function(_, index) return index == 0 and bodyPart end,
}
expect(not applyAction:isValid(),
    "Change Bandage Action does not reinterpret native size/get lists as plain arrays")
bodyParts = {
    contains = function() error("native body-part contains failure") end,
    size = function() return 1 end,
    get = function(_, index) return index == 0 and bodyPart end,
}
local containsOk = pcall(function() return applyAction:isValid() end)
expect(not containsOk, "Change Bandage Action propagates native contains failures")
bodyParts = { bodyPart }
actionClient = true
expect(not applyAction:isValidStart() and not applyAction:complete(), "client execution is rejected")
actionClient, actionServer = false, true
expect(not applyAction:isValid() and not applyAction:complete(), "server execution is rejected")
actionServer = false
local cancellationPart = {
    bandagedNow = true, HasInjury = function() return true end, stitched = function() return false end,
    getSplintFactor = function() return 0 end,
    bandaged = function(self) return self.bandagedNow end,
}
bodyParts = { cancellationPart }
rootInventory.contents[typeA] = true
local replacementConsumed = false
local cancellationOperation = {
    doctor = player, patient = player, bodyPart = cancellationPart, item = typeA, armed = true,
    testEffect = function(doIt)
        cancellationPart.bandagedNow = doIt
        if doIt then replacementConsumed = true end
    end,
}
local cancelBeforeRemove = Action:new(cancellationOperation, false)
local cancelBeforeApply = Action:new(cancellationOperation, true)
expect(cancellationPart:bandaged() and not replacementConsumed,
    "cancellation before removal leaves old dressing and replacement untouched")
expect(cancelBeforeRemove:complete() and not cancellationPart:bandaged(),
    "native removal completion exposes the normal uncovered interval")
expect(not replacementConsumed and not cancellationPart:bandaged(),
    "cancellation after removal leaves wound uncovered and replacement unconsumed")
expect(not replacementConsumed and not cancellationPart:bandaged(),
    "cancelled application is not automatically resumed after removal")
cancellationPart.bandagedNow = true
local lostDuringRemoval = Action:new(cancellationOperation, false)
rootInventory.contents[typeA] = nil
local completionsBeforeLoss = nativeCalls.complete
expect(not lostDuringRemoval:complete() and nativeCalls.complete == completionsBeforeLoss
    and cancellationPart:bandaged(),
    "selected item lost during removal blocks completion without changing the old dressing")
expect(not Action:new(cancellationOperation, true):isValidStart(),
    "failed removal does not let application overwrite a still-bandaged target")
rootInventory.contents[typeA] = true
bodyParts = { bodyPart }

local nativeBodyPart = bodyPart
nativeBodyPart.bandagedNow = true
local playerInventory = rootInventory
playerInventory.contents[typeA] = true
typeA.container = playerInventory
local playerContainers = { root }
local playerMock = {
    getInventory = function() return playerInventory end,
    getBodyDamage = function() return { getBodyParts = function() return bodyParts end } end,
    isLocalPlayer = function() return true end, getPlayerNum = function() return 0 end,
    getX = function() return 10 end, getY = function() return 20 end,
}
player = playerMock
local menuOptions, menuCalls, nativeCallsCount = {}, 0, 0
local submenu = { addOption = function(self, label, target, callback, argument)
    local option = { label = label, target = target, callback = callback, argument = argument }
    menuOptions[#menuOptions + 1] = option
    return option
end }
local context = {
    addOption = function(self, label, target, callback, argument)
        local option = { label = label, target = target, callback = callback, argument = argument }
        menuOptions[#menuOptions + 1] = option
        return option
    end,
    getNew = function() return submenu end,
    addSubMenu = function() end,
}
local queued, inserted, refuseInsertion, refuseAdd = {}, {}, nil, false
local panelType = {
    DidPatientMove = function() return false end,
    doBodyPartContextMenu = function(self, part)
        nativeCallsCount = nativeCallsCount + 1
        self.nativeEntry = true
        return "native-result"
    end,
}
panelType.character = playerMock
local dispatcher = { new = function(_, doctor, handler, fullType)
    return { character = doctor, handler = handler, fullType = fullType }
end }
local integrationEnv
integrationEnv = setmetatable({
    require = function(name)
        if name == "XpSystem/ISUI/ISHealthPanel" or name == "ISUI/ISInventoryPaneContextMenu"
                or name == "TimedActions/ISInventoryTransferUtil" then return end
        if name == "change-bandage/ChangeBandagePolicy" then return Policy end
        if name == "change-bandage/ChangeBandageAction" then return Action end
        error("unexpected integration require " .. name)
    end,
    ISHealthPanel = panelType,
    ISContextMenu = { get = function()
        error("feature must not call the clearing ISContextMenu.get after native menu creation")
    end },
    ISInventoryPaneContextMenu = { getContainers = function() return playerContainers end },
    ISInventoryTransferUtil = { newInventoryTransferAction = function(_, selected, source, destination)
        return {
            character = playerMock,
            selected = selected,
            source = source,
            destination = destination,
            transfer = function(self)
                playerInventory.contents[self.selected] = true
                self.selected.container = self.destination
            end,
        }
    end },
    HealthPanelAction = dispatcher,
    ISTimedActionQueue = {
        add = function(action)
            if refuseAdd then return nil end
            queued[#queued + 1] = action
            return {}
        end,
        addAfter = function(anchor, action)
            inserted[#inserted + 1] = { anchor = anchor, action = action }
            if refuseInsertion == #inserted then return nil end
            return {}, action
        end,
    },
    getSpecificPlayer = function() return playerMock end,
    getPlayerContextMenu = function() menuCalls = menuCalls + 1; return context end,
    getText = function() return "Change bandage" end,
    isClient = function() return false end, isServer = function() return false end,
}, { __index = _G })
local integration = loadModule("mods/modelus/common/media/lua/client/change-bandage/ChangeBandage.lua", integrationEnv)
expect(integration.install() and integration.install(), "integration install is idempotent")
local menuResult = panelType.doBodyPartContextMenu(panelType, nativeBodyPart, 1, 2)
expect(menuResult == "native-result" and nativeCallsCount == 1 and panelType.nativeEntry,
    "wrapper invokes original exactly once and preserves its result")
expect(#menuOptions == 5 and menuOptions[1].label == "Change bandage"
    and menuOptions[2].label == "Bandage" and menuOptions[2].itemForTexture == typeA
    and menuOptions[2].argument == "Base.Bandage",
    "menu appends native-named material option and leaves original native menu")
expect(menuCalls == 1, "feature appends to existing player context without reacquiring a clearing context")
local beforeSelection = #queued
local inventoryBeforeSelection = 0
for _ in pairs(playerInventory.contents) do inventoryBeforeSelection = inventoryBeforeSelection + 1 end
menuOptions[2].callback(menuOptions[2].target, menuOptions[2].argument)
expect(#queued == beforeSelection + 1 and #inserted == 0,
    "selection enqueues dispatcher without immediate health or inventory mutation")
local inventoryAfterSelection = 0
for _ in pairs(playerInventory.contents) do inventoryAfterSelection = inventoryAfterSelection + 1 end
expect(nativeBodyPart:bandaged() and inventoryAfterSelection == inventoryBeforeSelection,
    "UI selection does not mutate wound state or inventory")
local gate = queued[#queued]
gate.handler:perform(gate, gate.fullType)
expect(#inserted == 2 and inserted[1].anchor == gate and inserted[2].anchor == inserted[1].action
    and inserted[1].action.modelusDoIt == false and inserted[2].action.modelusDoIt == true,
    "native addAfter chain orders removal then application contiguously after dispatcher")
expect(inserted[1].action.modelusOperation.armed == true, "operation arms only after both successors are admitted")

inserted = {}
menuOptions[4].callback(menuOptions[4].target, menuOptions[4].argument)
local nestedGate = queued[#queued]
nestedGate.handler:perform(nestedGate, nestedGate.fullType)
expect(#inserted == 3 and inserted[1].action.selected == infected
    and inserted[1].anchor == nestedGate and inserted[2].anchor == inserted[1].action
    and inserted[2].action.modelusDoIt == false and inserted[3].action.modelusDoIt == true,
    "nested reachable material is transferred before removal and application")
expect(not rootInventory:contains(infected), "nested material is not treated as root-inventory-ready before transfer")
expect(not inserted[2].action:isValid() and not inserted[2].action:complete(),
    "no-op transfer cannot permit a guarded removal")
inserted[1].action:transfer()
expect(rootInventory:contains(infected), "prepared nested material reaches the root inventory")

local lootRoot = container()
local lootMaterial = item("Base.LootBandage", 1, lootRoot, "Loot Bandage")
lootRoot.items = { lootMaterial }
playerContainers = { root, lootRoot }
panelType.doBodyPartContextMenu(panelType, nativeBodyPart)
local lootOption
for _, option in ipairs(menuOptions) do
    if option.argument == "Base.LootBandage" then lootOption = option; break end
end
expect(lootOption ~= nil, "native loot root contributes a distinct selectable full type")
inserted = {}
lootOption.callback(lootOption.target, lootOption.argument)
local lootGate = queued[#queued]
lootGate.handler:perform(lootGate, lootGate.fullType)
expect(#inserted == 3 and inserted[1].action.selected == lootMaterial
    and inserted[1].action.source == lootRoot and inserted[2].action.modelusDoIt == false
    and inserted[3].action.modelusDoIt == true,
    "loot-source transfer is inserted before native removal and application")
playerContainers = { root }

local selectedTarget, selectedType = menuOptions[2].target, menuOptions[2].argument
local queueCount = #queued
local originalRootItems = root.items
root.items = { duplicate, dirty, excluded }
expect(integration.onSelect(selectedTarget, selectedType), "delayed selection accepts the chosen type's current instance")
local changedFirstGate = queued[#queued]
changedFirstGate.handler:perform(changedFirstGate, changedFirstGate.fullType)
expect(inserted[#inserted - 1].action.modelusOperation.item == duplicate,
    "execution re-resolves first current instance rather than retaining stale UI instance")
root.items = { dirty, excluded }
expect(not integration.onSelect(selectedTarget, selectedType) and #queued == queueCount + 1,
    "a disappeared chosen type is rejected without falling back to another available type")
root.items = originalRootItems

refuseAdd = true
expect(not integration.onSelect(selectedTarget, selectedType) and #queued == queueCount + 1,
    "native initial add refusal admits no dispatcher or successors")
refuseAdd = false

local constructedActions = {}
local originalActionNew = Action.new
Action.new = function(class, ...)
    local action = originalActionNew(class, ...)
    constructedActions[#constructedActions + 1] = action
    return action
end
for refusal = 1, 3 do
    infected.container = child
    rootInventory.contents[infected] = nil
    inserted, refuseInsertion = {}, refusal
    menuOptions[4].callback(menuOptions[4].target, menuOptions[4].argument)
    local partialGate = queued[#queued]
    partialGate.handler:perform(partialGate, partialGate.fullType)
    local removal = constructedActions[#constructedActions - 1]
    expect(#inserted == refusal and removal.modelusDoIt == false
        and removal.modelusOperation.armed == false,
        "refusal at transfer/remove/apply addAfter boundary " .. refusal .. " leaves chain disarmed")
end
Action.new = originalActionNew
for refusal = 1, 2 do
    inserted, refuseInsertion = {}, refusal
    menuOptions[2].callback(menuOptions[2].target, menuOptions[2].argument)
    local partialGate = queued[#queued]
    partialGate.handler:perform(partialGate, partialGate.fullType)
    expect(#inserted == refusal and constructedActions[#constructedActions - 1].modelusDoIt == false
        and constructedActions[#constructedActions - 1].modelusOperation.armed == false,
        "root-only remove/apply insertion refusal " .. refusal .. " leaves chain disarmed")
end
inserted, refuseInsertion = {}, nil

inserted, refuseInsertion = {}, 2
menuOptions[2].callback(menuOptions[2].target, menuOptions[2].argument)
local refusedGate = queued[#queued]
refusedGate.handler:perform(refusedGate, refusedGate.fullType)
expect(#inserted == 2 and inserted[1].action.modelusOperation.armed == false,
    "application insertion refusal leaves already inserted removal disarmed")
refuseInsertion = nil

nativeBodyPart.injured = false
local optionCount = #menuOptions
panelType.doBodyPartContextMenu(panelType, nativeBodyPart)
expect(#menuOptions == optionCount, "healed bandaged part does not offer replacement")
nativeBodyPart.injured = true
nativeBodyPart.bandagedNow = false
panelType.doBodyPartContextMenu(panelType, nativeBodyPart)
expect(#menuOptions == optionCount, "unbandaged part does not offer replacement")
nativeBodyPart.bandagedNow = true
nativeBodyPart.injured = false
nativeBodyPart.stitched = function() return true end
panelType.doBodyPartContextMenu(panelType, nativeBodyPart)
expect(#menuOptions > optionCount, "stitched bandaged part offers replacement")
optionCount = #menuOptions
nativeBodyPart.stitched = function() return false end
nativeBodyPart.getSplintFactor = function() return 1 end
panelType.doBodyPartContextMenu(panelType, nativeBodyPart)
expect(#menuOptions > optionCount, "splinted bandaged part offers replacement")
optionCount = #menuOptions
nativeBodyPart.getSplintFactor = function() return 0 end
nativeBodyPart.injured = true
panelType.blockingMessage = true
panelType.doBodyPartContextMenu(panelType, nativeBodyPart)
expect(#menuOptions == optionCount, "blocking health panel omits feature option")
panelType.blockingMessage = false
panelType.otherPlayer = {}
panelType.doBodyPartContextMenu(panelType, nativeBodyPart)
expect(#menuOptions == optionCount, "foreign patient omits feature option")
panelType.otherPlayer = nil
local staleRequest = menuOptions[2].target
panelType.DidPatientMove = function() return true end
expect(not integration.onSelect(staleRequest, "Base.Bandage"), "movement invalidates delayed request")
panelType.DidPatientMove = function() return false end
local priorPatient = panelType.character
panelType.character = {}
expect(not integration.onSelect(staleRequest, "Base.Bandage"), "changed panel patient invalidates delayed request")
panelType.character = priorPatient
local oldParts = bodyParts
bodyParts = {}
expect(not integration.onSelect(staleRequest, "Base.Bandage"), "removed body part invalidates delayed request")
bodyParts = oldParts
nativeBodyPart.injured = false
expect(not integration.onSelect(staleRequest, "Base.Bandage"), "healed condition invalidates delayed request")
nativeBodyPart.injured = true
playerContainers = {}
panelType.doBodyPartContextMenu(panelType, nativeBodyPart)
expect(#menuOptions == optionCount, "no reachable material omits the feature option")
playerContainers = { root }
integrationEnv.isClient = function() return true end
panelType.doBodyPartContextMenu(panelType, nativeBodyPart)
expect(#menuOptions == optionCount, "multiplayer client state is unsupported")
integrationEnv.isClient = function() return false end
integrationEnv.isServer = function() return true end
panelType.doBodyPartContextMenu(panelType, nativeBodyPart)
expect(#menuOptions == optionCount, "server execution omits feature option")

print("PASS tests/lua/change_bandage_runtime_test.lua (" .. assertions .. " assertions)")
return assertions
