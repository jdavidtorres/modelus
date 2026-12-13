local Diagnostics = require "modelus-core/Diagnostics"
local Varargs = require "modelus-core/Varargs"
local Inventory = require "modelus-core/Inventory"

WeightReducer = {}
WeightReducer.MULTIPLIER = 0.01
WeightReducer._updateTick = 0
WeightReducer.UPDATE_INTERVAL_TICKS = 30
WeightReducer.ITEMS = {}
WeightReducer._lookup = {}
WeightReducer._tracked = {}
WeightReducer._reportedExclusions = {}
WeightReducer._reconciling = false
WeightReducer._changedCount = 0
WeightReducer._initialScanPending = true

local function report(level, message)
    Diagnostics.log("WeightReducer", level, message)
end

local generatedOk = pcall(require, "weight-reducer/WeightReducerCatalog.generated")
if not generatedOk then generatedOk = pcall(require, "WeightReducerCatalog.generated") end
if generatedOk and WeightReducerCatalog_Generated and WeightReducerCatalog_Generated.ITEMS then
    WeightReducer.ITEMS = WeightReducerCatalog_Generated.ITEMS
    WeightReducer._lookup = WeightReducerCatalog_Generated._lookup or {}
    WeightReducer.ITEMS_BY_FAMILY = WeightReducerCatalog_Generated.ITEMS_BY_FAMILY
    WeightReducer.FUEL_DEPENDENT_TYPES = WeightReducerCatalog_Generated.FUEL_DEPENDENT_TYPES or {}
    local multiplier = WeightReducerCatalog_Generated.MULTIPLIER
    if type(multiplier) == "number" and multiplier > 0 and multiplier <= 1 then
        WeightReducer.MULTIPLIER = multiplier
    else
        report("ERROR", "Invalid catalog multiplier; retaining safe default 0.01")
    end
end
report("INFO", "Loaded catalog entries: " .. tostring(#WeightReducer.ITEMS))
if #WeightReducer.ITEMS == 0 then report("ERROR", "Empty or missing catalog; no reduction active") end

local function safeCall(object, method, ...)
    if not object then return false, nil end
    local args = {...}
    return pcall(function() return object[method](object, Varargs.unpack(args)) end)
end

local function readWeights(item)
    local okActual, actual = safeCall(item, "getActualWeight")
    local okWeight, weight = safeCall(item, "getWeight")
    if okActual and type(actual) == "number" and okWeight and type(weight) == "number" then
        return actual, weight
    end
end

local function writeWeights(item, actual, weight)
    local okActual = safeCall(item, "setActualWeight", actual)
    local okWeight = safeCall(item, "setWeight", weight)
    local a, w = readWeights(item)
    return okActual and okWeight and a and w
        and math.abs(a - actual) <= 0.00001 and math.abs(w - weight) <= 0.00001
end

local function markDirty(container)
    if container then safeCall(container, "setDrawDirty", true) end
end

local function itemFullType(item)
    local ok, fullType = safeCall(item, "getFullType")
    if ok and fullType then return tostring(fullType) end
    return "<unknown item>"
end

local function exclusion(item, fullType, reason)
    local key = tostring(fullType) .. ":" .. reason
    if not WeightReducer._reportedExclusions[key] then
        WeightReducer._reportedExclusions[key] = true
        report("INFO", "Excluded " .. tostring(fullType) .. ": " .. reason)
    end
end

local function isInstance(item, className)
    if not instanceof then return false, false end
    local ok, value = pcall(instanceof, item, className)
    return ok, ok and value == true
end

local function ensureFuelSupport()
    local loaded = pcall(require, "weight-reducer/WeightReducerFuel")
    if not loaded or type(WeightReducerFuel) ~= "table" or type(WeightReducerFuel.install) ~= "function" then
        return false
    end
    local ok, installed = pcall(WeightReducerFuel.install, WeightReducer)
    return ok and installed == true
end

local function eligibility(item)
    local okType, fullType = safeCall(item, "getFullType")
    if not okType or not fullType or not WeightReducer._lookup[fullType] then return false end
    if fullType == "Base.PropaneTank" then
        local checked, drainable = isInstance(item, "DrainableComboItem")
        if not checked or not drainable then
            exclusion(item, fullType, "DrainableComboItem")
            return false
        end
        local okFluid, fluidContainer = safeCall(item, "getFluidContainer")
        if not okFluid or fluidContainer then
            exclusion(item, fullType, "unexpected fluid component")
            return false
        end
        local state = Inventory.readDrainableActualWeight(item, 10, 5)
        if not state then
            exclusion(item, fullType, "unrecognized propane native weight")
            return false
        end
        if not WeightReducer._tracked[item] then
            local tolerated = math.abs(state.actual - state.vanilla) <= 0.00001
                or (not state.custom and math.abs(state.actual - state.vanilla * 0.01) <= 0.00001)
            if not tolerated then
                exclusion(item, fullType, "preexisting customWeight")
                return false
            end
        end
        return true
    end
    local classes = {
        {"HandWeapon", "HandWeapon"},
        {"Food", "Food"},
        {"DrainableComboItem", "DrainableComboItem"},
        {"InventoryContainer", "InventoryContainer"}
    }
    for _, entry in ipairs(classes) do
        local checked, matches = isInstance(item, entry[1])
        if not checked then exclusion(item, fullType, "class check failed: " .. entry[1]); return false end
        if matches then exclusion(item, fullType, entry[2]); return false end
    end
    local okCustom, custom = safeCall(item, "isCustomWeight")
    if not okCustom or type(custom) ~= "boolean" then
        exclusion(item, fullType, "customWeight check unavailable")
        return false
    end
    if custom and not WeightReducer._tracked[item] then
        exclusion(item, fullType, "preexisting customWeight")
        return false
    end
    local okFluid, fluidContainer = safeCall(item, "getFluidContainer")
    if not okFluid then
        exclusion(item, fullType, "fluid-container check unavailable")
        return false
    end
    if fluidContainer then
        local okAmount, amount = safeCall(fluidContainer, "getAmount")
        if not okAmount or type(amount) ~= "number" then
            exclusion(item, fullType, "fluid amount check unavailable")
            return false
        end
        if amount ~= amount or amount < 0 then
            exclusion(item, fullType, "invalid fluid amount")
            return false
        end
        if amount > 0 and fullType ~= "Base.PetrolCan" and fullType ~= "Base.JerryCan" then
            exclusion(item, fullType, "contains fluid")
            return false
        end
    end
    return true
end

function WeightReducer.applyItem(item)
    if not item or not eligibility(item) then return false end
    local okType, fullType = safeCall(item, "getFullType")
    fullType = okType and fullType or itemFullType(item)
    if fullType == "Base.PropaneTank" then
        local state = Inventory.readDrainableActualWeight(item, 10, 5)
        if not state then return false end
        local snapshot = WeightReducer._tracked[item]
        if snapshot and snapshot.kind == "propane" then
            local reduced = state.vanilla * WeightReducer.MULTIPLIER
            local isReduced = not state.custom and math.abs(state.actual - snapshot.lastReduced) <= 0.00001
            local isNative = math.abs(state.actual - state.vanilla) <= 0.00001
            if not isReduced and not isNative then
                report("ERROR", "Propane weight state changed outside owned reduction; relinquishing " .. fullType)
                WeightReducer._tracked[item] = nil
                return false
            end
            if isReduced then
                snapshot.verified = true
                if math.abs(state.actual - reduced) <= 0.00001 then
                    snapshot.lastReduced = reduced
                    return true
                end
                snapshot.lastReduced = reduced
                if Inventory.writeDrainableActualWeight(item, reduced, false) then
                    WeightReducer._changedCount = WeightReducer._changedCount + 1
                    markDirty(snapshot.container)
                    if snapshot.outerContainer ~= snapshot.container then markDirty(snapshot.outerContainer) end
                    return true
                end
                if Inventory.writeDrainableActualWeight(item, state.vanilla, snapshot.nativeCustom) then
                    snapshot.verified = true
                end
                return false
            end
            snapshot.nativeCustom = state.custom
            snapshot.lastReduced = reduced
            if Inventory.writeDrainableActualWeight(item, reduced, false) then
                snapshot.verified = true
                WeightReducer._changedCount = WeightReducer._changedCount + 1
                markDirty(snapshot.container)
                if snapshot.outerContainer ~= snapshot.container then markDirty(snapshot.outerContainer) end
                return true
            end
            if Inventory.writeDrainableActualWeight(item, state.vanilla, snapshot.nativeCustom) then
                snapshot.verified = true
            end
            return false
        end
        if not (math.abs(state.actual - state.vanilla) <= 0.00001
                or (not state.custom and math.abs(state.actual - state.vanilla * WeightReducer.MULTIPLIER) <= 0.00001)) then
            return false
        end
        local snapshot = { kind="propane", actual=state.actual, nativeCustom=state.custom,
            lastReduced=state.vanilla * WeightReducer.MULTIPLIER, container=nil, outerContainer=nil, verified=false }
        local okContainer, container = safeCall(item, "getContainer")
        if okContainer then snapshot.container = container end
        local okOuter, outer = safeCall(item, "getOutermostContainer")
        if okOuter then snapshot.outerContainer = outer end
        WeightReducer._tracked[item] = snapshot
        local reduced = state.vanilla * WeightReducer.MULTIPLIER
        if Inventory.writeDrainableActualWeight(item, reduced, false) then
            snapshot.verified = true
            WeightReducer._changedCount = WeightReducer._changedCount + 1
            markDirty(snapshot.container)
            if snapshot.outerContainer ~= snapshot.container then markDirty(snapshot.outerContainer) end
            return true
        end
        if not Inventory.writeDrainableActualWeight(item, state.vanilla, state.custom) then
            report("ERROR", "Propane apply and rollback failed for " .. fullType)
        end
        return false
    end
    if WeightReducer._tracked[item] then return WeightReducer._tracked[item].verified == true end
    local fullType = itemFullType(item)
    if WeightReducer.FUEL_DEPENDENT_TYPES and WeightReducer.FUEL_DEPENDENT_TYPES[fullType]
        and not ensureFuelSupport() then
        exclusion(item, fullType, "fuel duration support unavailable")
        return false
    end
    local actual, weight = readWeights(item)
    if not actual then report("ERROR", "Could not read weights for " .. itemFullType(item)); return false end
    local snapshot = { actual = actual, weight = weight, container = nil, outerContainer = nil, verified = false }
    local okContainer, container = safeCall(item, "getContainer")
    if okContainer then snapshot.container = container end
    local okOuter, outer = safeCall(item, "getOutermostContainer")
    if okOuter then snapshot.outerContainer = outer end
    WeightReducer._tracked[item] = snapshot
    if writeWeights(item, actual * WeightReducer.MULTIPLIER, weight * WeightReducer.MULTIPLIER) then
        WeightReducer._changedCount = WeightReducer._changedCount + 1
        markDirty(container)
        if okOuter and outer ~= container then markDirty(outer) end
        snapshot.verified = true
        return true
    end
    if not writeWeights(item, actual, weight) then
        report("ERROR", "Apply failed and rollback failed for " .. itemFullType(item) .. "; snapshot retained")
        return false
    end
    WeightReducer._tracked[item] = nil
    report("ERROR", "Weight setter verification failed for " .. itemFullType(item))
    return false
end

function WeightReducer.restoreItem(item)
    local snapshot = WeightReducer._tracked[item]
    if not snapshot then return true end
    local okType, fullType = safeCall(item, "getFullType")
    if okType and fullType == "Base.PropaneTank" and snapshot.kind == "propane" then
        local state = Inventory.readDrainableActualWeight(item, 10, 5)
        if not state then
            report("ERROR", "Could not read propane native state for " .. fullType .. "; snapshot retained")
            return false
        end
        if not Inventory.writeDrainableActualWeight(item, state.vanilla, snapshot.nativeCustom) then
            local partial = math.abs(state.actual - state.vanilla) <= 0.00001
                and not snapshot.nativeCustom
            if partial then
                report("ERROR", "Propane restore custom flag still needs retry for " .. fullType)
            else
                report("ERROR", "Could not restore propane " .. fullType .. "; snapshot retained")
            end
            return false
        end
        markDirty(snapshot.container)
        local okContainer, container = safeCall(item, "getContainer")
        if okContainer and container ~= snapshot.container then markDirty(container) end
        markDirty(snapshot.outerContainer)
        local okOuter, outer = safeCall(item, "getOutermostContainer")
        if okOuter and outer ~= snapshot.outerContainer then markDirty(outer) end
        WeightReducer._tracked[item] = nil
        return true
    end
    local okContainer, container = safeCall(item, "getContainer")
    local okOuter, outer = safeCall(item, "getOutermostContainer")
    if not writeWeights(item, snapshot.actual, snapshot.weight) then
        report("ERROR", "Could not restore " .. itemFullType(item) .. "; snapshot retained")
        return false
    end
    markDirty(snapshot.container)
    if okContainer and container ~= snapshot.container then markDirty(container) end
    markDirty(snapshot.outerContainer)
    if okOuter and outer ~= snapshot.outerContainer then markDirty(outer) end
    WeightReducer._tracked[item] = nil
    return true
end

local function visitInventory(inventory, playerInventory, visited)
    if not inventory or visited[inventory] then return end
    visited[inventory] = true
    local ok, items = safeCall(inventory, "getItems")
    if not ok or not items then return end
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item then
            if eligibility(item) then WeightReducer.applyItem(item) end
            local checkedContainer, isContainer = isInstance(item, "InventoryContainer")
            if checkedContainer and isContainer then
                local okNested, nested = safeCall(item, "getInventory")
                if okNested then visitInventory(nested, playerInventory, visited) end
            end
        end
    end
end

function WeightReducer.reconcile(player)
    if WeightReducer._reconciling or not player then return end
    WeightReducer._reconciling = true
    local ok, err = pcall(function()
        local okInv, playerInventory = safeCall(player, "getInventory")
        if not okInv or not playerInventory then return end
        for item, snapshot in pairs(WeightReducer._tracked) do
            local okContainer, outer = safeCall(item, "getOutermostContainer")
            if not snapshot.verified then
                WeightReducer.restoreItem(item)
            elseif not okContainer or outer ~= playerInventory then
                WeightReducer.restoreItem(item)
            end
        end
        visitInventory(playerInventory, playerInventory, {})
    end)
    WeightReducer._reconciling = false
    if not ok then report("ERROR", "Reconciliation failed: " .. tostring(err)) end
end

function WeightReducer.restoreAll()
    for item in pairs(WeightReducer._tracked) do WeightReducer.restoreItem(item) end
end

function WeightReducer.apply()
    local player
    if getPlayer then local ok, result = pcall(getPlayer); if ok then player = result end end
    if player then
        WeightReducer.reconcile(player)
        WeightReducer._initialScanPending = false
        if WeightReducer._changedCount > 0 then
            report("INFO", "Successfully changed instances: " .. tostring(WeightReducer._changedCount))
        else
            report("INFO", "No eligible carried instances changed during initial scan")
        end
    end
end

local function onPlayerUpdate(player)
    if not player then
        if getPlayer then local ok, result = pcall(getPlayer); if ok then player = result end end
        if not player then return end
    end
    local ok, playerNum = safeCall(player, "getPlayerNum")
    if not ok or playerNum ~= 0 then return end
    if WeightReducer._initialScanPending then
        WeightReducer._initialScanPending = false
        WeightReducer._updateTick = 0
        WeightReducer.reconcile(player)
        return
    end
    WeightReducer._updateTick = WeightReducer._updateTick + 1
    if WeightReducer._updateTick >= WeightReducer.UPDATE_INTERVAL_TICKS then
        WeightReducer._updateTick = 0
        WeightReducer.reconcile(player)
    end
end

local function onPlayerDeath(player)
    local ok, playerNum = safeCall(player, "getPlayerNum")
    if ok and playerNum == 0 then WeightReducer.restoreAll() end
end

Events.OnGameStart.Add(WeightReducer.apply)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
Events.OnPlayerDeath.Add(onPlayerDeath)
