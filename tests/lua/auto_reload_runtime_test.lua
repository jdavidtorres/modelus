local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function newScenario(options)
    options = options or {}
    local native = { start = 0, rack = 0, stop = 0, perform = 0, complete = 0, animEvent = 0, eject = 0 }
    local events = {}
    events.OnPlayerUpdate = { Add = function(fn) events.OnPlayerUpdate.callback = fn end }
    local queue = { queue = {} }
    local rejectAdd = false
    local deferStart = options.deferStart == true
    local nativeRackMode = options.nativeRackMode or "success"
    local ammoLookup = {}
    local diagnosticLines = {}
    local environment

    local function contains(action)
        for _, current in ipairs(queue.queue) do if current == action then return true end end
        return false
    end

    local function nativeClass(parent)
        local class = { parent = parent }
        class.__index = class
        setmetatable(class, { __index = parent })
        function class:derive() return nativeClass(self) end
        function class:new(character, gun)
            return setmetatable({ character = character, gun = gun, stopOnAim = false, stopOnWalk = false,
                stopOnRun = true, maxTime = -1, useProgressBar = false }, self)
        end
        return class
    end

    local rack = nativeClass({})
    function rack:isValid() return true end
    function rack:isValidStart() return true end
    function rack:forceStop() self.forced = true end
    function rack:start()
        native.start = native.start + 1
        expect(contains(self), "native start sees action already in queue")
        native.eject = native.eject + 1
        self.gun:setState("spent", 0)
    end
    function rack:rackBullet()
        native.rack = native.rack + 1
        self.gun.nativeExecuting = true
        local ok, err = pcall(function()
            if nativeRackMode == "failed" then return end
            self.gun:setJammed(false)
            if self.gun:getCurrentAmmoCount() > 0 then
                self.gun:setCurrentAmmoCount(self.gun:getCurrentAmmoCount() - 1)
            end
            self.gun:setRoundChambered(not self.gun:haveChamber())
            if nativeRackMode == "rejam" then self.gun:setJammed(true) end
        end)
        self.gun.nativeExecuting = false
        if not ok then error(err) end
    end
    function rack:stop() native.stop = native.stop + 1 end
    function rack:perform() native.perform = native.perform + 1 end
    function rack:complete() native.complete = native.complete + 1; return true end
    function rack:animEvent() native.animEvent = native.animEvent + 1 end
    function rack:getDuration() return -1 end

    local reload = { can = options.canRack ~= false, made = 0 }
    function reload.canRack() return reload.can end
    function reload:new(character, gun)
        reload.made = reload.made + 1
        return { character = character, gun = gun, kind = "reload" }
    end

    local function makeGun(stateOptions)
        stateOptions = stateOptions or {}
        local state = {
            ammo = stateOptions.ammo or 0,
            jammed = stateOptions.jammed == true,
            ranged = stateOptions.ranged ~= false,
            owned = stateOptions.owned ~= false,
            chamber = stateOptions.chamber == true,
            spent = stateOptions.spent or 1,
            ammoType = stateOptions.ammoType or "Bullets9mm"
        }
        local gun = { nativeExecuting = false, setterCalls = 0, directWrites = 0, handWeapon = true }
        function gun:setState(key, value) state[key] = value end
        function gun:getState(key) return state[key] end
        function gun:setJammed(value)
            self.setterCalls = self.setterCalls + 1
            assert(self.nativeExecuting, "mod called setJammed outside native rack")
            state.jammed = value
        end
        function gun:setCurrentAmmoCount(value)
            self.setterCalls = self.setterCalls + 1
            assert(self.nativeExecuting, "mod called setCurrentAmmoCount outside native rack")
            state.ammo = value
        end
        function gun:setRoundChambered(value)
            self.setterCalls = self.setterCalls + 1
            assert(self.nativeExecuting, "mod called setRoundChambered outside native rack")
            state.chamber = value
        end
        function gun:isRanged() return state.ranged end
        function gun:isInPlayerInventory() return state.owned end
        function gun:isJammed() return state.jammed end
        function gun:getAmmoType() return state.ammoType end
        function gun:getCurrentAmmoCount() return state.ammo end
        function gun:haveChamber() return state.chamber end
        return setmetatable(gun, {
            __index = function(_, key) return state[key] end,
            __newindex = function(self, key, value)
                if state[key] ~= nil then
                    self.directWrites = self.directWrites + 1
                    error("direct mod write to firearm state: " .. tostring(key))
                end
                rawset(self, key, value)
            end
        })
    end

    local function makePlayer(weapon, playerNum)
        local player = { weapon = weapon, num = playerNum or 0, dead = false, busy = false,
            attacking = false, strafing = false, inventory = { queries = {} } }
        function player:getPlayerNum() return self.num end
        function player:isDead() return self.dead end
        function player:getPrimaryHandItem() return self.weapon end
        function player:isAttacking() return self.attacking end
        function player:isStrafing() return self.strafing end
        function player:getInventory()
            return { getFirstTypeRecurse = function(_, key)
                player.inventory.queries[#player.inventory.queries + 1] = key
                return ammoLookup[key]
            end }
        end
        return player
    end

    local function queueAdd(...)
        expect(select("#", ...) == 1, "ISTimedActionQueue.add receives exactly one action")
        local action = ...
        if rejectAdd then return end
        queue.queue[#queue.queue + 1] = action
        if action.start and not deferStart then action:start() end
    end

    environment = {
        require = function() end, Events = events,
        ISTimedActionQueue = {
            getTimedActionQueue = function() return queue end,
            isPlayerDoingAction = function(player) return player.busy end,
            hasAction = function(action) return contains(action) end,
            add = queueAdd
        },
        ISRackFirearm = rack, ISReloadWeaponAction = reload,
        instanceof = function(value, name)
            return name == "HandWeapon" and value ~= nil and value.handWeapon == true
        end,
        getDebug = function() return options.debug == true end,
        print = function(line) diagnosticLines[#diagnosticLines + 1] = line end,
        ipairs = ipairs, pairs = pairs, type = type, tostring = tostring, tonumber = tonumber,
        string = string, table = table, math = math, pcall = pcall, assert = assert,
        setmetatable = setmetatable, rawset = rawset, select = select
    }
    setmetatable(environment, { __index = _G })
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-reload/AutoReload.lua"))
    setfenv(chunk, environment)
    chunk()

    local scenario = {
        auto = environment.AutoReload,
        update = events.OnPlayerUpdate.callback,
        queue = queue,
        reload = reload,
        native = native,
        ammoLookup = ammoLookup,
        diagnosticLines = diagnosticLines,
        makeGun = makeGun,
        makePlayer = makePlayer,
        contains = contains,
        rejectAdd = function(value) rejectAdd = value end,
        deferStart = function(value) deferStart = value end,
        setNativeRackMode = function(value) nativeRackMode = value end,
        clearQueue = function() queue.queue = {} end,
        tick = function(player, count)
            for _ = 1, count or 1 do events.OnPlayerUpdate.callback(player) end
        end,
        rackAction = function()
            for _, action in ipairs(queue.queue) do if action.gun then return action end end
        end
    }
    return scenario
end

local debugScenario = newScenario({debug=true})
local brokenAmmoType = {getItemKey=function() error("deliberate ammo key failure") end}
local debugGun = debugScenario.makeGun({ammoType=brokenAmmoType})
local debugPlayer = debugScenario.makePlayer(debugGun)
debugScenario.tick(debugPlayer)
expect(#debugScenario.queue.queue == 0 and #debugScenario.diagnosticLines == 1
    and debugScenario.diagnosticLines[1]:find(
        "[Modelus][AutoReload] getAmmoItem: could not resolve ammo key from ", 1, true) == 1,
    "Auto Reload's enabled debug failure reaches the real Diagnostics sink with its exact prefix")

local s = newScenario()
local gun = s.makeGun({ jammed = true, ammo = 8 })
local player = s.makePlayer(gun)
s.tick(player)
expect(#s.queue.queue == 1 and s.rackAction() ~= nil and s.reload.made == 0,
    "loaded jam without reserve queues exactly native rack")
expect(s.auto.reloading == true, "compatibility latch is true while rack action remains queued")
s.clearQueue(); s.tick(player)
expect(s.auto.reloading == false, "latch clears when queue disappearance is detected")

s = newScenario()
gun = s.makeGun({ jammed = true })
player = s.makePlayer(gun)
s.tick(player)
expect(s.rackAction() ~= nil and s.reload.made == 0 and #player.inventory.queries == 0,
    "empty jam racks before reserve lookup")

s = newScenario()
gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun); player.strafing = true
s.tick(player)
expect(s.rackAction() ~= nil, "strafe/aim does not block jam rack")
s = newScenario()
gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun); player.attacking = true
s.tick(player)
expect(#s.queue.queue == 0 and s.native.start == 0 and #player.inventory.queries == 0,
    "attack alone blocks otherwise eligible jam rack")
s = newScenario({ canRack = false })
gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun)
s.tick(player)
expect(#s.queue.queue == 0 and s.reload.made == 0 and s.native.start == 0,
    "canRack false alone blocks otherwise eligible idle jam rack")

s = newScenario(); s.update(nil)
gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun, 1); s.tick(player)
expect(#s.queue.queue == 0, "nil and nonzero player callbacks do not queue")
for _, state in ipairs({ "dead", "missing", "unowned", "nonhand", "nonranged" }) do
    s = newScenario(); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun)
    if state == "dead" then player.dead = true
    elseif state == "missing" then player.weapon = nil
    elseif state == "unowned" then gun:setState("owned", false)
    elseif state == "nonhand" then gun.handWeapon = false
    else gun:setState("ranged", false) end
    s.tick(player)
    expect(#s.queue.queue == 0 and s.native.start == 0, "invalid primary state has no action: " .. state)
end

s = newScenario(); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun); player.busy = true
s.tick(player)
expect(#s.queue.queue == 0, "busy character independently blocks jam action")
s = newScenario(); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun); s.queue.queue[1] = {}
s.tick(player)
expect(#s.queue.queue == 1 and s.native.start == 0, "nonempty actual queue independently blocks jam action")

s = newScenario(); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun); s.tick(player)
local pending = s.queue.queue[1]
expect(s.auto.reloading == true, "latch is set for queued action")
gun:setState("jammed", false); s.tick(player, 100)
expect(#s.queue.queue == 1 and s.queue.queue[1] == pending and s.auto.reloading == true,
    "hundred updates do not duplicate a queued action after native jam clears")

s = newScenario({ nativeRackMode = "failed" }); gun = s.makeGun({ jammed = true, ammo = 3, chamber = true })
player = s.makePlayer(gun); s.tick(player); pending = s.rackAction()
expect(s.auto.reloading == true, "failed-native scenario begins with true queue latch")
local startBefore = s.native.start
pending:rackBullet()
expect(s.native.rack == 1 and gun:isJammed() and gun:getCurrentAmmoCount() == 3 and gun:haveChamber(),
    "native failed-unjam outcome retains jam, ammo, and chamber state")
s.clearQueue(); s.tick(player)
expect(s.auto.reloading == false, "failed action disappearance clears compatibility latch")
s.tick(player, 59)
expect(#s.queue.queue == 0 and s.native.start == startBefore,
    "failed native attempt does not retry through local update N+59")
s.tick(player)
expect(#s.queue.queue == 1 and s.native.start == startBefore + 1,
    "failed native attempt retries exactly at local update N+60")

s = newScenario({ nativeRackMode = "rejam" }); gun = s.makeGun({ jammed = true, ammo = 3 })
player = s.makePlayer(gun); s.tick(player); pending = s.rackAction(); pending:rackBullet()
expect(gun:isJammed(), "native success followed by native re-jam remains jammed")
s.clearQueue(); s.tick(player, 60)
expect(#s.queue.queue == 0, "native re-jam remains bounded through N+59")
s.tick(player)
expect(#s.queue.queue == 1, "native re-jam may retry at N+60")

s = newScenario({ deferStart = true }); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun)
local ejectBefore = s.native.eject
s.tick(player); pending = s.rackAction()
expect(pending ~= nil and s.native.start == 0, "queue can contain valid action before native start")
s.clearQueue(); pending:start()
expect(pending.forced == true and s.native.start == 0 and s.native.eject == ejectBefore,
    "valid equipped jammed action removed before start force-stops without native start/ejection")

s = newScenario(); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun); s.tick(player); pending = s.rackAction()
pending:rackBullet(); gun:setState("jammed", true); s.clearQueue(); s.tick(player, 60)
expect(#s.queue.queue == 0, "action cleared during execution cannot immediately duplicate")
s.tick(player); expect(#s.queue.queue == 1, "action cleared during execution recovers at cooldown")
s = newScenario(); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun)
s.rejectAdd(true); s.tick(player)
expect(#s.queue.queue == 0 and s.auto.reloading == false, "rejected add clears pending and latch")
s.rejectAdd(false); s.tick(player, 60)
expect(#s.queue.queue == 1 and s.native.start == 1, "rejected add retries at bounded interval")

s = newScenario(); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun); s.tick(player); pending = s.rackAction()
local before = s.native.start; player.weapon = s.makeGun({ jammed = true }); player.weapon.handWeapon = true
pending:start()
expect(pending.forced == true and s.native.start == before and s.native.eject == before,
    "primary swap before start blocks native mutation")
for _, invalidState in ipairs({ "drop", "death" }) do
    s = newScenario(); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun); s.tick(player); pending = s.rackAction()
    before = s.native.start
    if invalidState == "drop" then gun:setState("owned", false) else player.dead = true end
    pending:start()
    expect(pending.forced == true and s.native.start == before and s.native.eject == before,
        "stale action after " .. invalidState .. " cannot enter native start")
end

s = newScenario(); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun); s.tick(player); pending = s.rackAction()
local nativeRackBefore = s.native.rack
player.weapon = s.makeGun({ jammed = true }); player.weapon.handWeapon = true
pending:rackBullet()
expect(s.native.rack == nativeRackBefore, "swap between start and rackBullet blocks native rack")
s = newScenario(); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun); s.tick(player); pending = s.rackAction()
s.clearQueue(); nativeRackBefore = s.native.rack; pending:rackBullet()
expect(s.native.rack == nativeRackBefore, "removed membership blocks stale rackBullet independently")

s = newScenario(); gun = s.makeGun({ jammed = true, ammo = 3, chamber = true }); player = s.makePlayer(gun)
s.tick(player); pending = s.rackAction()
expect(pending:isValidStart() and s.native.start == 1, "valid queued action passes guarded native start")
local oldStop, oldPerform, oldComplete, oldAnim = s.native.stop, s.native.perform, s.native.complete, s.native.animEvent
expect(pending:getDuration() == -1 and pending.stopOnAim == false and pending.stopOnWalk == false
    and pending.stopOnRun == true, "native duration and movement flags remain inherited")
pending:rackBullet()
expect(s.native.rack == 1 and gun:getState("jammed") == false and gun:getState("ammo") == 2
    and gun:getState("chamber") == false, "native rack alone mutates jam, ammo, and chamber state")
expect(gun.setterCalls == 3 and gun.directWrites == 0, "only native setters ran and no direct firearm state write occurred")
pending:stop(); pending:perform(); pending:complete(); pending:animEvent("rackingFinished")
expect(s.native.stop == oldStop + 1 and s.native.perform == oldPerform + 1
    and s.native.complete == oldComplete + 1 and s.native.animEvent == oldAnim + 1,
    "native lifecycle and animation methods remain inherited")

s = newScenario(); gun = s.makeGun({ ammo = 3 }); player = s.makePlayer(gun); s.tick(player)
expect(#s.queue.queue == 0 and s.reload.made == 0, "loaded nonjammed firearm does nothing")
s = newScenario(); gun = s.makeGun({}); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
s.tick(player)
expect(s.reload.made == 1 and s.queue.queue[1].gun == gun and s.queue.queue[1].character == player,
    "empty firearm with reserve queues one native reload with correct identities")
s = newScenario(); gun = s.makeGun({}); player = s.makePlayer(gun); player.strafing = true
s.ammoLookup.Bullets9mm = {}; s.tick(player)
expect(s.reload.made == 0, "ordinary empty reload remains blocked by strafe")
s = newScenario(); gun = s.makeGun({}); player = s.makePlayer(gun); s.tick(player)
expect(s.reload.made == 0, "ordinary empty reload still requires reserve")

s = newScenario(); gun = s.makeGun({ ammoType = "base:bullets_9mm" }); player = s.makePlayer(gun)
s.ammoLookup.Bullets9mm = {}; s.tick(player)
expect(player.inventory.queries[1] == "Bullets9mm", "string base 9mm ammo key maps to Bullets9mm")
s = newScenario(); local enumAmmo = { getItemKey = function() return "base:bullets_9mm" end }
gun = s.makeGun({ ammoType = enumAmmo }); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}; s.tick(player)
expect(player.inventory.queries[1] == "Bullets9mm", "enum ammo key maps base 9mm type")
s = newScenario(); local failedAmmo = { getItemKey = function() error("missing") end }
gun = s.makeGun({ ammoType = failedAmmo }); player = s.makePlayer(gun); s.tick(player)
expect(s.reload.made == 0 and #player.inventory.queries == 0, "failed enum lookup does not queue reload")
s = newScenario(); gun = s.makeGun({ ammoType = "Base.9mm" }); player = s.makePlayer(gun)
s.ammoLookup["9mm"] = {}; s.tick(player)
expect(player.inventory.queries[1] == "9mm", "dotted ammo type maps to final component")

s = newScenario(); gun = s.makeGun({}); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}; s.tick(player)
s.clearQueue(); s.tick(player, 60)
expect(s.reload.made == 1 and #s.queue.queue == 0, "cancelled empty reload waits through N+59")
s.tick(player)
expect(s.reload.made == 2 and #s.queue.queue == 1, "cancelled empty reload recovers at N+60")

s = newScenario({ nativeRackMode = "failed" }); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun)
s.tick(player); s.clearQueue(); s.tick(player); s.tick(player, 10)
local replacement = s.makeGun({ jammed = true }); player.weapon = replacement; replacement.handWeapon = true
s.tick(player)
expect(s.rackAction() ~= nil and s.native.start == 2,
    "weapon identity change resets active cooldown after only ten callbacks")
s = newScenario({ nativeRackMode = "failed" }); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun)
s.tick(player); s.clearQueue(); s.tick(player); s.tick(player, 10)
local otherPlayer = s.makePlayer(s.makeGun({ jammed = true }))
s.queue.queue[1] = {}
s.tick(otherPlayer)
expect(s.native.start == 1, "new player identity resets cooldown but respects nonempty actual queue")
s.clearQueue(); s.tick(otherPlayer)
expect(s.native.start == 2, "new player context is immediately eligible once actual queue empties")

s = newScenario({ nativeRackMode = "failed" }); gun = s.makeGun({ jammed = true }); player = s.makePlayer(gun)
s.tick(player); pending = s.rackAction(); pending:rackBullet(); s.clearQueue(); s.tick(player)
local playerOne = s.makePlayer(s.makeGun({ jammed = true }), 1)
s.tick(nil); s.tick(playerOne, 10)
s.tick(player, 59)
expect(#s.queue.queue == 0 and s.native.start == 1,
    "nil and player-one callbacks do not consume local player cooldown slots")
s.tick(player)
expect(#s.queue.queue == 1 and s.native.start == 2,
    "local player retries at exactly N+60 despite intervening nil/player-one callbacks")

return assertions
