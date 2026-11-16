local Diagnostics = {}

local function validComponent(component)
    return type(component) == "string" and component ~= ""
        and component:match("^[%w_-]+$") ~= nil
end

local function printableMessage(message)
    local ok, value = pcall(tostring, message)
    if not ok then return "<unprintable>" end
    return value
end

function Diagnostics.writeLine(message, maxBytes)
    if maxBytes == nil then maxBytes = 1024 end
    if type(maxBytes) ~= "number" or maxBytes ~= maxBytes or maxBytes == math.huge
            or maxBytes == -math.huge or maxBytes % 1 ~= 0 or maxBytes < 1 or maxBytes > 2048 then
        return false
    end
    local line = printableMessage(message)
    line = line:gsub("[\r\n]", " ")
    if #line > maxBytes then line = line:sub(1, maxBytes) end
    local sink = print
    if type(sink) ~= "function" then return false end
    local ok = pcall(sink, line)
    return ok
end

function Diagnostics.log(component, level, message)
    if not validComponent(component)
            or (level ~= "INFO" and level ~= "WARN" and level ~= "ERROR") then
        return false
    end
    local line = "[Modelus][" .. component .. "] [" .. level .. "] " .. printableMessage(message)
    return Diagnostics.writeLine(line, 1024)
end

function Diagnostics.debug(component, message)
    if not validComponent(component) then return false end
    local ok, enabled = pcall(function() return getDebug() end)
    if not ok or not enabled then return false end
    return Diagnostics.writeLine("[Modelus][" .. component .. "] " .. printableMessage(message))
end

return Diagnostics
