local UnitEnvironment = ...
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local requested
local wiring = UnitEnvironment.new({}, {
    ["modelus-core/RootInventoryCapacity"] = { install = function(value) requested = value end },
})
UnitEnvironment.loadFile("mods/modelus/common/media/lua/client/player-real-capacity/PlayerRealCapacity.lua", wiring)
expect(requested == 100, "feature requests a 100 kg root policy")

local function fixture()
    local callbacks, counts, warnings = {}, {}, {}
    local function event(name)
        return { Add = function(callback)
            counts[name] = (counts[name] or 0) + 1
            callbacks[name] = callback
        end }
    end
    local subject
    local env = UnitEnvironment.new({
        Events = { OnCreatePlayer = event("create"), OnGameStart = event("start") },
        getSpecificPlayer = function() return subject end,
    }, {
        ["modelus-core/Inventory"] = {
            isLocalSinglePlayer = function(player) return player ~= nil and player == subject and player.eligible end,
            root = function(player) return player.root end,
        },
        ["modelus-core/Numbers"] = { isNonNegativeInteger = function(value)
            return type(value) == "number" and value >= 0 and value % 1 == 0
        end },
        ["modelus-core/Diagnostics"] = { log = function(_, _, message) warnings[#warnings + 1] = message end },
    })
    local module = UnitEnvironment.loadFile("mods/modelus/common/media/lua/client/modelus-core/RootInventoryCapacity.lua", env)
    return module, callbacks, counts, warnings, function(value) subject = value end
end
local function root(value)
    return {
        value = value, reads = 0, writes = 0,
        getCapacity = function(self) self.reads = self.reads + 1; return self.value end,
        setCapacity = function(self, capacity) self.writes = self.writes + 1; self.value = capacity end,
    }
end
local module, callbacks, counts, warnings, setSubject = fixture()
module.install(100)
module.install(100)
expect(counts.create == 1 and counts.start == 1, "registration is idempotent")
local first = root(50)
local player = { eligible = true, root = first, isDead = function() return false end }
local function forbidden() error("unrelated threshold, item, or bag API accessed") end
player.setMaxWeight, player.getMaxWeight, player.getModData, player.save = forbidden, forbidden, forbidden, forbidden
player.setWeight, player.getInventoryWeight = forbidden, forbidden
player.nested, player.world = {setCapacity=forbidden}, {setCapacity=forbidden}
setSubject(player)
callbacks.create(0, player)
expect(first.value == 100 and first.writes == 1 and first.reads == 2, "eligible root is written and read back once")
callbacks.start()
expect(first.writes == 1, "already correct root is not written")
local replacement = root(50)
player.root = replacement
callbacks.start()
expect(replacement.value == 100 and replacement.writes == 1, "replacement root is selected")
callbacks.create(1, player)
expect(replacement.writes == 1, "nonprimary index is ignored")
local deadRoot = root(50)
player.root = deadRoot
player.isDead = function() return true end
callbacks.start()
expect(deadRoot.writes == 0, "dead player is ignored")
player.isDead = function() return false end
player.eligible = false
callbacks.start()
expect(deadRoot.writes == 0, "ineligible player is ignored")
player.eligible = true
deadRoot.setCapacity = function() error("failed write") end
callbacks.start()
callbacks.start()
expect(#warnings == 1 and warnings[1] == "capacity write", "repeated failure emits one bounded warning")

local invalid, invalidCallbacks, invalidCounts, invalidWarnings = fixture()
invalid.install(0)
invalid.install(101)
expect(not invalidCallbacks.create and not invalidCounts.start and #invalidWarnings == 1
    and invalidWarnings[1] == "invalid policy", "invalid policies do not register and warning is bounded")
return assertions
