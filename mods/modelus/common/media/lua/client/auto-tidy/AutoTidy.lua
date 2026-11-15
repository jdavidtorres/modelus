require "ISUI/ISInventoryPaneContextMenu"

ModelusAutoTidy = ModelusAutoTidy or {}
local Auto = ModelusAutoTidy
Auto.MOD_DATA_KEY = "modelusAutoTidyEnabled"
Auto.installed = Auto.installed or false

local Runtime = require "auto-tidy/AutoTidyRuntime"
local Adapters = require "auto-tidy/AutoTidyAdapters"

function Auto.isEnabled(player)
    if not player then return false end
    local modData = player:getModData()
    return modData[Auto.MOD_DATA_KEY] ~= false
end

function Auto.setEnabled(player, enabled)
    if not player or type(enabled) ~= "boolean" then return false end
    local modData = player:getModData()
    modData[Auto.MOD_DATA_KEY] = enabled
    if type(player.transmitModData) == "function" then player:transmitModData() end
    if not enabled then Runtime.abort(player, "disabled") end
    return true
end

function Auto.onFillInventoryObjectContextMenu(playerNum, context, items)
    if playerNum ~= 0 then return end
    local player = getSpecificPlayer(playerNum)
    if not player then return end
    local enabled = Auto.isEnabled(player)
    local option = context:addOption(getText("ContextMenu_ModelusAutoTidy"), nil, function()
        Auto.setEnabled(player, not Auto.isEnabled(player))
    end)
    context:setOptionChecked(option, enabled)
end

function Auto.install()
    if Auto.installed then return true end
    if not Adapters.canInstall() then
        print("[Modelus][AutoTidy] Disabled: required native operation APIs are unavailable")
        return false
    end
    if not Runtime.install() or not Adapters.install(Runtime) then
        print("[Modelus][AutoTidy] Disabled: required native operation APIs are unavailable")
        return false
    end
    if Events and Events.OnPlayerUpdate then Events.OnPlayerUpdate.Add(function(player) Runtime.update(player) end) end
    if Events and Events.OnPlayerDeath then
        Events.OnPlayerDeath.Add(function(player)
            Runtime.abort(player, "death")
            Runtime.transactions[player] = nil
        end)
    end
    if Events and Events.OnFillInventoryObjectContextMenu then
        Events.OnFillInventoryObjectContextMenu.Add(Auto.onFillInventoryObjectContextMenu)
    end
    Auto.installed = true
    return true
end

Auto.install()

return Auto
