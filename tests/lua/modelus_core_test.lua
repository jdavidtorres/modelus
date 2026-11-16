local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local forbidden = {"next", "xpcall", "debug", "io", "os", "package", "table.pack", "table.unpack"}
local function loadModule(path, sink)
    local env = {
        pairs = pairs, type = type, pcall = pcall, tostring = tostring,
        string = string, print = sink, math = math, ipairs = ipairs,
        select = select, unpack = unpack or table.unpack, table = {},
    }
    setmetatable(env, { __index = function(_, key)
        if key == "next" or key == "xpcall" or key == "debug"
                or key == "io" or key == "os" or key == "package" then return nil end
        return nil
    end })
    local chunk = assert(loadfile(path))
    setfenv(chunk, env)
    local module = chunk()
    expect(env.table.pack == nil and env.table.unpack == nil, "table.pack/unpack are absent")
    for _, name in ipairs(forbidden) do
        if name ~= "table.pack" and name ~= "table.unpack" then
            expect(env[name] == nil, name .. " is absent from core environment")
        end
    end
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

local Varargs = loadModule("mods/modelus/common/media/lua/shared/modelus-core/Varargs.lua")
local zero = Varargs.pack()
local oneNil = Varargs.pack(nil)
local tuple = Varargs.pack(nil, false, "x", nil)
expect(zero.n == 0 and select("#", Varargs.unpack(zero)) == 0, "zero-value tuple is preserved")
expect(oneNil.n == 1 and select("#", Varargs.unpack(oneNil)) == 1, "one nil result is preserved")
expect(tuple.n == 4 and select("#", Varargs.unpack(tuple)) == 4, "interior and trailing nils are preserved")
local a, b, c = Varargs.unpack(tuple, 2, 3)
expect(a == false and b == "x" and c == nil
    and select("#", Varargs.unpack(tuple, 2, 3)) == 2, "explicit vararg slice is preserved")
expect(select("#", Varargs.unpack(tuple, 4, 3)) == 0, "empty explicit slice returns no values")
expect(select("#", Varargs.unpack({1, 2})) == 2, "untagged arrays use their sequence length")
local object = {}
function object.probe(self, ...)
    expect(self == object, "nested call preserves receiver")
    return select("#", ...), ...
end
local function rawSafeCall(target, method, ...)
    local args = {...}
    return pcall(function()
        return target[method](target, Varargs.unpack(args))
    end)
end
local function taggedSafeCall(target, method, ...)
    local args = Varargs.pack(...)
    return pcall(function()
        return target[method](target, Varargs.unpack(args))
    end)
end
local callOk, callCount = rawSafeCall(object, "probe")
expect(callOk and callCount == 0, "nested zero-argument method call succeeds")
local oneOk, oneCount, oneValue = rawSafeCall(object, "probe", 7)
expect(oneOk and oneCount == 1 and oneValue == 7, "nested one-argument call preserves value")
for _ = 1, 10 do
    local repeatedZeroOk, repeatedZeroCount = rawSafeCall(object, "probe")
    local repeatedOneOk, repeatedOneCount, repeatedValue = rawSafeCall(object, "probe", 7)
    expect(repeatedZeroOk and repeatedZeroCount == 0
        and repeatedOneOk and repeatedOneCount == 1 and repeatedValue == 7,
        "alternating nested calls preserve arity and value")
end
local taggedNilOk, taggedNilCount = taggedSafeCall(object, "probe", nil)
expect(taggedNilOk and taggedNilCount == 1, "tagged single nil retains arity")
local taggedOk, taggedCount, taggedFirst, taggedSecond, taggedThird, taggedFourth =
    taggedSafeCall(object, "probe", nil, false, "x", nil)
expect(taggedOk and taggedCount == 4 and taggedFirst == nil and taggedSecond == false
    and taggedThird == "x" and taggedFourth == nil, "tagged tuple retains nil and false values")
local sliceOk, sliceCount, sliceFirst, sliceSecond = pcall(function()
    return object.probe(object, Varargs.unpack(tuple, 2, 3))
end)
expect(sliceOk and sliceCount == 2 and sliceFirst == false and sliceSecond == "x",
    "nested explicit slice retains selected values")
local emptySliceOk, emptySliceCount = pcall(function()
    return object.probe(object, Varargs.unpack(tuple, 4, 3))
end)
expect(emptySliceOk and emptySliceCount == 0, "nested empty slice returns zero values")
local nilBoundsCount = select("#", Varargs.unpack(tuple, nil, nil))
local partialNilCount, partialNilFirst, partialNilSecond =
    select("#", Varargs.unpack(tuple, nil, 2)), Varargs.unpack(tuple, nil, 2)
expect(nilBoundsCount == 4, "explicit nil bounds use the default full range")
expect(partialNilCount == 2 and partialNilFirst == nil and partialNilSecond == false,
    "nil first bound and explicit last bound preserve values")
local nestedProtectedOk, nestedProtectedCallOk, nestedProtectedCount =
    pcall(function() return rawSafeCall(object, "probe") end)
expect(nestedProtectedOk and nestedProtectedCallOk and nestedProtectedCount == 0,
    "additional protected call preserves inner status and result")
function object.fail() error("expected failure") end
local throwingOk = rawSafeCall(object, "fail")
expect(not throwingOk, "throwing nested method returns false from pcall")

local Numbers = loadModule("mods/modelus/common/media/lua/shared/modelus-core/Numbers.lua")
expect(Numbers.isFinite(0) and Numbers.isFinite(-2) and not Numbers.isFinite(0 / 0)
    and not Numbers.isFinite(math.huge) and not Numbers.isFinite(-math.huge), "finite number bounds")
expect(Numbers.isNonNegativeInteger(0) and Numbers.isNonNegativeInteger(4)
    and not Numbers.isNonNegativeInteger(-1) and not Numbers.isNonNegativeInteger(1.5)
    and not Numbers.isNonNegativeInteger("1"), "nonnegative integer does not coerce")

local debugOutput = {}
local debugEnv
local DebugDiagnostics
local function debugSink(...)
    expect(select("#", ...) == 1, "debug/raw sink receives exactly one argument")
    local line = ...
    expect(type(line) == "string", "debug/raw sink receives one string")
    debugOutput[#debugOutput + 1] = line
end
DebugDiagnostics, debugEnv = loadModule(
    "mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua",
    debugSink)
debugEnv.getDebug = function() return false end
local conversions = 0
local lazyMessage = setmetatable({}, {__tostring=function()
    conversions = conversions + 1
    return "lazy"
end})
expect(not DebugDiagnostics.debug("Core", lazyMessage) and conversions == 0
    and #debugOutput == 0, "disabled debug does not convert or print")
debugEnv.getDebug = function() return true end
expect(DebugDiagnostics.debug("Core", lazyMessage)
    and debugOutput[#debugOutput] == "[Modelus][Core] lazy" and conversions == 1,
    "debug output uses the exact prefix")
for _, component in ipairs({"A", "Core_2-x", "Z9"}) do
    expect(DebugDiagnostics.debug(component, "valid")
        and debugOutput[#debugOutput] == "[Modelus][" .. component .. "] valid",
        "valid debug component retains its exact prefix: " .. component)
end
local beforeBadComponent = #debugOutput
for _, component in ipairs({"", "Bad.Component", 2}) do
    expect(not DebugDiagnostics.debug(component, lazyMessage),
        "invalid debug component is rejected")
end
expect(not DebugDiagnostics.debug(nil, lazyMessage), "nil debug component is rejected")
expect(#debugOutput == beforeBadComponent and conversions == 1,
    "invalid debug components do not stringify or emit")
debugEnv.getDebug = nil
expect(not DebugDiagnostics.debug("Core", lazyMessage) and conversions == 1,
    "absent debug gate fails closed without conversion")
debugEnv.getDebug = function() error("debug gate failed") end
expect(not DebugDiagnostics.debug("Core", lazyMessage) and conversions == 1,
    "throwing debug gate fails closed without conversion")
debugEnv.getDebug = function() return false end
expect(not DebugDiagnostics.debug("Core", lazyMessage) and conversions == 1,
    "false debug gate remains silent without conversion")
expect(DebugDiagnostics.writeLine("abc", 2) and debugOutput[#debugOutput] == "ab",
    "raw sink honors explicit byte limits")
expect(DebugDiagnostics.writeLine("x") and #debugOutput[#debugOutput] == 1,
    "raw sink accepts its default limit")
expect(DebugDiagnostics.writeLine("x", 1) and debugOutput[#debugOutput] == "x",
    "raw sink accepts exact lower limit")
expect(DebugDiagnostics.writeLine(string.rep("x", 2050), 2048)
    and #debugOutput[#debugOutput] == 2048, "raw sink accepts exact upper limit")
expect(DebugDiagnostics.writeLine(string.rep("x", 1025)) and #debugOutput[#debugOutput] == 1024,
    "raw sink default limit is exactly 1024 bytes")
expect(DebugDiagnostics.writeLine("first\nsecond\rthird")
    and debugOutput[#debugOutput] == "first second third",
    "raw sink sanitizes CR and LF directly")
expect(DebugDiagnostics.writeLine(unprintable)
    and debugOutput[#debugOutput] == "<unprintable>",
    "raw sink protects failed string conversion directly")
expect(DebugDiagnostics.writeLine(nil)
    and debugOutput[#debugOutput] == "nil",
    "raw sink converts nil to the literal nil")
local beforeBadLimit = #debugOutput
local invalidLimitConversions = 0
local invalidLimitMessage = setmetatable({}, {__tostring=function()
    invalidLimitConversions = invalidLimitConversions + 1
    return "bad"
end})
for _, limit in ipairs({0, -1, 1.5, "2", 0 / 0, math.huge, -math.huge, 2049}) do
    expect(not DebugDiagnostics.writeLine(invalidLimitMessage, limit),
        "invalid raw limit is rejected")
end
expect(#debugOutput == beforeBadLimit and invalidLimitConversions == 0,
    "invalid raw limits do not stringify or emit")
debugEnv.print = nil
expect(not DebugDiagnostics.writeLine("missing"), "raw sink returns false when print is missing")
local rawSinkAttempts = 0
debugEnv.print = function(...) rawSinkAttempts = rawSinkAttempts + 1; error("raw sink failed") end
expect(not DebugDiagnostics.writeLine("throwing") and rawSinkAttempts == 1,
    "raw sink contains one throwing print attempt")
debugEnv.print = debugSink
expect(DebugDiagnostics.writeLine("replaced") and debugOutput[#debugOutput] == "replaced",
    "raw sink resolves a replacement print function after module import")

local Lists = loadModule("mods/modelus/common/media/lua/shared/modelus-core/Lists.lua")
local native = { values = {"a", nil, "c"} }
function native:size() return 3 end
function native:get(index) return self.values[index + 1] end
local copied = Lists.values(native)
expect(copied[1] == "a" and copied[2] == "c", "native list values retain index order and nil append behavior")
local freshA, freshB = Lists.values(nil), Lists.values(nil)
expect(freshA ~= freshB and #freshA == 0 and Lists.contains({1, 2}, 2),
    "list copies are fresh and array contains uses ipairs")
local array = {false}
expect(Lists.appendUnique(array, false) == false and Lists.appendUnique(array, nil) == false
    and Lists.appendUnique(array, array) and array[2] == array,
    "unique append distinguishes false, nil, and identity")
local sparseArray = {[1] = "first", [3] = "third"}
local sparseCopy = Lists.values(sparseArray)
expect(#sparseCopy == 1 and sparseCopy[1] == "first",
    "array copies retain ipairs semantics for sparse tables")
local containsCalls = 0
local nativeContains = {size=function() return 1 end, get=function() return "needle" end}
function nativeContains:contains() containsCalls = containsCalls + 1; error("native contains must not run") end
expect(Lists.contains(nativeContains, "needle") and containsCalls == 0,
    "contains scans native size/get and never calls native contains")
local listError = {}
local sizeFailure = {size=function() error(listError) end, get=function() end}
local sizeOk, sizeError = pcall(Lists.values, sizeFailure)
expect(not sizeOk and sizeError == listError, "native size failures propagate unchanged")
local containsSizeOk, containsSizeError = pcall(Lists.contains, sizeFailure, "x")
expect(not containsSizeOk and containsSizeError == listError,
    "native contains size failure propagates unchanged")
local getFailure = {size=function() return 1 end, get=function() error(listError) end}
local getOk, getError = pcall(Lists.values, getFailure)
expect(not getOk and getError == listError, "native get failures propagate unchanged")
local containsGetOk, containsGetError = pcall(Lists.contains, getFailure, "x")
expect(not containsGetOk and containsGetError == listError,
    "native contains get failure propagates unchanged")
expect(not Numbers.isFinite(nil) and not Numbers.isFinite("1") and not Numbers.isFinite(true)
    and not Numbers.isFinite({}) and Numbers.isFinite(1e300),
    "finite predicate rejects non-numbers and accepts large finite values")
expect(not Numbers.isNonNegativeInteger(nil) and not Numbers.isNonNegativeInteger(true)
    and not Numbers.isNonNegativeInteger({}) and not Numbers.isNonNegativeInteger(0 / 0)
    and not Numbers.isNonNegativeInteger(math.huge) and not Numbers.isNonNegativeInteger(-math.huge),
    "nonnegative integer rejects nil, booleans, tables, NaN, and both infinities")

return assertions
