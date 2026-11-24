require "nearby-loot/NearbyLootModel"
require "nearby-loot/NearbyLootTransfer"

ModelusNearbyLootPane = ModelusNearbyLootPane or {}
local Pane = ModelusNearbyLootPane
local Transfer = ModelusNearbyLootTransfer
local Varargs = require "modelus-core/Varargs"
local pack, unpackValues = Varargs.pack, Varargs.unpack

local function runForOperand(pane, operand, callback, ...)
    local state = pane and pane.modelusNearbyLootState
    if not state or not state.active or not operand then return false end
    local batch = Transfer.capture(state.player, { operand }, state.rowsByItem)
    if not batch then return false end
    local args = pack(...)
    return Transfer.withBatch(batch, function()
        return callback(unpackValues(args, 1, args.n))
    end)
end

local function selectedReferences(pane)
    local selected = {}
    for _, value in pairs(pane.selected or {}) do
        if instanceof(value, "InventoryItem") then
            selected[value] = true
        elseif type(value) == "table" and type(value.items) == "table" then
            for index = 2, #value.items do selected[value.items[index]] = true end
        end
    end
    if ISMouseDrag and ISMouseDrag.draggingFocus == pane and ISMouseDrag.dragging then
        for _, value in ipairs(ISMouseDrag.dragging) do
            if instanceof(value, "InventoryItem") then
                selected[value] = true
            elseif type(value) == "table" and type(value.items) == "table" then
                for index = 2, #value.items do selected[value.items[index]] = true end
            end
        end
    end
    return selected
end

local function dragActive(pane)
    return ISMouseDrag and ISMouseDrag.dragging ~= nil and ISMouseDrag.draggingFocus == pane
end

function Pane.refreshModel(pane)
    local state = pane and pane.modelusNearbyLootState
    if not state or not state.active then return false end
    if dragActive(pane) then state.pendingRefresh = true; return false end
    local player = state.player
    local result = ModelusNearbyLootModel.collectRows(player)
    state.available = result.available
    state.rows, state.rowsByItem = result.rows, {}
    for _, row in ipairs(result.rows) do state.rowsByItem[row.item] = row end
    state.dirty = false
    state.lastScan = getTimestampMs and getTimestampMs() or 0
    state.populationVersion = (state.populationVersion or 0) + 1
    state.populationPending = true
    return true
end

local function refreshContainer(pane)
    local state = pane.modelusNearbyLootState
    if not state or not state.active then return state and state.refreshOriginal(pane) end
    if state.dirty or not state.rows then Pane.refreshModel(pane) end
    if dragActive(pane) then state.pendingRefresh = true; return end

    local retained = selectedReferences(pane)
    pane.itemslist, pane.itemindex, pane.items = {}, {}, {}
    pane.selected = pane.selected or {}
    table.wipe(pane.selected)
    pane.collapsed = pane.collapsed or {}
    local player = state.player
    local playerObj = player
    if not pane.hotbar then pane.hotbar = getPlayerHotbar(pane.player) end
    local isEquipped, isInHotbar = {}, {}
    if pane.parent.onCharacter then
        local worn = playerObj:getWornItems()
        for index = 1, worn:size() do isEquipped[worn:get(index - 1):getItem()] = true end
        local primary, secondary = playerObj:getPrimaryHandItem(), playerObj:getSecondaryHandItem()
        if primary then isEquipped[primary] = true end
        if secondary then isEquipped[secondary] = true end
        for _, item in pairs(pane.hotbar and pane.hotbar.attachedItems or {}) do isInHotbar[item] = true end
    end

    local expanded = false
    for _, isCollapsed in pairs(pane.collapsed) do if not isCollapsed then expanded = true; break end end
    pane.collapseAll:setVisible(expanded)
    pane.expandAll:setVisible(not expanded)

    for _, row in ipairs(state.rows or {}) do
        local item = row.item
        local add = not item:isHidden()
        if add then
            local name = item:getName(playerObj)
            if item:IsFood() and item:getHerbalistType() and item:getHerbalistType() ~= "" then
                local kind = item:getHerbalistType()
                local known = playerObj:isRecipeActuallyKnown("Herbalist")
                if kind == "Berry" then
                    name = known and ((item:getPoisonPower() > 0) and getText("IGUI_PoisonousBerry") or getText("IGUI_Berry"))
                        or getText("IGUI_UnknownBerry")
                elseif kind == "Mushroom" then
                    name = known and ((item:getPoisonPower() > 0) and getText("IGUI_PoisonousMushroom") or getText("IGUI_Mushroom"))
                        or getText("IGUI_UnknownMushroom")
                end
                if name ~= item:getDisplayName() then item:setName(name) end
                name = item:getName(playerObj)
            end
            local equipped, inHotbar = false, false
            if pane.parent.onCharacter then
                if isEquipped[item] then name, equipped = "equipped:" .. name, true
                elseif (item:isItemType(ItemType.KEY_RING) or item:hasTag(ItemTag.KEY_RING))
                        and playerObj:getInventory():contains(item) then name, equipped = "keyring:" .. name, true end
                inHotbar = pane.hotbar and isInHotbar[item] or false
                if inHotbar and not equipped then name = "hotbar:" .. name end
            end
            local group = pane.itemindex[name]
            if not group then
                group = { items = {}, count = 0 }
                pane.itemindex[name] = group
            end
            group.equipped, group.inHotbar = equipped, inHotbar
            group.count = group.count + 1
            group.items[group.count] = item
        end
    end

    for name, group in pairs(pane.itemindex) do
        pane.itemslist[#pane.itemslist + 1] = group
        local weight = 0
        for _, item in ipairs(group.items) do weight = weight + item:getUnequippedWeight() end
        group.count = #group.items + 1
        group.invPanel, group.name = pane, name
        group.cat = group.items[1]:getDisplayCategory() or group.items[1]:getCategory()
        group.weight = weight
        if pane.collapsed[name] == nil then pane.collapsed[name] = true end
    end
    table.sort(pane.itemslist, pane.itemSortFunc)
    local rowIndex = 1
    for _, group in ipairs(pane.itemslist) do
        table.insert(group.items, 1, group.items[1])
        local headerSelected = true
        local groupSelected = false
        for itemIndex = 2, #group.items do
            local item = group.items[itemIndex]
            if retained[item] then groupSelected = true else headerSelected = false end
        end
        if headerSelected and #group.items > 1 then
            pane.selected[rowIndex] = group
        elseif groupSelected then
            if not pane.collapsed[group.name] and #group.items - 1 <= ISInventoryPane.MAX_ITEMS_IN_STACK_TO_RENDER then
                for itemIndex = 2, #group.items do
                    local item = group.items[itemIndex]
                    if retained[item] then pane.selected[rowIndex + itemIndex - 1] = item end
                end
            end
        end
        rowIndex = rowIndex + 1
        if not pane.collapsed[group.name] then rowIndex = rowIndex + math.min(#group.items - 1, ISInventoryPane.MAX_ITEMS_IN_STACK_TO_RENDER) end
    end
    pane:updateScrollbars()
    pane.inventory:setDrawDirty(false)
    if pane:isMouseOver() then pane:onMouseMove(0, 0) end
    pane:updateWorldObjectHighlight()
    pane.refreshContainerCount = (pane.refreshContainerCount or 0) + 1
    if pane.refreshContainerCount > 10000 then pane.refreshContainerCount = 0 end
end

local function isSelectAllPossible(page)
    if not page or not page:isVisible() or page.isCollapsed or not page:isMouseOver() then return false end
    for _ in pairs(page.inventoryPane.selected or {}) do return true end
    return false
end

local function update(pane)
    local state = pane.modelusNearbyLootState
    if not state or not state.active then return state and state.updateOriginal(pane) end
    local playerObj = getSpecificPlayer(pane.player)
    if pane.doController then
        if pane.player ~= 0 or wasMouseActiveMoreRecentlyThanJoypad() == false then table.wipe(pane.selected) end
        if pane.joyselection == nil then pane.joyselection = 0 end
    end
    pane:updateTooltip()
    local selectionChanged = false
    for index, selected in pairs(pane.selected) do
        local items = {}
        if instanceof(selected, "InventoryItem") then
            items[1] = selected
        elseif type(selected) == "table" and type(selected.items) == "table" then
            for itemIndex = 2, #selected.items do items[#items + 1] = selected.items[itemIndex] end
        end
        local current = #items > 0
        for _, item in ipairs(items) do
            local row = state.rowsByItem[item]
            if not row or item:getID() ~= row.itemId or item:getContainer() ~= row.source then
                current = false
                break
            end
        end
        if not current then
            pane.selected[index] = nil
            selectionChanged = true
        end
    end
    if selectionChanged then
        local now = getTimestampMs and getTimestampMs() or 0
        state.selectionChangedUntil = now + 1800
    end
    for index, value in ipairs(pane.items or {}) do
        if not instanceof(value, "InventoryItem") and pane.selected[index] == nil and not pane.collapsed[value.name] then
            local allSelected = true
            for itemIndex = 2, #value.items do
                if pane.selected[index + itemIndex - 1] == nil then allSelected = false; break end
            end
            if allSelected then pane.selected[index] = value end
        end
    end

    if ISMouseDrag.dragging and ISMouseDrag.draggingFocus == pane and not isMouseButtonDown(0) then
        local payload = ISMouseDrag.dragging
        local batch = Transfer.getDragBatch(payload)
        local mouseX, mouseY = getMouseX(), getMouseY()
        local uiList = UIManager.getUI()
        local overUI = false
        for index = 0, uiList:size() - 1 do
            if uiList:get(index):isPointOver(mouseX, mouseY) then overUI = true; break end
        end
        local tutorial = getCore():isTutorial()
        if tutorial then
            local sourceCleanup = state.mouseUpOriginal
            local cleanupOk, cleanupError = true, nil
            if type(sourceCleanup) == "function" then
                cleanupOk, cleanupError = pcall(sourceCleanup, pane, 0, 0)
            end
            pane.inventoryPage.selectedSqDrop = nil
            pane.inventoryPage.render3DItems = {}
            pane.dragging = nil
            if type(sourceCleanup) ~= "function" or not cleanupOk then
                pane.draggedItems:reset()
            end
            ISMouseDrag.dragging, ISMouseDrag.draggingFocus = nil, nil
            Transfer.finishDrag(payload)
            state.pendingRefresh, state.dirty = true, true
            if not cleanupOk then error(cleanupError, 0) end
            return
        end
        local vehicle = playerObj:getVehicle()
        local vehicleAllowsFloor = vehicle == nil
        if vehicle then
            local seat = vehicle:getSeat(playerObj)
            local door = vehicle:getPassengerDoor(seat)
            local windowPart = VehicleUtils.getChildWindow(door)
            if windowPart and (not windowPart:getItemType() or windowPart:getInventoryItem()) then
                local window = windowPart:getWindow()
                vehicleAllowsFloor = not window:isOpenable() or window:isOpen()
            else
                vehicleAllowsFloor = true
            end
        end
        local floorItems, placementItem = {}, nil
        if not overUI and vehicleAllowsFloor then
            for _, item in ipairs(ISInventoryPane.getActualItems(payload)) do
                local record = batch and batch.records[item]
                if record and not (record.kind == "floor" and record.source == record.root) and item:getContainer() == record.source and not item:isFavorite() then
                    if instanceof(item, "Moveable") and not item:CanBeDroppedOnFloor() then
                        placementItem = placementItem or item
                    else
                        floorItems[#floorItems + 1] = item
                    end
                end
            end
            if #floorItems > 0 or placementItem then
                Transfer.withBatch(batch, function()
                    for _, item in ipairs(floorItems) do
                        ISInventoryPaneContextMenu.dropItem(item, pane.player)
                    end
                    if placementItem and #floorItems == 0 then
                        local moveableCursor = ISMoveableCursor:new(playerObj)
                        getCell():setDrag(moveableCursor, moveableCursor.player)
                        moveableCursor:setMoveableMode("place")
                        moveableCursor:tryInitialItem(placementItem)
                    end
                end)
            end
            pane.selected = {}
            getPlayerLoot(pane.player).inventoryPane.selected = {}
            getPlayerInventory(pane.player).inventoryPane.selected = {}
        end
        pane.inventoryPage.selectedSqDrop = nil
        pane.inventoryPage.render3DItems = {}
        pane.dragging = nil
        pane.draggedItems:reset()
        ISMouseDrag.dragging, ISMouseDrag.draggingFocus = nil, nil
        Transfer.finishDrag(payload)
        state.pendingRefresh, state.dirty = true, true
    end
    if pane.draggingMarquis and not isMouseButtonDown(0) then pane.draggingMarquis = false end
    if pane.doController then return end
    local left, right = getPlayerInventory(0), getPlayerLoot(0)
    if not left or not right then return end
    if isCtrlKeyDown() and (isSelectAllPossible(left) or isSelectAllPossible(right)) then getCore():setIsSelectingAll(true)
    else getCore():setIsSelectingAll(false) end
    if isCtrlKeyDown() and isKeyDown(Keyboard.KEY_A) and isSelectAllPossible(pane.parent) then
        table.wipe(pane.selected)
        for index, item in ipairs(pane.items) do pane.selected[index] = item end
    end
end

function Pane.install(page, state)
    if not page or not page.inventoryPane then return false end
    local pane = page.inventoryPane
    if pane.modelusNearbyLootState then pane.modelusNearbyLootState.active = true; return true end
    state.active = true
    pane.modelusNearbyLootState = state
    state.previousMode = pane.mode
    state.refreshOriginal, state.updateOriginal = pane.refreshContainer, pane.update
    local originalRender, originalMode = pane.renderdetails, pane.setMode
    local originalCanPutIn = pane.canPutIn
    local originalMouseDown = pane.onMouseDown
    local originalMouseUp = pane.onMouseUp
    local originalRightMouseUp, originalContext = pane.onRightMouseUp, pane.onContext
    local originalDoubleClick = pane.onMouseDoubleClick
    local originalJoyGrab, originalJoyContext =
        pane.doGrabOnJoypadSelected, pane.doContextOnJoypadSelected
    local originalLootAll = pane.lootAll
    state.renderOriginal, state.modeOriginal, state.canPutInOriginal, state.lootAllOriginal =
        originalRender, originalMode, originalCanPutIn, originalLootAll
    state.mouseDownOriginal, state.rightMouseUpOriginal, state.contextOriginal =
        originalMouseDown, originalRightMouseUp, originalContext
    state.mouseUpOriginal = originalMouseUp
    state.doubleClickOriginal = originalDoubleClick
    state.joyGrabOriginal, state.joyContextOriginal = originalJoyGrab, originalJoyContext
    state.contextButtonOriginals = {}
    for _, button in ipairs({ pane.contextButton1, pane.contextButton2, pane.contextButton3 }) do
        if button and type(button.onclick) == "function" then
            local originalClick = button.onclick
            state.contextButtonOriginals[button] = originalClick
            button.onclick = function(target, ...)
                local current = pane.modelusNearbyLootState
                if not current or not current.active then return originalClick(target, ...) end
                local operand = pane.items and pane.items[pane.buttonOption]
                return runForOperand(pane, operand, function(...)
                    return originalClick(target, ...)
                end, ...)
            end
        end
    end
    pane.refreshContainer = refreshContainer
    pane.update = update
    pane.renderdetails = function(self, doDragged)
        local current = self.modelusNearbyLootState
        if current and current.active then
            local now = getTimestampMs and getTimestampMs() or 0
            if current.dirty or not current.lastScan or now - current.lastScan >= 500 then Pane.refreshModel(self) end
            if (current.populationPending or current.pendingRefresh) and not dragActive(self) then
                current.pendingRefresh, current.populationPending = false, false
                refreshContainer(self)
            end
            self.inventory:setDrawDirty(false)
        end
        local result = pack(originalRender(self, doDragged))
        current = self.modelusNearbyLootState
        if current and current.active and doDragged == false and type(self.drawText) == "function" then
            local now = getTimestampMs and getTimestampMs() or 0
            local message
            if current.selectionChangedUntil and now < current.selectionChangedUntil then
                message = getText("IGUI_ModelusNearbyLootSelectionChanged")
            elseif self.itemslist and #self.itemslist == 0 then
                message = getText(current.available
                    and "IGUI_ModelusNearbyLootEmpty" or "IGUI_ModelusNearbyLootUnavailable")
            end
            if message then
                self:drawText(message, 8, self.headerHgt + 4, 0.75, 0.75, 0.75, 1, self.font)
            end
        end
        return unpackValues(result, 1, result.n)
    end
    pane.setMode = function(self, mode, ...)
        if self.modelusNearbyLootState and self.modelusNearbyLootState.active then mode = "details" end
        return originalMode(self, mode, ...)
    end
    pane.canPutIn = function(self, ...)
        if self.modelusNearbyLootState and self.modelusNearbyLootState.active then return false end
        return self.modelusNearbyLootState.canPutInOriginal(self, ...)
    end
    pane.lootAll = function(self, ...)
        local current = self.modelusNearbyLootState
        if not current or not current.active then
            if type(originalLootAll) == "function" then return originalLootAll(self, ...) end
            return
        end
        local player = current.player
        local playerPage = getPlayerInventory(self.player)
        local playerInventory = playerPage and playerPage.inventory
        if not player or not playerInventory or type(current.rows) ~= "table" then return false end
        local items, allItems, heavyItem = {}, {}, nil
        for _, row in ipairs(current.rows) do
            local item = row.item
            if item then
                allItems[#allItems + 1] = item
                if not item:isUnwanted(player) then
                    if isForceDropHeavyItem(item) then
                        heavyItem = item
                    else
                        items[#items + 1] = item
                    end
                end
            end
        end
        local batch = Transfer.capture(player, allItems, current.rowsByItem)
        if not batch then return false end
        return Transfer.withBatch(batch, function()
            if heavyItem and #allItems == 1 then
                ISInventoryPaneContextMenu.equipHeavyItem(player, heavyItem)
            else
                self:transferItemsByWeight(items, playerInventory)
            end
            self.selected = {}
            getPlayerLoot(self.player).inventoryPane.selected = {}
            playerPage.inventoryPane.selected = {}
            return true
        end)
    end
    pane.onMouseDown = function(self, ...)
        local result = originalMouseDown(self, ...)
        if self.modelusNearbyLootState and self.modelusNearbyLootState.active and ISMouseDrag.dragging then
            Transfer.captureDrag(self, ISMouseDrag.dragging)
        end
        return result
    end
    pane.onRightMouseUp = function(self, ...)
        if self.modelusNearbyLootState and self.modelusNearbyLootState.active
                and type(originalRightMouseUp) == "function" then
            return Transfer.withMenuOrigin(self, originalRightMouseUp, self, ...)
        end
        if type(originalRightMouseUp) == "function" then return originalRightMouseUp(self, ...) end
    end
    pane.onContext = function(self, ...)
        if self.modelusNearbyLootState and self.modelusNearbyLootState.active then
            local operand = self.items and self.items[self.buttonOption]
            return runForOperand(self, operand, function(...)
                return originalContext(self, ...)
            end, ...)
        end
        if type(originalContext) == "function" then return originalContext(self, ...) end
    end
    pane.onMouseDoubleClick = function(self, x, y, ...)
        local current = self.modelusNearbyLootState
        if not current or not current.active or type(originalDoubleClick) ~= "function" then
            if type(originalDoubleClick) == "function" then return originalDoubleClick(self, x, y, ...) end
            return
        end
        local operand = self.items and self.items[self.mouseOverOption]
        if type(operand) == "table" and type(operand.items) == "table" and x < self.column2 then
            return originalDoubleClick(self, x, y, ...)
        end
        return runForOperand(self, operand, function(...)
            return originalDoubleClick(self, ...)
        end, x, y, ...)
    end
    pane.doGrabOnJoypadSelected = function(self, ...)
        local current = self.modelusNearbyLootState
        if not current or not current.active or type(originalJoyGrab) ~= "function" then
            if type(originalJoyGrab) == "function" then return originalJoyGrab(self, ...) end
            return
        end
        local operand = self.joyselection ~= nil and self.items[self.joyselection + 1] or nil
        return runForOperand(self, operand, function(...)
            return originalJoyGrab(self, ...)
        end, ...)
    end
    pane.doContextOnJoypadSelected = function(self, ...)
        if self.modelusNearbyLootState and self.modelusNearbyLootState.active
                and type(originalJoyContext) == "function" then
            return Transfer.withMenuOrigin(self, originalJoyContext, self, ...)
        end
        if type(originalJoyContext) == "function" then return originalJoyContext(self, ...) end
    end
    return Pane.refreshModel(pane)
end

function Pane.deactivate(page)
    local pane = page and page.inventoryPane
    local state = pane and pane.modelusNearbyLootState
    if not state then return false end
    state.active = false
    pane.refreshContainer = state.refreshOriginal
    pane.update = state.updateOriginal
    pane.renderdetails = state.renderOriginal
    pane.setMode = state.modeOriginal
    pane.canPutIn = state.canPutInOriginal
    pane.onMouseDown = state.mouseDownOriginal
    pane.lootAll = state.lootAllOriginal
    pane.onRightMouseUp = state.rightMouseUpOriginal
    pane.onContext = state.contextOriginal
    pane.onMouseDoubleClick = state.doubleClickOriginal
    pane.doGrabOnJoypadSelected = state.joyGrabOriginal
    pane.doContextOnJoypadSelected = state.joyContextOriginal
    for button, callback in pairs(state.contextButtonOriginals or {}) do button.onclick = callback end
    if type(state.modeOriginal) == "function" then state.modeOriginal(pane, state.previousMode or "details") end
    pane.modelusNearbyLootState = nil
    return true
end

return Pane
