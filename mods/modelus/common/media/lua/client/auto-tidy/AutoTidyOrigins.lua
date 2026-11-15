ModelusAutoTidyOrigins = ModelusAutoTidyOrigins or {}

local Origins = ModelusAutoTidyOrigins

local function safeCall(object, method, ...)
    if not object or type(object[method]) ~= "function" then return nil end
    local ok, value = pcall(object[method], object, ...)
    if ok then return value end
end

local function listContains(list, value)
    if not list then return false end
    if type(list.contains) == "function" then
        local ok, result = pcall(list.contains, list, value)
        if ok then return result == true end
    end
    if type(list.size) == "function" and type(list.get) == "function" then
        for index = 0, list:size() - 1 do
            if list:get(index) == value then return true end
        end
    elseif type(list) == "table" then
        for _, candidate in ipairs(list) do
            if candidate == value then return true end
        end
    end
    return false
end

function Origins.snapshotEquipment(player)
    if not player then return nil end
    local snapshot = {
        primary = safeCall(player, "getPrimaryHandItem"),
        secondary = safeCall(player, "getSecondaryHandItem"),
        worn = {},
    }
    local worn = safeCall(player, "getWornItems")
    if not worn or type(worn.size) ~= "function" or type(worn.getItemByIndex) ~= "function"
            or type(worn.getLocation) ~= "function" then return nil end
    for index = 0, worn:size() - 1 do
        local item = worn:getItemByIndex(index)
        if item then
            local location = worn:getLocation(item)
            if location ~= nil then snapshot.worn[location] = item end
        end
    end
    return snapshot
end

function Origins.captureOrigin(player, item, source)
    if not player or not item or not source then return nil end
    local record = { item = item, itemId = safeCall(item, "getID"), container = source }
    local worldItem = safeCall(item, "getWorldItem")
    if worldItem then
        local square = safeCall(worldItem, "getSquare")
        if not square then return nil end
        local x, y, z = safeCall(worldItem, "getOffX"), safeCall(worldItem, "getOffY"), safeCall(worldItem, "getOffZ")
        local rx, ry, rz = safeCall(item, "getWorldXRotation"), safeCall(item, "getWorldYRotation"), safeCall(item, "getWorldZRotation")
        local values = { x, y, z, rx, ry, rz }
        for _, value in ipairs(values) do
            if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return nil end
        end
        record.square, record.x, record.y, record.z = square, x, y, z
        record.rotationX, record.rotationY, record.rotationZ = rx, ry, rz
    end
    return record
end

local function accessibleContainer(player, destination, item)
    local seen, current = {}, destination
    while current do
        if seen[current] then return false end
        seen[current] = true
        local parent = safeCall(current, "getParent")
        if parent == player then return current == safeCall(player, "getInventory") end
        local containingItem = safeCall(current, "getContainingItem")
        if not containingItem then return listContains(ISInventoryPaneContextMenu.getContainers(player), current) end
        if containingItem == item or safeCall(containingItem, "getInventory") ~= current then return false end
        local parentContainer = safeCall(containingItem, "getContainer")
        if not parentContainer or safeCall(parentContainer, "contains", containingItem) ~= true then return false end
        current = parentContainer
    end
    return false
end

local function nearSquare(player, square)
    local current = safeCall(player, "getSquare")
    if not current or not square then return false end
    local x, y, z = safeCall(current, "getX"), safeCall(current, "getY"), safeCall(current, "getZ")
    local ox, oy, oz = safeCall(square, "getX"), safeCall(square, "getY"), safeCall(square, "getZ")
    return type(x) == "number" and type(y) == "number" and type(z) == "number"
        and type(ox) == "number" and type(oy) == "number" and type(oz) == "number"
        and z == oz and math.max(math.abs(x - ox), math.abs(y - oy)) <= 1
end

function Origins.canReturn(player, record, item)
    if not player or not record or not item or item ~= record.item then return false end
    if record.itemId ~= nil and safeCall(item, "getID") ~= record.itemId then return false end
    local current = safeCall(item, "getContainer")
    if current == record.container then
        if record.square then
            local worldItem = safeCall(item, "getWorldItem")
            local cell = safeCall(player, "getCell")
            if not worldItem or safeCall(worldItem, "getSquare") ~= record.square or not cell
                    or safeCall(cell, "getGridSquare", record.square:getX(), record.square:getY(), record.square:getZ()) ~= record.square
                    or not nearSquare(player, record.square) then return false end
        end
        return safeCall(current, "contains", item) == true, "already-returned"
    end
    local inventory = safeCall(player, "getInventory")
    if current ~= inventory or safeCall(inventory, "contains", item) ~= true then return false end
    local destination = record.container
    if not destination then return false end
    if record.square then
        local cell = safeCall(player, "getCell")
        if not cell or safeCall(cell, "getGridSquare", record.square:getX(), record.square:getY(), record.square:getZ()) ~= record.square
                or not nearSquare(player, record.square) then return false end
        if safeCall(inventory, "isRemoveItemAllowed", item) ~= true
                or safeCall(destination, "isItemAllowed", item) ~= true then return false end
        if safeCall(destination, "hasRoomFor", player, item) == false
                or safeCall(destination, "isItemAllowed", item) == false then return false end
        return true
    end
    if safeCall(destination, "isExistYet") ~= true then return false end
    if not accessibleContainer(player, destination, item) then return false end
    if safeCall(destination, "hasRoomFor", player, item) ~= true
            or safeCall(destination, "isItemAllowed", item) ~= true
            or safeCall(current, "isRemoveItemAllowed", item) ~= true then return false end
    return true
end

function Origins.restoreGeometry(item, record)
    if not item or not record or not record.square then return false end
    local worldItem = safeCall(item, "getWorldItem")
    if not worldItem or safeCall(worldItem, "getSquare") ~= record.square then return false end
    if type(worldItem.setOffset) ~= "function" or type(item.setWorldXRotation) ~= "function"
            or type(item.setWorldYRotation) ~= "function" or type(item.setWorldZRotation) ~= "function"
            or type(worldItem.setExtendedPlacement) ~= "function" then return false end
    local ok = pcall(function()
        worldItem:setOffset(record.x, record.y, record.z)
        item:setWorldXRotation(record.rotationX)
        item:setWorldYRotation(record.rotationY)
        item:setWorldZRotation(record.rotationZ)
        worldItem:setExtendedPlacement(true)
    end)
    return ok
end

return Origins
