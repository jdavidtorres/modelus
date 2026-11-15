WeightReducerFuel = WeightReducerFuel or {}
local unpackValues = unpack or table.unpack

local function pack(...)
    return { n = select("#", ...), ... }
end

function WeightReducerFuel.install(reducer)
    if WeightReducerFuel._installed then return true end
    if type(reducer) ~= "table" then return false end

    local required = pcall(require, "Camping/ISCampingMenu")
    if not required then return false end

    local menu = ISCampingMenu
    if type(menu) ~= "table" or type(menu.getFuelDurationForItemInHours) ~= "function"
        or type(campingLightFireCategory) ~= "table"
        or type(campingFuelCategory) ~= "table"
        or type(campingLightFireType) ~= "table"
        or type(campingFuelType) ~= "table" then
        return false
    end

    local original = menu.getFuelDurationForItemInHours
    local function wrapper(...)
        local args = pack(...)
        local item = args[1]
        local snapshot = item and reducer._tracked and reducer._tracked[item]
        if not snapshot or type(snapshot.actual) ~= "number" then
            local results = pack(original(unpackValues(args, 1, args.n)))
            return unpackValues(results, 1, results.n)
        end

        if not item then return 0 end
        local value = campingLightFireCategory[item:getCategory()] or campingFuelCategory[item:getCategory()]
            or campingLightFireType[item:getType()] or campingFuelType[item:getType()]

        local burnRatio = 2 / 3
        if item:getFireFuelRatio() > 0 then
            burnRatio = item:getFireFuelRatio()
        elseif item:IsClothing() or item:IsInventoryContainer() or item:IsLiterature() or item:IsMap() then
            burnRatio = 0.25
        end

        local duration = snapshot.actual * burnRatio
        if value then return math.min(value, duration) end
        return duration
    end

    menu.getFuelDurationForItemInHours = wrapper
    WeightReducerFuel._installed = true
    WeightReducerFuel._original = original
    WeightReducerFuel._wrapper = wrapper
    return true
end
