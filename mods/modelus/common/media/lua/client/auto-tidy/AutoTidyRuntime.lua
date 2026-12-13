require "TimedActions/ISTimedActionQueue"

ModelusAutoTidyRuntime = ModelusAutoTidyRuntime or {}
local Runtime = ModelusAutoTidyRuntime
local Origins = require "auto-tidy/AutoTidyOrigins"
local Actions = require "auto-tidy/AutoTidyActions"
local Policy = require "auto-tidy/AutoTidyPolicy"
local Lists = require "modelus-core/Lists"
local Inventory = require "modelus-core/Inventory"
local RestWork = require "modelus-core/RestWork"
local Transfers = require "modelus-core/InventoryTransfers"
local traceOk, Trace = pcall(require, "auto-tidy/AutoTidyDiagnostics")
local traceMethods = { "emit", "id", "item", "action", "begin", "associate", "finish" }
if traceOk and type(Trace) == "table" then
    for _, method in ipairs(traceMethods) do
        if type(Trace[method]) ~= "function" then traceOk = false; break end
    end
end
if not traceOk then
    Trace = {
        emit=function() end, id=function() return "unknown" end,
        item=function() return "unknown" end, action=function() return "unknown" end,
        begin=function() return "unknown" end, associate=function() end, finish=function() end,
        queueContains=function() return "unknown" end,
    }
end

Runtime.transactions = Runtime.transactions or {}
Runtime.installed = Runtime.installed or false
Runtime.context = nil

local Varargs = require "modelus-core/Varargs"
local pack, unpackValues = Varargs.pack, Varargs.unpack

local function withContext(transaction, callback, ...)
    local previous = Runtime.context
    Runtime.context = transaction
    local args = pack(...)
    local result = pack(pcall(function() return callback(unpackValues(args, 1, args.n)) end))
    Runtime.context = previous
    if not result[1] then error(result[2], 0) end
    return unpackValues(result, 2, result.n)
end

local function queueIsIdle(player)
    local queue = ISTimedActionQueue.queues[player]
    local queueLength = queue and queue.queue and #queue.queue or 0
    if queueLength > 0 then return false, queueLength, nil end
    local actions = player:getCharacterActions()
    local engineEmpty = not actions or actions:isEmpty()
    return engineEmpty, queueLength, engineEmpty
end

local function hasUnfinishedActions(transaction)
    for _, entry in pairs(transaction and transaction.tracked or {}) do
        if not entry.settled then return true end
    end
    return false
end

function Runtime.abort(player, reason)
    local transaction = Runtime.transactions[player]
    if not transaction or transaction.state == "finished" or transaction.state == "aborted" then return end
    local previousState = transaction.state
    if reason == "external-queue-insertion" or reason == "external-action" then transaction.superseded = true end
    if reason == "tracked-action-cancelled" or reason == "queue-reset" or reason == "queue-cleared" then
        transaction.cancelled = true
    end
    transaction.state, transaction.abortReason = "aborted", reason
    transaction.pendingNativeWork = false
    Trace.emit("transaction.abort", { transaction=transaction, reason=reason,
        previousState=previousState, state="aborted" })
    for _, entry in pairs(transaction.tracked or {}) do
        if not entry.settled then
            Trace.emit("action.track", { transaction=transaction, action=entry.action,
                status="unresolved-at-abort" })
        end
    end
end

local function makeTransaction(player, kind, subject, openingRecipe)
    local snapshot = Origins.snapshotEquipment(player)
    if not snapshot then return nil end
    local expectedWorn = {}
    for location, bucket in pairs(snapshot.worn) do
        expectedWorn[location] = {}
        for item in pairs(bucket) do expectedWorn[location][item] = true end
    end
    local transaction = {
        player = player, kind = kind, subject = subject, openingRecipe = openingRecipe,
        state = "collecting", collectionClosed = false, equipment = snapshot,
        expectedEquipment = { primary = snapshot.primary, secondary = snapshot.secondary, worn = expectedWorn },
        origins = {}, tracked = {}, settled = {}, accepted = {},
        pendingNativeWork = false, allActionsSettled = false,
        cancelled = false, superseded = false,
        enabledCheck = function() return ModelusAutoTidy and ModelusAutoTidy.isEnabled(player) end,
    }
    transaction.canRestoreWhileSeated = function()
        if not RestWork.isSeated(player) then transaction.restorationSuppressed = true end
        return not transaction.restorationSuppressed
    end
    Trace.begin(transaction)
    Trace.associate(transaction, player)
    Trace.associate(transaction, subject)
    return transaction
end

local function updateEquipmentExpectation(transaction, before)
    local player = transaction.player
    local after = Origins.snapshotEquipment(player)
    local expected = transaction.expectedEquipment
    if not before or not after then
        expected.wornUnreadable = true
        return
    end
    if before.primary ~= after.primary then expected.primary = after.primary end
    if before.secondary ~= after.secondary then expected.secondary = after.secondary end
    for location, bucket in pairs(before.worn) do
        for item in pairs(bucket) do
            if not (after.worn[location] and after.worn[location][item]) and expected.worn[location] then
                expected.worn[location][item] = nil
                local empty = true
                for _ in pairs(expected.worn[location]) do empty = false; break end
                if empty then expected.worn[location] = nil end
            end
        end
    end
    for location, bucket in pairs(after.worn) do
        for item in pairs(bucket) do
            if not (before.worn[location] and before.worn[location][item]) then
                expected.worn[location] = expected.worn[location] or {}
                expected.worn[location][item] = true
            end
        end
    end
end

local function listValues(list)
    if not list or type(list.size) ~= "function" or type(list.get) ~= "function" then return {} end
    return Lists.values(list)
end

local function captureOpeningReplacement(action, transaction)
    if not transaction.openingRecipe or action.craftRecipe ~= transaction.openingRecipe then return end
    local logic = action.logic
    if not logic or type(logic.getRecipeData) ~= "function" then return end
    local ok, data = pcall(function() return logic:getRecipeData() end)
    if not ok or not data or type(data.getAllConsumedItems) ~= "function"
            or type(data.getAllCreatedItems) ~= "function" then return end
    local subject = transaction.subject
    local record = transaction.origins[subject]
    if not record or subject:getContainer() == record.container then return end
    local consumed = listValues(data:getAllConsumedItems())
    local consumedSubject = false
    for _, item in ipairs(consumed) do if item == subject then consumedSubject = true; break end end
    if not consumedSubject then return end
    local outputs = {}
    for _, item in ipairs(listValues(data:getAllCreatedItems())) do
        if item and instanceof(item, "Food") then
            outputs[#outputs + 1] = {
                item = item, provenance = true, food = true,
                inInventory = transaction.player:getInventory():contains(item),
            }
        end
    end
    local replacement = Policy.selectOpeningReplacement(true, outputs)
    if replacement then
        local okId, replacementId = pcall(function() return replacement:getID() end)
        if not okId or replacementId == nil then return end
        local replacementRecord = {}
        for key, value in pairs(record) do replacementRecord[key] = value end
        replacementRecord.item = replacement
        replacementRecord.itemId = replacementId
        transaction.origins[replacement] = replacementRecord
    end
end

local function trackedAction(action, transaction)
    if not action or transaction.tracked[action] then return end
    local entry = { action = action, settled = false, completeSeen = false, cancelled = false }
    transaction.tracked[action], transaction.accepted[action] = entry, true
    transaction.pendingNativeWork = true
    Trace.associate(transaction, action)
    local internalReturn = type(Trace.isInternal) == "function" and Trace.isInternal(action) or false
    Trace.emit("action.track", { transaction=transaction, action=action })
    local methods = {}
    for _, name in ipairs({ "start", "perform", "complete", "performRecipe", "stop", "forceCancel" }) do
        local original = action[name]
        if type(original) == "function" then
            methods[name] = original
            action[name] = function(self, ...)
                Trace.associate(transaction, self)
                Trace.emit("action.enter", { transaction=transaction, action=self, phase=name,
                    state=transaction.state })
                local before = Origins.snapshotEquipment(transaction.player)
                local args = pack(...)
                local called = pack(pcall(function()
                    return withContext(transaction, original, self, unpackValues(args, 1, args.n))
                end))
                if not called[1] then
                    Trace.emit("action.exit", { transaction=transaction, action=self, phase=name,
                        result="error", error=called[2] })
                    Runtime.abort(transaction.player, "native-action-error")
                    error(called[2], 0)
                end
                local result = { n = called.n - 1 }
                for index = 2, called.n do result[index - 1] = called[index] end
                if name == "complete" then
                    entry.completeSeen = true
                    if result[1] == false then entry.failed = true end
                    updateEquipmentExpectation(transaction, before)
                    if not entry.failed then entry.settled = true end
                elseif name == "perform" and not methods.complete then
                    entry.settled = true
                elseif name == "stop" or name == "forceCancel" then
                    entry.cancelled = true
                    Runtime.abort(transaction.player, "tracked-action-cancelled")
                elseif name == "performRecipe" then
                    captureOpeningReplacement(self, transaction)
                end
                local firstResultType = type(result[1])
                local classification = result.n == 0 and "no-return"
                    or (firstResultType == "boolean" and (result[1] and "true" or "false")
                    or (firstResultType == "nil" and "nil" or firstResultType))
                Trace.emit("action.exit", { transaction=transaction, action=self, phase=name,
                    result=classification,
                    settled=entry.settled, failed=entry.failed, cancelled=entry.cancelled })
                if internalReturn and name == "perform" then
                    local item = self.item
                    local currentContainer, observed = nil, "unknown"
                    local okContainer, value = pcall(function() return item and item:getContainer() end)
                    if okContainer then
                        currentContainer = value
                        local origin = item and transaction.origins[item]
                        if value == nil then observed = "unavailable"
                        elseif value == transaction.player:getInventory() then observed = "root"
                        elseif origin and value == origin.container then observed = "at-origin"
                        else observed = "elsewhere" end
                    end
                    Trace.emit("restore.observed", { transaction=transaction, action=self,
                        item=item, destination=currentContainer, phase="post-native-perform",
                        observation=observed })
                end
                return unpackValues(result, 1, result.n)
            end
        end
    end
end

local function observeTransfer(action, transaction)
    local item = action.item
    if not item or action.destContainer ~= transaction.player:getInventory()
            or action.srcContainer == action.destContainer then return end
    if type(action.canMergeAction) == "function" then action.canMergeAction = function() return false end end
    transaction.transferActions = transaction.transferActions or {}
    transaction.pendingOrigins = transaction.pendingOrigins or {}
    if transaction.transferActions[action] then return end
    local batch = Transfers.batchItems(action)
    local items = batch or { item }
    transaction.transferActions[action] = items
    Trace.associate(transaction, action)
    Trace.associate(transaction, action.srcContainer)
    Trace.associate(transaction, action.destContainer)
    local records = {}
    for _, original in ipairs(items) do
        Trace.associate(transaction, original)
        if not transaction.origins[original] then
            local record = transaction.pendingOrigins[original]
            if not record and (not batch or Inventory.containsDirect(action.srcContainer, original)) then
                record = Origins.captureOrigin(transaction.player, original, action.srcContainer)
                if record then
                    transaction.pendingOrigins[original] = record
                    Trace.associate(transaction, record)
                    Trace.emit("origin.pending", { transaction=transaction, item=original,
                        source=action.srcContainer, destination=action.destContainer })
                end
            end
            if record then
                records[original] = record
            else
                Trace.emit("origin.reject", { transaction=transaction, item=original, reason="capture-failed" })
            end
        end
    end
    local originalPerform = action.perform
    if type(originalPerform) == "function" then
        action.perform = function(self, ...)
            local result = pack(originalPerform(self, ...))
            local inventory = transaction.player:getInventory()
            for _, original in ipairs(items) do
                local record = records[original]
                if record and not transaction.origins[original] and transaction.pendingOrigins[original] == record then
                    local proven
                    if batch then
                        proven = transaction.state ~= "aborted" and transaction.state ~= "finished"
                            and Runtime.transactions[transaction.player] == transaction
                            and Transfers.batchMoved(action, original) and Inventory.containsDirect(inventory, original)
                    else
                        proven = self.item == original and original:getContainer() == inventory and inventory:contains(original)
                    end
                    if proven then
                        transaction.origins[original] = record
                        transaction.pendingOrigins[original] = nil
                        Trace.emit("origin.commit", { transaction=transaction, item=original,
                            source=record.container, destination=inventory })
                    else
                        Trace.emit("origin.reject", { transaction=transaction, item=original,
                            reason="not-observed-in-root-after-perform", source=record.container })
                    end
                end
            end
            return unpackValues(result, 1, result.n)
        end
    else
        Trace.emit("origin.reject", { transaction=transaction, action=action, item=item,
            reason="transfer-perform-unavailable" })
    end
end

local function rejectObservedTransfer(action, transaction)
    if not action or not transaction.transferActions then return end
    local items = transaction.transferActions[action]
    if not items then return end
    transaction.transferActions[action] = nil
    for _, item in ipairs(items) do
        local shared = false
        for _, otherItems in pairs(transaction.transferActions) do
            for _, other in ipairs(otherItems) do
                if other == item then shared = true; break end
            end
            if shared then break end
        end
        if not shared and not transaction.origins[item] and transaction.pendingOrigins and transaction.pendingOrigins[item] then
            transaction.pendingOrigins[item] = nil
            Trace.emit("origin.reject", { transaction=transaction, action=action, item=item,
                reason="transfer-queue-rejected" })
        end
    end
end

local function isLiveTransaction(transaction)
    return transaction and transaction.state ~= "aborted" and transaction.state ~= "finished"
end

local function traceExternalQueueAbort(action, transaction)
    if transaction and transaction.state == "aborted"
            and transaction.abortReason == "external-queue-insertion" then
        Trace.emit("queue.request", { transaction=transaction, action=action, accepted=false, reason="external" })
        return true
    end
    return false
end

local function abortBeforeExternalQueueInsert(action)
    if not action or not action.character then return false end
    local player = action.character
    local current = Runtime.transactions[player]
    local transaction = isLiveTransaction(current) and current or nil
    Runtime.abort(player, "external-queue-insertion")
    return traceExternalQueueAbort(action, transaction)
end

local function observeQueueAction(action, accepted, transaction, externalReported)
    if not transaction then
        local player = action and action.character
        local current = player and Runtime.transactions[player]
        if current and current.state ~= "aborted" and current.state ~= "finished" then
            current.superseded = true
            Runtime.abort(player, "external-queue-insertion")
            if not externalReported then traceExternalQueueAbort(action, current) end
        end
        return
    end
    if not action or not accepted then return end
    Trace.emit("queue.result", { transaction=transaction, action=action, accepted=true })
    observeTransfer(action, transaction)
    trackedAction(action, transaction)
end

function Runtime.observeAction(action, previousAction)
    local transaction = Runtime.context
    if not transaction then
        if action and action.character then Runtime.abort(action.character, "external-action") end
        return false
    end
    observeTransfer(action, transaction)
    trackedAction(action, transaction)
    return true
end

local function installQueueHooks()
    local originals = Runtime.queueOriginals
    if originals then return end
    originals = { add = ISTimedActionQueue.add, addAfter = ISTimedActionQueue.addAfter,
        resetQueue = ISTimedActionQueue.resetQueue, clearQueue = ISTimedActionQueue.clearQueue }
    Runtime.queueOriginals = originals
    ISTimedActionQueue.add = function(action, ...)
        local transaction = Runtime.context
        local externalReported
        if not transaction and action and action.character then
            externalReported = abortBeforeExternalQueueInsert(action)
        end
        if transaction and transaction.state == "aborted" then transaction = nil end
        if transaction then
            observeTransfer(action, transaction)
            trackedAction(action, transaction)
        end
        if transaction then
            Trace.emit("queue.request", { transaction=transaction, action=action, method="add" })
        end
        local result = pack(originals.add(action, ...))
        if transaction then
            Trace.emit("queue.result", { transaction=transaction, action=action,
                method="add", accepted=result[1] ~= nil, resultPresent=result.n > 0,
                membership=Trace.queueContains(action) })
        end
        observeQueueAction(action, result[1] ~= nil, transaction, externalReported)
        if transaction and result[1] == nil then
            transaction.tracked[action], transaction.accepted[action] = nil, nil
            rejectObservedTransfer(action, transaction)
        end
        return unpackValues(result, 1, result.n)
    end
    ISTimedActionQueue.addAfter = function(previous, action, ...)
        local transaction = Runtime.context
        local externalReported
        if not transaction and action and action.character then
            externalReported = abortBeforeExternalQueueInsert(action)
        end
        if transaction and transaction.state == "aborted" then transaction = nil end
        if transaction then
            observeTransfer(action, transaction)
            trackedAction(action, transaction)
        end
        if transaction then
            Trace.emit("queue.request", { transaction=transaction, action=action,
                target=previous, method="addAfter" })
        end
        local result = pack(originals.addAfter(previous, action, ...))
        if transaction then
            Trace.emit("queue.result", { transaction=transaction, action=action,
                target=previous, method="addAfter", accepted=result[1] ~= nil, resultPresent=result.n > 0,
                membership=Trace.queueContains(action) })
        end
        observeQueueAction(action, result[1] ~= nil, transaction, externalReported)
        if transaction and result[1] == nil then
            transaction.tracked[action], transaction.accepted[action] = nil, nil
            rejectObservedTransfer(action, transaction)
        end
        return unpackValues(result, 1, result.n)
    end
    ISTimedActionQueue.resetQueue = function(queue, ...)
        local player = queue and queue.character
        local transaction = player and Runtime.transactions[player]
        if isLiveTransaction(transaction) then
            Trace.emit("queue.request", { transaction=transaction, action=queue, method="resetQueue" })
        end
        if transaction and hasUnfinishedActions(transaction) then Runtime.abort(player, "queue-reset") end
        return originals.resetQueue(queue, ...)
    end
    ISTimedActionQueue.clearQueue = function(queue, ...)
        local transaction = queue and Runtime.transactions[queue.character]
        if isLiveTransaction(transaction) then
            Trace.emit("queue.request", { transaction=transaction, action=queue, method="clearQueue" })
        end
        if transaction and transaction.state ~= "ready" and transaction.state ~= "finished"
                and hasUnfinishedActions(transaction) then
            Runtime.abort(queue.character, "queue-cleared")
        end
        return originals.clearQueue(queue, ...)
    end
end

function Runtime.withOperation(player, kind, subject, openingRecipe, callback, ...)
    if type(callback) ~= "function" then return end
    if not player or player:getPlayerNum() ~= 0 then
        Trace.emit("operation.bypass", { reason="nonlocal-or-missing-player", kind=kind, target=subject })
        return callback(...)
    end
    local active = Runtime.context
    if active and active.player == player then
        Trace.emit("operation.entry", { transaction=active, kind=kind, target=subject, nested=true })
        return withContext(active, callback, ...)
    end
    local reason
    if not ModelusAutoTidy or not ModelusAutoTidy.isEnabled(player) then reason = "disabled"
    elseif player:isDead() then reason = "dead"
    elseif player:isAsleep() then reason = "asleep"
    elseif not RestWork.isSeated(player) then reason = "not-seated"
    elseif Runtime.transactions[player] then reason = "existing-transaction"
    end
    local queueLength, engineEmpty
    if not reason then
        local idle
        idle, queueLength, engineEmpty = queueIsIdle(player)
        if not idle then reason = "queue-busy" end
    end
    if reason then
        local existing = Runtime.transactions[player]
        Trace.emit("operation.entry", { kind=kind, target=subject, player=player,
            transaction=existing, queueLength=queueLength,
            engine=engineEmpty == nil and "unknown-not-read" or (engineEmpty and "empty" or "busy") })
        Trace.emit("operation.bypass", { kind=kind, target=subject, player=player,
            transaction=existing, reason=reason, queueLength=queueLength,
            engine=engineEmpty == nil and "unknown-not-read" or (engineEmpty and "empty" or "busy") })
        return callback(...)
    end
    Trace.emit("operation.entry", { kind=kind, target=subject, player=player,
        queueLength=queueLength, engine=engineEmpty and "empty" or "busy" })
    local transaction = makeTransaction(player, kind, subject, openingRecipe)
    if not transaction then
        Trace.emit("operation.bypass", { kind=kind, target=subject, player=player, reason="snapshot-unavailable" })
        return callback(...)
    end
    Runtime.transactions[player] = transaction
    local args = pack(...)
    local result = pack(pcall(function()
        return withContext(transaction, callback, unpackValues(args, 1, args.n))
    end))
    if not result[1] then
        Runtime.abort(player, "native-operation-error")
        Trace.finish(transaction, "callback-error")
        Runtime.transactions[player] = nil
        error(result[2], 0)
    end
    local values = { n = result.n - 1 }
    for index = 2, result.n do values[index - 1] = result[index] end
    transaction.collectionClosed, transaction.state = true, "running"
    Trace.emit("transaction.close", { transaction=transaction, state=transaction.state })
    return unpackValues(values, 1, values.n)
end

function Runtime.update(player)
    local transaction = Runtime.transactions[player]
    if not transaction then return end
    transaction.canRestoreWhileSeated()
    if not ModelusAutoTidy.isEnabled(player) or player:isDead() then
        Runtime.abort(player, "disabled-or-dead")
        Trace.finish(transaction, transaction.abortReason)
        Runtime.transactions[player] = nil
        return
    end
    if transaction.state == "aborted" then
        Trace.finish(transaction, transaction.abortReason)
        Runtime.transactions[player] = nil
        return
    end
    local allSettled = true
    for _, entry in pairs(transaction.tracked) do
        if not entry.settled then
            allSettled = false
            local queue = ISTimedActionQueue.queues[player]
            local queued = false
            if queue and queue.queue then
                for _, action in ipairs(queue.queue) do if action == entry.action then queued = true; break end end
            end
            local engineActions = player:getCharacterActions()
            local executing
            if entry.action.action and engineActions then
                executing = engineActions:contains(entry.action.action)
            end
            if not queued and not executing then
                Trace.emit("transaction.wait", { transaction=transaction, action=entry.action,
                    reason="not-in-queue-or-engine", queue=queued,
                    engine=executing == nil and "unknown" or (executing and "present" or "absent") })
                Runtime.abort(player, "action-disappeared-before-authoritative-completion")
                break
            end
            if queued and entry.action.action and type(entry.action.action.hasStalled) == "function"
                    and entry.action.action:hasStalled() then
                Trace.emit("transaction.wait", { transaction=transaction, action=entry.action,
                    reason="stalled", queue=queued,
                    engine=executing == nil and "unknown" or (executing and "present" or "absent") })
                Runtime.abort(player, "tracked-action-stalled")
                break
            end
            local reason = queued and executing and "queued-and-executing" or (queued and "queued" or "executing")
            entry.waitUpdates = (entry.waitUpdates or 0) + 1
            if entry.waitReason ~= reason or entry.waitUpdates % 600 == 0 then
                entry.waitReason = reason
                Trace.emit("transaction.wait", { transaction=transaction, action=entry.action,
                    reason=reason, queue=queued,
                    engine=executing == nil and "unknown" or (executing and "present" or "absent"),
                    completeSeen=entry.completeSeen, state=transaction.state, updates=entry.waitUpdates })
            end
        end
    end
    if transaction.state == "aborted" then
        Trace.finish(transaction, transaction.abortReason)
        Runtime.transactions[player] = nil
        return
    end
    transaction.allActionsSettled = allSettled
    transaction.pendingNativeWork = not allSettled
    if transaction.state == "running" and transaction.collectionClosed and allSettled and queueIsIdle(player) then
        transaction.state = "ready"
        if not Policy.canFinalize(transaction) then
            Runtime.abort(player, "finalization-policy-rejected")
            Trace.finish(transaction, transaction.abortReason)
            Runtime.transactions[player] = nil
            return
        end
        local actions = transaction.canRestoreWhileSeated() and Actions.buildRestoration(player, transaction) or {}
        Trace.emit("restore.build", { transaction=transaction, count=#actions })
        if #actions == 0 then
            transaction.state = "finished"
            Trace.finish(transaction, "finished-empty")
            Runtime.transactions[player] = nil
            return
        end
        transaction.state = "restoring"
        transaction.restoreActions = actions
        for _, action in ipairs(actions) do
            trackedAction(action, transaction)
            local result = pack(Runtime.queueOriginals.add(action))
            Trace.emit("restore.submit", { transaction=transaction, action=action,
                accepted=result[1] ~= nil, membership=Trace.queueContains(action) })
            if result[1] == nil then Runtime.abort(player, "restoration-rejected"); break end
        end
    elseif transaction.state == "restoring" and allSettled and queueIsIdle(player) then
        transaction.state = "finished"
        Trace.finish(transaction, "finished")
        Runtime.transactions[player] = nil
    end
end

function Runtime.install()
    if Runtime.installed then return true end
    if not ISTimedActionQueue or type(ISTimedActionQueue.add) ~= "function"
            or type(ISTimedActionQueue.addAfter) ~= "function"
            or type(ISTimedActionQueue.resetQueue) ~= "function"
            or type(ISInventoryPaneContextMenu) ~= "table"
            or type(ISInventoryPaneContextMenu.getContainers) ~= "function"
            or not Actions.canInstall() then
        return false
    end
    installQueueHooks()
    Runtime.installed = true
    Trace.emit("install", { helper=traceOk and "available" or "fallback",
        runtime=true, queue=type(ISTimedActionQueue.add) == "function" })
    return true
end

return Runtime
