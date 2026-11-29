local Inventory = require "modelus-core/Inventory"
local Numbers = require "modelus-core/Numbers"
local Diagnostics = require "modelus-core/Diagnostics"

local WeaponMaintenance = {}
local warned = {}
local equipAttempted = false
local hitAttempted = false

local function safeItemType(item)
    local ok, value = pcall(function()
        local itemType = item:getFullType()
        return itemType ~= nil and tostring(itemType) or nil
    end)
    if ok then return value end
    return nil
end

local function safeString(value)
    local ok, result = pcall(tostring, value)
    return ok and result or "<unprintable>"
end

local function warnOnce(phase, operation, item, reason)
    local key = phase .. ":" .. operation
    if warned[key] then return end
    warned[key] = true
    local itemType = safeItemType(item)
    local message = "phase=" .. phase .. " operation=" .. operation
        .. (itemType and " item=" .. itemType or "")
        .. " reason=" .. safeString(reason)
    pcall(Diagnostics.log, "BetterCondition", "WARN", message)
end

local function validCondition(value)
    return Numbers.isNonNegativeInteger(value)
end

local function restoreState(item, phase)
    local changes = {}
    local itemType = safeItemType(item)

    local headOk, headFailure = pcall(function()
        local supported = item:hasHeadCondition()
        if type(supported) ~= "boolean" then
            error("hasHeadCondition returned a non-boolean value")
        end
        if not supported then return end

        local current = item:getHeadCondition()
        local maximum = item:getHeadConditionMax()
        if not validCondition(current) or not Numbers.isNonNegativeInteger(maximum)
                or maximum <= 0 then
            error("invalid head condition values")
        end
        if current == maximum then return end

        item:setHeadCondition(maximum)
        local after = item:getHeadCondition()
        if after ~= maximum then error("head condition setter readback mismatch") end
        changes[#changes + 1] = "head=" .. tostring(current) .. "->" .. tostring(after)
    end)
    if not headOk then warnOnce(phase, "head-condition", item, headFailure) end

    local generalOk, generalFailure = pcall(function()
        local current = item:getCondition()
        local maximum = item:getConditionMax()
        local broken = item:isBroken()
        if not validCondition(current) or not Numbers.isNonNegativeInteger(maximum)
                or maximum <= 0 or type(broken) ~= "boolean" then
            error("invalid general condition values")
        end
        if current == maximum and not broken then return end

        item:setCondition(maximum, false)
        local after = item:getCondition()
        local brokenAfter = item:isBroken()
        if after ~= maximum or brokenAfter ~= false then
            error("general condition setter readback mismatch")
        end
        changes[#changes + 1] = "condition=" .. tostring(current) .. "->" .. tostring(after)
            .. (broken and " broken=true->false" or "")
    end)
    if not generalOk then warnOnce(phase, "general-condition", item, generalFailure) end

    if #changes > 0 then
        local prefix = phase == "equip"
            and "Restored condition on equip:"
            or "Restored condition before zombie-hit wear:"
        pcall(Diagnostics.debug, "BetterCondition", prefix
            .. (itemType and " item=" .. itemType or "")
            .. " " .. table.concat(changes, " "))
    end
end

local function isHandWeapon(item)
    return item ~= nil and instanceof(item, "HandWeapon") == true
end

local function installEquipHook()
    if equipAttempted then return end
    equipAttempted = true

    local action = ISEquipWeaponAction
    if action == nil then
        local ok = pcall(require, "TimedActions/ISEquipWeaponAction")
        if not ok then
            warnOnce("install", "equip-registration", nil, "could not load ISEquipWeaponAction")
            return
        end
        action = ISEquipWeaponAction
    end
    if type(action) ~= "table" or type(action.complete) ~= "function" then
        warnOnce("install", "equip-registration", nil, "ISEquipWeaponAction.complete unavailable")
        return
    end

    local originalComplete = action.complete
    local ok, failure = pcall(function()
        action.complete = function(self, ...)
            local result = originalComplete(self, ...)
            if result then
                local workOk, workFailure = pcall(function()
                    if Inventory.isLocalSinglePlayer(self.character)
                            and isHandWeapon(self.item) then
                        restoreState(self.item, "equip")
                    end
                end)
                if not workOk then warnOnce("equip", "guard", self.item, workFailure) end
            end
            return result
        end
    end)
    if not ok then warnOnce("install", "equip-registration", nil, failure) end
end

local function onHitZombie(zombie, wielder, bodyPart, weapon)
    local ok, failure = pcall(function()
        if zombie == nil or weapon == nil or not Inventory.isLocalSinglePlayer(wielder)
                or not isHandWeapon(weapon) then
            return
        end
        if wielder:getPrimaryHandItem() ~= weapon
                or wielder:isActuallyAttackingWithMeleeWeapon() ~= true then
            return
        end
        restoreState(weapon, "zombie-hit")
    end)
    if not ok then warnOnce("zombie-hit", "guard", weapon, failure) end
end

local function installHitHook()
    if hitAttempted then return end
    hitAttempted = true

    local callback = onHitZombie
    local ok, failure = pcall(function()
        if Events == nil or Events.OnHitZombie == nil
                or type(Events.OnHitZombie.Add) ~= "function" then
            error("Events.OnHitZombie.Add unavailable")
        end
        Events.OnHitZombie.Add(callback)
    end)
    if not ok then warnOnce("install", "zombie-hit-registration", nil, failure) end
end

function WeaponMaintenance.install()
    installEquipHook()
    installHitHook()
end

return WeaponMaintenance
