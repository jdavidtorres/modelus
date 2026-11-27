local assertions = 0
local function expect(value, message) assertions = assertions + 1; assert(value, message) end
local function list(values) return { size = function() return #values end, get = function(_, index) return values[index + 1] end } end
local events, queued = {}, {}
local player
local nativeCounters = { starts = 0, transfers = 0, stops = 0, init = 0, fills = 0,
    floorGet = 0, floorClear = 0, floorAdd = 0, floorRemove = 0, music = 0, ui = 0 }
events.OnFillInventoryObjectContextMenu = { Add = function(fn) events.OnFillInventoryObjectContextMenu.callback = fn end }
events.OnPlayerUpdate = { Add = function(fn) events.OnPlayerUpdate.callback = fn end }
local function container(items)
    local value = { items = items or {}, explored = true }
function value:getItems() return list(self.items) end
    function value:contains(item) for _, entry in ipairs(self.items) do if entry == item then return true end end return false end
    function value:isInCharacterInventory(actor) assert(actor == player, "ownership receives exact player"); return self.owned == true end
    function value:getOutermostContainer() return self end
    function value:isLockedToCharacter(actor) assert(self == value and actor == player, "lock predicate receiver/player are exact"); return self.locked == true end
    function value:isRemoveItemAllowed() return self.removable ~= false end
    function value:getContainingItem() return self.parentItem end
    function value:isExplored() return self.explored end
    function value:setExplored(value) self.explored = value end
    function value:removeItemsFromProcessItems() nativeCounters.floorRemove = nativeCounters.floorRemove + 1 end
    function value:clear() self.items = {}; nativeCounters.floorClear = nativeCounters.floorClear + 1 end
    function value:AddItem(item) self.items[#self.items + 1] = item; nativeCounters.floorAdd = nativeCounters.floorAdd + 1 end
    return value
end
local inventory = container({})
local square
inventory.allowed, inventory.room = true, true
function inventory:isItemAllowed() return self.allowed end
function inventory:hasRoomFor() return self.room end
local function newItem(fullType, flags)
    local value = { fullType = fullType, flags = flags or {} }
    function value:getFullType() return self.fullType end
    function value:getContainer() return self.container end
    function value:isInPlayerInventory() return self.flags.owned == true end
    function value:isEquipped() return self.flags.equipped == true end
    function value:isUnwanted() return self.flags.unwanted == true end
    function value:isBroken() return self.flags.broken == true end
    function value:isRotten() return self.flags.rotten == true end
    function value:getInventory() return self.inventory end
    return value
end
player = { inventory = inventory, modData = {}, num = 0 }
function player:getInventory() return self.inventory end
function player:getModData() return self.modData end
function player:getPlayerNum() return self.num end
function player:getX() return 0 end
function player:getY() return 0 end
function player:getZ() return 0 end
function player:getCurrentSquare() return square end
function player:isDead() return self.dead == true end
function player:isGhostMode() return self.ghost == true end
function player:getVehicle() return self.vehicle end
function player:isPlayerMoving() return self.moving == true end
function player:isAttacking() return self.attacking == true end
function player:isStrafing() return self.strafing == true end
function player:triggerMusicIntensityEvent() nativeCounters.music = nativeCounters.music + 1 end
local root = container({})
square = { objects = {}, moving = {}, world = {} }
local neighborSquare = { objects = {}, statics = {}, world = {} }
local cell = {}
function cell:getGridSquare(x, y, z)
    if z ~= 0 then return nil end
    if x == 0 and y == 0 then return square end
    if x == 1 and y == 0 then return neighborSquare end
    return nil
end
function square:getCell() return cell end
function square:canReachTo(other) return other.reachable ~= false end
function square:getObjects() return list(self.objects) end
function square:getMovingObjects() return list(self.moving) end
function square:getWorldObjects() return list(self.world) end
function square:getStaticMovingObjects() return list(self.statics or {}) end
function square:getVehicleContainer() return self.vehicle end
function neighborSquare:getObjects() return list(self.objects) end
function neighborSquare:getStaticMovingObjects() return list(self.statics) end
function neighborSquare:getWorldObjects() return list(self.world) end
function neighborSquare:getVehicleContainer() return self.vehicle end
function neighborSquare:canReachTo(other) return other.reachable ~= false end
local world = { getItem = function() return nil end }
local discoverableRoots = { root }
local rootObject = { getContainerCount = function() return #discoverableRoots end,
    getContainerByIndex = function(_, index) return discoverableRoots[index + 1] end }
square.objects = { rootObject }
local nativePage = { floorContainer = {} }
function nativePage.GetFloorContainer(num)
    nativeCounters.floorGet = nativeCounters.floorGet + 1
    if not nativePage.floorContainer[num + 1] then nativePage.floorContainer[num + 1] = container({}) end
    return nativePage.floorContainer[num + 1]
end
function nativePage.checkExplored(_, target, character)
    nativeCounters.init = nativeCounters.init + 1
    if not target:isExplored() then
        nativeCounters.fills = nativeCounters.fills + 1
        target.items = target.generatedItems or {}
        for _, item in ipairs(target.items) do item.container = target end
        target:setExplored(true)
        character:triggerMusicIntensityEvent("SearchNewContainer")
    end
end
local base = {}
function base:derive() local class = {}; class.__index = class; base.derived = class; return setmetatable(class, { __index = self }) end
function base:new(character, item, source, destination)
    return setmetatable({ character = character, item = item, srcContainer = source, destContainer = destination }, self)
end
function base:isValid() return self.nativeValid ~= false and self.srcContainer:contains(self.item) end
function base:start() nativeCounters.starts = nativeCounters.starts + 1; self.didStart = true end
function base:transferItem(item)
    nativeCounters.transfers = nativeCounters.transfers + 1
    for index, current in ipairs(self.srcContainer.items) do if current == item then table.remove(self.srcContainer.items, index); break end end
    item.container = self.destContainer
    self.destContainer.items[#self.destContainer.items + 1] = item
    self.didTransfer = true
end
function base:perform()
    if self:isValid() then self:transferItem(self.item) else self:forceStop() end
end
function base:stop() self.didNativeStop = true end
function base:forceStop() nativeCounters.stops = nativeCounters.stops + 1; self.stopped = true end
function base:canMergeAction() return true end
local queueBusy = false
local queue = { add = function(action)
        assert(action.modelusExpectedItem == action.item and action.modelusExpectedSource == action.srcContainer
            and action.modelusExpectedRoot, "captured identity/source/root exist before queue insertion")
        queued[#queued + 1] = action
    end,
    isPlayerDoingAction = function() return queueBusy end }
local policyEnv = setmetatable({}, { __index = _G })
local policy = assert(loadfile("mods/modelus/common/media/lua/shared/auto-loot/AutoLootPolicy.lua")); setfenv(policy, policyEnv); policy()
local diagnosticEnv = setmetatable({}, { __index = _G })
local diagnosticChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-loot/AutoLootDiagnostics.lua")); setfenv(diagnosticChunk, diagnosticEnv); diagnosticChunk()
local sourceEnv = setmetatable({ require = function() end, ISInventoryPage = nativePage,
    ModelusAutoLootDiagnostics = diagnosticEnv.ModelusAutoLootDiagnostics,
    isClient = function() return false end, print = function() end }, { __index = _G })
local sourceChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua")); setfenv(sourceChunk, sourceEnv); sourceChunk()
local selectedItem
local selectedRows
local env = setmetatable({ require = function() end, ModelusAutoLootSources = sourceEnv.ModelusAutoLootSources,
    ModelusAutoLootDiagnostics = diagnosticEnv.ModelusAutoLootDiagnostics,
    ModelusAutoLootPolicy = policyEnv.ModelusAutoLootPolicy, Events = events, ISInventoryPage = nativePage,
    ISInventoryTransferAction = base, ISTimedActionQueue = queue, isClient = function() return false end,
    instanceof = function(value, class) return class == "IsoObject" and value == rootObject
        or class == "Food" and value.flags.food
        or class == "InventoryContainer" and value.inventory ~= nil
        or class == "InventoryItem" and value.fullType ~= nil end,
    getPlayerInventory = function(playerNum)
        if playerNum ~= 0 then return nil end
        return { isVisible = function() return true end,
            inventoryPane = { selected = selectedRows or (selectedItem and { selectedItem } or nil) } }
    end, print = function() end,
    ISInventoryPaneContextMenu = { getContainers = function() nativeCounters.ui = nativeCounters.ui + 1; error("UI discovery forbidden") end },
    getPlayerLoot = function() nativeCounters.ui = nativeCounters.ui + 1; error("UI discovery forbidden") end,
    getText = function(value) return value end, getSpecificPlayer = function() return player end }, { __index = _G })
local module = assert(loadfile("mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua")); setfenv(module, env); module()
local auto = env.ModelusAutoLoot
expect(not auto.isPlayerOwnedContainer(player, root) and auto.isPlayerOwnedContainer(player, inventory),
    "cycle-safe compatibility ownership helper distinguishes external root from player inventory")
player.modData.modelusAutoLootAllowlist = "Base.Apple"
expect(auto.isTypeAllowed(player, "Base.Apple") and not auto.isTypeAllowed(player, "Base.Pear"),
    "runtime uses the exact configured full-type allowlist")
expect(auto.toggleTypeAllowed(player, "Base.Pear") and auto.isTypeAllowed(player, "Base.Pear"),
    "allowlist toggle remains persistent")
expect(not auto.toggleTypeAllowed(player, "Base.Pear") and not auto.isTypeAllowed(player, "Base.Pear"),
    "allowlist toggle disables the selected full type")
local contextOption, checked
selectedItem = newItem("Base.Apple")
events.OnFillInventoryObjectContextMenu.callback(0, {
    addOption = function(_, label, _, callback) contextOption = { label = label, callback = callback }; return contextOption end,
    setOptionChecked = function(_, _, value) checked = value end
}, { selectedItem })
expect(contextOption and checked == true and contextOption.label == "ContextMenu_ModelusAutoLootStop Base.Apple",
    "context menu selection state and stop label remain intact")
local function fillContext(rows)
    local option
    events.OnFillInventoryObjectContextMenu.callback(0, {
        addOption = function(_, label, _, callback)
            option = { label = label, callback = callback }
            return option
        end,
        setOptionChecked = function() end,
    }, rows)
    return option
end
selectedRows = { selectedItem, selectedItem }
expect(fillContext({ selectedItem, selectedItem }) ~= nil,
    "real ItemSelection and strict context matching accept duplicate references")
selectedRows = nil
expect(fillContext({ { malformed = true } }) == nil,
    "Auto Loot rejects malformed context rows even though selection resolution ignores rowless rows")
selectedRows = { selectedItem, newItem("Base.Apple") }
expect(fillContext({ selectedItem, selectedRows[2] }) == nil,
    "real ItemSelection rejects multiple distinct references")
selectedRows = nil
contextOption.callback()
expect(not auto.isTypeAllowed(player, "Base.Apple"), "context menu callback toggles the exact saved type")
player.modData.modelusAutoLootAllowlist = "Base.Apple"
selectedItem = nil
local apple = newItem("Base.Apple")
apple.container = root
root.items = { apple }
local bagContents = container({})
local bag = newItem("Base.Bag")
bag.inventory = bagContents
bag.container = root
bagContents.parentItem = bag
local child = newItem("Base.Apple")
child.container = bagContents
bagContents.items = { child }
root.items = { apple, bag }
local candidates = auto.selectCandidates(player, root)
local debugSnapshot = env.ModelusAutoLootSources.collectSnapshot(player, false)
expect(debugSnapshot ~= nil and debugSnapshot.rootSet[root] ~= nil, "fixture discovers physical root")
expect(auto.canCollect(player, apple, root, root), "direct root candidate is eligible")
expect(#candidates == 2 and candidates[1] == apple and candidates[2] == child,
    "direct root items precede eligible contents of an unselected bag: " .. tostring(#candidates))
player.modData.modelusAutoLootAllowlist = "Base.Apple|Base.Bag"
local selectedBagCandidates = auto.selectCandidates(player, root)
expect(selectedBagCandidates[1] == apple and selectedBagCandidates[2] == bag,
    "allowlisted bag remains a candidate before its depth-first children")
player.modData.modelusAutoLootAllowlist = "Base.Apple"
expect(auto.canCollect(player, child, bagContents, root), "nested candidate validates with actual child source and physical root")
expect(auto.canCollect(player, child), "legacy two-argument canCollect derives and validates the actual nested source/root")
expect(not auto.canCollect(player, child, root, root), "caller cannot substitute root as nested candidate source")
expect(not auto.canCollect(player, child, bagContents, bagContents), "caller cannot substitute nested container for captured physical root")
do
    local lootContainers = env.require("modelus-core/LootContainers")
    local namespace = "Modelus.AutoLoot.DisabledV1"
    local data = {}
    function root:getVehiclePart() return nil end
    function root:getParent() return rootObject end
    function root:getType() return "crate" end
    function rootObject:getSquare() return square end
    function rootObject:getObjectIndex() return 0 end
    function rootObject:getContainerIndex(value)
        for index, current in ipairs(discoverableRoots) do if current == value then return index - 1 end end
        return -1
    end
    function rootObject:getModData() return data end
    function rootObject:hasModData() return true end
    expect(lootContainers.writeDisabled(root, namespace, true), "fixture disables native root")
    local reads = 0
    local originalItems = root.getItems
    root.getItems = function(self) reads = reads + 1; return originalItems(self) end
    expect(#auto.selectCandidates(player, root) == 0 and reads == 0, "disabled root is rejected before walking")
    expect(not auto.canCollect(player, apple, root, root) and not auto.canCollect(player, child, bagContents, root),
        "disabled root rejects direct and nested candidates")
    expect(lootContainers.writeDisabled(root, namespace, false) and auto.canCollect(player, child, bagContents, root),
        "reenabling restores nested eligibility")
    root.getItems = originalItems
    root.getVehiclePart, root.getParent, root.getType = nil, nil, nil
end
expect(not auto.canCollect(player, newItem("Base.Apple")), "detached item cannot pass guarded two-argument validation")
for _, flags in ipairs({ { owned = true }, { equipped = true }, { unwanted = true }, { broken = true },
        { food = true, rotten = true } }) do
    local rejected = newItem("Base.Apple", flags)
    rejected.container = root
    root.items[#root.items + 1] = rejected
    expect(not auto.canCollect(player, rejected, root, root), "native eligibility excludes owned/equipped/unwanted/broken/rotten items")
    table.remove(root.items)
end
expect(not auto.canCollect(player, newItem("Base.Pear"), root, root), "unconfigured exact item type stays excluded")
local deep = bagContents
for depth = 1, 6 do
    local nextContainer = container({})
    local nextBag = newItem("Base.Bag"); nextBag.inventory = nextContainer; nextBag.container = deep
    deep.items[#deep.items + 1] = nextBag
    nextContainer.parentItem = nextBag
    local nextItem = newItem("Base.Apple"); nextItem.container = nextContainer
    nextContainer.items = { nextItem }
    deep = nextContainer
end
local traceSnapshot = env.ModelusAutoLootSources.collectSnapshot(player, false)
local traceSource, traceRoot = env.ModelusAutoLootSources.validateCandidate(player, deep.items[1], deep, root, traceSnapshot)
expect(traceSource == deep and traceRoot == root, "deep source trace resolves to discovered root")
expect(auto.canCollect(player, deep.items[1], deep, root), "arbitrarily nested bag candidate passes without fixed depth limit")
local deepRoot = container({})
discoverableRoots[#discoverableRoots + 1] = deepRoot
local deepParent = deepRoot
for depth = 1, 7 do
    local nestedContainer = container({})
    local nestedBag = newItem("Base.Bag"); nestedBag.inventory = nestedContainer; nestedBag.container = deepParent
    nestedContainer.parentItem = nestedBag
    deepParent.items[#deepParent.items + 1] = nestedBag
    deepParent = nestedContainer
end
local deepLeaf = newItem("Base.Apple"); deepLeaf.container = deepParent; deepParent.items = { deepLeaf }
local deepSelection = auto.selectCandidates(player, deepRoot)
expect(#deepSelection == 1 and deepSelection[1] == deepLeaf,
    "depth-first candidate walk reaches the only allowlisted item after seven bag levels")
local orderRoot = container({})
discoverableRoots[#discoverableRoots + 1] = orderRoot
local directFirst, directSecond = newItem("Base.Apple"), newItem("Base.Apple")
directFirst.container, directSecond.container = orderRoot, orderRoot
local bagOneContainer, bagTwoContainer, bagOneDeepContainer = container({}), container({}), container({})
local bagOne, bagTwo = newItem("Base.Bag"), newItem("Base.Bag")
bagOne.inventory, bagTwo.inventory = bagOneContainer, bagTwoContainer
bagOne.container, bagTwo.container = orderRoot, orderRoot
bagOneContainer.parentItem, bagTwoContainer.parentItem = bagOne, bagTwo
local firstChild, nestedBag, deepOrderItem, secondBagChild = newItem("Base.Apple"), newItem("Base.Bag"),
    newItem("Base.Apple"), newItem("Base.Apple")
nestedBag.inventory, nestedBag.container = bagOneDeepContainer, bagOneContainer
bagOneDeepContainer.parentItem = nestedBag
firstChild.container, nestedBag.container = bagOneContainer, bagOneContainer
deepOrderItem.container = bagOneDeepContainer
secondBagChild.container = bagTwoContainer
bagOneContainer.items, bagOneDeepContainer.items = { firstChild, nestedBag }, { deepOrderItem }
bagTwoContainer.items = { secondBagChild }
orderRoot.items = { directFirst, directSecond, bagOne, bagTwo }
local ordered = auto.selectCandidates(player, orderRoot)
expect(#ordered == 5 and ordered[1] == directFirst and ordered[2] == directSecond
    and ordered[3] == firstChild and ordered[4] == deepOrderItem and ordered[5] == secondBagChild,
    "candidate aggregation preserves direct-root order then depth-first bag order within the total cap")
player.modData.modelusAutoLootAllowlist = "Base.Apple"
local action = setmetatable({ character = player, item = child, srcContainer = bagContents,
    destContainer = inventory, modelusExpectedItem = child, modelusExpectedSource = bagContents,
    modelusExpectedRoot = root }, base.derived)
expect(action:isValid(), "captured valid transfer action passes native and mod revalidation")
expect(action:canMergeAction({}) == false, "Auto Loot transfer rejects native batching")
bagContents.locked = true
expect(not action:isValid(), "locked ancestor invalidates queued item")
bagContents.locked = false
bagContents.removable = false
expect(not action:isValid(), "ancestor removal permission is checked for selected item")
bagContents.removable = true
inventory.room = false
expect(not action:isValid(), "destination capacity remains enforced")
inventory.room = true
player.vehicle = {}
expect(not action:isValid(), "player entering vehicle invalidates transfer")
player.vehicle = nil
action:start()
expect(action.didStart == true, "valid action delegates to the native start callback")
local nestedSibling = bagContents.items[2]
action:transferItem(child)
expect(action.didTransfer == true and not bagContents:contains(child) and inventory:contains(child),
    "native transfer mutation moves only the selected nested item from its actual child container")
expect(bagContents.items[1] == nestedSibling and root:contains(bag),
    "native transfer leaves the unselected bag and sibling nested contents unchanged")
local before = #queued
auto._ticks = 59
for _, state in ipairs({ "dead", "vehicle", "moving", "ghost", "busy", "nonzero" }) do
    if state == "vehicle" then player.vehicle = {}
    elseif state == "busy" then queueBusy = true
    elseif state == "nonzero" then player.num = 1
    else player[state] = true end
    local priorQueue = #queued
    events.OnPlayerUpdate.callback(player)
    expect(#queued == priorQueue and auto._ticks == 59, "idle/on-foot gate excludes " .. state)
    if state == "vehicle" then player.vehicle = nil
    elseif state == "busy" then queueBusy = false
    elseif state == "nonzero" then player.num = 0
    else player[state] = false end
end
for _, state in ipairs({ "attacking", "strafing" }) do
    player[state] = true
    expect(not auto.canCollect(player, apple, root, root), "candidate revalidation excludes " .. state)
    player[state] = false
end
auto._ticks = auto.POLL_INTERVAL - 2
events.OnPlayerUpdate.callback(player)
expect(#queued == before, "59th eligible update does not poll")
events.OnPlayerUpdate.callback(player)
expect(#queued == before + 1, "60th eligible update queues at most one native action")
expect(queued[#queued].srcContainer == root and queued[#queued].destContainer == inventory,
    "queued direct action uses native source and destination fields")
expect(nativeCounters.ui == 0, "closed/absent loot UI APIs are never consulted")

local function removeDiscoveredRoot(target)
    for index, current in ipairs(discoverableRoots) do
        if current == target then table.remove(discoverableRoots, index); return end
    end
    for index, current in ipairs(neighborSquare.objects) do
        if current.container == target then table.remove(neighborSquare.objects, index); return end
    end
end

local function freshRaceAction()
    player.dead, player.vehicle, player.moving = false, nil, false
    player.num = 0
    inventory.allowed, inventory.room = true, true
    player.modData.modelusAutoLootAllowlist = "Base.Apple"
    local raceRoot = container({})
    local nested = container({})
    local bag = newItem("Base.Bag"); bag.inventory = nested; bag.container = raceRoot
    nested.parentItem = bag
    local selected = newItem("Base.Apple"); selected.container = nested; nested.items = { selected }
    raceRoot.items = { bag }
    discoverableRoots[#discoverableRoots + 1] = raceRoot
    local action = setmetatable({ character = player, item = selected, srcContainer = nested,
        destContainer = inventory, modelusExpectedItem = selected, modelusExpectedSource = nested,
        modelusExpectedRoot = raceRoot }, base.derived)
    return action, raceRoot, bag, nested, selected
end

local raceMutations = {
    { "bag becomes player-owned", function(_, _, _, nested) nested.owned = true end },
    { "bag moves to another nearby root", function(_, raceRoot, bag, nested)
        local other = container({ bag }); bag.container = other; other.parentItem = nil
        nested.parentItem = bag; discoverableRoots[#discoverableRoots + 1] = other
        raceRoot.items = {}
    end },
    { "bag moves beyond scan range", function(_, raceRoot, bag)
        local distant = container({ bag }); bag.container = distant; raceRoot.items = {}
        neighborSquare.reachable = false
        neighborSquare.objects = { { getContainerCount = function() return 1 end,
            getContainerByIndex = function() return distant end } }
    end },
    { "root moves out of range", function(_, raceRoot) removeDiscoveredRoot(raceRoot) end },
    { "root becomes unreachable", function(_, raceRoot)
        removeDiscoveredRoot(raceRoot)
        neighborSquare.reachable = false
        neighborSquare.objects = { { getContainerCount = function() return 1 end,
            getContainerByIndex = function() return raceRoot end } }
    end },
    { "vehicle part becomes inaccessible", function(_, raceRoot)
        removeDiscoveredRoot(raceRoot)
        local part = { getItemContainer = function() return raceRoot end }
        neighborSquare.vehicle = { getPartCount = function() return 1 end,
            getPartByIndex = function(_, index) return index == 0 and part end,
            canAccessContainer = function(_, index, who) assert(who == player); return false end }
    end },
    { "root disappears", function(_, raceRoot) removeDiscoveredRoot(raceRoot) end },
    { "parent bag removed from root", function(_, raceRoot) raceRoot.items = {} end },
    { "root locks", function(_, raceRoot) raceRoot.locked = true end },
    { "selected item source changes", function(_, _, _, nested, selected)
        local changed = container({ selected }); selected.container = changed
    end },
    { "source membership disappears", function(_, _, _, nested) nested.items = {} end },
    { "ancestor link breaks", function(_, _, _, nested) nested.parentItem = nil end },
    { "ancestor cycle introduced", function(_, raceRoot, bag) raceRoot.parentItem = bag end },
    { "ancestor removal permission denied", function(_, _, bag) bag.container.removable = false end },
    { "child removal permission denied", function(_, _, _, nested) nested.removable = false end },
    { "destination item allowance denied", function() inventory.allowed = false end },
    { "destination capacity disappears", function() inventory.room = false end },
    { "allowlist selection removed", function() player.modData.modelusAutoLootAllowlist = "" end },
    { "player dies", function() player.dead = true end },
    { "player enters vehicle", function() player.vehicle = {} end },
    { "player moves", function() player.moving = true end }
}

for _, phase in ipairs({ "before-start", "after-start" }) do
    for index, row in ipairs(raceMutations) do
        neighborSquare.reachable = true
        neighborSquare.objects = {}
        neighborSquare.vehicle = nil
        local action, raceRoot, bag, nested, selected = freshRaceAction()
        nativeCounters.starts, nativeCounters.transfers, nativeCounters.stops = 0, 0, 0
        if phase == "after-start" then
            action:start()
            expect(action.didStart and nativeCounters.starts == 1, "race fixture begins from valid started action: " .. row[1])
        end
        row[2](action, raceRoot, bag, nested, selected)
        local sourceBefore, destinationBefore = #nested.items, #inventory.items
        if phase == "before-start" then
            action:start()
            expect(nativeCounters.starts == 0 and action.stopped and action.modelusAborted
                and nativeCounters.stops == 1, "pre-start race blocks native start: " .. row[1])
        else
            if index % 2 == 0 then action:perform() else action:transferItem(selected) end
            expect(nativeCounters.transfers == 0 and action.stopped
                and (index % 2 == 0 or action.modelusAborted) and nativeCounters.stops == 1,
                "post-start race blocks native transfer: " .. row[1])
        end
        expect(#nested.items == sourceBefore and #inventory.items == destinationBefore,
            "race leaves source and destination unchanged: " .. phase .. ": " .. row[1])
    end
end

local identityAction, _, _, _, identityItem = freshRaceAction()
identityAction.item = newItem("Base.Pear")
nativeCounters.starts = 0
identityAction:start()
expect(nativeCounters.starts == 0 and identityAction.stopped, "replaced action item cannot start")
identityAction, _, _, _, identityItem = freshRaceAction()
identityAction:start()
local unexpectedItem = newItem("Base.Apple")
identityAction:transferItem(unexpectedItem)
expect(nativeCounters.transfers == 0 and identityAction.stopped, "transferItem cannot transfer an uncaptured item identity")
identityAction, _, _, _, identityItem = freshRaceAction()
identityAction:start()
identityAction:stop()
expect(identityAction.didNativeStop == true, "native stop cleanup remains inherited")

local nativeDenied, _, _, _, nativeDeniedItem = freshRaceAction()
nativeDenied.nativeValid = false
expect(not nativeDenied:isValid(), "native base isValid rejection is retained after mod guards accept")

do
    local storage = {}
    local lootContainers = env.require("modelus-core/LootContainers")
    function rootObject:getSquare() return square end
    function rootObject:getObjectIndex() return 0 end
    function rootObject:getContainerIndex(value)
        for index, current in ipairs(discoverableRoots) do if current == value then return index - 1 end end
        return -1
    end
    function rootObject:getModData() return storage end
    function rootObject:hasModData() return true end
    for _, phase in ipairs({ "before-start", "after-start" }) do
        storage = {}
        local action, raceRoot, _, _, item = freshRaceAction()
        function raceRoot:getVehiclePart() return nil end
        function raceRoot:getParent() return rootObject end
        function raceRoot:getType() return "crate" end
        nativeCounters.starts, nativeCounters.transfers, nativeCounters.stops = 0, 0, 0
        if phase == "after-start" then
            action:start()
            expect(nativeCounters.starts == 1, "enabled root delegates native start")
        end
        expect(lootContainers.writeDisabled(raceRoot, "Modelus.AutoLoot.DisabledV1", true), "disable captured root")
        if phase == "before-start" then
            expect(not action:isValid(), "disabled root invalidates queued action")
            action:start()
            expect(nativeCounters.starts == 0, "disabled root suppresses native start")
        else
            action:transferItem(item)
            expect(nativeCounters.transfers == 0, "disabled root suppresses native transfer")
        end
        removeDiscoveredRoot(raceRoot)
    end
end

do
    local originalRoots, originalQueued = discoverableRoots, #queued
    local disabledRoot, enabledRoot = container({}), container({})
    local disabledItem, enabledItem = newItem("Base.Apple"), newItem("Base.Apple")
    disabledItem.container, enabledItem.container = disabledRoot, enabledRoot
    local nested, nestedBag, nestedItem = container({}), newItem("Base.Bag"), newItem("Base.Apple")
    nestedBag.inventory, nestedBag.container = nested, disabledRoot
    nested.parentItem, nestedItem.container, nested.items = nestedBag, nested, { nestedItem }
    disabledRoot.items, enabledRoot.items = { disabledItem, nestedBag }, { enabledItem }
    discoverableRoots = { disabledRoot, enabledRoot }
    local stored = {}
    function rootObject:getSquare() return square end
    function rootObject:getObjectIndex() return 0 end
    function rootObject:getContainerIndex(value)
        for index, entry in ipairs(discoverableRoots) do if entry == value then return index - 1 end end
        return -1
    end
    function rootObject:getModData() if self.unreadable then error("unreadable") end return stored end
    function rootObject:hasModData() return true end
    for _, value in ipairs(discoverableRoots) do
        function value:getVehiclePart() return nil end
        function value:getParent() return rootObject end
        function value:getType() return "crate" end
    end
    local lootContainers = env.require("modelus-core/LootContainers")
    local namespace = "Modelus.AutoLoot.DisabledV1"
    expect(lootContainers.writeDisabled(disabledRoot, namespace, true), "first root disabled")
    local initBefore, floorBefore = nativeCounters.init, nativeCounters.floorGet
    local snapshot = env.ModelusAutoLootSources.collectSnapshot(player, false)
    expect(snapshot.rootSet[disabledRoot] and snapshot.rootSet[enabledRoot]
        and nativeCounters.init == initBefore and nativeCounters.floorGet == floorBefore,
        "read-only discovery retains both roots without initialization")
    expect(not auto.canCollect(player, disabledItem, disabledRoot, disabledRoot)
        and not auto.canCollect(player, nestedItem, nested, disabledRoot)
        and auto.canCollect(player, enabledItem, enabledRoot, enabledRoot),
        "same allowlisted type is denied only in disabled physical root")
    auto._ticks = auto.POLL_INTERVAL - 1
    events.OnPlayerUpdate.callback(player)
    expect(#queued == originalQueued + 1 and queued[#queued].item == enabledItem,
        "poll skips disabled root and queues next eligible root")
    nestedBag.container, disabledRoot.items, enabledRoot.items = enabledRoot, { disabledItem }, { enabledItem, nestedBag }
    expect(auto.canCollect(player, nestedItem, nested, enabledRoot), "moved bag uses its current enabled root")
    nestedBag.container, disabledRoot.items, enabledRoot.items = disabledRoot, { disabledItem, nestedBag }, { enabledItem }
    expect(lootContainers.writeDisabled(disabledRoot, namespace, false)
        and auto.canCollect(player, nestedItem, nested, disabledRoot), "reenabling restores pickup")
    rootObject.unreadable = true
    expect(not auto.canCollect(player, disabledItem, disabledRoot, disabledRoot),
        "unreadable supported owner fails closed")
    local unaffected = {
        getSquare = function() return square end, getObjectIndex = function() return 1 end,
        getContainerIndex = function(_, value) return value == enabledRoot and 0 or -1 end,
        getContainerCount = function() return 1 end,
        getContainerByIndex = function(_, index) if index == 0 then return enabledRoot end end,
        getModData = function() return {} end, hasModData = function() return false end,
    }
    local originalInstanceof = env.instanceof
    env.instanceof = function(value, class)
        if value == unaffected and class == "IsoObject" then return true end
        return originalInstanceof(value, class)
    end
    enabledRoot.getParent = function() return unaffected end
    square.objects[#square.objects + 1] = unaffected
    expect(auto.canCollect(player, enabledItem, enabledRoot, enabledRoot),
        "unreadable preference does not prevent pickup from a different supported owner")
    table.remove(square.objects)
    env.instanceof = originalInstanceof
    rootObject.unreadable = false
    while #queued > originalQueued do table.remove(queued) end
    discoverableRoots = originalRoots
end

local orderedItems = {}
root.items = {}
for index = 1, 4 do
    orderedItems[index] = newItem("Base.Apple"); orderedItems[index].container = root
    root.items[#root.items + 1] = orderedItems[index]
end
root.items[#root.items + 1] = orderedItems[1]
local capBagContents = container({})
local capBag = newItem("Base.Bag"); capBag.inventory = capBagContents; capBag.container = root
capBagContents.parentItem = capBag
for index = 1, 4 do
    local childItem = newItem("Base.Apple"); childItem.container = capBagContents
    capBagContents.items[#capBagContents.items + 1] = childItem
end
root.items[#root.items + 1] = capBag
local capped = auto.selectCandidates(player, root)
expect(#capped == 5 and capped[1] == orderedItems[1] and capped[4] == orderedItems[4]
    and capped[5] == capBagContents.items[1], "five-candidate cap aggregates direct and nested items in direct-first order")

local vehicleRoot = container({})
local vehiclePart = { getItemContainer = function() return vehicleRoot end }
local vehicle = { getPartCount = function() return 1 end, getPartByIndex = function(_, i) return i == 0 and vehiclePart end,
    canAccessContainer = function(_, _, who) assert(who == player); return vehicle.accessible end, accessible = true }
neighborSquare.vehicle = vehicle
local vehicleCandidates = auto.canCollect(player, orderedItems[1], root, root)
expect(vehicleCandidates, "vehicle fixture is accessible without UI container discovery")
vehicle.accessible = false
local vehicleOnly = newItem("Base.Apple"); vehicleOnly.container = vehicleRoot; vehicleRoot.items = { vehicleOnly }
expect(not auto.canCollect(player, vehicleOnly), "vehicle item becomes inaccessible when native vehicle access is lost")

local function pollUnopenedRoot(generatedItems, expectedItem, expectedSource, label)
    discoverableRoots = { root, root }
    root.items = {}
    neighborSquare.objects = {}
    neighborSquare.vehicle = nil
    local unopened = container({})
    unopened.explored = false
    unopened.generatedItems = generatedItems
    discoverableRoots[#discoverableRoots + 1] = unopened
    local queueBefore = #queued
    auto._ticks = auto.POLL_INTERVAL - 1
    events.OnPlayerUpdate.callback(player)
    expect(#queued == queueBefore + 1, label .. " is initialized before traversal and queued")
    local action = queued[#queued]
    expect(action.modelusExpectedItem == expectedItem
        and action.modelusExpectedSource == (expectedSource or unopened),
        label .. " captures generated item and actual child source")
    local expected = { nativeCounters.init, nativeCounters.fills, nativeCounters.music, nativeCounters.floorGet,
        nativeCounters.floorClear, nativeCounters.floorAdd, nativeCounters.floorRemove, nativeCounters.ui }
    expect(action:isValid(), label .. " action validates against a fresh readonly scan")
    action:start()
    if expectedSource == nil then action:perform() else action:transferItem(expectedItem) end
    expect(nativeCounters.init == expected[1] and nativeCounters.fills == expected[2]
        and nativeCounters.music == expected[3] and nativeCounters.floorGet == expected[4]
        and nativeCounters.floorClear == expected[5] and nativeCounters.floorAdd == expected[6]
        and nativeCounters.floorRemove == expected[7] and nativeCounters.ui == expected[8],
        label .. " validation/start/mutation boundaries do not initialize, rebuild floor, or call UI")
    return unopened, action
end

local generatedDirect = newItem("Base.Apple")
local directRoot, directAction = pollUnopenedRoot({ generatedDirect }, generatedDirect, nil, "unopened direct root")
expect(generatedDirect.container == inventory and not directRoot:contains(generatedDirect)
    and inventory:contains(generatedDirect), "native transfer moves the generated direct item only")

local generatedChildContainer = container({})
local generatedBag = newItem("Base.Bag"); generatedBag.inventory = generatedChildContainer
local generatedChild = newItem("Base.Apple"); generatedChild.container = generatedChildContainer
generatedChildContainer.parentItem = generatedBag
generatedChildContainer.items = { generatedChild }
local nestedRoot, nestedAction = pollUnopenedRoot({ generatedBag }, generatedChild, generatedChildContainer,
    "unopened root generating bag and allowlisted child")
expect(generatedBag.container == nestedRoot and nestedAction.srcContainer == generatedChildContainer
    and not generatedChildContainer:contains(generatedChild) and inventory:contains(generatedChild),
    "generated nested transfer moves the child, never the bag proxy")
local function isolatedRace(baselineDirectory, options)
    options = options or {}
    local stats = { starts = 0, transfers = 0, stops = 0, ui = 0, ownership = 0, locks = 0,
        queueAdds = 0, queuedIds = {} }
    local nativeTrace = {}
    local function traceObject(id, object)
        for method, fn in pairs(object) do
            if type(fn) == "function" then
                local methodName, original = method, fn
                object[method] = function(self, ...)
                    local args = {}
                    for index = 1, select("#", ...) do
                        local value = select(index, ...)
                        if type(value) == "string" or type(value) == "number" or type(value) == "boolean" then
                            args[#args + 1] = tostring(value)
                        elseif type(value) == "table" and value.traceId then args[#args + 1] = value.traceId end
                    end
                    nativeTrace[#nativeTrace + 1] = id .. "." .. methodName .. "(" .. table.concat(args, ",") .. ")"
                    return original(self, ...)
                end
            end
        end
    end
    local function traceMethod(id, object, method)
        local original = object[method]
        object[method] = function(self, ...)
            local args = {}
            for index = 1, select("#", ...) do
                local value = select(index, ...)
                if type(value) == "string" or type(value) == "number" or type(value) == "boolean" then
                    args[#args + 1] = tostring(value)
                elseif type(value) == "table" and value.traceId then args[#args + 1] = value.traceId end
            end
            nativeTrace[#nativeTrace + 1] = id .. "." .. method .. "(" .. table.concat(args, ",") .. ")"
            return original(self, ...)
        end
    end
    local actor
    local containerSequence, listSequence = 0, 0
    local function itemsList(values)
        listSequence = listSequence + 1
        local result = { size = function() return #values end, get = function(_, index) return values[index + 1] end }
        traceObject("list-" .. tostring(listSequence), result)
        return result
    end
    local function box(values)
        containerSequence = containerSequence + 1
        local result = { items = values or {}, explored = true }
        result.traceId = "container-" .. tostring(containerSequence)
        function result:getItems() return itemsList(self.items) end
        function result:contains(item)
            if self.containsDenied then return false end
            for _, value in ipairs(self.items) do if value == item then return true end end
            return false
        end
        function result:isInCharacterInventory(who) assert(who == actor); stats.ownership = stats.ownership + 1; return self.owned == true end
        function result:getOutermostContainer() return self end
        function result:isLockedToCharacter(who) assert(self == result and who == actor); stats.locks = stats.locks + 1; return self.locked == true end
        function result:isRemoveItemAllowed() return self.removable ~= false end
        function result:getContainingItem() return self.parentItem end
        function result:isExplored() return self.explored end
        function result:setExplored(value) self.explored = value end
        function result:removeItemsFromProcessItems() end
        function result:clear() self.items = {} end
        function result:AddItem(item) self.items[#self.items + 1] = item end
        traceObject("container-" .. tostring(containerSequence), result)
        return result
    end
    local inventory = box({}); inventory.allowed, inventory.room = true, true
    function inventory:isItemAllowed() return self.allowed end
    function inventory:hasRoomFor() return self.room end
    traceMethod("container-1", inventory, "isItemAllowed")
    traceMethod("container-1", inventory, "hasRoomFor")
    actor = { inventory = inventory,
        modData = { modelusAutoLootAllowlist = options.allowlist
            or (options.unallowlisted and "" or "Base.Apple") },
        num = options.playerNum or 0, dead = options.dead == true, ghost = options.ghost == true,
        moving = options.moving == true, vehicle = options.vehicle and {} or nil }
    actor.traceId = "player"
    function actor:getInventory() return self.inventory end
    function actor:getModData() return self.modData end
    function actor:getPlayerNum() return self.num end
    function actor:getX() if options.badCoordinates then return "0" end return 0 end
    function actor:getY() return 0 end
    function actor:getZ() return 0 end
    function actor:isDead() if options.errorGate == "dead" then error("dead getter failed") end return self.dead == true end
    function actor:isGhostMode() if options.errorGate == "ghost" then error("ghost getter failed") end return self.ghost == true end
    function actor:getVehicle() if options.errorGate == "vehicle" then error("vehicle getter failed") end return self.vehicle end
    function actor:isPlayerMoving() if options.errorGate == "moving" then error("moving getter failed") end return self.moving == true end
    function actor:isAttacking() return false end
    function actor:isStrafing() return false end
    function actor:triggerMusicIntensityEvent() end
    local current = { objects = {}, statics = {}, world = {}, traceId = "square-current" }
    local neighbor = { objects = {}, statics = {}, world = {}, reachable = true, traceId = "square-neighbor" }
    local cell = { traceId = "cell" }
    function actor:getCurrentSquare() return current end
    function current:getCell()
        if options.sourceFailure == "throw" then error("cell lookup failed") end
        if options.sourceFailure == "nil" then return nil end
        return cell
    end
    function current:canReachTo(squareValue) return squareValue.reachable == true end
    function current:getObjects() return itemsList(self.objects) end
    function current:getStaticMovingObjects() return itemsList(self.statics) end
    function current:getWorldObjects() return itemsList(self.world) end
    function current:getVehicleContainer() return self.vehicle end
    function neighbor:getObjects() return itemsList(self.objects) end
    function neighbor:getStaticMovingObjects() return itemsList(self.statics) end
    function neighbor:getWorldObjects() return itemsList(self.world) end
    function neighbor:getVehicleContainer() return self.vehicle end
    function cell:getGridSquare(x, y, z)
        if z ~= 0 then return nil end
        if x == 0 and y == 0 then return current end
        if x == 1 and y == 0 then return neighbor end
        return nil
    end
    if options.sourceFailure == "missing" then current.getCell = nil end
    traceObject("player", actor)
    traceObject("square-current", current)
    traceObject("square-neighbor", neighbor)
    traceObject("cell", cell)
    local roots = {}
    local rootObject = { getContainerCount = function() return #roots end,
        getContainerByIndex = function(_, index) return roots[index + 1] end }
    traceObject("object-roots", rootObject)
    current.objects = { rootObject }
    local root = box({}); roots[1] = root
    if options.noRoots then roots[1] = nil end
    local source = box({})
    if options.removeDenied then source.removable = false end
    local bag = { traceId = "bag", fullType = "Base.Bag", inventory = source }
    function bag:getFullType() return self.fullType end
    function bag:getContainer() return self.container end
    function bag:getInventory() return self.inventory end
    function bag:isInPlayerInventory() return false end
    function bag:isEquipped() return false end
    function bag:isUnwanted() return false end
    function bag:isBroken() return false end
    function bag:isRotten() return false end
    traceObject("bag", bag)
    bag.container, source.parentItem, root.items = root, bag, { bag }
    local item = { id = "item-1", traceId = "item-1",
        fullType = options.invalidType and "Invalid" or options.itemType or "Base.Apple", container = source }
    function item:getFullType() return self.fullType end
    function item:getContainer() return self.container end
    function item:isInPlayerInventory() return false end
    function item:isEquipped() return false end
    function item:isUnwanted() return false end
    function item:isBroken() return false end
    function item:isRotten() return false end
    traceObject("item", item)
    source.items = { item }
    if options.directItem then root.items, item.container, source.items = { item }, root, {} end
    if options.membershipLost then
        if options.directItem then root.containsDenied = true else source.containsDenied = true end
    end
    if options.extraCandidates then
        for index = 2, options.extraCandidates do
            local extra = { id = "item-" .. tostring(index), traceId = "item-" .. tostring(index),
                fullType = options.extraTypes and options.extraTypes[index] or "Base.Apple", container = source }
            function extra:getFullType() return self.fullType end
            function extra:getContainer() return self.container end
            function extra:isInPlayerInventory() return false end
            function extra:isEquipped() return false end
            function extra:isUnwanted() return false end
            function extra:isBroken() return false end
            function extra:isRotten() return false end
            traceObject("item-" .. tostring(index), extra)
            source.items[#source.items + 1] = extra
        end
    end
    if options.destinationDenied then inventory.allowed = false end
    if options.capacityDenied then inventory.room = false end
    local events = {}
    events.OnPlayerUpdate = { Add = function(fn) events.OnPlayerUpdate.callback = fn end }
    events.OnFillInventoryObjectContextMenu = { Add = function(fn) events.OnFillInventoryObjectContextMenu.callback = fn end }
    local queue = { add = function(action)
            assert(action.modelusExpectedItem == action.item and action.modelusExpectedSource == action.srcContainer
                and action.modelusExpectedRoot and action:isValid(), "isolated race queues a valid captured action")
            stats.queueAdds = stats.queueAdds + 1
            stats.queuedIds[#stats.queuedIds + 1] = action.item.id or "unknown"
            if options.queueReturn then return "present" end
        end,
        isPlayerDoingAction = function() if options.errorGate == "busy" then error("busy getter failed") end return options.busy == true end }
    traceObject("queue", queue)
    local nativeAction = {}
    function nativeAction:derive()
        local class = {}; class.__index = class; setmetatable(class, { __index = self }); nativeAction.derived = class; return class
    end
    function nativeAction:new(character, selected, from, into)
        local action = setmetatable({ character = character, item = selected, traceId = "action",
            srcContainer = from, destContainer = into }, self)
        if options.baseFalse then action.nativeValid = false end
        return action
    end
    function nativeAction:isValid()
        if options.baseError then error("base validation failed") end
        return self.nativeValid ~= false and self.srcContainer:contains(self.item)
    end
    function nativeAction:start() stats.starts = stats.starts + 1 end
    function nativeAction:transferItem(selected)
        stats.transfers = stats.transfers + 1
        for index, value in ipairs(self.srcContainer.items) do if value == selected then table.remove(self.srcContainer.items, index); break end end
        selected.container = self.destContainer; self.destContainer.items[#self.destContainer.items + 1] = selected
    end
    function nativeAction:perform() if self:isValid() then self:transferItem(self.item) else self:forceStop() end end
    function nativeAction:forceStop() stats.stops = stats.stops + 1; self.stopped = true end
    traceObject("action-native", nativeAction)
    local nativePage = { floorContainer = { [1] = box({}) } }
    function nativePage.GetFloorContainer(index) return nativePage.floorContainer[index + 1] end
    function nativePage.checkExplored(_, target) target:setExplored(true) end
    traceObject("inventory-page", nativePage)
    local policyEnv = setmetatable({}, { __index = _G })
    local policyChunk = assert(loadfile("mods/modelus/common/media/lua/shared/auto-loot/AutoLootPolicy.lua"))
    setfenv(policyChunk, policyEnv); policyChunk()
    local diagnosticLines = {}
    local diagnosticEnv = setmetatable({ print = function(line) diagnosticLines[#diagnosticLines + 1] = line end }, { __index = _G })
    local diagnosticChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-loot/AutoLootDiagnostics.lua"))
    setfenv(diagnosticChunk, diagnosticEnv); diagnosticChunk()
    local sourceEnv = setmetatable({ require = function() end, ISInventoryPage = nativePage,
        ModelusAutoLootDiagnostics = diagnosticEnv.ModelusAutoLootDiagnostics,
        isClient = function() nativeTrace[#nativeTrace + 1] = "global.isClient"; return false end,
        print = function() end }, { __index = _G })
    local sourcePath = baselineDirectory and (baselineDirectory .. "/AutoLootSources.lua")
        or "mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua"
    local sourceChunk = assert(loadfile(sourcePath))
    setfenv(sourceChunk, sourceEnv); sourceChunk()
    local env = setmetatable({ require = function() end, Events = events, ISInventoryPage = nativePage,
        ISInventoryTransferAction = nativeAction, ISTimedActionQueue = queue,
        ModelusAutoLootPolicy = policyEnv.ModelusAutoLootPolicy, ModelusAutoLootSources = sourceEnv.ModelusAutoLootSources,
        ModelusAutoLootDiagnostics = diagnosticEnv.ModelusAutoLootDiagnostics,
        getPlayerInventory = function(index)
            if index ~= 0 then return nil end
            return { isVisible = function() return true end,
                inventoryPane = { selected = { item } } }
        end,
        instanceof = function(value, class)
            nativeTrace[#nativeTrace + 1] = "global.instanceof(" .. class .. ")"
            return class == "Food" and false or class == "InventoryContainer" and value.inventory ~= nil
                or class == "InventoryItem" and value.fullType ~= nil
        end,
        getSpecificPlayer = function() return actor end, getText = function(value) return value end,
        print = function(line) diagnosticLines[#diagnosticLines + 1] = line end,
        isClient = function() nativeTrace[#nativeTrace + 1] = "global.isClient"; return false end,
        ISInventoryPaneContextMenu = { getContainers = function() stats.ui = stats.ui + 1; error("UI called") end },
        getPlayerLoot = function() stats.ui = stats.ui + 1; error("UI called") end }, { __index = _G })
    local autoLootPath = baselineDirectory and (baselineDirectory .. "/AutoLoot.lua")
        or "mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua"
    local chunk = assert(loadfile(autoLootPath))
    setfenv(chunk, env); chunk()
    if options.validationFalse then env.ModelusAutoLoot.canCollect = function() return false end end
    if options.validationError then env.ModelusAutoLoot.canCollect = function() error("validation failure") end end
    local action = setmetatable({ character = actor, item = item, traceId = "action", srcContainer = source,
        destContainer = inventory, modelusExpectedItem = item, modelusExpectedSource = source,
        modelusExpectedRoot = root }, nativeAction.derived)
    if not options.skipInitialQueue then queue.add(action) end
    stats.starts, stats.transfers, stats.stops = 0, 0, 0
    return { stats = stats, trace = nativeTrace, diagnostics = diagnosticLines,
        resetTrace = function() for index = #nativeTrace, 1, -1 do nativeTrace[index] = nil end end,
        update = events.OnPlayerUpdate.callback,
        actor = actor, inventory = inventory, root = root, source = source, auto = env.ModelusAutoLoot,
        bag = bag, item = item, action = action, roots = roots, neighbor = neighbor, current = current, box = box }
end

ModelusAutoLootIsolatedRace = isolatedRace

local isolatedMutations = {
    { "bag player-owned", function(f) f.source.owned = true end },
    { "bag moves to another root", function(f)
        local other = f.box({ f.bag }); f.bag.container = other; f.roots[2] = other; f.root.items = {}
    end },
    { "bag moves beyond range", function(f)
        local distant = f.box({ f.bag }); f.bag.container = distant; f.root.items = {}
        f.neighbor.reachable = false
        f.neighbor.objects = { { getContainerCount = function() return 1 end,
            getContainerByIndex = function() return distant end } }
    end },
    { "root removed/far", function(f) f.roots[1] = nil end },
    { "root unreachable", function(f)
        f.roots[1] = nil; f.neighbor.reachable = false
        f.neighbor.objects = { { getContainerCount = function() return 1 end,
            getContainerByIndex = function() return f.root end } }
    end },
    { "root locked", function(f) f.root.locked = true end },
    { "vehicle access lost", function(f)
        f.roots[1] = nil
        local part = { getItemContainer = function() return f.root end }
        f.neighbor.vehicle = { getPartCount = function() return 1 end,
            getPartByIndex = function() return part end, canAccessContainer = function() return false end }
    end },
    { "item source changed", function(f) f.item.container = f.box({}) end },
    { "source membership lost", function(f) f.source.items = {} end },
    { "ancestor broken", function(f) f.source.parentItem = nil end },
    { "ancestor cycle", function(f) f.root.parentItem = f.bag end },
    { "bag removed", function(f) f.root.items = {} end },
    { "ancestor remove denied", function(f) f.root.removable = false end },
    { "child remove denied", function(f) f.source.removable = false end },
    { "destination item disallowed", function(f) f.inventory.allowed = false end },
    { "destination capacity lost", function(f) f.inventory.room = false end },
    { "allowlist removed", function(f) f.actor.modData.modelusAutoLootAllowlist = "" end },
    { "player dead", function(f) f.actor.dead = true end },
    { "player in vehicle", function(f) f.actor.vehicle = {} end },
    { "player moving", function(f) f.actor.moving = true end },
    { "expected source changed", function(f) f.action.modelusExpectedSource = f.root end },
    { "expected root changed", function(f) f.action.modelusExpectedRoot = f.source end }
}
for phaseIndex, phase in ipairs({ "before start", "after start" }) do
    for mutationIndex, mutation in ipairs(isolatedMutations) do
        local fixture = isolatedRace()
        expect(fixture.stats.queueAdds == 1, "race begins after an independently queued valid action: " .. mutation[1])
        if phaseIndex == 2 then fixture.action:start(); expect(fixture.stats.starts == 1, "isolated case starts valid action: " .. mutation[1]) end
        mutation[2](fixture)
        local sourceCount, destinationCount = #fixture.source.items, #fixture.inventory.items
        if phaseIndex == 1 then
            fixture.action:start()
            expect(fixture.stats.starts == 0 and fixture.action.stopped and fixture.stats.stops == 1,
                "isolated pre-start race blocks native start: " .. mutation[1])
        else
            if mutationIndex % 2 == 0 then fixture.action:perform() else fixture.action:transferItem(fixture.item) end
            expect(fixture.stats.transfers == 0 and fixture.action.stopped and fixture.stats.stops == 1,
                "isolated post-start race blocks native transfer: " .. mutation[1])
        end
        expect(#fixture.source.items == sourceCount and #fixture.inventory.items == destinationCount
            and fixture.stats.ui == 0, "isolated race leaves inventories unchanged and never touches UI: " .. mutation[1])
    end
end
return assertions
