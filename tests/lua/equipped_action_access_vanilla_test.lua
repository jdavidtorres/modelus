local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local path = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not path then
    print("SKIP equipped action native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end

local env = {}
setmetatable(env, {__index=_G})
env.require = function() end
local function base()
    local class = {}
    function class:derive()
        local derived = {}
        derived.__index = derived
        return setmetatable(derived, {__index=self})
    end
    return class
end
env.ISPanel, env.ISPanelJoypad, env.ISBaseTimedAction, env.ISBaseObject = base(), base(), base(), base()
env.ISInventoryPage = {}
env.UIFont = {Small=1}
env.getTextManager = function() return {getFontHeight=function() return 10 end} end
env.Events = {OnGameStart={Add=function() end}, OnPressWalkTo={Add=function() end},
    OnTick={Add=function() end}}
for _, name in ipairs({"ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
        "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState"}) do
    local state = {}
    env[name] = {instance=function() return state end}
end
local function loadNative(name)
    local chunk, message = loadfile(path .. "/" .. name)
    assert(chunk, "configured native source unavailable: " .. name .. ": " .. tostring(message))
    setfenv(chunk, env)
    chunk()
end
loadNative("shared/TimedActions/ISBaseTimedAction.lua")
loadNative("client/Hotbar/ISHotbar.lua")
loadNative("client/ISUI/ISContextMenu.lua")
loadNative("client/ISUI/ISWorldObjectContextMenu.lua")
loadNative("client/TimedActions/ISTimedActionQueue.lua")
loadNative("client/TimedActions/ISInventoryTransferAction.lua")
loadNative("shared/TimedActions/ISWashClothing.lua")
loadNative("shared/TimedActions/ISWaitWhileGettingUp.lua")
loadNative("shared/TimedActions/ISAddFluidFromItemAction.lua")
expect(type(env.ISHotbar.doMenu) == "function" and type(env.ISHotbar.onKeyKeepPressed) == "function",
    "installed native hotbar menus load")
expect(type(env.ISContextMenu.addGetUpOption) == "function" and type(env.ISWorldObjectContextMenu.onWashClothing) == "function",
    "installed native context and wash callbacks load")
expect(type(env.ISInventoryTransferAction.setOnComplete) == "function"
    and type(env.ISTimedActionQueue.add) == "function"
    and type(env.ISWashClothing.GetRequiredWater) == "function"
    and type(env.ISAddFluidFromItemAction.isValid) == "function", "installed native action APIs load")

local rootItem = {
    getAttachmentType=function() return "Blade" end, getAttachedSlot=function() return -1 end,
    isBroken=function() return false end, getDisplayName=function() return "Root" end,
}
local list = {size=function() return 1 end, get=function(_, index) if index == 0 then return rootItem end end}
local player = {getInventory=function() return {getItems=function() return list end} end}
local context = {options={}}
function context:addOption(name, target, callback, ...)
    local option = {name=name, target=target, onSelect=callback}
    self.options[#self.options + 1] = option
    return option
end
function context:getNew()
    local child = {options={}}
    child.addOption = context.addOption
    return child
end
function context:addSubMenu(option, child) option.child = child end
env.ISContextMenu.get = function() return context end
env.UIManager = {getSpeedControls=function() return {getCurrentGameSpeed=function() return 1 end} end}
env.getMouseX, env.getMouseY = function() return 0 end, function() return 0 end
env.getText = function(key) return key end
local hotbar = {chr=player, playerNum=0, attachedItems={}, replacements={},
    availableSlot={{def={attachments={Blade="Model"}}}}}
env.ISHotbar.doMenu(hotbar, 1)
expect(#context.options == 1 and context.options[1].child.options[1].itemForTexture == rootItem,
    "native mouse menu preserves direct root inventory candidate")

env.instanceof = function() return false end
env.Math = {ceil=math.ceil}
env.sendRemoveItemFromContainer = function() end
env.sendAddItemToContainer = function() end
env.syncVisuals = function() end
local cleanTypes = {"Base.Bandage", "Base.RippedSheets", "Base.DenimStrips", "Base.LeatherStrips"}
local scripts = io.open(path:gsub("/lua/?$", "") .. "/scripts/generated/items/normal.txt", "r")
if scripts then
    local definitions = scripts:read("*a")
    scripts:close()
    for _, mapping in ipairs({
        {"BandageDirty", "Base.Bandage"}, {"RippedSheetsDirty", "Base.RippedSheets"},
        {"DenimStripsDirty", "Base.DenimStrips"}, {"LeatherStripsDirty", "Base.LeatherStrips"},
    }) do
        local block = definitions:match("item%s+" .. mapping[1] .. "%s*{([^}]*)}")
        expect(block and block:find("base:canbewashed", 1, true)
            and block:find("ItemAfterCleaning%s*=%s*" .. mapping[2]:gsub("%.", "%%.")),
            "installed item definition has expected washable tag and clean result: " .. mapping[1])
    end
else
    print("SKIP equipped action script mappings: installed item definitions unavailable")
end
for _, cleanType in ipairs(cleanTypes) do
    local added, favorite, spent
    local inventory = {
        Remove=function() end,
        AddItem=function(_, fullType)
            added = fullType
            return {setFavorite=function(_, value) favorite=value end}
        end,
    }
    local character = {
        getInventory=function() return inventory end,
        updateHandEquips=function() end,
        isPrimaryHandItem=function() return false end,
        isSecondaryHandItem=function() return false end,
    }
    local dirty = {
        getBloodLevel=function() return 0 end,
        getItemAfterCleaning=function() return cleanType end,
        isFavorite=function() return true end,
        setBloodLevel=function() end,
    }
    local sink = {useFluid=function(_, water) spent=water end}
    local action = {item=dirty, character=character, sink=sink}
    expect(env.ISWashClothing.complete(action) and added == cleanType and favorite == true and spent == 4,
        "native cleaning creates expected item, preserves favorite and uses water: " .. cleanType)
end

local function zeroList(values)
    return {size=function() return #values end, get=function(_, index) return values[index + 1] end}
end
local packedRoot, packedSource = {}, {}
local packed = {owner=packedSource}
function packed:getContainer() return self.owner end
function packed:getAttachmentType() return "Blade" end
function packed:getAttachedSlot() return -1 end
function packed:isBroken() return false end
function packed:getDisplayName() return "Packed" end
function packed:getTex() return "packed texture" end
local bag = {class="InventoryContainer"}
function bag:getContainer() return packedRoot end
function bag:getInventory() return packedSource end
function bag:getAttachmentType() return nil end
function bag:getDisplayName() return "Bag" end
function packedSource:getContainingItem() return bag end
function packedSource:getItems() return zeroList({packed}) end
function packedRoot:getItems() return zeroList({rootItem, bag}) end
rootItem.getContainer = function() return packedRoot end
player.getInventory = function() return packedRoot end
player.getPlayerNum = function() return 0 end
player.isEquipped = function(_, value) return value == bag end
player.isDead = function() return false end
player.isAttacking = function() return false end
env.instanceof = function(value, class) return value ~= nil and value.class == class end
env.isClient, env.isServer = function() return false end, function() return false end
env.getSpecificPlayer = function() return player end
env.getPlayerHotbar = function() return hotbar end
env.getPlayerContextMenu = function() return context end
function context:getSubMenu(id) return id end
context.addSubMenu = function(_, option, child) option.subOption=child end
context.removeOptionByName = function() end
context.options = {}
hotbar.availableSlot[1].slotType = "Back"
hotbar.availableSlot[1].def.name = "Back"
function hotbar:isItemAttached() return false end
function hotbar:canBeAttached(slot, selected) return env.ISHotbar.canBeAttached(self, slot, selected) end
local Loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
Loader.install(env, env.require)
local extension = env.require("modelus-core/EquippedHotbarActions")
expect(extension.install(), "native hotbar wrapper installs")
env.ISHotbar.doMenu(hotbar, 1)
expect(#context.options == 1 and #context.options[1].subOption.options == 2
    and context.options[1].subOption.options[2].itemForTexture == packed,
    "native mouse attach submenu retains root item and adds direct packed item")
rootItem.getCondition = function() return 1 end
rootItem.getTex = function() return "root texture" end
bag.getCondition = function() return 1 end
local radial = {slices={}}
function radial:clear() self.slices = {} end
function radial:isReallyVisible() return false end
function radial:addSlice(name, texture, callback, ...)
    self.slices[#self.slices + 1] = {name=name, texture=texture, callback=callback, args={...}}
end
function radial:setX() end
function radial:setY() end
function radial:getWidth() return 100 end
function radial:getHeight() return 100 end
function radial:addToUIManager() self.opened=true end
function hotbar:getSlotForKey() return 1 end
hotbar.keyPressedMS = 0
env.getPlayerRadialMenu = function() return radial end
env.getTimestampMs = function() return 1000 end
env.getPlayerScreenLeft, env.getPlayerScreenTop = function() return 0 end, function() return 0 end
env.getPlayerScreenWidth, env.getPlayerScreenHeight = function() return 800 end, function() return 600 end
env.JoypadState = {players={}}
env.ISHotbar.onKeyKeepPressed(1)
expect(radial.opened and #radial.slices == 2 and radial.slices[1].texture == "root texture"
    and radial.slices[2].texture == "packed texture",
    "native hold-key radial opens and retains root slice before packed slice")
local openedSlices = radial.slices
env.UIManager.getSpeedControls = function() return {getCurrentGameSpeed=function() return 0 end} end
env.ISHotbar.onKeyKeepPressed(1)
expect(radial.slices == openedSlices and #radial.slices == 2, "paused native hotkey does not append slices")
env.UIManager.getSpeedControls = function() return {getCurrentGameSpeed=function() return 1 end} end
local current = {_isAddingActions=true, _numAddedActions=0}
local later = {character=player}
local nativeQueue = setmetatable({queue={current, later}}, {__index=env.ISTimedActionQueue})
env.ISTimedActionQueue.queues[player] = nativeQueue
local successor = {character=player}
expect(env.ISTimedActionQueue.add(successor) == nativeQueue
    and nativeQueue.queue[2] == successor and nativeQueue.queue[3] == later,
    "native queue inserts continuation before unrelated work while action scope is active")

player.isAsleep = function() return false end
player.hasTrait = function() return false end
player.isWearingAwkwardGloves = function() return false end
player.isTimedActionInstant = function() return false end
player.setIsFarming = function() end
player.setMetabolicTarget = function() end
env.CharacterTrait = {DEXTROUS=1, ALL_THUMBS=2, DESENSITIZED=3, HEMOPHOBIC=4, COWARDLY=5, BRAVE=6}
env.Metabolics = {LightWork=1}
env.ISLogSystem = {logAction=function() end}
env.getTimestampMs = function() return 0 end
local jobDelta = setmetatable({}, {__mode="k"})
local function setProgress(self, value) jobDelta[self] = value or 0 end
local function getProgress(self) return jobDelta[self] or 0 end
local function makeActionDouble()
    return {
        stopTimedActionAnim=function() end,
        setLoopedAction=function() end,
        getJobDelta=function() return 0.3 end,
        setTime=function() end,
    }
end
for _, container in ipairs({packedRoot, packedSource}) do
    function container:isInCharacterInventory() return true end
    function container:getType() return "inventory" end
    function container:isVehicleSeat() return false end
    function container:isExistYet() return true end
    function container:getParent() return nil end
    function container:contains(selected) return selected.owner == self end
    function container:hasRoomFor() return true end
    function container:isRemoveItemAllowed() return true end
    function container:isItemAllowed() return true end
    function container:isInside() return false end
    function container:setDrawDirty() end
    function container:setHasBeenLooted() end
end
packed.getActualWeight = function() return 1 end
packed.isFavorite = function() return false end
packed.getFullType = function() return "Base.Packed" end
packed.getIsCraftingConsumed = function() return false end
packed.setJobDelta = setProgress
packed.getJobDelta = getProgress
rootItem.setJobDelta = setProgress
rootItem.getJobDelta = getProgress
local sourceItems, rootItems = {packed}, {rootItem, bag}
packedSource.getItems = function() return zeroList(sourceItems) end
packedRoot.getItems = function() return zeroList(rootItems) end
env.ISTransferAction = {transferItem=function(_, character, selected, source, destination)
    expect(character == player and source == packedSource and destination == packedRoot,
        "native transfer receives exact source and destination")
    sourceItems, rootItems, selected.owner = {}, {rootItem, bag, selected}, destination
    return selected
end}
local transfers = env.require("modelus-core/InventoryTransfers")
nativeQueue.queue = {later}
nativeQueue.addToQueue = function(self, value) table.insert(self.queue, value) end
nativeQueue.onCompleted = function(self, value)
    expect(self.queue[1] == value, "native completion sees transfer at queue head")
    table.remove(self.queue, 1)
end
local ran = 0
expect(transfers.runEquippedAction(player, {item=packed, bag=bag, source=packedSource},
    function() return true end, function()
        ran = ran + 1
        env.ISTimedActionQueue.add(successor)
    end), "native guarded transfer is admitted")
local transfer = nativeQueue.queue[2]
nativeQueue.queue = {transfer, later}
transfer.action = makeActionDouble()
transfer.getNotFullFloorSquare = function() return nil end
transfer.playSourceContainerCloseSound = function() end
transfer.playDestContainerCloseSound = function() end
transfer.playTransferCompleteSound = function() end
transfer:perform()
expect(ran == 1 and packed.owner == packedRoot and nativeQueue.queue[1] == successor
    and nativeQueue.queue[2] == later, "native transfer completes before inserted successor and later work")

local function resetNative()
    sourceItems, rootItems, packed.owner = {packed}, {rootItem, bag}, packedSource
    setProgress(packed, 0)
    setProgress(rootItem, 0)
    nativeQueue.queue = {later}
end
local function completeNativeTransfer()
    local selected = nativeQueue.queue[2]
    expect(selected ~= nil, "native option queues a guarded transfer")
    nativeQueue.queue = {selected, later}
    selected.action = makeActionDouble()
    selected.getNotFullFloorSquare = function() return nil end
    selected.playSourceContainerCloseSound = function() end
    selected.playDestContainerCloseSound = function() end
    selected.playTransferCompleteSound = function() end
    selected:update()
    selected:update()
    selected:perform()
    return selected
end
local attached
hotbar.attachItem = function(_, selected, model, index, definition, animate)
    attached = {selected, model, index, definition, animate}
end
resetNative()
local leaf = context.options[1].subOption.options[2]
leaf.onSelect(leaf.target)
completeNativeTransfer()
expect(attached and attached[1] == packed and attached[2] == "Model" and attached[3] == 1,
    "native mouse leaf invokes attachment after native transfer")
resetNative()
attached = nil
local packedSlice = radial.slices[2]
packedSlice.callback((unpack or table.unpack)(packedSlice.args))
completeNativeTransfer()
expect(attached and attached[1] == packed, "native radial leaf invokes attachment after native transfer")

resetNative()
local oldOccupant = {}
hotbar.attachedItems[1] = oldOccupant
attached = nil
leaf.onSelect(leaf.target)
expect(#nativeQueue.queue == 1 and not attached and hotbar.attachedItems[1] == oldOccupant,
    "changed native hotbar occupant blocks stale leaf without detachment")
hotbar.attachedItems[1] = nil

local fluid = {canPlayerEmpty=function() return true end, getAmount=function() return 4 end}
packed.canStoreWater = function() return true end
packed.getFluidContainer = function() return fluid end
player.getPrimaryHandItem = function() return nil end
env.luautils = {walkAdjObject=function() return true end}
env.ISWorldObjectContextMenu.equip = function() end
local fluidTarget = {canTransferFluidFrom=function(_, source) return source == fluid end,
    getFluidCapacity=function() return 10 end, getFluidAmount=function() return 2 end}
nativeQueue.queue = {later}
env.ISWorldObjectContextMenu.onAddFluidFromItem({}, fluidTarget, packed, player)
expect(#nativeQueue.queue == 2 and nativeQueue.queue[2].itemFrom == packed
    and nativeQueue.queue[2].objectTo == fluidTarget and nativeQueue.queue[2].addUnits == 4,
    "native fluid callback submits its timed action with exact item and target")

packed.getBloodLevel = function() return 1 end
packedRoot.getSoapList = function() return nil end
player.isTimedActionInstant = function() return true end
local sink = {}
resetNative()
expect(transfers.runEquippedAction(player, {item=packed, bag=bag, source=packedSource}, function() return true end,
    function() env.ISWorldObjectContextMenu.onWashClothing(player, sink, nil, nil, packed) end),
    "native wash sequence accepts packed origin")
completeNativeTransfer()
expect(nativeQueue.queue[1].item == packed and nativeQueue.queue[1].sink == sink
    and nativeQueue.queue[2] == later, "native wash action is inserted immediately after native transfer")
resetNative()
expect(transfers.runEquippedAction(player, {item=packed, bag=bag, source=packedSource}, function() return true end,
    function() env.ISWorldObjectContextMenu.onAddFluidFromItem({}, fluidTarget, packed, player) end),
    "native fluid sequence accepts packed origin")
completeNativeTransfer()
expect(nativeQueue.queue[1].itemFrom == packed and nativeQueue.queue[1].objectTo == fluidTarget
    and nativeQueue.queue[2] == later, "native fluid action is inserted immediately after native transfer")
resetNative()
packedRoot.hasRoomFor = function() return false end
expect(not transfers.runEquippedAction(player, {item=packed, bag=bag, source=packedSource},
    function() return true end, function() error("full inventory must not continue") end)
    and #nativeQueue.queue == 1, "native capacity check rejects transfer before queue admission")
packedRoot.hasRoomFor = function() return true end
resetNative()
expect(transfers.runEquippedAction(player, {item=packed, bag=bag, source=packedSource},
    function() return true end, function() error("stale source must not continue") end),
    "native stale origin case is admitted")
local staleTransfer = nativeQueue.queue[2]
sourceItems, packed.owner = {}, {}
nativeQueue.queue = {staleTransfer, later}
staleTransfer.action = {stopTimedActionAnim=function() end, setLoopedAction=function() end, setTime=function() end}
staleTransfer.playSourceContainerCloseSound = function() end
staleTransfer.playDestContainerCloseSound = function() end
staleTransfer:perform()
expect(staleTransfer.modelusSkipped and packed.owner ~= packedRoot and nativeQueue.queue[1] == later,
    "native stale origin skips transfer and continuation")

local menuSequence, menuTable = 0, {}
local function worldMenu()
    local menu = {options={}, player=0}
    menu.addGetUpOption = env.ISContextMenu.addGetUpOption
    menu.onGetUpAndThen = env.ISContextMenu.onGetUpAndThen
    menu.onMouseUp = env.ISContextMenu.onMouseUp
    menu.getScrollHeight = function() return 100 end
    menu.getScrollAreaHeight = function() return 100 end
    menu.getIsVisible = function() return true end
    menu.closeAll = function() end
    function menu:addOption(name, selected, callback, ...)
        local option = {name=name, target=selected, onSelect=callback}
        local args = {...}
        for index = 1, select("#", ...) do option["param" .. index] = args[index] end
        self.options[#self.options + 1] = option
        return option
    end
    function menu:getNew()
        local result = worldMenu()
        menuSequence = menuSequence + 1
        result.id = menuSequence
        menuTable[result.id] = result
        return result
    end
    function menu:getSubMenu(id) return menuTable[id] end
    function menu:addSubMenu(option, child) option.subOption = child.id end
    return menu
end
local function clickMenuOption(menu, targetOption)
    local index
    for i, option in ipairs(menu.options) do
        if option == targetOption then index = i; break end
    end
    assert(index ~= nil, "context menu option must exist before click")
    menu.mouseOver = index
    menu:onMouseUp(0, 0)
end
resetNative()
local building = {}
local square = {getBuilding=function() return building end}
player.getBuilding = function() return building end
env.ItemTag = {CAN_BE_WASHED="wash", BREAK_WHEN_WET="wet"}
packed.getCategory = function() return "Weapon" end
packed.hasTag = function() return false end
packed.hasBlood = function() return true end
setProgress(packed, 0)
sink.getSquare = function() return square end
sink.getObjectIndex = function() return 0 end
sink.hasWater = function() return true end
sink.getFluidAmount = function() return 10 end
env.ISWorldObjectContextMenu.fetchVars = {storeWater={sink}, fluidcontainer={}}
local outer, waterMenu = worldMenu(), nil
waterMenu = outer:getNew()
outer:addSubMenu(outer:addOption("water"), waterMenu)
waterMenu:addGetUpOption("drink", player, env.ISWorldObjectContextMenu.onDrink, sink)
local worldAdapter = env.require("modelus-core/EquippedWorldItemActions")
worldAdapter.onFill(0, outer, {}, false)
local washMenu = waterMenu:getSubMenu(waterMenu.options[2].subOption)
local washGroup = washMenu
local washLeaf = washGroup.options[1]
expect(washLeaf.onSelect == washGroup.onGetUpAndThen and washLeaf.itemForTexture == packed,
    "recorded native water menu receives a native get-up leaf")
washLeaf.param1(washLeaf.param2)
completeNativeTransfer()
expect(nativeQueue.queue[1].item == packed and nativeQueue.queue[1].sink == sink,
    "native-bound wash leaf dispatches native wash after native transfer")

-- Exercise native get-up, sequential guarded transfers, and the real batch callback.
resetNative()
local packedSecond = {owner=packedSource}
setmetatable(packedSecond, {__index=packed})
packed.getCategory = function() return "Misc" end
packed.hasTag = function(_, tag) return tag == env.ItemTag.CAN_BE_WASHED end
bag.hasTag = function() return false end
rootItem.hasTag = function(_, tag) return tag == env.ItemTag.CAN_BE_WASHED end
setProgress(rootItem, 0)
setProgress(packedSecond, 0)
rootItem.getBloodLevel = function() return 1 end
sourceItems = {packed, packedSecond}
packedRoot.getSoapList = function() return zeroList({}) end
sink.getFluidAmount = function() return 30 end
env.ISWorldObjectContextMenu.addToolTip = function() return {} end
local nativeWash, dispatches = env.ISWorldObjectContextMenu.onWashClothing, 0
env.ISWorldObjectContextMenu.onWashClothing = function(...)
    dispatches = dispatches + 1
    return nativeWash(...)
end
player.getTimedActionToRetrigger = function() return nil end
player.setTimedActionToRetrigger = function() end
local nativeTransferItem = env.ISTransferAction.transferItem
env.ISTransferAction.transferItem = function(_, _, selected, source, destination)
    for i, value in ipairs(sourceItems) do
        if value == selected then table.remove(sourceItems, i); break end
    end
    rootItems[#rootItems + 1], selected.owner = selected, destination
    return selected
end
outer = worldMenu()
waterMenu = outer:getNew()
outer:addSubMenu(outer:addOption("water"), waterMenu)
waterMenu:addGetUpOption("drink", player, env.ISWorldObjectContextMenu.onDrink, sink)
local existingWash = waterMenu:getNew()
waterMenu:addSubMenu(waterMenu:addOption("ContextMenu_Wash"), existingWash)
local nativeRow = existingWash:addGetUpOption("ContextMenu_WashAllBandage", player,
    env.ISWorldObjectContextMenu.onWashClothing, sink, packedRoot:getSoapList(nil, true), {rootItem}, nil)
worldAdapter.onFill(0, outer, {}, false)
washMenu = waterMenu:getSubMenu(waterMenu.options[2].subOption)
local all = washMenu.options[1]
expect(all == nativeRow and all.name == "ContextMenu_WashAllBandage",
    "Java-shaped native aggregate row is reused in place")
sink.getFluidAmount = function() return 1 end
nativeQueue.queue = {}
clickMenuOption(washMenu, all)
nativeQueue.queue[1]:perform()
expect(#nativeQueue.queue == 0 and dispatches == 0, "insufficient aggregate water starts no transfer")
sink.getFluidAmount = function() return 30 end
nativeQueue.queue = {}
clickMenuOption(washMenu, all)
local wait = nativeQueue.queue[1]
expect(wait and wait.onCompleteFunc == all.param1, "native option queues the real get-up action")
wait:perform()
expect(#nativeQueue.queue == 1 and nativeQueue.queue[1].item == packed,
    "get-up continuation queues only the first transfer")
nativeQueue.queue[2] = later
local function finishHead()
    local selected = nativeQueue.queue[1]
    selected.action = makeActionDouble()
    selected.getNotFullFloorSquare = function() return nil end
    selected.playSourceContainerCloseSound = function() end
    selected.playDestContainerCloseSound = function() end
    selected.playTransferCompleteSound = function() end
    selected:update()
    selected:update()
    selected:perform()
    return selected
end
local firstTransfer = finishHead()
expect(firstTransfer.modelusSkipped == nil and packed.owner == packedRoot
    and nativeQueue.queue[1].item == packedSecond and nativeQueue.queue[2] == later,
    "native insertion completes first transfer with progress and runs second transfer before competing work")
local secondTransfer = finishHead()
expect(secondTransfer.modelusSkipped == nil and packedSecond.owner == packedRoot,
    "second aggregate transfer completes with in-flight progress")
expect(nativeQueue.queue[1].item == rootItem and nativeQueue.queue[2].item == packed
    and nativeQueue.queue[3].item == packedSecond and nativeQueue.queue[4] == later and dispatches == 1,
    "one native aggregate dispatch queues all three washes after both transfers")
expect(nativeQueue.queue[1].noSoap and nativeQueue.queue[2].noSoap and nativeQueue.queue[3].noSoap,
    "empty native soap list produces no-soap wash actions")
sink.getFluidAmount = function() return 0 end
expect(not nativeQueue.queue[1]:isValid(), "native wash rechecks water after batch handoff")
sink.getFluidAmount = function() return 30 end
sourceItems, rootItems, packed.owner, packedSecond.owner = {packed, packedSecond}, {rootItem, bag}, packedSource, packedSource
setProgress(packed, 0)
setProgress(packedSecond, 0)
nativeQueue.queue, dispatches = {}, 0
packedRoot.hasRoomFor = function() return false end
clickMenuOption(washMenu, all)
nativeQueue.queue[1]:perform()
expect(#nativeQueue.queue == 0 and dispatches == 0, "native capacity refusal admits no aggregate transfer")
packedRoot.hasRoomFor = function() return true end
clickMenuOption(washMenu, all)
nativeQueue.queue[1]:perform()
expect(#nativeQueue.queue == 1 and nativeQueue.queue[1].item == packed,
    "native batch admits a transfer before cancellation")
nativeQueue.queue = {}
expect(dispatches == 0 and packed.owner == packedSource and packedSecond.owner == packedSource,
    "cancelled native transfer produces no aggregate dispatch")

-- Exercise the individual Wash row for a packed dirty bandage (non-clothing CAN_BE_WASHED item).
sourceItems, rootItems, packed.owner = {packed}, {rootItem, bag}, packedSource
setProgress(packed, 0)
setProgress(rootItem, 0)
packed.getCategory = function() return "Normal" end
packed.hasTag = function(_, tag) return tag == env.ItemTag.CAN_BE_WASHED end
rootItem.hasTag = function() return false end
nativeQueue.queue, dispatches = {}, 0
outer = worldMenu()
waterMenu = outer:getNew()
outer:addSubMenu(outer:addOption("water"), waterMenu)
waterMenu:addGetUpOption("drink", player, env.ISWorldObjectContextMenu.onDrink, sink)
existingWash = waterMenu:getNew()
waterMenu:addSubMenu(waterMenu:addOption("ContextMenu_Wash"), existingWash)
worldAdapter.onFill(0, outer, {}, false)
washMenu = waterMenu:getSubMenu(waterMenu.options[2].subOption)
local individualLeaf
for _, option in ipairs(washMenu.options) do
    if option.itemForTexture == packed then individualLeaf = option; break end
end
expect(individualLeaf ~= nil and individualLeaf.onSelect == washMenu.onGetUpAndThen,
    "native wash submenu includes individual get-up leaf for packed dirty bandage")
clickMenuOption(washMenu, individualLeaf)
expect(nativeQueue.queue[1] and nativeQueue.queue[1].onCompleteFunc == individualLeaf.param1,
    "individual wash click via ISContextMenu.onMouseUp queues get-up action")
nativeQueue.queue[1]:perform()
expect(#nativeQueue.queue == 1 and nativeQueue.queue[1].item == packed,
    "individual get-up continuation queues guarded transfer for packed dirty bandage")
nativeQueue.queue[2] = later
local individualTransfer = finishHead()
expect(individualTransfer.modelusSkipped == nil and packed.owner == packedRoot and dispatches == 1
    and nativeQueue.queue[1].item == packed and nativeQueue.queue[1].sink == sink and nativeQueue.queue[2] == later,
    "individual dirty bandage transfer survives update progress and dispatches one wash")

-- Negative assertions: busy foreign item or missing tag stays excluded and aborts if altered mid-flight.
sourceItems, rootItems, packed.owner, packedSecond.owner = {packed, packedSecond}, {rootItem, bag}, packedSource, packedSource
setProgress(packed, 0)
setProgress(packedSecond, 0.25)
packed.hasTag = function(_, tag) return tag == env.ItemTag.CAN_BE_WASHED end
rootItem.hasTag = function(_, tag) return tag == env.ItemTag.CAN_BE_WASHED end
nativeQueue.queue, dispatches = {}, 0
outer = worldMenu()
waterMenu = outer:getNew()
outer:addSubMenu(outer:addOption("water"), waterMenu)
waterMenu:addGetUpOption("drink", player, env.ISWorldObjectContextMenu.onDrink, sink)
existingWash = waterMenu:getNew()
waterMenu:addSubMenu(waterMenu:addOption("ContextMenu_Wash"), existingWash)
nativeRow = existingWash:addGetUpOption("ContextMenu_WashAllBandage", player,
    env.ISWorldObjectContextMenu.onWashClothing, sink, packedRoot:getSoapList(nil, true), {rootItem}, nil)
worldAdapter.onFill(0, outer, {}, false)
expect(#nativeRow.param2.entries == 2
    and nativeRow.param2.entries[1].item ~= packedSecond and nativeRow.param2.entries[2].item ~= packedSecond,
    "pre-busy packed item is excluded from aggregate discovery")

setProgress(packedSecond, 0)
outer = worldMenu()
waterMenu = outer:getNew()
outer:addSubMenu(outer:addOption("water"), waterMenu)
waterMenu:addGetUpOption("drink", player, env.ISWorldObjectContextMenu.onDrink, sink)
existingWash = waterMenu:getNew()
waterMenu:addSubMenu(waterMenu:addOption("ContextMenu_Wash"), existingWash)
nativeRow = existingWash:addGetUpOption("ContextMenu_WashAllBandage", player,
    env.ISWorldObjectContextMenu.onWashClothing, sink, packedRoot:getSoapList(nil, true), {rootItem}, nil)
worldAdapter.onFill(0, outer, {}, false)
washMenu = waterMenu:getSubMenu(waterMenu.options[2].subOption)
clickMenuOption(washMenu, nativeRow)
nativeQueue.queue[1]:perform()
setProgress(packedSecond, 0.25)
nativeQueue.queue[2] = later
local abortedBusy = finishHead()
expect(abortedBusy.modelusSkipped == true and dispatches == 0 and packed.owner == packedSource,
    "aggregate transfer aborts when a non-in-flight entry becomes busy mid-flight")

sourceItems, rootItems, packed.owner, packedSecond.owner = {packed, packedSecond}, {rootItem, bag}, packedSource, packedSource
setProgress(packed, 0)
setProgress(packedSecond, 0)
packedSecond.hasTag = function() return false end
nativeQueue.queue, dispatches = {}, 0
outer = worldMenu()
waterMenu = outer:getNew()
outer:addSubMenu(outer:addOption("water"), waterMenu)
waterMenu:addGetUpOption("drink", player, env.ISWorldObjectContextMenu.onDrink, sink)
existingWash = waterMenu:getNew()
waterMenu:addSubMenu(waterMenu:addOption("ContextMenu_Wash"), existingWash)
nativeRow = existingWash:addGetUpOption("ContextMenu_WashAllBandage", player,
    env.ISWorldObjectContextMenu.onWashClothing, sink, packedRoot:getSoapList(nil, true), {rootItem}, nil)
worldAdapter.onFill(0, outer, {}, false)
expect(#nativeRow.param2.entries == 2
    and nativeRow.param2.entries[1].item ~= packedSecond and nativeRow.param2.entries[2].item ~= packedSecond,
    "item missing CAN_BE_WASHED tag is excluded from aggregate discovery")
packedSecond.hasTag = nil
env.ISWorldObjectContextMenu.onWashClothing = nativeWash
env.ISTransferAction.transferItem = nativeTransferItem
packed.hasTag = function() return false end
packedRoot.getSoapList = function() return nil end
resetNative()
local component = {}
fluidTarget.getSquare = function() return square end
fluidTarget.getObjectIndex = function() return 0 end
fluidTarget.getFluidContainer = function() return component end
fluidTarget.isFluidInputLocked = function() return false end
env.ISWorldObjectContextMenu.fetchVars = {storeWater={}, fluidcontainer={fluidTarget}}
outer = worldMenu()
local fluidBound = outer:getNew()
outer:addSubMenu(outer:addOption("fluid"), fluidBound)
fluidBound:addOption("info", 0, env.ISWorldObjectContextMenu.onFluidInfo, component)
worldAdapter.onFill(0, outer, {}, false)
local fluidGroup = fluidBound:getSubMenu(fluidBound.options[2].subOption)
local fluidLeaf = fluidGroup.options[1]
fluidLeaf.onSelect(fluidLeaf.target)
completeNativeTransfer()
expect(nativeQueue.queue[1].itemFrom == packed and nativeQueue.queue[1].objectTo == fluidTarget,
    "native-bound fluid leaf dispatches native action after native transfer")

resetNative()
local existing = {getDisplayName=function() return "Existing" end}
hotbar.attachedItems[1] = existing
hotbar.attachItem = env.ISHotbar.attachItem
hotbar.setAttachAnim = function() end
env.ISInventoryPaneContextMenu = {transferIfNeeded=function(character, selected)
    expect(character == player and selected.owner == packedRoot, "native hotbar receives item already in root")
end, createMenu=function() return context end}
env.ISDetachItemHotbar = {new=function(_, character, selected)
    return {character=character, kind="detach", item=selected}
end}
env.ISAttachItemHotbar = {new=function(_, character, selected, model, index, definition)
    return {character=character, kind="attach", item=selected, model=model, index=index, definition=definition}
end}
context.options = {}
env.ISHotbar.doMenu(hotbar, 1)
local attachMenu
for _, option in ipairs(context.options) do
    if option.subOption then attachMenu = option.subOption end
end
local occupiedLeaf = attachMenu.options[#attachMenu.options]
occupiedLeaf.onSelect(occupiedLeaf.target)
expect(hotbar.attachedItems[1] == existing and #nativeQueue.queue == 2,
    "occupied slot remains untouched before transfer completion")
completeNativeTransfer()
expect(nativeQueue.queue[1].kind == "detach" and nativeQueue.queue[1].item == existing
    and nativeQueue.queue[2].kind == "attach" and nativeQueue.queue[2].item == packed
    and nativeQueue.queue[3] == later,
    "native occupied-slot attachment queues detach then attach ahead of unrelated work")
hotbar.attachedItems[1] = nil
return assertions
