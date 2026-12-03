local Inventory = require "modelus-core/Inventory"
local Diagnostics = require "modelus-core/Diagnostics"
local Policy = require "improvised-suppressor/SuppressorPolicy"

local FirearmSuppressorB42 = {}

FirearmSuppressorB42.SUPPORTED_BUILD = "42.22.2"
FirearmSuppressorB42.CUSTOM_NAME_KEY = "customName"

local state = {
    prefillInstalled = false,
    prefillHandler = nil,
    menuInstalled = false,
    menuHandler = nil,
    attackInstalled = false,
    attackDispatcher = nil,
    attackOriginal = nil,
    integrationLatched = false,
    shotWarnings = {},
}

local function errorDetail(err)
    if err == nil then return "n/a" end
    local ok, value = pcall(tostring, err)
    if not ok then return "<unprintable>" end
    return value
end

local function logIntegrationFailure(phase, operation, result, err)
    if phase == "shot" then
        if state.shotWarnings[operation] then return end
        state.shotWarnings[operation] = true
    end
    local level = phase == "shot" and "WARN" or "ERROR"
    local message = "build=" .. FirearmSuppressorB42.SUPPORTED_BUILD
        .. " phase=" .. phase
        .. " operation=" .. operation
        .. " result=" .. result
        .. " error=" .. errorDetail(err)
    pcall(Diagnostics.log, "Suppressor", level, message)
end

local function latchIntegration()
    state.integrationLatched = true
end

function FirearmSuppressorB42.isIntegrationLatched()
    return state.integrationLatched == true
end

local function call(object, method, ...)
    if not object then return false, nil end
    local ok, result = pcall(function(...) return object[method](object, ...) end, ...)
    return ok, result
end

local function isInstance(item, className)
    local ok, result = pcall(instanceof, item, className)
    return ok and result == true
end

local function listValues(list)
    local values = {}
    if not list then return values end
    local ok = pcall(function()
        for index = 0, list:size() - 1 do values[#values + 1] = list:get(index) end
    end)
    if not ok then return {} end
    return values
end

function FirearmSuppressorB42.isSupportedBuild()
    local ok, version = pcall(function() return getCore():getGameAndBuildVersion() end)
    if not ok or type(version) ~= "string" then return false end
    return version == FirearmSuppressorB42.SUPPORTED_BUILD
end

function FirearmSuppressorB42.isSinglePlayerContext()
    local ok, result = pcall(function() return isClient() == false and isServer() == false end)
    return ok and result == true
end

function FirearmSuppressorB42.isReady()
    if not FirearmSuppressorB42.isSupportedBuild() then return false end
    return FirearmSuppressorB42.isSinglePlayerContext()
end

function FirearmSuppressorB42.partFacts(item)
    if not item then return nil end
    local typeOk, fullType = call(item, "getFullType")
    if not typeOk or type(fullType) ~= "string" then return nil end
    local facts = {
        item = item,
        fullType = fullType,
        category = nil,
        partType = nil,
        broken = false,
        converted = false,
        fluidEmpty = nil,
        currentUses = nil,
        maxUses = nil,
    }
    local categoryOk, category = call(item, "getCategory")
    if categoryOk and type(category) == "string" then facts.category = category end
    if isInstance(item, "WeaponPart") then
        local partTypeOk, partType = call(item, "getPartType")
        if partTypeOk and type(partType) == "string" then facts.partType = partType end
    end
    local brokenOk, broken = call(item, "isBroken")
    if brokenOk and type(broken) == "boolean" then facts.broken = broken end
    local marker, readable = Inventory.readItemData(item, Policy.MARKER_KEY)
    facts.converted = readable == true and marker == true
    local fluidOk, fluidContainer = call(item, "isFluidContainer")
    if fluidOk and fluidContainer == true then
        local emptyOk, empty = call(item, "isEmptyOfFluid")
        if emptyOk and type(empty) == "boolean" then facts.fluidEmpty = empty end
    end
    local drainableOk, drainable = pcall(function() return item:IsDrainable() == true end)
    if drainableOk and drainable == true then
        local usesOk, uses = call(item, "getCurrentUses")
        local maxOk, maxUses = call(item, "getMaxUses")
        if usesOk and type(uses) == "number" then facts.currentUses = uses end
        if maxOk and type(maxUses) == "number" then facts.maxUses = maxUses end
    end
    return facts
end

function FirearmSuppressorB42.rehydratePart(part, mountOnTypes)
    if not part or type(mountOnTypes) ~= "table" then return false end
    local listOk, list = pcall(function()
        local values = ArrayList.new()
        for _, fullType in ipairs(mountOnTypes) do values:add(fullType) end
        return values
    end)
    if not listOk or not list then return false end
    local mountOk = call(part, "setMountOn", list)
    if not mountOk then return false end
    local rangeOk = call(part, "setMaxRange", 0)
    if not rangeOk then return false end
    local spreadOk = call(part, "setSpreadModifier", 0)
    if not spreadOk then return false end
    local readOk, mounted = call(part, "getMountOn")
    if not readOk or not mounted then return false end
    local entries = listValues(mounted)
    if #entries ~= #mountOnTypes then return false end
    for index, fullType in ipairs(mountOnTypes) do
        if entries[index] ~= fullType then return false end
    end
    local maxRangeOk, maxRange = call(part, "getMaxRange")
    if not maxRangeOk or maxRange ~= 0 then return false end
    local spreadValueOk, spreadValue = call(part, "getSpreadModifier")
    if not spreadValueOk or spreadValue ~= 0 then return false end
    return true
end

function FirearmSuppressorB42.verifyRehydratedPart(part, mountOnTypes)
    if not part or type(mountOnTypes) ~= "table" then return false end
    local mountOk, mounted = call(part, "getMountOn")
    if not mountOk or not mounted then return false end
    local entries = listValues(mounted)
    if #entries ~= #mountOnTypes then return false end
    for index, fullType in ipairs(mountOnTypes) do
        if entries[index] ~= fullType then return false end
    end
    local maxRangeOk, maxRange = call(part, "getMaxRange")
    if not maxRangeOk or maxRange ~= 0 then return false end
    local spreadOk, spreadValue = call(part, "getSpreadModifier")
    if not spreadOk or spreadValue ~= 0 then return false end
    return true
end

function FirearmSuppressorB42.rehydrateMarkedParts(player, mountOnTypes)
    local root = Inventory.root(player)
    if not root then return 0 end
    local count = 0
    local seen = {}
    local function rehydrate(part)
        if not part or seen[part] then return end
        seen[part] = true
        local facts = FirearmSuppressorB42.partFacts(part)
        if facts == nil or facts.converted ~= true then return end
        if FirearmSuppressorB42.rehydratePart(part, mountOnTypes) then count = count + 1 end
    end
    Inventory.walkDistinct(root, function(item)
        if not item then return end
        if isInstance(item, "WeaponPart") then
            rehydrate(item)
            return
        end
        if not isInstance(item, "HandWeapon") then return end
        local partsOk, parts = call(item, "getAllWeaponParts")
        if not partsOk or not parts then return end
        for _, part in ipairs(listValues(parts)) do rehydrate(part) end
    end, "pre")
    return count
end

function FirearmSuppressorB42.markConverted(part)
    if not part then return false end
    return Inventory.writeItemData(part, Policy.MARKER_KEY, true) == true
end

function FirearmSuppressorB42.partState(item)
    if not item then return nil end
    local state = {
        name = nil,
        customName = false,
        hadModData = false,
        markerPresent = false,
        marker = nil,
        customNameKeyPresent = false,
        customNameKeyValue = nil,
    }
    local nameOk, name = call(item, "getName")
    if nameOk and type(name) == "string" then state.name = name end
    local customOk, customName = call(item, "isCustomName")
    if customOk and customName == true then state.customName = true end
    local modDataOk, hadModData = call(item, "hasModData")
    if modDataOk and hadModData == true then state.hadModData = true end
    if state.hadModData then
        local marker, readable = Inventory.readItemData(item, Policy.MARKER_KEY)
        if readable == true and marker ~= nil then
            state.markerPresent = true
            state.marker = marker
        end
        local customNameValue, customNameReadable = Inventory.readItemData(item, FirearmSuppressorB42.CUSTOM_NAME_KEY)
        if customNameReadable == true and customNameValue ~= nil then
            state.customNameKeyPresent = true
            state.customNameKeyValue = customNameValue
        end
    end
    return state
end

function FirearmSuppressorB42.restoreCustomNameKey(item, present, value)
    if not item then return false end
    if present == true then
        return Inventory.writeItemData(item, FirearmSuppressorB42.CUSTOM_NAME_KEY, value)
    end
    return FirearmSuppressorB42.clearModDataKey(item, FirearmSuppressorB42.CUSTOM_NAME_KEY)
end

function FirearmSuppressorB42.containerOf(item)
    local ok, container = call(item, "getContainer")
    return container, ok
end

function FirearmSuppressorB42.removeFromContainer(container, item)
    if not container or not item or not Inventory.containsDirect(container, item) then return false end
    local removed = call(container, "Remove", item)
    local owner, readable = FirearmSuppressorB42.containerOf(item)
    if not removed or not readable or (owner ~= nil and owner ~= container)
            or Inventory.directListingContains(container, item) ~= false then return false end
    pcall(function() sendRemoveItemFromContainer(container, item) end)
    return true
end

function FirearmSuppressorB42.addToContainer(container, item)
    if not container or not item then return false end
    local added = call(container, "AddItem", item)
    pcall(function() sendAddItemToContainer(container, item) end)
    return added
end

function FirearmSuppressorB42.useOnce(item)
    if not item then return false end
    return pcall(function() item:Use() end)
end

function FirearmSuppressorB42.restoreToContainer(origin, item)
    if not origin or not item then return false end
    if Inventory.containsDirect(origin, item) then return true end
    local owner, readable = FirearmSuppressorB42.containerOf(item)
    if not readable or (owner ~= nil and owner ~= origin)
            or Inventory.directListingContains(origin, item) ~= false then return false end
    if not FirearmSuppressorB42.addToContainer(origin, item) then return false end
    return Inventory.containsDirect(origin, item)
end

function FirearmSuppressorB42.verifyTapeUse(origin, item, beforeUses)
    local owner, readable = FirearmSuppressorB42.containerOf(item)
    local listed = Inventory.directListingContains(origin, item)
    if not readable or (owner ~= nil and owner ~= origin) or listed == nil then return false end
    if listed then
        if owner ~= origin then return false end
        local facts = FirearmSuppressorB42.partFacts(item)
        return facts ~= nil and facts.currentUses == beforeUses - 1
    end
    return beforeUses == 1
end

function FirearmSuppressorB42.menuPlayer(playerNum)
    local player = getSpecificPlayer(playerNum)
    if Inventory.isLocalSinglePlayer(player) then return player end
end

function FirearmSuppressorB42.queueAction(action)
    ISTimedActionQueue.add(action)
end

function FirearmSuppressorB42.isTimedActionInstant(character)
    local ok, instant = pcall(function() return character:isTimedActionInstant() == true end)
    return ok and instant == true
end

function FirearmSuppressorB42.addTranslatedMenuOption(context, labelKey, target, onSelect, playerNum, reasonKeys)
    local disabled = #reasonKeys > 0
    local callback = onSelect
    if disabled then callback = nil end
    local option = context:addOption(getText(labelKey), target, callback, playerNum)
    if disabled then
        option.notAvailable = true
        local reasons = {}
        for _, key in ipairs(reasonKeys) do reasons[#reasons + 1] = getText(key) end
        local tooltip = ISInventoryPaneContextMenu.addToolTip()
        tooltip.description = table.concat(reasons, "<LINE>")
        option.toolTip = tooltip
    end
    return option
end

function FirearmSuppressorB42.setDisplayName(item, name)
    return call(item, "setName", name)
end

function FirearmSuppressorB42.setCustomName(item, value)
    return call(item, "setCustomName", value == true)
end

function FirearmSuppressorB42.setCurrentUses(item, value)
    return call(item, "setCurrentUses", value)
end

function FirearmSuppressorB42.clearModDataKey(item, key)
    if not item then return false end
    return pcall(function() item:getModData()[key] = nil end)
end

local function resolveEventFunction(eventName, methodName, operation, phase)
    local eventOk, event = pcall(function() return Events[eventName] end)
    if not eventOk or not event then
        if eventOk then event = nil end
        logIntegrationFailure(phase, operation, "missing_dependency", event)
        return nil
    end
    local methodOk, method = pcall(function() return event[methodName] end)
    if not methodOk or type(method) ~= "function" then
        if methodOk then method = nil end
        logIntegrationFailure(phase, operation, "missing_dependency", method)
        return nil
    end
    return event, method
end

local function removeEventHandler(eventName, handler, phase, operation)
    local event, remove = resolveEventFunction(eventName, "Remove", operation, phase)
    if not event then
        latchIntegration()
        return false
    end
    local removed, err = pcall(function() remove(handler) end)
    if not removed then
        latchIntegration()
        logIntegrationFailure(phase, operation, "registry_unknown", err)
        return false
    end
    return true
end

function FirearmSuppressorB42.addMenuHandler(handler)
    if state.menuInstalled then return state.menuHandler == handler end
    if state.integrationLatched then return false end
    local event, add = resolveEventFunction("OnFillInventoryObjectContextMenu", "Add", "menu.add", "install")
    if not event then return false end
    local _, remove = resolveEventFunction("OnFillInventoryObjectContextMenu", "Remove",
        "menu.remove", "install")
    if not remove then return false end
    local added, err = pcall(function() add(handler) end)
    if not added then
        latchIntegration()
        logIntegrationFailure("install", "menu.add", "registry_unknown", err)
        local removed, removeErr = pcall(function() remove(handler) end)
        if not removed then
            logIntegrationFailure("rollback", "menu.remove", "registry_unknown", removeErr)
        end
        return false
    end
    state.menuHandler = handler
    state.menuInstalled = true
    return true
end

function FirearmSuppressorB42.removeMenuHandler(handler, phase)
    if not state.menuInstalled then return true end
    if state.menuHandler ~= handler then return false end
    state.menuInstalled = false
    local removed = removeEventHandler("OnFillInventoryObjectContextMenu", handler, phase or "uninstall",
        "menu.remove")
    if removed then
        state.menuHandler = nil
        return true
    end
    return false
end

function FirearmSuppressorB42.isMenuHandlerActive(handler)
    return state.menuInstalled == true and state.menuHandler == handler
end

function FirearmSuppressorB42.installPrefillRehydration(policy)
    if state.prefillInstalled then return true end
    if state.integrationLatched then return false end
    local event, add = resolveEventFunction("OnPreFillInventoryObjectContextMenu", "Add",
        "prefill.add", "install")
    if not event then return false end
    local _, remove = resolveEventFunction("OnPreFillInventoryObjectContextMenu", "Remove",
        "prefill.remove", "install")
    if not remove then return false end
    local handler
    handler = function(playerNum, context, items)
        if not state.prefillInstalled or state.prefillHandler ~= handler then return end
        local ok, player = pcall(function() return getSpecificPlayer(playerNum) end)
        if not ok or not player then return end
        if not Inventory.isLocalSinglePlayer(player) then return end
        FirearmSuppressorB42.rehydrateMarkedParts(player, policy.PISTOL_TYPES)
    end
    local added, err = pcall(function() add(handler) end)
    if not added then
        latchIntegration()
        logIntegrationFailure("install", "prefill.add", "registry_unknown", err)
        local removed, removeErr = pcall(function() remove(handler) end)
        if not removed then
            logIntegrationFailure("rollback", "prefill.remove", "registry_unknown", removeErr)
        end
        return false
    end
    state.prefillHandler = handler
    state.prefillInstalled = true
    return true
end

function FirearmSuppressorB42.isPrefillRehydrationActive()
    return state.prefillInstalled == true
end

function FirearmSuppressorB42.uninstallPrefillRehydration(phase)
    if not state.prefillInstalled then return true end
    local handler = state.prefillHandler
    state.prefillInstalled = false
    local removed = removeEventHandler("OnPreFillInventoryObjectContextMenu", handler,
        phase or "uninstall", "prefill.remove")
    if not removed then return false end
    state.prefillHandler = nil
    return true
end

function FirearmSuppressorB42.vanillaWorldRadius(character, weapon)
    local radius = weapon:getSoundRadius() * getSandboxOptions():getOptionByName("FirearmNoiseMultiplier"):getValue()
    if not character:isOutside() then
        radius = radius * 0.5
    end
    return radius
end

local function scaleWorldRadius(radius, multiplier)
    if radius <= 0 then return 0 end
    local scaled = math.floor(radius * multiplier)
    if scaled < 1 then return 1 end
    return scaled
end

function FirearmSuppressorB42.computeWorldRadius(character, weapon, multiplier)
    return scaleWorldRadius(FirearmSuppressorB42.vanillaWorldRadius(character, weapon), multiplier)
end

function FirearmSuppressorB42.applyShotGain(character, handle, gain)
    if handle == nil or handle == 0 then return false end
    local ok, err = pcall(function() character:getEmitter():setVolume(handle, gain) end)
    if not ok then
        logIntegrationFailure("shot", "audio.set_gain", "exception", err)
        return false
    end
    return true
end

local function classifyMarkedPistol(character, weapon, policy)
    if character == nil or weapon == nil then return false end
    local playerOk, isPlayer = pcall(instanceof, character, "IsoPlayer")
    if not playerOk then
        logIntegrationFailure("shot", "classify.player", "exception", isPlayer)
        return false
    end
    if not isPlayer then return false end

    local weaponTypeOk, weaponType = call(weapon, "getFullType")
    if not weaponTypeOk then
        logIntegrationFailure("shot", "classify.weapon_type", "exception", weaponType)
        return false
    end
    if not policy.isSupportedPistol(weaponType) then return false end

    local canonOk, part = call(weapon, "getWeaponPart", "Canon")
    if not canonOk then
        logIntegrationFailure("shot", "classify.canon", "exception", part)
        return false
    end
    if not part then return false end

    local partOk, isWeaponPart, partType, fullType = pcall(function()
        return instanceof(part, "WeaponPart"), part:getPartType(), part:getFullType()
    end)
    if not partOk then
        logIntegrationFailure("shot", "classify.part_type", "exception", isWeaponPart)
        return false
    end
    if not isWeaponPart or partType ~= "Canon" or not policy.isSupportedChoke(fullType) then return false end

    local marker, readable = Inventory.readItemData(part, policy.MARKER_KEY)
    if readable ~= true then
        logIntegrationFailure("shot", "classify.marker", "unreadable", nil)
        return false
    end
    return marker == true
end

local function resolveStockActionModule()
    local required, returned = pcall(require, "TimedActions/ISReloadWeaponAction")
    if not required then
        logIntegrationFailure("install", "attack.resolve", "missing_dependency", returned)
        return nil
    end
    local actionModule = type(returned) == "table" and returned or nil
    if actionModule == nil then
        local globalOk, globalModule = pcall(function() return ISReloadWeaponAction end)
        if not globalOk then
            logIntegrationFailure("install", "attack.resolve", "missing_dependency", globalModule)
            return nil
        end
        actionModule = globalModule
    end
    if type(actionModule) ~= "table" then
        logIntegrationFailure("install", "attack.resolve", "missing_dependency", nil)
        return nil
    end
    local hookOk, original = pcall(function() return actionModule.attackHook end)
    local canShootOk, canShoot = pcall(function() return actionModule.canShoot end)
    if not hookOk or not canShootOk or type(original) ~= "function" or type(canShoot) ~= "function" then
        local err
        if not hookOk then err = original elseif not canShootOk then err = canShoot end
        logIntegrationFailure("install", "attack.resolve", "missing_dependency", err)
        return nil
    end
    return actionModule, original
end

local function resolveAttackApi()
    local hookOk, hookApi = pcall(function() return Hook.Attack end)
    if not hookOk or not hookApi then
        if hookOk then hookApi = nil end
        logIntegrationFailure("install", "attack.resolve", "missing_dependency", hookApi)
        return nil
    end
    local addOk, add = pcall(function() return hookApi.Add end)
    local removeOk, remove = pcall(function() return hookApi.Remove end)
    if not addOk or not removeOk or type(add) ~= "function" or type(remove) ~= "function" then
        local err
        if not addOk then err = add elseif not removeOk then err = remove end
        logIntegrationFailure("install", "attack.resolve", "missing_dependency", err)
        return nil
    end
    return hookApi, add, remove
end

function FirearmSuppressorB42.captureStockActionModule()
    local actionModule = resolveStockActionModule()
    return actionModule
end

function FirearmSuppressorB42.captureStockAttackHook()
    local actionModule, original = resolveStockActionModule()
    if not actionModule then return nil end
    return original, actionModule
end

function FirearmSuppressorB42.restoreStockAttackHook(phase)
    local original = state.attackOriginal
    local hookApi = state.attackHookApi
    if not original or not hookApi then return false end
    local addOk, add = pcall(function() return hookApi.Add end)
    if not addOk or type(add) ~= "function" then
        latchIntegration()
        if addOk then add = nil end
        logIntegrationFailure(phase or "rollback", "attack.add_stock", "missing_dependency", add)
        return false
    end
    local added, err = pcall(function() add(original) end)
    if not added then
        latchIntegration()
        logIntegrationFailure(phase or "rollback", "attack.add_stock", "registry_unknown", err)
        return false
    end
    return true
end

function FirearmSuppressorB42.isAttackDispatcherActive()
    return state.attackInstalled == true
end

function FirearmSuppressorB42.installAttackDispatcher(policy)
    if state.attackInstalled then return true end
    if state.integrationLatched then return false end
    local actionModule, original = resolveStockActionModule()
    if not actionModule then return false end
    local hookApi, add, remove = resolveAttackApi()
    if not hookApi then return false end

    local dispatcher
    dispatcher = function(character, chargeDelta, weapon)
        if not state.attackInstalled or state.attackDispatcher ~= dispatcher then
            return original(character, chargeDelta, weapon)
        end
        if not classifyMarkedPistol(character, weapon, policy) then
            return original(character, chargeDelta, weapon)
        end

        ISTimedActionQueue.clear(character)
        if character:isAttackStarted() then return end
        if instanceof(character, "IsoPlayer") and not character:isAuthorizeMeleeAction() then
            return
        end
        if weapon:isRanged() and not character:isDoShove() then
            if actionModule.canShoot(character, weapon) then
                local attackLoop = (weapon:getSwingSound() or "???") .. "FullAuto"
                local automatic = weapon:getFireMode() == "Auto"
                local loopSound = automatic and getScriptManager():getGameSound(attackLoop) or nil
                local handle
                local gainApplied = false
                if automatic and loopSound ~= nil then
                    if not character:isPlayingAttackLoopSound(attackLoop) then
                        character:startAttackLoopSound(attackLoop)
                    end
                else
                    handle = character:playRangedWeaponShootSound(weapon:getSwingSound())
                    if not automatic then
                        gainApplied = FirearmSuppressorB42.applyShotGain(character, handle, policy.SHOT_GAIN)
                    end
                end

                local vanillaRadius = FirearmSuppressorB42.vanillaWorldRadius(character, weapon)
                local radius = automatic and vanillaRadius
                    or scaleWorldRadius(vanillaRadius, policy.WORLD_RADIUS_MULTIPLIER)
                if not automatic then
                    pcall(function()
                        local debugMessage = "shot vanillaRadius=" .. tostring(vanillaRadius)
                            .. " radius=" .. tostring(radius)
                            .. " gainApplied=" .. tostring(gainApplied)
                            .. " requestedGain=" .. tostring(policy.SHOT_GAIN)
                        Diagnostics.debug("Suppressor", debugMessage)
                    end)
                end
                character:addWorldSoundUnlessInvisible(radius, weapon:getSoundVolume(), true)
                character:DoAttack(0)
            else
                character:DoAttack(0)
                character:setRangedWeaponEmpty(true)
            end
        elseif (not character:getVehicle() or character:isDoShove()) then
            ISTimedActionQueue.clear(character)
            if chargeDelta == nil then
                character:DoAttack(0)
            else
                character:DoAttack(chargeDelta)
            end
        end
    end

    state.attackOriginal = original
    state.attackHookApi = hookApi
    local removed, err = pcall(function() remove(original) end)
    if not removed then
        latchIntegration()
        logIntegrationFailure("install", "attack.remove_stock", "registry_unknown", err)
        return false
    end
    local added, addErr = pcall(function() add(dispatcher) end)
    if not added then
        latchIntegration()
        logIntegrationFailure("install", "attack.add_dispatcher", "registry_unknown", addErr)
        local cleaned, cleanErr = pcall(function() remove(dispatcher) end)
        if not cleaned then
            logIntegrationFailure("rollback", "attack.remove_dispatcher", "registry_unknown", cleanErr)
            return false
        end
        FirearmSuppressorB42.restoreStockAttackHook("rollback")
        state.attackOriginal = nil
        state.attackHookApi = nil
        return false
    end
    state.attackDispatcher = dispatcher
    state.attackInstalled = true
    return true
end

function FirearmSuppressorB42.uninstallAttackDispatcher()
    if not state.attackInstalled then return true end
    local dispatcher = state.attackDispatcher
    local hookApi = state.attackHookApi
    state.attackInstalled = false
    local removeOk, remove = pcall(function() return hookApi and hookApi.Remove end)
    if not removeOk or type(remove) ~= "function" then
        latchIntegration()
        if removeOk then remove = nil end
        logIntegrationFailure("uninstall", "attack.remove_dispatcher", "missing_dependency", remove)
        return false
    end
    local removed, err = pcall(function() remove(dispatcher) end)
    if not removed then
        latchIntegration()
        logIntegrationFailure("uninstall", "attack.remove_dispatcher", "registry_unknown", err)
        return false
    end
    if not FirearmSuppressorB42.restoreStockAttackHook("uninstall") then return false end
    state.attackDispatcher = nil
    state.attackOriginal = nil
    state.attackHookApi = nil
    return true
end

return FirearmSuppressorB42
