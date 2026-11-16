local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function load(path, environment)
    local chunk = assert(loadfile(path))
    setfenv(chunk, environment)
    chunk()
end

local conditionCalls = 0
local diagnosticLines, throwDiagnosticSink = {}, true
local weapon = {
    getCondition = function() return 2 end,
    getConditionMax = function() return 8 end,
    getName = function() return "Test weapon" end,
    setCondition = function(self, value) self.condition = value end,
}
local equip = { item = weapon }
local conditionEnv = setmetatable({
    ISEquipWeaponAction = { complete = function(self)
        conditionCalls = conditionCalls + 1
        return self.result
    end },
    instanceof = function(value, class) return value == weapon and class == "HandWeapon" end,
    getDebug = function() return true end,
    print = function(line)
        diagnosticLines[#diagnosticLines + 1] = line
        if throwDiagnosticSink then error("deliberate diagnostic sink failure") end
    end,
}, { __index = _G })
load("mods/modelus/common/media/lua/client/better-condition/BetterCondition.lua", conditionEnv)
equip.result = "native-result"
expect(conditionEnv.ISEquipWeaponAction.complete(equip) == "native-result"
    and conditionCalls == 1 and weapon.condition == 8,
    "BetterCondition preserves native complete result and restores supported weapon condition despite sink failure")
expect(diagnosticLines[1]
    and diagnosticLines[1]:find("[Modelus][BetterCondition] Restored condition on equip:", 1, true) == 1,
    "BetterCondition retains its exact debug prefix")

local events = { OnGameStart = {} }
function events.OnGameStart.Add(fn) events.OnGameStart.callback = fn end
local applied = {}
local function reloadable(name)
    return {
        IsWeapon = function() return true end,
        isRanged = function() return true end,
        getMagazineType = function() return "mag" end,
        setMagazineType = function(self, value) self.magazineType = value end,
        setInsertAllBulletsReload = function(self, value) self.insertAll = value end,
        getType = function() return name end,
    }
end
local primary, secondary = reloadable("primary"), reloadable("secondary")
local casualEnv = setmetatable({
    ISEquipWeaponAction = { new = function(_, ...)
        local args = {...}
        local action = { nativeArgs = args }
        applied[#applied + 1] = "native-new"
        return action
    end },
    Events = events, getPlayer = function() return {
        getPrimaryHandItem = function() return primary end,
        getSecondaryHandItem = function() return secondary end,
    } end,
    getDebug = function() return true end,
    print = function(line)
        diagnosticLines[#diagnosticLines + 1] = line
        if throwDiagnosticSink then error("deliberate diagnostic sink failure") end
    end,
}, { __index = _G })
load("mods/modelus/common/media/lua/client/casual-reloading/CasualReloading.lua", casualEnv)
events.OnGameStart.callback()
expect(primary.magazineType == nil and primary.insertAll == true
    and secondary.magazineType == nil and secondary.insertAll == true,
    "CasualReloading applies its supported configuration to both hands on game start")
local action = casualEnv.ISEquipWeaponAction:new({}, reloadable("equipped"), 11, true, false)
expect(action.nativeArgs[3] == 11 and action.nativeArgs[4] == true
    and action.nativeArgs[5] == false and action.nativeArgs[2].insertAll == true,
    "CasualReloading returns the native constructor action and configures supported equipped weapons")
local foundCasualPrefix = false
for _, line in ipairs(diagnosticLines) do
    if line:find("[Modelus][CasualReloading] casual reload enabled for ", 1, true) == 1 then
        foundCasualPrefix = true
    end
end
expect(foundCasualPrefix, "CasualReloading retains its exact debug prefix")
local unsupported = { IsWeapon = function() return false end }
casualEnv.CasualReloading.applyToWeapon(unsupported)
expect(unsupported.magazineType == nil, "unsupported weapons remain unchanged")

local hotwireCallbacks, exitCallbacks = {}, {}
local hotwireText = "Hotwire vehicle"
local radial = { slices = {} }
local originalCalls, xpSyncs = 0, 0
local traits = {}
function traits:contains(value) return traits[value] == true end
function traits:add(value) traits[value] = true end
function traits:remove(value) traits[value] = nil end
local modData = {}
local vehicle = {
    isDriver = function() return true end,
    isHotwired = function() return false end,
    isEngineRunning = function() return false end,
    isKeysInIgnition = function() return false end,
    getKeyId = function() return 17 end,
}
local hotwirePlayer = {
    getInventory = function() return { haveThisKeyId = function() return false end } end,
    getTraits = function() return traits end,
    getModData = function() return modData end,
    getVehicle = function() return vehicle end,
    getPlayerNum = function() return 0 end,
    getDescriptor = function() return { getProfession = function() return "unemployed" end } end,
}
local hotwireEnv = setmetatable({
    ISVehicleMenu = { showRadialMenu = function()
        originalCalls = originalCalls + 1
        if traits.Burglar then radial.slices[#radial.slices + 1] = { text = hotwireText } end
    end },
    Events = {
        OnExitVehicle = { Add = function(fn) exitCallbacks[#exitCallbacks + 1] = fn end },
        OnGameStart = { Add = function(fn) hotwireCallbacks[#hotwireCallbacks + 1] = fn end },
    },
    getPlayerRadialMenu = function(index) expect(index == 0, "local player's radial menu is selected"); return radial end,
    getText = function(key) expect(key == "ContextMenu_VehicleHotwire", "vanilla hotwire label is used"); return hotwireText end,
    SyncXp = function() xpSyncs = xpSyncs + 1 end,
    getDebug = function() return true end,
    print = function(line)
        diagnosticLines[#diagnosticLines + 1] = line
        if throwDiagnosticSink then error("deliberate diagnostic sink failure") end
    end,
}, { __index = _G })
load("mods/modelus/common/media/lua/client/free-hotwiring/FreeHotwiring.lua", hotwireEnv)
hotwireEnv.ISVehicleMenu.showRadialMenu(hotwirePlayer)
expect(originalCalls == 2 and traits.Burglar == true
    and modData.modelusFreeHotwiringTempBurglar == true and xpSyncs == 1,
    "FreeHotwiring grants and records the temporary trait after vanilla radial setup")
local foundHotwirePrefix = false
for _, line in ipairs(diagnosticLines) do
    if line:find("[Modelus][FreeHotwiring] ", 1, true) == 1 then foundHotwirePrefix = true end
end
expect(foundHotwirePrefix, "FreeHotwiring retains its exact debug prefix")
hotwireEnv.ISVehicleMenu.showRadialMenu(hotwirePlayer)
expect(originalCalls == 3 and xpSyncs == 1, "native radial duplication guard prevents a second trait grant")
exitCallbacks[1](hotwirePlayer)
expect(traits.Burglar == nil and modData.modelusFreeHotwiringTempBurglar == nil and xpSyncs == 2,
    "vehicle exit removes only the temporary trait, clears its flag, and synchronizes XP")
return assertions
