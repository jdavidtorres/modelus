local Diagnostics = {}

local function printableMessage(message)
    local ok, value = pcall(tostring, message)
    if not ok then return "<unprintable>" end
    return value
end

function Diagnostics.log(component, level, message)
    if type(component) ~= "string" or component == ""
            or not component:match("^[%w_-]+$")
            or (level ~= "INFO" and level ~= "WARN" and level ~= "ERROR") then
        return false
    end
    local line = "[Modelus][" .. component .. "] [" .. level .. "] " .. printableMessage(message)
    line = line:gsub("[\r\n]", " ")
    if #line > 1024 then line = line:sub(1, 1024) end
    local sink = print
    if type(sink) ~= "function" then return false end
    local ok = pcall(sink, line)
    return ok
end

return Diagnostics
