local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function pack(...)
    return { n = select("#", ...), ... }
end

local loadedTables = {}
local function loadTables(env)
    if loadedTables[env] then return loadedTables[env] end
    local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Tables.lua"))
    setfenv(chunk, env)
    loadedTables[env] = chunk()
    return loadedTables[env]
end

local player = {}
function player:getPlayerNum() return 0 end
function player:isDead() return false end
function player:getVehicle() return nil end
local forbiddenCalls = { factory = 0, walk = 0, drop = 0, bulk = 0, tidyAbort = 0, activate = 0, selectContainer = 0 }
local itemA, itemB, sourceA, sourceB, destination = {}, {}, {}, {}, {}
local expectedPairs = {}
local mutationCalls = { AddItem = 0, setItems = 0, remove = 0, clone = 0, worldItem = 0 }
for _, container in ipairs({ sourceA, sourceB, destination }) do
    function container:AddItem() mutationCalls.AddItem = mutationCalls.AddItem + 1 end
    function container:setItems() mutationCalls.setItems = mutationCalls.setItems + 1 end
    function container:remove() mutationCalls.remove = mutationCalls.remove + 1 end
    container.Remove = container.remove
end
function itemA:clone() mutationCalls.clone = mutationCalls.clone + 1 end
function itemB:clone() mutationCalls.clone = mutationCalls.clone + 1 end
function itemA:setWorldItem() mutationCalls.worldItem = mutationCalls.worldItem + 1 end
function itemB:setWorldItem() mutationCalls.worldItem = mutationCalls.worldItem + 1 end
function itemA:getID() return 1 end
function itemB:getID() return 2 end
local valid = true
local queueCalls, started, snapshots = 0, 0, 0
local transferType = "ISInventoryTransferAction"
local lastPreviousAction, lastAddedAction
local queue = {
    add = function(action)
        queueCalls = queueCalls + 1
        if action.start then action:start() end
        return nil, "accepted"
    end,
    addAfter = function(previous, action)
        queueCalls = queueCalls + 1
        lastPreviousAction, lastAddedAction = previous, action
        return nil, action
    end,
}
local env
env = setmetatable({
    ModelusNearbyLootModel = {
        validateRow = function(actor, row, snapshot)
            return valid and actor == player and (snapshot == nil or snapshot == "snapshot")
                and row.item:getID() == row.itemId
                and (not expectedPairs[row.item] and row.source == row.root
                    or expectedPairs[row.item] and row.source == expectedPairs[row.item][1]
                        and row.root == expectedPairs[row.item][2])
        end,
    },
    ModelusAutoLootSources = { collectSnapshot = function(actor, refresh)
        snapshots = snapshots + 1
        expect(actor == player and refresh == false, "preflight collects one read-only snapshot")
        return "snapshot"
    end },
    ModelusAutoTidyRuntime = {
        transactions = {},
        abort = function() forbiddenCalls.tidyAbort = forbiddenCalls.tidyAbort + 1 end,
    },
    ISInventoryPane = { getActualItems = function(items) return items end },
    ISInventoryTransferAction = { Type = transferType },
    ISGrabCorpseItem = { Type = "ISGrabCorpseItem" },
    ISEquipHeavyItem = { Type = "ISEquipHeavyItem" },
    ISTimedActionQueue = queue,
    getSpecificPlayer = function(index) if index == 0 then return player end end,
    require = function(path)
        if path == "modelus-core/Tables" then return loadTables(env) end
    end, setmetatable = setmetatable, type = type, pcall = pcall,
    table = table, select = select, ipairs = ipairs, pairs = pairs,
    error = error, tostring = tostring,
}, { __index = function(_, key)
    if key == "next" or key == "xpcall" then return nil end
    return _G[key]
end })
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua"))
setfenv(chunk, env)
local transfer = chunk()
expect(env.next == nil and env.xpcall == nil and type(env.pairs) == "function"
    and type(env.pcall) == "function", "portable transfer sandbox hides unavailable APIs")
local rowA = { item = itemA, itemId = 1, source = sourceA, root = sourceA, kind = "corpse" }
local rowB = { item = itemB, itemId = 2, source = sourceB, root = sourceB, kind = "furniture" }
local payload = { itemA, itemB }
local batch = transfer.capture(player, payload, { [itemA] = rowA, [itemB] = rowB })
expect(transfer.capture(player, {}, {}) == nil
    and transfer.capture(player, { itemA }, {}) == nil
    and transfer.capture(player, { itemA }, { [itemA] = { item = itemB } }) == nil,
    "empty, unmatched and mismatched captures fail closed")
local duplicateBatch = transfer.capture(player, { itemA, itemA }, { [itemA] = rowA })
expect(duplicateBatch and duplicateBatch.records[itemA].source == sourceA,
    "duplicate selected identities produce one record retaining the original source")
expect(batch and batch.records[itemA].source == sourceA and batch.records[itemB].source == sourceB,
    "drag snapshot retains each original item's real source")
rowA.source = {}
expect(batch.records[itemA].source == sourceA, "drag snapshot copies source data rather than retaining a mutable row")
expect(not pcall(function() batch.records[itemA].source = sourceB end)
    and not pcall(function() batch.records[itemB] = rowB end)
    and not pcall(function() batch.player = itemA end),
    "captured rows, record membership and actor identity are immutable")

local action = {
    Type = transferType, character = player, item = itemA, srcContainer = sourceA,
    destContainer = destination,
    isValid = function() return true end,
    start = function(self) started = started + 1; self.started = true end,
    transferItem = function(_, item) return item end,
    canMergeAction = function() return true end,
}
rowA.source = sourceA
local snapshotsBeforePreflight = snapshots
local result = pack(transfer.withBatch(batch, function()
    queue.add(action)
    return nil, "middle", "tail"
end))
expect(result.n == 3 and result[1] == nil and result[2] == "middle" and result[3] == "tail",
    "batch scope preserves nil and multiple native callback returns")
expect(queueCalls == 1 and started == 1 and action.Type == "ModelusNearbyLootTransferAction",
    "native action is decorated before a synchronously-started queue insertion (queue="
        .. tostring(queueCalls) .. ", started=" .. tostring(started) .. ", type=" .. tostring(action.Type) .. ")")
expect(snapshots == snapshotsBeforePreflight + 1,
    "all captured rows share one fresh preflight snapshot before synchronous queue start")
expect(action:transferItem(itemA) == itemA and action:transferItem(itemA) == false,
    "each original can enter native movement at most once")
local batchError = "batch scope restoration probe"
local callbackOk, callbackError = pcall(transfer.withBatch, batch, function()
    error(batchError, 0)
end)
expect(not callbackOk and callbackError == batchError,
    "pcall-only batch scope propagates the original callback error")
local previousMenuOrigin, menuPane = {}, {}
transfer.menuOrigin = previousMenuOrigin
local menuResult = pack(transfer.withMenuOrigin(menuPane, function(a, b)
    expect(transfer.menuOrigin == menuPane, "menu origin is set inside the protected scope")
    return nil, a, b
end, "middle", "tail"))
expect(menuResult.n == 3 and menuResult[1] == nil and menuResult[2] == "middle"
    and menuResult[3] == "tail" and transfer.menuOrigin == previousMenuOrigin,
    "pcall-only menu origin preserves nil/multiple returns and restores its prior value")
local menuErrorOk, menuError = pcall(transfer.withMenuOrigin, menuPane, function()
    error(batchError, 0)
end)
expect(not menuErrorOk and menuError == batchError and transfer.menuOrigin == previousMenuOrigin,
    "pcall-only menu origin propagates the original error and restores scope during failure")
transfer.menuOrigin = nil
local afterErrorAction = {
    Type = transferType, character = player, item = itemA, srcContainer = sourceA,
    destContainer = destination,
}
queue.add(afterErrorAction)
expect(afterErrorAction.Type == transferType and afterErrorAction.modelusNearbyBatch == nil,
    "pcall-only batch scope is removed after an error without leaking to later native queue calls")
local before = queueCalls
valid = false
expect(transfer.withBatch(batch, function() queue.add(action) end) == false and queueCalls == before,
    "stale preflight rejects before queue insertion")

valid = true
local actor2 = {}
local forcedStops = 0
local wrongActorAction = {
    Type = transferType, character = actor2, item = itemA, srcContainer = sourceA,
    destContainer = destination, isValid = function() return true end,
    start = function() error("mismatched actor must never start") end,
    forceStop = function() forcedStops = forcedStops + 1 end,
}
transfer.withBatch(batch, function() queue.add(wrongActorAction) end)
expect(wrongActorAction.modelusNearbyRejected and forcedStops == 1,
    "a captured original cannot be queued for an actor other than the pinned primary player")

local nativeSpecialsCompleted = 0
local bodyAction = {
    Type = "ISGrabCorpseItem", character = player, item = itemA,
    isValid = function() return true end,
    start = function() started = started + 1 end,
    complete = function() nativeSpecialsCompleted = nativeSpecialsCompleted + 1 end,
}
local bodyBatch = transfer.capture(player, { itemA }, { [itemA] = rowA })
transfer.withBatch(bodyBatch, function() queue.add(bodyAction) end)
expect(bodyAction.modelusNearbyBatch == bodyBatch and bodyAction.srcContainer == nil
    and bodyAction.destContainer == nil and bodyAction:complete() == nil
    and bodyAction:complete() == nil and nativeSpecialsCompleted == 1,
    "native body actions retain their native class shape and complete at most once")

local auxiliary = { Type = "ISWearClothing", character = player, item = itemA }
local queueBeforeTidy = queueCalls
env.ModelusAutoTidyRuntime.transactions[player] = { active = true }
expect(transfer.withBatch(batch, function() queue.add(action) end) == false
    and queueCalls == queueBeforeTidy,
    "live Auto Tidy transactions refuse a gesture before touching the native queue")
env.ModelusAutoTidyRuntime.transactions[player] = nil
local queueBeforeBusy = queueCalls
queue.unrelatedPending = { Type = "UnrelatedQueuedAction" }
expect(transfer.withBatch(batch, function() queue.add(auxiliary) end) == nil
    and queueCalls == queueBeforeBusy + 1 and queue.unrelatedPending ~= nil,
    "an unrelated busy native queue does not block a valid captured batch")

local pane = { modelusNearbyLootState = { player = player, rowsByItem = {
    [itemA] = { item = itemA, itemId = 1, source = sourceA, root = sourceA, kind = "corpse" },
} } }
local dragPayload = { itemA }
expect(transfer.captureDrag(pane, dragPayload) ~= nil
    and transfer.getDragBatch(dragPayload).records[itemA].source == sourceA,
    "native drag payload identity retains its captured source batch")
expect(transfer.finishDrag(dragPayload) ~= nil and transfer.getDragBatch(dragPayload) == nil,
    "drag provenance is removed after native receiver cleanup")
local uncapturedPayload = { itemB }
local uncapturedPane = { modelusNearbyLootState = { player = player, rowsByItem = {} } }
local frozenInvalidBatch = transfer.captureDrag(uncapturedPane, uncapturedPayload)
uncapturedPane.modelusNearbyLootState.rowsByItem[itemB] = rowB
expect(frozenInvalidBatch and frozenInvalidBatch.records[itemB] == nil
    and transfer.getDragBatch(uncapturedPayload) == frozenInvalidBatch
    and transfer.withBatch(frozenInvalidBatch, function() queue.add(action) end) == false,
    "a drag that failed capture at mouse-down remains rejected instead of recapturing later rows")
transfer.finishDrag(uncapturedPayload)

local auxiliaryBefore = queueCalls
local addAfterResult
local predecessor = { Type = "previous" }
transfer.withBatch(batch, function() addAfterResult = queue.addAfter(predecessor, auxiliary) end)
expect(auxiliary.Type == "ISWearClothing" and auxiliary.modelusNearbyBatch == nil
    and addAfterResult == nil and lastAddedAction == auxiliary and lastPreviousAction == predecessor
    and queueCalls == auxiliaryBefore + 1,
    "captured-item auxiliary actions pass through the native queue unchanged")

local afterAction = {
    Type = transferType, character = player, item = itemA, srcContainer = sourceA,
    destContainer = destination, isValid = function() return true end,
    transferItem = function(_, item) return item end,
}
local afterReturns = pack(transfer.withBatch(batch, function()
    return queue.addAfter(predecessor, afterAction)
end))
expect(afterAction.Type == "ModelusNearbyLootTransferAction"
    and afterAction.modelusNearbyBatch == batch and lastPreviousAction == predecessor
    and lastAddedAction == afterAction and afterReturns.n == 2 and afterReturns[1] == nil
    and afterReturns[2] == afterAction,
    "addAfter decorates its new action, preserves its predecessor and all native return values")

local sourceBOriginal = rowB.source
rowB.source, rowB.root = sourceA, sourceA
local sameSourceBatch = transfer.capture(player, { itemA, itemB }, { [itemA] = rowA, [itemB] = rowB })
local mergeOne = {
    Type = transferType, character = player, item = itemA, srcContainer = sourceA,
    destContainer = destination, isValid = function() return true end,
    transferItem = function(_, item) return item end, canMergeAction = function() return true end,
}
local mergeTwo = {
    Type = transferType, character = player, item = itemB, srcContainer = sourceA,
    destContainer = destination, isValid = function() return true end,
    transferItem = function(_, item) return item end, canMergeAction = function() return true end,
}
transfer.withBatch(sameSourceBatch, function()
    queue.add(mergeOne)
    queue.add(mergeTwo)
end)
expect(mergeOne:canMergeAction(mergeTwo)
    and mergeOne.modelusNearbyToken == sameSourceBatch.token,
    "same-source native actions may merge within the same captured gesture token")
do
    local native = { Type = transferType }
    function native:derive(name)
        local derived = { Type = name }
        derived.__index = derived
        return setmetatable(derived, { __index = self })
    end
    function native:new(actor, item, source, target)
        return setmetatable({ character = actor, item = item, srcContainer = source,
            destContainer = target, maxTime = 1,
            queueList = { { items = { item }, time = 1, type = item:getFullType() } } }, self)
    end
    function native:isValid() return true end
    function native:canMergeAction(other)
        return other.Type == self.Type and other.srcContainer == self.srcContainer
            and other.destContainer == self.destContainer
    end
    local batchEnv = setmetatable({
        ISInventoryTransferAction = native,
        instanceof = function() return false end,
        round = function(value) return value end,
        isClient = function() return false end, isServer = function() return false end,
        getSpecificPlayer = function() return player end,
        require = function(name)
            if name == "modelus-core/Numbers" then
                return { isFinite = function(value) return type(value) == "number" and value == value
                    and value ~= math.huge and value ~= -math.huge end }
            end
            return { isLocalSinglePlayer = function(actor) return actor == player end,
                containsDirect = function(source, item) return source == sourceA and item == itemA end }
        end,
    }, { __index = _G })
    function itemA:getFullType() return "Base.Bandage" end
    function itemB:getFullType() return "Base.Bandage" end
    function itemA:getWeight() return 0.05 end
    function itemA:isFavorite() return false end
    function itemA:isUnwanted() return false end
    function itemA:getCount() return 1 end
    function itemA:getContainer() return sourceA end
    function sourceA:getItems() return { itemA } end
    function sourceA:isRemoveItemAllowed() return true end
    function destination:isItemAllowed() return true end
    function destination:hasRoomFor() return true end
    local batchChunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/InventoryTransfers.lua"))
    setfenv(batchChunk, batchEnv)
    local transfers = batchChunk()
    local guarded = transfers.newGuardedBatch(player,
        { item = itemA, source = sourceA, destination = destination, eligible = function() return true end },
        function() return nil end, function() return true end)
    expect(guarded and guarded.Type == "ModelusGuardedInventoryBatch"
        and guarded.item:getFullType() == mergeOne.item:getFullType(),
        "real guarded batch shares route and item type with the captured gesture")
    expect(not guarded:canMergeAction(mergeOne) and not mergeOne:canMergeAction(guarded),
        "guarded batch and same-route gesture reject merging in both leader orders")
    expect(guarded:setOnComplete(function() end) == false and not guarded.onCompleteFunc,
        "guarded batch rejects completion callbacks")
end
local unguardedMerge = {
    Type = transferType, character = player, item = itemB, srcContainer = sourceA,
    destContainer = destination,
}
expect(not mergeOne:canMergeAction(unguardedMerge),
    "a preceding guarded action cannot absorb an unguarded native action")
local otherBatchAction = {
    Type = transferType, character = player, item = itemB, srcContainer = sourceA,
    destContainer = destination, isValid = function() return true end,
    transferItem = function(_, item) return item end, canMergeAction = function() return true end,
}
local distinctBatch = transfer.capture(player, { itemA, itemB }, { [itemA] = rowA, [itemB] = rowB })
transfer.withBatch(distinctBatch, function() queue.add(otherBatchAction) end)
expect(not mergeOne:canMergeAction(otherBatchAction),
    "native transfer actions from different captured gestures cannot merge")
rowB.source, rowB.root = sourceBOriginal, sourceBOriginal
local crossSourceAction = {
    Type = transferType, character = player, item = itemB, srcContainer = sourceB,
    destContainer = destination, isValid = function() return true end,
    transferItem = function(_, item) return item end, canMergeAction = function() return true end,
}
transfer.withBatch(batch, function() queue.add(crossSourceAction) end)
expect(not mergeOne:canMergeAction(crossSourceAction),
    "actions from distinct physical source containers never merge")

local itemC, sourceC, noopDestination = {}, {}, {}
function itemC:getID() return 3 end
function itemC:getContainer() return self.container end
local rowC = { item = itemC, itemId = 3, source = sourceC, root = sourceC, kind = "corpse" }
local noopBatch = transfer.capture(player, { itemC }, { [itemC] = rowC })
local noopCalls = 0
local noopAction = {
    Type = transferType, character = player, item = itemC, srcContainer = sourceC,
    destContainer = noopDestination,
    isValid = function() return true end,
    transferItem = function(_, item)
        noopCalls = noopCalls + 1
        if item:getContainer() == noopDestination then return nil end
        error("native no-op fixture must not perform a second movement")
    end,
}
valid = true
transfer.withBatch(noopBatch, function() queue.add(noopAction) end)
itemC.container = noopDestination
valid = false
expect(noopAction:transferItem(itemC) == nil and noopCalls == 1
    and noopAction:transferItem(itemC) == false and noopCalls == 1,
    "an exact captured item already in the pinned destination reaches native no-op once, without retry")
valid = true

local scopedAction = {
    Type = transferType, character = player, item = itemA, srcContainer = sourceA,
    destContainer = destination, isValid = function() return true end,
    transferItem = function(_, item) return item end,
}
local callbackOk = pcall(transfer.withBatch, batch, function()
    queue.add(scopedAction)
    error("scope restoration probe")
end)
expect(not callbackOk and scopedAction.Type == "ModelusNearbyLootTransferAction",
    "protected callback errors propagate after queue decoration")
local outsideAction = {
    Type = transferType, character = player, item = itemA, srcContainer = sourceA,
    destContainer = destination, isValid = function() return true end,
    transferItem = function(_, item) return item end,
}
queue.add(outsideAction)
expect(outsideAction.Type == transferType and outsideAction.modelusNearbyBatch == nil,
    "an exception cannot leak batch scope into later ordinary queue additions")

local cleanupCalls, helperResets = 0, 0
forbiddenCalls.selectContainer = 0
local nativeCleanupCalls = 0
local env2
local page
local pageCalls = { receiver = 0, put = 0, transferAll = 0, finish = 0, menuCalls = 0 }
local rejectPayload = { itemA }
local cleanupPage = { selectedSqDrop = true, render3DItems = { true } }
local cleanupHelper = {
    items = { itemA }, itemNotOK = { [itemA] = false },
    reset = function(self)
        helperResets = helperResets + 1
        self.items, self.itemNotOK = {}, {}
    end,
}
local cleanupFocus = {
    dragging = rejectPayload, draggedItems = cleanupHelper, inventoryPage = cleanupPage,
    onMouseUp = function(self)
        cleanupCalls = cleanupCalls + 1
        expect(env2.ISMouseDrag.dragging == nil and self.dragging == nil,
            "rejected source cleanup runs only after live drag globals are cleared")
        self.draggedItems:reset()
    end,
}
env2 = setmetatable({
    ModelusNearbyLootPane = {}, ModelusNearbyLootTransfer = transfer,
    ISInventoryPage = {
        createChildren = function() return "created" end,
        refreshBackpacks = function() return "refreshed" end,
        update = function() return "updated" end,
        selectContainer = function()
            forbiddenCalls.selectContainer = forbiddenCalls.selectContainer + 1
        end,
        dropItemsInContainer = function() error("aggregate square reached native physical receiver") end,
    },
    ISInventoryPane = {
        onMouseUp = function(focus)
            nativeCleanupCalls = nativeCleanupCalls + 1
            if focus and focus.draggedItems then focus.draggedItems:reset() end
            if focus then focus.dragging = nil end
            if page and focus == page.inventoryPane then pageCalls.receiver = pageCalls.receiver + 1 end
        end,
        transferAll = function() pageCalls.transferAll = pageCalls.transferAll + 1; return "transfer-all" end,
        transferItemsByWeight = function() forbiddenCalls.bulk = forbiddenCalls.bulk + 1 end,
    },
    ISInventoryTransferUtil = { newInventoryTransferAction = function()
        forbiddenCalls.factory = forbiddenCalls.factory + 1
    end },
    ISInventoryPaneContextMenu = {
        dropItem = function() forbiddenCalls.drop = forbiddenCalls.drop + 1 end,
        onPutItems = function() pageCalls.put = pageCalls.put + 1; return "put" end,
        createMenu = function()
            return { options = {
                { onSelect = env2.ISInventoryPaneContextMenu.onPutItems },
                { onSelect = function(target, ...)
                    pageCalls.menuTarget, pageCalls.menuCalls = target, pageCalls.menuCalls + 1
                    return nil, ...
                end },
            } }
        end,
    },
    ISInventoryWindowControlHandler_TransferAll = {
        shouldBeVisible = function() return true end,
        perform = function() error("aggregate selection reached native Transfer All handler") end,
    },
    ISInventoryWindowControlHandler_TransferSameType = {
        shouldBeVisible = function() return true end,
        perform = function() error("aggregate selection reached native same-type handler") end,
        getItemsToTransfer = function() return { itemA }, { destination } end,
    },
    ISInventoryPaneDraggedItems = {
        getDropContainer = function() return "button", destination end,
        update = function(helper)
            helper.itemNotOK = helper.itemNotOK or {}
            for _, item in ipairs(helper.items) do helper.itemNotOK[item] = false end
        end,
    },
    ISMouseDrag = { dragging = rejectPayload, draggingFocus = cleanupFocus },
    getPlayerLoot = function() return page end,
    getPlayerInventory = function() return nil end,
    getSpecificPlayer = function() return player end,
    walkToContainer = function() forbiddenCalls.walk = forbiddenCalls.walk + 1 end,
    getMouseX = function() return 20 end, getMouseY = function() return 20 end,
    ISLootWindowContainerControls = {},
    require = function(path)
        if path == "modelus-core/Tables" then return loadTables(env2) end
    end, pairs = pairs, type = type, pcall = pcall,
    setmetatable = setmetatable, select = select, table = table, ipairs = ipairs,
    getText = function(key) return key end,
    tostring = tostring, print = function() end,
}, { __index = function(_, key)
    if key == "next" or key == "xpcall" then return nil end
    return _G[key]
end })
local integrationChunk = assert(loadfile(
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua"))
setfenv(integrationChunk, env2)
local integration = integrationChunk()
expect(env2.next == nil and env2.xpcall == nil and type(env2.pairs) == "function"
    and type(env2.pcall) == "function", "portable integration sandbox hides unavailable APIs")
local nativeActivate = integration.activate
integration.activate = function(...)
    forbiddenCalls.activate = forbiddenCalls.activate + 1
    return nativeActivate(...)
end
expect(integration.install({}), "native page guards install before source drag cleanup")
expect(integration.rejectDrag(cleanupPage), "aggregate destination consumes a live native drag")
expect(cleanupCalls == 0 and nativeCleanupCalls == 1 and helperResets == 1
    and cleanupPage.modelusNearbyConsumedRelease
    and cleanupPage.selectedSqDrop == nil and next(cleanupPage.render3DItems) == nil
    and env2.ISMouseDrag.dragging == nil and cleanupFocus.dragging == nil,
    "no-op cleanup calls the saved native source cleanup once and resets its helper")
expect(not integration.rejectDrag(cleanupPage) and nativeCleanupCalls == 1 and helperResets == 1,
    "duplicate release cannot run native source cleanup or reset the shared helper twice")
local function rejectWithCaches(items, preview, expectReset, label)
    local payload = {}
    local resets, cleanup = 0, 0
    local helper = {
        items = items, itemNotOK = preview,
        reset = function(self)
            resets = resets + 1
            self.items, self.itemNotOK = {}, {}
        end,
    }
    local focus = { dragging = payload, draggedItems = helper, onMouseUp = function() end }
    env2.ISMouseDrag.dragging, env2.ISMouseDrag.draggingFocus = payload, focus
    integration.nativePaneMouseUp = function() cleanup = cleanup + 1 end
    expect(integration.rejectDrag(cleanupPage), label .. " consumes drag")
    expect(cleanup == 1 and resets == (expectReset and 1 or 0),
        label .. " cleans stale caches only when required")
    expect(not integration.rejectDrag(cleanupPage) and cleanup == 1 and resets == (expectReset and 1 or 0),
        label .. " repeated rejection is idempotent")
end
rejectWithCaches({ [itemA] = true }, {}, true, "items-only stale cache")
rejectWithCaches({}, { [itemA] = false }, true, "preview-only stale cache")
rejectWithCaches({}, {}, false, "already-cleaned caches")
rejectWithCaches("not-a-table", false, false, "non-table cache values")
integration.nativePaneMouseUp = nil

transfer.finishDrag = function(payload)
    pageCalls.finish = pageCalls.finish + 1
    return payload
end
local squareOver = true
local square = {
    pressed = true,
    getIsVisible = function() return true end,
    isPointOver = function() return squareOver end,
}
local physicalPanel = { isPointOver = function() return true end }
page = {
    player = 0, onCharacter = false, inventoryPane = { isMouseOver = function() return true end },
    containerButtonPanel = physicalPanel, modelusNearbySquare = square,
    isVisible = function() return true end,
}
page.modelusNearbyLootState = { active = true, player = player, floor = destination }
env2.getPlayerLoot = function() return page end
expect(integration.install({}), "native page guard installation is idempotent")
local rejectedPayload = { itemA }
local rejectedFocus = { dragging = rejectedPayload, onMouseUp = function() cleanupCalls = cleanupCalls + 1 end }
env2.ISMouseDrag.dragging, env2.ISMouseDrag.draggingFocus = rejectedPayload, rejectedFocus
local squareQueueBefore, squareSnapshotsBefore = queueCalls, snapshots
local tidyTransaction = { state = "running", pendingNativeWork = true }
env.ModelusAutoTidyRuntime.transactions[player] = tidyTransaction
expect(integration.isAggregateDropTarget(page)
    and env2.ISInventoryPage.dropItemsInContainer(page, square) == false
    and pageCalls.receiver == 0 and pageCalls.finish == 1
    and env2.ISMouseDrag.dragging == nil and queueCalls == squareQueueBefore
    and snapshots == squareSnapshotsBefore and square.pressed == false,
    "square reception is a zero-queue, zero-discovery no-op before the native physical receiver")
expect(forbiddenCalls.factory == 0 and forbiddenCalls.walk == 0 and forbiddenCalls.drop == 0
    and forbiddenCalls.bulk == 0 and forbiddenCalls.tidyAbort == 0 and forbiddenCalls.activate == 0
    and forbiddenCalls.selectContainer == 0
    and mutationCalls.AddItem == 0 and mutationCalls.setItems == 0 and mutationCalls.remove == 0
    and mutationCalls.clone == 0 and mutationCalls.worldItem == 0
    and env.ModelusAutoTidyRuntime.transactions[player] == tidyTransaction,
    "aggregate cancellation invokes no transfer, walk, drop, bulk, Tidy-abort, or activation route")
env.ModelusAutoTidyRuntime.transactions[player] = nil
expect(next(cleanupHelper.items) == nil and next(cleanupHelper.itemNotOK) == nil,
    "rejected release clears native helper payload and cached preview state")
local previewHelper = { items = { itemA, itemB }, itemNotOK = {} }
local previewContainer, previewReason = env2.ISInventoryPaneDraggedItems.getDropContainer(previewHelper)
env2.ISInventoryPaneDraggedItems.update(previewHelper)
env2.ISInventoryPaneDraggedItems.update(previewHelper)
expect(previewContainer == nil and previewReason == "modelus-nearby-rejected"
    and previewHelper.itemNotOK[itemA] == true and previewHelper.itemNotOK[itemB] == true,
    "aggregate square preview rejects every payload original on initial and repeated helper updates")
squareOver = false
page.inventoryPane.isMouseOver = function() return false end
local physicalTarget, physicalContainer =
    env2.ISInventoryPaneDraggedItems.getDropContainer(previewHelper)
env2.ISInventoryPaneDraggedItems.update(previewHelper)
expect(physicalTarget == "button" and physicalContainer == destination
    and previewHelper.itemNotOK[itemA] == false,
    "a physical button target sharing the Nearby strip retains native helper permission")
page.modelusNearbyLootState.active = true
page.inventoryPane.isMouseOver = function() return true end
expect(integration.isAggregateDropTarget(page),
    "active aggregate list is distinct from an inactive or physical button target")
page.inventoryPane.isMouseOver = function() return false end
page.modelusNearbyLootState.active = false
expect(not integration.isAggregateDropTarget(page),
    "unrelated UI outside the visible square is not classified as an aggregate target")
page.modelusNearbyLootState.active = true
page.inventoryPane.isMouseOver = function() return true end
squareOver = true
page.modelusNearbyLootState.active = false
local inactiveSquareDrag = { itemB }
local inactiveSquareFocus = {
    onMouseUp = function() cleanupCalls = cleanupCalls + 1 end,
}
env2.ISMouseDrag.dragging, env2.ISMouseDrag.draggingFocus = inactiveSquareDrag, inactiveSquareFocus
local inactiveQueueBefore, inactiveSnapshotsBefore = queueCalls, snapshots
expect(integration.isAggregateDropTarget(page)
    and env2.ISInventoryPage.dropItemsInContainer(page, square) == false
    and pageCalls.finish == 2 and env2.ISMouseDrag.dragging == nil
    and queueCalls == inactiveQueueBefore and snapshots == inactiveSnapshotsBefore,
    "inactive square release has zero queue/discovery side effects and skips the physical receiver")
expect(forbiddenCalls.factory == 0 and forbiddenCalls.walk == 0 and forbiddenCalls.drop == 0
    and forbiddenCalls.bulk == 0 and forbiddenCalls.tidyAbort == 0 and forbiddenCalls.activate == 0
    and forbiddenCalls.selectContainer == 0
    and mutationCalls.AddItem == 0 and mutationCalls.setItems == 0 and mutationCalls.remove == 0
    and mutationCalls.clone == 0 and mutationCalls.worldItem == 0,
    "inactive-square release also leaves all native movement, navigation, Tidy and mutation spies untouched")
page.modelusNearbyLootState.active = true
local implicitMenu = env2.ISInventoryPaneContextMenu.createMenu(player, false, { itemA })
expect(implicitMenu.options[1].notAvailable == true,
    "native context-menu implicit Put option is disabled by callback identity while aggregate is active")
page.modelusNearbyLootState.rowsByItem = { [itemA] = rowA }
transfer.menuOrigin = page.inventoryPane
local selectionMenu = env2.ISInventoryPaneContextMenu.createMenu(player, false, { itemA })
transfer.menuOrigin = nil
local menuReturns = pack(selectionMenu.options[2].onSelect("menu-target", nil, "tail"))
expect(menuReturns.n == 3 and menuReturns[1] == nil and menuReturns[2] == nil
    and menuReturns[3] == "tail"
    and pageCalls.menuTarget == "menu-target" and pageCalls.menuCalls == 1,
    "aggregate-origin deferred menu callback retains its captured row, arguments and nil returns")
expect(integration.isActive(page), "active aggregate remains selected before implicit-deposit checks")
expect(env2.ISInventoryPaneContextMenu.onPutItems() == false
    and env2.ISInventoryPane.transferAll({}) == false
    and env2.ISInventoryWindowControlHandler_TransferAll.shouldBeVisible({}) == false
    and env2.ISInventoryWindowControlHandler_TransferAll.perform({}) == false
    and env2.ISInventoryWindowControlHandler_TransferSameType.shouldBeVisible({}) == false
    and env2.ISInventoryWindowControlHandler_TransferSameType.perform({}) == false
    and #env2.ISInventoryWindowControlHandler_TransferSameType.getItemsToTransfer({}) == 0
    and pageCalls.put == 0 and pageCalls.transferAll == 0,
    "active aggregate blocks direct Put, Transfer All and Transfer Same Type callbacks, including left handlers "
        .. tostring(pageCalls.put) .. "/" .. tostring(pageCalls.transferAll) .. "/"
        .. tostring(env2.ISInventoryWindowControlHandler_TransferAll.shouldBeVisible({})) .. "/"
        .. tostring(env2.ISInventoryWindowControlHandler_TransferAll.perform({})) .. "/"
        .. tostring(env2.ISInventoryWindowControlHandler_TransferSameType.shouldBeVisible({})) .. "/"
        .. tostring(env2.ISInventoryWindowControlHandler_TransferSameType.perform({})) .. "/"
        .. tostring(#env2.ISInventoryWindowControlHandler_TransferSameType.getItemsToTransfer({})))
page.modelusNearbyLootState.active = false
local ordinaryMenu = env2.ISInventoryPaneContextMenu.createMenu(player, false, { itemA })
expect(ordinaryMenu.options[1].notAvailable ~= true,
    "ordinary native context menu keeps its Put-in-container option enabled")
expect(env2.ISInventoryPaneContextMenu.onPutItems() == "put"
    and env2.ISInventoryPane.transferAll({}) == "transfer-all"
    and pageCalls.put == 1 and pageCalls.transferAll == 1,
    "inactive physical mode delegates ordinary explicit native behavior unchanged")
do
    local floorOrigin={}
    local floorOriginal={container=floorOrigin}
    function floorOriginal:getID() return 818 end
    function floorOriginal:getContainer() return self.container end
    local floorRow={item=floorOriginal,itemId=818,source=floorOrigin,root=floorOrigin,kind="floor"}
    local nestedSource={}
    local nestedOriginal={container=nestedSource}
    function nestedOriginal:getID() return 819 end
    function nestedOriginal:getContainer() return self.container end
    local nestedRow={item=nestedOriginal,itemId=819,source=nestedSource,root=floorOrigin,kind="floor"}
    expectedPairs[nestedOriginal]={nestedSource,floorOrigin}
    local floorState={active=true,player=player,rowsByItem={[floorOriginal]=floorRow,[nestedOriginal]=nestedRow}}
    page.modelusNearbyLootState=floorState
    page.inventoryPane.modelusNearbyLootState=floorState
    local function rejectedFloorPayload(label, target, original, origin)
        original,origin=original or floorOriginal,origin or floorOrigin
        local payload={original}
        local resets=0
        local helper={items={[original]=true},itemNotOK={[original]=true},
            reset=function(self)
                resets=resets+1
                self.items,self.itemNotOK={},{}
            end}
        local focus={draggedItems=helper,inventoryPage=page,parent=page,dragging=payload}
        env2.ISMouseDrag.dragging,env2.ISMouseDrag.draggingFocus=payload,focus
        local batch=transfer.captureDrag(page.inventoryPane,payload)
        local queueBefore,snapshotBefore=queueCalls,snapshots
        local factoryBefore,walkBefore,dropBefore=forbiddenCalls.factory,forbiddenCalls.walk,forbiddenCalls.drop
        local finishBefore=pageCalls.finish
        if target=="active-list" then
            floorState.active=true
            page.inventoryPane.isMouseOver=function() return true end
            expect(integration.isAggregateDropTarget(page),"floor drag is over the active aggregate list")
            integration.rejectDrag(page)
        else
            floorState.active=target=="active-icon"
            squareOver=true
            expect(env2.ISInventoryPage.dropItemsInContainer(page,square)==false,
                "floor drag onto Nearby selector icon is rejected: "..label)
            floorState.active=true
        end
        expect(batch and batch.records[original] and batch.records[original].kind=="floor"
                and resets==1 and pageCalls.finish==finishBefore+1
                and env2.ISMouseDrag.dragging==nil and env2.ISMouseDrag.draggingFocus==nil
                and queueCalls==queueBefore and snapshots==snapshotBefore
                and forbiddenCalls.factory==factoryBefore and forbiddenCalls.walk==walkBefore
                and forbiddenCalls.drop==dropBefore and original:getContainer()==origin
                and mutationCalls.AddItem==0 and mutationCalls.setItems==0 and mutationCalls.remove==0
                and mutationCalls.clone==0 and mutationCalls.worldItem==0,
            label.." consumes captured floor drag without native movement, discovery, or receiver invocation")
    end
    rejectedFloorPayload("active-list floor release","active-list")
    rejectedFloorPayload("active-icon floor release","active-icon")
    rejectedFloorPayload("inactive-icon floor release","inactive-icon")
    rejectedFloorPayload("active-list nested release","active-list",nestedOriginal,nestedSource)
    rejectedFloorPayload("active-icon nested release","active-icon",nestedOriginal,nestedSource)
    previewHelper.items={floorOriginal}
    previewHelper.itemNotOK={}
    env2.ISInventoryPaneDraggedItems.update(previewHelper)
    expect(previewHelper.itemNotOK[floorOriginal]==true,
        "actual native drag preview marks a captured floor original disallowed over Nearby")
    previewHelper.items={itemA,itemB}
    previewHelper.itemNotOK={}
    page.inventoryPane.isMouseOver=function() return false end
    page.modelusNearbyLootState=nil
    page.inventoryPane.modelusNearbyLootState=nil
end
do
    local paneModule, fixture, dropCalls, finished = nil, nil, {}, 0
    local function installPane(records, payload)
        local localPlayer = { getVehicle = function() return nil end }
        local pane = {
            player = 0, selected = {}, items = {}, collapsed = {}, doController = false,
            updateTooltip = function() end, dragging = true, draggingMarquis = false,
            draggedItems = { reset = function(self) self.resetCount = (self.resetCount or 0) + 1 end },
            inventoryPage = { selectedSqDrop = {}, render3DItems = {} },
            refreshContainer = function() end, update = function() end,
            renderdetails = function() end, setMode = function() end, canPutIn = function() end,
            onMouseDown = function() end, onMouseUp = function() end,
            onRightMouseUp = function() end, onContext = function() end,
            onMouseDoubleClick = function() end, doGrabOnJoypadSelected = function() end,
            doContextOnJoypadSelected = function() end, lootAll = function() end,
        }
        local state = { active = true, player = localPlayer, rowsByItem = {}, dirty = false }
        for item, record in pairs(records) do state.rowsByItem[item] = record end
        local lootPage = { inventoryPane = { selected = {} } }
        local inventoryPage = { inventoryPane = { selected = {} } }
        fixture.ISMouseDrag.dragging, fixture.ISMouseDrag.draggingFocus = payload, pane
        fixture.page, fixture.pane = lootPage, pane
        local installed = paneModule.install({ inventoryPane = pane }, state)
        expect(type(pane.update) == "function" and pane.modelusNearbyLootState == state,
            "Nearby pane fixture installs state and update wrapper: " .. tostring(installed))
        pane.update(pane)
        return pane, state
    end
    local function makeItem(source)
        local value = { source = source }
        function value:getContainer() return self.source end
        function value:isFavorite() return false end
        return value
    end
    local floorSource, corpseSource, furnitureSource, ringSource = {}, {}, {}, {}
    local floorItem, corpseItem, furnitureItem, ringKey =
        makeItem(floorSource), makeItem(corpseSource), makeItem(furnitureSource), makeItem(ringSource)
    local function row(item, source, kind)
        return { item = item, itemId = item, source = source, root = source, kind = kind }
    end
    local floorPayload = { floorItem }
    local mixedPayload = { floorItem, corpseItem, furnitureItem, ringKey }
    fixture = setmetatable({
        ModelusNearbyLootModel = { collectRows = function() return { available=true, rows={} } end },
        ModelusNearbyLootTransfer = {
            getDragBatch = function(payload) return payload.batch end,
            withBatch = function(_, callback) return callback() end,
            finishDrag = function(payload) finished = finished + 1; return payload end,
        },
        ISMouseDrag = {},
        ISInventoryPane = {
            getActualItems = function(payload) return payload end,
        },
        ISInventoryPaneContextMenu = {
            dropItem = function(item) dropCalls[#dropCalls + 1] = item end,
        },
        UIManager = { getUI = function() return { size=function() return 0 end } end },
        getSpecificPlayer = function() return { getVehicle=function() return nil end } end,
        getPlayerLoot = function() return fixture.page end,
        getPlayerInventory = function() return { inventoryPane={ selected={} } } end,
        getCore = function() return { isTutorial=function() return false end,
            setIsSelectingAll=function() end } end,
        isMouseButtonDown = function() return false end,
        isCtrlKeyDown = function() return false end,
        getMouseX = function() return 0 end, getMouseY = function() return 0 end,
        instanceof = function() return false end, ipairs = ipairs, pairs = pairs,
        type = type, pcall = pcall, tostring = tostring, select = select,
        setmetatable = setmetatable, table = setmetatable({ wipe=function(t)
            for key in pairs(t) do t[key] = nil end
        end }, { __index=table }),
        require = function(name)
            if name == "modelus-core/Varargs" then
                return { pack=function(...) return { n=select("#", ...), ... } end,
                    unpack=function(values, first, last)
                        return table.unpack(values, first or 1, last or values.n or #values)
                    end }
            end
        end,
    }, { __index = _G })
    local paneChunk = assert(loadfile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootPane.lua"))
    setfenv(paneChunk, fixture)
    paneModule = paneChunk()
    floorPayload.batch = { records = { [floorItem] = row(floorItem, floorSource, "floor") } }
    local floorPane = installPane(floorPayload.batch.records, floorPayload)
    expect(#dropCalls == 0 and floorItem:getContainer() == floorSource
        and finished == 1 and floorPane.draggedItems.resetCount == 1,
        "floor-only outside-UI release does not issue native drop and always consumes and cleans the gesture")
    mixedPayload.batch = { records = {
        [floorItem] = row(floorItem, floorSource, "floor"),
        [corpseItem] = row(corpseItem, corpseSource, "corpse"),
        [furnitureItem] = row(furnitureItem, furnitureSource, "furniture"),
        [ringKey] = { item=ringKey, itemId=ringKey, source=ringSource, root=floorSource, kind="floor" },
    } }
    local mixedPane = installPane(mixedPayload.batch.records, mixedPayload)
    expect(#dropCalls == 3 and dropCalls[1] == corpseItem and dropCalls[2] == furnitureItem and dropCalls[3] == ringKey
        and floorItem:getContainer() == floorSource and finished == 2
        and mixedPane.draggedItems.resetCount == 1,
        "mixed outside-UI release drops only original corpse/furniture items and cleans the complete gesture")
    local sourceFile=assert(io.open("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootPane.lua","r"))
    local baselineSource=sourceFile:read("*a")
    sourceFile:close()
    local substitutions
    baselineSource,substitutions=baselineSource:gsub(
        "record and not %(record%.kind == \"floor\" and record%.source == record%.root%) and item:getContainer%(%)[^\n]*",
        "record and item:getContainer() == record.source and not item:isFavorite() then")
    expect(substitutions == 1,
        "pre-floor pane mutation restores the old per-source world-drop behavior")
    local baselineChunk=assert(load(baselineSource,"NearbyLootPane-pre-floor-baseline"))
    fixture.ModelusNearbyLootPane={}
    setfenv(baselineChunk,fixture)
    paneModule=baselineChunk()
    installPane(floorPayload.batch.records,floorPayload)
    expect(#dropCalls==4 and dropCalls[4]==floorItem and finished==3,
        "pre-floor pane baseline red case redundantly drops an already-ground original")
end
return assertions
