local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local Loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
local root, source = {items={}}, {items={}}
function root:getItems() return self.items end
function source:getItems() return self.items end
local bag = {class="InventoryContainer"}
function bag:getContainer() return root end
function bag:getInventory() return source end
function source:getContainingItem() return bag end
local item = {owner=source}
function item:getContainer() return self.owner end
root.items, source.items = {bag}, {item}
local player = {}
function player:getInventory() return root end
function player:getPlayerNum() return 0 end
function player:isDead() return false end
function player:isAsleep() return false end
function player:isEquipped(value) return value == bag end
local queue = {queue={}}
local reject = false
local queueApi = {queues={[player]=queue}}
function queueApi.add(action)
    if reject then return nil end
    local current = queue.queue[1]
    if current and current.adding then
        current.added = (current.added or 0) + 1
        table.insert(queue.queue, 1 + current.added, action)
    else
        table.insert(queue.queue, action)
    end
    return queue
end
local native = {}
function native:derive()
    local derived = {}
    setmetatable(derived, {__index=self})
    return derived
end
function native:new(character, selected, from, to)
    local action = {character=character, item=selected, srcContainer=from, destContainer=to}
    setmetatable(action, {__index=self})
    return action
end
function native:isValid() return self.valid ~= false end
function native:setOnComplete(callback) self.callback = callback end
function native:beginAddingActions() self.adding = true end
function native:endAddingActions() self.adding = false end
function native:start() end
function native:update() end
function native:perform() if self.callback then self.callback() end end
function native:transferItem(value)
    source.items, root.items, value.owner = {}, {bag, value}, root
end
local env = {type=type, pcall=pcall, ipairs=ipairs, pairs=pairs, error=error, table=table, math=math, string=string,
    tostring=tostring, setmetatable=setmetatable, ISTimedActionQueue=queueApi,
    ISInventoryTransferAction=native, isClient=function() return false end,
    isServer=function() return false end, getSpecificPlayer=function() return player end,
    instanceof=function(value, class) return value.class == class end}
setmetatable(env, {__index=function() return nil end})
Loader.install(env)
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/InventoryTransfers.lua"))
setfenv(chunk, env)
local Transfers = chunk()
local origin = {item=item, source=source, bag=bag}
local continued = 0
local function continuation() continued = continued + 1 end
reject = true
expect(not Transfers.runEquippedAction(player, origin, function() return true end, continuation),
    "queue refusal returns false")
expect(#queue.queue == 0 and continued == 0, "refusal does not continue")
reject = false
expect(Transfers.runEquippedAction(player, origin, function() return true end, continuation),
    "valid request is admitted")
local action = queue.queue[1]
action.callback()
expect(continued == 0, "callback without root transfer does not continue")
queue.queue = {}
expect(Transfers.runEquippedAction(player, origin, function() return true end, continuation),
    "second request is admitted")
action = queue.queue[1]
source.items, root.items, item.owner = {}, {bag, item}, root
action.callback()
action.callback()
expect(continued == 1 and not action.adding, "success continues once and closes insertion scope")
source.items, root.items, item.owner, queue.queue = {item}, {bag}, source, {}
expect(Transfers.runEquippedAction(player, origin, function() return true end, continuation),
    "stale test request is admitted")
action = queue.queue[1]
local innerItems = {item}
local inner = {getItems=function() return innerItems end}
source.items = {}
item.owner = inner
action:start()
expect(action.modelusSkipped == true, "moving to nested inventory marks transfer skipped")
action:perform()
expect(continued == 1, "skipped transfer never continues")
source.items, root.items, item.owner, queue.queue = {item}, {bag}, source, {}
expect(Transfers.runEquippedAction(player, origin, function() return true end, function()
    queueApi.add({name="successor"})
end), "ordered transfer is admitted")
action = queue.queue[1]
queueApi.add({name="unrelated"})
action:transferItem(item)
action.callback()
expect(queue.queue[2].name == "successor" and queue.queue[3].name == "unrelated",
    "successor is inserted before unrelated work")
source.items, root.items, item.owner, queue.queue = {item}, {bag}, source, {}
local observed, ordinaryAdd = {}, queueApi.add
queueApi.add = function(queued)
    observed[#observed + 1] = queued
    return ordinaryAdd(queued)
end
expect(Transfers.runEquippedAction(player, origin, function() return true end,
    function() queueApi.add({name="native-successor"}) end), "observed workflow is admitted")
action = queue.queue[1]
action:transferItem(item)
action.callback()
expect(#observed == 2 and observed[1] == action and observed[2].name == "native-successor",
    "normal queue hook observes both manual transfer and native successor")
queueApi.add = ordinaryAdd
source.items, root.items, item.owner, queue.queue = {item}, {bag}, source, {}
expect(Transfers.runEquippedAction(player, origin, function() return true end, function() error("failure") end),
    "throwing continuation request is admitted")
action = queue.queue[1]
action:transferItem(item)
local success = pcall(action.callback)
expect(not success and not action.adding, "throwing continuation closes insertion scope")

source.items, root.items, item.owner, queue.queue = {item}, {bag}, source, {}
expect(Transfers.runEquippedAction(player, origin, function() return true end, continuation),
    "dontAdd test request is admitted")
action = queue.queue[1]
action.dontAdd = true
action:start()
action:perform()
expect(action.modelusSkipped and continued == 1, "native dontAdd cannot invoke continuation")
source.items, root.items, item.owner, queue.queue = {}, {bag}, {}, {}
expect(not Transfers.runEquippedAction(player, origin, function() return true end, continuation)
    and #queue.queue == 0, "item moved into another inventory before selection is rejected")
source.items, root.items, item.owner, queue.queue = {item}, {bag}, source, {}
local savedCallbackSupport = native.setOnComplete
native.setOnComplete = nil
expect(not Transfers.runEquippedAction(player, origin, function() return true end, continuation)
    and #queue.queue == 0, "missing native completion support does not enqueue")
native.setOnComplete = savedCallbackSupport
expect(Transfers.runEquippedAction(player, origin, function() return true end, continuation),
    "cancellation test request is admitted")
queue.queue = {}
expect(continued == 1 and item.owner == source, "cancelled transfer never invokes continuation")

source.items, root.items, item.owner, queue.queue = {item}, {bag}, source, {}
local nestedReads = 0
local nestedBag = {class="InventoryContainer"}
local hiddenItem = {name="otherwise eligible nested item"}
local nestedItems = {hiddenItem}
local nestedSource = {getItems=function() return nestedItems end}
hiddenItem.owner = nestedSource
setmetatable(hiddenItem, {__index=item})
function nestedBag:getContainer() return source end
function nestedBag:getInventory() nestedReads = nestedReads + 1; return nestedSource end
function nestedBag:getCategory() return "Misc" end
function nestedBag:hasTag() return false end
function nestedBag:getFluidContainer() return nil end
function nestedBag:canStoreWater() return false end
function nestedBag:getAttachmentType() return nil end
source.items = {item, nestedBag}
function item:getCategory() return "Clothing" end
function item:isHidden() return false end
function item:hasBlood() return true end
function item:hasDirt() return false end
function item:hasTag() return false end
function item:getJobDelta() return 0 end
function item:getDisplayName() return "Item" end
function bag:getDisplayName() return "Bag" end
function bag:hasTag() return false end
function item:getFluidContainer() return {canPlayerEmpty=function() return true end} end
function item:canStoreWater() return true end
local building = {}
local square = {getBuilding=function() return building end}
function player:getBuilding() return building end
local component = {}
local target = {
    getSquare=function() return square end, getObjectIndex=function() return 0 end,
    hasWater=function() return true end, getFluidAmount=function() return 5 end,
    getFluidCapacity=function() return 10 end, getFluidContainer=function() return component end,
    isFluidInputLocked=function() return false end, canTransferFluidFrom=function() return true end,
}
local menuIndex, menus = 0, {}
local function menu()
    local result = {options={}}
    function result:getSubMenu(id) return menus[id] end
    function result:getNew()
        local nextMenu = menu()
        menuIndex = menuIndex + 1
        nextMenu.subOptionNums = menuIndex
        menus[menuIndex] = nextMenu
        return nextMenu
    end
    function result:addOption(name, targetValue, callback, ...)
        local option = {name=name, target=targetValue, onSelect=callback}
        local args = {...}
        for i = 1, select("#", ...) do option["param" .. i] = args[i] end
        self.options[#self.options + 1] = option
        return option
    end
    function result:addSubMenu(option, sub) option.subOption = sub.subOptionNums end
    function result:onGetUpAndThen() end
    function result:addGetUpOption(name, targetValue, callback, ...)
        return self:addOption(name, self, self.onGetUpAndThen, callback, targetValue, ...)
    end
    return result
end
local world = {fetchVars={storeWater={target}, fluidcontainer={}}}
function world.onDrink() end
function world.onFluidInfo() end
function world.setTest() return true end
function world.calculateSoapAndWaterRequired(items) return #items, #items end
function world.addToolTip() return {} end
function root:getSoapList() return "soap" end
env.ISWorldObjectContextMenu = world
env.ISWashClothing = {GetRequiredWater=function() return 1 end, GetRequiredSoap=function() return 1 end,
    GetSoapRemaining=function() return 0 end}
env.ItemTag = {BREAK_WHEN_WET="wet", CAN_BE_WASHED="wash"}
env.getText = function(key, ...) return key end
local outer = menu()
local sourceMenu = outer:getNew()
outer:addSubMenu(outer:addOption("source"), sourceMenu)
sourceMenu:addOption("drink", sourceMenu, sourceMenu.onGetUpAndThen, world.onDrink, {}, target)
local WorldActions = env.require("modelus-core/EquippedWorldItemActions")
expect(WorldActions.onFill(0, outer, {}, true) == true and #sourceMenu.options == 1,
    "world test probe recognizes a bound source without mutating menu")
WorldActions.onFill(0, outer, {}, false)
local wash = sourceMenu:getSubMenu(sourceMenu.options[2].subOption)
local group = wash
expect(#group.options == 1 and group.options[1].itemForTexture == item,
    "wash menu appends the direct packed item under its bound source")
WorldActions.onFill(0, outer, {}, false)
expect(#group.options == 1, "repeated world fill does not duplicate packed wash item")
world.fetchVars.storeWater, world.fetchVars.fluidcontainer = {}, {target}
outer = menu()
sourceMenu = outer:getNew()
outer:addSubMenu(outer:addOption("component"), sourceMenu)
sourceMenu:addOption("info", 0, world.onFluidInfo, component)
WorldActions.onFill(0, outer, {}, false)
local fluidMenu = sourceMenu:getSubMenu(sourceMenu.options[2].subOption)
expect(#fluidMenu.options == 1 and fluidMenu.options[1].itemForTexture == item,
    "fluid menu appends a compatible packed item under its bound component")
WorldActions.onFill(0, outer, {}, false)
expect(#fluidMenu.options == 1, "repeated world fill does not duplicate packed fluid item")

function item:getAttachmentType() return "TestType" end
function item:getAttachedSlot() return -1 end
function item:isBroken() return false end
function item:getTex() return "texture" end
local slot = {slotType="TestSlot", def={name="TestSlot", attachments={TestType="model"}}}
local hotbar = {chr=player, playerNum=0, availableSlot={slot}, attachedItems={}}
function hotbar:isItemAttached() return false end
function hotbar:canBeAttached() return true end
function hotbar:getSlotForKey() return 1 end
local context = menu()
local radial = {slices={}}
function radial:addSlice(name, texture, callback, selected)
    self.slices[#self.slices + 1] = {name=name, texture=texture, callback=callback, selected=selected}
end
env.getPlayerHotbar = function() return hotbar end
env.getPlayerContextMenu = function() return context end
env.getPlayerRadialMenu = function() return radial end
env.UIManager = {getSpeedControls=function() return {getCurrentGameSpeed=function() return 1 end} end}
env.ISHotbar = {
    doMenu=function() end,
    onKeyKeepPressed=function() radial.slices = {} end,
}
local HotbarActions = env.require("modelus-core/EquippedHotbarActions")
expect(HotbarActions.install(), "hotbar wrappers install")
env.ISHotbar.doMenu(hotbar, 1)
local attach = context:getSubMenu(context.options[1].subOption)
expect(#attach.options == 1 and attach.options[1].itemForTexture == item,
    "mouse hotbar lists the directly packed compatible item")
env.ISHotbar.onKeyKeepPressed(1)
expect(#radial.slices == 1 and radial.slices[1].texture == "texture",
    "native radial opening appends a packed candidate")
local previousWrapper = env.ISHotbar.doMenu
expect(HotbarActions.install() and env.ISHotbar.doMenu == previousWrapper,
    "installing hotbar wrappers twice is idempotent")
expect(nestedReads == 0, "wash, fluid and hotbar discovery never open the directly packed nested bag")

local function resetPacked()
    source.items, root.items, item.owner, queue.queue = {item, nestedBag}, {bag}, source, {}
end
local function finishTransfer()
    local transfer = queue.queue[1]
    expect(transfer ~= nil, "selected option queues transfer")
    transfer:transferItem(item)
    native.perform(transfer)
end
local attached
function hotbar:attachItem(selected, model, index, definition, animate)
    attached = {selected, model, index, definition, animate}
end
resetPacked()
local mouseOption = attach.options[1]
source.items, nestedItems, item.owner = {nestedBag}, {hiddenItem, item}, nestedSource
mouseOption.onSelect(mouseOption.target)
expect(#queue.queue == 0, "direct item moved into inner bag after menu construction is rejected")
resetPacked()
mouseOption.onSelect(mouseOption.target)
finishTransfer()
expect(attached and attached[1] == item and attached[2] == "model"
    and attached[3] == 1 and attached[4] == slot.def and attached[5] == true,
    "mouse selection attaches the transferred item with native arguments")
resetPacked()
attached = nil
local slice = radial.slices[1]
slice.callback(slice.selected)
finishTransfer()
expect(attached and attached[1] == item, "radial selection uses the same transfer and attachment path")
resetPacked()
attached = nil
local occupant = {}
hotbar.attachedItems[1] = occupant
mouseOption.onSelect(mouseOption.target)
expect(#queue.queue == 0 and not attached and hotbar.attachedItems[1] == occupant,
    "changed occupant rejects stale selection without detaching")
hotbar.attachedItems[1] = nil
resetPacked()
mouseOption.onSelect(mouseOption.target)
hotbar.attachedItems[1] = occupant
local stale = queue.queue[1]
stale:start()
stale:perform()
expect(stale.modelusSkipped and not attached and hotbar.attachedItems[1] == occupant,
    "changed occupant after admission prevents transfer and attachment")
hotbar.attachedItems[1] = nil
resetPacked()
local oldDefinition = slot.def
slot.def = {name="TestSlot", attachments={TestType="model"}}
mouseOption.onSelect(mouseOption.target)
expect(#queue.queue == 0, "changed slot definition rejects stale selection")
slot.def = oldDefinition
resetPacked()
hotbar.attachedItems[1] = occupant
context.options = {}
env.ISHotbar.doMenu(hotbar, 1)
local occupiedMenu = context:getSubMenu(context.options[1].subOption)
occupiedMenu.options[1].onSelect(occupiedMenu.options[1].target)
finishTransfer()
expect(attached and hotbar.attachedItems[1] == occupant,
    "occupied slot reaches native attachment without premature detachment")
hotbar.attachedItems[1] = nil
attached = nil
resetPacked()
item.isBroken = function() return true end
context.options = {}
env.ISHotbar.doMenu(hotbar, 1)
expect(#context.options == 0, "broken packed item is not offered")
item.isBroken = function() return false end
item.getAttachedSlot = function() return 2 end
env.ISHotbar.doMenu(hotbar, 1)
expect(#context.options == 0, "already attached item is not offered")
item.getAttachedSlot = function() return -1 end
slot.def.name = "Back"
hotbar.replacements = {TestType="null"}
env.ISHotbar.doMenu(hotbar, 1)
expect(#context.options == 0, "blocked Back replacement is not offered")
slot.def.name, hotbar.replacements = "TestSlot", nil
slot.def.attachments.TestType = "null"
env.ISHotbar.doMenu(hotbar, 1)
expect(#context.options == 0, "null attachment mapping is not offered")
slot.def.attachments.TestType = "model"
for _, name in ipairs({"Back", "Holster", "Belt", "Dual Back"}) do
    slot.slotType, slot.def.name = name, name
    context.options = {}
    env.ISHotbar.doMenu(hotbar, 1)
    expect(#context.options == 1, "compatible slot is offered without a slot whitelist: " .. name)
end
slot.slotType, slot.def.name = "TestSlot", "TestSlot"

local callbacks = {}
function root:getSoapList(first, recursive)
    expect(first == nil and recursive == true, "wash uses native soap list arguments")
    return "soap"
end
world.onWashClothing = function(p, t, soap, batch, selected)
    callbacks.wash = {p, t, soap, batch, selected}
end
world.onAddFluidFromItem = function(objects, t, selected, p)
    callbacks.fluid = {objects, t, selected, p}
end
resetPacked()
local washOption = group.options[1]
washOption.param1(washOption.param2)
finishTransfer()
expect(callbacks.wash and callbacks.wash[1] == player and callbacks.wash[2] == target
    and callbacks.wash[3] == "soap" and callbacks.wash[5] == item,
    "wash selection dispatches exact native callback after transfer")
resetPacked()
callbacks.wash = nil
target.hasWater = function() return false end
washOption.param1(washOption.param2)
expect(#queue.queue == 0 and not callbacks.wash, "dry target rejects wash selection")
target.hasWater = function() return true end
resetPacked()
local fluidOption = fluidMenu.options[1]
fluidOption.onSelect(fluidOption.target)
finishTransfer()
expect(callbacks.fluid and callbacks.fluid[2] == target and callbacks.fluid[3] == item
    and callbacks.fluid[4] == player, "fluid selection dispatches exact native callback after transfer")
resetPacked()
callbacks.fluid = nil
target.isFluidInputLocked = function() return true end
fluidOption.onSelect(fluidOption.target)
expect(#queue.queue == 0 and not callbacks.fluid, "locked target rejects fluid selection")
target.isFluidInputLocked = function() return false end

local function buildWorldMenu(mode, test)
    local contextRoot = menu()
    local bound = contextRoot:getNew()
    contextRoot:addSubMenu(contextRoot:addOption("same name"), bound)
    if mode == "wash" then
        world.fetchVars.storeWater, world.fetchVars.fluidcontainer = {target}, {}
        bound:addOption("drink", bound, bound.onGetUpAndThen, world.onDrink, {}, target)
    else
        world.fetchVars.storeWater, world.fetchVars.fluidcontainer = {}, {target}
        bound:addOption("info", 0, world.onFluidInfo, component)
    end
    local result = WorldActions.onFill(0, contextRoot, {}, test)
    return bound, result
end
local bound = buildWorldMenu("wash", false)
expect(#bound.options == 2, "dirty clothing creates a wash submenu")
item.isHidden = function() return true end
bound = buildWorldMenu("wash", false)
expect(#bound.options == 1, "hidden clothing is not washable")
item.isHidden = function() return false end
item.hasTag = function(_, tag) return tag == env.ItemTag.BREAK_WHEN_WET end
bound = buildWorldMenu("wash", false)
expect(#bound.options == 1, "break-when-wet clothing is excluded")
item.hasTag = function(_, tag) return tag == env.ItemTag.CAN_BE_WASHED end
item.getCategory = function() return "Misc" end
item.hasBlood = function() return false end
bound = buildWorldMenu("wash", false)
expect(#bound.options == 2, "tagged non-clothing item can be washed")
item.getJobDelta = function() return 0.5 end
bound = buildWorldMenu("wash", false)
expect(#bound.options == 1, "tagged item in progress cannot be washed")
item.getJobDelta = function() return 0 end
item.hasTag = function() return false end
item.getCategory = function() return "Weapon" end
item.hasBlood = function() return true end
bound = buildWorldMenu("wash", false)
expect(#bound.options == 2, "bloody weapon can be washed")
item.getCategory = function() return "Container" end
item.hasBlood = function() return false end
item.hasDirt = function() return true end
bound = buildWorldMenu("wash", false)
expect(#bound.options == 2, "dirty container can be washed")
target.getFluidAmount = function() return 0 end
bound = buildWorldMenu("wash", false)
local insufficientWash = bound:getSubMenu(bound.options[2].subOption)
local insufficientGroup = insufficientWash
expect(insufficientGroup.options[1].notAvailable == true, "insufficient water disables wash option")
local _, probe = buildWorldMenu("wash", true)
expect(probe == nil, "insufficient water does not satisfy controller test")
target.getFluidAmount = function() return 5 end
item.getCategory = function() return "Clothing" end
item.hasBlood = function() return true end
item.hasDirt = function() return false end

target.isFluidInputLocked = function() return true end
bound = buildWorldMenu("fluid", false)
expect(#bound.options == 1, "locked fluid target offers no packed item")
target.isFluidInputLocked = function() return false end
target.getFluidCapacity = function() return 5 end
bound = buildWorldMenu("fluid", false)
expect(#bound.options == 1, "full fluid target offers no packed item")
target.getFluidCapacity = function() return 10 end
target.canTransferFluidFrom = function() return false end
bound = buildWorldMenu("fluid", false)
expect(#bound.options == 1, "incompatible fluid target offers no packed item")
target.canTransferFluidFrom = function() return true end
item.canStoreWater = function() return false end
bound = buildWorldMenu("fluid", false)
expect(#bound.options == 1, "non-fluid item is excluded")
item.canStoreWater = function() return true end
item.getFluidContainer = function() return {canPlayerEmpty=function() return false end} end
bound = buildWorldMenu("fluid", false)
expect(#bound.options == 1, "source that cannot be emptied is excluded")
item.getFluidContainer = function() return {canPlayerEmpty=function() return true end} end

resetPacked()
callbacks.fluid = nil
fluidOption.onSelect(fluidOption.target)
target.getFluidCapacity = function() return 5 end
local changedTarget = queue.queue[1]
changedTarget:start()
changedTarget:perform()
expect(changedTarget.modelusSkipped and not callbacks.fluid,
    "fluid capacity change after admission skips transfer and native callback")
target.getFluidCapacity = function() return 10 end

local sameName = {getSquare=function() return square end}
local duplicateContext, otherMenu = menu(), nil
local firstMenu = duplicateContext:getNew()
duplicateContext:addSubMenu(duplicateContext:addOption("same name"), firstMenu)
firstMenu:addOption("drink", firstMenu, firstMenu.onGetUpAndThen, world.onDrink, {}, target)
otherMenu = duplicateContext:getNew()
duplicateContext:addSubMenu(duplicateContext:addOption("same name"), otherMenu)
otherMenu:addOption("drink", otherMenu, otherMenu.onGetUpAndThen, world.onDrink, {}, sameName)
world.fetchVars.storeWater, world.fetchVars.fluidcontainer = {target}, {}
WorldActions.onFill(0, duplicateContext, {}, false)
expect(#firstMenu.options == 2 and #otherMenu.options == 1,
    "same-name fixtures bind by native target identity")
local ambiguousContext = menu()
local ambiguousMenu = ambiguousContext:getNew()
ambiguousContext:addSubMenu(ambiguousContext:addOption("target"), ambiguousMenu)
ambiguousMenu:addOption("drink", ambiguousMenu, ambiguousMenu.onGetUpAndThen, world.onDrink, {}, target)
ambiguousMenu:addOption("duplicate", ambiguousMenu, ambiguousMenu.onGetUpAndThen, world.onDrink, {}, target)
WorldActions.onFill(0, ambiguousContext, {}, false)
expect(#ambiguousMenu.options == 2, "duplicate native target anchors fail closed")
resetPacked()
callbacks.wash = nil
target.getSquare = function() return {getBuilding=function() return building end} end
washOption.param1(washOption.param2)
expect(#queue.queue == 0 and not callbacks.wash, "moved target invalidates captured wash selection")
target.getSquare = function() return square end
target.getObjectIndex = function() return -1 end
washOption.param1(washOption.param2)
expect(#queue.queue == 0 and not callbacks.wash, "removed target invalidates captured wash selection")
target.getObjectIndex = function() return 0 end
player.getBuilding = function() return {} end
washOption.param1(washOption.param2)
expect(#queue.queue == 0 and not callbacks.wash, "different building invalidates captured wash selection")
player.getBuilding = function() return building end
resetPacked()
washOption.param1(washOption.param2)
target.hasWater = function() return false end
local dryTransfer = queue.queue[1]
dryTransfer:start()
dryTransfer:perform()
expect(dryTransfer.modelusSkipped and not callbacks.wash, "water loss after admission skips wash")
target.hasWater = function() return true end

-- Exercise the aggregate through the real guarded-transfer helper.
local secondSource = {items={}}
local secondBag = {class="InventoryContainer"}
function secondBag:getContainer() return root end
function secondBag:getInventory() return secondSource end
function secondBag:hasTag() return false end
function secondBag:getDisplayName() return "Second bag" end
function secondSource:getItems() return self.items end
function secondSource:getContainingItem() return secondBag end
local packedTwo = {owner=secondSource, cost=1}
local rootCloth = {owner=root, cost=2}
setmetatable(packedTwo, {__index=item})
setmetatable(rootCloth, {__index=item})
item.cost = 1
item.hasTag = function(_, tag) return tag == env.ItemTag.CAN_BE_WASHED end
item.getJobDelta = function() return 0 end
env.ISWashClothing.GetRequiredSoap = function(value) return value.cost end
player.isEquipped = function(_, value) return value == bag or value == secondBag end
local function resetBatch()
    source.items, secondSource.items = {item, nestedBag}, {packedTwo}
    root.items, item.owner, packedTwo.owner, rootCloth.owner = {bag, secondBag, rootCloth}, source, secondSource, root
    queue.queue, callbacks.wash = {}, nil
end
local function batchMenu()
    local boundMenu = buildWorldMenu("wash", false)
    return boundMenu:getSubMenu(boundMenu.options[2].subOption)
end
local function moveQueued(value, from)
    local transfer = queue.queue[1]
    expect(transfer and transfer.item == value, "batch queues expected transfer")
    for index, candidate in ipairs(from.items) do
        if candidate == value then table.remove(from.items, index); break end
    end
    root.items[#root.items + 1], value.owner = value, root
    transfer.callback()
    table.remove(queue.queue, 1)
end
resetBatch()
local batch = batchMenu()
local all = batch.options[1]
expect(all.name == "ContextMenu_WashAllBandage" and #batch.options == 3,
    "aggregate precedes two direct individual options without an extra level")
expect(not all.notAvailable and all.toolTip.description:find("IGUI_Washing_WithoutSoap", 1, true),
    "insufficient soap is advisory")
expect(all.toolTip.description:find("3.00 / 3", 1, true), "aggregate tooltip previews the capped water total")
target.getFluidAmount = function() return 3 end
batch = batchMenu()
expect(not batch.options[1].notAvailable, "exact aggregate water permits selection")
target.getFluidAmount = function() return 2 end
batch = batchMenu()
expect(batch.options[1].notAvailable, "insufficient aggregate water disables selection")
target.getFluidAmount = function() return 5 end
resetBatch()
local reuseOuter = menu()
local reuseBound = reuseOuter:getNew()
reuseOuter:addSubMenu(reuseOuter:addOption("water"), reuseBound)
reuseBound:addOption("drink", reuseBound, reuseBound.onGetUpAndThen, world.onDrink, {}, target)
local reuseWash = reuseBound:getNew()
reuseBound:addSubMenu(reuseBound:addOption("ContextMenu_Wash"), reuseWash)
local nativeRow = reuseWash:addOption("ContextMenu_WashAllBandage", reuseWash, reuseWash.onGetUpAndThen,
    world.onWashClothing, player, target, "soap", {rootCloth})
WorldActions.onFill(0, reuseOuter, {}, false)
expect(reuseWash.options[1] == nativeRow and nativeRow.param1 ~= world.onWashClothing,
    "verified native aggregate row is reused in place")
WorldActions.onFill(0, reuseOuter, {}, false)
expect(#reuseWash.options == 3 and reuseWash.options[1] == nativeRow,
    "repeated fill reuses the aggregate and individual rows")
resetBatch()
batch = batchMenu()
all = batch.options[1]
all.param1(all.param2)
expect(#queue.queue == 1 and not callbacks.wash, "batch queues only first transfer")
moveQueued(item, source)
expect(#queue.queue == 1 and not callbacks.wash, "second transfer waits for first")
moveQueued(packedTwo, secondSource)
expect(callbacks.wash and #callbacks.wash[4] == 3 and callbacks.wash[4][1] == item
    and callbacks.wash[4][2] == packedTwo and callbacks.wash[4][3] == rootCloth,
    "one dispatch contains every identity in stable soap order")
resetBatch()
batch = batchMenu()
all = batch.options[1]
all.param1(all.param2)
target.getFluidAmount = function() return 2 end
moveQueued(item, source)
expect(#queue.queue == 0 and not callbacks.wash, "water loss aborts before second transfer")
target.getFluidAmount = function() return 5 end
resetBatch()
batch = batchMenu()
all = batch.options[1]
all.param1(all.param2)
secondSource.items, packedTwo.owner = {}, nestedSource
moveQueued(item, source)
expect(#queue.queue == 0 and not callbacks.wash, "stale second origin aborts batch")
resetBatch()
batch = batchMenu()
all = batch.options[1]
all.param1(all.param2)
queue.queue = {}
expect(not callbacks.wash, "cancelled first transfer does not dispatch a batch")
resetBatch()
batch = batchMenu()
all = batch.options[1]
all.param1(all.param2)
reject = true
moveQueued(item, source)
reject = false
expect(#queue.queue == 0 and not callbacks.wash, "rejected second transfer does not dispatch a partial batch")
resetBatch()
batch = batchMenu()
all = batch.options[1]
all.param1(all.param2)
player.isEquipped = function(_, value) return value == bag end
moveQueued(item, source)
expect(#queue.queue == 0 and not callbacks.wash, "unequipped second bag aborts the batch")
player.isEquipped = function(_, value) return value == bag or value == secondBag end
resetBatch()
source.items = {item, item, nestedBag}
batch = batchMenu()
all = batch.options[1]
all.param1(all.param2)
moveQueued(item, source)
moveQueued(packedTwo, secondSource)
expect(callbacks.wash and #callbacks.wash[4] == 3, "duplicate references never duplicate batch identities")
resetBatch()
packedTwo.getJobDelta = function() return 0.5 end
packedTwo.getCategory = function() return "Misc" end
batch = batchMenu()
expect(#batch.options == 2, "in-progress packed cloth is excluded from both aggregate and individual rows")
packedTwo.getJobDelta = nil
packedTwo.getCategory = nil
resetBatch()
local invalidOuter, invalidBound = menu(), nil
invalidBound = invalidOuter:getNew()
invalidOuter:addSubMenu(invalidOuter:addOption("water"), invalidBound)
invalidBound:addOption("drink", invalidBound, invalidBound.onGetUpAndThen, world.onDrink, {}, target)
local invalidWash = invalidBound:getNew()
invalidBound:addSubMenu(invalidBound:addOption("ContextMenu_Wash"), invalidWash)
local foreign = invalidWash:addOption("ContextMenu_WashAllBandage", {}, function() end)
WorldActions.onFill(0, invalidOuter, {}, false)
expect(invalidWash.options[1] == foreign and #invalidWash.options == 3,
    "unrecognized aggregate row remains untouched without a duplicate")
resetBatch()
root.items = {bag, secondBag}
source.items = {item}
secondSource.items = {}
batch = batchMenu()
expect(#batch.options == 2 and batch.options[1].name == "ContextMenu_WashAllBandage",
    "a single packed tagged object creates the native aggregate")
resetBatch()
source.items, secondSource.items = {}, {}
local rootOnlyOuter, rootOnlyBound = menu(), nil
rootOnlyBound = rootOnlyOuter:getNew()
rootOnlyOuter:addSubMenu(rootOnlyOuter:addOption("water"), rootOnlyBound)
rootOnlyBound:addOption("drink", rootOnlyBound, rootOnlyBound.onGetUpAndThen, world.onDrink, {}, target)
local rootOnlyWash = rootOnlyBound:getNew()
rootOnlyBound:addSubMenu(rootOnlyBound:addOption("ContextMenu_Wash"), rootOnlyWash)
local rootOnlyRow = rootOnlyWash:addOption("ContextMenu_WashAllBandage", rootOnlyWash, rootOnlyWash.onGetUpAndThen,
    world.onWashClothing, player, target, "soap", {rootCloth})
WorldActions.onFill(0, rootOnlyOuter, {}, false)
expect(#rootOnlyWash.options == 1 and rootOnlyRow.param1 == world.onWashClothing
    and rootOnlyRow.param5[1] == rootCloth, "root-only native aggregate stays unchanged")
resetBatch()
local probeOuter, probeBound = menu(), nil
probeBound = probeOuter:getNew()
probeOuter:addSubMenu(probeOuter:addOption("water"), probeBound)
probeBound:addOption("drink", probeBound, probeBound.onGetUpAndThen, world.onDrink, {}, target)
expect(WorldActions.onFill(0, probeOuter, {}, true) and #probeBound.options == 1 and #queue.queue == 0,
    "aggregate probe is actionable without menu mutation or transfers")
do
    local function beginBatch()
        resetBatch()
        local row = batchMenu().options[1]
        row.param1(row.param2)
        expect(#queue.queue == 1, "batch begins with one guarded transfer")
        return row
    end
    beginBatch()
    player.getInventory = function() return {} end
    moveQueued(item, source)
    expect(#queue.queue == 0 and not callbacks.wash, "changed root during transfer aborts batch")
    player.getInventory = function() return root end

    beginBatch()
    target.getSquare = function() return {getBuilding=function() return building end} end
    moveQueued(item, source)
    expect(#queue.queue == 0 and not callbacks.wash, "moved sink during transfer aborts batch")
    target.getSquare = function() return square end
    beginBatch()
    target.getObjectIndex = function() return -1 end
    moveQueued(item, source)
    expect(#queue.queue == 0 and not callbacks.wash, "removed sink during transfer aborts batch")
    target.getObjectIndex = function() return 0 end
    beginBatch()
    target.hasWater = function() return false end
    moveQueued(item, source)
    expect(#queue.queue == 0 and not callbacks.wash, "dry sink during transfer aborts batch")
    target.hasWater = function() return true end
    beginBatch()
    player.getBuilding = function() return {} end
    moveQueued(item, source)
    expect(#queue.queue == 0 and not callbacks.wash, "changed building during transfer aborts batch")
    player.getBuilding = function() return building end

    beginBatch()
    queue.queue[1].callback()
    expect(#queue.queue == 1 and not callbacks.wash, "unsuccessful transfer completion never advances")
    beginBatch()
    source.items, item.owner = {nestedBag}, nestedSource
    local staleAction = queue.queue[1]
    staleAction:start()
    staleAction:perform()
    expect(staleAction.modelusSkipped and not callbacks.wash, "in-flight item moved inside nested bag aborts")
    beginBatch()
    local originalValid = native.isValid
    native.isValid = function() return false end
    moveQueued(item, source)
    native.isValid = originalValid
    expect(#queue.queue == 0 and not callbacks.wash, "native invalidity blocks admission of second transfer")

    resetBatch()
    local captured = batchMenu().options[1]
    local newcomer = {owner=source, cost=1}
    setmetatable(newcomer, {__index=item})
    source.items[#source.items + 1] = newcomer
    local newRoot = {owner=root, cost=1}
    setmetatable(newRoot, {__index=item})
    root.items[#root.items + 1] = newRoot
    captured.param1(captured.param2)
    moveQueued(item, source)
    moveQueued(packedTwo, secondSource)
    expect(callbacks.wash and #callbacks.wash[4] == 3 and newcomer.owner == source
        and callbacks.wash[4][1] ~= newcomer and callbacks.wash[4][3] ~= newRoot,
        "items arriving after snapshot are neither moved nor included")

    resetBatch()
    captured = batchMenu().options[1]
    source.items, item.owner = {nestedBag}, nestedSource
    local replacement = {owner=source, cost=1}
    setmetatable(replacement, {__index=item})
    source.items[#source.items + 1] = replacement
    captured.param1(captured.param2)
    expect(#queue.queue == 0 and not callbacks.wash, "same-type replacement cannot substitute captured identity")

    resetBatch()
    local c, b = menu(), nil
    b = c:getNew()
    c:addSubMenu(c:addOption("water"), b)
    b:addGetUpOption("drink", player, world.onDrink, target)
    local w = b:getNew()
    b:addSubMenu(b:addOption("ContextMenu_Wash"), w)
    local vanillaLeaf = w:addGetUpOption("native item", player, world.onWashClothing, target, "soap", nil, item)
    expect(vanillaLeaf.param6 == item, "fixture preserves nil arguments through native param6")
    WorldActions.onFill(0, c, {}, false)
    local copies = 0
    for _, option in ipairs(w.options) do if option.param6 == item or option.itemForTexture == item then copies = copies + 1 end end
    expect(copies == 1 and #w.options == 3, "native individual leaf dedupes by item identity and sink")
    local oldTooltip = w.options[1].toolTip
    WorldActions.onFill(0, c, {}, false)
    expect(w.options[1].toolTip == oldTooltip and #w.options == 3, "repeat fill reuses aggregate tooltip and leaves")
    w.options = {}
    WorldActions.onFill(0, c, {}, false)
    expect(#w.options == 3, "cleared context is populated again")

    resetBatch()
    c, b = menu(), nil
    b = c:getNew()
    c:addSubMenu(c:addOption("water"), b)
    b:addGetUpOption("drink", player, world.onDrink, target)
    b:addOption("ContextMenu_Wash")
    WorldActions.onFill(0, c, {}, false)
    expect(#b.options == 2, "unresolved named Wash parent is not duplicated")
    local w1, w2 = b:getNew(), b:getNew()
    b.options = {b.options[1]}
    b:addSubMenu(b:addOption("ContextMenu_Wash"), w1)
    b:addSubMenu(b:addOption("ContextMenu_Wash"), w2)
    WorldActions.onFill(0, c, {}, false)
    expect(#b.options == 3 and #w1.options == 0 and #w2.options == 0,
        "duplicate Wash parents fail closed")

    resetBatch()
    local originalSoap = env.ISWashClothing.GetSoapRemaining
    env.ISWashClothing.GetSoapRemaining = function() return 10 end
    local soapRow = batchMenu().options[1]
    expect(soapRow.toolTip.description == "IGUI_Washing_Soap: 3.00 / 3<LINE>ContextMenu_WaterName: 3.00 / 3",
        "sufficient soap and water preview native capped totals")
    env.ISWashClothing.GetSoapRemaining = originalSoap

    resetBatch()
    local otherRoot = {owner=root, cost=2}
    setmetatable(otherRoot, {__index=item})
    root.items[#root.items + 1] = otherRoot
    c, b = menu(), nil
    b = c:getNew()
    c:addSubMenu(c:addOption("water"), b)
    b:addGetUpOption("drink", player, world.onDrink, target)
    w = b:getNew()
    b:addSubMenu(b:addOption("ContextMenu_Wash"), w)
    local originalList = {otherRoot, rootCloth}
    local originalRow = w:addGetUpOption("ContextMenu_WashAllBandage", player,
        world.onWashClothing, target, "soap", originalList, nil)
    WorldActions.onFill(0, c, {}, false)
    local entries = originalRow.param2.entries
    expect(originalList[1] == otherRoot and originalList[2] == rootCloth
        and entries[1].item == item and entries[2].item == packedTwo
        and entries[3].item == otherRoot and entries[4].item == rootCloth,
        "stable soap sorting preserves original native root tie order without mutating its list")
    originalRow.param1(originalRow.param2)
    moveQueued(item, source)
    item.cost, packedTwo.cost = 3, 0
    moveQueued(packedTwo, secondSource)
    expect(callbacks.wash and callbacks.wash[4][1] == packedTwo and callbacks.wash[4][2] == otherRoot
        and callbacks.wash[4][3] == rootCloth and callbacks.wash[4][4] == item,
        "final handoff recomputes soap order with stable snapshot ties")
    item.cost, packedTwo.cost = 1, 1

    resetBatch()
    local allocations, oldTooltipFactory = 0, world.addToolTip
    world.addToolTip = function() allocations = allocations + 1; return {} end
    c, b = menu(), nil
    b = c:getNew()
    c:addSubMenu(c:addOption("water"), b)
    b:addGetUpOption("drink", player, world.onDrink, target)
    expect(WorldActions.onFill(0, c, {}, true) and allocations == 0 and #b.options == 1
        and #queue.queue == 0, "aggregate probe allocates no tooltip and performs no mutation")
    world.addToolTip = oldTooltipFactory

    resetBatch()
    local secondTarget = {
        getSquare=function() return square end, getObjectIndex=function() return 0 end,
        hasWater=function() return true end, getFluidAmount=function() return 5 end,
    }
    c = menu()
    local left, right = c:getNew(), c:getNew()
    c:addSubMenu(c:addOption("same name"), left)
    c:addSubMenu(c:addOption("same name"), right)
    left:addGetUpOption("drink", player, world.onDrink, target)
    right:addGetUpOption("drink", player, world.onDrink, secondTarget)
    world.fetchVars.storeWater = {target, secondTarget}
    WorldActions.onFill(0, c, {}, false)
    local leftWash, rightWash = left:getSubMenu(left.options[2].subOption), right:getSubMenu(right.options[2].subOption)
    expect(#leftWash.options == 3 and #rightWash.options == 3
        and leftWash.options[1].param2.target == target and rightWash.options[1].param2.target == secondTarget,
        "same-named water sources each receive a distinct identity-bound aggregate")
    world.fetchVars.storeWater = {target}

    resetBatch()
    player.isEquipped = function(_, value) return value == bag end
    source.items = {item, nestedBag}
    secondSource.items = {packedTwo}
    batch = batchMenu()
    expect(#batch.options == 2 and batch.options[2].itemForTexture == item,
        "contents of unequipped bags do not enter aggregate or individual rows")
    player.isEquipped = function(_, value) return value == bag or value == secondBag end
    resetBatch()
    packedTwo.owner = nestedSource
    batch = batchMenu()
    expect(#batch.options == 2 and batch.options[2].itemForTexture == item,
        "orphan list entries with a mismatched direct owner are excluded")

    resetBatch()
    c, b = menu(), nil
    b = c:getNew()
    c:addSubMenu(c:addOption("water"), b)
    b:addGetUpOption("drink", player, world.onDrink, target)
    w = b:getNew()
    b:addSubMenu(b:addOption("ContextMenu_Wash"), w)
    local p1 = w:addGetUpOption("ContextMenu_WashAllBandage", player,
        world.onWashClothing, target, "soap", {rootCloth})
    local p2 = w:addGetUpOption("ContextMenu_WashAllBandage", player,
        world.onWashClothing, target, "soap", {rootCloth})
    WorldActions.onFill(0, c, {}, false)
    expect(p1.param1 == world.onWashClothing and p2.param1 == world.onWashClothing and #w.options == 4,
        "duplicate native aggregate rows remain untouched without a third aggregate")

    resetBatch()
    c, b = menu(), nil
    b = c:getNew()
    c:addSubMenu(c:addOption("water"), b)
    b:addGetUpOption("drink", player, world.onDrink, target)
    w = b:getNew()
    b:addSubMenu(b:addOption("ContextMenu_Wash"), w)
    local marker = {description="unchanged"}
    local probeRow = w:addGetUpOption("ContextMenu_WashAllBandage", player,
        world.onWashClothing, target, "soap", {rootCloth})
    probeRow.toolTip, probeRow.notAvailable = marker, true
    local probeList = probeRow.param5
    expect(WorldActions.onFill(0, c, {}, true) and #w.options == 1 and probeRow.param1 == world.onWashClothing
        and probeRow.param5 == probeList and probeRow.toolTip == marker and probeRow.notAvailable == true
        and #queue.queue == 0, "probe leaves an existing native row, tooltip and queue unchanged")

    resetBatch()
    captured = batchMenu().options[1]
    player.getInventory = function() return {} end
    captured.param1(captured.param2)
    expect(#queue.queue == 0 and not callbacks.wash, "changed root before selection rejects batch")
    player.getInventory = function() return root end
    resetBatch()
    captured = batchMenu().options[1]
    target.getObjectIndex = function() return -1 end
    captured.param1(captured.param2)
    expect(#queue.queue == 0 and not callbacks.wash, "removed sink before selection rejects batch")
    target.getObjectIndex = function() return 0 end
    resetBatch()
    captured = batchMenu().options[1]
    player.isDead = function() return true end
    captured.param1(captured.param2)
    expect(#queue.queue == 0 and not callbacks.wash, "dead player cannot begin batch")
    player.isDead = function() return false end
    player.isAsleep = function() return true end
    captured.param1(captured.param2)
    expect(#queue.queue == 0 and not callbacks.wash, "sleeping player cannot begin batch")
    player.isAsleep = function() return false end
    expect(nestedReads == 0, "aggregate enumeration never reads nested inventory")
end
player.isEquipped = function(_, value) return value == bag end
item.hasTag = function() return false end
env.ISWashClothing.GetRequiredSoap = function() return 1 end
resetPacked()

local eventCount = 0
env.Events = {OnFillWorldObjectContextMenu={Add=function(callback)
    expect(callback == WorldActions.onFill, "registration uses world adapter")
    eventCount = eventCount + 1
end}}
local entry = assert(loadfile("mods/modelus/common/media/lua/client/equipped-actions/EquippedActions.lua"))
setfenv(entry, env)
local registration = entry()
registration.install()
entry()
expect(eventCount == 1 and env.ISHotbar.doMenu == previousWrapper,
    "repeated entry loading installs one callback and one hotbar wrapper")

local isolated = {require=function() return nil end, ISHotbar=false, Events=false}
setmetatable(isolated, {__index=_G})
Loader.install(isolated, isolated.require)
local unsupported = assert(loadfile("mods/modelus/common/media/lua/client/equipped-actions/EquippedActions.lua"))
setfenv(unsupported, isolated)
local loaded, result = pcall(unsupported)
expect(loaded and result ~= nil, "registration tolerates absent native hotbar and event APIs")
local independentEvents = 0
isolated.Events = {OnFillWorldObjectContextMenu={Add=function() independentEvents = independentEvents + 1 end}}
result.install()
result.install()
expect(independentEvents == 1, "world event installs independently when hotbar APIs are unavailable")

local originalRequire = env.require
env.require = function(name)
    if name == "auto-tidy/AutoTidyActions" then return {canInstall=function() return true end} end
    if name == "auto-tidy/AutoTidyOrigins" or name == "auto-tidy/AutoTidyPolicy" then return {} end
    if name == "auto-tidy/AutoTidyDiagnostics" then error("fixture uses fallback diagnostics") end
    return originalRequire(name)
end
env.ISInventoryPaneContextMenu = {getContainers=function() end}
env.select = select
queueApi.addAfter, queueApi.resetQueue, queueApi.clearQueue = function() end, function() end, function() end
local runtimeChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua"))
setfenv(runtimeChunk, env)
local runtime = runtimeChunk()
expect(runtime.install(), "actual Auto Tidy queue hooks install in fixture")
resetPacked()
local transaction = {state="collecting", tracked={}}
runtime.transactions[player] = transaction
expect(Transfers.runEquippedAction(player, origin, function() return true end,
    function() queueApi.add({character=player, name="native-successor"}) end),
    "manual equipped action enters actual Auto Tidy queue hook")
expect(transaction.state == "aborted" and transaction.superseded == true
    and transaction.abortReason == "external-queue-insertion",
    "manual transfer supersedes an active Auto Tidy transaction")
action = queue.queue[1]
queueApi.add({character=player, name="later"})
action:transferItem(item)
action.callback()
expect(queue.queue[2].name == "native-successor" and queue.queue[3].name == "later",
    "actual Auto Tidy hook preserves native continuation insertion order")

return assertions
