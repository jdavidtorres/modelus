local UnitEnvironment = ...
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local selected = {}
local page = { isVisible = function() return true end, inventoryPane = { selected = selected } }
local player = { getPrimaryHandItem = function() return "primary" end }
local lists = { appendUnique = function(items, item)
    for _, existing in ipairs(items) do if existing == item then return false end end
    items[#items + 1] = item
    return true
end }
local environment = UnitEnvironment.new({
    getPlayerInventory = function() return page end,
    instanceof = function(value, class) return value and value.class == class end,
    getPlayer = function() return player end,
}, { ["modelus-core/Lists"] = lists })
local selection = UnitEnvironment.loadFile(
    "mods/modelus/common/media/lua/shared/modelus-core/ItemSelection.lua", environment)
local item, other = { class = "InventoryItem" }, { class = "InventoryItem" }
page.inventoryPane.selected = { item }
expect(selection.getSelectedItem() == item, "one selected item returns its reference")
page.inventoryPane.selected = { item, other }
expect(selection.getSelectedItem() == nil, "two distinct references are rejected")
page.inventoryPane.selected = { { items = { item, item } } }
expect(selection.getSelectedItem() == item, "repeated item references resolve once")
page.inventoryPane.selected = {}
expect(selection.getSelectedItem() == nil, "empty selection resolves to nil")
page.inventoryPane.selected = { [1] = item, [3] = item }
expect(selection.getSelectedItem() == item, "sparse duplicate selection resolves once")
page.inventoryPane.selected = { { items = { item, item } } }
expect(selection.getSelectedItem() == item, "group rows deduplicate references")
page.inventoryPane.selected = { item, { items = { other } } }
expect(selection.getSelectedItem() == nil, "mixed rows with distinct items are rejected")
page.inventoryPane.selected = { { items = { item } }, { unrelated = true } }
expect(selection.getSelectedItem() == item, "rows without items are ignored")
page.isVisible = function() return false end
expect(selection.getSelectedItem() == nil, "invisible inventory is ignored")
page.isVisible = function() error("visibility failure") end
expect(selection.getSelectedItem() == nil, "throwing visibility getter is ignored")
page.isVisible = function() return true end
page.inventoryPane = nil
expect(selection.getSelectedItem() == nil, "missing inventory pane is ignored")
page.inventoryPane = {}
expect(selection.getSelectedItem() == nil, "missing selection is ignored")
environment.getPlayerInventory = nil
expect(selection.getSelectedItem() == nil, "missing inventory global is ignored")
environment.getPlayerInventory = function() return nil end
expect(selection.getSelectedItem() == nil, "missing inventory page is ignored")
expect(selection.getEquippedItem() == "primary", "equipped lookup uses primary hand")
environment.getPlayer = nil
expect(selection.getEquippedItem() == nil, "missing player global returns nil")
environment.getPlayer = function() return player end
player = nil
expect(selection.getEquippedItem() == nil, "missing player returns nil")
player = { getPrimaryHandItem = function() error("primary lookup failed") end,
    getSecondaryHandItem = function() return "secondary" end }
expect(selection.getEquippedItem() == nil, "failed primary lookup does not fall back")

local oldTable = { kept = true }
local stub = { getSelectedItem = function() end, getEquippedItem = function() end }
local legacyEnvironment = UnitEnvironment.new({ ModelusItemIdentification = oldTable },
    { ["modelus-core/ItemSelection"] = stub })
local result = UnitEnvironment.loadFile(
    "mods/modelus/common/media/lua/shared/item-identification/ItemIdentification.lua", legacyEnvironment)
expect(result == nil and legacyEnvironment.ModelusItemIdentification == oldTable
    and oldTable.getSelectedItem == stub.getSelectedItem and oldTable.getEquippedItem == stub.getEquippedItem,
    "legacy adapter preserves table identity and no-return contract")
return assertions
