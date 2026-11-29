local Numbers = require "modelus-core/Numbers"
local Diagnostics = require "modelus-core/Diagnostics"

local Tuning = {}

function Tuning.install(definitions, warningComponent)
    local warnings, combatWritten = {}, false
    local keys = {"RunSpeedModifier", "CombatSpeedModifier", "MaxItemSize"}
    local function warn(fullType, key, stage)
        local id = fullType .. " " .. key .. " " .. stage
        if warnings[id] then return end
        warnings[id] = true
        Diagnostics.log(warningComponent, "WARN", id)
    end

    local function onInitWorld()
        warnings, combatWritten = {}, false
        if isClient() or isServer() then return end
        for fullType, values in pairs(definitions) do
            local ok, script = pcall(function()
                local item = getScriptManager():getItem(fullType)
                if not item or item:getFullName() ~= fullType then error("lookup") end
                return item
            end)
            if not ok then
                warn(fullType, "*", "lookup")
            else
                for _, key in ipairs(keys) do
                    local value = values[key]
                    if value ~= nil then
                        if not Numbers.isFinite(value) or value <= 0 then
                            warn(fullType, key, "value")
                        else
                            local written = pcall(function() script:DoParam(key, tostring(value)) end)
                            if not written then
                                warn(fullType, key, "write")
                            else
                                if key == "CombatSpeedModifier" then combatWritten = true end
                                if key == "MaxItemSize" then
                                    local verified = pcall(function()
                                        local actual = script:getMaxItemSize()
                                        if not Numbers.isFinite(actual) or math.abs(actual - value) > 0.00001 then
                                            error("readback")
                                        end
                                    end)
                                    if not verified then warn(fullType, key, "readback") end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    local function onGameStart()
        if isClient() or isServer() or not combatWritten then return end
        combatWritten = false
        local ok = pcall(function()
            local player = getSpecificPlayer(0)
            if player and not player:isDead() then player:updateSpeedModifiers() end
        end)
        if not ok then warn("*", "CombatSpeedModifier", "refresh") end
    end
    Events.OnInitWorld.Add(onInitWorld)
    Events.OnGameStart.Add(onGameStart)
end

return Tuning
