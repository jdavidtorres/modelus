require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"

local Policy = require "improvised-suppressor/SuppressorPolicy"
local Inventory = require "modelus-core/Inventory"
local Diagnostics = require "modelus-core/Diagnostics"
local FirearmSuppressorB42 = require "modelus-core/FirearmSuppressorB42"

ModelusImprovisedSuppressorAction = ISBaseTimedAction:derive("ModelusImprovisedSuppressorAction")
local Action = ModelusImprovisedSuppressorAction

function Action:new(character, inputs)
    local o = ISBaseTimedAction.new(self, character)
    o.choke = inputs and inputs.choke or nil
    o.bottle = inputs and inputs.bottle or nil
    o.tape = inputs and inputs.tape or nil
    o.maxTime = o:getDuration()
    return o
end

function Action:getDuration()
    if FirearmSuppressorB42.isTimedActionInstant(self.character) then return 1 end
    return 50
end

function Action.resolveInputs(character, inputs)
    if not Inventory.isLocalSinglePlayer(character) or type(inputs) ~= "table"
            or not inputs.choke or not inputs.bottle or not inputs.tape then return nil end
    local root = Inventory.root(character)
    if not root or not Inventory.containsDirect(root, inputs.choke) then return nil end
    local _, origins = Inventory.carriedItemOrigins(character)
    local bottleOrigin, tapeOrigin = origins[inputs.bottle], origins[inputs.tape]
    if not bottleOrigin or not tapeOrigin then return nil end
    local chokeFacts = FirearmSuppressorB42.partFacts(inputs.choke)
    local bottleFacts = FirearmSuppressorB42.partFacts(inputs.bottle)
    local tapeFacts = FirearmSuppressorB42.partFacts(inputs.tape)
    if not Policy.canConvert(chokeFacts, bottleFacts, tapeFacts) then return nil end
    return { root = root, chokeFacts = chokeFacts, bottleOrigin = bottleOrigin,
        tapeOrigin = tapeOrigin, tapeUses = tapeFacts.currentUses }
end

function Action:isValid()
    return Action.resolveInputs(self.character, self) ~= nil
end

function Action:perform()
    ISBaseTimedAction.perform(self)
end

function Action:complete()
    local resolved = Action.resolveInputs(self.character, self)
    if not resolved then return false end
    local root = resolved.root
    local choke, bottle, tape = self.choke, self.bottle, self.tape

    local snapshot = {
        tapeUses = resolved.tapeUses,
        name = nil,
        customName = false,
        hadModData = false,
        hadMarker = false,
        marker = nil,
        customNameKeyPresent = false,
        customNameKeyValue = nil,
    }
    local state = FirearmSuppressorB42.partState(choke)
    if state then
        snapshot.name = state.name
        snapshot.customName = state.customName
        snapshot.hadModData = state.hadModData
        snapshot.hadMarker = state.markerPresent
        snapshot.marker = state.marker
        snapshot.customNameKeyPresent = state.customNameKeyPresent
        snapshot.customNameKeyValue = state.customNameKeyValue
    end

    local touched = { bottle = false, tape = false, marked = false, renamed = false }

    local function restoreBottle()
        if not touched.bottle then return true end
        return FirearmSuppressorB42.restoreToContainer(resolved.bottleOrigin.container, bottle)
    end

    local function restoreTape()
        if not touched.tape then return true end
        local ok = FirearmSuppressorB42.restoreToContainer(resolved.tapeOrigin.container, tape)
        if not FirearmSuppressorB42.setCurrentUses(tape, snapshot.tapeUses) then ok = false end
        local facts = FirearmSuppressorB42.partFacts(tape)
        if not facts or facts.currentUses ~= snapshot.tapeUses then ok = false end
        return ok
    end

    local function restoreName()
        if not touched.renamed then return true end
        local ok = true
        if snapshot.name ~= nil then
            if not FirearmSuppressorB42.setDisplayName(choke, snapshot.name) then ok = false end
        end
        if not FirearmSuppressorB42.setCustomName(choke, snapshot.customName) then ok = false end
        if not FirearmSuppressorB42.restoreCustomNameKey(choke, snapshot.customNameKeyPresent,
                snapshot.customNameKeyValue) then
            ok = false
        end
        return ok
    end

    local function restoreMarker()
        if not touched.marked then return true end
        local ok = true
        if snapshot.hadMarker then
            if not Inventory.writeItemData(choke, Policy.MARKER_KEY, snapshot.marker) then ok = false end
        else
            if not Inventory.writeItemData(choke, Policy.MARKER_KEY, nil) then ok = false end
        end
        return ok
    end

    local function fail(reason)
        local restored = restoreBottle()
        if not restoreTape() then restored = false end
        if not restoreName() then restored = false end
        if not restoreMarker() then restored = false end
        if not restored then
            Diagnostics.log("Suppressor", "ERROR", "conversion rollback failed after " .. tostring(reason))
        end
        return false
    end

    touched.bottle = true
    if not FirearmSuppressorB42.removeFromContainer(resolved.bottleOrigin.container, bottle) then
        return fail("bottle removal")
    end

    if not Inventory.containsDirect(resolved.tapeOrigin.container, tape) then return fail("tape origin") end
    touched.tape = true
    if not FirearmSuppressorB42.useOnce(tape) then return fail("tape use") end
    if not FirearmSuppressorB42.verifyTapeUse(resolved.tapeOrigin.container, tape, snapshot.tapeUses) then
        return fail("tape charge")
    end

    if not FirearmSuppressorB42.markConverted(choke) then return fail("marker") end
    touched.marked = true
    local displayName = Policy.conversionDisplayName()
    if not FirearmSuppressorB42.setDisplayName(choke, displayName) then return fail("rename") end
    touched.renamed = true
    if not FirearmSuppressorB42.setCustomName(choke, true) then return fail("rename") end

    if not FirearmSuppressorB42.rehydratePart(choke, Policy.PISTOL_TYPES) then return fail("rehydration") end

    if not Inventory.containsDirect(root, choke) then return fail("identity") end
    local markerValue, markerReadable = Inventory.readItemData(choke, Policy.MARKER_KEY)
    if markerReadable ~= true or markerValue ~= true then return fail("marker check") end
    local currentState = FirearmSuppressorB42.partState(choke)
    if currentState == nil or currentState.name ~= displayName then return fail("name check") end
    if not FirearmSuppressorB42.verifyRehydratedPart(choke, Policy.PISTOL_TYPES) then return fail("instance check") end

    Diagnostics.log("Suppressor", "INFO", "conversion complete choke=" .. resolved.chokeFacts.fullType
        .. " bottleDepth=" .. resolved.bottleOrigin.depth .. " tapeDepth=" .. resolved.tapeOrigin.depth)
    return true
end

return Action
