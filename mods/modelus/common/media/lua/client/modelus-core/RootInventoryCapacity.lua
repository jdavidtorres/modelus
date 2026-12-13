local Inventory = require "modelus-core/Inventory"
local Numbers = require "modelus-core/Numbers"
local Diagnostics = require "modelus-core/Diagnostics"

local RootInventoryCapacity = {}
local installed = false
local warnings = {}

local function warn(stage)
    if warnings[stage] then return end
    warnings[stage] = true
    Diagnostics.log("PlayerRealCapacity", "WARN", stage)
end

function RootInventoryCapacity.install(capacity)
    if installed then return end
    if not Numbers.isNonNegativeInteger(capacity) or capacity < 1 or capacity > 100 then
        warn("invalid policy")
        return
    end
    installed = true

    local function apply(player)
        if not Inventory.isLocalSinglePlayer(player) then return end
        local alive, living = pcall(function() return player:isDead() == false end)
        if not alive or not living then return end
        local root = Inventory.root(player)
        if not root then return end
        local stage = "capacity read"
        local ok = pcall(function()
            local current = root:getCapacity()
            if not Numbers.isNonNegativeInteger(current) or current > 100 then error("invalid") end
            if current == capacity then return end
            stage = "capacity write"
            root:setCapacity(capacity)
            stage = "capacity readback"
            if root:getCapacity() ~= capacity then error("mismatch") end
        end)
        if not ok then warn(stage) end
    end

    local function onCreatePlayer(index, player)
        if index == 0 then apply(player) end
    end

    local function onGameStart()
        local ok, player = pcall(function() return getSpecificPlayer(0) end)
        if ok then apply(player) end
    end

    local okCreate = pcall(function() Events.OnCreatePlayer.Add(onCreatePlayer) end)
    if not okCreate then warn("OnCreatePlayer registration") end
    local okStart = pcall(function() Events.OnGameStart.Add(onGameStart) end)
    if not okStart then warn("OnGameStart registration") end
end

return RootInventoryCapacity
