local CoreDiagnostics = require "modelus-core/Diagnostics"
require "ISUI/ISInventoryPaneContextMenu"

ModelusAutoTidy = ModelusAutoTidy or {}
local Auto = ModelusAutoTidy
Auto.MOD_DATA_KEY = "modelusAutoTidyEnabled"
Auto.installed = Auto.installed or false

local Runtime = require "auto-tidy/AutoTidyRuntime"
local Adapters = require "auto-tidy/AutoTidyAdapters"
local traceOk, Trace = pcall(require, "auto-tidy/AutoTidyDiagnostics")
if not traceOk or type(Trace) ~= "table" or type(Trace.emit) ~= "function"
        or type(Trace.id) ~= "function" or type(Trace.item) ~= "function"
        or type(Trace.action) ~= "function" or type(Trace.begin) ~= "function"
        or type(Trace.associate) ~= "function" or type(Trace.finish) ~= "function" then
    Trace = { emit=function() end, id=function() return "unknown" end,
        item=function() return "unknown" end, action=function() return "unknown" end,
        begin=function() return "unknown" end, associate=function() end, finish=function() end }
end

function Auto.isEnabled(player)
    if not player then return false end
    local modData = player:getModData()
    return modData[Auto.MOD_DATA_KEY] ~= false
end

function Auto.setEnabled(player, enabled)
    if not player or type(enabled) ~= "boolean" then return false end
    local modData = player:getModData()
    modData[Auto.MOD_DATA_KEY] = enabled
    Trace.emit("install", { setting="auto-tidy", enabled=enabled, player=player })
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
    if Auto.installed then
        Trace.emit("install", { tidy="already-installed", runtime=Runtime.installed,
            adapters=Adapters.installed })
        return true
    end
    if not Adapters.canInstall() then
        CoreDiagnostics.writeLine("[Modelus][AutoTidy] Disabled: required native operation APIs are unavailable")
        Trace.emit("install", { tidy="failed", reason="required-native-operation-api-unavailable" })
        return false
    end
    if not Runtime.install() or not Adapters.install(Runtime) then
        CoreDiagnostics.writeLine("[Modelus][AutoTidy] Disabled: required native operation APIs are unavailable")
        Trace.emit("install", { tidy="failed", reason="runtime-or-adapter-installation-failed",
            runtime=Runtime.installed, adapters=Adapters.installed })
        return false
    end
    if Events and Events.OnPlayerUpdate then Events.OnPlayerUpdate.Add(function(player) Runtime.update(player) end) end
    if Events and Events.OnPlayerDeath then
        Events.OnPlayerDeath.Add(function(player)
            Runtime.abort(player, "death")
            local transaction = Runtime.transactions[player]
            if transaction then Trace.finish(transaction, "death") end
            Runtime.transactions[player] = nil
        end)
    end
    if Events and Events.OnFillInventoryObjectContextMenu then
        Events.OnFillInventoryObjectContextMenu.Add(Auto.onFillInventoryObjectContextMenu)
    end
    Auto.installed = true
    local menu = type(ISInventoryPaneContextMenu) == "table" and ISInventoryPaneContextMenu or {}
    Trace.emit("install", { tidy="installed", runtime=Runtime.installed,
        adapters=Adapters.installed, single=type(menu.repairClothing) == "function",
        all=type(menu.repairAllClothing) == "function",
        transferConstructor=type(ISInventoryTransferUtil) == "table"
            and type(ISInventoryTransferUtil.newInventoryTransferAction) == "function",
        singleBound=Adapters.originals and Adapters.originals.repairClothing ~= nil,
        allBound=Adapters.originals and Adapters.originals.repairAllClothing ~= nil,
        transfer=ISTimedActionQueue and type(ISTimedActionQueue.add) == "function" })
    return true
end

Auto.install()

return Auto
