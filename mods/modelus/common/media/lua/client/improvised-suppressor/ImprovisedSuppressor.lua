require "ISUI/ISInventoryPaneContextMenu"
require "TimedActions/ISTimedActionQueue"

local Policy = require "improvised-suppressor/SuppressorPolicy"
local Inventory = require "modelus-core/Inventory"
local ItemSelection = require "modelus-core/ItemSelection"
local Diagnostics = require "modelus-core/Diagnostics"
local FirearmSuppressorB42 = require "modelus-core/FirearmSuppressorB42"
local SuppressorAction = require "improvised-suppressor/ImprovisedSuppressorAction"

ModelusImprovisedSuppressor = ModelusImprovisedSuppressor or {}
local ImprovisedSuppressor = ModelusImprovisedSuppressor

pcall(require, "ISUI/ISInventoryPane")

local function firstMaterial(root, matches)
    for _, item in ipairs(Inventory.directItems(root)) do
        local facts = FirearmSuppressorB42.partFacts(item)
        if facts and matches(facts) then return item end
    end
    return nil
end

function ImprovisedSuppressor.validateInputs(player, inputs)
    if not player or type(inputs) ~= "table" then return false end
    local root = Inventory.root(player)
    if not root then return false end
    for _, item in ipairs({ inputs.choke, inputs.bottle, inputs.tape }) do
        if not item or not Inventory.containsDirect(root, item) then return false end
    end
    local chokeFacts = FirearmSuppressorB42.partFacts(inputs.choke)
    local bottleFacts = FirearmSuppressorB42.partFacts(inputs.bottle)
    local tapeFacts = FirearmSuppressorB42.partFacts(inputs.tape)
    return Policy.canConvert(chokeFacts, bottleFacts, tapeFacts)
end

function ImprovisedSuppressor.onFillInventoryObjectContextMenu(playerNum, context, items)
    if not ImprovisedSuppressor.installed
            or not FirearmSuppressorB42.isMenuHandlerActive(
                ImprovisedSuppressor.onFillInventoryObjectContextMenu) then
        return
    end
    local player = getSpecificPlayer(playerNum)
    if not player then return end
    if not Inventory.isLocalSinglePlayer(player) then return end
    local selected = ItemSelection.getSingleContextItem(items)
    if not selected then return end
    local root = Inventory.root(player)
    if not root then return end
    local facts = FirearmSuppressorB42.partFacts(selected)
    if not Policy.isEligibleChoke(facts) then return end
    if not Inventory.containsDirect(root, selected) then return end
    local bottle = firstMaterial(root, Policy.isEmptySodaBottle)
    if not bottle then return end
    local tape = firstMaterial(root, Policy.isUsableTape)
    if not tape then return end
    local inputs = { choke = selected, bottle = bottle, tape = tape }
    local function onSelect(target, selectedPlayerNum)
        if not ImprovisedSuppressor.installed then return end
        local targetPlayer = getSpecificPlayer(selectedPlayerNum)
        if not targetPlayer then return end
        if not Inventory.isLocalSinglePlayer(targetPlayer) then return end
        if not ImprovisedSuppressor.validateInputs(targetPlayer, inputs) then return end
        local action = SuppressorAction:new(targetPlayer, inputs)
        ISTimedActionQueue.add(action)
    end
    context:addOption(getText("ContextMenu_ModelusMakeImprovisedSuppressor"), selected, onSelect, playerNum)
end

function ImprovisedSuppressor.unregisterMenuHandler(phase)
    if not ImprovisedSuppressor.menuRegistered then return true end
    local removed = FirearmSuppressorB42.removeMenuHandler(
        ImprovisedSuppressor.onFillInventoryObjectContextMenu, phase or "uninstall")
    if removed then ImprovisedSuppressor.menuRegistered = false end
    return removed
end

function ImprovisedSuppressor.deactivate(phase)
    ImprovisedSuppressor.installed = false
    local ok = true
    if FirearmSuppressorB42.isAttackDispatcherActive()
            and not FirearmSuppressorB42.uninstallAttackDispatcher(phase) then
        ok = false
    end
    if FirearmSuppressorB42.isPrefillRehydrationActive()
            and not FirearmSuppressorB42.uninstallPrefillRehydration(phase) then
        ok = false
    end
    if ImprovisedSuppressor.menuRegistered
            and not ImprovisedSuppressor.unregisterMenuHandler(phase) then
        ok = false
    end
    return ok
end

function ImprovisedSuppressor.install()
    if ImprovisedSuppressor.installed then return true end
    if FirearmSuppressorB42.isIntegrationLatched() then return false end
    if not FirearmSuppressorB42.isReady() then
        Diagnostics.log("Suppressor", "INFO", "improvised suppressor inactive: unsupported build or multiplayer context")
        return false
    end
    local added = FirearmSuppressorB42.addMenuHandler(
        ImprovisedSuppressor.onFillInventoryObjectContextMenu)
    if not added then return false end
    ImprovisedSuppressor.menuRegistered = true
    if not FirearmSuppressorB42.installPrefillRehydration(Policy) then
        ImprovisedSuppressor.deactivate("rollback")
        return false
    end
    if not FirearmSuppressorB42.installAttackDispatcher(Policy) then
        ImprovisedSuppressor.deactivate("rollback")
        return false
    end
    ImprovisedSuppressor.installed = true
    Diagnostics.log("Suppressor", "INFO", "local feature activation complete; hook membership is not inspected")
    return true
end

ImprovisedSuppressor.install()

return ImprovisedSuppressor
