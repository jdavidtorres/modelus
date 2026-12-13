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
    "mods/modelus/common/media/lua/client/modelus-core/RootInventoryCapacity.lua",
    "mods/modelus/common/media/lua/client/player-real-capacity/PlayerRealCapacity.lua",
    "mods/modelus/common/media/lua/client/multi-satchel/MultiSatchel.lua",
    "mods/modelus/common/media/lua/client/modelus-core/SatchelWear.lua",
    "mods/modelus/common/media/lua/client/modelus-core/ContainerDefinitionTuning.lua",
    "mods/modelus/common/media/lua/client/alice-gear-tuning/AliceGearTuning.lua",
    "mods/modelus/common/media/lua/client/modelus-core/EquippedHotbarActions.lua",
    "mods/modelus/common/media/lua/client/modelus-core/EquippedWorldItemActions.lua",
    "mods/modelus/common/media/lua/client/equipped-actions/EquippedActions.lua",
    "mods/modelus/common/media/lua/client/modelus-core/VehicleRadial.lua",
    "mods/modelus/common/media/lua/client/modelus-core/InventoryTransfers.lua",
    "mods/modelus/common/media/lua/client/modelus-core/TimedActionQueue.lua",
    "mods/modelus/common/media/lua/client/modelus-core/FirearmActionSafety.lua",
    "mods/modelus/common/media/lua/client/modelus-core/FirearmReloading.lua",
    "mods/modelus/common/media/lua/client/modelus-core/RestWork.lua",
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
    "mods/modelus/common/media/lua/client/auto-tidy/AutoTidyMagazinePacking.lua",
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
    "mods/modelus/common/media/lua/client/auto-cook/AutoCook.lua",
    "mods/modelus/common/media/lua/client/improvised-suppressor/ImprovisedSuppressor.lua",
    "mods/modelus/common/media/lua/client/improvised-suppressor/ImprovisedSuppressorAction.lua",
    "mods/modelus/common/media/lua/client/modelus-core/EvolvedRecipePreparation.lua",
    "mods/modelus/common/media/lua/client/modelus-core/FirearmSuppressorB42.lua",
    "mods/modelus/common/media/lua/client/modelus-core/WeaponMaintenance.lua",
    "mods/modelus/common/media/lua/shared/improvised-suppressor/SuppressorPolicy.lua",
}
local root = "mods/modelus/common/media/lua"
local function scanProductionFiles()
    local command
    if package.config:sub(1, 1) == "\\" then
        -- On native Windows, run from the repository root: lua tests/lua/run.lua
        command = [[powershell.exe -NoLogo -NoProfile -NonInteractive -Command "$ErrorActionPreference = 'Stop'; [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding; $root = Get-Item -LiteralPath 'mods/modelus/common/media/lua' -Force; if (-not $root.PSIsContainer -or ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid production root' }; $base = $root.FullName.TrimEnd([char]92, [char]47); function Walk($directory) { Get-ChildItem -LiteralPath $directory -Force | ForEach-Object { $entry = $_; if (-not ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) { if ($entry.PSIsContainer) { Walk $entry.FullName } elseif ($entry.Name.EndsWith('.lua', [StringComparison]::Ordinal)) { $suffix = $entry.FullName.Substring($base.Length + 1).Replace([char]92, [char]47); [Console]::Write('mods/modelus/common/media/lua/' + $suffix + [char]0) } } } }; Walk $base; [Console]::Write('__MODELUS_LUA_SCAN_OK__' + [char]0)"]]
    else
        command = "[ -d 'mods/modelus/common/media/lua' ] && [ ! -L 'mods/modelus/common/media/lua' ] && find 'mods/modelus/common/media/lua' -type f -name '*.lua' -print0 && printf '%s\\000' '__MODELUS_LUA_SCAN_OK__'"
    end
    local ok, pipe = pcall(function() return io.popen(command, "r") end)
    assert(ok and pipe, "production scan failed: environment cannot execute filesystem traversal")
    local readOk, output = pcall(function() return pipe:read("*a") end)
    pcall(function() pipe:close() end)
    local marker = "__MODELUS_LUA_SCAN_OK__"
    assert(readOk and output and output:sub(-#marker - 1) == marker .. "\0",
        "production scan failed: environment cannot execute filesystem traversal or success marker is missing")
    local files, pos, count = {}, 1, 0
    while pos <= #output do
        local last = output:find("\0", pos, true)
        assert(last, "production scan failed: malformed output")
        local path = output:sub(pos, last - 1)
        pos = last + 1
        if path == marker and pos == #output + 1 then break end
        assert(path:sub(1, #root + 1) == root .. "/" and path:sub(-4) == ".lua"
            and not files[path], "production scan failed: invalid or duplicate path: " .. path)
        files[path], count = true, count + 1
    end
    assert(count > 0, "production scan failed: no production Lua files discovered")
    return files, count
end

local function isCorePath(path)
    return path:match("^client/modelus%-core/") or path:match("^shared/modelus%-core/")
        or path:match("^server/modelus%-core/")
end

-- Exact native integration sites, retained behind their feature-triggered installers.
local eventIntegrationExceptions = {
    ["client/modelus-core/RootInventoryCapacity.lua"] = {
        "local okCreate = pcall(function() Events.OnCreatePlayer.Add(onCreatePlayer) end)",
        "local okStart = pcall(function() Events.OnGameStart.Add(onGameStart) end)",
    },
    ["client/modelus-core/SatchelWear.lua"] = { "local events = Events" },
    ["client/modelus-core/FirearmActionSafety.lua"] = {
        'register(Events and Events.OnGameStart, "Events.OnGameStart.Add", onGameStart)',
        'register(Events and Events.OnPlayerUpdate, "Events.OnPlayerUpdate.Add", onFirstPlayerUpdate)',
    },
    ["client/modelus-core/ContainerDefinitionTuning.lua"] = {
        "Events.OnInitWorld.Add(onInitWorld)", "Events.OnGameStart.Add(onGameStart)",
    }, -- World-init and game-start tuning.
    ["client/modelus-core/CarriedContainerReconciler.lua"] = {
        "Events.OnGameStart.Add(onGameStart)", "Events.OnPlayerUpdate.Add(onPlayerUpdate)",
    }, -- Game-start and player-update reconciliation.
    ["client/modelus-core/CarryThreshold.lua"] = {
        "local ok, event = pcall(function() return Events.OnTick end)",
        "ok = pcall(function() event.Add(onTick) end)",
    }, -- OnTick lookup and indirect registration.
    ["client/modelus-core/WeaponMaintenance.lua"] = {
        "if Events == nil or Events.OnHitZombie == nil",
        'or type(Events.OnHitZombie.Add) ~= "function" then',
        'error("Events.OnHitZombie.Add unavailable")',
        "Events.OnHitZombie.Add(callback)",
    }, -- Guarded OnHitZombie installation.
    ["client/modelus-core/FirearmSuppressorB42.lua"] = {
        "local function resolveEventFunction(eventName, methodName, operation, phase)",
        "local eventOk, event = pcall(function() return Events[eventName] end)",
        "local function removeEventHandler(eventName, handler, phase, operation)",
        'local event, remove = resolveEventFunction(eventName, "Remove", operation, phase)',
        'local event, add = resolveEventFunction("OnFillInventoryObjectContextMenu", "Add", "menu.add", "install")',
        'local _, remove = resolveEventFunction("OnFillInventoryObjectContextMenu", "Remove",',
        'local removed = removeEventHandler("OnFillInventoryObjectContextMenu", handler, phase or "uninstall",',
        'local event, add = resolveEventFunction("OnPreFillInventoryObjectContextMenu", "Add",',
        'local _, remove = resolveEventFunction("OnPreFillInventoryObjectContextMenu", "Remove",',
        'local removed = removeEventHandler("OnPreFillInventoryObjectContextMenu", handler,',
    }, -- B42 menu event lookup, registration and rollback helpers.
}
local coreDependencyExceptions = {
    ["client/modelus-core/SatchelWear.lua"] = {
        "TimedActions/ISWearClothing", "TimedActions/ISUnequipAction",
        "TimedActions/ISEquipWeaponAction", "TimedActions/ISTransferAction",
    },
    -- Native recipe adapter prerequisites.
    ["client/modelus-core/EvolvedRecipePreparation.lua"] = {
        "ISUI/ISInventoryPaneContextMenu", "TimedActions/ISTimedActionQueue",
        "TimedActions/ISInventoryTransferAction", "TimedActions/ISAddItemInRecipe",
    },
    -- Pure policy supplies the suppressor adapter's conversion markers.
    ["client/modelus-core/FirearmSuppressorB42.lua"] = { "improvised-suppressor/SuppressorPolicy" },
}

local function checkExactSites(path, actual, exceptions, label)
    local remaining = {}
    for _, text in ipairs(exceptions[path] or {}) do remaining[text] = (remaining[text] or 0) + 1 end
    for _, text in ipairs(actual) do
        expect((remaining[text] or 0) > 0, label .. " unexpected in " .. path .. ": " .. text)
        remaining[text] = remaining[text] - 1
    end
    for text, count in pairs(remaining) do
        expect(count == 0, label .. " missing in " .. path .. ": " .. text)
    end
    exceptions[path] = nil
end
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
end
local diskFiles, diskCount = scanProductionFiles()
local unlisted, missing = {}, {}
for path in pairs(diskFiles) do if not sources[path] then unlisted[#unlisted + 1] = path end end
for path in pairs(sources) do if not diskFiles[path] then missing[#missing + 1] = path end end
table.sort(unlisted)
table.sort(missing)
expect(#unlisted == 0 and #missing == 0,
    "production manifest differs from disk; unlisted on disk: " .. table.concat(unlisted, ", ")
        .. "; listed but not on disk: " .. table.concat(missing, ", "))
print("production Lua inventory: " .. diskCount .. " files")
for _, path in ipairs(productionFiles) do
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
    local relativePath = path:sub(#root + 2)
    if isCorePath(relativePath) then
        local sites = {}
        for line in source:gmatch("[^\n]+") do
            if line:find("Events", 1, true)
                or (relativePath == "client/modelus-core/FirearmSuppressorB42.lua"
                    and (line:find("resolveEventFunction", 1, true) or line:find("removeEventHandler", 1, true)))
                or (relativePath == "client/modelus-core/CarryThreshold.lua" and line:find("event.Add(", 1, true)) then
                sites[#sites + 1] = line:match("^%s*(.-)%s*$")
            end
        end
        checkExactSites(relativePath, sites, eventIntegrationExceptions, "core event integration")
        local dependencies = {}
        for dependency in source:gmatch("require%s*[\"']([^\"']+)[\"']") do
            if dependency:sub(1, 13) ~= "modelus-core/" then
                dependencies[#dependencies + 1] = dependency
            end
        end
        checkExactSites(relativePath, dependencies, coreDependencyExceptions, "core dependency")
    end
end
for path in pairs(eventIntegrationExceptions) do expect(false, "core event integration unused exception: " .. path) end
for path in pairs(coreDependencyExceptions) do error("core dependency unused exception: " .. path) end
expect(countOccurrences(coreMapBlock, '["shared/modelus-core/Inventory.lua"]') == 1,
    "shared Inventory fixture uses the core loader exactly once")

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
    "tests/lua/player_real_capacity_runtime_test.lua",
    "tests/lua/multi_satchel_vanilla_test.lua",
    "tests/lua/multi_satchel_policy_test.lua",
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

return assertions
