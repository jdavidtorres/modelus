local Inventory = require "modelus-core/Inventory"
local Diagnostics = require "modelus-core/Diagnostics"
local Varargs = require "modelus-core/Varargs"

local SatchelWear = {}
local warned = {}
local activeConfig
local outcomeCount = 0

function SatchelWear.isSpecial(fullType, specialTypes)
    return type(fullType) == "string" and fullType ~= ""
        and type(specialTypes) == "table" and specialTypes[fullType] == true
end

function SatchelWear.decideWear(context)
    if type(context) ~= "table" or type(context.incoming) ~= "table"
            or type(context.incoming.fullType) ~= "string" then
        return {kind = "delegate"}
    end
    local occupants = context.occupants
    if occupants == nil then occupants = {} end
    if type(occupants) ~= "table" then return {kind = "delegate"} end
    local incoming = context.incoming
    local count = #occupants
    local decision = {
        occupantCount = count,
        incomingSpecial = SatchelWear.isSpecial(incoming.fullType, context.specialTypes),
        occupantSpecials = {},
    }
    local alreadyWorn = false
    for index, occupant in ipairs(occupants) do
        if type(occupant) ~= "table" then return {kind = "delegate"} end
        decision.occupantSpecials[index] = SatchelWear.isSpecial(occupant.fullType, context.specialTypes)
        if incoming.item ~= nil and occupant.item == incoming.item then alreadyWorn = true end
    end
    local maxWorn = type(context.maxWorn) == "number" and context.maxWorn or 2
    if alreadyWorn then
        decision.kind = "already-worn"
    elseif count >= maxWorn then
        decision.kind, decision.reason = "reject", "cap"
    elseif count == 0 then
        decision.kind = "delegate"
    elseif decision.incomingSpecial and decision.occupantSpecials[1] then
        decision.kind = "append"
    else
        decision.kind = "replace"
    end
    return decision
end

local function warn(reason)
    if warned[reason] then return end
    warned[reason] = true
    Diagnostics.log("MultiSatchel", "WARN", "event=unavailable reason=" .. reason)
end

local function resolveWearLocation(item)
    if item == nil then return nil, true end
    local ok, location = pcall(function()
        if instanceof(item, "InventoryContainer") or item:hasTag(ItemTag.WEARABLE) then
            local equipped = item:canBeEquipped()
            if equipped ~= "" then return equipped end
        end
        local category = item:getCategory()
        if category == "Clothing" or category == "AlarmClock" then
            local body = item:getBodyLocation()
            if body ~= "" then return body end
        end
    end)
    if not ok then
        warn("wear-location")
        return nil, false
    end
    return location, true
end

local function refreshInventory(player, item)
    local ok = pcall(function()
        local container = item:getContainer()
        if container then container:setDrawDirty(true) end
        if ISInventoryPage then ISInventoryPage.renderDirty = true end
        if type(getPlayerInventory) == "function" then
            local page = getPlayerInventory(player:getPlayerNum())
            if page then page:refreshBackpacks() end
        end
    end)
    if not ok then warn("inventory-refresh") end
    return ok
end

local function detachWornItem(character, worn, item)
    local stage = "detach-preflight"
    local ok, result = pcall(function()
        if not character or not worn or not item
                or type(worn.remove) ~= "function"
                or type(worn.size) ~= "function"
                or type(worn.getItemByIndex) ~= "function"
                or type(worn.getLocation) ~= "function"
                or type(character.getCell) ~= "function"
                or type(character.onWornItemsChanged) ~= "function"
                or not ItemBodyLocation or not ItemBodyLocation.SATCHEL then
            error("missing detach capability")
        end
        local cell = character:getCell()
        if not cell or type(cell.addToProcessItemsRemove) ~= "function" then
            error("missing process removal")
        end
        local function listed()
            local size = worn:size()
            if type(size) ~= "number" or size < 0 or size % 1 ~= 0 then
                error("invalid worn size")
            end
            for index = 0, size - 1 do
                if worn:getItemByIndex(index) == item then return true end
            end
            return false
        end
        if worn:getLocation(item) ~= ItemBodyLocation.SATCHEL or not listed() then return false end
        stage = "detach-remove"
        worn:remove(item)
        stage = "detach-verify"
        if worn:getLocation(item) ~= nil or listed() then error("detach readback failed") end
        stage = "detach-process"
        cell:addToProcessItemsRemove(item)
        stage = "detach-model"
        character:onWornItemsChanged()
        return true
    end)
    if not ok then warn(stage); return false end
    return result
end

local function logDetach(character, path)
    local ok, wornCount, specialCount = pcall(function()
        if not activeConfig then error("missing configuration") end
        local entries = Inventory.wornEntries(character)
        if not entries then error("unreadable worn items") end
        local worn, special = 0, 0
        for _, entry in ipairs(entries) do
            if entry.location == ItemBodyLocation.SATCHEL then
                worn = worn + 1
                if instanceof(entry.item, "InventoryContainer")
                        and SatchelWear.isSpecial(entry.item:getFullType(), activeConfig.specialTypes) then
                    special = special + 1
                end
            end
        end
        return worn, special
    end)
    if not ok then warn("detach-count"); return end
    if outcomeCount >= 32 then return end
    outcomeCount = outcomeCount + 1
    Diagnostics.log("MultiSatchel", "INFO", "event=detach path=" .. (path or "unequip") .. " status=removed worn="
        .. wornCount .. " special=" .. specialCount)
end

local wearWindow = false

local function wearCompleteWrapper(captured)
    local isValid = ISWearClothing.isValid
    return function(self, ...)
        local item, character = self.item, self.character
        if not item or not Inventory.isLocalSinglePlayer(character) then return captured(self, ...) end
        local location, resolved = resolveWearLocation(item)
        if not resolved then return false end
        if not ItemBodyLocation or not ItemBodyLocation.SATCHEL then warn("wear-slot"); return false end
        if location ~= ItemBodyLocation.SATCHEL then return captured(self, ...) end
        if wearWindow then warn("wear-reentrant"); return false end
        local ok, state = pcall(function()
            if not activeConfig then error("missing configuration") end
            local entries, worn = Inventory.wornEntries(character)
            if not entries or not worn then error("unreadable worn items") end
            if not isValid(self) or not Inventory.containsDirect(character:getInventory(), item) then
                error("invalid wear action")
            end
            local slot = worn:getBodyLocationGroup():getOrCreateLocation(location)
            if slot:isMultiItem() ~= true then error("inactive slot") end
            local occupants, specials = {}, 0
            for _, entry in ipairs(entries) do
                if entry.location == location then
                    local fullType = entry.item:getFullType()
                    if type(fullType) ~= "string" then error("invalid item type") end
                    if not instanceof(entry.item, "InventoryContainer") then fullType = "" end
                    occupants[#occupants + 1] = {item = entry.item, fullType = fullType}
                    if SatchelWear.isSpecial(fullType, activeConfig.specialTypes) then specials = specials + 1 end
                end
            end
            local incoming = item:getFullType()
            if type(incoming) ~= "string" then error("invalid incoming type") end
            if not instanceof(item, "InventoryContainer") then incoming = "" end
            return {entries = entries, worn = worn, slot = slot, occupants = occupants, specials = specials,
                decision = SatchelWear.decideWear({occupants = occupants,
                    incoming = {item = item, fullType = incoming},
                    specialTypes = activeConfig.specialTypes, maxWorn = activeConfig.maxWorn})}
        end)
        if not ok then warn("wear-state"); return false end
        local function report(status, reason, wornCount, specialCount)
            if outcomeCount >= 32 then return end
            outcomeCount = outcomeCount + 1
            Diagnostics.log("MultiSatchel", "INFO", "event=wear status=" .. status
                .. (reason and " reason=" .. reason or "") .. " worn=" .. wornCount .. " special=" .. specialCount)
        end
        local decision = state.decision
        if decision.kind == "already-worn" then return false end
        if decision.kind == "reject" then
            report("rejected", "cap", #state.occupants, state.specials)
            return false
        end
        if (decision.kind == "delegate" or decision.kind == "append") and #state.entries >= 127 then
            report("rejected", "save-limit", #state.occupants, state.specials)
            return false
        end
        local function verify(previous, expectPrevious)
            local read, valid, count, specials = pcall(function()
                local entries = Inventory.wornEntries(character)
                if not entries then return false end
                local found, old, wornCount, specialCount = false, false, 0, 0
                for _, entry in ipairs(entries) do
                    if entry.location == location then
                        wornCount = wornCount + 1
                        if entry.item == item then found = true end
                        if entry.item == previous then old = true end
                        if instanceof(entry.item, "InventoryContainer")
                                and SatchelWear.isSpecial(entry.item:getFullType(), activeConfig.specialTypes) then
                            specialCount = specialCount + 1
                        end
                    end
                end
                return found and old == expectPrevious, wornCount, specialCount
            end)
            if not read then warn("wear-verify"); return false end
            return valid, count, specials
        end
        local function publish(status, count, specials)
            refreshInventory(character, item)
            triggerEvent("OnClothingUpdated", character)
            report(status, nil, count, specials)
        end
        if decision.kind == "append" then
            local previous = state.occupants[1].item
            local success = pcall(function()
                local cell = character:getCell()
                if not cell or type(cell.addToProcessItems) ~= "function"
                        or type(state.worn.setItem) ~= "function"
                        or type(character.removeFromHands) ~= "function"
                        or type(character.onWornItemsChanged) ~= "function" then error("missing append capability") end
                character:removeFromHands(item)
                state.worn:setItem(location, item)
                cell:addToProcessItems(item)
                character:onWornItemsChanged()
            end)
            if not success then warn("wear-append"); return false end
            local valid, count, specials = verify(previous, true)
            if not valid or count ~= 2 then warn("wear-append-verify"); return false end
            publish("added", count, specials)
            return true
        end
        if decision.kind == "delegate" then
            local result = Varargs.pack(captured(self, ...))
            local valid, count, specials = verify(nil, false)
            if result[1] == true then
                if valid and count == 1 then publish("equipped", count, specials)
                else warn("wear-verify") end
            end
            return Varargs.unpack(result)
        end
        if decision.kind ~= "replace" then warn("wear-decision"); return false end
        local args = Varargs.pack(...)
        wearWindow = true
        local callOk, result = pcall(function()
            state.slot:setMultiItem(false)
            if state.slot:isMultiItem() ~= false then error("singleton flag not set") end
            return Varargs.pack(captured(self, Varargs.unpack(args)))
        end)
        local restoreOk, restored = pcall(function()
            state.slot:setMultiItem(true)
            return state.slot:isMultiItem() == true
        end)
        wearWindow = false
        if not restoreOk or not restored then warn("wear-restore"); return false end
        if not callOk then error(result, 0) end
        local valid, count, specials = verify(state.occupants[1].item, false)
        if result[1] == true then
            if valid and count == 1 then publish("replaced", count, specials)
            else warn("wear-verify") end
        end
        return Varargs.unpack(result)
    end
end

local function wearEquippedWrapper(captured)
    return function(self, item, ...)
        local character = self.character
        if not item or not Inventory.isLocalSinglePlayer(character) then
            return captured(self, item, ...)
        end
        local location, resolved = resolveWearLocation(item)
        if not resolved then return false end
        if not ItemBodyLocation or not ItemBodyLocation.SATCHEL then
            warn("wear-membership")
            return false
        end
        if location ~= ItemBodyLocation.SATCHEL then return captured(self, item, ...) end
        local entries = Inventory.wornEntries(character)
        if not entries then warn("wear-membership"); return false end
        for _, entry in ipairs(entries) do
            if entry.item == item and entry.location == ItemBodyLocation.SATCHEL then return true end
        end
        return false
    end
end

local function managedMembership(character, item)
    local entries, worn = Inventory.wornEntries(character)
    if not entries or not worn or not ItemBodyLocation or not ItemBodyLocation.SATCHEL then
        warn("detach-membership")
        return nil
    end
    for _, entry in ipairs(entries) do
        if entry.item == item and entry.location == ItemBodyLocation.SATCHEL then return true, worn end
    end
    return false, worn
end

local function handCompleteWrapper(captured)
    return function(self, ...)
        local item, character = self.item, self.character
        if not item or not Inventory.isLocalSinglePlayer(character) then return captured(self, ...) end
        local member, worn = managedMembership(character, item)
        if member == nil then return false end
        if not member then return captured(self, ...) end
        if wearWindow then warn("hand-reentrant"); return false end
        local ok, inHand, inRoot = pcall(function()
            local already = self:isAlreadyEquipped(item)
            if already then return true, false end
            return false, Inventory.containsDirect(character:getInventory(), item)
        end)
        if not ok then warn("hand-guard"); return false end
        if inHand then return captured(self, ...) end
        if not inRoot then return false end
        if not detachWornItem(character, worn, item) then warn("hand-detach"); return false end
        triggerEvent("OnClothingUpdated", character)
        logDetach(character, "hand")
        return captured(self, ...)
    end
end

local function transferRemoveWrapper(captured)
    return function(self, character, item, ...)
        if not item or not Inventory.isLocalSinglePlayer(character) then
            return captured(self, character, item, ...)
        end
        local member, worn = managedMembership(character, item)
        if member == nil then return false end
        if not member then return captured(self, character, item, ...) end
        if wearWindow then warn("transfer-reentrant"); return false end
        local ok, equipped, result = pcall(function()
            character:removeAttachedItem(item)
            if not character:isEquipped(item) then return false end
            return true, character:removeFromHands(item)
        end)
        if not ok then warn("transfer-guard"); return false end
        if not equipped then return true end
        if not detachWornItem(character, worn, item) then warn("transfer-detach"); return false end
        triggerEvent("OnClothingUpdated", character)
        refreshInventory(character, item)
        logDetach(character, "transfer")
        return result
    end
end

local function unequipCompleteWrapper(captured)
    return function(self, ...)
        local character, item = self.character, self.item
        if not item or not Inventory.isLocalSinglePlayer(character) then
            return captured(self, ...)
        end
        local entries, worn = Inventory.wornEntries(character)
        if not entries or not worn or not ItemBodyLocation or not ItemBodyLocation.SATCHEL then
            warn("unequip-membership")
            return false
        end
        local member = false
        for _, entry in ipairs(entries) do
            if entry.item == item and entry.location == ItemBodyLocation.SATCHEL then
                member = true
                break
            end
        end
        if not member then return captured(self, ...) end
        if wearWindow then warn("unequip-reentrant"); return false end
        if not detachWornItem(character, worn, item) then
            warn("unequip-detach")
            return false
        end
        logDetach(character)
        local result = Varargs.pack(captured(self, ...))
        refreshInventory(character, item)
        return Varargs.unpack(result)
    end
end

local function copyConfig(config)
    if type(config) ~= "table" or config.maxWorn ~= 2
            or type(config.specialTypes) ~= "table" then return nil end
    local copied, count = {}, 0
    for key, value in pairs(config.specialTypes) do
        if type(key) ~= "string" or key == "" or value ~= true then return nil end
        copied[key] = true
        count = count + 1
    end
    if count ~= 3 then return nil end
    return {specialTypes = copied, maxWorn = 2}
end

local function preflight()
    local events = Events
    local ok, reason = pcall(function()
        if type(isClient) ~= "function" or type(isServer) ~= "function"
                or isClient() ~= false or isServer() ~= false then
            return "single-player"
        end
        local loaded = pcall(function()
            require "TimedActions/ISWearClothing"
            require "TimedActions/ISUnequipAction"
            require "TimedActions/ISEquipWeaponAction"
            require "TimedActions/ISTransferAction"
        end)
        if not loaded then
            return "native-actions"
        end
        if type(ISWearClothing) ~= "table"
                or type(ISWearClothing.isAlreadyEquipped) ~= "function"
                or type(ISWearClothing.complete) ~= "function"
                or type(ISWearClothing.isValid) ~= "function"
                or type(ISUnequipAction) ~= "table"
                or type(ISUnequipAction.complete) ~= "function"
                or type(ISEquipWeaponAction) ~= "table"
                or type(ISEquipWeaponAction.complete) ~= "function"
                or type(ISTransferAction) ~= "table"
                or type(ISTransferAction.removeItemOnCharacter) ~= "function" then
            return "native-actions"
        end
        if not ItemBodyLocation or not ItemBodyLocation.SATCHEL
                or not BodyLocations or type(BodyLocations.getGroup) ~= "function" then
            return "body-locations"
        end
        if not events or not events.OnGameBoot or not events.OnGameStart
                or type(events.OnGameBoot.Add) ~= "function"
                or type(events.OnGameBoot.Remove) ~= "function"
                or type(events.OnGameStart.Add) ~= "function"
                or type(events.OnGameStart.Remove) ~= "function" then
            return "events"
        end
        if type(instanceof) ~= "function" or type(getSpecificPlayer) ~= "function"
                or type(getCell) ~= "function" or type(triggerEvent) ~= "function"
                or not ItemTag or not ItemTag.WEARABLE then
            return "engine-api"
        end
    end)
    if not ok then return false, "preflight" end
    return reason == nil, reason, events
end

local installed = false
local appliedGroups = setmetatable({}, {__mode = "k"})

local function apply()
    local changed, groups = {}, {}
    local ok = pcall(function()
        local global = BodyLocations.getGroup("Human")
        if not global then error("missing Human group") end
        groups[1] = global
        local player = getSpecificPlayer(0)
        if player and Inventory.isLocalSinglePlayer(player) then
            local playerGroup = player:getWornItems():getBodyLocationGroup()
            if not playerGroup then error("missing player group") end
            if playerGroup ~= global then groups[#groups + 1] = playerGroup end
        end
        for _, group in ipairs(groups) do
            if type(group.getOrCreateLocation) ~= "function" then error("missing location API") end
            local slot = group:getOrCreateLocation(ItemBodyLocation.SATCHEL)
            if not slot or type(slot.isMultiItem) ~= "function" or type(slot.setMultiItem) ~= "function" then
                error("missing slot API")
            end
            local previous = slot:isMultiItem()
            if type(previous) ~= "boolean" then error("invalid slot flag") end
            if not previous then
                changed[#changed + 1] = {slot = slot, previous = previous}
                slot:setMultiItem(true)
            end
            if slot:isMultiItem() ~= true then error("slot readback failed") end
        end
    end)
    if not ok then
        for index = #changed, 1, -1 do
            local entry = changed[index]
            local restored, matches = pcall(function()
                entry.slot:setMultiItem(entry.previous)
                return entry.slot:isMultiItem() == entry.previous
            end)
            if not restored or not matches then warn("slot-rollback") end
        end
        warn("slot-activate")
        return false
    end
    for _, group in ipairs(groups) do
        if not appliedGroups[group] then
            appliedGroups[group] = true
            pcall(Diagnostics.log, "MultiSatchel", "INFO", "event=install slot=base:satchel cap=2 multi=true")
        end
    end
    return true
end

local function playerSlotActive(player)
    local worn = player:getWornItems()
    local group = worn:getBodyLocationGroup()
    local slot = group:getLocation(ItemBodyLocation.SATCHEL)
    return slot ~= nil and slot:isMultiItem() == true
end

local function specialItem(item)
    return item ~= nil and instanceof(item, "InventoryContainer")
        and SatchelWear.isSpecial(item:getFullType(), activeConfig.specialTypes)
end

local function onGameStart()
    if not apply() then return end
    local ok, wornCount, specialCount = pcall(function()
        local player = getSpecificPlayer(0)
        if not Inventory.isLocalSinglePlayer(player) or not playerSlotActive(player) then return nil end
        local entries = Inventory.wornEntries(player)
        if not entries then error("unreadable worn items") end
        local count, special = 0, 0
        for _, entry in ipairs(entries) do
            if entry.location == ItemBodyLocation.SATCHEL then
                count = count + 1
                if specialItem(entry.item) then special = special + 1 end
            end
        end
        return count, special
    end)
    if not ok then warn("ready-state"); return end
    if wornCount ~= nil then
        Diagnostics.log("MultiSatchel", "INFO", "event=ready worn=" .. wornCount
            .. " special=" .. specialCount .. " cap=2")
    end
end

function SatchelWear.install(config)
    local copied = copyConfig(config)
    if not copied then
        warn("config")
        return false
    end
    if installed then
        for key in pairs(copied.specialTypes) do
            if not activeConfig.specialTypes[key] then warn("config-changed"); return false end
        end
        return apply()
    end
    local ready, reason, events = preflight()
    if not ready then
        warn(reason)
        return false
    end
    local targets = {
        {ISWearClothing, "complete", wearCompleteWrapper},
        {ISWearClothing, "isAlreadyEquipped", wearEquippedWrapper},
        {ISUnequipAction, "complete", unequipCompleteWrapper},
        {ISEquipWeaponAction, "complete", handCompleteWrapper},
        {ISTransferAction, "removeItemOnCharacter", transferRemoveWrapper},
    }
    local bootAdded, startAdded = false, false
    local ok = pcall(function()
        for _, target in ipairs(targets) do
            target.original = target[1][target[2]]
            target.wrapper = target[3](target.original)
            target[1][target[2]] = target.wrapper
        end
        activeConfig = copied
        events.OnGameBoot.Add(apply)
        bootAdded = true
        events.OnGameStart.Add(onGameStart)
        startAdded = true
        if not apply() then error("activation failed") end
    end)
    if not ok then
        if startAdded then pcall(events.OnGameStart.Remove, onGameStart) end
        if bootAdded then pcall(events.OnGameBoot.Remove, apply) end
        for index = #targets, 1, -1 do
            local target = targets[index]
            if target.wrapper and target[1][target[2]] == target.wrapper then
                target[1][target[2]] = target.original
            end
        end
        activeConfig = nil
        warn("install")
        return false
    end
    installed = true
    return true
end

function SatchelWear.canRestorePair(player, location, originals)
    if not installed or not Inventory.isLocalSinglePlayer(player)
            or location ~= ItemBodyLocation.SATCHEL or type(originals) ~= "table"
            or #originals ~= 2 or originals[1] == originals[2] then return false end
    local ok, valid = pcall(function()
        for key in pairs(originals) do
            if key ~= 1 and key ~= 2 then return false end
        end
        if not playerSlotActive(player) then return false end
        for index = 1, 2 do
            local item = originals[index]
            local destination, resolved = resolveWearLocation(item)
            if not resolved or destination ~= location or not specialItem(item) then return false end
        end
        return true
    end)
    return ok and valid == true
end

function SatchelWear.permitsSingletonRestore(player, location, original, current)
    if not installed or location ~= ItemBodyLocation.SATCHEL then return true end
    if not Inventory.isLocalSinglePlayer(player) then return false end
    local ok, valid = pcall(function()
        if not playerSlotActive(player) then return false end
        local destination, resolved = resolveWearLocation(original)
        if not resolved or destination ~= location then return false end
        return not (specialItem(original) and specialItem(current))
    end)
    return ok and valid == true
end

return SatchelWear
