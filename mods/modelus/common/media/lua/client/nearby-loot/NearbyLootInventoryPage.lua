local CoreDiagnostics = require "modelus-core/Diagnostics"
require "nearby-loot/NearbyLootPane"
require "nearby-loot/NearbyLootTransfer"
require "ISUI/InventoryWindow/Handlers/TransferAll"
require "ISUI/InventoryWindow/Handlers/TransferSameType"

ModelusNearbyLootInventoryPage = ModelusNearbyLootInventoryPage or {}
local Integration = ModelusNearbyLootInventoryPage
local Transfer = ModelusNearbyLootTransfer
local installed = false
local diagnosticLogged = false
local rejectedDrags = setmetatable({}, { __mode = "k" })
local Varargs = require "modelus-core/Varargs"
local pack, unpackValues = Varargs.pack, Varargs.unpack

local Tables = require "modelus-core/Tables"

local function playerPage(page)
    return page and page.player == 0 and not page.onCharacter and page.inventoryPane ~= nil
end

local function makeState(page)
    return {
        player = getSpecificPlayer(0), active = true, dirty = true, rows = nil,
        rowsByItem = {}, square = page.modelusNearbySquare,
    }
end

local function activeRightPage()
    return type(getPlayerLoot) == "function" and getPlayerLoot(0) or nil
end

local function guardMenuOptions(menu, batch, putCallbacks, visited)
    if not menu or visited[menu] then return end
    visited[menu] = true
    for _, option in ipairs(menu.options or {}) do
        if putCallbacks and putCallbacks[option.onSelect] then option.notAvailable = true end
        local original = option.onSelect
        if batch and type(original) == "function" and not option.modelusNearbyWrapped then
            option.modelusNearbyWrapped = true
            option.onSelect = function(target, ...)
                local args = pack(...)
                return Transfer.withBatch(batch, function()
                    return original(target, unpackValues(args, 1, args.n))
                end)
            end
        end
        if option.subOption and type(menu.getSubMenu) == "function" then
            guardMenuOptions(menu:getSubMenu(option.subOption), batch, putCallbacks, visited)
        end
    end
end

function Integration.isActive(page)
    return page and page.modelusNearbyLootState ~= nil and page.modelusNearbyLootState.active == true
end

function Integration.isAggregateDropTarget(page)
    local x, y = getMouseX(), getMouseY()
    local square = page and page.modelusNearbySquare
    local pageVisible = not page or type(page.isVisible) ~= "function" or page:isVisible()
    local panel = page and page.containerButtonPanel
    if pageVisible and square and square:getIsVisible() and square:isPointOver(x, y)
            and (not panel or panel:isPointOver(x, y)) then return true end
    return pageVisible and not (page and page.isCollapsed)
        and Integration.isActive(page) and page.inventoryPane:isMouseOver()
end

function Integration.rejectDrag(page)
    local dragging = ISMouseDrag and ISMouseDrag.dragging
    if not dragging then return false end
    local focus = ISMouseDrag.draggingFocus
    if rejectedDrags[dragging] then return true end
    rejectedDrags[dragging] = true
    local helpers = {}
    if focus then
        if focus.draggedItems then helpers[focus.draggedItems] = true end
        if focus.inventoryPane and focus.inventoryPane.draggedItems then
            helpers[focus.inventoryPane.draggedItems] = true
        end
        if focus.inventoryPage then
            focus.inventoryPage.selectedSqDrop = nil
            focus.inventoryPage.render3DItems = {}
        end
        focus.dragging = nil
        focus.draggingMarquis = false
    end
    ISMouseDrag.dragging, ISMouseDrag.draggingFocus = nil, nil
    if page then
        page.selectedSqDrop = nil
        page.render3DItems = {}
        if page.modelusNearbySquare then page.modelusNearbySquare.pressed = false end
    end
    local sourceCleaned = false
    local nativePaneMouseUp = Integration.nativePaneMouseUp
    if focus and type(nativePaneMouseUp) == "function" then
        local ok = pcall(nativePaneMouseUp, focus, 0, 0)
        sourceCleaned = ok
    end
    for helper in pairs(helpers) do
        local staleItems = type(helper.items) == "table" and Tables.hasEntries(helper.items)
        local stalePreview = type(helper.itemNotOK) == "table" and Tables.hasEntries(helper.itemNotOK)
        if (not sourceCleaned or staleItems or stalePreview) and type(helper.reset) == "function" then
            pcall(helper.reset, helper)
        end
    end
    if focus and focus.parent and focus.parent.modelusNearbySquare then
        focus.parent.modelusNearbySquare.pressed = false
    end
    if dragging then Transfer.finishDrag(dragging) end
    if page then page.modelusNearbyConsumedRelease = true end
    return true
end

function Integration.attach(page)
    if not playerPage(page) then return false end
    if page.modelusNearbySquare then return true end
    local size = page.buttonSize
    local square = ISButton:new(0, 0, size, size, "N", page, function() Integration.activate(page, getSpecificPlayer(0)) end)
    square:initialise()
    square.tooltip = getText("IGUI_ModelusNearbyLootSelectorTooltip")
    square:setVisible(true)
    local nativePrerender = page.prerender
    local nativeDrawTextRight = page.drawTextRight
    if type(nativePrerender) == "function" and type(nativeDrawTextRight) == "function" then
        page.drawTextRight = function(self, text, ...)
            local state = self.modelusNearbyLootState
            if state and state.active and state.drawingNearbyHeader
                    and text ~= getText("IGUI_ModelusNearbyLootTitle") then return end
            return nativeDrawTextRight(self, text, ...)
        end
        page.prerender = function(self, ...)
            local state = self.modelusNearbyLootState
            if state and state.active then state.drawingNearbyHeader = true end
            local result = pack(pcall(nativePrerender, self, ...))
            if state and state.active then state.drawingNearbyHeader = false end
            if not result[1] then error(result[2], 0) end
            return unpackValues(result, 1, result.n)
        end
        page.modelusNearbyNativePrerender = nativePrerender
        page.modelusNearbyNativeDrawTextRight = nativeDrawTextRight
    end
    local nativeMouseUp = square.onMouseUp
    local nativeMouseDown = square.onMouseDown
    square.onMouseDown = function(self, ...)
        page.modelusNearbyConsumedRelease = nil
        return nativeMouseDown(self, ...)
    end
    square.onMouseUp = function(self, x, y)
        if Integration.rejectDrag(page) then
            self.pressed = false
            return true
        end
        if page.modelusNearbyConsumedRelease then
            self.pressed = false
            return true
        end
        return nativeMouseUp(self, x, y)
    end
    page.containerButtonPanel:addChild(square)
    page.modelusNearbySquare = square
    page.modelusNearbyMaintenanceDepth = 0
    Integration.syncLayout(page)
    return true
end

function Integration.syncLayout(page)
    local square = page and page.modelusNearbySquare
    if not square then return false end
    local size = page.buttonSize
    square:setX(0)
    square:setY(#(page.backpacks or {}) * size - 1)
    square:setWidth(size)
    square:setHeight(size)
    square:setVisible(true)
    page.containerButtonPanel:setScrollHeight(math.max(page.containerButtonPanel:getHeight(),
        square:getY() + size))
    if Integration.isActive(page) then
        for _, button in ipairs(page.backpacks or {}) do
            if button.setBackgroundRGBA then button:setBackgroundRGBA(0.0, 0.0, 0.0, 0.0) end
        end
        square:setBackgroundRGBA(0.7, 0.7, 0.7, 1.0)
        page.selectedButton = square
        page.title = getText("IGUI_ModelusNearbyLootTitle")
    else
        square:setBackgroundRGBA(0.0, 0.0, 0.0, 0.0)
        if page.selectedButton == square then
            for _, button in ipairs(page.backpacks or {}) do
                if button.inventory == page.inventory then
                    page.selectedButton = button
                    if button.setBackgroundRGBA then button:setBackgroundRGBA(0.7, 0.7, 0.7, 1.0) end
                    page.title = button.name
                    break
                end
            end
        end
    end
    return true
end

function Integration.activate(page, player)
    if not playerPage(page) or player ~= getSpecificPlayer(0) then return nil end
    if not Integration.attach(page) then return nil end
    local floor = ISInventoryPage.GetFloorContainer(0)
    if not floor or floor:getType() ~= "floor" then return nil end
    local state = page.modelusNearbyLootState or makeState(page)
    state.player, state.active, state.floor = player, true, floor
    page.modelusNearbyLootState = state
    page.lastinventory = page.inventory
    page.inventory, page.inventoryPane.inventory = floor, floor
    local ok = ModelusNearbyLootPane.install(page, state)
    state.active = ok == true
    if not state.active then return nil end
    page.isCollapsed = false
    page:setVisible(true)
    if page.clearMaxDrawHeight then page:clearMaxDrawHeight() end
    page.collapseCounter = 0
    page.modelusNearbySquare:setEnable(true)
    page.inventoryPane:setMode("details")
    Integration.syncLayout(page)
    return page.inventoryPane
end

function Integration.deactivate(page)
    if not Integration.isActive(page) then return false end
    local state = page.modelusNearbyLootState
    ModelusNearbyLootPane.deactivate(page)
    state.active = false
    page.modelusNearbyLootState = nil
    page.modelusNearbySquare:setEnable(true)
    Integration.syncLayout(page)
    return true
end

function Integration.onContainerUpdate()
    local pages = { getPlayerInventory(0), getPlayerLoot(0) }
    for _, page in ipairs(pages) do
        if Integration.isActive(page) then page.modelusNearbyLootState.dirty = true end
    end
end

function Integration.install(controller)
    if installed then return true end
    if type(ISInventoryPage) ~= "table" or type(ISInventoryPage.createChildren) ~= "function"
            or type(ISInventoryPage.refreshBackpacks) ~= "function" then
        if not diagnosticLogged then
            diagnosticLogged = true
            CoreDiagnostics.writeLine("[Modelus][NearbyLoot] native inventory page integration unavailable")
        end
        return false
    end
    local nativeCreate, nativeRefresh, nativeUpdate, nativeContainerSizeChanged =
        ISInventoryPage.createChildren, ISInventoryPage.refreshBackpacks, ISInventoryPage.update,
        ISInventoryPage.onInventoryContainerSizeChanged
    ISInventoryPage.createChildren = function(page, ...)
        local result = nativeCreate(page, ...)
        Integration.attach(page)
        return result
    end
    ISInventoryPage.refreshBackpacks = function(page, ...)
        local result = nativeRefresh(page, ...)
        Integration.syncLayout(page)
        if Integration.isActive(page) then
            page.inventory, page.inventoryPane.inventory = page.modelusNearbyLootState.floor,
                page.modelusNearbyLootState.floor
        end
        return result
    end
    ISInventoryPage.update = function(page, ...)
        local result = nativeUpdate(page, ...)
        Integration.syncLayout(page)
        if Integration.isActive(page) then
            page.inventory, page.inventoryPane.inventory = page.modelusNearbyLootState.floor,
                page.modelusNearbyLootState.floor
            page.title = getText("IGUI_ModelusNearbyLootTitle")
        end
        return result
    end
    if type(nativeContainerSizeChanged) == "function" then
        ISInventoryPage.onInventoryContainerSizeChanged = function(page, ...)
            local result = pack(nativeContainerSizeChanged(page, ...))
            Integration.syncLayout(page)
            if Integration.isActive(page) then
                page.inventory, page.inventoryPane.inventory = page.modelusNearbyLootState.floor,
                    page.modelusNearbyLootState.floor
                page.title = getText("IGUI_ModelusNearbyLootTitle")
            end
            return unpackValues(result, 1, result.n)
        end
    end
    if type(ISInventoryPage.selectContainer) == "function" then
        local nativeSelectContainer = ISInventoryPage.selectContainer
        ISInventoryPage.selectContainer = function(page, button, ...)
            if button == page.modelusNearbySquare then return Integration.activate(page, getSpecificPlayer(0)) end
            Integration.deactivate(page)
            return nativeSelectContainer(page, button, ...)
        end
    end
    if type(ISInventoryPage.selectButtonForContainer) == "function" then
        local nativeSelectButton = ISInventoryPage.selectButtonForContainer
        ISInventoryPage.selectButtonForContainer = function(page, container, ...)
            if Integration.isActive(page) then return end
            return nativeSelectButton(page, container, ...)
        end
    end
    if type(ISInventoryPage.onMouseWheel) == "function" then
        local nativeWheel = ISInventoryPage.onMouseWheel
        ISInventoryPage.onMouseWheel = function(page, delta, ...)
            if not playerPage(page) or (page:getMouseX() < page:getWidth() - page.buttonSize
                    and not page:isCycleContainerKeyDown()) then
                return nativeWheel(page, delta, ...)
            end
            local now = getTimestampMs()
            page.lastMouseWheelMS = page.lastMouseWheelMS or 0
            local wrap = (page.containerButtonPanel.height > page.containerButtonPanel:getScrollHeight())
                or (now - page.lastMouseWheelMS > 750)
            page.lastMouseWheelMS = now
            local current = page:getCurrentBackpackIndex()
            local count = #(page.backpacks or {})
            local active = Integration.isActive(page)
            local player = getSpecificPlayer(page.player)
            local function selectPhysical(index)
                local button = page.backpacks[index]
                if not button then return false end
                page:selectContainer(button)
                return true
            end
            if active then
                if delta < 0 then
                    for index = count, 1, -1 do
                        local button = page.backpacks[index]
                        if button and button.inventory and not button.inventory:isLockedToCharacter(player) then
                            return selectPhysical(index)
                        end
                    end
                elseif wrap then
                    for index = 1, count do
                        local button = page.backpacks[index]
                        if button and button.inventory and not button.inventory:isLockedToCharacter(player) then
                            return selectPhysical(index)
                        end
                    end
                end
                return true
            end
            if delta < 0 and current == 1 and wrap then
                Integration.activate(page, player)
                return true
            end
            local unlocked = delta < 0 and page:prevUnlockedContainer(current, wrap)
                or page:nextUnlockedContainer(current, wrap)
            if unlocked ~= -1 and selectPhysical(unlocked) then return true end
            if delta > 0 and current == count and wrap then
                Integration.activate(page, player)
                return true
            end
            return true
        end
    end
    if type(ISInventoryPage.setForceSelectedContainer) == "function" then
        local nativeForceSelect = ISInventoryPage.setForceSelectedContainer
        ISInventoryPage.setForceSelectedContainer = function(page, container, ...)
            if Integration.isActive(page) then return end
            return nativeForceSelect(page, container, ...)
        end
    end
    if type(ISLootWindowContainerControls) == "table"
            and type(ISLootWindowContainerControls.getDisplayedContainer) == "function" then
        local nativeDisplayedContainer = ISLootWindowContainerControls.getDisplayedContainer
        ISLootWindowContainerControls.getDisplayedContainer = function(controls, ...)
            if Integration.isActive(controls and controls.lootWindow) then return nil end
            return nativeDisplayedContainer(controls, ...)
        end
    end
    if type(ISInventoryPane) == "table" and type(ISInventoryPane.onMouseUp) == "function" then
        local nativePaneMouseUp = ISInventoryPane.onMouseUp
        Integration.nativePaneMouseUp = nativePaneMouseUp
        ISInventoryPane.onMouseUp = function(pane, ...)
            local page = activeRightPage()
            if Integration.isAggregateDropTarget(page) then
                Integration.rejectDrag(page)
                return true
            end
            local payload = ISMouseDrag and ISMouseDrag.dragging
            local source = ISMouseDrag and ISMouseDrag.draggingFocus
            local state = source and source.modelusNearbyLootState
            local batch = payload and Transfer.getDragBatch(payload)
            if batch then
                local args = pack(...)
                local callbackRan = false
                local result = pack(Transfer.withBatch(batch, function()
                    callbackRan = true
                    return nativePaneMouseUp(pane, unpackValues(args, 1, args.n))
                end))
                if not callbackRan then
                    Integration.rejectDrag(page)
                    return true
                end
                return unpackValues(result, 1, result.n)
            elseif state and state.active and payload then
                Integration.rejectDrag(page)
                return true
            end
            return nativePaneMouseUp(pane, ...)
        end
    end
    if type(ISInventoryPage.dropItemsInContainer) == "function" then
        local nativeDropItems = ISInventoryPage.dropItemsInContainer
        ISInventoryPage.dropItemsInContainer = function(page, button, ...)
            if button == page.modelusNearbySquare then
                Integration.rejectDrag(page)
                return false
            end
            local payload = ISMouseDrag and ISMouseDrag.dragging
            local source = ISMouseDrag and ISMouseDrag.draggingFocus
            local state = source and source.modelusNearbyLootState
            local batch = payload and Transfer.getDragBatch(payload)
            if batch then
                local args = pack(...)
                local callbackRan = false
                local result = pack(Transfer.withBatch(batch, function()
                    callbackRan = true
                    return nativeDropItems(page, button, unpackValues(args, 1, args.n))
                end))
                if not callbackRan then
                    Integration.rejectDrag(page)
                    return false
                end
                return unpackValues(result, 1, result.n)
            elseif state and state.active and payload then
                Integration.rejectDrag(page)
                return false
            end
            return nativeDropItems(page, button, ...)
        end
    end
    if type(ISInventoryPane) == "table" and type(ISInventoryPane.transferAll) == "function" then
        local nativeTransferAll = ISInventoryPane.transferAll
        ISInventoryPane.transferAll = function(pane, ...)
            if Integration.isActive(activeRightPage()) then return false end
            return nativeTransferAll(pane, ...)
        end
    end
    local transferAllHandler = ISInventoryWindowControlHandler_TransferAll
    if type(transferAllHandler) == "table" then
        local nativeVisible, nativePerform = transferAllHandler.shouldBeVisible, transferAllHandler.perform
        transferAllHandler.shouldBeVisible = function(handler, ...)
            if Integration.isActive(activeRightPage()) then return false end
            return nativeVisible(handler, ...)
        end
        transferAllHandler.perform = function(handler, ...)
            if Integration.isActive(activeRightPage()) then return false end
            return nativePerform(handler, ...)
        end
    end
    local sameTypeHandler = ISInventoryWindowControlHandler_TransferSameType
    if type(sameTypeHandler) == "table" then
        local nativeVisible, nativePerform, nativeItems =
            sameTypeHandler.shouldBeVisible, sameTypeHandler.perform, sameTypeHandler.getItemsToTransfer
        sameTypeHandler.shouldBeVisible = function(handler, ...)
            if Integration.isActive(activeRightPage()) then return false end
            return nativeVisible(handler, ...)
        end
        sameTypeHandler.perform = function(handler, ...)
            if Integration.isActive(activeRightPage()) then return false end
            return nativePerform(handler, ...)
        end
        sameTypeHandler.getItemsToTransfer = function(handler, ...)
            if Integration.isActive(activeRightPage()) then return {}, {} end
            return nativeItems(handler, ...)
        end
    end
    if type(ISInventoryPaneContextMenu) == "table" and type(ISInventoryPaneContextMenu.onPutItems) == "function" then
        local nativePutItems = ISInventoryPaneContextMenu.onPutItems
        local nativeCreateMenu = ISInventoryPaneContextMenu.createMenu
        ISInventoryPaneContextMenu.onPutItems = function(...)
            if Integration.isActive(activeRightPage()) then return false end
            return nativePutItems(...)
        end
        if type(nativeCreateMenu) == "function" then
        ISInventoryPaneContextMenu.createMenu = function(...)
                local args = pack(...)
                local menu = nativeCreateMenu(unpackValues(args, 1, args.n))
                local page = activeRightPage()
                local state = page and page.modelusNearbyLootState
                local batch
                if state and state.active and Transfer.menuOrigin == page.inventoryPane then
                    batch = Transfer.capture(state.player, args[3], state.rowsByItem)
                end
                guardMenuOptions(menu, batch, state and state.active
                    and { [nativePutItems] = true, [ISInventoryPaneContextMenu.onPutItems] = true }
                    or nil, {})
                return menu
            end
        end
    end
    if type(ISInventoryPaneDraggedItems) == "table" then
        if type(ISInventoryPaneDraggedItems.getDropContainer) == "function" then
            local nativeGetDropContainer = ISInventoryPaneDraggedItems.getDropContainer
            ISInventoryPaneDraggedItems.getDropContainer = function(helper, ...)
                local page = activeRightPage()
                if Integration.isAggregateDropTarget(page) then return nil, "modelus-nearby-rejected" end
                return nativeGetDropContainer(helper, ...)
            end
        end
        if type(ISInventoryPaneDraggedItems.update) == "function" then
            local nativeDraggedUpdate = ISInventoryPaneDraggedItems.update
            ISInventoryPaneDraggedItems.update = function(helper, ...)
                local result = pack(nativeDraggedUpdate(helper, ...))
                local page = activeRightPage()
                if Integration.isAggregateDropTarget(page) then
                    helper.itemNotOK = helper.itemNotOK or {}
                    for _, item in ipairs(helper.items or {}) do helper.itemNotOK[item] = true end
                end
                return unpackValues(result, 1, result.n)
            end
        end
    end
    if Events and Events.OnContainerUpdate then Events.OnContainerUpdate.Add(Integration.onContainerUpdate) end
    installed = true
    return true
end

return Integration
