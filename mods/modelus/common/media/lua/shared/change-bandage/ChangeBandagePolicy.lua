local Policy = {}
local Lists = require "modelus-core/Lists"

local function listValues(list)
    return Lists.values(list)
end

function Policy.isMaterial(item)
    return item ~= nil and not item:IsInventoryContainer() and item:getBandagePower() > 0
end

function Policy.scan(containers)
    local found, visitedContainers, visitedItems, roots = {}, {}, {}, listValues(containers)
    local function scanContainer(container, children)
        if not container or visitedContainers[container] then return end
        visitedContainers[container] = true
        for _, item in ipairs(listValues(container:getItems())) do
            if item:IsInventoryContainer() then
                if children then
                    local child = item:getInventory()
                    if child and not visitedContainers[child] then children[#children + 1] = child end
                end
            elseif not visitedItems[item] then
                visitedItems[item] = true
                if Policy.isMaterial(item) then found[#found + 1] = item end
            end
        end
    end
    for _, root in ipairs(roots) do
        local children = {}
        scanContainer(root, children)
        for _, child in ipairs(children) do scanContainer(child, nil) end
    end
    return found
end

function Policy.group(items)
    local groups, seen = {}, {}
    for _, item in ipairs(items or {}) do
        local fullType = item:getFullType()
        if not seen[fullType] then
            seen[fullType] = true
            groups[#groups + 1] = { fullType = fullType, item = item }
        end
    end
    return groups
end

function Policy.firstOfType(items, fullType)
    for _, item in ipairs(items or {}) do
        if item:getFullType() == fullType then return item end
    end
    return nil
end

function Policy.hasTreatableCondition(bodyPart)
    return bodyPart ~= nil and (bodyPart:HasInjury() or bodyPart:stitched()
        or bodyPart:getSplintFactor() > 0)
end

return Policy
