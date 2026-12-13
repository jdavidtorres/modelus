local assertions = 0
local diagnosticsByEnvironment = {}
local function loadDiagnostics(env)
    if diagnosticsByEnvironment[env] then return diagnosticsByEnvironment[env] end
    local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua"))
    setfenv(chunk, env)
    diagnosticsByEnvironment[env] = chunk()
    return diagnosticsByEnvironment[env]
end
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local catalogEnv = setmetatable({}, { __index = _G })
local catalogChunk = assert(loadfile("mods/modelus/common/media/lua/shared/weight-reducer/WeightReducerCatalog.generated.lua"))
setfenv(catalogChunk, catalogEnv)
catalogChunk()

local events, registrations = {}, {}
for _, name in ipairs({"OnGameStart", "OnPlayerUpdate", "OnPlayerDeath", "OnContainerUpdate", "OnSave"}) do
    events[name] = { Add = function(callback)
        registrations[name] = (registrations[name] or 0) + 1
        events[name].callback = callback
    end }
end
local logs = {}
local activePlayer
local campingLightFireCategory, campingFuelCategory = {}, {}
local campingLightFireType, campingFuelType = {}, {Sheet = 0.25}
local nativeFuelMenu = { getFuelDurationForItemInHours = function(item)
    if not item then return 0 end
    local value = campingLightFireCategory[item:getCategory()] or campingFuelCategory[item:getCategory()]
        or campingLightFireType[item:getType()] or campingFuelType[item:getType()]
    local ratio = 2 / 3
    if item:getFireFuelRatio() > 0 then ratio = item:getFireFuelRatio()
    elseif item:IsClothing() or item:IsInventoryContainer() or item:IsLiterature() or item:IsMap() then ratio = 0.25 end
    if value then return math.min(value, item:getActualWeight() * ratio) end
    return item:getActualWeight() * ratio
end }
local fuelEnv = setmetatable({
    ISCampingMenu = nativeFuelMenu,
    campingLightFireCategory = campingLightFireCategory, campingFuelCategory = campingFuelCategory,
    campingLightFireType = campingLightFireType, campingFuelType = campingFuelType,
    require = function(path) if path ~= "Camping/ISCampingMenu" then error("unexpected require: " .. tostring(path)) end end,
}, {__index = _G})
local fuelChunk = assert(loadfile("mods/modelus/common/media/lua/client/weight-reducer/WeightReducerFuel.lua"))
setfenv(fuelChunk, fuelEnv); fuelChunk()
local fuelSupport = fuelEnv.WeightReducerFuel
local scriptItem = { weight = 10, doParamCalls = 0, setterCalls = 0 }
function scriptItem:getActualWeight() return self.weight end
function scriptItem:DoParam() self.doParamCalls = self.doParamCalls + 1 end
function scriptItem:setActualWeight(value) self.setterCalls = self.setterCalls + 1; self.weight = value end
local environmentDiagnostics
local coreModules = {}
local function loadCoreModule(path, env)
    if coreModules[path] then return coreModules[path] end
    local chunk = assert(loadfile(path))
    setfenv(chunk, env)
    coreModules[path] = chunk()
    return coreModules[path]
end
local environment
environment = {
    WeightReducer = {}, WeightReducerCatalog_Generated = catalogEnv.WeightReducerCatalog_Generated,
    WeightReducerFuel = fuelSupport,
    require = function(path)
        if path == "modelus-core/Diagnostics" then
            if not environmentDiagnostics then environmentDiagnostics = loadDiagnostics(environment) end
            return environmentDiagnostics
        end
        if path == "modelus-core/Lists" then
            return loadCoreModule("mods/modelus/common/media/lua/shared/modelus-core/Lists.lua", environment)
        end
        if path == "modelus-core/Numbers" then
            return loadCoreModule("mods/modelus/common/media/lua/shared/modelus-core/Numbers.lua", environment)
        end
        if path == "modelus-core/Inventory" then
            return loadCoreModule("mods/modelus/common/media/lua/shared/modelus-core/Inventory.lua", environment)
        end
        if path == "weight-reducer/WeightReducerFuel" then return true end
    end,
    Events = events, getPlayer = function() return activePlayer end, print = function(message) logs[#logs + 1] = message end,
    ScriptManager = {instance = {getItem = function() return scriptItem end}},
    getDebug = function() return false end, instanceof = function(item, className) if item.classCheckError then error("class check unavailable") end return item.classes[className] == true end,
    ipairs = ipairs, pairs = pairs, type = type, tostring = tostring, tonumber = tonumber,
    string = string, table = table, math = math, pcall = pcall, unpack = unpack
}
setmetatable(environment, { __index = _G })
local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua"))
setfenv(chunk, environment)
chunk()
local reducer = environment.WeightReducer
expect(reducer.MULTIPLIER == 0.01 and #reducer.ITEMS == 276, "expanded catalog and multiplier are loaded")
expect(reducer._lookup["Base.Log"] == true, "Base.Log is in catalog lookup")
expect(registrations.OnGameStart == 1 and registrations.OnPlayerUpdate == 1 and registrations.OnPlayerDeath == 1, "startup, update and death events registered")
expect(logs[1] == "[Modelus][WeightReducer] [INFO] Loaded catalog entries: 276",
    "startup diagnostic uses shared exact format")
expect(not registrations.OnContainerUpdate and not registrations.OnSave, "unsupported events are not registered")

local function list(items)
    local value = { values = items, dirty = false, getItemsCalls = 0, getItemsLimit = 100 }
    function value:getItems()
        self.getItemsCalls = self.getItemsCalls + 1
        assert(self.getItemsCalls <= self.getItemsLimit, "inventory traversal exceeded fixture call ceiling")
        return self
    end
    function value:size() return #self.values end
    function value:get(index) return self.values[index + 1] end
    function value:setDrawDirty(flag) self.dirty = self.dirty + 1 end
    value.dirty = 0
    return value
end
local function makeItem(fullType, actual, weight, options)
    options = options or {}
    local item = { fullType = fullType, actual = actual, weight = weight, classes = options.classes or {}, custom = options.custom or false,
        container = nil, dataWrites = 0, customWrites = 0, modDataCalls = 0,
        failSetter = options.failSetter, failActualCalls = options.failActualCalls or 0,
        failWeightCalls = options.failWeightCalls or 0, actualSetterCalls = 0, weightSetterCalls = 0,
        perturbActualFirstWrite = options.perturbActualFirstWrite,
        perturbWeightFirstWrite = options.perturbWeightFirstWrite,
        customCheckError = options.customCheckError, fluidCheckError = options.fluidCheckError,
        classCheckError = options.classCheckError, category = options.category or "", itemType = options.itemType or "",
        fireFuelRatio = options.fireFuelRatio or 0, clothing = options.clothing, literature = options.literature, map = options.map }
    function item:getFullType() return self.fullType end
    function item:getActualWeight() return self.actual end
    function item:getWeight() return self.weight end
    function item:setActualWeight(value)
        self.actualSetterCalls = self.actualSetterCalls + 1
        if self.failSetter or self.failActualCalls > 0 then self.failActualCalls = math.max(0, self.failActualCalls - 1); error("setter failure") end
        if self.perturbActualFirstWrite then value = self.perturbActualFirstWrite; self.perturbActualFirstWrite = nil end
        self.actual = value
    end
    function item:setWeight(value)
        self.weightSetterCalls = self.weightSetterCalls + 1
        if self.failSetter or self.failWeightCalls > 0 then self.failWeightCalls = math.max(0, self.failWeightCalls - 1); error("setter failure") end
        if self.perturbWeightFirstWrite then value = self.perturbWeightFirstWrite; self.perturbWeightFirstWrite = nil end
        self.weight = value
    end
    function item:isCustomWeight() if self.customCheckError then error("custom weight unknown") end return self.custom end
    function item:setCustomWeight(value) self.customWrites = self.customWrites + 1; self.custom = value end
    function item:getScriptItem() return self.scriptItem end
    function item:getWeightEmpty() return self.weightEmpty end
    function item:getCurrentUsesFloat() return self.uses end
    function item:getReplaceOnDeplete() return self.replaceOnDeplete end
    function item:getContainer() return self.container end
    function item:getOutermostContainer() if self.hasOuter then return self.outer end return self.container end
    function item:getFluidContainer() if self.fluidCheckError then error("fluid check unavailable") end return self.fluid end
    function item:getCategory() return self.category end
    function item:getType() return self.itemType end
    function item:getFireFuelRatio() return self.fireFuelRatio end
    function item:IsClothing() return self.clothing == true end
    function item:IsInventoryContainer() return self.classes.InventoryContainer == true end
    function item:IsLiterature() return self.literature == true end
    function item:IsMap() return self.map == true end
    function item:getModData() self.modDataCalls = self.modDataCalls + 1; return {} end
    function item:IsInventoryContainer() return self.inventory ~= nil end
    function item:getInventory() return self.inventory end
    return item
end
local function player(inventory, num)
    return { getInventory = function() return inventory end, getPlayerNum = function() return num or 0 end }
end
local function put(inv, item)
    inv.values[#inv.values + 1] = item
    item.container = inv
end
local root = list({})
local sheet = makeItem("Base.Sheet", 1, 1, {itemType = "Sheet"})
local changedBeforeFuelGate = reducer._changedCount
environment.require = function(path)
    if path == "modelus-core/Diagnostics" then return environmentDiagnostics end
    if path == "weight-reducer/WeightReducerFuel" then error("fuel integration unavailable") end
end
environment.WeightReducerFuel = nil
expect(not reducer.applyItem(sheet) and sheet.actual == 1 and sheet.weight == 1
    and reducer._tracked[sheet] == nil and reducer._changedCount == changedBeforeFuelGate,
    "missing Camping integration fails closed before Sheet mutation and success count")
environment.require = function(path)
    if path == "modelus-core/Diagnostics" then return environmentDiagnostics end
    if path == "weight-reducer/WeightReducerFuel" then return true end
end
environment.WeightReducerFuel = fuelSupport
expect(reducer.applyItem(sheet) and sheet.actual == 0.01 and sheet.weight == 0.01,
    "fuel-dependent Sheet reduces after support becomes available")
expect(math.abs(nativeFuelMenu.getFuelDurationForItemInHours(sheet) * 60 - 15) < 0.000001,
    "tracked Sheet keeps its original 15-minute fuel duration")
local installedFuelWrapper = nativeFuelMenu.getFuelDurationForItemInHours
expect(fuelSupport.install(reducer) and nativeFuelMenu.getFuelDurationForItemInHours == installedFuelWrapper,
    "fuel support installation is idempotent")
reducer.restoreItem(sheet)

local addedTypes = ("P38 JarLid Chopsticks Plate BakingPan BakingTray MuffinTray CocktailUmbrella Corkscrew CuttingBoardPlastic CuttingBoardWooden GrillBrush KitchenTongs OvenMitt Spatula Timer TinOpener BastingBrush Whisk Ladle CheeseGrater Strainer SkewersWooden PizzaCutter BottleOpener BottleOpener_Keychain PlasticFork PlasticKnife PlasticSpoon WoodenFork WoodenSpoon SteelBlock IronBlock CopperSheet SmallCopperSheet CopperScrap AluminumScrap BrassScrap IronScrap SteelScrap NutsBolts Doorknob Hinge Aluminum MeasuringTape KnittingNeedles Pliers RubberHose SmallSaw ViseGrips CheeseCloth String Scotchtape Tarp TarpPiece Pillow Pillow_Crafted Sheet SheetRope Buckle Button BurlapPiece Sponge Paperclip PaperclipBox"):gmatch("%S+")
local newTypeCount = 0
for shortName in addedTypes do
    newTypeCount = newTypeCount + 1
    local item = makeItem("Base." .. shortName, 10, 20, {itemType = shortName})
    local inventory = list({item}); item.container = inventory
    local itemPlayer = player(inventory)
    reducer.reconcile(itemPlayer)
    expect(item.actual == 0.1 and item.weight == 0.2 and reducer._tracked[item] ~= nil,
        "new ordinary type reduces both weights: " .. shortName)
    local actualCalls, weightCalls = item.actualSetterCalls, item.weightSetterCalls
    reducer.reconcile(itemPlayer)
    expect(item.actualSetterCalls == actualCalls and item.weightSetterCalls == weightCalls,
        "new type repeated reconcile does not call setters: " .. shortName)
    inventory.values = {}
    item.container = nil
    reducer.reconcile(itemPlayer)
    expect(item.actual == 10 and item.weight == 20 and reducer._tracked[item] == nil,
        "new type restores on departure: " .. shortName)
    expect(item.customWrites == 0 and item.modDataCalls == 0,
        "new type does not write customWeight or modData: " .. shortName)
end
expect(newTypeCount == 65, "runtime lifecycle covers all 65 additions")

local nestedRoot, nestedInventory = list({}), list({})
local nestedBag = makeItem("Base.Bag", 1, 1, {classes = {InventoryContainer = true}})
nestedBag.inventory = nestedInventory
put(nestedRoot, nestedBag)
local nestedSheet = makeItem("Base.Sheet", 1, 1, {itemType = "Sheet"})
local nestedPlate = makeItem("Base.Plate", 2, 2)
local splint = makeItem("Base.Splint", 1, 1)
local externalSplint = makeItem("Base.Splint", 1, 1)
local coffee = makeItem("Base.Coffee2", 1, 1, {classes = {Food = true}})
put(nestedInventory, nestedSheet); put(nestedInventory, nestedPlate); put(nestedInventory, splint); put(nestedInventory, coffee)
nestedSheet.outer, nestedPlate.outer = nestedRoot, nestedRoot
nestedSheet.hasOuter, nestedPlate.hasOuter = true, true
splint.outer, splint.hasOuter = nestedRoot, true
local externalSheet = makeItem("Base.Sheet", 1, 1, {itemType = "Sheet"})
local externalSheetInventory = list({externalSheet}); externalSheet.container = externalSheetInventory
reducer.reconcile(player(nestedRoot))
expect(splint.actual == 0.01 and splint.weight == 0.01 and externalSplint.actual == 1
    and externalSplint.weight == 1 and reducer._tracked[externalSplint] == nil
    and coffee.actualSetterCalls == 0 and coffee.weightSetterCalls == 0 and reducer._tracked[coffee] == nil,
    "nested Splint reduced, external Splint and Coffee2 unchanged")
local splintActualCalls, splintWeightCalls = splint.actualSetterCalls, splint.weightSetterCalls
reducer.reconcile(player(nestedRoot))
expect(splint.actualSetterCalls == splintActualCalls and splint.weightSetterCalls == splintWeightCalls,
    "nested Splint reconciliation is idempotent")
expect(nestedSheet.actual == 0.01 and nestedPlate.actual == 0.02
    and externalSheet.actual == 1 and reducer._tracked[externalSheet] == nil,
    "nested carried Sheet and Plate reduce while an identical external Sheet stays vanilla")
nestedRoot.values = {}
nestedBag.container = nil
nestedSheet.outer, nestedPlate.outer = nil, nil
splint.outer = nil
reducer.reconcile(player(nestedRoot))
expect(nestedSheet.actual == 1 and nestedPlate.actual == 2,
    "nested new types restore after their bag leaves carried inventory")
expect(splint.actual == 1 and splint.weight == 1, "Splint restores on departure")
put(nestedRoot, nestedBag)
splint.outer = nestedRoot
reducer.reconcile(player(nestedRoot))
events.OnPlayerDeath.callback(player(nestedRoot))
expect(nestedSheet.actual == 1 and nestedPlate.actual == 2,
    "death restores newly added nested Sheet and Plate")
expect(splint.actual == 1 and splint.weight == 1 and splint.customWrites == 0 and splint.modDataCalls == 0,
    "death restores Splint without custom weight or modData")

local fuelSpecific = {
    {"Base.SheetRope", 0.8, "SheetRope", 0.2 * 60},
    {"Base.Chopsticks", 0.2, "Chopsticks", 5},
}
campingFuelType.SheetRope = nil
campingFuelType.Chopsticks = 5 / 60
for _, spec in ipairs(fuelSpecific) do
    local item = makeItem(spec[1], spec[2], spec[2], {itemType = spec[3], fireFuelRatio = spec[3] == "SheetRope" and 0.25 or 0})
    expect(reducer.applyItem(item), "fuel-dependent type applies: " .. spec[1])
    expect(math.abs(nativeFuelMenu.getFuelDurationForItemInHours(item) * 60 - spec[4]) < 0.000001,
        "fuel duration uses original snapshot: " .. spec[1])
    reducer.restoreItem(item)
end

local excludedNewSpecs = {
    {"HandWeapon", "Base.PlasticFork"}, {"Food", "Base.Plate"},
    {"DrainableComboItem", "Base.BakingPan"}, {"InventoryContainer", "Base.BakingTray"},
}
for _, spec in ipairs(excludedNewSpecs) do
    local item = makeItem(spec[2], 4, 4, {classes = {[spec[1]] = true}})
    expect(not reducer.applyItem(item) and item.actual == 4 and item.weight == 4 and reducer._tracked[item] == nil,
        "new type remains excluded by class: " .. spec[1])
end
local customNew = makeItem("Base.Plate", 4, 4, {custom = true})
expect(not reducer.applyItem(customNew) and customNew.actual == 4 and customNew.custom
    and customNew.customWrites == 0 and reducer._tracked[customNew] == nil,
    "new type with preexisting customWeight is unchanged")
local failedClassNew = makeItem("Base.Plate", 4, 4, {classCheckError = true})
expect(not reducer.applyItem(failedClassNew) and failedClassNew.actual == 4 and reducer._tracked[failedClassNew] == nil,
    "new type with an unavailable class check fails closed")
local fluidNew = makeItem("Base.BakingPan", 4, 4)
fluidNew.fluid = {getAmount = function() return 1 end}
expect(not reducer.applyItem(fluidNew) and fluidNew.actual == 4,
    "new cookware with nonempty fluid remains unchanged")
local rollbackSheet = makeItem("Base.Sheet", 7, 7, {failWeightCalls = 1})
expect(not reducer.applyItem(rollbackSheet) and rollbackSheet.actual == 7 and rollbackSheet.weight == 7
    and reducer._tracked[rollbackSheet] == nil,
    "Sheet setter failure rolls back both weights without tracking")

local carried = makeItem("Base.Log", 9, 9)
put(root, carried)
local externalInventory = list({})
local external = makeItem("Base.Log", 9, 9)
put(externalInventory, external)
local p = player(root)
activePlayer = nil
events.OnGameStart.callback()
activePlayer = p
events.OnPlayerUpdate.callback(p)
expect(carried.actual == 0.09 and carried.weight == 0.09, "startup applies reduction to carried instance: " .. tostring(carried.actual) .. "/" .. tostring(carried.weight) .. "; tracked=" .. tostring(reducer._tracked[carried]) .. "; logs=" .. table.concat(logs, " | "))
expect(external.actual == 9 and external.weight == 9, "same type outside inventory remains vanilla")
expect(carried.customWrites == 0 and carried.dataWrites == 0, "application does not write customWeight or modData")
expect(carried.modDataCalls == 0 and scriptItem.weight == 10 and scriptItem.doParamCalls == 0 and scriptItem.setterCalls == 0, "script weights and modData remain untouched")
reducer.reconcile(p)
expect(carried.actual == 0.09 and external.actual == 9, "repeated reconcile is idempotent")
local actualCallsBeforeRepeat, weightCallsBeforeRepeat = carried.actualSetterCalls, carried.weightSetterCalls
reducer.reconcile(p)
expect(carried.actualSetterCalls == actualCallsBeforeRepeat and carried.weightSetterCalls == weightCallsBeforeRepeat,
    "repeated reconcile does not invoke setters on an already tracked item")
events.OnGameStart.callback()
expect(carried.actual == 0.09, "repeated game start does not compound instance reduction")
expect(carried.actualSetterCalls == actualCallsBeforeRepeat and carried.weightSetterCalls == weightCallsBeforeRepeat,
    "repeated game start neither restores nor reapplies a tracked instance")

local nestedInventory = list({})
local bag = makeItem("Base.Bag", 1, 1, {classes = { InventoryContainer = true}})
bag.inventory = nestedInventory
put(root, bag)
local nested = makeItem("Base.Log", 9, 9)
put(nestedInventory, nested)
nested.outer = root
nested.hasOuter = true
reducer.reconcile(p)
expect(nested.actual == 0.09, "nested carried bag content is reduced")
local rootDirtyBeforeNestedApply, nestedDirtyBeforeNestedApply = root.dirty, nestedInventory.dirty
local freshNested = makeItem("Base.Log", 9, 9)
put(nestedInventory, freshNested)
freshNested.outer = root
freshNested.hasOuter = true
reducer.reconcile(p)
expect(root.dirty == rootDirtyBeforeNestedApply + 1 and nestedInventory.dirty == nestedDirtyBeforeNestedApply + 1,
    "one nested instance application dirties both immediate and outer containers")
put(nestedInventory, bag)
root.getItemsCalls, nestedInventory.getItemsCalls = 0, 0
reducer.reconcile(p)
expect(nested.actual == 0.09, "visited-container guard handles cyclic nested inventories")
expect(root.getItemsCalls == 1 and nestedInventory.getItemsCalls == 1,
    "cycle traversal visits each unique inventory exactly once")
nestedInventory.values = {nested}
local secondBag = list({})
local bagTwo = makeItem("Base.Bag2", 1, 1, {classes = {InventoryContainer = true}})
bagTwo.inventory = secondBag
put(root, bagTwo)
for i = #nestedInventory.values, 1, -1 do
    if nestedInventory.values[i] == nested then table.remove(nestedInventory.values, i) end
end
put(secondBag, nested)
nested.outer = root
nested.hasOuter = true
reducer.reconcile(p)
expect(nested.actual == 0.09 and reducer._tracked[nested] ~= nil, "move between carried nested bags stays reduced")
root.values = {bag}
nested.outer = secondBag
nested.hasOuter = true
reducer.reconcile(p)
expect(nested.actual == 9 and secondBag.dirty > 0 and nestedInventory.dirty > 0, "whole-bag departure restores and dirties actual containers")
root.values = {bag, bagTwo}
nested.outer = root
nested.hasOuter = true
reducer.reconcile(p)
expect(nested.actual == 0.09, "whole-bag reentry reapplies original-based reduction")

root.values = {}
nested.outer = nil
nested.hasOuter = true
events.OnPlayerUpdate.callback(player(root, 1))
expect(nested.actual == 0.09 and reducer._updateTick == 0, "nonlocal player update is ignored")
for i = 1, 29 do events.OnPlayerUpdate.callback(p) end
expect(nested.actual == 0.09, "departure remains reduced before tick 30")
events.OnPlayerUpdate.callback(p)
expect(nested.actual == 9, "departure restores on exactly tick 30: " .. tostring(nested.actual) .. " tick=" .. tostring(reducer._updateTick))
expect(nestedInventory.dirty > 0, "departure dirties the original nested item container")

local vanillaRoot = list({})
local vanilla = makeItem("Base.Log", 9, 9)
put(vanillaRoot, vanilla)
reducer.reconcile(player(vanillaRoot))
expect(vanilla.actual == 0.09, "newly loaded vanilla instance is reapplied")
local loadEvents = {}
for _, name in ipairs({"OnGameStart", "OnPlayerUpdate", "OnPlayerDeath"}) do
    loadEvents[name] = {Add = function(callback) loadEvents[name].callback = callback end}
end
local deserialized = makeItem("Base.Log", 9, 9)
local loadedInventory = list({deserialized}); deserialized.container = loadedInventory
local loadedPlayer = player(loadedInventory)
local loadEnv
loadEnv = setmetatable({WeightReducer = {}, WeightReducerCatalog_Generated = catalogEnv.WeightReducerCatalog_Generated,
    require = function(path) if path == "modelus-core/Diagnostics" then return loadDiagnostics(loadEnv) end end, Events = loadEvents, getPlayer = function() return loadedPlayer end,
    print = function() end, instanceof = environment.instanceof}, {__index = environment})
local loadChunk = assert(loadfile("mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua"))
setfenv(loadChunk, loadEnv)
local loadedVarargs = loadEnv.require("modelus-core/Varargs")
expect(loadedVarargs.unpack({0.09}) == 0.09,
    "isolated core loader provides unpack in the reducer fixture")
loadChunk(); loadEvents.OnGameStart.callback()
expect(deserialized.actual == 0.09 and deserialized.weight == 0.09,
    "isolated load creates a fresh module and reapplies to vanilla deserialized instance: "
        .. tostring(deserialized.actual) .. "/" .. tostring(deserialized.weight))
events.OnPlayerDeath.callback(p)
expect(vanilla.actual == 9, "death restores tracked instances")

local excludedSpecs = {
    {"HandWeapon", "HandWeapon", "Base.Hammer"}, {"Food", "Food", "Base.Plank"},
    {"DrainableComboItem", "DrainableComboItem", "Base.Plank"},
    {"InventoryContainer", "InventoryContainer", "Base.Plank"}
}
expect(reducer._lookup["Base.Paper"] ~= true, "Base.Paper is an uncatalogued ordinary type")
local uncatalogued = makeItem("Base.Paper", 2, 2)
local uncataloguedInventory = list({uncatalogued}); uncatalogued.container = uncataloguedInventory
reducer.reconcile(player(uncataloguedInventory))
expect(uncatalogued.actual == 2 and uncatalogued.weight == 2 and reducer._tracked[uncatalogued] == nil,
    "uncatalogued ordinary items are not modified or tracked")
for _, spec in ipairs(excludedSpecs) do
    local item = makeItem(spec[3], 9, 9, {classes = {[spec[2]] = true}})
    local inv = list({item}); item.container = inv
    reducer.reconcile(player(inv))
    expect(item.actual == 9, "excluded category remains unchanged: " .. spec[1])
end
local plankWeapon = makeItem("Base.Plank", 2, 2, {classes = {HandWeapon = true}})
local plankWeaponInventory = list({plankWeapon}); plankWeapon.container = plankWeaponInventory
reducer.reconcile(player(plankWeaponInventory))
expect(plankWeapon.actual == 2 and plankWeapon.weight == 2, "Base.Plank HandWeapon instance is excluded by native class")
local anotherHammer = makeItem("Base.Hammer", 2, 2, {classes = {HandWeapon = true}})
local hammerInv = list({anotherHammer}); anotherHammer.container = hammerInv
reducer.reconcile(player(hammerInv))
local custom = makeItem("Base.Log", 9, 9, {custom = true})
local customInv = list({custom}); custom.container = customInv
reducer.reconcile(player(customInv))
expect(custom.actual == 9, "preexisting custom weight remains unchanged")
expect(custom.custom == true and custom.customWrites == 0, "preexisting custom flag is not changed")
local fluid = makeItem("Base.Log", 9, 9)
fluid.fluid = {getAmount = function() return 1 end}
local fluidInv = list({fluid}); fluid.container = fluidInv
reducer.reconcile(player(fluidInv))
expect(fluid.actual == 9, "fluid-containing instance remains unchanged")
local unknown = makeItem("Base.Log", 9, 9, {customCheckError = true})
local unknownInv = list({unknown}); unknown.container = unknownInv
reducer.reconcile(player(unknownInv))
expect(unknown.actual == 9, "unknown custom-weight state fails closed")
local badFluid = makeItem("Base.Log", 9, 9, {fluidCheckError = true})
local badFluidInv = list({badFluid}); badFluid.container = badFluidInv
reducer.reconcile(player(badFluidInv))
expect(badFluid.actual == 9, "unknown fluid state fails closed")
local badClass = makeItem("Base.Log", 9, 9, {classCheckError = true})
local badClassInv = list({badClass}); badClass.container = badClassInv
reducer.reconcile(player(badClassInv))
expect(badClass.actual == 9, "unknown native class fails closed")

local failing = makeItem("Base.Log", 9, 9, {failSetter = true})
expect(not reducer.applyItem(failing) and failing.actual == 9 and failing.weight == 9, "setter failure rolls back and does not claim success")
local failRestore = makeItem("Base.Log", 9, 9, {failSetter = true})
reducer._tracked[failRestore] = {actual = 4, weight = 4, container = nil, outerContainer = nil, verified = true}
local retained = reducer._tracked[failRestore]
expect(not reducer.restoreItem(failRestore) and reducer._tracked[failRestore] == retained
    and logs[#logs]:match("^%[Modelus%]%[WeightReducer%] %[ERROR%] Could not restore Base.Log; snapshot retained$"),
    "restore failure logs through core and retains snapshot")
local partial = makeItem("Base.Log", 9, 9, {failWeightCalls = 1})
expect(not reducer.applyItem(partial) and partial.actual == 9 and partial.weight == 9, "partial setter failure rolls both values back")
local changedBeforeTolerance = reducer._changedCount
local acceptedActual = makeItem("Base.Log", 9, 9, {perturbActualFirstWrite = 0.0900001})
expect(reducer.applyItem(acceptedActual) and acceptedActual.actual == 0.0900001 and acceptedActual.weight == 0.09,
    "actual-weight readback within 1e-5 tolerance is accepted")
reducer.restoreItem(acceptedActual)
expect(acceptedActual.actual == 9 and acceptedActual.weight == 9, "accepted actual-weight perturbation restores exact snapshot")
local rejectedActual = makeItem("Base.Log", 9, 9, {perturbActualFirstWrite = 0.09002})
expect(not reducer.applyItem(rejectedActual) and rejectedActual.actual == 9 and rejectedActual.weight == 9
    and reducer._tracked[rejectedActual] == nil and reducer._changedCount == changedBeforeTolerance + 1,
    "actual-weight readback beyond tolerance rolls back without success count")
local acceptedWeight = makeItem("Base.Log", 9, 9, {perturbWeightFirstWrite = 0.0900001})
expect(reducer.applyItem(acceptedWeight) and acceptedWeight.actual == 0.09 and acceptedWeight.weight == 0.0900001,
    "display-weight readback within 1e-5 tolerance is accepted")
reducer.restoreItem(acceptedWeight)
expect(acceptedWeight.actual == 9 and acceptedWeight.weight == 9, "accepted display-weight perturbation restores exact snapshot")
local rejectedWeight = makeItem("Base.Log", 9, 9, {perturbWeightFirstWrite = 0.09002})
expect(not reducer.applyItem(rejectedWeight) and rejectedWeight.actual == 9 and rejectedWeight.weight == 9
    and reducer._tracked[rejectedWeight] == nil and reducer._changedCount == changedBeforeTolerance + 2,
    "display-weight readback beyond tolerance rolls back without success count")
local changedBeforePending = reducer._changedCount
local pending = makeItem("Base.Log", 9, 9, {failWeightCalls = 2})
expect(not reducer.applyItem(pending) and reducer._tracked[pending] ~= nil and not reducer._tracked[pending].verified,
    "failed apply and failed rollback retain an unverified snapshot")
expect(reducer._changedCount == changedBeforePending, "failed or pending application does not increment success count")
local pendingInv = list({pending}); pending.container = pendingInv
reducer.reconcile(player(pendingInv))
expect(pending.actual == 0.09 and pending.weight == 0.09 and reducer._tracked[pending].verified,
    "pending snapshot restores safely then reapplies after setters recover")
expect(reducer._changedCount == changedBeforePending + 1, "only verified recovery increments success count")
local departure = makeItem("Base.Log", 9, 9)
local departureInv = list({departure}); departure.container = departureInv
reducer.reconcile(player(departureInv))
expect(departure.actual == 0.09, "eligible instance can be applied")
departureInv.values = {}
departure.outer = externalInventory
departure.hasOuter = true
reducer.reconcile(player(departureInv))
expect(departure.actual == 9 and departure.weight == 9, "restore uses exact original snapshot")

local emptyLogs = {}
local emptyEnv
emptyEnv = setmetatable({WeightReducerCatalog_Generated = {ITEMS = {}, _lookup = {}}, require = function(path) if path == "modelus-core/Diagnostics" then return loadDiagnostics(emptyEnv) end end,
    Events = events, print = function(message) emptyLogs[#emptyLogs + 1] = message end, ipairs = ipairs, pairs = pairs,
    type = type, tostring = tostring, tonumber = tonumber, string = string, table = table, math = math,
    pcall = pcall, unpack = unpack}, {__index = _G})
local emptyChunk = assert(loadfile("mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua"))
setfenv(emptyChunk, emptyEnv); emptyChunk()
expect(#emptyEnv.WeightReducer.ITEMS == 0 and #logs > 0, "empty catalog reports disabled reduction")
local missingLogs = {}
local missingCatalogCalls = 0
local missingEnv
missingEnv = setmetatable({require = function(path)
        if path == "modelus-core/Diagnostics" then return loadDiagnostics(missingEnv) end
        missingCatalogCalls = missingCatalogCalls + 1
        error("missing catalog")
    end, Events = events, print = function(message) missingLogs[#missingLogs + 1] = message end,
    ipairs = ipairs, pairs = pairs, type = type, tostring = tostring, tonumber = tonumber, string = string, table = table,
    math = math, pcall = pcall}, {__index = _G})
local missingChunk = assert(loadfile("mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua"))
setfenv(missingChunk, missingEnv); missingChunk()
local missingDiagnostics = missingEnv.require("modelus-core/Diagnostics")
expect(#missingEnv.WeightReducer.ITEMS == 0 and type(missingDiagnostics.log) == "function"
    and missingCatalogCalls == 2 and #missingLogs > 0,
    "real same-environment Diagnostics loads before deliberate missing-catalog fallback")
local badMultiplierEnv
badMultiplierEnv = setmetatable({WeightReducerCatalog_Generated = {ITEMS = {"Base.Log"}, _lookup = { ["Base.Log"] = true }, MULTIPLIER = 10},
    require = function(path)
        if path == "modelus-core/Diagnostics" then return loadDiagnostics(badMultiplierEnv) end
    end, Events = events, print = function(message) logs[#logs + 1] = message end, ipairs = ipairs, pairs = pairs,
    type = type, tostring = tostring, tonumber = tonumber, string = string, table = table, math = math, pcall = pcall}, {__index = _G})
local badMultiplierChunk = assert(loadfile("mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua"))
setfenv(badMultiplierChunk, badMultiplierEnv); badMultiplierChunk()
expect(badMultiplierEnv.WeightReducer.MULTIPLIER == 0.01, "invalid catalog multiplier retains safe default 0.01")
local exclusionLogs = 0
for _, message in ipairs(logs) do if message:find("Excluded Base.Hammer: HandWeapon", 1, true) then exclusionLogs = exclusionLogs + 1 end end
expect(exclusionLogs == 1, "exclusions are logged once per type and reason")
local function hasSuccessClaim(messages)
    for _, message in ipairs(messages) do if message:find("Successfully changed instances", 1, true) then return true end end
    return false
end
expect(not hasSuccessClaim(emptyLogs) and not hasSuccessClaim(missingLogs), "empty/missing catalogs do not claim successful reduction")
local failedLogs, failedEvents = {}, {}
for _, name in ipairs({"OnGameStart", "OnPlayerUpdate", "OnPlayerDeath"}) do
    failedEvents[name] = {Add = function(callback) failedEvents[name].callback = callback end}
end
local onlyFailedInventory = list({failing})
failing.container = onlyFailedInventory
local failedPlayer = player(onlyFailedInventory)
local failedEnv
failedEnv = setmetatable({WeightReducer = {}, WeightReducerCatalog_Generated = catalogEnv.WeightReducerCatalog_Generated,
    require = function(path) if path == "modelus-core/Diagnostics" then return loadDiagnostics(failedEnv) end end, Events = failedEvents, getPlayer = function() return failedPlayer end,
    print = function(message) failedLogs[#failedLogs + 1] = message end}, {__index = environment})
local failedChunk = assert(loadfile("mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua"))
setfenv(failedChunk, failedEnv); failedChunk(); failedEvents.OnGameStart.callback()
expect(not hasSuccessClaim(failedLogs), "all-failed setter scan does not claim successful reduction")
local sinkTest = makeItem("Base.Log", 5, 5)
local originalPrint = environment.print
expect(reducer.applyItem(sinkTest) and sinkTest.actual == 0.05 and reducer._tracked[sinkTest] ~= nil,
    "sink-failure fixture starts with an applied, tracked item")
local diagnosticAttempts = 0
environment.print = function()
    diagnosticAttempts = diagnosticAttempts + 1
    error("diagnostic sink unavailable")
end
sinkTest.failSetter = true
local restoreCallOk, restoreResult = pcall(reducer.restoreItem, sinkTest)
expect(restoreCallOk and restoreResult == false and reducer._tracked[sinkTest] ~= nil
    and diagnosticAttempts == 1,
    "real restore diagnostic invokes throwing sink once, is contained, and retains snapshot")
sinkTest.failSetter = false
expect(reducer.restoreItem(sinkTest) and sinkTest.actual == 5 and sinkTest.weight == 5
    and reducer._tracked[sinkTest] == nil and diagnosticAttempts == 1,
    "restoration succeeds after sink failure without another diagnostic")
environment.print = originalPrint
local function makeCan(fullType, tare, litres, custom)
    local can = makeItem(fullType, tare, tare, {custom=custom == true})
    can.fluidAmount, can.fluidWrites = litres, 0
    can.fluid = {getAmount = function() return can.fluidAmount end,
        setAmount = function(_, value) can.fluidWrites = can.fluidWrites + 1; can.fluidAmount = value end}
    function can:getUnequippedWeight() return self.actual + self.fluidAmount end
    return can
end
for _, spec in ipairs({{"Base.PetrolCan", 1.6, 10}, {"Base.JerryCan", 4, 20}}) do
    for _, litres in ipairs({0, spec[3] / 2, spec[3]}) do
        local can = makeCan(spec[1], spec[2], litres)
        local inv = list({can}); can.container = inv
        expect(reducer.applyItem(can) and math.abs(can.actual - spec[2] * 0.01) < 0.000001,
            spec[1] .. " empty/half/full can tare reduced")
        expect(math.abs(can:getUnequippedWeight() - can.actual - litres) < 0.000001
            and can.fluidAmount == litres and can.fluidWrites == 0 and can.modDataCalls == 0
            and can.customWrites == 0,
            spec[1] .. " preserves fluid volume and does not write fluid/modData/custom state")
        local actualCalls = can.actualSetterCalls
        expect(reducer.applyItem(can) and can.actualSetterCalls == actualCalls,
            spec[1] .. " repeated poll is idempotent")
        can.fluidAmount = litres == 0 and spec[3] or 0
        expect(reducer.applyItem(can) and can.actual == spec[2] * 0.01,
            spec[1] .. " filling or emptying does not alter tare")
        expect(reducer.restoreItem(can) and can.actual == spec[2]
            and math.abs(can:getUnequippedWeight() - spec[2] - can.fluidAmount) < 0.000001,
            spec[1] .. " restores vanilla tare with current fluid volume")
    end
end
local foreignCan = makeCan("Base.PetrolCan", 1.6, 5, true)
expect(not reducer.applyItem(foreignCan) and foreignCan.actual == 1.6 and foreignCan.custom
    and foreignCan.actualSetterCalls == 0 and foreignCan.weightSetterCalls == 0
    and foreignCan.fluidWrites == 0 and foreignCan.customWrites == 0 and foreignCan.modDataCalls == 0,
    "preexisting custom-weight can is rejected without writes")

local function makeTank(uses, options)
    options = options or {}
    local tank = makeItem("Base.PropaneTank", 5 + 5 * uses, 10, {classes={DrainableComboItem=true}})
    tank.uses, tank.weightEmpty = uses, 5
    tank.scriptItem = {actualWrites=0, paramWrites=0, getActualWeight=function() return 10 end,
        setActualWeight=function(self) self.actualWrites = self.actualWrites + 1 end,
        DoParam=function(self) self.paramWrites = self.paramWrites + 1 end}
    tank.ammoWrites, tank.usesWrites = 0, 0
    function tank:setAmmoType() self.ammoWrites = self.ammoWrites + 1 end
    function tank:setCurrentUses() self.usesWrites = self.usesWrites + 1 end
    tank.writeOrder, tank.failFlagWrites, tank.failActualWrites = {}, options.failFlagWrites or 0, options.failActualWrites or 0
    function tank:getWeightEmpty() return self.weightEmpty end
    function tank:getCurrentUsesFloat() return self.uses end
    function tank:getReplaceOnDeplete() return nil end
    function tank:getScriptItem() return self.scriptItem end
    function tank:setActualWeight(value)
        self.actualSetterCalls = self.actualSetterCalls + 1
        self.writeOrder[#self.writeOrder + 1] = "actual:" .. tostring(value)
        if self.failActualWrites > 0 then self.failActualWrites = self.failActualWrites - 1; self.actual = value + 1; return end
        self.actual = value
    end
    function tank:setCustomWeight(value)
        self.customWrites = self.customWrites + 1
        self.writeOrder[#self.writeOrder + 1] = "custom:" .. tostring(value)
        if self.failFlagWrites > 0 then self.failFlagWrites = self.failFlagWrites - 1; return end
        self.custom = value
    end
    function tank:engineSetUses(value)
        self.uses, self.actual, self.custom = value, 5 + 5 * value, true
    end
    function tank:saveOverride() return self.custom and self.actual or nil end
    return tank
end
for _, uses in ipairs({0, 0.5, 1}) do
    local tank = makeTank(uses)
    local inv = list({tank}); tank.container = inv
    expect(reducer.applyItem(tank) and math.abs(tank.actual - (5 + 5 * uses) * 0.01) < 0.000001
        and tank.custom == false and tank.weight == 10,
        "propane empty/half/full dynamic actual reduced without raw weight write")
    expect(tank:saveOverride() == nil and tank.modDataCalls == 0 and tank.scriptItem.actualWrites == 0
        and tank.scriptItem.paramWrites == 0 and tank.ammoWrites == 0 and tank.usesWrites == 0,
        "reduced propane has no custom save, modData, script, ammo or uses writes")
    local initialActualWrites = tank.actualSetterCalls
    expect(reducer.applyItem(tank) and tank.actualSetterCalls == initialActualWrites,
        "propane same-state poll does not invoke setters")
    local fraction = uses == 0.5 and 0 or 0.5
    tank:engineSetUses(fraction)
    expect(reducer.applyItem(tank) and math.abs(tank.actual - (5 + 5 * fraction) * 0.01) < 0.000001
        and tank.custom == false, "propane use changes refresh against current native weight")
    expect(tank.writeOrder[#tank.writeOrder - 1] == "custom:false"
        and tank.writeOrder[#tank.writeOrder] == "actual:" .. tostring((5 + 5 * fraction) * 0.01),
        "propane reduction clears custom flag before writing reduced actual")
    tank.writeOrder = {}
    expect(reducer.restoreItem(tank) and math.abs(tank.actual - (5 + 5 * fraction)) < 0.000001
        and tank.custom == true, "propane departure restores current native weight and flag")
    expect(tank.writeOrder[1] == "actual:" .. tostring(5 + 5 * fraction)
        and tank.writeOrder[2] == "custom:true",
        "propane restore writes current vanilla actual before restoring native custom flag")
end
local reloadedTank = makeTank(0.5)
expect(reducer.applyItem(reloadedTank), "propane applies before modeled save/reload")
local persistedOverride = reloadedTank:saveOverride()
local loadedTank = makeTank(reloadedTank.uses)
if persistedOverride then loadedTank.actual, loadedTank.custom = persistedOverride, true end
local loadedInv = list({loadedTank}); loadedTank.container = loadedInv
expect(persistedOverride == nil and loadedTank.actual == 7.5 and reducer.applyItem(loadedTank)
    and loadedTank.actual == 0.075,
    "modeled reload restores native dynamic weight and reapplies without compounding")
local failingTank = makeTank(0.5, {failActualWrites=1})
expect(not reducer.applyItem(failingTank) and failingTank.actual == 7.5 and failingTank.custom == false
    and reducer._tracked[failingTank] ~= nil,
    "failed reduction rolls back actual weight and retains retry state")
expect(reducer.restoreItem(failingTank) and failingTank.actual == 7.5 and failingTank.custom == false,
    "restore retry accepts vanilla actual after flag clear")
local flagFailureTank = makeTank(0.5)
flagFailureTank:engineSetUses(0.5)
flagFailureTank.failFlagWrites = 1
expect(not reducer.applyItem(flagFailureTank) and flagFailureTank.actual == 7.5
    and flagFailureTank.custom == true and reducer._tracked[flagFailureTank] ~= nil,
    "failed native flag verification rolls back without leaving a reduced override")
expect(reducer.restoreItem(flagFailureTank) and flagFailureTank.actual == 7.5
    and flagFailureTank.custom == true and reducer._tracked[flagFailureTank] == nil,
    "flag failure snapshot can be safely cleared and retried")
local tankWithBadRead = makeTank(0.5)
tankWithBadRead.scriptItem.getActualWeight = function() error("unreadable script definition") end
expect(not reducer.applyItem(tankWithBadRead) and tankWithBadRead.actual == 7.5
    and tankWithBadRead.customWrites == 0 and tankWithBadRead.actualSetterCalls == 0,
    "unreadable native definition fails closed without writes")
local foreignTank = makeTank(0.5)
foreignTank.actual, foreignTank.custom = 6.25, true
expect(not reducer.applyItem(foreignTank) and foreignTank.actual == 6.25 and foreignTank.custom
    and foreignTank.actualSetterCalls == 0 and foreignTank.customWrites == 0,
    "unsupported custom propane state remains untouched")
local unrelatedFluid = makeItem("Base.Log", 3, 3)
unrelatedFluid.fluid = {getAmount=function() return 1 end}
expect(not reducer.applyItem(unrelatedFluid) and unrelatedFluid.actual == 3
    and unrelatedFluid.actualSetterCalls == 0,
    "unrelated nonempty fluid exclusion remains unchanged")
local fuelRoot = list({})
local carriedTank = makeTank(0.5)
put(fuelRoot, carriedTank)
local fuelPlayer = player(fuelRoot)
reducer.reconcile(fuelPlayer)
expect(math.abs(carriedTank.actual - 0.075) < 0.000001,
    "preloaded carried propane tank reduces during reconciliation")
local outsideFuel = list({})
fuelRoot.values = {}
carriedTank.outer, carriedTank.hasOuter = outsideFuel, true
reducer.reconcile(fuelPlayer)
expect(carriedTank.actual == 7.5 and carriedTank.custom == false
    and reducer._tracked[carriedTank] == nil,
    "fuel moved from carried root to external storage restores current native weight")
local deathRoot = list({})
local deathTank = makeTank(1)
put(deathRoot, deathTank)
reducer.reconcile(player(deathRoot))
reducer.restoreAll()
expect(deathTank.actual == 10 and deathTank.custom == false and reducer._tracked[deathTank] == nil,
    "death cleanup restores full propane tank native actual")
local groundRoot = list({})
local groundCan = makeCan("Base.JerryCan", 4, 10)
put(groundRoot, groundCan)
local groundPlayer = player(groundRoot)
reducer.reconcile(groundPlayer)
expect(groundCan.actual == 0.04, "carried jerrycan is reduced before dropping")
groundRoot.values = {}
groundCan.container, groundCan.outer, groundCan.hasOuter = nil, nil, true
reducer.reconcile(groundPlayer)
expect(groundCan.actual == 4 and reducer._tracked[groundCan] == nil,
    "root-to-ground jerrycan departure restores the tare")
local retryFlagTank = makeTank(0.5)
retryFlagTank:engineSetUses(0.5)
local retryRoot = list({retryFlagTank}); retryFlagTank.container = retryRoot
expect(reducer.applyItem(retryFlagTank) and retryFlagTank.custom == false,
    "custom native tank becomes reduced before flag-restore retry case")
retryFlagTank:engineSetUses(0.5)
expect(reducer.applyItem(retryFlagTank) and retryFlagTank.custom == false,
    "native use recomputation is reduced again before departure")
retryFlagTank.failFlagWrites = 1
expect(not reducer.restoreItem(retryFlagTank) and retryFlagTank.actual == 7.5
    and retryFlagTank.custom == false and reducer._tracked[retryFlagTank] ~= nil,
    "native custom-flag restore failure leaves tracked vanilla-actual partial state")
expect(reducer.restoreItem(retryFlagTank) and retryFlagTank.actual == 7.5
    and retryFlagTank.custom == true and reducer._tracked[retryFlagTank] == nil,
    "retry restores the native custom flag after verified vanilla actual")
return assertions
