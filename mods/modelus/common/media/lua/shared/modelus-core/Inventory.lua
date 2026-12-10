local Inventory = {}
local Lists = require "modelus-core/Lists"
local Numbers = require "modelus-core/Numbers"

local function call(object, method, ...)
    if not object then return false, nil end
    local ok, result = pcall(function(...) return object[method](object, ...) end, ...)
    return ok, result
end

function Inventory.root(player)
    local ok, root = call(player, "getInventory")
    if ok then return root end
end

function Inventory.directItems(container)
    local ok, items = call(container, "getItems")
    if not ok or not items then return {} end
    local read, result = pcall(Lists.values, items)
    if read then return result end
    return {}
end

function Inventory.containsDirect(container, item)
    local ok, owner = call(item, "getContainer")
    if not ok or owner ~= container or not container then return false end
    local read, items = call(container, "getItems")
    if not read or not items then return false end
    local valid, found = pcall(Lists.contains, items, item)
    return valid and found == true
end

function Inventory.wornEntries(player)
    local ok, entries, worn = pcall(function()
        local collection = player:getWornItems()
        if not collection or type(collection.size) ~= "function"
                or type(collection.getItemByIndex) ~= "function"
                or type(collection.getLocation) ~= "function" then
            error("missing worn capability")
        end
        local size = collection:size()
        if not Numbers.isNonNegativeInteger(size) then error("invalid worn size") end
        local result, seen = {}, {}
        for index = 0, size - 1 do
            local item = collection:getItemByIndex(index)
            if not item or seen[item] then error("invalid worn item") end
            local location = collection:getLocation(item)
            if not location then error("invalid worn location") end
            seen[item] = true
            result[#result + 1] = {item = item, location = location}
        end
        return result, collection
    end)
    if ok then return entries, worn end
end

function Inventory.directListingContains(container, item)
    local read, items = call(container, "getItems")
    if not read or not items then return nil end
    local valid, found = pcall(Lists.contains, items, item)
    if not valid then return nil end
    return found == true
end

function Inventory.equippedContainer(player, item)
    local root = Inventory.root(player)
    if not root or not Inventory.containsDirect(root, item) then return nil end
    local valid, isContainer = pcall(instanceof, item, "InventoryContainer")
    local equippedOk, equipped = call(player, "isEquipped", item)
    if not valid or not isContainer or not equippedOk or equipped ~= true then return nil end
    local innerOk, inner = call(item, "getInventory")
    if not innerOk or not inner or inner == root then return nil end
    local ownerOk, owner = call(inner, "getContainingItem")
    if ownerOk and owner == item then return inner end
end

function Inventory.equippedContainers(player)
    local result = {}
    for order, item in ipairs(Inventory.directItems(Inventory.root(player))) do
        local container = Inventory.equippedContainer(player, item)
        if container then
            local ok, id = call(item, "getID")
            if not ok or not Numbers.isFinite(id) then id = nil end
            result[#result + 1] = { item=item, container=container, itemId=id, order=order }
        end
    end
    return result
end

function Inventory.carriedItemOrigins(player)
    local ordered, byItem = {}, {}
    local root = Inventory.root(player)
    if not root then return ordered, byItem end
    local seenContainers = { [root] = true }
    local queue = {}
    local function scan(container, depth, descend)
        for _, item in ipairs(Inventory.directItems(container)) do
            local ok, owner = call(item, "getContainer")
            if ok and owner == container and not byItem[item] then
                local record = { item = item, container = container, depth = depth }
                ordered[#ordered + 1] = record
                byItem[item] = record
                if descend then
                    local valid, isContainer = pcall(instanceof, item, "InventoryContainer")
                    if valid and isContainer then
                        local innerOk, inner = call(item, "getInventory")
                        if innerOk and inner and not seenContainers[inner] then
                            local ownerOk, containing = call(inner, "getContainingItem")
                            if ownerOk and containing == item then
                                seenContainers[inner] = true
                                queue[#queue + 1] = { container = inner, depth = depth + 1 }
                            end
                        end
                    end
                end
            end
        end
    end
    scan(root, 0, false)
    for _, entry in ipairs(Inventory.equippedContainers(player)) do
        if not seenContainers[entry.container] then
            seenContainers[entry.container] = true
            queue[#queue + 1] = { container = entry.container, depth = 1 }
        end
    end
    local index = 1
    while index <= #queue do
        local entry = queue[index]
        scan(entry.container, entry.depth, true)
        index = index + 1
    end
    return ordered, byItem
end

function Inventory.equippedActionItems(player)
    local result, seen = {}, {}
    for _, entry in ipairs(Inventory.equippedContainers(player)) do
        for _, item in ipairs(Inventory.directItems(entry.container)) do
            local ok, owner = call(item, "getContainer")
            if item and ok and owner == entry.container and not seen[item] then
                seen[item] = true
                result[#result + 1] = {item=item, source=entry.container, bag=entry.item}
            end
        end
    end
    return result
end

function Inventory.hasEquippedActionOrigin(player, origin)
    if type(origin) ~= "table" or not origin.item or not origin.bag or not origin.source then return false end
    return Inventory.equippedContainer(player, origin.bag) == origin.source
        and Inventory.containsDirect(origin.source, origin.item) == true
end

function Inventory.isKeyRing(item)
    local ok, result = pcall(function()
        return instanceof(item, "InventoryContainer") == true and item:isKeyRing() == true
    end)
    return ok and result == true
end

function Inventory.isLooseKey(item)
    local ok, result = pcall(function()
        if not ItemType or not ItemType.KEY or not ItemTag or not ItemTag.LOCK then return false end
        return item:isItemType(ItemType.KEY) == true and item:getCategory() == "Key"
            and item:hasTag(ItemTag.LOCK) == false
    end)
    return ok and result == true
end

function Inventory.routingContainer(player, item)
    local equipped = Inventory.equippedContainer(player, item)
    if equipped then return equipped end
    local root = Inventory.root(player)
    if not root or not Inventory.containsDirect(root, item) or not Inventory.isKeyRing(item) then return nil end
    local ok, inner = call(item, "getInventory")
    if not ok or not inner or inner == root then return nil end
    local valid, owner = call(inner, "getContainingItem")
    if valid and owner == item then return inner end
end

function Inventory.routingContainers(player)
    local result = {}
    for order, item in ipairs(Inventory.directItems(Inventory.root(player))) do
        local container = Inventory.routingContainer(player, item)
        if container then
            local ok, id = call(item, "getID")
            if not ok or not Numbers.isFinite(id) then id = nil end
            result[#result + 1] = { item=item, container=container, itemId=id, order=order }
        end
    end
    return result
end

function Inventory.isProtectedRoutingItem(player, item)
    local ok, container = pcall(instanceof, item, "InventoryContainer")
    if not ok or container then return true end
    local read, value = call(player, "isEquipped", item)
    if not read or value ~= false then return true end
    read, value = call(item, "getAttachedSlot")
    if not read or not Numbers.isFinite(value) or value >= 0 then return true end
    for _, method in ipairs({"isFavorite", "isHumanCorpse", "getIsCraftingConsumed"}) do
        read, value = call(item, method)
        if not read or value ~= false then return true end
    end
    return false
end

local function weight(item, method)
    local ok, value = call(item, method)
    if ok and Numbers.isFinite(value) then return value end
end

function Inventory.actualWeight(item) return weight(item, "getActualWeight") end
function Inventory.unequippedWeight(item) return weight(item, "getUnequippedWeight") end

function Inventory.isLocalSinglePlayer(player)
    local ok, result = pcall(function()
        return player ~= nil and isClient() == false and isServer() == false
            and getSpecificPlayer(0) == player and player:getPlayerNum() == 0
    end)
    return ok and result == true
end

function Inventory.canAutoMove(player)
    if not Inventory.isLocalSinglePlayer(player) then return false end
    local ok, result = pcall(function()
        return player:isDead() == false and player:isAsleep() == false
            and player:isGhostMode() == false and player:isPlayerMoving() == false
            and player:isDraggingCorpse() == false and player:getVehicle() == nil
    end)
    return ok and result == true
end

function Inventory.readItemData(item, key)
    local ok, result, readable = pcall(function()
        local present = item:hasModData()
        if present == false then return nil, true end
        if present ~= true then return nil, false end
        local data = item:getModData()
        if not data then return nil, false end
        return data[key], true
    end)
    if ok then return result, readable end
    return nil, false
end

function Inventory.writeItemData(item, key, value)
    local ok = pcall(function() item:getModData()[key] = value end)
    return ok
end

function Inventory.walkGuarded(container, onItem)
    local function visit(current, depth)
        if not current then return end
        local items
        local ok = pcall(function() items = current:getItems() end)
        if not ok or not items then return end
        local count = 0
        pcall(function() count = items:size() end)
        for index = 0, count - 1 do
            local item
            pcall(function() item = items:get(index) end)
            if item then
                onItem(item, depth)
                local isContainer = false
                pcall(function() isContainer = item:IsInventoryContainer() end)
                if isContainer then
                    local nested
                    pcall(function() nested = item:getInventory() end)
                    if nested then visit(nested, depth + 1) end
                end
            end
        end
    end
    visit(container, 0)
end

function Inventory.walkDistinct(container, onItem, order)
    if order ~= "pre" and order ~= "post" then error("invalid inventory walk order", 2) end
    local visitedContainers, visitedItems = {}, {}
    local function visit(current, depth)
        if not current or visitedContainers[current] then return end
        visitedContainers[current] = true
        local items = current:getItems()
        for index = 0, items:size() - 1 do
            local item = items:get(index)
            if item and not visitedItems[item] then
                visitedItems[item] = true
                if order == "pre" then onItem(item, depth) end
                if instanceof(item, "InventoryContainer") then
                    visit(item:getInventory(), depth + 1)
                end
                if order == "post" then onItem(item, depth) end
            end
        end
    end
    visit(container, 0)
end

return Inventory
