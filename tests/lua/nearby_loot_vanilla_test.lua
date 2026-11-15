local loadedTables = {}
local function loadTables(env)
    if loadedTables[env] then return loadedTables[env] end
    local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Tables.lua"))
    setfenv(chunk, env)
    loadedTables[env] = chunk()
    return loadedTables[env]
end

local root = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not root or root == "" then print("SKIP Nearby Loot native-source suite: MODELUS_VANILLA_LUA_DIR is not set"); return 0 end
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function read(path)
    local file = assert(io.open(root .. "/" .. path, "r"), "missing native source: " .. path)
    local value = file:read("*a")
    file:close()
    return value
end
local function adler32(value)
    local a, b = 1, 0
    for index = 1, #value do
        a = (a + string.byte(value, index)) % 65521
        b = (b + a) % 65521
    end
    return b * 65536 + a
end
for _, expected in ipairs({
    { "client/ISUI/ISInventoryPane.lua", 111776, 3795077573 },
    { "client/ISUI/ISInventoryPage.lua", 85163, 757927438 },
    { "client/ISUI/ISInventoryPaneContextMenu.lua", 223035, 3014839166 },
}) do
    local source = read(expected[1]):gsub("\r\n", "\n")
    expect(#source == expected[2] and adler32(source) == expected[3],
        "installed native UI source matches the reviewed fingerprint: " .. expected[1])
end
local transfer = read("client/TimedActions/ISInventoryTransferAction.lua")
local factory = read("shared/TimedActions/ISInventoryTransferUtil.lua")
local body = read("shared/TimedActions/ISGrabCorpseItem.lua")
expect(transfer:find("function ISInventoryTransferAction:transferItem", 1, true) ~= nil, "native local transfer boundary exists")
expect(transfer:find("if isClient()", 1, true) ~= nil and transfer:find("self:transferItem", 1, true) ~= nil,
    "native transfer distinguishes client transaction and local transfer branches")
expect(factory:find("ISGrabCorpseItem:new", 1, true) ~= nil, "native factory preserves special body dispatch")
expect(body:find("function ISGrabCorpseItem:complete", 1, true) ~= nil, "special body pickup uses its native completion")
expect(transfer:find("transactionId", 1, true) ~= nil, "native action retains transaction behavior")

local function derive(base, name)
    local class = {}
    class.__index = class
    class.Type = name
    return setmetatable(class, { __index = base })
end
local baseAction = { derive = derive }
baseAction.perform = function() end
baseAction.new = function(self, actor) return setmetatable({ character = actor }, self) end
baseAction.stop = function() end
baseAction.setActionAnim = function() end
baseAction.setAnimVariable = function() end
local clientMode = false
local transactionArgs, removedTransaction
local removedCancelled, transactionResult = false, 12
local transactionDone, transactionRejected = false, false
local bodyDropCalls, transactionCalls = 0, 0
local engineMoves = 0
local environment = setmetatable({
    require = function() end,
    ISBaseTimedAction = baseAction,
    CharacterTrait = { DEXTROUS = "dexterous", ALL_THUMBS = "all-thumbs" },
    ISInventoryPage = {},
    ItemPicker = { updateOverlaySprite = function() end },
    ISTimedActionQueue = { getTimedActionQueue = function() return { queue = {}, indexOf = function() return -1 end } end },
    ISTransferAction = { transferItem = function(_, actor, item, source, destination)
        engineMoves = engineMoves + 1
        source.items[item] = nil
        destination.items[item] = true
        item.container = destination
        return item
    end },
    isClient = function() return clientMode end, isServer = function() return false end,
    getText = function(key) return key end,
    createItemTransaction = function(...)
        transactionCalls = transactionCalls + 1
        transactionArgs = { ... }
        return transactionResult
    end,
    removeItemTransaction = function(id, cancelled) removedTransaction, removedCancelled = id, cancelled end,
    isItemTransactionDone = function() return transactionDone end,
    isItemTransactionRejected = function() return transactionRejected end,
    getItemTransactionDuration = function() return 0 end,
    Metabolics = { LightWork = "LightWork" },
    ISTradingUI = { GetUIForPlayer = function() return nil end },
    getServerOptions = function() return { getInteger = function() return 0 end } end,
    getTimestampMs = function() return 100 end, getTimestamp = function() return 1 end,
    instanceof = function() return false end, table = table, ipairs = ipairs, pairs = pairs,
    type = type, tonumber = tonumber, tostring = tostring, math = math, select = select,
}, { __index = _G })
environment.ISBaseTimedAction.derive = function(_, name) return derive(baseAction, name) end
local nativeChunk = assert(loadfile(root .. "/client/TimedActions/ISInventoryTransferAction.lua"))
setfenv(nativeChunk, environment)
nativeChunk()
local nativeClass = environment.ISInventoryTransferAction
local source, destination = { items = {} }, { items = {} }
local actor = { inventory = nil }
function actor:getInventory() return self.inventory end
function actor:hasTrait() return false end
function actor:isWearingAwkwardGloves() return false end
function actor:isTimedActionInstant() return false end
function actor:getPlayerNum() return 0 end
function actor:isDead() return false end
function actor:getVehicle() return nil end
function actor:isItemInBothHands() return false end
function actor:setMetabolicTarget() end
function actor:clearVariable() end
function actor:pickUpCorpseItem(item)
    destination.items[item] = true
    item.container = destination
end
function actor:isPlayerMoving() return false end
local emitter = { playSound = function() return {} end }
function actor:getEmitter() return emitter end
local function containerMethods(container, isInventory)
    function container:getType() return "inventory" end
    function container:isInCharacterInventory() return isInventory end
    function container:isVehicleSeat() return false end
    function container:contains(item) return self.items[item] == true end
    function container:isExistYet() return true end
    function container:getParent() return nil end
    function container:getVehiclePart() return nil end
    function container:getItems() return { isEmpty = function() return true end } end
    function container:hasRoomFor() return true end
    function container:isRemoveItemAllowed() return true end
    function container:isItemAllowed() return true end
    function container:isInside() return false end
    function container:setDrawDirty() end
    function container:setHasBeenLooted() end
end
containerMethods(source, false)
containerMethods(destination, true)
actor.inventory = destination
local original = { container = source }
function original:getActualWeight() return 1 end
function original:getType() return "Bandage" end
function original:isFavorite() return false end
function original:getFullType() return "Base.Bandage" end
function original:getID() return 42 end
function original:isHumanCorpse() return false end
function original:getContainer() return self.container end
function original:getIsCraftingConsumed() return false end
function original:setJobDelta() end
function original:getBloodLevel() return 0 end
source.items[original] = true
local action = nativeClass:new(actor, original, source, destination)
expect(action.maxTime > 0 and action.transactionId == 0, "SP constructor sets finite duration and normal zero transaction ID")
action.startActionAnim = function() end
action.playSourceContainerOpenSound = function() end
action.playDestContainerOpenSound = function() end
action.getTransferStartSoundName = function() return nil end
action.playTransferCompleteSound = function() end
action.playSourceContainerCloseSound = function() end
action.playDestContainerCloseSound = function() end
action.stopLoopingSound = function() end
action.checkQueueList = function() end
action.getNotFullFloorSquare = function() return nil end
action.action = { stopTimedActionAnim = function() end, setLoopedAction = function() end }
local spTransactionCalls = transactionCalls
action.start(action)
expect(action.transactionId == 0 and action.started == true and transactionCalls == spTransactionCalls,
    "SP start does not create a transaction")
action:perform()
expect(engineMoves == 1 and not source:contains(original) and destination:contains(original)
    and original:getContainer() == destination, "real native perform delegates one exact-instance move to the engine double")

local staleItem = { container = source }
for key, value in pairs({
    getActualWeight = function() return 1 end, isFavorite = function() return false end,
    getFullType = function() return "Base.Bandage" end, getContainer = function(self) return self.container end,
    getIsCraftingConsumed = function() return false end, setJobDelta = function() end,
    getType = function() return "Bandage" end, getBloodLevel = function() return 0 end,
}) do staleItem[key] = value end
source.items[staleItem] = true
local staleAction = nativeClass:new(actor, staleItem, source, destination)
staleAction.action = { getJobDelta = function() return 0 end }
staleAction.forceStop = function(self) self.stopped = true end
source.items[staleItem] = nil
staleItem.container = nil
staleAction:update()
expect(staleAction.stopped == true and engineMoves == 1,
    "SP native update stops safely when the original leaves its source before action execution")

source.items[original] = true
original.container = source
local clientItem = { container = source }
for key, value in pairs({
    getActualWeight = function() return 1 end, isFavorite = function() return false end,
    getFullType = function() return "Base.Bandage" end, getContainer = function(self) return self.container end,
    getIsCraftingConsumed = function() return false end, setJobDelta = function() end, getType = function() return "Bandage" end,
    getBloodLevel = function() return 0 end,
}) do clientItem[key] = value end
source.items[clientItem] = true
clientMode = true
local clientAction = nativeClass:new(actor, clientItem, source, destination)
clientAction.startActionAnim = function() end
clientAction.playSourceContainerOpenSound = function() end
clientAction.playDestContainerOpenSound = function() end
clientAction.getTransferStartSoundName = function() return nil end
clientAction.playTransferCompleteSound = function() end
clientAction.playSourceContainerCloseSound = function() end
clientAction.playDestContainerCloseSound = function() end
clientAction.stopLoopingSound = function() end
clientAction.checkQueueList = function() end
clientAction.getNotFullFloorSquare = function() return nil end
clientAction.action = { setWaitForFinished = function() end, stopTimedActionAnim = function() end,
    setLoopedAction = function() end, getJobDelta = function() return 0 end }
clientAction:start()
expect(clientAction.maxTime == -1 and transactionArgs[1] == actor and transactionArgs[2][1] == clientItem
    and transactionArgs[3] == source and transactionArgs[4] == destination,
    "client/MP simulation creates transaction with exact original references")
clientAction.forceComplete = function() clientAction.acknowledged = true end
clientAction.forceStop = function() clientAction.rejected = true end
clientAction:update()
expect(not clientAction.acknowledged and not clientAction.rejected and engineMoves == 1,
    "delayed client/MP acknowledgement leaves transfer pending without local movement")
transactionDone = true
clientAction:update()
expect(clientAction.acknowledged == true, "native update follows explicit client/MP transaction acknowledgement")
transactionDone = false
clientAction:perform()
expect(engineMoves == 1 and source:contains(clientItem) and not destination:contains(clientItem)
    and removedTransaction == 12, "client/MP native perform does not locally move before server acknowledgement")

transactionRejected = true
local rejectedAction = nativeClass:new(actor, clientItem, source, destination)
rejectedAction.action = { setWaitForFinished = function() end, getJobDelta = function() return 0 end,
    setLoopedAction = function() end }
rejectedAction.startActionAnim = function() end
rejectedAction.playSourceContainerOpenSound = function() end
rejectedAction.playDestContainerOpenSound = function() end
rejectedAction.getTransferStartSoundName = function() return nil end
rejectedAction.stopLoopingSound = function() end
rejectedAction:start()
rejectedAction.forceStop = function() rejectedAction.rejected = true end
rejectedAction:update()
expect(rejectedAction.rejected == true, "native update follows explicit client/MP transaction rejection")
transactionRejected = false

transactionResult = 0
local refusedAction = nativeClass:new(actor, clientItem, source, destination)
refusedAction.action = { setWaitForFinished = function() end, getJobDelta = function() return 0 end,
    setLoopedAction = function() end }
refusedAction.startActionAnim = function() end
refusedAction.playSourceContainerOpenSound = function() end
refusedAction.playDestContainerOpenSound = function() end
refusedAction.getTransferStartSoundName = function() return nil end
refusedAction.stopLoopingSound = function() end
refusedAction:start()
expect(refusedAction.transactionId == 0, "native client refusal/ID-zero state is retained")
refusedAction:update()
refusedAction:stop()
expect(removedTransaction == 0 and removedCancelled == true and engineMoves == 1,
    "ID-zero cancellation is safe and does not perform a local transfer")
transactionResult = 12

local bodyChunk = assert(loadfile(root .. "/shared/TimedActions/ISGrabCorpseItem.lua"))
setfenv(bodyChunk, environment)
bodyChunk()
environment.instanceof = function(value, class) return class == "IsoPlayer" and value == actor end
environment.getSpecificPlayer = function() return actor end
environment.getPlayerInventory = function() return { inventory = destination } end
environment.forceDropHeavyItems = function() bodyDropCalls = bodyDropCalls + 1 end
environment.sendRemoveItemFromContainer = function() end
local utilChunk = assert(loadfile(root .. "/shared/TimedActions/ISInventoryTransferUtil.lua"))
setfenv(utilChunk, environment)
utilChunk()
local bodyItem = { container = source }
function bodyItem:getID() return 99 end
function bodyItem:isHumanCorpse() return true end
function bodyItem:getContainer() return self.container end
function bodyItem:getFullType() return "Base.HumanCorpse" end
function bodyItem:setJobType() end
function bodyItem:setJobDelta() end
source.items[bodyItem] = true
function source:DoRemoveItem(item) self.items[item] = nil; item.container = nil end
local corpseAction = environment.ISInventoryTransferUtil.newInventoryTransferAction(actor, bodyItem, source, destination)
expect(corpseAction.complete ~= nil and corpseAction.srcContainer == nil,
    "actual transfer factory preserves native human-body action without invented source fields")
corpseAction:perform()
expect(source:contains(bodyItem) and not destination:contains(bodyItem) and bodyItem:getContainer() == source,
    "native ISGrabCorpseItem perform advances the queue without moving the original")
expect(corpseAction:complete() == true and destination:contains(bodyItem) and bodyItem:getContainer() == destination,
    "native special-body completion picks up the original instance")

destination.items[original] = nil
original.container = source
clientMode = false
local featureValid = true
local featureAction, featureMovesBefore
local featureQueue = { queue = {} }
local featureEnv
featureEnv = setmetatable({
    require = function(path)
        if path == "modelus-core/Tables" then return loadTables(featureEnv) end
    end,
    ModelusNearbyLootModel = {
        validateRow = function(_, row) return featureValid and row.item:getContainer() == row.source end,
    },
    ModelusAutoLootSources = { collectSnapshot = function() return {} end },
    ISInventoryPane = { getActualItems = function(items) return items end },
    ISInventoryTransferAction = nativeClass,
    ISGrabCorpseItem = environment.ISGrabCorpseItem,
    ISEquipHeavyItem = { Type = "ISEquipHeavyItem" },
    ISTimedActionQueue = {
        add = function(action)
            featureAction = action
            if not action.skipNativeStart then action:start() end
            return featureQueue
        end,
        addAfter = function(action) return action end,
    },
    getSpecificPlayer = function(index) return index == 0 and actor end,
    ModelusAutoTidyRuntime = { transactions = {} },
    pcall = pcall, type = type, pairs = pairs, ipairs = ipairs,
    tostring = tostring, setmetatable = setmetatable, table = table,
    select = select, error = error,
}, { __index = function(_, key)
    if key == "next" or key == "xpcall" then return nil end
    return environment[key]
end })
expect(featureEnv.next == nil and featureEnv.xpcall == nil,
    "feature transfer sandbox hides unavailable APIs")
local transferChunk = assert(loadfile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua"))
setfenv(transferChunk, featureEnv)
local transferModule = transferChunk()
local featureRow = { item = original, itemId = original:getID(), source = source, root = source, kind = "furniture" }
local featureBatch = transferModule.capture(actor, { original }, { [original] = featureRow })
featureMovesBefore = engineMoves
local factory = environment.ISInventoryTransferUtil.newInventoryTransferAction
local nativeAction = factory(actor, original, source, destination)
nativeAction.startActionAnim = function() end
nativeAction.playSourceContainerOpenSound = function() end
nativeAction.playDestContainerOpenSound = function() end
nativeAction.getTransferStartSoundName = function() return nil end
nativeAction.getNotFullFloorSquare = function() return nil end
nativeAction.action = { stopTimedActionAnim = function() end, setLoopedAction = function() end }
expect(transferModule.withBatch(featureBatch, function()
    return featureEnv.ISTimedActionQueue.add(nativeAction)
end) == featureQueue and featureAction.item == original and featureAction.srcContainer == source,
    "feature provenance decorates the actual native transfer within a captured batch")
featureValid = false
expect(featureAction:transferItem(original) == false and engineMoves == featureMovesBefore,
    "per-item source revalidation blocks stale native local movement")
featureValid = true
local featureMoved = featureAction:transferItem(original)
expect(featureMoved == nil, "native transfer return contract is preserved")
expect(engineMoves == featureMovesBefore + 1 and destination:contains(original)
    and original:getContainer() == destination,
    "guard delegates one real native move for the original instance")

local bagDestination = { items = {} }
containerMethods(bagDestination, false)
local bagItem = { container = source }
for key, value in pairs({
    getActualWeight = function() return 1 end, isFavorite = function() return false end,
    getFullType = function() return "Base.Bandage" end,
    getContainer = function(self) return self.container end,
    getIsCraftingConsumed = function() return false end, setJobDelta = function() end,
    setAttachedSlot = function() end, setAttachedSlotType = function() end,
    setAttachedToModel = function() end, getType = function() return "Bandage" end,
    getUnequippedWeight = function() return 1 end,
    isHumanCorpse = function() return false end,
}) do bagItem[key] = value end
source.items[bagItem] = true
local bagRow = { item = bagItem, itemId = 44, source = source, root = source, kind = "furniture" }
function bagItem:getID() return 44 end
local bagBatch = transferModule.capture(actor, { bagItem }, { [bagItem] = bagRow })
local bagAction = factory(actor, bagItem, source, bagDestination)
bagAction.skipNativeStart = true
bagAction.getNotFullFloorSquare = function() return nil end
bagAction.playTransferCompleteSound = function() end
expect(transferModule.withBatch(bagBatch, function()
    return featureEnv.ISTimedActionQueue.add(bagAction)
end) == featureQueue and bagAction.destContainer == bagDestination
    and bagAction:transferItem(bagItem) == nil and bagDestination:contains(bagItem)
    and not source:contains(bagItem) and bagItem:getContainer() == bagDestination,
    "guarded actual native transfer preserves an explicit worn-bag/container destination and original identity")

local bodyFeatureRow = {
    item = bodyItem, itemId = bodyItem:getID(), source = source, root = source, kind = "corpse",
}
source.items[bodyItem], destination.items[bodyItem], bodyItem.container = true, nil, source
local bodyFeatureBatch = transferModule.capture(actor, { bodyItem }, { [bodyItem] = bodyFeatureRow })
local bodyFeatureAction = environment.ISGrabCorpseItem:new(actor, bodyItem)
expect(transferModule.withBatch(bodyFeatureBatch, function()
    return featureEnv.ISTimedActionQueue.add(bodyFeatureAction)
end) == featureQueue and featureAction == bodyFeatureAction
    and bodyFeatureAction.modelusNearbyBatch == bodyFeatureBatch
    and bodyFeatureAction.srcContainer == nil and bodyFeatureAction.destContainer == nil,
    "actual native body action is decorated before synchronous queue start without invented src/dest")
local bodyDestinationCount = destination.items[bodyItem] and 1 or 0
bodyFeatureAction:complete()
bodyFeatureAction:complete()
expect(destination.items[bodyItem] and not source:contains(bodyItem)
    and (destination.items[bodyItem] and 1 or 0) == bodyDestinationCount + 1,
    "actual native body completion moves the captured original once and cannot be replayed")

local panelClass = {}
panelClass.__index = panelClass
function panelClass:derive(name)
    local class = { Type = name, __index = nil }
    class.__index = class
    setmetatable(class, { __index = self })
    class.new = function(classTable, x, y, width, height, title, target, onclick)
        return setmetatable({
            x = x, y = y, width = width, height = height, title = title,
            target = target, onclick = onclick, enable = true, onClickArgs = {},
        }, classTable)
    end
    return class
end
function panelClass:new(x, y, width, height)
    return setmetatable({ x = x, y = y, width = width, height = height }, self)
end
function panelClass:initialise() end
function panelClass:setVisible(visible) self.visible = visible end
function panelClass:getIsVisible() return self.visible end
function panelClass:isMouseOver() return false end
function panelClass:setX(value) self.x = value end
function panelClass:setY(value) self.y = value end
function panelClass:getY() return self.y end
function panelClass:setWidth(value) self.width = value end
function panelClass:setHeight(value) self.height = value end
local buttonEnvironment = setmetatable({
    require = function() end, ISPanel = panelClass, table = table,
    UIFont = { Small = "small" },
    UITransition = { new = function() return {} end },
    getTextManager = function()
        return { MeasureStringX = function() return 10 end }
    end,
    getSoundManager = function() return { playUISound = function() end } end,
}, { __index = _G })
local buttonChunk = assert(loadfile(root .. "/client/ISUI/ISButton.lua"))
setfenv(buttonChunk, buttonEnvironment)
buttonChunk()
local buttonCleanupCalls, buttonActivationCalls = 0, 0
local buttonDrag = { bodyItem }
local buttonEnv
buttonEnv = setmetatable({
    require = function(path)
        if path == "modelus-core/Tables" then return loadTables(buttonEnv) end
    end,
    ISButton = buttonEnvironment.ISButton,
    ISMouseDrag = {},
    ModelusNearbyLootPane = {},
    ModelusNearbyLootTransfer = transferModule,
    getText = function(key) return key end,
    getMouseX = function() return 0 end, getMouseY = function() return 0 end,
    pairs = pairs, ipairs = ipairs, type = type, pcall = pcall,
    setmetatable = setmetatable, table = table, select = select, tostring = tostring,
}, { __index = function(_, key)
    if key == "next" or key == "xpcall" then return nil end
    return _G[key]
end })
expect(buttonEnv.next == nil and buttonEnv.xpcall == nil,
    "native page integration sandbox hides unavailable APIs")
local pageChunk = assert(loadfile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua"))
setfenv(pageChunk, buttonEnv)
local buttonIntegration = pageChunk()
buttonIntegration.nativePaneMouseUp = function(focus)
    buttonCleanupCalls = buttonCleanupCalls + 1
    focus.dragging = nil
end
local buttonPage = {
    player = 0, onCharacter = false, buttonSize = 32, backpacks = {}, inventoryPane = {},
    headerDraws = {},
    drawTextRight = function(self, text) self.headerDraws[#self.headerDraws + 1] = text end,
    prerender = function(self)
        self:drawTextRight("Floor weight/capacity")
        self:drawTextRight("IGUI_ModelusNearbyLootTitle")
    end,
    containerButtonPanel = {
        height = 32,
        addChild = function(self, child) self.child = child end,
        setScrollHeight = function(self, height) self.scrollHeight = height end,
        getHeight = function(self) return self.height end,
    },
}
function buttonPage.containerButtonPanel:getScrollHeight() return self.scrollHeight or self.height end
expect(buttonIntegration.attach(buttonPage), "selector attaches as a UI-only child using the actual native ISButton class")
buttonPage.modelusNearbyLootState = { active = true }
buttonPage:prerender()
expect(#buttonPage.headerDraws == 1 and buttonPage.headerDraws[1] == "IGUI_ModelusNearbyLootTitle",
    "Nearby header replaces misleading backing-floor weight and capacity during native prerender")
local nativeSquare = buttonPage.modelusNearbySquare
nativeSquare.onclick = function() buttonActivationCalls = buttonActivationCalls + 1 end
nativeSquare:onMouseUp(0, 0)
expect(buttonActivationCalls == 0 and nativeSquare.pressed == false,
    "actual ISButton mouse-up without a press does not dispatch a late selector click")
local cleanupFocus = {
    onMouseUp = function() buttonCleanupCalls = buttonCleanupCalls + 1 end,
}
buttonEnv.ISMouseDrag.dragging, buttonEnv.ISMouseDrag.draggingFocus = buttonDrag, cleanupFocus
expect(nativeSquare:onMouseUp(0, 0) == true and buttonActivationCalls == 0
    and buttonCleanupCalls == 1 and buttonEnv.ISMouseDrag.dragging == nil,
    "actual native selector override consumes a drag release without prior square mouse-down or activation")

local nativePaneEnvironment = setmetatable({
    require = function() end, ISPanel = panelClass,
    getCore = function()
        return { getGoodHighlitedColor = function() return { r = 1, g = 1, b = 1, a = 1 } end }
    end,
    instanceof = function(value, class)
        return class == "InventoryItem" and value and value.__nativeInventoryItem == true
    end,
    getSpecificPlayer = function(index) return index == 0 and actor end,
    isShiftKeyDown = function() return false end,
    isCtrlKeyDown = function() return false end,
    table = table, pairs = pairs, ipairs = ipairs, type = type, math = math,
}, { __index = _G })
local nativePaneChunk = assert(loadfile(root .. "/client/ISUI/ISInventoryPane.lua"))
setfenv(nativePaneChunk, nativePaneEnvironment)
nativePaneChunk()
featureEnv.ISInventoryPane = nativePaneEnvironment.ISInventoryPane
original.__nativeInventoryItem, bodyItem.__nativeInventoryItem = true, true
local nativeGroup = { items = { original, original, bodyItem } }
local nativeExpanded = nativePaneEnvironment.ISInventoryPane.getActualItems({ nativeGroup, original })
expect(#nativeExpanded == 2 and nativeExpanded[1] == original and nativeExpanded[2] == bodyItem,
    "actual native getActualItems skips the sentinel and deduplicates original references")
local nativeGroupBatch = transferModule.capture(actor, { nativeGroup }, {
    [original] = featureRow,
    [bodyItem] = bodyFeatureRow,
})
expect(nativeGroupBatch and nativeGroupBatch.records[original] and nativeGroupBatch.records[bodyItem],
    "captured native mixed-source group freezes both real originals without sentinel provenance")

local nativeDrag = {}
nativePaneEnvironment.ISMouseDrag = nativeDrag
local nativeWorldDrops = 0
local secondarySource = { items = {} }
local nativeTutorial = false
local tutorialSourceCleanupCalls = 0
containerMethods(secondarySource, false)
destination.items[bodyItem], secondarySource.items[bodyItem], bodyItem.container = nil, true, secondarySource
bodyFeatureRow.source, bodyFeatureRow.root = secondarySource, secondarySource
local nativeRows = { featureRow, bodyFeatureRow }
local nativeAdapterEnvironment
local activeNativeDropPage
nativeAdapterEnvironment = setmetatable({
    require = function(path)
        if path == "modelus-core/Tables" then return loadTables(nativeAdapterEnvironment) end
    end,
    ModelusNearbyLootModel = {
        collectRows = function() return { available = true, rows = nativeRows } end,
        validateRow = function(_, row) return row.item:getContainer() == row.source end,
    },
    ModelusAutoLootSources = { collectSnapshot = function() return {} end },
    ModelusAutoTidyRuntime = { transactions = {} },
    ISInventoryPane = nativePaneEnvironment.ISInventoryPane,
    ISInventoryPaneDraggedItems = nativePaneEnvironment.ISInventoryPaneDraggedItems,
    ISInventoryTransferUtil = {
        newInventoryTransferAction = function(...)
            nativeAdapterEnvironment.contextFactoryCalls = (nativeAdapterEnvironment.contextFactoryCalls or 0) + 1
            return { character = select(1, ...), arguments = { ... }, begin = function() end }
        end,
    },
    luautils = { walkToContainer = function()
        nativeAdapterEnvironment.contextWalkCalls = (nativeAdapterEnvironment.contextWalkCalls or 0) + 1
        return true
    end },
    ISTimedActionQueue = {
        add = function(action)
            nativeAdapterEnvironment.contextQueueCalls = (nativeAdapterEnvironment.contextQueueCalls or 0) + 1
            return action
        end,
        addAfter = function(_, action) return action end,
    },
    ISMouseDrag = nativeDrag,
    ISInventoryPaneContextMenu = {
        dropItem = function(item, playerNum)
            expect(item == original and playerNum == 0, "world release dispatches the exact captured original")
            nativeWorldDrops = nativeWorldDrops + 1
        end,
    },
    isForceDropHeavyItem = function() return false end,
    ISPanel = panelClass,
    ISToolTip = panelClass,
    ISButton = buttonEnvironment.ISButton,
    ISResizeWidget = panelClass,
    UIFont = { Small = "small" },
    getTextManager = function() return { getFontHeight = function() return 14 end } end,
    Events = {
        OnContainerUpdate = { Add = function(callback) nativeAdapterEnvironment.containerUpdateCallback = callback end },
        OnKeyPressed = { Add = function() end },
        OnGameStart = { Add = function() end },
        OnTick = { Add = function() end },
    },
    ISLootWindowContainerControls = {},
    ISInventoryWindowControlHandler_TransferAll = {
        shouldBeVisible = function() return true end, perform = function() end,
    },
    ISInventoryWindowControlHandler_TransferSameType = {
        shouldBeVisible = function() return true end, perform = function() end,
        getItemsToTransfer = function() return {}, {} end,
    },
    ISInventoryTransferAction = { Type = "ISInventoryTransferAction" },
    ISGrabCorpseItem = { Type = "ISGrabCorpseItem" },
    ISEquipHeavyItem = { Type = "ISEquipHeavyItem" },
    ISTimedActionQueue = { add = function(action) return action end, addAfter = function(_, action) return action end },
    getSpecificPlayer = function(index) return index == 0 and actor end,
    getPlayerHotbar = function() return {} end,
    getTimestampMs = function() return 1000 end,
    getMouseX = function() return 100 end, getMouseY = function() return 100 end,
    isMouseButtonDown = function() return false end,
    isCtrlKeyDown = function() return false end,
    getPlayerInventory = function()
        return { inventory = destination, inventoryPane = { selected = {} } }
    end,
    getPlayerLoot = function()
        return activeNativeDropPage or { inventory = source, inventoryPane = { selected = {} } }
    end,
    getCore = function()
        return {
            isTutorial = function() return nativeTutorial end, setIsSelectingAll = function() end,
            getOptionInventoryContainerSize = function() return 3 end,
            getOptionFontSizeReal = function() return 1 end,
        }
    end,
    UIManager = { getUI = function()
        local visibleUI = nativeAdapterEnvironment.visibleUI
        return {
            size = function() return #visibleUI end,
            get = function(_, index) return visibleUI[index + 1] end,
        }
    end },
    instanceof = nativePaneEnvironment.instanceof,
    ItemType = {}, ItemTag = {}, getText = function(key) return key end,
    table = table, pairs = pairs, ipairs = ipairs,
    type = type, pcall = pcall, select = select, setmetatable = setmetatable,
    tostring = tostring, error = error, math = math,
}, { __index = function(_, key)
    if key == "next" or key == "xpcall" then return nil end
    return _G[key]
end })
expect(nativeAdapterEnvironment.next == nil and nativeAdapterEnvironment.xpcall == nil,
    "native adapter sandbox hides unavailable APIs")
local nativePageChunk = assert(loadfile(root .. "/client/ISUI/ISInventoryPage.lua"))
nativeAdapterEnvironment.table = setmetatable({
    wipe = function(value) for key in pairs(value) do value[key] = nil end end,
}, { __index = table })
setfenv(nativePageChunk, nativeAdapterEnvironment)
nativePageChunk()
nativeAdapterEnvironment.ISInventoryPage = nativeAdapterEnvironment.ISInventoryPage
nativePaneEnvironment.table = nativeAdapterEnvironment.table
nativePaneEnvironment.ISInventoryPage = nativeAdapterEnvironment.ISInventoryPage
nativePaneEnvironment.getPlayerInventory = function()
    return { mouseOverButton = nil, inventoryPane = { isMouseOver = function() return false end } }
end
nativePaneEnvironment.getPlayerLoot = function()
    return activeNativeDropPage or { mouseOverButton = nil, inventoryPane = { isMouseOver = function() return false end } }
end
local nativeContextChunk = assert(loadfile(root .. "/client/ISUI/ISInventoryPaneContextMenu.lua"))
setfenv(nativeContextChunk, nativeAdapterEnvironment)
nativeContextChunk()
nativeAdapterEnvironment.ISInventoryPaneContextMenu.dropItem = function(item, playerNum)
    expect(item == original and playerNum == 0, "world release dispatches the exact captured original")
    nativeWorldDrops = nativeWorldDrops + 1
end
nativeAdapterEnvironment.ISBaseTimedAction = baseAction
nativeAdapterEnvironment.forceDropHeavyItems = function() nativeAdapterEnvironment.heavyForceDrops =
    (nativeAdapterEnvironment.heavyForceDrops or 0) + 1 end
nativeAdapterEnvironment.sendRemoveItemFromContainer = function() end
nativeAdapterEnvironment.sendAddItemToContainer = function() end
nativeAdapterEnvironment.sendEquip = function() end
nativeAdapterEnvironment.isClient = function() return false end
nativeAdapterEnvironment.isServer = function() return false end
local heavyChunk = assert(loadfile(root .. "/shared/TimedActions/ISEquipHeavyItem.lua"))
setfenv(heavyChunk, nativeAdapterEnvironment)
heavyChunk()
nativeAdapterEnvironment.ISEquipHeavyItem = nativeAdapterEnvironment.ISEquipHeavyItem
local queueBase = {}
function queueBase:derive(name)
    local class = { Type = name }
    class.__index = class
    return setmetatable(class, { __index = self })
end
nativeAdapterEnvironment.ISBaseObject = queueBase
for _, stateName in ipairs({
    "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
    "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState",
}) do
    nativeAdapterEnvironment[stateName] = { instance = function() return {} end }
end
local queueChunk = assert(loadfile(root .. "/client/TimedActions/ISTimedActionQueue.lua"))
setfenv(queueChunk, nativeAdapterEnvironment)
queueChunk()
local nativeTransferChunk = assert(loadfile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua"))
setfenv(nativeTransferChunk, nativeAdapterEnvironment)
local nativeTransfer = nativeTransferChunk()
nativeAdapterEnvironment.ModelusNearbyLootTransfer = nativeTransfer
nativeAdapterEnvironment.ModelusNearbyLootInventoryPage = nil
local nativePageIntegrationChunk = assert(loadfile(
    "mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua"))
setfenv(nativePageIntegrationChunk, nativeAdapterEnvironment)
local nativePageIntegration = nativePageIntegrationChunk()
expect(nativePageIntegration.install({}), "native page source installs Nearby lifecycle wrappers")
local resizedPage = {
    player = 0, onCharacter = false, width = 500, buttonSize = 32, backpacks = {},
    buttonPool = {}, inventoryPane = { setWidth = function(self, width) self.width = width end },
    containerButtonPanel = {
        height = 64, setWidth = function(self, width) self.width = width end,
        setX = function(self, x) self.x = x end,
        addChild = function(self, child) self.child = child end,
        setScrollHeight = function(self, height) self.scrollHeight = height end,
        getHeight = function(self) return self.height end,
    },
    inventory = {}, title = "Floor",
    selectedButton = {},
}
function resizedPage.containerButtonPanel:getScrollHeight() return self.scrollHeight or self.height end
function resizedPage:isVisible() return true end
local resizedPhysicalButton = {
    inventory = {}, setY = function(self, y) self.y = y end,
    setWidth = function(self, width) self.width = width end,
    setHeight = function(self, height) self.height = height end,
    forceImageSize = function(self, width, height) self.imageWidth, self.imageHeight = width, height end,
    setBackgroundRGBA = function() end,
}
resizedPage.backpacks[1] = resizedPhysicalButton
resizedPage.selectedButton = resizedPhysicalButton
expect(nativePageIntegration.attach(resizedPage), "nearby selector attaches to the installed native page")
local backingFloor = {}
resizedPage.modelusNearbyLootState = { active = true, floor = backingFloor }
resizedPage.inventory = backingFloor
resizedPage.inventoryPane.inventory = backingFloor
resizedPage.selectedButton = resizedPage.modelusNearbySquare
local resizedReturn = resizedPage.onInventoryContainerSizeChanged and resizedPage:onInventoryContainerSizeChanged()
    or nativeAdapterEnvironment.ISInventoryPage.onInventoryContainerSizeChanged(resizedPage)
expect(resizedPage.buttonSize == 48 and resizedPage.modelusNearbySquare.width == 48
    and resizedPage.modelusNearbySquare.height == 48 and resizedPage.selectedButton == resizedPage.modelusNearbySquare
    and resizedPage.inventory == backingFloor and resizedPage.inventoryPane.inventory == backingFloor
    and resizedPage.title == "IGUI_ModelusNearbyLootTitle" and resizedPhysicalButton.width == 48,
    "actual native icon-size change preserves Nearby selection, stable backing, and selector dimensions")
activeNativeDropPage = resizedPage
local nativeQueue = nativeAdapterEnvironment.ISTimedActionQueue.getTimedActionQueue(actor)
local nativePutCallsBefore = #nativeQueue.queue
expect(nativeAdapterEnvironment.ISInventoryPaneContextMenu.onPutItems({ original }, 0) == false
    and (nativeAdapterEnvironment.contextQueueCalls or 0) == nativePutCallsBefore,
    "actual native implicit Put callback is rejected while Nearby is active")
resizedPage.modelusNearbyLootState = nil
backingFloor.getType = function() return "inventory" end
backingFloor.isItemAllowed = function() return true end
nativeAdapterEnvironment.ISInventoryPaneContextMenu.onPutItems({ original }, 0)
expect((nativeAdapterEnvironment.contextWalkCalls or 0) == 1
    and (nativeAdapterEnvironment.contextFactoryCalls or 0) == 1
    and #nativeQueue.queue == nativePutCallsBefore + 1,
    "actual native implicit Put behavior remains intact in ordinary physical mode ("
        .. tostring(nativeAdapterEnvironment.contextWalkCalls) .. "/"
        .. tostring(nativeAdapterEnvironment.contextFactoryCalls) .. "/"
        .. tostring(#nativeQueue.queue) .. ")")
resizedPage.modelusNearbyLootState = { active = true, floor = backingFloor }
resizedPage.inventoryPane.isMouseOver = function() return false end
resizedPage.modelusNearbySquare.getIsVisible = function() return true end
resizedPage.modelusNearbySquare.isPointOver = function() return true end
resizedPage.containerButtonPanel.isPointOver = function() return true end
nativeAdapterEnvironment.getMouseX = function() return 10 end
nativeAdapterEnvironment.getMouseY = function() return 10 end
destination.items[original], source.items[original], original.container = nil, true, source
local queuedActionStarted = 0
local queuedNativeAction = setmetatable({
    Type = nativeClass.Type, character = actor, item = original, srcContainer = source,
    destContainer = destination, begin = function() queuedActionStarted = queuedActionStarted + 1 end,
    isValid = function() return true end, transferItem = function(_, item) return item end,
    canMergeAction = function() return true end,
}, nativeClass)
local queueBatch = nativeTransfer.capture(actor, { original }, {
    [original] = featureRow,
})
local queueBeforeFeature = #nativeAdapterEnvironment.ISTimedActionQueue.getTimedActionQueue(actor).queue
local actualQueueResult = nativeTransfer.withBatch(queueBatch, function()
    return nativeAdapterEnvironment.ISTimedActionQueue.add(queuedNativeAction)
end)
expect(actualQueueResult ~= nil and queuedActionStarted == 0
    and #nativeAdapterEnvironment.ISTimedActionQueue.getTimedActionQueue(actor).queue == queueBeforeFeature + 1
    and queuedNativeAction.Type == "ModelusNearbyLootTransferAction"
    and queuedNativeAction.modelusNearbyBatch == queueBatch,
    "actual native timed-action queue preserves an unrelated busy queue and decorates the inserted Nearby action")
local nativeAdapterChunk = assert(loadfile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootPane.lua"))
setfenv(nativeAdapterChunk, nativeAdapterEnvironment)
local nativeAdapter = nativeAdapterChunk()
local nativePane = setmetatable({
    player = 0, selected = {}, items = { nativeGroup }, collapsed = { Mixed = false },
    mouseOverOption = 1, column2 = 0, column3 = 100, itemHgt = 18,
    itemSortFunc = function(left, right) return left.name < right.name end,
    inventory = { setDrawDirty = function() end },
    collapseAll = { setVisible = function() end }, expandAll = { setVisible = function() end },
    updateScrollbars = function() end, updateTooltip = function() end,
    updateWorldObjectHighlight = function() end, isMouseOver = function() return false end,
    onMouseMove = function() end,
    draggedItems = { reset = function(self)
        tutorialSourceCleanupCalls = tutorialSourceCleanupCalls + 1
        self.items, self.itemNotOK = {}, {}
    end },
}, nativePaneEnvironment.ISInventoryPane)
local aggregateLootCalls = 0
function nativePane:transferItemsByWeight(items, target)
    expect(target == destination and #items == 2
        and ((items[1] == original and items[2] == bodyItem)
            or (items[1] == bodyItem and items[2] == original)),
        "aggregate lootAll dispatches cached direct originals to the player inventory, not the floor backing")
    aggregateLootCalls = aggregateLootCalls + 1
end
function original:isUnwanted() return false end
function bodyItem:isUnwanted() return false end
function actor:nullifyAiming() end
local nativePage = {
    inventoryPane = nativePane, selectedSqDrop = true, render3DItems = { original },
}
nativePane.inventoryPage = nativePage
nativeAdapterEnvironment.visibleUI = {}
local nativeState = { player = actor, active = true, dirty = true, rowsByItem = {} }
expect(nativeAdapter.install(nativePage, nativeState),
    "aggregate adapter installs on an instance of the actual native pane class")
local nativeHelper = setmetatable({
    playerNum = 0, inventoryPane = nativePane, items = { original, bodyItem },
    itemNotOK = {},
}, { __index = nativePaneEnvironment.ISInventoryPaneDraggedItems })
nativeHelper:update()
expect(nativeHelper.itemNotOK[original] == true and nativeHelper.itemNotOK[bodyItem] == true,
    "actual native dragged-items preview rejects every original over the aggregate square")
resizedPage.modelusNearbySquare.isPointOver = function() return false end
resizedPage.mouseOverButton = { inventory = destination }
local physicalContainer, physicalKind = nativeHelper:getDropContainer()
expect(physicalKind == "button" and physicalContainer == destination,
    "actual native drop resolver still accepts a physical icon while Nearby is selected")
nativePane:onMouseDown(5, 5)
local frozenNativePayload = nativeDrag.dragging
local frozenNativeBatch = nativeTransfer.getDragBatch(frozenNativePayload)
expect(frozenNativePayload and #frozenNativePayload == 1 and frozenNativePayload[1] == nativeGroup
    and frozenNativeBatch and frozenNativeBatch.records[original]
    and frozenNativeBatch.records[bodyItem] and frozenNativeBatch.records[nativeGroup] == nil,
    "actual native mouse-down selection creates a grouped payload whose frozen provenance contains only originals")

destination.items[original], source.items[original], original.container = nil, true, source
destination.items[bodyItem], secondarySource.items[bodyItem], bodyItem.container = nil, true, secondarySource
local function releaseNativeDrag(uiUnderPointer)
    nativeAdapterEnvironment.visibleUI = uiUnderPointer and {
        { isPointOver = function() return true end },
    } or {}
    nativeDrag.dragging = { original }
    nativeDrag.draggingFocus = nativePane
    nativeTransfer.captureDrag(nativePane, nativeDrag.dragging)
    nativePane:update()
    expect(nativeDrag.dragging == nil and nativeDrag.draggingFocus == nil
        and nativePane.draggedItems.items ~= nil and next(nativePane.draggedItems.items) == nil,
        "adapted native source update cleans every released gesture")
end
releaseNativeDrag(true)
expect(nativeWorldDrops == 0, "square/unrelated UI hit-testing never falls through to a world-floor drop")
releaseNativeDrag(false)
expect(nativeWorldDrops == 1, "outside-all-UI release uses native dropItem dispatch for the eligible captured item")
nativeTutorial = true
nativePane.column2, nativePane.column3, nativePane.downX, nativePane.downY = 100, 200, -10, -10
nativePane.headerHgt, nativePane.itemHgt = 0, 18
nativeDrag.dragging, nativeDrag.draggingFocus = { original }, nativePane
nativeTransfer.captureDrag(nativePane, nativeDrag.dragging)
local tutorialResetsBefore = tutorialSourceCleanupCalls
nativePane:update()
expect(nativeWorldDrops == 1 and nativeDrag.dragging == nil and nativeDrag.draggingFocus == nil
    and tutorialSourceCleanupCalls == tutorialResetsBefore + 1,
    "tutorial release delegates source-local cleanup to the real native mouse-up without world-drop dispatch or duplicate helper reset")
nativeTutorial = false
local aggregateLootResult = nativePane:lootAll()
expect(aggregateLootResult == true and aggregateLootCalls == 1,
    "active native lootAll uses the Nearby model rather than enumerating the backing floor ("
        .. tostring(aggregateLootResult) .. "/" .. tostring(aggregateLootCalls)
        .. "/active=" .. tostring(nativePane.modelusNearbyLootState.active)
        .. "/rows=" .. tostring(nativePane.modelusNearbyLootState.rows and #nativePane.modelusNearbyLootState.rows)
        .. "/sources=" .. tostring(original:getContainer() == source) .. ":" .. tostring(bodyItem:getContainer() == source) .. ")")

local mergeItem = { container = source, __nativeInventoryItem = true }
function mergeItem:getContainer() return self.container end
function mergeItem:getID() return 43 end
destination.items[original], source.items[original], original.container = nil, true, source
local mergeRows = {
    [original] = featureRow,
    [mergeItem] = { item = mergeItem, itemId = 43, source = source, root = source, kind = "furniture" },
}
local mergeBatch = nativeTransfer.capture(actor, { original, mergeItem }, mergeRows)
local nativeMergeOne = setmetatable({
    Type = "ISInventoryTransferAction", character = actor, item = original,
    srcContainer = source, destContainer = destination, allowMissingItems = false,
}, nativeClass)
local nativeMergeTwo = setmetatable({
    Type = "ISInventoryTransferAction", character = actor, item = mergeItem,
    srcContainer = source, destContainer = destination, allowMissingItems = false,
}, nativeClass)
nativeTransfer.withBatch(mergeBatch, function()
    nativeAdapterEnvironment.ISTimedActionQueue.add(nativeMergeOne)
    nativeAdapterEnvironment.ISTimedActionQueue.add(nativeMergeTwo)
end)
expect(nativeMergeOne.Type == "ModelusNearbyLootTransferAction"
    and nativeMergeTwo.Type == nativeMergeOne.Type
    and nativeMergeOne:canMergeAction(nativeMergeTwo),
    "actual native same-source merge remains enabled only for actions sharing one captured gesture token")

local mergeQueue = { queue = { nativeMergeOne, nativeMergeTwo } }
function mergeQueue:indexOf(action)
    for index, value in ipairs(self.queue) do if value == action then return index end end
    return -1
end
function mergeQueue:addToQueue(action)
    self.queue[#self.queue + 1] = action
end
function mergeQueue:isCurrentActionAddingOtherActions() return false end
nativeAdapterEnvironment.ISTimedActionQueue.getTimedActionQueue = function() return mergeQueue end
environment.ISTimedActionQueue.getTimedActionQueue = function() return mergeQueue end
nativeAdapterEnvironment.round = function(value) return value end
environment.round = nativeAdapterEnvironment.round
local queueTable = setmetatable({
    wipe = function(value) for key in pairs(value) do value[key] = nil end end,
}, { __index = table })
nativeAdapterEnvironment.table, environment.table = queueTable, queueTable
original.getWeight, original.getFullType = function() return 0.05 end, function() return "Base.Bandage" end
mergeItem.getWeight, mergeItem.getFullType = function() return 0.05 end, function() return "Base.Bandage" end
nativeMergeOne.queueList = {}
nativeMergeOne:checkQueueList()
expect(#mergeQueue.queue == 1
    and nativeMergeOne.queueList[1].items[1] == mergeItem
    and nativeMergeOne.modelusNearbyBatch.records[mergeItem] ~= nil
    and nativeMergeTwo.item == nil,
    "actual native checkQueueList absorbs a guarded merge while the shared batch retains wiped-item provenance ("
        .. tostring(#mergeQueue.queue) .. "/" .. tostring(nativeMergeOne.queueList[1]
            and nativeMergeOne.queueList[1].items[1] == mergeItem) .. "/"
        .. tostring(nativeMergeOne.modelusNearbyBatch.records[mergeItem] ~= nil) .. "/"
        .. tostring(nativeMergeTwo.item == nil) .. ")")

local movePane = setmetatable({
    player = 0, contextButton1 = { setVisible = function() end },
    contextButton2 = { setVisible = function() end }, contextButton3 = { setVisible = function() end },
    getMouseX = function() return 20 end, getMouseY = function() return 10 end,
    isMouseOverScrollBar = function() return false end,
    column2 = 0, column3 = 100, headerHgt = 0, itemHgt = 18,
    dragging = true, draggingX = 10, draggingY = 10, dragStarted = false,
    selected = {}, items = {}, doButtons = function() end,
}, nativePaneEnvironment.ISInventoryPane)
nativePaneEnvironment.ISInventoryPane.onMouseMove(movePane, 10, 0)
expect(movePane.dragStarted == true,
    "actual native onMouseMove retains its four-pixel drag threshold")
movePane.dragging, movePane.dragStarted = nil, false
nativePaneEnvironment.ISInventoryPane.onMouseMove(movePane, 10, 0)
expect(movePane.mouseOverOption == 1,
    "actual native onMouseMove retains its native row hit-test")

nativePaneEnvironment.timSort = table.sort
local sortSourceA, sortSourceB = {}, {}
local function nativeList(items)
    return {
        size = function() return #items end,
        get = function(_, index) return items[index + 1] end,
    }
end
local function sortableItem(name, weight, parent)
    local item = { name = name, weight = weight, container = parent }
    function item:getContainer() return self.container end
    function item:getDisplayName() return self.name end
    function item:getUnequippedWeight() return self.weight end
    return item
end
local sortLight = sortableItem("Light", 0.1, sortSourceA)
local sortHeavy = sortableItem("Heavy", 0.8, sortSourceB)
function sortSourceA:getItems() return nativeList({ sortLight }) end
function sortSourceB:getItems() return nativeList({ sortHeavy }) end
local nativeSortItems = { sortHeavy, sortLight }
nativePaneEnvironment.ISInventoryPane.sortItemsByTypeAndWeight({}, nativeSortItems)
expect(nativeSortItems[1] == sortLight and nativeSortItems[2] == sortHeavy,
    "actual native sortItemsByTypeAndWeight orders original items by display-group weight")

local renderCalls = 0
local renderPane = setmetatable({
    player = 0, items = {}, itemslist = {}, selected = {}, collapsed = {},
    inventory = {
        isDrawDirty = function() return false end,
        isLockedToCharacter = function() return false end,
    },
    updateScrollbars = function() end, drawRectStatic = function() renderCalls = renderCalls + 1 end,
    getMouseX = function() return 0 end, getMouseY = function() return 0 end,
    getYScroll = function() return 0 end, getHeight = function() return 100 end,
    setScrollHeight = function() end, setScrollWidth = function() end,
    column2 = 100, height = 100, width = 200, headerHgt = 20, itemHgt = 18,
    doController = false, refreshContainer = function() end,
}, nativePaneEnvironment.ISInventoryPane)
nativePaneEnvironment.ISInventoryPane.renderdetails(renderPane, false)
expect(renderCalls == 2 and #renderPane.items == 0,
    "actual native renderdetails executes its original empty-list/header drawing path")

local heavyItem = { container = source, id = 88, __nativeInventoryItem = true }
function heavyItem:getID() return self.id end
function heavyItem:getContainer() return self.container end
function heavyItem:setJobType() end
function heavyItem:setJobDelta() end
source.items[heavyItem] = true
source.DoRemoveItem = function(self, item)
    self.items[item] = nil
    item.container = nil
end
function destination:AddItem(item)
    self.items[item] = true
    item.container = self
end
function actor:setPrimaryHandItem(item) self.primaryHand = item end
function actor:setSecondaryHandItem(item) self.secondaryHand = item end
local heavyRow = { item = heavyItem, itemId = 88, source = source, root = source, kind = "furniture" }
local heavyBatch = nativeTransfer.capture(actor, { heavyItem }, { [heavyItem] = heavyRow })
local heavyAction = nativeAdapterEnvironment.ISEquipHeavyItem:new(actor, heavyItem)
expect(heavyAction.item == heavyItem and heavyItem:getContainer() == source
    and type(source.DoRemoveItem) == "function",
    "actual heavy action fixture retains the captured original and its real source")
nativeTransfer.withBatch(heavyBatch, function()
    nativeAdapterEnvironment.ISTimedActionQueue.add(heavyAction)
end)
local heavyOk, heavyCompleted = pcall(heavyAction.complete, heavyAction)
expect(heavyOk, "actual guarded heavy completion does not throw (" ..
    tostring(heavyAction.item:getContainer() == source) .. "/" ..
    tostring(type(heavyAction.item:getContainer().DoRemoveItem)) .. "/" ..
    tostring(heavyAction.item == heavyItem) .. ")")
expect(heavyBatch.attempted and heavyBatch.attempted[heavyItem] == true
    and heavyItem:getContainer() == destination,
    "actual heavy native completion records its one attempt and updates membership")
local repeatOk, heavyRepeated = pcall(heavyAction.complete, heavyAction)
expect(repeatOk, "second guarded heavy completion is safely rejected")
expect(heavyAction.modelusNearbyBatch == heavyBatch and heavyCompleted == true and heavyRepeated == nil
    and destination:contains(heavyItem) and actor.primaryHand == heavyItem and actor.secondaryHand == heavyItem
    and nativeAdapterEnvironment.heavyForceDrops == 1,
    "actual native ISEquipHeavyItem complete moves and equips the captured original once through its guarded completion")
return assertions
