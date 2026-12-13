local UnitEnvironment = ...
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local item = { id = 7, container = nil }
function item:getID() return self.id end
function item:getContainer() return self.container end
function item:getFullType() return "Base.Bag" end
local items = { item }
local list = { size = function() return #items end, get = function(_, index) return items[index + 1] end }
local root = { explored = true, owner = nil, parent = {} }
function root:getType() return "container" end
function root:getVehiclePart() return nil end
function root:getParent() return self.parent end
function root:isExplored() return self.explored end
function root:getItems() return list end
item.container = root
local snapshot = { roots = { { container = root, floor = false } }, rootSet = { [root] = { container = root } } }
local sources = {
    collectSnapshot = function(_, refresh) expect(refresh == false, "model uses read-only snapshots"); return snapshot end,
    validateCandidate = function(_, candidate, source, expectedRoot)
        if candidate == item and source == root and expectedRoot == root and item.container == root then return root, root end
    end,
}
local env = UnitEnvironment.new({ModelusAutoLootSources = sources, ISInventoryPage = {},
    instanceof = function(value, class) return value == root.parent and class == "IsoObject" end,
    getText = function(key) return key end,
}, { ["auto-loot/AutoLootSources"] = true, ["modelus-core/Numbers"] = {
    isFinite = function(x) return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge end,
    isNonNegativeInteger = function(x) return type(x) == "number" and x >= 0 and x < math.huge and x % 1 == 0 end,
} })
local model = UnitEnvironment.loadFile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua", env)
local player = {}
local result = model.collectRows(player)
expect(result.available and #result.rows == 1, "collects one direct original item")
expect(result.rows[1].item == item and result.rows[1].source == root and result.rows[1].kind == "furniture",
    "row preserves item and source identity")
expect(model.validateRow(player, result.rows[1]), "fresh exact row validates")
expect(items[1] == item and item.container == root, "collection does not move or replace original contents")
item.container = {}
expect(not model.validateRow(player, result.rows[1]), "changed source invalidates stale row")
item.container = root

local vehiclePart = {}
root.getVehiclePart = function() return vehiclePart end
local excluded = model.collectRows(player)
expect(excluded.available and #excluded.rows == 0, "vehicle-part roots are excluded without initializing or enumerating items")
root.getVehiclePart = function() return nil end

local getVehiclePart = root.getVehiclePart
root.getVehiclePart = nil
local missingRequiredApi = model.collectRows(player)
expect(not missingRequiredApi.available and #missingRequiredApi.rows == 0,
    "missing required container API yields unavailable empty result")
root.getVehiclePart = getVehiclePart

local oldGetID = item.getID
local itemWithoutId = { container = root }
function itemWithoutId:getID() return nil end
items = { itemWithoutId, item }
local missingIdentity = model.collectRows(player)
expect(missingIdentity.available and #missingIdentity.rows == 1 and missingIdentity.rows[1].item == item,
    "item without an available ID is omitted while other items from its root remain")
item.getID = oldGetID
items = { item }

local oldSnapshot = snapshot
local unexplored = { explored = false, parent = root.parent }
function unexplored:getType() return "container" end
function unexplored:getVehiclePart() return nil end
function unexplored:getParent() return self.parent end
function unexplored:isExplored() return self.explored end
function unexplored:getItems() return list end
local searchCalls = 0
env.ISInventoryPage.checkExplored = function() searchCalls = searchCalls + 1; error("partial native search failure") end
snapshot = { roots = { { container = unexplored, floor = false }, { container = root, floor = false } },
    rootSet = { [unexplored] = {}, [root] = {} } }
local failedSearch = model.collectRows(player)
local failedSearchAgain = model.collectRows(player)
expect(failedSearch.available and #failedSearch.rows == 1 and failedSearch.rows[1].item == item
    and failedSearchAgain.available and #failedSearchAgain.rows == 1 and searchCalls == 1,
    "failed root search is omitted without retry while a healthy root remains available across refreshes")

local parentFurniture = { class = "IsoObject" }
env.instanceof = function(value, class) return value ~= nil and value.class == class end
root.parent = parentFurniture
local parentCorpse = { class = "IsoDeadBody" }
function parentCorpse:isAnimal() return false end
local itemB = { id = 8 }
function itemB:getID() return self.id end
function itemB:getContainer() return self.container end
function itemB:getFullType() return "Base.Bag" end
local nestedItem = { id = 9 }
local nestedContainer = { nestedItem }
itemB.class = "InventoryContainer"
function nestedItem:getID() return self.id end
function nestedItem:getContainer() return self.container end
function nestedContainer:getContainingItem() return itemB end
function nestedContainer:getItems()
    return { size = function() return 1 end, get = function() return nestedItem end }
end
nestedItem.container = nestedContainer
function itemB:getInventory() return nestedContainer end
local itemsB = { itemB }
local listB = { size = function() return #itemsB end, get = function(_, index) return itemsB[index + 1] end }
local corpseRoot = { explored = true, parent = parentCorpse }
function corpseRoot:getType() return "inventorymale" end
function corpseRoot:getVehiclePart() return nil end
function corpseRoot:getParent() return self.parent end
function corpseRoot:isExplored() return self.explored end
function corpseRoot:getItems() return listB end
itemB.container = corpseRoot
local itemC = { id = 11 }
function itemC:getID() return self.id end
function itemC:getContainer() return self.container end
function itemC:getFullType() return "Base.Bag" end
local itemsC = { itemC }
local listC = { size = function() return #itemsC end, get = function(_, index) return itemsC[index + 1] end }
local furnitureRoot2 = { explored = true, parent = parentFurniture }
function furnitureRoot2:getType() return "container" end
function furnitureRoot2:getVehiclePart() return nil end
function furnitureRoot2:getParent() return self.parent end
function furnitureRoot2:isExplored() return self.explored end
function furnitureRoot2:getItems() return listC end
itemC.container = furnitureRoot2
items = { item, item }
snapshot = {
    roots = { { container = root, floor = false }, { container = corpseRoot, floor = false },
        { container = furnitureRoot2, floor = false } },
    rootSet = { [root] = {}, [corpseRoot] = {}, [furnitureRoot2] = {} },
}
local denied = {}
sources.validateCandidate = function(_, candidate, source, expectedRoot)
    if denied[source] then return nil end
    if candidate:getContainer() == source and (source == expectedRoot
            or (source == nestedContainer and expectedRoot == corpseRoot and itemB.container == corpseRoot))
            then return source, expectedRoot end
end
local multi = model.collectRows(player)
expect(multi.available and #multi.rows == 4 and multi.rows[1].item == item
    and multi.rows[2].item == itemB and multi.rows[3].item == nestedItem and multi.rows[4].item == itemC,
    "corpses and multi-root furniture collection deduplicates repeated original references")
expect(multi.rows[1].itemId ~= multi.rows[4].itemId and multi.rows[1].label ~= multi.rows[4].label,
    "same item types from two furniture roots retain distinct IDs and source labels")
expect(multi.rows[3].item == nestedItem and multi.rows[3].itemId == 9
    and multi.rows[3].source == nestedContainer and multi.rows[3].root == corpseRoot
    and multi.rows[3].kind == "corpse" and multi.rows[3].label == "IGUI_ModelusNearbyLootCorpse 1",
    "nested item retains its identity, immediate source and physical corpse root")
local nestedRow = multi.rows[3]
itemB.container = furnitureRoot2
expect(not model.validateRow(player, nestedRow, snapshot), "moved ancestor invalidates nested row")
itemB.container = corpseRoot
denied[nestedContainer] = true
expect(not model.validateRow(player, nestedRow, snapshot), "denied nested source invalidates nested row")
denied[nestedContainer] = nil
nestedItem.id = 90
expect(not model.validateRow(player, nestedRow, snapshot), "changed nested item identity invalidates row")
nestedItem.id = 9
local nestedMismatch = { item = nestedItem, itemId = 9, source = nestedContainer,
    root = furnitureRoot2, kind = "furniture" }
expect(not model.validateRow(player, nestedMismatch, snapshot), "wrong physical root invalidates nested row")
local batchSnapshot = snapshot
local collectionsBeforeBatch = 0
sources.collectSnapshot = function()
    collectionsBeforeBatch = collectionsBeforeBatch + 1
    return batchSnapshot
end
for _, row in ipairs(multi.rows) do
    expect(model.validateRow(player, row, batchSnapshot), "supplied batch snapshot validates each exact source row")
end
expect(collectionsBeforeBatch == 0, "supplied snapshot avoids collecting a second snapshot during synchronous preflight")
local mismatchedSource = {
    item = itemB, itemId = itemB.id, source = furnitureRoot2, root = furnitureRoot2, kind = "furniture",
}
expect(not model.validateRow(player, mismatchedSource, batchSnapshot),
    "supplied snapshot does not authorize an item from a different source")
local mismatchedId = {
    item = itemC, itemId = itemC.id + 1, source = furnitureRoot2, root = furnitureRoot2, kind = "furniture",
}
expect(not model.validateRow(player, mismatchedId, batchSnapshot),
    "supplied snapshot rejects a changed item ID")
sources.collectSnapshot = function() return batchSnapshot end

local deniedRoots = {}
for index, reason in ipairs({ "owned", "locked", "inaccessible" }) do
    local deniedItem = { id = 20 + index }
    function deniedItem:getID() return self.id end
    function deniedItem:getContainer() return self.container end
    local values = { deniedItem }
    local deniedList = { size = function() return #values end, get = function(_, at) return values[at + 1] end }
    local deniedRoot = { explored = true, parent = parentFurniture, reason = reason }
    function deniedRoot:getType() return "container" end
    function deniedRoot:getVehiclePart() return nil end
    function deniedRoot:getParent() return self.parent end
    function deniedRoot:isExplored() return self.explored end
    function deniedRoot:getItems() return deniedList end
    deniedItem.container, deniedRoots[index] = deniedRoot, deniedRoot
    denied[deniedRoot] = true
    snapshot.roots[#snapshot.roots + 1] = { container = deniedRoot, floor = false }
    snapshot.rootSet[deniedRoot] = {}
end
local filtered = model.collectRows(player)
expect(filtered.available and #filtered.rows == 4,
    "owned, locked and inaccessible candidates returned as denied by source validation are excluded")

local floorItem = { id = 99 }
function floorItem:getID() return self.id end
function floorItem:getContainer() return self.container end
local staleFloorItem = { id = 100 }
function staleFloorItem:getID() return self.id end
function staleFloorItem:getContainer() return self.container end
local floorItems = { floorItem, staleFloorItem }
local floorList = { size = function() return #floorItems end, get = function(_, index) return floorItems[index + 1] end }
local floorRoot = { explored = false }
function floorRoot:getType() return "floor" end
function floorRoot:getItems() return floorList end
floorItem.container, staleFloorItem.container = floorRoot, floorRoot
local vehicleRoot = { explored = false, parent = parentFurniture }
function vehicleRoot:getType() return "container" end
function vehicleRoot:getVehiclePart() return {} end
function vehicleRoot:getParent() return self.parent end
function vehicleRoot:isExplored() return self.explored end
function vehicleRoot:getItems() error("excluded vehicle root enumerated") end
snapshot.roots[#snapshot.roots + 1] = { container = floorRoot, floor = true }
snapshot.roots[#snapshot.roots + 1] = { container = vehicleRoot, floor = false }
snapshot.rootSet[floorRoot], snapshot.rootSet[vehicleRoot] = {}, {}
local searches = 0
env.ISInventoryPage.checkExplored = function(page, container, actor)
    expect(page == env.ISInventoryPage and actor == player, "native search gets class receiver and exact actor")
    searches = searches + 1
    container.explored = true
end
local validateBeforeFloor = sources.validateCandidate
sources.validateCandidate = function(_, candidate, source, expectedRoot, current)
    if source == floorRoot then
        if candidate == floorItem and expectedRoot == floorRoot
                and current.worldItems and current.worldItems[floorItem] then return source, source end
        return nil
    end
    return validateBeforeFloor(_, candidate, source, expectedRoot, current)
end
snapshot.worldItems = { [floorItem] = {} }
local bounded = model.collectRows(player)
expect(bounded.available and #bounded.rows == 5 and bounded.rows[5].item == floorItem
    and bounded.rows[5].kind == "floor" and bounded.rows[5].source == floorRoot and searches == 0
    and not floorRoot.explored and not vehicleRoot.explored,
    "ground world original is included without exploration while stale floor and vehicle roots remain excluded")
local floorRow = bounded.rows[5]
expect(floorRow.root == floorRoot and floorRow.itemId == floorItem.id
    and floorRow.label == "IGUI_ModelusNearbyLootFloor 1"
    and model.validateRow(player, floorRow, snapshot),
    "floor row preserves the actual native root, original ID, numbered Ground label, and fresh membership")
local forgedFloorId = { item=floorItem, itemId=floorItem.id + 1,
    source=floorRoot, root=floorRoot, kind="floor" }
local forgedFloorKind = { item=floorItem, itemId=floorItem.id,
    source=floorRoot, root=floorRoot, kind="furniture" }
local forgedFloorSource = { item=floorItem, itemId=floorItem.id,
    source=furnitureRoot2, root=furnitureRoot2, kind="floor" }
expect(not model.validateRow(player, forgedFloorId, snapshot)
    and not model.validateRow(player, forgedFloorKind, snapshot)
    and not model.validateRow(player, forgedFloorSource, snapshot),
    "floor revalidation rejects forged IDs, classifications, and sources")
snapshot.worldItems[floorItem] = nil
expect(not model.validateRow(player, floorRow, snapshot),
    "floor row is rejected as soon as its original leaves authoritative world membership")
snapshot.worldItems[floorItem] = {}
local rootsBeforeFloorOmission = snapshot.roots
local rootsWithoutFloor = {}
for _, entry in ipairs(rootsBeforeFloorOmission) do
    if entry.container ~= floorRoot then rootsWithoutFloor[#rootsWithoutFloor + 1] = entry end
end
snapshot.roots = rootsWithoutFloor
local omittedFloor = model.collectRows(player)
expect(omittedFloor.available and #omittedFloor.rows == 4,
    "floor items are omitted when native snapshot no longer exposes the floor root")
snapshot.roots = rootsBeforeFloorOmission
snapshot.roots[#snapshot.roots] = nil
snapshot.worldItems = nil
sources.validateCandidate = validateBeforeFloor

local searchedItem = { id = 10 }
local searchRoot
function searchedItem:getID() return self.id end
function searchedItem:getContainer() return searchRoot end
local searchItems = { searchedItem }
local searchList = { size = function() return #searchItems end, get = function(_, index) return searchItems[index + 1] end }
searchRoot = { explored = false, parent = parentFurniture }
function searchRoot:getType() return "container" end
function searchRoot:getVehiclePart() return nil end
function searchRoot:getParent() return self.parent end
function searchRoot:isExplored() return self.explored end
function searchRoot:getItems() return searchList end
local sourcesBefore = sources.collectSnapshot
sources.collectSnapshot = function(_, refresh) expect(refresh == false, "every view scan remains non-floor-refreshing"); return {
    roots = { { container = searchRoot, floor = false } }, rootSet = { [searchRoot] = {} },
} end
snapshot = nil
sources.validateCandidate = function(_, candidate, source, expectedRoot)
    if candidate == searchedItem and candidate:getContainer() == source and source == expectedRoot then return source, source end
end
local searched = model.collectRows(player)
local searchedAgain = model.collectRows(player)
expect(searched.available and #searched.rows == 1 and searchedAgain.available and searches == 1,
    "included unexplored storage is initialized through native helper exactly once")
sources.collectSnapshot = function() return nil end
local discoveryFailure = model.collectRows(player)
expect(not discoveryFailure.available and #discoveryFailure.rows == 0, "failed discovery produces unavailable empty rows")
sources.collectSnapshot = sourcesBefore
snapshot = oldSnapshot
do
    local house, corpse, ground = {parent=parentFurniture}, {parent=parentCorpse}, {}
    local roots = {house, corpse, ground}
    local function listOf(values)
        return {size=function() return #values end, get=function(_, index) return values[index+1] end}
    end
    for index, container in ipairs(roots) do
        container.values = {}
        container.getItems = function(self) return listOf(self.values) end
        container.getType = function() return index==3 and "floor" or "container" end
        container.getVehiclePart = function() return nil end
        container.getParent = function(self) return self.parent end
        container.isExplored = function() return true end
    end
    local nextId=1000
    local function makeItem(fullType, source, portable)
        nextId=nextId+1
        local value={id=nextId,fullType=fullType,container=source,
            class=portable and "InventoryContainer" or nil}
        function value:getID() return self.id end
        function value:getContainer() return self.container end
        function value:getFullType() return self.fullType end
        source.values[#source.values+1]=value
        if portable then
            local child={values={},owner=value}
            function child:getItems() return listOf(self.values) end
            function child:getContainingItem() return self.owner end
            function value:getInventory() return child end
            value.child=child
        end
        return value
    end
    local houseRing=makeItem("Base.KeyRing",house,true)
    local houseKey=makeItem("Base.Key1",houseRing.child,false)
    local corpseRing=makeItem("Base.KeyRing",corpse,true)
    local corpseKey=makeItem("Base.Key1",corpseRing.child,false)
    local bagA=makeItem("Base.Bag",house,true)
    local bagB=makeItem("Base.Bag",bagA.child,true)
    local deepRing=makeItem("Base.KeyRing",bagB.child,true)
    local deepKey=makeItem("Base.Key1",deepRing.child,false)
    local floorRing=makeItem("Base.KeyRing",ground,true)
    local floorKey=makeItem("Base.Key1",floorRing.child,false)
    local empty=makeItem("Base.Bag",house,true)
    local broken=makeItem("Base.Bag",house,true)
    broken.child.owner=empty
    local unreadable=makeItem("Base.Bag",corpse,true)
    unreadable.child.getItems=function() return {size=function() return 2 end,
        get=function(_, i) if i==0 then return corpseKey end; error("broken list") end} end
    house.values[#house.values+1]=houseRing
    local carried={values={}}
    local equipped={values={}}
    local carriedRing=makeItem("Base.KeyRing",carried,true)
    local carriedKey=makeItem("Base.Key1",carriedRing.child,false)
    local equippedRing=makeItem("Base.KeyRing",equipped,true)
    local equippedKey=makeItem("Base.Key1",equippedRing.child,false)
    player.getInventory=function() error("model must not traverse player inventory") end
    local fixtureSnapshot={roots={{container=house,floor=false},{container=corpse,floor=false},
        {container=ground,floor=true}},rootSet={[house]={},[corpse]={},[ground]={}}}
    sources.collectSnapshot=function() return fixtureSnapshot end
    sources.validateCandidate=function(_, candidate, source, expectedRoot)
        if candidate.container~=source then return nil end
        local current, visited = source, {}
        while current and not visited[current] do
            visited[current]=true
            if current.denied then return nil end
            if current==expectedRoot then return source,expectedRoot end
            local owner=current.owner
            if not owner or owner.child~=current then return nil end
            current=owner.container
        end
    end
    local searchesBefore=searches
    local fixture=model.collectRows(player)
    local byItem={}
    for _, row in ipairs(fixture.rows) do
        expect(not byItem[row.item], "original portable fixture item is emitted at most once")
        byItem[row.item]=row
    end
    for _, entry in ipairs({
        {houseKey,houseRing.child,house,"furniture","IGUI_ModelusNearbyLootFurniture 1"},
        {corpseKey,corpseRing.child,corpse,"corpse","IGUI_ModelusNearbyLootCorpse 1"},
        {deepKey,deepRing.child,house,"furniture","IGUI_ModelusNearbyLootFurniture 1"},
        {floorKey,floorRing.child,ground,"floor","IGUI_ModelusNearbyLootFloor 1"},
    }) do
        local row=byItem[entry[1]]
        expect(row and row.itemId==entry[1].id and row.source==entry[2] and row.root==entry[3]
            and row.kind==entry[4] and row.label==entry[5] and model.validateRow(player,row,fixtureSnapshot),
            "key row preserves identity, immediate source, physical root, kind and label")
    end
    expect(fixture.available and byItem[empty] and byItem[broken] and byItem[unreadable]
            and not byItem[carriedRing] and not byItem[carriedKey]
            and not byItem[equippedRing] and not byItem[equippedKey] and searches==searchesBefore,
        "empty and broken branches preserve valid siblings and carried/equipped keys are excluded")
    expect(houseRing.container==house and houseKey.container==houseRing.child
            and deepKey.container==deepRing.child and floorRing.container==ground,
        "collection leaves original membership unchanged")
    bagA.child.denied=true
    expect(not model.validateRow(player,byItem[deepKey],fixtureSnapshot),
        "denied locked or owned ancestor invalidates nested row")
    bagA.child.denied=nil
    deepRing.container=carried
    expect(not model.validateRow(player,byItem[deepKey],fixtureSnapshot),
        "moving ancestor into player inventory invalidates nested row")
    deepRing.container=bagB.child
    local originalChild=deepRing.child
    deepRing.child=bagA.child
    expect(not model.validateRow(player,byItem[deepKey],fixtureSnapshot),
        "cyclic or mismatched ancestor links are rejected")
    deepRing.child=originalChild
    local validator=sources.validateCandidate
    bagA.child.values[#bagA.child.values+1]=bagA
    sources.validateCandidate=function(actor,candidate,source,expectedRoot,snap)
        if candidate==bagA and source==bagA.child then return source,expectedRoot end
        return validator(actor,candidate,source,expectedRoot,snap)
    end
    local cyclic=model.collectRows(player)
    expect(cyclic.available and #cyclic.rows==#fixture.rows,
        "cycle in a malformed enumerated child terminates without duplicate rows")
    bagA.child.values[#bagA.child.values]=nil
    sources.validateCandidate=validator
    local previousGetItems=house.getItems
    house.getItems=function() return {size=function() return 2 end,
        get=function(_, index) if index==0 then return houseRing end; error("bad root list") end} end
    local unavailable=model.collectRows(player)
    expect(not unavailable.available and #unavailable.rows==0,
        "failed root list read never emits a partial result")
    house.getItems=previousGetItems
    sources.validateCandidate=function() error("validator failure") end
    unavailable=model.collectRows(player)
    expect(not unavailable.available and #unavailable.rows==0,
        "unexpected validator failure returns unavailable without partial rows")
    sources.validateCandidate=validator
end
return assertions
