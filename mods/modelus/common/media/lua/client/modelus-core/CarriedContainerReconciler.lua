local Inventory = require "modelus-core/Inventory"
local Diagnostics = require "modelus-core/Diagnostics"
local Numbers = require "modelus-core/Numbers"

local CarriedContainerReconciler = {}

function CarriedContainerReconciler.install(reductionTypes, capacities, warningComponent, signatureRestores)
    local warnings, counter, needsInitial = {}, 0, true

    local function warn(key, stage)
        if warnings[key] then return end
        warnings[key] = true
        Diagnostics.log(warningComponent, "WARN", stage .. " " .. key)
    end

    local function valid(value)
        return Numbers.isNonNegativeInteger(value) and value <= 100
    end

    local function normalizeBag(item)
        local fullType
        local stage = "item_read"
        local ok = pcall(function()
            if not instanceof(item, "InventoryContainer") then return end
            fullType = item:getFullType()
            local reduction = reductionTypes[fullType]
            local target = capacities[fullType]
            local restore = signatureRestores and signatureRestores[fullType]
            if restore then
                stage = "restore_read"
                local inner = item:getInventory()
                if inner:getCapacity() ~= restore.fromCapacity
                        or item:getWeightReduction() ~= restore.fromReduction
                        or inner:getWeightReduction() ~= restore.fromReduction then return end
                if type(item.getCapacity) ~= "function" or type(item.setCapacity) ~= "function"
                        or type(item.setWeightReduction) ~= "function" then
                    error("missing restore capability")
                end
                stage = "restore_capacity_write"
                item:setCapacity(restore.toCapacity)
                stage = "restore_capacity_verify"
                if item:getCapacity() ~= restore.toCapacity or inner:getCapacity() ~= restore.toCapacity then
                    error("invalid capacity readback")
                end
                stage = "restore_reduction_write"
                item:setWeightReduction(restore.toReduction)
                stage = "restore_reduction_verify"
                if item:getWeightReduction() ~= restore.toReduction or inner:getWeightReduction() ~= restore.toReduction then
                    error("invalid reduction readback")
                end
                return
            end
            if not reduction and not target then return end
            stage = reduction and "reduction_read" or "capacity_read"
            local inner = item:getInventory()
            if reduction then
                local outerValue, innerValue = item:getWeightReduction(), inner:getWeightReduction()
                if not valid(outerValue) or not valid(innerValue) then error("invalid reduction") end
                if outerValue ~= 100 or innerValue ~= 100 then
                    stage = "reduction_write"
                    item:setWeightReduction(100)
                    stage = "reduction_verify"
                    if item:getWeightReduction() ~= 100 or inner:getWeightReduction() ~= 100 then
                        error("invalid readback")
                    end
                end
            end
            if target then
                stage = "capacity_read"
                local capacity = inner:getCapacity()
                if not Numbers.isNonNegativeInteger(capacity) or capacity > target then error("invalid capacity") end
                if capacity ~= target then
                    stage = "capacity_write"
                    inner:setCapacity(target)
                    stage = "capacity_verify"
                    if inner:getCapacity() ~= target then error("invalid readback") end
                end
            end
        end)
        if not ok then
            warn((reductionTypes[fullType] or capacities[fullType]
                or (signatureRestores and signatureRestores[fullType])) and fullType or "unknown", stage)
        end
    end

    local function reconcile(player)
        local ok, root = pcall(function() return player:getInventory() end)
        if not ok or not root then return false end
        local completed = pcall(Inventory.walkDistinct, root, normalizeBag, "pre")
        if not completed then warn("traversal", "scan") end
        return completed
    end

    local function eligible(player)
        return not isClient() and not isServer() and player and player == getSpecificPlayer(0)
            and not player:isDead()
    end

    local function onGameStart()
        warnings, counter, needsInitial = {}, 0, true
        if isClient() or isServer() then return end
        local player = getSpecificPlayer(0)
        if eligible(player) and reconcile(player) then needsInitial = false end
    end

    local function onPlayerUpdate(player)
        if not eligible(player) then return end
        counter = counter + 1
        if needsInitial or counter >= 30 then
            needsInitial = false
            counter = 0
            reconcile(player)
        end
    end

    Events.OnGameStart.Add(onGameStart)
    Events.OnPlayerUpdate.Add(onPlayerUpdate)
end

return CarriedContainerReconciler
