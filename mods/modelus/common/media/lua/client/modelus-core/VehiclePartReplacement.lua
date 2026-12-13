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

local function contains(items, expected)
    for _, item in ipairs(items) do if item == expected then return true end end
    return false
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

local function callDefault(kind, vehicle, part, player)
    local suite = Vehicles and Vehicles[kind]
    local method = suite and suite.Default
    if type(method) ~= "function" then return false end
    local ok, result = pcall(method, vehicle, part, player)
    return ok and result == true
end

local vacant = {}

local function projectedVehicle(vehicle, overrides)
    return setmetatable({}, { __index = function(_, key)
        if key == "getPartById" then
            return function(_, id)
                local part = vehicle:getPartById(id)
                if not part then return nil end
                if not overrides[part] then return part end
                return setmetatable({}, { __index = function(_, method)
                    if method == "getInventoryItem" then
                        return function()
                            local value = overrides[part]
                            if value == vacant then return nil end
                            return value
                        end
                    end
                    if method == "getId" then return function() return part:getId() end end
                    if method == "getTable" or method == "getItemType" or method == "getVehicle"
                            or method == "getScriptPart" or method == "getContainerContentAmount"
                            or method == "getItemContainer" or method == "getContainerSeatNumber" then
                        return function(_, ...)
                            return part[method](part, ...)
                        end
                    end
                end })
            end
        end
        if key == "isSeatOccupied" then
            return function(_, seat) return vehicle:isSeatOccupied(seat) end
        end
    end })
end

local function projectedDefault(kind, vehicle, part, player, overrides)
    local facadeVehicle = projectedVehicle(vehicle, overrides)
    local facadePart = facadeVehicle:getPartById(part:getId())
    return callDefault(kind, facadeVehicle, facadePart, player)
end

local function fullType(item)
    return read(item, "getFullType")
end

local function hasType(part, item)
    local itemType = fullType(item)
    if not itemType then return false end
    for _, value in ipairs(typeList(part)) do if value == itemType then return true end end
    return false
end

local function describeIndirect(player, vehicle, part, old, spare)
    local ok, request = pcall(function()
        if not playerReady(player, Inventory.root(player)) or not vehiclePresent(vehicle)
                or not part or part:getVehicle() ~= vehicle or vehicle:getPartById(part:getId()) ~= part
                or part:getInventoryItem() ~= old or not old
                or vehicle:canUninstallPart(player, part) then return nil end
        local slot = part:getId()
        local prefix, corner
        if type(slot) == "string" then prefix, corner = slot:match("^(Brake)(FrontLeft)$") end
        if not prefix then
            if type(slot) == "string" then prefix, corner = slot:match("^(Brake)(FrontRight)$") end
        end
        if not prefix then
            if type(slot) == "string" then prefix, corner = slot:match("^(Brake)(RearLeft)$") end
        end
        if not prefix then
            if type(slot) == "string" then prefix, corner = slot:match("^(Brake)(RearRight)$") end
        end
        if not prefix then
            if type(slot) == "string" then prefix, corner = slot:match("^(Suspension)(FrontLeft)$") end
        end
        if not prefix then
            if type(slot) == "string" then prefix, corner = slot:match("^(Suspension)(FrontRight)$") end
        end
        if not prefix then
            if type(slot) == "string" then prefix, corner = slot:match("^(Suspension)(RearLeft)$") end
        end
        if not prefix then
            if type(slot) == "string" then prefix, corner = slot:match("^(Suspension)(RearRight)$") end
        end
        if not prefix then return nil end
        local tireId = "Tire" .. corner
        local tire = vehicle:getPartById(tireId)
        local tireItem = tire and tire:getInventoryItem()
        local targetInstall, targetUninstall = part:getTable("install"), part:getTable("uninstall")
        if not targetInstall or not targetUninstall
                or targetInstall.test ~= "Vehicles.InstallTest.Default"
                or targetUninstall.test ~= "Vehicles.UninstallTest.Default"
                or targetUninstall.requireUninstalled ~= tireId
                or type(targetUninstall.requireUninstalled) ~= "string" then return nil end
        if not tire or not tireItem or tire == part or tire:getVehicle() ~= vehicle
                or tire:getTable("install").test ~= "Vehicles.InstallTest.Default"
                or tire:getTable("uninstall").test ~= "Vehicles.UninstallTest.Default"
                or tire:getTable("install").complete ~= "Vehicles.InstallComplete.Tire"
                or tire:getTable("uninstall").complete ~= "Vehicles.UninstallComplete.Tire"
                or tire:getTable("uninstall").requireUninstalled
                or not hasType(tire, tireItem) or (read(tireItem, "getCondition") or 0) <= 0
                or not vehicle:canUninstallPart(player, tire) then return nil end
        local required = tire:getTable("install").requireInstalled
        local companion
        if required == "Brake" .. corner .. ";Suspension" .. corner
                or required == "Suspension" .. corner .. ";Brake" .. corner then
            companion = vehicle:getPartById((prefix == "Brake" and "Suspension" or "Brake") .. corner)
            if not companion or companion == tire or companion == part or companion:getVehicle() ~= vehicle
                    or vehicle:getPartById(companion:getId()) ~= companion
                    or not companion:getInventoryItem() then return nil end
        elseif required == "Suspension" .. corner and prefix == "Suspension"
                and vehicle:getPartById("Brake" .. corner) == nil then
            companion = false
        else
            return nil
        end
        if not spare or spare == old or spare == tireItem or spare == (companion and companion ~= false
                and companion:getInventoryItem()) or not contains(itemBuckets(player, part), spare) then return nil end
        local root = Inventory.root(player)
        if not root or type(root.hasRoomFor) ~= "function" then return nil end
        local roomOk, room = pcall(root.hasRoomFor, root, player, tireItem)
        if not roomOk or room ~= true then return nil end
        local targetInstall = part:getTable("install")
        if not targetInstall or targetInstall.test ~= "Vehicles.InstallTest.Default"
                or part:getTable("uninstall").test ~= "Vehicles.UninstallTest.Default" then return nil end
        local emptyTire = { [tire] = vacant }
        if not projectedDefault("UninstallTest", vehicle, part, player, emptyTire) then return nil end
        local bothEmpty = { [tire] = vacant, [part] = vacant }
        if not projectedDefault("InstallTest", vehicle, part, player, bothEmpty) then return nil end
        local tireWithTarget = { [tire] = vacant, [part] = spare }
        if not projectedDefault("InstallTest", vehicle, tire, player, tireWithTarget) then return nil end
        return { player=player, root=root, vehicle=vehicle, part=part, slot=slot, oldItem=old, indirect=true,
            tire=tire, tireSlot=tireId, tireItem=tireItem, spare=spare, companion=companion,
            companionItem=companion and companion ~= false and companion:getInventoryItem() or false }
    end)
    return ok and request or nil
end

function Replacement.getCandidates(player, vehicle, part)
    local ok, list = pcall(function()
        local root = Inventory.root(player)
        local old = part and part:getInventoryItem()
        if not playerReady(player, root) then return {} end
        local candidates = itemBuckets(player, part)
        if partValid(player, vehicle, part, old) then return candidates end
        local eligible = {}
        for _, item in ipairs(candidates) do
            if describeIndirect(player, vehicle, part, old, item) then eligible[#eligible + 1] = item end
        end
        return eligible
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
        and ISBaseTimedAction ~= nil and type(ISBaseTimedAction.new) == "function"
        and ISVehiclePartMenu ~= nil and type(ISVehiclePartMenu.onInstallPart) == "function"
        and type(ISVehiclePartMenu.onUninstallPart) == "function"
end

local function reserved(player, proposed, ignoredRequest)
    local queue = queueFor(player)
    if not queue then
        local queues = ISTimedActionQueue and ISTimedActionQueue.queues
        local ok, entry = pcall(function() return queues and queues[player] end)
        return not ok or entry ~= nil
    end
    for _, action in ipairs(queue) do
        local request = action[requestMarker]
        if request and request ~= ignoredRequest then
            if request.vehicle == proposed.vehicle and ((request.slot and request.slot == proposed.slot)
                    or (proposed.tireSlot and request.slot == proposed.tireSlot)
                    or (request.tireSlot and request.tireSlot == proposed.slot)
                    or (request.tireSlot and proposed.tireSlot and request.tireSlot == proposed.tireSlot)) then
                return true
            end
            local existingItems, proposedItems
            if not request.indirect and not proposed.indirect then
                existingItems, proposedItems = {request.spare}, {proposed.spare}
            else
                existingItems = {request.oldItem, request.spare, request.tireItem, request.companionItem}
                proposedItems = {proposed.oldItem, proposed.spare, proposed.tireItem, proposed.companionItem}
            end
            for _, existing in ipairs(existingItems) do
                if existing then
                    for _, candidate in ipairs(proposedItems) do
                        if candidate and existing == candidate then return true end
                    end
                end
            end
        end
    end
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
    if not queueObject then return false end
    for _, action in ipairs(actions) do
        if type(queueObject.removeFromQueue) == "function" then
            pcall(queueObject.removeFromQueue, queueObject, action)
        end
        local queue = queueObject.queue
        if type(queue) == "table" then
            for index = #queue, 1, -1 do
                if queue[index] == action then table.remove(queue, index) end
            end
            if contains(queue, action) then return false end
        end
    end
    return true
end

local function phaseValid(request)
    return playerReady(request.player, request.root) and request.vehicle:getPartById(request.slot) == request.part
        and vehiclePresent(request.vehicle)
end

local function chainState(request, index)
    if not phaseValid(request) or request.vehicle:getPartById(request.tireSlot) ~= request.tire then return false end
    local targetItem, tireItem = request.part:getInventoryItem(), request.tire:getInventoryItem()
    if request.companion and request.companion ~= false
            and request.companion:getInventoryItem() ~= request.companionItem then return false end
    if index == 1 then return targetItem == request.oldItem and tireItem == request.tireItem end
    if index == 2 then return targetItem == request.oldItem and tireItem == nil
        and Inventory.containsDirect(request.root, request.tireItem) end
    if index == 3 then return targetItem == nil and tireItem == nil
        and Inventory.containsDirect(request.root, request.tireItem) end
    if index == 4 then return targetItem == request.spare and tireItem == nil
        and Inventory.containsDirect(request.root, request.tireItem) end
    return targetItem == request.spare and tireItem == request.tireItem
end

local function chainSchema(request)
    local vehicle, target, tire = request.vehicle, request.part, request.tire
    if not phaseValid(request) or vehicle:getPartById(request.tireSlot) ~= tire
            or target:getVehicle() ~= vehicle or tire:getVehicle() ~= vehicle
            or request.slot ~= target:getId() or request.tireSlot ~= tire:getId() then return false end
    local install, uninstall = target:getTable("install"), target:getTable("uninstall")
    local tireInstall, tireUninstall = tire:getTable("install"), tire:getTable("uninstall")
    if not install or not uninstall or not tireInstall or not tireUninstall
            or install.test ~= "Vehicles.InstallTest.Default"
            or uninstall.test ~= "Vehicles.UninstallTest.Default"
            or uninstall.requireUninstalled ~= request.tireSlot
            or tireInstall.test ~= "Vehicles.InstallTest.Default"
            or tireUninstall.test ~= "Vehicles.UninstallTest.Default"
            or tireInstall.complete ~= "Vehicles.InstallComplete.Tire"
            or tireUninstall.complete ~= "Vehicles.UninstallComplete.Tire"
            or tireUninstall.requireUninstalled ~= nil
            or not hasType(tire, request.tireItem) or (read(request.tireItem, "getCondition") or 0) <= 0 then
        return false
    end
    local corner = request.tireSlot:sub(5)
    if request.companion == false then
        return request.slot == "Suspension" .. corner
            and tireInstall.requireInstalled == "Suspension" .. corner
            and vehicle:getPartById("Brake" .. corner) == nil
    end
    return request.companion ~= nil
        and vehicle:getPartById(request.companion:getId()) == request.companion
        and request.companion:getVehicle() == vehicle
        and request.companion:getInventoryItem() == request.companionItem
        and request.companionItem ~= nil
        and (tireInstall.requireInstalled == "Brake" .. corner .. ";Suspension" .. corner
            or tireInstall.requireInstalled == "Suspension" .. corner .. ";Brake" .. corner)
end

local function chainProjectedValid(request, index)
    local target, tire = request.part, request.tire
    local emptyTire, emptyTarget = { [tire]=vacant }, { [target]=vacant }
    local function check(kind, subject, overrides)
        return projectedDefault(kind, request.vehicle, subject, request.player, overrides)
    end
    if index == 1 then
        return check("UninstallTest", target, emptyTire)
            and check("InstallTest", target, { [tire]=vacant, [target]=vacant })
            and check("InstallTest", tire, { [tire]=vacant, [target]=request.spare })
    elseif index == 2 then
        return check("InstallTest", target, { [tire]=vacant, [target]=vacant })
            and check("InstallTest", tire, { [tire]=vacant, [target]=request.spare })
    elseif index == 3 then
        return check("InstallTest", tire, { [tire]=vacant, [target]=request.spare })
    end
    return true
end

local function chainPartValid(request, index, atCommit)
    if not chainSchema(request) or not chainState(request, index)
            or not chainProjectedValid(request, index) then return false end
    if index == 1 then
        local refreshed = describeIndirect(request.player, request.vehicle, request.part,
            request.oldItem, request.spare)
        return refreshed and refreshed.tire == request.tire and refreshed.tireItem == request.tireItem
            and refreshed.companion == request.companion and refreshed.companionItem == request.companionItem
    elseif index == 2 then
        return (read(request.tireItem, "getCondition") or 0) > 0 and hasType(request.tire, request.tireItem)
            and Inventory.containsDirect(request.root, request.tireItem)
            and spareAvailable(request.player, request.part, request.spare)
            and request.vehicle:canUninstallPart(request.player, request.part)
    elseif index == 3 then
        return (read(request.tireItem, "getCondition") or 0) > 0 and hasType(request.tire, request.tireItem)
            and Inventory.containsDirect(request.root, request.tireItem)
            and spareAvailable(request.player, request.part, request.spare)
            and (not atCommit or Inventory.containsDirect(request.root, request.spare))
            and request.vehicle:canInstallPart(request.player, request.part)
    elseif index == 4 then
        return (read(request.tireItem, "getCondition") or 0) > 0 and hasType(request.tire, request.tireItem)
            and Inventory.containsDirect(request.root, request.tireItem)
            and request.vehicle:canInstallPart(request.player, request.tire)
    end
    return true
end

local function chainPhase(player, request, index)
    local gate = ISBaseTimedAction:new(player)
    gate.character, gate.maxTime, gate.phase = player, 1, "chain-" .. index
    gate[requestMarker] = request
    function gate:isValid() return true end
    function gate:perform()
        local queue = queueFor(player)
        if not queue or queue[1] ~= self then return ISBaseTimedAction.perform(self) end
        if self.staged then return ISBaseTimedAction.perform(self) end
        local function decline()
            request.failed = true
            if not request.warned and getSpecificPlayer(0) == player
                    and HaloTextHelper and type(HaloTextHelper.addBadText) == "function" then
                request.warned = true
                pcall(HaloTextHelper.addBadText, player, getText("ContextMenu_ModelusVehiclePartChainStopped"))
            end
        end
        if request.failed or (index > 1
                and (request.success ~= true or request.successIndex ~= index - 1))
                or not chainPartValid(request, index) then
            decline()
            return ISBaseTimedAction.perform(self)
        end
        if index == 5 then
            return ISBaseTimedAction.perform(self)
        end
        local part = index == 1 and request.tire or index == 2 and request.part
            or index == 3 and request.part or request.tire
        local install = index >= 3
        local handler = install and ISVehiclePartMenu.onInstallPart or ISVehiclePartMenu.onUninstallPart
        local expectedType = install and "ISInstallVehiclePart" or "ISUninstallVehiclePart"
        local item = index == 3 and request.spare or index == 4 and request.tireItem or nil
        local valid = install and request.vehicle:canInstallPart(player, part)
            or (not install and request.vehicle:canUninstallPart(player, part))
        if not valid or not chainPartValid(request, index) then
            decline()
            return ISBaseTimedAction.perform(self)
        end
        local before = {}
        for _, queued in ipairs(queue) do before[queued] = true end
        self:beginAddingActions()
        self.staged = true
        request.success, request.successIndex = false, index
        local ok, err = pcall(function()
            if install then handler(player, part, item) else handler(player, part) end
        end)
        local added = queueDelta(queue, before)
        local work, paths, anyWork = {}, {}, {}
        for _, action in ipairs(added) do
            if action.Type == "ISInstallVehiclePart" or action.Type == "ISUninstallVehiclePart" then
                anyWork[#anyWork + 1] = action
                if action.Type == expectedType and action.character == player and action.vehicle == request.vehicle
                        and action.part == part and (not install or action.item == item) then work[#work + 1] = action end
            end
            if action.Type == "ISPathFindAction" then paths[#paths + 1] = action end
        end
        local phaseTable = part:getTable(install and "install" or "uninstall")
        local area = phaseTable and (phaseTable.area or read(part, "getArea"))
        local path = paths[1]
        local goal = path and path.goal
        local goalValid = path and path.Type == "ISPathFindAction" and path.character == player
            and type(path.setOnComplete) == "function"
            and type(goal) == "table" and goal[1] == "VehicleArea" and goal[2] == request.vehicle
            and goal[3] == area and not path.runActionsAfterFailing
        local pathBeforeWork = false
        if goalValid then
            for _, action in ipairs(added) do
                if action == path then pathBeforeWork = true; break end
                if action == work[1] then break end
            end
        end
        local contiguous = self._numAddedActions == #added
        if contiguous then
            for position, action in ipairs(added) do
                if queue[position + 1] ~= action then contiguous = false; break end
            end
        end
        if not ok or #work ~= 1 or #anyWork ~= 1 or #paths ~= 1 or type(work[1].complete) ~= "function"
                or not goalValid or not pathBeforeWork or not contiguous then
            if queueFor(player) == queue and queue[1] == self then removeStaged(player, added) end
            self:endAddingActions()
            request.failed = true
            Diagnostics.debug("VehiclePartReplacement", err or "unrecognized native action sequence")
            decline()
            return ISBaseTimedAction.perform(self)
        end
        local native, path = work[1], paths[1]
        request.nextGate = chainPhase(player, request, index + 1)
        request.nextQueue = queue
        local gateOk, gateError = pcall(ISTimedActionQueue.add, request.nextGate)
        if not contains(queue, request.nextGate) then
            if queueFor(player) == queue and queue[1] == self then removeStaged(player, added) end
            self:endAddingActions()
            request.failed = true
            Diagnostics.debug("VehiclePartReplacement", gateError or "continuation gate was not queued")
            decline()
            return ISBaseTimedAction.perform(self)
        end
        local pathComplete, originalPath, pathArgs = false, path.onCompleteFunc, path.onCompleteArgs
        local callbackOk, callbackError = pcall(path.setOnComplete, path, function(...)
            if originalPath then originalPath(unpack(pathArgs or {})) end
            pathComplete = true
        end)
        if not gateOk or not callbackOk then
            request.failed = true
            if queueFor(player) == queue and queue[1] == self then
                removeStaged(player, added)
                removeStaged(player, { request.nextGate })
            end
            self:endAddingActions()
            Diagnostics.debug("VehiclePartReplacement", gateError or callbackError)
            decline()
            return ISBaseTimedAction.perform(self)
        end
        self:endAddingActions()
        local original = native.complete
        local attempted = false
        native[requestMarker] = request
        native.complete = function(action)
            if attempted then return false end
            attempted = true
            if queueFor(player) ~= request.nextQueue or not contains(request.nextQueue, request.nextGate)
                    or not pathComplete or not chainPartValid(request, index, true)
                    or native.character ~= player or native.vehicle ~= request.vehicle or native.part ~= part
                    or (install and native.item ~= item) then
                request.failed = true
                if install and item then pcall(item.setJobDelta, item, 0) end
                return false
            end
            local callOk, result = pcall(original, action)
            local expected = index == 1 and request.tire:getInventoryItem() == nil
                or index == 2 and request.part:getInventoryItem() == nil
                or index == 3 and request.part:getInventoryItem() == request.spare
                or index == 4 and request.tire:getInventoryItem() == request.tireItem
            request.success = callOk and result == true and expected == true
            if not request.success then request.failed = true end
            if not callOk then Diagnostics.debug("VehiclePartReplacement", result) end
            return callOk and result or false
        end
        ISBaseTimedAction.perform(self)
    end
    return gate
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
            if not partValid(player, request.vehicle, request.part, request.oldItem)
                    or not spareAvailable(player, request.part, request.spare)
                    or reserved(player, request, request) then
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
    if not root or not contains(Replacement.getCandidates(player, vehicle, part), spare) then return false end
    if partValid(player, vehicle, part, old) then
        return not reserved(player, {vehicle=vehicle, slot=part:getId(), oldItem=old, spare=spare})
    end
    local request = describeIndirect(player, vehicle, part, old, spare)
    return request ~= nil and not reserved(player, request)
end

function Replacement.enqueue(player, vehicle, part, old, spare)
    if not Replacement.canEnqueue(player, vehicle, part, old, spare) then return false end
    if not partValid(player, vehicle, part, old) then
        local request = describeIndirect(player, vehicle, part, old, spare)
        if not request or reserved(player, request) then return false end
        request[requestMarker] = true
        request.indirect = true
        local action = chainPhase(player, request, 1)
        local ok = pcall(ISTimedActionQueue.add, action)
        local hasOk, has = false, false
        if ok then hasOk, has = pcall(ISTimedActionQueue.hasAction, action) end
        if not hasOk or not has then action[requestMarker] = nil; request.failed = true; return false end
        return true
    end
    local request = { player=player, root=Inventory.root(player), vehicle=vehicle, part=part,
        slot=part:getId(), oldItem=old, spare=spare, indirect=false }
    if reserved(player, request) then return false end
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
                    or self.playerNum ~= 0 or self.vehicle ~= part:getVehicle()
                    or UIManager.getSpeedControls():getCurrentGameSpeed() == 0
                    or player:getVehicle() ~= nil then return end
            local vehicle = part:getVehicle()
            local old = part:getInventoryItem()
            local option
            for _, candidate in ipairs(menu.options or {}) do
                if candidate.onSelect == ISVehiclePartMenu.onUninstallPart and candidate.target == player
                        and candidate.param1 == part then option = candidate end
            end
            if not option then return end
            if option.notAvailable then
                local candidates, snapshots = {}, {}
                for _, item in ipairs(itemBuckets(player, part)) do
                    local snapshot = describeIndirect(player, vehicle, part, old, item)
                    if snapshot
                            and Replacement.canEnqueue(player, vehicle, part, old, item) then
                        candidates[#candidates + 1] = item
                        snapshots[item] = snapshot
                    end
                end
                local function select(item)
                    local snapshot = snapshots[item]
                    local current = describeIndirect(player, vehicle, part, old, item)
                    local visible = getPlayerContextMenu(0) == menu and getSpecificPlayer(0) == player
                        and self.playerNum == 0 and option.notAvailable == true
                        and option.onSelect == ISVehiclePartMenu.onUninstallPart
                        and option.target == player and option.param1 == part
                        and contains(menu.options or {}, option)
                        and UIManager.getSpeedControls():getCurrentGameSpeed() ~= 0
                        and player:getVehicle() == nil
                    if not visible or self.chr ~= player or self.vehicle ~= vehicle
                            or part:getInventoryItem() ~= old
                            or not snapshot or not current or current.tire ~= snapshot.tire
                            or current.tireItem ~= snapshot.tireItem or current.companion ~= snapshot.companion
                            or current.companionItem ~= snapshot.companionItem
                            or not Replacement.canEnqueue(player, vehicle, part, old, item) then return end
                    Replacement.enqueue(player, vehicle, part, old, item)
                end
                if #candidates == 1 then
                    local item = candidates[1]
                    menu:addOption(getText("ContextMenu_ModelusReplaceVehiclePartViaTireWith",
                        item:getDisplayName()), nil, function() select(item) end).itemForTexture = item
                elseif #candidates > 1 then
                    local parent = menu:addOption(getText("ContextMenu_ModelusReplaceVehiclePartViaTire"), nil, nil)
                    local submenu = ISContextMenu:getNew(menu)
                    menu:addSubMenu(parent, submenu)
                    for _, item in ipairs(candidates) do
                        submenu:addOption(item:getDisplayName() .. " (" .. item:getCondition() .. "%)",
                            nil, function() select(item) end).itemForTexture = item
                    end
                end
                return
            end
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
