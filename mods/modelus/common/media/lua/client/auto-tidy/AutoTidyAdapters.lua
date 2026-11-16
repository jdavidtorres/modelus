require "ISUI/ISInventoryPaneContextMenu"

ModelusAutoTidyAdapters = ModelusAutoTidyAdapters or {}
local Adapters = ModelusAutoTidyAdapters
local traceOk, Trace = pcall(require, "auto-tidy/AutoTidyDiagnostics")
if not traceOk or type(Trace) ~= "table" or type(Trace.emit) ~= "function"
        or type(Trace.id) ~= "function" or type(Trace.item) ~= "function"
        or type(Trace.action) ~= "function" or type(Trace.begin) ~= "function"
        or type(Trace.associate) ~= "function" or type(Trace.finish) ~= "function" then
    Trace = { emit=function() end, id=function() return "unknown" end,
        item=function() return "unknown" end, action=function() return "unknown" end,
        begin=function() return "unknown" end, associate=function() end, finish=function() end }
end

local function bind(name, wrap)
    local original = ISInventoryPaneContextMenu[name]
    if type(original) ~= "function" or Adapters.originals[name] then return end
    Adapters.originals[name] = original
    ISInventoryPaneContextMenu[name] = wrap(original)
end

function Adapters.install(runtime)
    if Adapters.installed then return true end
    if not Adapters.canInstall() then return false end
    Adapters.originals = Adapters.originals or {}
    bind("onEjectMagazine", function(original)
        return function(playerObj, weapon)
            return ModelusAutoTidyRuntime.withOperation(playerObj, "firearm", weapon, nil, original, playerObj, weapon)
        end
    end)
    bind("onInsertMagazine", function(original)
        return function(playerObj, weapon, magazine)
            return ModelusAutoTidyRuntime.withOperation(playerObj, "firearm", weapon, nil, original, playerObj, weapon, magazine)
        end
    end)
    bind("onRackGun", function(original)
        return function(playerObj, weapon)
            return ModelusAutoTidyRuntime.withOperation(playerObj, "firearm", weapon, nil, original, playerObj, weapon)
        end
    end)
    bind("onLoadBulletsIntoFirearm", function(original)
        return function(playerObj, weapon)
            return ModelusAutoTidyRuntime.withOperation(playerObj, "firearm", weapon, nil, original, playerObj, weapon)
        end
    end)
    bind("onUnloadBulletsFromFirearm", function(original)
        return function(playerObj, weapon)
            return ModelusAutoTidyRuntime.withOperation(playerObj, "firearm", weapon, nil, original, playerObj, weapon)
        end
    end)
    bind("onLoadBulletsInMagazine", function(original)
        return function(playerObj, magazine, ammoCount)
            return ModelusAutoTidyRuntime.withOperation(playerObj, "firearm", magazine, nil, original, playerObj, magazine, ammoCount)
        end
    end)
    bind("onUnloadBulletsFromMagazine", function(original)
        return function(playerObj, magazine)
            return ModelusAutoTidyRuntime.withOperation(playerObj, "firearm", magazine, nil, original, playerObj, magazine)
        end
    end)
    bind("onDrinkFluid", function(original)
        return function(item, percent, playerObj, openingRecipe, realItem)
            return ModelusAutoTidyRuntime.withOperation(playerObj, "drink", item, openingRecipe,
                original, item, percent, playerObj, openingRecipe, realItem)
        end
    end)
    bind("onDrinkForThirst", function(original)
        return function(waterContainer, playerObj, percent, openingRecipe)
            return ModelusAutoTidyRuntime.withOperation(playerObj, "drink", waterContainer, openingRecipe,
                original, waterContainer, playerObj, percent, openingRecipe)
        end
    end)
    bind("eatItem", function(original)
        return function(item, percentage, player, openingRecipe, eatPercentage)
            return ModelusAutoTidyRuntime.withOperation(getSpecificPlayer(player), "eat", item, openingRecipe,
                original, item, percentage, player, openingRecipe, eatPercentage)
        end
    end)
    bind("onRemoveUpgradeWeapon", function(original)
        return function(weapon, part, playerObj)
            return ModelusAutoTidyRuntime.withOperation(playerObj, "firearm", weapon, nil,
                original, weapon, part, playerObj)
        end
    end)
    bind("onUpgradeWeapon", function(original)
        return function(weapon, part, player)
            return ModelusAutoTidyRuntime.withOperation(player, "firearm", weapon, nil,
                original, weapon, part, player)
        end
    end)
    bind("repairClothing", function(original)
        return function(player, clothing, part, fabric, thread, needle)
            Trace.emit("operation.entry", { kind="manual-single", player=player, target=clothing,
                clothing=clothing, part=part, fabric=fabric, thread=thread, needle=needle })
            return ModelusAutoTidyRuntime.withOperation(player, "tailoring", clothing, nil,
                original, player, clothing, part, fabric, thread, needle)
        end
    end)
    bind("repairAllClothing", function(original)
        return function(player, clothing, parts, fabric, thread, needle, onlyHoles)
            Trace.emit("operation.entry", { kind="manual-all", player=player, target=clothing,
                clothing=clothing, parts=parts, fabric=fabric, thread=thread, needle=needle,
                onlyHoles=onlyHoles })
            return ModelusAutoTidyRuntime.withOperation(player, "tailoring", clothing, nil,
                original, player, clothing, parts, fabric, thread, needle, onlyHoles)
        end
    end)
    Adapters.installed = true
    return true
end

function Adapters.canInstall()
    if type(ISInventoryPaneContextMenu) ~= "table" then return false end
    for _, name in ipairs({ "onEjectMagazine", "onInsertMagazine", "onRackGun",
            "onLoadBulletsIntoFirearm", "onUnloadBulletsFromFirearm", "onLoadBulletsInMagazine",
            "onUnloadBulletsFromMagazine", "onDrinkFluid", "onDrinkForThirst", "eatItem",
            "onRemoveUpgradeWeapon", "onUpgradeWeapon" }) do
        if type(ISInventoryPaneContextMenu[name]) ~= "function" then return false end
    end
    return true
end

return Adapters
