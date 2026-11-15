local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function harness()
    local env = {
        ISCampingMenu = {}, campingLightFireCategory = {}, campingFuelCategory = {},
        campingLightFireType = {}, campingFuelType = {}, require = function(path)
            if path ~= "Camping/ISCampingMenu" then error("unexpected module: " .. tostring(path)) end
        end,
    }
    setmetatable(env, {__index = _G})
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/weight-reducer/WeightReducerFuel.lua"))
    setfenv(chunk, env); chunk()
    return env, env.WeightReducerFuel
end

local env, support = harness()
local calls = 0
local original = function(...)
    calls = calls + 1
    local n = select("#", ...)
    local args = {...}
    if args[1] == "multiple" then return "delegated", nil, "tail" end
    return "sentinel", n, args[n]
end
env.ISCampingMenu.getFuelDurationForItemInHours = original
local reducer = {_tracked = {}}
expect(support.install(reducer) == true, "helper installs with all dependencies")
local installed = env.ISCampingMenu.getFuelDurationForItemInHours
local first, second, third = installed("multiple", nil, "tail")
expect(first == "delegated" and second == nil and third == "tail" and calls == 1,
    "untracked delegation preserves all return values and arguments")
local nilResult, nilCount, nilLast = installed(nil, "sentinel")
expect(nilResult == "sentinel" and nilCount == 2 and nilLast == "sentinel" and calls == 2,
    "nil item delegates to the original function")

local function tracked(fullType, actual, options)
    options = options or {}
    local item = {fullType = fullType, category = options.category or "", itemType = options.itemType or "",
        actual = actual * 0.01, display = actual * 0.01, fireRatio = options.fireRatio or 0,
        clothing = options.clothing, container = options.container, literature = options.literature, map = options.map,
        custom = true, customWrites = 0}
    function item:getFullType() return self.fullType end
    function item:getCategory() return self.category end
    function item:getType() return self.itemType end
    function item:getActualWeight() return self.actual end
    function item:getWeight() return self.display end
    function item:getFireFuelRatio() return self.fireRatio end
    function item:IsClothing() return self.clothing == true end
    function item:IsInventoryContainer() return self.container == true end
    function item:IsLiterature() return self.literature == true end
    function item:IsMap() return self.map == true end
    function item:setCustomWeight() self.customWrites = self.customWrites + 1 end
    reducer._tracked[item] = {actual = actual, weight = actual}
    return item
end

local sheet = tracked("Base.Sheet", 1, {fireRatio = 0.25})
env.campingLightFireCategory.Bed = 0.25
env.campingFuelCategory.Bed = 0.4
env.campingLightFireType.Sheet = 0.3
env.campingFuelType.Sheet = 0.2
sheet.category, sheet.itemType = "Bed", "Sheet"
expect(math.abs(installed(sheet) - 0.25) < 0.000001, "Sheet uses original weight and native category-light precedence/cap")
local sheetRope = tracked("Base.SheetRope", 0.8, {fireRatio = 0.25})
expect(math.abs(installed(sheetRope) - 0.2) < 0.000001, "SheetRope uses original snapshot at the class fallback ratio")
local chopsticks = tracked("Base.Chopsticks", 0.2, {itemType = "Chopsticks"})
env.campingFuelType.Chopsticks = 5 / 60
expect(math.abs(installed(chopsticks) - 5 / 60) < 0.000001, "Chopsticks retains the native fuel-type cap")
local plate = tracked("Base.Plate", 0.3)
expect(math.abs(installed(plate) - 0.2) < 0.000001, "uncapped tracked item uses the native default two-thirds ratio")
local positiveRatio = tracked("Base.Sheet", 1, {fireRatio = 0.5})
expect(math.abs(installed(positiveRatio) - 0.5) < 0.000001, "positive native fire ratio takes precedence over class fallback")

for _, property in ipairs({"clothing", "container", "literature", "map"}) do
    local item = tracked("Base." .. property, 0.4, {[property] = true})
    expect(math.abs(installed(item) - 0.1) < 0.000001, "native class fallback applies to " .. property)
end

local flags = {sheet.actual, sheet.display, reducer._tracked[sheet].actual, reducer._tracked[sheet].weight}
installed(sheet)
expect(sheet.actual == flags[1] and sheet.display == flags[2]
    and reducer._tracked[sheet].actual == flags[3] and reducer._tracked[sheet].weight == flags[4]
    and sheet.custom and sheet.customWrites == 0,
    "fuel queries do not change instance fields, customWeight, or tracked snapshots")
local pending = tracked("Base.Sheet", 2, {fireRatio = 0.25})
pending.actual, pending.display = 0.02, 0.02
reducer._tracked[pending].verified = false
expect(math.abs(installed(pending) - 0.5) < 0.000001,
    "retained unverified rollback snapshot still supplies original actual weight")
reducer._tracked[sheet] = nil
expect(installed(sheet) == "sentinel" and calls == 3, "restored item delegates to original again")
expect(support.install(reducer) == true and env.ISCampingMenu.getFuelDurationForItemInHours == installed,
    "repeated installation does not stack or replace wrapper")

local function failedCase(name, configure)
    local failureEnv, failureSupport = harness()
    local originalFunction = function() return 12 end
    failureEnv.ISCampingMenu.getFuelDurationForItemInHours = originalFunction
    configure(failureEnv)
    local menuBeforeAttempt = failureEnv.ISCampingMenu
    local nativeBeforeAttempt = menuBeforeAttempt and menuBeforeAttempt.getFuelDurationForItemInHours
    expect(failureSupport.install({_tracked = {}}) == false, "installation fails closed: " .. name)
    expect(failureEnv.ISCampingMenu == menuBeforeAttempt
        and (failureEnv.ISCampingMenu and failureEnv.ISCampingMenu.getFuelDurationForItemInHours) == nativeBeforeAttempt,
        "failure does not wrap native function: " .. name)
end
failedCase("throwing require", function(target)
    target.require = function() error("Camping missing") end
end)
failedCase("absent require", function(target)
    target.require = nil
    setmetatable(target, {__index = function(_, key)
        if key == "require" then return nil end
        return _G[key]
    end})
end)
failedCase("missing Camping menu", function(target) target.ISCampingMenu = nil end)
failedCase("missing native function", function(target)
    target.ISCampingMenu.getFuelDurationForItemInHours = nil
end)
for _, tableName in ipairs({"campingLightFireCategory", "campingFuelCategory", "campingLightFireType", "campingFuelType"}) do
    failedCase("missing " .. tableName, function(target) target[tableName] = nil end)
end

local retryEnv, retrySupport = harness()
local retryOriginal = function(item) return item and item.value or 0 end
retryEnv.ISCampingMenu.getFuelDurationForItemInHours = retryOriginal
retryEnv.require = function() error("not loaded") end
expect(retrySupport.install({_tracked = {}}) == false
    and retryEnv.ISCampingMenu.getFuelDurationForItemInHours == retryOriginal,
    "failed dependency attempt leaves installation retryable")
retryEnv.require = function() end
expect(retrySupport.install({_tracked = {}}) == true
    and retryEnv.ISCampingMenu.getFuelDurationForItemInHours ~= retryOriginal,
    "available dependency allows a later successful installation")

return assertions
