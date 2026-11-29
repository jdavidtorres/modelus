local Inventory = require "modelus-core/Inventory"
local ItemSelection = require "modelus-core/ItemSelection"
local Preparation = require "modelus-core/EvolvedRecipePreparation"

ModelusAutoCook = ModelusAutoCook or {}
local AutoCook = ModelusAutoCook

local function choose(candidates)
    local best
    for _, candidate in ipairs(candidates) do
        if not best or (best.secondary and not candidate.secondary)
                or (best.secondary == candidate.secondary and candidate.uses < best.uses) then
            best = candidate
        end
    end
    return best
end

function AutoCook.onFillInventoryObjectContextMenu(playerNum, context, items)
    if playerNum ~= 0 then return end
    local ok = pcall(function()
        local player = getSpecificPlayer(0)
        if not Inventory.isLocalSinglePlayer(player) then return end
        local base = ItemSelection.getSingleContextItem(items)
        if not base then return end
        local rows, names = Preparation.describe(player, base), {}
        for _, row in ipairs(rows) do names[row.name] = (names[row.name] or 0) + 1 end
        for _, row in ipairs(rows) do
            local recipe, source = row.recipe, row.source
            local name = row.name
            if names[name] > 1 then name = name .. " (" .. row.key .. ")" end
            context:addOption(getText("ContextMenu_ModelusAutoCookRecipe", name), nil, function()
                Preparation.start(player, base, recipe, source, choose)
            end)
        end
    end)
    return ok
end

function AutoCook.install()
    if AutoCook.installed then return true end
    local names = { "OnFillInventoryObjectContextMenu", "OnPlayerUpdate", "OnPlayerDeath", "OnGameStart" }
    if not Events then return false end
    for _, name in ipairs(names) do
        if not Events[name] or type(Events[name].Add) ~= "function" then return false end
    end
    Events.OnFillInventoryObjectContextMenu.Add(AutoCook.onFillInventoryObjectContextMenu)
    Events.OnPlayerUpdate.Add(Preparation.update)
    Events.OnPlayerDeath.Add(Preparation.cancel)
    Events.OnGameStart.Add(Preparation.reset)
    AutoCook.installed = true
    return true
end

AutoCook.install()
return AutoCook
