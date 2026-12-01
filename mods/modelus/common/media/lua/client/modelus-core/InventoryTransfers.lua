local Numbers = require "modelus-core/Numbers"
local Inventory = require "modelus-core/Inventory"
local Transfers = {}
local guardedClass

local function queueMembership(player, action)
    local ok, present = pcall(function()
        if type(ISTimedActionQueue) ~= "table" or type(ISTimedActionQueue.queues) ~= "table" then error("queue unavailable") end
        local queue = ISTimedActionQueue.queues[player]
        if not queue then return false end
        if type(queue.queue) ~= "table" then error("queue unavailable") end
        if queue.current == action and action then return true end
        for _, entry in ipairs(queue.queue) do
            if not action or entry == action then return true end
        end
        return false
    end)
    if ok then return present end
end

local function engineMembership(player, action)
    local ok, present = pcall(function()
        local actions = player:getCharacterActions()
        if not actions then error("engine queue unavailable") end
        if not action then return not actions:isEmpty() end
        for index = 0, actions:size() - 1 do
            local native = actions:get(index)
            if native == action.action or native:getTable() == action then return true end
        end
        return false
    end)
    if ok then return present end
end

function Transfers.isIdle(player)
    return queueMembership(player, nil) == false and engineMembership(player, nil) == false
end

function Transfers.isPending(player, action)
    local lua, engine = queueMembership(player, action), engineMembership(player, action)
    if lua == true or engine == true then return true end
    if lua == false and engine == false then return false end
end

function Transfers.room(player, source, destination, item)
    local ok, free = pcall(function()
        if source:isRemoveItemAllowed(item) ~= true or destination:isItemAllowed(item) ~= true
                or destination:hasRoomFor(player, item) ~= true then return nil end
        return destination:getFreeCapacity(player)
    end)
    if ok and Numbers.isFinite(free) then return free end
end

function Transfers.enqueue(action, maySubmit)
    local add = type(ISTimedActionQueue) == "table" and ISTimedActionQueue.add
    if type(add) ~= "function" or type(maySubmit) ~= "function" then return false, nil end
    local ok, allowed = pcall(maySubmit)
    if not ok or allowed ~= true then return false, nil end
    return true, add(action)
end

local function skip(action)
    action.modelusSkipped = true
    action.queueList = {}
    pcall(function() if action.action then action.action:setTime(0) end end)
end

local function guard(action)
    if action.modelusSkipped then skip(action); return false end
    local ok, valid = pcall(function()
        if action.character ~= action.modelusCharacter or action.item ~= action.modelusItem
                or action.srcContainer ~= action.modelusSource or action.destContainer ~= action.modelusDestination
                or action.modelusEligible() ~= true then return false end
        return ISInventoryTransferAction.isValid(action) == true and not action.dontAdd
    end)
    if not ok or not valid then skip(action); return false end
    return true
end

local function class()
    if guardedClass then return guardedClass end
    if type(ISInventoryTransferAction) ~= "table" or type(ISInventoryTransferAction.derive) ~= "function" then return nil end
    local native = ISInventoryTransferAction
    local derived = native:derive("ModelusGuardedInventoryTransfer")
    function derived:canMergeAction() return false end
    function derived:isValid() guard(self); return true end
    function derived:start() if guard(self) then return native.start(self) end end
    function derived:update() if guard(self) then return native.update(self) end end
    function derived:perform()
        guard(self)
        if self.modelusSkipped then
            self.item, self.srcContainer, self.destContainer = self.modelusItem, self.modelusSource, self.modelusDestination
            skip(self)
        end
        return native.perform(self)
    end
    function derived:transferItem(item)
        if item == self.modelusItem and guard(self) then return native.transferItem(self, item) end
        skip(self)
    end
    guardedClass = derived
    return derived
end

function Transfers.newGuardedSingle(player, item, source, destination, eligible)
    local ok, action = pcall(function()
        local derived = class()
        if not derived or type(eligible) ~= "function" then return nil end
        local route = derived:new(player, item, source, destination)
        route.modelusCharacter, route.modelusItem = player, item
        route.modelusSource, route.modelusDestination, route.modelusEligible = source, destination, eligible
        if not guard(route) then return nil end
        return route
    end)
    if ok then return action end
end

local batchKey = {}
local batchClass

local function batchCancel(action, state)
    state.cancelled = true
    pcall(function() if action.action then action.action:setTime(0) end end)
end

local function batchCommon(action, state)
    if state.cancelled then return false end
    local ok, valid = pcall(function()
        return action.character == state.player and action.srcContainer == state.source
            and action.destContainer == state.destination and not action.onCompleteFunc
            and Inventory.isLocalSinglePlayer(state.player) and state.mayContinue() == true
    end)
    if not ok or not valid then batchCancel(action, state); return false end
    return true
end

local function batchBulk(item, player, itemType)
    local ok, valid = pcall(function()
        local weight = item:getWeight()
        return item:getFullType() == itemType and type(itemType) == "string" and itemType ~= ""
            and instanceof(item, "DrainableComboItem") == false
            and item:isFavorite() == false and item:isUnwanted(player) == false
            and Numbers.isFinite(weight) and weight >= 0 and round(weight, 3) <= 0.1
    end)
    return ok and valid == true
end

local function batchMemberValid(action, state, member, bulk)
    local ok, valid = pcall(function()
        local item = member.item
        if not Inventory.containsDirect(state.source, item) or member.eligible(item) ~= true
                or state.source:isRemoveItemAllowed(item) ~= true
                or state.destination:isItemAllowed(item) ~= true
                or state.destination:hasRoomFor(state.player, item) ~= true
                or bulk and not batchBulk(item, state.player, state.itemType) then return false end
        action.item, action.dontAdd = item, false
        return ISInventoryTransferAction.isValid(action) == true and not action.dontAdd
    end)
    return ok and valid == true
end

local function batchCount(item)
    local ok, count = pcall(function() return item:getCount() end)
    if ok and Numbers.isFinite(count) and count >= 0 and count % 1 == 0 then return count end
    return "unknown"
end

local function guardedBatchClass()
    if batchClass then return batchClass end
    local native = ISInventoryTransferAction
    if type(native) ~= "table" or type(native.derive) ~= "function" then return nil end
    local derived = native:derive("ModelusGuardedInventoryBatch")
    function derived:canMergeAction() return false end
    function derived:setOnComplete() return false end
    function derived:isValid() return true end
    function derived:start()
        local state = self[batchKey]
        if not batchCommon(self, state) then return end
        for _, member in ipairs(state.members) do
            if batchMemberValid(self, state, member, #state.members > 1) then
                self.item = member.item
                return native.start(self)
            end
        end
        self.item = state.members[1].item
        batchCancel(self, state)
    end
    function derived:update()
        local state = self[batchKey]
        if not batchCommon(self, state) then return end
        if state.byItem[self.item] and Inventory.containsDirect(state.source, self.item) then
            return native.update(self)
        end
    end
    function derived:playTransferCompleteSound(item)
        local state = self[batchKey]
        if state and state.soundItem == item then return native.playTransferCompleteSound(self, item) end
    end
    function derived:perform()
        local state = self[batchKey]
        batchCommon(self, state)
        self.onCompleteFunc, self.onCompleteArgs = nil, nil
        self.character, self.srcContainer, self.destContainer = state.player, state.source, state.destination
        self.item = state.members[1].item
        self.dontAdd = false
        self.queueList = {}
        if not state.cancelled then
            local items = {}
            for _, member in ipairs(state.members) do items[#items + 1] = member.item end
            self.queueList[1] = { items = items, time = state.seedTime, type = state.itemType }
        end
        state.performing = true
        local ok, result = pcall(native.perform, self)
        state.performing, state.soundItem = false, nil
        self.onCompleteFunc, self.onCompleteArgs = nil, nil
        if not ok then error(result, 0) end
        return result
    end
    function derived:transferItem(item)
        local state = self[batchKey]
        local member = state.byItem[item]
        state.soundItem = nil
        if not state.performing or item ~= self.item or not member or member.attempted
                or not batchCommon(self, state)
                or not batchMemberValid(self, state, member, #state.members > 1)
                or not batchCommon(self, state) then
            if self.onCompleteFunc then batchCancel(self, state) end
            if state.cancelled then self.onCompleteFunc, self.onCompleteArgs = nil, nil end
            return
        end
        member.attempted, state.soundItem = true, item
        local result = native.transferItem(self, item)
        member.moved = Inventory.containsDirect(state.destination, item) == true
        if self.onCompleteFunc then
            batchCancel(self, state)
            self.onCompleteFunc, self.onCompleteArgs = nil, nil
        end
        return result
    end
    batchClass = derived
    return derived
end

function Transfers.newGuardedBatch(player, anchor, nextCandidate, mayContinue)
    local ok, action, accepted = pcall(function()
        local derived = guardedBatchClass()
        if not derived or type(anchor) ~= "table" or type(anchor.eligible) ~= "function"
                or type(nextCandidate) ~= "function" or type(mayContinue) ~= "function"
                or not Inventory.isLocalSinglePlayer(player) then return nil end
        local item, source, destination = anchor.item, anchor.source, anchor.destination
        local route = derived:new(player, item, source, destination)
        local itemType = item:getFullType()
        local seed = route.queueList
        if type(seed) ~= "table" or #seed ~= 1 or type(seed[1]) ~= "table"
                or type(seed[1].items) ~= "table" or #seed[1].items ~= 1
                or seed[1].items[1] ~= item or seed[1].type ~= itemType
                or type(itemType) ~= "string" or itemType == ""
                or not Numbers.isFinite(seed[1].time) or seed[1].time ~= route.maxTime then return nil end
        local state = { player = player, source = source, destination = destination, mayContinue = mayContinue,
            seedTime = seed[1].time, itemType = itemType, members = {}, byItem = {} }
        route[batchKey] = state
        if not batchCommon(route, state) then return nil end
        local first = { item = item, eligible = anchor.eligible, count = batchCount(item) }
        if not batchMemberValid(route, state, first, false) then return nil end
        state.members[1], state.byItem[item] = first, first
        local records = { anchor }
        if batchBulk(item, player, itemType) then
            while #state.members < 20 do
                local record = nextCandidate()
                if record == nil then break end
                if type(record) == "table" and record.item and not state.byItem[record.item]
                        and record.source == source and record.destination == destination
                        and type(record.eligible) == "function" and batchBulk(record.item, player, itemType) then
                    local member = { item = record.item, eligible = record.eligible }
                    if batchMemberValid(route, state, member, true) then
                        member.count = batchCount(record.item)
                        state.members[#state.members + 1] = member
                        state.byItem[record.item] = member
                        records[#records + 1] = record
                        seed[1].items[#seed[1].items + 1] = record.item
                    end
                end
            end
        end
        route.item, route.dontAdd = item, false
        return route, records
    end)
    if ok then return action, accepted end
end

function Transfers.batchItems(action)
    local state = type(action) == "table" and action[batchKey]
    if not state then return nil end
    local items = {}
    for _, member in ipairs(state.members) do items[#items + 1] = member.item end
    return items
end

function Transfers.batchAttempted(action, item)
    local state = type(action) == "table" and action[batchKey]
    local member = state and state.byItem[item]
    return member ~= nil and member.attempted == true
end

function Transfers.batchMoved(action, item)
    local state = type(action) == "table" and action[batchKey]
    local member = state and state.byItem[item]
    return member ~= nil and member.moved == true
end

function Transfers.batchSummary(action)
    local state = type(action) == "table" and action[batchKey]
    if not state then return nil end
    local result = { itemType = state.itemType, objects = #state.members, attempted = 0, moved = 0,
        units = 0, movedUnits = 0 }
    for _, member in ipairs(state.members) do
        if member.attempted then result.attempted = result.attempted + 1 end
        if result.units ~= "unknown" then
            if member.count == "unknown" then result.units = "unknown" else result.units = result.units + member.count end
        end
        if member.moved then
            result.moved = result.moved + 1
            if result.movedUnits ~= "unknown" then
                if member.count == "unknown" then result.movedUnits = "unknown"
                else result.movedUnits = result.movedUnits + member.count end
            end
        end
    end
    return result
end

function Transfers.runEquippedAction(player, origin, stillEligible, continuation)
    if type(stillEligible) ~= "function" or type(continuation) ~= "function"
            or type(origin) ~= "table" then return false end
    local root = Inventory.root(player)
    local function playerReady()
        return Inventory.isLocalSinglePlayer(player) and Inventory.root(player) == root and root ~= nil
            and player:isDead() == false and player:isAsleep() == false
    end
    local function eligible()
        return playerReady() and Inventory.hasEquippedActionOrigin(player, origin) and stillEligible() == true
    end
    local ok, allowed = pcall(eligible)
    if not ok or allowed ~= true then return false end
    local action = Transfers.newGuardedSingle(player, origin.item, origin.source, root, eligible)
    if not action or type(action.setOnComplete) ~= "function"
            or type(action.beginAddingActions) ~= "function" or type(action.endAddingActions) ~= "function" then
        return false
    end
    local called = false
    action:setOnComplete(function()
        if called then return end
        called = true
        local valid, result = pcall(function()
            return action.modelusSkipped ~= true and playerReady()
                and Inventory.containsDirect(root, origin.item) and stillEligible() == true
        end)
        if not valid or result ~= true then return end
        action:beginAddingActions()
        local success, failure = pcall(continuation)
        action:endAddingActions()
        if not success then error(failure) end
    end)
    local submitted, queue = Transfers.enqueue(action, eligible)
    return submitted == true and queue ~= nil and queue ~= false
end

return Transfers
