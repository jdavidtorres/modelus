local Inventory = require "modelus-core/Inventory"
local Transfers = require "modelus-core/InventoryTransfers"
local Actions = {}
local installed = false

local function resolve(hotbar, index, slotType, definition, occupant, item)
    local ok, model = pcall(function()
        if getPlayerHotbar(0) ~= hotbar or not Inventory.isLocalSinglePlayer(hotbar.chr) then return nil end
        local slot = hotbar.availableSlot[index]
        if not slot or slot.slotType ~= slotType or slot.def ~= definition
                or hotbar.attachedItems[index] ~= occupant then return nil end
        local kind = item:getAttachmentType()
        local base = kind and definition.attachments[kind]
        if not base or base == "null" or item:isBroken() or item:getAttachedSlot() ~= -1
                or hotbar:isItemAttached(item) or not hotbar:canBeAttached(slot, item) then return nil end
        if definition.name == "Back" and hotbar.replacements
                and hotbar.replacements[kind] == "null" then return nil end
        return base
    end)
    if ok then return model end
end

local function selectItem(selection)
    local hotbar, origin = selection.hotbar, selection.origin
    local function model()
        return resolve(hotbar, selection.index, selection.slotType, selection.definition,
            selection.occupant, origin.item)
    end
    Transfers.runEquippedAction(hotbar.chr, origin, function() return model() ~= nil end, function()
        local base = model()
        if base then hotbar:attachItem(origin.item, base, selection.index, selection.definition, true) end
    end)
end

local function candidates(hotbar, index)
    local result = {}
    local slot = hotbar and hotbar.availableSlot and hotbar.availableSlot[index]
    if not slot or not Inventory.isLocalSinglePlayer(hotbar.chr) then return result end
    for _, origin in ipairs(Inventory.equippedActionItems(hotbar.chr)) do
        local selection = {hotbar=hotbar, index=index, slotType=slot.slotType,
            definition=slot.def, occupant=hotbar.attachedItems[index], origin=origin}
        if resolve(hotbar, index, selection.slotType, selection.definition, selection.occupant, origin.item) then
            result[#result + 1] = selection
        end
    end
    return result
end

local function label(selection)
    return getText("ContextMenu_ModelusEquippedActionItem",
        selection.origin.item:getDisplayName(), selection.origin.bag:getDisplayName())
end

function Actions.install()
    if installed then return true end
    if type(ISHotbar) ~= "table" or type(ISHotbar.doMenu) ~= "function"
            or type(ISHotbar.onKeyKeepPressed) ~= "function" then return false end
    local nativeMenu, nativeKey = ISHotbar.doMenu, ISHotbar.onKeyKeepPressed
    ISHotbar.doMenu = function(self, index, ...)
        local result = nativeMenu(self, index, ...)
        local ok = pcall(function()
            if self.playerNum ~= 0 or UIManager.getSpeedControls():getCurrentGameSpeed() == 0 then return end
            local entries = candidates(self, index)
            if #entries == 0 then return end
            local context = getPlayerContextMenu(0)
            if not context then return end
            local submenu
            for _, option in ipairs(context.options) do
                if option.name == getText("ContextMenu_Attach") and option.subOption then
                    submenu = context:getSubMenu(option.subOption)
                    break
                end
            end
            if not submenu then
                local option = context:addOption(getText("ContextMenu_Attach"), nil)
                submenu = context:getNew(context)
                context:addSubMenu(option, submenu)
            end
            for _, entry in ipairs(entries) do
                local option = submenu:addOption(label(entry), entry, selectItem)
                option.itemForTexture = entry.origin.item
            end
            context:removeOptionByName(getText("ContextMenu_NoWeaponsAvailable"))
        end)
        return result
    end
    ISHotbar.onKeyKeepPressed = function(key, ...)
        local radial = getPlayerRadialMenu(0)
        local previous = radial and radial.slices
        local result = nativeKey(key, ...)
        pcall(function()
            if not radial or radial ~= getPlayerRadialMenu(0) or previous == radial.slices then return end
            local hotbar = getPlayerHotbar(0)
            local index = hotbar and hotbar:getSlotForKey(key)
            for _, entry in ipairs(candidates(hotbar, index)) do
                radial:addSlice(label(entry), entry.origin.item:getTex(), selectItem, entry)
            end
        end)
        return result
    end
    installed = true
    return true
end

return Actions
