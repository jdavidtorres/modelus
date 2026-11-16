local Inventory = {}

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
