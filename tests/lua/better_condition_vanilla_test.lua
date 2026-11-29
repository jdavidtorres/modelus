local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local root = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not root then
    print("SKIP BetterCondition native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end

local listeners = {}
local function class()
    local result = {}
    function result:derive()
        local child = {}
        child.__index = child
        return setmetatable(child, { __index = self })
    end
    return result
end

local env = setmetatable({}, { __index = _G })
env.ISBaseTimedAction = class()
env.ISBaseTimedAction.new = function(self, character)
    return setmetatable({ character = character }, self)
end
env.Events = {
    OnHitZombie = {
        Add = function(callback) listeners[#listeners + 1] = callback end,
    },
}
env.BodyPartType = {
    Torso_Lower = 1, Torso_Upper = 2, Head = 3,
    ToIndex = function(value) return value end,
}
env.BloodBodyPartType = { FromIndex = function(value) return value end }
env.require = function(name)
    if name == "TimedActions/ISBaseTimedAction" then return env.ISBaseTimedAction end
    return nil
end
env.isServer = function() return false end
env.isClient = function() return false end
env.getSpecificPlayer = function(index) return index == 0 and env.player or nil end
env.getPlayerInventory = function()
    return { refreshBackpacks = function() end }
end
env.forceDropHeavyItems = function() end
env.ZombRand = function(minimum) return minimum end
env.instanceof = function(value, className)
    return value ~= nil and className == "HandWeapon" and value.isHandWeapon == true
end
env.getDebug = function() return false end
env.print = function() end

local function loadNative(relativePath)
    local chunk, err = loadfile(root .. "/" .. relativePath)
    assert(chunk, "configured native source unavailable: " .. relativePath .. ": " .. tostring(err))
    setfenv(chunk, env)
    chunk()
end

loadNative("shared/TimedActions/ISEquipWeaponAction.lua")
loadNative("shared/Definitions/DamageModelDefinitions.lua")
expect(#listeners == 1 and listeners[1] == env.DamageModelDefinitions.OnHitZombie,
    "native damage-texture callback registers once before BetterCondition")

local coreLoader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
coreLoader.install(env, env.require)
local maintenanceChunk = assert(loadfile(
    "mods/modelus/common/media/lua/client/better-condition/BetterCondition.lua"))
setfenv(maintenanceChunk, env)
maintenanceChunk()
expect(#listeners == 2 and listeners[1] == env.DamageModelDefinitions.OnHitZombie
    and type(listeners[2]) == "function",
    "BetterCondition adds its callback without replacing the native listener")

local weaponScriptPath = root .. "/../scripts/generated/items/weapon.txt"
local weaponScript = assert(io.open(weaponScriptPath, "r"))
local weaponSource = weaponScript:read("*a")
weaponScript:close()

local function itemBlock(name)
    local block = weaponSource:match("item%s+" .. name .. "%s*(%b{})")
    assert(block, "configured weapon script is missing item " .. name)
    return block
end

local function scriptNumber(block, key)
    local value = block:match(key .. "%s*=%s*([%d%.]+)")
    return value and tonumber(value) or nil
end

local function makeWeapon(name)
    local block = itemBlock(name)
    local maximum = scriptNumber(block, "ConditionMax")
    local headMaximum = scriptNumber(block, "HeadCondition")
    local sharpness = scriptNumber(block, "Sharpness")
    assert(maximum and maximum > 0, "missing general condition maximum for " .. name)
    local weapon = {
        isHandWeapon = true,
        condition = maximum,
        conditionMax = maximum,
        headCondition = headMaximum,
        headConditionMax = headMaximum,
        sharpness = sharpness,
        type = "Base." .. name,
        damageCategory = "Slash",
        sharpnessCalls = 0,
    }
    function weapon:getFullType() return self.type end
    function weapon:getCondition() return self.condition end
    function weapon:getConditionMax() return self.conditionMax end
    function weapon:isBroken() return self.broken == true end
    function weapon:setCondition(value, triggerBreak)
        self.condition = value
        self.broken = value <= 0
        self.triggerBreak = triggerBreak
    end
    function weapon:hasHeadCondition() return self.headConditionMax ~= nil end
    function weapon:getHeadCondition() return self.headCondition end
    function weapon:getHeadConditionMax() return self.headConditionMax end
    function weapon:setHeadCondition(value) self.headCondition = value end
    function weapon:getSharpness()
        self.sharpnessCalls = self.sharpnessCalls + 1
        return self.sharpness
    end
    function weapon:setSharpness(value)
        self.sharpnessCalls = self.sharpnessCalls + 1
        self.sharpness = value
    end
    function weapon:getSwingAnim() return nil end
    function weapon:isForceDropHeavyItem() return false end
    function weapon:isRequiresEquippedBothHands() return false end
    function weapon:canBeActivated() return false end
    function weapon:getCurrentUsesFloat() return 1 end
    function weapon:isDamageMakeHole() return false end
    function weapon:getDamageCategory() return self.damageCategory end
    return weapon
end

local player = {
    getPlayerNum = function() return 0 end,
    getCurrentSquare = function() return {} end,
    getPrimaryHandItem = function(self) return self.primary end,
    getSecondaryHandItem = function(self) return self.secondary end,
    setPrimaryHandItem = function(self, item) self.primary = item end,
    setSecondaryHandItem = function(self, item) self.secondary = item end,
    getClothingItem_Back = function() return nil end,
    isEquippedClothing = function() return false end,
    isActuallyAttackingWithMeleeWeapon = function() return true end,
    isCriticalHit = function() return false end,
}
env.player = player

local function equip(weapon, alreadyEquipped)
    player.primary = alreadyEquipped and weapon or nil
    local action = setmetatable({
        character = player, item = weapon, primary = true, twoHands = false,
        alwaysTurnOn = false,
    }, env.ISEquipWeaponAction)
    return action:complete()
end

local mace = makeWeapon("Mace")
mace.condition, mace.headCondition, mace.broken = 2, 4, true
expect(equip(mace, false) == true and player.primary == mace,
    "native successful equip keeps the same weapon instance in hand")
expect(mace.condition == mace.conditionMax and mace.headCondition == mace.headConditionMax
    and mace.broken == false and mace.triggerBreak == false,
    "successful native equip restores Mace's distinct general/head maxima")
local beforeAlreadyEquipped = mace.condition
mace.condition = 3
expect(equip(mace, true) == false and mace.condition == 3,
    "native already-equipped false result triggers no extra repair")
expect(beforeAlreadyEquipped == mace.conditionMax,
    "native successful equip previously reached the configured maximum")

local function hit(weapon, bodyPart)
    local textures = {}
    local zombie = {
        addVisualDamage = function(_, texture) textures[#textures + 1] = texture end,
        addHole = function() end,
    }
    for _, callback in ipairs(listeners) do
        callback(zombie, player, bodyPart, weapon)
    end
    return textures
end

local function wear(weapon, headLoss, generalLoss)
    if weapon.headCondition ~= nil then
        weapon.headCondition = math.max(0, weapon.headCondition - headLoss)
    end
    weapon.condition = math.max(0, weapon.condition - generalLoss)
    weapon.broken = weapon.condition == 0
end

local axe = makeWeapon("Axe")
axe.condition, axe.headCondition, axe.sharpness = 3, 1, 0
player.primary = axe
local axeTextures = hit(axe, env.BodyPartType.Torso_Lower)
expect(#axeTextures == 1 and axe.condition == axe.conditionMax
    and axe.headCondition == axe.headConditionMax and axe.sharpnessCalls == 0,
    "native texture callback remains active while Axe general/head condition is restored")
wear(axe, 2, 1)
expect(axe.headCondition == axe.headConditionMax - 2
    and axe.condition == axe.conditionMax - 1,
    "modeled Axe target wear consumes up to two head and one general point")
hit(axe, env.BodyPartType.Torso_Lower)
wear(axe, 2, 1)
expect(axe.headCondition == axe.headConditionMax - 2
    and axe.condition == axe.conditionMax - 1,
    "second Axe target in one swing is restored before its independent wear check")

local kitchenKnife = makeWeapon("KitchenKnife")
kitchenKnife.condition, kitchenKnife.sharpness = 1, 0
player.primary = kitchenKnife
hit(kitchenKnife, env.BodyPartType.Torso_Lower)
wear(kitchenKnife, 0, 2)
hit(kitchenKnife, env.BodyPartType.Torso_Lower)
wear(kitchenKnife, 0, 2)
expect(kitchenKnife.condition == kitchenKnife.conditionMax - 2
    and kitchenKnife.sharpnessCalls == 0 and kitchenKnife.sharpness == 0,
    "dull headless knife restores before two-point general wear without sharpness access")

local baseballBat = makeWeapon("BaseballBat")
baseballBat.condition = 1
player.primary = baseballBat
hit(baseballBat, env.BodyPartType.Torso_Lower)
wear(baseballBat, 0, 1)
hit(baseballBat, env.BodyPartType.Torso_Lower)
wear(baseballBat, 0, 1)
expect(baseballBat.condition == baseballBat.conditionMax - 1
    and baseballBat.headConditionMax == nil,
    "headless bat receives general repair before each single-point wear check")

local spear = makeWeapon("SpearGlass")
spear.condition, spear.headCondition = 1, 1
player.primary = spear
hit(spear, env.BodyPartType.Torso_Lower)
wear(spear, 1, 1)
hit(spear, env.BodyPartType.Torso_Lower)
wear(spear, 1, 1)
expect(spear.condition == spear.conditionMax - 1
    and spear.headCondition == spear.headConditionMax - 1,
    "SpearGlass is restored before wear on each of two targets in one swing")

local control = makeWeapon("DullBoneKnife")
control.condition = control.conditionMax
wear(control, 0, 1)
expect(control.condition == 0 and control.broken,
    "wear control without a maintenance callback crosses max-one condition to zero")

local dullBoneKnife = makeWeapon("DullBoneKnife")
expect(dullBoneKnife.conditionMax == 1 and dullBoneKnife.headConditionMax == nil,
    "installed DullBoneKnife declaration is max-one and headless")
player.primary = dullBoneKnife
hit(dullBoneKnife, env.BodyPartType.Torso_Lower)
wear(dullBoneKnife, 0, 1)
expect(dullBoneKnife.condition == 0 and dullBoneKnife.broken,
    "the documented max-one single-hit break remains native and is not bypassed")

local definitions = {
    Axe = { condition = 13, head = 13, sharpness = 1 },
    Mace = { condition = 15, head = 30 },
    SpearGlass = { condition = 2, head = 3 },
    BaseballBat = { condition = 15 },
    KitchenKnife = { condition = 10, sharpness = 1 },
    DullBoneKnife = { condition = 1 },
}
for name, expected in pairs(definitions) do
    local block = itemBlock(name)
    expect(scriptNumber(block, "ConditionMax") == expected.condition,
        name .. " uses its installed general condition maximum")
    expect(scriptNumber(block, "HeadCondition") == expected.head,
        name .. " exposes only its installed head condition capability")
    if expected.sharpness then
        expect(scriptNumber(block, "Sharpness") == expected.sharpness,
            name .. " retains its installed sharpness value")
    else
        expect(scriptNumber(block, "Sharpness") == nil,
            name .. " has no installed sharpness value")
    end
end

return assertions
