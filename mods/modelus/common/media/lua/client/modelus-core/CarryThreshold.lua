local Numbers = require "modelus-core/Numbers"
local Diagnostics = require "modelus-core/Diagnostics"

local CarryThreshold = {}
local installed = false
local warnings = {}

local function warn(stage)
    if warnings[stage] then return end
    warnings[stage] = true
    Diagnostics.log("StrengthCarryBonus", "WARN", stage)
end

function CarryThreshold.install(bonusPerLevel)
    if installed then return end
    if not Numbers.isNonNegativeInteger(bonusPerLevel) then
        warn("invalid policy")
        return
    end
    local ok, event = pcall(function() return Events.OnTick end)
    if not ok or not event or not event.Add then
        warn("event unavailable")
        return
    end

    local function onTick()
        local stage = "eligibility"
        local success = pcall(function()
            if isClient() or isServer() then return end
            local player = getSpecificPlayer(0)
            if not player or player:isDead() then return end
            stage = "strength"
            local strength = player:getPerkLevel(Perks.Strength)
            if not Numbers.isNonNegativeInteger(strength) or strength > 10 then error("invalid") end
            stage = "native methods"
            local body = player:getBodyDamage()
            if not body or type(body.UpdateStrength) ~= "function"
                    or type(player.getMaxWeight) ~= "function" or type(player.setMaxWeight) ~= "function" then
                error("unavailable")
            end
            stage = "native refresh"
            body:UpdateStrength()
            stage = "native threshold"
            local native = player:getMaxWeight()
            if not Numbers.isNonNegativeInteger(native) then error("invalid") end
            if strength > 0 then
                local boosted = native + bonusPerLevel * strength
                if not Numbers.isNonNegativeInteger(boosted) or boosted > 2147483647 then error("invalid") end
                stage = "threshold write"
                player:setMaxWeight(boosted)
            end
        end)
        if not success then warn(stage) end
    end

    ok = pcall(function() event.Add(onTick) end)
    if not ok then
        warn("event registration")
        return
    end
    installed = true
end

return CarryThreshold
