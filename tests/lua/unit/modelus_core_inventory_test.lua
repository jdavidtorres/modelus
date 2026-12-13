local UnitEnvironment = ...
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local numbers = {
    isFinite=function(x) return type(x)=="number" and x==x and x~=math.huge and x~=-math.huge end,
    isNonNegativeInteger=function(x) return type(x)=="number" and x>=0 and x<math.huge and x%1==0 end,
}
local lists = {}
function lists.values(value)
    if not value then return {} end
    local result = {}
    for i=0,value:size()-1 do result[#result+1]=value:get(i) end
    return result
end
function lists.contains(value, target)
    for _, item in ipairs(lists.values(value)) do if item==target then return true end end
    return false
end
local environment = UnitEnvironment.new({instanceof=function(value, class) return value and value.class==class end},
    { ["modelus-core/Lists"]=lists, ["modelus-core/Numbers"]=numbers })
local Inventory = UnitEnvironment.loadFile("mods/modelus/common/media/lua/shared/modelus-core/Inventory.lua", environment)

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

local rootItems, firstItems, secondItems = {}, {}, {}
local playerRoot = {getItems=function() return list(rootItems) end}
local firstSource = {getItems=function() return list(firstItems) end}
local secondSource = {getItems=function() return list(secondItems) end}
local firstBag = {class="InventoryContainer", getContainer=function() return playerRoot end,
    getInventory=function() return firstSource end}
local secondBag = {class="InventoryContainer", getContainer=function() return playerRoot end,
    getInventory=function() return secondSource end}
firstSource.getContainingItem = function() return firstBag end
secondSource.getContainingItem = function() return secondBag end
local equipped = {[firstBag]=true, [secondBag]=true}
local player = {getInventory=function() return playerRoot end,
    isEquipped=function(_, item) return equipped[item] == true end}
rootItems[1], rootItems[2] = firstBag, secondBag
local looseReads = 0
local looseBag = {class="InventoryContainer", getContainer=function() return playerRoot end,
    getInventory=function() looseReads = looseReads + 1; return {} end}
rootItems[3] = looseBag
local direct = {getContainer=function() return firstSource end}
local other = {getContainer=function() return secondSource end}
local innerReads = 0
local innerBag = {class="InventoryContainer", getContainer=function() return firstSource end,
    getInventory=function() innerReads = innerReads + 1; return {} end}
local invalid = {getContainer=function() error("unreadable") end}
firstItems[1], firstItems[2], firstItems[3], firstItems[4] = direct, innerBag, direct, invalid
secondItems[1] = other
local origins = Inventory.equippedActionItems(player)
expect(#origins == 3 and origins[1].item == direct and origins[2].item == innerBag
    and origins[3].item == other, "equipped direct items preserve order and deduplicate by identity")
expect(innerReads == 0, "enumeration never opens a nested bag")
expect(looseReads == 0, "enumeration never opens an unequipped bag")
expect(Inventory.hasEquippedActionOrigin(player, origins[1]), "captured direct origin is valid")
expect(not Inventory.hasEquippedActionOrigin(player, {item=direct, bag=innerBag, source=firstSource}),
    "nested bag cannot forge an equipped source")
equipped[firstBag] = false
expect(not Inventory.hasEquippedActionOrigin(player, origins[1]), "unequipped origin is rejected")
equipped[firstBag] = true
direct.getContainer = function() return secondSource end
expect(not Inventory.hasEquippedActionOrigin(player, origins[1]), "changed item owner is rejected")
direct.getContainer = function() return firstSource end
firstSource.getContainingItem = function() return secondBag end
expect(not Inventory.hasEquippedActionOrigin(player, origins[1]), "changed source backlink is rejected")
firstSource.getContainingItem = function() return firstBag end
firstItems[1], firstItems[3] = nil, nil
expect(not Inventory.hasEquippedActionOrigin(player, origins[1]), "missing direct membership is rejected")
expect(not Inventory.hasEquippedActionOrigin({}, origins[1]), "missing player inventory is rejected")
expect(not Inventory.hasEquippedActionOrigin(player, {}), "malformed origin is rejected")
expect(innerReads == 0, "origin checks never open a nested bag")

firstItems[1], firstItems[2], firstItems[3] = direct, innerBag, nil
local sameType = {getContainer=function() return firstSource end}
firstItems[3] = sameType
local keyringReads = 0
local looseKeyring = {class="InventoryContainer", getContainer=function() return playerRoot end,
    getInventory=function() keyringReads = keyringReads + 1; return {} end}
rootItems[4] = looseKeyring
origins = Inventory.equippedActionItems(player)
expect(#origins == 4 and origins[1].item == direct and origins[3].item == sameType
    and origins[4].item == other, "different direct identities remain distinct in source order")
expect(keyringReads == 0 and looseReads == 0 and innerReads == 0,
    "loose keyring, loose bag and inner bag inventories are never read")
local originalRoot = rootItems
rootItems = {secondBag, looseBag, looseKeyring}
expect(not Inventory.hasEquippedActionOrigin(player, origins[1]), "bag removed from root invalidates origin")
rootItems = originalRoot
firstBag.getContainer = function() return secondSource end
expect(not Inventory.hasEquippedActionOrigin(player, origins[1]), "bag owner change invalidates origin")
firstBag.getContainer = function() return playerRoot end
firstItems[1] = nil
direct.getContainer = function() return secondSource end
secondItems[2] = direct
expect(not Inventory.hasEquippedActionOrigin(player, origins[1]), "moving item to another equipped bag invalidates captured origin")
expect(not Inventory.hasEquippedActionOrigin(player, {item=direct, bag=innerBag, source=secondSource}),
    "forged nested bag owner cannot validate another equipped source")

local localPlayer = {getPlayerNum=function() return 0 end}
environment.isClient=function() return false end
environment.isServer=function() return false end
environment.getSpecificPlayer=function() return localPlayer end
expect(Inventory.isLocalSinglePlayer(localPlayer), "local player zero eligible")
expect(not Inventory.isLocalSinglePlayer({getPlayerNum=function() return 0 end}), "stale player rejected")
localPlayer.getPlayerNum=function() return 1 end
expect(not Inventory.isLocalSinglePlayer(localPlayer), "nonzero player rejected")
localPlayer.getPlayerNum=function() return 0 end
for _, key in ipairs({"isClient", "isServer"}) do
    environment[key]=function() return true end
    expect(not Inventory.isLocalSinglePlayer(localPlayer), key .. " true rejected")
    environment[key]=function() return nil end
    expect(not Inventory.isLocalSinglePlayer(localPlayer), key .. " unknown rejected")
    environment[key]=function() return false end
end
return assertions
