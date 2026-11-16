local Varargs = {}

function Varargs.pack(...)
    return { n = select("#", ...), ... }
end

function Varargs.unpack(values, ...)
    local first, last = ...
    first = first or 1
    if last == nil then
        if values.n ~= nil then last = values.n else last = #values end
    end
    return unpack(values, first, last)
end

return Varargs
