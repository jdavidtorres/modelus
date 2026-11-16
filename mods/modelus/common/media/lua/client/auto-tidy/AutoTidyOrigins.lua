ModelusAutoTidyOrigins = ModelusAutoTidyOrigins or {}

local Origins = ModelusAutoTidyOrigins
local Numbers = require "modelus-core/Numbers"
local Lists = require "modelus-core/Lists"
local traceOk, Trace = pcall(require, "auto-tidy/AutoTidyDiagnostics")
local methods = { "emit", "id", "item", "action", "begin", "associate", "finish" }
if traceOk and type(Trace) == "table" then
    for _, name in ipairs(methods) do if type(Trace[name]) ~= "function" then traceOk = false; break end end
end
if not traceOk then
    Trace = { emit=function() end, id=function() return "unknown" end,
        item=function() return "unknown" end, action=function() return "unknown" end,
        begin=function() return "unknown" end, associate=function() end, finish=function() end }
end

local function safeCall(object, method, ...)
    local exists, callback = pcall(function() return object and object[method] end)
    if not exists then
        Trace.emit("api.error", { target=object, method=method, error="lookup" })
        return nil
    end
    if type(callback) ~= "function" then
        Trace.emit("api.unavailable", { target=object, method=method })
        return nil
    end
    local ok, value = pcall(callback, object, ...)
    if ok then return value end
    Trace.emit("api.error", { target=object, method=method, error=value })
end

local function listContains(list, value)
    if not list then return false end
    if type(list.contains) == "function" then
        local ok, result = pcall(list.contains, list, value)
        if ok then return result == true end
    end
    if type(list.size) == "function" and type(list.get) == "function" then
        return Lists.contains(list, value)
    elseif type(list) == "table" then
        return Lists.containsArray(list, value)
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
            if not Numbers.isFinite(value) then return nil end
        end
        record.square, record.x, record.y, record.z = square, x, y, z
        record.rotationX, record.rotationY, record.rotationZ = rx, ry, rz
    end
    return record
end

local function accessibleContainer(player, destination, item)
    local seen, current = {}, destination
    while current do
        if seen[current] then return false, "container-cycle" end
        seen[current] = true
        local parent = safeCall(current, "getParent")
        if parent == player then
            if current == safeCall(player, "getInventory") then return true end
            return false, "root-container-mismatch"
        end
        local containingItem = safeCall(current, "getContainingItem")
        if not containingItem then
            if listContains(ISInventoryPaneContextMenu.getContainers(player), current) then return true end
            return false, "container-not-accessible"
        end
        if containingItem == item then return false, "inaccessible-containing-item" end
        if safeCall(containingItem, "getInventory") ~= current then return false, "container-replaced" end
        local parentContainer = safeCall(containingItem, "getContainer")
        if not parentContainer then return false, "parent-container-missing" end
        if safeCall(parentContainer, "contains", containingItem) ~= true then return false, "parent-item-missing" end
        current = parentContainer
    end
    return false, "container-chain-ended"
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
    local function reject(reason)
        Trace.emit("origin.reject", { record=record, item=item, reason=reason })
        return false
    end
    if not player or not record or not item or item ~= record.item then return reject("wrong-item-reference") end
    if record.itemId ~= nil and safeCall(item, "getID") ~= record.itemId then return reject("wrong-item-id") end
    local current = safeCall(item, "getContainer")
    if current == record.container then
        if record.square then
            local worldItem = safeCall(item, "getWorldItem")
            local cell = safeCall(player, "getCell")
            if not worldItem then return reject("world-item-unavailable") end
            if safeCall(worldItem, "getSquare") ~= record.square then return reject("world-square-replaced") end
            if not cell then return reject("cell-unavailable") end
            if safeCall(cell, "getGridSquare", record.square:getX(), record.square:getY(), record.square:getZ()) ~= record.square then
                return reject("world-square-missing")
            end
            if not nearSquare(player, record.square) then return reject("world-square-inaccessible") end
        end
        local contained = safeCall(current, "contains", item) == true
        if not contained then
            Trace.emit("origin.reject", { record=record, item=item, reason="not-in-origin-container" })
        end
        return contained, "already-returned"
    end
    local inventory = safeCall(player, "getInventory")
    if current ~= inventory then return reject("not-in-root-inventory") end
    if safeCall(inventory, "contains", item) ~= true then return reject("not-in-root-inventory") end
    local destination = record.container
    if not destination then return reject("origin-unavailable") end
    if record.square then
        local cell = safeCall(player, "getCell")
        if not cell then return reject("cell-unavailable") end
        if safeCall(cell, "getGridSquare", record.square:getX(), record.square:getY(), record.square:getZ()) ~= record.square then
            return reject("world-square-missing")
        end
        if not nearSquare(player, record.square) then return reject("world-square-inaccessible") end
        if safeCall(inventory, "isRemoveItemAllowed", item) ~= true then return reject("removal-permission") end
        if safeCall(destination, "isItemAllowed", item) ~= true then return reject("item-acceptance") end
        if safeCall(destination, "hasRoomFor", player, item) == false then return reject("capacity") end
        if safeCall(destination, "isItemAllowed", item) == false then return reject("item-acceptance") end
        return true
    end
    if safeCall(destination, "isExistYet") ~= true then return reject("origin-does-not-exist") end
    local accessible, inaccessibleReason = accessibleContainer(player, destination, item)
    if not accessible then return reject(inaccessibleReason or "origin-inaccessible") end
    if safeCall(destination, "hasRoomFor", player, item) ~= true then return reject("capacity") end
    if safeCall(destination, "isItemAllowed", item) ~= true then return reject("item-acceptance") end
    if safeCall(current, "isRemoveItemAllowed", item) ~= true then return reject("removal-permission") end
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
