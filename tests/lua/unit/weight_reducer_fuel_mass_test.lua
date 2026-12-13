local UnitEnvironment = ...
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local catalog = {ITEMS={"Base.PetrolCan", "Base.JerryCan"}, MULTIPLIER=0.01,
    _lookup={["Base.PetrolCan"]=true, ["Base.JerryCan"]=true},
    FUEL_DEPENDENT_TYPES={["Base.PetrolCan"]=true, ["Base.JerryCan"]=true}}
local env = UnitEnvironment.new({
    WeightReducerCatalog_Generated=catalog, WeightReducerFuel={install=function() return true end},
    instanceof=function() return false end,
    Events={OnGameStart={Add=function() end}, OnPlayerUpdate={Add=function() end},
        OnPlayerDeath={Add=function() end}},
}, {
    ["modelus-core/Diagnostics"]={log=function() end},
    ["modelus-core/Varargs"]={unpack=function(args) return unpack(args) end},
    ["modelus-core/Inventory"]={},
    ["weight-reducer/WeightReducerCatalog.generated"]=true,
    ["weight-reducer/WeightReducerFuel"]=true,
})
UnitEnvironment.loadFile("mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua", env)
local reducer = env.WeightReducer
for _, spec in ipairs({{"Base.PetrolCan", 1.6, 10}, {"Base.JerryCan", 4, 20}}) do
    for _, amount in ipairs({0, spec[3]/2, spec[3]}) do
        local can = {actual=spec[2], weight=spec[2], amount=amount, writes=0, fluidWrites=0}
        local fluid = {getAmount=function() return can.amount end,
            setAmount=function() can.fluidWrites=can.fluidWrites+1 end}
        function can:getFullType() return spec[1] end
        function can:getActualWeight() return self.actual end
        function can:getWeight() return self.weight end
        function can:getUnequippedWeight() return self.actual+self.amount end
        function can:setActualWeight(value) self.writes=self.writes+1; self.actual=value end
        function can:setWeight(value) self.writes=self.writes+1; self.weight=value end
        function can:isCustomWeight() return false end
        function can:getFluidContainer() return fluid end
        expect(reducer.applyItem(can) and math.abs(can.actual-spec[2]*0.01)<0.000001, "tare reduced")
        expect(can.amount==amount and can.fluidWrites==0 and can:getUnequippedWeight()==can.actual+amount, "fluid retained")
        local writes=can.writes
        expect(reducer.applyItem(can) and can.writes==writes, "reapply is idempotent")
        can.amount=amount==0 and spec[3] or 0
        expect(reducer.applyItem(can) and can.actual==spec[2]*0.01, "changed fill retains tare")
        expect(reducer.restoreItem(can) and can.actual==spec[2]
            and can:getUnequippedWeight()==spec[2]+can.amount, "restore preserves current fluid")
        function can:isCustomWeight() return true end
        writes=can.writes
        expect(not reducer.applyItem(can) and can.writes==writes and can.fluidWrites==0, "custom weight rejected")
    end
end
return assertions
