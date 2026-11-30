local FirearmActionSafety = {}

function FirearmActionSafety.readReloadEquipment(player, weapon)
    if not ItemBodyLocation or not ItemBodyLocation.AMMO_STRAP then error("ammo strap location unavailable") end
    local strap = player:getWornItem(ItemBodyLocation.AMMO_STRAP)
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

return FirearmActionSafety
