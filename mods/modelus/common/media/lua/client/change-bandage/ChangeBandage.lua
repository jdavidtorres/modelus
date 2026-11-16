require "XpSystem/ISUI/ISHealthPanel"
require "ISUI/ISInventoryPaneContextMenu"
require "TimedActions/ISInventoryTransferUtil"

local Policy = require "change-bandage/ChangeBandagePolicy"
local GuardedAction = require "change-bandage/ChangeBandageAction"
local Lists = require "modelus-core/Lists"
ModelusChangeBandage = ModelusChangeBandage or {}
local ChangeBandage = ModelusChangeBandage

local function listContains(list, expected)
    return Lists.contains(list, expected)
end

local function eligibleRequest(request)
    local panel, patient, bodyPart = request.panel, request.patient, request.bodyPart
    if not panel or not patient or panel.character ~= patient or panel.otherPlayer ~= nil
            and panel.otherPlayer ~= patient or panel.blockingMessage or isClient() or isServer()
            or getSpecificPlayer(0) ~= patient or not patient:isLocalPlayer() then return false end
    if not listContains(patient:getBodyDamage():getBodyParts(), bodyPart)
            or not Policy.hasTreatableCondition(bodyPart) or not bodyPart:bandaged() then return false end
    return not ISHealthPanel.DidPatientMove(patient, patient, request.x, request.y)
end

local function newOperation(request, fullType)
    if not eligibleRequest(request) then return nil end
    local doctor = request.doctor
    local items = Policy.scan(ISInventoryPaneContextMenu.getContainers(doctor))
    local item = Policy.firstOfType(items, fullType)
    if not item then return nil end
    return {
        doctor = doctor,
        patient = request.patient,
        bodyPart = request.bodyPart,
        item = item,
        armed = false,
    }
end

local Handler = {}
Handler.__index = Handler

function Handler:isValid(fullType)
    if not eligibleRequest(self.request) then return false end
    local items = Policy.scan(ISInventoryPaneContextMenu.getContainers(self.request.doctor))
    return Policy.firstOfType(items, fullType) ~= nil
end

function Handler:perform(previousAction, fullType)
    local operation = newOperation(self.request, fullType)
    if not operation then return end

    local predecessor = previousAction
    local source = operation.item:getContainer()
    local root = operation.doctor:getInventory()
    local transfer
    if source ~= root then
        transfer = ISInventoryTransferUtil.newInventoryTransferAction(operation.doctor, operation.item, source, root)
    end

    local removal = GuardedAction:new(operation, false)
    local application = GuardedAction:new(operation, true)
    local function insert(anchor, action)
        local queue, inserted = ISTimedActionQueue.addAfter(anchor, action)
        if not queue or inserted ~= action then return false end
        predecessor = action
        return true
    end

    if transfer then
        if not insert(predecessor, transfer) then return end
    end
    if not insert(predecessor, removal) then return end
    if not insert(predecessor, application) then return end
    operation.armed = true
end

function ChangeBandage.onSelect(request, fullType)
    local handler = setmetatable({ request = request }, Handler)
    if not handler:isValid(fullType) then return false end
    local action = HealthPanelAction:new(request.doctor, handler, fullType)
    return ISTimedActionQueue.add(action) ~= nil
end

function ChangeBandage.appendMenu(panel, bodyPart)
    if not bodyPart or not bodyPart:bandaged() or not Policy.hasTreatableCondition(bodyPart) then return end
    local patient = panel.character
    if not patient or panel.blockingMessage or (panel.otherPlayer and panel.otherPlayer ~= patient)
            or isClient() or isServer() or getSpecificPlayer(0) ~= patient or not patient:isLocalPlayer() then return end

    local containers = ISInventoryPaneContextMenu.getContainers(patient)
    local items = Policy.scan(containers)
    local groups = Policy.group(items)
    if #groups == 0 then return end

    local playerNum = patient:getPlayerNum()
    local context = getPlayerContextMenu(playerNum)
    if not context then return end
    local option = context:addOption(getText("ContextMenu_ModelusChangeBandage"), nil)
    local submenu = context:getNew(context)
    context:addSubMenu(option, submenu)
    local request = {
        panel = panel,
        patient = patient,
        doctor = patient,
        bodyPart = bodyPart,
        x = patient:getX(),
        y = patient:getY(),
    }
    for _, group in ipairs(groups) do
        local selectedType = group.fullType
        local child = submenu:addOption(group.item:getName(), request, ChangeBandage.onSelect, selectedType)
        child.itemForTexture = group.item
    end
end

function ChangeBandage.install()
    local panel = ISHealthPanel
    if panel.modelusChangeBandageInstalled then return true end
    if type(panel.doBodyPartContextMenu) ~= "function" then return false end
    local original = panel.doBodyPartContextMenu
    panel.doBodyPartContextMenu = function(self, bodyPart, ...)
        local result = original(self, bodyPart, ...)
        if not self.blockingMessage then ChangeBandage.appendMenu(self, bodyPart) end
        return result
    end
    panel.modelusChangeBandageInstalled = true
    return true
end

ChangeBandage.install()
return ChangeBandage
