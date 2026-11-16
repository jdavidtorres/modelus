require "TimedActions/ISEquipWeaponAction"
require "TimedActions/ISUnequipAction"
require "TimedActions/ISWearClothing"
require "TimedActions/ISInventoryTransferUtil"
require "TimedActions/ISDropWorldItemAction"

ModelusAutoTidyActions = ModelusAutoTidyActions or {}
local Actions = ModelusAutoTidyActions
local Origins = require "auto-tidy/AutoTidyOrigins"
local Policy = require "auto-tidy/AutoTidyPolicy"
local traceOk, Trace = pcall(require, "auto-tidy/AutoTidyDiagnostics")
local traceNames = { "emit", "id", "item", "action", "begin", "associate", "finish" }
if traceOk and type(Trace) == "table" then
    for _, name in ipairs(traceNames) do if type(Trace[name]) ~= "function" then traceOk = false; break end end
end
if not traceOk then
    Trace = { emit=function() end, id=function() return "unknown" end,
        item=function() return "unknown" end, action=function() return "unknown" end,
        begin=function() return "unknown" end, associate=function() end, finish=function() end }
end

function Actions.canInstall()
    return ISEquipWeaponAction and type(ISEquipWeaponAction.new) == "function"
        and ISUnequipAction and type(ISUnequipAction.new) == "function"
        and ISWearClothing and type(ISWearClothing.new) == "function"
        and ISInventoryTransferUtil and type(ISInventoryTransferUtil.newInventoryTransferAction) == "function"
        and ISDropWorldItemAction and type(ISDropWorldItemAction.new) == "function"
end

function Actions.guardAction(action, transaction, predicate)
    if not action then return nil end
    action.modelusAutoTidyInternal = true
    Trace.associate(transaction, action)
    local originalStart, originalValid, originalComplete, originalPerform = action.start, action.isValid, action.complete, action.perform
    local originalTransfer, originalCanMerge = action.transferItem, action.canMergeAction
    action.modelusGuardSkipped = false
    action.isValid = function(self, ...)
        if self.modelusGuardSkipped then return true end
        if predicate and not predicate(self, "valid") then
            self.modelusGuardSkipped = true
            Trace.emit("restore.guard-skip", { transaction=transaction, action=self, phase="valid",
                reason="predicate", state=transaction and transaction.state })
            return true
        end
        local valid = not originalValid or originalValid(self, ...)
        if not valid then
            self.modelusGuardSkipped = true
            Trace.emit("restore.guard-skip", { transaction=transaction, action=self,
                phase="valid", reason="native-invalid", state=transaction and transaction.state })
        end
        return true
    end
    action.start = function(self, ...)
        if self.modelusGuardSkipped then return end
        if (predicate and not predicate(self, "start")) or (originalValid and not originalValid(self)) then
            self.modelusGuardSkipped = true
            Trace.emit("restore.guard-skip", { transaction=transaction, action=self,
                phase="start", reason="predicate-or-native-invalid", state=transaction and transaction.state })
            return
        end
        if originalStart then return originalStart(self, ...) end
    end
    if originalComplete then
        action.complete = function(self, ...)
            if self.modelusGuardSkipped or (predicate and not predicate(self, "complete"))
                    or (originalValid and not originalValid(self)) then
                self.modelusGuardSkipped = true
                Trace.emit("restore.guard-skip", { transaction=transaction, action=self,
                    phase="complete", reason="predicate-or-native-invalid", state=transaction and transaction.state })
                return true
            end
            return originalComplete(self, ...)
        end
    end
    action.perform = function(self, ...)
        if self.modelusGuardSkipped then
            return ISBaseTimedAction.perform(self)
        end
        if originalPerform then return originalPerform(self, ...) end
    end
    if originalTransfer then
        action.transferItem = function(self, item, ...)
            if (predicate and not predicate(self, "transferItem"))
                    or (originalValid and not originalValid(self)) then
                self.modelusGuardSkipped = true
                Trace.emit("restore.guard-skip", { transaction=transaction, action=self, item=item,
                    phase="transferItem", reason="predicate-or-native-invalid", state=transaction and transaction.state })
                return
            end
            return originalTransfer(self, item, ...)
        end
    end
    if originalCanMerge then
        action.canMergeAction = function() return false end
    end
    action.modelusOriginalMethods = {
        start = originalStart, isValid = originalValid, complete = originalComplete, perform = originalPerform,
        transferItem = originalTransfer, canMergeAction = originalCanMerge,
    }
    action.modelusTransaction = transaction
    return action
end

local function eligible(player, transaction, item, record, operation)
    if not transaction or transaction.state == "aborted" or transaction.superseded then return false end
    if transaction.enabledCheck and not transaction.enabledCheck() then return false end
    if player:isDead() or player:isAsleep() then return false end
    if operation == "equip" then
        return item and player:getInventory():contains(item)
    elseif operation == "unequip" then
        return item and (player:getPrimaryHandItem() == item or player:getSecondaryHandItem() == item)
    elseif operation == "wear" then
        return item and player:getInventory():contains(item)
    elseif operation == "transfer" or operation == "drop" then
        return Origins.canReturn(player, record, item)
    end
    return true
end

local function handsMatchExpected(player, transaction)
    local expected = transaction.expectedEquipment
    return player:getPrimaryHandItem() == expected.primary
        and player:getSecondaryHandItem() == expected.secondary
end

local function wornMatchesExpected(player, transaction, location)
    local expected = transaction.expectedEquipment.worn[location]
    local worn = player:getWornItems()
    for index = 0, worn:size() - 1 do
        if worn:getLocation(worn:getItemByIndex(index)) == location then
            return worn:getItemByIndex(index) == expected
        end
    end
    return expected == nil
end

local function addGuarded(action, player, transaction, item, record, operation)
    Actions.guardAction(action, transaction, function()
        return eligible(player, transaction, item, record, operation)
    end)
end

function Actions.buildRestoration(player, transaction)
    local result = {}
    if not player or not transaction or transaction.state == "aborted" then return result end
    local snapshot = transaction.equipment
    local expected = transaction.expectedEquipment or snapshot
    if not snapshot then return result end
    local hasCommittedOrigin = false
    for _ in pairs(transaction.origins or {}) do hasCommittedOrigin = true; break end
    if not hasCommittedOrigin then
        Trace.emit("restore.exclude", { transaction=transaction, reason="no-committed-origins" })
    end
    for item, record in pairs(transaction.pendingOrigins or {}) do
        Trace.emit("restore.exclude", { transaction=transaction, item=item,
            source=record and record.container, reason="origin-not-committed" })
    end

    for location, original in pairs(snapshot.worn or {}) do
        local worn = player:getWornItems()
        local current
        for index = 0, worn:size() - 1 do
            if worn:getLocation(worn:getItemByIndex(index)) == location then current = worn:getItemByIndex(index); break end
        end
        if Policy.canRestoreSlot(original, expected.worn and expected.worn[location], current, true)
                and player:getInventory():contains(original) then
            local action = ISWearClothing:new(player, original)
            Actions.guardAction(action, transaction, function()
                return eligible(player, transaction, original, nil, "wear")
                    and wornMatchesExpected(player, transaction, location)
            end)
            result[#result + 1] = action
        else
            Trace.emit("restore.exclude", { transaction=transaction, item=original, reason="worn-slot-not-restorable",
                source=original })
        end
    end

    local primary, secondary = player:getPrimaryHandItem(), player:getSecondaryHandItem()
    local originalPrimary, originalSecondary = snapshot.primary, snapshot.secondary
    local currentMatches = primary == (expected.primary or nil) and secondary == (expected.secondary or nil)
    if currentMatches then
        if originalPrimary and originalPrimary == originalSecondary then
            if player:getInventory():contains(originalPrimary) and (primary ~= originalPrimary or secondary ~= originalPrimary) then
                local action = ISEquipWeaponAction:new(player, originalPrimary, 50, true, true)
                Actions.guardAction(action, transaction, function()
                    return eligible(player, transaction, originalPrimary, nil, "equip")
                        and handsMatchExpected(player, transaction)
                end)
                result[#result + 1] = action
            end
        else
            if originalPrimary and primary ~= originalPrimary and player:getInventory():contains(originalPrimary) then
                local action = ISEquipWeaponAction:new(player, originalPrimary, 50, true, false)
                Actions.guardAction(action, transaction, function()
                    return eligible(player, transaction, originalPrimary, nil, "equip")
                        and handsMatchExpected(player, transaction)
                end)
                result[#result + 1] = action
            elseif not originalPrimary and primary then
                local action = ISUnequipAction:new(player, primary, 50, "")
                Actions.guardAction(action, transaction, function()
                    return eligible(player, transaction, primary, nil, "unequip")
                        and handsMatchExpected(player, transaction)
                end)
                result[#result + 1] = action
            end
            if originalSecondary and secondary ~= originalSecondary and originalSecondary ~= originalPrimary
                    and player:getInventory():contains(originalSecondary) then
                local action = ISEquipWeaponAction:new(player, originalSecondary, 50, false, false)
                Actions.guardAction(action, transaction, function()
                    return eligible(player, transaction, originalSecondary, nil, "equip")
                        and handsMatchExpected(player, transaction)
                end)
                result[#result + 1] = action
            elseif not originalSecondary and secondary and secondary ~= primary then
                local action = ISUnequipAction:new(player, secondary, 50, "")
                Actions.guardAction(action, transaction, function()
                    return eligible(player, transaction, secondary, nil, "unequip")
                        and handsMatchExpected(player, transaction)
                end)
                result[#result + 1] = action
            end
        end
    end

    local disorganized = type(player.hasTrait) == "function" and player:hasTrait(CharacterTrait.DISORGANIZED)
    Trace.emit("restore.build", { transaction=transaction, reason="trait-check", disorganized=disorganized })
    if disorganized then
        for item, record in pairs(transaction.origins or {}) do
            Trace.emit("restore.exclude", { transaction=transaction, item=item,
                source=record.container, reason="disorganized-trait", disorganized=true })
        end
    end
    if not disorganized then
        for item, record in pairs(transaction.origins or {}) do
            if record.square and item:getContainer() ~= player:getInventory()
                    and Origins.canReturn(player, record, item) then
                Origins.restoreGeometry(item, record)
            end
            if item == originalPrimary or item == originalSecondary then
                Trace.emit("restore.exclude", { transaction=transaction, item=item,
                    source=record.container, reason="originally-held-item" })
            else
                local currentContainer = item:getContainer()
                if currentContainer ~= player:getInventory() then
                    Trace.emit("restore.exclude", { transaction=transaction, item=item,
                        source=record.container,
                        reason=currentContainer == nil and "item-unavailable" or "item-moved" })
                elseif record.square then
                    local action = ISDropWorldItemAction:new(player, item, record.square, record.x, record.y, record.z,
                        record.rotationZ, false)
                    local originalComplete = action.complete
                    action.complete = function(self, ...)
                        local resultValue = originalComplete(self, ...)
                        local placed = self.item
                        if placed and placed:getWorldItem() then Origins.restoreGeometry(placed, record) end
                        return resultValue
                    end
                    addGuarded(action, player, transaction, item, record, "drop")
                    result[#result + 1] = action
                elseif record.container and record.container ~= player:getInventory() then
                    local action = ISInventoryTransferUtil.newInventoryTransferAction(
                        player, item, item:getContainer(), record.container)
                    addGuarded(action, player, transaction, item, record, "transfer")
                    result[#result + 1] = action
                else
                    Trace.emit("restore.exclude", { transaction=transaction, item=item,
                        source=record.container, reason="origin-unavailable" })
                end
            end
        end
    end
    return result
end

return Actions
