local Numbers = {}

function Numbers.isFinite(value)
    return type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

function Numbers.isNonNegativeInteger(value)
    return type(value) == "number" and value >= 0 and value % 1 == 0
end

return Numbers
