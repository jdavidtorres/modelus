local assertions = 0
local function expect(value, message) assertions = assertions + 1; assert(value, message) end
local player, displayed = {}, nil
function player:getVehicle() return self.vehicle end
local env = setmetatable({
    isClient = function() return false end, isServer = function() return false end,
    getSpecificPlayer = function() return player end,
    getPlayerLoot = function() return { controlsUI = { getDisplayedContainer = function() return displayed end } } end,
    instanceof = function(value, class)
        return value and (value.class == class or class == "IsoObject" and value.class == "Furniture") or false
    end,
}, { __index = function(_, key)
    if key == "next" or key == "xpcall" then return nil end
    return _G[key]
end })
expect(env.next == nil and env.xpcall == nil, "Kahlua sandbox excludes unsupported globals")
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/LootContainers.lua"))
setfenv(chunk, env)
local containers = chunk()
local namespace = "Modelus.AutoLoot.DisabledV1"
local function furniture()
    local owner = { class = "Furniture", data = { unrelated = "kept" }, slots = {}, square = {} }
    function owner:getSquare() return self.square end
    function owner:getObjectIndex() return self.index or 0 end
    function owner:getContainerCount() return #self.slots end
    function owner:getContainerIndex(container)
        for i, entry in ipairs(self.slots) do if entry == container then return i - 1 end end
        return -1
    end
    function owner:getContainerByIndex(index) return self.slots[index + 1] end
    function owner:getModData() if self.unreadable then error("unreadable") end return self.data end
    function owner:hasModData() return true end
    local function add()
        local c = { parent = owner }
        function c:getParent() return self.parent end
        function c:getVehiclePart() return nil end
        function c:getContainingItem() return self.containing end
        function c:getType() return self.kind or "crate" end
        function c:isLockedToCharacter() return self.locked == true end
        owner.slots[#owner.slots + 1] = c
        return c
    end
    return owner, add
end
local function vehicle(id)
    local car = { square = {}, parts = {} }
    function car:getSquare() return self.square end
    function car:getPartCount() return #self.parts end
    function car:getPartByIndex(index) return self.parts[index + 1] end
    local part = { data = {}, id = id }
    local c = {}
    car.parts[1] = part
    function c:getParent() return car end
    function c:getVehiclePart() return part end
    function c:getContainingItem() return nil end
    function c:getType() return "cargo" end
    function c:isLockedToCharacter() return false end
    function part:getId() return self.id end
    function part:getVehicle() return car end
    function part:getIndex() return self.index or 0 end
    function part:getItemContainer() return self.container or c end
    function part:getModData() return self.data end
    function part:hasModData() return true end
    return car, part, c
end
local owner, add = furniture()
local first, second = add(), add()
local other, otherAdd = furniture()
local third = otherAdd()
local disabled, editable = containers.readDisabled(first, namespace)
expect(not disabled and editable, "default root is allowed and editable")
local getData = owner.getModData
local reads = 0
owner.hasModData = function() return false end
owner.getModData = function() reads = reads + 1; return {} end
disabled, editable = containers.readDisabled(first, namespace)
expect(not disabled and editable and reads == 0, "absent mod data is read without allocation")
owner.getModData, owner.hasModData = getData, function() return true end
expect(not containers.writeDisabled(first, namespace, "true"), "non-boolean writes rejected")
expect(containers.writeDisabled(first, namespace, true), "disable first slot")
expect(containers.readDisabled(first, namespace), "first slot disabled")
expect(not containers.readDisabled(second, namespace) and not containers.readDisabled(third, namespace),
    "same type slots and owners are isolated")
expect(owner.data.unrelated == "kept", "unrelated data survives")
local copy, copyAdd = furniture()
local restored = copyAdd()
for k, v in pairs(owner.data) do copy.data[k] = v end
expect(containers.readDisabled(restored, namespace), "copied native owner data restores flag")
local fresh, freshAdd = furniture()
expect(not containers.readDisabled(freshAdd(), namespace), "recreated owner does not inherit setting")
expect(containers.writeDisabled(first, namespace, false) and not containers.readDisabled(first, namespace),
    "reenabling removes marker")
owner.data[namespace .. ":object:0:crate"] = "true"
expect(not containers.readDisabled(first, namespace), "only literal true disables")
owner.unreadable = true
disabled, editable = containers.readDisabled(first, namespace)
expect(disabled and not editable and not containers.writeDisabled(first, namespace, true), "unreadable fails closed")
owner.unreadable = false
owner.index = -1
expect(not select(2, containers.readDisabled(first, namespace)), "detached owner rejected")
owner.index = 0
local originalIndex = owner.getContainerIndex
owner.getContainerIndex = function() return 2 end
expect(not select(2, containers.readDisabled(first, namespace)), "out of range furniture slot rejected")
owner.getContainerIndex = function() return 1 end
expect(not select(2, containers.readDisabled(first, namespace)), "mismatched furniture backlink rejected")
owner.getContainerIndex = function() return 0.5 end
expect(not select(2, containers.readDisabled(first, namespace)), "fractional slot rejected")
owner.getContainerIndex = originalIndex
first.containing = {}
expect(not select(2, containers.readDisabled(first, namespace)), "nested container rejected")
first.containing = nil
local previousParent = first.parent
for _, kind in ipairs({ "BaseVehicle", "IsoDeadBody", "IsoWorldInventoryObject", "IsoGameCharacter" }) do
    first.parent = { class = kind }
    expect(not select(2, containers.readDisabled(first, namespace)), "unsupported owner rejected: " .. kind)
end
first.parent = previousParent
local car, part, cargo = vehicle("TruckBed")
local _, _, cargo2 = vehicle("TruckBed")
expect(containers.writeDisabled(cargo, namespace, true) and not containers.readDisabled(cargo2, namespace),
    "identical vehicle parts are isolated")
part.index = 1
expect(not select(2, containers.readDisabled(cargo, namespace)), "invalid part index rejected")
part.index = 0
part.container = {}
expect(not select(2, containers.readDisabled(cargo, namespace)), "mismatched part backlink rejected")
part.container = nil
car.square = nil
expect(not containers.writeDisabled(cargo, namespace, true), "detached vehicle rejected without write")
car.square = {}
    local openCar, _, open = vehicle("TruckBedOpen")
expect(select(2, containers.readDisabled(open, namespace)), "open bed accepted")
for _, id in ipairs({ "GloveBox", "TrailerTrunk" }) do
    local _, _, excluded = vehicle(id)
    expect(not select(2, containers.readDisabled(excluded, namespace)), "non-cargo part rejected")
end
displayed = first
expect(containers.getDisplayedRoot(0) == first and not containers.getDisplayedRoot(1), "exact local displayed root")
env.isClient = function() return true end
expect(not containers.getDisplayedRoot(0), "multiplayer client rejected")
env.isClient = function() return false end
env.isServer = function() return true end
expect(not containers.getDisplayedRoot(0), "server rejected")
env.isServer = function() return false end
local playerLoot = env.getPlayerLoot
env.getPlayerLoot = function() return {} end
expect(not containers.getDisplayedRoot(0), "missing controls rejected")
env.getPlayerLoot = function() error("unavailable UI") end
expect(not containers.getDisplayedRoot(0), "throwing controls rejected")
env.getPlayerLoot = playerLoot
local item = { class = "InventoryItem", getContainer = function() return first end }
local wrong = { class = "InventoryItem", getContainer = function() return second end }
expect(containers.itemsMatchRoot(first, { item, { items = { item, item } } }), "native duplicates and groups accepted")
expect(not containers.itemsMatchRoot(first, { item, wrong }) and not containers.itemsMatchRoot(first, { { items = {} } }),
    "mixed and empty selections rejected")
expect(not containers.itemsMatchRoot(first, {}) and not containers.itemsMatchRoot(first, { {} })
    and not containers.itemsMatchRoot(first, { { items = { item, wrong } } }), "empty and mixed groups rejected")
first.kind = "floor"
expect(not containers.getDisplayedRoot(0), "floor rejected")
first.kind = nil
first.locked = true
expect(not containers.getDisplayedRoot(0), "locked view rejected")
first.locked = false

local eventCallbacks, updateCallbacks = {}, {}
local events = {
    OnFillInventoryObjectContextMenu = { Add = function(fn) eventCallbacks[#eventCallbacks + 1] = fn end },
    OnPlayerUpdate = { Add = function(fn) updateCallbacks[#updateCallbacks + 1] = fn end },
}
local oldListener = function() end
local emptyCallbacks = { oldListener }
local registrations, queued = 0, 0
local featureEnv = setmetatable({
    Events = events, isClient = env.isClient, isServer = env.isServer,
    getSpecificPlayer = env.getSpecificPlayer, getPlayerLoot = env.getPlayerLoot,
    instanceof = env.instanceof, getText = function(key) return key end,
    ModelusAutoLootPolicy = {}, ModelusAutoLootSources = {}, ModelusAutoLootDiagnostics = {},
    LuaEventManager = { AddEvent = function(name)
        registrations = registrations + 1
        events[name] = { Add = function(fn) emptyCallbacks[#emptyCallbacks + 1] = fn end }
    end },
    ISInventoryTransferAction = { derive = function() return {} end },
    ISTimedActionQueue = { add = function() queued = queued + 1 end },
    require = function(name)
        if name == "modelus-core/LootContainers" then return containers end
        if name == "modelus-core/Diagnostics" then return { writeLine = function() end } end
        if name == "modelus-core/ItemSelection" then return { getSelectedItem = function() return nil end } end
        if name == "modelus-core/Lists" then return {} end
    end,
}, { __index = _G })
local function loadFeature()
    local feature = assert(loadfile("mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua"))
    setfenv(feature, featureEnv)
    feature()
end
loadFeature()
expect(registrations == 1 and #emptyCallbacks == 2 and emptyCallbacks[1] == oldListener,
    "empty event creation preserves existing listeners")
local function menu()
    local context = { options = { { label = "native" } } }
    function context:addOption(label, target, callback, arg)
        local option = { label = label, target = target, callback = callback, arg = arg }
        self.options[#self.options + 1] = option
        return option
    end
    function context:setOptionChecked(option, checked) option.checked = checked end
    return context
end
displayed = first
owner.data[namespace .. ":object:0:crate"] = nil
local context = menu()
emptyCallbacks[2](0, context, true)
expect(#context.options == 2 and context.options[2].checked and context.options[1].label == "native",
    "empty event adds checked option without replacing native options")
local option = context.options[2]
expect(#updateCallbacks == 1, "registration does not add update handlers")
option.callback(option.target, option.arg)
expect(containers.readDisabled(first, namespace), "option callback disables exact root")
context = menu()
eventCallbacks[1](0, context, { item, { items = { item } } })
expect(#context.options == 2 and not context.options[2].checked, "occupied handler reflects saved state")
option = context.options[2]
displayed = second
option.callback(option.target, option.arg)
expect(containers.readDisabled(first, namespace) and not containers.readDisabled(second, namespace),
    "stale callback does not mutate either root")
context = menu()
eventCallbacks[1](0, context, { item, wrong })
expect(#context.options == 1, "mixed occupied selection has no option")
context = menu()
emptyCallbacks[2](0, context, false)
expect(#context.options == 1, "personal empty menu has no option")
owner.unreadable = true
displayed = first
context = menu()
emptyCallbacks[2](0, context, true)
expect(#context.options == 1 and not containers.writeDisabled(first, namespace, false),
    "unreadable preference has no menu or write")
owner.unreadable = false
displayed = nil
context = menu()
emptyCallbacks[2](0, context, true)
expect(#context.options == 1, "aggregate or absent displayed root has no option")
displayed = cargo
local cargoItem = { class = "InventoryItem", getContainer = function() return cargo end }
for _, seated in ipairs({ false, true }) do
    player.vehicle = seated and car or nil
    context = menu()
    emptyCallbacks[2](0, context, true)
    expect(#context.options == 2 and not context.options[2].checked, "cargo empty path on foot and seated")
    context = menu()
    eventCallbacks[1](0, context, { cargoItem })
    expect(#context.options == 2, "occupied cargo on foot and seated")
end
player.vehicle = nil
displayed = open
context = menu()
emptyCallbacks[2](0, context, true)
expect(#context.options == 2 and context.options[2].checked, "open bed is configurable")
loadFeature()
expect(registrations == 1 and #emptyCallbacks == 2, "reloading does not duplicate empty listener")
local replacementCallbacks = {}
events.OnFillInventoryContextMenuNoItems = { Add = function(fn) replacementCallbacks[#replacementCallbacks + 1] = fn end }
loadFeature()
expect(#replacementCallbacks == 1 and #emptyCallbacks == 2, "replacement event table registers exactly once")
local preexisting = { oldListener }
events.OnFillInventoryContextMenuNoItems = { Add = function(fn) preexisting[#preexisting + 1] = fn end }
loadFeature()
expect(#preexisting == 2 and preexisting[1] == oldListener and registrations == 1,
    "already present event retains prior listener without AddEvent")
loadFeature()
expect(#preexisting == 2, "pre-existing event is not registered twice")
events.OnFillInventoryContextMenuNoItems = nil
featureEnv.LuaEventManager = { AddEvent = function() error("unavailable") end }
local oldEvents, oldUpdates = #eventCallbacks, #updateCallbacks
loadFeature()
expect(#eventCallbacks == oldEvents + 1 and #updateCallbacks == oldUpdates + 1,
    "throwing event creation preserves other registrations")
featureEnv.LuaEventManager = nil
loadFeature()
expect(#eventCallbacks == oldEvents + 2 and #updateCallbacks == oldUpdates + 2,
    "missing event API preserves other registrations")
featureEnv.LuaEventManager = { AddEvent = function() events.OnFillInventoryContextMenuNoItems = {} end }
loadFeature()
expect(#eventCallbacks == oldEvents + 3 and #updateCallbacks == oldUpdates + 3,
    "unusable created event preserves other registrations")
events.OnFillInventoryContextMenuNoItems = { Add = function() error("registration failed") end }
loadFeature()
expect(#eventCallbacks == oldEvents + 4 and #updateCallbacks == oldUpdates + 4,
    "throwing Add does not prevent ordinary handlers")
expect(queued == 0, "menu operations never queue actions")

-- Exercise adapters in the same isolated environment as the library.
do
    local square = { objects = {} }
    function square:getObjects() return { get = function(_, index) return square.objects[index + 1] end } end
    function square:isSeen() return self.seen ~= false end
    function square:getX() return 10 end
    function square:getY() return 10 end
    function square:getZ() return 0 end
    function square:canReachTo() return self.reachable ~= false end
    function player:isDead() return false end
    function player:getCurrentSquare() return square end
    owner.square, other.square = square, square
    owner.index, other.index = 0, 1
    square.objects = { owner, other }
    function first:getCustomName() return self.name end
    function second:getCustomName() return self.name end
    function third:getCustomName() return self.name end
    function first:getDisplayType() return self:getType() end
    function second:getDisplayType() return self:getType() end
    function third:getDisplayType() return self:getType() end
    first.name, second.name = "Left", "Right"
    env.getTextOrNull = function() return nil end
    env.SafeHouse = { isSafehouseAllowInteract = function() return not square.denied end }
    function car:canAccessContainer() return self.access ~= false end
    function openCar:canAccessContainer() return self.access ~= false end
    local panel = {}
    local page = { player = 0, onCharacter = false, containerButtonPanel = panel, backpacks = {} }
    panel.parent = page
    page.controlsUI = { getDisplayedContainer = function() return displayed end }
    env.getPlayerLoot = function() return page end
    local function newMenu()
        local ctx = menu()
        ctx.numOptions = 2
        function ctx:setVisible(value) self.visible = value end
        local add = ctx.addOption
        function ctx:addOption(...) self.numOptions = self.numOptions + 1; return add(self, ...) end
        return ctx
    end
    local active, nativeCalls, recycleDuringNative = newMenu(), 0, false
    env.getPlayerContextMenu = function() return active end
    env.getMouseX, env.getMouseY = function() return 1 end, function() return 2 end
    env.ISContextMenu = { get = function()
        active = newMenu()
        active.options, active.numOptions = {}, 1
        return active
    end }
    local function append(_, ctx, root, current, title)
        local state, canEdit = containers.readDisabled(root, namespace)
        if not canEdit then return false end
        local option = ctx:addOption(title or "allow", root, function(target)
            if current() then containers.writeDisabled(target, namespace, not containers.readDisabled(target, namespace)) end
        end)
        ctx:setOptionChecked(option, not state)
        return true
    end
    env.ISInventoryPage = { onBackpackRightMouseDown = function(button)
        nativeCalls = nativeCalls + 1
        if recycleDuringNative then button.inventory = second end
        return "native-result"
    end }
    local button = { parent = panel, inventory = third }
    page.backpacks = { button }
    displayed = first
    expect(containers.installIconContext(namespace, append) and containers.installIconContext(namespace, append),
        "icon installs once")
    expect(env.ISInventoryPage.onBackpackRightMouseDown(button, 4, 5) == "native-result"
        and nativeCalls == 1 and #active.options == 2 and active.options[1].label == "native",
        "icon preserves native result and options once")
    active.options[2].callback(third)
    expect(containers.readDisabled(third, namespace) and containers.readDisabled(first, namespace),
        "icon writes clicked B, not displayed A")
    local stale = active.options[2]
    button.inventory = second
    stale.callback(third)
    expect(containers.readDisabled(third, namespace), "recycled icon cannot write")
    button.inventory = cargo
    car.access = false
    active = newMenu()
    env.ISInventoryPage.onBackpackRightMouseDown(button)
    expect(#active.options == 1, "inaccessible cargo has no icon option")
    car.access = true
    active = newMenu()
    env.ISInventoryPage.onBackpackRightMouseDown(button)
    expect(#active.options == 2, "accessible cargo has icon option")
    local staleCargo = active.options[2]
    local wasCargoDisabled = containers.readDisabled(cargo, namespace)
    car.access = false
    staleCargo.callback(cargo)
    expect(containers.readDisabled(cargo, namespace) == wasCargoDisabled,
        "cargo option rechecks native access at confirmation")
    car.access = true
    button.inventory = open
    active = newMenu()
    env.ISInventoryPage.onBackpackRightMouseDown(button)
    expect(#active.options == 2 and active.options[2].target == open, "accessible open cargo has icon option")
    button.inventory = third
    recycleDuringNative = true
    active = newMenu()
    env.ISInventoryPage.onBackpackRightMouseDown(button)
    expect(#active.options == 1, "recycling during native handler cannot retarget the menu")
    recycleDuringNative, button.inventory = false, third
    active = newMenu()
    active.options, active.numOptions = {}, 1
    env.ISInventoryPage.onBackpackRightMouseDown(button)
    expect(#active.options == 1 and active.visible, "empty native icon menu reopens")
    page.backpacks = {}
    active = newMenu()
    env.ISInventoryPage.onBackpackRightMouseDown(button)
    expect(#active.options == 1, "nonmember icon is rejected")
    page.backpacks = { button }
    third.locked = true
    active = newMenu()
    env.ISInventoryPage.onBackpackRightMouseDown(button)
    expect(#active.options == 1, "locked icon has no option")
    third.locked = false
    button.parent = { parent = page }
    active = newMenu()
    env.ISInventoryPage.onBackpackRightMouseDown(button)
    expect(#active.options == 1, "button outside native panel has no option")
    button.parent = panel
    local synthetic = { parent = panel, inventory = {} }
    page.backpacks = { synthetic }
    active = newMenu()
    env.ISInventoryPage.onBackpackRightMouseDown(synthetic)
    expect(#active.options == 1, "synthetic Nearby button has no storage preference")
    page.backpacks = { button }

    local manager = {}
    local worldContext, emitted, worldList, worldHook = nil, true, nil, nil
    manager.createWorldMenu = function(num, object, objects, x, y, test)
        if worldHook then worldHook(num, object, objects) end
        if emitted then containers.appendWorldOptions(num, worldContext, objects, test, namespace, append) end
        return "world-result"
    end
    env.ISContextManager = { getInstance = function() return manager end }
    expect(containers.installWorldContext() and containers.installWorldContext(), "world installs once")
    worldList, worldContext = { owner, other }, newMenu()
    expect(manager.createWorldMenu(0, other, worldList, 1, 2) == "world-result"
        and #worldContext.options == 2 and worldContext.options[2].target == third,
        "world selects exact B despite A first and displayed")
    worldContext.options[2].callback(third)
    expect(not containers.readDisabled(third, namespace), "world option shares icon preference")
    worldContext = newMenu()
    containers.appendWorldOptions(0, worldContext, worldList, false, namespace, append)
    expect(#worldContext.options == 1, "raw world event without manager scope rejected")
    worldContext = newMenu()
    worldHook = function(num, object, objects)
        worldHook = nil
        manager.createWorldMenu(num, nil, { object }, 1, 2)
        containers.appendWorldOptions(num, worldContext, { object }, false, namespace, append)
        worldHook = function() end
    end
    manager.createWorldMenu(0, other, worldList, 1, 2)
    worldHook = nil
    expect(#worldContext.options == 2 and worldContext.options[2].target == third,
        "nested invocation masks original pick and mismatched list cannot append")
    worldHook = function() error("native world failure") end
    expect(not pcall(manager.createWorldMenu, 0, other, worldList, 1, 2), "native world error is preserved")
    worldHook = nil
    worldContext = newMenu()
    containers.appendWorldOptions(0, worldContext, worldList, false, namespace, append)
    expect(#worldContext.options == 1, "world scope clears after native error")
    for _, case in ipairs({ "nil", "missing", "test", "denied", "unseen", "skipped" }) do
        worldContext = newMenu()
        square.denied, square.seen, emitted = case == "denied", case ~= "unseen", case ~= "skipped"
        local picked = other
        if case == "nil" then picked = nil end
        manager.createWorldMenu(0, picked,
            case == "missing" and { owner } or worldList, 1, 2, case == "test")
        expect(#worldContext.options == 1, "world rejects " .. case)
    end
    square.denied, square.seen, emitted = false, true, true
    local door = { class = "IsoDoor" }
    function door:getSquare() return square end
    function door:getObjectIndex() return 2 end
    function door:getContainerCount() return 0 end
    square.objects[3] = door
    worldContext = newMenu()
    manager.createWorldMenu(0, door, { owner, door }, 1, 2)
    expect(#worldContext.options == 1, "door pick cannot fall back to a cabinet on the same square")
    local floor = { class = "IsoObject" }
    function floor:getSquare() return square end
    function floor:getObjectIndex() return 3 end
    function floor:getContainerCount() return 0 end
    square.objects[4] = floor
    worldContext = newMenu()
    manager.createWorldMenu(0, floor, { owner, floor }, 1, 2)
    expect(#worldContext.options == 1, "floor pick cannot fall back to a cabinet")
    worldContext = newMenu()
    manager.createWorldMenu(0, owner, worldList, 1, 2)
    expect(#worldContext.options == 3 and worldContext.options[2].label == "Left"
        and worldContext.options[3].label == "Right", "world multislots have unique titles")
    first.locked = true
    second.name = "Left"
    worldContext = newMenu()
    manager.createWorldMenu(0, owner, worldList, 1, 2)
    expect(#worldContext.options == 1, "locked slot title still prevents ambiguous world option")
    first.locked, second.name = false, "Right"
    worldContext = newMenu()
    manager.createWorldMenu(0, owner, worldList, 1, 2)
    local staleWorld = worldContext.options[2]
    square.denied = true
    local before = containers.readDisabled(first, namespace)
    staleWorld.callback(first)
    expect(containers.readDisabled(first, namespace) == before, "world confirmation rechecks permission")
    square.denied = false
    local distant = { reachable = false }
    function distant:getX() return 9 end
    function distant:getY() return 10 end
    function distant:getZ() return 0 end
    function distant:canReachTo() return self.reachable end
    player.getCurrentSquare = function() return distant end
    staleWorld.callback(first)
    expect(containers.readDisabled(first, namespace) == before, "world confirmation rechecks reachability")
    player.getCurrentSquare = function() return square end
    second.name = "Left"
    worldContext = newMenu()
    manager.createWorldMenu(0, owner, worldList, 1, 2)
    expect(#worldContext.options == 1, "colliding titles suppressed")
    second.name = "Right"
    worldContext = newMenu()
    manager.createWorldMenu(0, owner, worldList, 1, 2)
    staleWorld = worldContext.options[2]
    first.name = "Changed"
    before = containers.readDisabled(first, namespace)
    staleWorld.callback(first)
    expect(containers.readDisabled(first, namespace) == before, "changed slot title vetoes write")
    first.name = "Left"
    worldContext = newMenu()
    manager.createWorldMenu(0, other, worldList, 1, 2)
    staleWorld = worldContext.options[2]
    square.objects[2] = {}
    before = containers.readDisabled(third, namespace)
    staleWorld.callback(third)
    expect(containers.readDisabled(third, namespace) == before, "replaced world owner vetoes write")
    square.objects[2] = other
    worldContext = newMenu()
    manager.createWorldMenu(0, owner, worldList, 1, 2)
    staleWorld = worldContext.options[2]
    owner.slots[1] = third
    before = containers.readDisabled(first, namespace)
    staleWorld.callback(first)
    expect(containers.readDisabled(first, namespace) == before, "changed slot binding vetoes write")
    owner.slots[1] = first
    local pane = { player = 0, inventory = first, items = { item }, mouseOverOption = 0 }
    page.inventoryPane, displayed = pane, first
    local prefill, builderCalls = true, 0
    local observedItems, pairsCalls
    env.pairs = function(value)
        if value == observedItems then pairsCalls = pairsCalls + 1 end
        return pairs(value)
    end
    env.ISInventoryPaneContextMenu = { createMenu = function(num, inv, items)
        builderCalls = builderCalls + 1
        local context = newMenu()
        active = context
        if prefill then containers.recordOccupiedPreFill(num, context, items) end
        if type(items) ~= "table" or #items == 0 then context:setVisible(false); return nil end
        return context
    end }
    env.ISInventoryPane = { onRightMouseUp = function(self)
        return env.ISInventoryPaneContextMenu.createMenu(self.menuPlayer or 0, self.menuInventory == true,
            self.selected or {}, 1, 2)
    end }
    expect(containers.installOccupiedWhitespaceContext(namespace, append)
        and containers.installOccupiedWhitespaceContext(namespace, append), "pane adapters install once")
    observedItems, pairsCalls = {}, 0
    pane.selected = observedItems
    local result = env.ISInventoryPane.onRightMouseUp(pane)
    expect(result == active and active.visible and #active.options == 2 and builderCalls == 1,
        "occupied whitespace reuses exact native context after prefill")
    expect(pairsCalls == 1 and active.options[2].target == first, "empty items checked using pairs for exact root")
    observedItems, pairsCalls = { sentinel = false }, 0
    pane.selected = observedItems
    result = env.ISInventoryPane.onRightMouseUp(pane)
    expect(result == nil and not active.visible and #active.options == 1 and pairsCalls == 1,
        "hash-only items are nonempty and checked using pairs")
    for _, probe in ipairs({
        { player = 1, items = {} }, { inventory = true, items = {} }, { items = "invalid" },
    }) do
        observedItems, pairsCalls = probe.items, 0
        pane.selected, pane.menuPlayer, pane.menuInventory = probe.items, probe.player, probe.inventory
        result = env.ISInventoryPane.onRightMouseUp(pane)
        expect(result == nil and not active.visible and #active.options == 1 and pairsCalls == 0,
            "failed player, inventory or type gate does not check pairs or reopen")
    end
    pane.selected, pane.menuPlayer, pane.menuInventory = nil, nil, nil
    env.ISInventoryPane.onRightMouseUp(pane)
    local old = active.options[2]
    displayed = second
    before = containers.readDisabled(first, namespace)
    old.callback(first)
    expect(containers.readDisabled(first, namespace) == before, "stale pane cannot write")
    displayed = first
    prefill = false
    expect(env.ISInventoryPane.onRightMouseUp(pane) == nil and #active.options == 1,
        "native early exit without prefill never reopens")
    prefill = true
    pane.selected = { item }
    env.ISInventoryPane.onRightMouseUp(pane)
    expect(#active.options == 1, "retained selection uses native path only")
    pane.selected, pane.mouseOverOption = nil, 1
    expect(env.ISInventoryPane.onRightMouseUp(pane) == nil and #active.options == 1,
        "row click cannot arm whitespace")
    pane.mouseOverOption = 0
    page.inventoryPane = {}
    expect(env.ISInventoryPane.onRightMouseUp(pane) == nil and #active.options == 1,
        "unrelated pane cannot arm whitespace")
    page.inventoryPane = pane
    displayed = nil
    expect(env.ISInventoryPane.onRightMouseUp(pane) == nil and #active.options == 1,
        "Nearby aggregate view cannot arm whitespace")
    displayed = first
    pane.inventory, displayed, car.access = cargo, cargo, true
    env.ISInventoryPane.onRightMouseUp(pane)
    local paneCargo = active.options[2]
    before = containers.readDisabled(cargo, namespace)
    car.access = false
    paneCargo.callback(cargo)
    expect(containers.readDisabled(cargo, namespace) == before, "cargo pane rechecks access at confirmation")
    car.access, pane.inventory, displayed = true, first, first
    local featureWorld, featurePre = {}, {}
    featureEnv.Events = {
        OnFillInventoryObjectContextMenu = { Add = function() end },
        OnPlayerUpdate = { Add = function() end },
        OnFillInventoryContextMenuNoItems = { Add = function() end },
        OnFillWorldObjectContextMenu = { Add = function(fn) featureWorld[#featureWorld + 1] = fn end },
        OnPreFillInventoryObjectContextMenu = { Add = function(fn) featurePre[#featurePre + 1] = fn end },
    }
    local priorRequire = featureEnv.require
    featureEnv.require = function(name)
        if name == "modelus-core/LootContainers" then return containers end
        return priorRequire(name)
    end
    loadFeature()
    loadFeature()
    featureEnv.require = priorRequire
    expect(#featureWorld == 1 and #featurePre == 1, "feature registers world and prefill observers once: "
        .. #featureWorld .. "/" .. #featurePre)
    worldContext = menu()
    worldHook = function(num, _, objects) featureWorld[1](num, worldContext, objects, false) end
    manager.createWorldMenu(0, other, worldList, 1, 2)
    worldHook = nil
    expect(#worldContext.options == 2 and worldContext.options[2].target == third,
        "feature world observer attaches the actual preference")
    local actualOption = worldContext.options[2]
    local oldThird = containers.readDisabled(third, namespace)
    actualOption.callback(actualOption.target, actualOption.arg)
    expect(containers.readDisabled(third, namespace) ~= oldThird, "feature world callback toggles exact root")
    displayed = third
    local panelContext = menu()
    emptyCallbacks[2](0, panelContext, true)
    expect(#panelContext.options == 2 and panelContext.options[2].checked == oldThird,
        "contents checkbox reflects world change on the same root")
    panelContext.options[2].callback(panelContext.options[2].target, panelContext.options[2].arg)
    button.inventory = third
    active = newMenu()
    env.ISInventoryPage.onBackpackRightMouseDown(button)
    expect(#active.options == 2 and active.options[2].checked == not oldThird,
        "icon reflects contents change on the same root")
    displayed = first

    -- Use the real feature callback on all three surfaces and instrument the
    -- player's separate type-allowlist storage, not only the container marker.
    do
        local data = { modelusAutoLootAllowlist = "Base.Apple|Base.WaterBottleFull" }
        local writes = 0
        local proxy = setmetatable({}, {
            __index = data,
            __newindex = function(_, key, value)
                writes = writes + 1
                data[key] = value
            end,
        })
        function player:getModData() return proxy end
        local freshChunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/LootContainers.lua"))
        setfenv(freshChunk, env)
        local fresh = freshChunk()
        local preListeners, worldListeners, itemListeners = {}, {}, {}
        local selected = { class = "InventoryItem", getContainer = function() return third end,
            getFullType = function() return "Base.Apple" end }
        featureEnv.Events = {
            OnFillInventoryObjectContextMenu = { Add = function(fn) itemListeners[#itemListeners + 1] = fn end },
            OnPlayerUpdate = { Add = function() end },
            OnFillInventoryContextMenuNoItems = { Add = function() end },
            OnPreFillInventoryObjectContextMenu = { Add = function(fn) preListeners[#preListeners + 1] = fn end },
            OnFillWorldObjectContextMenu = { Add = function(fn) worldListeners[#worldListeners + 1] = fn end },
        }
        featureEnv.getPlayerLoot = function() return page end
        env.ISInventoryPage = { onBackpackRightMouseDown = function() active = newMenu() end }
        env.ISInventoryPaneContextMenu = { createMenu = function(num, _, items)
            active = newMenu()
            for _, fn in ipairs(preListeners) do fn(num, active, items) end
            active:setVisible(false)
        end }
        env.ISInventoryPane = { onRightMouseUp = function()
            return env.ISInventoryPaneContextMenu.createMenu(0, false, {}, 1, 2)
        end }
        local exactManager = { createWorldMenu = function(num, _, objects, _, _, test)
            worldContext = newMenu()
            for _, fn in ipairs(worldListeners) do fn(num, worldContext, objects, test) end
        end }
        env.ISContextManager = { getInstance = function() return exactManager end }
        local savedRequire = featureEnv.require
        featureEnv.require = function(name)
            if name == "modelus-core/LootContainers" then return fresh end
            if name == "modelus-core/ItemSelection" then return { getSelectedItem = function() return selected end } end
            return savedRequire(name)
        end
        loadFeature()
        featureEnv.require = savedRequire
        featureEnv.ModelusAutoLoot.isTypeAllowed = function(_, fullType) return fullType == "Base.Apple" end
        button.inventory, page.backpacks, page.inventoryPane, displayed = third, { button }, pane, third
        pane.inventory, pane.items, pane.mouseOverOption = third, { item }, 0
        env.ISInventoryPage.onBackpackRightMouseDown(button)
        local icon = active.options[2]
        expect(icon and icon.target == third, "feature icon exposes exact physical root")
        icon.callback(icon.target, icon.arg)
        exactManager.createWorldMenu(0, other, { other }, 1, 2)
        local world = worldContext.options[2]
        expect(world and world.checked == not icon.checked, "feature world reflects feature icon toggle")
        world.callback(world.target, world.arg)
        env.ISInventoryPane.onRightMouseUp(pane)
        local whitespace = active.options[2]
        expect(whitespace and whitespace.checked == icon.checked and active.visible,
            "feature occupied whitespace reflects feature world toggle")
        whitespace.callback(whitespace.target, whitespace.arg)
        local itemContext = menu()
        itemListeners[1](0, itemContext, { selected, { items = { selected, selected } } })
        expect(#itemContext.options == 3 and itemContext.options[2].target == third
            and itemContext.options[3].label == "ContextMenu_ModelusAutoLootStop Base.Apple"
            and itemContext.options[3].checked, "item menu retains one container and one type option")
        itemContext.options[2].callback(itemContext.options[2].target, itemContext.options[2].arg)
        expect(writes == 0 and data.modelusAutoLootAllowlist == "Base.Apple|Base.WaterBottleFull",
            "icon, world, occupied-whitespace and item-container toggles never write the player type allowlist")
        pane.inventory, displayed = first, first
    end

    local vanilla = os.getenv("MODELUS_VANILLA_LUA_DIR")
    if vanilla and vanilla ~= "" then
        local function source(path)
            local file = assert(io.open(vanilla .. "/" .. path, "r"), "missing native file " .. path)
            local text = file:read("*a"):gsub("\r\n", "\n")
            file:close()
            return text
        end
        local function nativeFunction(path, marker)
            local text = source(path)
            local start = assert(text:find(marker, 1, true), "missing native function " .. marker)
            local finish = assert(text:find("\nend", start, true), "missing native function end " .. marker)
            local f = assert((loadstring or load)(text:sub(start, finish + 3), "@" .. path))
            setfenv(f, env)
            f()
        end
        expect(source("client/ISUI/ISInventoryPage.lua"):find(
            "button.onRightMouseDown = ISInventoryPage.onBackpackRightMouseDown", 1, true) ~= nil,
            "installed native button binding uses the wrapped class callback")
        local nativeCoreChunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/LootContainers.lua"))
        setfenv(nativeCoreChunk, env)
        local nativeContainers = nativeCoreChunk()
        local preCount, fillCount, clears = 0, 0, 0
        local nativeTable = setmetatable({ wipe = function(t) for k in pairs(t) do t[k] = nil end end }, { __index = table })
        env.table = nativeTable
        env.getCore = function() return { isTutorial = function() return false end } end
        env.UIManager = { getSpeedControls = function() return { getCurrentGameSpeed = function() return 1 end } end }
        env.getCell = function() return { setDrag = function() end } end
        env.triggerEvent = function(name, ...)
            if name == "OnPreFillInventoryObjectContextMenu" then
                preCount = preCount + 1
                nativeContainers.recordOccupiedPreFill(...)
            elseif name == "OnFillInventoryObjectContextMenu" then fillCount = fillCount + 1 end
        end
        function player:getInventory() return {} end
        env.ISInventoryPaneContextMenu = {
            removeToolTip = function() end, tooltipsUsed = {}, tooltipPool = {},
            getContainers = function() return {} end, doDebugContextMenu = function() end,
        }
        env.ISInventoryPane = {}
        env.ISInventoryPage = {}
        env.JoypadState = { players = {} }
        env.ISLootZed = { cheat = false }
        env.isAdmin = function() return false end
        env.getText = function(key) return key end
        env.ISContextMenu.get = function()
            clears = clears + 1
            active = newMenu()
            active.options, active.numOptions = {}, 1
            return active
        end
        nativeFunction("client/ISUI/ISInventoryPage.lua", "function ISInventoryPage:onBackpackRightMouseDown")
        nativeFunction("client/ISUI/ISInventoryPage.lua", "function ISInventoryPage:addContainerButton")
        nativeFunction("client/ISUI/ISInventoryPane.lua", "function ISInventoryPane:onRightMouseUp")
        nativeFunction("client/ISUI/ISInventoryPane.lua", "function ISInventoryPane:selectIndex")
        nativeFunction("client/ISUI/ISInventoryPaneContextMenu.lua", "ISInventoryPaneContextMenu.createMenu = function")
        expect(nativeContainers.installIconContext(namespace, append), "installed icon callback wrapped")
        page.buttonPool, page.backpacks, page.buttonSize = {}, {}, 32
        function page:titleBarHeight() return 0 end
        function panel:addChild(value) value.parent = self end
        function third:getEffectiveCapacity() return 10 end
        env.ContainerButtonIcons = {}
        env.ISButton = { new = function()
            return setmetatable({}, { __index = function() return function() end end })
        end }
        local nativeButton = env.ISInventoryPage.addContainerButton(page, third, nil, "Cabinet", "Cabinet")
        expect(nativeButton.onRightMouseDown == env.ISInventoryPage.onBackpackRightMouseDown
            and page.backpacks[1] == nativeButton, "installed button assignment binds wrapped handler")
        button.inventory = third
        page.backpacks = { button }
        env.ISInventoryPage.onBackpackRightMouseDown(button, 1, 2)
        expect(#active.options == 2 and active.options[1].label == "ContextMenu_RenameBag"
            and active.options[2].target == third, "installed icon preserves native Rename and exact target")
        expect(nativeContainers.installOccupiedWhitespaceContext(namespace, append), "installed pane callback wrapped")
        function first:isInCharacterInventory() return false end
        function pane:getAbsoluteX() return 10 end
        function pane:getAbsoluteY() return 10 end
        function pane:getYScroll() return 0 end
        pane.selected, pane.mouseOverOption, pane.items = {}, 0, { item }
        local beforeClear = clears
        env.ISInventoryPane.onRightMouseUp(pane, 1, 2)
        expect(preCount == 1 and fillCount == 0 and clears == beforeClear + 1
            and active.visible and #active.options == 1 and active.options[1].target == first,
            "installed zero-row builder emits only prefill and reuses the cleared native menu")
        env.ISInventoryPaneContextMenu.dontCreateMenu = true
        beforeClear = clears
        env.ISInventoryPane.onRightMouseUp(pane, 1, 2)
        expect(clears == beforeClear and preCount == 1, "installed builder early gate remains closed")
        env.ISInventoryPaneContextMenu.dontCreateMenu = false
        local actualBuilder, selectedPayload = env.ISInventoryPaneContextMenu.createMenu
        env.ISInventoryPaneContextMenu.createMenu = function(_, _, items) selectedPayload = items end
        local group = { name = "stack", items = { item, item, item } }
        pane.items, pane.selected, pane.collapsed = { group, item }, { [1] = true, [2] = true }, { stack = true }
        env.ISInventoryPane.onRightMouseUp(pane, 1, 2)
        expect(#selectedPayload == 2 and selectedPayload[1] == group and selectedPayload[2] == item
            and containers.itemsMatchRoot(first, selectedPayload),
            "installed pane preserves collapsed group dummy and expanded selection payload")
        env.ISInventoryPaneContextMenu.createMenu = actualBuilder
        env.ISWorldObjectContextMenu = { tooltipsUsed = {}, tooltipPool = {}, tooltipInvUsed = {}, tooltipInvPool = {} }
        env.ISWorldObjectContextMenu.clearFetch = function()
            env.ISWorldObjectContextMenu.fetchVars = { c = 0, safehouseAllowInteract = true }
        end
        env.ISWorldObjectContextMenuLogic = {
            fetch = function(fetch) fetch.c = fetch.c + 1 end,
            createMenuEntries = function() return false end,
        }
        env.getTimestampMs = function() return 1 end
        env.ISTradingUI = { GetUIForPlayer = function() return nil end }
        env.IsoObjectPicker = { Instance = {
            PickCorpse = function() end, PickDoor = function() end, PickWindow = function() end,
            PickWindowFrame = function() end, PickThumpable = function() end,
            PickHoppable = function() end, PickTree = function() end,
        } }
        env.tableContains = function(values, value)
            for _, entry in pairs(values) do if entry == value then return true end end
            return false
        end
        function player:isAlive() return true end
        function player:isAsleep() return false end
        function player:getCurrentState() return nil end
        function player:getZ() return 0 end
        function square:getRoom() return nil end
        function square:getObjects()
            return { get = function(_, index) return square.objects[index + 1] end,
                size = function() return #square.objects end }
        end
        env.FishingState = { instance = function() return {} end }
        env.getCell = function() return { setDrag = function() end, getGridSquare = function() return nil end } end
        env.ISCoordConversion = { ToWorld = function() return 0, 0 end }
        env.getCore = function() return { isTutorial = function() return false end, getZoom = function() return 1 end } end
        env.ISMenuElement = { new = function()
            return { loadElements = function() end, elements = { indexIterator = function() return function() end end } }
        end }
        env.ISWorldMenuElements = {}
        env.ISMenuContextBuild = { new = function() return { init = function() end } end }
        env.ISMenuContextInventory = { new = function() return { init = function() end } end }
        env.Events = { OnGameStart = { Add = function() end },
            OnFillInventoryObjectContextMenu = { Add = function() end } }
        local function nativeFile(path)
            local f = assert((loadstring or load)(source(path), "@" .. path))
            setfenv(f, env)
            f()
        end
        nativeFile("client/Context/ISMenuContextWorld.lua")
        nativeFile("client/Context/ISContextManager.lua")
        env.ISContextManager.getInstance().init()
        nativeFunction("client/ISUI/ISWorldObjectContextMenu.lua", "ISWorldObjectContextMenu.createMenu = function")
        env.ISObjectClickHandler = {}
        nativeFunction("server/ISObjectClickHandler.lua", "ISObjectClickHandler.doRClick = function")
        local nativeWorldFill = 0
        env.triggerEvent = function(name, num, context, objects, test)
            if name == "OnFillWorldObjectContextMenu" then
                nativeWorldFill = nativeWorldFill + 1
                nativeContainers.appendWorldOptions(num, context, objects, test, namespace, append)
            end
        end
        expect(nativeContainers.installWorldContext(), "installed manager wrapped")
        env.ISObjectClickHandler.doRClick(other, 20, 30)
        expect(nativeWorldFill == 1 and #active.options == 1 and active.options[1].target == third,
            "installed click and manager dispatch original picked owner to native fill")
        env.ISWorldObjectContextMenu.disableWorldMenu = true
        env.ISObjectClickHandler.doRClick(other, 20, 30)
        expect(nativeWorldFill == 1 and #active.options == 0, "installed world early exit emits no fill")
        env.ISWorldObjectContextMenu.disableWorldMenu = false
        local nativeFetch = env.ISWorldObjectContextMenuLogic.fetch
        env.ISWorldObjectContextMenuLogic.fetch = function(fetch)
            fetch.c = 1
            fetch.safehouseAllowInteract = false
        end
        env.ISObjectClickHandler.doRClick(other, 20, 30)
        expect(nativeWorldFill == 1 and #active.options == 0, "installed world permission gate prevents fill")
        env.ISWorldObjectContextMenuLogic.fetch = function() end
        env.ISObjectClickHandler.doRClick(other, 20, 30)
        expect(nativeWorldFill == 1 and #active.options == 0, "installed empty-fetch gate prevents fill")
        env.ISWorldObjectContextMenuLogic.fetch = nativeFetch
    end
end
return assertions
