if not setfenv then
    function setfenv(chunk, environment)
        local index = 1
        while true do
            local name = debug.getupvalue(chunk, index)
            if not name then break end
            if name == "_ENV" then debug.setupvalue(chunk, index, environment); break end
            index = index + 1
        end
        return chunk
    end
end

local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function list(values)
    return { size = function() return #values end,
        get = function(_, index) return values[index + 1] end }
end

local function makeFood(fullType, options)
    options = options or {}
    local food = {
        fullType = fullType,
        name = options.name or fullType,
        hunger = options.hunger == nil and -0.15 or options.hunger,
        cooked = options.cooked == true,
        cantEat = options.cantEat == true,
        spice = options.spice == true,
        rotten = options.rotten == true,
        dangerous = options.dangerous == true,
        isFood = options.isFood ~= false,
        poison = options.poison == true,
        container = options.container,
        shelfLife = options.shelfLife,
    }
    function food:getFullType() return self.fullType end
    function food:getName() return self.name end
    function food:getHungChange() return self.hunger end
    function food:getOffAgeMax() return self.shelfLife and self.shelfLife[2] or 1000000000 end
    function food:getScriptItem() return { isCantEat = function() return self.cantEat end } end
    function food:isSpice() return self.spice end
    function food:isRotten() return self.rotten end
    function food:isbDangerousUncooked() return self.dangerous end
    function food:isCooked() return self.cooked end
    function food:IsInventoryContainer() return self.container ~= nil end
    function food:getInventory() return self.container end
    return food
end

local function newScenario(options)
    options = options or {}
    local submitted, opened, callback, gameStart = {}, {}, nil, nil
    local queues = {}
    local environment
    environment = {
        AutoEat = {}, AutoEatCans = {},
        require = function(name)
            if name == "auto-eat/AutoEatDiagnostics" then
                if options.traceMissing then error("trace unavailable") end
                if options.traceThrows then return setmetatable({}, { __index = function() error("trace broken") end }) end
                if options.traceDisabled then return {} end
                local traceChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-eat/AutoEatDiagnostics.lua"))
                setfenv(traceChunk, environment)
                environment.traceModule = traceChunk()
                return environment.traceModule
            end
            assert(name == "auto-eat/AutoEatCans" or name == "ISUI/ISInventoryPaneContextMenu")
            return environment.AutoEatCans
        end,
        Events = { OnPlayerUpdate = { Add = function(fn) callback = fn end },
            OnGameStart = { Add = function(fn) gameStart = fn end } },
        instanceof = function(value, className)
            if className == "Food" then return value.isFood == true end
            if className == "InventoryContainer" then return value.container ~= nil end
            return false
        end,
        CharacterStat = { HUNGER = "hunger" },
        MoodleType = { FOOD_EATEN = "food-eaten" },
        ISTimedActionQueue = {
            queues = queues,
            add = function() end,
            isPlayerDoingAction = function()
                if options.queueThrows then error("private queue error") end
                return options.busy == true
            end,
        },
        AutoEatCans = {
            update = function() end,
            queueBestCan = function(player, hunger)
                opened[#opened + 1] = { player = player, hunger = hunger }
                return options.canResult == true
            end,
        },
        getDebug = function() error("trace must not read debug") end,
        diagnosticLines = {},
        print = function(line)
            if options.sinkThrows then error("private sink error") end
            environment.diagnosticLines[#environment.diagnosticLines + 1] = line
        end,
    }
    if not options.callbackMissing then
        environment.ISInventoryPaneContextMenu = { eatItem = function(item, portion, playerNum, recipe, percentage)
            if options.callbackThrows then error("native callback failure") end
            submitted[#submitted + 1] = { item = item, portion = portion, playerNum = playerNum,
                recipe = recipe, percentage = percentage }
            if options.queueAction then
                local queue = queues[options.player].queue
                queue[#queue + 1] = { Type = "ISEatFoodAction", item = item }
                if options.duplicateAction then
                    queue[#queue + 1] = { Type = "ISEatFoodAction", item = item }
                end
            end
        end }
    end
    setmetatable(environment, { __index = _G })
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-eat/AutoEat.lua"))
    setfenv(chunk, environment)
    chunk()

    local function container(items)
        local value = { getItems = function()
            if options.getItemsThrows then error("inventory getItems failure") end
            return {
                size = function()
                    if options.sizeThrows then error("inventory size failure") end
                    return #items
                end,
                get = function(_, index)
                    if options.getThrows and index == 0 then error("inventory get failure") end
                    return items[index + 1]
                end,
            }
        end }
        return value
    end
    local roots = options.items or {}
    local inventory = container(roots)
    local player = {
        getPlayerNum = function() return options.playerNum or 0 end,
        getInventory = function() if options.inventoryMissing then return nil end; return inventory end,
        getStats = function() return { get = function()
            if options.hungerThrows then error("private hunger error") end
            return options.hungerLevel == nil and 0.9 or options.hungerLevel
        end } end,
        getMoodles = function() return { getMoodleLevel = function()
            if options.fullnessThrows then error("private fullness error") end
            if options.fullnessSequence then
                options.fullnessReads = (options.fullnessReads or 0) + 1
                return options.fullnessSequence[options.fullnessReads] or 0
            end
            return options.fullness or 0
        end } end,
        isKnownPoison = function(_, item) return item.poison end,
        isAttacking = function() return options.attacking == true end,
        isStrafing = function() return options.strafing == true end,
        isRunning = function() return options.running == true end,
    }
    options.player = player
    queues[player] = { queue = {} }
    if options.readerThrows then
        setmetatable(queues, { __index = function() error("private reader error") end })
        queues[player] = nil
    end
    function inventory:containsRecursive(item)
        for _, entry in ipairs(roots) do if entry == item then return true end end
        return false
    end
    local function poll(count)
        for _ = 1, count do callback(player) end
    end
    return { AutoEat = environment.AutoEat, player = player, queued = submitted, submitted = submitted,
        opened = opened, poll = poll, select = function() return environment.AutoEat.findBestFood(player) end,
        allowed = function(food) return environment.AutoEat.isAllowedFood(food, player) end,
        score = function(food) return environment.AutoEat.scoreFood(food) end,
        diagnosticLines = environment.diagnosticLines, queues = queues, reset = gameStart,
        trace = environment.traceModule,
        pollAs = function(other, count) for _ = 1, count do callback(other) end end }
end

local CHIP_TYPES = { "Base.Crisps", "Base.Crisps2", "Base.Crisps3", "Base.Crisps4" }

local function test_bagged_variants_are_allowed()
    for _, fullType in ipairs(CHIP_TYPES) do
        local chip = makeFood(fullType, { name = "Chips" })
        local scenario = newScenario({ items = { chip } })
        expect(scenario.allowed(chip), fullType .. " is eligible")
        expect(scenario.select() == chip, fullType .. " is selected")
    end
end

local function test_chips_queue_native_portions()
    for _, fullType in ipairs(CHIP_TYPES) do
        for _, boundary in ipairs({ { 0.50, 0.5 }, { 0.60, 1 } }) do
            local chip = makeFood(fullType, { name = "Chips" })
            local scenario = newScenario({ items = { chip }, hungerLevel = boundary[1] })
            scenario.poll(180)
            local action = scenario.queued[1]
            expect(#scenario.queued == 1 and action.item == chip and action.playerNum == 0,
                fullType .. " submits exact item and player number at " .. boundary[1])
            expect(action.portion == boundary[2] and action.recipe == nil and action.percentage == nil,
                fullType .. " forwards native portion and trailing arguments")
            expect(#scenario.opened == 0, fullType .. " does not open a can")
        end
    end
end

local function test_native_dispatch_refusals_and_nested_identity()
    for _, hunger in ipairs({ 0.50, 0.599, 0.60, 1 }) do
        local food = makeFood("Base.Crisps", { name = "Chips" })
        local inner = { getItems = function() return list({ food }) end }
        local bag = makeFood("Base.InnerBag", { isFood = false, container = inner })
        local outer = { getItems = function() return list({ bag }) end }
        local backpack = makeFood("Base.Backpack", { isFood = false, container = outer })
        local scenario = newScenario({ items = { backpack }, hungerLevel = hunger })
        scenario.poll(180)
        expect(#scenario.submitted == 1 and scenario.submitted[1].item == food,
            "nested item is forwarded unchanged at hunger " .. hunger)
        expect(scenario.submitted[1].portion == (hunger < 0.60 and 0.5 or 1),
            "nested item retains portion boundary at hunger " .. hunger)
    end
    for _, options in ipairs({ { fullness = 3 }, { callbackThrows = true }, { callbackMissing = true } }) do
        local scenario = newScenario({ items = { makeFood("Base.Crisps", { name = "Chips" }) },
            canResult = true, fullness = options.fullness, callbackThrows = options.callbackThrows,
            callbackMissing = options.callbackMissing, debug = options.callbackThrows })
        scenario.poll(180)
        expect(#scenario.submitted == 0 and #scenario.opened == 0,
            "fullness/callback failure refuses submission and canned opening")
        if options.callbackThrows then
            expect(#scenario.diagnosticLines > 0
                and scenario.diagnosticLines[#scenario.diagnosticLines]:find(
                    "dispatch=callback_exception", 1, true),
                "Auto Eat callback failure reaches the diagnostic sink without raw error")
        end
    end
    local direct = newScenario({ fullness = 3 })
    expect(not direct.AutoEat.queueEatAction(direct.player, makeFood("Base.Crisps"), 1),
        "dispatch-level fullness guard refuses direct callers")
    local secondGuard = newScenario({ items = { makeFood("Base.Crisps") }, fullnessSequence = { 0, 3 } })
    secondGuard.poll(180)
    expect(#secondGuard.submitted == 0 and secondGuard.diagnosticLines[1]:find("dispatch=fullness_limit", 1, true),
        "second fullness check refuses and reports the dispatch without opening a can")
end

local function test_native_inventory_read_failures_are_guarded()
    for _, failure in ipairs({"getItemsThrows", "sizeThrows", "getThrows"}) do
        local scenario = newScenario({ items = { makeFood("Base.Hotdog") }, [failure] = true })
        local ok, result = pcall(scenario.select)
        expect(ok and result == nil, "Auto Eat safely skips native inventory " .. failure)
    end
end

local function test_normal_food_always_beats_chips()
    local normalTypes = { "Base.Hotdog", "Base.PanFriedVegetables", "Base.CannedBologneseOpen", "Base.Fries" }
    for _, fullType in ipairs(normalTypes) do
        for _, reverse in ipairs({ false, true }) do
            local chip = makeFood("Base.Crisps", { name = "Prepared Meal", hunger = -100, cooked = true })
            local normal = makeFood(fullType, { name = fullType == "Base.Fries" and "Fries" or fullType,
                hunger = -0.2, cooked = fullType == "Base.PanFriedVegetables" })
            local items = reverse and { normal, chip } or { chip, normal }
            local scenario = newScenario({ items = items })
            expect(scenario.score(chip) > scenario.score(normal), fullType .. " fixture has larger chip score")
            expect(scenario.select() == normal, fullType .. " beats chips in either order")
        end
    end
end

local function test_fries_and_baked_types_keep_normal_priority()
    local fries = makeFood("Base.Fries", { name = "Fries", cooked = false, shelfLife = { 3, 5 } })
    local baked = makeFood("Base.TortillaChipsBaked", { cooked = false })
    local chips = makeFood("Base.Crisps", { name = "Chips" })
    expect(newScenario().allowed(fries), "boxed Fries allowed by exact type")
    expect(newScenario({ items = { chips, fries } }).select() == fries, "boxed Fries normal tier beats chips")
    expect(newScenario().allowed(baked), "already-keyword-eligible baked tortilla chips remain allowed")
    for _, fullType in ipairs({ "Base.FrenchFries", "Base.TatoDots" }) do
        expect(not newScenario().allowed(makeFood(fullType, { name = "Side", cooked = false })),
            fullType .. " raw form stays rejected")
        expect(newScenario().allowed(makeFood(fullType, { name = "Side", cooked = true })),
            fullType .. " cooked form remains allowed")
    end
    for _, fullType in ipairs({ "Base.Frozen_FrenchFries", "Base.Frozen_TatoDots" }) do
        expect(not newScenario().allowed(makeFood(fullType, { cantEat = true, name = "Fries" })),
            fullType .. " CantEat guard remains")
    end
end

local READY_SUFFIXES = {
        "BeefJerky", "DehydratedMeatStick", "DriedApricots", "GranolaBar", "Peanuts", "PorkRinds", "Pretzel", "TortillaChips",
        "ChocoCakes", "CinnamonRoll", "CookieChocolateChip", "CookieJelly", "CookiesChocolate", "CookiesSugar",
        "CrispyRiceSquare", "HiHis", "Plonkies", "QuaggaCakes", "ScoutCookies", "SnoGlobes",
        "Chocolate", "ChocolateCoveredCoffeeBeans", "Chocolate_Butterchunkers", "Chocolate_Candy", "Chocolate_Crackle",
        "Chocolate_Deux", "Chocolate_GalacticDairy", "Chocolate_HeartBox", "Chocolate_RoysPBPucks", "Chocolate_Smirkers", "Chocolate_SnikSnak",
        "Allsorts", "CandyCaramels", "CandyCorn", "CandyFruitSlices", "CandyGummyfish", "CandyMolasses", "CandyNovapops",
        "GummyBears", "GummyWorms", "HardCandies", "JellyBeans", "Jujubes", "LicoriceBlack", "LicoriceRed",
        "Lollipop", "MintCandy", "Modjeska", "Peppermint", "RockCandy",
}

local function test_curated_ready_food_admission()
    for _, fullType in ipairs({ "Base.CustomCrisps", "Base.ChocolateChips", "Base.Coffee2", "Base.CocoaPowder",
        "Base.PeanutButter", "Base.cheese_powdered", "Base.RicePaper", "Other.Chocolate" }) do
        expect(not newScenario().allowed(makeFood(fullType, { name = "Chips" })), fullType .. " remains excluded")
    end
    expect(#READY_SUFFIXES == 50, "catalogue contains all 50 planned entries")
    for _, suffix in ipairs(READY_SUFFIXES) do
        expect(newScenario().allowed(makeFood("Base." .. suffix, { name = "Neutral" })), suffix .. " admitted")
    end
    for _, case in ipairs({ {"Base.Macaroni", "Macaroni"}, {"Base.Pasta", "Spaghetti"},
        {"Base.Ramen", "Dry Ramen Noodles"}, {"Base.Ramen", "Droge Noodles"}, {"Base.Ramen", "Ramen"} }) do
        expect(not newScenario().allowed(makeFood(case[1], { name = case[2], shelfLife = { 0, 730 } })), "dry staple rejected")
        expect(not newScenario().allowed(makeFood(case[1], { name = case[2], cooked = true })), "dry staple rejected even when cooked")
    end
    for _, options in ipairs({ {rotten=true}, {poison=true}, {cantEat=true}, {spice=true}, {dangerous=true},
        {hunger=0}, {shelfLife={0, 5}} }) do
        options.name = "Neutral"
        expect(not newScenario().allowed(makeFood("Base.Chocolate", options)), "chocolate safety/lifetime rejected")
    end
    for _, bad in ipairs({ function() return nil end, function() error("unavailable") end }) do
        local food = makeFood("Base.Chocolate", { name = "Neutral" })
        food.getOffAgeMax = bad
        expect(not newScenario().allowed(food), "unknown lifetime does not admit chocolate")
    end
    expect(not newScenario().allowed(makeFood("Base.Rice", { cantEat = true })), "rice cantEat rejected")
    for _, fullType in ipairs({"Base.PastaBowl", "Base.RamenBowl"}) do
        expect(newScenario().allowed(makeFood(fullType, { cooked=true })), "cooked bowl accepted")
    end
    local renamed = makeFood("Base.Crisps", { name = "Prepared Meal" })
    local meal = makeFood("Base.Hotdog", { name = "Hotdog" })
    expect(newScenario({ items = { renamed, meal } }).select() == meal, "renaming a chip does not change backup tier")
end

local function test_installed_curated_definitions()
    local luaDir = os.getenv("MODELUS_VANILLA_LUA_DIR")
    if not luaDir or luaDir == "" then return end
    local mediaDir = assert(luaDir:match("^(.*)[/\\]lua[/\\]?$"), "native Lua directory must end in media/lua")
    local file = assert(io.open(mediaDir .. "/scripts/generated/items/food.txt", "r"), "native B42 food definitions unavailable")
    local source = file:read("*a")
    file:close()
    local definitions = {}
    for name, body in source:gmatch("item%s+([%w_]+)%s*{(.-)}") do
        definitions[name] = definitions[name] or {}
        definitions[name][#definitions[name] + 1] = body
    end
    local production = assert(io.open("mods/modelus/common/media/lua/client/auto-eat/AutoEat.lua", "r"))
    local code = production:read("*a")
    production:close()
    local section = assert(code:match("local READY_SHELF_STABLE_TYPES = {}(.-)local DRY_INGREDIENT_TYPES"))
    local actual, expected = {}, {}
    for suffix in section:gmatch('"([%w_]+)"') do
        expect(not actual[suffix], "production catalogue has no duplicate " .. suffix)
        actual[suffix] = true
    end
    for _, suffix in ipairs(READY_SUFFIXES) do
        expect(not expected[suffix], "planned catalogue has no duplicate " .. suffix)
        expected[suffix] = true
        expect(actual[suffix], "production catalogue includes " .. suffix)
        local matches = definitions[suffix] or {}
        expect(#matches == 1, "one native Base definition for " .. suffix)
        local body = matches[1]
        expect(body:match("ItemType%s*=%s*base:food%s*,") ~= nil, suffix .. " is native food")
        local hunger = tonumber(body:match("HungerChange%s*=%s*([%-%d%.]+)"))
        expect(hunger and hunger < 0, suffix .. " reduces hunger")
        expect(not body:match("DaysTotallyRotten%s*="), suffix .. " has no finite expiry in native definition")
        expect(not body:match("CantEat%s*=%s*true"), suffix .. " is not marked CantEat")
    end
    for suffix in pairs(actual) do
        expect(expected[suffix], "no unplanned production catalogue entry " .. suffix)
    end
end

local function test_perishability_priority()
    for _, reverse in ipairs({false, true}) do
        local fries = makeFood("Base.Fries", {name="Fries", hunger=-0.1, shelfLife={3,5}})
        local cereal = makeFood("Base.Cereal", {name="Cereal", hunger=-0.4})
        local scenario = newScenario({items=reverse and {fries,cereal} or {cereal,fries}})
        expect(scenario.score(cereal) > scenario.score(fries) and scenario.select() == fries, "perishable wins over score")
        local bag = makeFood("Base.Bag_NormalHikingBag", {isFood=false, container={getItems=function() return list({fries}) end}})
        expect(newScenario({items={cereal,bag}}).select() == fries, "nested perishable wins")
        fries.rotten = true
        expect(newScenario({items={fries,cereal}}).select() == cereal, "rotten perishable rejected")
    end
    for _, getter in ipairs({function() return nil end, function() return "5" end, function() return 0/0 end,
        function() return math.huge end, function() return -1 end, function() return 1000000001 end,
        function() error("unavailable") end}) do
        local unknown = makeFood("Base.Fries", {hunger=-100})
        unknown.getOffAgeMax = getter
        local fresh = makeFood("Base.Fries", {hunger=-0.1, shelfLife={3,5}})
        local scenario = newScenario({items={unknown,fresh}})
        expect(scenario.allowed(unknown) and scenario.select() == fresh, "unknown lifetime stays eligible but unpromoted")
    end
    for _, chipType in ipairs(CHIP_TYPES) do
        local tortilla = makeFood("Base.TortillaChips", {name="Neutral"})
        local chip = makeFood(chipType, {name="Prepared Meal", cooked=true, hunger=-100})
        expect(newScenario({items={chip,tortilla}}).select() == tortilla, "tortilla beats " .. chipType)
    end
    for _, lifetime in ipairs({{0,5}, {0,1000000000}}) do
        local a = makeFood("Base.Fries", {shelfLife=lifetime})
        local b = makeFood("Base.Fries", {shelfLife=lifetime})
        expect(newScenario({items={a,b}}).select() == a and newScenario({items={b,a}}).select() == b, "tier tie preserves order")
    end
    local a = makeFood("Base.Fries", {shelfLife={0,5}, hunger=-0.1})
    local b = makeFood("Base.Fries", {shelfLife={0,5}, hunger=-0.4})
    expect(newScenario({items={a,b}}).select() == b and newScenario({items={b,a}}).select() == b,
        "score decides perishable tier in either order")
    for _, expiry in ipairs({0, 999999999}) do
        local perishable = makeFood("Base.Fries", {shelfLife={0,expiry}, hunger=-0.1})
        local stable = makeFood("Base.Cereal", {hunger=-0.4})
        expect(newScenario({items={stable,perishable}}).select() == perishable, "finite expiry boundary is perishable")
    end
    for _, case in ipairs({{{}, "no_food"}, {{makeFood("Base.Potato", {name="Plain"})}, "no_eligible"},
        {{makeFood("Base.Fries")}, "selected"}}) do
        local _, reason = newScenario({items=case[1]}).select()
        expect(reason == case[2], "selection reason " .. case[2])
    end
    local scenario = newScenario()
    scenario.player.getInventory = function() error("unavailable") end
    local _, reason = scenario.select()
    expect(reason == "inventory_unavailable", "throwing inventory reason")
end

local function test_existing_safety_guards_still_apply()
    local options = {
        { cantEat = true }, { hunger = 0 }, { hunger = 0.1 }, { spice = true },
        { rotten = true }, { poison = true }, { dangerous = true }, { isFood = false },
    }
    for index, values in ipairs(options) do
        local scenario = newScenario()
        local chip = makeFood("Base.Crisps", values)
        expect(not scenario.allowed(chip), "supported chip guard case " .. index .. " is rejected")
    end
    expect(newScenario().allowed(makeFood("Base.Crisps", { dangerous = true, cooked = true })),
        "dangerous cooked food follows existing acceptance")
    for _, fullType in ipairs({ "Base.Potato", "Base.Pasta", "Base.Salt" }) do
        expect(not newScenario().allowed(makeFood(fullType, { name = "Plain", cooked = false })),
            fullType .. " raw/condiment guard remains")
    end
end

local function test_recursion_scores_and_ties()
    local nestedChip = makeFood("Base.Crisps", { name = "Chips" })
    local bag = makeFood("Base.Bag", { isFood = false, container = { getItems = function() return list({ nestedChip }) end } })
    expect(newScenario({ items = { bag } }).select() == nestedChip, "nested-bag chips are discoverable")
    for _, reverse in ipairs({ false, true }) do
        local chip = makeFood("Base.Crisps", { name = "Chips" })
        local meal = makeFood("Base.Hotdog", { name = "Hotdog" })
        local items = reverse and { bag, meal } or { meal, bag }
        expect(newScenario({ items = items }).select() == meal, "normal meal beats nested chip in either order")
    end
    for _, fullType in ipairs({ "Base.Hotdog", "Base.Crisps" }) do
        for _, reverse in ipairs({ false, true }) do
            local first = makeFood(fullType, { name = "Neutral", hunger = -0.2, cooked = fullType == "Base.Hotdog" })
            local second = makeFood(fullType, { name = "Neutral", hunger = -0.2, cooked = fullType == "Base.Hotdog" })
            local items = reverse and { second, first } or { first, second }
            expect(newScenario({ items = items }).select() == items[1], fullType .. " equal-score tie keeps first")
        end
    end
    local hotdog = makeFood("Base.Hotdog", { hunger = -0.2 })
    local vegetables = makeFood("Base.PanFriedVegetables", { hunger = -0.1, cooked = true })
    local plainChip = makeFood("Base.Crisps", { name = "Chips" })
    local scenario = newScenario()
    expect(math.abs(scenario.score(hotdog) - 502) < 0.000001, "Hotdog legacy score remains 502")
    expect(math.abs(scenario.score(vegetables) - 701) < 0.000001, "cooked meal legacy score remains 701")
    expect(math.abs(scenario.score(plainChip) - 1.5) < 0.000001, "plain chip legacy score remains 1.5")
    expect(newScenario({ items = { hotdog, vegetables } }).select() == vegetables, "higher score wins within normal tier")
    local chipA, chipB = makeFood("Base.Crisps", { hunger = -0.1 }), makeFood("Base.Crisps2", { hunger = -0.2 })
    expect(newScenario({ items = { chipA, chipB } }).select() == chipB, "higher score wins within backup tier")
end

local function test_can_fallback_precedence()
    local chocolate = makeFood("Base.Chocolate", {name="Neutral"})
    local beans = makeFood("Base.TinnedBeans", {cantEat=true})
    local ready = newScenario({items={chocolate,beans}, canResult=true})
    ready.poll(180)
    expect(#ready.queued == 1 and ready.queued[1].item == chocolate and #ready.opened == 0, "ready chocolate precedes can")
    local onlyCan = newScenario({items={beans}, canResult=true})
    onlyCan.poll(180)
    expect(#onlyCan.queued == 0 and #onlyCan.opened == 1, "sealed can alone triggers opening")
    for _, items in ipairs({ {}, { makeFood("Base.Crisps", { cantEat = true }) } }) do
        local scenario = newScenario({ items = items, canResult = true })
        scenario.poll(180)
        expect(#scenario.opened == 1 and scenario.opened[1].player == scenario.player
            and scenario.opened[1].hunger == 0.9, "no-ready-food fallback receives exact player/hunger")
        expect(#scenario.queued == 0, "can fallback does not queue an eat action")
    end
    local chips = makeFood("Base.Crisps", { name = "Chips" })
    local sealed = makeFood("Base.TinnedBeans", { cantEat = true })
    local scenario = newScenario({ items = { chips, sealed } })
    scenario.poll(180)
    expect(#scenario.queued == 1 and scenario.queued[1].item == chips and #scenario.opened == 0,
        "chips remain ready food before sealed-can opening")
    local openCan = makeFood("Base.CannedBologneseOpen", { name = "Canned" })
    expect(newScenario({ items = { chips, openCan } }).select() == openCan, "opened can normal tier beats chips")
end

local function test_poll_thresholds_and_guards()
    for _, hunger in ipairs({ 0.15, 0.249, 0.25 }) do
        local below = newScenario({ items = { makeFood("Base.Crisps", { name = "Chips" }) }, hungerLevel = hunger, canResult = true })
        below.poll(180)
        expect(#below.queued == 0 and #below.opened == 0, "at or below hunger threshold does nothing")
        local noReady = newScenario({ items = {}, hungerLevel = hunger, canResult = true })
        noReady.poll(180)
        expect(#noReady.queued == 0 and #noReady.opened == 0,
            "at or below threshold does not request canned food when no ready food exists")
    end
    for _, boundary in ipairs({ { 0.2500000298023224, 0.5 }, { 0.45, 0.5 }, { 0.50, 0.5 }, { 0.599, 0.5 }, { 0.60, 1 }, { 0.9, 1 } }) do
        local scenario = newScenario({ items = { makeFood("Base.Crisps", { name = "Chips" }) }, hungerLevel = boundary[1] })
        scenario.poll(179)
        expect(#scenario.queued == 0, "first 179 updates do not queue at " .. boundary[1])
        scenario.poll(1)
        expect(#scenario.queued == 1 and scenario.queued[1].portion == boundary[2],
            "callback 180 queues correct portion at " .. boundary[1])
    end
    local canOnly = newScenario({ items = {}, hungerLevel = 0.2500000298023224, canResult = true })
    canOnly.poll(180)
    expect(#canOnly.opened == 1 and canOnly.opened[1].hunger == 0.2500000298023224,
        "first eligible poll forwards live hunger to the canned-food fallback")
    local options = { items = { makeFood("Base.Crisps") }, hungerLevel = 0.25 }
    local crossing = newScenario(options)
    crossing.poll(180)
    options.hungerLevel = 0.2500000298023224
    crossing.poll(179)
    expect(#crossing.queued == 0, "crossing waits for next poll")
    crossing.poll(1)
    expect(#crossing.queued == 1 and crossing.queued[1].portion == 0.5, "crossing queues half portion")
    options.hungerLevel = 0.25
    crossing.poll(180)
    expect(#crossing.queued == 1 and #crossing.opened == 0, "return to boundary stops later requests")
    for _, flags in ipairs({ { busy = true }, { attacking = true }, { strafing = true }, { running = true }, { playerNum = 1 } }) do
        local scenario = newScenario({ items = { makeFood("Base.Crisps", { name = "Chips" }) }, canResult = true })
        if flags.playerNum == 1 then scenario.player.getPlayerNum = function() return 1 end end
        -- Replace captured player behavior for each individual safety scenario.
        if flags.busy then scenario = newScenario({ items = { makeFood("Base.Crisps", { name = "Chips" }) }, busy = true, canResult = true }) end
        if flags.attacking then scenario = newScenario({ items = { makeFood("Base.Crisps", { name = "Chips" }) }, attacking = true, canResult = true }) end
        if flags.strafing then scenario = newScenario({ items = { makeFood("Base.Crisps", { name = "Chips" }) }, strafing = true, canResult = true }) end
        if flags.running then scenario = newScenario({ items = { makeFood("Base.Crisps", { name = "Chips" }) }, running = true, canResult = true }) end
        scenario.poll(180)
        expect(#scenario.queued == 0 and #scenario.opened == 0, "busy/moving/nonlocal player skips all actions")
    end
end

local function test_trace_gates_and_bounds()
    local cases = {
        { { hungerThrows = true }, "hunger_unavailable" },
        { { hungerLevel = 0.25 }, "hunger_below" },
        { { fullnessThrows = true }, "fullness_unavailable" },
        { { fullness = 3 }, "fullness_limit" },
        { { queueThrows = true }, "queue_unavailable" },
        { { busy = true }, "queue_busy" },
        { { running = true }, "movement" },
        { { inventoryMissing = true }, "inventory_unavailable" },
        { {}, "no_food" },
        { { items = { makeFood("Base.Potato", { name = "Plain" }) } }, "no_eligible" },
        { { items = { makeFood("Base.Crisps") }, callbackMissing = true }, "callback_missing" },
        { { items = { makeFood("Base.Crisps") }, callbackThrows = true }, "callback_exception" },
    }
    for _, case in ipairs(cases) do
        local scenario = newScenario(case[1])
        scenario.poll(180)
        local line = scenario.diagnosticLines[1] or ""
        expect(line:find(case[2], 1, true) ~= nil, "trace identifies " .. case[2])
        expect(not line:find("private", 1, true), "trace excludes raw errors")
    end
    local options = { hungerLevel = 0.1 }
    local scenario = newScenario(options)
    scenario.poll(180)
    expect(#scenario.diagnosticLines == 1 and scenario.diagnosticLines[1]:find("not_checked", 1, true),
        "first evaluation logs unexecuted checks")
    scenario.poll(180 * 19)
    expect(#scenario.diagnosticLines == 1, "stable reason is quiet before heartbeat")
    scenario.poll(180)
    expect(#scenario.diagnosticLines == 2, "stable reason produces heartbeat after twenty evaluations")
    options.hungerLevel = 0.9
    scenario.poll(180)
    options.busy = true
    scenario.poll(180)
    scenario.poll(180 * 3)
    local line = scenario.diagnosticLines[3] or ""
    expect(line:find("no_food", 1, true) and line:find("queue_busy", 1, true)
        and line:find("no_food", 1, true) < line:find("queue_busy", 1, true),
        "ordered changes are retained in block")
    scenario.reset()
    scenario.poll(180)
    expect(#scenario.diagnosticLines == 4, "game start resets trace throttle")
    scenario.trace.can("can_cancelled")
    scenario.trace.can("can_removed")
    scenario.poll(180 * 5)
    local async = scenario.diagnosticLines[5] or ""
    expect(async:find("event=can_removed previous=1", 1, true),
        "asynchronous events preserve the latest and count earlier events")
end

local function test_trace_fail_open()
    for _, hunger in ipairs({ 0.15, 0.249, 0.25, 0.2500000298023224, 0.45, 0.50, 0.599, 0.60 }) do
        for _, mode in ipairs({ "active", "traceMissing", "traceDisabled", "traceThrows", "sinkThrows", "readerThrows" }) do
            local food = makeFood("Base.Crisps")
            local scenario = newScenario({ items = { food }, hungerLevel = hunger, [mode] = true })
            scenario.poll(179)
            expect(#scenario.submitted == 0, mode .. " preserves 180-update cadence")
            scenario.poll(1)
            if hunger <= 0.25 then
                expect(#scenario.submitted == 0 and #scenario.opened == 0, mode .. " preserves hunger gate")
            else
                expect(#scenario.submitted == 1 and scenario.submitted[1].item == food
                    and scenario.submitted[1].portion == (hunger < 0.60 and 0.5 or 1),
                    mode .. " preserves exact native submission")
            end
        end
    end
    for _, gate in ipairs({ "hungerThrows", "fullnessThrows", "queueThrows", "busy",
            "attacking", "strafing", "running", "inventoryMissing", "callbackMissing", "callbackThrows" }) do
        local expectedSubmitted, expectedOpened
        for _, mode in ipairs({ "active", "traceMissing", "traceDisabled", "traceThrows", "sinkThrows", "readerThrows" }) do
            local food = makeFood("Base.Crisps")
            local scenario = newScenario({ items = { food }, [gate] = true, [mode] = true })
            scenario.poll(180)
            if expectedSubmitted == nil then
                expectedSubmitted, expectedOpened = #scenario.submitted, #scenario.opened
            end
            expect(#scenario.submitted == expectedSubmitted and #scenario.opened == expectedOpened,
                mode .. " preserves " .. gate .. " outcome")
            if #scenario.submitted > 0 then
                expect(scenario.submitted[1].item == food and scenario.submitted[1].portion == 1,
                    mode .. " preserves " .. gate .. " item and portion")
            end
        end
    end
end

local function test_trace_observes_effect_not_submission()
    local food = makeFood("Base.Crisps")
    local options = { items = { food }, queueAction = true }
    local scenario = newScenario(options)
    scenario.poll(180)
    expect(scenario.diagnosticLines[1]:find("action_observed", 1, true)
        and scenario.diagnosticLines[1]:find("callback_returned", 1, true),
        "native return and exact queued action are distinct")
    options.hungerLevel = 0.1
    scenario.queues[scenario.player].queue = {}
    food.hunger = -0.1
    scenario.poll(180 * 5)
    expect(scenario.diagnosticLines[2]:find("effect_partial_compatible", 1, true),
        "same carried item delta is only compatible with partial consumption")
    local noAction = newScenario({ items = { makeFood("Base.Crisps") } })
    noAction.poll(180)
    expect(noAction.diagnosticLines[1]:find("action_not_observed", 1, true),
        "callback without action is not described as failure or consumption")
    local existingFood = makeFood("Base.Crisps")
    local existing = newScenario({ items = { existingFood } })
    existing.queues[existing.player].queue = { { Type = "ISEatFoodAction", item = existingFood } }
    existing.poll(180)
    expect(existing.diagnosticLines[1]:find("action_not_observed", 1, true),
        "preexisting matching action cannot be mistaken for a new action")
    local ambiguous = newScenario({ items = { makeFood("Base.Crisps") }, queueAction = true, duplicateAction = true })
    ambiguous.poll(180)
    expect(ambiguous.diagnosticLines[1]:find("queue_ambiguous", 1, true), "multiple matching actions are ambiguous")
    local oversized = newScenario({ items = { makeFood("Base.Crisps") } })
    local queue = oversized.queues[oversized.player].queue
    for index = 1, 33 do queue[index] = {} end
    oversized.poll(180)
    expect(oversized.diagnosticLines[1]:find("queue_unavailable", 1, true), "queue limit refuses observation")
    local heldOptions = { items = { makeFood("Base.Crisps") }, queueAction = true }
    local held = newScenario(heldOptions)
    held.poll(180)
    heldOptions.hungerLevel = 0.1
    held.poll(180 * 5)
    expect(held.diagnosticLines[2]:find("effect_inconclusive", 1, true), "action still queued at fifth poll is inconclusive")
end

local function test_trace_identity_and_observation_outcomes()
    local food = makeFood("Base.Crisps")
    local options = { items = { food }, queueAction = true }
    local scenario = newScenario(options)
    scenario.poll(180)
    local other = setmetatable({}, { __index = scenario.player })
    options.hungerLevel = 0.1
    scenario.pollAs(other, 180)
    expect(#scenario.diagnosticLines == 2 and scenario.diagnosticLines[2]:find("poll=1", 1, true)
        and not scenario.diagnosticLines[2]:find("effect_", 1, true),
        "player identity change resets trace and discards previous observation")
    scenario.queues[scenario.player].queue = {}
    food.hunger = -0.01
    scenario.pollAs(other, 180 * 20)
    expect(not scenario.diagnosticLines[#scenario.diagnosticLines]:find("effect_partial", 1, true),
        "old player's item cannot produce a new player's effect")

    for _, outcome in ipairs({ "absent", "unchanged", "unreadable", "nonnegative", "queue_unavailable" }) do
        local item = makeFood("Base.Crisps")
        local fixtureOptions = { items = { item }, queueAction = true }
        local fixture = newScenario(fixtureOptions)
        fixture.poll(180)
        fixtureOptions.hungerLevel = 0.1
        fixture.queues[fixture.player].queue = {}
        if outcome == "absent" then fixtureOptions.items[1] = nil
        elseif outcome == "unreadable" then item.getHungChange = function() error("private food error") end
        elseif outcome == "nonnegative" then item.hunger = 0.1
        elseif outcome == "queue_unavailable" then fixture.queues[fixture.player].queue = false end
        fixture.poll(180 * 5)
        local line = fixture.diagnosticLines[2] or ""
        expect(line:find("effect_inconclusive", 1, true) and not line:find("effect_partial", 1, true)
            and not line:find("private", 1, true), outcome .. " remains inconclusive without raw error")
    end
    local delayedFood = makeFood("Base.Crisps")
    local delayedOptions = { items = { delayedFood }, queueAction = true }
    local delayed = newScenario(delayedOptions)
    delayed.poll(180)
    delayedOptions.hungerLevel = 0.1
    delayed.poll(180 * 4)
    expect(#delayed.diagnosticLines == 1, "queued action remains under observation for four polls")
    delayed.queues[delayed.player].queue = {}
    delayedFood.hunger = -0.1
    delayed.poll(180)
    expect((delayed.diagnosticLines[2] or ""):find("effect_partial_compatible", 1, true),
        "an action disappearing at the fifth poll is still observed")
    local firstFood = makeFood("Base.Crisps")
    local overlapping = newScenario({ items = { firstFood }, queueAction = true })
    overlapping.poll(180 * 6)
    local overlapLine = overlapping.diagnosticLines[2] or ""
    expect(overlapLine:find("effect_inconclusive", 1, true) and overlapLine:find("attempt=1", 1, true),
        "subsequent dispatches do not replace the first observed attempt before its deadline")
end

local function test_trace_anomalies_privacy_and_budget()
    for _, value in ipairs({ 0/0, math.huge, -math.huge, 2 }) do
        for _, mode in ipairs({ "active", "traceMissing", "traceThrows" }) do
            local item = makeFood("Base.Crisps")
            local fixture = newScenario({ items = { item }, hungerLevel = value, [mode] = true })
            local ok = pcall(fixture.poll, 180)
            local below = value <= 0.25
            expect(ok and #fixture.submitted == (below and 0 or 1),
                mode .. " preserves anomalous hunger predicate")
            if mode == "active" then
                expect((fixture.diagnosticLines[1] or ""):find("hunger=anomalous", 1, true),
                    "non-finite or out-of-range hunger is labelled without logging the value")
            end
        end
    end
    for _, mode in ipairs({ "active", "traceMissing", "traceThrows" }) do
        local fixture = newScenario({ items = { makeFood("Base.Crisps") }, hungerLevel = "private-value", [mode] = true })
        expect(not pcall(fixture.poll, 180) and #fixture.submitted == 0,
            mode .. " preserves the preexisting invalid-hunger comparison error")
        local fullness = newScenario({ items = { makeFood("Base.Crisps") }, fullness = 0/0, [mode] = true })
        expect(pcall(fullness.poll, 180) and #fullness.submitted == 1,
            mode .. " preserves NaN fullness predicate")
        if mode == "active" then
            expect(fullness.diagnosticLines[1]:find("fullness=anomalous", 1, true),
                "NaN fullness is labelled")
        end
    end
    for _, value in ipairs({ -math.huge, math.huge, -1, 5, "private-fullness" }) do
        for _, mode in ipairs({ "active", "traceMissing", "traceThrows" }) do
            local fixture = newScenario({ items = { makeFood("Base.Crisps") }, fullness = value, [mode] = true })
            local blocked = type(value) ~= "number" or value >= 3
            expect(pcall(fixture.poll, 180) and #fixture.submitted == (blocked and 0 or 1),
                mode .. " preserves anomalous fullness predicate")
            if mode == "active" then
                local line = fixture.diagnosticLines[1] or ""
                expect(line:find("fullness=anomalous", 1, true)
                    and not line:find("private-fullness", 1, true),
                    "anomalous fullness is labelled without leaking its value")
            end
        end
    end
    local unsafe = makeFood("Base.Crisps", { name = "Prepared Meal", cooked = true })
    unsafe.fullType = "Base.PrivateName\n/private/path"
    local private = newScenario({ items = { unsafe } })
    private.poll(180)
    local line = private.diagnosticLines[1] or ""
    expect(line:find("type=unavailable", 1, true) and not line:find("PrivateName", 1, true)
        and not line:find("/private/path", 1, true), "invalid item type never leaks names or paths")

    local opts = { hungerLevel = 0.1 }
    local bounded = newScenario(opts)
    bounded.poll(180)
    for i = 1, 120 do
        opts.hungerLevel = i % 2 == 0 and 0.1 or 0.9
        bounded.poll(180)
        expect(#bounded.diagnosticLines <= 1 + math.floor(i / 5), "trace budget has no early extra line")
    end
    expect(#bounded.diagnosticLines == 25, "trace has no lifetime emission cap")
    local lengthyFood = makeFood("Base.Crisps", { name = "Prepared Meal", cooked = true })
    local lengthy = newScenario({ items = { lengthyFood } })
    lengthy.poll(180)
    local types = {}
    for index = 1, 5 do
        types[index] = "Base." .. string.rep("x", 89) .. index
        lengthyFood.fullType = types[index]
        lengthy.poll(180)
    end
    local block = lengthy.diagnosticLines[2] or ""
    local previousPosition = 0
    for _, fullType in ipairs(types) do
        local position = block:find(fullType, 1, true)
        expect(position and position > previousPosition, "maximum-length types remain in order in one block")
        previousPosition = position
    end
    expect(block:find("dispatch=callback_returned", 1, true), "bounded block retains the dispatch result")
    expect(block:find("event=action_not_observed", 1, true), "bounded block retains the final queue observation")
end

test_bagged_variants_are_allowed()
test_chips_queue_native_portions()
test_normal_food_always_beats_chips()
test_fries_and_baked_types_keep_normal_priority()
test_curated_ready_food_admission()
test_installed_curated_definitions()
test_perishability_priority()
test_existing_safety_guards_still_apply()
test_recursion_scores_and_ties()
test_can_fallback_precedence()
test_poll_thresholds_and_guards()
test_native_dispatch_refusals_and_nested_identity()
test_native_inventory_read_failures_are_guarded()
test_trace_gates_and_bounds()
test_trace_fail_open()
test_trace_observes_effect_not_submission()
test_trace_identity_and_observation_outcomes()
test_trace_anomalies_privacy_and_budget()
return assertions
