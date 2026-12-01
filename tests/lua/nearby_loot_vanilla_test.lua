local loadedTables = {}
local function loadTables(env)
    if loadedTables[env] then return loadedTables[env] end
    local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Tables.lua"))
    setfenv(chunk, env)
    loadedTables[env] = chunk()
    return loadedTables[env]
end

local root = os.getenv("MODELUS_VANILLA_LUA_DIR")
if root == nil then print("SKIP Nearby Loot native-source suite: MODELUS_VANILLA_LUA_DIR is not set"); return 0 end
assert(root ~= "", "Nearby Loot native-source fixture: MODELUS_VANILLA_LUA_DIR is empty")
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function read(path)
    local file = assert(io.open(root .. "/" .. path, "r"), "Nearby Loot native-source fixture missing " .. path)
    local value = file:read("*a")
    file:close()
    return value
end
for _, path in ipairs({
    "client/ISUI/ISButton.lua",
    "client/TimedActions/ISTimedActionQueue.lua",
    "shared/TimedActions/ISEquipHeavyItem.lua",
}) do
    local file = assert(io.open(root .. "/" .. path, "r"), "Nearby Loot native-source fixture missing " .. path)
    file:close()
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
do
    local pageSource = read("client/ISUI/ISInventoryPage.lua")
    local function extractMethod(marker)
        local markerStart = assert(pageSource:find(marker, 1, true), "missing installed ISInventoryPage method " .. marker)
        local functionStart = pageSource:find("function", markerStart, true)
        local depth, index = 0, functionStart
        while index <= #pageSource do
            local char, nextChar = pageSource:sub(index, index), pageSource:sub(index + 1, index + 1)
            if char == "'" or char == '"' then
                local quote = char
                index = index + 1
                while index <= #pageSource do
                    local current = pageSource:sub(index, index)
                    if current == "\\" then index = index + 2
                    elseif current == quote then index = index + 1; break
                    else index = index + 1 end
                end
            elseif char == "-" and nextChar == "-" then
                local newline = pageSource:find("\n", index + 2, true)
                index = newline and newline + 1 or #pageSource + 1
            elseif char:match("[%a_]") then
                local finish = index
                while pageSource:sub(finish, finish):match("[%w_]") do finish = finish + 1 end
                local word = pageSource:sub(index, finish - 1)
                if word == "function" or word == "if" or word == "do" or word == "repeat" then
                    depth = depth + 1
                elseif word == "end" or word == "until" then
                    depth = depth - 1
                    if depth == 0 then
                        local lineStart = pageSource:sub(1, functionStart):match(".*()\n")
                        return pageSource:sub(lineStart and lineStart + 1 or 1, finish - 1)
                    end
                end
                index = finish
            else
                index = index + 1
            end
        end
        error("unterminated installed ISInventoryPage method " .. marker)
    end
    local nativeCounters = { created=0, clears=0, processRemovals=0, adds=0, explored=0 }
    local floorPlayer, cell, currentSquare
    local function list(values)
        return { size=function() return #values end, get=function(_, index) return values[index + 1] end }
    end
    local function itemContainer(containerType)
        local container = { type=containerType, items={}, itemList={} }
        function container:getType() return self.type end
        function container:getItems() return list(self.itemList) end
        function container:contains(item) return self.items[item] == true end
        function container:isInCharacterInventory() return false end
        function container:getOutermostContainer() return self end
        function container:isLockedToCharacter() return false end
        function container:getContainingItem() return self.containingItem end
        function container:getParent() return nil end
        function container:isRemoveItemAllowed() return true end
        function container:setExplored(value) self.explored = value; nativeCounters.explored = nativeCounters.explored + 1 end
        function container:removeItemsFromProcessItems() nativeCounters.processRemovals = nativeCounters.processRemovals + 1 end
        function container:clear()
            nativeCounters.clears = nativeCounters.clears + 1
            self.items, self.itemList = {}, {}
        end
        function container:AddItem(item)
            nativeCounters.adds = nativeCounters.adds + 1
            self.items[item] = true
            self.itemList[#self.itemList + 1] = item
            item.container = self
        end
        function container:getMaxWeight() return 100 end
        return container
    end
    local pageApi = { floorContainer={} }
    local nativeTable = setmetatable({ wipe=function(value)
        for key in pairs(value) do value[key] = nil end
    end }, { __index=table })
    local nativePageEnv = setmetatable({
        ISInventoryPage=pageApi, ItemContainer={ new=function(kind)
            nativeCounters.created = nativeCounters.created + 1
            return itemContainer(kind)
        end },
        table=nativeTable, ipairs=ipairs, pairs=pairs, type=type, tostring=tostring,
        getText=function(key) return key end, getTextOrNull=function() return nil end,
        getSpecificPlayer=function() return floorPlayer end, getCell=function() return cell end,
        triggerEvent=function() end, isClient=function() return false end,
        instanceof=function() return false end, sqsContainers={}, sqsVehicles={},
        ISHandCraftPanel={}, ISBuildPanel={}, ContainerButtonIcons={ floor={} },
        IsoDirections={ NW=1,W=2,SW=3,NE=4,E=5,SE=6,N=7,S=8 },
        getTimestampMs=function() return 1 end,
    }, { __index=_G })
    local floorGetterChunk = assert(load(extractMethod("function ISInventoryPage.GetFloorContainer(")))
    setfenv(floorGetterChunk, nativePageEnv)
    floorGetterChunk()
    local refreshChunk = assert(load(extractMethod("function ISInventoryPage:refreshBackpacks(")))
    setfenv(refreshChunk, nativePageEnv)
    refreshChunk()
    local floorInventory = itemContainer("floor")
    local playerInventory = itemContainer("inventory")
    floorPlayer = {
        getX=function() return 0 end, getY=function() return 0 end, getZ=function() return 0 end,
        getCurrentSquare=function() return currentSquare end, getPlayerNum=function() return 0 end,
        getInventory=function() return playerInventory end, getVehicle=function() return nil end,
        getDir=function() return 0 end, getJoypadBind=function() return -1 end,
    }
    local squares = {}
    cell = { getGridSquare=function(_, x,y,z) return squares[x .. "," .. y .. "," .. z] end }
    local function worldSquare(x,y,z,reachable)
        local square = { world={}, reachable=reachable, statics={}, objects={} }
        function square:getWorldObjects() return list(self.world) end
        function square:getStaticMovingObjects() return list(self.statics) end
        function square:getObjects() return list(self.objects) end
        function square:getVehicleContainer() return nil end
        function square:canReachTo(target) return target.reachable ~= false end
        squares[x .. "," .. y .. "," .. z] = square
        return square
    end
    for dy=-1,1 do for dx=-1,1 do worldSquare(dx,dy,0,true) end end
    currentSquare = squares["0,0,0"]
    function currentSquare:getCell() return cell end
    squares["1,0,0"].reachable = false
    local function groundItem(id, fullType, category)
        local item = { id=id, fullType=fullType, category=category or "Item" }
        function item:getID() return self.id end
        function item:getContainer() return self.container end
        function item:getFullType() return self.fullType end
        function item:getCategory() return self.category end
        function item:getInventory() return self.inventory end
        function item:getTex() return nil end
        function item:getName() return self.fullType end
        function item:getVisual() return nil end
        function item:getClothingItem() return nil end
        return item
    end
    local groundA = groundItem(501, "Base.RippedSheets")
    local groundB = groundItem(502, "Base.RippedSheets")
    local groundBag = groundItem(503, "Base.KeyRing", "Container")
    groundBag.inventory = itemContainer("bag")
    groundBag.inventory.containingItem = groundBag
    local nestedControl = groundItem(504, "Base.Key1")
    nestedControl.keyId = 9876
    function nestedControl:getKeyId() return self.keyId end
    groundBag.inventory:AddItem(nestedControl)
    local adjacentItem = groundItem(505, "Base.Thread")
    local blockedItem = groundItem(506, "Base.Thread")
    local outsideItem = groundItem(507, "Base.Thread")
    local differentZItem = groundItem(508, "Base.Thread")
    local function worldObject(item)
        return { getItem=function() return item end }
    end
    currentSquare.world = { worldObject(groundA), worldObject(groundBag) }
    squares["-1,0,0"].world = { worldObject(groundB), worldObject(adjacentItem) }
    squares["1,0,0"].world = { worldObject(blockedItem) }
    worldSquare(2,0,0,true).world = { worldObject(outsideItem) }
    worldSquare(0,0,1,true).world = { worldObject(differentZItem) }
    local paneInventory = { inventory=playerInventory, hideButtons=function() end,
        bringToTop=function() end, refreshContainer=function() end }
    local page = {
        player=0, onCharacter=false, lookDir=0, backpacks={}, buttonPool={}, inventoryPane=paneInventory,
        inventory=playerInventory, containerButtonPanel={
            removeChild=function() end, setHeight=function() end, setY=function() end,
            setScrollHeight=function() end,
        },
        resizeWidget={ bringToTop=function() end }, resizeWidget2={ bringToTop=function() end },
        addContainerButton=function(self, inventory, _, name)
            local button={ inventory=inventory, name=name, capacity=100,
                setBackgroundRGBA=function() end, getBottom=function() return 1 end }
            self.backpacks[#self.backpacks + 1] = button
            return button
        end,
        checkExplored=function() end, refreshWeight=function() end, updateItemCount=function() end,
    }
    nativePageEnv.getSpecificPlayer=function(index) return index == 0 and floorPlayer end
    nativePageEnv.getCell=function() return cell end
    nativePageEnv.ISInventoryPage.GetFloorContainer(0)
    page.inventoryPane.inventory=playerInventory
    page.refreshBackpacks=pageApi.refreshBackpacks
    page:refreshBackpacks()

    local diagnostics = { observe=function() end }
    local sourcesEnvironment
    local function loadModule(path, moduleEnvironment)
        local chunk=assert(loadfile(path))
        setfenv(chunk,moduleEnvironment)
        return chunk()
    end
    local numbers=loadModule("mods/modelus/common/media/lua/shared/modelus-core/Numbers.lua",
        setmetatable({ math=math, type=type }, { __index=_G }))
    local modelusTables
    sourcesEnvironment=setmetatable({
        ModelusAutoLootSources={}, ModelusAutoLootDiagnostics=diagnostics,
        ModelusCoreDiagnostics={ writeLine=function() end }, ISInventoryPage=pageApi,
        isClient=function() return false end, instanceof=function() return false end,
        require=function(name)
            if name=="ISUI/ISInventoryPage" then return end
            if name=="auto-loot/AutoLootDiagnostics" then return diagnostics end
            if name=="modelus-core/Diagnostics" then return { writeLine=function() end } end
            if name=="modelus-core/Varargs" then
                return { pack=function(...) return { n=select("#",...), ... } end,
                    unpack=function(values,first,last) return table.unpack(values,first or 1,last or values.n or #values) end }
            end
            if name=="modelus-core/Numbers" then return numbers end
        end,
        ipairs=ipairs,pairs=pairs,type=type,tostring=tostring,pcall=pcall,
        table=nativeTable,math=math,string=string,
    }, { __index=_G })
    loadModule("mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua",sourcesEnvironment)
    local modelEnvironment=setmetatable({
        ModelusAutoLootSources=sourcesEnvironment.ModelusAutoLootSources,
        require=function(name) if name=="modelus-core/Numbers" then return numbers end end,
        instanceof=function(value, class) return class=="InventoryContainer" and value.category=="Container" end,
        getText=function(key) return key end,
        ipairs=ipairs,pairs=pairs,type=type,tostring=tostring,pcall=pcall,
        setmetatable=setmetatable,table=nativeTable,math=math,string=string,
    }, { __index=_G })
    local model=loadModule("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua",modelEnvironment)
    local nativeFloor=pageApi.floorContainer[1]
    do
        local modelFile=assert(io.open("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua","r"))
        local baselineSource=modelFile:read("*a")
        modelFile:close()
        local substitutions
        baselineSource,substitutions=baselineSource:gsub('if containerType == "floor" then return "floor", true end',
            'if containerType == "floor" then return nil, true end')
        expect(substitutions==1, "pre-floor classification mutation was applied")
        baselineSource,substitutions=baselineSource:gsub('if kind and %(%(root%.floor and kind == "floor"%) or not root%.floor%) then',
            'if not root.floor then')
        expect(substitutions==1, "pre-floor root mutation was applied")
        local baselineChunk=assert(load(baselineSource,"NearbyLootModel-pre-floor-baseline"))
        local baselineEnvironment=setmetatable({
            ModelusAutoLootSources=sourcesEnvironment.ModelusAutoLootSources,
            require=function(name) if name=="modelus-core/Numbers" then return numbers end end,
            instanceof=function() return false end,getText=function(key) return key end,
            ipairs=ipairs,pairs=pairs,type=type,tostring=tostring,pcall=pcall,
            setmetatable=setmetatable,table=nativeTable,math=math,string=string,
        },{__index=_G})
        setfenv(baselineChunk,baselineEnvironment)
        local baselineModel=baselineChunk()
        local baselineRows=baselineModel.collectRows(floorPlayer)
        expect(baselineRows.available and #baselineRows.rows==0,
            "pre-floor baseline mutation rejects every native floor original, proving the inclusion regression is detected")
    end
    local beforeModel={ nativeCounters.clears,nativeCounters.processRemovals,nativeCounters.adds }
    local result=model.collectRows(floorPlayer)
    local rowItems={}
    for _,row in ipairs(result.rows) do rowItems[row.item]=row end
    expect(result.available and #result.rows==5
            and rowItems[groundA] and rowItems[groundBag] and rowItems[groundB] and rowItems[adjacentItem]
            and rowItems[nestedControl] and rowItems[nestedControl].source==groundBag.inventory
            and rowItems[nestedControl].root==nativeFloor
            and rowItems[groundA].source==nativeFloor and rowItems[groundA].root==nativeFloor,
        "actual native page refresh and source/model code expose reachable ground items and their nested contents")
    expect(rowItems[groundA].itemId==501 and rowItems[groundB].itemId==502
            and not nativeFloor:contains(outsideItem)
            and not nativeFloor:contains(blockedItem) and not nativeFloor:contains(differentZItem),
        "same-type IDs remain distinct; blocked, out-of-footprint, and different-Z controls stay excluded")
    sourcesEnvironment.isClient=function() return true end
    sourcesEnvironment.SafeHouse={isSafehouseAllowLoot=function() return false end}
    local deniedSafehouse=model.collectRows(floorPlayer)
    expect(deniedSafehouse.available and #deniedSafehouse.rows==0
            and nativeFloor:contains(groundA) and nativeFloor:contains(groundB),
        "installed source validation omits world items denied by safehouse policy without mutating native floor membership")
    sourcesEnvironment.isClient=function() return false end
    sourcesEnvironment.SafeHouse=nil
    nativeFloor:AddItem(groundItem(509,"Base.Stale"))
    local afterNativeStaleAdd={ nativeCounters.clears,nativeCounters.processRemovals,nativeCounters.adds }
    local staleRead=model.collectRows(floorPlayer)
    expect(staleRead.available and #staleRead.rows==5
            and nativeCounters.clears==afterNativeStaleAdd[1]
            and nativeCounters.processRemovals==afterNativeStaleAdd[2]
            and nativeCounters.adds==afterNativeStaleAdd[3]
            and beforeModel[1]==afterNativeStaleAdd[1]
            and beforeModel[2]==afterNativeStaleAdd[2]
            and afterNativeStaleAdd[3]==beforeModel[3]+1,
        "model read rejects stale native floor membership without any rebuild, exploration, or item mutation")
    local previousAdjacentObject=squares["-1,0,0"].world[1]
    local enteringItem=groundItem(510,"Base.Thread")
    squares["-1,0,0"].world[1]=worldObject(enteringItem)
    page:refreshBackpacks()
    local refreshed=model.collectRows(floorPlayer)
    local refreshedItems={}
    for _,row in ipairs(refreshed.rows) do refreshedItems[row.item]=true end
    expect(refreshed.available and #refreshed.rows==5
            and refreshedItems[enteringItem] and not refreshedItems[groundB]
            and nativeFloor:contains(groundB)==false
            and previousAdjacentObject:getItem()==groundB,
        "native refresh authoritatively replaces stale reachable-floor rows while preserving original world objects")
    floorPlayer.isDead=function() return false end
    floorPlayer.setMetabolicTarget=function() end
    floorPlayer.isPlayerMoving=function() return false end
    floorPlayer.getEmitter=function() return { playSound=function() return {} end,
        isPlaying=function() return false end, stopSound=function() end } end
    groundA.getActualWeight=function() return 1 end
    groundA.getType=function() return "Bandage" end
    groundA.isFavorite=function() return false end
    groundA.getIsCraftingConsumed=function() return false end
    groundA.setJobDelta=function() end
    groundA.getBloodLevel=function() return 0 end
    groundA.worldObject=currentSquare.world[1]
    groundA.worldObject.square=currentSquare
    groundA.worldRemovalCount=0
    rawset(_G,"ModelusNearbyFloorRegressionFixture",{
        player=floorPlayer,floor=nativeFloor,item=groundA,worldObject=currentSquare.world[1],
        square=currentSquare,model=model,sources=sourcesEnvironment.ModelusAutoLootSources,
        destination=playerInventory,refresh=function() page:refreshBackpacks() end,
        ring=groundBag,key=nestedControl,ringWorldObject=currentSquare.world[2],
        blockedSquare=squares["1,0,0"],
    })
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
        if item.worldObject and item.worldObject.square then
            local world = item.worldObject.square.world
            for index, object in ipairs(world) do
                if object == item.worldObject then table.remove(world, index); break end
            end
            item.worldRemovalCount = item.worldRemovalCount + 1
        end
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
function bodyItem:isFavorite() return false end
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

do
    local floorFixture = rawget(_G, "ModelusNearbyFloorRegressionFixture")
    local floorPlayer, floorSource, floorItem = floorFixture.player, floorFixture.floor, floorFixture.item
    local floorDestination = floorFixture.destination
    floorSource.isExistYet=function() return true end
    floorSource.isVehicleSeat=function() return false end
    floorSource.getParent=function() return nil end
    floorSource.getVehiclePart=function() return nil end
    floorSource.isRemoveItemAllowed=function() return true end
    floorSource.getContainingItem=function() return nil end
    floorSource.setDrawDirty=function() end
    floorSource.setHasBeenLooted=function() end
    floorDestination.isExistYet=function() return true end
    floorDestination.isVehicleSeat=function() return false end
    floorDestination.getParent=function() return nil end
    floorDestination.getVehiclePart=function() return nil end
    floorDestination.isItemAllowed=function() return true end
    floorDestination.isInside=function() return false end
    floorDestination.hasRoomFor=function() return true end
    floorDestination.setDrawDirty=function() end
    floorDestination.setHasBeenLooted=function() end
    floorDestination.isInCharacterInventory=function() return true end
    floorPlayer.isTimedActionInstant=function() return false end
    floorPlayer.hasTrait=function() return false end
    floorPlayer.isWearingAwkwardGloves=function() return false end
    featureEnv.getSpecificPlayer=function(index) return index==0 and floorPlayer end
    featureEnv.ModelusNearbyLootModel=floorFixture.model
    featureEnv.ModelusAutoLootSources=floorFixture.sources
    do
        local ring, key = floorFixture.ring, floorFixture.key
        local ringSource = ring.inventory
        ringSource.isExistYet=function() return true end
        ringSource.isVehicleSeat=function() return false end
        ringSource.setDrawDirty=function() end
        ringSource.setHasBeenLooted=function() end
        key.getActualWeight=function() return 0.01 end
        key.getType=function() return "Key1" end
        key.isFavorite=function() return false end
        key.isHumanCorpse=function() return false end
        key.getIsCraftingConsumed=function() return false end
        key.setJobDelta=function() end
        key.getBloodLevel=function() return 0 end
        local rows=floorFixture.model.collectRows(floorPlayer)
        local keyRow
        for _,row in ipairs(rows.rows) do if row.item==key then keyRow=row end end
        expect(keyRow and keyRow.source==ringSource and keyRow.root==floorSource
                and keyRow.itemId==504 and key:getKeyId()==9876,
            "native refresh discovers original key in ground key ring without promoting its inventory to a root")
        local paneSource=read("client/ISUI/ISInventoryPane.lua")
        local function paneMethod(name)
            local start=assert(paneSource:find("function ISInventoryPane:"..name.."(",1,true))
            local finish=assert(paneSource:find("\nend",start,true))
            return paneSource:sub(start,finish+3)
        end
        local drag={dragging={key},draggingFocus={onMouseUp=function() end}}
        local paneClass={getActualItems=function(items) return items end}
        local receiverEnv=setmetatable({
            ISInventoryPane=paneClass, ISMouseDrag=drag,
            getSpecificPlayer=function() return floorPlayer end,
            getCore=function() return {isTutorial=function() return false end} end,
            isShiftKeyDown=function() return false end, isCtrlKeyDown=function() return false end,
            getPlayerLoot=function() return {inventoryPane={selected={}}} end,
            getPlayerInventory=function() return {inventoryPane={selected={}}} end,
            luautils={walkToContainer=function() return true end},
            corpseStorageCheck={isPlayerGrabbingCorpseItem=function() return false end},
            ISTimedActionQueue=featureEnv.ISTimedActionQueue,
            ISInventoryTransferUtil={newInventoryTransferAction=function(actor,item,src,dst)
                local result=factory(actor,item,src,dst)
                result.skipNativeStart=true
                result.queueList={{items={item},time=1}}
                result.checkQueueList=function() end
                result.getNotFullFloorSquare=function() return nil end
                result.playTransferCompleteSound=function() end
                result.playSourceContainerCloseSound=function() end
                result.playDestContainerCloseSound=function() end
                result.stopLoopingSound=function() end
                result.action={stopTimedActionAnim=function() end,setLoopedAction=function() end}
                return result
            end},
        },{__index=environment})
        for _,name in ipairs({"onMouseUp","transferItemsByWeight"}) do
            local chunk=assert(load(paneMethod(name)))
            setfenv(chunk,receiverEnv)
            chunk()
        end
        local receiver=setmetatable({player=0,inventory=floorDestination,selected={},items={},
            mouseOverOption=0,column2=1,downX=-1,downY=-1,
            canPutIn=function() return true end,sortItemsByTypeAndWeight=function() end},
            {__index=paneClass})
        local keyBatch=transferModule.capture(floorPlayer,{key},{[key]=keyRow})
        local moves=engineMoves
        expect(transferModule.withBatch(keyBatch,function() receiver:onMouseUp(0,0); return true end)
                and featureAction.item==key and featureAction.srcContainer==ringSource
                and featureAction.destContainer==floorDestination and featureAction:isValid(),
            "installed receiver and factory queue native transfer with the captured key and exact source")
        featureAction:perform()
        expect(engineMoves==moves+1 and floorDestination:contains(key) and not ringSource:contains(key)
                and key:getContainer()==floorDestination and key:getKeyId()==9876
                and floorSource:contains(ring) and floorFixture.square.world[2]==floorFixture.ringWorldObject,
            "native perform moves only the original key once; engine double leaves ring, anchor and key ID intact")
        expect(featureAction:transferItem(key)==false and engineMoves==moves+1,
            "the captured key action cannot transfer the original twice")
        floorDestination.items[key]=nil
        ringSource.items[key]=true
        key.container=ringSource
        local staleBatch=transferModule.capture(floorPlayer,{key},{[key]=keyRow})
        local staleAction=factory(floorPlayer,key,ringSource,floorDestination)
        staleAction.skipNativeStart=true
        expect(transferModule.withBatch(staleBatch,function()
            featureEnv.ISTimedActionQueue.add(staleAction)
            return true
        end), "key action is enqueued before anchor loss")
        ringSource.isLockedToCharacter=function() return true end
        expect(not staleAction:isValid() and staleAction:transferItem(key)==false,
            "locking the real ring inventory invalidates an already queued key action")
        ringSource.isLockedToCharacter=function() return false end
        local world=floorFixture.square.world
        for index,object in ipairs(world) do if object==floorFixture.ringWorldObject then table.remove(world,index); break end end
        local blockedWorld=floorFixture.blockedSquare.world
        blockedWorld[#blockedWorld+1]=floorFixture.ringWorldObject
        expect(transferModule.withBatch(staleBatch,function() error("blocked anchor admitted") end)==false
                and not staleAction:isValid() and staleAction:transferItem(key)==false,
            "anchor on an unreachable square is rejected despite stale floor cache membership")
        blockedWorld[#blockedWorld]=nil
        expect(transferModule.withBatch(staleBatch,function() error("stale batch admitted") end)==false
                and not staleAction:isValid() and staleAction:transferItem(key)==false
                and engineMoves==moves+1 and ringSource:contains(key) and not floorDestination:contains(key),
            "stale cached ring anchor is rejected at batch, native validity and transfer boundaries")
        world[#world+1]=floorFixture.ringWorldObject
    end
    local floorRow={item=floorItem,itemId=floorItem:getID(),source=floorSource,
        root=floorSource,kind="floor"}
    local floorBatch=transferModule.capture(floorPlayer,{floorItem},{[floorItem]=floorRow})
    local floorAction=nativeClass:new(floorPlayer,floorItem,floorSource,floorDestination)
    floorAction.queueList={{items={floorItem},time=1}}
    floorAction.checkQueueList=function() end
    floorAction.getNotFullFloorSquare=function() return nil end
    floorAction.playSourceContainerOpenSound=function() end
    floorAction.playDestContainerOpenSound=function() end
    floorAction.playTransferCompleteSound=function() end
    floorAction.playSourceContainerCloseSound=function() end
    floorAction.playDestContainerCloseSound=function() end
    floorAction.stopLoopingSound=function() end
    floorAction.startActionAnim=function() end
    floorAction.action={stopTimedActionAnim=function() end,setLoopedAction=function() end}
    floorAction.skipNativeStart=true
    local movesBeforeFloor=engineMoves
    expect(floorBatch and floorAction.srcContainer==floorSource
            and floorAction.destContainer==floorDestination
            and floorAction:isValid(),
        "actual installed native transfer validates the original floor source and explicit player inventory destination")
    expect(transferModule.withBatch(floorBatch,function()
        return featureEnv.ISTimedActionQueue.add(floorAction)
    end)==featureQueue and featureAction==floorAction
            and floorAction.modelusNearbyBatch==floorBatch,
        "actual native queue decorates the floor transfer only inside its captured provenance batch")
    floorAction:perform()
    expect(engineMoves==movesBeforeFloor+1 and not floorSource:contains(floorItem)
            and floorDestination:contains(floorItem) and floorItem:getContainer()==floorDestination
            and floorFixture.worldObject.square.world[1]~=floorFixture.worldObject
            and floorItem.worldRemovalCount==1,
        "installed native perform transfers the original once; engine double removes its world object once")
    expect(floorAction:transferItem(floorItem)==false and engineMoves==movesBeforeFloor+1
            and floorItem.worldRemovalCount==1,
        "native Nearby action guard rejects replay after the exact world item has transferred")
    local staleRow={item=floorItem,itemId=floorItem:getID(),source=floorSource,
        root=floorSource,kind="floor"}
    local staleBatch=transferModule.capture(floorPlayer,{floorItem},{[floorItem]=staleRow})
    local priorFeatureAction=featureAction
    expect(transferModule.withBatch(staleBatch,function()
        return featureEnv.ISTimedActionQueue.add({})
    end)==false and featureAction==priorFeatureAction,
        "fresh snapshot rejects a formerly-ground original before enqueue after native transfer removed world membership")

    floorDestination.items[floorItem]=nil
    floorItem.container=nil
    floorSource:AddItem(floorItem)
    floorFixture.square.world[#floorFixture.square.world+1]=floorFixture.worldObject
    floorFixture.refresh()
    local refreshedFloorRows=floorFixture.model.collectRows(floorPlayer)
    local refreshedFloorRow
    for _,row in ipairs(refreshedFloorRows.rows) do
        if row.item==floorItem then refreshedFloorRow=row; break end
    end
    expect(refreshedFloorRow~=nil,"native refresh reestablishes current world/source identity for stale-action probes")
    local staleSourceBatch=transferModule.capture(floorPlayer,{floorItem},{[floorItem]=refreshedFloorRow})
    floorItem.container=source
    priorFeatureAction=featureAction
    expect(transferModule.withBatch(staleSourceBatch,function()
        return featureEnv.ISTimedActionQueue.add({})
    end)==false and featureAction==priorFeatureAction,
        "fresh source identity mismatch is rejected before native queue insertion")
    floorItem.container=floorSource

    local staleDuringAction=transferModule.capture(floorPlayer,{floorItem},{[floorItem]=refreshedFloorRow})
    local staleNativeAction=nativeClass:new(floorPlayer,floorItem,floorSource,floorDestination)
    staleNativeAction.queueList={{items={floorItem},time=1}}
    staleNativeAction.checkQueueList=function() end
    staleNativeAction.getNotFullFloorSquare=function() return nil end
    staleNativeAction.playSourceContainerOpenSound=function() end
    staleNativeAction.playDestContainerOpenSound=function() end
    staleNativeAction.playTransferCompleteSound=function() end
    staleNativeAction.playSourceContainerCloseSound=function() end
    staleNativeAction.playDestContainerCloseSound=function() end
    staleNativeAction.stopLoopingSound=function() end
    staleNativeAction.action={stopTimedActionAnim=function() end,setLoopedAction=function() end}
    staleNativeAction.skipNativeStart=true
    expect(transferModule.withBatch(staleDuringAction,function()
        return featureEnv.ISTimedActionQueue.add(staleNativeAction)
    end)==featureQueue and staleNativeAction.modelusNearbyBatch==staleDuringAction,
        "fresh original is captured and decorated before later world-membership loss")
    for index,object in ipairs(floorFixture.square.world) do
        if object==floorFixture.worldObject then table.remove(floorFixture.square.world,index); break end
    end
    local staleMoveCount=engineMoves
    expect(not staleNativeAction:isValid()
            and staleNativeAction:transferItem(floorItem)==false
            and engineMoves==staleMoveCount and floorSource:contains(floorItem)
            and floorDestination:contains(floorItem)==false and floorItem.worldRemovalCount==1,
        "loss of fresh world membership before native start/transfer rejects movement and preserves exact source identity")
    floorFixture.refresh()
    featureEnv.ModelusNearbyLootModel={
        validateRow=function(_,row) return featureValid and row.item:getContainer()==row.source end,
    }
    featureEnv.ModelusAutoLootSources={collectSnapshot=function() return {} end}
    featureEnv.getSpecificPlayer=function(index) return index==0 and actor end
    rawset(_G,"ModelusNearbyFloorRegressionFixture",nil)
end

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
            expect((item == original or item == bodyItem) and playerNum == 0,
                "world release dispatches the exact captured non-floor original")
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
    expect((item == original or item == bodyItem) and playerNum == 0,
        "world release dispatches the exact captured non-floor original")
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
local floorDragSource = { items={} }
function floorDragSource:contains(item) return self.items[item] == true end
local nativeGroundItem = {
    container=floorDragSource, __nativeInventoryItem=true,
    getID=function() return 51 end,
    getContainer=function(self) return self.container end,
    isFavorite=function() return false end,
    isUnwanted=function() return false end,
}
floorDragSource.items[nativeGroundItem] = true
local nativeGroundRow = { item=nativeGroundItem, itemId=51, source=floorDragSource,
    root=floorDragSource, kind="floor" }
nativeRows[#nativeRows + 1] = nativeGroundRow
nativePane.modelusNearbyLootState.rowsByItem[nativeGroundItem] = nativeGroundRow
local dropsBeforeFloorGesture = nativeWorldDrops
nativeDrag.dragging, nativeDrag.draggingFocus = { nativeGroundItem }, nativePane
nativeTransfer.captureDrag(nativePane, nativeDrag.dragging)
nativePane:update()
expect(nativeWorldDrops == dropsBeforeFloorGesture
        and nativeGroundItem:getContainer() == floorDragSource
        and nativeDrag.dragging == nil and nativeDrag.draggingFocus == nil,
    "actual installed native pane consumes floor-only world release without redundant drop or source mutation")
nativePane.modelusNearbyLootState.rowsByItem[original] = featureRow
nativePane.modelusNearbyLootState.rowsByItem[bodyItem] = bodyFeatureRow
nativeDrag.dragging, nativeDrag.draggingFocus =
    { nativeGroundItem, original, bodyItem }, nativePane
nativeTransfer.captureDrag(nativePane, nativeDrag.dragging)
nativePane:update()
expect(nativeWorldDrops == dropsBeforeFloorGesture + 2
        and nativeGroundItem:getContainer() == floorDragSource
        and original:getContainer() == source and bodyItem:getContainer() == secondarySource
        and nativeDrag.dragging == nil and nativeDrag.draggingFocus == nil,
    "actual installed mixed floor/corpse/furniture world release drops only non-floor originals and cleans the gesture")
nativeTutorial = true
nativePane.column2, nativePane.column3, nativePane.downX, nativePane.downY = 100, 200, -10, -10
nativePane.headerHgt, nativePane.itemHgt = 0, 18
nativeDrag.dragging, nativeDrag.draggingFocus = { original }, nativePane
nativeTransfer.captureDrag(nativePane, nativeDrag.dragging)
local tutorialResetsBefore = tutorialSourceCleanupCalls
nativePane:update()
expect(nativeWorldDrops == dropsBeforeFloorGesture + 2
    and nativeDrag.dragging == nil and nativeDrag.draggingFocus == nil
    and tutorialSourceCleanupCalls == tutorialResetsBefore + 1,
    "tutorial release delegates source-local cleanup to the real native mouse-up without world-drop dispatch or duplicate helper reset")
nativeTutorial = false
nativePane.modelusNearbyLootState.rowsByItem[nativeGroundItem] = nil
for index, row in ipairs(nativeRows) do
    if row.item == nativeGroundItem then table.remove(nativeRows, index); break end
end
for index, row in ipairs(nativePane.modelusNearbyLootState.rows) do
    if row.item == nativeGroundItem then table.remove(nativePane.modelusNearbyLootState.rows, index); break end
end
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
do
    original.isUnwanted = function() return false end
    original.getCount = function() return 1 end
    local batchEnv = setmetatable({
        ISInventoryTransferAction = nativeClass, instanceof = function() return false end,
        round = environment.round,
        isClient = function() return false end, isServer = function() return false end,
        getSpecificPlayer = function() return actor end,
        require = function(name)
            if name == "modelus-core/Numbers" then
                return { isFinite = function(value) return type(value) == "number" and value == value
                    and value ~= math.huge and value ~= -math.huge end }
            end
            return { isLocalSinglePlayer = function(player) return player == actor end,
                containsDirect = function(container, item) return container:contains(item) end }
        end,
    }, { __index = _G })
    local batchChunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/InventoryTransfers.lua"))
    setfenv(batchChunk, batchEnv)
    local transfers = batchChunk()
    local originalGetItems = source.getItems
    local originalDerive = nativeClass.derive
    nativeClass.derive = function(self, name) return derive(self, name) end
    source.getItems = function() return { original } end
    local guarded = transfers.newGuardedBatch(actor,
        { item = original, source = source, destination = destination, eligible = function() return true end },
        function() return nil end, function() return true end)
    expect(guarded and guarded.Type == "ModelusGuardedInventoryBatch"
        and guarded.item:getFullType() == nativeMergeOne.item:getFullType(),
        "real guarded batch and native gesture have the same route and item type")
    expect(not guarded:canMergeAction(nativeMergeOne) and not nativeMergeOne:canMergeAction(guarded),
        "batch and native gesture reject merging in both leader orders")
    for _, pair in ipairs({ { guarded, nativeMergeOne }, { nativeMergeOne, guarded } }) do
        mergeQueue.queue = { pair[1], pair[2] }
        pair[1]:checkQueueList()
        expect(#mergeQueue.queue == 2 and mergeQueue.queue[1] == pair[1]
            and mergeQueue.queue[2] == pair[2] and pair[2].item ~= nil,
            "actual native queue retains batch and gesture without wiping either leader ordering")
    end
    mergeQueue.queue = { nativeMergeOne, nativeMergeTwo }
    source.getItems = originalGetItems
    nativeClass.derive = originalDerive
end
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
