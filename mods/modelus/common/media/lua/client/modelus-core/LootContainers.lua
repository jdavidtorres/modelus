local Tables = require "modelus-core/Tables"
local LootContainers = {}

local function integer(value)
    return type(value) == "number" and value >= 0 and value % 1 == 0
end

local function resolve(container, namespace)
    if not container or type(namespace) ~= "string" or namespace == "" then return nil end
    local ok, owner, key = pcall(function()
        local part, parent = container:getVehiclePart(), container:getParent()
        if not part and not parent then return nil end
        if container:getContainingItem() ~= nil or container:getType() == "floor" then return nil end
        if part then
            local id = part:getId()
            if id ~= "TruckBed" and id ~= "TruckBedOpen" then return nil end
            local vehicle = part:getVehicle()
            if not vehicle or vehicle ~= parent or part:getItemContainer() ~= container
                    or not vehicle:getSquare() then return nil end
            local index, count = part:getIndex(), vehicle:getPartCount()
            if not integer(index) or not integer(count) or index >= count
                    or vehicle:getPartByIndex(index) ~= part then return nil end
            return part, namespace .. ":part"
        end
        if not parent or not instanceof(parent, "IsoObject") or instanceof(parent, "BaseVehicle")
                or instanceof(parent, "IsoDeadBody") or instanceof(parent, "IsoWorldInventoryObject")
                or instanceof(parent, "IsoGameCharacter") then return nil end
        if not parent:getSquare() or not integer(parent:getObjectIndex()) then return nil end
        local slot, count, kind = parent:getContainerIndex(container), parent:getContainerCount(), container:getType()
        if not integer(slot) or not integer(count) or slot >= count
                or parent:getContainerByIndex(slot) ~= container
                or type(kind) ~= "string" or kind == "" then return nil end
        return parent, namespace .. ":object:" .. tostring(slot) .. ":" .. kind
    end)
    if ok then return owner, key end
    return nil
end

function LootContainers.readDisabled(container, namespace)
    local owner, key = resolve(container, namespace)
    if not owner then return false, false end
    local ok, disabled = pcall(function()
        if type(owner.getModData) ~= "function" then error("missing mod data") end
        if type(owner.hasModData) == "function" and owner:hasModData() == false then return false end
        local data = owner:getModData()
        if not data then error("missing mod data") end
        return data[key] == true
    end)
    if not ok then return true, false end
    return disabled, true
end

function LootContainers.writeDisabled(container, namespace, disabled)
    if type(disabled) ~= "boolean" then return false end
    local owner, key = resolve(container, namespace)
    if not owner then return false end
    local ok = pcall(function()
        local data = owner:getModData()
        if not data then error("missing mod data") end
        if disabled then data[key] = true else data[key] = nil end
    end)
    return ok
end

function LootContainers.getDisplayedRoot(playerNum)
    local ok, root = pcall(function()
        if playerNum ~= 0 or isClient() or isServer() then return nil end
        local player = getSpecificPlayer(playerNum)
        if not player then return nil end
        local page = getPlayerLoot(playerNum)
        if not page or not page.controlsUI then return nil end
        local container = page.controlsUI:getDisplayedContainer()
        if not container or not resolve(container, "Modelus.AutoLoot.DisabledV1")
                or container:isLockedToCharacter(player) ~= false then return nil end
        return container
    end)
    if ok then return root end
    return nil
end

function LootContainers.itemsMatchRoot(container, items)
    local ok, matches = pcall(function()
        if not container or type(items) ~= "table" or #items == 0 then return false end
        local count = 0
        local function check(item)
            if not instanceof(item, "InventoryItem") or item:getContainer() ~= container then return false end
            count = count + 1
            return true
        end
        for _, row in ipairs(items) do
            if instanceof(row, "InventoryItem") then
                if not check(row) then return false end
            else
                if not row or type(row.items) ~= "table" or #row.items == 0 then return false end
                for _, item in ipairs(row.items) do
                    if not check(item) then return false end
                end
            end
        end
        return count > 0
    end)
    return ok and matches == true
end

local function binding(root, namespace, player)
    local ok, owner, key = pcall(function()
        if not player or root:isLockedToCharacter(player) ~= false then return nil end
        local owner, key = resolve(root, namespace)
        if not owner or not select(2, LootContainers.readDisabled(root, namespace)) then return nil end
        local part = root:getVehiclePart()
        if part and part:getVehicle():canAccessContainer(part:getIndex(), player) ~= true then return nil end
        return owner, key
    end)
    if ok then return owner, key end
end

local function localPlayer()
    if isClient() or isServer() then return nil end
    return getSpecificPlayer(0)
end

local function hasButton(page, button)
    for _, entry in ipairs(page.backpacks or {}) do
        if entry == button then return true end
    end
    return false
end

local function iconCurrent(page, button, player, root, owner, key, namespace)
    local ok, valid = pcall(function()
        if localPlayer() ~= player or page ~= getPlayerLoot(0) or page.player ~= 0
                or page.onCharacter ~= false or button.parent ~= page.containerButtonPanel
                or button.parent.parent ~= page or not hasButton(page, button)
                or button.inventory ~= root then return false end
        local currentOwner, currentKey = binding(root, namespace, player)
        return currentOwner == owner and currentKey == key
    end)
    return ok and valid == true
end

local iconInstalled
function LootContainers.installIconContext(namespace, appendOption)
    if iconInstalled then return true end
    if not ISInventoryPage or type(ISInventoryPage.onBackpackRightMouseDown) ~= "function"
            or not ISContextMenu or type(ISContextMenu.get) ~= "function"
            or type(getPlayerContextMenu) ~= "function" then return false end
    local original = ISInventoryPage.onBackpackRightMouseDown
    local function pack(...) return { n = select("#", ...), ... } end
    ISInventoryPage.onBackpackRightMouseDown = function(button, ...)
        local captured
        pcall(function()
            local page, player, root = button.parent.parent, localPlayer(), button.inventory
            local owner, key = binding(root, namespace, player)
            if owner and iconCurrent(page, button, player, root, owner, key, namespace) then
                captured = { page = page, player = player, root = root, owner = owner, key = key }
            end
        end)
        local result = pack(original(button, ...))
        pcall(function()
            if not captured then return end
            local page, player, root, owner, key = captured.page, captured.player, captured.root, captured.owner, captured.key
            if not iconCurrent(page, button, player, root, owner, key, namespace) then return end
            local context = getPlayerContextMenu(0)
            if not context then return end
            if context.numOptions <= 1 then
                context = ISContextMenu.get(0, getMouseX(), getMouseY())
            end
            local function current()
                return iconCurrent(page, button, player, root, owner, key, namespace)
            end
            if appendOption(0, context, root, current, nil) then context:setVisible(true) end
        end)
        return unpack(result, 1, result.n)
    end
    iconInstalled = true
    return true
end

local worldScope, worldManager
function LootContainers.installWorldContext()
    if worldManager then return true end
    pcall(require, "Context/ISContextManager")
    local ok, manager = pcall(function() return ISContextManager.getInstance() end)
    if not ok or not manager or type(manager.createWorldMenu) ~= "function" then return false end
    local original = manager.createWorldMenu
    local function pack(...) return { n = select("#", ...), ... } end
    manager.createWorldMenu = function(playerNum, object, objects, x, y, test)
        local previous = worldScope
        worldScope = { playerNum = playerNum, object = object, objects = objects, test = test }
        local result = pack(pcall(original, playerNum, object, objects, x, y, test))
        worldScope = previous
        if not result[1] then error(result[2], 0) end
        return unpack(result, 2, result.n)
    end
    worldManager = manager
    return true
end

local function worldAccess(player, object, square)
    if localPlayer() ~= player or not player or player:isDead() ~= false
            or player:getVehicle() ~= nil or object:getSquare() ~= square then return false end
    local index = object:getObjectIndex()
    if not integer(index) or square:getObjects():get(index) ~= object or square:isSeen(0) ~= true then return false end
    local current = player:getCurrentSquare()
    if not current or current:getZ() ~= square:getZ()
            or math.abs(current:getX() - square:getX()) > 1
            or math.abs(current:getY() - square:getY()) > 1 then return false end
    if current ~= square and current:canReachTo(square) ~= true then return false end
    return SafeHouse.isSafehouseAllowInteract(square, player) == true
end

local function slotTitle(root)
    local custom = root:getCustomName()
    if type(custom) == "string" and custom ~= "" then return custom end
    local kind, display = root:getType(), root:getDisplayType()
    local title = type(kind) == "string" and getTextOrNull("IGUI_ContainerTitle_" .. kind) or nil
    if (type(title) ~= "string" or title == "") and type(display) == "string" then
        title = getTextOrNull("IGUI_ContainerTitle_" .. display)
    end
    if type(title) == "string" and title ~= "" then return title end
    if type(kind) == "string" and kind ~= "" then return kind end
end

local function worldSlots(object, namespace, player)
    local slots, counts = {}, {}
    local count = object:getContainerCount()
    if not integer(count) then return slots end
    for slot = 0, count - 1 do
        local root = object:getContainerByIndex(slot)
        local owner, key = resolve(root, namespace)
        if owner == object then
            local title = count > 1 and slotTitle(root) or nil
            if count == 1 or title then
                local editableOwner, editableKey = binding(root, namespace, player)
                if editableOwner == owner and editableKey == key then
                    slots[#slots + 1] = { root = root, owner = owner, key = key, slot = slot, title = title }
                end
                if title then counts[title] = (counts[title] or 0) + 1 end
            end
        end
    end
    local unique = {}
    for _, entry in ipairs(slots) do
        if not entry.title or counts[entry.title] == 1 then unique[#unique + 1] = entry end
    end
    return unique
end

function LootContainers.appendWorldOptions(playerNum, context, objects, test, namespace, appendOption)
    pcall(function()
        local scope = worldScope
        if not scope or scope.appended or scope.playerNum ~= 0 or playerNum ~= 0 or scope.test or test
                or scope.objects ~= objects or type(objects) ~= "table" or not scope.object then return end
        local found = false
        for _, object in ipairs(objects) do if object == scope.object then found = true; break end end
        if not found then return end
        local player, object = localPlayer(), scope.object
        local square = object:getSquare()
        if not square or not worldAccess(player, object, square) then return end
        scope.appended = true
        for _, entry in ipairs(worldSlots(object, namespace, player)) do
            local function current()
                local ok, valid = pcall(function()
                    if not worldAccess(player, object, square) then return false end
                    for _, now in ipairs(worldSlots(object, namespace, player)) do
                        if now.root == entry.root and now.owner == entry.owner and now.key == entry.key
                                and now.slot == entry.slot and now.title == entry.title then return true end
                    end
                    return false
                end)
                return ok and valid == true
            end
            appendOption(playerNum, context, entry.root, current, entry.title)
        end
    end)
end

local paneScope, buildScope, occupiedInstalled
local function paneCurrent(pane, player, root, owner, key, namespace)
    local ok, valid = pcall(function()
        local page = getPlayerLoot(0)
        if localPlayer() ~= player or not page or page.inventoryPane ~= pane or pane.player ~= 0
                or pane.inventory ~= root or LootContainers.getDisplayedRoot(0) ~= root then return false end
        local actualOwner, actualKey = binding(root, namespace, player)
        return actualOwner == owner and actualKey == key
    end)
    return ok and valid == true
end

function LootContainers.recordOccupiedPreFill(playerNum, context, items)
    if buildScope and buildScope.playerNum == playerNum and buildScope.items == items then
        buildScope.context = context
    end
end

function LootContainers.installOccupiedWhitespaceContext(namespace, appendOption)
    if occupiedInstalled then return true end
    if not ISInventoryPane or type(ISInventoryPane.onRightMouseUp) ~= "function"
            or not ISInventoryPaneContextMenu or type(ISInventoryPaneContextMenu.createMenu) ~= "function" then return false end
    local originalPane, originalMenu = ISInventoryPane.onRightMouseUp, ISInventoryPaneContextMenu.createMenu
    local function pack(...) return { n = select("#", ...), ... } end
    ISInventoryPane.onRightMouseUp = function(pane, ...)
        local previous = paneScope
        paneScope = false
        pcall(function()
            local player = localPlayer()
            local root = pane.inventory
            local owner, key = binding(root, namespace, player)
            if owner and type(pane.items) == "table" and #pane.items > 0
                    and not pane.items[pane.mouseOverOption or 0]
                    and paneCurrent(pane, player, root, owner, key, namespace) then
                paneScope = { pane = pane, player = player, root = root, owner = owner, key = key }
            end
        end)
        local result = pack(pcall(originalPane, pane, ...))
        paneScope = previous
        if not result[1] then error(result[2], 0) end
        return unpack(result, 2, result.n)
    end
    ISInventoryPaneContextMenu.createMenu = function(playerNum, isInInventory, items, x, y, origin)
        local scope, previous = paneScope, buildScope
        paneScope = false
        buildScope = false
        if scope and playerNum == 0 and isInInventory == false
                and type(items) == "table" and not Tables.hasEntries(items) then
            buildScope = { playerNum = playerNum, items = items }
        end
        local active = buildScope
        local result = pack(pcall(originalMenu, playerNum, isInInventory, items, x, y, origin))
        paneScope = scope
        buildScope = previous
        if not result[1] then error(result[2], 0) end
        if result[2] == nil and active and active.context then
            local function current()
                return paneCurrent(scope.pane, scope.player, scope.root, scope.owner, scope.key, namespace)
            end
            if current() and appendOption(playerNum, active.context, scope.root, current, nil) then
                active.context:setVisible(true)
                return active.context
            end
        end
        return unpack(result, 2, result.n)
    end
    occupiedInstalled = true
    return true
end

return LootContainers
