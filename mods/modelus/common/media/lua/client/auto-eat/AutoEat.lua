-- AutoEat.lua
-- Automatically eats prepared meals when hungry enough.
-- Selection policy (STRICT): item must be cooked, prepared by keyword, or an exact ready-food exception.
--   Chips are eligible only as lower-priority backups; Base.Fries is normal ready food.
--   Prepared items: isCooked()==true OR name/type matches a PREPARED_KEYWORDS entry.
--   Blocked: raw ingredients, spices, condiments, rotten, known poison,
--            dangerous-uncooked, items matching RAW_INGREDIENT_PATTERNS.
-- Partial consumption is used when hunger is only moderate.
-- Hook: Events.OnPlayerUpdate (polling), throttled.
-- Scope: client only.

local traceOk, Trace = pcall(require, "auto-eat/AutoEatDiagnostics")
local function trace(method, ...)
    if not traceOk or type(Trace) ~= "table" then return end
    local args = { ... }
    local ok, value = pcall(function()
        local fn = Trace[method]
        if type(fn) == "function" then return fn(unpack(args)) end
    end)
    if ok then return value end
end

-- ---------------------------------------------------------------------------
-- Module table
-- ---------------------------------------------------------------------------

AutoEat = AutoEat or {}
AutoEat.trace = trace

require "auto-eat/AutoEatCans"
require "ISUI/ISInventoryPaneContextMenu"

-- B42 hunger is a normalized stat in [0, 1]. Higher means hungrier.
AutoEat.HUNGER_THRESHOLD = 0.25

-- When hunger >= this, eat a full portion; otherwise eat a conservative 50%.
AutoEat.FULL_EAT_THRESHOLD = 0.60

-- Ticks between polls (~3 seconds at 60fps).
AutoEat.POLL_INTERVAL = 180

-- Internal tick counter.
AutoEat._tick = 0

-- ---------------------------------------------------------------------------
-- Block-lists: raw ingredients and condiments
-- ---------------------------------------------------------------------------

--- Substrings matched against the lowercased full item type.
--- Any match → item is a raw/base ingredient and is BLOCKED
--- (unless overridden by isCooked()==true at the very end of the filter).
local RAW_INGREDIENT_PATTERNS = {
    -- Vegetables / fruit (raw)
    "potato", "tomato", "carrot", "onion", "cabbage", "corn", "leek",
    "broccoli", "lettuce", "mushroom", "strawberry", "raspberry", "blackberry",
    "blueberry", "cherry", "pear", "plum",
    -- Raw meat / fish
    "rawmeat", "raw_meat", "chickenraw", "beefraw", "porkraw", "lambraw",
    "fishraw", "rabbit", "squirrel", "venison",
    -- Dry staples
    "flour", "rice", "pasta", "driedpasta", "driedrice",
    "sugar", "salt", "pepper",
    -- Eggs (raw state)
    "egg",
    -- Cooking fats
    "butter", "oliveoil",
    -- Yeast / raw dough
    "yeast", "dough",
}

--- Full item types that are condiments/spices — always blocked.
local CONDIMENT_TYPES = {
    ["Base.Salt"]             = true,
    ["Base.Pepper"]           = true,
    ["Base.HotSauce"]         = true,
    ["Base.Ketchup"]          = true,
    ["Base.Mustard"]          = true,
    ["Base.Mayonnaise"]       = true,
    ["Base.BarbequeSource"]   = true,
}

--- Returns true when the lowercased full type matches a raw-ingredient pattern.
local function isRawIngredientType(ftl)
    for _, pat in ipairs(RAW_INGREDIENT_PATTERNS) do
        if ftl:find(pat, 1, true) then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Allow-list: prepared / cooked meal keywords
-- ---------------------------------------------------------------------------

--- An item MUST match at least one of these (in name or full type, lowercased)
--- OR be flagged isCooked()==true to pass the prepared-food gate.
local PREPARED_KEYWORDS = {
    -- Dish types
    "soup", "stew", "bowl", "sandwich", "salad", "meal",
    "roast", "baked", "fried", "grilled", "boiled", "scrambled",
    "omelet", "omelette", "pie", "casserole",
    -- Prepared starches. Keep generic "pasta" out: dry pasta is an ingredient.
    "noodle", "spaghetti", "lasagna", "macaroni", "porridge", "oatmeal", "cereal",
    -- Prepared proteins / assembled items
    "burger", "hotdog", "pizza", "taco", "burrito", "wrap",
    "steak", "chop", "fillet", "curry", "chilli", "chili",
    -- Generic cooked markers in type names
    "cooked", "prepared",
    -- Bread products (baked)
    "bread", "toast", "muffin", "biscuit", "cracker",
    -- Canned / processed ready-to-eat
    "canned", "tinned",
}

--- Returns true when name/type suggests a prepared meal.
local function isPreparedKeyword(name, ft)
    local combined = (name .. " " .. ft):lower()
    for _, kw in ipairs(PREPARED_KEYWORDS) do
        if combined:find(kw, 1, true) then
            return true
        end
    end
    return false
end

-- Exact ready-food exceptions: chips are backups; boxed fries are normal food.
local EXPLICIT_READY_FOOD_PRIORITY = {
    ["Base.Crisps"] = 0,
    ["Base.Crisps2"] = 0,
    ["Base.Crisps3"] = 0,
    ["Base.Crisps4"] = 0,
    ["Base.Fries"] = 1,
}

-- ---------------------------------------------------------------------------
-- Selection logic
-- ---------------------------------------------------------------------------

--- STRICT filter: item must pass ALL rejection checks AND the prepared-meal gate.
local Numbers = require "modelus-core/Numbers"
local SHELF_STABLE_SENTINEL = 1000000000
local READY_SHELF_STABLE_TYPES = {}
for _, suffix in ipairs({
    "BeefJerky", "DehydratedMeatStick", "DriedApricots", "GranolaBar", "Peanuts", "PorkRinds", "Pretzel", "TortillaChips",
    "ChocoCakes", "CinnamonRoll", "CookieChocolateChip", "CookieJelly", "CookiesChocolate", "CookiesSugar",
    "CrispyRiceSquare", "HiHis", "Plonkies", "QuaggaCakes", "ScoutCookies", "SnoGlobes",
    "Chocolate", "ChocolateCoveredCoffeeBeans", "Chocolate_Butterchunkers", "Chocolate_Candy", "Chocolate_Crackle",
    "Chocolate_Deux", "Chocolate_GalacticDairy", "Chocolate_HeartBox", "Chocolate_RoysPBPucks", "Chocolate_Smirkers", "Chocolate_SnikSnak",
    "Allsorts", "CandyCaramels", "CandyCorn", "CandyFruitSlices", "CandyGummyfish", "CandyMolasses",
    "CandyNovapops", "GummyBears", "GummyWorms", "HardCandies", "JellyBeans", "Jujubes", "LicoriceBlack",
    "LicoriceRed", "Lollipop", "MintCandy", "Modjeska", "Peppermint", "RockCandy",
}) do
    READY_SHELF_STABLE_TYPES["Base." .. suffix] = true
end
local DRY_INGREDIENT_TYPES = { ["Base.Macaroni"] = true, ["Base.Pasta"] = true, ["Base.Ramen"] = true }

local function foodShelfLife(item)
    local ok, value = pcall(function() return item:getOffAgeMax() end)
    if not ok or not Numbers.isFinite(value) then return "unknown" end
    if value == SHELF_STABLE_SENTINEL then return "shelf_stable" end
    if value >= 0 and value < SHELF_STABLE_SENTINEL then return "perishable" end
    return "unknown"
end

function AutoEat.isAllowedFood(item, player, expectedCannedOutputType)
    if not item then return false end

    -- Must be a Food instance.
    local ok1, isFood = pcall(function() return instanceof(item, "Food") end)
    if not (ok1 and isFood) then return false end

    -- A sealed food item cannot be eaten, even if its script type resembles food.
    local okScript, scriptItem = pcall(function() return item:getScriptItem() end)
    if okScript and scriptItem then
        local okCantEat, cantEat = pcall(function() return scriptItem:isCantEat() end)
        if okCantEat and cantEat then return false end
    end

    -- Must reduce hunger (PZ: negative hunger value quenches hunger).
    local ok2, hunger = pcall(function() return item:getHungChange() end)
    if not ok2 then return false end
    if not hunger or hunger >= 0 then return false end

    -- Exclude spices (API check).
    local ok3, isSpice = pcall(function() return item:isSpice() end)
    if ok3 and isSpice then return false end

    -- Exclude condiments by full type.
    local ft = ""
    pcall(function() ft = item:getFullType() end)
    if CONDIMENT_TYPES[ft] then return false end

    -- Exclude rotten food.
    local ok4, rotten = pcall(function() return item:isRotten() end)
    if ok4 and rotten then return false end

    -- Exclude known poisons.
    if player then
        local ok5, poison = pcall(function() return player:isKnownPoison(item) end)
        if ok5 and poison then return false end
    end

    -- Exclude dangerous-uncooked items that are not cooked.
    local ok6, dangerous = pcall(function() return item:isbDangerousUncooked() end)
    local okC, cooked    = pcall(function() return item:isCooked() end)
    if ok6 and dangerous then
        if not (okC and cooked) then return false end
    end

    if DRY_INGREDIENT_TYPES[ft] then return false end
    local readyShelfStable = READY_SHELF_STABLE_TYPES[ft] and foodShelfLife(item) == "shelf_stable"
    local name = ""
    pcall(function() name = item:getName() end)

    -- Exclude raw ingredient types unless the item is explicitly cooked or its
    -- name/type clearly describes a prepared dish. This allows transformed foods
    -- like TomatoSoup/PastaBowl while still blocking Base.Tomato/Base.Pasta.
    local ftl = ft:lower()
    local expectedCannedOutput = expectedCannedOutputType == ft
    if isRawIngredientType(ftl) and not expectedCannedOutput then
        if not readyShelfStable and not (okC and cooked) and not isPreparedKeyword(name, ft) then return false end
    end

    -- -----------------------------------------------------------------------
    -- PREPARED-FOOD GATE (strict positive check):
    -- Item must be either (a) isCooked()==true, (b) name/type matches a
    -- prepared-meal keyword, or (c) has an exact ready-food exception. Other
    -- items that pass all rejection checks but match none remain blocked.
    -- -----------------------------------------------------------------------
    local isCookedItem = okC and cooked
    if not expectedCannedOutput and not readyShelfStable and not isCookedItem and not isPreparedKeyword(name, ft)
            and EXPLICIT_READY_FOOD_PRIORITY[ft] == nil then
        return false
    end

    return true
end

--- Score a food item; higher = more preferred.
--- Scoring only differentiates among already-allowed items.
function AutoEat.scoreFood(item)
    local score = 0

    -- Base: more filling = higher score.
    local hungerVal = 0
    pcall(function() hungerVal = -(item:getHungChange()) end)
    score = score + hungerVal * 10

    -- Bonus for prepared-meal keyword in name/type.
    local name = ""
    local ft   = ""
    pcall(function() name = item:getName() end)
    pcall(function() ft   = item:getFullType() end)
    if isPreparedKeyword(name, ft) then
        score = score + 500
    end

    -- Bonus for isCooked().
    local ok, cooked = pcall(function() return item:isCooked() end)
    if ok and cooked then score = score + 200 end

    return score
end

-- ---------------------------------------------------------------------------
-- Recursive inventory collection
-- ---------------------------------------------------------------------------

--- Recursively collect all Food instances from `container` into Lua table `out`.
--- Mirrors the WeightReducer pattern: getItems() + IsInventoryContainer() recurse.
local Inventory = require "modelus-core/Inventory"
local function collectFoodItems(container, out)
    Inventory.walkGuarded(container, function(item)
        local isFood = false
        pcall(function() isFood = instanceof(item, "Food") end)
        if isFood then out[#out + 1] = item end
    end)
end

--- Find the best prepared food in player inventory (full recursive search).
function AutoEat.findBestFood(player)
    local inv
    local ok = pcall(function() inv = player:getInventory() end)
    if not ok or not inv then return nil, "inventory_unavailable" end

    local candidates = {}
    collectFoodItems(inv, candidates)

    local best      = nil
    local bestScore = -math.huge
    local bestPriority = -math.huge
    for _, item in ipairs(candidates) do
        if AutoEat.isAllowedFood(item, player) then
            local score = AutoEat.scoreFood(item)
            local fullType = ""
            pcall(function() fullType = item:getFullType() end)
            local priority = EXPLICIT_READY_FOOD_PRIORITY[fullType] == 0 and 0
                or (foodShelfLife(item) == "perishable" and 2 or 1)
            if priority > bestPriority or (priority == bestPriority and score > bestScore) then
                bestScore = score
                bestPriority = priority
                best = item
            end
        end
    end
    return best, best and "selected" or (#candidates == 0 and "no_food" or "no_eligible")
end

-- ---------------------------------------------------------------------------
-- Action dispatch
-- ---------------------------------------------------------------------------

--- Queue an eat action for `item`.
--- Uses a conservative portion (50%) when hunger is below FULL_EAT_THRESHOLD.
function AutoEat.queueEatAction(player, item, hunger)
    local fullness
    local okFullness = pcall(function()
        fullness = player:getMoodles():getMoodleLevel(MoodleType.FOOD_EATEN)
    end)
    if not okFullness or type(fullness) ~= "number" or fullness >= 3 then
        trace("dispatch", (not okFullness or type(fullness) ~= "number")
            and "fullness_unavailable" or "fullness_limit")
        return false
    end

    local portion = 1  -- full
    if hunger < AutoEat.FULL_EAT_THRESHOLD then
        portion = 0.5  -- conservative partial eat
    end

    local before = trace("before", player, item)
    local missing = false
    local ok = pcall(function()
        local eatItem = ISInventoryPaneContextMenu and ISInventoryPaneContextMenu.eatItem
        if type(eatItem) ~= "function" then
            missing = true
            error("native eatItem callback unavailable")
        end
        eatItem(item, portion, player:getPlayerNum(), nil, nil)
    end)
    trace("after", player, item, before)
    if not ok then
        trace("dispatch", missing and "callback_missing" or "callback_exception")
        return false
    end
    trace("dispatch", "callback_returned")
    return true
end

-- ---------------------------------------------------------------------------
-- Poll handler
-- ---------------------------------------------------------------------------

local function onPlayerUpdate(player)
    if player:getPlayerNum() ~= 0 then return end

    trace("player", player)
    AutoEatCans.update(player)

    -- Throttle.
    AutoEat._tick = AutoEat._tick + 1
    if AutoEat._tick < AutoEat.POLL_INTERVAL then return end
    AutoEat._tick = 0
    trace("beginPoll")

    -- Check hunger (PZ: higher = hungrier).
    local hunger = 0
    local okH = pcall(function() hunger = player:getStats():get(CharacterStat.HUNGER) end)
    if not okH then trace("poll", player, "hunger_unavailable"); return end
    trace("reading", "hunger", hunger)
    if hunger <= AutoEat.HUNGER_THRESHOLD then trace("poll", player, "hunger_below"); return end

    local fullness
    local okFullness = pcall(function()
        fullness = player:getMoodles():getMoodleLevel(MoodleType.FOOD_EATEN)
    end)
    if okFullness then trace("reading", "fullness", fullness) end
    if not okFullness or type(fullness) ~= "number" or fullness >= 3 then
        trace("poll", player, (not okFullness or type(fullness) ~= "number")
            and "fullness_unavailable" or "fullness_limit")
        return
    end

    -- Only act when queue is idle.
    local okQ, busy = pcall(function()
        return ISTimedActionQueue.isPlayerDoingAction and ISTimedActionQueue.isPlayerDoingAction(player)
    end)
    if not okQ or busy then
        trace("poll", player, not okQ and "queue_unavailable" or "queue_busy")
        return
    end

    -- Skip during combat/movement.
    local okA, attacking = pcall(function() return player:isAttacking() end)
    local okS, strafing  = pcall(function() return player:isStrafing() end)
    local okR, running   = pcall(function() return player:isRunning() end)
    if (okA and attacking) or (okS and strafing) or (okR and running) then
        local function flag(ok, value)
            return not ok and "unavailable" or (value and "true" or "false")
        end
        trace("poll", player, "movement", "attack=" .. flag(okA, attacking)
            .. ";strafe=" .. flag(okS, strafing) .. ";run=" .. flag(okR, running))
        return
    end

    local item, selection = AutoEat.findBestFood(player)
    if not item then
        if AutoEatCans.queueBestCan(player, hunger) then
            trace("poll", player, selection)
            return
        end
        trace("poll", player, selection)
        return
    end

    local fullType
    pcall(function() fullType = item:getFullType() end)
    if type(fullType) ~= "string" or #fullType > 96
            or not fullType:match("^[%w_]+%.[%w_]+$") then fullType = "unavailable" end
    AutoEat.queueEatAction(player, item, hunger)
    trace("poll", player, "dispatch", "type=" .. fullType .. ";portion="
        .. (hunger < AutoEat.FULL_EAT_THRESHOLD and "0.5" or "1"))
end

-- ---------------------------------------------------------------------------
-- Event registration
-- ---------------------------------------------------------------------------

Events.OnPlayerUpdate.Add(onPlayerUpdate)
if Events.OnGameStart and Events.OnGameStart.Add then
    Events.OnGameStart.Add(function() trace("reset") end)
end
