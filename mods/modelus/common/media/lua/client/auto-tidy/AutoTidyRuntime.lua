require "TimedActions/ISTimedActionQueue"

ModelusAutoTidyRuntime = ModelusAutoTidyRuntime or {}
local Runtime = ModelusAutoTidyRuntime
local Origins = require "auto-tidy/AutoTidyOrigins"
local Actions = require "auto-tidy/AutoTidyActions"
local Policy = require "auto-tidy/AutoTidyPolicy"

Runtime.transactions = Runtime.transactions or {}
Runtime.installed = Runtime.installed or false
Runtime.context = nil

local unpackValues = table.unpack or unpack
local function pack(...)
    return { n = select("#", ...), ... }
end

local function withContext(transaction, callback, ...)
    local previous = Runtime.context
    Runtime.context = transaction
    local args = pack(...)
    local result = pack(xpcall(function() return callback(unpackValues(args, 1, args.n)) end, function(err) return err end))
    Runtime.context = previous
    if not result[1] then error(result[2], 0) end
    return unpackValues(result, 2, result.n)
end

local function queueIsIdle(player)
    local queue = ISTimedActionQueue.queues[player]
    if queue and queue.queue and #queue.queue > 0 then return false end
    local actions = player:getCharacterActions()
    return not actions or actions:isEmpty()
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
    if reason == "external-queue-insertion" or reason == "external-action" then transaction.superseded = true end
    if reason == "tracked-action-cancelled" or reason == "queue-reset" or reason == "queue-cleared" then
        transaction.cancelled = true
    end
    transaction.state, transaction.abortReason = "aborted", reason
    transaction.pendingNativeWork = false
end

local function makeTransaction(player, kind, subject, openingRecipe)
    local snapshot = Origins.snapshotEquipment(player)
    if not snapshot then return nil end
    local expectedWorn = {}
    for location, item in pairs(snapshot.worn) do expectedWorn[location] = item end
    return {
        player = player, kind = kind, subject = subject, openingRecipe = openingRecipe,
        state = "collecting", collectionClosed = false, equipment = snapshot,
        expectedEquipment = { primary = snapshot.primary, secondary = snapshot.secondary, worn = expectedWorn },
        origins = {}, tracked = {}, settled = {}, accepted = {},
        pendingNativeWork = false, allActionsSettled = false,
        cancelled = false, superseded = false,
        enabledCheck = function() return ModelusAutoTidy and ModelusAutoTidy.isEnabled(player) end,
    }
end

local function updateEquipmentExpectation(transaction, before)
    local player = transaction.player
    local after = Origins.snapshotEquipment(player)
    if not after then return end
    local expected = transaction.expectedEquipment
    if before.primary ~= after.primary then expected.primary = after.primary end
    if before.secondary ~= after.secondary then expected.secondary = after.secondary end
    for location, item in pairs(before.worn or {}) do
        if (after.worn or {})[location] ~= item then expected.worn[location] = (after.worn or {})[location] end
    end
    for location, item in pairs(after.worn or {}) do
        if (before.worn or {})[location] ~= item then expected.worn[location] = item end
    end
end

local function listValues(list)
    local values = {}
    if not list then return values end
    if type(list.size) ~= "function" or type(list.get) ~= "function" then return values end
    for index = 0, list:size() - 1 do values[#values + 1] = list:get(index) end
    return values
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
    local methods = {}
    for _, name in ipairs({ "start", "perform", "complete", "performRecipe", "stop", "forceCancel" }) do
        local original = action[name]
        if type(original) == "function" then
            methods[name] = original
            action[name] = function(self, ...)
                local before = Origins.snapshotEquipment(transaction.player)
                local args = pack(...)
                local called = pack(xpcall(function()
                    return withContext(transaction, original, self, unpackValues(args, 1, args.n))
                end, function(err) return err end))
                if not called[1] then
                    Runtime.abort(transaction.player, "native-action-error")
                    error(called[2], 0)
                end
                local result = { n = called.n - 1 }
                for index = 2, called.n do result[index - 1] = called[index] end
                if name == "complete" then
                    entry.completeSeen = true
                    if result[1] == false then entry.failed = true end
                    if before then updateEquipmentExpectation(transaction, before) end
                    if not entry.failed then entry.settled = true end
                elseif name == "perform" and not methods.complete then
                    entry.settled = true
                elseif name == "stop" or name == "forceCancel" then
                    entry.cancelled = true
                    Runtime.abort(transaction.player, "tracked-action-cancelled")
                elseif name == "performRecipe" then
                    captureOpeningReplacement(self, transaction)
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
    transaction.transferActions[action] = true
    if transaction.origins[item] then return end
    local record = transaction.pendingOrigins[item]
    if not record then
        record = Origins.captureOrigin(transaction.player, item, action.srcContainer)
        if record then transaction.pendingOrigins[item] = record end
    end
    if not record then return end
    local originalPerform = action.perform
    if type(originalPerform) == "function" then
        action.perform = function(self, ...)
            local result = pack(originalPerform(self, ...))
            local inventory = transaction.player:getInventory()
            if self.item == item and item:getContainer() == inventory and inventory:contains(item) then
                transaction.origins[item] = record
                transaction.pendingOrigins[item] = nil
            end
            return unpackValues(result, 1, result.n)
        end
    end
end

local function rejectObservedTransfer(action, transaction)
    local item = action and action.item
    if not item or not transaction.transferActions then return end
    transaction.transferActions[action] = nil
    if transaction.origins[item] or not transaction.pendingOrigins or not transaction.pendingOrigins[item] then return end
    for otherAction in pairs(transaction.transferActions) do
        if otherAction.item == item then return end
    end
    transaction.pendingOrigins[item] = nil
end

local function observeQueueAction(action, accepted, transaction)
    if not transaction then
        local player = action and action.character
        local current = player and Runtime.transactions[player]
        if current and current.state ~= "aborted" and current.state ~= "finished" then
            current.superseded = true
            Runtime.abort(player, "external-queue-insertion")
        end
        return
    end
    if not action or not accepted then return end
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
        if not transaction and action and action.character then
            Runtime.abort(action.character, "external-queue-insertion")
        end
        if transaction and transaction.state == "aborted" then transaction = nil end
        if transaction then
            observeTransfer(action, transaction)
            trackedAction(action, transaction)
        end
        local result = pack(originals.add(action, ...))
        observeQueueAction(action, result[1] ~= nil, transaction)
        if transaction and result[1] == nil then
            transaction.tracked[action], transaction.accepted[action] = nil, nil
            rejectObservedTransfer(action, transaction)
        end
        return unpackValues(result, 1, result.n)
    end
    ISTimedActionQueue.addAfter = function(previous, action, ...)
        local transaction = Runtime.context
        if not transaction and action and action.character then
            Runtime.abort(action.character, "external-queue-insertion")
        end
        if transaction and transaction.state == "aborted" then transaction = nil end
        if transaction then
            observeTransfer(action, transaction)
            trackedAction(action, transaction)
        end
        local result = pack(originals.addAfter(previous, action, ...))
        observeQueueAction(action, result[1] ~= nil, transaction)
        if transaction and result[1] == nil then
            transaction.tracked[action], transaction.accepted[action] = nil, nil
            rejectObservedTransfer(action, transaction)
        end
        return unpackValues(result, 1, result.n)
    end
    ISTimedActionQueue.resetQueue = function(queue, ...)
        local player = queue and queue.character
        local transaction = player and Runtime.transactions[player]
        if transaction and hasUnfinishedActions(transaction) then Runtime.abort(player, "queue-reset") end
        return originals.resetQueue(queue, ...)
    end
    ISTimedActionQueue.clearQueue = function(queue, ...)
        local transaction = queue and Runtime.transactions[queue.character]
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
        return callback(...)
    end
    local active = Runtime.context
    if active and active.player == player then return withContext(active, callback, ...) end
    if not ModelusAutoTidy or not ModelusAutoTidy.isEnabled(player) or player:isDead() or player:isAsleep()
            or Runtime.transactions[player] or not queueIsIdle(player) then
        return callback(...)
    end
    local transaction = makeTransaction(player, kind, subject, openingRecipe)
    if not transaction then return callback(...) end
    Runtime.transactions[player] = transaction
    local args = pack(...)
    local result = pack(xpcall(function()
        return withContext(transaction, callback, unpackValues(args, 1, args.n))
    end, function(err) return err end))
    if not result[1] then
        Runtime.abort(player, "native-operation-error")
        Runtime.transactions[player] = nil
        error(result[2], 0)
    end
    local values = { n = result.n - 1 }
    for index = 2, result.n do values[index - 1] = result[index] end
    transaction.collectionClosed, transaction.state = true, "running"
    return unpackValues(values, 1, values.n)
end

function Runtime.update(player)
    local transaction = Runtime.transactions[player]
    if not transaction then return end
    if not ModelusAutoTidy.isEnabled(player) or player:isDead() then
        Runtime.abort(player, "disabled-or-dead")
        Runtime.transactions[player] = nil
        return
    end
    if transaction.state == "aborted" then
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
            local executing = entry.action.action and engineActions and engineActions:contains(entry.action.action)
            if not queued and not executing then
                Runtime.abort(player, "action-disappeared-before-authoritative-completion")
                break
            end
            if queued and entry.action.action and type(entry.action.action.hasStalled) == "function"
                    and entry.action.action:hasStalled() then
                Runtime.abort(player, "tracked-action-stalled")
                break
            end
        end
    end
    if transaction.state == "aborted" then Runtime.transactions[player] = nil; return end
    transaction.allActionsSettled = allSettled
    transaction.pendingNativeWork = not allSettled
    if transaction.state == "running" and transaction.collectionClosed and allSettled and queueIsIdle(player) then
        transaction.state = "ready"
        if not Policy.canFinalize(transaction) then
            Runtime.abort(player, "finalization-policy-rejected")
            Runtime.transactions[player] = nil
            return
        end
        local actions = Actions.buildRestoration(player, transaction)
        if #actions == 0 then
            transaction.state = "finished"
            Runtime.transactions[player] = nil
            return
        end
        transaction.state = "restoring"
        transaction.restoreActions = actions
        for _, action in ipairs(actions) do
            trackedAction(action, transaction)
            local result = pack(Runtime.queueOriginals.add(action))
            if result[1] == nil then Runtime.abort(player, "restoration-rejected"); break end
        end
    elseif transaction.state == "restoring" and allSettled and queueIsIdle(player) then
        transaction.state = "finished"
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
    return true
end

return Runtime
