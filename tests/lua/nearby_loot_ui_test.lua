local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local paneClass = {}
local originalRenderCalls, originalModeCalls = 0, 0
local originalLootAllCalls = 0
function paneClass.refreshContainer() end
function paneClass.update() end
function paneClass.renderdetails() originalRenderCalls = originalRenderCalls + 1 end
function paneClass.setMode(_, mode) originalModeCalls = originalModeCalls + 1; return mode end
function paneClass.canPutIn() return true end
function paneClass.lootAll() originalLootAllCalls = originalLootAllCalls + 1; return "native-loot-all" end

local player = {}
local rows = {}
local env = setmetatable({
    ModelusNearbyLootModel = { collectRows = function() return { available = true, rows = rows } end },
    ModelusNearbyLootTransfer = {},
    ISMouseDrag = {}, table = table, pairs = pairs, ipairs = ipairs, type = type,
    tostring = tostring, setmetatable = setmetatable, getSpecificPlayer = function() return player end,
    getTimestampMs = function() return 0 end, require = function() end,
}, { __index = _G })
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootPane.lua"))
setfenv(chunk, env)
local adapter = chunk()
local pane = setmetatable({
    player = 0, selected = {}, items = {}, collapsed = {}, itemSortFunc = function(a, b) return a.name < b.name end,
    inventory = { setDrawDirty = function() end },
}, { __index = paneClass })
local page = { inventoryPane = pane }
local state = { player = player, active = true, dirty = true }
expect(adapter.install(page, state), "adapter installs on the existing native pane")
state.populationPending = false
expect(page.inventoryPane == pane and pane.modelusNearbyLootState == state,
    "adapter retains the same native pane object")
expect(pane:setMode("icons") == "details", "active adapter forces native details mode")
expect(not pane:canPutIn(), "active aggregate pane is not an implicit deposit target")
pane:renderdetails(false)
expect(originalRenderCalls == 1, "adapter delegates drawing to the original native renderer")
expect(originalModeCalls == 1, "mode wrapper delegates after constraining active mode")
expect(adapter.deactivate(page), "adapter can leave aggregate mode")
expect(pane:canPutIn() and pane.lootAll == paneClass.lootAll
    and pane:lootAll() == "native-loot-all" and originalLootAllCalls == 1,
    "ordinary pane deposit and original lootAll behavior are restored after deactivation")

local currentRows = {}
local function makeItem(id, name, source, hidden)
    local value = { id = id, name = name, source = source, hidden = hidden == true, __item = true }
    function value:getID() return self.id end
    function value:getContainer() return self.source end
    function value:isHidden() return self.hidden end
    function value:getName() return self.name end
    function value:IsFood() return false end
    function value:getDisplayCategory() return "Medical" end
    function value:getCategory() return "Item" end
    function value:getUnequippedWeight() return 0.1 end
    function value:getDisplayName() return self.name end
    return value
end
local sourceA, sourceB = {}, {}
local itemA = makeItem(11, "Bandage", sourceA)
local itemB = makeItem(12, "Bandage", sourceB)
local hiddenItem = makeItem(13, "Hidden", sourceA, true)
currentRows = {
    { item = itemA, itemId = 11, source = sourceA, root = sourceA, kind = "corpse" },
    { item = itemB, itemId = 12, source = sourceB, root = sourceB, kind = "furniture" },
    { item = hiddenItem, itemId = 13, source = sourceA, root = sourceA, kind = "corpse" },
}
local activePlayer = {}
local rendererCalls, modeCalls = 0, 0
local uiEnvironment = setmetatable({
    ModelusNearbyLootModel = {
        collectRows = function()
            return { available = true, rows = currentRows }
        end,
    },
    ModelusNearbyLootTransfer = {},
    ISInventoryPane = { MAX_ITEMS_IN_STACK_TO_RENDER = 5 },
    ISMouseDrag = {},
    ItemType = {}, ItemTag = {},
    getSpecificPlayer = function() return activePlayer end,
    getPlayerHotbar = function() return {} end,
    getTimestampMs = function() return 1000 end,
    instanceof = function(value, class) return class == "InventoryItem" and value and value.__item == true end,
    getText = function(value) return value end,
    table = setmetatable({ wipe = function(value) for key in pairs(value) do value[key] = nil end end },
        { __index = table }),
    pairs = pairs, ipairs = ipairs, type = type, tostring = tostring, select = select,
    setmetatable = setmetatable, require = function() end, pcall = pcall, next = next,
}, { __index = _G })
local uiChunk = assert(loadfile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLootPane.lua"))
setfenv(uiChunk, uiEnvironment)
local uiPaneAdapter = uiChunk()
local function makeUiPane()
    return setmetatable({
        player = 0, selected = {}, items = {}, collapsed = {},
        itemSortFunc = function(left, right) return left.name < right.name end,
        parent = { onCharacter = false }, mode = "icons",
        inventory = { setDrawDirty = function() end },
        collapseAll = { setVisible = function() end },
        expandAll = { setVisible = function() end },
        updateScrollbars = function() end, isMouseOver = function() return false end,
        updateWorldObjectHighlight = function() end, updateTooltip = function() end,
        onMouseMove = function() end,
        renderdetails = function() rendererCalls = rendererCalls + 1 end,
        setMode = function(self, mode) modeCalls = modeCalls + 1; self.mode = mode; return mode end,
        canPutIn = function() return true end,
    }, { __index = paneClass })
end
local aggregatePane = makeUiPane()
local aggregatePage = { inventoryPane = aggregatePane }
local aggregateState = { player = activePlayer, active = true, dirty = true }
expect(uiPaneAdapter.install(aggregatePage, aggregateState), "aggregate adapter initializes cached multi-source rows")
aggregatePane:refreshContainer()
local firstGroup = aggregatePane.itemslist[1]
expect(#aggregatePane.itemslist == 1 and firstGroup.count == 3
    and firstGroup.items[1] == itemA and firstGroup.items[2] == itemA and firstGroup.items[3] == itemB
    and aggregatePane.itemindex.Hidden == nil,
    "same-name originals from separate roots use native sentinel/count grouping and hidden items stay filtered")

aggregatePane.collapsed.Bandage = false
aggregatePane.items = { firstGroup, itemA, itemB }
aggregatePane.selected = { [3] = itemB }
local itemC = makeItem(14, "Bandage", sourceA)
currentRows[#currentRows + 1] = {
    item = itemC, itemId = 14, source = sourceA, root = sourceA, kind = "corpse",
}
aggregateState.dirty = true
aggregatePane:refreshContainer()
expect(aggregatePane.itemslist[1].items[4] == itemC
    and aggregatePane.selected[3] == itemB and aggregatePane.selected[4] == nil,
    "expanded-group refresh retains the exact selected original without selecting a new same-name arrival")

local refreshedGroup = aggregatePane.itemslist[1]
aggregatePane.collapsed.Bandage = true
aggregatePane.items = { refreshedGroup }
aggregatePane.selected = { [1] = refreshedGroup }
local itemD = makeItem(15, "Bandage", sourceB)
currentRows[#currentRows + 1] = {
    item = itemD, itemId = 15, source = sourceB, root = sourceB, kind = "furniture",
}
aggregateState.dirty = true
aggregatePane:refreshContainer()
expect(next(aggregatePane.selected) == nil,
    "collapsed group selection is cleared rather than silently widening to a newly arrived item")

local cappedGroup = aggregatePane.itemslist[1]
uiEnvironment.ISInventoryPane.MAX_ITEMS_IN_STACK_TO_RENDER = 2
aggregatePane.collapsed.Bandage = false
aggregatePane.items = { cappedGroup, itemA, itemB, itemC, itemD }
aggregatePane.selected = { [2] = itemA }
aggregateState.dirty = true
uiEnvironment.ISMouseDrag.dragging = { itemA }
uiEnvironment.ISMouseDrag.draggingFocus = aggregatePane
local versionBeforeDeferred = aggregateState.populationVersion
aggregatePane:refreshContainer()
expect(aggregateState.populationVersion == versionBeforeDeferred and aggregateState.pendingRefresh,
    "active drag freezes structural population replacement and records the pending refresh")
uiEnvironment.ISMouseDrag.dragging = nil
uiEnvironment.ISMouseDrag.draggingFocus = nil
aggregatePane:renderdetails(false)
expect(aggregateState.populationVersion == versionBeforeDeferred + 1
    and rendererCalls == 1 and aggregatePane.selected[2] == nil,
    "deferred refresh rebuilds once, calls the original renderer, and clears partial selection beyond native render cap")
expect(uiPaneAdapter.deactivate(aggregatePage) and aggregatePane.mode == "icons",
    "leaving Nearby restores the pane's prior native mode")
return assertions
