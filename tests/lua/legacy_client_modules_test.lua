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

return assertions
