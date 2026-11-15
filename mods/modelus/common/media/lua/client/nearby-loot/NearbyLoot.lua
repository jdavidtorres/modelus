require "nearby-loot/NearbyLootModel"
require "nearby-loot/NearbyLootTransfer"
require "nearby-loot/NearbyLootPane"
require "nearby-loot/NearbyLootInventoryPage"

ModelusNearbyLoot = ModelusNearbyLoot or {}
local Nearby = ModelusNearbyLoot

local function validActor(player)
    if not player or type(getSpecificPlayer) ~= "function" then return false end
    local ok, primary = pcall(getSpecificPlayer, 0)
    if not ok or primary ~= player then return false end
    local numOk, number = pcall(player.getPlayerNum, player)
    local deadOk, dead = pcall(player.isDead, player)
    local vehicleOk, vehicle = pcall(player.getVehicle, player)
    return numOk and number == 0 and deadOk and dead == false and vehicleOk and vehicle == nil
end

function Nearby.open(player)
    if not validActor(player) then return nil end
    local page = getPlayerLoot(0)
    if not page then return nil end
    page:setVisible(true)
    page.isCollapsed = false
    if page.clearMaxDrawHeight then page:clearMaxDrawHeight() end
    page.collapseCounter = 0
    return ModelusNearbyLootInventoryPage.activate(page, player)
end

function Nearby.onFillWorldObjectContextMenu(playerNum, context, worldobjects, test)
    if playerNum ~= 0 then return end
    local player = getSpecificPlayer(playerNum)
    if not validActor(player) then return end
    if test then
        if ISWorldObjectContextMenu then ISWorldObjectContextMenu.Test = true end
        return
    end
    context:addOption(getText("ContextMenu_ModelusNearbyLoot"), nil, function() Nearby.open(player) end)
end

function Nearby.onFillInventoryObjectContextMenu(playerNum, context, items)
    if playerNum ~= 0 then return end
    local player = getSpecificPlayer(playerNum)
    if not validActor(player) then return end
    context:addOption(getText("ContextMenu_ModelusNearbyLoot"), nil, function() Nearby.open(player) end)
end

function Nearby.install()
    if Nearby.installed then return true end
    if not Events or not Events.OnFillWorldObjectContextMenu or not Events.OnFillInventoryObjectContextMenu then return false end
    if not ModelusNearbyLootInventoryPage.install(Nearby) then return false end
    Events.OnFillWorldObjectContextMenu.Add(Nearby.onFillWorldObjectContextMenu)
    Events.OnFillInventoryObjectContextMenu.Add(Nearby.onFillInventoryObjectContextMenu)
    Nearby.installed = true
    return true
end

Nearby.install()
return Nearby
