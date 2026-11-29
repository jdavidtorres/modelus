if not setfenv then
    function setfenv(chunk, environment)
        local index = 1
        while true do
            local name = debug.getupvalue(chunk, index)
            if not name then break end
            if name == "_ENV" then debug.setupvalue(chunk, index, environment); break end
            index = index + 1
        end
        return chunk
    end
end

local sourceRoot = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not sourceRoot or sourceRoot == "" then
    print("SKIP improvised suppressor native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end

local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function readFile(path)
    local file = assert(io.open(path, "r"), "missing vanilla source: " .. path)
    local text = file:read("*a")
    file:close()
    return text
end

local function readBlock(text, itemName)
    local start = text:find("item " .. itemName .. "%s*\n%s*{", 1)
    if not start then return nil end
    local bodyStart = text:find("{", start, true)
    if not bodyStart then return nil end
    local depth, index = 0, bodyStart
    while index <= #text do
        local char = text:sub(index, index)
        if char == "{" then
            depth = depth + 1
        elseif char == "}" then
            depth = depth - 1
            if depth == 0 then return text:sub(bodyStart, index) end
        end
        index = index + 1
    end
    return nil
end

local attackCallbacks = {}
local function newEvent()
    local handlers = {}
    return {
        Add = function(callback) handlers[#handlers + 1] = callback; return true end,
        Remove = function(callback)
            for index, value in ipairs(handlers) do
                if value == callback then table.remove(handlers, index); return true end
            end
            return false
        end,
    }
end

local env = {}
setmetatable(env, { __index = _G })
env.isClient = function() return false end
env.isServer = function() return false end
env.getDebug = function() return false end
env.getCore = function() return { getGameAndBuildVersion = function() return "42.22.2" end } end
env.Hook = {
    Attack = {
        Add = function(callback) attackCallbacks[#attackCallbacks + 1] = callback; return true end,
        Remove = function(callback)
            for index, value in ipairs(attackCallbacks) do
                if value == callback then table.remove(attackCallbacks, index); return true end
            end
            return false
        end,
    },
}
env.Events = setmetatable({}, {
    __index = function(target, key)
        local event = newEvent()
        rawset(target, key, event)
        return event
    end,
})

local nativeFiles = {
    ["ISBaseObject"] = "shared/ISBaseObject.lua",
    ["TimedActions/ISBaseTimedAction"] = "shared/TimedActions/ISBaseTimedAction.lua",
    ["TimedActions/ISReloadWeaponAction"] = "shared/TimedActions/ISReloadWeaponAction.lua",
    ["TimedActions/ISUpgradeWeapon"] = "shared/TimedActions/ISUpgradeWeapon.lua",
    ["TimedActions/ISRemoveWeaponUpgrade"] = "shared/TimedActions/ISRemoveWeaponUpgrade.lua",
}

local nativeLoaded = {}
local nativeValues = {}
env.require = function(name)
    local relative = nativeFiles[name]
    if not relative then error("unexpected native require " .. tostring(name)) end
    if nativeLoaded[name] then return nativeValues[name] end
    local chunk = assert(loadfile(sourceRoot .. "/" .. relative), "configured native source unavailable: " .. name)
    setfenv(chunk, env)
    local result = chunk()
    nativeLoaded[name] = true
    nativeValues[name] = result
    return result
end

env.require("TimedActions/ISBaseTimedAction")
env.require("TimedActions/ISReloadWeaponAction")
env.require("TimedActions/ISUpgradeWeapon")
env.require("TimedActions/ISRemoveWeaponUpgrade")

expect(type(env.ISReloadWeaponAction) == "table", "installed reload action loads")
expect(type(env.ISReloadWeaponAction.attackHook) == "function", "installed reload action exposes the stock attack hook")
expect(type(env.ISReloadWeaponAction.canShoot) == "function", "installed reload action exposes canShoot")
expect(type(env.ISUpgradeWeapon.isValid) == "function" and type(env.ISUpgradeWeapon.complete) == "function",
    "installed upgrade action exposes isValid and complete")
expect(type(env.ISRemoveWeaponUpgrade.isValid) == "function" and type(env.ISRemoveWeaponUpgrade.complete) == "function",
    "installed remove upgrade action exposes isValid and complete")

local stockAttackHook = env.ISReloadWeaponAction.attackHook
local stockUpgradeIsValid = env.ISUpgradeWeapon.isValid
local stockUpgradeComplete = env.ISUpgradeWeapon.complete
local stockRemoveIsValid = env.ISRemoveWeaponUpgrade.isValid
local stockRemoveComplete = env.ISRemoveWeaponUpgrade.complete
expect(#attackCallbacks == 1 and attackCallbacks[1] == stockAttackHook,
    "the installed reload action registers exactly one stock attack callback")

local Loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
Loader.install(env, env.require)

local policy = env.require("improvised-suppressor/SuppressorPolicy")
local FirearmSuppressorB42 = env.require("modelus-core/FirearmSuppressorB42")

expect(FirearmSuppressorB42.installAttackDispatcher(policy), "the dispatcher installs against the installed action")
expect(#attackCallbacks == 1, "exactly one attack callback remains after the dispatcher install")
expect(attackCallbacks[1] ~= stockAttackHook, "the captured stock callback is no longer registered")
expect(env.ISReloadWeaponAction.attackHook == stockAttackHook,
    "the installed reload action keeps the same stock attack hook instance")
expect(FirearmSuppressorB42.installAttackDispatcher(policy), "a repeated dispatcher install is accepted")
expect(#attackCallbacks == 1, "a repeated dispatcher install adds no second dispatcher")
expect(env.ISUpgradeWeapon.isValid == stockUpgradeIsValid and env.ISUpgradeWeapon.complete == stockUpgradeComplete,
    "the installed upgrade action is not patched by the feature")
expect(env.ISRemoveWeaponUpgrade.isValid == stockRemoveIsValid
    and env.ISRemoveWeaponUpgrade.complete == stockRemoveComplete,
    "the installed remove upgrade action is not patched by the feature")

local scriptsRoot = sourceRoot:gsub("/lua/?$", "")
local weaponPartText = readFile(scriptsRoot .. "/scripts/generated/items/weaponpart.txt")
local chokeBlock = readBlock(weaponPartText, "ChokeTubeImproved")
expect(chokeBlock ~= nil and chokeBlock:find("MountOn = Base.Shotgun;Base.DoubleBarrelShotgun", 1, true) ~= nil,
    "the installed improved choke still declares the shotgun mount list")
expect(chokeBlock ~= nil and chokeBlock:find("PartType = Canon", 1, true) ~= nil,
    "the installed improved choke still declares the canon slot")
local laserBlock = readBlock(weaponPartText, "Laser")
expect(laserBlock ~= nil and laserBlock:find("PartType = Canon", 1, true) ~= nil,
    "the installed laser still occupies the canon slot")
local gunLightBlock = readBlock(weaponPartText, "GunLight")
expect(gunLightBlock ~= nil and gunLightBlock:find("PartType = Canon", 1, true) ~= nil,
    "the installed gun light still occupies the canon slot")

local weaponText = readFile(scriptsRoot .. "/scripts/generated/items/weapon.txt")
for _, mapping in ipairs({
    { "Pistol", "100", "30", "M9Shoot" },
    { "Pistol2", "70", "50", "M1911Shoot" },
    { "Pistol3", "120", "75", "DesertEagleShoot" },
}) do
    local block = readBlock(weaponText, mapping[1])
    expect(block ~= nil, "the installed weapon script still declares " .. mapping[1])
    expect(block ~= nil and block:find("SoundRadius = " .. mapping[2], 1, true) ~= nil,
        "the installed " .. mapping[1] .. " keeps its sound radius")
    expect(block ~= nil and block:find("SoundVolume = " .. mapping[3], 1, true) ~= nil,
        "the installed " .. mapping[1] .. " keeps its sound volume")
    expect(block ~= nil and block:find("SwingSound = " .. mapping[4], 1, true) ~= nil,
        "the installed " .. mapping[1] .. " keeps its swing sound")
end

expect(FirearmSuppressorB42.uninstallAttackDispatcher(), "the dispatcher uninstalls against the installed action")
expect(#attackCallbacks == 1 and attackCallbacks[1] == stockAttackHook,
    "the uninstall restores the captured stock attack callback")
expect(FirearmSuppressorB42.isAttackDispatcherActive() == false,
    "the uninstall leaves no active shot dispatcher")
expect(FirearmSuppressorB42.installAttackDispatcher(policy), "the dispatcher reinstalls after the uninstall")
expect(#attackCallbacks == 1 and attackCallbacks[1] ~= stockAttackHook,
    "the reinstalled dispatcher again replaces the stock attack callback")

print("PASS tests/lua/improvised_suppressor_vanilla_test.lua (" .. assertions
    .. " assertions; installed native Lua with engine doubles)")
return assertions