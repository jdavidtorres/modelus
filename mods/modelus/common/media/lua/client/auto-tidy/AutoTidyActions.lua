require "TimedActions/ISEquipWeaponAction"
require "TimedActions/ISUnequipAction"
require "TimedActions/ISWearClothing"
require "TimedActions/ISInventoryTransferUtil"
require "TimedActions/ISDropWorldItemAction"

ModelusAutoTidyActions = ModelusAutoTidyActions or {}
local Actions = ModelusAutoTidyActions
local Origins = require "auto-tidy/AutoTidyOrigins"
local Policy = require "auto-tidy/AutoTidyPolicy"
local Inventory = require "modelus-core/Inventory"
local SatchelWear = require "modelus-core/SatchelWear"
local Varargs = require "modelus-core/Varargs"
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
    if transaction.canRestoreWhileSeated and not transaction.canRestoreWhileSeated() then return false end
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

local function setsEqual(a, b)
    a, b = a or {}, b or {}
    for item in pairs(a) do if not b[item] then return false end end
    for item in pairs(b) do if not a[item] then return false end end
    return true
end

local function copySet(source)
    local result = {}
    for item in pairs(source or {}) do result[item] = true end
    return result
end

local function firstTwo(source)
    local first, second
    for item in pairs(source or {}) do
        if first then second = item; break end
        first = item
    end
    return first, second
end

local function wornMatchesExpected(player, transaction, location, required)
    if transaction.expectedEquipment.wornUnreadable then return false end
    local live = Origins.snapshotEquipment(player)
    return live and setsEqual(live.worn[location], required or transaction.expectedEquipment.worn[location])
end

local function addGuarded(action, player, transaction, item, record, operation)
    Actions.guardAction(action, transaction, function()
        return eligible(player, transaction, item, record, operation)
    end)
end

function Actions.buildRestoration(player, transaction)
    local result = {}
    if not player or not transaction or transaction.state == "aborted" or transaction.superseded
            or (transaction.enabledCheck and not transaction.enabledCheck())
            or (transaction.canRestoreWhileSeated and not transaction.canRestoreWhileSeated()) then return result end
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

    local live = Origins.snapshotEquipment(player)
    local ordered = {}
    for _, entry in ipairs(snapshot.wornOrder or {}) do
        ordered[entry.location] = ordered[entry.location] or {}
        table.insert(ordered[entry.location], entry.item)
    end
    for location, originals in pairs(ordered) do
        local current = live and live.worn[location]
        local reason
        if expected.wornUnreadable or not live then reason = "worn-state-unreadable"
        elseif not setsEqual(current, expected.worn[location]) then reason = "worn-set-diverged"
        elseif setsEqual(current, snapshot.worn[location]) then
            -- The original membership already needs no restoration.
        elseif #originals == 1 then
            local original = originals[1]
            local occupant, more = firstTwo(current)
            if not more and Policy.canRestoreSlot(original, occupant, occupant, true)
                    and SatchelWear.permitsSingletonRestore(player, location, original, occupant)
                    and player:getInventory():contains(original) then
                local action = ISWearClothing:new(player, original)
                Actions.guardAction(action, transaction, function()
                    local fresh = Origins.snapshotEquipment(player)
                    if not fresh or expected.wornUnreadable then return false end
                    local slot = fresh.worn[location]
                    local now, another = firstTwo(slot)
                    return eligible(player, transaction, original, nil, "wear")
                        and not another and setsEqual(slot, expected.worn[location])
                        and Policy.canRestoreSlot(original, now, now, true)
                        and SatchelWear.permitsSingletonRestore(player, location, original, now)
                end)
                result[#result + 1] = action
            else reason = "worn-slot-not-restorable" end
        elseif #originals == 2 and SatchelWear.canRestorePair(player, location, originals) then
            local originalSet = { [originals[1]] = true, [originals[2]] = true }
            for item in pairs(current or {}) do
                if not originalSet[item] then reason = "worn-set-diverged" end
            end
            local missing = {}
            for _, item in ipairs(originals) do
                if not (current and current[item]) then
                    local ok, broken = pcall(function() return item:isBroken() end)
                    if not Inventory.containsDirect(player:getInventory(), item) or not ok or broken ~= false
                            or live.wornLocations[item] then reason = "worn-original-unavailable" end
                    missing[#missing + 1] = item
                end
            end
            if not reason then
                local required = copySet(current)
                local predecessor, predecessorState, firstRequired
                for _, item in ipairs(missing) do
                    local beforeSet = copySet(required)
                    local prior = predecessor
                    local action = ISWearClothing:new(player, item)
                    Actions.guardAction(action, transaction, function(_, phase)
                        if not eligible(player, transaction, item, nil, "wear")
                                or not SatchelWear.canRestorePair(player, location, originals)
                                or not Inventory.containsDirect(player:getInventory(), item) then return false end
                        local fresh = Origins.snapshotEquipment(player)
                        if not fresh or expected.wornUnreadable or fresh.wornLocations[item] then return false end
                        local ok, broken = pcall(function() return item:isBroken() end)
                        if not ok or broken ~= false then return false end
                        if prior then
                            if phase == "complete" and predecessorState ~= "success" then return false end
                            if predecessorState == "pending" and (phase == "valid" or phase == "start")
                                    and setsEqual(fresh.worn[location], firstRequired) then return true end
                            if predecessorState ~= "success" then return false end
                        end
                        return setsEqual(fresh.worn[location], beforeSet)
                    end)
                    required[item] = true
                    if #missing == 2 and not predecessor then
                        predecessorState, firstRequired = "pending", beforeSet
                        local afterSet = copySet(required)
                        local complete = action.complete
                        action.complete = function(self, ...)
                            local values = Varargs.pack(complete(self, ...))
                            predecessorState = not self.modelusGuardSkipped and values[1] == true
                                and wornMatchesExpected(player, transaction, location, afterSet) and "success" or "failed"
                            return Varargs.unpack(values)
                        end
                    end
                    predecessor = action
                    result[#result + 1] = action
                end
            end
        else reason = "worn-slot-not-restorable" end
        if reason then
            Trace.emit("restore.exclude", { transaction=transaction, item=originals[1], reason=reason, source=originals[1] })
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
