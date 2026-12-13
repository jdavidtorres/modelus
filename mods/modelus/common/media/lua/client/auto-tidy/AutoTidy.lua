local CoreDiagnostics = require "modelus-core/Diagnostics"
require "ISUI/ISInventoryPaneContextMenu"

ModelusAutoTidy = ModelusAutoTidy or {}
local Auto = ModelusAutoTidy
Auto.MOD_DATA_KEY = "modelusAutoTidyEnabled"
Auto.installed = Auto.installed or false

local Runtime = require "auto-tidy/AutoTidyRuntime"
local Adapters = require "auto-tidy/AutoTidyAdapters"
local Routing
local Packing
local RestWork = require "modelus-core/RestWork"
local function contextClear(player)
    return Runtime.transactions[player] == nil and Runtime.context == nil
end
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
    local changed = Auto.isEnabled(player) ~= enabled
    local modData = player:getModData()
    modData[Auto.MOD_DATA_KEY] = enabled
    Trace.emit("install", { setting="auto-tidy", enabled=enabled, player=player })
    if type(player.transmitModData) == "function" then player:transmitModData() end
    if not enabled then Runtime.abort(player, "disabled") end
    if changed and Routing then Routing.reset(player) end
    if changed and Packing then Packing.reset(player) end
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
    if Routing then Routing.addContextMenu(player, context, items) end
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
    local routeOk, route = pcall(require, "auto-tidy/AutoTidyCategoryRouting")
    local installOk, available = false, false
    if routeOk and type(route) == "table" and type(route.canInstall) == "function" then
        installOk, available = pcall(route.canInstall)
    end
    if installOk and available == true then
        Routing = route
    else
        pcall(CoreDiagnostics.writeLine, "[Modelus][AutoTidy] Category routing unavailable")
    end
    local packOk, packing = pcall(require, "auto-tidy/AutoTidyMagazinePacking")
    if packOk and type(packing) == "table" then Packing = packing end
    if Events and Events.OnPlayerUpdate then Events.OnPlayerUpdate.Add(function(player)
        Runtime.update(player)
        if Routing then Routing.update(player, Auto.isEnabled, contextClear) end
        if Packing then Packing.update(player, function(value)
            return Auto.isEnabled(value) and RestWork.isSeated(value)
        end, contextClear, Runtime) end
    end) end
    if Events and Events.OnGameStart then Events.OnGameStart.Add(function()
        if Routing then Routing.reset(nil) end
        if Packing then Packing.reset(nil) end
    end) end
    if Events and Events.OnPlayerDeath then
        Events.OnPlayerDeath.Add(function(player)
            Runtime.abort(player, "death")
            local transaction = Runtime.transactions[player]
            if transaction then Trace.finish(transaction, "death") end
            Runtime.transactions[player] = nil
            if Routing and player == getSpecificPlayer(0) then Routing.reset(player) end
            if Packing then Packing.reset(player) end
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
