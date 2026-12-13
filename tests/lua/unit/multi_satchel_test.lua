local UnitEnvironment = ...
local calls = {}
local wear = { install = function(options)
    calls[#calls + 1] = options
    return "installed"
end }
local module = UnitEnvironment.loadFile(
    "mods/modelus/common/media/lua/client/multi-satchel/MultiSatchel.lua",
    UnitEnvironment.new(nil, { ["modelus-core/SatchelWear"] = wear }))
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
expect(#calls == 1, "loading installs once")
expect(calls[1].maxWorn == 2, "maximum worn is two")
local expected = {
    ["Base.Bag_Satchel_Medical"] = true,
    ["Base.Bag_Satchel_Military"] = true,
    ["Base.Bag_Satchel_Fishing"] = true,
}
local count = 0
for name, enabled in pairs(calls[1].specialTypes) do
    count = count + 1
    expect(enabled == true and expected[name], "unexpected special type")
end
expect(count == 3, "exactly three special types")
expect(module.install() == "installed" and #calls == 2, "install delegates and returns its result")
return assertions
