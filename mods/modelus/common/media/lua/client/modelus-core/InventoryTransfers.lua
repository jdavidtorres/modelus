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
