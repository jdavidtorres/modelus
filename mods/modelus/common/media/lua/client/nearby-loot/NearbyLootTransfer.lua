require "nearby-loot/NearbyLootModel"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISInventoryTransferAction"
require "TimedActions/ISInventoryTransferUtil"
require "TimedActions/ISGrabCorpseItem"
require "TimedActions/ISEquipHeavyItem"

ModelusNearbyLootTransfer = ModelusNearbyLootTransfer or {}
local Transfer = ModelusNearbyLootTransfer
local dragBatches = setmetatable({}, { __mode = "k" })
local batchStates = setmetatable({}, { __mode = "k" })
local scopes = {}
local queueInstalled = false

local unpackValues = table.unpack or unpack
local function pack(...)
    return { n = select("#", ...), ... }
end

local Tables = require "modelus-core/Tables"

local function currentBatch()
    return scopes[#scopes]
end

local function isPrimaryActor(player)
    if not player or type(getSpecificPlayer) ~= "function" then return false end
    local ok, primary = pcall(getSpecificPlayer, 0)
    if not ok or primary ~= player then return false end
    local numOk, playerNum = pcall(player.getPlayerNum, player)
    local deadOk, dead = pcall(player.isDead, player)
    local vehicleOk, vehicle = pcall(player.getVehicle, player)
    return numOk and playerNum == 0 and deadOk and dead == false and vehicleOk and vehicle == nil
end

local function hasTidyTransaction(player)
    local runtime = ModelusAutoTidyRuntime
    return runtime and runtime.transactions and runtime.transactions[player] ~= nil
end

local function actualItems(items)
    if type(ISInventoryPane) ~= "table" or type(ISInventoryPane.getActualItems) ~= "function" then return {} end
    local ok, result = pcall(ISInventoryPane.getActualItems, items)
    if not ok or type(result) ~= "table" then return {} end
    return result
end

local function copyRow(row)
    local values = {
        item = row.item, itemId = row.itemId, source = row.source, root = row.root,
        kind = row.kind, label = row.label,
    }
    return setmetatable({}, {
        __index = values,
        __newindex = function() error("Nearby transfer records are immutable", 2) end,
        __metatable = false,
    })
end

local function makeBatch(player, records)
    local recordView = setmetatable({}, {
        __index = records,
        __newindex = function() error("Nearby transfer record maps are immutable", 2) end,
        __metatable = false,
    })
    local batch
    batch = setmetatable({}, {
        __index = function(_, key)
            local state = batchStates[batch]
            if state and (key == "player" or key == "records" or key == "token") then
                return state[key]
            end
            return state and state[key]
        end,
        __newindex = function(_, key, value)
            local state = batchStates[batch]
            if key == "attempted" then
                state[key] = value
                return
            end
            error("Nearby transfer batch identity is immutable", 2)
        end,
        __metatable = false,
    })
    batchStates[batch] = { player = player, records = recordView, token = {}, rawRecords = records }
    return batch
end

function Transfer.capture(player, items, rowsByItem)
    if not isPrimaryActor(player) or type(rowsByItem) ~= "table" then return nil end
    local records, seen = {}, {}
    for _, item in ipairs(actualItems(items)) do
        local row = rowsByItem[item]
        if item and row and row.item == item and not seen[item] then
            seen[item] = true
            records[item] = copyRow(row)
        end
    end
    if not Tables.hasEntries(records) then return nil end
    return makeBatch(player, records)
end

local function preflight(batch)
    local state = type(batch) == "table" and batchStates[batch]
    if not state or not Tables.hasEntries(state.rawRecords)
            or not isPrimaryActor(batch.player) or hasTidyTransaction(batch.player) then return false end
    local sources = ModelusAutoLootSources
    if type(sources) ~= "table" or type(sources.collectSnapshot) ~= "function" then return false end
    local ok, snapshot = pcall(sources.collectSnapshot, batch.player, false)
    if not ok or not snapshot then return false end
    for item, row in pairs(state.rawRecords) do
        if row.item ~= item or not ModelusNearbyLootModel.validateRow(batch.player, row, snapshot) then return false end
    end
    return true
end

function Transfer.withBatch(batch, callback, ...)
    if type(callback) ~= "function" or not preflight(batch) then return false end
    local depth = #scopes
    scopes[#scopes + 1] = batch
    local args = pack(...)
    local result = pack(pcall(function()
        return callback(unpackValues(args, 1, args.n))
    end))
    while #scopes > depth do scopes[#scopes] = nil end
    if not result[1] then error(result[2], 0) end
    return unpackValues(result, 2, result.n)
end

function Transfer.withMenuOrigin(pane, callback, ...)
    local previous = Transfer.menuOrigin
    local hadPrevious = previous ~= nil
    Transfer.menuOrigin = pane
    local args = pack(...)
    local result = pack(pcall(function()
        return callback(unpackValues(args, 1, args.n))
    end))
    Transfer.menuOrigin = hadPrevious and previous or nil
    if not result[1] then error(result[2], 0) end
    return unpackValues(result, 2, result.n)
end

function Transfer.captureDrag(pane, payload)
    if type(payload) ~= "table" or not pane or not pane.modelusNearbyLootState then return nil end
    local state = pane.modelusNearbyLootState
    local batch = Transfer.capture(state.player, payload, state.rowsByItem)
    if not batch then batch = makeBatch(state.player, {}) end
    dragBatches[payload] = batch
    return batch
end

function Transfer.getDragBatch(payload)
    return dragBatches[payload]
end

function Transfer.finishDrag(payload)
    local batch = dragBatches[payload]
    dragBatches[payload] = nil
    return batch
end

local function actionItem(action)
    return action and (action.item or action.itemToTransfer)
end

local function recordStillEligible(batch, record, destination)
    if ModelusNearbyLootModel.validateRow(batch.player, record) then return true end
    if not destination then return false end
    local idOk, itemId = pcall(record.item.getID, record.item)
    local containerOk, container = pcall(record.item.getContainer, record.item)
    return idOk and itemId == record.itemId and containerOk and container == destination
end

local function decorateAction(action, batch)
    local item = actionItem(action)
    local record = item and batch.records[item]
    if not record then return end
    if action.modelusNearbyBatch then
        if action.modelusNearbyBatch.token ~= batch.token then action.modelusNearbyRejected = true end
        return
    end
    local transferType = type(ISInventoryTransferAction) == "table" and ISInventoryTransferAction.Type
    local grabType = type(ISGrabCorpseItem) == "table" and ISGrabCorpseItem.Type
    local heavyType = type(ISEquipHeavyItem) == "table" and ISEquipHeavyItem.Type
    if action.Type == "ModelusNearbyLootTransferAction"
            or (transferType ~= nil and action.Type == transferType) then
        if action.character ~= batch.player or action.srcContainer ~= record.source then
            action.modelusNearbyRejected = true
        end
        if not action.destContainer or action.destContainer == record.source then
            action.modelusNearbyRejected = true
        end
        action.Type = "ModelusNearbyLootTransferAction"
        action.modelusNearbyBatch = batch
        action.modelusNearbyToken = batch.token
        action.modelusNearbyDestination = action.destContainer
        local nativeValid, nativeStart, nativeTransfer = action.isValid, action.start, action.transferItem
        action.isValid = function(self, ...)
            local currentItem = self.item
            local currentRecord = batch.records[currentItem]
            if self.modelusNearbyRejected or not currentRecord or self.character ~= batch.player
                    or self.srcContainer ~= currentRecord.source
                    or self.destContainer ~= self.modelusNearbyDestination
                    or not recordStillEligible(batch, currentRecord, self.destContainer)
                    or type(nativeValid) ~= "function" then return false end
            return nativeValid(self, ...)
        end
        if type(nativeStart) == "function" then
            action.start = function(self, ...)
                local currentRecord = batch.records[self.item]
                if self.modelusNearbyRejected or not currentRecord
                        or self.srcContainer ~= currentRecord.source
                        or self.destContainer ~= self.modelusNearbyDestination
                        or not recordStillEligible(batch, currentRecord, self.destContainer)
                        or type(nativeValid) ~= "function" or not nativeValid(self, ...) then
                    if type(self.forceStop) == "function" then self:forceStop() end
                    return
                end
                return nativeStart(self, ...)
            end
        end
        if type(nativeTransfer) == "function" then
            action.transferItem = function(self, transferItem, ...)
                local currentRecord = batch.records[transferItem]
                batch.attempted = batch.attempted or {}
                if self.modelusNearbyRejected or self.character ~= batch.player
                        or transferItem ~= self.item or not currentRecord or batch.attempted[transferItem]
                        or self.srcContainer ~= currentRecord.source
                        or self.destContainer ~= self.modelusNearbyDestination
                        or not recordStillEligible(batch, currentRecord, self.destContainer) then return false end
                batch.attempted[transferItem] = true
                return nativeTransfer(self, transferItem, ...)
            end
        end
        local nativeMerge = action.canMergeAction
        action.canMergeAction = function(self, other, ...)
            if self.modelusNearbyToken ~= batch.token or not other
                    or other.modelusNearbyToken ~= batch.token
                    or other.modelusNearbyBatch ~= batch
                    or not batch.records[other.item]
                    or self.character ~= batch.player or other.character ~= batch.player
                    or other.srcContainer ~= self.srcContainer
                    or other.destContainer ~= self.destContainer
                    or other.modelusNearbyDestination ~= self.modelusNearbyDestination then return false end
            if type(nativeMerge) ~= "function" then return false end
            return nativeMerge(self, other, ...)
        end
    elseif (grabType ~= nil and action.Type == grabType)
            or (heavyType ~= nil and action.Type == heavyType) then
        action.modelusNearbyBatch = batch
        if action.character ~= batch.player then action.modelusNearbyRejected = true end
        local nativeValid, nativeStart, nativeComplete = action.isValid, action.start, action.complete
        action.isValid = function(self, ...)
            if self.modelusNearbyRejected or self.character ~= batch.player or actionItem(self) ~= item
                    or not ModelusNearbyLootModel.validateRow(batch.player, record)
                    or type(nativeValid) ~= "function" then return false end
            return nativeValid(self, ...)
        end
        if type(nativeStart) == "function" then
            action.start = function(self, ...)
                if self.modelusNearbyRejected or self.character ~= batch.player or actionItem(self) ~= item
                        or not ModelusNearbyLootModel.validateRow(batch.player, record)
                        or type(nativeValid) ~= "function" or not nativeValid(self, ...) then
                    if type(self.forceStop) == "function" then self:forceStop() end
                    return
                end
                return nativeStart(self, ...)
            end
        end
        if type(nativeComplete) == "function" then
            action.complete = function(self, ...)
                batch.attempted = batch.attempted or {}
                if self.modelusNearbyRejected or self.character ~= batch.player
                        or actionItem(self) ~= item or batch.attempted[item]
                        or not ModelusNearbyLootModel.validateRow(batch.player, record) then return end
                batch.attempted[item] = true
                return nativeComplete(self, ...)
            end
        end
    end
end

function Transfer.install()
    if queueInstalled then return true end
    if type(ISTimedActionQueue) ~= "table" or type(ISTimedActionQueue.add) ~= "function"
            or type(ISTimedActionQueue.addAfter) ~= "function" then return false end
    local nativeAdd, nativeAddAfter = ISTimedActionQueue.add, ISTimedActionQueue.addAfter
    ISTimedActionQueue.add = function(action, ...)
        local batch = currentBatch()
        if batch then decorateAction(action, batch) end
        return nativeAdd(action, ...)
    end
    ISTimedActionQueue.addAfter = function(previousAction, action, ...)
        local batch = currentBatch()
        if batch then decorateAction(action, batch) end
        return nativeAddAfter(previousAction, action, ...)
    end
    queueInstalled = true
    return true
end

Transfer.install()
return Transfer
