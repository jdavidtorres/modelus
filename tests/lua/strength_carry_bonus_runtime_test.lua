local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function fixture()
    local callbacks, logs = {}, {}
    local current, client, server
    local env = {
        require = function(name) error("unexpected dependency " .. name) end,
        Events = {OnTick = {Add = function(fn) callbacks[#callbacks + 1] = fn end}},
        isClient = function() return client end,
        isServer = function() return server end,
        getSpecificPlayer = function(index) assert(index == 0); return current end,
        Perks = {Strength = {}},
        print = function(line) logs[#logs + 1] = line end,
    }
    setmetatable(env, {__index = _G})
    local function loadFeature()
        local chunk = assert(loadfile("mods/modelus/common/media/lua/client/strength-carry-bonus/StrengthCarryBonus.lua"))
        setfenv(chunk, env)
        chunk()
    end
    local function player(strength, native)
        local p = {strength = strength, native = native, weight = -1, calls = {}, writes = 0, refreshes = 0}
        function p:isDead() return self.dead end
        function p:getPerkLevel(perk) assert(perk == env.Perks.Strength); return self.strength end
        function p:getBodyDamage() return self.body end
        function p:getMaxWeight() self.calls[#self.calls + 1] = "read"; return self.weight end
        function p:setMaxWeight(value)
            self.calls[#self.calls + 1] = "write"
            self.writes = self.writes + 1
            self.weight = value
        end
        local function forbidden() error("forbidden mutation") end
        p.setMaxWeightBase, p.setMaxWeightDelta, p.getInventory, p.getModData = forbidden, forbidden, forbidden, forbidden
        p.body = {UpdateStrength = function()
            p.calls[#p.calls + 1] = "refresh"
            p.refreshes = p.refreshes + 1
            p.weight = p.native
        end}
        return p
    end
    return {
        env = env, callbacks = callbacks, logs = logs, player = player, load = loadFeature,
        setPlayer = function(p) current = p end,
        setClient = function(v) client = v end,
        setServer = function(v) server = v end,
        tick = function() for _, callback in ipairs(callbacks) do callback() end end,
    }
end

local f = fixture()
f.load()
f.load()
expect(#f.callbacks == 1, "feature installation registers exactly one tick callback")
for _, row in ipairs({{0, 6, 6}, {5, 12, 37}, {7, 15, 50}, {10, 20, 70},
        {5, 18, 43}, {5, 3, 28}, {5, 0, 25}}) do
    local p = f.player(row[1], row[2])
    f.setPlayer(p)
    f.tick()
    expect(p.weight == row[3] and p.refreshes == 1 and p.writes == (row[1] == 0 and 0 or 1),
        "native threshold plus exact strength bonus")
    expect(table.concat(p.calls, ",") == (row[1] == 0 and "refresh,read" or "refresh,read,write"),
        "native refresh precedes read and optional write")
    f.tick()
    expect(p.weight == row[3] and p.refreshes == 2 and p.writes == (row[1] == 0 and 0 or 2),
        "consecutive ticks never accumulate bonus")
end
local first, second = f.player(5, 12), f.player(7, 15)
f.setPlayer(first); f.tick()
f.setPlayer(second); f.tick()
expect(first.weight == 37 and first.refreshes == 1 and second.weight == 50 and second.refreshes == 1,
    "new local player is resolved on every tick")
local guarded = f.player(5, 12)
f.setPlayer(guarded)
f.setClient(true); f.tick(); f.setClient(false)
f.setServer(true); f.tick(); f.setServer(false)
guarded.dead = true; f.tick(); guarded.dead = false
f.setPlayer(nil); f.tick()
expect(guarded.writes == 0 and guarded.refreshes == 0 and #f.logs == 0,
    "client, server, dead and absent players are silent skips")

for _, invalid in ipairs({-1, 11, 0.5, math.huge, 0/0, "5"}) do
    local x = fixture(); x.load()
    local p = x.player(invalid, 12); x.setPlayer(p); x.tick(); x.tick()
    expect(p.writes == 0 and p.refreshes == 0 and #x.logs == 1
        and x.logs[1]:find("[Modelus][StrengthCarryBonus] [WARN]", 1, true),
        "invalid strength is rejected before refresh and warning is bounded")
end
for _, invalid in ipairs({-1, 0.5, math.huge, 0/0, "12"}) do
    local x = fixture(); x.load()
    local p = x.player(5, invalid); x.setPlayer(p); x.tick()
    expect(p.writes == 0 and p.refreshes == 1, "invalid native threshold never receives a bonus")
end
for _, field in ipairs({"getBodyDamage", "getMaxWeight", "setMaxWeight", "UpdateStrength", "getPerkLevel", "isDead"}) do
    for _, mode in ipairs({"missing", "throw"}) do
        local x = fixture(); x.load()
        local p = x.player(5, 12)
        local target = field == "UpdateStrength" and p.body or p
        if mode == "missing" then
            target[field] = false
        else
            target[field] = function() error("private") end
        end
        x.setPlayer(p); x.tick(); x.tick()
        expect(p.writes == 0 and #x.logs == 1 and not x.logs[1]:find("private", 1, true),
            field .. " " .. mode .. " fails closed with bounded sanitized diagnostics")
        if mode == "missing" then expect(p.refreshes == 0, "missing method detected before refresh") end
    end
end
for _, field in ipairs({"isClient", "isServer", "getSpecificPlayer"}) do
    local x = fixture(); x.load()
    local p = x.player(5, 12); x.setPlayer(p)
    x.env[field] = function() error("private") end
    x.tick(); x.tick()
    expect(p.writes == 0 and p.refreshes == 0 and #x.logs == 1, field .. " failure is contained")
end
local invalidPolicy = fixture()
local coreChunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/CarryThreshold.lua"))
setfenv(coreChunk, invalidPolicy.env)
local core = coreChunk()
for _, policy in ipairs({-1, 0.5, math.huge, 0/0, "5"}) do core.install(policy) end
expect(#invalidPolicy.callbacks == 0 and #invalidPolicy.logs == 1, "invalid policies cannot register")
core.install(5)
expect(#invalidPolicy.callbacks == 1, "valid policy can install after invalid policy")
local noEvent = fixture()
noEvent.env.Events = {}
local missingChunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/CarryThreshold.lua"))
setfenv(missingChunk, noEvent.env)
local missingCore = missingChunk()
missingCore.install(5); missingCore.install(5)
expect(#noEvent.callbacks == 0 and #noEvent.logs == 1, "missing event does not register and warning is bounded")
return assertions
