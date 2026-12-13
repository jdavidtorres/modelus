local helper = assert(loadfile("tests/lua/support/unit_environment.lua"))()
local suites = {
    "modelus_core_test", "modelus_core_inventory_test", "modelus_core_selection_test",
    "auto_consolidate_policy_test", "auto_loot_policy_test", "auto_tailoring_policy_test",
    "auto_tidy_policy_test", "dual_back_policy_test", "canned_food_catalog_test",
    "nearby_loot_model_test", "weight_reducer_fuel_test", "weight_reducer_fuel_mass_test",
    "catalog_data_test", "auto_loot_diagnostics_test", "auto_tidy_magazine_packing_test",
    "multi_satchel_test", "player_real_capacity_test", "bootstrap_and_screen_test",
    "vehicle_part_replacement_test",
}
local failures = 0
for _, name in ipairs(suites) do
    local path = "tests/lua/unit/" .. name .. ".lua"
    local ok, count = pcall(helper.loadFile, path, helper.new(), helper)
    if not ok or type(count) ~= "number" or count <= 0 then
        failures = failures + 1
        io.stderr:write("FAIL " .. path .. ": " .. tostring(count) .. "\n")
    else
        print("PASS " .. path .. " (" .. count .. " assertions)")
    end
end
if failures > 0 then os.exit(1) end
