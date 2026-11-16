local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local loaderChunk = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))
local Loader = loaderChunk()
local selected = {}
local page = {isVisible=function() return true end, inventoryPane={selected=selected}}
local playerObject = {getPrimaryHandItem=function() return "primary" end,
    getSecondaryHandItem=function() return "secondary" end}
local unknownCalls = 0
local environment = {
    type = type, pcall = pcall, ipairs = ipairs, pairs = pairs,
    getPlayerInventory = function() return page end,
    instanceof = function(value, class) return value and value.class == class end,
    getPlayer = function() return playerObject end,
}
setmetatable(environment, {__index = function() return nil end})
Loader.install(environment, function(name)
    unknownCalls = unknownCalls + 1
    if name == "sentinel-error" then error("fallback-error") end
    return name, "second"
end)
local Selection = environment.require("modelus-core/ItemSelection")
expect(environment.require("modelus-core/ItemSelection") == Selection,
    "a fixture caches each actual core module")
local fallbackA, fallbackB = environment.require("other-module")
expect(fallbackA == "other-module" and fallbackB == "second" and unknownCalls == 1,
    "unknown require preserves fallback return values")
local fallbackOk, fallbackError = pcall(environment.require, "sentinel-error")
expect(not fallbackOk and tostring(fallbackError):find("fallback%-error") ~= nil,
    "unknown require preserves fallback errors")
local secondEnvironment = {type=type, pcall=pcall, ipairs=ipairs, pairs=pairs, print=function() end}
setmetatable(secondEnvironment, {__index=function() return nil end})
Loader.install(secondEnvironment)
expect(secondEnvironment.require("modelus-core/Lists") ~= environment.require("modelus-core/Lists"),
    "module tables are isolated between fixtures")
local item = {class = "InventoryItem"}
selected[1] = item
expect(Selection.getSelectedItem() == item, "one selected item returns its reference")
selected[2] = {class = "InventoryItem"}
expect(Selection.getSelectedItem() == nil, "two distinct references are rejected")
selected = {{items = {item, item}}}
page.inventoryPane.selected = selected
expect(Selection.getSelectedItem() == item, "repeated item references resolve once")
page.inventoryPane.selected = {}
expect(Selection.getSelectedItem() == nil, "empty selection resolves to nil")
page.inventoryPane.selected = {[1] = item, [3] = item}
expect(Selection.getSelectedItem() == item, "sparse duplicate selection resolves the same item reference")
local group = {items = {item, item}}
page.inventoryPane.selected = {group}
expect(Selection.getSelectedItem() == item, "group rows with repeated references resolve once")
local other = {class = "InventoryItem"}
page.inventoryPane.selected = {item, {items = {other}}}
expect(Selection.getSelectedItem() == nil, "mixed rows with distinct items are rejected")
page.inventoryPane.selected = {{items = {item}}, {unrelated = true}}
expect(Selection.getSelectedItem() == item, "selected rows without items remain ignorable")
selected = {{ class = "InventoryItem" }}
page.isVisible = function() return false end
page.inventoryPane.selected = selected
expect(Selection.getSelectedItem() == nil, "invisible inventory page is ignored")
page.isVisible = function() error("visibility failure") end
expect(Selection.getSelectedItem() == nil, "throwing visibility getter is ignored")
page.isVisible = function() return true end
page.inventoryPane = nil
expect(Selection.getSelectedItem() == nil, "missing inventory pane is ignored")
page.inventoryPane = {}
expect(Selection.getSelectedItem() == nil, "missing selection is ignored")
environment.getPlayerInventory = nil
expect(Selection.getSelectedItem() == nil, "missing player-inventory UI global is ignored")
environment.getPlayerInventory = function() return nil end
expect(Selection.getSelectedItem() == nil, "missing player-inventory page is ignored")
expect(Selection.getEquippedItem() == "primary", "equipped lookup uses primary hand")
environment.getPlayer = nil
expect(Selection.getEquippedItem() == nil, "missing player global returns no equipped item")
environment.getPlayer = function() return playerObject end
playerObject = nil
expect(Selection.getEquippedItem() == nil, "missing player returns no equipped item")
playerObject = {
    getPrimaryHandItem=function() error("primary lookup failed") end,
    getSecondaryHandItem=function() return "secondary" end,
}
expect(Selection.getEquippedItem() == nil, "failed primary lookup does not fall back to secondary")

local oldTable = {kept = true}
environment.ModelusItemIdentification = oldTable
local legacy = assert(loadfile("mods/modelus/common/media/lua/shared/item-identification/ItemIdentification.lua"))
setfenv(legacy, environment)
expect(legacy() == nil and environment.ModelusItemIdentification == oldTable
    and oldTable.getSelectedItem == Selection.getSelectedItem
    and oldTable.getEquippedItem == Selection.getEquippedItem,
    "legacy adapter preserves table identity and no-return contract")

return assertions
