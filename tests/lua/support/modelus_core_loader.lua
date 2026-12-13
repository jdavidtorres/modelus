local Loader = {}
local installed = setmetatable({}, { __mode = "k" })

local paths = {
    ["modelus-core/RootInventoryCapacity"] = "mods/modelus/common/media/lua/client/modelus-core/RootInventoryCapacity.lua",
    ["modelus-core/SatchelWear"] = "mods/modelus/common/media/lua/client/modelus-core/SatchelWear.lua",
    ["modelus-core/ContainerDefinitionTuning"] = "mods/modelus/common/media/lua/client/modelus-core/ContainerDefinitionTuning.lua",
    ["modelus-core/EquippedHotbarActions"] = "mods/modelus/common/media/lua/client/modelus-core/EquippedHotbarActions.lua",
    ["modelus-core/EquippedWorldItemActions"] = "mods/modelus/common/media/lua/client/modelus-core/EquippedWorldItemActions.lua",
    ["modelus-core/VehicleRadial"] = "mods/modelus/common/media/lua/client/modelus-core/VehicleRadial.lua",
    ["modelus-core/InventoryTransfers"] = "mods/modelus/common/media/lua/client/modelus-core/InventoryTransfers.lua",
    ["modelus-core/TimedActionQueue"] = "mods/modelus/common/media/lua/client/modelus-core/TimedActionQueue.lua",
    ["modelus-core/FirearmActionSafety"] = "mods/modelus/common/media/lua/client/modelus-core/FirearmActionSafety.lua",
    ["modelus-core/FirearmReloading"] = "mods/modelus/common/media/lua/client/modelus-core/FirearmReloading.lua",
    ["modelus-core/RestWork"] = "mods/modelus/common/media/lua/client/modelus-core/RestWork.lua",
    ["modelus-core/EvolvedRecipePreparation"] = "mods/modelus/common/media/lua/client/modelus-core/EvolvedRecipePreparation.lua",
    ["modelus-core/InventoryCategories"] = "mods/modelus/common/media/lua/client/modelus-core/InventoryCategories.lua",
    ["modelus-core/LootContainers"] = "mods/modelus/common/media/lua/client/modelus-core/LootContainers.lua",
    ["modelus-core/CarryThreshold"] = "mods/modelus/common/media/lua/client/modelus-core/CarryThreshold.lua",
    ["modelus-core/CarriedContainerReconciler"] = "mods/modelus/common/media/lua/client/modelus-core/CarriedContainerReconciler.lua",
    ["modelus-core/WeaponMaintenance"] = "mods/modelus/common/media/lua/client/modelus-core/WeaponMaintenance.lua",
    ["modelus-core/Tables"] = "mods/modelus/common/media/lua/shared/modelus-core/Tables.lua",
    ["modelus-core/Diagnostics"] = "mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua",
    ["modelus-core/Varargs"] = "mods/modelus/common/media/lua/shared/modelus-core/Varargs.lua",
    ["modelus-core/Numbers"] = "mods/modelus/common/media/lua/shared/modelus-core/Numbers.lua",
    ["modelus-core/Lists"] = "mods/modelus/common/media/lua/shared/modelus-core/Lists.lua",
    ["modelus-core/ItemSelection"] = "mods/modelus/common/media/lua/shared/modelus-core/ItemSelection.lua",
    ["modelus-core/Inventory"] = "mods/modelus/common/media/lua/shared/modelus-core/Inventory.lua",
    ["modelus-core/FirearmSuppressorB42"] = "mods/modelus/common/media/lua/client/modelus-core/FirearmSuppressorB42.lua",
    ["improvised-suppressor/SuppressorPolicy"] = "mods/modelus/common/media/lua/shared/improvised-suppressor/SuppressorPolicy.lua",
    ["improvised-suppressor/ImprovisedSuppressor"] = "mods/modelus/common/media/lua/client/improvised-suppressor/ImprovisedSuppressor.lua",
    ["improvised-suppressor/ImprovisedSuppressorAction"] = "mods/modelus/common/media/lua/client/improvised-suppressor/ImprovisedSuppressorAction.lua",
}

function Loader.install(environment, fallbackRequire)
    if installed[environment] or rawget(environment, "__MODELUS_CORE_LOADER_INSTALLED") then
        installed[environment] = true
        return Loader
    end
    local cache = {}
    local originalRequire = environment.require
    if fallbackRequire == nil then fallbackRequire = originalRequire end
    if environment.unpack == nil then environment.unpack = unpack or table.unpack end
    installed[environment] = true
    environment.__MODELUS_CORE_LOADER_INSTALLED = true
    environment.require = function(name)
        local path = paths[name]
        if not path then
            if fallbackRequire then return fallbackRequire(name) end
            return nil
        end
        if cache[name] ~= nil then return cache[name] end
        local chunk, err = loadfile(path)
        if not chunk then error(err, 2) end
        setfenv(chunk, environment)
        local result = chunk()
        cache[name] = result
        return result
    end
    return Loader
end

return Loader
