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
local eventHandlers = {}
local activeTrace
local function record(...)
    if not activeTrace then return end
    activeTrace[#activeTrace + 1] = { ... }
end
local function newEvent(name)
    local handlers = {}
    eventHandlers[name] = handlers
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
env.instanceof = function(value, className)
    if type(value) ~= "table" or type(value.classes) ~= "table" then return false end
    for _, name in ipairs(value.classes) do
        if name == className then return true end
    end
    return false
end
env.getDebug = function() return false end
env.getCore = function() return { getGameAndBuildVersion = function() return "42.22.2" end } end
env.print = function() end
env.ISTimedActionQueue = {
    clear = function(character)
        record("queue.clear")
        if character and character.clearEffect then character:clearEffect() end
    end,
    add = function(action) return action end,
}
local sandboxMultiplier = 1
env.getSandboxOptions = function()
    return {
        getOptionByName = function(_, name)
            record("sandbox.option", name)
            return { getValue = function() record("sandbox.value"); return sandboxMultiplier end }
        end,
    }
end
local scriptSounds = {}
env.getScriptManager = function()
    return {
        getGameSound = function(_, name)
            record("script.sound", name)
            return scriptSounds[name]
        end,
    }
end
env.Hook = {
    Attack = {
        Add = function(callback) attackCallbacks[#attackCallbacks + 1] = callback end,
        Remove = function(callback)
            for index, value in ipairs(attackCallbacks) do
                if value == callback then table.remove(attackCallbacks, index); return end
            end
        end,
    },
}
env.Events = setmetatable({}, {
    __index = function(target, key)
        local event = newEvent(key)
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
local nativeCanShoot = env.ISReloadWeaponAction.canShoot
env.ISReloadWeaponAction.canShoot = function(character, weapon)
    record("canShoot")
    return nativeCanShoot(character, weapon)
end
local stockOnShoot = env.ISReloadWeaponAction.onShoot
local stockAttackFinished = env.ISReloadWeaponAction.OnPlayerAttackFinished
local stockUpgradeIsValid = env.ISUpgradeWeapon.isValid
local stockUpgradeComplete = env.ISUpgradeWeapon.complete
local stockRemoveIsValid = env.ISRemoveWeaponUpgrade.isValid
local stockRemoveComplete = env.ISRemoveWeaponUpgrade.complete
expect(#attackCallbacks == 1 and attackCallbacks[1] == stockAttackHook,
    "the installed reload action registers exactly one stock attack callback")
expect(#eventHandlers.OnWeaponSwingHitPoint == 1
    and eventHandlers.OnWeaponSwingHitPoint[1] == stockOnShoot,
    "native onShoot remains registered once on the weapon hit-point event")
expect(#eventHandlers.OnPlayerAttackFinished == 1
    and eventHandlers.OnPlayerAttackFinished[1] == stockAttackFinished,
    "native attack-finished handling remains registered once")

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

local function newPart(marked)
    local part = {
        classes = { "InventoryItem", "WeaponPart" },
        fullType = policy.CHOKE_TYPE,
        partType = "Canon",
        modData = marked and { [policy.MARKER_KEY] = true } or nil,
    }
    function part:getFullType() return self.fullType end
    function part:getPartType() return self.partType end
    function part:hasModData() return self.modData ~= nil end
    function part:getModData() return self.modData end
    return part
end

local function newWeapon(options)
    options = options or {}
    local weapon = {
        classes = { "InventoryItem", "HandWeapon" },
        fullType = options.fullType or "Base.Pistol",
        soundRadius = options.soundRadius or 100,
        soundVolume = options.soundVolume or 30,
        swingSound = options.swingSound or "M9Shoot",
        fireMode = options.fireMode or "Single",
        ranged = options.ranged ~= false,
        selectFire = options.selectFire == true,
        jammed = options.jammed == true,
        chamberPresent = options.chamberPresent == true,
        roundChambered = options.roundChambered == true,
        ammo = options.ammo == nil and 1 or options.ammo,
        part = options.marked and newPart(true) or options.part,
    }
    function weapon:getFullType() return weapon.fullType end
    function weapon:getWeaponPart(partType)
        if weapon.part and weapon.part.partType == partType then return weapon.part end
        return nil
    end
    function weapon:isRanged() record("weapon.isRanged"); return weapon.ranged end
    function weapon:isSelectFire() record("weapon.isSelectFire"); return weapon.selectFire end
    function weapon:getFireMode() record("weapon.getFireMode"); return weapon.fireMode end
    function weapon:isJammed() record("weapon.isJammed"); return weapon.jammed end
    function weapon:haveChamber() record("weapon.haveChamber"); return weapon.chamberPresent end
    function weapon:isRoundChambered() record("weapon.isRoundChambered"); return weapon.roundChambered end
    function weapon:getCurrentAmmoCount() record("weapon.getCurrentAmmoCount"); return weapon.ammo end
    function weapon:getSwingSound() record("weapon.getSwingSound"); return weapon.swingSound end
    function weapon:getSoundRadius() record("weapon.getSoundRadius"); return weapon.soundRadius end
    function weapon:getSoundVolume() record("weapon.getSoundVolume"); return weapon.soundVolume end
    return weapon
end

local function newCharacter(options, weapon)
    options = options or {}
    local character = {
        classes = options.classes or { "IsoPlayer" },
        attackStarted = options.attackStarted == true,
        authorized = options.authorized ~= false,
        rangedShove = options.shove == true,
        outside = options.outside ~= false,
        vehicle = options.vehicle,
        unlimitedAmmo = options.unlimitedAmmo == true,
        loopAlreadyPlaying = options.loopAlreadyPlaying == true,
        handle = options.handle == nil and 42 or options.handle,
        returnNilHandle = options.returnNilHandle == true,
        clearEffectValue = options.clearEffect,
    }
    character.emitter = {
        setVolume = function(_, handle, gain) record("emitter.setVolume", handle, gain) end,
    }
    function character:isAttackStarted() record("character.isAttackStarted"); return character.attackStarted end
    function character:isAuthorizeMeleeAction() record("character.isAuthorizeMeleeAction"); return character.authorized end
    function character:isDoShove() record("character.isDoShove"); return character.rangedShove end
    function character:isUnlimitedAmmo() record("character.isUnlimitedAmmo"); return character.unlimitedAmmo end
    function character:isOutside() record("character.isOutside"); return character.outside end
    function character:getVehicle() record("character.getVehicle"); return character.vehicle end
    function character:getEmitter() return character.emitter end
    function character:playRangedWeaponShootSound(sound)
        record("character.playRangedWeaponShootSound", sound)
        if character.returnNilHandle then return nil end
        return character.handle
    end
    function character:isPlayingAttackLoopSound(sound)
        record("character.isPlayingAttackLoopSound", sound)
        return character.loopAlreadyPlaying
    end
    function character:startAttackLoopSound(sound) record("character.startAttackLoopSound", sound) end
    function character:addWorldSoundUnlessInvisible(radius, volume, invisible)
        record("character.worldSound", radius, volume, invisible)
    end
    function character:DoAttack(delta) record("character.DoAttack", delta) end
    function character:setRangedWeaponEmpty(value) record("character.setRangedWeaponEmpty", value) end
    function character:clearEffect()
        if character.clearEffectValue == "unjam" then weapon.jammed = false end
        if character.clearEffectValue == "jam" then weapon.jammed = true end
    end
    return character
end

local function makeFixture(options)
    options = options or {}
    local weapon = newWeapon(options.weapon)
    local character = newCharacter(options.character, weapon)
    return character, weapon
end

local function invokeWithTrace(callback, character, delta, weapon)
    local trace = {}
    activeTrace = trace
    local ok, result = pcall(callback, character, delta, weapon)
    activeTrace = nil
    expect(ok, "native/dispatcher callback completes without fixture error")
    return trace, result
end

local function compareWithStock(label, options, changes)
    changes = changes or {}
    local nativeCharacter, nativeWeapon = makeFixture(options)
    local modelCharacter, modelWeapon = makeFixture(options)
    local nativeTrace, nativeResult = invokeWithTrace(stockAttackHook, nativeCharacter,
        options.delta, nativeWeapon)
    local modelTrace, modelResult = invokeWithTrace(attackCallbacks[1], modelCharacter,
        options.delta, modelWeapon)
    expect(nativeResult == modelResult, label .. ": callback return value is preserved")

    local modelWithoutGain = {}
    local gains = 0
    for _, entry in ipairs(modelTrace) do
        if entry[1] == "emitter.setVolume" then
            gains = gains + 1
        else
            modelWithoutGain[#modelWithoutGain + 1] = entry
        end
    end
    expect(gains == (changes.gain and 1 or 0), label .. ": only the permitted shot gain differs")
    expect(#nativeTrace == #modelWithoutGain, label .. ": native and dispatcher trace lengths match")
    for index, nativeEntry in ipairs(nativeTrace) do
        local modelEntry = modelWithoutGain[index]
        expect(modelEntry ~= nil and nativeEntry[1] == modelEntry[1],
            label .. ": native call order matches at trace index " .. index)
        if nativeEntry[1] == "character.worldSound" and changes.scaleRadius then
            expect(nativeEntry[3] == modelEntry[3] and nativeEntry[4] == modelEntry[4]
                and modelEntry[2] == math.max(1, math.floor(nativeEntry[2] * policy.WORLD_RADIUS_MULTIPLIER)),
                label .. ": only the non-Auto world radius is scaled")
        else
            expect(#nativeEntry == #modelEntry, label .. ": argument count matches at trace index " .. index)
            for argument = 2, #nativeEntry do
                expect(nativeEntry[argument] == modelEntry[argument],
                    label .. ": arguments match at trace " .. index .. ", arg " .. argument)
            end
        end
    end
    return nativeTrace, modelTrace, modelCharacter, modelWeapon
end

for _, pistol in ipairs({
    { type = "Base.Pistol", radius = 100, volume = 30, sound = "M9Shoot" },
    { type = "Base.Pistol2", radius = 70, volume = 50, sound = "M1911Shoot" },
    { type = "Base.Pistol3", radius = 120, volume = 75, sound = "DesertEagleShoot" },
}) do
    local _, modelTrace, character = compareWithStock("marked " .. pistol.type, {
        weapon = { fullType = pistol.type, soundRadius = pistol.radius, soundVolume = pistol.volume,
            swingSound = pistol.sound, marked = true },
    }, { gain = true, scaleRadius = true })
    local gainCount, soundCount, worldCount, attackCount = 0, 0, 0, 0
    for _, entry in ipairs(modelTrace) do
        if entry[1] == "emitter.setVolume" then
            gainCount = gainCount + 1
            expect(entry[2] == 42 and entry[3] == policy.SHOT_GAIN,
                "marked " .. pistol.type .. " applies the requested per-handle gain")
        elseif entry[1] == "character.playRangedWeaponShootSound" then soundCount = soundCount + 1
        elseif entry[1] == "character.worldSound" then worldCount = worldCount + 1
        elseif entry[1] == "character.DoAttack" then attackCount = attackCount + 1 end
    end
    expect(gainCount == 1 and soundCount == 1 and worldCount == 1 and attackCount == 1
        and character ~= nil, "marked " .. pistol.type .. " emits exactly one shot and world sound")
end

compareWithStock("ordinary choke", {
    weapon = { fullType = "Base.Pistol", part = newPart(false) },
})
compareWithStock("no Canon", { weapon = { fullType = "Base.Pistol" } })
compareWithStock("unsupported marked rifle", {
    weapon = { fullType = "Base.AssaultRifle", fireMode = "Auto", marked = true },
})
compareWithStock("unmarked M16 Auto", {
    weapon = { fullType = "Base.AssaultRifle", fireMode = "Auto", swingSound = "M16Shoot" },
})
compareWithStock("unmarked M16 Single", {
    weapon = { fullType = "Base.AssaultRifle", fireMode = "Single", swingSound = "M16Shoot" },
})
scriptSounds["M16ShootFullAuto"] = {}
compareWithStock("unmarked M16 Auto with loop", {
    weapon = { fullType = "Base.AssaultRifle", fireMode = "Auto", swingSound = "M16Shoot" },
})
compareWithStock("unmarked M16 Auto already playing", {
    weapon = { fullType = "Base.AssaultRifle", fireMode = "Auto", swingSound = "M16Shoot" },
    character = { loopAlreadyPlaying = true },
})
scriptSounds["M16ShootFullAuto"] = nil

for _, handleOptions in ipairs({ { handle = 0 }, { returnNilHandle = true } }) do
    compareWithStock("marked non-Auto with absent audio handle", {
        weapon = { fullType = "Base.Pistol", marked = true },
        character = handleOptions,
    }, { scaleRadius = true })
end

compareWithStock("empty chamber", {
    weapon = { fullType = "Base.Pistol", marked = true, chamberPresent = true, roundChambered = false },
})
compareWithStock("zero ammo without chamber", {
    weapon = { fullType = "Base.Pistol", marked = true, ammo = 0 },
})
compareWithStock("jammed", {
    weapon = { fullType = "Base.Pistol", marked = true, jammed = true },
})
compareWithStock("jam bypassed by unlimited ammo", {
    weapon = { fullType = "Base.Pistol", marked = true, jammed = true },
    character = { unlimitedAmmo = true },
}, { gain = true, scaleRadius = true })
compareWithStock("selectable Safe precedes unlimited ammo", {
    weapon = { fullType = "Base.Pistol", marked = true, selectFire = true, fireMode = "Safe" },
    character = { unlimitedAmmo = true },
})
compareWithStock("selectable Safe without unlimited ammo", {
    weapon = { fullType = "Base.Pistol", marked = true, selectFire = true, fireMode = "Safe" },
})
compareWithStock("started attack", {
    weapon = { fullType = "Base.Pistol", marked = true },
    character = { attackStarted = true },
})
compareWithStock("unauthorized attack", {
    weapon = { fullType = "Base.Pistol", marked = true },
    character = { authorized = false },
})
compareWithStock("queue clear changes jammed to shootable", {
    weapon = { fullType = "Base.Pistol", marked = true, jammed = true },
    character = { clearEffect = "unjam" },
}, { gain = true, scaleRadius = true })
compareWithStock("queue clear changes shootable to jammed", {
    weapon = { fullType = "Base.Pistol", marked = true },
    character = { clearEffect = "jam" },
})
compareWithStock("marked shove outside vehicle", {
    weapon = { fullType = "Base.Pistol", marked = true },
    character = { shove = true },
}, { });
compareWithStock("marked shove inside vehicle", {
    weapon = { fullType = "Base.Pistol", marked = true },
    character = { shove = true, vehicle = {} },
})
compareWithStock("marked shove with nonzero charge", {
    weapon = { fullType = "Base.Pistol", marked = true },
    character = { shove = true },
    delta = 0.6,
})
compareWithStock("marked melee on foot with charge", {
    weapon = { fullType = "Base.Pistol", marked = true, ranged = false },
    delta = 0.6,
})
compareWithStock("marked melee in vehicle", {
    weapon = { fullType = "Base.Pistol", marked = true, ranged = false },
    character = { vehicle = {} },
})
for _, scenario in ipairs({
    { label = "live ranged", weapon = { marked = true }, clears = 1, attacks = 1, delta = 0 },
    { label = "started", weapon = { marked = true }, character = { attackStarted = true }, clears = 1, attacks = 0 },
    { label = "unauthorized", weapon = { marked = true }, character = { authorized = false }, clears = 1, attacks = 0 },
    { label = "shove nil charge", weapon = { marked = true }, character = { shove = true }, clears = 2, attacks = 1, delta = 0 },
    { label = "shove charged in vehicle", weapon = { marked = true }, character = { shove = true, vehicle = {} },
        charge = 0.6, clears = 2, attacks = 1, delta = 0.6 },
    { label = "marked melee foot", weapon = { marked = true, ranged = false }, charge = 0.6,
        clears = 2, attacks = 1, delta = 0.6 },
    { label = "marked melee vehicle", weapon = { marked = true, ranged = false }, character = { vehicle = {} },
        clears = 1, attacks = 0 },
    { label = "unmarked melee foot", weapon = { ranged = false }, clears = 2, attacks = 1, delta = 0 },
    { label = "unmarked melee vehicle", weapon = { ranged = false }, character = { vehicle = {} },
        clears = 1, attacks = 0 },
}) do
    local character, weapon = makeFixture({ weapon = scenario.weapon, character = scenario.character })
    local trace = invokeWithTrace(attackCallbacks[1], character, scenario.charge, weapon)
    local clears, attacks = 0, 0
    for _, entry in ipairs(trace) do
        if entry[1] == "queue.clear" then clears = clears + 1 end
        if entry[1] == "character.DoAttack" then
            attacks = attacks + 1
            expect(entry[2] == scenario.delta, scenario.label .. ": exact attack charge")
        end
    end
    expect(clears == scenario.clears and attacks == scenario.attacks,
        scenario.label .. ": explicit queue-clear and attack counts")
end
compareWithStock("unmarked melee on foot with charge", {
    weapon = { fullType = "Base.Pistol", ranged = false },
    delta = 0.6,
})
compareWithStock("unmarked melee in vehicle with nil charge", {
    weapon = { fullType = "Base.Pistol", ranged = false },
    character = { vehicle = {} },
})

scriptSounds["M9ShootFullAuto"] = {}
local _, autoTrace, autoCharacter = compareWithStock("forced marked Auto with loop", {
    weapon = { fullType = "Base.Pistol", marked = true, fireMode = "Auto" },
})
expect(autoCharacter ~= nil, "the Auto fixture ran")
local loopStarted = false
for _, entry in ipairs(autoTrace) do
    if entry[1] == "character.startAttackLoopSound" then loopStarted = true end
    expect(entry[1] ~= "emitter.setVolume", "Auto loop does not apply the one-shot gain")
end
expect(loopStarted, "forced marked Auto starts the existing native loop")
scriptSounds["M9ShootFullAuto"] = nil
local _, autoFallbackTrace = compareWithStock("forced marked Auto with no loop", {
    weapon = { fullType = "Base.Pistol", marked = true, fireMode = "Auto" },
})
local autoFallbackSound = false
for _, entry in ipairs(autoFallbackTrace) do
    if entry[1] == "character.playRangedWeaponShootSound" then autoFallbackSound = true end
    expect(entry[1] ~= "emitter.setVolume", "Auto one-shot fallback remains unattenuated")
end
expect(autoFallbackSound, "forced marked Auto without a loop keeps the native one-shot fallback")
scriptSounds["M9ShootFullAuto"] = {}
compareWithStock("forced marked Auto with already-playing loop", {
    weapon = { fullType = "Base.Pistol", marked = true, fireMode = "Auto" },
    character = { loopAlreadyPlaying = true },
})
scriptSounds["M9ShootFullAuto"] = nil

expect(env.ISReloadWeaponAction.onShoot == stockOnShoot
    and env.ISReloadWeaponAction.OnPlayerAttackFinished == stockAttackFinished
    and eventHandlers.OnWeaponSwingHitPoint[1] == stockOnShoot
    and eventHandlers.OnPlayerAttackFinished[1] == stockAttackFinished,
    "native ammo and attack-finished handlers keep their original identities and registrations")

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
