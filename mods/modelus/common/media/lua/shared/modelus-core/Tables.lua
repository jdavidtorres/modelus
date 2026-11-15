local Tables = {}

function Tables.hasEntries(values)
    for _ in pairs(values) do return true end
    return false
end

return Tables
