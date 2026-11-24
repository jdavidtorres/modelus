local Numbers = require "modelus-core/Numbers"
local Diagnostics = require "modelus-core/Diagnostics"

local warnings = {}
local function report(level, stage)
    if warnings[stage] then return end
    warnings[stage] = true
    Diagnostics.log("CoffeeWeight", level, stage)
end

local function close(value, target)
    return Numbers.isFinite(value) and math.abs(value - target) <= 0.00001
end

local function onInitWorld()
    if isClient() or isServer() then return end
    local script, original
    local stage = "lookup"
    local ok = pcall(function()
        script = getScriptManager():getItem("Base.Coffee2")
        if not script or script:getFullName() ~= "Base.Coffee2" then error("lookup") end
        stage = "baseline"
        original = script:getActualWeight()
        if close(original, 0.01) then return end
        if not close(original, 1.0) then error("baseline") end
        stage = "apply"
        script:setActualWeight(0.01)
        if not close(script:getActualWeight(), 0.01) then error("readback") end
    end)
    if ok then return end
    report("WARN", stage)
    if stage ~= "apply" then return end
    local readOk, current = pcall(function() return script:getActualWeight() end)
    local rollbackOk = pcall(function()
        if not readOk or not close(current, original) then
            script:setActualWeight(original)
            if not close(script:getActualWeight(), original) then error("rollback") end
        end
    end)
    if not rollbackOk then report("ERROR", "rollback") end
end

Events.OnInitWorld.Add(onInitWorld)
