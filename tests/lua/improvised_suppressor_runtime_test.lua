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

local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function newList()
    local values = {}
    local list = {}
    function list:add(value) values[#values + 1] = value; return true end
    function list:size() return #values end
    function list:get(index) return values[index + 1] end
    function list:values() return values end
    return list
end

local nextId = 1000
local diagnosticLines = {}
local function record(trace, ...)
    if not trace then return end
    trace[#trace + 1] = { ... }
end
local function loggedLine(lines, needle, after)
    for index = after or 1, #lines do
        if lines[index]:find(needle, 1, true) then return lines[index], index end
    end
    return nil
end
local function newItem(options)
    options = options or {}
    local item = {
        classes = options.classes or { "InventoryItem" },
        fullType = options.fullType,
        category = options.category,
        name = options.name or options.fullType,
        customName = options.customName == true,
        broken = options.broken == true,
        partType = options.partType,
        fluidContainer = options.fluidContainer == true,
        fluidEmpty = options.fluidEmpty == true,
        drainable = options.drainable == true,
        uses = options.uses,
        maxUses = options.maxUses,
        modData = options.modData,
        container = nil,
        id = nextId,
        mountOn = options.mountOn,
        maxRange = options.maxRange,
        spreadModifier = options.spreadModifier,
        mountOnOverride = options.mountOnOverride,
        failSetName = options.failSetName == true,
        useCount = 0,
        setMountOnCalls = {},
        setMaxRangeCalls = {},
        setSpreadModifierCalls = {},
    }
    function item:getFullType() return item.fullType end
    function item:getCategory() return item.category end
    function item:isBroken() return item.broken == true end
    function item:getPartType() return item.partType end
    function item:hasModData()
        return item.modData ~= nil and next(item.modData) ~= nil
    end
    function item:getModData()
        if item.modData == nil then item.modData = {} end
        return item.modData
    end
    function item:isFluidContainer() return item.fluidContainer == true end
    function item:isEmptyOfFluid() return item.fluidEmpty == true end
    function item:IsDrainable() return item.drainable == true end
    function item:getCurrentUses() return item.uses end
    function item:getMaxUses() return item.maxUses end
    function item:setCurrentUses(value) item.uses = value end
    function item:getName() return item.name end
    function item:setName(value)
        if item.failSetName then error("injected setName failure") end
        item.name = value
    end
    function item:isCustomName() return item.customName == true end
    function item:setCustomName(value)
        item.customName = value == true
        item:getModData()["customName"] = item.name
    end
    function item:getContainer() return item.container end
    function item:getID() return item.id end
    function item:setMountOn(list)
        item.setMountOnCalls[#item.setMountOnCalls + 1] = list
        item.mountOn = {}
        for index = 0, list:size() - 1 do item.mountOn[#item.mountOn + 1] = list:get(index) end
    end
    function item:getMountOn()
        local list = newList()
        local source = item.mountOnOverride or item.mountOn or {}
        for _, value in ipairs(source) do list:add(value) end
        return list
    end
    function item:setMaxRange(value)
        item.setMaxRangeCalls[#item.setMaxRangeCalls + 1] = value
        item.maxRange = value
    end
    function item:getMaxRange() return item.maxRange end
    function item:setSpreadModifier(value)
        item.setSpreadModifierCalls[#item.setSpreadModifierCalls + 1] = value
        item.spreadModifier = value
    end
    function item:getSpreadModifier() return item.spreadModifier end
    function item:Use()
        item.useCount = item.useCount + 1
        item.uses = item.uses - 1
        if item.uses <= 0 and item.container then item.container:Remove(item) end
    end
    return item
end

local function newContainer()
    local container = { items = {} }
    function container:getItems()
        local list = newList()
        for _, item in ipairs(container.items) do list:add(item) end
        return list
    end
    function container:AddItem(item)
        container.items[#container.items + 1] = item
        item.container = container
        return item
    end
    function container:Remove(item)
        for index, value in ipairs(container.items) do
            if value == item then
                table.remove(container.items, index)
                item.container = nil
                return true
            end
        end
        return false
    end
    function container:contains(item)
        for _, value in ipairs(container.items) do
            if value == item then return true end
        end
        return false
    end
    return container
end

local function newWeapon(options)
    options = options or {}
    local weapon = {
        classes = { "InventoryItem", "HandWeapon" },
        fullType = options.fullType,
        soundRadius = options.soundRadius,
        soundVolume = options.soundVolume,
        swingSound = options.swingSound,
        fireMode = options.fireMode or "Single",
        parts = options.parts or {},
        selectFire = options.selectFire == true,
        jammed = options.jammed == true,
        chamberPresent = options.haveChamber == true,
        roundChambered = options.roundChambered == true,
        currentAmmo = options.currentAmmo or 1,
        ranged = options.ranged ~= false,
        soundRadiusWrites = 0,
        maxRangeWrites = 0,
        spreadWrites = 0,
        soundRadiusReads = 0,
        container = nil,
        id = nextId,
    }
    function weapon:getFullType() return weapon.fullType end
    function weapon:isRanged() record(options.trace, "weapon.isRanged"); return weapon.ranged == true end
    function weapon:getSoundRadius()
        weapon.soundRadiusReads = weapon.soundRadiusReads + 1
        record(options.trace, "weapon.getSoundRadius")
        return weapon.soundRadius
    end
    function weapon:setSoundRadius(value) weapon.soundRadiusWrites = weapon.soundRadiusWrites + 1 end
    function weapon:getSoundVolume() record(options.trace, "weapon.getSoundVolume"); return weapon.soundVolume end
    function weapon:getSwingSound() record(options.trace, "weapon.getSwingSound"); return weapon.swingSound end
    function weapon:getFireMode() record(options.trace, "weapon.getFireMode"); return weapon.fireMode end
    function weapon:isSelectFire() return weapon.selectFire end
    function weapon:isJammed() return weapon.jammed end
    function weapon:haveChamber() return weapon.chamberPresent end
    function weapon:isRoundChambered() return weapon.roundChambered end
    function weapon:getCurrentAmmoCount() return weapon.currentAmmo end
    function weapon:getWeaponPart(partType)
        for _, part in ipairs(weapon.parts) do
            if part.partType == partType then return part end
        end
        return nil
    end
    function weapon:getAllWeaponParts()
        local list = newList()
        for _, part in ipairs(weapon.parts) do list:add(part) end
        return list
    end
    function weapon:setMaxRange(value) weapon.maxRangeWrites = weapon.maxRangeWrites + 1 end
    function weapon:setProjectileSpread(value) weapon.spreadWrites = weapon.spreadWrites + 1 end
    function weapon:getContainer() return weapon.container end
    function weapon:getID() return weapon.id end
    return weapon
end

local function newCharacter(options)
    options = options or {}
    local character = {}
    character.classes = options.classes or { "IsoPlayer" }
    character.root = options.root
    character.outside = options.outside ~= false
    character.shove = options.shove == true
    character.attackStarted = options.attackStarted == true
    character.authorizeMelee = options.authorizeMelee ~= false
    character.instant = options.instant == true
    character.playerNum = options.playerNum or 0
    character.vehicle = options.vehicle
    character.trace = options.trace
    character.shots = {}
    character.gains = {}
    character.worldSounds = {}
    character.attacks = 0
    character.playedSoundCalls = 0
    character.cleared = 0
    character.emitter = { setVolume = function(_, handle, gain)
        record(options.trace, "emitter.setVolume", handle, gain)
        if options.failSetVolume then error(options.failSetVolume) end
        character.gains[#character.gains + 1] = { handle = handle, gain = gain }
    end }
    function character:getInventory() return character.root end
    function character:getPlayerNum() return character.playerNum end
    function character:isOutside() record(options.trace, "character.isOutside"); return character.outside == true end
    function character:isDoShove() record(options.trace, "character.isDoShove"); return character.shove == true end
    function character:isAttackStarted() record(options.trace, "character.isAttackStarted"); return character.attackStarted == true end
    function character:isAuthorizeMeleeAction()
        record(options.trace, "character.isAuthorizeMeleeAction")
        return character.authorizeMelee == true
    end
    function character:isTimedActionInstant() return character.instant == true end
    function character:getVehicle() record(options.trace, "character.getVehicle"); return character.vehicle end
    function character:isUnlimitedAmmo() return options.unlimitedAmmo == true end
    function character:isPlayingAttackLoopSound(sound)
        record(options.trace, "character.isPlayingAttackLoopSound", sound)
        return options.loopAlreadyPlaying == true
    end
    function character:startAttackLoopSound(sound)
        record(options.trace, "character.startAttackLoopSound", sound)
        character.loopStarted = sound
    end
    function character:getEmitter() return character.emitter end
    function character:playRangedWeaponShootSound(sound)
        record(options.trace, "character.playRangedWeaponShootSound", sound)
        character.playedSoundCalls = character.playedSoundCalls + 1
        if options.nilShotHandle then return nil end
        if options.shotHandle ~= nil then
            character.shots[#character.shots + 1] = sound
            return options.shotHandle
        end
        character.shots[#character.shots + 1] = sound
        return 4242
    end
    function character:addWorldSoundUnlessInvisible(radius, volume, invisible)
        record(options.trace, "character.addWorldSoundUnlessInvisible", radius, volume, invisible)
        character.worldSounds[#character.worldSounds + 1] =
            { radius = radius, volume = volume, invisible = invisible }
    end
    function character:DoAttack(delta)
        record(options.trace, "character.DoAttack", delta)
        character.attacks = character.attacks + 1
    end
    function character:setRangedWeaponEmpty(value)
        record(options.trace, "character.setRangedWeaponEmpty", value)
        character.rangedWeaponEmpty = value
    end
    return character
end

local buildVersion = "42.22.2"
local sandboxMultiplier = 1
local player
local otherPlayer
local attackCallbacks = {}
local queuedActions = {}
local prefillHandlers = {}
local menuHandlers = {}
local removedContainers = {}
local addedContainers = {}

local env = {}
setmetatable(env, { __index = _G })

env.instanceof = function(value, className)
    if type(value) ~= "table" or type(value.classes) ~= "table" then return false end
    for _, name in ipairs(value.classes) do
        if name == className then return true end
    end
    return false
end
env.getCore = function()
    return { getGameAndBuildVersion = function() return buildVersion end }
end
env.isClient = function() return false end
env.isServer = function() return false end
env.getSpecificPlayer = function(playerNum)
    if playerNum == 0 then return player end
    if playerNum == 1 then return otherPlayer end
    return nil
end
env.getDebug = function() return false end
env.print = function(line) diagnosticLines[#diagnosticLines + 1] = line end
env.getText = function(key) return key end
env.ArrayList = { new = function() return newList() end }
env.getSandboxOptions = function()
    return {
        getOptionByName = function(_, name)
            return { getValue = function() return sandboxMultiplier end }
        end,
    }
end
env.scriptSounds = {}
env.getScriptManager = function()
    return { getGameSound = function(_, name)
        return env.scriptSounds[name]
    end }
end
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
local function newEvent(handlers)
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
env.Events = {
    OnPreFillInventoryObjectContextMenu = newEvent(prefillHandlers),
    OnFillInventoryObjectContextMenu = newEvent(menuHandlers),
}
env.ISTimedActionQueue = {
    clear = function(character)
        if character then
            record(character.trace, "queue.clear")
            character.cleared = character.cleared + 1
        end
    end,
    add = function(action) queuedActions[#queuedActions + 1] = action; return action end,
}
env.sendRemoveItemFromContainer = function(container, item)
    removedContainers[#removedContainers + 1] = { container = container, item = item }
end
env.sendAddItemToContainer = function(container, item)
    addedContainers[#addedContainers + 1] = { container = container, item = item }
end

local baseAction = {}
baseAction.__index = baseAction
function baseAction:derive(name)
    local derived = { Type = name }
    derived.__index = derived
    return setmetatable(derived, { __index = self })
end
function baseAction:new(character)
    local o = {}
    setmetatable(o, self)
    self.__index = self
    o.character = character
    o.maxTime = -1
    return o
end
function baseAction:perform() end
env.ISBaseTimedAction = baseAction

local mockPane = {}
function mockPane.getActualItems(items)
    local result, seen = {}, {}
    for _, item in ipairs(items or {}) do
        if env.instanceof(item, "InventoryItem") then
            if not seen[item] then seen[item] = true; result[#result + 1] = item end
        end
    end
    return result
end
env.ISInventoryPane = mockPane
env.ISInventoryPaneContextMenu = { addToolTip = function() return {} end }

local originalCalls = 0
local originalReturn = "stock-result"
local originalArguments
local originalHook = function(character, chargeDelta, weapon)
    originalCalls = originalCalls + 1
    originalArguments = { character, chargeDelta, weapon }
    if character then character.originalCalls = (character.originalCalls or 0) + 1 end
    return originalReturn
end
local canShootResult = true
local nativeActionModule = {
    attackHook = originalHook,
    canShoot = function(character, weapon)
        record(character and character.trace, "canShoot", character, weapon)
        if weapon:isSelectFire() and weapon:getFireMode() == "Safe" then return false end
        if character:isUnlimitedAmmo() then return true end
        if weapon:isJammed() then return false end
        if weapon:haveChamber() and not weapon:isRoundChambered() then return false end
        if not weapon:haveChamber() and weapon:getCurrentAmmoCount() <= 0 then return false end
        return canShootResult
    end,
}
env.ISReloadWeaponAction = nativeActionModule

env.require = function(name)
    if name == "TimedActions/ISReloadWeaponAction" then
        env.ISReloadWeaponAction = nativeActionModule
        return nativeActionModule
    end
    if name == "TimedActions/ISBaseTimedAction" then return baseAction end
    if name == "TimedActions/ISTimedActionQueue" then return env.ISTimedActionQueue end
    if name == "ISUI/ISInventoryPaneContextMenu" then return env.ISInventoryPaneContextMenu end
    if name == "ISUI/ISInventoryPane" then return mockPane end
    error("unexpected require " .. tostring(name))
end

local Loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
Loader.install(env, env.require)

local policy = env.require("improvised-suppressor/SuppressorPolicy")
local FirearmSuppressorB42 = env.require("modelus-core/FirearmSuppressorB42")

-- ---------------------------------------------------------------- policy ----

expect(policy.CHOKE_TYPES[1] == "Base.ChokeTubeImproved" and policy.CHOKE_TYPES[2] == "Base.ChokeTubeFull",
    "policy supports both vanilla chokes")
expect(policy.BOTTLE_TYPES[1] == "Base.PopBottle" and policy.BOTTLE_TYPES[2] == "Base.PopBottleRare",
    "policy bottle types are the two soda bottles")
expect(policy.PISTOL_TYPES[1] == "Base.Pistol" and policy.PISTOL_TYPES[2] == "Base.Pistol2"
    and policy.PISTOL_TYPES[3] == "Base.Pistol3", "policy pistol types are the three supported pistols")
expect(policy.MARKER_KEY == "ModelusImprovisedSuppressorV1", "policy marker key is stable")
expect(policy.WORLD_RADIUS_MULTIPLIER == 0.30 and policy.SHOT_GAIN == 0.50 and policy.TAPE_CHARGES == 1,
    "policy tuning constants keep their planned values")
expect(policy.TAPE_TYPE == "Base.DuctTape" and policy.DISPLAY_NAME == "Improvised Suppressor",
    "policy tape type and display name keep their planned values")
expect(policy.conversionDisplayName() == "Improvised Suppressor", "policy exposes the literal display name")

local eligibleFacts = { fullType = "Base.ChokeTubeImproved", partType = "Canon", broken = false, converted = false }
expect(policy.isEligibleChoke(eligibleFacts), "eligible choke facts are accepted")
expect(not policy.isEligibleChoke({ fullType = "Base.ChokeTubeImproved", partType = "Scope", broken = false, converted = false }),
    "non canon part is rejected")
expect(policy.isEligibleChoke({ fullType = "Base.ChokeTubeFull", partType = "Canon", broken = false, converted = false }),
    "choke tube full is accepted")
expect(not policy.isEligibleChoke({ fullType = "Base.ChokeTubeImproved", partType = "Canon", broken = true, converted = false }),
    "broken choke is rejected")
expect(not policy.isEligibleChoke({ fullType = "Base.ChokeTubeImproved", partType = "Canon", broken = false, converted = true }),
    "already converted choke is rejected")
expect(not policy.isEligibleChoke(nil), "missing facts are rejected")

expect(policy.isEmptySodaBottle({ fullType = "Base.PopBottle", fluidEmpty = true }),
    "empty soda bottle is accepted")
expect(policy.isEmptySodaBottle({ fullType = "Base.PopBottleRare", fluidEmpty = true }),
    "empty rare soda bottle is accepted")
expect(not policy.isEmptySodaBottle({ fullType = "Base.PopBottle", fluidEmpty = false }),
    "full soda bottle is rejected")
expect(not policy.isEmptySodaBottle({ fullType = "Base.PopBottle", fluidEmpty = nil }),
    "partly filled or unknown soda bottle is rejected")
expect(not policy.isEmptySodaBottle({ fullType = "Base.WaterBottle", fluidEmpty = true }),
    "water bottle is rejected")
expect(not policy.isEmptySodaBottle({ fullType = "Base.SodaCan", fluidEmpty = nil }),
    "can without fluid container is rejected")

expect(policy.isUsableTape({ fullType = "Base.DuctTape", currentUses = 1 }), "usable tape is accepted")
expect(policy.isUsableTape({ fullType = "Base.DuctTape", currentUses = 4 }), "full tape roll is accepted")
expect(not policy.isUsableTape({ fullType = "Base.DuctTape", currentUses = 0 }), "exhausted tape is rejected")
expect(not policy.isUsableTape({ fullType = "Base.DuctTape", currentUses = nil }), "tape without charges is rejected")
expect(not policy.isUsableTape({ fullType = "Base.DuctTape2", currentUses = 2 }), "other drainable is rejected")

expect(policy.isSupportedPistol("Base.Pistol") and policy.isSupportedPistol("Base.Pistol2")
    and policy.isSupportedPistol("Base.Pistol3"), "the three supported pistols are recognised")
expect(not policy.isSupportedPistol("Base.Shotgun") and not policy.isSupportedPistol("Base.Revolver"),
    "unsupported weapons are not pistols")

local bottleFacts = { fullType = "Base.PopBottle", fluidEmpty = true }
local tapeFacts = { fullType = "Base.DuctTape", currentUses = 1 }
expect(policy.canConvert(eligibleFacts, bottleFacts, tapeFacts), "conversion is allowed with every material")
expect(not policy.canConvert(eligibleFacts, bottleFacts, { fullType = "Base.DuctTape", currentUses = 0 }),
    "conversion is refused without tape charges")
expect(not policy.canConvert(eligibleFacts, { fullType = "Base.PopBottle", fluidEmpty = false }, tapeFacts),
    "conversion is refused with a full bottle")
expect(policy.isConverted({ converted = true }) and not policy.isConverted({ converted = false }),
    "converted marker is reported from facts")

-- ------------------------------------------------------------ build gate ----

expect(FirearmSuppressorB42.isSupportedBuild(), "the installed build is supported")
buildVersion = "42.22.1"
expect(not FirearmSuppressorB42.isSupportedBuild(), "another build is not supported")
buildVersion = "42.22.2"
local savedGetCore = env.getCore
env.getCore = function() error("missing core") end
expect(not FirearmSuppressorB42.isSupportedBuild(), "a missing core is not supported")
env.getCore = savedGetCore
expect(FirearmSuppressorB42.isSinglePlayerContext(), "single player context is detected")
expect(FirearmSuppressorB42.isReady(), "the feature reports ready on the supported single player build")

-- ------------------------------------------------------------- part facts ---

local plainChoke = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
    category = "WeaponPart", partType = "Canon", name = "Choke (Improved)" })
local plainFacts = FirearmSuppressorB42.partFacts(plainChoke)
expect(plainFacts ~= nil and plainFacts.converted == false, "a plain choke reports not converted")
expect(not plainChoke:hasModData(), "reading facts never creates a mod data table")
expect(plainFacts.partType == "Canon" and plainFacts.broken == false, "a plain choke reports its part facts")

local markedChoke = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
    category = "WeaponPart", partType = "Canon", name = "Improvised Suppressor" })
markedChoke:getModData()["ModelusImprovisedSuppressorV1"] = true
local markedFacts = FirearmSuppressorB42.partFacts(markedChoke)
expect(markedFacts ~= nil and markedFacts.converted == true, "a marked choke reports converted")

local plainItem = newItem({ classes = { "InventoryItem" }, fullType = "Base.SodaCan", category = "Food" })
local plainItemFacts = FirearmSuppressorB42.partFacts(plainItem)
expect(plainItemFacts ~= nil and plainItemFacts.partType == nil, "a non weapon part reports no part type")
expect(plainItemFacts.fluidEmpty == nil, "a non fluid container reports no fluid state")
expect(plainItemFacts.currentUses == nil and plainItemFacts.maxUses == nil,
    "a non drainable reports no charges")

local tapeItem = newItem({ classes = { "InventoryItem" }, fullType = "Base.DuctTape", category = "Material",
    drainable = true, uses = 4, maxUses = 4 })
local tapeItemFacts = FirearmSuppressorB42.partFacts(tapeItem)
expect(tapeItemFacts.currentUses == 4 and tapeItemFacts.maxUses == 4, "a drainable reports its charges")

local bottleItem = newItem({ classes = { "InventoryItem" }, fullType = "Base.PopBottle", category = "Food",
    fluidContainer = true, fluidEmpty = true })
local bottleItemFacts = FirearmSuppressorB42.partFacts(bottleItem)
expect(bottleItemFacts.fluidEmpty == true, "an empty soda bottle reports the empty fluid state")

expect(FirearmSuppressorB42.partFacts(nil) == nil, "missing items report no facts")

-- ----------------------------------------------------------- rehydration ----

local rehydrateTarget = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
    partType = "Canon" })
expect(FirearmSuppressorB42.rehydratePart(rehydrateTarget, policy.PISTOL_TYPES), "rehydration succeeds")
expect(#rehydrateTarget.setMountOnCalls == 1, "rehydration sets the mount list once")
local mountedValues = {}
local mountedList = rehydrateTarget.setMountOnCalls[1]
for index = 0, mountedList:size() - 1 do mountedValues[#mountedValues + 1] = mountedList:get(index) end
expect(#mountedValues == 3 and mountedValues[1] == "Base.Pistol" and mountedValues[2] == "Base.Pistol2"
    and mountedValues[3] == "Base.Pistol3", "rehydration requests the three pistol full types in order")
expect(rehydrateTarget.setMaxRangeCalls[1] == 0 and rehydrateTarget.setSpreadModifierCalls[1] == 0,
    "rehydration zeroes the ballistic modifiers")
expect(rehydrateTarget.maxRange == 0 and rehydrateTarget.spreadModifier == 0,
    "rehydration leaves the instance with zeroed modifiers")

local brokenReadBack = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
    partType = "Canon", mountOnOverride = { "Base.Shotgun" } })
expect(not FirearmSuppressorB42.rehydratePart(brokenReadBack, policy.PISTOL_TYPES),
    "rehydration fails when the read back does not match")

local unmarkedPart = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
    partType = "Canon" })
local ordinaryPart = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeFull",
    partType = "Canon" })
local looseMarked = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
    partType = "Canon" })
looseMarked:getModData()["ModelusImprovisedSuppressorV1"] = true
local attachedMarked = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
    partType = "Canon" })
attachedMarked:getModData()["ModelusImprovisedSuppressorV1"] = true
local carriedWeapon = newWeapon({ fullType = "Base.Pistol", parts = { attachedMarked } })
local root = newContainer()
root:AddItem(unmarkedPart)
root:AddItem(ordinaryPart)
root:AddItem(looseMarked)
root:AddItem(carriedWeapon)
player = newCharacter({ root = root })
otherPlayer = newCharacter({ root = newContainer(), classes = { "IsoGameCharacter" }, playerNum = 1 })

local rehydratedCount = FirearmSuppressorB42.rehydrateMarkedParts(player, policy.PISTOL_TYPES)
expect(rehydratedCount == 2, "rehydration covers the loose and the attached marked part")
expect(looseMarked.maxRange == 0 and looseMarked.spreadModifier == 0, "the loose marked part is rehydrated")
expect(attachedMarked.maxRange == 0 and attachedMarked.spreadModifier == 0, "the attached marked part is rehydrated")
expect(unmarkedPart.maxRange == nil and #unmarkedPart.setMountOnCalls == 0,
    "an ordinary choke is never rehydrated")
expect(ordinaryPart.maxRange == nil and #ordinaryPart.setMountOnCalls == 0,
    "an ordinary choke tube full is never rehydrated")

-- -------------------------------------------------------- prefill handler ---

expect(FirearmSuppressorB42.installPrefillRehydration(policy), "prefill rehydration installs")
expect(FirearmSuppressorB42.installPrefillRehydration(policy), "prefill rehydration install is idempotent")
expect(#prefillHandlers == 1, "prefill rehydration registers exactly one handler")
local prefillHandler = prefillHandlers[1]

looseMarked.mountOn = nil
looseMarked.maxRange = nil
looseMarked.spreadModifier = nil
attachedMarked.mountOn = nil
attachedMarked.maxRange = nil
attachedMarked.spreadModifier = nil
prefillHandler(1, {}, {})
expect(looseMarked.maxRange == nil and attachedMarked.maxRange == nil,
    "the prefill handler is a no-op for a foreign player")
prefillHandler(0, {}, {})
expect(looseMarked.maxRange == 0 and attachedMarked.maxRange == 0,
    "the prefill handler rehydrates the local player marked parts")
expect(looseMarked.mountOn ~= nil and looseMarked.mountOn[1] == "Base.Pistol",
    "the prefill handler applies the pistol mount list")

-- ---------------------------------------------------------- shot radii -----

local function pistolFor(soundRadius, soundVolume)
    return newWeapon({ fullType = "Base.Pistol", soundRadius = soundRadius, soundVolume = soundVolume,
        swingSound = "M9Shoot" })
end
local radiusWeapon = pistolFor(100, 30)
local radiusCharacter = newCharacter({ root = root, outside = true })
expect(FirearmSuppressorB42.computeWorldRadius(radiusCharacter, radiusWeapon, 0.30) == 30,
    "the outdoor m9 radius scales to 30")
expect(FirearmSuppressorB42.computeWorldRadius(newCharacter({ root = root, outside = false }), radiusWeapon, 0.30) == 15,
    "the indoor m9 radius scales to 15")
expect(FirearmSuppressorB42.computeWorldRadius(radiusCharacter, pistolFor(70, 50), 0.30) == 21,
    "the outdoor m1911 radius scales to 21")
expect(FirearmSuppressorB42.computeWorldRadius(newCharacter({ root = root, outside = false }), pistolFor(70, 50), 0.30) == 10,
    "the indoor m1911 radius scales to 10")
expect(FirearmSuppressorB42.computeWorldRadius(radiusCharacter, pistolFor(120, 75), 0.30) == 36,
    "the outdoor desert eagle radius scales to 36")
expect(FirearmSuppressorB42.computeWorldRadius(newCharacter({ root = root, outside = false }), pistolFor(120, 75), 0.30) == 18,
    "the indoor desert eagle radius scales to 18")
sandboxMultiplier = 0.5
expect(FirearmSuppressorB42.computeWorldRadius(radiusCharacter, radiusWeapon, 0.30) == 15,
    "the radius scales with the sandbox noise multiplier")
sandboxMultiplier = 1
expect(FirearmSuppressorB42.computeWorldRadius(radiusCharacter, pistolFor(0, 30), 0.30) == 0,
    "a zero vanilla radius stays zero")
expect(FirearmSuppressorB42.computeWorldRadius(radiusCharacter, pistolFor(1, 30), 0.30) == 1,
    "a positive vanilla radius never becomes silence")

-- ------------------------------------------------------------- dispatcher ---

expect(FirearmSuppressorB42.installAttackDispatcher(policy), "the shot dispatcher installs")
expect(FirearmSuppressorB42.installAttackDispatcher(policy), "the dispatcher install is idempotent")
expect(#attackCallbacks == 1, "exactly one attack callback is registered")
local dispatcher = attackCallbacks[1]
expect(dispatcher ~= originalHook, "the stock attack callback is replaced")

local function makeMarkedWeapon(fullType, soundRadius, soundVolume)
    local part = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
        partType = "Canon" })
    part:getModData()["ModelusImprovisedSuppressorV1"] = true
    return newWeapon({ fullType = fullType, soundRadius = soundRadius, soundVolume = soundVolume,
        swingSound = "M9Shoot", parts = { part } })
end

local shotCharacter = newCharacter({ root = root, outside = true })
local shotWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
local checkPart = shotWeapon:getWeaponPart("Canon")
local checkMarker, checkReadable = env.require("modelus-core/Inventory").readItemData(checkPart, policy.MARKER_KEY)
expect(env.instanceof(shotCharacter, "IsoPlayer") and policy.isSupportedPistol(shotWeapon:getFullType())
    and env.instanceof(checkPart, "WeaponPart") and checkPart:getPartType() == "Canon"
    and checkPart:getFullType() == policy.CHOKE_TYPES[1] and checkMarker == true and checkReadable == true,
    "the marked-shot fixture satisfies every identity predicate")
expect(nativeActionModule.canShoot(shotCharacter, shotWeapon), "the marked-shot fixture can shoot")
originalCalls = 0
dispatcher(shotCharacter, 0, shotWeapon)
expect(#shotCharacter.shots == 1,
    "a marked pistol shot plays exactly one report (shots=" .. #shotCharacter.shots
        .. ", original=" .. originalCalls .. ", clear=" .. shotCharacter.cleared
        .. ", attacks=" .. shotCharacter.attacks
        .. ", empty=" .. tostring(shotCharacter.rangedWeaponEmpty) .. ")")
expect(#shotCharacter.gains == 1 and shotCharacter.gains[1].gain == 0.50 and shotCharacter.gains[1].handle == 4242,
    "the marked shot applies exactly one per handle gain of 0.50")
expect(#shotCharacter.worldSounds == 1 and shotCharacter.worldSounds[1].radius == 30
    and shotCharacter.worldSounds[1].volume == 30 and shotCharacter.worldSounds[1].invisible == true,
    "the marked shot emits exactly one scaled world sound")
expect(shotCharacter.attacks == 1, "the marked shot performs exactly one attack")
expect(shotWeapon.soundRadiusWrites == 0 and shotWeapon.maxRangeWrites == 0 and shotWeapon.spreadWrites == 0,
    "the marked shot never mutates a weapon statistic")
expect(originalCalls == 0, "the marked shot does not delegate to the stock callback")
expect(shotWeapon.soundRadiusReads == 1, "the marked dispatcher reads the vanilla radius exactly once")

originalCalls = 0
local unmarkedCharacter = newCharacter({ root = root, outside = true })
local unmarkedWeapon = newWeapon({ fullType = "Base.Pistol", soundRadius = 100, soundVolume = 30,
    swingSound = "M9Shoot" })
local unmatchedResult = dispatcher(unmarkedCharacter, 0.25, unmarkedWeapon)
expect(originalCalls == 1 and unmatchedResult == originalReturn
    and originalArguments[1] == unmarkedCharacter and originalArguments[2] == 0.25
    and originalArguments[3] == unmarkedWeapon and unmarkedCharacter.cleared == 0
    and #unmarkedCharacter.shots == 0 and #unmarkedCharacter.worldSounds == 0,
    "an unmarked pistol delegates once with intact arguments, return value and no Modelus activity")

originalCalls = 0
local shotgunCharacter = newCharacter({ root = root, outside = true })
local shotgunWeapon = makeMarkedWeapon("Base.Shotgun", 100, 30)
dispatcher(shotgunCharacter, 0, shotgunWeapon)
expect(originalCalls == 1 and #shotgunCharacter.shots == 0,
    "a marked canon on a shotgun delegates to the stock callback")

originalCalls = 0
local automaticCharacter = newCharacter({ root = root, outside = true })
local automaticWeapon = makeMarkedWeapon("Base.AssaultRifle", 100, 30)
dispatcher(automaticCharacter, 0, automaticWeapon)
expect(originalCalls == 1 and #automaticCharacter.shots == 0,
    "a marked canon on an automatic weapon delegates to the stock callback")

originalCalls = 0
local shovingCharacter = newCharacter({ root = root, outside = true, shove = true })
local shovingWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
originalCalls = 0
dispatcher(shovingCharacter, 0, shovingWeapon)
expect(originalCalls == 0 and #shovingCharacter.shots == 0 and #shovingCharacter.worldSounds == 0
    and shovingCharacter.cleared == 2 and shovingCharacter.attacks == 1,
    "a marked pistol shove follows the native alternate path and clears the queue twice")

local vehicleShoveCharacter = newCharacter({ root = root, vehicle = {}, shove = true })
dispatcher(vehicleShoveCharacter, 0.6, makeMarkedWeapon("Base.Pistol", 100, 30))
expect(vehicleShoveCharacter.cleared == 2 and vehicleShoveCharacter.attacks == 1
    and #vehicleShoveCharacter.shots == 0,
    "a marked shove in a vehicle still follows the native shove exception")

originalCalls = 0
canShootResult = false
local emptyCharacter = newCharacter({ root = root, outside = true })
local emptyWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
dispatcher(emptyCharacter, 0, emptyWeapon)
expect(originalCalls == 0 and #emptyCharacter.shots == 0 and #emptyCharacter.worldSounds == 0
    and emptyCharacter.attacks == 1 and emptyCharacter.rangedWeaponEmpty == true,
    "a marked empty shot follows the native DoAttack then empty-flag branch")
canShootResult = true

originalCalls = 0
local npcCharacter = newCharacter({ root = root, outside = true, classes = { "IsoGameCharacter" } })
local npcWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
dispatcher(npcCharacter, 0, npcWeapon)
expect(originalCalls == 1 and #npcCharacter.shots == 0,
    "a non player character delegates to the stock callback")

local deniedCharacter = newCharacter({ root = root, attackStarted = true })
dispatcher(deniedCharacter, 0, makeMarkedWeapon("Base.Pistol", 100, 30))
expect(deniedCharacter.cleared == 1 and deniedCharacter.attacks == 0 and #deniedCharacter.shots == 0,
    "a marked already-started attack exits after the native first queue clear")
local unauthorizedCharacter = newCharacter({ root = root, authorizeMelee = false })
dispatcher(unauthorizedCharacter, 0, makeMarkedWeapon("Base.Pistol", 100, 30))
expect(unauthorizedCharacter.cleared == 1 and unauthorizedCharacter.attacks == 0
    and #unauthorizedCharacter.shots == 0,
    "a marked unauthorized player attack exits at the native authorization guard")

local meleeCharacter = newCharacter({ root = root })
local meleeWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
meleeWeapon.ranged = false
dispatcher(meleeCharacter, 0.4, meleeWeapon)
expect(meleeCharacter.cleared == 2 and meleeCharacter.attacks == 1 and #meleeCharacter.shots == 0,
    "marked non-ranged melee preserves the second queue clear and charge delta")
local vehicleMeleeCharacter = newCharacter({ root = root, vehicle = {} })
local vehicleMeleeWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
vehicleMeleeWeapon.ranged = false
dispatcher(vehicleMeleeCharacter, nil, vehicleMeleeWeapon)
expect(vehicleMeleeCharacter.cleared == 1 and vehicleMeleeCharacter.attacks == 0,
    "marked melee in a vehicle keeps the native no-attack branch")

for _, spec in ipairs({
    { "Base.Pistol", 100, "M9Shoot" },
    { "Base.Pistol2", 70, "M1911Shoot" },
    { "Base.Pistol3", 120, "DesertEagleShoot" },
}) do
    local typeName, rawRadius, sound = spec[1], spec[2], spec[3]
    local character = newCharacter({ root = root })
    local weapon = makeMarkedWeapon(typeName, rawRadius, 30)
    weapon.swingSound = sound
    dispatcher(character, 0, weapon)
    expect(#character.shots == 1 and character.shots[1] == sound
        and #character.worldSounds == 1
        and character.worldSounds[1].radius == math.floor(rawRadius * 0.30),
        "each supported pistol keeps its native one-shot sound and scaled world radius: " .. typeName)
end

for _, shotOptions in ipairs({ { shotHandle = 0 }, { nilShotHandle = true } }) do
    shotOptions.root = root
    local character = newCharacter(shotOptions)
    dispatcher(character, 0, makeMarkedWeapon("Base.Pistol", 100, 30))
    expect(character.playedSoundCalls == 1 and #character.gains == 0 and #character.worldSounds == 1,
        "a missing or zero shot handle skips gain without interrupting the shot")
end

env.scriptSounds["M9ShootFullAuto"] = {}
local autoLoopCharacter = newCharacter({ root = root })
local autoLoopWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
autoLoopWeapon.fireMode = "Auto"
dispatcher(autoLoopCharacter, 0, autoLoopWeapon)
expect(autoLoopCharacter.loopStarted == "M9ShootFullAuto" and #autoLoopCharacter.shots == 0
    and #autoLoopCharacter.gains == 0 and autoLoopCharacter.worldSounds[1].radius == 100,
    "forced marked Auto with a loop preserves the native loop and unscaled radius")
local playingLoopCharacter = newCharacter({ root = root, loopAlreadyPlaying = true })
local playingLoopWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
playingLoopWeapon.fireMode = "Auto"
dispatcher(playingLoopCharacter, 0, playingLoopWeapon)
expect(playingLoopCharacter.loopStarted == nil and #playingLoopCharacter.shots == 0,
    "the native already-playing automatic loop is not restarted")
env.scriptSounds["M9ShootFullAuto"] = nil
local autoFallbackCharacter = newCharacter({ root = root })
local autoFallbackWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
autoFallbackWeapon.fireMode = "Auto"
dispatcher(autoFallbackCharacter, 0, autoFallbackWeapon)
expect(#autoFallbackCharacter.shots == 1 and #autoFallbackCharacter.gains == 0
    and autoFallbackCharacter.worldSounds[1].radius == 100,
    "forced marked Auto without a loop keeps the native one-shot fallback and raw radius")

local warningStart = #diagnosticLines + 1
local noisyFailure = string.rep("x", 1400) .. "\nsecond line"
local gainFailureCharacter = newCharacter({ root = root, failSetVolume = noisyFailure })
local gainFailureOk = pcall(dispatcher, gainFailureCharacter, 0, makeMarkedWeapon("Base.Pistol", 100, 30))
expect(gainFailureOk and gainFailureCharacter.playedSoundCalls == 1
    and #gainFailureCharacter.worldSounds == 1 and gainFailureCharacter.attacks == 1,
    "a gain exception does not replay or interrupt the native shot progression")
local gainWarning, gainWarningIndex = loggedLine(diagnosticLines, "operation=audio.set_gain", warningStart)
expect(gainWarning ~= nil and gainWarning:find("[Modelus][Suppressor] [WARN]", 1, true)
    and gainWarning:find("build=42.22.2 phase=shot", 1, true)
    and gainWarning:find("result=exception", 1, true),
    "gain errors use the normal warning sink with build, phase, operation and result")
expect(#gainWarning <= 1024 and not gainWarning:find("[\r\n]"),
    "shot diagnostics remain one line and at most 1024 bytes")
expect(gainWarning:find(string.rep("x", 20), 1, true) ~= nil
    and not gainWarning:find("stock restored", 1, true)
    and not gainWarning:find("callback count", 1, true),
    "bounded shot diagnostics retain useful error detail without claiming registry success")
local nextGainFailure = newCharacter({ root = root, failSetVolume = "another failure" })
dispatcher(nextGainFailure, 0, makeMarkedWeapon("Base.Pistol", 100, 30))
local repeatedWarning, repeatedWarningIndex = loggedLine(diagnosticLines, "operation=audio.set_gain",
    gainWarningIndex + 1)
expect(repeatedWarning == nil and nextGainFailure.attacks == 1,
    "shot warnings are rate-limited per operation without changing progression")

local originalInstanceof = env.instanceof
local badPlayer = newCharacter({ root = root })
local unprintable = setmetatable({}, { __tostring = function() error("tostring must not escape") end })
env.instanceof = function(value, className)
    if value == badPlayer then error(unprintable, 0) end
    return originalInstanceof(value, className)
end
local playerErrorStart = #diagnosticLines + 1
originalCalls = 0
dispatcher(badPlayer, 0, makeMarkedWeapon("Base.Pistol", 100, 30))
env.instanceof = originalInstanceof
local playerWarning = loggedLine(diagnosticLines, "operation=classify.player", playerErrorStart)
expect(playerWarning ~= nil and playerWarning:find("result=exception", 1, true)
    and playerWarning:find("error=<unprintable>", 1, true) and originalCalls == 1,
    "an unprintable classification exception is reported and delegates to stock")

local unreadableWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
unreadableWeapon.parts[1].hasModData = function() error("marker read failed") end
local markerErrorStart = #diagnosticLines + 1
originalCalls = 0
dispatcher(newCharacter({ root = root }), 0, unreadableWeapon)
local markerWarning = loggedLine(diagnosticLines, "operation=classify.marker", markerErrorStart)
expect(markerWarning ~= nil and markerWarning:find("result=unreadable", 1, true)
    and markerWarning:find("error=n/a", 1, true) and originalCalls == 1,
    "an unreadable marker is reported without inventing a hidden error and delegates to stock")

local sinkCharacter = newCharacter({ root = root })
local sinkWeapon = makeMarkedWeapon("Base.Pistol", 100, 30)
sinkWeapon.getFullType = function() error("type read failed") end
local oldSink = env.print
env.print = function() error("diagnostic sink failure") end
originalCalls = 0
local sinkOk = pcall(dispatcher, sinkCharacter, 0, sinkWeapon)
env.print = oldSink
expect(sinkOk and originalCalls == 1 and #sinkCharacter.worldSounds == 0,
    "a throwing diagnostics sink cannot alter fallback control flow")

-- ------------------------------------------------------------- conversion ---

local SuppressorAction = env.require("improvised-suppressor/ImprovisedSuppressorAction")

local function conversionKit()
    local container = newContainer()
    local choke = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
        category = "WeaponPart", partType = "Canon", name = "Choke (Improved)" })
    local bottle = newItem({ classes = { "InventoryItem" }, fullType = "Base.PopBottle", category = "Food",
        fluidContainer = true, fluidEmpty = true, name = "Empty Soda Bottle" })
    local tape = newItem({ classes = { "InventoryItem" }, fullType = "Base.DuctTape", category = "Material",
        drainable = true, uses = 4, maxUses = 4, name = "Duct Tape" })
    container:AddItem(choke)
    container:AddItem(bottle)
    container:AddItem(tape)
    local actor = newCharacter({ root = container })
    player = actor
    return container, choke, bottle, tape, actor
end

local container, choke, bottle, tape, actor = conversionKit()
local action = SuppressorAction:new(actor, { choke = choke, bottle = bottle, tape = tape })
expect(action.maxTime == 50, "the conversion action lasts 50 ticks")
actor.instant = true
expect(SuppressorAction:new(actor, { choke = choke, bottle = bottle, tape = tape }).maxTime == 1,
    "an instant character shortens the conversion action")
actor.instant = false
expect(action:isValid(), "a fresh conversion action is valid")
local chokeId = choke:getID()
expect(action:complete(), "the conversion completes")
expect(choke:getID() == chokeId, "the converted choke keeps its identity")
expect(not container:contains(bottle), "the conversion consumes exactly one bottle")
expect(tape.uses == 3 and tape.useCount == 1, "the conversion consumes exactly one tape charge")
expect(container:contains(tape), "the tape roll stays in the inventory before its last charge")
expect(choke:getModData()["ModelusImprovisedSuppressorV1"] == true, "the converted choke carries the marker")
expect(choke:getName() == "Improvised Suppressor" and choke:isCustomName(),
    "the converted choke is renamed with the custom name flag")
expect(choke.maxRange == 0 and choke.spreadModifier == 0 and choke.mountOn[1] == "Base.Pistol",
    "the converted choke is rehydrated for pistols")
expect(not policy.isEligibleChoke(FirearmSuppressorB42.partFacts(choke)),
    "a converted choke is no longer eligible for conversion")

local lastContainer, lastChoke, lastBottle, lastTape, lastActor = conversionKit()
lastTape.uses = 1
local lastAction = SuppressorAction:new(lastActor, { choke = lastChoke, bottle = lastBottle, tape = lastTape })
expect(lastAction:complete(), "the conversion completes on the final tape charge")
expect(not lastContainer:contains(lastTape), "the tape roll disappears on its last charge")
expect(not lastContainer:contains(lastBottle), "the final charge still consumes the bottle")

local staleContainer, staleChoke, staleBottle, staleTape, staleActor = conversionKit()
staleContainer:Remove(staleBottle)
local staleAction = SuppressorAction:new(staleActor, { choke = staleChoke, bottle = staleBottle, tape = staleTape })
expect(not staleAction:isValid(), "a stale action is invalid")
expect(not staleAction:complete(), "a stale action does not complete")
expect(staleChoke:getModData()["ModelusImprovisedSuppressorV1"] == nil
    and staleChoke:getName() == "Choke (Improved)" and staleTape.uses == 4,
    "a stale action changes nothing")

local failContainer, failChoke, failBottle, failTape, failActor = conversionKit()
failChoke.failSetName = true
local failAction = SuppressorAction:new(failActor, { choke = failChoke, bottle = failBottle, tape = failTape })
expect(not failAction:complete(), "an injected failure aborts the conversion")
expect(failContainer:contains(failBottle), "the failed conversion restores the bottle")
expect(failTape.uses == 4, "the failed conversion restores the tape charge")
expect(failChoke:getModData()["ModelusImprovisedSuppressorV1"] == nil,
    "the failed conversion clears the marker")
expect(failChoke:getName() == "Choke (Improved)", "the failed conversion restores the original name")
expect(not failChoke:hasModData(), "the failed conversion leaves no mod data behind")

local mountFailContainer, mountFailChoke, mountFailBottle, mountFailTape, mountFailActor = conversionKit()
mountFailChoke.mountOnOverride = { "Base.Shotgun" }
local mountFailAction = SuppressorAction:new(mountFailActor,
    { choke = mountFailChoke, bottle = mountFailBottle, tape = mountFailTape })
expect(not mountFailAction:complete(), "a failed rehydration aborts the conversion")
expect(mountFailContainer:contains(mountFailBottle) and mountFailTape.uses == 4,
    "a failed rehydration restores the materials")
expect(mountFailChoke:getName() == "Choke (Improved)"
    and mountFailChoke:getModData()["ModelusImprovisedSuppressorV1"] == nil,
    "a failed rehydration restores the name and clears the marker")
expect(not mountFailChoke:hasModData(), "a failed rehydration leaves no mod data behind")

-- ---------------------------------------------- exact metadata preservation ---

local metaContainer, metaChoke, metaBottle, metaTape, metaActor = conversionKit()
metaChoke.modData = { ModelusOtherMetadata = "keep me" }
metaChoke.mountOnOverride = { "Base.Shotgun" }
local metaAction = SuppressorAction:new(metaActor,
    { choke = metaChoke, bottle = metaBottle, tape = metaTape })
expect(not metaAction:complete(), "a failed conversion aborts before it can finish")
expect(metaChoke.modData.ModelusOtherMetadata == "keep me",
    "a failed conversion preserves unrelated mod data")
expect(metaChoke.modData["ModelusImprovisedSuppressorV1"] == nil,
    "a failed conversion clears the marker it wrote")
expect(metaChoke.modData["customName"] == nil,
    "a failed conversion leaves no custom name key it did not have before")
expect(next(metaChoke.modData) ~= nil and metaChoke:hasModData(),
    "a failed conversion keeps the mod data table it found")
expect(metaChoke:getName() == "Choke (Improved)" and not metaChoke:isCustomName(),
    "a failed conversion restores the original name and custom name flag")

local namedContainer, namedChoke, namedBottle, namedTape, namedActor = conversionKit()
namedChoke.customName = true
namedChoke.modData = { ModelusOtherMetadata = "keep me", customName = "Choke (Improved)" }
namedChoke.mountOnOverride = { "Base.Shotgun" }
local namedAction = SuppressorAction:new(namedActor,
    { choke = namedChoke, bottle = namedBottle, tape = namedTape })
expect(not namedAction:complete(), "a failed conversion of a renamed choke aborts")
expect(namedChoke.modData.ModelusOtherMetadata == "keep me",
    "a failed conversion of a renamed choke preserves unrelated mod data")
expect(namedChoke.modData.customName == "Choke (Improved)",
    "a failed conversion of a renamed choke restores the exact custom name key")
expect(namedChoke.modData["ModelusImprovisedSuppressorV1"] == nil,
    "a failed conversion of a renamed choke clears the marker it wrote")
expect(namedChoke:getName() == "Choke (Improved)" and namedChoke:isCustomName(),
    "a failed conversion of a renamed choke restores the original name and flag")

-- -------------------------------------------------------------- menu flow ---

local feature = env.require("improvised-suppressor/ImprovisedSuppressor")
expect(feature ~= nil, "the feature module loads")
expect(#menuHandlers == 1, "the feature registers exactly one context menu handler")
expect(#attackCallbacks == 1, "the feature install keeps a single attack callback")
expect(#prefillHandlers == 1, "the feature install keeps a single prefill handler")

local menuContext = { options = {} }
function menuContext:addOption(name, target, onSelect, param1)
    local option = { name = name, target = target, onSelect = onSelect, param1 = param1 }
    self.options[#self.options + 1] = option
    return option
end

local menuContainer, menuChoke, menuBottle, menuTape, menuActor = conversionKit()
player = menuActor
local menuHandler = menuHandlers[1]
menuHandler(0, menuContext, { menuChoke })
expect(#menuContext.options == 1, "the option is offered for an eligible loose choke")
expect(menuContext.options[1].name == "ContextMenu_ModelusMakeImprovisedSuppressor",
    "the option uses the modelus translation key")
local staleMenuSelection = menuContext.options[1].onSelect

local queuedBefore = #queuedActions
menuContext.options[1].onSelect(menuContext.options[1].target, menuContext.options[1].param1)
expect(#queuedActions == queuedBefore + 1, "selecting the option queues exactly one action")
local queued = queuedActions[#queuedActions]
expect(queued.choke == menuChoke and queued.bottle == menuBottle and queued.tape == menuTape,
    "the queued action carries the exact three references")

menuContext.options = {}
menuHandler(0, menuContext, { menuChoke })
expect(#menuContext.options == 1, "the option is still offered for the same eligible choke")

menuContext.options = {}
menuHandler(0, menuContext, { menuBottle })
expect(#menuContext.options == 1 and menuContext.options[1].onSelect ~= nil,
    "the option is offered for an empty bottle")

menuContext.options = {}
local markedForMenu = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
    category = "WeaponPart", partType = "Canon", name = "Improvised Suppressor" })
markedForMenu:getModData()["ModelusImprovisedSuppressorV1"] = true
menuContainer:AddItem(markedForMenu)
menuHandler(0, menuContext, { markedForMenu })
expect(#menuContext.options == 0, "the option is not offered for an already converted choke")
expect(not feature.validateInputs(menuActor, { choke = markedForMenu, bottle = menuBottle, tape = menuTape }),
    "an already converted choke is rejected when forced")

menuContext.options = {}
local brokenForMenu = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
    category = "WeaponPart", partType = "Canon", broken = true })
menuContainer:AddItem(brokenForMenu)
menuHandler(0, menuContext, { brokenForMenu })
expect(#menuContext.options == 0, "the option is not offered for a broken choke")

menuContext.options = {}
local fullForMenu = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeFull",
    category = "WeaponPart", partType = "Canon" })
menuContainer:AddItem(fullForMenu)
menuHandler(0, menuContext, { fullForMenu })
expect(#menuContext.options == 1 and menuContext.options[1].onSelect ~= nil,
    "the option is offered for a choke tube full")

menuContext.options = {}
local bag = newItem({ classes = { "InventoryItem", "InventoryContainer" }, fullType = "Base.DuffelBag" })
local bagContainer = newContainer()
menuContainer:AddItem(bag)
local bagChoke = newItem({ classes = { "InventoryItem", "WeaponPart" }, fullType = "Base.ChokeTubeImproved",
    category = "WeaponPart", partType = "Canon" })
bagContainer:AddItem(bagChoke)
menuHandler(0, menuContext, { bagChoke })
expect(#menuContext.options == 0, "the option is not offered for a choke inside a bag")

menuContext.options = {}
local fullBottle = newItem({ classes = { "InventoryItem" }, fullType = "Base.PopBottle", category = "Food",
    fluidContainer = true, fluidEmpty = false })
menuContainer:AddItem(fullBottle)
menuHandler(0, menuContext, { menuChoke })
expect(#menuContext.options == 1, "a full bottle does not block the option when an empty bottle exists")

menuContext.options = {}
local exhaustedTape = newItem({ classes = { "InventoryItem" }, fullType = "Base.DuctTape", category = "Material",
    drainable = true, uses = 0, maxUses = 4 })
menuContainer:AddItem(exhaustedTape)
menuContainer:Remove(menuTape)
menuHandler(0, menuContext, { menuChoke })
expect(#menuContext.options == 1 and menuContext.options[1].notAvailable == true
    and menuContext.options[1].onSelect == nil
    and menuContext.options[1].toolTip.description == "ContextMenu_ModelusSuppressorNeedsTape",
    "the option explains when tape is exhausted")

do
    local root, part, spare, roll, character = conversionKit()
    local bag = newItem({ classes = { "InventoryItem", "InventoryContainer" }, fullType = "Base.Bag" })
    local inner = newContainer()
    function bag:getInventory() return inner end
    function inner:getContainingItem() return bag end
    function character:isEquipped(item) return item == bag end
    root:AddItem(bag)
    local selected = newItem({ fullType = "Base.PopBottle", fluidContainer = true, fluidEmpty = true })
    inner:AddItem(selected)
    root:Remove(roll)
    inner:AddItem(roll)
    part.fullType = "Base.ChokeTubeFull"
    player = character
    local Inventory = env.require("modelus-core/Inventory")
    local ordered, origins = Inventory.carriedItemOrigins(character)
    expect(origins[spare].depth == 0 and origins[selected].depth == 1 and origins[roll].depth == 1,
        "carried materials retain original depth")
    expect(ordered[1].item == part and not Inventory.containsDirect(root, selected),
        "root order wins and nested item is not direct")
    menuContext.options = {}
    menuHandler(0, menuContext, { selected })
    expect(#menuContext.options == 1 and menuContext.options[1].onSelect ~= nil,
        "selected nested bottle enables the shared option")
    local option = menuContext.options[1]
    option.onSelect(option.target, option.param1)
    local chosen = queuedActions[#queuedActions]
    expect(chosen.bottle == selected and chosen.tape == roll and chosen.choke == part,
        "bottle entry preserves the selected instance despite a root spare")
    expect(chosen:complete(), "full choke converts using equipped bag materials")
    expect(not inner:contains(selected) and root:contains(spare) and roll.uses == 3 and roll.useCount == 1,
        "conversion consumes the chosen bottle and one tape use")
    expect(part.maxRange == 0 and part.spreadModifier == 0 and #part.mountOn == 3,
        "full choke has the usual mounts and zero modifiers")
    expect(not chosen:complete() and roll.useCount == 1, "repeated completion consumes nothing")
end

do
    local root, part, bottle, roll, character = conversionKit()
    local bag = newItem({ classes = { "InventoryItem", "InventoryContainer" }, fullType = "Base.Bag" })
    local inner = newContainer()
    function bag:getInventory() return inner end
    function inner:getContainingItem() return bag end
    function character:isEquipped(item) return item == bag end
    root:AddItem(bag)
    root:Remove(bottle); inner:AddItem(bottle)
    root:Remove(roll); inner:AddItem(roll)
    roll.uses = 1
    part.failSetName = true
    player = character
    local attempt = SuppressorAction:new(character, { choke = part, bottle = bottle, tape = roll })
    expect(not attempt:complete(), "late failure aborts nested conversion")
    expect(inner:contains(bottle) and inner:contains(roll) and roll.uses == 1,
        "rollback restores both exact materials and the last tape use in their origin")
    expect(not root:contains(bottle) and not root:contains(roll), "rollback does not move materials to root")
end

do
    local root, part, bottle, roll, character = conversionKit()
    player = character
    root:Remove(bottle); root:Remove(roll)
    menuContext.options = {}
    menuHandler(0, menuContext, { part })
    local disabled = menuContext.options[1]
    expect(#menuContext.options == 1 and disabled.notAvailable and disabled.onSelect == nil,
        "missing materials leave a disabled option")
    expect(disabled.toolTip.description == "ContextMenu_ModelusSuppressorNeedsEmptyBottle<LINE>ContextMenu_ModelusSuppressorNeedsTape",
        "missing bottle and tape reasons appear in order")
    menuContext.options = {}
    menuHandler(0, menuContext, { bottle })
    expect(menuContext.options[1].toolTip.description ==
        "ContextMenu_ModelusSuppressorMoveSelectedBottle<LINE>ContextMenu_ModelusSuppressorNeedsTape",
        "outside selected bottle is not replaced and its scope reason precedes tape")
end

do
    local root, part, bottle, roll, character = conversionKit()
    player = character
    local calls = 0
    function root:Remove(item) calls = calls + 1 end
    local attempt = SuppressorAction:new(character, { choke = part, bottle = bottle, tape = roll })
    expect(not attempt:complete() and calls == 1, "a no-op removal fails after one attempt")
    expect(root:contains(bottle) and roll.useCount == 0 and roll.uses == 4,
        "a no-op removal leaves bottle and tape untouched")
end

-- ------------------------------------------------- fail closed installation ---

(function()
    local root, part, bottle, roll, character = conversionKit()
    root:Remove(part)
    root:Remove(bottle)
    root:Remove(roll)
    player = character
    menuContext.options = {}
    menuHandler(0, menuContext, { bottle })
    local option = menuContext.options[1]
    expect(option and option.notAvailable and option.onSelect == nil,
        "out-of-scope bottle with missing choke and tape is disabled")
    expect(option.toolTip.description == "ContextMenu_ModelusSuppressorNeedsChoke<LINE>"
        .. "ContextMenu_ModelusSuppressorMoveSelectedBottle<LINE>ContextMenu_ModelusSuppressorNeedsTape",
        "all three reasons retain choke, bottle scope, tape ordering")
end)();

(function()
    local root, part, bottle, roll, character = conversionKit()
    local bag = newItem({ classes = { "InventoryItem", "InventoryContainer" }, fullType = "Base.Bag" })
    local inner = newContainer()
    function bag:getInventory() return inner end
    function inner:getContainingItem() return bag end
    function character:isEquipped(item) return item == bag end
    root:AddItem(bag)
    root:Remove(part)
    inner:AddItem(part)
    player = character
    local action = SuppressorAction:new(character, { choke = part, bottle = bottle, tape = roll })
    expect(not action:isValid() and not action:complete(), "nested choke is rejected by the action")
    expect(root:contains(bottle) and bottle.container == root and root:contains(roll)
        and roll.container == root and roll.uses == 4 and roll.useCount == 0,
        "rejected nested choke leaves bottle and tape untouched")
    expect(inner:contains(part) and part:getName() == "Choke (Improved)",
        "rejected nested choke is unchanged")
end)();

(function()
    local root, part, bottle, roll, character = conversionKit()
    local function bag(parent)
        local item = newItem({ classes = { "InventoryItem", "InventoryContainer" }, fullType = "Base.Bag" })
        local inner = newContainer()
        function item:getInventory() return inner end
        function inner:getContainingItem() return item end
        parent:AddItem(item)
        return item, inner
    end
    local first, firstInner = bag(root)
    local second, secondInner = bag(root)
    local _, deep = bag(firstInner)
    local shallowA, shallowB, deepItem = newItem({ fullType = "Base.A" }),
        newItem({ fullType = "Base.B" }), newItem({ fullType = "Base.C" })
    firstInner:AddItem(shallowA)
    secondInner:AddItem(shallowB)
    deep:AddItem(deepItem)
    function character:isEquipped(item) return item == first or item == second end
    player = character
    local Inventory = env.require("modelus-core/Inventory")
    local ordered, origins = Inventory.carriedItemOrigins(character)
    local positions = {}
    for i, record in ipairs(ordered) do positions[record.item] = i end
    expect(positions[bottle] < positions[shallowA] and positions[shallowA] < positions[shallowB]
        and positions[shallowB] < positions[deepItem], "root precedes stable breadth-first equipped bag order")
    expect(origins[deepItem].depth == 2 and origins[shallowB].depth == 1
        and not Inventory.containsDirect(root, deepItem), "nested depth and direct-root contract remain distinct")
    root:Remove(bottle); firstInner:AddItem(bottle)
    root:Remove(roll); secondInner:AddItem(roll)
    roll.uses = 1
    part.failSetName = true
    local action = SuppressorAction:new(character, { choke = part, bottle = bottle, tape = roll })
    expect(not action:complete(), "late failure with separate origins aborts")
    expect(firstInner:contains(bottle) and secondInner:contains(roll) and roll.uses == 1,
        "rollback restores each exact item to its separate origin")
    expect(not root:contains(bottle) and not root:contains(roll), "rollback never adds nested items to root")
end)()

do
    local root, part, bottle, roll, character = conversionKit()
    local originalRemove = root.Remove
    function root:Remove(item)
        originalRemove(self, item)
        error("injected removal exception")
    end
    player = character
    local start = #diagnosticLines + 1
    local attempt = SuppressorAction:new(character, { choke = part, bottle = bottle, tape = roll })
    expect(not attempt:complete(), "detaching Remove exception aborts")
    expect(root:contains(bottle) and bottle.container == root, "throwing removal restores the exact bottle")
    expect(root:contains(roll) and roll.useCount == 0 and roll.uses == 4, "untouched tape is unchanged")
    expect(not loggedLine(diagnosticLines, "conversion complete", start), "failed removal emits no success")
end

do
    local root, part, bottle, roll, character = conversionKit()
    player = character
    function roll:Use()
        self.useCount = self.useCount + 1
        self.uses = self.uses - 1
        error("injected use exception")
    end
    local attempt = SuppressorAction:new(character, { choke = part, bottle = bottle, tape = roll })
    expect(not attempt:complete(), "throwing Use aborts")
    expect(root:contains(bottle) and root:contains(roll) and roll.uses == 4 and roll.useCount == 1,
        "throwing Use restores both exact inputs and charge")
end

do
    local root, part, bottle, roll, character = conversionKit()
    player = character
    function root:AddItem() error("injected restore failure") end
    function roll:Use() self.uses = self.uses - 1; error("use failure") end
    local start = #diagnosticLines + 1
    local attempt = SuppressorAction:new(character, { choke = part, bottle = bottle, tape = roll })
    expect(not attempt:complete(), "restoration failure aborts")
    expect(not root:contains(bottle) and root:contains(roll) and roll.uses == 4,
        "failure to restore bottle does not skip restoration of tape")
    expect(loggedLine(diagnosticLines, "conversion rollback failed", start) ~= nil,
        "restoration failure is reported")
    expect(not loggedLine(diagnosticLines, "conversion complete", start), "rollback failure is not logged as success")
end

do
    local root, part, bottle, roll, character = conversionKit()
    player = character
    menuContext.options = {}
    menuHandler(0, menuContext, { part })
    local option = menuContext.options[1]
    local before = #queuedActions
    feature.installed = false
    option.onSelect(option.target, option.param1)
    feature.installed = true
    expect(#queuedActions == before, "stale callback cannot queue after feature deactivation")
    local active = FirearmSuppressorB42.isMenuHandlerActive
    FirearmSuppressorB42.isMenuHandlerActive = function() return false end
    option.onSelect(option.target, option.param1)
    FirearmSuppressorB42.isMenuHandlerActive = active
    expect(#queuedActions == before, "stale callback cannot queue with inactive handler")
end

-- A sandbox whose Hook.Attack registry is seeded with the stock callback exactly like the
-- shipped engine does when the vanilla reload action registers itself at load time.
local function newFailureEnv(options)
    options = options or {}
    local tracker = {
        hook = {}, prefill = {}, menu = {}, operations = {}, logs = {},
        hookRemovePolicy = options.hookRemovePolicy or function() return "ok" end,
        hookAddPolicy = options.hookAddPolicy or function() return "ok" end,
        prefillAddPolicy = options.prefillAddPolicy or function() return "ok" end,
        prefillRemovePolicy = options.prefillRemovePolicy or function() return "ok" end,
        menuAddPolicy = options.menuAddPolicy or function() return "ok" end,
        menuRemovePolicy = options.menuRemovePolicy or function() return "ok" end,
        seedStockHook = options.seedStockHook ~= false,
    }
    local stockHook = function(...)
        tracker.stockCalls = (tracker.stockCalls or 0) + 1
        tracker.stockArguments = { ... }
        return "fixture-stock-return"
    end
    tracker.stockHook = stockHook
    if tracker.seedStockHook then tracker.hook[1] = stockHook end
    local actionModule = { attackHook = stockHook }
    if options.missingCanShoot ~= true then
        actionModule.canShoot = function() return true end
    end
    tracker.actionModule = actionModule
    local env = {}
    setmetatable(env, { __index = _G })
    env.instanceof = function(value, className)
        if type(value) ~= "table" or type(value.classes) ~= "table" then return false end
        for _, name in ipairs(value.classes) do
            if name == className then return true end
        end
        return false
    end
    env.getCore = function()
        return { getGameAndBuildVersion = function() return options.buildVersion or "42.22.2" end }
    end
    env.isClient = function() return options.isClient == true end
    env.isServer = function() return options.isServer == true end
    env.getSpecificPlayer = function() return nil end
    env.getDebug = function() return false end
    env.print = function(line) tracker.logs[#tracker.logs + 1] = line end
    env.getText = function(key) return key end
    env.ArrayList = { new = function() return newList() end }
    env.getSandboxOptions = function()
        return { getOptionByName = function() return { getValue = function() return 1 end } end }
    end
    env.getScriptManager = function()
        return { getGameSound = function() return nil end }
    end
    env.Hook = {
        Attack = {
            Add = function(callback)
                local label = callback == stockHook and "attack.add_stock" or "attack.add_dispatcher"
                tracker.operations[#tracker.operations + 1] = label
                local outcome = tracker.hookAddPolicy(callback)
                if outcome == "raise" or outcome == "raise_before" then
                    error("injected " .. label .. " failure")
                end
                if outcome == "silent" then return end
                tracker.hook[#tracker.hook + 1] = callback
                if outcome == "raise_after" then error("injected " .. label .. " after mutation") end
                return
            end,
            Remove = function(callback)
                local label = callback == stockHook and "attack.remove_stock" or "attack.remove_dispatcher"
                tracker.operations[#tracker.operations + 1] = label
                local outcome = tracker.hookRemovePolicy(callback)
                if outcome == "raise" or outcome == "raise_before" then
                    error("injected " .. label .. " failure")
                end
                if outcome == "silent" then return end
                for index, value in ipairs(tracker.hook) do
                    if value == callback then
                        table.remove(tracker.hook, index)
                        if outcome == "raise_after" then
                            error("injected " .. label .. " after mutation")
                        end
                        return
                    end
                end
                if outcome == "raise_after" then error("injected " .. label .. " after mutation") end
                return
            end,
        },
    }
    if options.falseHookLookup then
        env.Hook = setmetatable({}, { __index = function() error(false, 0) end })
    end
    local function newEvent(eventName, list, addPolicy, removePolicy)
        return {
            Add = function(callback)
                local label = eventName .. ".add"
                tracker.operations[#tracker.operations + 1] = label
                local outcome = addPolicy and addPolicy(callback) or "ok"
                if outcome == "raise" or outcome == "raise_before" then
                    error("injected " .. label .. " failure")
                end
                list[#list + 1] = callback
                if outcome == "raise_after" then error("injected " .. label .. " after mutation") end
                return true
            end,
            Remove = function(callback)
                local label = eventName .. ".remove"
                tracker.operations[#tracker.operations + 1] = label
                local outcome = removePolicy and removePolicy(callback) or "ok"
                if outcome == "raise" or outcome == "raise_before" then
                    error("injected " .. label .. " failure")
                end
                for index, value in ipairs(list) do
                    if value == callback then
                        table.remove(list, index)
                        if outcome == "raise_after" then error("injected " .. label .. " after mutation") end
                        return true
                    end
                end
                if outcome == "raise_after" then error("injected " .. label .. " after mutation") end
                return false
            end,
        }
    end
    env.Events = {
        OnPreFillInventoryObjectContextMenu = newEvent("prefill", tracker.prefill,
            function(callback) return tracker.prefillAddPolicy(callback) end,
            function(callback) return tracker.prefillRemovePolicy(callback) end),
        OnFillInventoryObjectContextMenu = newEvent("menu", tracker.menu,
            function(callback) return tracker.menuAddPolicy(callback) end,
            function(callback) return tracker.menuRemovePolicy(callback) end),
    }
    env.ISTimedActionQueue = { clear = function() end, add = function(action) return action end }
    env.sendRemoveItemFromContainer = function() end
    env.sendAddItemToContainer = function() end
    local baseAction = {}
    baseAction.__index = baseAction
    function baseAction:derive(name)
        local derived = { Type = name }
        derived.__index = derived
        return setmetatable(derived, { __index = self })
    end
    function baseAction:new(character)
        local o = {}
        setmetatable(o, self)
        self.__index = self
        o.character = character
        o.maxTime = -1
        return o
    end
    function baseAction:perform() end
    env.ISBaseTimedAction = baseAction
    env.ISInventoryPane = { getActualItems = function(items) return items end }
    env.ISInventoryPaneContextMenu = {}
    env.require = function(name)
        if name == "TimedActions/ISReloadWeaponAction" then
            env.ISReloadWeaponAction = actionModule
            return actionModule
        end
        if name == "TimedActions/ISBaseTimedAction" then return baseAction end
        if name == "TimedActions/ISTimedActionQueue" then return env.ISTimedActionQueue end
        if name == "ISUI/ISInventoryPaneContextMenu" then return env.ISInventoryPaneContextMenu end
        if name == "ISUI/ISInventoryPane" then return env.ISInventoryPane end
        error("unexpected require " .. tostring(name))
    end
    Loader.install(env, env.require)
    tracker.env = env
    tracker.policy = env.require("improvised-suppressor/SuppressorPolicy")
    tracker.library = env.require("modelus-core/FirearmSuppressorB42")
    tracker.feature = env.require("improvised-suppressor/ImprovisedSuppressor")
    return tracker
end

local function countStock(tracker)
    local stock, other = 0, 0
    for _, callback in ipairs(tracker.hook) do
        if callback == tracker.stockHook then stock = stock + 1 else other = other + 1 end
    end
    return stock, other
end

local function operationCount(tracker, operation)
    local count = 0
    for _, value in ipairs(tracker.operations) do
        if value == operation then count = count + 1 end
    end
    return count
end

local function expectOperations(tracker, expected, label)
    expect(#tracker.operations == #expected, label .. ": registry operation count")
    for index, operation in ipairs(expected) do
        expect(tracker.operations[index] == operation,
            label .. ": operation " .. index .. " is " .. operation)
    end
end

local function hasLog(tracker, phase, operation, result, detail)
    for _, line in ipairs(tracker.logs) do
        if line:find("phase=" .. phase, 1, true)
                and line:find("operation=" .. operation, 1, true)
                and line:find("result=" .. result, 1, true)
                and (detail == nil or line:find(detail, 1, true)) then
            return true
        end
    end
    return false
end

-- Each failing event Add gets exactly one rollback Remove, even if either
-- operation throws before or after changing the registry.
(function()
for _, stage in ipairs({ "menu", "prefill" }) do
    for _, addFailure in ipairs({ "raise_before", "raise_after" }) do
        for _, removeFailure in ipairs({ "raise_before", "raise_after" }) do
            local options = {}
            options[stage .. "AddPolicy"] = function() return addFailure end
            options[stage .. "RemovePolicy"] = function() return removeFailure end
            local tracker = newFailureEnv(options)
            local label = stage .. " " .. addFailure .. " rollback " .. removeFailure
            local expected = stage == "menu" and { "menu.add", "menu.remove" }
                or { "menu.add", "prefill.add", "prefill.remove", "menu.remove" }
            expectOperations(tracker, expected, label)
            expect(not tracker.feature.installed and tracker.library.isIntegrationLatched(),
                label .. ": inactive and latched")
            expect(hasLog(tracker, "install", stage .. ".add", "registry_unknown", "injected"),
                label .. ": Add error logged")
            expect(hasLog(tracker, "rollback", stage .. ".remove", "registry_unknown", "injected"),
                label .. ": Remove error logged separately")
            local retained = tracker[stage][1]
            if retained then
                local context = { addOption = function() error("inactive menu callback") end }
                retained(0, context, {})
                expect(true, label .. ": retained callback is inert")
            end
            local before = #tracker.operations
            expect(not tracker.feature.install() and #tracker.operations == before,
                label .. ": no retry")
            expect(operationCount(tracker, "attack.remove_stock") == 0,
                label .. ": attack registry untouched")
        end
    end
end

for _, failure in ipairs({ "raise_before", "raise_after" }) do
    local tracker = newFailureEnv({
        prefillAddPolicy = function() return "raise_before" end,
        menuRemovePolicy = function() return failure end,
    })
    expectOperations(tracker, { "menu.add", "prefill.add", "prefill.remove", "menu.remove" },
        "menu cleanup after prefill failure " .. failure)
    expect(hasLog(tracker, "rollback", "menu.remove", "registry_unknown", "injected"),
        "menu cleanup failure after prefill failure is recorded")
    local before = #tracker.operations
    expect(not tracker.feature.install() and #tracker.operations == before,
        "menu cleanup failure after prefill failure is latched")
end

for _, stage in ipairs({ "menu", "prefill" }) do
    for _, failure in ipairs({ "raise_before", "raise_after" }) do
        local tracker = newFailureEnv({})
        local stale = tracker[stage][1]
        tracker[stage .. "RemovePolicy"] = function() return failure end
        expect(not tracker.feature.deactivate() and not tracker.feature.installed,
            stage .. " uninstall " .. failure .. ": inactive")
        expect(hasLog(tracker, "uninstall", stage .. ".remove", "registry_unknown", "injected"),
            stage .. " uninstall " .. failure .. ": failure logged")
        local context = { addOption = function() error("inactive stale menu") end }
        stale(0, context, {})
        local before = #tracker.operations
        tracker.feature.deactivate()
        expect(not tracker.feature.install() and #tracker.operations == before,
            stage .. " uninstall " .. failure .. ": no retry")
    end
end

for _, failure in ipairs({ "raise_before", "raise_after" }) do
    local tracker = newFailureEnv({
        hookAddPolicy = function(callback)
            if callback ~= nil then return "raise_after" end
        end,
        hookRemovePolicy = (function()
            local count = 0
            return function()
                count = count + 1
                if count == 2 then return failure end
                return "ok"
            end
        end)(),
    })
    local stock, other = countStock(tracker)
    expect(stock == 0 and other == (failure == "raise_before" and 1 or 0),
        "rollback dispatcher Remove " .. failure .. ": observed registry")
    expect(operationCount(tracker, "attack.add_stock") == 0
        and hasLog(tracker, "rollback", "attack.remove_dispatcher", "registry_unknown"),
        "rollback dispatcher Remove " .. failure .. ": no stock Add and logged")
    local before = #tracker.operations
    expect(not tracker.feature.install() and #tracker.operations == before,
        "rollback dispatcher Remove " .. failure .. ": latched")
end

-- Classification failures must report the specific identity read and delegate
-- untouched arguments exactly once without reaching queue or audio.
for _, operation in ipairs({ "classify.player", "classify.weapon_type", "classify.canon",
        "classify.part_type", "classify.marker" }) do
    local tracker = newFailureEnv({})
    local character = { classes = { "IsoPlayer" } }
    local part = newItem({ classes = { "InventoryItem", "WeaponPart" },
        fullType = "Base.ChokeTubeImproved", partType = "Canon" })
    part:getModData()["ModelusImprovisedSuppressorV1"] = true
    local weapon = { getFullType = function() return "Base.Pistol" end,
        getWeaponPart = function() return part end }
    local failure = "injected " .. operation
    if operation == "classify.player" then
        tracker.env.instanceof = function() error(failure) end
    elseif operation == "classify.weapon_type" then
        weapon.getFullType = function() error(failure) end
    elseif operation == "classify.canon" then
        weapon.getWeaponPart = function() error(failure) end
    elseif operation == "classify.part_type" then
        part.getPartType = function() error(failure) end
    else
        part.hasModData = function() error(failure) end
    end
    tracker.env.ISTimedActionQueue.clear = function() error("unexpected queue clear") end
    local dispatcher = tracker.hook[1]
    local result = dispatcher(character, 0.72, weapon)
    expect(result == "fixture-stock-return" and tracker.stockCalls == 1
        and tracker.stockArguments[1] == character and tracker.stockArguments[2] == 0.72
        and tracker.stockArguments[3] == weapon, operation .. ": exact delegation")
    local outcome = operation == "classify.marker" and "unreadable" or "exception"
    local detail = operation == "classify.marker" and "error=n/a" or failure
    expect(hasLog(tracker, "shot", operation, outcome, detail), operation .. ": captured warning")
    local before = #tracker.logs
    dispatcher(character, 0.72, weapon)
    expect(#tracker.logs == before and tracker.stockCalls == 2, operation .. ": warning rate limited")
end
end)()

do
    local tracker = newFailureEnv({})
    expect(tracker.feature.installed == true, "clean startup locally activates the feature")
    local stock, other = countStock(tracker)
    expect(stock == 0 and other == 1 and #tracker.prefill == 1 and #tracker.menu == 1,
        "clean startup replaces one stock callback and installs one handler per event")
    expectOperations(tracker,
        { "menu.add", "prefill.add", "attack.remove_stock", "attack.add_dispatcher" },
        "clean install")
    local dispatcher = tracker.hook[1]
    local operationCountBeforeRepeat = #tracker.operations
    expect(tracker.feature.install() == true and #tracker.operations == operationCountBeforeRepeat,
        "a repeated clean install performs no duplicate registry operations")
    expect(tracker.feature.deactivate() == true, "clean deactivation completes")
    expectOperations(tracker, {
        "menu.add", "prefill.add", "attack.remove_stock", "attack.add_dispatcher",
        "attack.remove_dispatcher", "attack.add_stock", "prefill.remove", "menu.remove",
    }, "clean uninstall")
    stock, other = countStock(tracker)
    expect(stock == 1 and other == 0 and #tracker.prefill == 0 and #tracker.menu == 0,
        "clean deactivation restores one stock callback and removes both handlers")
    expect(tracker.library.isAttackDispatcherActive() == false,
        "clean deactivation clears only local dispatcher activation state")
    expect(dispatcher(nil, 0.3, nil) == "fixture-stock-return" and tracker.stockCalls == 1
        and tracker.stockArguments[2] == 0.3,
        "a stale dispatcher delegates once to stock with intact arguments and return value")
end

for _, unsupported in ipairs({ { buildVersion = "42.22.1" }, { isClient = true }, { isServer = true } }) do
    local tracker = newFailureEnv(unsupported)
    expect(tracker.feature.installed ~= true and #tracker.operations == 0,
        "unsupported build or network context performs no registry operation")
end

do
    local tracker = newFailureEnv({ missingCanShoot = true })
    local attackMutation = false
    for _, operation in ipairs(tracker.operations) do
        if operation:match("^attack%.") then attackMutation = true end
    end
    expect(tracker.feature.installed ~= true and not tracker.library.isIntegrationLatched()
        and not attackMutation,
        "a missing attack dependency is a preparation failure with no attack mutation")
    expect(#tracker.menu == 0 and #tracker.prefill == 0,
        "earlier stages are cleaned after attack preparation fails")
    tracker.actionModule.canShoot = function() return true end
    expect(tracker.feature.install() == true,
        "a preparation-only failure may retry after its missing dependency is restored")
end

do
    local tracker = newFailureEnv({ falseHookLookup = true })
    expect(not tracker.feature.installed and not tracker.library.isIntegrationLatched(),
        "a failed hook lookup is preparation-only")
    expect(hasLog(tracker, "install", "attack.resolve", "missing_dependency", "error=false"),
        "a false-valued lookup exception is retained in diagnostics")
    expectOperations(tracker, { "menu.add", "prefill.add", "prefill.remove", "menu.remove" },
        "false-valued hook lookup failure")
end

do
    local tracker = newFailureEnv({ menuAddPolicy = function() return "raise_after" end })
    expect(tracker.feature.installed ~= true, "a menu Add exception leaves local activation disabled")
    expect(#tracker.menu == 0 and operationCount(tracker, "menu.add") == 1
        and operationCount(tracker, "menu.remove") == 1,
        "a throwing menu Add is followed by one Remove of the exact callback")
    expectOperations(tracker, { "menu.add", "menu.remove" }, "menu Add rollback")
    expect(operationCount(tracker, "prefill.add") == 0 and operationCount(tracker, "attack.remove_stock") == 0,
        "menu failure does not mutate prefill or attack registries")
    local operations = #tracker.operations
    expect(tracker.feature.install() == false and #tracker.operations == operations,
        "a caught menu registry mutation is latched and never retried")
    expect(hasLog(tracker, "install", "menu.add", "registry_unknown", "injected menu.add after mutation"),
        "menu Add failure is logged with its phase, operation, outcome and error")
    expect(tracker.library.isIntegrationLatched(), "menu mutation uncertainty latches the session")
end

do
    local tracker = newFailureEnv({ prefillAddPolicy = function() return "raise_after" end })
    expect(tracker.feature.installed ~= true and #tracker.prefill == 0 and #tracker.menu == 0,
        "prefill Add failure is cleaned up and leaves the feature inactive")
    expect(operationCount(tracker, "prefill.add") == 1 and operationCount(tracker, "prefill.remove") == 1
        and operationCount(tracker, "menu.remove") == 1
        and operationCount(tracker, "attack.remove_stock") == 0,
        "prefill rollback removes the callback once and never touches the attack registry")
    expectOperations(tracker, { "menu.add", "prefill.add", "prefill.remove", "menu.remove" },
        "prefill Add rollback")
    expect(hasLog(tracker, "install", "prefill.add", "registry_unknown"),
        "prefill Add exception is logged")
    local operations = #tracker.operations
    expect(tracker.feature.install() == false and #tracker.operations == operations,
        "prefill mutation uncertainty prevents a blind retry")
end

do
    local failed = false
    local tracker = newFailureEnv({
        hookRemovePolicy = function()
            if not failed then failed = true; return "raise_before" end
            return "ok"
        end,
    })
    expect(tracker.feature.installed ~= true and tracker.library.isIntegrationLatched(),
        "a stock-hook Remove exception latches integration and disables the feature")
    local stock, other = countStock(tracker)
    expect(stock == 1 and other == 0 and operationCount(tracker, "attack.add_stock") == 0,
        "stock Remove failure before mutation is not followed by an Add or dispatcher install")
    expect(operationCount(tracker, "prefill.remove") == 1 and operationCount(tracker, "menu.remove") == 1,
        "earlier successful stages are cleaned up in reverse order")
    expectOperations(tracker,
        { "menu.add", "prefill.add", "attack.remove_stock", "prefill.remove", "menu.remove" },
        "stock Remove failure")
    expect(hasLog(tracker, "install", "attack.remove_stock", "registry_unknown"),
        "stock Remove exception is recorded")
end

do
    local failed = false
    local tracker = newFailureEnv({
        hookRemovePolicy = function()
            if not failed then failed = true; return "raise_after" end
            return "ok"
        end,
    })
    local stock, other = countStock(tracker)
    expect(tracker.feature.installed ~= true and stock == 0 and other == 0,
        "stock Remove throwing after mutation is reported without fabricating restoration"
            .. " (active=" .. tostring(tracker.feature.installed)
            .. ", stock=" .. stock .. ", other=" .. other
            .. ", ops=" .. table.concat(tracker.operations, ",") .. ")")
    expect(operationCount(tracker, "attack.add_stock") == 0
        and hasLog(tracker, "install", "attack.remove_stock", "registry_unknown"),
        "no stock callback is blindly re-added after an ambiguous Remove")
    expectOperations(tracker,
        { "menu.add", "prefill.add", "attack.remove_stock", "prefill.remove", "menu.remove" },
        "stock Remove after mutation")
end

for _, failureMode in ipairs({ "raise_before", "raise_after" }) do
    local addCount = 0
    local tracker = newFailureEnv({
        hookAddPolicy = function()
            addCount = addCount + 1
            if addCount == 1 then return failureMode end
            return "ok"
        end,
    })
    local stock, other = countStock(tracker)
    expect(tracker.feature.installed ~= true and stock == 1 and other == 0,
        "dispatcher Add " .. failureMode .. " is rolled back to the clean stock count")
    expect(operationCount(tracker, "attack.remove_dispatcher") == 1
        and operationCount(tracker, "attack.add_stock") == 1,
        "dispatcher Add " .. failureMode .. " attempts one cleanup and one conditional stock restore")
    expect(operationCount(tracker, "attack.add_dispatcher") == 1
        and hasLog(tracker, "install", "attack.add_dispatcher", "registry_unknown"),
        "dispatcher Add " .. failureMode .. " is logged without retry")
    expectOperations(tracker, {
        "menu.add", "prefill.add", "attack.remove_stock", "attack.add_dispatcher",
        "attack.remove_dispatcher", "attack.add_stock", "prefill.remove", "menu.remove",
    }, "dispatcher Add " .. failureMode .. " rollback")
end

do
    local removeCount = 0
    local addCount = 0
    local tracker = newFailureEnv({
        hookAddPolicy = function()
            addCount = addCount + 1
            if addCount == 1 then return "raise_after" end
            return "ok"
        end,
        hookRemovePolicy = function()
            removeCount = removeCount + 1
            if removeCount == 2 then return "raise_before" end
            return "ok"
        end,
    })
    local stock, other = countStock(tracker)
    expect(tracker.feature.installed ~= true and stock == 0 and other == 1,
        "a failed dispatcher cleanup does not add stock over a possibly registered stale dispatcher")
    expect(operationCount(tracker, "attack.add_stock") == 0
        and hasLog(tracker, "rollback", "attack.remove_dispatcher", "registry_unknown"),
        "failed dispatcher cleanup is logged and suppresses stock restoration")
    expectOperations(tracker, {
        "menu.add", "prefill.add", "attack.remove_stock", "attack.add_dispatcher",
        "attack.remove_dispatcher", "prefill.remove", "menu.remove",
    }, "dispatcher cleanup failure")
    local stale = tracker.hook[1]
    expect(stale(nil, 0.8, nil) == "fixture-stock-return" and tracker.stockCalls == 1,
        "a dispatcher left in the hook after rollback is inactive and delegates to stock")
    local operations = #tracker.operations
    expect(tracker.feature.install() == false and #tracker.operations == operations,
        "failed dispatcher cleanup latches out another registry sequence")
end

do
    local addCount = 0
    local tracker = newFailureEnv({
        hookAddPolicy = function()
            addCount = addCount + 1
            if addCount == 1 then return "raise_after" end
            if addCount == 2 then return "raise_before" end
            return "ok"
        end,
    })
    local stock, other = countStock(tracker)
    expect(tracker.feature.installed ~= true and stock == 0 and other == 0,
        "a failed stock restoration is not retried and leaves the uncertain registry explicit")
    expect(operationCount(tracker, "attack.add_stock") == 1
        and hasLog(tracker, "rollback", "attack.add_stock", "registry_unknown"),
        "stock restoration failure has its own rollback record")
    expectOperations(tracker, {
        "menu.add", "prefill.add", "attack.remove_stock", "attack.add_dispatcher",
        "attack.remove_dispatcher", "attack.add_stock", "prefill.remove", "menu.remove",
    }, "stock restoration failure")
    local operations = #tracker.operations
    expect(tracker.feature.install() == false and #tracker.operations == operations,
        "stock restoration failure prevents another registry sequence")
end

do
    local tracker = newFailureEnv({})
    local dispatcher = tracker.hook[1]
    tracker.hookRemovePolicy = function(callback)
        if callback == dispatcher then return "raise_after" end
        return "ok"
    end
    expect(tracker.feature.deactivate() == false and not tracker.feature.installed,
        "attack uninstall failure disables Modelus routing before removal")
    expect(operationCount(tracker, "attack.add_stock") == 0
        and hasLog(tracker, "uninstall", "attack.remove_dispatcher", "registry_unknown"),
        "a throwing dispatcher Remove suppresses stock Add and is logged")
    expectOperations(tracker, {
        "menu.add", "prefill.add", "attack.remove_stock", "attack.add_dispatcher",
        "attack.remove_dispatcher", "prefill.remove", "menu.remove",
    }, "attack uninstall failure")
    local stock, other = countStock(tracker)
    expect(stock == 0 and other == 0,
        "a Remove that throws after mutation records the observed empty registry without retry")
    local operations = #tracker.operations
    tracker.feature.deactivate()
    expect(#tracker.operations == operations, "failed attack uninstall is not retried")
end

do
    local addCount = 0
    local tracker = newFailureEnv({
        hookAddPolicy = function()
            addCount = addCount + 1
            if addCount == 2 then return "raise_before" end
            return "ok"
        end,
    })
    expect(tracker.feature.deactivate() == false,
        "a failed stock Add makes the clean uninstall return failure")
    expect(operationCount(tracker, "attack.remove_dispatcher") == 1
        and operationCount(tracker, "attack.add_stock") == 1
        and hasLog(tracker, "uninstall", "attack.add_stock", "registry_unknown"),
        "stock Add failure during uninstall is logged exactly once")
    expectOperations(tracker, {
        "menu.add", "prefill.add", "attack.remove_stock", "attack.add_dispatcher",
        "attack.remove_dispatcher", "attack.add_stock", "prefill.remove", "menu.remove",
    }, "stock Add uninstall failure")
end

do
    local tracker = newFailureEnv({
        prefillRemovePolicy = function() return "raise_before" end,
    })
    expect(tracker.feature.deactivate() == false and not tracker.feature.installed,
        "prefill cleanup failure disables menu and shot behavior")
    expect(#tracker.prefill == 1 and #tracker.menu == 0,
        "a failed prefill Remove may leave only its inert callback registered")
    expectOperations(tracker, {
        "menu.add", "prefill.add", "attack.remove_stock", "attack.add_dispatcher",
        "attack.remove_dispatcher", "attack.add_stock", "prefill.remove", "menu.remove",
    }, "prefill Remove failure")
    expect(hasLog(tracker, "uninstall", "prefill.remove", "registry_unknown"),
        "prefill Remove exception is recorded")
    local operations = #tracker.operations
    tracker.feature.deactivate()
    expect(#tracker.operations == operations, "prefill cleanup is not retried")
end

do
    local tracker = newFailureEnv({
        menuRemovePolicy = function() return "raise_after" end,
    })
    expect(tracker.feature.deactivate() == false and not tracker.feature.installed,
        "menu cleanup failure disables local feature activation")
    expect(#tracker.menu == 0 and hasLog(tracker, "uninstall", "menu.remove", "registry_unknown"),
        "menu Remove after mutation is logged without asserting registry membership")
    expectOperations(tracker, {
        "menu.add", "prefill.add", "attack.remove_stock", "attack.add_dispatcher",
        "attack.remove_dispatcher", "attack.add_stock", "prefill.remove", "menu.remove",
    }, "menu Remove failure")
end

do
    local tracker = newFailureEnv({
        hookRemovePolicy = function() return "silent" end,
    })
    local stock, other = countStock(tracker)
    expect(tracker.feature.installed == true and stock == 1 and other == 1,
        "a silently ignored Remove demonstrates that normal returns cannot prove registry membership")
    expectOperations(tracker,
        { "menu.add", "prefill.add", "attack.remove_stock", "attack.add_dispatcher" },
        "silent registry no-op")
    expect(not hasLog(tracker, "install", "attack.remove_stock", "registry_unknown")
        and not hasLog(tracker, "install", "attack.resolve", "missing_dependency"),
        "an unobservable silent no-op creates no fabricated diagnostic")
end

local prefillCountBeforeDeactivate = #prefillHandlers
expect(feature.deactivate() == true and not feature.installed,
    "the primary feature deactivates cleanly after runtime coverage")
local queuedBeforeStaleSelection = #queuedActions
staleMenuSelection(menuChoke, 0)
menuContext.options = {}
menuHandler(0, menuContext, { menuChoke })
expect(#queuedActions == queuedBeforeStaleSelection and #menuContext.options == 0,
    "stale menu and selection closures remain inert after deactivation")
looseMarked.maxRange = nil
looseMarked.spreadModifier = nil
prefillHandler(0, {}, {})
expect(looseMarked.maxRange == nil and looseMarked.spreadModifier == nil
    and prefillCountBeforeDeactivate == 1,
    "a stale prefill callback cannot rehydrate after deactivation")
originalCalls = 0
expect(dispatcher(shotCharacter, 0, shotWeapon) == originalReturn and originalCalls == 1,
    "a stale attack dispatcher delegates to the original after deactivation")

return assertions
