local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

do
    local file = assert(io.open("mods/modelus/common/media/lua/client/modelus-core/FirearmActionSafety.lua", "r"))
    local source = file:read("*a")
    file:close()
    local expected = {
        getWornItem = { "ItemBodyLocation.AMMO_STRAP", "ItemBodyLocation.AMMO_STRAP" },
        hasEquippedTag = { "ItemTag.RELOAD_FAST_SHELLS", "ItemTag.RELOAD_FAST_BULLETS", "ItemTag.RELOAD_FAST_MAGAZINES", "ItemTag.RELOAD_FAST_SHELLS", "ItemTag.RELOAD_FAST_BULLETS", "ItemTag.RELOAD_FAST_MAGAZINES", "ItemTag.RELOAD_FAST_SHELLS", "ItemTag.RELOAD_FAST_BULLETS" },
        hasWornTag = { "ItemTag.RELOAD_FAST_MAGAZINES", "ItemTag.RELOAD_FAST_MAGAZINES", "ItemTag.RELOAD_FAST_SHELLS", "ItemTag.RELOAD_FAST_BULLETS" }
    }
    for method, arguments in pairs(expected) do
        local i = 0
        for argument in source:gmatch(":" .. method .. "%s*%(([^%)]*)%)") do
            i = i + 1
            expect(argument:match("^%s*(.-)%s*$") == arguments[i], "inline constant argument required for " .. method)
        end
        expect(i == #arguments, "expected number of inline calls for " .. method)
    end
end

local function newScenario(options)
    options = options or {}
    local native = { start = 0, rack = 0, stop = 0, perform = 0, complete = 0, animEvent = 0, eject = 0 }
    local events = {}
    events.OnPlayerUpdate = { handlers = {} }
    events.OnPlayerUpdate.Add = function(fn) table.insert(events.OnPlayerUpdate.handlers, fn) end
    events.OnGameStart = { handlers = {} }
    events.OnGameStart.Add = function(fn) table.insert(events.OnGameStart.handlers, fn) end
    events.OnTick = { Add = function() end }
    local queue = { queue = {} }
    local rejectAdd = false
    local deferStart = options.deferStart == true
    local nativeRackMode = options.nativeRackMode or "success"
    local ammoLookup = {}
    local diagnosticLines = {}
    local addMode = nil
    local addCount = 0
    local failedAction, follower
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
            native.made = (native.made or 0) + 1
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
        return { character = character, gun = gun, kind = "reload", begin = function(self)
            if options.realQueue then
                expect(contains(self), "real queue contains action before begin")
                error("real queue begin failed")
            end
        end }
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
        function gun:getMagazineType()
            if self.failMagazine then error("magazine read failed") end
            return self.magazine
        end
        function gun:setJobDelta(value) self.jobDelta = value end
        function gun:getCurrentAmmoCount() return state.ammo end
        function gun:haveChamber() return state.chamber end
        function gun:isRoundChambered() return state.chamber end
        function gun:getBestMagazine() return self.loadedMagazine end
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
            attacking = false, strafing = false, inventory = { queries = {} }, equipped = {}, worn = {},
            actions = {}, variables = {}, stopCount = 0, slotAttempts = {}, tagAttempts = {} }
        function player:getWornItem(slot)
            self.slotAttempts[#self.slotAttempts + 1] = { slot }
            assert(type(slot) == "table" and slot == environment.ItemBodyLocation.AMMO_STRAP, "unexpected worn slot reference")
            if self.failSlot then error("slot read failed") end
            return self.strap
        end
        function player:hasEquippedTag(tag)
            self.tagAttempts[#self.tagAttempts + 1] = { "equipped", tag }
            assert(type(tag) == "table" and (tag == environment.ItemTag.RELOAD_FAST_SHELLS
                or tag == environment.ItemTag.RELOAD_FAST_BULLETS or tag == environment.ItemTag.RELOAD_FAST_MAGAZINES),
                "unexpected equipped tag reference")
            if self.failEquipped then error("equipped read failed") end
            if self.badEquipped then return "invalid" end
            return self.equipped[tag.name] == true
        end
        function player:hasWornTag(tag)
            self.tagAttempts[#self.tagAttempts + 1] = { "worn", tag }
            assert(type(tag) == "table" and tag == environment.ItemTag.RELOAD_FAST_MAGAZINES, "unexpected worn tag reference")
            if self.failWorn then error("worn read failed") end
            if self.badWorn then return "invalid" end
            return self.worn[tag.name] == true
        end
        function player:getCharacterActions()
            local entries = self.actions
            return { size = function() return #entries end, get = function(_, i) return entries[i + 1] end,
                isEmpty = function() return #entries == 0 end }
        end
        function player:StopAllActionQueue()
            self.stopCount = self.stopCount + 1
            if self.actions[1] and self.actions[1].owner then self.actions[1].owner:stop() end
            if self.failStop then error("stop failed") end
            self.actions = {}
        end
        function player:clearVariable(name) self.variables[name] = nil end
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
        if options.realQueue then
            queue = environment.ISTimedActionQueue.getTimedActionQueue(player)
        end
        return player
    end
    local function giveLoadedSpare(weapon)
        weapon.loadedMagazine = {
            getFullType = function() return weapon.magazine end,
            getCurrentAmmoCount = function() return 5 end,
        }
    end

    local function queueAdd(...)
        expect(select("#", ...) == 1, "ISTimedActionQueue.add receives exactly one action")
        local action = ...
        addCount = addCount + 1
        if addMode == "before" then error("before insertion") end
        if rejectAdd then return end
        queue.queue[#queue.queue + 1] = action
        queue.current = action
        if addMode == "absorbed" then
            local ok = pcall(function() error("simulated Java-contained startup error") end)
            assert(not ok)
            native.absorbed = (native.absorbed or 0) + 1
            return queue
        end
        if addMode == "after" then
            failedAction = action
            action.action = { owner = action }
            action.stop = function() queue.queue = {}; queue.current = nil end
            action.originalStop = action.stop
            action.perform = function() native.perform = native.perform + 1 end
            action.complete = function() native.complete = native.complete + 1 end
            if options.follower then
                follower = { begin = function(self) self.started = true end }
                queue.queue[#queue.queue + 1] = follower
            end
            if options.engineMode == "none" then
                action.character.actions = {}
            elseif options.engineMode == "foreign" then
                action.character.actions = { action.action, { foreign = true } }
            elseif options.engineMode == "successor" then
                follower.action = { owner = follower }
                action.character.actions = { follower.action }
            else
                action.character.actions = { action.action }
            end
            error(options.errorObject or "after insertion")
        end
        if action.start and not deferStart then action:start() end
    end
    function reload.BeginAutomaticReload(player, weapon)
        return queueAdd(reload:new(player, weapon))
    end

    environment = {
        require = function() end, Events = events,
        ItemBodyLocation = { AMMO_STRAP = { name = "strap" } },
        ItemTag = { RELOAD_FAST_SHELLS = { name = "shells" }, RELOAD_FAST_BULLETS = { name = "bullets" },
            RELOAD_FAST_MAGAZINES = { name = "magazines" } },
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
        print = function(line)
            if options.failSink then error("sink failed") end
            if line:find("[Modelus][AutoReload]", 1, true) then diagnosticLines[#diagnosticLines + 1] = line end
        end,
        ipairs = ipairs, pairs = pairs, type = type, tostring = tostring, tonumber = tonumber,
        string = string, table = table, math = math, pcall = pcall, assert = assert,
        setmetatable = setmetatable, rawset = rawset, select = select
    }
    function queue:removeFromQueue(action)
        for i, entry in ipairs(self.queue) do if entry == action then table.remove(self.queue, i); return end end
    end
    function queue:onCompleted(action)
        self:removeFromQueue(action)
        self.current = self.queue[1]
        if self.current then self.current:begin() end
    end
    setmetatable(environment, { __index = _G })
    if options.realQueue then
        local base = {}
        function base:derive()
            local class = {}
            class.__index = class
            return class
        end
        environment.ISBaseObject = base
        for _, name in ipairs({ "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
            "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState" }) do
            environment[name] = { instance = function() return {} end }
        end
        local nativeChunk = assert(loadfile(options.realQueue .. "/client/TimedActions/ISTimedActionQueue.lua"))
        setfenv(nativeChunk, environment)
        nativeChunk()
        environment.ISTimedActionQueue.isPlayerDoingAction = function() return false end
    end
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-reload/AutoReload.lua"))
    setfenv(chunk, environment)
    chunk()
    expect(#events.OnGameStart.handlers == 1, "library registers one game-start handler")
    expect(#events.OnPlayerUpdate.handlers == 2, "library and Auto Reload register separate update handlers")
    events.OnPlayerUpdate.callback = events.OnPlayerUpdate.handlers[2]

    local scenario = {
        auto = environment.AutoReload,
        update = events.OnPlayerUpdate.callback,
        queue = queue,
        reload = reload,
        native = native,
        ammoLookup = ammoLookup,
        diagnosticLines = diagnosticLines,
        environment = environment,
        setAddMode = function(value) addMode = value end,
        addCount = function() return addCount end,
        failedAction = function() return failedAction end,
        follower = function() return follower end,
        makeGun = makeGun,
        makePlayer = makePlayer,
        giveLoadedSpare = giveLoadedSpare,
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
do
    local scenario = newScenario()
    local weapon = scenario.makeGun()
    local character = scenario.makePlayer(weapon)
    expect(not pcall(character.getWornItem, character, "strap"), "slot double rejects strings")
    expect(not pcall(character.hasEquippedTag, character, "shells"), "equipped double rejects strings")
    expect(not pcall(character.hasWornTag, character, "magazines"), "worn double rejects strings")
    character.slotAttempts, character.tagAttempts = {}, {}
    character.equipped.shells = true
    scenario.ammoLookup.Bullets9mm = {}
    scenario.tick(character)
    local tags = scenario.environment.ItemTag
    expect(#character.slotAttempts == 1 and character.slotAttempts[1][1] == scenario.environment.ItemBodyLocation.AMMO_STRAP,
        "strap read receives identical constant")
    expect(#character.tagAttempts == 4
        and character.tagAttempts[1][1] == "equipped" and character.tagAttempts[1][2] == tags.RELOAD_FAST_SHELLS
        and character.tagAttempts[2][1] == "equipped" and character.tagAttempts[2][2] == tags.RELOAD_FAST_BULLETS
        and character.tagAttempts[3][1] == "equipped" and character.tagAttempts[3][2] == tags.RELOAD_FAST_MAGAZINES
        and character.tagAttempts[4][1] == "worn" and character.tagAttempts[4][2] == tags.RELOAD_FAST_MAGAZINES,
        "all tag reads use original references in order even after true")
end
for _, missing in ipairs({ "slot-class", "slot", "tag-class", "shells", "bullets", "magazines" }) do
    local scenario = newScenario()
    local weapon = scenario.makeGun()
    local character = scenario.makePlayer(weapon)
    scenario.ammoLookup.Bullets9mm = {}
    if missing == "slot-class" then scenario.environment.ItemBodyLocation = nil
    elseif missing == "slot" then scenario.environment.ItemBodyLocation.AMMO_STRAP = nil
    elseif missing == "tag-class" then scenario.environment.ItemTag = nil
    elseif missing == "shells" then scenario.environment.ItemTag.RELOAD_FAST_SHELLS = nil
    elseif missing == "bullets" then scenario.environment.ItemTag.RELOAD_FAST_BULLETS = nil
    else scenario.environment.ItemTag.RELOAD_FAST_MAGAZINES = nil end
    scenario.tick(character)
    expect(scenario.reload.made == 0 and scenario.addCount() == 0 and not scenario.auto.reloading
        and #scenario.diagnosticLines == 1
        and scenario.diagnosticLines[1]:find("reason=reload-preflight-unavailable", 1, true),
        "missing constant fails closed: " .. missing)
    expect((missing == "slot-class" or missing == "slot") and #character.slotAttempts == 0
        or (missing ~= "slot-class" and missing ~= "slot" and #character.tagAttempts == 0),
        "missing constant prevents affected Java call: " .. missing)
end
do
    local hookScenario = newScenario()
    local hookGun = hookScenario.makeGun()
    local hookPlayer = hookScenario.makePlayer(hookGun)
    hookScenario.ammoLookup.Bullets9mm = {}
    local calls = 0
    local original = hookScenario.environment.ISTimedActionQueue.add
    hookScenario.environment.ISTimedActionQueue.add = function(...)
        calls = calls + 1
        return original(...)
    end
    hookScenario.tick(hookPlayer)
    expect(calls == 1 and hookScenario.addCount() == 1, "live queue wrapper and original called once")
    expect(#hookScenario.queue.queue == 1 and hookScenario.queue.queue[1].kind == "reload"
        and hookScenario.queue.queue[1].gun == hookGun and hookScenario.auto.reloading == true,
        "live queue wrapper tracks the intended reload")
end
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

s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
gun.magazine = "Base.9mmClip"; player.equipped.bullets = true
gun.loadedMagazine = {
    getFullType = function() return "Base.9mmClip" end,
    getCurrentAmmoCount = function() return 5 end,
}
s.tick(player)
expect(s.reload.made == 1 and s.addCount() == 1 and s.queue.queue[1].gun == gun
    and s.queue.queue[1].character == player and s.auto.reloading,
    "string magazine type permits native reload")

s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
gun.failMagazine = true; s.tick(player)
expect(s.reload.made == 0 and s.addCount() == 0 and #s.queue.queue == 0
    and #s.diagnosticLines == 0,
    "throwing magazine type read fails closed without invoking native reload")

for _, tagRead in ipairs({"badEquipped", "badWorn"}) do
    s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
    player[tagRead] = true; s.tick(player)
    expect(s.reload.made == 0 and s.addCount() == 0 and #s.queue.queue == 0
        and #s.diagnosticLines == 1 and s.diagnosticLines[1]:find("reason=reload-preflight-unavailable", 1, true),
        "non-boolean tag read fails closed: " .. tagRead)
end

s = newScenario(); gun = s.makeGun({jammed=true}); player = s.makePlayer(gun)
player.worn.magazines = true; s.setAddMode("absorbed")
s.tick(player, 121)
expect(s.addCount() == 0 and not s.native.absorbed and not s.native.made,
    "preflight prevents Java-contained start failure")
s = newScenario(); gun = s.makeGun({jammed=true}); player = s.makePlayer(gun)
player.strap = {}; s.setAddMode("absorbed"); s.tick(player)
expect(s.addCount() == 1 and s.native.absorbed == 1 and s.auto.reloading,
    "Java-contained failure double accepts and retains an unprevented start")

for _, tag in ipairs({ "shells", "bullets", "magazines", "worn-magazines" }) do
    s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
    if tag == "worn-magazines" then player.worn.magazines = true else player.equipped[tag] = true end
    s.tick(player, 181)
    expect(s.reload.made == 0 and s.addCount() == 0 and not s.auto.reloading, "unsafe tag prevents reload: " .. tag)
    expect(#s.diagnosticLines == 1 and s.diagnosticLines[1]:find("reason=unsafe-native-reload", 1, true)
        and s.diagnosticLines[1]:find("action=reload", 1, true), "unsafe warning is rate limited")
    player.strap = {}; s.tick(player, 60)
    expect(s.reload.made == 1 and s.auto.reloading, "strap restores same weapon")
end
for _, tag in ipairs({"shells", "bullets", "magazines", "worn-magazines"}) do
    for _, safety in ipairs({"magazine", "strap"}) do
        s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
        if tag == "worn-magazines" then player.worn.magazines = true else player.equipped[tag] = true end
        if safety == "magazine" then
            gun.magazine = "Base.Magazine"
            s.giveLoadedSpare(gun)
        else player.strap = {} end
        s.tick(player)
        expect(s.reload.made == 1 and s.addCount() == 1 and s.auto.reloading,
            "safe " .. safety .. " with " .. tag .. "; reloads=" .. s.reload.made
                .. " adds=" .. s.addCount() .. " diagnostics=" .. table.concat(s.diagnosticLines, "|"))
    end
end
for _, safe in ipairs({ "magazine", "strap", "no-tags" }) do
    s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
    if safe == "magazine" then
        gun.magazine = "Base.Magazine"
        s.giveLoadedSpare(gun)
        player.equipped.shells = true
    elseif safe == "strap" then player.strap = {}; player.worn.magazines = true end
    s.tick(player)
    expect(s.reload.made == 1 and s.addCount() == 1 and s.queue.queue[1].gun == gun
        and s.queue.queue[1].character == player and s.auto.reloading, "safe reload: " .. safe)
end
for _, invalid in ipairs({"equipped", "worn", "slot-enum", "tag-enum"}) do
    s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
    if invalid == "equipped" then player.badEquipped = true
    elseif invalid == "worn" then player.badWorn = true
    elseif invalid == "slot-enum" then s.environment.ItemBodyLocation = nil
    else s.environment.ItemTag = nil end
    s.tick(player, 121)
    expect(s.reload.made == 0 and s.addCount() == 0 and #s.diagnosticLines == 1
        and s.diagnosticLines[1]:find("reason=reload-preflight-unavailable", 1, true)
        and not s.diagnosticLines[1]:find("reason=unsafe-native-reload", 1, true),
        "unavailable preflight " .. invalid)
end
s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
player.worn.magazines = true; s.tick(player, 121)
player.failSlot = true; s.tick(player, 120)
expect(#s.diagnosticLines == 2 and s.diagnosticLines[1]:find("reason=unsafe-native-reload", 1, true)
    and s.diagnosticLines[2]:find("reason=reload-preflight-unavailable", 1, true),
    "warning repeats only when reason changes")
for _, failure in ipairs({ "slot", "magazine", "equipped", "worn", "enum" }) do
    s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
    if failure == "slot" then player.failSlot = true
    elseif failure == "magazine" then gun.failMagazine = true
    elseif failure == "equipped" then player.failEquipped = true
    elseif failure == "worn" then player.failWorn = true
    else s.environment.ItemTag.RELOAD_FAST_SHELLS = nil end
    s.tick(player, 121)
    if failure == "magazine" then
        expect(s.reload.made == 0 and s.addCount() == 0 and #s.diagnosticLines == 0,
            "unreadable magazine type fails closed before reload preflight")
    else
        expect(s.reload.made == 0 and s.addCount() == 0 and #s.diagnosticLines == 1
            and s.diagnosticLines[1]:find("reason=reload-preflight-unavailable", 1, true),
            "failed preflight " .. failure)
    end
end
s = newScenario(); gun = s.makeGun({jammed=true}); player = s.makePlayer(gun); player.worn.magazines = true
s.tick(player, 121)
expect(s.addCount() == 0 and s.native.start == 0 and s.diagnosticLines[1]:find("action=rack", 1, true),
    "unsafe jam never starts rack")
for _, mode in ipairs({"before", "after"}) do
    s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
    s.setAddMode(mode)
    expect(pcall(s.update, player), "enqueue error contained")
    expect(#s.queue.queue == 0 and not s.auto.reloading, "failed action removed")
    s.tick(player, 181)
    expect(s.addCount() == 1, "exception quarantined across cooldowns")
    expect(s.diagnosticLines[#s.diagnosticLines]:find("reason=native-enqueue-failed", 1, true), "error logged")
    s.setAddMode(nil); player.weapon = s.makeGun(); s.tick(player)
    expect(s.addCount() == 2 and s.auto.reloading, "new weapon restores eligibility")
end
s = newScenario({follower=true}); gun = s.makeGun(); player = s.makePlayer(gun)
s.ammoLookup.Bullets9mm = {}; s.setAddMode("after"); s.tick(player)
expect(player.stopCount == 1 and #player.actions == 0 and player.jobDelta ~= 1
    and gun.jobDelta == 0, "engine action stopped and reload state reset")
expect(s.queue.current == s.follower() and s.follower().started and #s.queue.queue == 1
    and s.failedAction().stop ~= nil, "valid follower survives failed stop and begins")
expect(s.native.perform == 0 and s.native.complete == 0, "failed action was not completed")
expect(s.failedAction().stop == s.failedAction().originalStop, "raw stop restored after engine stop")
for _, mode in ipairs({"none", "foreign", "successor"}) do
    s = newScenario({engineMode = mode, follower = mode == "successor"})
    gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
    s.setAddMode("after")
    expect(pcall(s.update, player), "recovery callback returns: " .. mode)
    expect(not s.contains(s.failedAction()) and not s.auto.reloading, "failed Lua action removed: " .. mode)
    if mode == "none" then
        expect(player.stopCount == 0 and #player.actions == 0, "no engine entry is not stopped")
    elseif mode == "foreign" then
        expect(player.stopCount == 0 and #player.actions == 2 and player.actions[2].foreign,
            "foreign engine action preserved")
        expect(#s.diagnosticLines == 2 and s.diagnosticLines[1]:find("reason=native-enqueue-cleanup-failed", 1, true)
            and s.diagnosticLines[2]:find("reason=native-enqueue-failed", 1, true), "foreign cleanup failure logged separately")
    else
        expect(s.queue.current == s.follower() and not s.follower().started and #player.actions == 1
            and player.actions[1] == s.follower().action and player.stopCount == 0,
            "already started successor retained without restart")
    end
    expect(s.native.perform == 0 and s.native.complete == 0, "failed action never performs or completes")
end
s = newScenario(); gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
player.failStop = true; s.setAddMode("after")
expect(pcall(s.update, player), "failed engine cleanup does not escape")
expect(#s.queue.queue == 0 and s.queue.current == nil and s.failedAction().stop == s.failedAction().originalStop,
    "Lua queue repaired and stop restored despite engine failure")
expect(#s.diagnosticLines == 2 and s.diagnosticLines[1]:find("reason=native-enqueue-cleanup-failed", 1, true)
    and s.diagnosticLines[2]:find("reason=native-enqueue-failed", 1, true), "cleanup and native errors separately logged")
local badError = setmetatable({}, {__tostring = function() error("cannot format") end})
s = newScenario({errorObject=badError}); gun = s.makeGun(); player = s.makePlayer(gun)
s.ammoLookup.Bullets9mm = {}; s.setAddMode("after")
expect(pcall(s.update, player) and s.diagnosticLines[1]:find("<unprintable>", 1, true),
    "unprintable enqueue error uses fallback")
s = newScenario({failSink=true}); gun = s.makeGun(); player = s.makePlayer(gun)
s.ammoLookup.Bullets9mm = {}; player.failStop = true; s.setAddMode("after")
expect(pcall(s.update, player) and #s.queue.queue == 0 and not s.auto.reloading,
    "throwing diagnostics sink cannot rethrow or prevent queue repair")
for _, kind in ipairs({"reload", "rack"}) do
    s = newScenario(); gun = s.makeGun({jammed=kind == "rack"}); player = s.makePlayer(gun)
    s.ammoLookup.Bullets9mm = {}; gun.jobDelta = 0.8
    player.variables = {isLoading=true, WeaponReloadType="x", isRacking=true, isUnloading=true, RackAiming=true}
    s.setAddMode("after"); s.tick(player)
    expect(player.variables.isLoading == nil and player.variables.WeaponReloadType == nil,
        kind .. " clears loading variables")
    if kind == "reload" then expect(gun.jobDelta == 0, "reload job delta cleared")
    else expect(player.variables.isRacking == nil and player.variables.isUnloading == nil
        and player.variables.RackAiming == nil, "rack variables cleared") end
end
local vanillaRoot = os.getenv("MODELUS_VANILLA_LUA_DIR")
if vanillaRoot then
    s = newScenario({realQueue = vanillaRoot})
    gun = s.makeGun(); player = s.makePlayer(gun); s.ammoLookup.Bullets9mm = {}
    expect(pcall(s.update, player), "real queue failure does not escape")
    local realQueue = s.environment.ISTimedActionQueue.getTimedActionQueue(player)
    expect(#realQueue.queue == 0 and realQueue.current == nil, "real queue releases failed action")
    local started = false
    s.environment.ISTimedActionQueue.add({character = player, begin = function() started = true end})
    expect(started, "real queue can start subsequent action")
end

return assertions
