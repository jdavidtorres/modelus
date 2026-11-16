local Lists = {}

function Lists.values(list)
    local values = {}
    if not list then return values end
    if type(list.size) == "function" and type(list.get) == "function" then
        for index = 0, list:size() - 1 do values[#values + 1] = list:get(index) end
    else
        for _, value in ipairs(list) do values[#values + 1] = value end
    end
    return values
end

function Lists.containsArray(values, expected)
    for _, value in ipairs(values) do
        if value == expected then return true end
    end
    return false
end

function Lists.contains(list, expected)
    if not list then return false end
    if type(list.size) == "function" and type(list.get) == "function" then
        for index = 0, list:size() - 1 do
            if list:get(index) == expected then return true end
        end
        return false
    end
    return Lists.containsArray(list, expected)
end

function Lists.appendUnique(values, value)
    if value == nil then return false end
    for _, existing in ipairs(values) do
        if existing == value then return false end
    end
    values[#values + 1] = value
    return true
end

return Lists
