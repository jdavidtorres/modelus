local FirearmActionSafety = {}

function FirearmActionSafety.readReloadEquipment(player, weapon)
    local slot = assert(ItemBodyLocation.AMMO_STRAP, "ammo strap location unavailable")
    local strap = player:getWornItem(slot)
    local magazine = weapon:getMagazineType()
    return strap, magazine
end

function FirearmActionSafety.hasFastReloadGear(player)
    local tags = {
        assert(ItemTag.RELOAD_FAST_SHELLS, "shell tag unavailable"),
        assert(ItemTag.RELOAD_FAST_BULLETS, "bullet tag unavailable"),
        assert(ItemTag.RELOAD_FAST_MAGAZINES, "magazine tag unavailable")
    }
    local present = false
    for _, tag in ipairs(tags) do
        local value = player:hasEquippedTag(tag)
        assert(type(value) == "boolean", "equipped tag read unavailable")
        present = present or value
    end
    local worn = player:hasWornTag(tags[3])
    assert(type(worn) == "boolean", "worn tag read unavailable")
    return present or worn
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
