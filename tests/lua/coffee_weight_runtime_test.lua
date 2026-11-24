local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function fixture()
    local callback, logs, registry, client, server = nil, {}, {}, false, false
    local lookups = 0
    local env = setmetatable({
        require = function(name) error("unexpected dependency " .. name) end,
        Events = setmetatable({OnInitWorld = {Add = function(fn) assert(not callback); callback = fn end}},
            {__index = function(_, key) error("unexpected event " .. key) end}),
        isClient = function() return client end,
        isServer = function() return server end,
        getScriptManager = function()
            return {getItem = function(_, name) lookups = lookups + 1; assert(name == "Base.Coffee2"); return registry[name] end}
        end,
        print = function(line) logs[#logs + 1] = line end,
    }, {__index = _G})
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/weight-reducer/CoffeeWeight.lua"))
    setfenv(chunk, env)
    chunk()
    local function definition(name, weight)
        local item = {name=name, weight=weight, writes=0, hunger=-30, thirst=60, portions=5}
        function item:getFullName() return self.name end
        function item:getActualWeight() return self.weight end
        function item:setActualWeight(value) self.writes = self.writes + 1; self.weight = value end
        return item
    end
    return {call=function() callback() end, logs=logs, registry=registry, definition=definition,
        lookups=function() return lookups end,
        client=function(v) client=v end, server=function(v) server=v end}
end

local f = fixture()
local coffee = f.definition("Base.Coffee2", 1)
local foreign, food = f.definition("Other.Coffee2", 1), f.definition("Base.OtherFood", 1)
local instance = {writes=0, hunger=-30}
function instance:setActualWeight() self.writes = self.writes + 1 end
function instance:setWeight() self.writes = self.writes + 1 end
function instance:setCustomWeight() self.writes = self.writes + 1 end
f.registry["Base.Coffee2"], f.registry["Other.Coffee2"], f.registry["Base.OtherFood"] = coffee, foreign, food
expect(coffee.writes == 0 and f.lookups() == 0, "no mutation before world init")
f.client(true); f.call(); f.client(false); f.server(true); f.call(); f.server(false)
expect(f.lookups() == 0 and coffee.writes == 0, "multiplayer guards before lookup")
f.call(); f.call()
expect(coffee.weight == 0.01 and coffee.writes == 1 and foreign.writes == 0 and food.writes == 0
    and coffee.hunger == -30 and coffee.thirst == 60 and coffee.portions == 5
    and instance.writes == 0 and instance.hunger == -30,
    "exact target changed once, other definitions and quantities unchanged")
local fresh = f.definition("Base.Coffee2", 1)
f.registry["Base.Coffee2"] = fresh
f.call()
expect(fresh.weight == 0.01 and fresh.writes == 1 and coffee.writes == 1, "new registry re-resolved")
local within = f.definition("Base.Coffee2", 0.010001)
f.registry["Base.Coffee2"] = within
f.call()
expect(within.writes == 0, "target tolerance prevents write")

for _, value in ipairs({-1, 2, math.huge, -math.huge, 0/0, "1"}) do
    local x = fixture()
    local d = x.definition("Base.Coffee2", value)
    x.registry["Base.Coffee2"] = d
    x.call(); x.call()
    expect(d.writes == 0 and #x.logs == 1 and x.logs[1]:find("baseline", 1, true),
        "unsupported baseline rejected with bounded diagnostic")
end
local missing = fixture()
missing.call(); missing.call()
expect(#missing.logs == 1 and missing.logs[1]:find("lookup", 1, true), "missing definition bounded")
local wrong = fixture()
local wrongDefinition = wrong.definition("Other.Coffee2", 1)
wrong.registry["Base.Coffee2"] = wrongDefinition
wrong.call()
expect(wrongDefinition.writes == 0 and #wrong.logs == 1, "wrong full name rejected")

for _, mode in ipairs({"before", "after", "mismatch", "rollback"}) do
    local x = fixture()
    local d = x.definition("Base.Coffee2", 1)
    x.registry["Base.Coffee2"] = d
    function d:setActualWeight(value)
        self.writes = self.writes + 1
        if value == 0.01 then
            if mode == "before" then error("private") end
            self.weight = mode == "mismatch" and 0.5 or value
            if mode == "after" or mode == "rollback" then error("private") end
        else
            if mode == "rollback" then error("private") end
            self.weight = value
        end
    end
    x.call(); x.call()
    expect(#x.logs == (mode == "rollback" and 2 or 1)
        and x.logs[1]:find("apply", 1, true) and not x.logs[1]:find("private", 1, true),
        "apply diagnostics bounded and sanitized: " .. mode)
    if mode == "rollback" then
        expect(x.logs[2]:find("rollback", 1, true), "failed rollback reported")
    else
        expect(d.weight == 1, "failure restores original: " .. mode)
    end
end
return assertions
