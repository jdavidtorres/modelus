local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function countOccurrences(text, needle)
    local count, position = 0, 1
    while true do
        local startAt, endAt = text:find(needle, position, true)
        if not startAt then return count end
        count = count + 1
        position = endAt + 1
    end
end

local productionFiles = {
    "mods/modelus/common/media/lua/client/modelus-core/ContainerDefinitionTuning.lua",
    "mods/modelus/common/media/lua/client/alice-gear-tuning/AliceGearTuning.lua",
    "mods/modelus/common/media/lua/client/modelus-core/EquippedHotbarActions.lua",
    "mods/modelus/common/media/lua/client/modelus-core/EquippedWorldItemActions.lua",
    "mods/modelus/common/media/lua/client/equipped-actions/EquippedActions.lua",
    "mods/modelus/common/media/lua/client/modelus-core/VehicleRadial.lua",
    "mods/modelus/common/media/lua/client/modelus-core/InventoryTransfers.lua",
    "mods/modelus/common/media/lua/client/modelus-core/TimedActionQueue.lua",
    "mods/modelus/common/media/lua/client/modelus-core/FirearmActionSafety.lua",
    "mods/modelus/common/media/lua/client/modelus-core/InventoryCategories.lua",
    "mods/modelus/common/media/lua/client/modelus-core/LootContainers.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyCategoryRouting.lua",
    "mods/modelus/common/media/lua/client/modelus-core/CarryThreshold.lua",
    "mods/modelus/common/media/lua/client/strength-carry-bonus/StrengthCarryBonus.lua",
    "mods/modelus/common/media/lua/client/modelus-core/CarriedContainerReconciler.lua",
    "mods/modelus/common/media/lua/client/weight-reducer/CoffeeWeight.lua",
    "mods/modelus/common/media/lua/client/hiking-backpack-reduction/HikingBackpackReduction.lua",
    "mods/modelus/common/media/lua/server/ammo-loot-drop-box/AmmoLootDropBox.lua",
    "mods/modelus/common/media/lua/server/ammo-loot-drop/AmmoLootDrop.lua",
    "mods/modelus/common/media/lua/server/ammo-loot-drop-carton/AmmoLootDropCarton.lua",
    "mods/modelus/common/media/lua/client/ModelusMainScreen.lua",
    "mods/modelus/common/media/lua/client/change-bandage/ChangeBandageAction.lua",
    "mods/modelus/common/media/lua/client/change-bandage/ChangeBandage.lua",
    "mods/modelus/common/media/lua/client/casual-reloading/CasualReloading.lua",
    "mods/modelus/common/media/lua/client/auto-eat/AutoEat.lua",
    "mods/modelus/common/media/lua/client/auto-eat/AutoEatDiagnostics.lua",
    "mods/modelus/common/media/lua/client/better-condition/BetterCondition.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Numbers.lua",
    "mods/modelus/common/media/lua/client/auto-eat/AutoEatCans.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Tables.lua",
    "mods/modelus/common/media/lua/shared/ModelusBootstrap.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Lists.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Inventory.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Varargs.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/ItemSelection.lua",
    "mods/modelus/common/media/lua/shared/auto-eat/CannedFoodCatalog.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyActions.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidy.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua",
    "mods/modelus/common/media/lua/client/ammo-converter/AmmoConverter.lua",
    "mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua",
    "mods/modelus/common/media/lua/client/ammo-counter/AmmoCounter.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLoot.lua",
    "mods/modelus/common/media/lua/client/auto-drink/AutoDrink.lua",
    "mods/modelus/common/media/lua/client/dual-back/DualBack.lua",
    "mods/modelus/common/media/lua/client/dual-back/DualBackModels.lua",
    "mods/modelus/common/media/lua/client/clothing-comfort/ClothingComfort.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootPane.lua",
    "mods/modelus/common/media/lua/client/auto-reload/AutoReload.lua",
    "mods/modelus/common/media/lua/client/weight-reducer/WeightReducerFuel.lua",
    "mods/modelus/common/media/lua/shared/auto-tailoring/TailoringPolicy.lua",
    "mods/modelus/common/media/lua/shared/change-bandage/ChangeBandagePolicy.lua",
    "mods/modelus/common/media/lua/shared/auto-loot/AutoLootPolicy.lua",
    "mods/modelus/common/media/lua/shared/auto-tidy/AutoTidyPolicy.lua",
    "mods/modelus/common/media/lua/shared/item-identification/ItemIdentification.lua",
    "mods/modelus/common/media/lua/shared/auto-consolidate/ConsolidationPolicy.lua",
    "mods/modelus/common/media/lua/shared/weight-reducer/WeightReducerCatalog.generated.lua",
    "mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua",
    "mods/modelus/common/media/lua/client/auto-consolidate/AutoConsolidate.lua",
    "mods/modelus/common/media/lua/client/free-hotwiring/FreeHotwiring.lua",
    "mods/modelus/common/media/lua/shared/ammo-converter/AmmoConverterCatalog.generated.lua",
    "mods/modelus/common/media/lua/shared/dual-back/DualBackLocations.lua",
    "mods/modelus/common/media/lua/shared/dual-back/DualBackPolicy.lua",
    "mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua",
    "mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua",
    "mods/modelus/common/media/lua/client/auto-loot/AutoLootDiagnostics.lua",
}
local coreFiles = {
    "mods/modelus/common/media/lua/client/modelus-core/ContainerDefinitionTuning.lua",
    "mods/modelus/common/media/lua/client/modelus-core/EquippedHotbarActions.lua",
    "mods/modelus/common/media/lua/client/modelus-core/EquippedWorldItemActions.lua",
    "mods/modelus/common/media/lua/client/modelus-core/VehicleRadial.lua",
    "mods/modelus/common/media/lua/client/modelus-core/InventoryTransfers.lua",
    "mods/modelus/common/media/lua/client/modelus-core/TimedActionQueue.lua",
    "mods/modelus/common/media/lua/client/modelus-core/FirearmActionSafety.lua",
    "mods/modelus/common/media/lua/client/modelus-core/InventoryCategories.lua",
    "mods/modelus/common/media/lua/client/modelus-core/LootContainers.lua",
    "mods/modelus/common/media/lua/client/modelus-core/CarryThreshold.lua",
    "mods/modelus/common/media/lua/client/modelus-core/CarriedContainerReconciler.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Tables.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Varargs.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Numbers.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Lists.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/ItemSelection.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Inventory.lua",
}
local runnerFile = assert(io.open("tests/lua/run.lua", "r"))
local runner = runnerFile:read("*a")
runnerFile:close()
local syntaxStart = assert(runner:find("local syntaxFiles = {", 1, true))
local syntaxEnd = assert(runner:find("local failures = 0", syntaxStart, true))
local syntaxBlock = runner:sub(syntaxStart, syntaxEnd)
local coreMapStart = assert(runner:find("local coreConsumers = {", 1, true))
local coreMapEnd = assert(runner:find("}\nsetfenv = function", coreMapStart, true))
local coreMapBlock = runner:sub(coreMapStart, coreMapEnd)
local suiteStart = assert(runner:find("local suites = {", 1, true))
local suiteEnd = assert(runner:find("}\nfor _, path in ipairs(suites)", suiteStart, true))
local suiteBlock = runner:sub(suiteStart, suiteEnd)

local syntaxSeen = {}
for path in syntaxBlock:gmatch("\"([^\"]+%.lua)\"") do
    expect(not syntaxSeen[path], "syntax list has no duplicate path: " .. path)
    syntaxSeen[path] = true
end
local suiteSeen = {}
for path in suiteBlock:gmatch("\"([^\"]+%.lua)\"") do
    expect(not suiteSeen[path], "suite list has no duplicate path: " .. path)
    suiteSeen[path] = true
end

local sources = {}
for _, path in ipairs(productionFiles) do
    expect(not sources[path], "production manifest has no duplicate path: " .. path)
    sources[path] = true
    local file = assert(io.open(path, "r"), "active production path exists: " .. path)
    local source = file:read("*a")
    file:close()
    expect(countOccurrences(syntaxBlock, path) == 1,
        "runner syntax-checks production path exactly once: " .. path)
    if not path:find("/shared/modelus-core/", 1, true) then
        for line in source:gmatch("[^\n]+") do
            if not line:match("^%s*%-%-") then
                expect(not line:find("print%s*%(") and not line:find("pcall%s*%(%s*print%s*,"),
                    "non-core source has no direct print sink: " .. path)
            end
        end
    end
    expect(not source:find("table.unpack", 1, true),
        "production source has no unsupported table.unpack use: " .. path)
    local requiresCore = source:find('require "modelus-core/', 1, true)
        or source:find("require 'modelus-core/", 1, true)
        or source:find('require("modelus-core/', 1, true)
    if requiresCore and not path:find("/shared/modelus-core/", 1, true) then
        local relativePath = path:gsub("^mods/modelus/common/media/lua/", "")
        expect(countOccurrences(coreMapBlock, "[\"" .. relativePath .. "\"]") == 1,
            "core-consuming fixture path is routed through real loader exactly once: " .. relativePath)
    end
    if path:find("/shared/modelus-core/", 1, true) then
        expect(not source:find("Events", 1, true), "core module does not register events: " .. path)
    end
end
expect(#productionFiles == 73, "manifest accounts for all 73 active Lua production files")
expect(countOccurrences(coreMapBlock, '["shared/modelus-core/Inventory.lua"]') == 1,
    "shared Inventory fixture uses the core loader exactly once")
for _, path in ipairs({
    "mods/modelus/common/media/lua/client/modelus-core/VehicleRadial.lua",
    "mods/modelus/common/media/lua/client/modelus-core/InventoryTransfers.lua",
    "mods/modelus/common/media/lua/client/modelus-core/TimedActionQueue.lua",
    "mods/modelus/common/media/lua/client/modelus-core/FirearmActionSafety.lua",
    "mods/modelus/common/media/lua/client/modelus-core/InventoryCategories.lua",
    "mods/modelus/common/media/lua/client/modelus-core/LootContainers.lua",
}) do
    local file = assert(io.open(path, "r"))
    local source = file:read("*a")
    file:close()
    expect(not source:find("Events", 1, true), "new client core module does not register events: " .. path)
end

local featureFile = assert(io.open("mods/modelus/common/media/lua/client/hiking-backpack-reduction/HikingBackpackReduction.lua", "r"))
local featureSource = featureFile:read("*a")
featureFile:close()
for _, forbidden in ipairs({"Events", "instanceof", ":setWeightReduction", ":setCapacity", ":getInventory"}) do
    expect(not featureSource:find(forbidden, 1, true), "feature leaves game integration to core: " .. forbidden)
end
local aliceFile = assert(io.open("mods/modelus/common/media/lua/client/alice-gear-tuning/AliceGearTuning.lua", "r"))
local aliceSource = aliceFile:read("*a")
aliceFile:close()
for _, forbidden in ipairs({"Events", "instanceof", ":setWeightReduction", ":setCapacity", ":getInventory", ":DoParam", "getScriptManager", ":getFullType"}) do
    expect(not aliceSource:find(forbidden, 1, true), "ALICE feature leaves integration to core: " .. forbidden)
end

for _, path in ipairs({
    "tests/lua/alice_gear_tuning_test.lua",
    "tests/lua/equipped_action_access_test.lua",
    "tests/lua/equipped_action_access_vanilla_test.lua",
    "tests/lua/free_hotwiring_runtime_test.lua",
    "tests/lua/auto_tidy_category_routing_test.lua",
    "tests/lua/auto_tidy_category_routing_vanilla_test.lua",
    "tests/lua/auto_automation_release_integration_test.lua",
    "tests/lua/auto_loot_container_optout_test.lua",
    "tests/lua/modelus_core_selection_test.lua",
    "tests/lua/modelus_core_inventory_test.lua",
    "tests/lua/ammo_counter_runtime_test.lua",
    "tests/lua/legacy_client_modules_test.lua",
    "tests/lua/ammo_loot_drop_test.lua",
    "tests/lua/bootstrap_smoke_test.lua",
    "tests/lua/ammo_converter_runtime_test.lua",
    "tests/lua/modelus_core_adoption_test.lua",
}) do
    expect(countOccurrences(suiteBlock, path) == 1,
        "planned test suite is registered exactly once: " .. path)
end
expect(countOccurrences(suiteBlock, "tests/lua/modelus_core_test.lua") == 1,
    "restricted core suite remains registered once")

local migratedPackFiles = {
    "mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootPane.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua",
    "mods/modelus/common/media/lua/client/weight-reducer/WeightReducerFuel.lua",
}
for _, path in ipairs(migratedPackFiles) do
    local file = assert(io.open(path, "r"))
    local source = file:read("*a")
    file:close()
    expect(not source:find("local function pack", 1, true),
        "tagged varargs implementation is centralized: " .. path)
end

for _, path in ipairs(coreFiles) do
    local file = assert(io.open(path, "r"))
    local source = file:read("*a")
    file:close()
    for dependency in source:gmatch("require%s*[\"']([^\"']+)[\"']") do
        expect(dependency:sub(1, 13) == "modelus-core/",
            "core dependency stays within modelus-core: " .. path .. " -> " .. dependency)
    end
end
return assertions
