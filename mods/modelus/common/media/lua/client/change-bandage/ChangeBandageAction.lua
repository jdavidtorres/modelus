require "TimedActions/ISApplyBandage"

local Policy = require "change-bandage/ChangeBandagePolicy"
local Lists = require "modelus-core/Lists"
ModelusChangeBandageAction = ISApplyBandage:derive("ModelusChangeBandageAction")
local Action = ModelusChangeBandageAction

local function containsIdentity(list, expected)
    if not list then return false end
    if type(list.contains) == "function" then return list:contains(expected) end
    return Lists.containsArray(list, expected)
end

local function localOperation(operation)
    if not operation or operation.armed ~= true then return false end
    local doctor, patient = operation.doctor, operation.patient
    if doctor == nil or doctor ~= patient or isClient() or isServer()
            or getSpecificPlayer(0) ~= patient or not patient:isLocalPlayer() then return false end
    local parts = patient:getBodyDamage():getBodyParts()
    if not containsIdentity(parts, operation.bodyPart) then return false end
    if not Policy.hasTreatableCondition(operation.bodyPart) then return false end
    local inventory = doctor:getInventory()
    if not inventory:contains(operation.item) or not Policy.isMaterial(operation.item) then return false end
    return inventory
end

local function validFor(operation, doIt)
    local inventory = localOperation(operation)
    if not inventory then return false end
    if doIt then return not operation.bodyPart:bandaged() end
    return operation.bodyPart:bandaged()
end

function Action:new(operation, doIt)
    local doctor, patient, bodyPart = operation.doctor, operation.patient, operation.bodyPart
    local o = ISApplyBandage.new(self, doctor, patient, doIt and operation.item or nil, bodyPart, doIt)
    setmetatable(o, self)
    self.__index = self
    o.modelusOperation = operation
    o.modelusItem = operation.item
    o.modelusDoIt = doIt
    return o
end

function Action:isValid()
    return validFor(self.modelusOperation, self.modelusDoIt) and ISApplyBandage.isValid(self)
end

function Action:isValidStart()
    return ISApplyBandage.isValidStart(self) and self:isValid()
end

function Action:complete()
    if not validFor(self.modelusOperation, self.modelusDoIt) then return false end
    return ISApplyBandage.complete(self)
end

return Action
