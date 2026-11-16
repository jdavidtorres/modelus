-- AutoDrink.lua
-- Automatically drinks when thirst is high enough.
-- Selection policy: soda/juice/named drinks first, plain water as fallback.
-- Alcohol is excluded by default.
-- Hook: Events.OnPlayerUpdate (polling), throttled.
-- Scope: client only.

local CoreDiagnostics = require "modelus-core/Diagnostics"

local function logDebug(msg)
    return CoreDiagnostics.debug("AutoDrink", msg)
end

-- ---------------------------------------------------------------------------
-- Module table
-- ---------------------------------------------------------------------------

AutoDrink = AutoDrink or {}
require "ISUI/ISInventoryPaneContextMenu"

-- Normalized thirst level (0-1) at which auto-drink triggers. Higher = thirstier.
AutoDrink.THIRST_THRESHOLD = 0.1

-- Ticks between polls (~3 seconds at 60fps).
AutoDrink.POLL_INTERVAL = 180

-- Internal tick counter.
AutoDrink._tick = 0

-- ---------------------------------------------------------------------------
-- Selection logic
-- ---------------------------------------------------------------------------

--- Full item types that are considered alcohol and should be excluded.
local ALCOHOL_TYPES = {
    ["Base.Beer"]         = true,
    ["Base.Wine"]         = true,
    ["Base.Bourbon"]      = true,
    ["Base.Whiskey"]      = true,
    ["Base.Vodka"]        = true,
    ["Base.Rum"]          = true,
    ["Base.Tequila"]      = true,
    ["Base.Gin"]          = true,
    ["Base.Champagne"]    = true,
    ["Base.Martini"]      = true,
    ["Base.Scotch"]       = true,
    ["Base.Brandy"]       = true,
    ["Base.Moonshine"]    = true,
    ["Base.MouthWash"]    = true,
}

--- Priority tiers for drink selection.  Higher = preferred.
--- Tier 3: named sodas/juices (best hydration value, palatable).
--- Tier 2: any non-water, non-alcohol drink.
--- Tier 1: plain water (fallback).
local function drinkTier(item, primaryType, allWater)
    local ft = ""
    local ok = pcall(function() ft = item:getFullType() end)
    if not ok then return 0 end

    -- Exclude alcohol entirely.
    if ALCOHOL_TYPES[ft] then return 0 end

    if allWater then return 1 end

    local preferred = {
        "Coke", "Cola", "Soda", "Pop", "Juice", "Orange", "Apple", "Lemonade",
        "Energy", "Coffee", "Tea", "Milk", "Smoothie", "Shake",
    }
    local name = ""
    pcall(function() name = item:getName() end)
    local nameLow, ftLow, primaryLow = name:lower(), ft:lower(), (primaryType or ""):lower()
    for _, kw in ipairs(preferred) do
        if nameLow:find(kw:lower(), 1, true) or ftLow:find(kw:lower(), 1, true)
                or primaryLow:find(kw:lower(), 1, true) then
            return 3
        end
    end

    -- Tier 1: plain water = fallback tier.
    if ftLow:find("water", 1, true) or primaryLow:find("water", 1, true) then
        return 1
    end

    -- Tier 2: any other drinkable non-alcohol, non-water.
    return 2
end

local Numbers = require "modelus-core/Numbers"
local function finiteNumber(value)
    return Numbers.isFinite(value)
end

local function describeFluidDrink(item)
    local ok, result, hasComponent = pcall(function()
        local container = item:getFluidContainer()
        if not container then return nil, false end
        local amount, capacity = container:getAmount(), container:getCapacity()
        local properties = container:getProperties()
        local thirst = properties:getThirstChange()
        local beverage, alcoholic, hazardous, poisons, allWater
        beverage = container:isAllCategory(FluidCategory.Beverage)
        alcoholic = container:isCategory(FluidCategory.Alcoholic)
        hazardous = container:isCategory(FluidCategory.Hazardous)
        poisons = container:isCategory(FluidCategory.Poisons)
        allWater = container:isAllCategory(FluidCategory.Water)
        local empty, tainted, poisonous = container:isEmpty(), container:isTainted(), container:isPoisonous()
        local alcohol, poison, sickness = properties:getAlcohol(), properties:getPoison(),
            properties:getFoodSicknessChange()
        if type(empty) ~= "boolean" or empty or not finiteNumber(amount) or amount <= 0
                or not finiteNumber(capacity) or capacity <= 0 or amount > capacity or capacity > 3
                or container:canPlayerEmpty() ~= true
                or not finiteNumber(thirst) or thirst >= 0
                or type(beverage) ~= "boolean" or not beverage
                or type(alcoholic) ~= "boolean" or alcoholic
                or type(hazardous) ~= "boolean" or hazardous
                or type(poisons) ~= "boolean" or poisons
                or type(allWater) ~= "boolean"
                or type(tainted) ~= "boolean" or tainted
                or type(poisonous) ~= "boolean" or poisonous
                or not finiteNumber(alcohol) or alcohol > 0
                or not finiteNumber(poison) or poison > 0
                or not finiteNumber(sickness) or sickness > 0 then
            return nil, true
        end
        local primary = container:getPrimaryFluid()
        if not primary then return nil, true end
        local primaryType = primary:getFluidTypeString()
        if type(primaryType) ~= "string" then return nil, true end
        return { container = container, thirstChange = thirst, primaryType = primaryType, allWater = allWater }, true
    end)
    if not ok then return nil, true end
    return result, hasComponent
end

--- Returns true when the item is a valid drink candidate.
function AutoDrink.isAllowedDrink(item, player)
    if not item then return false end
    local fluid, hasFluid = describeFluidDrink(item)
    if hasFluid then
        if not fluid then return false end
        local tier = drinkTier(item, fluid.primaryType, fluid.allWater)
        if tier == 0 then return false end
        local okKnown, knownPoison = true, false
        if player then okKnown, knownPoison = pcall(function() return player:isKnownPoison(item) end) end
        return okKnown and not knownPoison
    end
    local ok1, isFood = pcall(function() return instanceof(item, "Food") end)
    if not (ok1 and isFood) then return false end

    -- Must have thirst-quench value (PZ convention: negative = quenches thirst).
    local ok2, thirst = pcall(function() return item:getThirstChange() end)
    if not ok2 then return false end
    if not thirst or thirst >= 0 then return false end

    -- Exclude alcohol (tier == 0).
    local tier = drinkTier(item)
    if tier == 0 then return false end

    -- Skip rotten items.
    local ok3, rotten = pcall(function() return item:isRotten() end)
    if ok3 and rotten then return false end

    -- Skip known poisons.
    if player then
        local ok4, poison = pcall(function() return player:isKnownPoison(item) end)
        if ok4 and poison then return false end
    end

    return true
end

--- Score a drink candidate; higher = more preferred.
function AutoDrink.scoreDrink(item)
    local fluid = describeFluidDrink(item)
    local tier = fluid and drinkTier(item, fluid.primaryType, fluid.allWater) or drinkTier(item)
    -- Secondary: absolute thirst reduction (more negative = more hydrating).
    local thirstVal = 0
    if fluid then thirstVal = -fluid.thirstChange
    else pcall(function() thirstVal = -(item:getThirstChange()) end) end
    return tier * 1000 + thirstVal
end

-- ---------------------------------------------------------------------------
-- Recursive inventory collection
-- ---------------------------------------------------------------------------

--- Recursively collect all Food instances from `container` into Lua table `out`.
--- Mirrors the WeightReducer pattern: getItems() + IsInventoryContainer() recurse.
local Inventory = require "modelus-core/Inventory"
local function collectDrinkItems(container, out)
    Inventory.walkGuarded(container, function(item)
        local isFood = false
        pcall(function() isFood = instanceof(item, "Food") end)
        local hasFluid = false
        pcall(function() hasFluid = item:getFluidContainer() ~= nil end)
        if isFood or hasFluid then out[#out + 1] = item end
    end)
end

--- Find the best drink in player inventory (full recursive search).
--- Returns the best item or nil.
function AutoDrink.findBestDrink(player)
    local inv
    local ok = pcall(function() inv = player:getInventory() end)
    if not ok or not inv then return nil end

    local candidates = {}
    collectDrinkItems(inv, candidates)

    local best      = nil
    local bestScore = -math.huge
    for _, item in ipairs(candidates) do
        if AutoDrink.isAllowedDrink(item, player) then
            local score = AutoDrink.scoreDrink(item)
            if score > bestScore then
                bestScore = score
                best = item
            end
        end
    end
    return best
end

-- ---------------------------------------------------------------------------
-- Action dispatch
-- ---------------------------------------------------------------------------

--- Queue a drink action for `item`.  Guards against missing B42 constructors.
local function queueDrinkAction(player, item)
    local fullness
    local okFullness = pcall(function()
        fullness = player:getMoodles():getMoodleLevel(MoodleType.FOOD_EATEN)
    end)
    if not okFullness or type(fullness) ~= "number" or fullness >= 3 then return false end
    local fluid, hasFluid = describeFluidDrink(item)
    if hasFluid and not fluid then return false end
    local ok, err = pcall(function()
        if hasFluid then
            local callback = ISInventoryPaneContextMenu and ISInventoryPaneContextMenu.onDrinkFluid
            if type(callback) ~= "function" then error("native onDrinkFluid callback unavailable") end
            callback(item, 1, player, nil, item)
        else
            if not AutoDrink.isAllowedDrink(item, player) then error("food drink no longer eligible") end
            local callback = ISInventoryPaneContextMenu and ISInventoryPaneContextMenu.eatItem
            if type(callback) ~= "function" then error("native eatItem callback unavailable") end
            callback(item, 1, player:getPlayerNum(), nil, nil)
        end
    end)
    if not ok then logDebug("native drink request failed: " .. tostring(err)); return false end
    return true
end

-- ---------------------------------------------------------------------------
-- Poll handler
-- ---------------------------------------------------------------------------

local function onPlayerUpdate(player)
    if player:getPlayerNum() ~= 0 then return end

    -- Throttle.
    AutoDrink._tick = AutoDrink._tick + 1
    if AutoDrink._tick < AutoDrink.POLL_INTERVAL then return end
    AutoDrink._tick = 0

    -- Check thirst (PZ: higher = thirstier).
    local thirst = 0
    local okT = pcall(function() thirst = player:getStats():get(CharacterStat.THIRST) end)
    if not okT then return end
    if thirst < AutoDrink.THIRST_THRESHOLD then return end

    -- Only act when queue is idle.
    local okQ, busy = pcall(function()
        return ISTimedActionQueue.isPlayerDoingAction and ISTimedActionQueue.isPlayerDoingAction(player)
    end)
    if not okQ or busy then
        logDebug("queue busy or check failed — skipping")
        return
    end

    -- Skip during combat/movement.
    local okA, attacking = pcall(function() return player:isAttacking() end)
    local okS, strafing  = pcall(function() return player:isStrafing() end)
    local okR, running   = pcall(function() return player:isRunning() end)
    if (okA and attacking) or (okS and strafing) or (okR and running) then
        logDebug("player in motion/combat — skipping")
        return
    end

    local item = AutoDrink.findBestDrink(player)
    if not item then
        logDebug("thirsty but no valid drink found")
        return
    end

    local fluid, hasFluid = describeFluidDrink(item)
    local fullType, itemId, source
    pcall(function()
        fullType = item:getFullType()
        itemId = item:getID()
        source = item:getContainer() == player:getInventory() and "root" or "carried"
    end)
    logDebug("selected drink type=" .. tostring(fullType) .. " id=" .. tostring(itemId)
        .. " source=" .. tostring(source) .. " kind=" .. (hasFluid and fluid and "fluid" or "food"))
    if queueDrinkAction(player, item) then
        logDebug("submitted native drink request type=" .. tostring(fullType) .. " kind="
            .. (hasFluid and fluid and "fluid" or "food"))
    end
end

-- ---------------------------------------------------------------------------
-- Event registration
-- ---------------------------------------------------------------------------

Events.OnPlayerUpdate.Add(onPlayerUpdate)
