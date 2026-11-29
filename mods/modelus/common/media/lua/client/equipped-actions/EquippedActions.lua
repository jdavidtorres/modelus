pcall(require, "Hotbar/ISHotbar")
pcall(require, "TimedActions/ISInventoryTransferAction")
pcall(require, "ISUI/ISWorldObjectContextMenu")
pcall(require, "TimedActions/ISWashClothing")

local HotbarActions = require "modelus-core/EquippedHotbarActions"
local WorldActions = require "modelus-core/EquippedWorldItemActions"
local EquippedActions = {}

function EquippedActions.install()
    HotbarActions.install()
    if not WorldActions.eventInstalled and Events and Events.OnFillWorldObjectContextMenu
            and type(Events.OnFillWorldObjectContextMenu.Add) == "function" then
        Events.OnFillWorldObjectContextMenu.Add(WorldActions.onFill)
        WorldActions.eventInstalled = true
    end
end

EquippedActions.install()
return EquippedActions
