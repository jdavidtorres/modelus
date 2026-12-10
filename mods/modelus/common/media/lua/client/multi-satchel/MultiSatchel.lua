local SatchelWear = require "modelus-core/SatchelWear"

local SPECIAL_TYPES = {
    ["Base.Bag_Satchel_Medical"] = true,
    ["Base.Bag_Satchel_Military"] = true,
    ["Base.Bag_Satchel_Fishing"] = true,
}
local MAX_WORN = 2
local MultiSatchel = {}

function MultiSatchel.install()
    return SatchelWear.install({specialTypes = SPECIAL_TYPES, maxWorn = MAX_WORN})
end

MultiSatchel.install()
return MultiSatchel
