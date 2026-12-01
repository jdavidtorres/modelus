local Diagnostics = require "modelus-core/Diagnostics"
local FirearmActionSafety = {}

local function readAmmoStrap(player)
    if not ItemBodyLocation or not ItemBodyLocation.AMMO_STRAP then error("ammo strap location unavailable") end
    return player:getWornItem(ItemBodyLocation.AMMO_STRAP)
end

function FirearmActionSafety.readReloadEquipment(player, weapon)
    local strap = readAmmoStrap(player)
    local magazine = weapon:getMagazineType()
    return strap, magazine
end

function FirearmActionSafety.hasFastReloadGear(player)
    if not ItemTag or not ItemTag.RELOAD_FAST_SHELLS then error("shell tag unavailable") end
    if not ItemTag.RELOAD_FAST_BULLETS then error("bullet tag unavailable") end
    if not ItemTag.RELOAD_FAST_MAGAZINES then error("magazine tag unavailable") end
    local shells = player:hasEquippedTag(ItemTag.RELOAD_FAST_SHELLS)
    assert(type(shells) == "boolean", "equipped tag read unavailable")
    local bullets = player:hasEquippedTag(ItemTag.RELOAD_FAST_BULLETS)
    assert(type(bullets) == "boolean", "equipped tag read unavailable")
    local magazines = player:hasEquippedTag(ItemTag.RELOAD_FAST_MAGAZINES)
    assert(type(magazines) == "boolean", "equipped tag read unavailable")
    local worn = player:hasWornTag(ItemTag.RELOAD_FAST_MAGAZINES)
    assert(type(worn) == "boolean", "worn tag read unavailable")
    return shells or bullets or magazines or worn
end

function FirearmActionSafety.clearFailedStart(character, action, kind)
    character:clearVariable("isLoading")
    character:clearVariable("WeaponReloadType")
    if kind == "reload" then
        action.gun:setJobDelta(0)
    else
        character:clearVariable("isRacking")
        character:clearVariable("isUnloading")
        character:clearVariable("RackAiming")
    end
end

local function needsMissingStrapFallback(character)
    local gun = character:getPrimaryHandItem()
    if not gun or readAmmoStrap(character) or not FirearmActionSafety.hasFastReloadGear(character) then return false end
    if gun:getAmmoType() == AmmoType.SHOTGUN_SHELLS then
        local equipped = character:hasEquippedTag(ItemTag.RELOAD_FAST_SHELLS)
        local worn = character:hasWornTag(ItemTag.RELOAD_FAST_SHELLS)
        assert(type(equipped) == "boolean" and type(worn) == "boolean")
        return not equipped and not worn
    end
    if gun:getMagazineType() then return false end
    local equipped = character:hasEquippedTag(ItemTag.RELOAD_FAST_BULLETS)
    local worn = character:hasWornTag(ItemTag.RELOAD_FAST_BULLETS)
    assert(type(equipped) == "boolean" and type(worn) == "boolean")
    return not equipped and not worn
end

local function setNoBonusReloadSpeed(character, rack)
    local speed = 0.8
    if rack then
        speed = speed + character:getPerkLevel(Perks.Reloading) * 0.04
    else
        speed = speed + character:getPerkLevel(Perks.Reloading) * 0.10
        speed = speed - character:getMoodles():getMoodleLevel(MoodleType.PANIC) * 0.05
    end
    local vehicle = character:getVehicle()
    if vehicle and vehicle:getDriver() == character then speed = speed * 0.8 end
    character:setVariable("ReloadSpeed", speed)
end

local function initializeLooseAmmo(action)
    local ammoType = action.gun:getAmmoType()
    if ammoType then
        local key = ammoType:getItemKey()
        local inventory = action.character:getInventory()
        local count = math.min(inventory:getItemCountRecurse(key), action.gun:getMaxAmmo() - action.gun:getCurrentAmmoCount())
        local bullets = inventory:getSomeType(key, count)
        if bullets and not bullets:isEmpty() then
            action.bullets = bullets
            action.ammoCount = count
        end
    end
end

local function decorateNativeAction(action)
    if type(action) ~= "table" or rawget(action, "initVars") ~= nil then return end
    local ok, player = pcall(getSpecificPlayer, 0)
    if not ok or not player or action.character ~= player then return end
    local class = getmetatable(action)
    local kind
    if class == ISReloadWeaponAction then kind = "reload"
    elseif class == ISInsertMagazine then kind = "insert"
    elseif class == ISRackFirearm then kind = "rack"
    else return end
    local native = action.initVars
    if type(native) ~= "function" then return end
    action.initVars = function(self, ...)
        local readable, unsafe = pcall(needsMissingStrapFallback, self.character)
        if not readable or not unsafe then return native(self, ...) end
        setNoBonusReloadSpeed(self.character, kind == "rack")
        if kind == "reload" then initializeLooseAmmo(self) end
        Diagnostics.debug("FirearmActionSafety", "reason=missing-ammo-strap-fallback action=" .. kind)
    end
end

local installed = false
function FirearmActionSafety.installNativeReloadFallback()
    if installed then return true end
    local ok, eligible = pcall(function()
        if isMultiplayer() ~= false then return false end
        local version = getCore():getVersion()
        if type(version) ~= "string" or version:match("^(%S+)") ~= "42.22.2" then return false end
        return type(ISTimedActionQueue.add) == "function" and type(ISTimedActionQueue.addAfter) == "function"
            and type(ISReloadWeaponAction) == "table" and type(ISReloadWeaponAction.initVars) == "function"
            and type(ISInsertMagazine) == "table" and type(ISInsertMagazine.initVars) == "function"
            and type(ISRackFirearm) == "table" and type(ISRackFirearm.initVars) == "function"
            and ItemBodyLocation.AMMO_STRAP and ItemTag.RELOAD_FAST_SHELLS and ItemTag.RELOAD_FAST_BULLETS
            and ItemTag.RELOAD_FAST_MAGAZINES and AmmoType.SHOTGUN_SHELLS and Perks.Reloading and MoodleType.PANIC
    end)
    if not ok or not eligible then return false end
    local add, addAfter = ISTimedActionQueue.add, ISTimedActionQueue.addAfter
    ISTimedActionQueue.add = function(action, ...)
        decorateNativeAction(action)
        return add(action, ...)
    end
    ISTimedActionQueue.addAfter = function(previousAction, action, ...)
        decorateNativeAction(action)
        return addAfter(previousAction, action, ...)
    end
    installed = true
    return true
end

return FirearmActionSafety
