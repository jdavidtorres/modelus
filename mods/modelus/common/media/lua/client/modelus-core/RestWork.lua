local Inventory = require("modelus-core/Inventory")
local Transfers = require("modelus-core/InventoryTransfers")

local RestWork = {}

function RestWork.isSeated(player)
    if not Inventory.canAutoMove(player) then return false end
    local ok, seated = pcall(function()
        if player:pressedMovement(false) or player:getVariableBoolean("forceGetUp") then return false end
        local state = player:getCurrentActionContextStateName()
        return (player:isSitOnGround() and player:getVariableBoolean("SitGroundStarted")
                and (state == "sitonground-sitting" or state == "sitonground-sitting-warmhands"))
            or (player:isSittingOnFurniture() and player:getVariableBoolean("SitOnFurnitureStarted")
                and state == "sitonfurniture")
    end)
    return ok and seated == true
end

function RestWork.canStart(player)
    return RestWork.isSeated(player) and Transfers.isIdle(player)
end

return RestWork
