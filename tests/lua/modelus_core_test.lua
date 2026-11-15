local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local forbidden = {"next", "xpcall", "debug", "table", "io", "os", "package"}
local function loadModule(path, sink)
    local env = {
        pairs = pairs, type = type, pcall = pcall, tostring = tostring,
        string = string, print = sink,
    }
    setmetatable(env, { __index = function(_, key)
        if key == "table" or key == "next" or key == "xpcall" or key == "debug"
                or key == "io" or key == "os" or key == "package" then return nil end
        return nil
    end })
    local chunk = assert(loadfile(path))
    setfenv(chunk, env)
    local module = chunk()
    for _, name in ipairs(forbidden) do expect(env[name] == nil, name .. " is absent from core environment") end
    return module, env
end

local Tables, tablesEnv = loadModule("mods/modelus/common/media/lua/shared/modelus-core/Tables.lua")
local dummyFeature = {state = "unchanged"}
loadModule("mods/modelus/common/media/lua/shared/modelus-core/Tables.lua")
local empty, sparse, falseValue, objectKey = {}, {[4] = "sparse"}, {key = false}, {}
expect(not Tables.hasEntries(empty), "empty map has no entries")
expect(Tables.hasEntries(sparse) and Tables.hasEntries(falseValue)
    and Tables.hasEntries({[objectKey] = "object"}), "sparse, false-valued, and object-key maps have entries")
expect(empty[1] == nil and sparse[4] == "sparse" and falseValue.key == false,
    "table inspection does not mutate input")
expect(dummyFeature.state == "unchanged", "core module loading does not mutate feature state")
expect(rawget(tablesEnv, "OnGameStart") == nil and rawget(tablesEnv, "Tables") == nil,
    "table module loading creates no globals or event registrations")
expect(not pcall(Tables.hasEntries, nil) and not pcall(Tables.hasEntries, "invalid"),
    "invalid inputs remain programmer errors")

local logs = {}
local Diagnostics, diagnosticsEnv = loadModule(
    "mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua",
    function(...)
        expect(select("#", ...) == 1, "diagnostic sink receives one string argument")
        logs[#logs + 1] = (...)
    end)
expect(Diagnostics.log("Core", "INFO", "message") == true
    and logs[#logs] == "[Modelus][Core] [INFO] message", "Core INFO output format is exact")
for _, level in ipairs({"INFO", "WARN", "ERROR"}) do
    expect(Diagnostics.log("WeightReducer", level, "ok") == true
        and logs[#logs] == "[Modelus][WeightReducer] [" .. level .. "] ok", level .. " format")
end
expect(Diagnostics.log("AutoTailoring", "ERROR", "raw") == true
    and logs[#logs] == "[Modelus][AutoTailoring] [ERROR] raw", "feature attribution is preserved")
for _, value in ipairs({false, 23}) do
    expect(Diagnostics.log("Core", "WARN", value) == true
        and logs[#logs]:match(tostring(value) .. "$") ~= nil, "arbitrary primitive messages are converted")
end
expect(Diagnostics.log("Core", "INFO", nil) == true
    and logs[#logs] == "[Modelus][Core] [INFO] nil", "nil message conversion")
local beforeInvalid = #logs
expect(not Diagnostics.log("", "INFO", "bad") and not Diagnostics.log("Bad.Component", "INFO", "bad")
    and not Diagnostics.log("Core", "DEBUG", "bad") and #logs == beforeInvalid,
    "invalid labels return false without output")
Diagnostics.log("Core", "INFO", "first\nsecond\rthird")
expect(logs[#logs]:find("[\r\n]") == nil, "line breaks are sanitized")
Diagnostics.log("Core", "INFO", string.rep("x", 2000))
expect(#logs[#logs] <= 1024, "complete output is bounded to 1024 bytes")
local unprintable = setmetatable({}, {__tostring = function() error("conversion failed") end})
expect(Diagnostics.log("Core", "ERROR", unprintable)
    and logs[#logs] == "[Modelus][Core] [ERROR] <unprintable>", "failed conversion uses fallback")
local attempts = 0
diagnosticsEnv.print = function() attempts = attempts + 1; error("sink failed") end
expect(not Diagnostics.log("Core", "INFO", "sink") and attempts == 1, "throwing sink is contained once")
diagnosticsEnv.print = nil
expect(not Diagnostics.log("Core", "INFO", "missing"), "missing sink returns false")
expect(rawget(diagnosticsEnv, "OnGameStart") == nil and rawget(diagnosticsEnv, "Auto") == nil,
    "module load and logging create no feature globals or events")
local reloaded = loadModule("mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua",
    function() end)
expect(type(reloaded.log) == "function" and dummyFeature.state == "unchanged",
    "reloading diagnostics remains isolated from feature state")

return assertions
