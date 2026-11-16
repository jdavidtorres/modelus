local CoreDiagnostics = require "modelus-core/Diagnostics"
require "ISUI/ISInventoryPage"

ModelusAutoLootSources = ModelusAutoLootSources or {}
local Sources = ModelusAutoLootSources
local warnedInitialization = false
require "auto-loot/AutoLootDiagnostics"
local Diagnostics = ModelusAutoLootDiagnostics
local currentScan
local Varargs = require "modelus-core/Varargs"
local pack, unpackValues = Varargs.pack, Varargs.unpack
local Numbers = require "modelus-core/Numbers"
local refreshSnapshots = setmetatable({}, { __mode = "k" })

local function noteCall(method, ok, result, failureKind)
    if ok then return end
    if currentScan and not currentScan.failure then
        currentScan.failure = { method = method, error = result, failureKind = failureKind or "call_threw",
            broad = currentScan.broad, refresh = currentScan.refresh,
            guard = { site = "source", method = method, predicate = "value", ok = false } }
    end
    Diagnostics.observe("native.failure", currentScan and currentScan.failure or {
        method = method, error = result, failureKind = failureKind or "call_threw",
        broad = "discovery", refresh = false,
        guard = { site = "source", method = method, predicate = "value", ok = false } })
end

local function call(object, method, ...)
    if not object then
        if currentScan and not currentScan.failure then
            currentScan.failure = { method = method, broad = currentScan.broad,
                refresh = currentScan.refresh, failureKind = "missing_object",
                guard = { site = "source", method = method, predicate = "missing", ok = false } }
            Diagnostics.observe("native.failure", currentScan.failure)
        elseif not currentScan then
            Diagnostics.observe("native.failure", { method = method, failureKind = "missing_object",
                broad = "discovery", refresh = false,
                guard = { site = "source", method = method, predicate = "missing", ok = false } })
        end
        return false, nil
    end
    local lookupOk, fn = pcall(function() return object[method] end)
    if not lookupOk then
        noteCall(method, false, fn, "lookup_threw")
        return false, nil
    end
    if type(fn) ~= "function" then
        if currentScan and not currentScan.failure then
            currentScan.failure = { method = method, broad = currentScan.broad,
                refresh = currentScan.refresh, missing = true, failureKind = "not_function" }
            currentScan.failure.guard = { site = "source", method = method,
                predicate = type(fn) == "nil" and "missing" or "type", ok = false }
            Diagnostics.observe("native.failure", currentScan.failure)
        elseif not currentScan then
            Diagnostics.observe("native.failure", { method = method, missing = type(fn) == "nil",
                failureKind = "not_function", broad = "discovery", refresh = false,
                guard = { site = "source", method = method,
                    predicate = type(fn) == "nil" and "missing" or "type", ok = false } })
        end
        return false, nil
    end
    local values = pack(pcall(fn, object, ...))
    noteCall(method, values[1], values[2])
    return unpackValues(values, 1, values.n)
end

local function finishSnapshot(record, snapshot)
    local previous = record.previous
    currentScan = previous
    record.rootsAccepted = record.rootsAccepted or 0
    record.rootsSkipped = record.rootsSkipped or 0
    if not snapshot and not record.failure and not record.guard then
        record.guard = { site = "snapshot", method = "discovery", predicate = "value", ok = false }
        Diagnostics.observe("source.reject", { broad = record.broad, refresh = record.refresh,
            guard = record.guard })
    end
    Diagnostics.observe("source.scan", { refresh = record.refresh, success = snapshot ~= nil,
        roots = snapshot and #snapshot.roots or 0, rootDetails = record.roots,
        failure = record.failure, record = record, guard = record.guard })
    return snapshot
end

local function recordGuard(scan, site, method, predicate, broad)
    if not scan or scan.guard then return end
    scan.guard = { site = site, method = method, predicate = predicate, ok = false }
    Diagnostics.observe("source.reject", { broad = broad or scan.broad,
        refresh = scan.refresh, guard = scan.guard })
end

local function contains(container, item)
    local ok, result = call(container, "contains", item)
    return ok and result == true
end

local function validCount(value)
    return Numbers.isNonNegativeInteger(value)
end

local function validCoordinate(value)
    return Numbers.isFinite(value)
end

local function list(container)
    local ok, items = call(container, "getItems")
    if not ok or not items then return nil end
    local sizeOk, size = call(items, "size")
    if not sizeOk or not validCount(size) then return nil end
    local result = {}
    for index = 0, size - 1 do
        local itemOk, item = call(items, "get", index)
        if not itemOk then return nil end
        if item then result[#result + 1] = item end
    end
    return result
end

local function isOwned(player, container)
    local ok, owned = call(container, "isInCharacterInventory", player)
    if not ok or type(owned) ~= "boolean" then return nil end
    local invOk, inventory = call(player, "getInventory")
    local outerOk, outer = call(container, "getOutermostContainer")
    if not invOk or not inventory or not outerOk or not outer then return nil end
    return owned == true or outer == inventory
end

local function isLocked(player, container)
    local ok, locked = call(container, "isLockedToCharacter", player)
    if not ok or type(locked) ~= "boolean" then return nil end
    return locked
end

local function containerChainIsSafe(container)
    local visitedContainers, visitedItems = {}, {}
    while container do
        if visitedContainers[container] then return false end
        visitedContainers[container] = true
        local ok, parent = call(container, "getContainingItem")
        if not ok then return false end
        if not parent then return true end
        if visitedItems[parent] then return false end
        visitedItems[parent] = true
        local inventoryOk, childInventory = call(parent, "getInventory")
        local parentContainerOk, parentContainer = call(parent, "getContainer")
        if not inventoryOk or childInventory ~= container or not parentContainerOk
                or not parentContainer or not contains(parentContainer, parent) then return false end
        container = parentContainer
    end
    return false
end

local function addRoot(snapshot, player, container, floor, initialize, seen)
    local scan = currentScan
    local function rejected(reason)
        if scan then
            scan.rootsSkipped = scan.rootsSkipped + 1
            if #scan.roots < 4 then scan.roots[#scan.roots + 1] = { index = scan.rootsAccepted + scan.rootsSkipped,
                floor = floor == true, outcome = reason } end
            Diagnostics.observe("source.reject", { broad = reason, refresh = scan.refresh,
                guard = { site = "root", method = reason, predicate = reason == "chain" and "cycle" or "denied", ok = false } })
        end
        return true
    end
    if not container then return true end
    if seen[container] then return rejected("source_root") end
    seen[container] = true
    if not containerChainIsSafe(container) then return rejected("chain") end
    local owned, locked = isOwned(player, container), isLocked(player, container)
    if owned == nil or locked == nil then return rejected("ownership_lock") end
    if owned or locked then return rejected("ownership_lock") end
    local root = { container = container, floor = floor == true }
    if initialize and not root.floor then
        local helperOk, helper = pcall(function() return ISInventoryPage and ISInventoryPage.checkExplored end)
        if not helperOk or type(helper) ~= "function" then
            if not helperOk then Diagnostics.observe("native.failure", { method = "checkExplored", error = helper,
                broad = scan and scan.broad or "discovery", refresh = scan and scan.refresh or false }) end
            Diagnostics.observe("guard", { site = "root", method = "checkExplored",
                predicate = helperOk and "missing" or "value", ok = false })
            if not warnedInitialization then
                warnedInitialization = true
                CoreDiagnostics.writeLine("[Modelus][AutoLoot] native container initialization failed; affected roots skipped")
            end
            return rejected("initialization")
        end
        local ok, helperError = pcall(helper, ISInventoryPage, container, player)
        if not ok then
            Diagnostics.observe("native.failure", { method = "checkExplored", error = helperError,
                broad = scan and scan.broad or "discovery", refresh = scan and scan.refresh or false })
            if not warnedInitialization then
                warnedInitialization = true
                CoreDiagnostics.writeLine("[Modelus][AutoLoot] native container initialization failed; affected roots skipped")
            end
            return rejected("initialization")
        end
    end
    snapshot.roots[#snapshot.roots + 1] = root
    snapshot.rootSet[container] = root
    if scan then
        scan.rootsAccepted = scan.rootsAccepted + 1
        if #scan.roots < 4 then scan.roots[#scan.roots + 1] = { index = scan.rootsAccepted,
            floor = root.floor, outcome = "accepted" } end
    end
    if floor == false and scan then scan.world = scan.world + 1 end
    return true
end

local function addWorldItems(snapshot, square)
    local ok, objects = call(square, "getWorldObjects")
    if not ok or not objects then recordGuard(currentScan, "world", "getWorldObjects", "value"); return false end
    local sizeOk, size = call(objects, "size")
    if not sizeOk or not validCount(size) then
        recordGuard(currentScan, "world", "size", sizeOk and type(size) ~= "number" and "type" or "value")
        return false
    end
    for index = 0, size - 1 do
        local objectOk, object = call(objects, "get", index)
        if not objectOk then recordGuard(currentScan, "world", "get", "value"); return false end
        if object then
            local itemOk, item = call(object, "getItem")
            if itemOk and item and not snapshot.worldItems[item] then
                snapshot.worldItems[item] = object
                snapshot.worldItemList[#snapshot.worldItemList + 1] = item
                if currentScan then currentScan.world = currentScan.world + 1 end
            end
        end
    end
    return true
end

local function safeHouseAllowsLoot(square, player)
    local clientOk, client, clientError = pcall(function() return isClient() end)
    if not clientOk or type(client) ~= "boolean" then
        Diagnostics.observe("guard", { site = "safehouse", method = "isClient",
            predicate = clientOk and "type" or "value", ok = false })
        if not clientOk then Diagnostics.observe("native.failure", { method = "isClient", error = clientError,
            broad = currentScan and currentScan.broad or "discovery", refresh = currentScan and currentScan.refresh or false }) end
        return false
    end
    if not client then return true end
    local lookupOk, predicate, lookupError = pcall(function() return SafeHouse and SafeHouse.isSafehouseAllowLoot end)
    if not lookupOk or type(predicate) ~= "function" then
        Diagnostics.observe("guard", { site = "safehouse", method = "isSafehouseAllowLoot",
            predicate = lookupOk and (predicate == nil and "missing" or "type") or "value", ok = false })
        if not lookupOk then Diagnostics.observe("native.failure", { method = "isSafehouseAllowLoot", error = lookupError,
            broad = currentScan and currentScan.broad or "discovery", refresh = currentScan and currentScan.refresh or false }) end
        return false
    end
    local ok, allowed, allowedError = pcall(predicate, square, player)
    if not ok then Diagnostics.observe("native.failure", { method = "isSafehouseAllowLoot", error = allowedError,
        broad = currentScan and currentScan.broad or "discovery", refresh = currentScan and currentScan.refresh or false }) end
    if ok and allowed ~= true then Diagnostics.observe("guard", { site = "safehouse",
        method = "isSafehouseAllowLoot", predicate = "denied", ok = false }) end
    return ok and allowed == true
end

function Sources.collectSnapshot(player, refreshFloor)
    local scan = { refresh = refreshFloor == true, broad = "input", rootsAccepted = 0, rootsSkipped = 0, roots = {}, world = 0, floor = false, previous = currentScan }
    currentScan = scan
    if not player then return finishSnapshot(scan, nil) end
    scan.broad = "discovery"
    local okX, x = call(player, "getX")
    local okY, y = call(player, "getY")
    local okZ, z = call(player, "getZ")
    local okSquare, current = call(player, "getCurrentSquare")
    if not okX or not okY or not okZ or not okSquare or not current then
        local method = not okX and "getX" or not okY and "getY" or not okZ and "getZ"
            or not okSquare and "getCurrentSquare" or "getCurrentSquare"
        scan.guard = { site = "snapshot", method = method, predicate = "value", ok = false }
        Diagnostics.observe("source.reject", { broad = "discovery", refresh = scan.refresh, guard = scan.guard })
        return finishSnapshot(scan, nil)
    end
    if not validCoordinate(x) or not validCoordinate(y) or not validCoordinate(z) then
        local method, value
        if not validCoordinate(x) then method, value = "getX", x
        elseif not validCoordinate(y) then method, value = "getY", y
        else method, value = "getZ", z end
        scan.guard = { site = "snapshot", method = method,
            predicate = type(value) == "number" and "value" or "type", ok = false }
        Diagnostics.observe("source.reject", { broad = "discovery", refresh = scan.refresh, guard = scan.guard })
        return finishSnapshot(scan, nil)
    end
    local snapshot = { roots = {}, rootSet = {}, worldItems = {}, worldItemList = {}, floor = nil }
    refreshSnapshots[snapshot] = refreshFloor == true
    local seenRoots, seenVehicles = {}, {}
    for dy = -1, 1 do
        for dx = -1, 1 do
            local cellOk, cell = call(current, "getCell")
            if not cellOk or not cell then return finishSnapshot(scan, nil) end
            local squareOk, square = call(cell, "getGridSquare", x + dx, y + dy, z)
            if not squareOk then return finishSnapshot(scan, nil) end
            if square then
                local reachable = true
                if square ~= current then
                    local reachOk, canReach = call(current, "canReachTo", square)
                    reachable = reachOk and canReach == true
                end
                if reachable then reachable = safeHouseAllowsLoot(square, player) end
                if reachable then
                    if not addWorldItems(snapshot, square) then return finishSnapshot(scan, nil) end
                    local staticOk, staticObjects = call(square, "getStaticMovingObjects")
                    if staticOk and staticObjects then
                        local sizeOk, size = call(staticObjects, "size")
                        if not sizeOk or not validCount(size) then return finishSnapshot(scan, nil) end
                        for index = 0, size - 1 do
                            local getOk, object = call(staticObjects, "get", index)
                            if not getOk then return finishSnapshot(scan, nil) end
                            if object then
                                    local bodyOk, isBody, bodyError = pcall(function() return instanceof(object, "IsoDeadBody") end)
                                    if not bodyOk then Diagnostics.observe("native.failure", { method = "instanceof(IsoDeadBody)",
                                        error = bodyError, broad = scan.broad, refresh = scan.refresh }) end
                                    if not bodyOk or type(isBody) ~= "boolean" then Diagnostics.observe("guard", {
                                        site = "discovery", method = "instanceof(IsoDeadBody)",
                                        predicate = bodyOk and "type" or "value", ok = false }) end
                                if bodyOk and type(isBody) == "boolean" and isBody then
                                    local animalOk, value = call(object, "isAnimal")
                                    if not animalOk or type(value) ~= "boolean" then
                                        object = nil
                                    elseif value then
                                        object = nil
                                    end
                                elseif not bodyOk or type(isBody) ~= "boolean" then
                                    object = nil
                                end
                                if object then
                                    local containerOk, container = call(object, "getContainer")
                                    if containerOk and container then addRoot(snapshot, player, container, false, refreshFloor, seenRoots) end
                                end
                            end
                        end
                    end
                    local objectOk, objects = call(square, "getObjects")
                    if objectOk and objects then
                        local sizeOk, size = call(objects, "size")
                        if not sizeOk or not validCount(size) then return finishSnapshot(scan, nil) end
                        for index = 0, size - 1 do
                            local getOk, object = call(objects, "get", index)
                            if not getOk then return finishSnapshot(scan, nil) end
                            if object then
                                local countContainerOk, containerCount = call(object, "getContainerCount")
                                if countContainerOk and validCount(containerCount) then
                                    for containerIndex = 0, containerCount - 1 do
                                        local containerOk, container = call(object, "getContainerByIndex", containerIndex)
                                        if containerOk and container then addRoot(snapshot, player, container, false, refreshFloor, seenRoots) end
                                    end
                                end
                            end
                        end
                    end
                    local vehicleOk, vehicle = call(square, "getVehicleContainer")
                    if vehicleOk and vehicle and not seenVehicles[vehicle] then
                        seenVehicles[vehicle] = true
                        local partsOk, parts = call(vehicle, "getPartCount")
                        if partsOk and validCount(parts) then
                            for partIndex = 0, parts - 1 do
                                local partOk, part = call(vehicle, "getPartByIndex", partIndex)
                                if partOk and part then
                                    local accessOk, accessible = call(vehicle, "canAccessContainer", partIndex, player)
                                    if accessOk and accessible == true then
                                        local containerOk, container = call(part, "getItemContainer")
                                        if containerOk and container then addRoot(snapshot, player, container, false, refreshFloor, seenRoots) end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    local playerNumOk, playerNum = call(player, "getPlayerNum")
    if not playerNumOk or not validCount(playerNum) then
        scan.guard = { site = "snapshot", method = "getPlayerNum",
            predicate = playerNumOk and type(playerNum) ~= "number" and "type" or "value", ok = false }
        Diagnostics.observe("source.reject", { broad = "discovery", refresh = scan.refresh, guard = scan.guard })
        return finishSnapshot(scan, nil)
    end
    local floor
    if refreshFloor then
        local getterOk, getter, getterError = pcall(function() return ISInventoryPage and ISInventoryPage.GetFloorContainer end)
        if not getterOk or type(getter) ~= "function" then
            Diagnostics.observe("guard", { site = "floor", method = "GetFloorContainer",
                predicate = getterOk and (getter == nil and "missing" or "type") or "value", ok = false })
            if not getterOk then Diagnostics.observe("native.failure", { method = "GetFloorContainer", error = getterError,
                broad = scan.broad, refresh = scan.refresh }) end
            return finishSnapshot(scan, nil)
        end
        local ok, value, valueError = pcall(getter, playerNum)
        if not ok or not value then
            Diagnostics.observe("guard", { site = "floor", method = "GetFloorContainer",
                predicate = ok and "value" or "value", ok = false })
            if not ok then Diagnostics.observe("native.failure", { method = "GetFloorContainer", error = valueError,
                broad = scan.broad, refresh = scan.refresh }) end
            return finishSnapshot(scan, nil)
        end
        floor = value
        if floor then
            local okRemove = call(floor, "removeItemsFromProcessItems")
            local okClear = call(floor, "clear")
            if not okRemove or not okClear then return finishSnapshot(scan, nil) end
            for _, item in ipairs(snapshot.worldItemList) do
                local okAdd = call(floor, "AddItem", item)
                if not okAdd then return finishSnapshot(scan, nil) end
            end
        end
    else
        local okPages, pages, pagesError = pcall(function() return ISInventoryPage.floorContainer end)
        if okPages and pages then floor = pages[playerNum + 1] end
        if not okPages then Diagnostics.observe("native.failure", { method = "floorContainer", error = pagesError,
            broad = scan.broad, refresh = scan.refresh }) end
    end
    if floor then addRoot(snapshot, player, floor, true, false, seenRoots) end
    snapshot.floor = floor
    scan.floor = floor ~= nil
    return finishSnapshot(scan, snapshot)
end

local function safeTrace(player, item, refresh)
    local function reject(method, predicate, broad)
        Diagnostics.observe("source.reject", { broad = broad or "chain",
            refresh = refresh == true, guard = { site = "trace", method = method, predicate = predicate, ok = false } })
        return nil
    end
    if not player or not item then return reject("input", "missing", "input") end
    local visitedContainers, visitedItems, chain = {}, {}, {}
    local currentItem, initialSource = item, nil
    while currentItem do
        if visitedItems[currentItem] then return reject("visitedItem", "cycle") end
        visitedItems[currentItem] = true
        local ok, container = call(currentItem, "getContainer")
        if not ok or not container or visitedContainers[container] then
            return reject("getContainer", not ok and "value" or not container and "missing" or "cycle")
        end
        if not initialSource then initialSource = container end
        visitedContainers[container] = true
        local parentOk, parent = call(container, "getContainingItem")
        if not parentOk then return reject("getContainingItem", "value") end
        chain[#chain + 1] = { item = currentItem, container = container }
        if not parent then
            for _, entry in ipairs(chain) do
                local owned, locked = isOwned(player, entry.container), isLocked(player, entry.container)
                if owned ~= false or locked ~= false then return reject("ownership_lock", "denied") end
            end
            return { source = initialSource, root = container, chain = chain, anchor = currentItem }
        end
        local invOk, childInventory = call(parent, "getInventory")
        local parentContainerOk, parentContainer = call(parent, "getContainer")
        if not invOk or childInventory ~= container or not parentContainerOk or not parentContainer then
            local predicate = "mismatch"
            if not invOk or not parentContainerOk then predicate = "value"
            elseif not parentContainer then predicate = "missing" end
            return reject("bag-parent", predicate)
        end
        if not contains(parentContainer, parent) then return reject("contains", "denied") end
        currentItem = parent
    end
    return reject("chain", "mismatch")
end

function Sources.traceSource(player, source)
    if not source then
        Diagnostics.observe("source.reject", { broad = "input", refresh = false,
            guard = { site = "trace", method = "source", predicate = "missing", ok = false } })
        return nil
    end
    if not containerChainIsSafe(source) then
        Diagnostics.observe("source.reject", { broad = "chain", refresh = false,
            guard = { site = "trace", method = "containerChain", predicate = "cycle", ok = false } })
        return nil
    end
    local owned, locked = isOwned(player, source), isLocked(player, source)
    if owned ~= false or locked ~= false then
        Diagnostics.observe("source.reject", { broad = "ownership_lock", refresh = false,
            guard = { site = "trace", method = "ownership_lock", predicate = "denied", ok = false } })
        return nil
    end
    local ok, parent = call(source, "getContainingItem")
    if not ok then
        Diagnostics.observe("source.reject", { broad = "chain", refresh = false,
            guard = { site = "trace", method = "getContainingItem", predicate = "value", ok = false } })
        return nil
    end
    if not parent then return source end
    local trace = safeTrace(player, parent)
    if not trace then return nil end
    local inventoryOk, inventory = call(parent, "getInventory")
    local sourceOk, parentSource = call(parent, "getContainer")
    if not inventoryOk or inventory ~= source or not sourceOk or not parentSource
            or not contains(parentSource, parent) then
        Diagnostics.observe("source.reject", { broad = "membership", refresh = false,
            guard = { site = "trace", method = "bag-membership", predicate = "mismatch", ok = false } })
        return nil
    end
    return trace.root
end

function Sources.validateCandidate(player, item, expectedSource, expectedRoot, snapshot)
    local function reject(broad, site, method, predicate)
        Diagnostics.observe("source.reject", { broad = broad, refresh = snapshot and refreshSnapshots[snapshot] == true,
            guard = { site = site, method = method, predicate = predicate, ok = false } })
        return nil
    end
    if not snapshot or not item then return reject("input", "candidate", "snapshot", "missing") end
    local trace = safeTrace(player, item, snapshot and refreshSnapshots[snapshot] == true)
    if not trace then return reject("chain", "candidate", "trace", "denied") end
    if expectedSource and trace.source ~= expectedSource then return reject("source_root", "candidate", "source", "mismatch") end
    if expectedRoot and trace.root ~= expectedRoot then return reject("source_root", "candidate", "root", "mismatch") end
    local rootInfo = snapshot.rootSet[trace.root]
    if not rootInfo then return reject("source_root", "candidate", "rootSet", "denied") end
    for _, entry in ipairs(trace.chain) do
        if not contains(entry.container, entry.item) then return reject("membership", "candidate", "contains", "denied") end
        local allowedOk, allowed = call(entry.container, "isRemoveItemAllowed", item)
        if not allowedOk or allowed ~= true then return reject("removal_floor", "candidate", "isRemoveItemAllowed", "denied") end
    end
    if rootInfo.floor and not snapshot.worldItems[trace.anchor] then return reject("removal_floor", "candidate", "worldItem", "denied") end
    return trace.source, trace.root
end

return Sources
