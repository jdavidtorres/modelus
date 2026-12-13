require "TimedActions/ISRemovePatch"
require "TimedActions/ISRepairClothing"
require "TimedActions/ISTimedActionQueue"
require "ISUI/ISInventoryPaneContextMenu"
require "ISUI/ISGarmentUI"
require "Definitions/ClothingRecipesDefinitions"

ModelusAutoTailoring = ModelusAutoTailoring or {}
local Auto = ModelusAutoTailoring
local Inventory = require "modelus-core/Inventory"
local Transfers = require "modelus-core/InventoryTransfers"
local RestWork = require "modelus-core/RestWork"
local Policy = require "auto-tailoring/TailoringPolicy"
local Diagnostics = require "modelus-core/Diagnostics"
local tidyOk, TidyRuntime = pcall(require, "auto-tidy/AutoTidyRuntime")
if not tidyOk or type(TidyRuntime) ~= "table" then TidyRuntime = nil end
local traceOk, Trace = pcall(require, "auto-tidy/AutoTidyDiagnostics")
if not traceOk or type(Trace) ~= "table" or type(Trace.emit) ~= "function"
        or type(Trace.id) ~= "function" or type(Trace.item) ~= "function"
        or type(Trace.action) ~= "function" or type(Trace.begin) ~= "function"
        or type(Trace.associate) ~= "function" or type(Trace.finish) ~= "function" then
    Trace = { emit=function() end, id=function() return "unknown" end,
        item=function() return "unknown" end, action=function() return "unknown" end,
        begin=function() return "unknown" end, associate=function() end, finish=function() end }
end
local lastTraceGate
local function diagnosticCount(value)
    local ok, count = pcall(function() return #value end)
    return ok and count or "unknown"
end

local function diagnosticMaterialCounts(resources)
    local ok, materials = pcall(function() return resources.materials end)
    if not ok or type(materials) ~= "table" then return "unknown", "unknown", "unknown", "unknown" end
    local function count(fullType)
        local readOk, value = pcall(function() return materials[fullType] end)
        if not readOk or type(value) ~= "table" then return "unknown" end
        local sizeOk, size = pcall(function() return #value end)
        return sizeOk and size or "unknown"
    end
    local cotton = count("Base.RippedSheets")
    local denim = count("Base.DenimStrips")
    local leather = count("Base.LeatherStrips")
    if type(cotton) ~= "number" or type(denim) ~= "number" or type(leather) ~= "number" then
        return "unknown", cotton, denim, leather
    end
    return cotton + denim + leather, cotton, denim, leather
end

local function safeTraceId(value)
    local ok, id = pcall(Trace.id, value)
    return ok and id or "unknown"
end

local function emitDiagnostic(event, fields)
    pcall(Trace.emit, event, fields)
end

local function observed(read)
    local ok, value = pcall(read)
    if not ok or value == nil then return "unknown" end
    return value
end

local function traceResource(job, transaction, phase, role, item)
    if not Trace.enabled then return end
    pcall(function()
        local membership = "unknown"
        if item ~= nil then
            local ok, value = pcall(function() return job.player:getInventory():contains(item) end)
            if ok and type(value) == "boolean" then membership = value end
        end
        emitDiagnostic("tailoring.resource", { job=safeTraceId(job), phase=phase, role=role,
            item=item, transaction=transaction, inInventory=membership })
    end)
end

local function traceJobState(job, phase, transaction, completed)
    if not Trace.enabled then return end
    pcall(function()
        local target, clothing = job.target, job.target.clothing
        local patchOk, patch = pcall(function() return clothing:getPatchType(target.part) end)
        local patchAbsent = patchOk and patch == nil
        local hole = observed(function() return clothing:getVisual():getHole(target.part) > 0 end)
        local patchScratch = patchAbsent and 0 or (patchOk and observed(function() return patch:getScratchDefense() end) or "unknown")
        local patchBite = patchAbsent and 0 or (patchOk and observed(function() return patch:getBiteDefense() end) or "unknown")
        local fields = {
            job=safeTraceId(job), phase=phase, item=clothing, part=target.part,
            partIndex=target.partIndex, transaction=transaction,
            hole=hole, patched=not patchOk and "unknown" or patch ~= nil,
            scratch=observed(function() return clothing:getDefForPart(target.part, false, false) end),
            bite=observed(function() return clothing:getDefForPart(target.part, true, false) end),
            patchScratch=patchScratch, patchBite=patchBite,
            condition=observed(function() return clothing:getCondition() end),
            condLossPerHole=observed(function() return clothing:getCondLossPerHole() end),
            tailoring=observed(function() return job.player:getPerkLevel(Perks.Tailoring) end),
            expectedScratch=job.after and job.after.scratch or "unknown",
            expectedBite=job.after and job.after.bite or "unknown",
        }
        if completed ~= nil then fields.completed = completed ~= false end
        emitDiagnostic("tailoring.state", fields)
    end)
end

Auto.POLL_INTERVAL = 180
Auto.ticks = 0
Auto.pending = nil
Auto.suspended = false

local MATERIALS = {
    { fullType = "Base.RippedSheets", fabricType = "Cotton", order = 1 },
    { fullType = "Base.DenimStrips", fabricType = "Denim", order = 2 },
    { fullType = "Base.LeatherStrips", fabricType = "Leather", order = 3 }
}
local MATERIAL_BY_TYPE = {}
for index = 1, #MATERIALS do
    MATERIAL_BY_TYPE[MATERIALS[index].fullType] = MATERIALS[index]
end

local function sameItem(first, second)
    if first == second then return true end
    if not first or not second then return false end
    local okFirst, firstId = pcall(function() return first:getID() end)
    local okSecond, secondId = pcall(function() return second:getID() end)
    return okFirst and okSecond and firstId == secondId
end

local function isWorn(player, clothing)
    local wornItems = player:getWornItems()
    for index = 0, wornItems:size() - 1 do
        local item = wornItems:getItemByIndex(index)
        if item and sameItem(item, clothing) then return true end
    end
    return false
end

local function sortedEntries(player)
    local entries = {}
    Inventory.walkDistinct(player:getInventory(), function(item, depth)
        entries[#entries + 1] = { item = item, depth = depth }
    end, "pre")
    table.sort(entries, function(first, second)
        if first.depth ~= second.depth then return first.depth < second.depth end
        local firstType = first.item:getFullType() or ""
        local secondType = second.item:getFullType() or ""
        return firstType < secondType
    end)
    return entries
end

function Auto.collectTargets(player)
    local targets = {}
    local seenClothing = {}
    local wornItems = player:getWornItems()
    for wornIndex = 0, wornItems:size() - 1 do
        local clothing = wornItems:getItemByIndex(wornIndex)
        if clothing and not seenClothing[clothing] and instanceof(clothing, "Clothing") then
            seenClothing[clothing] = true
            local fabricType = clothing:getFabricType()
            if fabricType and fabricType ~= "" then
                local parts = clothing:getCoveredParts()
                for partIndex = 0, parts:size() - 1 do
                    local part = parts:get(partIndex)
                    local hole = clothing:getVisual():getHole(part) > 0
                    local patch = clothing:getPatchType(part)
                    targets[#targets + 1] = {
                        clothing = clothing,
                        part = part,
                        wornIndex = wornIndex + 1,
                        partIndex = partIndex + 1,
                        fabricType = fabricType,
                        hole = hole,
                        patch = patch,
                        before = {
                            scratch = clothing:getDefForPart(part, false, false),
                            bite = clothing:getDefForPart(part, true, false)
                        },
                        oldPatch = patch and {
                            scratch = patch:getScratchDefense(),
                            bite = patch:getBiteDefense()
                        } or nil
                    }
                end
            end
        end
    end
    return targets
end

function Auto.collectResources(player)
    local entries = sortedEntries(player)
    local resources = { materials = {}, threads = {}, needles = {} }
    local alternateThreads = {}
    local alternateNeedles = {}
    for index = 1, #MATERIALS do
        resources.materials[MATERIALS[index].fullType] = {}
    end
    for index = 1, #entries do
        local item = entries[index].item
        local fullType = item:getFullType()
        local material = MATERIAL_BY_TYPE[fullType]
        if material and item:getFabricType() == material.fabricType then
            local list = resources.materials[fullType]
            list[#list + 1] = item
        end

        local itemType = item:getType()
        local isThread = itemType == "Thread"
        if not isThread and ItemTag and ItemTag.THREAD then
            isThread = item:hasTag(ItemTag.THREAD)
        end
        if isThread and instanceof(item, "DrainableComboItem") then
            local list = itemType == "Thread" and resources.threads or alternateThreads
            list[#list + 1] = item
        end

        local isNeedle = itemType == "Needle"
        if not isNeedle and ItemTag and ItemTag.SEWING_NEEDLE then
            isNeedle = item:hasTag(ItemTag.SEWING_NEEDLE)
        end
        if isNeedle then
            local list = itemType == "Needle" and resources.needles or alternateNeedles
            list[#list + 1] = item
        end
    end
    for index = 1, #alternateThreads do resources.threads[#resources.threads + 1] = alternateThreads[index] end
    for index = 1, #alternateNeedles do resources.needles[#resources.needles + 1] = alternateNeedles[index] end
    return resources
end

function Auto.reserveResources(resources, fullType, patchCount)
    local availableMaterials = resources.materials[fullType] or {}
    if #availableMaterials < patchCount or #resources.needles == 0 then return nil end

    local threadAllocations = {}
    local usesPerItem = {}
    for allocationIndex = 1, patchCount do
        local selected
        for threadIndex = 1, #resources.threads do
            local thread = resources.threads[threadIndex]
            local used = usesPerItem[thread] or 0
            if thread:getCurrentUses() - used >= 1 then
                selected = thread
                usesPerItem[thread] = used + 1
                break
            end
        end
        if not selected then return nil end
        threadAllocations[allocationIndex] = selected
    end

    local materials = {}
    for index = 1, patchCount do materials[index] = availableMaterials[index] end
    return {
        materials = materials,
        threads = threadAllocations,
        needle = resources.needles[1]
    }
end

local function makeCandidate(target, material, reservation, priority, fullRestore, after)
    return {
        target = target,
        fabric = reservation.materials[1],
        secondFabric = reservation.materials[2],
        thread = reservation.threads[1],
        secondThread = reservation.threads[2],
        needle = reservation.needle,
        material = material,
        priority = priority,
        fullRestore = fullRestore,
        after = after,
        fabricOrder = material.order,
        garmentIndex = target.wornIndex,
        partIndex = target.partIndex,
        removePatch = target.patch ~= nil,
        repairHole = target.hole,
        restoreFallback = target.patch ~= nil and material.fabricType == target.fabricType
    }
end

function Auto.buildCandidates(player, targets, resources)
    local candidates = {}
    for targetIndex = 1, #targets do
        local target = targets[targetIndex]
        for materialIndex = 1, #MATERIALS do
            local material = MATERIALS[materialIndex]
            local fabricItems = resources.materials[material.fullType] or {}
            if #fabricItems > 0 then
                local scratch = Clothing.getScratchDefenseFromItem(player, fabricItems[1])
                local bite = Clothing.getBiteDefenseFromItem(player, fabricItems[1])
                local proposed = { scratch = scratch, bite = bite }
                local fullRestore = target.hole and target.patch == nil
                    and target.clothing:canFullyRestore(player, target.part, fabricItems[1])
                local priority
                local after

                if target.patch then
                    local conditionLimit = target.clothing:getCondLossPerHole()
                    if target.clothing:getCondition() > conditionLimit then
                        after = Policy.replacementFloor(target.before, target.oldPatch, proposed, target.hole)
                        if after and Policy.isStrictImprovement(target.before, after)
                                and (target.hole or Policy.isStrictImprovement(target.oldPatch, proposed)) then
                            priority = target.hole and 1 or 3
                        end
                    end
                elseif target.hole then
                    priority = 1
                    after = fullRestore and target.before or proposed
                else
                    after = {
                        scratch = target.before.scratch + proposed.scratch,
                        bite = target.before.bite + proposed.bite
                    }
                    if Policy.isStrictImprovement(target.before, after) then priority = 2 end
                end

                if priority then
                    local patchCount = target.patch and material.fabricType == target.fabricType and 2 or 1
                    local reservation = Auto.reserveResources(resources, material.fullType, patchCount)
                    if reservation then
                        candidates[#candidates + 1] = makeCandidate(
                            target, material, reservation, priority, fullRestore, after)
                    end
                end
            end
        end
    end
    return candidates
end

local function fail(message)
    if Auto.suspended then return end
    Auto.suspended = true
    Auto.pending = nil
    Trace.emit("tailoring.suspended", { reason=message })
    Diagnostics.log("AutoTailoring", "ERROR", message)
end

local function protectedAction(fallback, callback)
    local ok, result = pcall(callback)
    if not ok then
        fail(result)
        return fallback
    end
    return result
end

local function resourceAvailable(player, item)
    return item ~= nil and player:getInventory():contains(item)
end

local function resourceSetAvailable(player, fabric, thread, needle, materialType)
    return resourceAvailable(player, fabric) and resourceAvailable(player, thread)
        and resourceAvailable(player, needle) and fabric:getFabricType() == materialType
        and thread:getCurrentUses() >= 1
end

local function resourcesAvailable(player, job, includeSecond, fabric, thread)
    fabric = fabric or job.fabric
    thread = thread or job.thread
    if not resourceSetAvailable(player, fabric, thread, job.needle, job.material.fabricType) then return false end
    if includeSecond and (not resourceAvailable(player, job.secondFabric)
            or not resourceAvailable(player, job.secondThread)
            or job.secondFabric:getFabricType() ~= job.material.fabricType
            or job.secondThread:getCurrentUses() < 1) then return false end
    return true
end

local function samePatch(clothing, part, expected)
    local current = clothing:getPatchType(part)
    if expected == nil then return current == nil end
    if current == nil then return false end
    return current:getFabricType() == expected:getFabricType()
        and current:getScratchDefense() == expected:getScratchDefense()
        and current:getBiteDefense() == expected:getBiteDefense()
end

local function protectionAfterRepair(job)
    local target = job.target
    local clothing = target.clothing
    local hole = clothing:getVisual():getHole(target.part) > 0
    local patch = clothing:getPatchType(target.part)
    local proposed = {
        scratch = Clothing.getScratchDefenseFromItem(job.player, job.fabric),
        bite = Clothing.getBiteDefenseFromItem(job.player, job.fabric)
    }
    if hole then return proposed end
    local current = {
        scratch = clothing:getDefForPart(target.part, false, false),
        bite = clothing:getDefForPart(target.part, true, false)
    }
    if patch == nil then
        return { scratch = current.scratch + proposed.scratch, bite = current.bite + proposed.bite }
    end
    return current
end

local function jobStillWorn(job)
    return isWorn(job.player, job.target.clothing)
end

local ModelusRemovePatch
local ModelusRepairClothing

local function eligibleInitial(job)
    local pending = Auto.pending
    if not pending or pending.job ~= job or pending.revoked then return false end
    if pending.removalCompleted then return true end
    if not RestWork.isSeated(job.player) then pending.revoked = true; return false end
    return true
end

local function validBeforeRemoval(job)
    if not eligibleInitial(job) then return false end
    local target = job.target
    if not jobStillWorn(job) or not samePatch(target.clothing, target.part, target.patch)
            or not resourcesAvailable(job.player, job, job.restoreFallback)
            or target.clothing:getCondition() <= target.clothing:getCondLossPerHole() then return false end
    local proposed = {
        scratch = Clothing.getScratchDefenseFromItem(job.player, job.fabric),
        bite = Clothing.getBiteDefenseFromItem(job.player, job.fabric)
    }
    local current = {
        scratch = target.clothing:getDefForPart(target.part, false, false),
        bite = target.clothing:getDefForPart(target.part, true, false)
    }
    if job.repairHole then
        local proposed = {
            scratch = Clothing.getScratchDefenseFromItem(job.player, job.fabric),
            bite = Clothing.getBiteDefenseFromItem(job.player, job.fabric)
        }
        return Policy.isStrictImprovement(current, proposed)
    end
    local oldPatch = {
        scratch = target.patch:getScratchDefense(),
        bite = target.patch:getBiteDefense()
    }
    local after = Policy.replacementFloor(current, oldPatch, proposed,
        target.clothing:getVisual():getHole(target.part) > 0)
    return Policy.isStrictImprovement(oldPatch, proposed)
        and Policy.isStrictImprovement(current, after)
end

local function validRepair(job, isFallback, fabric, thread)
    if not eligibleInitial(job) then return false end
    local target = job.target
    local clothing = target.clothing
    if not jobStillWorn(job) or clothing:getPatchType(target.part) ~= nil
            or not resourcesAvailable(job.player, job, false, fabric, thread) then return false end

    local actual = protectionAfterRepair(job)
    if job.removePatch then
        if job.repairHole then
            return Policy.isStrictImprovement(target.before, actual)
        end
        if not Policy.isStrictImprovement(target.before, actual) then
            return job.restoreFallback and not isFallback
                and clothing:canFullyRestore(job.player, target.part, job.fabric)
        end
        return true
    end
    if target.hole and job.fullRestore then return true end
    return Policy.isStrictImprovement(target.before, actual)
end

local function localActionQueueEmpty(player)
    local queue = ISTimedActionQueue.getTimedActionQueue(player)
    return not queue or not queue.queue or #queue.queue == 0
end

local function createRemoveAction(player, job, pending)
    local Action = ModelusRemovePatch
    local action = Action:new(player, job.target.clothing, job.target.part, job.needle)
    action.modelusJob = job
    action.modelusPending = pending
    return action
end

local function createRepairAction(player, job, pending, fallback)
    local fabric = fallback and job.secondFabric or job.fabric
    local thread = fallback and job.secondThread or job.thread
    local action = ModelusRepairClothing:new(player, job.target.clothing, job.target.part, fabric, thread, job.needle)
    action.modelusJob = job
    action.modelusPending = pending
    action.modelusFallback = fallback == true
    return action
end

local function cleanup(pending)
    if not pending then return end
    traceJobState(pending.job, "cleanup", pending.transaction)
    emitDiagnostic("tailoring.cleanup", { job=safeTraceId(pending.job),
        phase=pending.phase or "unknown", part=pending.job and pending.job.target.part,
        partIndex=pending.job and pending.job.target.partIndex,
        transaction=pending.transaction,
        actions=#pending.actions, action=pending.lastAction or pending.stageAction or pending.removeAction,
        item=pending.job and pending.job.target.clothing,
        targetWorn=pending.job and jobStillWorn(pending.job) or false,
        accepted=pending.acceptedCompletion == true, reason=pending.reason })
    if Auto.pending == pending then Auto.pending = nil end
end

local function submitContinuation(pending, action, validator, phase)
    local job = pending.job
    local runtime = TidyRuntime
    local transaction = pending.transaction
    local ownsOperation
    if transaction then
        ownsOperation = runtime and runtime.transactions[pending.player] == transaction
            and transaction.state ~= "aborted" and transaction.state ~= "finished"
            and runtime.context == transaction
    else
        ownsOperation = not (runtime and runtime.transactions[pending.player])
    end
    local queueEmpty = localActionQueueEmpty(pending.player)
    local valid = Auto.pending == pending and not Auto.suspended and jobStillWorn(job)
        and validator() and queueEmpty and ownsOperation
    if not valid then
        emitDiagnostic("tailoring.stage", { job=safeTraceId(job), part=job.target.part,
            partIndex=job.target.partIndex, transaction=transaction,
            phase=phase, action=action, item=job.target.clothing,
            targetWorn=jobStillWorn(job), accepted=false, reason="continuation-guard" })
        if transaction and ownsOperation then runtime.abort(pending.player, "tailoring-continuation-rejected") end
        cleanup(pending)
        return false
    end
    pending.phase = phase
    pending.stageAction = action
    pending.lastAction = action
    pending.actions[#pending.actions + 1] = action
    if phase == "repair" then pending.repairAction = action end
    if phase == "fallback" then pending.fallbackAction = action end
    local ok, result = pcall(ISTimedActionQueue.add, action)
    local accepted = ok and result ~= false
    if accepted and type(ISTimedActionQueue.hasAction) == "function" then
        local checkOk, queued = pcall(ISTimedActionQueue.hasAction, action)
        accepted = checkOk and (queued or action.started == true)
    end
    emitDiagnostic("tailoring.stage", { job=safeTraceId(job), part=job.target.part,
        partIndex=job.target.partIndex, transaction=transaction,
        phase=phase, action=action, item=job.target.clothing,
        targetWorn=true, accepted=accepted,
        reason=accepted and "enqueue-accepted" or "enqueue-rejected" })
    if not accepted then
        pending.reason = "enqueue-rejected"
        if transaction and runtime and runtime.transactions[pending.player] == transaction
                and transaction.state ~= "aborted" and transaction.state ~= "finished" then
            runtime.abort(pending.player, "tailoring-continuation-rejected")
        end
        cleanup(pending)
        return false
    end
    return true
end

local function queueJob(player, job)
    if not RestWork.canStart(player) then return false end
    if Auto.pending then
        Trace.emit("tailoring.gate", { reason="pending-job" })
        return false
    end
    if not jobStillWorn(job) then
        emitDiagnostic("tailoring.job", { job=safeTraceId(job), phase="rejected",
            reason="target-not-worn", targetWorn=false, target=job.target.clothing,
            item=job.target.clothing, part=job.target.part, partIndex=job.target.partIndex })
        return false
    end
    local pending = { player = player, job = job, actions = {}, phase = "queued",
        transaction = TidyRuntime and TidyRuntime.context or nil }
    Auto.pending = pending
    emitDiagnostic("tailoring.job", { job=safeTraceId(job), phase="queued", target=job.target.clothing,
        item=job.target.clothing, targetWorn=true,
        part=job.target.part, partIndex=job.target.partIndex, transaction=pending.transaction,
        fabric=job.fabric, thread=job.thread, needle=job.needle,
        secondFabric=job.secondFabric, secondThread=job.secondThread,
        priority=job.priority, removePatch=job.removePatch, repairHole=job.repairHole,
        fullRestore=job.fullRestore, restoreFallback=job.restoreFallback,
        materialType=job.material and job.material.fabricType })

    local preparations, seen = {}, {}
    local root = Inventory.root(player)
    local function mayContinue()
        return Auto.pending == pending and not Auto.suspended and not pending.revoked
            and eligibleInitial(job) and jobStillWorn(job) and Inventory.root(player) == root
    end
    local required = {}
    for _, item in ipairs(job.reservationItems) do required[#required + 1] = item end
    required[#required + 1] = job.target.clothing
    for _, item in ipairs(required) do
        if not seen[item] then
            seen[item] = true
            if luautils.haveToBeTransfered(player, item) then
                local _, carried = Inventory.carriedItemOrigins(player)
                local origin = carried[item]
                if not origin or not root or origin.container == root then
                    pending.revoked = true; cleanup(pending); return false
                end
                local source = origin.container
                local action = Transfers.newGuardedBatch(player, {
                    item=item, source=source, destination=root,
                    eligible=function(value)
                        local _, current = Inventory.carriedItemOrigins(player)
                        return value == item and current[item] ~= nil and current[item].container == source
                            and Inventory.containsDirect(source, item)
                    end,
                }, function() return nil end, mayContinue)
                if not action then pending.revoked = true; cleanup(pending); return false end
                preparations[#preparations + 1] = action
            end
        end
    end
    pending.preparations = preparations

    if job.removePatch then
        pending.removeAction = createRemoveAction(player, job, pending)
        pending.actions[#pending.actions + 1] = pending.removeAction
    else
        pending.repairAction = createRepairAction(player, job, pending, false)
        pending.actions[#pending.actions + 1] = pending.repairAction
    end

    for _, action in ipairs(preparations) do
        local ok, attempted, result = pcall(Transfers.enqueue, action, mayContinue)
        if not ok or not attempted or (result == false or (result == nil and Transfers.isPending(player, action) ~= true)) then
            pending.revoked = true; cleanup(pending); return false
        end
    end
    local ok, result = pcall(ISTimedActionQueue.add, pending.actions[1])
    local accepted = ok and result ~= false
    if accepted and type(ISTimedActionQueue.hasAction) == "function" then
        local checkOk, queued = pcall(ISTimedActionQueue.hasAction, pending.actions[1])
        accepted = checkOk and (queued or pending.actions[1].started == true)
    end
    if not accepted then pending.reason = "initial-enqueue-rejected"; cleanup(pending); return false end
    return true
end

ModelusRemovePatch = ISRemovePatch:derive("ModelusAutoRemovePatch")
function ModelusRemovePatch:isValidStart()
    return protectedAction(false, function()
        return not Auto.suspended and validBeforeRemoval(self.modelusJob) and ISRemovePatch.isValid(self)
    end)
end
function ModelusRemovePatch:isValid()
    return protectedAction(false, function()
        return not Auto.suspended and validBeforeRemoval(self.modelusJob) and ISRemovePatch.isValid(self)
    end)
end
function ModelusRemovePatch:start()
    if not protectedAction(false, function()
        return not Auto.suspended and validBeforeRemoval(self.modelusJob)
    end) then cleanup(self.modelusPending); self:forceStop(); return end
    protectedAction(nil, function() ISRemovePatch.start(self) end)
end
function ModelusRemovePatch:complete()
    local pending = self.modelusPending
    if pending and self.modelusCompleteHandled then return self.modelusCompleteResult end
    local result = protectedAction(false, function()
        if Auto.suspended then return false end
        if Auto.pending ~= pending or not jobStillWorn(self.modelusJob) then cleanup(pending); return false end
        if not validBeforeRemoval(self.modelusJob) then cleanup(pending); return false end
        local completed = ISRemovePatch.complete(self)
        traceJobState(self.modelusJob, "after-remove", pending.transaction, completed)
        traceResource(self.modelusJob, pending.transaction, "after-remove", "fabric", self.modelusJob.fabric)
        if completed ~= false then
            pending.acceptedCompletion = true
            pending.removalCompleted = true
            local repair = createRepairAction(self.character, self.modelusJob, pending, false)
            if not submitContinuation(pending, repair,
                    function() return validRepair(self.modelusJob, false, self.modelusJob.fabric, self.modelusJob.thread) end,
                    "repair") then return false end
        else
            cleanup(pending)
        end
        return completed
    end)
    if pending and not Auto.suspended then self.modelusCompleteHandled, self.modelusCompleteResult = true, result end
    return result
end
function ModelusRemovePatch:forceCancel()
    cleanup(self.modelusPending)
end
function ModelusRemovePatch:stop()
    protectedAction(nil, function() ISRemovePatch.stop(self) end)
    cleanup(self.modelusPending)
end
function ModelusRemovePatch:perform()
    protectedAction(nil, function() ISRemovePatch.perform(self) end)
end

ModelusRepairClothing = ISRepairClothing:derive("ModelusAutoRepairClothing")
function ModelusRepairClothing:isValidStart()
    return protectedAction(false, function()
        return not Auto.suspended and validRepair(self.modelusJob, self.modelusFallback,
            self.fabric, self.thread) and ISRepairClothing.isValid(self)
    end)
end
function ModelusRepairClothing:isValid()
    return protectedAction(false, function()
        return not Auto.suspended and validRepair(self.modelusJob, self.modelusFallback,
            self.fabric, self.thread) and ISRepairClothing.isValid(self)
    end)
end
function ModelusRepairClothing:start()
    if not protectedAction(false, function()
        return not Auto.suspended and validRepair(self.modelusJob, self.modelusFallback,
            self.fabric, self.thread)
    end) then cleanup(self.modelusPending); self:forceStop(); return end
    protectedAction(nil, function() ISRepairClothing.start(self) end)
end
function ModelusRepairClothing:complete()
    local pending = self.modelusPending
    if pending and self.modelusCompleteHandled then return self.modelusCompleteResult end
    local result = protectedAction(false, function()
        if Auto.suspended then return false end
        if Auto.pending ~= pending or not jobStillWorn(self.modelusJob) then cleanup(pending); return false end
        if not validRepair(self.modelusJob, self.modelusFallback,
                self.fabric, self.thread) then cleanup(pending); return false end
        local completed = ISRepairClothing.complete(self)
        local phase = self.modelusFallback and "after-fallback" or "after-repair"
        traceJobState(self.modelusJob, phase, pending.transaction, completed)
        traceResource(self.modelusJob, pending.transaction, phase, "fabric", self.fabric)
        traceResource(self.modelusJob, pending.transaction, phase, "thread", self.thread)
        traceResource(self.modelusJob, pending.transaction, phase, "needle", self.needle)
        if completed == false then cleanup(pending); return false end
        pending.acceptedCompletion = true
        local job = self.modelusJob
        local clothing, part = job.target.clothing, job.target.part
        local needsFallback = not self.modelusFallback and job.removePatch and job.restoreFallback
            and jobStillWorn(job) and clothing:getVisual():getHole(part) == 0
            and clothing:getPatchType(part) == nil
            and resourceSetAvailable(self.character, job.secondFabric, job.secondThread,
                job.needle, job.material.fabricType)
        if needsFallback then
            local fallback = createRepairAction(self.character, job, pending, true)
            if not submitContinuation(pending, fallback,
                    function() return validRepair(job, true, job.secondFabric, job.secondThread) end,
                    "fallback") then return false end
        else
            cleanup(pending)
        end
        return completed
    end)
    if pending and not Auto.suspended then self.modelusCompleteHandled, self.modelusCompleteResult = true, result end
    return result
end
function ModelusRepairClothing:forceCancel()
    cleanup(self.modelusPending)
end
function ModelusRepairClothing:stop()
    protectedAction(nil, function() ISRepairClothing.stop(self) end)
    cleanup(self.modelusPending)
end
function ModelusRepairClothing:perform()
    protectedAction(nil, function() ISRepairClothing.perform(self) end)
end

local function playerCanAct(player)
    if not player or player:getPlayerNum() ~= 0 or player:isDead() or player:isAsleep()
            or player:isMoving() or player:isAttacking() or player:getVehicle() then return false end
    local okStrafing, strafing = pcall(function() return player:isStrafing() end)
    local okAiming, aiming = pcall(function() return player:isAiming() end)
    local okDragging, dragging = pcall(function() return player:isDraggingCorpse() end)
    return not (okStrafing and strafing) and not (okAiming and aiming)
        and not (okDragging and dragging)
end

local function hasPendingAction(pending)
    for _, action in ipairs(pending.preparations or {}) do
        if Transfers.isPending(pending.player, action) ~= false then return true end
    end
    for index = 1, #pending.actions do
        if ISTimedActionQueue.hasAction(pending.actions[index]) then return true end
    end
    return false
end

local function traceGate(player, reason)
    local playerId = "unknown"
    if player then
        local ok, value = pcall(Trace.id, player)
        if ok then playerId = tostring(value) end
    end
    local signature = reason .. ":" .. playerId
    if signature ~= lastTraceGate then
        Trace.emit("tailoring.gate", { reason=reason, player=player })
        lastTraceGate = signature
    end
end

local function safeUpdate(player)
    local gate = Auto.suspended and "suspended" or (not player and "player-unavailable")
        or (player and player:getPlayerNum() ~= 0 and "nonlocal-player")
    if gate then
        traceGate(player, gate)
        return
    end
    if Auto.pending then
        local pending = Auto.pending
        if pending.player == player and not pending.removalCompleted and not RestWork.isSeated(player) then
            pending.revoked = true
            Auto.ticks = 0
        end
        if pending.player == player and not hasPendingAction(pending)
                and not ISTimedActionQueue.isPlayerDoingAction(player) then
            cleanup(pending)
            Auto.ticks = 0
        end
        traceGate(player, "pending-job")
        return
    end
    if TidyRuntime and TidyRuntime.installed and TidyRuntime.transactions
            and TidyRuntime.transactions[player] then
        traceGate(player, "tidy-transaction")
        return
    end

    if not RestWork.canStart(player) then Auto.ticks = 0; return end
    Auto.ticks = Auto.ticks + 1
    if Auto.ticks < Auto.POLL_INTERVAL then return end
    Auto.ticks = 0
    if not playerCanAct(player) then traceGate(player, "player-unavailable"); return end
    if not localActionQueueEmpty(player) then traceGate(player, "busy-queue"); return end
    lastTraceGate = nil

    local targets = Auto.collectTargets(player)
    local resources = Auto.collectResources(player)
    local candidates = Auto.buildCandidates(player, targets, resources)
    local materialTotal, cotton, denim, leather = diagnosticMaterialCounts(resources)
    emitDiagnostic("tailoring.poll", { resetStandalone=true, targets=diagnosticCount(targets),
        materials=materialTotal, cotton=cotton, denim=denim, leather=leather,
        threads=diagnosticCount(resources and resources.threads),
        needles=diagnosticCount(resources and resources.needles),
        candidates=diagnosticCount(candidates) })
    local candidate = Policy.chooseNext(candidates)
    if candidate then
        candidate.player = player
        candidate.reservationItems = { candidate.fabric, candidate.thread, candidate.needle }
        if candidate.secondFabric then candidate.reservationItems[#candidate.reservationItems + 1] = candidate.secondFabric end
        if candidate.secondThread then candidate.reservationItems[#candidate.reservationItems + 1] = candidate.secondThread end
        emitDiagnostic("tailoring.job", { job=safeTraceId(candidate), phase="selected", target=candidate.target.clothing,
            item=candidate.target.clothing,
            part=candidate.target.part, partIndex=candidate.target.partIndex, fabric=candidate.fabric,
            thread=candidate.thread, needle=candidate.needle, priority=candidate.priority,
            removePatch=candidate.removePatch, repairHole=candidate.repairHole,
            fullRestore=candidate.fullRestore, restoreFallback=candidate.restoreFallback,
            materialType=candidate.material and candidate.material.fabricType })
        traceJobState(candidate, "selected", nil)
        traceResource(candidate, nil, "selected", "fabric", candidate.fabric)
        traceResource(candidate, nil, "selected", "thread", candidate.thread)
        traceResource(candidate, nil, "selected", "needle", candidate.needle)
        if candidate.secondFabric then traceResource(candidate, nil, "selected", "second-fabric", candidate.secondFabric) end
        if candidate.secondThread then traceResource(candidate, nil, "selected", "second-thread", candidate.secondThread) end
        if TidyRuntime and TidyRuntime.installed then
            TidyRuntime.withOperation(player, "tailoring", candidate.target.clothing, nil,
                queueJob, player, candidate)
        else
            queueJob(player, candidate)
        end
    end
end

function Auto.onPlayerUpdate(player)
    local ok, err = pcall(safeUpdate, player)
    if not ok then fail(err) end
end

function Auto.onGameStart()
    Auto.ticks = 0
    Auto.pending = nil
    Auto.suspended = false
    Trace.emit("install", { tailoring="ready", optionalRuntime=tidyOk and "loaded" or "unavailable",
        runtimeInstalled=TidyRuntime and TidyRuntime.installed == true,
        globalRuntime=TidyRuntime ~= nil and TidyRuntime == ModelusAutoTidyRuntime })
end

Events.OnPlayerUpdate.Add(Auto.onPlayerUpdate)
Events.OnGameStart.Add(Auto.onGameStart)

return Auto
