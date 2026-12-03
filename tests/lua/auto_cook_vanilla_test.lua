local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local path = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not path then
    print("SKIP Auto Cook native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end
assert(path ~= "", "Auto Cook native-source suite: MODELUS_VANILLA_LUA_DIR fixture is empty")
local env = setmetatable({}, { __index = _G })
env.require = function() end
local function class()
    local result = {}
    function result:derive()
        local child = {}
        child.__index = child
        return setmetatable(child, { __index = self })
    end
    return result
end
env.ISBaseObject, env.ISPanel, env.ISInventoryPage = class(), class(), {}
env.ISToolTip, env.UIFont = class(), { Small = 1 }
env.getTextManager = function() return { getFontHeight = function() return 10 end } end
env.Events = { OnGameStart = { Add = function() end }, OnTick = { Add = function() end },
    OnPressWalkTo = { Add = function() end } }
env.getCore = function() return { getGoodHighlitedColor = function() return {} end } end
for _, name in ipairs({ "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
        "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState" }) do
    local state = {}
    env[name] = { instance = function() return state end }
end
local function loadNative(name)
    local chunk, err = loadfile(path .. "/" .. name)
    assert(chunk, "configured native source unavailable: " .. name .. ": " .. tostring(err))
    setfenv(chunk, env)
    chunk()
end
loadNative("shared/TimedActions/ISBaseTimedAction.lua")
loadNative("client/TimedActions/ISTimedActionQueue.lua")
loadNative("client/TimedActions/ISInventoryTransferAction.lua")
loadNative("shared/TimedActions/ISInventoryTransferUtil.lua")
loadNative("client/ISUI/ISCraftingUI.lua")
loadNative("shared/TimedActions/ISAddItemInRecipe.lua")
loadNative("client/ISUI/ISInventoryPaneContextMenu.lua")
loadNative("client/ISUI/ISInventoryPane.lua")
expect(type(env.ISAddItemInRecipe.complete) == "function", "native add loaded")
expect(type(env.ISInventoryTransferAction.perform) == "function", "native transfer loaded")
expect(type(env.ISInventoryPane.getActualItems) == "function", "native selection loaded")
env.Perks = { Cooking = {} }
local action = { character = { isTimedActionInstant = function() return false end,
    getPerkLevel = function() return 4 end } }
expect(env.ISAddItemInRecipe.getDuration(action) == 90, "native Cooking 4 duration is 90")
env.instanceof = function(value, kind)
    return value and value.kind == kind
end
local first, second = { kind = "InventoryItem" }, { kind = "InventoryItem" }
local actual = env.ISInventoryPane.getActualItems({ first, { items = { first, first, second } } })
expect(#actual == 2 and actual[1] == first and actual[2] == second,
    "native grouped selection skips dummy and deduplicates exact items")
local function list()
    return { values = {}, add = function(self, value) self.values[#self.values + 1] = value end }
end
env.ArrayList = { new = list }
local root, bag, fridge, locked = {}, {}, {}, {}
function root:getParent() return nil end
function bag:getParent() return nil end
function fridge:getParent() return nil end
function locked:getParent() return { kind = "IsoThumpable", isLockedToCharacter = function() return true end } end
local function page(buttons)
    return { inventoryPane = { inventoryPage = { backpacks = buttons } } }
end
env.getPlayerInventory = function() return page({ { inventory = root }, { inventory = bag } }) end
env.getPlayerLoot = function() return page({ { inventory = fridge }, { inventory = locked } }) end
local containers = env.ISInventoryPaneContextMenu.getContainers({ getPlayerNum = function() return 0 end })
expect(#containers.values == 3 and containers.values[1] == root and containers.values[2] == bag
    and containers.values[3] == fridge, "native list includes root, bag and fridge and excludes locked thumpable")
env.isServer = function() return false end
env.getText = function() return "add" end
env.string = setmetatable({ trim = function(value) return value:match("^%s*(.-)%s*$") end },
    { __index = string })
env.ISInventoryPaneContextMenu.addToolTip = function() return { description = "" } end
local function menuEligibility(frozen, allowFrozen, cookedAllowed)
    local option
    local menu = { addOption = function()
        option = {}
        return option
    end }
    local input = { kind = "Food", getName = function() return "Bacon" end,
        isFrozen = function() return frozen end }
    local recipe = { isResultItem = function() return false end,
        isAllowFrozenItem = function() return allowFrozen end,
        needToBeCooked = function() return cookedAllowed end }
    env.ISInventoryPaneContextMenu.addItemInEvoRecipe(menu, {}, input, "", recipe, 0)
    return option.notAvailable == true
end
expect(menuEligibility(true, false, true), "native menu rejects frozen ingredient when disallowed")
expect(menuEligibility(false, false, false), "native menu rejects uncooked cooked-only ingredient")
expect(not menuEligibility(false, false, true), "native menu accepts cooked ingredient")
local old = { getDisplayName = function() return "Pan" end }
local ingredient = { getDisplayName = function() return "Steak" end }
local replacement = {
    getExtraItems = function() return nil end, getSpices = function() return nil end,
    isCustomName = function() return false end, getFoodType = function() return "Meal" end,
}
local removed
local cook = {
    isTimedActionInstant = function() return false end, getPerkLevel = function() return 4 end,
    removeFromHands = function(_, item) removed = item end,
}
local nativeRecipe = { addItem = function(_, dish, used, who)
    expect(dish == old and used == ingredient and who == cook, "native add receives exact references")
    return replacement
end }
local nativeAction = env.ISAddItemInRecipe:new(cook, nativeRecipe, old, ingredient)
expect(nativeAction.maxTime == 90 and nativeAction.stopOnWalk and nativeAction.stopOnRun and nativeAction.stopOnAim,
    "native constructor retains timing and interruption flags")
expect(nativeAction:complete() and nativeAction.baseItem == replacement and removed == old,
    "native completion exposes exact replacement")
local began = false
local queued = { character = {}, begin = function() began = true end }
local nativeQueue = env.ISTimedActionQueue.add(queued)
expect(nativeQueue ~= nil and nativeQueue.queue[1] == queued and began,
    "native empty queue starts first action immediately")
-- The engine objects below model Java inventory membership and timed-action handles.
-- Native Lua queue, constructors, validity, completion and perform bodies remain intact.
env.isClient = function() return false end
env.CharacterTrait = { DISORGANIZED = "disorganized", DEXTROUS = "dextrous", ALL_THUMBS = "allthumbs" }
env.MoodleType = { UNHAPPY = 1, DRUNK = 2 }
env.BodyPartType = { Hand_L = 1, ForeArm_R = 1, ToIndex = function(v) return v end,
    FromIndex = function(v) return v end }
env.ISLogSystem = { logAction = function() end }
env.getTimestampMs = function() return 0 end
env.removeItemTransaction = function() end
env.table = setmetatable({ wipe = function(t) for k in pairs(t) do t[k] = nil end end }, { __index = table })
env.LuaTimedActionNew = { new = function()
    return { isStarted = function() return true end, stopTimedActionAnim = function() end,
        setLoopedAction = function() end }
end }
local function nativeContainer(inCharacter)
    local c = { items = {}, allowed = true }
    function c:contains(item) return self.items[item] == true end
    function c:getParent() return nil end
    function c:getType() return "counter" end
    function c:isInCharacterInventory() return inCharacter end
    function c:isVehicleSeat() return false end
    function c:isExistYet() return true end
    function c:hasRoomFor() return self.allowed end
    function c:isRemoveItemAllowed() return true end
    function c:isItemAllowed() return true end
    function c:isInside() return false end
    function c:getEffectiveCapacity() return 100 end
    function c:setDrawDirty() end
    function c:setHasBeenLooted() end
    return c
end
local nativeRoot, nativeFridge, nativeCounter = nativeContainer(true), nativeContainer(false), nativeContainer(false)
local function nativeItem(name, container, foodKind)
    local item = { kind = foodKind and "Food" or "InventoryItem", container = container, chef = nil }
    container.items[item] = true
    function item:getContainer() return self.container end
    function item:getDisplayName() return name end
    function item:getFullType() return "Base." .. name end
    function item:getActualWeight() return 1 end
    function item:isFavorite() return false end
    function item:getIsCraftingConsumed() return false end
    function item:setJobDelta() end
    function item:setChef(value) self.chef = value end
    return item
end
-- Food is also an InventoryItem in the game.
env.instanceof = function(value, kind)
    return value and (value.kind == kind or (value.kind == "Food" and kind == "InventoryItem"))
end
local player = {
    getInventory = function() return nativeRoot end, getUsername = function() return "login" end,
    getFullName = function() return "Cook Name" end, hasTrait = function() return false end,
    isWearingAwkwardGloves = function() return false end, isTimedActionInstant = function() return false end,
    getPerkLevel = function() return 4 end, getPlayerNum = function() return 0 end,
    getMoodles = function() return { getMoodleLevel = function() return 0 end } end,
    getBodyDamage = function() return { getBodyPart = function() return { getPain = function() return 0 end } end } end,
    getTimedActionTimeModifier = function() return 1 end, setTimedActionToRetrigger = function() end,
    StartAction = function() end, setIsFarming = function() end, getCurrentSquare = function() return nil end,
    getX = function() return 0 end, getY = function() return 0 end, getZ = function() return 0 end,
    removeFromHands = function() end,
}
env.getSpecificPlayer = function() return player end
env.getCell = function() return { getGridSquare = function() return nil end } end
env.ISTransferAction = { transferItem = function(_, _, item, source, destination)
    source.items[item], destination.items[item], item.container = nil, true, destination
    return item
end }
local manualIngredient = nativeItem("Steak", nativeFridge, true)
local manualBase = nativeItem("Pan", nativeCounter, false)
local manualResult = nativeItem("PanFriedVegetables", nativeRoot, false)
function manualResult:getExtraItems() return nil end
function manualResult:getSpices() return nil end
function manualResult:isCustomName() return false end
function manualResult:getFoodType() return "Meal" end
local manualRecipe = { addItem = function(_, base, ingredient)
    expect(base == manualBase and ingredient == manualIngredient, "manual add uses exact references")
    nativeRoot.items[base], base.container = nil, nil
    return manualResult
end, getItemsCanBeUse = function() return { contains = function(_, item) return item == manualIngredient end } end }
env.ISInventoryPaneContextMenu.onAddItemInEvoRecipe(manualRecipe, manualBase, manualIngredient, 0)
local manualQueue = env.ISTimedActionQueue.getTimedActionQueue(player)
expect(#manualQueue.queue == 5, "manual callback schedules two inbound, add, and two returns")
local incomingIngredient, incomingBase, add, returnIngredient, returnBase =
    (unpack or table.unpack)(manualQueue.queue)
expect(incomingIngredient.item == manualIngredient and incomingIngredient.srcContainer == nativeFridge
    and incomingIngredient.destContainer == nativeRoot and incomingIngredient.maxTime == 50,
    "manual ingredient transfer uses native constructor and unmodified timing")
expect(incomingBase.item == manualBase and add.baseItem == manualBase and add.maxTime == 90,
    "manual callback transfers exact base then constructs 90-tick add")
expect(returnIngredient.item == manualIngredient and returnIngredient.destContainer == nativeFridge
    and returnBase.item == manualBase and returnBase.destContainer == nativeCounter,
    "manual callback schedules original ingredient and original base returns")
expect(manualIngredient.chef == "login", "manual callback eagerly assigns username before transfer")
-- Suppress presentation-only sounds; execute native validity, movement, perform and queue handoff.
local function quietTransfer(action)
    action.playTransferCompleteSound = function() end
    action.playSourceContainerCloseSound = function() end
    action.playDestContainerCloseSound = function() end
    action.stopLoopingSound = function() end
end
quietTransfer(incomingIngredient)
quietTransfer(incomingBase)
incomingIngredient:perform()
expect(nativeRoot:contains(manualIngredient) and manualIngredient.chef == "Cook Name"
    and manualQueue.current == incomingBase, "native transfer perform moves Food, overwrites chef and hands off")
incomingBase:perform()
expect(nativeRoot:contains(manualBase) and manualQueue.current == add, "native second transfer hands off to add")
expect(add:complete() and add.baseItem == manualResult and not nativeRoot:contains(manualBase),
    "native completion exposes replacement and removes original")
add:perform()
expect(manualQueue.current == returnIngredient and returnBase.item == manualBase,
    "native add perform hands off while scheduled base return retains replaced reference")
-- Cancellation uses the actual native stop/reset path and does not perform queued returns.
quietTransfer(returnIngredient)
returnIngredient:stop()
expect(#manualQueue.queue == 0 and manualQueue.current == nil and nativeRoot:contains(manualIngredient)
    and manualResult.container == nativeRoot, "native stop clears pending actions without rolling back completed work")
local refusedItem = nativeItem("Bacon", nativeFridge, true)
nativeRoot.allowed = false
local refused = env.ISInventoryTransferUtil.newInventoryTransferAction(player, refusedItem, nativeFridge, nativeRoot, nil)
local refusedCallback = false
refused:setOnComplete(function() refusedCallback = true end)
quietTransfer(refused)
env.ISTimedActionQueue.add(refused)
refused:perform()
expect(refusedCallback and nativeFridge:contains(refusedItem) and not nativeRoot:contains(refusedItem)
    and refusedItem.chef == nil and #manualQueue.queue == 0,
    "native rejected transfer still calls completion callback without moving item or changing chef")
nativeRoot.allowed = true
-- Run Modelus against the same native Lua classes and the same container model
-- as the manual callback above. Java recipe decisions are explicitly doubled.
local function javaList(values)
    local l = { values = values or {} }
    function l:size() return #self.values end
    function l:isEmpty() return #self.values == 0 end
    function l:get(i) return self.values[i + 1] end
    function l:add(value) self.values[#self.values + 1] = value end
    function l:contains(value)
        for _, entry in ipairs(self.values) do if entry == value then return true end end
        return false
    end
    return l
end
env.ArrayList = { new = function() return javaList() end }
local square = { getX = function() return 0 end, getY = function() return 0 end,
    getZ = function() return 0 end, canReachTo = function() return true end }
for _, container in ipairs({ nativeRoot, nativeFridge, nativeCounter }) do
    function container:getItems()
        local entries = {}
        for item in pairs(self.items) do entries[#entries + 1] = item end
        return javaList(entries)
    end
    function container:isLockedToCharacter() return false end
    function container:getOutermostContainer() return self end
    function container:getContainingItem() return nil end
    function container:getVehiclePart() return nil end
    function container:getSquare() return square end
end
function player:getSquare() return square end
function player:isDead() return false end
function player:isAsleep() return false end
function player:isDraggingCorpse() return false end
function player:isPlayerMoving() return false end
function player:isKnownPoison() return false end
function player:getCharacterActions() return javaList() end
env.getPlayerInventory = function() return page({ { inventory = nativeRoot } }) end
env.getPlayerLoot = function() return page({ { inventory = nativeFridge }, { inventory = nativeCounter } }) end
env.getTextOrNull = function() return nil end
env.ISInventoryPage.dirtyUI = function() end
local autoIngredient = nativeItem("Bacon", nativeFridge, true)
local autoBase = nativeItem("Pan", nativeCounter, false)
local autoResult = nativeItem("PanFriedVegetables", nativeRoot, false)
local extras = javaList()
for _, item in ipairs({ autoIngredient, autoBase, autoResult }) do
    function item:getWorldItem() return nil end
    function item:isNoRecipes() return false end
    function item:isSpice() return false end
    function item:isFrozen() return false end
    function item:getExtraItems() return extras end
    function item:getSpices() return javaList() end
    function item:isCustomName() return false end
    function item:getFoodType() return "Meal" end
end
local autoRecipe = {
    getUntranslatedName = function() return "Stir fry" end, getName = function() return "Stir fry" end,
    needToBeCooked = function() return true end, isAllowFrozenItem = function() return false end,
    isResultItem = function(_, item) return item == autoResult end,
    getItemsCanBeUse = function() return javaList(extras:size() == 0 and { autoIngredient } or {}) end,
    addItem = function(_, dish, ingredient)
        expect(dish == autoBase and ingredient == autoIngredient, "Auto Cook passes exact objects to native add")
        nativeRoot.items[dish], dish.container = nil, nil
        extras:add(ingredient:getFullType())
        return autoResult
    end,
}
env.RecipeManager = { getEvolvedRecipe = function() return javaList({ autoRecipe }) end }
local loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
loader.install(env, env.require)
local preparation = env.require("modelus-core/EvolvedRecipePreparation")
local described = preparation.describe(player, autoBase)
expect(#described == 1 and described[1].source == nativeCounter
    and described[1].candidates[1].item == autoIngredient, "Auto Cook discovers same manual fixture routes")
expect(preparation.start(player, autoBase, autoRecipe, nativeCounter, function(rows) return rows[1] end),
    "Auto Cook starts with installed native queue and guarded transfer")
local autoIn = manualQueue.queue[1]
expect(#manualQueue.queue == 1 and autoIn.item == autoIngredient and autoIn.srcContainer == nativeFridge
    and autoIn.destContainer == nativeRoot and autoIn.maxTime == incomingIngredient.maxTime
    and autoIngredient.chef == nil, "Auto Cook matches native first transfer without eager chef write")
quietTransfer(autoIn)
autoIn:perform()
preparation.update(player)
local autoBaseIn = manualQueue.queue[1]
expect(#manualQueue.queue == 1 and autoBaseIn.item == autoBase
    and autoBaseIn.maxTime == incomingBase.maxTime and autoIngredient.chef == "Cook Name",
    "Auto Cook waits for native transfer success before scheduling base")
quietTransfer(autoBaseIn)
autoBaseIn:perform()
preparation.update(player)
local autoAdd = manualQueue.queue[1]
expect(#manualQueue.queue == 1 and autoAdd.baseItem == autoBase and autoAdd.maxTime == add.maxTime,
    "Auto Cook schedules native-duration add after both moves")
autoAdd:perform()
expect(autoAdd:complete() and autoAdd.baseItem == autoResult, "Auto Cook observes native replacement completion")
preparation.update(player)
local autoReturn = manualQueue.queue[1]
expect(#manualQueue.queue == 1 and autoReturn.item == autoIngredient and autoReturn.destContainer == nativeFridge,
    "Auto Cook returns original ingredient first")
quietTransfer(autoReturn)
autoReturn:perform()
preparation.update(player)
expect(#manualQueue.queue == 0 and nativeRoot:contains(autoResult) and autoBase.container == nil
    and nativeFridge:contains(autoIngredient),
    "Auto Cook does not schedule manual callback's replaced-base return and leaves replacement in root")
extras.values = {}
local canceledBase = nativeItem("Pan", nativeRoot, false)
for _, method in ipairs({ "getWorldItem", "isNoRecipes", "isSpice", "isFrozen", "getExtraItems", "getSpices" }) do
    canceledBase[method] = autoBase[method]
end
expect(preparation.start(player, canceledBase, autoRecipe, nativeRoot, function(rows) return rows[1] end),
    "Auto Cook cancellation fixture starts native ingredient transfer")
local stoppedTransfer = manualQueue.queue[1]
quietTransfer(stoppedTransfer)
stoppedTransfer:stop()
preparation.update(player)
expect(#manualQueue.queue == 0 and nativeFridge:contains(autoIngredient) and extras:size() == 0,
    "native stop of Auto Cook transfer prevents movement and later add")
expect(preparation.start(player, canceledBase, autoRecipe, nativeRoot, function(rows) return rows[1] end),
    "fresh start works after installed native transfer cancellation")
quietTransfer(manualQueue.queue[1])
manualQueue.queue[1]:stop()
preparation.update(player)
expect(preparation.start(player, canceledBase, autoRecipe, nativeRoot, function(rows) return rows[1] end),
    "Auto Cook starts before native destination refuses transfer")
local rejectedAutoTransfer = manualQueue.queue[1]
nativeRoot.allowed = false
quietTransfer(rejectedAutoTransfer)
rejectedAutoTransfer:perform()
preparation.update(player)
expect(#manualQueue.queue == 0 and nativeFridge:contains(autoIngredient) and extras:size() == 0,
    "native refused Auto Cook transfer invokes callback without movement or subsequent add")
nativeRoot.allowed = true
expect(preparation.start(player, canceledBase, autoRecipe, nativeRoot, function(rows) return rows[1] end),
    "fresh start works after installed native transfer refusal")
quietTransfer(manualQueue.queue[1])
manualQueue.queue[1]:stop()
preparation.update(player)
-- Register both real menu handlers. The suppressor integration bridge is doubled;
-- its own installed-source suite tests the real bridge separately.
env.Events = {}
for _, name in ipairs({ "OnFillInventoryObjectContextMenu", "OnPlayerUpdate", "OnPlayerDeath", "OnGameStart" }) do
    local handlers = {}
    env.Events[name] = { handlers = handlers, Add = function(handler) handlers[#handlers + 1] = handler end }
end
env.getText = function(key, name) return name and (key .. ":" .. name) or key end
local menuBase = nativeItem("Pan", nativeRoot, false)
for _, method in ipairs({ "getWorldItem", "isNoRecipes", "isSpice", "isFrozen", "getExtraItems", "getSpices" }) do
    menuBase[method] = autoBase[method]
end
extras.values = {}
local choke = nativeItem("ChokeTubeImproved", nativeRoot, false)
local bottle = nativeItem("PopBottle", nativeRoot, false)
local tape = nativeItem("DuctTape", nativeRoot, false)
local facts = {
    [choke] = { fullType = "Base.ChokeTubeImproved", partType = "Canon", broken = false, converted = false },
    [bottle] = { fullType = "Base.PopBottle", fluidEmpty = true },
    [tape] = { fullType = "Base.DuctTape", currentUses = 1 },
}
local bridge = {
    isIntegrationLatched = function() return false end, isReady = function() return true end,
    addMenuHandler = function(handler) env.Events.OnFillInventoryObjectContextMenu.Add(handler); return true end,
    isMenuHandlerActive = function() return true end, installPrefillRehydration = function() return true end,
    installAttackDispatcher = function() return true end, partFacts = function(item) return facts[item] end,
    menuPlayer = function(playerNum)
        local actor = env.getSpecificPlayer(playerNum)
        if env.require("modelus-core/Inventory").isLocalSinglePlayer(actor) then return actor end
    end,
    addTranslatedMenuOption = function(context, labelKey, target, callback, playerNum, reasonKeys)
        if #reasonKeys > 0 then callback = nil end
        return context:addOption(env.getText(labelKey), target, callback, playerNum)
    end,
}
local coreRequire = env.require
env.require = function(name)
    if name == "modelus-core/FirearmSuppressorB42" then return bridge end
    return coreRequire(name)
end
local function loadFeature(file)
    local chunk = assert(loadfile(file))
    setfenv(chunk, env)
    return chunk()
end
loadFeature("mods/modelus/common/media/lua/client/auto-cook/AutoCook.lua")
loadFeature("mods/modelus/common/media/lua/client/improvised-suppressor/ImprovisedSuppressor.lua")
local handlers = env.Events.OnFillInventoryObjectContextMenu.handlers
expect(#handlers == 2, "Auto Cook and suppressor register additive inventory menu callbacks")
local function dispatch(selected)
    local context = { options = {} }
    function context:addOption(label) self.options[#self.options + 1] = label end
    for _, handler in ipairs(handlers) do handler(0, context, { selected }) end
    return context.options
end
local cookOptions, suppressorOptions = dispatch(menuBase), dispatch(choke)
expect(#cookOptions == 1 and cookOptions[1] == "ContextMenu_ModelusAutoCookRecipe:Stir fry",
    "mixed inventory dispatch offers Auto Cook on recipe base only")
expect(#suppressorOptions == 1 and suppressorOptions[1] == "ContextMenu_ModelusMakeImprovisedSuppressor",
    "mixed inventory dispatch offers suppressor conversion on choke only")
local scripts = path:gsub("/lua/?$", "") .. "/scripts/generated/"
local function readFile(name)
    local file = assert(io.open(scripts .. name, "r"), "configured installed script unavailable: " .. name)
    local text = file:read("*a")
    file:close()
    return text
end
local recipes = readFile("evolvedrecipes.txt")
local fishing = readFile("recipes/recipes_fishing_evolvedrecipe.txt")
local food = readFile("items/food.txt")
for _, fixture in ipairs({
    { recipes, "Stir fry", "Base.Pan", "Base.PanFriedVegetables", "4" },
    { recipes, "Soup", "Base.Pot", "Base.PotOfSoupRecipe", "6" },
    { recipes, "Burger2", "Base.Burger", "Base.Burger", "2" },
    { recipes, "Oatmeal", "Base.Oatmeal", "Base.Oatmeal", "3" },
    { fishing, "AddBaitToChum", "Base.Chum", "Base.Chum", "10" },
}) do
    local block = fixture[1]:match("evolvedrecipe%s+" .. fixture[2] .. "%s*{([^}]*)}")
    expect(block and block:find("BaseItem%s*=%s*" .. fixture[3]:gsub("%.", "%%."))
        and block:find("ResultItem%s*=%s*" .. fixture[4]:gsub("%.", "%%."))
        and block:find("MaxItems%s*=%s*" .. fixture[5] .. "%s*,"),
        "installed recipe data: " .. fixture[2])
end
for _, name in ipairs({ "Steak", "Bacon", "Salt", "Basil" }) do
    local block = food:match("item%s+" .. name .. "%s*{([^}]*)}")
    expect(block and block:find("Stir fry:", 1, true), "installed stir fry ingredient: " .. name)
    if name == "Bacon" then expect(block:find("Sandwich:4|Cooked", 1, true), "bacon sandwich cooked-only") end
    if name == "Salt" or name == "Basil" then
        expect(block:find("Spice%s*=%s*true"), name .. " is native spice")
    end
end
local soupBlock = assert(recipes:match("evolvedrecipe%s+Soup%s*{([^}]*)}"))
local minimumWater = tonumber(assert(soupBlock:match("MinimumWater%s*=%s*([%d%.]+)")))
expect(minimumWater == 0.9, "installed soup requires 0.9 water")
local burgerBlock = assert(recipes:match("evolvedrecipe%s+Burger2%s*{([^}]*)}"))
expect(burgerBlock:find("AddIngredientIfCooked%s*=%s*true")
    and burgerBlock:find("CanAddSpicesEmpty%s*=%s*true"),
    "installed Burger2 permits cooked base and empty-dish spices")
local water = 0
local soup = {
    getUntranslatedName = function() return "Soup" end, getName = function() return "Soup" end,
    getItemsCanBeUse = function() return javaList({ autoIngredient }) end,
    needToBeCooked = function() return true end, isAllowFrozenItem = function() return false end,
}
env.RecipeManager.getEvolvedRecipe = function()
    return javaList(water >= minimumWater and { soup } or {})
end
expect(#preparation.describe(player, menuBase) == 0, "mocked native soup lookup rejects insufficient water")
water = minimumWater
expect(#preparation.describe(player, menuBase) == 1, "mocked native soup lookup accepts required water")
-- The Java recipe engine is unavailable here. These small recipe doubles use
-- the caps and base/result types checked above, while the add, perform, and
-- queue handoff are the installed native Lua implementations.
env.getItemEvolvedRecipeName = function(value) return value end
env.getItemDisplayName = function(value) return value end
env.isItemFood = function() return false end
local function recipeFlow(name, cap, replaces)
    local ledger, spices = javaList(), javaList()
    local function foodItem(itemName, nonFood)
        local item = nativeItem(itemName, nativeRoot, not nonFood)
        function item:getWorldItem() return nil end
        function item:isNoRecipes() return false end
        function item:isSpice() return itemName == "Salt" or itemName == "Cinnamon" end
        function item:isFrozen() return false end
        function item:getExtraItems() return ledger end
        function item:getSpices() return spices end
        function item:isCustomName() return true end
        function item:getFoodType() return "Meal" end
        function item:getHeat() return 1 end
        function item:setHeat() end
        return item
    end
    local names = {
        ["Stir fry"] = { "Pan", "PanFriedVegetables", "Steak", "Bacon", "Salt", "Stir fry" },
        Soup = { "Pot", "PotOfSoupRecipe", "Tomato", "Cabbage", "Salt", "Soup" },
        Burger2 = { "Burger", "Burger", "Tomato", "Cabbage", "Salt", "Burger" },
        Oatmeal = { "Oatmeal", "Oatmeal", "Apple", "Banana", "Cinnamon", "Oatmeal" },
        AddBaitToChum = { "Chum", "Chum", "Bread", "Baguette", nil, "AddBaitToChum" },
    }
    local fixture = names[name]
    local recipeSource = name == "AddBaitToChum" and fishing or recipes
    local recipeBlock = assert(recipeSource:match("evolvedrecipe%s+" .. name .. "%s*{([^}]*)}"))
    if name ~= "AddBaitToChum" then
        expect(recipeBlock:find("Template%s*=%s*" .. fixture[6] .. "%s*,"),
            name .. " installed recipe references ingredient template")
    end
    for _, ingredientName in ipairs({ fixture[3], fixture[4] }) do
        local block = assert(food:match("item%s+" .. ingredientName .. "%s*{([^}]*)}"))
        local evolved = assert(block:match("EvolvedRecipe%s*=%s*([^\n]+)"))
        expect(evolved:find(fixture[6] .. ":", 1, true),
            name .. " installed food data permits " .. ingredientName)
    end
    if fixture[5] then
        local block = assert(food:match("item%s+" .. fixture[5] .. "%s*{([^}]*)}"))
        expect(block:find("Spice%s*=%s*true") and block:find(fixture[6] .. ":", 1, true),
            name .. " installed spice data permits " .. fixture[5])
    end
    local dish = foodItem(fixture[1], name == "Stir fry" or name == "Soup")
    function dish:isCooked() return name == "Burger2" end
    if name == "Burger2" then
        expect(dish:isCooked() and recipeBlock:find("AddIngredientIfCooked%s*=%s*true"),
            "Burger2 fixture uses a cooked base allowed by installed recipe data")
    end
    local first = foodItem(fixture[3])
    local second = foodItem(fixture[4])
    local salt = fixture[5] and foodItem(fixture[5]) or nil
    local recipe = {
        getUntranslatedName = function() return name end,
        getName = function() return name end,
        needToBeCooked = function() return true end,
        isAllowFrozenItem = function() return false end,
        isResultItem = function(_, value) return value == dish or value == dish.result end,
        getItemsCanBeUse = function()
            local candidates = {}
            if ledger:size() < cap then candidates[#candidates + 1] = first; candidates[#candidates + 1] = second end
            if salt and not spices:contains(salt:getFullType()) then candidates[#candidates + 1] = salt end
            return javaList(candidates)
        end,
    }
    function recipe:addItem(current, ingredient)
        if ingredient == salt then spices:add(salt:getFullType())
        else ledger:add(ingredient:getFullType()) end
        if replaces and current == dish then
            nativeRoot.items[current], current.container = nil, nil
            dish.result = foodItem(names[name][2])
            return dish.result
        end
        return current
    end
    local fixtureWater = name == "Soup" and 0 or minimumWater
    env.RecipeManager.getEvolvedRecipe = function()
        return javaList(fixtureWater >= minimumWater and { recipe } or {})
    end
    local menu = { options = {} }
    function menu:addOption(label, target, callback)
        self.options[#self.options + 1] = { label = label, callback = callback }
    end
    env.ModelusAutoCook.onFillInventoryObjectContextMenu(0, menu, { dish })
    if name == "Soup" then
        expect(#menu.options == 0 and #manualQueue.queue == 0,
            "Soup Auto Cook menu rejects mocked native insufficient-water lookup")
        fixtureWater = minimumWater
        env.ModelusAutoCook.onFillInventoryObjectContextMenu(0, menu, { dish })
    end
    expect(#menu.options == 1, name .. " Auto Cook offers installed-data fixture")
    menu.options[1].callback()
    if name == "Stir fry" then
        local stoppedAdd = manualQueue.queue[1]
        expect(stoppedAdd and stoppedAdd.baseItem == dish, "Auto Cook queues add for native cancellation")
        stoppedAdd:stop()
        preparation.update(player)
        expect(#manualQueue.queue == 0 and ledger:size() == 0 and nativeRoot:contains(dish),
            "native stop of Auto Cook add prevents mutation and further actions")
        expect(stoppedAdd:complete() == false and ledger:size() == 0,
            "late completion after native stop cannot mutate dish")
        menu.options[1].callback()
        expect(#manualQueue.queue == 1, "fresh click starts after native add cancellation")
    end
    local current = dish
    for index = 1, cap do
        local ingredient = index == 2 and second or first
        if index > 2 then ingredient = index % 2 == 1 and first or second end
        local action = manualQueue.queue[1]
        expect(#manualQueue.queue == 1 and action and action.baseItem == current
            and action.usedItem == ingredient and action.maxTime == 90,
            name .. " Auto Cook queues one native timed add in variety order")
        local previous = current
        if index % 2 == 1 then action:perform() end
        expect(action:complete(), name .. " Auto Cook guarded native add completes")
        current = action.baseItem
        if index % 2 == 0 then action:perform() end
        preparation.update(player)
        if index < cap then
            local expected = (index + 1) % 2 == 1 and first or second
            expect(manualQueue.queue[1] and manualQueue.queue[1].usedItem == expected,
                name .. " either completion order queues the same next ingredient")
        end
        if index == 1 then
            expect((current ~= previous) == replaces, name .. " has expected native result identity")
        end
    end
    local offered = recipe:getItemsCanBeUse()
    expect(ledger:size() == cap and not offered:contains(first) and not offered:contains(second)
        and (not salt or offered:contains(salt)), name .. " mocked engine enforces its main cap")
    if salt then
        local spiceAction = manualQueue.queue[1]
        expect(#manualQueue.queue == 1 and spiceAction and spiceAction.baseItem == current
            and spiceAction.usedItem == salt and spiceAction.maxTime == 90,
            name .. " Auto Cook queues independently eligible spice after mains")
        expect(spiceAction:complete(), name .. " Auto Cook spice completion succeeds")
        spiceAction:perform()
        preparation.update(player)
        expect(spices:size() == 1 and not recipe:getItemsCanBeUse():contains(salt)
            and ledger:size() == cap, name .. " mocked engine rejects duplicate spice after native completion")
    end
    expect(#manualQueue.queue == 0 and nativeRoot:contains(current),
        name .. " Auto Cook terminates with final exact result in root")
end
recipeFlow("Stir fry", 4, true)
recipeFlow("Soup", 6, true)
recipeFlow("Burger2", 2, false)
recipeFlow("Oatmeal", 3, false)
recipeFlow("AddBaitToChum", 10, false)
print("Auto Cook native-source smoke: native modules and action duration")
return assertions
