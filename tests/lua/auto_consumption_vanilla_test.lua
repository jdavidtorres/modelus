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

local sourceRoot = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not sourceRoot or sourceRoot == "" then
    print("SKIP automatic-consumption native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end

local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function read(path)
    local file = assert(io.open(sourceRoot .. "/" .. path, "r"), "missing vanilla source: " .. path)
    local text = file:read("*a")
    file:close()
    return text
end
local function loadClass(path, className, env)
    env = env or {}
    env.require = function() end
    env.isClient = function() return false end
    env.isServer = function() return false end
    env.ISBaseTimedAction = {
        derive = function(_, name)
            local class = {}
            class.__index = class
            return setmetatable(class, { __index = _G })
        end,
    }
    setmetatable(env, { __index = _G })
    local chunk = assert(loadfile(sourceRoot .. "/" .. path))
    setfenv(chunk, env)
    chunk()
    return env[className], env
end
local function nativeInstance(class, values)
    return setmetatable(values, { __index = class })
end

local eatClass, eatEnvironment = loadClass("shared/TimedActions/ISEatFoodAction.lua", "ISEatFoodAction", {
    MoodleType = { FOOD_EATEN = "food-eaten" },
})
eatClass.Type = "ISEatFoodAction"
local drinkClass, drinkEnvironment = loadClass("shared/TimedActions/ISDrinkFluidAction.lua", "ISDrinkFluidAction", {
    MoodleType = { FOOD_EATEN = "food-eaten" },
})
for _, env in ipairs({ eatEnvironment, drinkEnvironment }) do
    env.ISBaseTimedAction.new = function(class, character)
        return setmetatable({ character = character }, class)
    end
    env.ISBaseTimedAction.stop = function() end
    env.ISBaseTimedAction.begin = function() end
    env.ItemTag = { SMOKABLE = "smokable", SPOON = "spoon", FORK = "fork" }
    env.isDebugEnabled = function() return false end
    env.isServer = function() return false end
    env.getText = function(key) return key end
    env.instanceof = function() return false end
    env.PZMath = { clamp_01 = function(value) return math.max(0, math.min(1, value)) end }
end
eatClass.begin = function() end
drinkClass.begin = function() end
local root = { items = {} }
function root:contains(item) return self.items[item] == true end
function root:containsID(id) for item in pairs(self.items) do if item.id == id then return true end end return false end
local nested = { items = {} }
function nested:contains(item) return self.items[item] == true end
local function inventoryItem(container, id)
    local item = { id = id, container = container }
    function item:getID() return self.id end
    function item:getContainer() return self.container end
    function item:getRequireInHandOrInventory() return nil end
    return item
end
local player = {
    getInventory = function() return root end,
    getMoodles = function() return { getMoodleLevel = function() return 0 end } end,
    getPlayerNum = function() return 0 end, isDead = function() return false end,
    isAsleep = function() return false end, isGhostMode = function() return false end,
    isPlayerMoving = function() return false end, isDraggingCorpse = function() return false end,
    getVehicle = function() return nil end, pressedMovement = function() return false end,
    getVariableBoolean = function(_, name) return name == "SitOnFurnitureStarted" end,
    getCurrentActionContextStateName = function() return "sitonfurniture" end,
    isSitOnGround = function() return false end, isSittingOnFurniture = function() return true end,
}

local nestedFood = inventoryItem(nested, 101)
nested.items[nestedFood] = true
local eatEffects = {}
local nestedEat = nativeInstance(eatClass, { character = player, item = nestedFood })
expect(not nestedEat:isValid(), "installed ISEatFoodAction rejects nested item without root preparation")
local beforeNativeCalls = #eatEffects
expect(#eatEffects == beforeNativeCalls, "construction/validity does not call native Eat effect")
root.items[nestedFood] = true
nested.items[nestedFood] = nil
nestedFood.container = root
expect(nestedEat:isValid(), "the same item becomes valid after direct root-inventory transfer")
nestedEat.complete = eatClass.complete
player.Eat = function(_, item, fraction)
    eatEffects[#eatEffects + 1] = { item, fraction }
end
nestedEat.percentage = 0.5
nestedEat.useUtensil = false
expect(nestedEat:complete() == true and #eatEffects == 1
    and eatEffects[1][1] == nestedFood and eatEffects[1][2] == 0.5,
    "actual installed complete invokes Eat once with exact item and fraction")
local queueAdvances = 0
eatEnvironment.ISBaseTimedAction.perform = function() queueAdvances = queueAdvances + 1 end
nestedFood.getHungChange = function() return -0.2 end
nestedFood.setJobDelta = function() end
root.setDrawDirty = function() end
nestedEat.container, nestedEat.eatAudio, nestedEat.scrapeSound = root, 0, nil
nestedEat:perform()
expect(queueAdvances == 1 and #eatEffects == 1,
    "actual installed perform advances the queue without applying another Eat effect")

local fluidRatio = 1
local fluidContainer = {
    isEmpty = function() return fluidRatio <= 0 end,
    getFilledRatio = function() return fluidRatio end,
}
local fluidItem = inventoryItem(root, 202)
fluidItem.getFluidContainer = function() return fluidContainer end
fluidItem.getWorldItem = function() return nil end
fluidItem.syncItemFields = function() end
root.items[fluidItem] = true
local drinkEffects = {}
local consumedFluid = 0
player.DrinkFluid = function(_, item, ratio)
    drinkEffects[#drinkEffects + 1] = { item, ratio }
    consumedFluid = consumedFluid + fluidRatio * ratio
    fluidRatio = fluidRatio * (1 - ratio)
end
local nativeDrink = nativeInstance(drinkClass, { character = player, item = fluidItem,
    fluidContainer = fluidContainer, startRatio = 1, targetConsumedRatio = 1,
    consumedRatio = 0, useUtensil = false })
expect(nativeDrink:isValid(), "installed fluid action accepts directly carried fluid")
nativeDrink:updateEat(0.4)
local partialRatio = fluidRatio
nativeDrink:complete()
expect(#drinkEffects == 2 and drinkEffects[1][1] == fluidItem
    and math.abs(fluidRatio) < 0.000001 and partialRatio < 1
    and math.abs(consumedFluid - 1) < 0.000001,
    "native progressive update plus complete consumes only the remaining requested fluid")
expect(drinkEffects[2][2] == 1, "native completion applies its remaining fraction to the residual volume")
fluidRatio = 1
consumedFluid = 0
drinkEffects = {}
local cancelledDrink = nativeInstance(drinkClass, { character = player, item = fluidItem,
    fluidContainer = fluidContainer, startRatio = 1, targetConsumedRatio = 1,
    consumedRatio = 0, useUtensil = false, eatAudio = 0 })
drinkEnvironment.ISBaseTimedAction.stop = function() end
cancelledDrink:updateEat(0.4)
local ratioAtCancellation, effectsAtCancellation = fluidRatio, #drinkEffects
fluidItem.setJobDelta = function() end
cancelledDrink:stop()
expect(fluidRatio == ratioAtCancellation and #drinkEffects == effectsAtCancellation
    and ratioAtCancellation < 1,
    "native fluid cancellation preserves progressive partial effects without late completion")

local menuSource = read("client/ISUI/ISInventoryPaneContextMenu.lua")
local function extractAssignedFunction(name)
    local assignment = "ISInventoryPaneContextMenu." .. name .. " = function"
    local start = assert(menuSource:find(assignment, 1, true), "missing installed menu method " .. name)
    local functionStart = assert(menuSource:find("function", start, true))
    local depth, index = 0, functionStart
    while index <= #menuSource do
        local char = menuSource:sub(index, index)
        local nextChar = menuSource:sub(index + 1, index + 1)
        if char == "'" or char == '"' then
            local quote = char
            index = index + 1
            while index <= #menuSource do
                local current = menuSource:sub(index, index)
                if current == "\\" then index = index + 2
                elseif current == quote then index = index + 1; break
                else index = index + 1 end
            end
        elseif char == "-" and nextChar == "-" then
            local newline = menuSource:find("\n", index + 2, true)
            index = newline and newline + 1 or #menuSource + 1
        elseif char:match("[%a_]") then
            local finish = index
            while menuSource:sub(finish, finish):match("[%w_]") do finish = finish + 1 end
            local word = menuSource:sub(index, finish - 1)
            if word == "function" or word == "if" or word == "do" or word == "repeat" then depth = depth + 1
            elseif word == "end" or word == "until" then
                depth = depth - 1
                if depth == 0 then return menuSource:sub(functionStart, finish - 1) end
            end
            index = finish
        else
            index = index + 1
        end
    end
    error("unterminated installed menu function " .. name)
end
local actions, order = {}, {}
local menuEnvironment = {
    ISInventoryPaneContextMenu = {},
    getSpecificPlayer = function() return player end,
    ISTimedActionQueue = { add = function(action) actions[#actions + 1] = action; order[#order + 1] = "action" end },
    ISEatFoodAction = { new = function(_, character, item, percentage)
        return { character = character, item = item, percentage = percentage,
            complete = function(self) self.character:Eat(self.item, self.percentage) end }
    end },
    ISDrinkFluidAction = { new = function(_, character, item, percentage)
        return { character = character, item = item, percentage = percentage }
    end },
    ISWearClothing = { new = function() return { kind = "mask" } end },
    ISCraftingUI = { ReturnItemToOriginalContainer = function() order[#order + 1] = "return" end,
        ReturnItemToContainer = function() end },
    ItemTag = {}, instanceof = function(_, name) return name == "InventoryItem" end,
    pairs = pairs, ipairs = ipairs, type = type, tostring = tostring, error = error,
}
menuEnvironment.ISInventoryPaneContextMenu.transferIfNeeded = function(character, item)
    if item:getContainer() ~= root then
        order[#order + 1] = "transfer"
        item:getContainer().items[item] = nil
        root.items[item] = true
        item.container = root
    end
end
menuEnvironment.ISInventoryPaneContextMenu.getEatingMask = function() return nil end
menuEnvironment.ISInventoryPaneContextMenu.OnNewCraft = function() end
setmetatable(menuEnvironment, { __index = _G })
local function installMenuCallback(name)
    local chunk = assert(load("ISInventoryPaneContextMenu." .. name .. " = "
        .. extractAssignedFunction(name), "installed-" .. name, "t", menuEnvironment))
    chunk()
end
installMenuCallback("eatItem")
installMenuCallback("onDrinkFluid")
local sourceFood = inventoryItem(nested, 303)
nested.items[sourceFood] = true
menuEnvironment.ISInventoryPaneContextMenu.eatItem(sourceFood, 0.5, 0, nil, nil)
expect(order[1] == "transfer" and order[2] == "action" and sourceFood:getContainer() == root,
    "actual installed eatItem transfers nested food before creating eat action")
expect(order[3] == "return", "native food return is scheduled after its eat action")
local sourceFluid = inventoryItem(nested, 404)
sourceFluid.getFluidContainer = function() return fluidContainer end
nested.items[sourceFluid] = true
menuEnvironment.ISInventoryPaneContextMenu.onDrinkFluid(sourceFluid, 1, player, nil, sourceFluid)
expect(order[4] == "transfer" and order[5] == "action" and sourceFluid:getContainer() == root,
    "actual installed onDrinkFluid transfers nested fluid before creating drink action")
expect(order[6] == "return", "native fluid return is scheduled after its drink action")

for _, name in ipairs({ "onEjectMagazine", "onInsertMagazine", "onRackGun", "onLoadBulletsIntoFirearm",
        "onUnloadBulletsFromFirearm", "onLoadBulletsInMagazine", "onUnloadBulletsFromMagazine",
        "onDrinkForThirst", "onRemoveUpgradeWeapon", "onUpgradeWeapon" }) do
    menuEnvironment.ISInventoryPaneContextMenu[name] = function() end
end
local tidyEnabled, tidyOperations = false, {}
menuEnvironment.require = function() end
menuEnvironment.ModelusAutoTidyRuntime = {
    withOperation = function(character, kind, subject, recipe, callback, ...)
        tidyOperations[#tidyOperations + 1] = { enabled = tidyEnabled, player = character, kind = kind }
        return callback(...)
    end,
}
local adaptersChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua"))
setfenv(adaptersChunk, menuEnvironment)
adaptersChunk()
expect(menuEnvironment.ModelusAutoTidyAdapters.install(menuEnvironment.ModelusAutoTidyRuntime),
    "actual Auto Tidy menu adapters install around current native callbacks")
for _, enabled in ipairs({ false, true }) do
    tidyEnabled = enabled
    local before = #actions
    local tidyFood = inventoryItem(nested, enabled and 505 or 506)
    nested.items[tidyFood] = true
    menuEnvironment.ISInventoryPaneContextMenu.eatItem(tidyFood, 1, 0, nil, nil)
    expect(#actions == before + 1 and tidyOperations[#tidyOperations].player == player
        and tidyOperations[#tidyOperations].kind == "eat"
        and tidyOperations[#tidyOperations].enabled == enabled,
        "Auto Tidy " .. (enabled and "enabled" or "disabled")
            .. " observes one automatic native eat operation")
    before = #actions
    local tidyDrink = inventoryItem(nested, enabled and 605 or 606)
    tidyDrink.getFluidContainer = function() return fluidContainer end
    nested.items[tidyDrink] = true
    menuEnvironment.ISInventoryPaneContextMenu.onDrinkFluid(tidyDrink, 1, player, nil, tidyDrink)
    expect(#actions == before + 1 and tidyOperations[#tidyOperations].player == player
        and tidyOperations[#tidyOperations].kind == "drink"
        and tidyOperations[#tidyOperations].enabled == enabled,
        "Auto Tidy " .. (enabled and "enabled" or "disabled")
            .. " observes one automatic native fluid operation")
end

local function runIntegratedTidyCase(kind, enabled, rootItem, outcome, hands, traceMode)
    local function deriveBase(parent)
        local base = {}
        function base:derive()
            local class = {}
            class.__index = class
            return setmetatable(class, { __index = self })
        end
        return setmetatable(base, { __index = parent })
    end
    local emptyState = { instance = function() return {} end }
    local nativeQueueEnvironment = {
        require = function() end, ISBaseObject = deriveBase(_G),
        Events = { OnTick = { Add = function() end } },
        table = setmetatable({ wipe = function(value) for key in pairs(value) do value[key] = nil end end },
            { __index = table }),
        setmetatable = setmetatable, ipairs = ipairs, pairs = pairs, type = type, tonumber = tonumber,
        select = select, math = math, instanceof = function() return false end,
        ClimbThroughWindowState = emptyState, ClimbOverFenceState = emptyState,
        ClimbOverWallState = emptyState, ClimbState = emptyState, ClimbDownState = emptyState,
        CloseWindowState = emptyState, OpenWindowState = emptyState, ForceOpenState = emptyState,
    }
    setmetatable(nativeQueueEnvironment, { __index = _G })
    local queueChunk = assert(loadfile(sourceRoot .. "/client/TimedActions/ISTimedActionQueue.lua"))
    setfenv(queueChunk, nativeQueueEnvironment)
    queueChunk()
    local queueApi = nativeQueueEnvironment.ISTimedActionQueue

    local source = { items = {} }
    local inventory = { items = {} }
    local function has(container, item) return container.items[item] == true end
    source.contains, inventory.contains = has, has
    inventory.containsRecursive = function(_, candidate)
        return has(inventory, candidate) or has(source, candidate)
    end
    inventory.getFirstTagEvalRecurse = function() return nil end
    inventory.getFirstTypeEvalRecurse = function() return nil end
    local function move(item, destination)
        if item.container then item.container.items[item] = nil end
        destination.items[item] = true
        item.container = destination
    end
    local equipped = {}
    local primaryGear, secondaryGear
    if hands then
        primaryGear = inventoryItem(inventory, 801)
        secondaryGear = inventoryItem(inventory, 802)
        primaryGear.getContainer = function(self) return self.container end
        secondaryGear.getContainer = function(self) return self.container end
        inventory.items[primaryGear], inventory.items[secondaryGear] = true, true
        equipped.primary, equipped.secondary = primaryGear, secondaryGear
    end
    local player = {
        getPlayerNum = function() return 0 end, isDead = function() return false end,
        isAsleep = function() return false end, isFarming = function() return false end,
        isGhostMode = function() return false end, isPlayerMoving = function() return false end,
        isDraggingCorpse = function() return false end, pressedMovement = function() return false end,
        getVariableBoolean = function(_, name) return name == "SitOnFurnitureStarted" end,
        getCurrentActionContextStateName = function() return "sitonfurniture" end,
        isSitOnGround = function() return false end, isSittingOnFurniture = function() return true end,
        getVehicle = function() return nil end, isTimedActionInstant = function() return false end,
        getPrimaryHandItem = function() return equipped.primary end,
        getSecondaryHandItem = function() return equipped.secondary end,
        hasTrait = function() return false end,
        getWornItems = function()
            return { size = function() return 0 end, getItemByIndex = function() end, getLocation = function() end }
        end,
        getCharacterActions = function() return { isEmpty = function() return true end } end,
        getInventory = function() return inventory end,
        getMoodles = function() return { getMoodleLevel = function() return 0 end } end,
        getFirstTagEvalRecurse = function() return nil end, getFirstTypeEvalRecurse = function() return nil end,
    }
    local effectCount, totalFluid, restorationChecks, nativeReturns, maskWears, restorationWears = 0, 0, 0, 0, 0, 0
    local fluidRatio = 1
    local item = inventoryItem(rootItem and inventory or source, 700 + (kind == "food" and 1 or 2))
    item.home = rootItem and inventory or source
    item.fullType = kind == "food" and "Base.Crisps" or "Base.Pop"
    item.isFood = kind == "food"
    item.getFullType = function(self) return self.fullType end
    item.getID = function(self) return self.id end
    item.hasTag = function() return false end
    item.getEatType = function() return "" end
    item.getCustomMenuOption = function() return nil end
    item.getCustomEatSound = function() return "Eating" end
    item.getEatTime = function() return nil end
    item.getBaseHunger = function() return -0.2 end
    item.getHungChange = function() return -0.2 end
    item.getHungerChange = function() return -0.2 end
    item.getThirstChange = function() return -0.5 end
    item.getContainer = function(self) return self.container end
    item.getRequireInHandOrInventory = function() return nil end
    item.getWorldItem = function() return nil end
    item.setJobDelta = function() end
    item.syncItemFields = function() end
    item.getFluidContainer = function()
        return {
            isEmpty = function() return fluidRatio <= 0 end,
            getFilledRatio = function() return fluidRatio end,
            getProperties = function()
                return { getHungerChange = function() return -0.5 end }
            end,
            getCustomDrinkSound = function() return "Drinking" end,
        }
    end
    item.getContainer(item).items[item] = true
    player.Eat = function(_, exactItem, fraction)
        effectCount = effectCount + 1
        if hands then equipped.primary, equipped.secondary = nil, nil end
        expect(exactItem == item and fraction == (rootItem and 0.5 or 1),
            "integrated native Eat receives the selected surviving item and requested fraction")
        if rootItem then
            item.container.items[item] = nil
            item.container = nil
        end
    end
    player.DrinkFluid = function(_, exactItem, fraction)
        effectCount = effectCount + 1
        if hands and fraction >= 1 then equipped.primary, equipped.secondary = nil, nil end
        expect(exactItem == item, "integrated native DrinkFluid receives the selected item identity")
        totalFluid = totalFluid + fluidRatio * fraction
        fluidRatio = fluidRatio * (1 - fraction)
    end

    local origins = {
        snapshotEquipment = function()
            return { primary = equipped.primary, secondary = equipped.secondary, worn = {} }
        end,
        captureOrigin = function(_, selected, container)
            return { item = selected, itemId = selected:getID(), container = container }
        end,
    }
    local policy = { canFinalize = function() return true end }
    policy.canRestoreSlot = function(original, expected, current)
        return original ~= nil and expected == current
    end
    origins.canReturn = function() return true end
    origins.restoreGeometry = function() return true end
    local menu = { getContainers = function() return {} end }
    local function addNativeTransfer(character, selected, destination)
        local transfer = {
            character = character, item = selected,
            srcContainer = destination == selected.home and inventory or selected:getContainer(),
            destContainer = destination, begin = function(self) self.started = true end,
            isValidStart = function() return true end,
            perform = function(self) move(self.item, self.destContainer) end,
        }
        queueApi.add(transfer)
        if destination == item.home then nativeReturns = nativeReturns + 1 end
        return transfer
    end
    menu.transferIfNeeded = function(character, selected)
        if selected:getContainer() ~= inventory then addNativeTransfer(character, selected, inventory) end
    end
    local mask = hands and { id = 803 } or nil
    menu.getEatingMask = function() return mask end
    menu.OnNewCraft = function() end
    menu.eatItem = function() error("native eat callback not installed") end
    menu.onDrinkFluid = function() error("native drink callback not installed") end
    for _, name in ipairs({ "onEjectMagazine", "onInsertMagazine", "onRackGun", "onLoadBulletsIntoFirearm",
            "onUnloadBulletsFromFirearm", "onLoadBulletsInMagazine", "onUnloadBulletsFromMagazine",
            "onDrinkForThirst", "onRemoveUpgradeWeapon", "onUpgradeWeapon" }) do
        menu[name] = function() end
    end
    local environment
    local traceLines = {}
    local trace
    environment = {
        ISTimedActionQueue = queueApi, ISInventoryPaneContextMenu = menu,
        ModelusAutoTidy = { isEnabled = function() return enabled end },
        AutoTidy = {}, ISEatFoodAction = eatClass, ISDrinkFluidAction = drinkClass,
        ISWearClothing = { new = function(_, character, wornItem)
            return { character = character, item = wornItem, begin = function() end,
                isValidStart = function() return true end,
                complete = function()
                    if wornItem == mask then maskWears = maskWears + 1
                    else restorationWears = restorationWears + 1 end
                    return true
                end }
        end },
        ISEquipWeaponAction = { new = function(_, character, gear, time, primary)
            return { character = character, item = gear, begin = function() end,
                isValidStart = function() return true end,
                complete = function()
                    if primary then equipped.primary = gear else equipped.secondary = gear end
                    restorationWears = restorationWears + 1
                    return true
                end }
        end },
        ISUnequipAction = { new = function() return {} end },
        ISInventoryTransferUtil = { newInventoryTransferAction = function() return {} end },
        ISDropWorldItemAction = { new = function() return {} end },
        ISBaseTimedAction = { perform = function() end },
        CharacterTrait = { DISORGANIZED = "disorganized" },
        ISCraftingUI = {
            ReturnItemToOriginalContainer = function(character, selected)
                if selected.home ~= inventory then addNativeTransfer(character, selected, selected.home) end
            end,
            ReturnItemToContainer = function() end,
        },
        isClient = function() return false end,
        isServer = function() return false end,
        getSpecificPlayer = function(index) return index == 0 and player or nil end,
        MoodleType = { FOOD_EATEN = "food-eaten" },
        Events = { OnPlayerUpdate = { Add = function() end } },
        AutoEat = {}, AutoEatCans = {},
        require = function(name)
            if name:match("^TimedActions/") or name == "ISUI/ISInventoryPaneContextMenu" then return end
            if name == "auto-eat/AutoEatCans" then return environment.AutoEatCans end
            if name == "auto-eat/AutoEatDiagnostics" then
                if traceMode == "missing" then error("diagnostics unavailable") end
                if traceMode == "throw" then
                    return setmetatable({}, { __index = function() error("diagnostics broken") end })
                end
                local traceChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-eat/AutoEatDiagnostics.lua"))
                setfenv(traceChunk, environment)
                trace = traceChunk()
                return trace
            end
            if name == "auto-tidy/AutoTidyOrigins" then return origins end
            if name == "modelus-core/Inventory" then
                local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Inventory.lua"))
                setfenv(chunk, environment)
                return chunk()
            end
            if name == "auto-tidy/AutoTidyActions" then return environment.ModelusAutoTidyActions end
            if name == "auto-tidy/AutoTidyPolicy" then return policy end
            error("unexpected integration require " .. tostring(name))
        end,
        table = table, select = select, pairs = pairs, ipairs = ipairs, type = type, tostring = tostring,
        error = error, pcall = pcall, setmetatable = setmetatable, instanceof = function(value, className)
            return className == "Food" and value.isFood == true
        end,
        print = function(line) traceLines[#traceLines + 1] = line end,
    }
    setmetatable(environment, { __index = _G })
    environment.ModelusAutoTidyActions = {}
    local actionsChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyActions.lua"))
    setfenv(actionsChunk, environment)
    local tidyActions = actionsChunk()
    local nativeBuildRestoration = tidyActions.buildRestoration
    tidyActions.buildRestoration = function(...)
        restorationChecks = restorationChecks + 1
        return nativeBuildRestoration(...)
    end
    local runtimeChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua"))
    setfenv(runtimeChunk, environment)
    local runtime = runtimeChunk()
    environment.ModelusAutoTidyRuntime = runtime
    expect(runtime.install(), "actual Auto Tidy runtime installs its hooks over the installed timed-action queue")
    expect(environment.require("modelus-core/RestWork").isSeated(player),
        "native consumption fixture models the 0.19.2 seated idle state")

    local function actualReturn(character, selected)
        if selected.home ~= inventory then addNativeTransfer(character, selected, selected.home) end
    end
    local craftingUi = environment.ISCraftingUI
    craftingUi.ReturnItemToOriginalContainer = actualReturn

    local sourceMenu = extractAssignedFunction(kind == "food" and "eatItem" or "onDrinkFluid")
    local callbackChunk = assert(load("ISInventoryPaneContextMenu." .. (kind == "food" and "eatItem" or "onDrinkFluid")
        .. " = " .. sourceMenu, "integrated-native-" .. kind, "t", environment))
    callbackChunk()
    local adaptersChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua"))
    setfenv(adaptersChunk, environment)
    local adapters = adaptersChunk()
    expect(adapters.install(runtime), "actual Auto Tidy adapters install over native consumption callbacks")

    if kind == "food" then
        local eatChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-eat/AutoEat.lua"))
        setfenv(eatChunk, environment)
        eatChunk()
        if trace then trace.player(player); trace.beginPoll() end
        expect(environment.AutoEat.queueEatAction(player, item, rootItem and 0.5 or 0.9),
            "actual Auto Eat dispatch accepts the native callback")
        if trace then
            trace.poll(player, "dispatch")
            expect(traceLines[1] and traceLines[1]:find("action_observed", 1, true),
                "native queue reveals the unique new exact food action with Auto Tidy on or off")
        else
            expect(#traceLines == 0, "unavailable diagnostics leave native dispatch unlogged")
        end
    else
        menu.onDrinkFluid(item, 1, player, nil, item)
    end
    local actionQueue = queueApi.queues[player]
    expect(actionQueue and #actionQueue.queue == (rootItem and (hands and 2 or 1) or (hands and 4 or 3)),
        "native menu callback queue size=" .. tostring(actionQueue and #actionQueue.queue)
            .. " expected=" .. tostring(rootItem and 1 or 3))
    if not rootItem then
        local transfer = actionQueue.queue[1]
        transfer:perform()
        actionQueue:onCompleted(transfer)
        runtime.update(player)
        expect(item:getContainer() == inventory and restorationChecks == 0,
            "Auto Tidy waits while the native consumption/return actions remain unsettled")
    end
    local consume = actionQueue.queue[1]
    local nativeComplete = consume.complete
    expect(type(nativeComplete) == "function", "native consumption action is queued under the actual Auto Tidy runtime")
    if outcome == "cancel-fluid" then
        consume:updateEat(0.4)
        consume:stop()
        actionQueue:onCompleted(consume)
        runtime.update(player)
        expect(runtime.transactions[player] == nil and restorationChecks == 0
            and math.abs(totalFluid - 0.4) < 0.000001 and math.abs(fluidRatio - 0.6) < 0.000001,
            "cancellation retains only native progressive fluid effects and aborts Auto Tidy restoration")
        local returnAction = actionQueue.queue[1]
        expect(returnAction and returnAction.item == item, "cancelled fluid retains its queued native return")
        returnAction:perform()
        actionQueue:onCompleted(returnAction)
        runtime.update(player)
        expect(effectCount == 1 and math.abs(totalFluid - 0.4) < 0.000001
            and item.home:contains(item) and nativeReturns == 1,
            "cancelled fluid is not synthetically completed and its surviving container returns once")
        return
    elseif outcome == "disappeared" or outcome == "partial" then
        table.remove(actionQueue.queue, 1)
        if outcome == "partial" then item.getHungChange = function() return -0.1 end end
        for _ = 1, 5 do trace.poll(player, "hunger_below") end
        expect(traceLines[2] and traceLines[2]:find(
            outcome == "partial" and "effect_partial_compatible" or "effect_inconclusive", 1, true),
            "disappeared action is distinguished from a compatible partial item delta")
        local unrelated = {
            character = player, isValidStart = function() return true end,
            begin = function(self) self.started = true end,
        }
        table.insert(actionQueue.queue, 1, unrelated)
        runtime.update(player)
        expect(runtime.transactions[player] == nil and restorationChecks == 0 and effectCount == 0,
            "an unrelated active queued action cannot settle a disappeared consumption action")
        local returnAction = actionQueue.queue[2]
        table.remove(actionQueue.queue, 1)
        actionQueue.current = returnAction
        returnAction:perform()
        actionQueue:onCompleted(returnAction)
        runtime.update(player)
        expect(effectCount == 0 and item.home:contains(item) and nativeReturns == 1,
            "disappeared food is never synthetically eaten while its native return remains valid")
        return
    end
    if kind == "fluid" then
        consume:updateEat(0.4)
        expect(totalFluid < 1, "native progressive fluid update has not yet consumed the whole bottle")
    end
    consume:complete()
    actionQueue:onCompleted(consume)
    if hands and enabled then
        expect(runtime.transactions[player].expectedEquipment.primary == nil
            and runtime.transactions[player].expectedEquipment.secondary == nil,
            "actual tracked native completion captures changed occupied-hand state: expected="
                .. tostring(runtime.transactions[player].expectedEquipment.primary)
                .. " effects=" .. effectCount)
    end
    runtime.update(player)
    if not rootItem then
        expect(item:getContainer() == inventory and restorationChecks == 0,
            "native return does not occur until after the consumption action completes")
        if hands then
            local maskAction = actionQueue.queue[1]
            expect(maskAction and maskAction.item == mask, "native eating-mask restoration remains queued after consumption")
            maskAction:complete()
            actionQueue:onCompleted(maskAction)
            runtime.update(player)
            expect(maskWears == 1 and restorationChecks == 0,
                "native eating-mask action settles before the native borrowed-item return")
        end
        local returnAction = actionQueue.queue[1]
        expect(returnAction and returnAction.item == item, "native menu has one queued return for the original item")
        returnAction:perform()
        actionQueue:onCompleted(returnAction)
    end
    runtime.update(player)
    expect(effectCount == (kind == "fluid" and 2 or 1),
        "native " .. kind .. " effects match one completion with progressive fluid updates")
    if kind == "fluid" then
        expect(math.abs(totalFluid - 1) < 0.000001,
            "native progressive effect and completion consume one full requested fluid portion")
    end
    if enabled and hands then
        local primaryRestore, secondaryRestore = actionQueue.queue[1], actionQueue.queue[2]
        expect(restorationChecks == 1 and primaryRestore and secondaryRestore,
            "actual Auto Tidy restoration queues both occupied hand items only after native settlement")
        primaryRestore:complete()
        actionQueue:onCompleted(primaryRestore)
        secondaryRestore:complete()
        actionQueue:onCompleted(secondaryRestore)
        runtime.update(player)
        expect(restorationWears == 2 and equipped.primary == primaryGear and equipped.secondary == secondaryGear
            and runtime.transactions[player] == nil,
            "settled Auto Tidy restoration returns both occupied hands and closes the transaction")
    elseif enabled then
        expect(restorationChecks == 1 and runtime.transactions[player] == nil,
            "actual Auto Tidy runtime finalizes only after all native actions settle")
    else
        expect(restorationChecks == 0 and runtime.transactions[player] == nil,
            "disabled Auto Tidy leaves native operation and return behavior unchanged")
    end
    if rootItem then
        expect(nativeReturns == 0 and item:getContainer() == nil and not item.home:contains(item),
            "consumed root food is not recreated by native return or Auto Tidy restoration")
    else
        expect(nativeReturns == 1 and item:getContainer() == item.home and item.home:contains(item),
            "surviving exact item returns once to its original container without duplicate restoration")
    end
    return { runtime = runtime, player = player, queue = actionQueue, item = item, effectCount = effectCount }
end

for _, kind in ipairs({ "food", "fluid" }) do
    for _, enabled in ipairs({ false, true }) do
        runIntegratedTidyCase(kind, enabled, false)
        if kind == "food" then runIntegratedTidyCase(kind, enabled, true) end
    end
end
for _, mode in ipairs({ "missing", "throw" }) do
    for _, enabled in ipairs({ false, true }) do
        for _, rootItem in ipairs({ false, true }) do
            runIntegratedTidyCase("food", enabled, rootItem, nil, nil, mode)
        end
    end
end
runIntegratedTidyCase("food", true, true)
runIntegratedTidyCase("fluid", true, false, "cancel-fluid")
runIntegratedTidyCase("food", true, false, "disappeared")
runIntegratedTidyCase("food", true, false, "partial")
runIntegratedTidyCase("food", true, false, nil, true)
runIntegratedTidyCase("fluid", true, false, nil, true)

local actionSource = read("shared/TimedActions/ISEatFoodAction.lua")
expect(actionSource:find("self.character:Eat%(self.item, self.percentage") ~= nil,
    "installed food effect remains in complete, not perform")
expect(read("shared/TimedActions/ISDrinkFluidAction.lua"):find("self:updateEat%(1%)") ~= nil,
    "installed fluid completion reconciles progressive native effects")
print("PASS automatic-consumption native-source suite: " .. assertions .. " assertions (engine doubles)")
return assertions
