local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function array(values)
    return { size = function() return #values end, get = function(_, index) return values[index + 1] end }
end
local fillCalls, exploredCalls, musicCalls = 0, 0, 0
local floorAdds, floorClears, floorRemoves = 0, 0, 0
local inventory = {}
local player
local function container(items, flags)
    local value = { items = items or {}, flags = flags or {}, explored = true }
    function value:getItems() return array(self.items) end
    function value:contains(item) for _, current in ipairs(self.items) do if current == item then return true end end return false end
    function value:isInCharacterInventory(actor) assert(actor == player, "ownership receives exact player"); if self.flags.unknown then error("unknown ownership") end return self.flags.owned == true end
    function value:getOutermostContainer() if self.flags.unknown then error("unknown outer") end return self.flags.outer or self end
    function value:isLockedToCharacter(actor) assert(self == value and actor == player, "lock predicate receiver/player are exact"); if self.flags.lockError then error("unknown lock") end return self.flags.locked == true end
    function value:isRemoveItemAllowed() return true end
    function value:getContainingItem() return self.parentItem end
    function value:isExplored() return self.explored end
    function value:setExplored(value) self.explored = value end
    function value:clear() self.items = {}; floorClears = floorClears + 1 end
    function value:AddItem(item) self.items[#self.items + 1] = item; floorAdds = floorAdds + 1 end
    function value:removeItemsFromProcessItems() floorRemoves = floorRemoves + 1 end
    return value
end
local playerInventory = {}
local floor = container({})
local cell, squares = {}, {}
function cell:getGridSquare(x, y, z) return squares[x .. "," .. y .. "," .. z] end
local current = { objects = {}, moving = {}, world = {} }
function current:getCell() return cell end
function current:canReachTo(square) return square.reachable ~= false end
function current:getObjects() return array(self.objects) end
function current:getMovingObjects() return array(self.moving) end
function current:getWorldObjects() return array(self.world) end
player = { x = 10, y = 20, z = 0, current = current, inventory = playerInventory }
function player:getX() return self.x end
function player:getY() return self.y end
function player:getZ() return self.z end
function player:getCurrentSquare() return self.current end
function player:getPlayerNum() return 0 end
function player:getInventory() return self.inventory end
local drawer = container({})
drawer.explored = false
local object = { containers = { drawer } }
function object:isAnimal() return false end
function object:getContainerCount() return #self.containers end
function object:getContainerByIndex(index) return self.containers[index + 1] end
local worldItem = { marker = true }
local worldObject = { getItem = function() return worldItem end }
current.objects = { object }
current.world = { worldObject }
for dy = -1, 1 do for dx = -1, 1 do squares[(10 + dx) .. "," .. (20 + dy) .. ",0"] = { reachable = true, objects = {}, moving = {}, world = {} }
    local square = squares[(10 + dx) .. "," .. (20 + dy) .. ",0"]
    function square:getObjects() return array(self.objects) end
    function square:getMovingObjects() return array(self.moving) end
    function square:getWorldObjects() return array(self.world) end
end end
squares["10,20,0"] = current
local nativePage = { floorContainer = { [1] = floor } }
function nativePage.GetFloorContainer(playerNum) return nativePage.floorContainer[playerNum + 1] end
function nativePage.checkExplored(_, root, character)
    exploredCalls = exploredCalls + 1
    if not root:isExplored() then
        fillCalls = fillCalls + 1
        root.items = { { generated = true } }
        root:setExplored(true)
        if character then character:triggerMusicIntensityEvent("SearchNewContainer") end
    end
end
function player:triggerMusicIntensityEvent() musicCalls = musicCalls + 1 end
local diagnosticEnv = setmetatable({ print = function() end }, { __index = _G })
local diagnosticChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-loot/AutoLootDiagnostics.lua"))
setfenv(diagnosticChunk, diagnosticEnv); diagnosticChunk()
local env = setmetatable({ require = function() end, ISInventoryPage = nativePage,
    ModelusAutoLootDiagnostics = diagnosticEnv.ModelusAutoLootDiagnostics,
    isClient = function() return false end, print = function() end,
    ipairs = ipairs, pairs = pairs, type = type, tostring = tostring, pcall = pcall,
    table = table, math = math, string = string }, { __index = _G })
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua"))
setfenv(chunk, env)
chunk()
local sources = env.ModelusAutoLootSources
local snapshot = sources.collectSnapshot(player, true)
expect(snapshot and snapshot.rootSet[drawer] and snapshot.rootSet[floor], "nearby drawer and cached floor are roots")
local drawerItem = { container = drawer }
function drawerItem:getContainer() return self.container end
drawer.items = { drawerItem }
local absentRootOk, absentRootSource = pcall(sources.validateCandidate, player, drawerItem, drawer, drawer,
    { rootSet = {}, worldItems = {} })
expect(absentRootOk and absentRootSource == nil,
    "candidate validation requires root identity in the current snapshot")
expect(snapshot.worldItems[worldItem] and floor:contains(worldItem), "floor rebuild anchors the freshly scanned world item")
expect(exploredCalls == 1 and fillCalls == 1 and musicCalls == 1, "unexplored root initializes through native helper once")
local second = sources.collectSnapshot(player, true)
expect(second and exploredCalls == 2 and fillCalls == 1, "repeat poll delegates idempotently without refilling explored root")
local before = { exploredCalls, fillCalls, musicCalls, floorAdds, floorClears, floorRemoves }
local readonly = sources.collectSnapshot(player, false)
expect(readonly and exploredCalls == before[1] and fillCalls == before[2] and musicCalls == before[3]
    and floorAdds == before[4] and floorClears == before[5] and floorRemoves == before[6], "readonly scan never initializes or mutates cached floor")
expect(sources.validateCandidate(player, worldItem, floor, floor, readonly) == nil, "floor anchor validation rejects loose world item absent from floor item container")
local nested = container({})
local bag = { inventory = nested, parent = worldItem }
function bag:getInventory() return self.inventory end
function bag:getContainer() return floor end
function bag:getFullType() return "Base.Bag" end
nested.parentItem = bag
floor.items = { bag }
local bagWorldObject = { getItem = function() return bag end }
current.world[#current.world + 1] = bagWorldObject
local nestedItem = { container = nested }
function nestedItem:getContainer() return self.container end
nested.items = { nestedItem }
local floorSnapshot = sources.collectSnapshot(player, false)
local actual, root = sources.validateCandidate(player, nestedItem, nested, floor, floorSnapshot)
expect(actual == nested and root == floor, "nested floor candidate resolves actual child source and physical floor root")
floor.items = {}
expect(sources.validateCandidate(player, nestedItem, nested, floor, sources.collectSnapshot(player, false)) == nil,
    "stale floor anchor is rejected when containing bag leaves floor")
local looseCandidate = { container = floor }
function looseCandidate:getContainer() return self.container end
floor.items = { looseCandidate }
current.world = { { getItem = function() return looseCandidate end } }
local rebuilt = sources.collectSnapshot(player, true)
expect(rebuilt.floor == floor and floor:contains(looseCandidate), "direct floor candidate is present after a fresh rebuild")
current.world = {}
local staleWorld = sources.collectSnapshot(player, false)
expect(floor:contains(looseCandidate)
    and sources.validateCandidate(player, looseCandidate, floor, floor, staleWorld) == nil,
    "stale cached direct floor item is rejected after moving out of the scanned footprint")
local outerBagContainer = container({})
local outerBag = { inventory = outerBagContainer, parent = worldItem }
function outerBag:getInventory() return self.inventory end
function outerBag:getContainer() return floor end
outerBagContainer.parentItem = outerBag
local innerBagContainer = container({})
local innerBag = { inventory = innerBagContainer }
function innerBag:getInventory() return self.inventory end
function innerBag:getContainer() return outerBagContainer end
innerBagContainer.parentItem = innerBag
floor.items = { outerBag }
innerBag.container = outerBagContainer
outerBagContainer.items = { innerBag }
local deepFloorItem = { container = innerBagContainer }
function deepFloorItem:getContainer() return self.container end
innerBagContainer.items = { deepFloorItem }
current.world = { { getItem = function() return outerBag end } }
local nestedFloorSnapshot = sources.collectSnapshot(player, false)
local deepSource, deepRoot = sources.validateCandidate(player, deepFloorItem, innerBagContainer, floor, nestedFloorSnapshot)
expect(deepSource == innerBagContainer and deepRoot == floor, "nested floor anchor resolves to outermost bag directly inside floor")
current.world = {}
local staleBagSnapshot = sources.collectSnapshot(player, false)
expect(floor:contains(outerBag)
    and sources.validateCandidate(player, deepFloorItem, innerBagContainer, floor, staleBagSnapshot) == nil,
    "stale nested floor bag anchor is rejected despite stale floor membership")

local function freshScene(options)
    options = options or {}
    local state = { queries = {}, calls = {}, warnings = 0, floorAdds = 0, floorClears = 0,
        floorRemoves = 0, init = {}, fills = 0, music = 0, ui = 0, createdFloor = 0 }
    local actor = { inventory = {}, num = 0, x = 0, y = 0, z = 0 }
    function actor:getInventory() return self.inventory end
    function actor:getPlayerNum() return self.num end
    function actor:getX() return self.x end
    function actor:getY() return self.y end
    function actor:getZ() return self.z end
    function actor:getCurrentSquare() return currentSquare end
    function actor:triggerMusicIntensityEvent() state.music = state.music + 1 end
    local function box(items, flags)
        flags = flags or {}
        local value = { items = items or {}, flags = flags, explored = flags.explored ~= false }
        function value:getItems() return array(self.items) end
        function value:contains(item) for _, found in ipairs(self.items) do if found == item then return true end end return false end
        function value:getContainingItem() return self.parentItem end
        function value:getOutermostContainer()
            if self.flags.outerError then error("outer failed") end
            if self.flags.outerNil then return nil end
            return self.flags.outer or self
        end
        function value:isInCharacterInventory(who)
            assert(who == actor, "native ownership actor must be exact player")
            state.calls.ownership = (state.calls.ownership or 0) + 1
            if self.flags.ownedError then error("ownership failed") end
            if self.flags.ownedValue ~= nil then return self.flags.ownedValue end
            return self.flags.owned == true
        end
        function value:isLockedToCharacter(who)
            assert(self == value and who == actor, "native lock receiver/player must be exact")
            state.calls.lock = (state.calls.lock or 0) + 1
            if self.flags.lockError then error("lock failed") end
            return self.flags.locked == true
        end
        function value:isRemoveItemAllowed() return true end
        function value:isExplored() return self.explored end
        function value:setExplored(v) self.explored = v end
        function value:clear() self.items = {}; state.floorClears = state.floorClears + 1 end
        function value:AddItem(item) self.items[#self.items + 1] = item; state.floorAdds = state.floorAdds + 1 end
        function value:removeItemsFromProcessItems() state.floorRemoves = state.floorRemoves + 1 end
        return value
    end
    local currentSquare, squares, cell = { objects = {}, statics = {}, world = {} }, {}, {}
    function currentSquare:getCell() return cell end
    function currentSquare:getObjects() return array(self.objects) end
    function currentSquare:getStaticMovingObjects() state.calls.staticMoving = (state.calls.staticMoving or 0) + 1; return array(self.statics) end
    function currentSquare:getMovingObjects() state.calls.wrongMovingApi = (state.calls.wrongMovingApi or 0) + 1; error("use static moving API") end
    function currentSquare:getWorldObjects() return array(self.world) end
    function currentSquare:getVehicleContainer() return self.vehicle end
    function currentSquare:canReachTo(square)
        if options.reachError then error("reach unavailable") end
        return square.reachable ~= false
    end
    local function makeSquare()
        local value = { objects = {}, statics = {}, world = {}, reachable = true }
        function value:getObjects() return array(self.objects) end
        function value:getStaticMovingObjects() return array(self.statics) end
        function value:getWorldObjects() return array(self.world) end
        function value:getVehicleContainer() return self.vehicle end
        return value
    end
    for dy = -1, 1 do for dx = -1, 1 do
        local square = dx == 0 and dy == 0 and currentSquare or makeSquare()
        squares[dx .. "," .. dy .. ",0"] = square
        if square ~= currentSquare then
            function square:getObjects() return array(self.objects) end
            function square:getStaticMovingObjects() return array(self.statics) end
            function square:getWorldObjects() return array(self.world) end
            function square:getVehicleContainer() return self.vehicle end
        end
    end end
    function cell:getGridSquare(x, y, z)
        state.queries[#state.queries + 1] = { x, y, z }
        if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then error("bad coordinate") end
        return squares[(x - actor.x) .. "," .. (y - actor.y) .. "," .. (z - actor.z)]
    end
    function actor:getCurrentSquare() return currentSquare end
    local floorCache
    if not options.cacheAbsent then floorCache = { [1] = box({}) } end
    local native = { floorContainer = floorCache }
    function native.GetFloorContainer(num)
        state.createdFloor = state.createdFloor + 1
        if not native.floorContainer then native.floorContainer = {} end
        if not native.floorContainer[num + 1] then native.floorContainer[num + 1] = box({}) end
        return native.floorContainer[num + 1]
    end
    local function checkExplored(receiver, target, who)
        assert(receiver == native and who == actor, "native helper receiver/player/target are exact")
        state.init[#state.init + 1] = target
        if options.helperError == true or type(options.helperError) == "function" and options.helperError(target) then
            error("native fill unavailable")
        end
        if not target:isExplored() then
            state.fills = state.fills + 1
            if options.fill then options.fill(target) end
            target:setExplored(true)
            actor:triggerMusicIntensityEvent("SearchNewContainer")
        end
    end
    if not options.missingHelper then native.checkExplored = checkExplored end
    local diagnosticEnv = setmetatable({ print = function() end }, { __index = _G })
    local diagnosticChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-loot/AutoLootDiagnostics.lua"))
    setfenv(diagnosticChunk, diagnosticEnv); diagnosticChunk()
    local env = setmetatable({ require = function() end, ISInventoryPage = native,
        ModelusAutoLootDiagnostics = diagnosticEnv.ModelusAutoLootDiagnostics,
        isClient = function() return options.client == true end,
        SafeHouse = { isSafehouseAllowLoot = function(square, who)
            assert(who == actor, "safehouse predicate receives exact player")
            return options.safeHouse ~= false
        end },
        instanceof = function(item, class)
            if item.classError then error("class lookup failed") end
            return class == "IsoDeadBody" and item.deadBody == true
        end,
        print = function() state.warnings = state.warnings + 1 end,
        ipairs = ipairs, pairs = pairs, type = type, tostring = tostring, pcall = pcall,
        table = table, math = math, string = string }, { __index = _G })
    local sourceChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua"))
    setfenv(sourceChunk, env)
    sourceChunk()
    return { actor = actor, state = state, box = box, current = currentSquare, squares = squares,
        native = native, sources = env.ModelusAutoLootSources }
end

local scene = freshScene()
local a, b, c = scene.box({}), scene.box({}), scene.box({})
local furniture = { containers = { a, b, c } }
function furniture:getContainerCount() return #self.containers end
function furniture:getContainerByIndex(index) return self.containers[index + 1] end
scene.current.objects = { furniture }
local snap = scene.sources.collectSnapshot(scene.actor, false)
expect(snap and snap.rootSet[a] and snap.rootSet[b] and snap.rootSet[c], "every zero-based object container index is scanned")
expect(snap.roots[1].container == a and snap.roots[2].container == b and snap.roots[3].container == c,
    "object container indices retain their native scan order")
expect(#scene.state.queries == 9, "discovery queries exactly the vanilla nine same-Z squares")
for _, query in ipairs(scene.state.queries) do expect(query[3] == 0 and math.abs(query[1]) <= 1 and math.abs(query[2]) <= 1, "grid query remains within one tile and same Z") end
local invalidCoordinates = freshScene()
invalidCoordinates.actor.x = "0"
expect(invalidCoordinates.sources.collectSnapshot(invalidCoordinates.actor, false) == nil
    and #invalidCoordinates.state.queries == 0, "invalid numeric player coordinates abort scan before grid arithmetic")
local nanCoordinates = freshScene()
nanCoordinates.actor.x = 0 / 0
expect(nanCoordinates.sources.collectSnapshot(nanCoordinates.actor, false) == nil
    and #nanCoordinates.state.queries == 0, "non-finite player coordinates fail closed")

local blocked = freshScene()
local wallRoot = blocked.box({})
local wallSquare = blocked.squares["1,0,0"]
wallSquare.reachable = false
wallSquare.objects = { { getContainerCount = function() return 1 end, getContainerByIndex = function() return wallRoot end } }
local blockedSnap = blocked.sources.collectSnapshot(blocked.actor, true)
expect(blockedSnap and not blockedSnap.rootSet[wallRoot] and #blocked.state.init == 0,
    "wall/closed-door reach failure excludes neighboring root before initialization")
local far = blocked.box({})
local otherZ = blocked.box({})
blocked.squares["2,0,0"] = { objects = { { getContainerCount = function() return 1 end, getContainerByIndex = function() return far end } },
    statics = {}, world = {}, getObjects = function(self) return array(self.objects) end,
    getStaticMovingObjects = function(self) return array(self.statics) end,
    getWorldObjects = function(self) return array(self.world) end, getVehicleContainer = function() end }
blocked.squares["0,0,1"] = { objects = { { getContainerCount = function() return 1 end, getContainerByIndex = function() return otherZ end } },
    statics = {}, world = {}, getObjects = function(self) return array(self.objects) end,
    getStaticMovingObjects = function(self) return array(self.statics) end,
    getWorldObjects = function(self) return array(self.world) end, getVehicleContainer = function() end }
local rangeSnap = blocked.sources.collectSnapshot(blocked.actor, true)
expect(not rangeSnap.rootSet[far] and not rangeSnap.rootSet[otherZ] and #blocked.state.init == 0,
    "radius-two and different-Z roots remain outside the scan and initialization footprint")

local house = freshScene({ client = true, safeHouse = false })
local deniedRoot = house.box({})
house.current.objects = { { getContainerCount = function() return 1 end, getContainerByIndex = function() return deniedRoot end } }
expect(not house.sources.collectSnapshot(house.actor, false).rootSet[deniedRoot], "client safehouse denial fails closed")

local corpses = freshScene()
local animalBox, humanBox, sameSquareFurniture = corpses.box({}), corpses.box({}), corpses.box({})
local function corpse(isAnimal, root)
    return { deadBody = true, isAnimal = function() return isAnimal end, getContainer = function() return root end }
end
corpses.current.statics = { corpse(true, animalBox), corpse(false, humanBox) }
corpses.current.objects = { { getContainerCount = function() return 1 end, getContainerByIndex = function() return sameSquareFurniture end } }
local corpseSnap = corpses.sources.collectSnapshot(corpses.actor, false)
expect(not corpseSnap.rootSet[animalBox] and corpseSnap.rootSet[humanBox] and corpseSnap.rootSet[sameSquareFurniture],
    "animal corpse skips only itself while later human corpse and furniture remain discoverable")
expect((corpses.state.calls.staticMoving or 0) > 0 and not corpses.state.calls.wrongMovingApi,
    "human corpse scan uses native static-moving objects, not moving objects")
local unknownCorpse = freshScene()
local unknownBodyBox = unknownCorpse.box({})
local unknownBody = { deadBody = true, isAnimal = function() error("unknown animal classification") end,
    getContainer = function() return unknownBodyBox end }
unknownCorpse.current.statics = { unknownBody }
local unknownCorpseSnapshot = unknownCorpse.sources.collectSnapshot(unknownCorpse.actor, false)
expect(not unknownCorpseSnapshot.rootSet[unknownBodyBox], "unknown corpse animal state fails closed")

local vehicles = freshScene()
local p0, p1, p2, p3 = vehicles.box({}), vehicles.box({}), vehicles.box({}), vehicles.box({})
local partList = { { getItemContainer = function() return p0 end }, { getItemContainer = function() return p1 end },
    { getItemContainer = function() return p2 end }, { getItemContainer = function() return p3 end } }
local vehicle = { getPartCount = function() return #partList end, getPartByIndex = function(_, i) return partList[i + 1] end,
    canAccessContainer = function(_, i, who)
        assert(who == vehicles.actor)
        if i == 0 then return true elseif i == 1 then return false elseif i == 2 then return "unknown" end
        error("vehicle access unavailable")
    end }
vehicles.current.vehicle = vehicle
vehicles.squares["1,0,0"].vehicle = vehicle
local vehicleSnap = vehicles.sources.collectSnapshot(vehicles.actor, false)
local p0Count = 0
for _, entry in ipairs(vehicleSnap.roots) do if entry.container == p0 then p0Count = p0Count + 1 end end
expect(vehicleSnap.rootSet[p0] and not vehicleSnap.rootSet[p1] and not vehicleSnap.rootSet[p2]
    and not vehicleSnap.rootSet[p3] and p0Count == 1,
    "vehicle part access admits only explicit true and scans zero-based indices")
expect((vehicles.state.calls.lock or 0) > 0, "vehicle roots receive the player lock predicate")

for _, flags in ipairs({ { owned = true }, { ownedError = true }, { outerError = true }, { locked = true }, { lockError = true } }) do
    local deniedScene = freshScene()
    local denied = deniedScene.box({}, flags)
    deniedScene.current.objects = { { getContainerCount = function() return 1 end, getContainerByIndex = function() return denied end } }
    local deniedSnapshot = deniedScene.sources.collectSnapshot(deniedScene.actor, true)
    expect(not deniedSnapshot.rootSet[denied] and #deniedScene.state.init == 0, "owned/locked/unknown root is excluded before native initialization")
end
for _, flags in ipairs({ { ownedValue = "unknown" }, { outerNil = true }, { lockedValue = "unknown" } }) do
    local unknownScene = freshScene()
    local unknown = unknownScene.box({}, flags)
    if flags.lockedValue ~= nil then
        function unknown:isLockedToCharacter(who) assert(who == unknownScene.actor); return self.flags.lockedValue end
    end
    unknownScene.current.objects = { { getContainerCount = function() return 1 end, getContainerByIndex = function() return unknown end } }
    local unknownSnap = unknownScene.sources.collectSnapshot(unknownScene.actor, true)
    expect(not unknownSnap.rootSet[unknown] and #unknownScene.state.init == 0, "nonboolean ownership/lock or missing outer identity fails closed")
end

local failedRoot, independentRoot
local failedInit = freshScene({ helperError = function(target) return target == failedRoot end })
failedRoot, independentRoot = failedInit.box({}), failedInit.box({})
failedRoot.explored, independentRoot.explored = false, false
failedInit.current.objects = { { getContainerCount = function() return 3 end,
    getContainerByIndex = function(_, i) if i < 2 then return failedRoot end return independentRoot end } }
local failedSnapshot = failedInit.sources.collectSnapshot(failedInit.actor, true)
expect(not failedSnapshot.rootSet[failedRoot] and failedSnapshot.rootSet[independentRoot]
    and failedInit.state.warnings == 1 and #failedInit.state.init == 2,
    "throwing native helper skips only affected root, does not retry same-poll aliases, and warns once: "
    .. tostring(failedSnapshot.rootSet[failedRoot]) .. "/" .. tostring(failedSnapshot.rootSet[independentRoot])
    .. "/" .. tostring(failedInit.state.warnings) .. "/" .. tostring(#failedInit.state.init))
failedInit.sources.collectSnapshot(failedInit.actor, true)
expect(failedInit.state.warnings == 1 and #failedInit.state.init == 4,
    "native initialization warning is module-lifetime bounded while next-poll root attempts remain allowed")
local missingHelper = freshScene({ missingHelper = true })
local helperless = missingHelper.box({})
missingHelper.current.objects = { { getContainerCount = function() return 1 end, getContainerByIndex = function() return helperless end } }
expect(not missingHelper.sources.collectSnapshot(missingHelper.actor, true).rootSet[helperless]
    and missingHelper.state.warnings == 1, "missing native initialization helper fails closed with one warning")

local aliases = freshScene()
local aliasRoot = aliases.box({}, { explored = false })
aliases.current.objects = { { getContainerCount = function() return 2 end,
    getContainerByIndex = function(_, i) return aliasRoot end } }
local aliasSnap = aliases.sources.collectSnapshot(aliases.actor, true)
expect(aliasSnap.rootSet[aliasRoot] and #aliases.state.init == 1 and aliases.state.fills == 1,
    "duplicate root aliases initialize exactly once before candidates are walked")

local cold = freshScene({ cacheAbsent = true })
local coldRead = cold.sources.collectSnapshot(cold.actor, false)
expect(coldRead and cold.native.floorContainer == nil and cold.state.createdFloor == 0 and cold.state.init[1] == nil,
    "readonly cold scan neither creates floor cache nor initializes roots")
local readonlyUnopened = freshScene()
local untouchedRoot = readonlyUnopened.box({}, { explored = false })
readonlyUnopened.current.objects = { { getContainerCount = function() return 1 end,
    getContainerByIndex = function() return untouchedRoot end } }
local untouchedSnapshot = readonlyUnopened.sources.collectSnapshot(readonlyUnopened.actor, false)
expect(untouchedSnapshot.rootSet[untouchedRoot] and #readonlyUnopened.state.init == 0
    and readonlyUnopened.state.fills == 0 and readonlyUnopened.state.music == 0 and not untouchedRoot:isExplored(),
    "readonly poll includes an unopened root without initialization or exploration mutation")
local cached = freshScene()
local itemA, itemB = {}, {}
local looseA, looseB = { getItem = function() return itemA end }, { getItem = function() return itemA end }
local bagWorld = { getItem = function() return itemB end }
cached.current.world = { looseA, looseB, bagWorld }
local floorSnap = cached.sources.collectSnapshot(cached.actor, true)
local floorBox = cached.native.floorContainer[1]
expect(floorSnap.floor == floorBox and cached.state.floorClears == 1 and cached.state.floorRemoves == 1
    and cached.state.floorAdds == 2 and floorBox:contains(itemA) and floorBox:contains(itemB),
    "floor rebuild clears once and adds deduplicated current world item identities")
local unchanged = { cached.state.floorClears, cached.state.floorAdds, #cached.state.init, cached.state.fills, cached.state.music }
cached.sources.collectSnapshot(cached.actor, false)
expect(cached.state.floorClears == unchanged[1] and cached.state.floorAdds == unchanged[2]
    and #cached.state.init == unchanged[3] and cached.state.fills == unchanged[4] and cached.state.music == unchanged[5],
    "readonly cached scan causes no floor or native initialization side effects")

local cyclic = freshScene()
local cycleRoot, cycleItem = cyclic.box({}), {}
cycleRoot.items = { cycleItem }
local cycleParentCalls = 0
function cycleRoot:getContainingItem()
    cycleParentCalls = cycleParentCalls + 1
    assert(cycleParentCalls <= 4, "malformed ancestry lookup ceiling")
    return self.parentItem
end
cycleItem.getContainer = function() return cycleRoot end
cycleRoot.parentItem = cycleItem
cycleItem.getInventory = function() return cycleRoot end
cycleItem.getContainer = function() return cycleRoot end
local cycleSnap = { rootSet = { [cycleRoot] = { container = cycleRoot } }, worldItems = {} }
expect(cyclic.sources.validateCandidate(cyclic.actor, cycleItem, nil, nil, cycleSnap) == nil,
    "cyclic ancestry fails closed before any native recursive ownership call")
expect((cyclic.state.calls.ownership or 0) == 0 and (cyclic.state.calls.lock or 0) == 0,
    "cycle trace prevents recursive ownership and lock predicates on malformed chains")
expect(cycleParentCalls <= 4, "malformed ancestry traversal stays within its bounded lookup ceiling")
local malformedScene = freshScene()
local malformed = malformedScene.box({})
setmetatable(malformed, { __index = function() error("native member lookup error") end })
malformedScene.current.objects = { { getContainerCount = function() return 1 end, getContainerByIndex = function() return malformed end } }
local lookupOk, malformedSnapshot = pcall(malformedScene.sources.collectSnapshot, malformedScene.actor, false)
expect(lookupOk and malformedSnapshot and not malformedSnapshot.rootSet[malformed],
    "member lookup errors are protected and exclude only the affected root")
return assertions
