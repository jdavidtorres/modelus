local nativeSetfenv = setfenv
local nativeLoadfile = loadfile

local primitives = {
    assert = assert, error = error, ipairs = ipairs, next = next, pairs = pairs,
    pcall = pcall, rawequal = rawequal, rawget = rawget, rawset = rawset,
    select = select, setmetatable = setmetatable, getmetatable = getmetatable,
    tonumber = tonumber, tostring = tostring, type = type, xpcall = xpcall,
    unpack = unpack or table.unpack,
}

local function copy(source)
    local result = {}
    for key, value in pairs(source) do result[key] = value end
    return result
end

local UnitEnvironment = {}

function UnitEnvironment.new(globals, dependencies)
    local environment = copy(primitives)
    environment.math = copy(math)
    environment.string = copy(string)
    environment.table = copy(table)
    if coroutine then environment.coroutine = copy(coroutine) end
    for key, value in pairs(globals or {}) do
        environment[key] = type(value) == "table" and
            (value == math or value == string or value == table or value == coroutine) and
            copy(value) or value
    end
    environment._G = environment
    environment.require = function(name)
        local dependency = (dependencies or {})[name]
        if dependency == nil then error("undeclared dependency: " .. tostring(name), 2) end
        return dependency
    end
    return environment
end

function UnitEnvironment.loadFile(path, environment, ...)
    local chunk, err
    if nativeSetfenv then
        chunk, err = nativeLoadfile(path)
        if chunk then nativeSetfenv(chunk, environment) end
    else
        chunk, err = nativeLoadfile(path, "t", environment)
    end
    if not chunk then error(err, 2) end
    return chunk(...)
end

return UnitEnvironment
