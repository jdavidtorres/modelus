local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local player = {}
function player:getPlayerNum() return 0 end
function player:isDead() return false end
function player:getVehicle() return nil end
local worldHandlers, inventoryHandlers = {}, {}
local pane, visible, expanded, cleared, collapseCount = {}, false, true, 0, 4
local page = {
    inventoryPane = pane, player = 0, onCharacter = false, isCollapsed = true,
    setVisible = function(_, value) visible = value end,
    clearMaxDrawHeight = function() cleared = cleared + 1 end,
}
local uiIntegration = {
    install = function() return true end,
    activate = function(candidate, actor)
        if candidate ~= page or actor ~= player then return nil end
        return pane
    end,
}
local env = setmetatable({
    ModelusNearbyLootModel = {}, ModelusNearbyLootTransfer = {}, ModelusNearbyLootPane = {},
    ModelusNearbyLootInventoryPage = uiIntegration,
    Events = {
        OnFillWorldObjectContextMenu = { Add = function(fn) worldHandlers[#worldHandlers + 1] = fn end },
        OnFillInventoryObjectContextMenu = { Add = function(fn) inventoryHandlers[#inventoryHandlers + 1] = fn end },
    },
    getSpecificPlayer = function(index) if index == 0 then return player end end,
    getPlayerLoot = function() return page end,
    getText = function(key) return key end,
    ISWorldObjectContextMenu = {},
    require = function() end, type = type, pcall = pcall, tostring = tostring,
}, { __index = _G })
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/nearby-loot/NearbyLoot.lua"))
setfenv(chunk, env)
local nearby = chunk()
expect(nearby.installed and #worldHandlers == 1 and #inventoryHandlers == 1,
    "native page integration and both shortcuts install once")
expect(nearby.open(player) == pane and visible and not page.isCollapsed and cleared == 1,
    "open reuses and expands the primary native loot page")
local option
worldHandlers[1](0, { addOption = function(_, _, _, callback) option = callback end }, {}, false)
expect(type(option) == "function", "world shortcut remains attached")
option()
expect(visible, "world shortcut activates the same inventory page")
inventoryHandlers[1](0, { addOption = function(_, _, _, callback) option = callback end }, {})
expect(type(option) == "function", "inventory shortcut remains attached")
env.getSpecificPlayer = function() return nil end
expect(nearby.open(player) == nil, "opening fails closed when primary player is unavailable")
return assertions
