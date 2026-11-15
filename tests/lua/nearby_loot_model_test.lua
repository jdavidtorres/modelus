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
local env = setmetatable({
    require = function() end, ModelusAutoLootSources = sources, ISInventoryPage = {},
    instanceof = function(value, class) return value == root.parent and class == "IsoObject" end,
    getText = function(key) return key end,
    setmetatable = setmetatable, ipairs = ipairs, pairs = pairs, type = type, tostring = tostring,
    pcall = pcall, table = table, math = math, string = string,
}, { __index = _G })
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua"))
setfenv(chunk, env)
local model = chunk()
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
    if candidate:getContainer() == source and source == expectedRoot then return source, source end
end
local multi = model.collectRows(player)
expect(multi.available and #multi.rows == 3 and multi.rows[1].item == item
    and multi.rows[2].item == itemB and multi.rows[3].item == itemC,
    "corpses and multi-root furniture collection deduplicates repeated original references")
expect(multi.rows[1].itemId ~= multi.rows[3].itemId and multi.rows[1].label ~= multi.rows[3].label,
    "same item types from two furniture roots retain distinct IDs and source labels")
expect(multi.rows[2].item == itemB and #multi.rows == 3 and nestedItem ~= multi.rows[2].item,
    "bag is represented once as a direct item without flattening its nested inventory")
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
expect(filtered.available and #filtered.rows == 3,
    "owned, locked and inaccessible candidates returned as denied by source validation are excluded")

local floorRoot = { explored = false }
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
local bounded = model.collectRows(player)
expect(bounded.available and #bounded.rows == 3 and searches == 0
    and not floorRoot.explored and not vehicleRoot.explored,
    "floor and vehicle roots are excluded and never searched")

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
return assertions
