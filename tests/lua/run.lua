if not setfenv then
    function setfenv(chunk, environment)
        local index = 1
        while true do
            local name = debug.getupvalue(chunk, index)
            if not name then break end
            if name == "_ENV" then
                debug.setupvalue(chunk, index, environment)
                break
            end
            index = index + 1
        end
        return chunk
    end
end

local nativeSetfenv = setfenv
local loaderChunk = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))
local CoreLoader = loaderChunk()
local coreConsumers = {
    ["client/modelus-core/RootInventoryCapacity.lua"] = true,
    ["client/player-real-capacity/PlayerRealCapacity.lua"] = true,
    ["client/multi-satchel/MultiSatchel.lua"] = true,
    ["client/modelus-core/SatchelWear.lua"] = true,
    ["client/modelus-core/FirearmActionSafety.lua"] = true,
    ["client/modelus-core/FirearmReloading.lua"] = true,
    ["client/modelus-core/RestWork.lua"] = true,
    ["client/modelus-core/EvolvedRecipePreparation.lua"] = true,
    ["client/auto-cook/AutoCook.lua"] = true,
    ["client/modelus-core/ContainerDefinitionTuning.lua"] = true,
    ["client/alice-gear-tuning/AliceGearTuning.lua"] = true,
    ["client/modelus-core/EquippedHotbarActions.lua"] = true,
    ["client/modelus-core/EquippedWorldItemActions.lua"] = true,
    ["client/equipped-actions/EquippedActions.lua"] = true,
    ["client/modelus-core/VehicleRadial.lua"] = true,
    ["client/modelus-core/InventoryTransfers.lua"] = true,
    ["client/modelus-core/InventoryCategories.lua"] = true,
    ["client/modelus-core/LootContainers.lua"] = true,
    ["client/auto-tidy/AutoTidyCategoryRouting.lua"] = true,
    ["client/auto-tidy/AutoTidyActions.lua"] = true,
    ["shared/modelus-core/Inventory.lua"] = true,
    ["client/modelus-core/CarryThreshold.lua"] = true,
    ["client/strength-carry-bonus/StrengthCarryBonus.lua"] = true,
    ["client/modelus-core/CarriedContainerReconciler.lua"] = true,
    ["client/modelus-core/WeaponMaintenance.lua"] = true,
    ["client/weight-reducer/CoffeeWeight.lua"] = true,
    ["client/hiking-backpack-reduction/HikingBackpackReduction.lua"] = true,
    ["client/auto-loot/AutoLootSources.lua"] = true,
    ["client/auto-tidy/AutoTidyRuntime.lua"] = true,
    ["client/nearby-loot/NearbyLootTransfer.lua"] = true,
    ["client/nearby-loot/NearbyLootPane.lua"] = true,
    ["client/weight-reducer/WeightReducerFuel.lua"] = true,
    ["shared/weight-reducer/WeightReducer.lua"] = true,
    ["client/auto-drink/AutoDrink.lua"] = true,
    ["client/clothing-comfort/ClothingComfort.lua"] = true,
    ["shared/auto-consolidate/ConsolidationPolicy.lua"] = true,
    ["shared/auto-tailoring/TailoringPolicy.lua"] = true,
    ["client/nearby-loot/NearbyLootModel.lua"] = true,
    ["client/auto-tidy/AutoTidyOrigins.lua"] = true,
    ["shared/change-bandage/ChangeBandagePolicy.lua"] = true,
    ["client/change-bandage/ChangeBandage.lua"] = true,
    ["client/change-bandage/ChangeBandageAction.lua"] = true,
    ["client/auto-loot/AutoLoot.lua"] = true,
    ["client/auto-eat/AutoEat.lua"] = true,
    ["client/auto-eat/AutoEatDiagnostics.lua"] = true,
    ["client/auto-consolidate/AutoConsolidate.lua"] = true,
    ["client/auto-tailoring/AutoTailoring.lua"] = true,
    ["client/auto-reload/AutoReload.lua"] = true,
    ["client/dual-back/DualBackModels.lua"] = true,
    ["client/auto-tidy/AutoTidy.lua"] = true,
    ["client/auto-tidy/AutoTidyMagazinePacking.lua"] = true,
    ["client/auto-loot/AutoLootDiagnostics.lua"] = true,
    ["client/nearby-loot/NearbyLootInventoryPage.lua"] = true,
    ["client/ammo-counter/AmmoCounter.lua"] = true,
    ["client/better-condition/BetterCondition.lua"] = true,
    ["client/free-hotwiring/FreeHotwiring.lua"] = true,
    ["client/ammo-converter/AmmoConverter.lua"] = true,
    ["client/ModelusMainScreen.lua"] = true,
    ["shared/ModelusBootstrap.lua"] = true,
    ["shared/item-identification/ItemIdentification.lua"] = true,
    ["server/ammo-loot-drop/AmmoLootDrop.lua"] = true,
    ["server/ammo-loot-drop-box/AmmoLootDropBox.lua"] = true,
    ["server/ammo-loot-drop-carton/AmmoLootDropCarton.lua"] = true,
    ["client/modelus-core/FirearmSuppressorB42.lua"] = true,
    ["shared/improvised-suppressor/SuppressorPolicy.lua"] = true,
    ["client/improvised-suppressor/ImprovisedSuppressor.lua"] = true,
    ["client/improvised-suppressor/ImprovisedSuppressorAction.lua"] = true,
}
setfenv = function(chunk, environment)
    local info = debug.getinfo(chunk, "S")
    local source = info and info.source or ""
    if type(environment) == "table" and type(environment.require) == "function" then
        for suffix in pairs(coreConsumers) do
            if source:find(suffix, 1, true) then
                CoreLoader.install(environment, environment.require)
                break
            end
        end
    end
    return nativeSetfenv(chunk, environment)
end

local root = "."
local syntaxFiles = {
    "mods/modelus/common/media/lua/client/modelus-core/RootInventoryCapacity.lua",
    "mods/modelus/common/media/lua/client/player-real-capacity/PlayerRealCapacity.lua",
    "tests/lua/player_real_capacity_runtime_test.lua",
    "tests/lua/multi_satchel_vanilla_test.lua",
    "mods/modelus/common/media/lua/client/multi-satchel/MultiSatchel.lua",
    "tests/lua/multi_satchel_policy_test.lua",
    "mods/modelus/common/media/lua/client/modelus-core/SatchelWear.lua",
    "tests/lua/manual_firearm_init_fallback_test.lua",
    "mods/modelus/common/media/lua/client/modelus-core/EvolvedRecipePreparation.lua",
    "mods/modelus/common/media/lua/client/auto-cook/AutoCook.lua",
    "tests/lua/auto_cook_runtime_test.lua",
    "tests/lua/auto_cook_vanilla_test.lua",
    "mods/modelus/common/media/lua/client/modelus-core/ContainerDefinitionTuning.lua",
    "mods/modelus/common/media/lua/client/alice-gear-tuning/AliceGearTuning.lua",
    "tests/lua/alice_gear_tuning_test.lua",
    "mods/modelus/common/media/lua/client/modelus-core/EquippedHotbarActions.lua",
    "mods/modelus/common/media/lua/client/modelus-core/WeaponMaintenance.lua",
    "mods/modelus/common/media/lua/client/modelus-core/EquippedWorldItemActions.lua",
    "mods/modelus/common/media/lua/client/equipped-actions/EquippedActions.lua",
    "tests/lua/equipped_action_access_test.lua",
    "tests/lua/equipped_action_access_vanilla_test.lua",
    "mods/modelus/common/media/lua/client/modelus-core/VehicleRadial.lua",
    "tests/lua/free_hotwiring_runtime_test.lua",
    "mods/modelus/common/media/lua/client/modelus-core/InventoryTransfers.lua",
    "mods/modelus/common/media/lua/client/modelus-core/TimedActionQueue.lua",
    "mods/modelus/common/media/lua/client/modelus-core/FirearmActionSafety.lua",
    "mods/modelus/common/media/lua/client/modelus-core/FirearmReloading.lua",
    "mods/modelus/common/media/lua/client/modelus-core/RestWork.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyMagazinePacking.lua",
    "tests/lua/auto_tidy_magazine_packing_test.lua",
    "mods/modelus/common/media/lua/client/modelus-core/InventoryCategories.lua",
    "mods/modelus/common/media/lua/client/modelus-core/LootContainers.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyCategoryRouting.lua",
    "tests/lua/auto_tidy_category_routing_test.lua",
    "tests/lua/auto_tidy_category_routing_vanilla_test.lua",
    "tests/lua/inventory_transfers_batch_vanilla_test.lua",
    "tests/lua/auto_automation_release_integration_test.lua",
    "tests/lua/auto_loot_container_optout_test.lua",
    "mods/modelus/common/media/lua/client/modelus-core/CarryThreshold.lua",
    "mods/modelus/common/media/lua/client/strength-carry-bonus/StrengthCarryBonus.lua",
    "tests/lua/strength_carry_bonus_runtime_test.lua",
    "mods/modelus/common/media/lua/client/modelus-core/CarriedContainerReconciler.lua",
    "mods/modelus/common/media/lua/client/weight-reducer/CoffeeWeight.lua",
    "tests/lua/coffee_weight_runtime_test.lua",
    "mods/modelus/common/media/lua/client/hiking-backpack-reduction/HikingBackpackReduction.lua",
    "tests/lua/hiking_backpack_reduction_test.lua",
    "mods/modelus/common/media/lua/shared/change-bandage/ChangeBandagePolicy.lua",
    "mods/modelus/common/media/lua/client/change-bandage/ChangeBandageAction.lua",
    "mods/modelus/common/media/lua/client/change-bandage/ChangeBandage.lua",
    "tests/lua/change_bandage_runtime_test.lua",
    "tests/lua/change_bandage_vanilla_test.lua",
    "tests/lua/ammo_counter_runtime_test.lua",
    "tests/lua/legacy_client_modules_test.lua",
    "tests/lua/ammo_loot_drop_test.lua",
    "tests/lua/bootstrap_smoke_test.lua",
    "tests/lua/ammo_converter_runtime_test.lua",
    "tests/lua/modelus_core_adoption_test.lua",
    "mods/modelus/common/media/lua/shared/auto-consolidate/ConsolidationPolicy.lua",
    "mods/modelus/common/media/lua/shared/dual-back/DualBackPolicy.lua",
    "mods/modelus/common/media/lua/shared/dual-back/DualBackLocations.lua",
    "mods/modelus/common/media/lua/client/dual-back/DualBackModels.lua",
    "mods/modelus/common/media/lua/client/dual-back/DualBack.lua",
    "mods/modelus/common/media/lua/client/auto-consolidate/AutoConsolidate.lua",
    "mods/modelus/common/media/lua/shared/auto-loot/AutoLootPolicy.lua",
    "mods/modelus/common/media/lua/client/auto-loot/AutoLootDiagnostics.lua",
    "mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua",
    "mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua",
    "mods/modelus/common/media/lua/shared/auto-eat/CannedFoodCatalog.lua",
    "mods/modelus/common/media/lua/client/auto-eat/AutoEatCans.lua",
    "mods/modelus/common/media/lua/client/auto-eat/AutoEatDiagnostics.lua",
    "mods/modelus/common/media/lua/client/auto-eat/AutoEat.lua",
    "mods/modelus/common/media/lua/client/auto-drink/AutoDrink.lua",
    "mods/modelus/common/media/lua/client/ammo-counter/AmmoCounter.lua",
    "mods/modelus/common/media/lua/client/better-condition/BetterCondition.lua",
    "mods/modelus/common/media/lua/client/free-hotwiring/FreeHotwiring.lua",
    "mods/modelus/common/media/lua/server/ammo-loot-drop/AmmoLootDrop.lua",
    "mods/modelus/common/media/lua/server/ammo-loot-drop-box/AmmoLootDropBox.lua",
    "mods/modelus/common/media/lua/server/ammo-loot-drop-carton/AmmoLootDropCarton.lua",
    "mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Tables.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Varargs.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Numbers.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Lists.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/ItemSelection.lua",
    "mods/modelus/common/media/lua/shared/modelus-core/Inventory.lua",
    "tests/lua/support/modelus_core_loader.lua",
    "mods/modelus/common/media/lua/shared/weight-reducer/WeightReducerCatalog.generated.lua",
    "mods/modelus/common/media/lua/client/weight-reducer/WeightReducerFuel.lua",
    "mods/modelus/common/media/lua/shared/ammo-converter/AmmoConverterCatalog.generated.lua",
    "mods/modelus/common/media/lua/client/ammo-converter/AmmoConverter.lua",
    "mods/modelus/common/media/lua/shared/item-identification/ItemIdentification.lua",
    "mods/modelus/common/media/lua/shared/auto-tailoring/TailoringPolicy.lua",
    "mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua",
    "mods/modelus/common/media/lua/client/auto-reload/AutoReload.lua",
    "mods/modelus/common/media/lua/shared/auto-tidy/AutoTidyPolicy.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyActions.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua",
    "tests/lua/auto_tidy_diagnostics_test.lua",
    "tests/lua/auto_tidy_tailoring_test.lua",
    "tests/lua/auto_tidy_tailoring_vanilla_test.lua",
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidy.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootPane.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua",
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLoot.lua",
    "mods/modelus/common/media/lua/client/clothing-comfort/ClothingComfort.lua",
    "tests/lua/clothing_comfort_runtime_test.lua",
    "tests/lua/modelus_core_test.lua",
    "tests/lua/modelus_core_selection_test.lua",
    "tests/lua/modelus_core_inventory_test.lua",
    "mods/modelus/common/media/lua/client/ModelusMainScreen.lua",
    "mods/modelus/common/media/lua/shared/ModelusBootstrap.lua",
    "tests/lua/auto_consolidate_policy_test.lua",
    "tests/lua/dual_back_policy_test.lua",
    "tests/lua/dual_back_locations_test.lua",
    "tests/lua/dual_back_models_test.lua",
    "tests/lua/dual_back_runtime_test.lua",
    "tests/lua/dual_back_vanilla_hotbar_test.lua",
    "tests/lua/auto_consolidate_runtime_test.lua",
    "tests/lua/auto_tailoring_policy_test.lua",
    "tests/lua/auto_tailoring_runtime_test.lua",
    "tests/lua/auto_loot_policy_test.lua",
    "tests/lua/auto_loot_sources_test.lua",
    "tests/lua/auto_loot_runtime_test.lua",
    "tests/lua/auto_loot_diagnostics_test.lua",
    "tests/lua/canned_food_catalog_test.lua",
    "tests/lua/auto_eat_cans_runtime_test.lua",
    "tests/lua/auto_eat_runtime_test.lua",
    "tests/lua/auto_drink_runtime_test.lua",
    "tests/lua/auto_consumption_vanilla_test.lua",
    "tests/lua/catalog_guard_test.lua",
    "tests/lua/weight_reducer_runtime_test.lua",
    "tests/lua/weight_reducer_fuel_test.lua",
    "tests/lua/auto_reload_runtime_test.lua",
    "tests/lua/auto_tidy_policy_test.lua",
    "tests/lua/auto_tidy_runtime_test.lua",
    "tests/lua/auto_tidy_vanilla_test.lua",
    "tests/lua/nearby_loot_model_test.lua",
    "tests/lua/nearby_loot_drag_test.lua",
    "tests/lua/nearby_loot_runtime_test.lua",
    "tests/lua/nearby_loot_ui_test.lua",
    "tests/lua/nearby_loot_vanilla_test.lua",
    "mods/modelus/common/media/lua/client/modelus-core/FirearmSuppressorB42.lua",
    "mods/modelus/common/media/lua/shared/improvised-suppressor/SuppressorPolicy.lua",
    "mods/modelus/common/media/lua/client/improvised-suppressor/ImprovisedSuppressor.lua",
    "mods/modelus/common/media/lua/client/improvised-suppressor/ImprovisedSuppressorAction.lua",
    "tests/lua/improvised_suppressor_runtime_test.lua",
    "tests/lua/better_condition_vanilla_test.lua",
    "tests/lua/improvised_suppressor_vanilla_test.lua"
}

local failures = 0
for _, path in ipairs(syntaxFiles) do
    local chunk, err = loadfile(root .. "/" .. path)
    if not chunk then
        failures = failures + 1
        io.stderr:write("FAIL syntax " .. path .. ": " .. tostring(err) .. "\n")
    else
        print("PASS syntax " .. path)
    end
end

local suites = {
    "tests/lua/player_real_capacity_runtime_test.lua",
    "tests/lua/multi_satchel_vanilla_test.lua",
    "tests/lua/multi_satchel_policy_test.lua",
    "tests/lua/manual_firearm_init_fallback_test.lua",
    "tests/lua/auto_cook_runtime_test.lua",
    "tests/lua/auto_cook_vanilla_test.lua",
    "tests/lua/alice_gear_tuning_test.lua",
    "tests/lua/equipped_action_access_test.lua",
    "tests/lua/equipped_action_access_vanilla_test.lua",
    "tests/lua/free_hotwiring_runtime_test.lua",
    "tests/lua/auto_tidy_category_routing_test.lua",
    "tests/lua/auto_tidy_category_routing_vanilla_test.lua",
    "tests/lua/inventory_transfers_batch_vanilla_test.lua",
    "tests/lua/auto_automation_release_integration_test.lua",
    "tests/lua/auto_loot_container_optout_test.lua",
    "tests/lua/strength_carry_bonus_runtime_test.lua",
    "tests/lua/coffee_weight_runtime_test.lua",
    "tests/lua/hiking_backpack_reduction_test.lua",
    "tests/lua/change_bandage_runtime_test.lua",
    "tests/lua/change_bandage_vanilla_test.lua",
    "tests/lua/ammo_counter_runtime_test.lua",
    "tests/lua/legacy_client_modules_test.lua",
    "tests/lua/better_condition_vanilla_test.lua",
    "tests/lua/ammo_loot_drop_test.lua",
    "tests/lua/bootstrap_smoke_test.lua",
    "tests/lua/ammo_converter_runtime_test.lua",
    "tests/lua/modelus_core_adoption_test.lua",
    "tests/lua/modelus_core_test.lua",
    "tests/lua/modelus_core_selection_test.lua",
    "tests/lua/modelus_core_inventory_test.lua",
    "tests/lua/auto_consolidate_policy_test.lua",
    "tests/lua/dual_back_policy_test.lua",
    "tests/lua/dual_back_locations_test.lua",
    "tests/lua/dual_back_models_test.lua",
    "tests/lua/dual_back_runtime_test.lua",
    "tests/lua/dual_back_vanilla_hotbar_test.lua",
    "tests/lua/auto_consolidate_runtime_test.lua",
    "tests/lua/auto_tailoring_policy_test.lua",
    "tests/lua/auto_tailoring_runtime_test.lua",
    "tests/lua/auto_loot_policy_test.lua",
    "tests/lua/auto_loot_sources_test.lua",
    "tests/lua/auto_loot_runtime_test.lua",
    "tests/lua/auto_loot_diagnostics_test.lua",
    "tests/lua/canned_food_catalog_test.lua",
    "tests/lua/auto_eat_cans_runtime_test.lua",
    "tests/lua/auto_eat_runtime_test.lua",
    "tests/lua/auto_drink_runtime_test.lua",
    "tests/lua/auto_consumption_vanilla_test.lua",
    "tests/lua/catalog_guard_test.lua",
    "tests/lua/weight_reducer_runtime_test.lua",
    "tests/lua/weight_reducer_fuel_test.lua",
    "tests/lua/auto_reload_runtime_test.lua",
    "tests/lua/auto_tidy_policy_test.lua",
    "tests/lua/auto_tidy_runtime_test.lua",
    "tests/lua/auto_tidy_magazine_packing_test.lua",
    "tests/lua/auto_tidy_diagnostics_test.lua",
    "tests/lua/auto_tidy_tailoring_test.lua",
    "tests/lua/auto_tidy_tailoring_vanilla_test.lua",
    "tests/lua/auto_tidy_vanilla_test.lua",
    "tests/lua/nearby_loot_model_test.lua",
    "tests/lua/nearby_loot_drag_test.lua",
    "tests/lua/nearby_loot_runtime_test.lua",
    "tests/lua/nearby_loot_ui_test.lua",
    "tests/lua/nearby_loot_vanilla_test.lua",
    "tests/lua/clothing_comfort_runtime_test.lua",
    "tests/lua/improvised_suppressor_runtime_test.lua",
    "tests/lua/improvised_suppressor_vanilla_test.lua"
}
for _, path in ipairs(suites) do
    local chunk, loadError = loadfile(root .. "/" .. path)
    if not chunk then
        failures = failures + 1
        io.stderr:write("FAIL load " .. path .. ": " .. tostring(loadError) .. "\n")
    else
        local ok, suiteError = pcall(chunk)
        if not ok then
            failures = failures + 1
            io.stderr:write("FAIL " .. path .. ": " .. tostring(suiteError) .. "\n")
        else
            print("PASS " .. path .. " (" .. tostring(suiteError) .. " assertions)")
        end
    end
end

if failures > 0 then
    io.stderr:write(tostring(failures) .. " failure(s)\n")
    os.exit(1)
end
print("All Lua checks passed.")
