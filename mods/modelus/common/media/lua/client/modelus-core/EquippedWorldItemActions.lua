local Inventory = require "modelus-core/Inventory"
local Transfers = require "modelus-core/InventoryTransfers"
local Actions = {}

local function findAnchors(menu, predicate, result, visited)
    if visited[menu] then return end
    visited[menu] = true
    for _, option in ipairs(menu.options or {}) do
        if predicate(menu, option) then result[#result + 1] = menu end
        if option.subOption then
            local child = menu:getSubMenu(option.subOption)
            if child then findAnchors(child, predicate, result, visited) end
        end
    end
end

local function matchingMenu(context, predicate)
    local matches = {}
    findAnchors(context, predicate, matches, {})
    if #matches == 1 then return matches[1] end
end

local function namedChild(menu, name, strict)
    local found
    for _, option in ipairs(menu.options or {}) do
        if option.name == name and (strict or option.subOption) then
            if found then return nil, true end
            if not option.subOption then return nil, true end
            found = menu:getSubMenu(option.subOption)
            if strict and not found then return nil, true end
        end
    end
    return found, false
end

local function child(menu, name)
    local found, ambiguous = namedChild(menu, name)
    if ambiguous then return nil end
    if found then return found end
    local option = menu:addOption(name, nil)
    found = menu:getNew(menu)
    menu:addSubMenu(option, found)
    return found
end

local function placed(target, square)
    return square and target:getSquare() == square and target:getObjectIndex() >= 0
end

local function washable(item, allowProgress)
    local category = item:getCategory()
    return (category == "Clothing" and not item:isHidden() and (item:hasBlood() or item:hasDirt())
            and not item:hasTag(ItemTag.BREAK_WHEN_WET))
        or (item:hasTag(ItemTag.CAN_BE_WASHED) and (allowProgress == true or item:getJobDelta() == 0))
        or (category == "Weapon" and item:hasBlood())
        or (category == "Container" and not item:isHidden() and (item:hasBlood() or item:hasDirt()))
end

local function washCandidate(player, target, square, item, allowProgress)
    return placed(target, square) and square:getBuilding() == player:getBuilding()
        and target:hasWater() and washable(item, allowProgress)
end

local function washEligible(player, target, square, item, allowProgress)
    return washCandidate(player, target, square, item, allowProgress)
        and target:getFluidAmount() >= ISWashClothing.GetRequiredWater(item)
end

local function fluidEligible(target, square, component, item)
    local source = item:getFluidContainer()
    return placed(target, square) and target:getFluidContainer() == component
        and not target:isFluidInputLocked() and target:getFluidAmount() < target:getFluidCapacity()
        and item:canStoreWater() and source ~= nil and source:canPlayerEmpty()
        and target:canTransferFluidFrom(source)
end

local function selectWash(selection)
    local function eligible()
        return washEligible(selection.player, selection.target, selection.square, selection.origin.item, true)
    end
    Transfers.runEquippedAction(selection.player, selection.origin, eligible, function()
        ISWorldObjectContextMenu.onWashClothing(selection.player, selection.target,
            Inventory.root(selection.player):getSoapList(nil, true), nil, selection.origin.item)
    end)
end

local function bandage(item, allowProgress)
    return item:hasTag(ItemTag.CAN_BE_WASHED) and (allowProgress == true or item:getJobDelta() == 0)
end

local function orderedItems(entries)
    local ordered = {}
    for index, entry in ipairs(entries) do
        ordered[#ordered + 1] = {item=entry.item, order=index, soap=ISWashClothing.GetRequiredSoap(entry.item)}
    end
    table.sort(ordered, function(a, b)
        if a.soap == b.soap then return a.order < b.order end
        return a.soap < b.soap
    end)
    local items = {}
    for _, entry in ipairs(ordered) do items[#items + 1] = entry.item end
    return items
end

local function selectWashAll(selection)
    local player, root, target, square = selection.player, selection.root, selection.target, selection.square
    local entries, moved = selection.entries, {}
    local function valid(inFlight)
        if not Inventory.isLocalSinglePlayer(player) or player:isDead() or player:isAsleep()
                or Inventory.root(player) ~= root or not placed(target, square)
                or square:getBuilding() ~= selection.building
                or square:getBuilding() ~= player:getBuilding() or not target:hasWater() then return false end
        for _, entry in ipairs(entries) do
            if not bandage(entry.item, inFlight == entry) then return false end
            if not entry.origin or moved[entry.item] then
                if not Inventory.containsDirect(root, entry.item) then return false end
            elseif inFlight == entry and Inventory.containsDirect(root, entry.item) then
                -- The guarded transfer has completed but its continuation has not run yet.
            elseif not Inventory.hasEquippedActionOrigin(player, entry.origin) then
                return false
            end
        end
        local _, water = ISWorldObjectContextMenu.calculateSoapAndWaterRequired(orderedItems(entries))
        return target:getFluidAmount() >= water
    end
    local function advance()
        if not valid() then return end
        for _, entry in ipairs(entries) do
            if entry.origin and not moved[entry.item] then
                Transfers.runEquippedAction(player, entry.origin, function() return valid(entry) end, function()
                    moved[entry.item] = true
                    advance()
                end)
                return
            end
        end
        ISWorldObjectContextMenu.onWashClothing(player, target, root:getSoapList(nil, true), orderedItems(entries), nil)
    end
    advance()
end

local function aggregateRow(wash, player, target)
    local found
    for _, option in ipairs(wash and wash.options or {}) do
        if option.name == getText("ContextMenu_WashAllBandage") then
            if found then return nil, true end
            if option.onSelect ~= wash.onGetUpAndThen then return nil, true end
            local native = option.param1 == ISWorldObjectContextMenu.onWashClothing
                and option.param2 == player and option.param3 == target
                and type(option.param5) == "table" and option.param6 == nil
            local selection = option.param2
            local ours = option.param1 == selectWashAll and type(selection) == "table"
                and selection.player == player and selection.target == target
            if not native and not ours then return nil, true end
            found = option
        end
    end
    return found, false
end

local function aggregateEntries(player, root, origins, row)
    local entries, seen, packed = {}, {}, false
    local function add(item, origin)
        if not seen[item] and bandage(item) and
                (origin and Inventory.hasEquippedActionOrigin(player, origin)
                    or not origin and Inventory.containsDirect(root, item)) then
            seen[item] = true
            entries[#entries + 1] = {item=item, origin=origin}
            if origin then packed = true end
        end
    end
    if row and row.param1 == ISWorldObjectContextMenu.onWashClothing then
        for _, item in ipairs(row.param5) do add(item) end
    end
    for _, item in ipairs(Inventory.directItems(root)) do add(item) end
    for _, origin in ipairs(origins) do add(origin.item, origin) end
    for index, entry in ipairs(entries) do
        entry.order, entry.soap = index, ISWashClothing.GetRequiredSoap(entry.item)
    end
    table.sort(entries, function(a, b)
        if a.soap == b.soap then return a.order < b.order end
        return a.soap < b.soap
    end)
    return packed and entries or nil
end

local function selectFluid(selection)
    local function eligible()
        return fluidEligible(selection.target, selection.square, selection.component, selection.origin.item)
    end
    Transfers.runEquippedAction(selection.player, selection.origin, eligible, function()
        ISWorldObjectContextMenu.onAddFluidFromItem(selection.worldobjects, selection.target,
            selection.origin.item, selection.player)
    end)
end

local function exists(menu, handler, target, item)
    for _, option in ipairs(menu.options or {}) do
        local selection
        if option.onSelect == handler then selection = option.target
        elseif option.onSelect == menu.onGetUpAndThen and option.param1 == handler then selection = option.param2 end
        if selection and selection.target == target and selection.origin and selection.origin.item == item then
            return true
        end
    end
    return false
end

local function individualExists(menu, player, target, item)
    if exists(menu, selectWash, target, item) then return true end
    for _, option in ipairs(menu.options or {}) do
        if option.onSelect == menu.onGetUpAndThen and option.param1 == ISWorldObjectContextMenu.onWashClothing
                and option.param2 == player and option.param3 == target and option.param6 == item then return true end
    end
    return false
end

local function label(origin)
    return getText("ContextMenu_ModelusEquippedActionItem", origin.item:getDisplayName(), origin.bag:getDisplayName())
end

local function contains(values, target)
    for _, value in pairs(values or {}) do if value == target then return true end end
    return false
end

local function uniqueComponent(values, target, component)
    for _, other in pairs(values or {}) do
        if other ~= target then
            local ok, otherComponent = pcall(function() return other:getFluidContainer() end)
            if not ok or otherComponent == component then return false end
        end
    end
    return true
end

function Actions.onFill(playerNum, context, worldobjects, test)
    local ok, result = pcall(function()
        local player = getSpecificPlayer(playerNum)
        if not Inventory.isLocalSinglePlayer(player) or not context then return end
        local fetch = ISWorldObjectContextMenu.fetchVars
        local origins = Inventory.equippedActionItems(player)
        for _, target in pairs(fetch.storeWater or {}) do
            if not contains(fetch.fluidcontainer, target) and not fetch.clothingDryer
                    and target ~= fetch.clothingWasher and target ~= fetch.comboWasherDryer then
                local square = target:getSquare()
                local menu = matchingMenu(context, function(owner, option)
                    return option.onSelect == owner.onGetUpAndThen
                        and option.param1 == ISWorldObjectContextMenu.onDrink and option.param3 == target
                end)
                if menu then
                    local wash, ambiguous = namedChild(menu, getText("ContextMenu_Wash"), true)
                    local row, rowAmbiguous = aggregateRow(wash, player, target)
                    local root = Inventory.root(player)
                    local aggregateOk, entries = pcall(aggregateEntries, player, root, origins, row)
                    if not ambiguous and not rowAmbiguous and aggregateOk and entries
                            and placed(target, square) and square:getBuilding() == player:getBuilding()
                            and target:hasWater() then
                        local items = orderedItems(entries)
                        local soap, water = ISWorldObjectContextMenu.calculateSoapAndWaterRequired(items)
                        local available = target:getFluidAmount()
                        local remaining = ISWashClothing.GetSoapRemaining(root:getSoapList(nil, true))
                        if test and available >= water then return ISWorldObjectContextMenu.setTest() end
                        if not test then
                            wash = wash or child(menu, getText("ContextMenu_Wash"))
                            if wash then
                                local selection = {player=player, root=root, target=target, square=square,
                                    building=square:getBuilding(), entries=entries}
                                if not row then
                                    row = wash:addGetUpOption(getText("ContextMenu_WashAllBandage"), selection, selectWashAll)
                                    for index, option in ipairs(wash.options) do
                                        if option ~= row and option.onSelect == wash.onGetUpAndThen
                                                and ((option.param1 == ISWorldObjectContextMenu.onWashClothing
                                                    and option.param3 == target and option.param6 ~= nil)
                                                    or option.param1 == selectWash) then
                                            table.remove(wash.options, #wash.options)
                                            table.insert(wash.options, index, row)
                                            for i, value in ipairs(wash.options) do value.id = i end
                                            break
                                        end
                                    end
                                end
                                row.param1, row.param2 = selectWashAll, selection
                                row.param3, row.param4, row.param5, row.param6 = nil, nil, nil, nil
                                row.notAvailable = available < water
                                local tooltip = row.toolTip or ISWorldObjectContextMenu.addToolTip()
                                local soapText = remaining < soap and getText("IGUI_Washing_WithoutSoap") or
                                    getText("IGUI_Washing_Soap") .. string.format(": %.2f / %.0f", math.min(remaining, soap), soap)
                                tooltip.description = soapText .. "<LINE>" .. getText("ContextMenu_WaterName")
                                    .. string.format(": %.2f / %.0f", math.min(available, water), water)
                                row.toolTip = tooltip
                            end
                        end
                    end
                    for _, origin in ipairs(origins) do
                        local valid, candidate = pcall(washCandidate, player, target, square, origin.item)
                        local waterOk, eligible = pcall(washEligible, player, target, square, origin.item)
                        if valid and candidate and waterOk then
                            wash, ambiguous = namedChild(menu, getText("ContextMenu_Wash"), true)
                            if not ambiguous and not (wash and individualExists(wash, player, target, origin.item)) then
                                if test and eligible then return ISWorldObjectContextMenu.setTest() end
                                if not test then
                                wash = wash or child(menu, getText("ContextMenu_Wash"))
                                if wash then
                                    local selection = {player=player, target=target, square=square, origin=origin}
                                    local option = wash:addGetUpOption(getText("ContextMenu_WashClothing", origin.item:getDisplayName()), selection, selectWash)
                                    option.itemForTexture = origin.item
                                    option.notAvailable = not eligible
                                end
                                end
                            end
                        end
                    end
                end
            end
        end
        for _, target in pairs(fetch.fluidcontainer or {}) do
            local square, component = target:getSquare(), target:getFluidContainer()
            if component and uniqueComponent(fetch.fluidcontainer, target, component) then
                local menu = matchingMenu(context, function(_, option)
                    return option.onSelect == ISWorldObjectContextMenu.onFluidInfo and option.param1 == component
                end)
                if menu then
                    for _, origin in ipairs(origins) do
                        local valid, eligible = pcall(fluidEligible, target, square, component, origin.item)
                        if valid and eligible then
                            local group, ambiguous = namedChild(menu, getText("ContextMenu_AddFluidFromItem"))
                            if not ambiguous and not (group and exists(group, selectFluid, target, origin.item)) then
                                if test then return ISWorldObjectContextMenu.setTest() end
                                group = group or child(menu, getText("ContextMenu_AddFluidFromItem"))
                                if group then
                                    local selection = {player=player, target=target, square=square,
                                        component=component, origin=origin, worldobjects=worldobjects}
                                    local option = group:addOption(label(origin), selection, selectFluid)
                                    option.itemForTexture = origin.item
                                end
                            end
                        end
                    end
                end
            end
        end
    end)
    if ok then return result end
end

return Actions
