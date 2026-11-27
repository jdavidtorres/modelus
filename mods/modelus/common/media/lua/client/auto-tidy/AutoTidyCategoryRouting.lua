local Inventory = require "modelus-core/Inventory"
local Categories = require "modelus-core/InventoryCategories"
local Selection = require "modelus-core/ItemSelection"
local Transfers = require "modelus-core/InventoryTransfers"
local Tables = require "modelus-core/Tables"
local Routing = {}
local states = {}
local DATA_KEY = "modelusAutoTidyCategories"

local function rules(bag)
    local data, readable = Inventory.readItemData(bag, DATA_KEY)
    if Inventory.isKeyRing(bag) then
        if not readable or (data ~= nil and type(data) ~= "table") then return nil end
        if data then
            for key, value in pairs(data) do
                if type(key) ~= "string" or not string.match(key, "%S")
                        or (value ~= true and not (key == "Security" and value == false)) then return nil end
            end
        end
    end
    return type(data) == "table" and data or {}
end

local function selected(bag)
    local data = rules(bag)
    if not data then return nil end
    local result = {}
    for key, value in pairs(data) do if value == true then result[key] = true end end
    if Inventory.isKeyRing(bag) and data.Security == nil then result.Security = true end
    return result
end

local function candidateTier(bag, key, item)
    local data = rules(bag)
    if not data then return nil end
    if Inventory.isKeyRing(bag) and key == "Security" then
        if not Inventory.isLooseKey(item) or data.Security == false then return nil end
        return data.Security == true and 1 or 2
    end
    if data[key] == true then return 1 end
end

local function state(player)
    if not states[player] then states[player] = { count=0, failed={} } end
    return states[player]
end

function Routing.canInstall()
    local ok = pcall(function()
        require "ISUI/ISInventoryPane"
        require "TimedActions/ISInventoryTransferAction"
    end)
    if not ok then return false end
    return type(ISInventoryPane) == "table" and type(ISInventoryPane.getActualItems) == "function"
        and type(ISContextMenu) == "table" and type(ISContextMenu.getNew) == "function"
        and type(ISInventoryTransferAction) == "table" and type(ISInventoryTransferAction.derive) == "function"
        and type(ISTimedActionQueue) == "table" and type(ISTimedActionQueue.add) == "function"
        and type(ISTimedActionQueue.queues) == "table" and type(getScriptManager) == "function"
end

function Routing.categorySelected(bag, key)
    local data = selected(bag)
    return data ~= nil and data[key] == true
end

function Routing.toggleCategory(player, bag, key)
    if not Inventory.isLocalSinglePlayer(player) or not Inventory.routingContainer(player, bag) then return false end
    local old = rules(bag)
    if not old then return false end
    local effective = selected(bag)
    local found = false
    for _, entry in ipairs(Categories.list(Inventory.root(player), effective)) do
        if entry.key == key then found = true; break end
    end
    if not found then return false end
    local normalized = {}
    for oldKey, value in pairs(old) do
        if type(oldKey) == "string" and string.match(oldKey, "%S")
                and (value == true or (Inventory.isKeyRing(bag) and oldKey == "Security" and value == false)) then
            normalized[oldKey] = value
        end
    end
    if Inventory.isKeyRing(bag) and key == "Security" then
        normalized[key] = not effective[key]
    else
        normalized[key] = normalized[key] ~= true and true or nil
    end
    if not Inventory.writeItemData(bag, DATA_KEY, Tables.hasEntries(normalized) and normalized or nil) then return false end
    state(player).failed = {}
    return true
end

function Routing.addContextMenu(player, context, items)
    if not Inventory.isLocalSinglePlayer(player) then return false end
    local bag = Selection.getSingleContextItem(items)
    if not bag or not Inventory.routingContainer(player, bag) then return false end
    local effective = selected(bag)
    if not effective then return false end
    local entries = Categories.list(Inventory.root(player), effective)
    return Categories.addCheckedSubmenu(context, "ContextMenu_ModelusAutoTidyCategories", entries, effective,
        function(key) Routing.toggleCategory(player, bag, key) end)
end

function Routing.reset(player)
    if player then states[player] = nil else states = {}; Categories.clearCache() end
end

local function allowed(fn, player)
    local ok, result = pcall(fn, player)
    return ok and result == true
end

local function earlier(a, b)
    if a.tier ~= b.tier then return a.tier < b.tier end
    if a.free ~= b.free then return a.free > b.free end
    if a.itemId ~= b.itemId then
        if a.itemId == nil then return false end
        if b.itemId == nil then return true end
        return a.itemId < b.itemId
    end
    return a.order < b.order
end

local function same(a, b)
    return a and a.bag == b.bag and a.destination == b.destination and a.key == b.key
        and a.free == b.free and a.actual == b.actual and a.unequipped == b.unequipped and a.tier == b.tier
end

local function settle(player, current)
    local pending = current.pending
    if not pending then return true end
    if Transfers.isPending(player, pending.action) ~= false then return false end
    current.pending = nil
    if Inventory.containsDirect(pending.destination, pending.item) then
        current.failed[pending.item] = nil
    elseif Inventory.containsDirect(pending.source, pending.item) then
        current.failed[pending.item] = pending.fingerprint
    else
        current.failed[pending.item] = nil
    end
    return true
end

function Routing.update(player, enabledCheck, contextClear)
    if not Inventory.isLocalSinglePlayer(player) then return end
    local current = state(player)
    if not settle(player, current) then current.count = 0; return end
    if not Inventory.canAutoMove(player) or not allowed(enabledCheck, player)
            or not Transfers.isIdle(player) or not allowed(contextClear, player) then
        current.count = 0
        return
    end
    current.count = current.count + 1
    if current.count < 30 then return end
    current.count = 0
    local root = Inventory.root(player)
    local destinations = Inventory.routingContainers(player)
    local assigned = {}
    for _, destination in ipairs(destinations) do
        local effective = selected(destination.item)
        if effective and Tables.hasEntries(effective) then assigned[#assigned + 1] = destination end
    end
    for item, failure in pairs(current.failed) do
        if not Inventory.containsDirect(root, item) or Inventory.routingContainer(player, failure.bag) ~= failure.destination
                or candidateTier(failure.bag, failure.key, item) ~= failure.tier then current.failed[item] = nil end
    end
    if #assigned == 0 then return end
    for _, item in ipairs(Inventory.directItems(root)) do
        local actual, unequipped = Inventory.actualWeight(item), Inventory.unequippedWeight(item)
        local key = Categories.key(item)
        if actual and unequipped and key and not Inventory.isProtectedRoutingItem(player, item) then
            local candidates = {}
            for _, destination in ipairs(assigned) do
                local tier = candidateTier(destination.item, key, item)
                if tier then
                    local free = Transfers.room(player, root, destination.container, item)
                    if free then
                        local candidate = { bag=destination.item, destination=destination.container,
                            itemId=destination.itemId, order=destination.order, free=free, key=key,
                            actual=actual, unequipped=unequipped, tier=tier }
                        local index = #candidates + 1
                        while index > 1 and earlier(candidate, candidates[index - 1]) do
                            candidates[index] = candidates[index - 1]; index = index - 1
                        end
                        candidates[index] = candidate
                    end
                end
            end
            for _, candidate in ipairs(candidates) do
                if not same(current.failed[item], candidate) then
                    local function eligible()
                        return states[player] == current and Inventory.canAutoMove(player)
                            and allowed(enabledCheck, player) and allowed(contextClear, player)
                            and Inventory.root(player) == root and Inventory.containsDirect(root, item)
                            and not Inventory.isProtectedRoutingItem(player, item)
                            and Categories.key(item) == key and candidateTier(candidate.bag, key, item) == candidate.tier
                            and Inventory.routingContainer(player, candidate.bag) == candidate.destination
                            and Transfers.room(player, root, candidate.destination, item) ~= nil
                    end
                    local action = Transfers.newGuardedSingle(player, item, root, candidate.destination, eligible)
                    if action then
                        local pending = { action=action, item=item, source=root,
                            destination=candidate.destination, fingerprint=candidate }
                        current.pending = pending
                        local attempted = Transfers.enqueue(action, function()
                            return states[player] == current and current.pending == pending
                                and Inventory.canAutoMove(player) and allowed(enabledCheck, player)
                                and Transfers.isIdle(player) and allowed(contextClear, player)
                        end)
                        if not attempted then current.pending = nil end
                        return
                    end
                end
            end
        end
    end
end

return Routing
