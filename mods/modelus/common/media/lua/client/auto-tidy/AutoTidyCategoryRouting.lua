local Inventory = require "modelus-core/Inventory"
local Categories = require "modelus-core/InventoryCategories"
local Selection = require "modelus-core/ItemSelection"
local Transfers = require "modelus-core/InventoryTransfers"
local Tables = require "modelus-core/Tables"
local RestWork = require "modelus-core/RestWork"
local traceOk, Trace = pcall(require, "auto-tidy/AutoTidyDiagnostics")
local Routing = {}
local states = {}
local DATA_KEY = "modelusAutoTidyCategories"
local ALL_CATEGORIES = {}
local ALL_DATA_KEY = "modelusAutoTidyAllCategories"

local function state(player)
    if not states[player] then states[player] = { count=0, failed={} } end
    return states[player]
end

local function allEnabled(bag)
    if Inventory.isKeyRing(bag) then return false end
    local data, readable = Inventory.readItemData(bag, ALL_DATA_KEY)
    return readable and data == true
end

local function toggleAll(player, bag)
    if not Inventory.isLocalSinglePlayer(player) or not Inventory.routingContainer(player, bag)
            or Inventory.isKeyRing(bag) then return false end
    local _, readable = Inventory.readItemData(bag, ALL_DATA_KEY)
    if not readable then return false end
    local value
    if allEnabled(bag) then value = nil else value = true end
    if not Inventory.writeItemData(bag, ALL_DATA_KEY, value) then return false end
    state(player).failed = {}
    return true
end

Routing.toggleAll = toggleAll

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
    if allEnabled(bag) and type(key) == "string" and string.match(key, "%S") then return 1 end
    if data[key] == true then return 1 end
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
        and type(ISInventoryTransferAction.new) == "function" and type(ISInventoryTransferAction.perform) == "function"
        and type(ISInventoryTransferAction.transferItem) == "function" and type(Transfers.newGuardedBatch) == "function"
        and type(ISTimedActionQueue) == "table" and type(ISTimedActionQueue.add) == "function"
        and type(ISTimedActionQueue.queues) == "table" and type(getScriptManager) == "function"
end

function Routing.categorySelected(bag, key)
    if allEnabled(bag) and type(key) == "string" and string.match(key, "%S") then return true end
    local data = selected(bag)
    return data ~= nil and data[key] == true
end

function Routing.toggleCategory(player, bag, key)
    if not Inventory.isLocalSinglePlayer(player) or not Inventory.routingContainer(player, bag) then return false end
    if allEnabled(bag) then return false end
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
    if Inventory.isKeyRing(bag) then
        return Categories.addCheckedSubmenu(context, "ContextMenu_ModelusAutoTidyCategories", entries, effective,
            function(key) Routing.toggleCategory(player, bag, key) end)
    end
    local allActive = allEnabled(bag)
    local menuEntries = {{ key=ALL_CATEGORIES, labelKey="ContextMenu_ModelusAutoTidyCategoriesAll",
        label=nil, disabled=false }}
    for _, entry in ipairs(entries) do
        menuEntries[#menuEntries + 1] = { key=entry.key, label=entry.label,
            disabled=allActive and true or nil }
    end
    local menuSelected = {}
    if allActive then
        for _, entry in ipairs(entries) do menuSelected[entry.key] = true end
    else
        for key, value in pairs(effective) do menuSelected[key] = value end
    end
    menuSelected[ALL_CATEGORIES] = allActive
    return Categories.addCheckedSubmenu(context, "ContextMenu_ModelusAutoTidyCategories", menuEntries, menuSelected,
        function(key)
            if key == ALL_CATEGORIES then toggleAll(player, bag)
            elseif not allActive then Routing.toggleCategory(player, bag, key) end
        end)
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
    local present = Transfers.isPending(player, pending.action)
    if present == true then pending.accepted = true end
    if present ~= false then return false end
    current.pending = nil
    for _, record in ipairs(pending.records) do
        local item = record.item
        if Inventory.containsDirect(pending.destination, item) or not Inventory.containsDirect(pending.source, item) then
            current.failed[item] = nil
        elseif Transfers.batchAttempted(pending.action, item) then
            current.failed[item] = record.fingerprint
        else
            current.failed[item] = nil
        end
    end
    local summary = Transfers.batchSummary(pending.action)
    if summary and traceOk and Trace and type(Trace.emit) == "function" then
        summary.actions = pending.accepted and 1 or (summary.attempted > 0 and 1 or 0)
        pcall(Trace.emit, "routing.batch", summary)
    end
    return true
end

local function candidatesFor(player, current, root, assigned, item)
    local actual, unequipped = Inventory.actualWeight(item), Inventory.unequippedWeight(item)
    local key = Categories.key(item)
    local candidates = {}
    if not actual or not unequipped or not key or Inventory.isProtectedRoutingItem(player, item) then return candidates end
    for _, destination in ipairs(assigned) do
        local tier = candidateTier(destination.item, key, item)
        local free = tier and Transfers.room(player, root, destination.container, item)
        if free then
            local candidate = { bag=destination.item, destination=destination.container,
                itemId=destination.itemId, order=destination.order, free=free, key=key,
                actual=actual, unequipped=unequipped, tier=tier }
            if not same(current.failed[item], candidate) then
                local index = #candidates + 1
                while index > 1 and earlier(candidate, candidates[index - 1]) do
                    candidates[index] = candidates[index - 1]; index = index - 1
                end
                candidates[index] = candidate
            end
        end
    end
    return candidates
end

function Routing.update(player, enabledCheck, contextClear)
    if not Inventory.isLocalSinglePlayer(player) then return end
    local current = state(player)
    if not settle(player, current) then current.count = 0; return end
    if not RestWork.canStart(player) or not allowed(enabledCheck, player)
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
        if allEnabled(destination.item) or (effective and Tables.hasEntries(effective)) then
            assigned[#assigned + 1] = destination
        end
    end
    for item, failure in pairs(current.failed) do
        if not Inventory.containsDirect(root, item) or Inventory.routingContainer(player, failure.bag) ~= failure.destination
                or candidateTier(failure.bag, failure.key, item) ~= failure.tier then current.failed[item] = nil end
    end
    if #assigned == 0 then return end
    local items = Inventory.directItems(root)
    local function mayContinue()
        return states[player] == current and RestWork.isSeated(player)
            and allowed(enabledCheck, player) and allowed(contextClear, player) and Inventory.root(player) == root
    end
    local function record(item, candidate)
        return { item=item, source=root, destination=candidate.destination, fingerprint=candidate,
            eligible=function(value)
                return value == item and Inventory.containsDirect(root, item)
                    and not Inventory.isProtectedRoutingItem(player, item)
                    and Categories.key(item) == candidate.key
                    and candidateTier(candidate.bag, candidate.key, item) == candidate.tier
                    and Inventory.routingContainer(player, candidate.bag) == candidate.destination
                    and Transfers.room(player, root, candidate.destination, item) ~= nil
            end }
    end
    for index, item in ipairs(items) do
        for _, candidate in ipairs(candidatesFor(player, current, root, assigned, item)) do
            local followerIndex = index
            local function nextCandidate()
                while followerIndex < #items do
                    followerIndex = followerIndex + 1
                    local follower = items[followerIndex]
                    local winner = candidatesFor(player, current, root, assigned, follower)[1]
                    if winner and winner.destination == candidate.destination then return record(follower, winner) end
                end
            end
            local action, records = Transfers.newGuardedBatch(player, record(item, candidate), nextCandidate, mayContinue)
            if action then
                local pending = { action=action, records=records, source=root, destination=candidate.destination }
                current.pending = pending
                local attempted, result = Transfers.enqueue(action, function()
                    return current.pending == pending and mayContinue() and RestWork.canStart(player)
                end)
                if not attempted then
                    current.pending = nil
                else
                    local present = Transfers.isPending(player, action)
                    pending.accepted = (result ~= nil and result ~= false) or present == true
                    if not pending.accepted and present == false then settle(player, current) end
                end
                return
            end
        end
    end
end

return Routing
