local CoreDiagnostics = require "modelus-core/Diagnostics"
local LootContainers = require "modelus-core/LootContainers"
local CONTAINER_NAMESPACE = "Modelus.AutoLoot.DisabledV1"
require "TimedActions/ISInventoryTransferAction"
require "ISUI/ISInventoryPaneContextMenu"
require "item-identification/ItemIdentification"
require "auto-loot/AutoLootPolicy"
require "auto-loot/AutoLootSources"
require "auto-loot/AutoLootDiagnostics"

ModelusAutoLoot = ModelusAutoLoot or {}
ModelusAutoLoot.POLL_INTERVAL = 60
ModelusAutoLoot._ticks = 0
ModelusAutoLoot.MOD_DATA_KEY = "modelusAutoLootAllowlist"
ModelusAutoLoot.MAX_CANDIDATES_PER_SOURCE = 5

local Policy = ModelusAutoLootPolicy
local Sources = ModelusAutoLootSources
local Diagnostics = ModelusAutoLootDiagnostics
local primaryDiagnosticSnapshot
local function isPrimaryDiagnosticSnapshot(snapshot)
    return snapshot ~= nil and snapshot == primaryDiagnosticSnapshot
end

local function observedBoolean(ok, value)
    if not ok or type(value) ~= "boolean" then return "unknown" end
    return value
end

function ModelusAutoLoot.loadAllowlist(player)
    if not player then
        Diagnostics.observe("allowlist", { count = 0, status = "missing_player" })
        return {}
    end
    local ok, modData = pcall(function() return player:getModData() end)
    if not ok or not modData then
        Diagnostics.observe("allowlist", { count = 0, status = ok and "missing_mod_data" or "mod_data_error" })
        return {}
    end
    local types = Policy.parseAllowlist(modData[ModelusAutoLoot.MOD_DATA_KEY])
    Diagnostics.observe("allowlist", { count = #types, status = "parsed" })
    return types
end

function ModelusAutoLoot.saveAllowlist(player, types)
    if not player then return false end
    local ok, modData = pcall(function() return player:getModData() end)
    if not ok or not modData then return false end
    modData[ModelusAutoLoot.MOD_DATA_KEY] = Policy.serializeAllowlist(types)
    return true
end

function ModelusAutoLoot.isTypeAllowed(player, fullType)
    if not Policy.isValidFullType(fullType) then return false end
    for _, allowed in ipairs(ModelusAutoLoot.loadAllowlist(player)) do
        if allowed == fullType then return true end
    end
    return false
end

function ModelusAutoLoot.toggleTypeAllowed(player, fullType)
    if not player or not Policy.isValidFullType(fullType) then return false end
    local types = ModelusAutoLoot.loadAllowlist(player)
    local enabled = Policy.toggleType(types, fullType)
    ModelusAutoLoot.saveAllowlist(player, types)
    Diagnostics.reset()
    return enabled
end

function ModelusAutoLoot.isPlayerUnavailable(player)
    if not player then return true end
    local okDead, dead = pcall(function() return player:isDead() end)
    local okVehicle, vehicle = pcall(function() return player:getVehicle() end)
    local okMoving, moving = pcall(function() return player:isPlayerMoving() end)
    local okAttacking, attacking = pcall(function() return player:isAttacking() end)
    local okStrafing, strafing = pcall(function() return player:isStrafing() end)
    Diagnostics.observe("unavailable", { status = "checked", okDead = okDead, dead = observedBoolean(okDead, dead),
        okVehicle = okVehicle, vehiclePresent = observedBoolean(okVehicle, vehicle ~= nil),
        okMoving = okMoving, moving = observedBoolean(okMoving, moving),
        okAttacking = okAttacking, attacking = observedBoolean(okAttacking, attacking),
        okStrafing = okStrafing, strafing = observedBoolean(okStrafing, strafing) })
    return not (okDead and okVehicle and okMoving and okAttacking and okStrafing)
        or dead == true or vehicle ~= nil or moving == true or attacking == true or strafing == true
end

function ModelusAutoLoot.isPlayerOwnedContainer(player, source)
    if not player or not source then return true end
    return Sources.traceSource(player, source) == nil
end

function ModelusAutoLoot.isEligible(player, source, item, allowedTypes, snapshot)
    if not player or not source or not item or ModelusAutoLoot.isPlayerUnavailable(player) then
        Diagnostics.observe("item", { typeObserved = false, reason = "input_or_unavailable" })
        return false
    end
    snapshot = snapshot or Sources.collectSnapshot(player, false)
    local actualSource, root = Sources.validateCandidate(player, item, source, nil, snapshot)
    if actualSource ~= source then
        Diagnostics.observe("item", { typeObserved = false, reason = "source_validation" })
        return false
    end
    if LootContainers.readDisabled(root, CONTAINER_NAMESPACE) then return false end

    local observedMethod = "getFullType"
    local observedFullType = false
    local observedFullTypeValue
    local observedAllowed = false
    local ok, result = pcall(function()
        local fullType = item:getFullType()
        observedFullType = true
        observedFullTypeValue = fullType
        local matched = false
        for _, allowedType in ipairs(allowedTypes or {}) do
            if allowedType == fullType then matched = true; break end
        end
        observedAllowed = matched
        observedMethod = "isInPlayerInventory"
        local inPlayerInventory = item:isInPlayerInventory()
        local owned = inPlayerInventory
        if not inPlayerInventory then
            observedMethod = "isEquipped"
            owned = item:isEquipped()
        end
        observedMethod = "isUnwanted"
        local unwanted = item:isUnwanted(player)
        observedMethod = "isBroken"
        local broken = item:isBroken()
        observedMethod = "instanceof(Food)"
        local isFood = instanceof(item, "Food")
        if type(isFood) ~= "boolean" then
            Diagnostics.observe("item", { typeObserved = true, fullType = fullType,
                owned = observedBoolean(true, owned), unwanted = observedBoolean(true, unwanted),
                broken = observedBoolean(true, broken), foodClassUnknown = true, reason = "food_class_unknown",
                item = item, allowed = matched, matched = matched })
            return false
        end
        observedMethod = "isRotten"
        local rotten = isFood and item:isRotten()
        local policyResult = Policy.shouldLoot(allowedTypes, fullType, owned, unwanted, broken, rotten)
        if not policyResult then
            Diagnostics.observe("item", { typeObserved = true, fullType = fullType, allowed = matched,
                matched = matched, owned = observedBoolean(true, owned), unwanted = observedBoolean(true, unwanted),
                broken = observedBoolean(true, broken), food = isFood, rotten = observedBoolean(true, rotten),
                reason = not matched and "not_allowed" or owned and "owned" or unwanted and "unwanted"
                    or broken and "broken" or rotten and "rotten" or "invalid_type", item = item })
            return false
        end
        observedMethod = "getInventory"
        local inventory = player:getInventory()
        observedMethod = "isRemoveItemAllowed"
        local removeAllowed = source:isRemoveItemAllowed(item)
        if not removeAllowed then
            Diagnostics.observe("item", { typeObserved = true, fullType = fullType, allowed = true,
                matched = true, owned = observedBoolean(true, owned), unwanted = observedBoolean(true, unwanted),
                broken = observedBoolean(true, broken), food = isFood, rotten = observedBoolean(true, rotten),
                removal = observedBoolean(true, removeAllowed), reason = "removal_denied", item = item })
            return removeAllowed and false
        end
        observedMethod = "isItemAllowed"
        local destinationAllowed = inventory:isItemAllowed(item)
        if not destinationAllowed then
            Diagnostics.observe("item", { typeObserved = true, fullType = fullType, allowed = true,
                matched = true, owned = observedBoolean(true, owned), unwanted = observedBoolean(true, unwanted),
                broken = observedBoolean(true, broken), food = isFood, rotten = observedBoolean(true, rotten),
                removal = observedBoolean(true, removeAllowed), destination = observedBoolean(true, destinationAllowed),
                reason = "destination_denied", item = item })
            return destinationAllowed and false
        end
        observedMethod = "hasRoomFor"
        local capacity = inventory:hasRoomFor(player, item)
        Diagnostics.observe("item", { typeObserved = true, fullType = fullType, allowed = true, matched = true,
            owned = observedBoolean(true, owned), unwanted = observedBoolean(true, unwanted),
            broken = observedBoolean(true, broken), food = isFood, rotten = observedBoolean(true, rotten),
            removal = observedBoolean(true, removeAllowed), destination = observedBoolean(true, destinationAllowed),
            capacity = observedBoolean(true, capacity), reason = capacity and "eligible" or "capacity", item = item })
        return capacity
    end)
    if not ok then
        Diagnostics.observe("item", { typeObserved = observedFullType, reason = "exception",
            item = observedFullType and item or nil, fullType = observedFullTypeValue,
            allowed = observedFullType and observedAllowed or false, matched = observedAllowed })
        Diagnostics.observe("native.failure", { method = observedMethod, error = result,
            broad = "discovery", refresh = isPrimaryDiagnosticSnapshot(snapshot) })
    end
    return ok and result == true
end

function ModelusAutoLoot.selectCandidates(player, source, snapshot)
    if ModelusAutoLoot.isPlayerUnavailable(player) then return {} end
    snapshot = snapshot or Sources.collectSnapshot(player, false)
    if not snapshot or not snapshot.rootSet[source] then return {} end
    if LootContainers.readDisabled(source, CONTAINER_NAMESPACE) then return {} end
    local allowed = ModelusAutoLoot.loadAllowlist(player)
    local values, stack, visitedItems, visitedContainers, classKnown = {}, { source }, {}, {}, {}
    while #stack > 0 do
        local container = table.remove(stack)
        if not visitedContainers[container] then
            visitedContainers[container] = true
            Diagnostics.observe("walk", { containers = 1 })
            local okItems, items, itemsError = pcall(function() return container:getItems() end)
            if not okItems or not items then
                Diagnostics.observe("guard", { site = "walk", method = "getItems",
                    predicate = okItems and "value" or "value", ok = false })
                if not okItems then Diagnostics.observe("native.failure", { method = "getItems", error = itemsError,
                    broad = "discovery", refresh = isPrimaryDiagnosticSnapshot(snapshot) }) end
            end
            local okSize, size = false, nil
            local sizeError
            if okItems and items then okSize, size, sizeError = pcall(function() return items:size() end) end
            if okItems and items and (not okSize or type(size) ~= "number" or size < 0 or size % 1 ~= 0) then
                Diagnostics.observe("guard", { site = "walk", method = "size",
                    predicate = type(size) ~= "number" and "type" or "value", ok = false })
                if not okSize then Diagnostics.observe("native.failure", { method = "size", error = sizeError,
                    broad = "discovery", refresh = isPrimaryDiagnosticSnapshot(snapshot) }) end
            end
            if okSize and type(size) == "number" and size >= 0 and size % 1 == 0 then
                local children = {}
                for index = 0, size - 1 do
                    local okItem, item, itemError = pcall(function() return items:get(index) end)
                    if not okItem then
                        Diagnostics.observe("guard", { site = "walk", method = "get", predicate = "value", ok = false })
                        Diagnostics.observe("native.failure", { method = "get", error = itemError,
                            broad = "discovery", refresh = isPrimaryDiagnosticSnapshot(snapshot) })
                    end
                    if okItem and item and not visitedItems[item] then
                        visitedItems[item] = true
                        values[#values + 1] = item
                        Diagnostics.observe("walk", { traversed = 1 })
                        local okBag, isBag, bagError = pcall(function() return instanceof(item, "InventoryContainer") end)
                        classKnown[item] = okBag and type(isBag) == "boolean"
                        if not classKnown[item] then
                            Diagnostics.observe("guard", { site = "walk", method = "instanceof(InventoryContainer)",
                                predicate = okBag and "type" or "value", ok = false })
                            if not okBag then Diagnostics.observe("native.failure", {
                                method = "instanceof(InventoryContainer)", error = bagError,
                                broad = "discovery", refresh = isPrimaryDiagnosticSnapshot(snapshot) }) end
                            -- This item's class is unknown; do not descend or consider it eligible.
                        elseif isBag then
                            local okInventory, inventory, inventoryError = pcall(function() return item:getInventory() end)
                            local okParent, parentContainer, parentError = pcall(function() return item:getContainer() end)
                            local okMembership, membership, membershipError = pcall(function() return container:contains(item) end)
                            local okContaining, containingItem = false, nil
                            local containingError
                            if okInventory and inventory then
                                okContaining, containingItem, containingError = pcall(function() return inventory:getContainingItem() end)
                            end
                            if okInventory and inventory and okParent and parentContainer == container
                                    and okMembership and membership == true and okContaining and containingItem == item
                                    and Sources.traceSource(player, inventory) == snapshot.rootSet[source].container then
                                children[#children + 1] = inventory
                            else
                                Diagnostics.observe("guard", { site = "walk", method = "bag-descent",
                                    predicate = "mismatch", ok = false })
                            end
                            if not okInventory then Diagnostics.observe("native.failure", { method = "getInventory", error = inventoryError, broad = "discovery", refresh = isPrimaryDiagnosticSnapshot(snapshot) }) end
                            if not okParent then Diagnostics.observe("native.failure", { method = "getContainer", error = parentError, broad = "discovery", refresh = isPrimaryDiagnosticSnapshot(snapshot) }) end
                            if not okMembership then Diagnostics.observe("native.failure", { method = "contains", error = membershipError, broad = "discovery", refresh = isPrimaryDiagnosticSnapshot(snapshot) }) end
                            if okInventory and inventory and not okContaining then Diagnostics.observe("native.failure", { method = "getContainingItem", error = containingError, broad = "discovery", refresh = isPrimaryDiagnosticSnapshot(snapshot) }) end
                        end
                    end
                end
                for index = #children, 1, -1 do stack[#stack + 1] = children[index] end
            end
        end
    end
    local candidates = Policy.uniqueEligible(values, function(item)
        local okSource, actualSource, sourceError = pcall(function() return item:getContainer() end)
        if not okSource then
            Diagnostics.observe("item", { typeObserved = false, reason = "source_lookup" })
            Diagnostics.observe("native.failure", { method = "getContainer", error = sourceError,
                broad = "discovery", refresh = isPrimaryDiagnosticSnapshot(snapshot) })
            return false
        end
        if classKnown[item] ~= true then
            Diagnostics.observe("item", { typeObserved = false, reason = "item_class_unknown" })
            return false
        end
        return ModelusAutoLoot.isEligible(player, actualSource, item, allowed, snapshot)
    end, ModelusAutoLoot.MAX_CANDIDATES_PER_SOURCE)
    for _ = 1, #candidates do Diagnostics.observe("candidate", {}) end
    return candidates
end

function ModelusAutoLoot.canCollect(player, item, expectedSource, expectedRoot)
    if not player or not item or ModelusAutoLoot.isPlayerUnavailable(player) then return false end
    local okSource, source = pcall(function() return item:getContainer() end)
    if not okSource or not source then return false end
    local snapshot = Sources.collectSnapshot(player, false)
    local actualSource, root = Sources.validateCandidate(player, item, expectedSource, expectedRoot, snapshot)
    if actualSource ~= source or not root then return false end
    return ModelusAutoLoot.isEligible(player, source, item, ModelusAutoLoot.loadAllowlist(player), snapshot)
end

local Lists = require "modelus-core/Lists"
local ItemSelection = require "modelus-core/ItemSelection"
local function addDistinct(items, item)
    if not item then return true end
    return not Lists.appendUnique(items, item) or #items <= 1
end

local function addContextRow(items, row)
    if not row then return true end

    if instanceof(row, "InventoryItem") then
        return addDistinct(items, row)
    end

    if not row.items then return false end
    for _, item in ipairs(row.items) do
        if not addDistinct(items, item) then return false end
    end
    return true
end

local function contextMatchesSelected(contextItems, selectedItem)
    if not contextItems or not selectedItem then return false end

    local actualItems = {}
    for _, row in ipairs(contextItems) do
        if not addContextRow(actualItems, row) then return false end
    end
    return #actualItems == 1 and actualItems[1] == selectedItem
end

local function toggleContainer(root, isCurrent)
    if type(isCurrent) ~= "function" or not isCurrent() then return end
    local disabled, editable = LootContainers.readDisabled(root, CONTAINER_NAMESPACE)
    if editable then LootContainers.writeDisabled(root, CONTAINER_NAMESPACE, not disabled) end
end

local function addContainerOption(playerNum, context, root, isCurrent, title)
    local disabled, editable = LootContainers.readDisabled(root, CONTAINER_NAMESPACE)
    if not editable then return false end
    local label = getText("ContextMenu_ModelusAutoLootAllowContainer")
    if title then label = label .. ": " .. title end
    local option = context:addOption(label, root, toggleContainer, isCurrent)
    context:setOptionChecked(option, not disabled)
    return true
end

local function onLootItemContext(playerNum, context, items)
    local root = LootContainers.getDisplayedRoot(playerNum)
    if root and LootContainers.itemsMatchRoot(root, items) then
        addContainerOption(playerNum, context, root, function() return LootContainers.getDisplayedRoot(playerNum) == root end)
    end
end

local function onEmptyLootContext(playerNum, context, isLoot)
    if isLoot ~= true then return end
    local root = LootContainers.getDisplayedRoot(playerNum)
    if root then
        addContainerOption(playerNum, context, root, function() return LootContainers.getDisplayedRoot(playerNum) == root end)
    end
end

local function onWorldLootContext(playerNum, context, objects, test)
    LootContainers.appendWorldOptions(playerNum, context, objects, test, CONTAINER_NAMESPACE, addContainerOption)
end

local function installEmptyLootContext()
    pcall(function()
        local name = "OnFillInventoryContextMenuNoItems"
        local event = Events[name]
        if not event or type(event.Add) ~= "function" then
            if not LuaEventManager or type(LuaEventManager.AddEvent) ~= "function" then return end
            LuaEventManager.AddEvent(name)
            event = Events[name]
        end
        if event and type(event.Add) == "function" and ModelusAutoLoot.emptyLootEvent ~= event then
            event.Add(onEmptyLootContext)
            ModelusAutoLoot.emptyLootEvent = event
        end
    end)
end

local function onFillInventoryObjectContextMenu(playerNum, context, items)
    onLootItemContext(playerNum, context, items)
    if playerNum ~= 0 then return end

    local selectedItem = ItemSelection.getSelectedItem()
    if not contextMatchesSelected(items, selectedItem) then return end

    local player = getSpecificPlayer(playerNum)
    if not player then return end

    local fullType = selectedItem:getFullType()
    local option
    local isSelected = ModelusAutoLoot.isTypeAllowed(player, fullType)

    local label = isSelected
        and (getText("ContextMenu_ModelusAutoLootStop") .. " " .. fullType)
        or (getText("ContextMenu_ModelusAutoLootStart") .. " " .. fullType)
    local capturedPlayer = player
    local capturedType = fullType
    option = context:addOption(label, nil, function()
        ModelusAutoLoot.toggleTypeAllowed(capturedPlayer, capturedType)
    end)
    context:setOptionChecked(option, isSelected == true)
end

local ModelusAutoLootTransferAction = ISInventoryTransferAction:derive("ModelusAutoLootTransferAction")

function ModelusAutoLootTransferAction:isValid()
    if self.modelusAborted or self.item ~= self.modelusExpectedItem then
        Diagnostics.observe("action", { counter = "validationFalse", outcome = "validation_false" })
        return false
    end
    if not ModelusAutoLoot.canCollect(self.character, self.modelusExpectedItem,
            self.modelusExpectedSource, self.modelusExpectedRoot) then
        Diagnostics.observe("action", { counter = "validationFalse", outcome = "validation_false" })
        return false
    end
    local okBase, baseValid = pcall(ISInventoryTransferAction.isValid, self)
    if not okBase then
        Diagnostics.observe("action", { counter = "baseError", outcome = "base_error", error = baseValid })
    elseif baseValid ~= true then
        Diagnostics.observe("action", { counter = "baseFalse", outcome = "base_false" })
    end
    return okBase and baseValid == true
end

function ModelusAutoLootTransferAction:start()
    if not self:isValid() then
        Diagnostics.observe("action", { deferred = true, outcome = "start_rejected" })
        self.modelusAborted = true
        self:forceStop()
        return
    end
    ISInventoryTransferAction.start(self)
end

function ModelusAutoLootTransferAction:transferItem(item)
    if item ~= self.modelusExpectedItem or not self:isValid() then
        Diagnostics.observe("action", { deferred = true, outcome = "transfer_rejected" })
        self.modelusAborted = true
        self:forceStop()
        return
    end
    ISInventoryTransferAction.transferItem(self, item)
end

function ModelusAutoLootTransferAction:canMergeAction()
    return false
end

local function playerIsIdle(player)
    if not player then return false end
    local playerNum = player:getPlayerNum()
    if playerNum ~= 0 then return false end

    local okDead, isDead = pcall(function() return player:isDead() end)
    local okGhost, isGhost = pcall(function() return player:isGhostMode() end)
    local okVehicle, vehicle = pcall(function() return player:getVehicle() end)
    local okMoving, moving = pcall(function() return player:isPlayerMoving() end)
    local okBusy, busy = pcall(function()
        return ISTimedActionQueue.isPlayerDoingAction(player)
    end)

    local idle = okDead and not isDead
        and okGhost and not isGhost
        and okVehicle and not vehicle
        and okMoving and not moving
        and okBusy and not busy
    local idleFields = ModelusAutoLoot._diagnosticIdleFields or {}
    ModelusAutoLoot._diagnosticIdleFields = idleFields
    idleFields.okDead, idleFields.dead = okDead, isDead
    idleFields.okGhost, idleFields.ghost = okGhost, isGhost
    idleFields.okVehicle, idleFields.vehiclePresent = okVehicle, vehicle ~= nil
    idleFields.okMoving, idleFields.moving = okMoving, moving
    idleFields.okBusy, idleFields.busy = okBusy, busy
    Diagnostics.onFrame(playerNum, idleFields,
        idle)
    return idle
end

local function tryQueueFromSource(player, source, snapshot)
    local candidates = ModelusAutoLoot.selectCandidates(player, source, snapshot)

    for index = 1, #candidates do
        local item = candidates[index]
        local sourceOk, sourceContainer = pcall(function() return item:getContainer() end)
        if not sourceOk then sourceContainer = nil end
        local _, root = Sources.validateCandidate(player, item, sourceContainer, nil, snapshot)
        if item and sourceContainer and root then
            local action = ModelusAutoLootTransferAction:new(
                player, item, sourceContainer, player:getInventory())
            Diagnostics.observe("action", { counter = "actionsBuilt" })
            action.srcContainer = sourceContainer
            action.destContainer = player:getInventory()
            action.modelusExpectedItem = item
            action.modelusExpectedSource = sourceContainer
            action.modelusExpectedRoot = root
            local okValid, isValid = pcall(function() return action:isValid() end)
            if not okValid then Diagnostics.observe("action", { counter = "validationError", outcome = "validation_error" }) end
            if okValid and isValid then
                Diagnostics.observe("action", { counter = "addAttempts" })
                local addResult = ISTimedActionQueue.add(action)
                Diagnostics.observe("action", { counter = addResult == nil and "addNil" or "addPresent" })
                return true
            end
        end
    end
    return false
end

local function onPlayerUpdate(player)
    if not playerIsIdle(player) then return end

    ModelusAutoLoot._ticks = ModelusAutoLoot._ticks + 1
    if ModelusAutoLoot._ticks < ModelusAutoLoot.POLL_INTERVAL then return end
    ModelusAutoLoot._ticks = 0

    Diagnostics.observe("poll.begin", {})
    local snapshot = Sources.collectSnapshot(player, true)
    if not snapshot then Diagnostics.finishPoll("snapshot-nil"); return end
    primaryDiagnosticSnapshot = snapshot
    for _, root in ipairs(snapshot.roots) do
        if tryQueueFromSource(player, root.container, snapshot) then
            Diagnostics.finishPoll("queued")
            primaryDiagnosticSnapshot = nil
            return
        end
    end
    Diagnostics.finishPoll("exhausted")
    primaryDiagnosticSnapshot = nil
end

Events.OnFillInventoryObjectContextMenu.Add(onFillInventoryObjectContextMenu)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
installEmptyLootContext()
pcall(require, "ISUI/ISInventoryPage")
pcall(require, "ISUI/ISInventoryPane")
LootContainers.installIconContext(CONTAINER_NAMESPACE, addContainerOption)
if LootContainers.installOccupiedWhitespaceContext(CONTAINER_NAMESPACE, addContainerOption)
        and Events.OnPreFillInventoryObjectContextMenu
        and ModelusAutoLoot.preFillEvent ~= Events.OnPreFillInventoryObjectContextMenu then
    Events.OnPreFillInventoryObjectContextMenu.Add(LootContainers.recordOccupiedPreFill)
    ModelusAutoLoot.preFillEvent = Events.OnPreFillInventoryObjectContextMenu
end
if LootContainers.installWorldContext() and Events.OnFillWorldObjectContextMenu
        and ModelusAutoLoot.worldEvent ~= Events.OnFillWorldObjectContextMenu then
    Events.OnFillWorldObjectContextMenu.Add(onWorldLootContext)
    ModelusAutoLoot.worldEvent = Events.OnFillWorldObjectContextMenu
end

CoreDiagnostics.writeLine("[Modelus][AutoLoot] loaded; Lua runtime active")
