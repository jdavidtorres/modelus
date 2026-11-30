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
    condition = 2, conditionMax = 8, headCondition = 5, headConditionMax = 15,
    sharpness = 0, broken = true, hasHead = true, headReads = 0,
    conditionWrites = 0, headWrites = 0,
}
function weapon:getCondition() return self.condition end
function weapon:getConditionMax() return self.conditionMax end
function weapon:isBroken() return self.broken end
function weapon:setCondition(value, triggerBreak)
    self.conditionWrites = self.conditionWrites + 1
    self.condition, self.triggerBreak = value, triggerBreak
    self.broken = value <= 0
end
function weapon:hasHeadCondition() return self.hasHead end
function weapon:getHeadCondition()
    self.headReads = self.headReads + 1
    return self.headCondition
end
function weapon:getHeadConditionMax() return self.headConditionMax end
function weapon:setHeadCondition(value)
    self.headWrites = self.headWrites + 1
    self.headCondition = value
end
function weapon:getFullType() return "Base.TestWeapon" end
local player = {
    getPlayerNum = function() return 0 end,
    getPrimaryHandItem = function() return weapon end,
    isActuallyAttackingWithMeleeWeapon = function() return true end,
}
local listeners = { function() end }
local hitEvent = { Add = function(callback) listeners[#listeners + 1] = callback end }
local equip = { item = weapon, character = player }
local conditionEnv = setmetatable({
    ISEquipWeaponAction = { complete = function(self)
        conditionCalls = conditionCalls + 1
        return self.result
    end },
    instanceof = function(value, class) return value == weapon and class == "HandWeapon" end,
    Events = { OnHitZombie = hitEvent },
    isClient = function() return false end,
    isServer = function() return false end,
    getSpecificPlayer = function(index) return index == 0 and player end,
    getDebug = function() return true end,
    print = function(line)
        diagnosticLines[#diagnosticLines + 1] = line
        if throwDiagnosticSink then error("deliberate diagnostic sink failure") end
    end,
}, { __index = _G })
local coreLoader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
coreLoader.install(conditionEnv)
load("mods/modelus/common/media/lua/client/better-condition/BetterCondition.lua", conditionEnv)
equip.result = true
expect(conditionEnv.ISEquipWeaponAction.complete(equip) == true
    and conditionCalls == 1 and weapon.condition == 8 and weapon.headCondition == 15
    and weapon.triggerBreak == false and weapon.broken == false,
    "BetterCondition delegates once and restores independent general/head maxima despite sink failure")
expect(diagnosticLines[1]
    and diagnosticLines[1]:find("[Modelus][BetterCondition] Restored condition on equip:", 1, true) == 1,
    "BetterCondition retains its exact debug prefix")
expect(#listeners == 2, "BetterCondition registers one additive zombie-hit callback")
local hit = listeners[2]
local maxConditionWrites, maxHeadWrites = weapon.conditionWrites, weapon.headWrites
hit({}, player, {}, weapon)
expect(weapon.conditionWrites == maxConditionWrites and weapon.headWrites == maxHeadWrites,
    "maintenance does not write either channel already at maximum")
weapon.condition, weapon.headCondition = 6, 9
hit({}, player, {}, weapon)
expect(weapon.condition == 8 and weapon.headCondition == 15 and weapon.sharpness == 0,
    "zombie-hit maintenance restores both channels without changing sharpness")
weapon.condition, weapon.headCondition = 6, 9
hit({}, player, {}, weapon)
expect(weapon.condition == 8 and weapon.headCondition == 15,
    "each zombie hit in one uninterrupted combat sequence restores condition")
local unsupportedHeadReads = weapon.headReads
local unsupportedHeadWrites = weapon.headWrites
weapon.hasHead = false
weapon.condition = 4
hit({}, player, {}, weapon)
expect(weapon.condition == 8 and weapon.headReads == unsupportedHeadReads
    and weapon.headWrites == unsupportedHeadWrites,
    "headless weapons restore general condition without reading or writing head state")
weapon.hasHead = true
weapon.condition, weapon.headCondition = 3, 4
equip.result = false
expect(conditionEnv.ISEquipWeaponAction.complete(equip) == false
    and conditionCalls == 2 and weapon.condition == 3 and weapon.headCondition == 4,
    "native unsuccessful equip is preserved without repair")
weapon.condition, weapon.headCondition = 3, 4
weapon.setHeadCondition = function() error("head setter failure") end
throwDiagnosticSink = false
hit({}, player, {}, weapon)
expect(weapon.condition == 8 and weapon.headCondition == 4,
    "head failure is isolated from successful general restoration")
local function headWarningCount()
    local count = 0
    for _, line in ipairs(diagnosticLines) do
        if line:find("[WARN] phase=zombie-hit operation=head-condition", 1, true) then
            count = count + 1
        end
    end
    return count
end
local warningCount = headWarningCount()
hit({}, player, {}, weapon)
expect(warningCount == 1 and headWarningCount() == warningCount,
    "maintenance warning is emitted at most once per phase and operation")
player.isActuallyAttackingWithMeleeWeapon = function() return false end
weapon.condition = 2
hit({}, player, {}, weapon)
expect(weapon.condition == 2, "non-melee callbacks do not restore condition")
player.isActuallyAttackingWithMeleeWeapon = function() return true end
player.getPrimaryHandItem = function() return nil end
weapon.condition = 2
hit({}, player, {}, weapon)
expect(weapon.condition == 2, "nonmatching primary-hand items do not restore condition")
player.getPrimaryHandItem = function() return weapon end
weapon.condition = 2
equip.item = {}
expect(conditionEnv.ISEquipWeaponAction.complete(equip) == false and weapon.condition == 2,
    "native false result for a nonweapon item remains unchanged")
equip.item = weapon
local maintenance = conditionEnv.require("modelus-core/WeaponMaintenance")
maintenance.install()
expect(#listeners == 2, "repeated installation does not duplicate the zombie-hit callback")
weapon.setHeadCondition = function(self, value) self.headCondition = value end
weapon.getCondition = function(self) return self.condition end
weapon.condition, weapon.headCondition = 2, 4
weapon.setCondition = function() end
hit({}, player, {}, weapon)
expect(weapon.condition == 2 and weapon.headCondition == 15,
    "failed general-condition readback does not prevent independent head restoration")
equip.result = true
weapon.condition = 2
equip.item = {}
expect(conditionEnv.ISEquipWeaponAction.complete(equip) == true and weapon.condition == 2,
    "native successful completion for a nonweapon item does not repair it")
equip.item = weapon

local degradedLines = {}
local degradedWeapon = {
    condition = 1, conditionMax = 4,
    getCondition = function(self) return self.condition end,
    getConditionMax = function(self) return self.conditionMax end,
    isBroken = function() return false end,
    setCondition = function(self, value) self.condition = value end,
    hasHeadCondition = function() return false end,
    getFullType = function() return "Base.DegradedWeapon" end,
}
local degradedPlayer = {
    getPlayerNum = function() return 0 end,
}
local degradedEnv = setmetatable({
    ISEquipWeaponAction = { complete = function(self) return self.result end },
    Events = { OnHitZombie = {} },
    instanceof = function(value, className)
        return value == degradedWeapon and className == "HandWeapon"
    end,
    isClient = function() return false end,
    isServer = function() return false end,
    getSpecificPlayer = function() return degradedPlayer end,
    getDebug = function() return false end,
    print = function(line) degradedLines[#degradedLines + 1] = line end,
}, { __index = _G })
coreLoader.install(degradedEnv)
load("mods/modelus/common/media/lua/client/better-condition/BetterCondition.lua", degradedEnv)
local degradedAction = {
    character = degradedPlayer, item = degradedWeapon, result = true,
}
expect(degradedEnv.ISEquipWeaponAction.complete(degradedAction) == true
    and degradedWeapon.condition == 4,
    "missing zombie-hit registration leaves successful equip maintenance available")
local degradedMaintenance = degradedEnv.require("modelus-core/WeaponMaintenance")
degradedMaintenance.install()
local degradedWarnings = 0
for _, line in ipairs(degradedLines) do
    if line:find("operation=zombie-hit-registration", 1, true) then
        degradedWarnings = degradedWarnings + 1
    end
end
expect(degradedWarnings == 1, "failed event registration is diagnosed once and is not retried")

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
