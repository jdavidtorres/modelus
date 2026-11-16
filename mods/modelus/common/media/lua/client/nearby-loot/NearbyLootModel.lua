require "auto-loot/AutoLootSources"

ModelusNearbyLootModel = ModelusNearbyLootModel or {}
local Model = ModelusNearbyLootModel
local Numbers = require "modelus-core/Numbers"
local failedSearches = setmetatable({}, { __mode = "k" })

local function call(object, method, ...)
    if not object then return false end
    local methodOk, fn = pcall(function() return object[method] end)
    if not methodOk or type(fn) ~= "function" then return false end
    local ok, value = pcall(fn, object, ...)
    return ok, value
end

local function classify(container)
    local typeOk, containerType = call(container, "getType")
    if not typeOk then return nil, false end
    if containerType == "floor" then return nil, true end
    local vehicleOk, vehicle = call(container, "getVehiclePart")
    if not vehicleOk then return nil, false end
    if vehicle ~= nil then return nil, true end
    local parentOk, parent = call(container, "getParent")
    if not parentOk then return nil, false end
    if not parent then return nil, true end
    local bodyOk, isBody = pcall(instanceof, parent, "IsoDeadBody")
    if not bodyOk or type(isBody) ~= "boolean" then return nil, false end
    if isBody then
        local animalOk, animal = call(parent, "isAnimal")
        if not animalOk or type(animal) ~= "boolean" then return nil, false end
        if animal then return nil, true end
        return "corpse", true
    end
    local objectOk, isObject = pcall(instanceof, parent, "IsoObject")
    if not objectOk or type(isObject) ~= "boolean" then return nil, false end
    return isObject and "furniture" or nil, true
end

local function initialize(container, player)
    local exploredOk, explored = call(container, "isExplored")
    if not exploredOk then return false, false end
    if explored then return true, true end
    if failedSearches[container] then return false, true end
    local helperOk, helper = pcall(function()
        return ISInventoryPage and ISInventoryPage.checkExplored
    end)
    if not helperOk or type(helper) ~= "function" then return false, false end
    local ok = pcall(helper, ISInventoryPage, container, player)
    if not ok then failedSearches[container] = true; return false, true end
    exploredOk, explored = call(container, "isExplored")
    if not exploredOk then return false, false end
    if not explored then failedSearches[container] = true; return false, true end
    return true, true
end

function Model.collectRows(player)
    if not player or type(ModelusAutoLootSources) ~= "table" then return { rows = {}, available = false } end
    local ok, snapshot = pcall(ModelusAutoLootSources.collectSnapshot, player, false)
    if not ok or type(snapshot) ~= "table" or type(snapshot.roots) ~= "table"
            or type(snapshot.rootSet) ~= "table" then return { rows = {}, available = false } end
    local rows, seen, indices = {}, {}, { corpse = 0, furniture = 0 }
    for _, root in ipairs(snapshot.roots) do
        if type(root) ~= "table" or not root.container or type(root.floor) ~= "boolean" then
            return { rows = {}, available = false }
        end
        local container = root.container
        if not root.floor then
            local kind, classificationAvailable = classify(container)
            if not classificationAvailable then return { rows = {}, available = false } end
            if kind then
                local initialized, initializationApiAvailable = initialize(container, player)
                if not initializationApiAvailable then return { rows = {}, available = false } end
                if not initialized then
                    -- A failed search affects only this root; its weak-key guard prevents repeat fills.
                else
                indices[kind] = indices[kind] + 1
                local itemsOk, items = call(container, "getItems")
                local sizeOk, size = call(items, "size")
                if not itemsOk or not sizeOk or not Numbers.isNonNegativeInteger(size) then
                    return { rows = {}, available = false }
                end
                for index = 0, size - 1 do
                    local getOk, item = call(items, "get", index)
                    if not getOk or not item then return { rows = {}, available = false } end
                    local idOk, itemId = call(item, "getID")
                    if idOk and itemId ~= nil and not seen[item] then
                        local validationOk, source, verifiedRoot = pcall(ModelusAutoLootSources.validateCandidate,
                            player, item, container, container, snapshot)
                        if not validationOk then return { rows = {}, available = false } end
                        if validationOk and source == container and verifiedRoot == container then
                            seen[item] = true
                            local labelKey = kind == "corpse" and "IGUI_ModelusNearbyLootCorpse"
                                or "IGUI_ModelusNearbyLootFurniture"
                            local textOk, label = pcall(getText, labelKey)
                            if not textOk or type(label) ~= "string" then return { rows = {}, available = false } end
                            rows[#rows + 1] = { item = item, itemId = itemId, source = container, root = container,
                                kind = kind, label = label .. " " .. tostring(indices[kind]) }
                        end
                    end
                end
                end
            end
        end
    end
    return { rows = rows, available = true }
end

function Model.validateRow(player, row, snapshot)
    if not player or type(row) ~= "table" or not row.item or not row.source or row.root ~= row.source then return false end
    local idOk, itemId = call(row.item, "getID")
    local kind, classificationAvailable = classify(row.source)
    if not idOk or itemId ~= row.itemId or not classificationAvailable or kind ~= row.kind then return false end
    if snapshot == nil then
        local ok
        ok, snapshot = pcall(ModelusAutoLootSources.collectSnapshot, player, false)
        if not ok or not snapshot then return false end
    elseif type(snapshot) ~= "table" then
        return false
    end
    local validOk, source, root = pcall(ModelusAutoLootSources.validateCandidate,
        player, row.item, row.source, row.root, snapshot)
    return validOk and source == row.source and root == row.root
end

return Model
