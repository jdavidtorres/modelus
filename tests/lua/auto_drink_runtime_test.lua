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
    return { size = function() return #values end, get = function(_, index) return values[index + 1] end }
end
local function makeFluid(fullType, options)
    options = options or {}
    local p = options.properties or {}
    local categories = options.categories or { Beverage = true }
    local properties = {
        getThirstChange = function() if options.throw then error("property failure") end; return p.thirst or -0.5 end,
        getAlcohol = function() return p.alcohol or 0 end,
        getPoison = function() return p.poison or 0 end,
        getFoodSicknessChange = function() return p.sickness or 0 end,
    }
    local fluid = {
        getAmount = function() return options.amount == nil and 0.5 or options.amount end,
        getCapacity = function() return options.capacity == nil and 1 or options.capacity end,
        getProperties = function() return properties end,
        isEmpty = function() return options.empty == true end,
        canPlayerEmpty = function() return options.emptyable ~= false end,
        isAllCategory = function(_, category)
            if options.throw then error("category failure") end
            if category == "Beverage" then return categories.Beverage == true end
            if category == "Water" then return categories.Water == true end
            return false
        end,
        isCategory = function(_, category) return categories[category] == true end,
        isTainted = function() return options.tainted == true end,
        isPoisonous = function() return options.poisonous == true end,
        getPrimaryFluid = function()
            return { getFluidTypeString = function() return options.primary or "Water" end }
        end,
    }
    local item = { fullType = fullType, name = options.name or fullType, fluid = fluid,
        isFood = options.isFood == true, rotten = options.rotten == true, poison = options.knownPoison == true,
        container = options.container, id = options.id or 1 }
    function item:getFullType() return self.fullType end
    function item:getName() return self.name end
    function item:getFluidContainer() if options.readThrows then error("component read failed") end; return self.fluid end
    function item:getThirstChange() return options.foodThirst or -0.2 end
    function item:isRotten() return self.rotten end
    function item:getID() return self.id end
    function item:getContainer() return self.container end
    function item:IsInventoryContainer() return self.container ~= nil end
    function item:getInventory() return self.container end
    return item
end
local function makeFood(fullType, options)
    options = options or {}
    local item = makeFluid(fullType, { isFood = true, foodThirst = options.thirst or -0.4,
        rotten = options.rotten, knownPoison = options.knownPoison, name = options.name })
    item.fluid = nil
    return item
end
local function scenario(options)
    options = options or {}
    local requests, callback, innerEvents, diagnosticLines = {}, nil, { food = nil, fluid = nil }, {}
    local environment = {
        AutoDrink = {}, CharacterStat = { THIRST = "thirst" },
        FluidCategory = { Beverage = "Beverage", Water = "Water", Alcoholic = "Alcoholic",
            Hazardous = "Hazardous", Poisons = "Poisons" },
        MoodleType = { FOOD_EATEN = "food-eaten" },
        require = function(name) assert(name == "ISUI/ISInventoryPaneContextMenu") end,
        Events = { OnPlayerUpdate = { Add = function(fn) callback = fn end } },
        instanceof = function(value, className) return className == "Food" and value.isFood == true end,
        getDebug = function() return options.debug == true end,
        print = function(line) diagnosticLines[#diagnosticLines + 1] = line end,
        ISInventoryPaneContextMenu = {
            eatItem = function(item, fraction, playerNum, recipe, percentage)
                if options.foodThrows then error("eat callback failure") end
                innerEvents.food = { item, fraction, playerNum, recipe, percentage }
                requests[#requests + 1] = { kind = "food", args = innerEvents.food }
            end,
            onDrinkFluid = function(item, fraction, player, recipe, realItem)
                if options.fluidThrows then error("fluid callback failure") end
                innerEvents.fluid = { item, fraction, player, recipe, realItem }
                requests[#requests + 1] = { kind = "fluid", args = innerEvents.fluid }
            end,
        },
        ISTimedActionQueue = { isPlayerDoingAction = function() return options.busy == true end },
    }
    setmetatable(environment, { __index = _G })
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-drink/AutoDrink.lua"))
    setfenv(chunk, environment); chunk()
    local function makeContainer(items)
        return { getItems = function()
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
    end
    local roots = options.items or {}
    local inventory = makeContainer(roots)
    local player = {
        getPlayerNum = function() return options.playerNum or 0 end,
        getInventory = function() return inventory end,
        getStats = function() return { get = function() return options.thirst == nil and 1 or options.thirst end } end,
        getMoodles = function() return { getMoodleLevel = function() return options.fullness or 0 end } end,
        isKnownPoison = function(_, item) return item.poison end,
        isAttacking = function() return options.attacking == true end,
        isStrafing = function() return options.strafing == true end,
        isRunning = function() return options.running == true end,
    }
    return { module = environment.AutoDrink, player = player, requests = requests,
        diagnosticLines = diagnosticLines,
        select = function() return environment.AutoDrink.findBestDrink(player) end,
        poll = function(n) for _ = 1, n do callback(player) end end }
end
local function fluid(fullType, options)
    return makeFluid(fullType, options)
end

local function test_candidates_priority_and_native_callbacks()
    local water = fluid("Base.WaterBottle", { categories = { Beverage = true, Water = true }, name = "Soda" })
    local soda = fluid("Base.Pop", { primary = "SodaPop" })
    local carbonated = fluid("Base.WaterBottle", {
        categories = { Beverage = true, Water = true }, primary = "CarbonatedWater",
    })
    local safeMixture = fluid("Base.MixedDrink", {
        categories = { Beverage = true, Water = true }, primary = "Water",
    })
    local bag2 = { getItems = function() return list({ water }) end }
    local bag = makeFluid("Base.Bag", { isFood = false, container = bag2 })
    bag2.getItems = function() return list({ water }) end
    local s = scenario({ items = { bag, soda } })
    expect(s.select() == soda, "preferred soda outranks mislabeled all-water fluid")
    s.module._tick = 179; s.poll(1)
    expect(#s.requests == 1 and s.requests[1].kind == "fluid", "non-Food soda uses fluid callback")
    local args = s.requests[1].args
    expect(args[1] == soda and args[2] == 1 and args[3] == s.player and args[4] == nil and args[5] == soda,
        "fluid callback receives exact native argument tuple")
    expect(scenario({ items = { carbonated } }).select() == carbonated,
        "safe carbonated water remains a fluid drink candidate")
    expect(scenario({ items = { safeMixture } }).select() == safeMixture,
        "safe all-beverage fluid mixture remains eligible")
    local nestedFluid = fluid("Base.WaterBottle", { categories = { Beverage = true, Water = true } })
    local nestedBag = makeFluid("Base.Bag", {
        isFood = false, categories = { Beverage = false },
        container = { getItems = function() return list({nestedFluid}) end },
    })
    local nestedScenario = scenario({ items = {nestedBag} })
    local nestedSelected = nestedScenario.select()
    expect(nestedSelected == nestedFluid,
        "Auto Drink discovers a safe candidate inside a nested container: "
            .. tostring(nestedSelected) .. " expected " .. tostring(nestedFluid))

    local legacy = makeFood("Base.Juice", { name = "Juice" })
    local foodScenario = scenario({ items = { legacy } })
    expect(foodScenario.select() == legacy, "legacy hydrating Food remains eligible")
    foodScenario.module._tick = 179; foodScenario.poll(1)
    local foodArgs = foodScenario.requests[1].args
    expect(foodScenario.requests[1].kind == "food" and foodArgs[1] == legacy and foodArgs[2] == 1
        and foodArgs[3] == 0 and foodArgs[4] == nil and foodArgs[5] == nil,
        "Food uses native eat callback signature")
    local strictRejectedButHydrating = makeFood("Base.Snack", { name = "Snack" })
    expect(scenario({ items = { strictRejectedButHydrating } }).select() == strictRejectedButHydrating,
        "drink eligibility remains independent of strict Auto Eat policy")
end

local function test_native_inventory_read_failures_are_guarded()
    for _, failure in ipairs({"getItemsThrows", "sizeThrows", "getThrows"}) do
        local s = scenario({ items = { fluid("Base.WaterBottle") }, [failure] = true })
        local ok, result = pcall(s.select)
        expect(ok and result == nil, "Auto Drink safely skips native inventory " .. failure)
    end
end

local function test_fluid_safety_matrix()
    local rejected = {
        { empty = true }, { amount = 0 }, { amount = 0 / 0 }, { capacity = math.huge },
        { capacity = 0 / 0 }, { capacity = 3.01 }, { capacity = 0 },
        { amount = 2, capacity = 1 }, { emptyable = false }, { properties = { thirst = 0 } },
        { properties = { thirst = -0.1, alcohol = 0.01 } },
        { properties = { thirst = -0.1, poison = 0.01 } },
        { properties = { thirst = -0.1, sickness = 0.01 } },
        { tainted = true }, { poisonous = true }, { categories = { Beverage = false } },
        { categories = { Beverage = true, Alcoholic = true } },
        { categories = { Beverage = true, Hazardous = true } },
        { categories = { Beverage = true, Poisons = true } },
        { throw = true }, { readThrows = true },
    }
    for i, options in ipairs(rejected) do
        local s = scenario({ items = { fluid("Base.WaterBottle", options) } })
        expect(s.select() == nil, "unsafe fluid case " .. i .. " is rejected")
    end
    local safe = fluid("Base.WaterBottle", { categories = { Beverage = true, Water = true, Alcoholic = true } })
    expect(scenario({ items = { safe } }).select() == nil, "any alcoholic category rejects safe-looking primary")
    local mixed = fluid("Base.WaterBottle", { categories = { Beverage = true, Water = true, Hazardous = true } })
    expect(scenario({ items = { mixed } }).select() == nil, "minor hazardous mixture is rejected")
    local noFluid = makeFood("Base.WaterBottle", { thirst = -0.3 })
    expect(scenario({ items = { noFluid } }).select() == noFluid, "absent fluid component allows legacy Food path")
end

local function test_guards_and_callback_failures()
    local candidates = { { thirst = 0.09 }, { fullness = 3 }, { busy = true }, { attacking = true },
        { strafing = true }, { running = true }, { playerNum = 1 } }
    for i, options in ipairs(candidates) do
        options.items = { fluid("Base.Pop", { primary = "SodaPop" }) }
        local s = scenario(options); s.poll(180)
        expect(#s.requests == 0, "poll guard " .. i .. " submits nothing")
    end
    local below = scenario({ items = { fluid("Base.Pop", { primary = "SodaPop" }) }, thirst = 0.09 })
    below.poll(179); expect(#below.requests == 0, "first 179 updates do not dispatch")
    local boundary = scenario({ items = { fluid("Base.Pop", { primary = "SodaPop" }) }, thirst = 0.1 })
    boundary.poll(179); expect(#boundary.requests == 0, "thirst threshold waits until the 180th update")
    boundary.poll(1); expect(#boundary.requests == 1, "thirst exactly 0.1 submits on update 180")
    local throwFluid = scenario({
        items = { fluid("Base.Pop", { primary = "SodaPop" }) },
        fluidThrows = true, debug = true,
    })
    throwFluid.module._tick = 179; throwFluid.poll(1)
    expect(#throwFluid.requests == 0, "throwing fluid callback does not count as submitted")
    expect(#throwFluid.diagnosticLines == 2
        and throwFluid.diagnosticLines[1]:find("[Modelus][AutoDrink] selected drink type=", 1, true) == 1
        and throwFluid.diagnosticLines[2]:find("[Modelus][AutoDrink] native drink request failed:", 1, true) == 1,
        "Auto Drink's enabled debug failure uses the real Diagnostics sink and exact prefix: "
            .. tostring(#throwFluid.diagnosticLines) .. " / " .. table.concat(throwFluid.diagnosticLines, " || "))
    local throwFood = scenario({ items = { makeFood("Base.Juice") }, foodThrows = true })
    throwFood.module._tick = 179; throwFood.poll(1)
    expect(#throwFood.requests == 0, "throwing Food callback does not count as submitted")
    local alcoholFood = makeFood("Base.Beer")
    expect(not scenario().module.isAllowedDrink(alcoholFood), "legacy alcohol Food remains rejected")
    expect(not scenario().module.isAllowedDrink(makeFood("Base.Juice", { rotten = true })),
        "rotten legacy Food remains rejected")
    expect(not scenario().module.isAllowedDrink(makeFood("Base.Juice", { knownPoison = true }), {
        isKnownPoison = function() return true end }), "known-poison Food remains rejected")
end

test_candidates_priority_and_native_callbacks()
test_native_inventory_read_failures_are_guarded()
test_fluid_safety_matrix()
test_guards_and_callback_failures()
return assertions
