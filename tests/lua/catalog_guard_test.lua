local function loadModule(path, environment)
    local chunk = assert(loadfile(path))
    if environment then setfenv(chunk, environment) end
    return chunk()
end

local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local weightEnv = setmetatable({}, { __index = _G })
local weight = loadModule("mods/modelus/common/media/lua/shared/weight-reducer/WeightReducerCatalog.generated.lua", weightEnv)
    or weightEnv.WeightReducerCatalog_Generated
expect(weight.MULTIPLIER == 0.01, "weight multiplier remains 0.01")
local baselineFamilies = {
    WOOD = "Log LogStacks2 LogStacks3 LogStacks4 Plank Plank_Nails Plank_Broken Plank_Broken_Nails TreeBranch2 LargeBranch Twigs TwigsBundle Sapling UnusableWood Rope Twine DuctTape Woodglue",
    METAL = "SheetMetal SmallSheetMetal MetalBar MetalPipe MetalDrum ScrapMetal UnusableMetal WeldingRods IronIngot IronBar IronBarHalf IronBarQuarter SteelBar SteelBarHalf SteelBarQuarter LeadPipe Nails NailsBox Screws ScrewsBox Wire BarbedWire ConcretePowder PlasterPowder Gravelbag Sandbag BucketConcreteFull BucketPlasterFull",
    TOOLS = "Hammer BallPeenHammer ClubHammer Screwdriver Saw GardenSaw Wrench PipeWrench LugWrench Ratchet Crowbar HandAxe Axe WoodAxe PickAxe Sledgehammer Sledgehammer2 BlowTorch WeldingMask Tongs Scissors Needle WoodenMallet CarpentryChisel MasonsChisel MetalworkingChisel StoneChisel Epoxy TirePump WalkieTalkie1 WaterBottle CarBatteryCharger CarBattery2",
    GARDENING = "Shovel Shovel2 GardenHoe GardenFork HandFork HandShovel EntrenchingTool Rake MasonsTrowel Scythe ScytheForged HandScythe HandScytheForged PrimitiveScythe HandScytheBlade ScytheBlade",
    WEAPONS = "BaseballBat Nightstick HuntingKnife KitchenKnife Machete Katana SpearCrafted SpearBreadKnife SpearButterKnife SpearFork SpearHuntingKnife SpearKnife SpearLetterOpener SpearMachete SpearScissors SpearScrewdriver Broom Pistol Pistol2 Pistol3 Revolver Revolver_Long Revolver_Short Shotgun DoubleBarrelShotgun VarmintRifle HuntingRifle AssaultRifle AssaultRifle2",
    AMMO = "Bullets9mm Bullets9mmBox Bullets9mmCarton Bullets45 Bullets45Box Bullets45Carton Bullets44 Bullets44Box Bullets44Carton Bullets38 Bullets38Box Bullets38Carton ShotgunShells ShotgunShellsBox ShotgunShellsCarton 3030Bullets 3030Box 3030Carton Bullets357 Bullets357Box Bullets357Carton 308Bullets 308Box 308Carton 556Bullets 556Box 556Carton",
    FOOD = "CannedBellPepper CannedBroccoli CannedCabbage CannedCarrots CannedEggplant CannedLeek CannedPotato CannedRedRadish CannedTomato WaterRationCan MysteryCan DentedCan CannedBolognese CannedCarrots2 CannedChili CannedCornedBeef CannedCorn CannedFruitCocktail CannedMilk CannedMushroomSoup CannedPeaches CannedPeas CannedPineapple CannedPotato2 CannedSardines CannedTomato2 Dogfood TinnedBeans TinnedSoup TunaTin CannedFruitBeverage Macandcheese CannedRoe WaterRationCan_Box MysteryCan_Box DentedCan_Box CannedBolognese_Box CannedCarrots_Box CannedChili_Box CannedCornedBeef_Box CannedCorn_Box CannedFruitCocktail_Box CannedMilk_Box CannedMushroomSoup_Box CannedPeaches_Box CannedPeas_Box CannedPineapple_Box CannedPotato_Box CannedSardines_Box CannedTomato_Box Dogfood_Box TinnedBeans_Box TinnedSoup_Box TunaTin_Box CannedFruitBeverage_Box Macandcheese_Box",
}
local additionsByFamily = {
    KITCHEN = "P38 JarLid Chopsticks Plate BakingPan BakingTray MuffinTray CocktailUmbrella Corkscrew CuttingBoardPlastic CuttingBoardWooden GrillBrush KitchenTongs OvenMitt Spatula Timer TinOpener BastingBrush Whisk Ladle CheeseGrater Strainer SkewersWooden PizzaCutter BottleOpener BottleOpener_Keychain PlasticFork PlasticKnife PlasticSpoon WoodenFork WoodenSpoon",
    MISC = "CheeseCloth String Scotchtape Tarp TarpPiece Pillow Pillow_Crafted Sheet SheetRope Buckle Button BurlapPiece Sponge Paperclip PaperclipBox Splint",
    METAL = "SteelBlock IronBlock CopperSheet SmallCopperSheet CopperScrap AluminumScrap BrassScrap IronScrap SteelScrap NutsBolts Doorknob Hinge Aluminum",
    TOOLS = "MeasuringTape KnittingNeedles Pliers RubberHose SmallSaw ViseGrips",
}
local fuelTypes = "Chopsticks CuttingBoardPlastic CuttingBoardWooden OvenMitt SkewersWooden WoodenFork WoodenSpoon Tarp TarpPiece Pillow Pillow_Crafted Sheet SheetRope Sponge"
local function asSet(list)
    local result = {}
    for value in list:gmatch("%S+") do result["Base." .. value] = true end
    return result
end
local families = { FUEL_CONTAINERS = 3, WOOD = 18, METAL = 41, TOOLS = 39, GARDENING = 16, WEAPONS = 29, AMMO = 27, FOOD = 56, KITCHEN = 31, MISC = 16 }
local additions, baseline = {}, {}
for family, names in pairs(additionsByFamily) do additions[family] = asSet(names) end
for family, names in pairs(baselineFamilies) do baseline[family] = asSet(names) end
local expectedFuel = asSet(fuelTypes)
local seen, total, familyCount, newMembers = {}, 0, 0, {}
local fuelContainers = asSet("PropaneTank PetrolCan JerryCan")
for family, expectedCount in pairs(families) do
    familyCount = familyCount + 1
    local entries = weight.ITEMS_BY_FAMILY[family]
    expect(type(entries) == "table" and #entries == expectedCount, "family count: " .. family)
    local expected = {}
    if family == "FUEL_CONTAINERS" then
        expected = fuelContainers
    else
        for fullType in pairs(baseline[family] or {}) do expected[fullType] = true end
        for fullType in pairs(additions[family] or {}) do expected[fullType] = true end
    end
    local present = {}
    for _, fullType in ipairs(entries) do
        expect(expected[fullType] == true, "family membership is exact: " .. fullType)
        expect(type(fullType) == "string" and fullType:match("^[A-Za-z0-9_]+%.[A-Za-z0-9_]+$"),
            "valid full type: " .. tostring(fullType))
        expect(not seen[fullType], "catalog has no duplicate: " .. fullType)
        seen[fullType] = true
        present[fullType] = true
        total = total + 1
        if not (baseline[family] or {})[fullType] then newMembers[fullType] = true end
    end
    for fullType in pairs(expected) do expect(present[fullType] == true, "expected family member: " .. fullType) end
end
local forbidden = { ["Base.Firewood"] = true, ["Base.FirewoodBundle"] = true,
    ["Base.Charcoal"] = true, ["Base.CharcoalCrafted"] = true, ["Base.Coke"] = true }
for fullType in pairs(forbidden) do expect(not seen[fullType], "burnable excluded: " .. fullType) end
local actualFamilies = 0
for _ in pairs(weight.ITEMS_BY_FAMILY) do actualFamilies = actualFamilies + 1 end
expect(familyCount == 10 and actualFamilies == 10 and #weight.ITEMS == 276 and total == 276,
    "weight catalog has ten families and 276 entries")
local addedCount = 0
for family, additionsForFamily in pairs(additions) do
    for fullType in pairs(additionsForFamily) do
        addedCount = addedCount + 1
        expect(newMembers[fullType] == true, "explicit new catalog member: " .. fullType)
    end
end
expect(addedCount == 66, "exactly 66 new full types")
local catalogAdditionCount = 0
for _ in pairs(newMembers) do catalogAdditionCount = catalogAdditionCount + 1 end
expect(catalogAdditionCount == 69, "catalog contains 69 additions over the guard baseline including three fuel containers")
for fullType in pairs(newMembers) do expect(expectedFuel[fullType] == nil or weight.FUEL_DEPENDENT_TYPES[fullType] == true,
    "fuel-gated additions are marked: " .. fullType) end
local fuelCount = 0
for fullType in pairs(weight.FUEL_DEPENDENT_TYPES) do
    fuelCount = fuelCount + 1
    expect(expectedFuel[fullType] == true and newMembers[fullType] == true, "fuel gate is an exact new member: " .. fullType)
end
for fullType in pairs(expectedFuel) do expect(weight.FUEL_DEPENDENT_TYPES[fullType] == true, "expected fuel gate: " .. fullType) end
expect(fuelCount == 14, "exactly 14 fuel-gated additions")
local lookupCount = 0
for fullType in pairs(weight._lookup) do
    lookupCount = lookupCount + 1
    expect(seen[fullType] == true, "lookup contains catalog type")
end
expect(lookupCount == 276, "weight lookup has 276 keys")
local flattened = {}
for _, fullType in ipairs(weight.ITEMS) do
    expect(seen[fullType] == true and not flattened[fullType], "flat catalog is a unique family projection")
    flattened[fullType] = true
end
expect(total == 276 and flattened["Base.Splint"] and weight._lookup["Base.Splint"]
    and not flattened["Base.Coffee2"] and not weight._lookup["Base.Coffee2"],
    "flat catalog includes Splint exactly once and excludes Coffee2")

local ammoEnv = setmetatable({}, { __index = _G })
local ammo = loadModule("mods/modelus/common/media/lua/shared/ammo-converter/AmmoConverterCatalog.generated.lua", ammoEnv)
    or ammoEnv.AmmoConverterCatalog_Generated
expect(#ammo.AMMO_TYPES == 9, "ammo catalog retains nine types")
for _, fullType in ipairs(ammo.AMMO_TYPES) do
    expect(ammo._lookup[fullType] == true and ammo.PACKAGING[fullType] ~= nil,
        "ammo type has lookup and packaging: " .. fullType)
end
local scriptMappings, packagingEntries = 0, 0
for _, fullType in pairs(ammo.SCRIPT_TO_FULL_TYPE) do
    scriptMappings = scriptMappings + 1
    expect(ammo._lookup[fullType] == true, "script mapping points to known ammo")
end
for fullType in pairs(ammo.PACKAGING) do
    packagingEntries = packagingEntries + 1
    expect(ammo._lookup[fullType] == true, "packaging only contains known ammo")
end
expect(scriptMappings == 9 and packagingEntries == 9, "ammo mappings and packaging retain nine entries")

local runtimePaths = {
    "mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua",
    "mods/modelus/common/media/lua/client/auto-eat/AutoEatCans.lua",
    "mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua",
    "mods/modelus/common/media/lua/shared/ModelusBootstrap.lua"
}
for _, path in ipairs(runtimePaths) do
    local file = assert(io.open(path, "r"))
    local source = file:read("*a")
    file:close()
    expect(not source:find("luajava", 1, true) and not source:find("bindClass", 1, true)
        and not source:find("com.modelus", 1, true) and not source:find("ModelusBridge", 1, true),
        "custom Java bridge removed from " .. path)
end
return assertions
