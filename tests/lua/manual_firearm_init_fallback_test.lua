local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function near(actual, expected, message)
    expect(type(actual) == "number" and math.abs(actual - expected) < 1e-9, message)
end
local function pack(...) return { n = select("#", ...), ... } end
local Loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()

do
    local file = assert(io.open("mods/modelus/common/media/lua/client/modelus-core/FirearmActionSafety.lua", "r"))
    local source = file:read("*a")
    file:close()
    local allowed = {
        getWornItem = { ["ItemBodyLocation.AMMO_STRAP"] = true },
        hasEquippedTag = { ["ItemTag.RELOAD_FAST_SHELLS"] = true, ["ItemTag.RELOAD_FAST_BULLETS"] = true, ["ItemTag.RELOAD_FAST_MAGAZINES"] = true },
        hasWornTag = { ["ItemTag.RELOAD_FAST_SHELLS"] = true, ["ItemTag.RELOAD_FAST_BULLETS"] = true, ["ItemTag.RELOAD_FAST_MAGAZINES"] = true },
        getPerkLevel = { ["Perks.Reloading"] = true },
        getMoodleLevel = { ["MoodleType.PANIC"] = true },
    }
    for method, permitted in pairs(allowed) do
        local count = 0
        for argument in source:gmatch(":" .. method .. "%s*%(([^%)]*)%)") do
            count = count + 1
            expect(permitted[argument:match("^%s*(.-)%s*$")], "inline typed argument for " .. method)
        end
        expect(count > 0, "typed calls found for " .. method)
    end
end

local function scenario(options)
    options = options or {}
    local env = setmetatable({}, { __index = _G })
    local logs, calls = {}, {}
    env.print = function(line) logs[#logs + 1] = line end
    env.getDebug = function() return true end
    env.require = function() end
    env.ItemBodyLocation = { AMMO_STRAP = {} }
    env.ItemTag = { RELOAD_FAST_SHELLS = {}, RELOAD_FAST_BULLETS = {}, RELOAD_FAST_MAGAZINES = {} }
    env.AmmoType = { SHOTGUN_SHELLS = { getItemKey = function() return "shell" end } }
    env.Perks = { Reloading = {} }
    env.MoodleType = { PANIC = {} }
    local bullet = { getItemKey = function() return "bullet" end }
    local gun = { ammo = bullet, current = 2, capacity = 6, clip = 9, magazine = nil }
    function gun:getAmmoType() return self.ammo end
    function gun:getMagazineType() return self.magazine end
    function gun:getMaxAmmo() return self.capacity end
    function gun:getCurrentAmmoCount() return self.current end
    local inventory = { reserve = 8 }
    function inventory:getItemCountRecurse(key) expect(key == "bullet" or key == "shell", "ammo key"); return self.reserve end
    function inventory:getSomeType(key, count)
        self.selected = count
        return { isEmpty = function() return count == 0 end }
    end
    local player = { equipped = {}, worn = {}, gun = gun, inventory = inventory, panicReads = 0 }
    function player:getPrimaryHandItem() if self.unreadable then error("unavailable") end; return self.gun end
    function player:getWornItem(location) expect(location == env.ItemBodyLocation.AMMO_STRAP, "typed location"); return self.strap end
    function player:hasEquippedTag(tag)
        expect(tag == env.ItemTag.RELOAD_FAST_SHELLS or tag == env.ItemTag.RELOAD_FAST_BULLETS or tag == env.ItemTag.RELOAD_FAST_MAGAZINES, "typed equipped tag")
        return self.equipped[tag] == true
    end
    function player:hasWornTag(tag)
        expect(tag == env.ItemTag.RELOAD_FAST_SHELLS or tag == env.ItemTag.RELOAD_FAST_BULLETS or tag == env.ItemTag.RELOAD_FAST_MAGAZINES, "typed worn tag")
        return self.worn[tag] == true
    end
    function player:getPerkLevel(perk) expect(perk == env.Perks.Reloading, "typed perk"); return 3 end
    function player:getMoodles()
        self.panicReads = self.panicReads + 1
        return { getMoodleLevel = function(_, moodle) expect(moodle == env.MoodleType.PANIC, "typed moodle"); return 2 end }
    end
    function player:getVehicle() return self.vehicle end
    function player:setVariable(name, value) expect(name == "ReloadSpeed", "speed variable"); self.speed = value end
    function player:getInventory() return self.inventory end
    env.getSpecificPlayer = function(index) expect(index == 0, "primary player"); return player end
    env.isMultiplayer = function() return options.multiplayer or false end
    env.getCore = function() return { getVersion = function() return options.version or "42.22.2 revision" end } end
    local function class()
        local c = {}
        c.__index = c
        function c:initVars(...)
            self.nativeCalls = (self.nativeCalls or 0) + 1
            self.nativeArgs = pack(...)
            self.nativeSpeed = 1.15
            return "native", nil, 17
        end
        return c
    end
    env.ISReloadWeaponAction, env.ISInsertMagazine, env.ISRackFirearm = class(), class(), class()
    local queue = {}
    function queue.add(...) calls[#calls + 1] = { method = "add", args = pack(...) }; return "accepted", nil, 5 end
    function queue.addAfter(...) calls[#calls + 1] = { method = "addAfter", args = pack(...) }; return "after", nil, 6 end
    env.ISTimedActionQueue = queue
    Loader.install(env, env.require)
    local safety = env.require("modelus-core/FirearmActionSafety")
    return { env = env, safety = safety, player = player, gun = gun, inventory = inventory,
        queue = queue, logs = logs, calls = calls }
end

local function action(s, class, player)
    return setmetatable({ character = player or s.player, gun = s.gun }, class)
end
local function install(s)
    expect(s.safety.installNativeReloadFallback(), "install eligible")
end

do
    local cases = {
        { name = "bullet mismatched equipped", equipped = "RELOAD_FAST_SHELLS", unsafe = true },
        { name = "shell worn magazine", shell = true, worn = "RELOAD_FAST_MAGAZINES", unsafe = true },
        { name = "no tags" },
        { name = "strap", strap = true, equipped = "RELOAD_FAST_SHELLS" },
        { name = "matching equipped", equipped = "RELOAD_FAST_BULLETS" },
        { name = "matching worn with outer gate", equipped = "RELOAD_FAST_SHELLS", worn = "RELOAD_FAST_BULLETS" },
        { name = "matching shell equipped", shell = true, equipped = "RELOAD_FAST_SHELLS" },
        { name = "matching shell worn with outer gate", shell = true, equipped = "RELOAD_FAST_BULLETS", worn = "RELOAD_FAST_SHELLS" },
        { name = "magazine", equipped = "RELOAD_FAST_SHELLS", magazine = true },
        { name = "shell precedence over magazine", equipped = "RELOAD_FAST_BULLETS", shell = true, magazine = true, unsafe = true },
        { name = "unavailable", equipped = "RELOAD_FAST_SHELLS", unreadable = true },
    }
    for _, c in ipairs(cases) do
        for _, kind in ipairs({ "reload", "insert", "rack" }) do
            local s = scenario()
            local e, p = s.env, s.player
            if c.equipped then p.equipped[e.ItemTag[c.equipped]] = true end
            if c.worn then p.worn[e.ItemTag[c.worn]] = true end
            if c.shell then s.gun.ammo = e.AmmoType.SHOTGUN_SHELLS end
            if c.magazine then s.gun.magazine = "mag" end
            if c.strap then p.strap = {} end
            p.unreadable = c.unreadable
            local class = kind == "reload" and e.ISReloadWeaponAction or kind == "insert" and e.ISInsertMagazine or e.ISRackFirearm
            local native = class.initVars
            install(s)
            local a = action(s, class)
            s.queue.add(a)
            local result = pack(a:initVars("arg", nil, 3))
            expect(class.initVars == native, c.name .. " native unchanged")
            if c.unsafe then
                expect(a.nativeCalls == nil and #s.logs == 1, c.name .. " fallback")
                expect(s.logs[1]:find("reason=missing%-ammo%-strap%-fallback action=" .. kind) ~= nil, "debug diagnostic")
                near(p.speed, kind == "rack" and 0.92 or 1.0, c.name .. " exact speed")
                expect(p.panicReads == (kind == "rack" and 0 or 1), "rack never reads panic")
                if kind == "reload" then
                    expect(a.ammoCount == 4 and s.inventory.selected == 4, "capacity cap")
                    expect(s.inventory.reserve == 8 and s.gun.current == 2 and s.gun.clip == 9, "fallback does not mutate ammunition")
                end
            else
                expect(a.nativeCalls == 1 and a.nativeSpeed == 1.15, c.name .. " native once with result intact")
                expect(result.n == 3 and result[1] == "native" and result[2] == nil and result[3] == 17, "native return arity")
                expect(a.nativeArgs.n == 3 and a.nativeArgs[1] == "arg" and a.nativeArgs[3] == 3, "native arguments")
                expect(#s.logs == 0, "no fallback diagnostic")
            end
        end
    end
end

do
    for _, driver in ipairs({ true, false }) do
        local s = scenario()
        local p, e = s.player, s.env
        p.equipped[e.ItemTag.RELOAD_FAST_SHELLS] = true
        p.vehicle = { getDriver = function() return driver and p or {} end }
        install(s)
        local a = action(s, e.ISReloadWeaponAction)
        s.queue.add(a)
        a:initVars()
        near(p.speed, driver and 0.8 or 1.0, "driver/passenger speed")
    end
    local s = scenario()
    s.player.equipped[s.env.ItemTag.RELOAD_FAST_SHELLS] = true
    s.inventory.reserve = 0
    install(s)
    local a = action(s, s.env.ISReloadWeaponAction)
    s.queue.add(a); a:initVars()
    expect(a.ammoCount == nil and a.bullets == nil, "empty reserve unchanged")
end

do
    local s = scenario()
    local e, q = s.env, s.queue
    local nativeAdd, nativeAfter = q.add, q.addAfter
    local originalReload = e.ISReloadWeaponAction.initVars
    install(s)
    local wrappedAdd, wrappedAfter = q.add, q.addAfter
    expect(s.safety.installNativeReloadFallback() and q.add == wrappedAdd and q.addAfter == wrappedAfter, "idempotent installation")
    expect(q.add ~= nativeAdd and q.addAfter ~= nativeAfter and e.ISReloadWeaponAction.initVars == originalReload, "only queue wrappers")
    local previous, a = {}, action(s, e.ISRackFirearm)
    local result = pack(q.addAfter(previous, a, "x", nil, 9))
    expect(result.n == 3 and result[1] == "after" and result[2] == nil and result[3] == 6, "addAfter return arity")
    local args = s.calls[1].args
    expect(args.n == 5 and args[1] == previous and args[2] == a and args[3] == "x" and args[5] == 9, "addAfter identity and arguments")
    local subclass = setmetatable({}, { __index = e.ISReloadWeaponAction }); subclass.__index = subclass
    local sub, other, foreign = action(s, subclass), {}, action(s, e.ISReloadWeaponAction, {})
    q.add(sub); q.add(other); q.add(foreign)
    expect(rawget(sub, "initVars") == nil and rawget(other, "initVars") == nil and rawget(foreign, "initVars") == nil, "unrelated instances unchanged")
    local own = action(s, e.ISReloadWeaponAction)
    own.initVars = function() end
    local ownInit = own.initVars
    q.add(own)
    expect(own.initVars == ownInit, "instance override preserved")
end

do
    for _, observer in ipairs({ false, true }) do
        for _, mode in ipairs({ "none", "nil", "multi" }) do
            local s = scenario()
            local seen, delegateCalls = {}, 0
            local function delegate(...)
                delegateCalls = delegateCalls + 1
                seen[#seen + 1] = pack(...)
                if mode == "nil" then return nil end
                if mode == "multi" then return "ok", nil, 42 end
            end
            local function observed(...)
                seen.observer = (seen.observer or 0) + 1
                return delegate(...)
            end
            s.queue.add, s.queue.addAfter = observer and observed or delegate, observer and observed or delegate
            install(s)
            local previous = {}
            local a = action(s, s.env.ISRackFirearm)
            local r = pack(s.queue.add(a, "v", nil, 7))
            local t = pack(s.queue.addAfter(previous, a, "w", nil, 8))
            local count = mode == "none" and 0 or mode == "nil" and 1 or 3
            expect(r.n == count and t.n == count, "wrapper exact return arity " .. mode)
            if mode == "multi" then expect(r[1] == "ok" and r[3] == 42 and t[3] == 42, "multi values") end
            expect(delegateCalls == 2 and (not observer or seen.observer == 2), "live delegate and observer called once")
            expect(seen[1].n == 4 and seen[1][1] == a and seen[1][4] == 7, "add arguments preserved")
            expect(seen[2].n == 5 and seen[2][1] == previous and seen[2][2] == a and seen[2][5] == 8, "addAfter arguments preserved")
        end
    end
    for _, unsafeAtStart in ipairs({ true, false }) do
        local s = scenario()
        local e, p = s.env, s.player
        local pending
        s.queue.add = function(a) pending = a; return "registered" end
        if not unsafeAtStart then p.equipped[e.ItemTag.RELOAD_FAST_SHELLS] = true end
        install(s)
        local a = action(s, e.ISReloadWeaponAction)
        expect(s.queue.add(a) == "registered" and pending == a and a.nativeCalls == nil, "deferred handle registered")
        p.equipped[e.ItemTag.RELOAD_FAST_SHELLS] = unsafeAtStart
        pending:initVars()
        expect((a.nativeCalls == nil) == unsafeAtStart, "deferred decision uses equipment at start")
    end
end

do
    for _, version in ipairs({ "42.22.3", "42.22.20", "142.22.2", "42.22.2-beta" }) do
        local s = scenario({ version = version })
        local add, after = s.queue.add, s.queue.addAfter
        expect(not s.safety.installNativeReloadFallback() and s.queue.add == add and s.queue.addAfter == after, "version rejected: " .. version)
    end
    local s = scenario({ multiplayer = true })
    expect(not s.safety.installNativeReloadFallback(), "multiplayer rejected")
    for _, missing in ipairs({ "add", "addAfter", "reload", "insert", "rack", "strap", "shell", "bullet", "magazine", "ammo", "perk", "panic", "mode", "core" }) do
        s = scenario()
        local e = s.env
        if missing == "add" or missing == "addAfter" then s.queue[missing] = nil
        elseif missing == "reload" then e.ISReloadWeaponAction.initVars = nil
        elseif missing == "insert" then e.ISInsertMagazine.initVars = nil
        elseif missing == "rack" then e.ISRackFirearm.initVars = nil
        elseif missing == "strap" then e.ItemBodyLocation.AMMO_STRAP = nil
        elseif missing == "shell" then e.ItemTag.RELOAD_FAST_SHELLS = nil
        elseif missing == "bullet" then e.ItemTag.RELOAD_FAST_BULLETS = nil
        elseif missing == "magazine" then e.ItemTag.RELOAD_FAST_MAGAZINES = nil
        elseif missing == "ammo" then e.AmmoType.SHOTGUN_SHELLS = nil
        elseif missing == "perk" then e.Perks.Reloading = nil
        elseif missing == "panic" then e.MoodleType.PANIC = nil
        elseif missing == "mode" then e.isMultiplayer = false
        elseif missing == "core" then e.getCore = false end
        local add, after = s.queue.add, s.queue.addAfter
        expect(not s.safety.installNativeReloadFallback() and s.queue.add == add and s.queue.addAfter == after, "missing prerequisite " .. missing)
    end
end

local vanilla = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not vanilla or vanilla == "" then
    print("SKIP manual firearm native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
else
    local function loadNative(s, path)
        local chunk = assert(loadfile(vanilla .. "/" .. path))
        setfenv(chunk, s.env)
        chunk()
    end
    local function nativeScenario(withFallback)
        local s = scenario()
        local e, p, gun, inv = s.env, s.player, s.gun, s.inventory
        local noop = function() end
        local event = { Add = noop }
        e.Events = { OnTick = event, OnPressReloadButton = event, OnPressRackButton = event,
            OnWeaponSwingHitPoint = event, OnPlayerAttackFinished = event }
        e.Hook = { Attack = event }
        for _, name in ipairs({ "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
            "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState" }) do
            e[name] = { instance = function() return {} end }
        end
        e.isClient, e.isServer, e.instanceof = function() return false end, function() return false end, function() return false end
        e.CharacterActionAnims = { Reload = "Reload" }
        e.getText = function(x) return x end
        e.ISLogSystem = { logAction = noop }
        e.ISInventoryPaneContextMenu = { transferBullets = function() return inv.reserve end }
        e.ZombRand = function() return 0 end
        e.addXp = function(_, perk, amount) expect(perk == e.Perks.Reloading, "native XP perk"); p.xp = (p.xp or 0) + amount end
        e.sendRemoveItemFromContainer, e.syncHandWeaponFields = noop, noop
        local engine = { handles = {}, startErrors = 0, frameErrors = 0, forcedCleanup = 0 }
        e.LuaTimedActionNew = { new = function(a)
            local h = { lua = a }
            function h:setOverrideHandModelsObject() end
            function h:setAnimVariable() end
            function h:setActionAnim() end
            function h:getJobDelta() return 0 end
            function h:isStarted() return true end
            function h:forceComplete() self.done = true end
            function h:forceStop() error("unexpected force stop") end
            return h
        end }
        function p:setTimedActionToRetrigger() end
        function p:setIsFarming() end
        function p:StartAction(h)
            engine.handles[#engine.handles + 1] = h
            local ok = pcall(h.lua.start, h.lua)
            if not ok then engine.startErrors = engine.startErrors + 1 end
        end
        function p:reportEvent() end
        function p:clearVariable() end
        function p:isAiming() return false end
        function p:playSound(sound) self.sound = sound end
        function p:removeFromHands() end
        function gun:getWeaponReloadType() return "handgun" end
        function gun:setJobType() end
        function gun:setJobDelta() end
        function gun:getSpentRoundCount() return 0 end
        function gun:isSpentRoundChambered() return false end
        function gun:isJammed() return false end
        function gun:getAmmoPerShoot() return 1 end
        function gun:haveChamber() return true end
        function gun:isRoundChambered() return self.chambered or false end
        function gun:setRoundChambered(v) self.chambered = v end
        function gun:setJammed() end
        function gun:getJamGunChance() return 0 end
        function gun:setCurrentAmmoCount(v) self.current = v end
        function gun:getInsertAmmoSound() return "load-sound" end
        function gun:getInsertAmmoStopSound() return nil end
        function gun:needToBeClosedOnceReload() return false end
        function gun:isInsertAllBulletsReload() return false end
        function gun:setContainsClip(v) self.containsClip = v end
        function gun:isContainsClip() return self.containsClip or false end
        function inv:Remove() self.reserve = self.reserve - 1 end
        function inv:contains() return true end
        function inv:getSomeType(_, count)
            local list = { size = count }
            function list:isEmpty() return self.size == 0 end
            function list:get() return {} end
            function list:remove() self.size = self.size - 1 end
            return list
        end
        loadNative(s, "shared/ISBaseObject.lua")
        loadNative(s, "shared/TimedActions/ISBaseTimedAction.lua")
        loadNative(s, "client/TimedActions/ISTimedActionQueue.lua")
        loadNative(s, "shared/TimedActions/ISReloadWeaponAction.lua")
        loadNative(s, "shared/TimedActions/ISInsertMagazine.lua")
        loadNative(s, "shared/TimedActions/ISRackFirearm.lua")
        local nativeAdd = e.ISTimedActionQueue.add
        e.ISTimedActionQueue.add = function(...)
            local result = pack(nativeAdd(...))
            engine.lastAccepted = result[1]
            return (unpack or table.unpack)(result, 1, result.n)
        end
        local nativeReset = e.ISTimedActionQueue.resetQueue
        e.ISTimedActionQueue.resetQueue = function(...)
            engine.forcedCleanup = engine.forcedCleanup + 1
            return nativeReset(...)
        end
        local nativeClear = e.ISTimedActionQueue.clear
        e.ISTimedActionQueue.clear = function(...)
            engine.forcedCleanup = engine.forcedCleanup + 1
            return nativeClear(...)
        end
        p.equipped[e.ItemTag.RELOAD_FAST_SHELLS] = true
        if withFallback then install(s) end
        function engine:frame()
            local h = self.handles[1]
            local ok = pcall(h.lua.update, h.lua)
            if not ok then self.frameErrors = self.frameErrors + 1 end
        end
        function engine:complete()
            local h = table.remove(self.handles, 1)
            expect(h.done, "native completion requested")
            h.lua:perform()
        end
        s.engine = engine
        return s
    end
    local radial = assert(io.open(vanilla .. "/client/ISUI/ISFirearmRadialMenu.lua", "r"))
    local radialSource = radial:read("*a"); radial:close()
    expect(radialSource:find("ISReloadWeaponAction.BeginAutomaticReload", 1, true), "radial uses native reload entry")
    local boundaries = {
        ["shared/TimedActions/ISReloadWeaponAction.lua"] = {
            "function ISReloadWeaponAction:initVars()", "strap:getClothingItemName()",
            "function ISReloadWeaponAction:loadAmmo()", "ISTimedActionQueue.addAfter(self, ISRackFirearm:new(self.character, self.gun))",
        },
        ["shared/TimedActions/ISInsertMagazine.lua"] = { "function ISInsertMagazine:initVars()", "function ISInsertMagazine:loadAmmo()" },
        ["shared/TimedActions/ISRackFirearm.lua"] = { "function ISRackFirearm:initVars()", "function ISRackFirearm:rackBullet()" },
        ["client/TimedActions/ISTimedActionQueue.lua"] = { "ISTimedActionQueue.add = function(action)", "ISTimedActionQueue.addAfter = function(previousAction, action)" },
    }
    for path, fragments in pairs(boundaries) do
        local file = assert(io.open(vanilla .. "/" .. path, "r"))
        local source = file:read("*a"); file:close()
        for _, fragment in ipairs(fragments) do
            expect(source:find(fragment, 1, true), "expected B42.22.2 boundary: " .. fragment)
        end
    end
    do
        local s = nativeScenario(false)
        local e, p = s.env, s.player
        e.ISReloadWeaponAction.BeginAutomaticReload(p, s.gun)
        local q = e.ISTimedActionQueue.getTimedActionQueue(p)
        local a = q.current
        expect(s.engine.lastAccepted == q and a ~= nil and #q.queue == 1 and #s.engine.handles == 1, "negative accepted queue")
        expect(s.engine.startErrors == 1 and a.ammoCount == nil, "negative internally caught start error")
        s.engine:frame(); s.engine:frame()
        expect(s.engine.frameErrors == 2 and q.current == a and q.queue[1] == a, "negative accepted action remains stuck with repeated native frame errors")
    end
    do
        local s = nativeScenario(true)
        s.player.equipped[s.env.ItemTag.RELOAD_FAST_BULLETS] = true
        s.env.ISReloadWeaponAction.BeginAutomaticReload(s.player, s.gun)
        expect(s.engine.startErrors == 0 and #s.logs == 0, "matching tag delegates to native")
        near(s.player.speed, 1.15, "matching tag retains actual native bonus")
    end
    do
        local s = nativeScenario(true)
        local e, p, gun = s.env, s.player, s.gun
        gun.capacity, gun.current, s.inventory.reserve = 1, 0, 1
        e.ISReloadWeaponAction.BeginAutomaticReload(p, gun)
        local q = e.ISTimedActionQueue.getTimedActionQueue(p)
        local a = q.current
        local followerClass = e.ISBaseTimedAction:derive("Follower")
        function followerClass:start() self.starts = (self.starts or 0) + 1 end
        function followerClass:perform() e.ISBaseTimedAction.perform(self) end
        local follower = followerClass:new(p)
        e.ISTimedActionQueue.add(follower)
        expect(a.ammoCount == 1 and s.engine.startErrors == 0, "fallback initializes ammo before frame")
        s.engine:frame()
        expect(s.engine.frameErrors == 0, "fallback native frame succeeds")
        a:animEvent("playReloadSound", "load")
        a:animEvent("loadFinished")
        expect(p.sound == "load-sound" and p.xp == 4, "native sound and deterministic XP")
        expect(gun.current == 1 and s.inventory.reserve == 0, "native one round transfer")
        expect(#q.queue == 3 and getmetatable(q.queue[2]) == e.ISRackFirearm and q.queue[3] == follower, "native rack inserted before follower")
        s.engine:complete()
        local rack = q.current
        expect(rack == q.queue[1] and s.engine.startErrors == 0, "rack starts")
        rack:animEvent("rackBullet")
        expect(gun.chambered and gun.current == 0, "native rack chambers round")
        rack:animEvent("rackingFinished")
        s.engine:complete()
        expect(q.current == follower and follower.starts == 1 and s.engine.startErrors == 0, "follower starts exactly once")
        follower.action:forceComplete()
        s.engine:complete()
        expect(#q.queue == 0 and q.current == nil and #s.engine.handles == 0 and s.engine.forcedCleanup == 0, "both queues empty without forced cleanup")
    end
    do
        local s = nativeScenario(true)
        local e, p, gun = s.env, s.player, s.gun
        local mag = { rounds = 3 }
        function mag:getCurrentAmmoCount() return self.rounds end
        function mag:setJobDelta() end
        local a = e.ISInsertMagazine:new(p, gun, mag)
        local q = e.ISTimedActionQueue.add(a)
        expect(q.current == a and s.engine.startErrors == 0, "native direct insert starts")
        a:animEvent("playReloadSound", "load")
        a:animEvent("loadFinished")
        expect(gun.current == 3 and gun.containsClip and mag.rounds == 3, "native insert clip and magazine counts")
        expect(p.xp == 4 and p.sound == "load-sound", "native insert XP and sound")
        expect(getmetatable(q.queue[2]) == e.ISRackFirearm, "native insert schedules rack")
        s.engine:complete()
        q.current:animEvent("rackBullet")
        q.current:animEvent("rackingFinished")
        s.engine:complete()
        expect(gun.chambered and gun.current == 2 and q.current == nil and #q.queue == 0 and #s.engine.handles == 0, "insert rack completes normally")
    end
    do
        local s = nativeScenario(true)
        local e, p, gun = s.env, s.player, s.gun
        function gun:haveChamber() return false end
        e.instanceItem = function(key) return { key = key } end
        e.sendAddItemToContainer = function() end
        function s.inventory:AddItem(item) self.returned = item end
        local rack = e.ISRackFirearm:new(p, gun)
        local q = e.ISTimedActionQueue.add(rack)
        expect(q.current == rack and s.engine.startErrors == 0, "native unload rack starts")
        rack:animEvent("unloadFinished")
        expect(gun.current == 1 and s.inventory.returned.key == "bullet", "native unload returns one loose round")
        s.engine:complete()
        expect(q.current == nil and #q.queue == 0 and #s.engine.handles == 0, "native unload releases both queues")
    end
end
return assertions
