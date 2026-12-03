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

local function firstMaterial(ordered, matches, rootOnly)
    for _, record in ipairs(ordered) do
        local facts = FirearmSuppressorB42.partFacts(record.item)
        if (not rootOnly or record.depth == 0) and facts and matches(facts) then return record.item end
    end
    return nil
end

function ImprovisedSuppressor.validateInputs(player, inputs)
    return SuppressorAction.resolveInputs(player, inputs) ~= nil
end

function ImprovisedSuppressor.onFillInventoryObjectContextMenu(playerNum, context, items)
    if not ImprovisedSuppressor.installed
            or not FirearmSuppressorB42.isMenuHandlerActive(
                ImprovisedSuppressor.onFillInventoryObjectContextMenu) then
        return
    end
    local player = FirearmSuppressorB42.menuPlayer(playerNum)
    if not player then return end
    local selected = ItemSelection.getSingleContextItem(items)
    if not selected then return end
    local root = Inventory.root(player)
    if not root then return end
    local facts = FirearmSuppressorB42.partFacts(selected)
    local ordered, origins = Inventory.carriedItemOrigins(player)
    local choke, bottle, source
    if Policy.isEligibleChoke(facts) and Inventory.containsDirect(root, selected) then
        source, choke = "choke", selected
        bottle = firstMaterial(ordered, Policy.isEmptySodaBottle)
    elseif Policy.isEmptySodaBottle(facts) then
        source, bottle = "bottle", selected
        choke = firstMaterial(ordered, Policy.isEligibleChoke, true)
    else
        return
    end
    local tape = firstMaterial(ordered, Policy.isUsableTape)
    local reasons, tokens = {}, {}
    local function missing(key, token)
        reasons[#reasons + 1], tokens[#tokens + 1] = key, token
    end
    if not choke then missing("ContextMenu_ModelusSuppressorNeedsChoke", "choke") end
    if not bottle then
        missing("ContextMenu_ModelusSuppressorNeedsEmptyBottle", "bottle")
    elseif source == "bottle" and not origins[bottle] then
        missing("ContextMenu_ModelusSuppressorMoveSelectedBottle", "bottle_scope")
    end
    if not tape then missing("ContextMenu_ModelusSuppressorNeedsTape", "tape") end
    local inputs = { choke = choke, bottle = bottle, tape = tape }
    local function onSelect(target, selectedPlayerNum)
        if not ImprovisedSuppressor.installed or not FirearmSuppressorB42.isMenuHandlerActive(
                ImprovisedSuppressor.onFillInventoryObjectContextMenu) then return end
        local targetPlayer = FirearmSuppressorB42.menuPlayer(selectedPlayerNum)
        if not targetPlayer then return end
        if not ImprovisedSuppressor.validateInputs(targetPlayer, inputs) then return end
        local action = SuppressorAction:new(targetPlayer, inputs)
        FirearmSuppressorB42.queueAction(action)
    end
    if #reasons > 0 then
        Diagnostics.debug("Suppressor", "menu source=" .. source .. " result=disabled missing="
            .. table.concat(tokens, ","))
    end
    FirearmSuppressorB42.addTranslatedMenuOption(context, "ContextMenu_ModelusMakeImprovisedSuppressor",
        selected, onSelect, playerNum, reasons)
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
