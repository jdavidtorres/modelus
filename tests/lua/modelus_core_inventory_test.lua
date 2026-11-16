local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local loaderChunk = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))
local Loader = loaderChunk()
local environment = {type=type, pcall=pcall, ipairs=ipairs, pairs=pairs, error=error, tostring=tostring}
environment.instanceof = function(value, class) return value and value.class == class end
setmetatable(environment, {__index=function() return nil end})
Loader.install(environment)
local chunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Inventory.lua"))
setfenv(chunk, environment)
local Inventory = chunk()

local function list(values)
    return {size=function() return #values end, get=function(_, index) return values[index + 1] end}
end
local trace = {}
local leaf = {name="leaf"}
local nested = {name="nested", class="InventoryContainer"}
function nested:IsInventoryContainer() return true end
function nested:getInventory() return {getItems=function() return list({leaf}) end} end
local root = {getItems=function() return list({nested}) end}
Inventory.walkGuarded(root, function(item, depth) trace[#trace + 1] = item.name .. depth end)
expect(trace[1] == "nested0" and trace[2] == "leaf1", "guarded traversal is depth-first in native order")

local shared = {name="shared", class="InventoryContainer"}
function shared:getInventory() return root end
function shared:IsInventoryContainer() return true end
local roots = {getItems=function() return list({shared, leaf}) end}
trace = {}
Inventory.walkDistinct(roots, function(item, depth) trace[#trace + 1] = item.name .. depth end, "pre")
expect(#trace == 3 and trace[1] == "shared0" and trace[2] == "nested1" and trace[3] == "leaf2",
    "distinct traversal suppresses repeated container/item identities")
trace = {}
Inventory.walkDistinct(roots, function(item, depth) trace[#trace + 1] = item.name .. depth end, "post")
expect(trace[1] == "leaf2" and trace[2] == "nested1" and trace[3] == "shared0",
    "post order visits after nested traversal")
local ok = pcall(Inventory.walkDistinct, roots, function() end, "invalid")
expect(not ok, "invalid traversal order is rejected")
trace = {}
Inventory.walkDistinct(roots, function(item, depth) trace[#trace + 1] = item.name .. depth end, "pre")
expect(#trace == 3 and trace[1] == "shared0" and trace[2] == "nested1" and trace[3] == "leaf2",
    "distinct traversal creates fresh visited maps for each top-level call")
local marker = {}
local visitorOk, visitorError = pcall(function()
    Inventory.walkDistinct(roots, function() error(marker) end, "pre")
end)
expect(not visitorOk and visitorError == marker, "visitor errors propagate unchanged")
local guardedVisitorOk, guardedVisitorError = pcall(function()
    Inventory.walkGuarded(root, function() error(marker) end)
end)
expect(not guardedVisitorOk and guardedVisitorError == marker,
    "guarded traversal visitor errors propagate unchanged")

local guardedVisits = {}
local getItemsFailure = {getItems=function() error(marker) end}
Inventory.walkGuarded(getItemsFailure, function(item) guardedVisits[#guardedVisits + 1] = item end)
expect(#guardedVisits == 0, "guarded getItems failure truncates that subtree")
local sizeFailure = {getItems=function() return {size=function() error(marker) end} end}
Inventory.walkGuarded(sizeFailure, function(item) guardedVisits[#guardedVisits + 1] = item end)
expect(#guardedVisits == 0, "guarded size failure leaves the zero default")
local secondItem = {name="second"}
local guardedReadFailure = {getItems=function()
    return {size=function() return 2 end, get=function(_, index)
        if index == 0 then error(marker) end
        return secondItem
    end}
end}
Inventory.walkGuarded(guardedReadFailure, function(item) guardedVisits[#guardedVisits + 1] = item end)
expect(#guardedVisits == 1 and guardedVisits[1] == secondItem,
    "guarded get failure skips only that element and continues")
local predicateFailure = {name="predicate"}
function predicateFailure:IsInventoryContainer() error(marker) end
local nestedDescents = 0
function predicateFailure:getInventory() nestedDescents = nestedDescents + 1; return root end
local predicateRoot = {getItems=function() return list({predicateFailure}) end}
Inventory.walkGuarded(predicateRoot, function(item) guardedVisits[#guardedVisits + 1] = item end)
expect(guardedVisits[#guardedVisits] == predicateFailure and nestedDescents == 0,
    "guarded predicate failure retains the item visit but skips descent")
local nestedFailure = {name="nested-failure"}
function nestedFailure:IsInventoryContainer() return true end
function nestedFailure:getInventory() error(marker) end
Inventory.walkGuarded({getItems=function() return list({nestedFailure}) end},
    function(item) guardedVisits[#guardedVisits + 1] = item end)
expect(guardedVisits[#guardedVisits] == nestedFailure,
    "guarded nested-getter failure skips only descent")

local invalidOrderReads = 0
local invalidOrderRoot = {getItems=function() invalidOrderReads = invalidOrderReads + 1; return list({}) end}
local invalidOrderOk = pcall(Inventory.walkDistinct, invalidOrderRoot, function() end, "sideways")
expect(not invalidOrderOk and invalidOrderReads == 0,
    "invalid order is rejected before native reads")
local rawRootFailure = {}
local rawRootOk, rawRootError = pcall(Inventory.walkDistinct,
    {getItems=function() error(rawRootFailure) end}, function() end, "pre")
expect(not rawRootOk and rawRootError == rawRootFailure,
    "distinct getItems error propagates unchanged")
local rawSizeFailure = {}
local rawSizeOk, rawSizeError = pcall(Inventory.walkDistinct,
    {getItems=function() return {size=function() error(rawSizeFailure) end} end}, function() end, "pre")
expect(not rawSizeOk and rawSizeError == rawSizeFailure,
    "distinct size error propagates unchanged")
local rawGetFailure = {}
local rawGetOk, rawGetError = pcall(Inventory.walkDistinct,
    {getItems=function() return {size=function() return 1 end, get=function() error(rawGetFailure) end} end},
    function() end, "pre")
expect(not rawGetOk and rawGetError == rawGetFailure,
    "distinct get error propagates unchanged")
local rawClassFailure = {}
environment.instanceof = function() error(rawClassFailure) end
local classItem = {name="class"}
local rawClassOk, rawClassError = pcall(Inventory.walkDistinct,
    {getItems=function() return list({classItem}) end}, function() end, "pre")
expect(not rawClassOk and rawClassError == rawClassFailure,
    "distinct class-check error propagates unchanged")
environment.instanceof = function(value, class) return value and value.class == class end
local rawNestedFailure = {}
local rawNestedItem = {class="InventoryContainer", getInventory=function() error(rawNestedFailure) end}
local rawNestedOk, rawNestedError = pcall(Inventory.walkDistinct,
    {getItems=function() return list({rawNestedItem}) end}, function() end, "pre")
expect(not rawNestedOk and rawNestedError == rawNestedFailure,
    "distinct nested getter error propagates unchanged")

return assertions
