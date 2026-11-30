-- AutoReload.lua
-- Automatically reloads empty primary firearms and attempts native unjamming.
-- Ammo lookup remains recursive across player inventory sub-containers.
-- Hook: OnPlayerUpdate event with queue-membership tracking.
-- Scope: client only.

local CoreDiagnostics = require "modelus-core/Diagnostics"

local function logDebug(msg)
    return CoreDiagnostics.debug("AutoReload", msg)
end

-- ---------------------------------------------------------------------------
-- Module table
-- ---------------------------------------------------------------------------

AutoReload = AutoReload or {}

-- Compatibility indicator: true only while our action remains in the game queue.
AutoReload.reloading = false

require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISReloadWeaponAction"
require "TimedActions/ISRackFirearm"

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

--- Return the first stack of ammo matching `ammoType` anywhere on the player,
--- including all bags and sub-containers (recursive search).
local function getAmmoItem(player, ammoType)
    if not player or not ammoType then return nil end

    local ammoKey = ammoType
    if type(ammoType) ~= "string" then
        local ok, key = pcall(function()
            if ammoType.getItemKey then
                return ammoType:getItemKey()
            end
            return tostring(ammoType)
        end)
        if not ok or not key then
            logDebug("getAmmoItem: could not resolve ammo key from " .. tostring(ammoType))
            return nil
        end
        ammoKey = key
    end

    ammoKey = tostring(ammoKey)
    if ammoKey:find("%.") then
        ammoKey = ammoKey:match("%.(.+)$") or ammoKey
    elseif ammoKey:find(":") then
        local mapped = {
            ["base:bullets_556"] = "556Bullets",
            ["base:bullets_3030"] = "3030Bullets",
            ["base:bullets_308"] = "308Bullets",
            ["base:bullets_44"] = "Bullets44",
            ["base:bullets_9mm"] = "Bullets9mm",
            ["base:bullets_38"] = "Bullets38",
            ["base:bullets_45"] = "Bullets45",
            ["base:bullets_357"] = "Bullets357",
        }
        ammoKey = mapped[ammoKey] or ammoKey
    end

    local ok, item = pcall(function()
        return player:getInventory():getFirstTypeRecurse(ammoKey)
    end)
    if not ok then
        logDebug("getAmmoItem: getFirstTypeRecurse failed for " .. tostring(ammoKey))
        return nil
    end
    return item
end

--- True when the action queue is empty and the player is not performing
--- any action (safe to enqueue a new timed action).
local function isQueueIdle(player)
    local queue = ISTimedActionQueue.getTimedActionQueue(player).queue
    return #queue == 0
        and (not ISTimedActionQueue.isPlayerDoingAction or not ISTimedActionQueue.isPlayerDoingAction(player))
end

local function isEquippedFirearm(player, weapon)
    return player ~= nil
        and not player:isDead()
        and weapon ~= nil
        and instanceof(weapon, "HandWeapon")
        and weapon:isRanged()
        and player:getPrimaryHandItem() == weapon
        and weapon:isInPlayerInventory()
end

local ModelusAutoUnjamAction = ISRackFirearm:derive("ModelusAutoUnjamAction")

function ModelusAutoUnjamAction:isValid()
    return isEquippedFirearm(self.character, self.gun) and ISRackFirearm.isValid(self)
end

function ModelusAutoUnjamAction:isValidStart()
    return self:isValid() and self.gun:isJammed() and ISReloadWeaponAction.canRack(self.gun)
end

function ModelusAutoUnjamAction:start()
    if not self:isValidStart() or not ISTimedActionQueue.hasAction(self) then
        self:forceStop()
        return
    end
    ISRackFirearm.start(self)
end

function ModelusAutoUnjamAction:rackBullet()
    if not self:isValid() or not ISTimedActionQueue.hasAction(self) then return end
    ISRackFirearm.rackBullet(self)
end

local pendingAction = nil
local trackedPlayer = nil
local trackedWeapon = nil
local localUpdates = 0
local retryAt = 0
local RETRY_UPDATES = 60
local nativeEnqueueFailed = false
local lastWarningReason = nil

local function describe(value)
    local ok, result = pcall(tostring, value)
    return ok and result or "<unprintable>"
end

local function report(level, message)
    pcall(CoreDiagnostics.log, "AutoReload", level, message)
end

local function canSafelyStartFirearmAction(player, weapon)
    local ok, unsafe = pcall(function()
        local slot = assert(ItemBodyLocation.AMMO_STRAP, "ammo strap location unavailable")
        local strap = player:getWornItem(slot)
        local magazine = weapon:getMagazineType()
        if strap ~= nil or magazine ~= nil then return false end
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
    end)
    if not ok then return false, "reload-preflight-unavailable", describe(unsafe) end
    if unsafe then return false, "unsafe-native-reload" end
    return true
end

local function preflight(player, weapon, kind)
    local safe, reason, detail = canSafelyStartFirearmAction(player, weapon)
    if safe then lastWarningReason = nil; return true end
    retryAt = localUpdates + RETRY_UPDATES
    if reason ~= lastWarningReason then
        local suffix = detail or "ammo-strap=missing magazine-type=none reload-fast-tag=present"
        report("WARN", "reason=" .. reason .. " action=" .. kind .. " " .. suffix)
        lastWarningReason = reason
    end
    return false
end

local function recoverFailedEnqueue(action, kind)
    local character = action.character
    local engineOK, engineError = pcall(function()
        local actions = character:getCharacterActions()
        local size = actions:size()
        local found = false
        for i = 0, size - 1 do
            if actions:get(i) == action.action and action.action ~= nil then found = true end
        end
        if not found then return end
        if size ~= 1 then error("failed action shares engine queue") end
        local original = rawget(action, "stop")
        rawset(action, "stop", function() end)
        local ok, err = pcall(character.StopAllActionQueue, character)
        rawset(action, "stop", original)
        if not ok then error(err) end
        character:clearVariable("isLoading")
        character:clearVariable("WeaponReloadType")
        if kind == "reload" then
            action.gun:setJobDelta(0)
        else
            character:clearVariable("isRacking")
            character:clearVariable("isUnloading")
            character:clearVariable("RackAiming")
        end
    end)
    local queueOK, queueError = pcall(function()
        local queue = ISTimedActionQueue.getTimedActionQueue(character)
        local index
        for i, entry in ipairs(queue.queue) do if entry == action then index = i; break end end
        if not index then
            if queue.current == action then queue.current = nil end
            return
        end
        if queue.current ~= action then queue:removeFromQueue(action); return end
        local successor = queue.queue[index + 1]
        if not successor then
            queue:removeFromQueue(action)
            if queue.current == action then queue.current = nil end
            return
        end
        local actions = character:getCharacterActions()
        if actions:size() == 0 then
            queue:onCompleted(action)
        elseif successor.action and actions:size() == 1 and actions:get(0) == successor.action then
            queue:removeFromQueue(action)
            queue.current = successor
        else
            queue:removeFromQueue(action)
            if queue.current == action then queue.current = nil end
            error("unsafe successor transition")
        end
    end)
    if not engineOK then report("ERROR", "reason=native-enqueue-cleanup-failed action=" .. kind .. " " .. describe(engineError)) end
    if not queueOK then report("ERROR", "reason=native-enqueue-cleanup-failed action=" .. kind .. " " .. describe(queueError)) end
end

local function clearPending()
    pendingAction = nil
    AutoReload.reloading = false
end

local function queueAction(action, kind)
    pendingAction = action
    local ok, err = pcall(ISTimedActionQueue.add, action)
    if not ok then
        clearPending()
        retryAt = 0
        nativeEnqueueFailed = true
        local recovered, recoveryError = pcall(recoverFailedEnqueue, action, kind)
        if not recovered then report("ERROR", "reason=native-enqueue-cleanup-failed action=" .. kind .. " " .. describe(recoveryError)) end
        report("ERROR", "reason=native-enqueue-failed action=" .. kind .. " " .. describe(err))
        return
    end
    if ISTimedActionQueue.hasAction(action) then
        AutoReload.reloading = true
    else
        clearPending()
        retryAt = localUpdates + RETRY_UPDATES
    end
end

-- ---------------------------------------------------------------------------
-- Core trigger
-- ---------------------------------------------------------------------------

--- Calls the native rack action for jammed primary firearms and preserves the existing empty reload.
local function onPlayerUpdate(player)
    if not player or player:getPlayerNum() ~= 0 then return end
    localUpdates = localUpdates + 1
    local weapon = player:getPrimaryHandItem()
    if trackedPlayer ~= player or trackedWeapon ~= weapon then
        clearPending()
        retryAt = 0
        nativeEnqueueFailed = false
        lastWarningReason = nil
        trackedPlayer = player
        trackedWeapon = weapon
    end
    if player:isDead() or not isEquippedFirearm(player, weapon) then
        clearPending()
        retryAt = 0
        nativeEnqueueFailed = false
        lastWarningReason = nil
        return
    end
    if nativeEnqueueFailed then return end
    if pendingAction then
        if ISTimedActionQueue.hasAction(pendingAction) then
            AutoReload.reloading = true
            return
        end
        clearPending()
        retryAt = localUpdates + RETRY_UPDATES
    end
    if localUpdates < retryAt then return end
    if not isQueueIdle(player) or player:isAttacking() then return end

    if weapon:isJammed() then
        if not ISReloadWeaponAction.canRack(weapon) then return end
        if not preflight(player, weapon, "rack") then return end
        queueAction(ModelusAutoUnjamAction:new(player, weapon), "rack")
        return
    end

    local ammoType = weapon:getAmmoType()
    if not ammoType or weapon:getCurrentAmmoCount() > 0 or player:isStrafing() then return end
    if not getAmmoItem(player, ammoType) then return end
    if not preflight(player, weapon, "reload") then return end
    queueAction(ISReloadWeaponAction:new(player, weapon), "reload")
end

-- ---------------------------------------------------------------------------
-- Event registration
-- ---------------------------------------------------------------------------

Events.OnPlayerUpdate.Add(onPlayerUpdate)
