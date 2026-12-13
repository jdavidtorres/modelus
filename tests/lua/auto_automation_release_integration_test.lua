local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function list(values)
    return {
        size = function() return #values end,
        get = function(_, index) return values[index + 1] end,
        isEmpty = function() return #values == 0 end,
        contains = function(_, value)
            for _, entry in ipairs(values) do if entry == value then return true end end
            return false
        end,
    }
end
local function event()
    local callbacks = {}
    return { callbacks = callbacks, Add = function(fn) callbacks[#callbacks + 1] = fn end }
end
local events = {
    OnFillInventoryObjectContextMenu = event(), OnFillInventoryContextMenuNoItems = event(),
    OnPlayerUpdate = event(), OnGameStart = event(), OnPlayerDeath = event(),
}
local function dispatch(e, ...)
    for _, callback in ipairs(e.callbacks) do callback(...) end
end
local player, square
local function container()
    local value = { items = {} }
    function value:getItems() return list(self.items) end
    function value:contains(item) return list(self.items):contains(item) end
    function value:isInCharacterInventory() return self.owned == true end
    function value:getOutermostContainer() return self.owned and player:getInventory() or self end
    function value:isLockedToCharacter() return false end
    function value:isRemoveItemAllowed() return true end
    function value:isItemAllowed() return true end
    function value:hasRoomFor() return true end
    function value:getFreeCapacity() return 20 end
    function value:getContainingItem() return self.parentItem end
    function value:getParent() return self.parent end
    function value:getVehiclePart() return nil end
    function value:getType() return "crate" end
    return value
end
local root = container()
root.owned = true
local function item(fullType, category, bag)
    local value = { fullType = fullType, category = category, bag = bag, data = {} }
    function value:getFullType() return self.fullType end
    function value:getContainer() return self.container end
    function value:getDisplayCategory() return self.category end
    function value:getCategory() return self.category end
    function value:getInventory() return self.inventory end
    function value:getID() return 1 end
    function value:isInPlayerInventory() return self.container and self.container.owned == true end
    function value:isEquipped() return self.equipped == true end
    function value:isUnwanted() return false end
    function value:isBroken() return false end
    function value:isRotten() return false end
    function value:getAttachedSlot() return -1 end
    function value:isFavorite() return false end
    function value:isHumanCorpse() return false end
    function value:getIsCraftingConsumed() return false end
    function value:getWeight() return 0.05 end
    function value:getActualWeight() return 0.05 end
    function value:getUnequippedWeight() return 0.05 end
    function value:getCount() return 1 end
    function value:hasModData() return next(self.data) ~= nil end
    function value:getModData() return self.data end
    return value
end
local function put(c, value)
    c.items[#c.items + 1] = value
    value.container = c
end
local moves = {}
local function move(value, source, destination)
    assert(value.container == source and source:contains(value), "exact source membership")
    for index, entry in ipairs(source.items) do
        if entry == value then table.remove(source.items, index); break end
    end
    put(destination, value)
    moves[#moves + 1] = { item = value, source = source, destination = destination }
end
local bag = item("Base.Bag_Satchel", "Container", true)
bag.equipped, bag.inventory = true, container()
bag.inventory.parentItem, bag.inventory.owned = bag, true
put(root, bag)
local existing = item("Base.Apple", "Food")
put(bag.inventory, existing)
local engine = {}
player = { data = { modelusAutoLootAllowlist = "Base.Apple|Base.Nails" } }
function player:getInventory() return root end
function player:getModData() return self.data end
function player:getPlayerNum() return 0 end
function player:getX() return 0 end
function player:getY() return 0 end
function player:getZ() return 0 end
function player:getCurrentSquare() return square end
function player:isDead() return false end
function player:isAsleep() return false end
function player:isGhostMode() return false end
function player:isPlayerMoving() return false end
function player:isDraggingCorpse() return false end
function player:pressedMovement() return false end
function player:getVariableBoolean(name) return name == "SitOnFurnitureStarted" end
function player:getCurrentActionContextStateName() return "sitonfurniture" end
function player:isSitOnGround() return false end
function player:isSittingOnFurniture() return true end
function player:isAttacking() return false end
function player:isStrafing() return false end
function player:getVehicle() return nil end
function player:isEquipped(value) return value.equipped == true end
function player:getCharacterActions() return list(engine) end
local function furniture()
    local owner = { data = {}, class = "Furniture" }
    local c = container()
    c.parent = owner
    function owner:getSquare() return square end
    function owner:getObjectIndex() return 0 end
    function owner:getContainerCount() return 1 end
    function owner:getContainerIndex(value) return value == c and 0 or -1 end
    function owner:getContainerByIndex(index) return index == 0 and c or nil end
    function owner:hasModData() return next(self.data) ~= nil end
    function owner:getModData() return self.data end
    return owner, c
end
local disabledOwner, disabled = furniture()
local enabledOwner, enabled = furniture()
local disabledDirect, disabledNested = item("Base.Apple", "Food"), item("Base.Apple", "Food")
local disabledRemaining = item("Base.Apple", "Food")
local nestedBag = item("Base.Bag", "Container", true)
nestedBag.inventory = container()
nestedBag.inventory.parentItem = nestedBag
put(disabled, disabledDirect)
put(disabled, disabledRemaining)
put(disabled, nestedBag)
put(nestedBag.inventory, disabledNested)
local acquired = item("Base.Nails", "Food")
local acquiredSecond = item("Base.Nails", "Food")
put(enabled, acquired)
put(enabled, acquiredSecond)
square = {}
local cell = {}
function cell:getGridSquare(x, y, z) if x == 0 and y == 0 and z == 0 then return square end end
function square:getCell() return cell end
function square:getObjects() return list({ disabledOwner, enabledOwner }) end
function square:getStaticMovingObjects() return list({}) end
function square:getWorldObjects() return list({}) end
function square:getVehicleContainer() return nil end
local floor = container()
function floor:clear() self.items = {} end
function floor:removeItemsFromProcessItems() end
function floor:AddItem(value) put(self, value) end
local queue = { queue = {}, character = player }
local queueApi = { queues = { [player] = queue }, history = {} }
local function begin(action)
    local wrapper = { getTable = function() return action end, setTime = function() end }
    action.action = wrapper
    engine[#engine + 1] = wrapper
    queue.current = action
    action:start()
end
function queueApi.add(action)
    queueApi.history[#queueApi.history + 1] = action
    queue.queue[#queue.queue + 1] = action
    if #queue.queue == 1 then begin(action) end
    return queue
end
function queueApi.addAfter(_, action) return queueApi.add(action) end
function queueApi.resetQueue() error("unexpected queue reset") end
function queueApi.clearQueue() error("unexpected queue clear") end
function queueApi.isPlayerDoingAction() return #queue.queue > 0 end
local function finish()
    local action = assert(queue.current)
    local wrapper = action.action
    action:perform()
    for index, entry in ipairs(queue.queue) do
        if entry == action then table.remove(queue.queue, index); break end
    end
    for index, entry in ipairs(engine) do
        if entry == wrapper then table.remove(engine, index); break end
    end
    queue.current = nil
    if queue.queue[1] then begin(queue.queue[1]) end
end
local native = {}
function native:derive(name)
    local derived = { Type = name }
    derived.__index = derived
    return setmetatable(derived, { __index = self })
end
function native:new(character, value, source, destination)
    return setmetatable({ character = character, item = value, srcContainer = source,
        destContainer = destination, maxTime = 10,
        queueList = { { items = { value }, type = value:getFullType(), time = 10 } } }, self)
end
function native:isValid() return self.srcContainer:contains(self.item) end
function native:start() end
function native:update() end
function native:perform()
    local group = table.remove(self.queueList, 1)
    if group then
        for _, value in ipairs(group.items) do
            self.item = value
            if not self:isValid() then break end
            self:transferItem(value)
        end
    end
end
function native:transferItem(value) move(value, self.srcContainer, self.destContainer) end
function native:forceStop() error("unexpected force stop") end
function native:canMergeAction(other)
    return self.Type == other.Type and self.srcContainer == other.srcContainer
        and self.destContainer == other.destContainer and self.allowMissingItems == other.allowMissingItems
        and not self.onCompleteFunc and not other.onCompleteFunc
end
local nativeMenu = { getContainers = function() return {} end }
for _, name in ipairs({ "onEjectMagazine", "onInsertMagazine", "onRackGun",
        "onLoadBulletsIntoFirearm", "onUnloadBulletsFromFirearm", "onLoadBulletsInMagazine",
        "onUnloadBulletsFromMagazine", "onDrinkFluid", "onDrinkForThirst", "eatItem",
        "onRemoveUpgradeWeapon", "onUpgradeWeapon" }) do nativeMenu[name] = function() end end
local function menu()
    local value = { options = {} }
    function value:addOption(label, target, callback, arg)
        local option = { label = label, target = target, callback = callback, arg = arg }
        self.options[#self.options + 1] = option
        return option
    end
    function value:setOptionChecked(option, checked) option.checked = checked end
    function value:addSubMenu(option, submenu) option.submenu = submenu end
    return value
end
local displayed, selected
local constructor = { new = function() end }
local env = setmetatable({
    Events = events, ISTimedActionQueue = queueApi, ISInventoryTransferAction = native,
    ISInventoryPaneContextMenu = nativeMenu,
    ISInventoryPane = { getActualItems = function(items) return items end },
    ISContextMenu = { getNew = function() return menu() end },
    ISEquipWeaponAction = constructor, ISUnequipAction = constructor, ISWearClothing = constructor,
    ISDropWorldItemAction = constructor, ISInventoryTransferUtil = { newInventoryTransferAction = function() end },
    ISInventoryPage = { GetFloorContainer = function() return floor end, checkExplored = function() end },
    isClient = function() return false end, isServer = function() return false end,
    round = function(value, places) local n = 10 ^ places; return math.floor(value * n + 0.5) / n end,
    getSpecificPlayer = function(num) if num == 0 then return player end end,
    getPlayerLoot = function() return { controlsUI = { getDisplayedContainer = function() return displayed end } } end,
    getPlayerInventory = function() return { isVisible = function() return true end,
        inventoryPane = { selected = selected and { selected } or nil } } end,
    getText = function(key) return key end, getTextOrNull = function(key) return key end,
    getScriptManager = function() return { getAllItems = function()
        return list({ { getDisplayCategory = function() return "Food" end } })
    end } end,
    instanceof = function(value, class)
        if class == "IsoObject" then return value and value.class == "Furniture" or false end
        if class == "InventoryItem" then return value and value.fullType ~= nil or false end
        if class == "InventoryContainer" then return value and value.bag == true or false end
        if class == "Food" then return value and value.category == "Food" or false end
        return false
    end,
    print = function() end,
}, { __index = _G })
local loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
local cache = {}
local function loadModule(name)
    if cache[name] ~= nil then return cache[name] end
    local prefix = "mods/modelus/common/media/lua/"
    local path
    if name == "auto-loot/AutoLootPolicy" or name == "auto-tidy/AutoTidyPolicy" then
        path = prefix .. "shared/" .. name .. ".lua"
    elseif name:match("^auto%-loot/") or name:match("^auto%-tidy/") then
        path = prefix .. "client/" .. name .. ".lua"
    else
        return true
    end
    local chunk = assert(loadfile(path))
    setfenv(chunk, env)
    local result = chunk()
    cache[name] = result == nil and true or result
    return cache[name]
end
loader.install(env, loadModule)
local originalAdd = queueApi.add
loadModule("auto-loot/AutoLoot")
local lootUpdate = assert(events.OnPlayerUpdate.callbacks[1])
loadModule("auto-tidy/AutoTidy")
local tidyUpdate = assert(events.OnPlayerUpdate.callbacks[2])
expect(env.ModelusAutoTidy.installed and env.ModelusAutoTidyRuntime.installed, "real Auto Tidy installed")
expect(queueApi.add ~= originalAdd and env.ModelusAutoTidyRuntime.queueOriginals.add == originalAdd,
    "real queue hook installed around native add")
expect(#events.OnFillInventoryObjectContextMenu.callbacks == 2, "both context listeners registered")
local function option(context, label)
    for _, entry in ipairs(context.options) do if entry.label == label then return entry end end
end
displayed, selected = disabled, bag
local bagMenu = menu()
dispatch(events.OnFillInventoryObjectContextMenu, 0, bagMenu, { bag })
local categories = option(bagMenu, "ContextMenu_ModelusAutoTidyCategories")
expect(categories and categories.submenu and not option(bagMenu, "ContextMenu_ModelusAutoLootAllowContainer"),
    "bag row has only the category control")
expect(categories.submenu.options[1]
    and categories.submenu.options[1].label == "ContextMenu_ModelusAutoTidyCategoriesAll",
    "joint automation menu exposes All as the first row in the bag categories submenu")
expect(option(bagMenu, "ContextMenu_ModelusAutoTidy") ~= nil, "legacy tidy toggle retained")
local foodOption = assert(option(categories.submenu, "IGUI_ItemCat_Food"))
foodOption.callback()
displayed, selected = disabled, nil
local lootMenu = menu()
dispatch(events.OnFillInventoryObjectContextMenu, 0, lootMenu, { disabledDirect })
local optout = option(lootMenu, "ContextMenu_ModelusAutoLootAllowContainer")
expect(optout and optout.checked and not option(lootMenu, "ContextMenu_ModelusAutoTidyCategories"),
    "environment row has only the container control")
expect(option(lootMenu, "ContextMenu_ModelusAutoTidy") ~= nil, "legacy tidy toggle remains on loot menu")
optout.callback(optout.target, optout.arg)
selected = acquired
local typeMenu = menu()
displayed = enabled
dispatch(events.OnFillInventoryObjectContextMenu, 0, typeMenu, { acquired })
expect(option(typeMenu, "ContextMenu_ModelusAutoLootStop Base.Nails") ~= nil,
    "existing type allowlist menu remains available")
selected = nil
for _ = 1, 60 do lootUpdate(player) end
expect(#queueApi.history == 1 and queue.current and queue.current.item == acquired,
    "Auto Loot skips disabled root and queues enabled item")
expect(#queue.current.queueList == 1 and #queue.current.queueList[1].items == 2
    and queue.current.queueList[1].items[1] == acquired and queue.current.queueList[1].items[2] == acquiredSecond,
    "one Loot action seeds both original nails")
expect(env.ModelusAutoTidyRuntime.transactions[player] == nil and env.ModelusAutoTidyRuntime.context == nil,
    "automatic acquisition is external to Tidy transactions")
expect(#queue.queue == 1 and #engine == 1 and engine[1]:getTable() == queue.current,
    "acquisition is present in both native-shaped queues")
for _ = 1, 30 do tidyUpdate(player) end
expect(#queueApi.history == 1 and queue.current.item == acquired,
    "routing does not enqueue while acquisition remains pending")
finish()
expect(acquired.container == root and root:contains(acquired) and acquiredSecond.container == root
    and root:contains(acquiredSecond), "both acquired nails reach root by exact identity")
local carried = item("Base.Apple", "Food")
put(root, carried)
for _ = 1, 30 do tidyUpdate(player) end
expect(#queueApi.history == 2 and queue.current and queue.current.destContainer == bag.inventory,
    "first root item routes to equipped bag")
expect(#queue.current.queueList == 1 and #queue.current.queueList[1].items == 2
    and queue.current.queueList[1].items[1] == acquired and queue.current.queueList[1].items[2] == acquiredSecond,
    "one idle Tidy action routes the same original nails")
expect(env.ModelusAutoTidyRuntime.transactions[player] == nil and env.ModelusAutoTidyRuntime.context == nil,
    "category routing is external and creates no borrow transaction")
finish()
for _ = 1, 30 do tidyUpdate(player) end
expect(#queueApi.history == 3 and queue.current and queue.current.destContainer == bag.inventory,
    "second root item routes independently")
finish()
expect(acquired.container == bag.inventory and acquiredSecond.container == bag.inventory
    and carried.container == bag.inventory, "all exact items filed")
move(disabledDirect, disabled, root)
for _ = 1, 30 do tidyUpdate(player) end
expect(#queueApi.history == 4 and queue.current.item == disabledDirect, "manual pickup remains routable")
finish()
for _ = 1, 60 do tidyUpdate(player) end
expect(#queueApi.history == 4 and disabledDirect.container == bag.inventory, "manual item filed exactly once")
expect(existing.container == bag.inventory and disabledNested.container == nestedBag.inventory
    and nestedBag.container == disabled and disabledRemaining.container == disabled,
    "preexisting bag and remaining disabled-root contents remain unchanged")
local counts = {}
for _, entry in ipairs(moves) do
    if entry.destination == bag.inventory then counts[entry.item] = (counts[entry.item] or 0) + 1 end
end
expect(counts[acquired] == 1 and counts[acquiredSecond] == 1 and counts[carried] == 1 and counts[disabledDirect] == 1,
    "each matching root item enters the bag exactly once")
expect(#queue.queue == 0 and #engine == 0 and queue.current == nil, "both queues settle")
return assertions
