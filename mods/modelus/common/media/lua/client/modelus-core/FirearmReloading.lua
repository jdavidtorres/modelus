local FirearmReloading = {}

function FirearmReloading.getPrimaryRanged(player)
    local ok, weapon = pcall(function()
        if not player then return nil end
        local item = player:getPrimaryHandItem()
        if item and instanceof(item, "HandWeapon") and item:isRanged() then return item end
    end)
    if ok then return weapon end
    return nil
end

function FirearmReloading.magazineType(weapon)
    local ok, value = pcall(function() return weapon:getMagazineType() end)
    if not ok or (value ~= nil and (type(value) ~= "string" or value == "")) then return false, nil end
    return true, value
end

function FirearmReloading.hasLoadedSpare(player, weapon)
    local readable, magazineType = FirearmReloading.magazineType(weapon)
    if not readable or not magazineType then return false end
    local ok, result = pcall(function()
        local magazine = weapon:getBestMagazine(player)
        return magazine ~= nil and magazine:getFullType() == magazineType
            and type(magazine:getCurrentAmmoCount()) == "number" and magazine:getCurrentAmmoCount() > 0
    end)
    return ok and result == true
end

function FirearmReloading.beginNativeReload(player, weapon)
    if not ISReloadWeaponAction or type(ISReloadWeaponAction.BeginAutomaticReload) ~= "function" then
        return false, "native reload unavailable"
    end
    local ok, err = pcall(ISReloadWeaponAction.BeginAutomaticReload, player, weapon)
    return ok, ok and nil or err
end

local Inventory = require "modelus-core/Inventory"
local Transfers = require "modelus-core/InventoryTransfers"
local Lists = require "modelus-core/Lists"

local function ammoKey(value)
    local ok, key = pcall(function() return value:getItemKey() end)
    if ok and key ~= nil then return tostring(key) end
end

function FirearmReloading.findPackCandidate(player, weapon)
    local readable, magazineType = FirearmReloading.magazineType(weapon)
    if not readable or not magazineType or FirearmReloading.getPrimaryRanged(player) ~= weapon then return nil end
    local ok, result = pcall(function()
        local root = Inventory.root(player)
        local key = ammoKey(weapon:getAmmoType())
        if not root or not key then return nil end
        local count = root:getItemCountRecurse(key)
        if type(count) ~= "number" or count <= 0 or count ~= math.floor(count) then return nil end
        local ordered = Inventory.carriedItemOrigins(player)
        local best
        for _, origin in ipairs(ordered) do
            local item = origin.item
            local valid, candidate = pcall(function()
                local max, current = item:getMaxAmmo(), item:getCurrentAmmoCount()
                if item:getFullType() ~= magazineType or ammoKey(item:getAmmoType()) ~= key
                    or type(max) ~= "number" or type(current) ~= "number"
                    or max ~= math.floor(max) or current ~= math.floor(current)
                    or current < 0 or max <= current then return nil end
                return { weapon=weapon, magazine=item, key=key, origin=origin.container,
                    initial=current, deficit=max-current, count=math.min(max-current,count) }
            end)
            if valid and candidate and (not best or candidate.deficit > best.deficit) then best = candidate end
        end
        return best
    end)
    if ok then return result end
end

function FirearmReloading.queueMagazinePack(player, candidate, mayContinue)
    local accepted = {}
    local ok, pack, prepared = pcall(function()
        local root = Inventory.root(player)
        local _, origins = Inventory.carriedItemOrigins(player)
        if not root or not origins[candidate.magazine] or origins[candidate.magazine].container ~= candidate.origin then
            return nil
        end
        local loose = Lists.values(root:getSomeTypeRecurse(candidate.key, candidate.count))
        if #loose < candidate.count then return nil end
        local preparations, seen = {}, {}
        local function prepare(item, source)
            if source == root then return true end
            local action = Transfers.newGuardedBatch(player, {
                item=item, source=source, destination=root,
                eligible=function(value)
                    local _, current = Inventory.carriedItemOrigins(player)
                    return value == item and current[item] and current[item].container == source
                        and Inventory.containsDirect(source, item)
                end,
            }, function() return nil end, mayContinue)
            if not action then return false end
            preparations[#preparations + 1] = action
            return true
        end
        if not prepare(candidate.magazine, candidate.origin) then return nil end
        for _, item in ipairs(loose) do
            if not seen[item] then
                seen[item] = true
                local origin = origins[item]
                if not origin or not prepare(item, origin.container) then return nil end
            end
        end
        local action = ISLoadBulletsInMagazine:new(player, candidate.magazine, candidate.count)
        local nativeStart, nativeValid = action.start, action.isValid
        local nativeUpdate, nativeFinished = action.update, action.isLoadFinished
        local revoked, started, initial = false, false, nil
        local function valid()
            if revoked then return false end
            local guardOk, allowed = pcall(mayContinue)
            if not guardOk or allowed ~= true then revoked = true; return false end
            return true
        end
        action.isValid = function(self)
            local success, result = pcall(nativeValid, self)
            if not success or result ~= true then revoked = true end
            valid()
            return true
        end
        action.isLoadFinished = function(self)
            if not valid() then return true end
            if initial and candidate.magazine:getCurrentAmmoCount() >= initial + candidate.count then return true end
            local success, result = pcall(nativeFinished, self)
            if not success then revoked = true; return true end
            return result
        end
        action.start = function(self)
            if not valid() or not Inventory.containsDirect(root, candidate.magazine)
                    or root:getItemCountRecurse(candidate.key) < candidate.count then
                revoked = true; return
            end
            initial = candidate.magazine:getCurrentAmmoCount()
            started = true
            return nativeStart(self)
        end
        action.update = function(self)
            if not valid() or self:isLoadFinished() then
                if started then self.loadFinished = true; return nativeUpdate(self) end
                return self:forceComplete()
            end
            return nativeUpdate(self)
        end
        for _, preparation in ipairs(preparations) do
            accepted[#accepted + 1] = preparation
            local attempted, result = Transfers.enqueue(preparation, mayContinue)
            if not attempted or (result == false or (result == nil and Transfers.isPending(player, preparation) ~= true)) then return nil end
        end
        accepted[#accepted + 1] = action
        local attempted, result = Transfers.enqueue(action, mayContinue)
        if not attempted or (result == false or (result == nil and Transfers.isPending(player, action) ~= true)) then return nil end
        return action, accepted
    end)
    if ok and pack then return pack, prepared end
    return nil, accepted
end

return FirearmReloading
