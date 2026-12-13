local Inventory = require "modelus-core/Inventory"
local Lists = require "modelus-core/Lists"
local Varargs = require "modelus-core/Varargs"
local Diagnostics = require "modelus-core/Diagnostics"
local Replacement = {}
local installed = false
local requestMarker = "modelusVehiclePartReplacement"

local function read(object, method, ...)
    local args = { ... }
    local ok, value = pcall(function() return object[method](object, unpack(args)) end)
    if ok then return value end
end

local function playerReady(player, root)
    return Inventory.isLocalSinglePlayer(player) and root ~= nil and Inventory.root(player) == root
        and read(player, "isDead") == false and read(player, "isAsleep") == false
        and read(player, "getVehicle") == nil and read(player, "isDraggingCorpse") == false
        and ISVehicleMechanics ~= nil and ISVehicleMechanics.cheat ~= true
        and read(player, "isMechanicsCheat") == false
end

local function vehiclePresent(vehicle)
    local square = read(vehicle, "getSquare")
    local objects = square and read(square, "getMovingObjects")
    for _, object in ipairs(Lists.values(objects)) do if object == vehicle then return true end end
    return false
end

local function typeList(part)
    return Lists.values(read(part, "getItemType"))
end

local function itemBuckets(player, part)
    if not VehicleUtils or type(VehicleUtils.getItems) ~= "function" then return {} end
    local ok, buckets = pcall(VehicleUtils.getItems, player:getPlayerNum())
    if not ok or type(buckets) ~= "table" then return {} end
    local candidates, seen = {}, {}
    for _, itemType in ipairs(typeList(part)) do
        for _, item in ipairs(buckets[itemType] or {}) do
            if item and item ~= read(part, "getInventoryItem") and not seen[item]
                    and (read(item, "getCondition") or 0) > 0 then
                seen[item] = true
                candidates[#candidates + 1] = item
            end
        end
    end
    return candidates
end

local function spareAvailable(player, part, spare)
    for _, item in ipairs(itemBuckets(player, part)) do
        if item == spare then return true end
    end
    return false
end

local function partValid(player, vehicle, part, oldItem)
    local ok, result = pcall(function()
        if not playerReady(player, Inventory.root(player)) or not vehiclePresent(vehicle)
                or part:getVehicle() ~= vehicle or vehicle:getPartById(part:getId()) ~= part
                or part:getInventoryItem() ~= oldItem or not oldItem
                or not part:getTable("install") or not part:getTable("uninstall")
                or not vehicle:canUninstallPart(player, part) then return false end
        local install = part:getTable("install")
        if install.test ~= "Vehicles.InstallTest.Default" then return false end
        local required = install.requireInstalled
        if required then
            for requirement in tostring(required):gmatch("[^;]+") do
                if requirement == part:getId() then return false end
            end
        end
        local facade = setmetatable({}, { __index = function(_, key)
            if key == "getInventoryItem" then return function() return nil end end
            if key == "getTable" or key == "getItemType" or key == "getVehicle"
                    or key == "getScriptPart" then return function(_, ...) return part[key](part, ...) end end
        end })
        return Vehicles and Vehicles.InstallTest and type(Vehicles.InstallTest.Default) == "function"
            and Vehicles.InstallTest.Default(vehicle, facade, player) == true
    end)
    return ok and result == true
end

function Replacement.getCandidates(player, vehicle, part)
    local ok, list = pcall(function()
        local root = Inventory.root(player)
        local old = part and part:getInventoryItem()
        if not playerReady(player, root) or not partValid(player, vehicle, part, old) then return {} end
        return itemBuckets(player, part)
    end)
    return ok and list or {}
end

local function queueFor(player)
    local queues = ISTimedActionQueue and ISTimedActionQueue.queues
    local ok, entry = pcall(function() return queues and queues[player] end)
    if not ok or not entry then return nil end
    local valid, queue = pcall(function() return entry.queue end)
    return valid and queue or nil
end

local function queueAvailable()
    return ISTimedActionQueue ~= nil and type(ISTimedActionQueue.add) == "function"
        and type(ISTimedActionQueue.hasAction) == "function"
        and type(ISTimedActionQueue.queues) == "table"
end

local function reserved(player, vehicle, part, spare, ignoredRequest)
    local queue = queueFor(player)
    if not queue then
        local queues = ISTimedActionQueue and ISTimedActionQueue.queues
        local ok, entry = pcall(function() return queues and queues[player] end)
        return not ok or entry ~= nil
    end
    for _, action in ipairs(queue) do
        local request = action[requestMarker]
        if request and request ~= ignoredRequest and ((request.vehicle == vehicle and request.part == part)
                or request.spare == spare) then return true end
    end
    return false
end

local function contains(items, expected)
    for _, item in ipairs(items) do if item == expected then return true end end
    return false
end

local function queueDelta(queue, before)
    local added = {}
    for _, action in ipairs(queue) do
        if not before[action] then added[#added + 1] = action end
    end
    return added
end

local function removeStaged(player, actions)
    local queueObject = ISTimedActionQueue.queues[player]
    if not queueObject or type(queueObject.removeFromQueue) ~= "function" then return false end
    for _, action in ipairs(actions) do
        pcall(queueObject.removeFromQueue, queueObject, action)
    end
    return true
end

local function phaseValid(request)
    return playerReady(request.player, request.root) and request.vehicle:getPartById(request.slot) == request.part
        and vehiclePresent(request.vehicle)
end

local function phaseNew(player, request, phase)
    local action = ISBaseTimedAction:new(player)
    action.character, action.maxTime = player, 1
    action.modelusVehiclePartReplacement = request
    action.phase = phase
    function action:isValid() return true end
    function action:perform()
        local queue = queueFor(player)
        if not queue or queue[1] ~= self or not phaseValid(request) then
            return ISBaseTimedAction.perform(self)
        end
        local function stage(handler, stagedCallback, ...)
            local args = { ... }
            local before = {}
            for _, queued in ipairs(queue) do before[queued] = true end
            self:beginAddingActions()
            local ok, err = pcall(function()
                handler(unpack(args))
                local added = queueDelta(queue, before)
                if stagedCallback and stagedCallback(added) ~= true then
                    error("native mechanics sequence was not recognized")
                end
            end)
            local added = queueDelta(queue, before)
            self:endAddingActions()
            if not ok then
                removeStaged(player, added)
                Diagnostics.debug("VehiclePartReplacement", err)
                return false, {}
            end
            return true, added
        end
        if phase == "remove" then
            local candidates = Replacement.getCandidates(player, request.vehicle, request.part)
            if not contains(candidates, request.spare)
                    or reserved(player, request.vehicle, request.part, request.spare, request) then
                return ISBaseTimedAction.perform(self)
            end
            request.removeAction = nil
            stage(ISVehiclePartMenu.onUninstallPart, function(added)
                local found = 0
                for _, item in ipairs(added) do
                    if item.Type == "ISUninstallVehiclePart" and item.character == player
                            and item.vehicle == request.vehicle and item.part == request.part then
                        found = found + 1
                        request.removeAction = item
                    end
                end
                if found ~= 1 or type(request.removeAction.complete) ~= "function" then return false end
                request.removeAction[requestMarker] = request
                local original = request.removeAction.complete
                request.removeAction.complete = function(native)
                    if not phaseValid(request) or request.part:getInventoryItem() ~= request.oldItem
                            or not partValid(player, request.vehicle, request.part, request.oldItem)
                            or not spareAvailable(player, request.part, request.spare) then return true end
                    local result = original(native)
                    request.removed = result == true and request.part:getInventoryItem() == nil
                    return result
                end
                local gate = phaseNew(player, request, "install")
                gate[requestMarker] = request
                ISTimedActionQueue.add(gate)
                return true
            end, player, request.part)
        elseif phase == "install" and request.removed and request.part:getInventoryItem() == nil
                and spareAvailable(player, request.part, request.spare)
                and request.vehicle:canInstallPart(player, request.part) then
            stage(ISVehiclePartMenu.onInstallPart, function(added)
                local found = 0
                for _, item in ipairs(added) do
                    if item.Type == "ISInstallVehiclePart" and item.character == player
                            and item.vehicle == request.vehicle and item.part == request.part and item.item == request.spare then
                        found = found + 1
                        if type(item.complete) ~= "function" then return false end
                        local original = item.complete
                        item[requestMarker] = request
                        item.complete = function(native)
                            if not phaseValid(request) or request.part:getInventoryItem() ~= nil
                                    or not request.vehicle:canInstallPart(player, request.part)
                                    or not spareAvailable(player, request.part, request.spare)
                                    or not Inventory.containsDirect(request.root, request.spare) then
                                request.spare:setJobDelta(0)
                                return true
                            end
                            return original(native)
                        end
                    end
                end
                return found == 1
            end, player, request.part, request.spare)
        end
        ISBaseTimedAction.perform(self)
    end
    return action
end

function Replacement.canEnqueue(player, vehicle, part, old, spare)
    if not queueAvailable() then return false end
    local root = Inventory.root(player)
    return partValid(player, vehicle, part, old)
        and contains(Replacement.getCandidates(player, vehicle, part), spare)
        and not reserved(player, vehicle, part, spare) and root ~= nil
end

function Replacement.enqueue(player, vehicle, part, old, spare)
    if not Replacement.canEnqueue(player, vehicle, part, old, spare) then return false end
    local request = { player=player, root=Inventory.root(player), vehicle=vehicle, part=part,
        slot=part:getId(), oldItem=old, spare=spare }
    local action = phaseNew(player, request, "remove")
    ISTimedActionQueue.add(action)
    return queueFor(player) ~= nil and ISTimedActionQueue.hasAction(action)
end

function Replacement.installMenu()
    if installed then return true end
    if not ISVehicleMechanics or type(ISVehicleMechanics.doPartContextMenu) ~= "function"
            or not ISVehiclePartMenu or type(ISVehiclePartMenu.onUninstallPart) ~= "function"
            or not ISContextMenu or type(ISContextMenu.get) ~= "function" then return false end
    local original = ISVehicleMechanics.doPartContextMenu
    ISVehicleMechanics.doPartContextMenu = function(self, part, ...)
        local results = Varargs.pack(original(self, part, ...))
        local player = self.chr
        local menu = self.context
        local ok = pcall(function()
            if not menu or menu ~= getPlayerContextMenu(0) or getSpecificPlayer(0) ~= player
                    or UIManager.getSpeedControls():getCurrentGameSpeed() == 0
                    or player:getVehicle() ~= nil then return end
            local vehicle = part:getVehicle()
            local old = part:getInventoryItem()
            local option
            for _, candidate in ipairs(menu.options or {}) do
                if candidate.onSelect == ISVehiclePartMenu.onUninstallPart and candidate.target == player
                        and candidate.param1 == part and not candidate.notAvailable then option = candidate end
            end
            if not option then return end
            local candidates = {}
            for _, item in ipairs(Replacement.getCandidates(player, vehicle, part)) do
                if Replacement.canEnqueue(player, vehicle, part, old, item) then candidates[#candidates + 1] = item end
            end
            if #candidates == 1 then
                local item = candidates[1]
                menu:addOption(getText("ContextMenu_ModelusReplaceVehiclePartWith", item:getDisplayName()),
                    nil, function() Replacement.enqueue(player, vehicle, part, old, item) end).itemForTexture = item
            elseif #candidates > 1 then
                local parent = menu:addOption(getText("ContextMenu_ModelusReplaceVehiclePart"), nil, nil)
                local submenu = ISContextMenu:getNew(menu)
                menu:addSubMenu(parent, submenu)
                for _, item in ipairs(candidates) do
                    submenu:addOption(item:getDisplayName() .. " (" .. item:getCondition() .. "%)", nil,
                        function() Replacement.enqueue(player, vehicle, part, old, item) end).itemForTexture = item
                end
            end
        end)
        if not ok then Diagnostics.debug("VehiclePartReplacement", "menu adapter rejected unavailable native state") end
        return Varargs.unpack(results)
    end
    installed = true
    return true
end

return Replacement
