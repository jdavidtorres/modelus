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
    env.getDebug = function() return false end
    env.require = function() end
    env.rawget = function(tableValue, key)
        local value = rawget(tableValue, key)
        if value ~= nil then return value end
        local meta = getmetatable(tableValue)
        if type(meta) == "table" then return env.rawget(meta, key) end
    end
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
    env.ISEjectMagazine, env.ISLoadBulletsInMagazine = class(), class()
    env.ISUnloadBulletsFromFirearm, env.ISUnloadBulletsFromMagazine = class(), class()
    local queue = {}
    function queue.add(...) calls[#calls + 1] = { method = "add", args = pack(...) }; return "accepted", nil, 5 end
    function queue.addAfter(...) calls[#calls + 1] = { method = "addAfter", args = pack(...) }; return "after", nil, 6 end
    env.ISTimedActionQueue = queue
    local events = { OnGameStart = { handlers = {} }, OnPlayerUpdate = { handlers = {} } }
    for _, event in pairs(events) do event.Add = function(fn) event.handlers[#event.handlers + 1] = fn end end
    env.Events = events
    if options.setup then options.setup(env, queue, events) end
    Loader.install(env, env.require)
    local fileFirst
    if options.fileFirst then
        local chunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/FirearmActionSafety.lua"))
        setfenv(chunk, env)
        fileFirst = chunk()
    end
    local safety = not options.deferBoot and env.require("modelus-core/FirearmActionSafety") or nil
    if fileFirst then expect(fileFirst == safety, "file-first and require return singleton") end
    return { env = env, safety = safety, player = player, gun = gun, inventory = inventory,
        queue = queue, logs = logs, calls = calls, events = events }
end

do
    for _, firstFile in ipairs({ true, false }) do
        local s = scenario({ fileFirst = firstFile })
        local e = s.env
        local add, after = s.queue.add, s.queue.addAfter
        local chunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/FirearmActionSafety.lua"))
        setfenv(chunk, e)
        local first, second
        if firstFile then first, second = chunk(), e.require("modelus-core/FirearmActionSafety")
        else first, second = e.require("modelus-core/FirearmActionSafety"), chunk() end
        expect(first == s.safety and second == first, "duplicate evaluation singleton")
        expect(s.queue.add == add and s.queue.addAfter == after, "duplicate evaluation preserves hooks")
        expect(#s.events.OnGameStart.handlers == 1 and #s.events.OnPlayerUpdate.handlers == 1, "single event handlers")
    end
    local cases = {
        { "isMultiplayer", "missing", function(e) e.isMultiplayer = nil end },
        { "isMultiplayer", "not-callable", function(e) e.isMultiplayer = false end },
        { "isMultiplayer", "call-error", function(e) e.isMultiplayer = function() error("mode") end end },
        { "isMultiplayer", "invalid-result", function(e) e.isMultiplayer = function() return "false" end end },
        { "isMultiplayer", "unsupported", function(e) e.isMultiplayer = function() return true end end },
        { "getCore", "missing", function(e) e.getCore = nil end },
        { "getCore", "not-callable", function(e) e.getCore = false end },
        { "getCore", "call-error", function(e) e.getCore = function() error("core") end end },
        { "getCore", "invalid-result", function(e) e.getCore = function() end end },
        { "getCore():getVersion", "missing", function(e) e.getCore = function() return {} end end },
        { "getCore():getVersion", "not-callable", function(e) e.getCore = function() return {getVersion = false} end end },
        { "getCore():getVersion", "call-error", function(e) e.getCore = function() return {getVersion = function() error("version") end} end end },
        { "getCore():getVersion", "invalid-result", function(e) e.getCore = function() return {getVersion = function() return 1 end} end end },
        { "version-token", "unsupported", function(e) e.getCore = function() return {getVersion = function() return "42.22.20" end} end end },
        { "version-token", "unsupported", function(e) e.getCore = function() return {getVersion = function() return "42.22.2x" end} end end },
        { "version-token", "unsupported", function(e) e.getCore = function() return {getVersion = function() return "42.21" end} end end },
        { "ISTimedActionQueue", "missing", function(e) e.ISTimedActionQueue = nil end },
        { "ISTimedActionQueue", "wrong-type", function(e) e.ISTimedActionQueue = false end },
        { "ISTimedActionQueue.add", "wrong-type", function(_, q) q.add = false end },
        { "ISTimedActionQueue.addAfter", "wrong-type", function(_, q) q.addAfter = false end },
    }
    for _, case in ipairs(cases) do
        local originalMode, originalCore, originalAdd, originalAfter
        local s = scenario({ setup = function(e, q)
            originalMode, originalCore, originalAdd, originalAfter = e.isMultiplayer, e.getCore, q.add, q.addAfter
            case[3](e, q)
        end })
        local line = s.logs[#s.logs]
        expect(line:find("phase=module-load", 1, true) and line:find("term=" .. case[1], 1, true)
            and line:find("reason=" .. case[2], 1, true), "guard diagnostic " .. case[1] .. " " .. case[2])
        expect((s.queue.add == originalAdd or (case[1] == "ISTimedActionQueue.add" and s.queue.add == false))
            and (s.queue.addAfter == originalAfter or (case[1] == "ISTimedActionQueue.addAfter" and s.queue.addAfter == false)),
            "failed guard writes neither hook")
        s.env.isMultiplayer, s.env.getCore, s.env.ISTimedActionQueue = originalMode, originalCore, s.queue
        s.queue.add, s.queue.addAfter = originalAdd, originalAfter
        s.events.OnGameStart.handlers[1]()
        expect(s.queue.add ~= originalAdd and s.queue.addAfter ~= originalAfter, "game-start retry installs")
    end
    local restoreMode, originalAdd
    local s = scenario({ setup = function(e, q)
        restoreMode, originalAdd = e.isMultiplayer, q.add
        e.isMultiplayer = function() return true end
    end })
    s.events.OnGameStart.handlers[1]()
    local count = #s.logs
    s.env.isMultiplayer = restoreMode
    s.events.OnPlayerUpdate.handlers[1]({})
    expect(s.queue.add == originalAdd and #s.logs == count, "nonlocal update ignored")
    s.events.OnPlayerUpdate.handlers[1](s.player)
    expect(s.queue.add ~= originalAdd and s.logs[#s.logs]:find("phase=first-player-update result=installed", 1, true), "local update retries")
    count = #s.logs
    for _ = 1, 10 do s.events.OnPlayerUpdate.handlers[1](s.player) end
    expect(#s.logs == count, "later updates silent")
    s.events.OnGameStart.handlers[1]()
    expect(s.logs[#s.logs]:find("result=already-installed", 1, true), "next world does not rewrap")
    count = #s.logs
    s.events.OnPlayerUpdate.handlers[1](s.player)
    expect(#s.logs == count, "installed first update silent")
    local nextQueue = { add = function() end, addAfter = function() end }
    local nextAdd = nextQueue.add
    s.env.ISTimedActionQueue = nextQueue
    s.env.isMultiplayer = function() return true end
    s.events.OnGameStart.handlers[1]()
    s.env.isMultiplayer = restoreMode
    s.events.OnPlayerUpdate.handlers[1](s.player)
    expect(nextQueue.add ~= nextAdd, "next world rearms local retry for new queue")

    local oldClasses = {}
    local names = { "ISReloadWeaponAction", "ISInsertMagazine", "ISRackFirearm", "ISEjectMagazine",
        "ISLoadBulletsInMagazine", "ISUnloadBulletsFromFirearm", "ISUnloadBulletsFromMagazine" }
    s = scenario({ setup = function(e)
        for _, name in ipairs(names) do oldClasses[name], e[name] = e[name], nil end
    end })
    local wrapped = s.queue.add
    expect(s.logs[#s.logs]:find("phase=module-load result=installed", 1, true), "classes not needed for install")
    for _, name in ipairs(names) do s.env[name] = oldClasses[name] end
    local a = setmetatable({ character = s.player, gun = s.gun }, s.env.ISRackFirearm)
    s.queue.add(a)
    expect(type(rawget(a, "initVars")) == "function" and s.queue.add == wrapped, "restored class protected without reinstall")
    s.env.isMultiplayer = function() return true end
    local b = setmetatable({ character = s.player, gun = s.gun }, s.env.ISRackFirearm)
    s.queue.add(b)
    expect(rawget(b, "initVars") == nil, "mode change delegates without decoration")

    for _, eventName in ipairs({ "OnGameStart", "OnPlayerUpdate" }) do
        s = scenario({ setup = function(_, _, events) events[eventName].Add = nil end })
        local found = false
        for _, line in ipairs(s.logs) do
            if line:find("term=Events." .. eventName .. ".Add", 1, true) then found = true end
        end
        expect(found, "missing event wiring diagnostic " .. eventName)
    end
    s = scenario({ setup = function(e) e.ItemTag.RELOAD_FAST_BULLETS = nil end })
    s.events.OnGameStart.handlers[1]()
    local found = false
    for _, line in ipairs(s.logs) do
        if line:find("check=legacy-0.18.5 result=blocked term=ItemTag.RELOAD_FAST_BULLETS", 1, true) then found = true end
    end
    expect(found and s.logs[#s.logs]:find("result=already-installed", 1, true), "legacy audit does not block hooks")
    s = scenario()
    s.events.OnGameStart.handlers[1]()
    found = false
    for _, line in ipairs(s.logs) do
        if line:find("check=legacy-0.18.5 result=eligible", 1, true) then found = true end
    end
    expect(found, "healthy legacy audit reports eligibility")
    for _, name in ipairs({ "ISReloadWeaponAction", "ISInsertMagazine", "ISRackFirearm" }) do
        for _, kind in ipairs({ "missing", "wrong-type", "method" }) do
            s = scenario({ setup = function(e)
                if kind == "missing" then e[name] = nil
                elseif kind == "wrong-type" then e[name] = false
                else e[name].initVars = false end
            end })
            s.events.OnGameStart.handlers[1]()
            local term = name .. (kind == "method" and ".initVars" or "")
            found = false
            for _, line in ipairs(s.logs) do
                if line:find("check=legacy-0.18.5 result=blocked term=" .. term .. " ", 1, true) then found = true end
            end
            expect(found and s.logs[#s.logs]:find("result=already-installed", 1, true), "legacy class audit " .. term)
        end
    end
    for _, field in ipairs({
        { "ItemBodyLocation", "AMMO_STRAP" }, { "ItemTag", "RELOAD_FAST_SHELLS" },
        { "ItemTag", "RELOAD_FAST_BULLETS" }, { "ItemTag", "RELOAD_FAST_MAGAZINES" },
        { "AmmoType", "SHOTGUN_SHELLS" }, { "Perks", "Reloading" }, { "MoodleType", "PANIC" },
    }) do
        for _, parentMissing in ipairs({ false, true }) do
            s = scenario({ setup = function(e)
                if parentMissing then e[field[1]] = nil else e[field[1]][field[2]] = nil end
            end })
            s.events.OnGameStart.handlers[1]()
            local key = parentMissing and field[1] == "ItemTag" and "RELOAD_FAST_SHELLS" or field[2]
            local term = field[1] .. "." .. key
            found = false
            for _, line in ipairs(s.logs) do
                if line:find("check=legacy-0.18.5 result=blocked term=" .. term .. " ", 1, true) then found = true end
            end
            expect(found and s.logs[#s.logs]:find("result=already-installed", 1, true), "legacy field audit " .. term)
        end
    end
end

local function action(s, class, player)
    return setmetatable({ character = player or s.player, gun = s.gun }, class)
end
local function install(s)
    expect(s.safety.installNativeReloadFallback(), "install eligible")
    for i = #s.logs, 1, -1 do s.logs[i] = nil end
end

do
    local names = { "ISReloadWeaponAction", "ISInsertMagazine", "ISRackFirearm", "ISEjectMagazine",
        "ISLoadBulletsInMagazine", "ISUnloadBulletsFromFirearm", "ISUnloadBulletsFromMagazine" }
    local function count(logs, text)
        local n = 0
        for _, line in ipairs(logs) do if line:find(text, 1, true) then n = n + 1 end end
        return n
    end
    for _, name in ipairs(names) do
        local s = scenario()
        s.player.equipped[s.env.ItemTag.RELOAD_FAST_SHELLS] = true
        for world = 1, 2 do
            s.events.OnGameStart.handlers[1]()
            for _ = 1, 4 do
                local a = action(s, s.env[name])
                s.queue.add(a); s.queue.add(a); a:initVars()
                expect(a.nativeCalls == nil, "unsafe instance uses fallback")
            end
            expect(count(s.logs, "phase=decorate result=decorated action=" .. name) == world, "bounded decoration per world " .. name)
            expect(count(s.logs, "phase=init result=fallback-applied reason=missing-ammo-strap-fallback action=" .. name) == world, "bounded init per world " .. name)
            local before = #s.logs
            for _ = 1, 5 do s.events.OnPlayerUpdate.handlers[1](s.player) end
            expect(#s.logs == before, "updates don't repeat audit or install diagnostics")
            expect(count(s.logs, "check=legacy-0.18.5 result=eligible") == world, "one audit per world")
            expect(count(s.logs, "phase=game-start result=already-installed") == world, "one start install result per world")
        end
    end
    for _, fault in ipairs({ "read", "prerequisite" }) do
      for _, name in ipairs(names) do
        local s = scenario()
        s.player.equipped[s.env.ItemTag.RELOAD_FAST_SHELLS] = true
        if fault == "read" then s.player.unreadable = true else s.env.Perks.Reloading = nil end
        local term = fault == "read" and "getPrimaryHandItem" or "Perks.Reloading"
        for world = 1, 2 do
            s.events.OnGameStart.handlers[1]()
            for _ = 1, 4 do
                local a = action(s, s.env[name])
                s.queue.add(a)
                local result = pack(a:initVars("native"))
                expect(a.nativeCalls == 1 and result.n == 3 and result[1] == "native", "unknown delegates exactly once")
            end
            expect(count(s.logs, "phase=init result=blocked action=" .. name .. " term=" .. term) == world, "bounded warning per class and term")
        end
      end
    end
    local s = scenario()
    local a = action(s, s.env.ISRackFirearm)
    s.queue.add(a)
    local before = #s.logs
    for _ = 1, 3 do a:initVars() end
    expect(a.nativeCalls == 3 and #s.logs == before, "safe initializations delegate silently after decoration")
    s.env.print = function() error("sink unavailable") end
    s.player.equipped[s.env.ItemTag.RELOAD_FAST_SHELLS] = true
    local b = action(s, s.env.ISInsertMagazine)
    expect(pcall(function() s.events.OnGameStart.handlers[1](); s.queue.add(b); b:initVars() end)
        and b.nativeCalls == nil, "throwing diagnostics sink doesn't interrupt fallback")
    for _, term in ipairs({ "getCore():getVersion", "ISTimedActionQueue.add", "ISTimedActionQueue.addAfter" }) do
        local original, s2
        s2 = scenario({ setup = function(e, q)
            if term == "getCore():getVersion" then
                original = e.getCore
                e.getCore = function() return setmetatable({}, { __index = function() error("lookup") end }) end
            else
                local key = term:match("%.([^%.]+)$")
                original, q[key] = q[key], nil
                setmetatable(q, { __index = function(_, name) if name == key then error("lookup") end end })
            end
        end })
        expect(s2.logs[#s2.logs]:find("term=" .. term .. " reason=lookup-error", 1, true), "lookup error exact term")
        if term == "getCore():getVersion" then s2.env.getCore = original
        else
            setmetatable(s2.queue, nil)
            s2.queue[term:match("%.([^%.]+)$")] = original
        end
        s2.events.OnGameStart.handlers[1]()
        expect(s2.logs[#s2.logs]:find("phase=game-start result=installed", 1, true), "lookup retry installs")
    end
    for _, term in ipairs({ "ISReloadWeaponAction.initVars", "ItemBodyLocation.AMMO_STRAP" }) do
        local s2 = scenario({ setup = function(e)
            if term == "ISReloadWeaponAction.initVars" then
                e.ISReloadWeaponAction.initVars = nil
                setmetatable(e.ISReloadWeaponAction, { __index = function() error("lookup") end })
            else
                e.ItemBodyLocation = setmetatable({}, { __index = function() error("lookup") end })
            end
        end })
        s2.events.OnGameStart.handlers[1]()
        expect(count(s2.logs, "check=legacy-0.18.5 result=blocked term=" .. term .. " reason=lookup-error") == 1,
            "legacy lookup error exact term")
        expect(s2.logs[#s2.logs]:find("result=already-installed", 1, true), "legacy lookup failure doesn't block hooks")
    end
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
        { name = "no primary", noPrimary = true, equipped = "RELOAD_FAST_SHELLS" },
    }
    for _, c in ipairs(cases) do
        for _, kind in ipairs({ "ISReloadWeaponAction", "ISInsertMagazine", "ISRackFirearm", "ISEjectMagazine",
                "ISLoadBulletsInMagazine", "ISUnloadBulletsFromFirearm", "ISUnloadBulletsFromMagazine" }) do
            local s = scenario()
            local e, p = s.env, s.player
            if c.equipped then p.equipped[e.ItemTag[c.equipped]] = true end
            if c.worn then p.worn[e.ItemTag[c.worn]] = true end
            if c.shell then s.gun.ammo = e.AmmoType.SHOTGUN_SHELLS end
            if c.magazine then s.gun.magazine = "mag" end
            if c.strap then p.strap = {} end
            p.unreadable = c.unreadable
            if c.noPrimary then p.gun = nil end
            local class = e[kind]
            if kind ~= "ISReloadWeaponAction" then
                p.inventory = setmetatable({}, { __index = function() error("speed-only inventory access") end })
            end
            local native = class.initVars
            install(s)
            local a = action(s, class)
            s.queue.add(a)
            local result = pack(a:initVars("arg", nil, 3))
            expect(class.initVars == native, c.name .. " native unchanged")
            if c.unsafe then
                expect(a.nativeCalls == nil and #s.logs == 2, c.name .. " fallback")
                expect(s.logs[1]:find("phase=decorate result=decorated action=" .. kind, 1, true) ~= nil, "decorate diagnostic")
                expect(s.logs[2]:find("phase=init result=fallback-applied reason=missing-ammo-strap-fallback action=" .. kind, 1, true) ~= nil, "fallback diagnostic")
                near(p.speed, kind == "ISRackFirearm" and 0.92 or 1.0, c.name .. " exact speed")
                expect(p.panicReads == (kind == "ISRackFirearm" and 0 or 1), "rack never reads panic")
                if kind == "ISReloadWeaponAction" then
                    expect(a.ammoCount == 4 and s.inventory.selected == 4, "capacity cap")
                    expect(s.inventory.reserve == 8 and s.gun.current == 2 and s.gun.clip == 9, "fallback does not mutate ammunition")
                end
            else
                expect(a.nativeCalls == 1 and a.nativeSpeed == 1.15, c.name .. " native once with result intact")
                expect(result.n == 3 and result[1] == "native" and result[2] == nil and result[3] == 17, "native return arity")
                expect(a.nativeArgs.n == 3 and a.nativeArgs[1] == "arg" and a.nativeArgs[3] == 3, "native arguments")
                expect(#s.logs == (c.unreadable and 2 or 1), "only decoration and bounded read warning")
                if c.unreadable then expect(s.logs[2]:find("term=getPrimaryHandItem", 1, true), "unknown read warning") end
            end
        end
    end
end

do
    local s = scenario()
    local e = s.env
    install(s)
    s.player.equipped[e.ItemTag.RELOAD_FAST_SHELLS] = true
    e.Perks.Reloading = nil
    for _ = 1, 2 do
        local a = action(s, e.ISInsertMagazine)
        s.queue.add(a)
        local result = pack(a:initVars("preserved"))
        expect(a.nativeCalls == 1 and result.n == 3 and result[1] == "native", "missing perk delegates once")
    end
    expect(#s.logs == 2 and s.logs[2]:find("term=Perks.Reloading", 1, true), "missing perk warning bounded by class and term")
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
    local nativeAdd, nativeAfter = function(...) s.calls[#s.calls + 1] = { method = "add", args = pack(...) }; return "accepted", nil, 5 end,
        function(...) s.calls[#s.calls + 1] = { method = "addAfter", args = pack(...) }; return "after", nil, 6 end
    q = { add = nativeAdd, addAfter = nativeAfter }
    s.queue, e.ISTimedActionQueue = q, q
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
    local inherited = action(s, e.ISReloadWeaponAction)
    expect(e.rawget(inherited, "initVars") == originalReload, "Kahlua rawget recurses into class")
    local ownFound = false
    for key in pairs(inherited) do if key == "initVars" then ownFound = true end end
    expect(not ownFound, "Kahlua pairs enumerates own slots only")
    expect(e.rawget(inherited, "initVars") ~= nil, "0.18.5 negative control rejects inherited instance")
    q.add(inherited)
    local decorated = rawget(inherited, "initVars")
    expect(type(decorated) == "function" and decorated ~= originalReload, "inherited instance decorated")
    q.add(inherited)
    expect(rawget(inherited, "initVars") == decorated, "repeat submission idempotent")
    for _, override in ipairs({ false, originalReload }) do
        local explicit = action(s, e.ISReloadWeaponAction)
        explicit.initVars = override
        q.add(explicit)
        expect(rawget(explicit, "initVars") == override, "explicit override retained")
    end
end

do
    local s = scenario()
    local e = s.env
    local expected = e.ISReloadWeaponAction
    expected.Type = "ISReloadWeaponAction"
    local subclass = setmetatable({ Type = "CustomReloadAction" }, expected)
    subclass.__index = subclass
    local instance = action(s, subclass)
    local priorCalls, priorLogs = #s.calls, #s.logs
    expect(getmetatable(instance) == subclass and getmetatable(subclass) == expected,
        "derived action has actual native-class ancestry")
    s.queue.add(instance)
    expect(#s.calls == priorCalls + 1 and s.calls[#s.calls].args[1] == instance,
        "subclass queue delegate called once")
    expect(rawget(instance, "initVars") == nil, "actual subclass is never decorated")
    local result = pack(instance:initVars("subclass"))
    expect(instance.nativeCalls == 1 and result.n == 3 and result[1] == "native",
        "subclass invokes inherited native initializer once")
    expect(#s.logs == priorLogs + 1 and s.logs[#s.logs]:find(
        "[WARN] phase=decorate result=blocked action=ISReloadWeaponAction term=class-derived", 1, true),
        "derived subclass emits exact warning")
    local second = action(s, subclass)
    priorCalls = #s.calls
    s.queue.add(second)
    expect(#s.calls == priorCalls + 1 and rawget(second, "initVars") == nil, "second subclass delegates once without decoration")
    second:initVars()
    expect(second.nativeCalls == 1 and #s.logs == priorLogs + 1, "derived warning bounded within world")
    local inheritedSubclass = setmetatable({}, expected)
    inheritedSubclass.__index = inheritedSubclass
    local inheritedType = action(s, inheritedSubclass)
    s.queue.add(inheritedType)
    expect(rawget(inheritedType, "initVars") == nil and #s.logs == priorLogs + 2
        and s.logs[#s.logs]:find("action=ISReloadWeaponAction term=class-derived", 1, true),
        "inherited and own derived Type have independent warning keys")
    inheritedType:initVars()
    expect(inheritedType.nativeCalls == 1, "inherited-type subclass initializer called once")
    local beforeOther = #s.logs
    s.queue.add({ Type = "UnrelatedAction" })
    expect(#s.logs == beforeOther, "unrelated action is silent")
    s.events.OnGameStart.handlers[1]()
    local nextWorldLogs = #s.logs
    local nextWorld = action(s, subclass)
    s.queue.add(nextWorld)
    expect(#s.logs == nextWorldLogs + 1 and s.logs[#s.logs]:find("term=class-derived", 1, true),
        "new world rearms derived warning")
    expect(rawget(nextWorld, "initVars") == nil, "new-world subclass remains undecorated")

    local ancestor = { __index = false }
    ancestor.__index = ancestor
    local initialized = 0
    function ancestor:initVars() initialized = initialized + 1; return "ancestor" end
    setmetatable(expected, ancestor)
    local mismatch = setmetatable({ Type = "ISReloadWeaponAction", character = s.player }, ancestor)
    priorCalls, priorLogs = #s.calls, #s.logs
    s.queue.add(mismatch)
    s.queue.add(mismatch)
    expect(#s.calls == priorCalls + 2 and rawget(mismatch, "initVars") == nil,
        "ancestor identity mismatch delegates each submission without decoration")
    expect(mismatch:initVars() == "ancestor" and initialized == 1, "ancestor native initializer called once")
    expect(#s.logs == priorLogs + 1 and s.logs[#s.logs]:find(
        "phase=decorate result=blocked action=ISReloadWeaponAction term=class-identity", 1, true),
        "ancestor identity mismatch warning is exact and bounded")
    for _, name in ipairs({ "ISReloadWeaponAction", "ISInsertMagazine", "ISRackFirearm", "ISEjectMagazine",
            "ISLoadBulletsInMagazine", "ISUnloadBulletsFromFirearm", "ISUnloadBulletsFromMagazine" }) do
        local sample = scenario()
        local native = sample.env[name]
        local intermediate = setmetatable({ Type = "CustomIntermediate" }, native)
        intermediate.__index = intermediate
        local derived = setmetatable({ Type = "CustomDerived" }, intermediate)
        derived.__index = derived
        local a = action(sample, derived)
        local before = #sample.calls
        sample.queue.add(a)
        expect(#sample.calls == before + 1 and rawget(a, "initVars") == nil, "deep derived action delegates once " .. name)
        expect(sample.logs[#sample.logs]:find("action=" .. name .. " term=class-derived", 1, true),
            "protected ancestor is reported " .. name)
        a:initVars()
        expect(a.nativeCalls == 1, "deep derived native initializer called once " .. name)
    end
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
            s.queue = { add = observer and observed or delegate, addAfter = observer and observed or delegate }
            s.env.ISTimedActionQueue = s.queue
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
        s.queue = { add = function(a) pending = a; return "registered" end, addAfter = function() end }
        e.ISTimedActionQueue = s.queue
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
        local expected = missing ~= "add" and missing ~= "addAfter" and missing ~= "mode" and missing ~= "core"
        expect(s.safety.installNativeReloadFallback() == expected and s.queue.add == add and s.queue.addAfter == after, "guard prerequisite " .. missing)
    end
end

local vanilla = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not vanilla or vanilla == "" then
    print("SKIP manual firearm native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
else
    local function assertNativeFixture(e)
        local function checkTable(name)
            local value = e[name]
            expect(type(value) == "table", "missing native fixture API " .. name .. " (expected table)")
            return value
        end
        local function checkFunctions(name, value, keys)
            for _, key in ipairs(keys) do
                expect(type(value[key]) == "function", "missing native fixture API " .. name .. "." .. key)
            end
        end
        checkFunctions("ISBaseObject", checkTable("ISBaseObject"), { "derive", "new" })
        checkFunctions("ISBaseTimedAction", checkTable("ISBaseTimedAction"),
            { "derive", "new", "begin", "isValidStart", "perform" })
        checkFunctions("ISTimedActionQueue", checkTable("ISTimedActionQueue"),
            { "derive", "new", "add", "addAfter", "getTimedActionQueue", "addToQueue", "indexOf",
                "removeFromQueue", "onCompleted", "resetQueue", "clearQueue", "clear", "isCurrentActionAddingOtherActions" })
        for _, name in ipairs({ "ISReloadWeaponAction", "ISInsertMagazine", "ISRackFirearm", "ISEjectMagazine",
                "ISLoadBulletsInMagazine", "ISUnloadBulletsFromFirearm", "ISUnloadBulletsFromMagazine" }) do
            checkFunctions(name, checkTable(name), { "new", "initVars", "start", "update", "perform", "complete", "animEvent" })
        end
    end
    local function composition(tidyFirst)
        local s
        s = scenario({ setup = function(e)
            local cache, loadFailures = {}, {}
            local events = e.Events
            for _, name in ipairs({ "OnTick", "OnPressReloadButton", "OnPressRackButton",
                    "OnWeaponSwingHitPoint", "OnPlayerAttackFinished", "OnPlayerDeath",
                    "OnFillInventoryObjectContextMenu", "OnCreatePlayer", "OnPostSave", "OnResolutionChange",
                    "OnFillWorldObjectContextMenu", "OnKeyPressed", "OnKeyStartPressed", "OnContainerUpdate", "OnContextKey" }) do
                events[name] = { handlers = {} }
                local event = events[name]
                event.Add = function(fn) event.handlers[#event.handlers + 1] = fn end
            end
            e.Hook = { Attack = { Add = function() end } }
            for _, name in ipairs({ "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
                    "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState" }) do
                e[name] = { instance = function() return {} end }
            end
            e.UIFont = { Small = "Small", Medium = "Medium", Large = "Large" }
            e.Vector3f = { new = function() return {} end }
            for _, key in ipairs({ "BELT", "BELT_EXTRA", "DRESS", "EARS", "EAR_TOP", "EYES",
                    "FANNY_PACK_BACK", "FANNY_PACK_FRONT", "FULL_HAT", "HAT", "JACKET", "JACKET_HAT",
                    "LEGS1", "MASK", "MASK_EYES", "NOSE", "PANTS", "SHIRT", "SHOES", "SHORT_SLEEVE_SHIRT",
                    "SKIRT", "SOCKS", "TANK_TOP", "TSHIRT" }) do e.ItemBodyLocation[key] = {} end
            e.getTextManager = function() return { getFontHeight = function() return 12 end } end
            e.getCore = function() return { getVersion = function() return "42.22.2 revision" end,
                getGoodHighlitedColor = function() return {} end } end
            e.getText = function(text) return text end
            e.getTexture = function(path) return { path = path } end
            e.isClient, e.isServer = function() return false end, function() return false end
            e.instanceof = function() return false end
            local function loadFile(path)
                local chunk = assert(loadfile(path))
                setfenv(chunk, e)
                return chunk()
            end
            local function resolve(name)
                if cache[name] ~= nil then return cache[name] end
                -- The installed handlers reference this obsolete path; the game loads
                -- both actual base handlers separately during its normal file scan.
                if name == "ISUI/InventoryWindow/ISLootWindowControlHandler" then
                    e.require("ISUI/LootWindow/ISLootWindowObjectControlHandler")
                    e.require("ISUI/LootWindow/ISLootWindowFloorControlHandler")
                    cache[name] = true
                    return true
                end
                local path
                if name:match("^auto%-tidy/") then
                    for _, phase in ipairs({ "client", "shared" }) do
                        local candidate = "mods/modelus/common/media/lua/" .. phase .. "/" .. name .. ".lua"
                        local f = io.open(candidate, "r")
                        if f then f:close(); path = candidate; break end
                    end
                else
                    for _, phase in ipairs({ "shared", "client", "client/Vehicles", "shared/Vehicles" }) do
                        local candidate = vanilla .. "/" .. phase .. "/" .. name .. ".lua"
                        local f = io.open(candidate, "r")
                        if f then f:close(); path = candidate; break end
                    end
                end
                if not path then
                    loadFailures[#loadFailures + 1] = "missing required real fixture file: " .. name
                    error(loadFailures[#loadFailures], 0)
                end
                cache[name] = true
                local ok, value = pcall(loadFile, path)
                if not ok then cache[name] = nil; loadFailures[#loadFailures + 1] = name .. ": " .. value; error(value, 0) end
                cache[name] = value == nil and true or value
                return cache[name]
            end
            Loader.install(e, resolve)
            e.ISInventoryPage = {}
            e.require("ISUI/ISInventoryPage")
            for _, name in ipairs({ "ISBaseObject", "TimedActions/ISBaseTimedAction", "TimedActions/ISTimedActionQueue",
                    "TimedActions/ISReloadWeaponAction", "TimedActions/ISInsertMagazine", "TimedActions/ISRackFirearm",
                    "TimedActions/ISEjectMagazine", "TimedActions/ISLoadBulletsInMagazine",
                    "TimedActions/ISUnloadBulletsFromFirearm", "TimedActions/ISUnloadBulletsFromMagazine" }) do
                e.require(name)
            end
            assertNativeFixture(e)
            local q = e.ISTimedActionQueue
            local originalAdd, originalAfter = q.add, q.addAfter
            e.compositionCalls = {}
            q.add = function(a, ...)
                e.compositionCalls[#e.compositionCalls + 1] = { "add", a, rawget(a, "initVars") }
                return originalAdd(a, ...)
            end
            q.addAfter = function(previous, a, ...)
                e.compositionCalls[#e.compositionCalls + 1] = { "addAfter", a, rawget(a, "initVars") }
                return originalAfter(previous, a, ...)
            end
            local function tidy()
                local module = e.require("auto-tidy/AutoTidy")
                expect(module.installed and e.ModelusAutoTidyRuntime.installed
                    and e.require("auto-tidy/AutoTidyAdapters").installed, "real Auto Tidy installed")
            end
            if tidyFirst then tidy() end
            loadFile("mods/modelus/common/media/lua/client/auto-reload/AutoReload.lua")
            if not tidyFirst then tidy() end
            expect(#loadFailures == 0, "fixture dependency failed: " .. table.concat(loadFailures, "; "))
        end })
        local e, p = s.env, s.player
        function p:getPlayerNum() return 0 end
        function p:isDead() return false end
        p.equipped[e.ItemTag.RELOAD_FAST_SHELLS] = true
        for _, handler in ipairs(s.events.OnGameStart.handlers) do handler() end
        for _, handler in ipairs(s.events.OnPlayerUpdate.handlers) do handler(p) end
        local runtime, queue = e.ModelusAutoTidyRuntime, e.ISTimedActionQueue
        local nativeQueue = queue.getTimedActionQueue(p)
        local predecessor = e.ISBaseTimedAction:new(p)
        nativeQueue.queue[1], nativeQueue.current = predecessor, predecessor
        for _, method in ipairs({ "add", "addAfter" }) do
            local transaction = { state = "running", tracked = {} }
            runtime.transactions[p] = transaction
            local a = e.ISRackFirearm:new(p, s.gun)
            local result
            if method == "add" then result = pack(queue.add(a))
            else result = pack(queue.addAfter(predecessor, a)) end
            local record = e.compositionCalls[#e.compositionCalls]
            expect(record[1] == method and record[2] == a and type(record[3]) == "function", "real delegate sees decorated original")
            expect(#e.compositionCalls == (method == "add" and 1 or 2), "real delegate called exactly once")
            expect(result[1] == nativeQueue and (method == "add" or result[2] == a), "real queue accepts original instance")
            expect(transaction.state == "aborted" and transaction.abortReason == "external-queue-insertion", "real Auto Tidy observer runs")
            a:initVars()
            near(p.speed, 0.92, "real rack fallback remains active through both wrappers")
        end
        local class, saved = e.ISReloadWeaponAction, e.ISReloadWeaponAction.initVars
        local beforeCalls, beforeLogs = #e.compositionCalls, #s.logs
        class.initVars = nil
        local ok, err = pcall(function()
            local a = setmetatable({ character = p, gun = s.gun }, class)
            queue.add(a)
            queue.add(a)
            expect(rawget(a, "initVars") == nil, "missing native initializer is not decorated")
            expect(#e.compositionCalls == beforeCalls + 2
                and e.compositionCalls[beforeCalls + 1][2] == a
                and e.compositionCalls[beforeCalls + 2][2] == a, "missing initializer delegates each queue submission once")
            local warnings = 0
            for i = beforeLogs + 1, #s.logs do
                if s.logs[i]:find("phase=decorate result=blocked action=ISReloadWeaponAction term=initVars", 1, true) then
                    warnings = warnings + 1
                end
            end
            expect(warnings == 1, "missing initializer warning is exact and bounded")
        end)
        class.initVars = saved
        if not ok then error(err, 0) end
        expect(class.initVars == saved, "native initializer restored after in-memory fault")
    end
    composition(false)
    composition(true)

    local function loadNative(s, path)
        local chunk = assert(loadfile(vanilla .. "/" .. path))
        setfenv(chunk, s.env)
        chunk()
    end
    -- Real Lua game sources run under the test Lua VM, not Kahlua or the game engine.
    local function nativeScenario(withFallback)
        local s = scenario({ deferBoot = true })
        local e, p, gun, inv = s.env, s.player, s.gun, s.inventory
        local noop = function() end
        local event = { Add = noop }
        e.Events.OnTick, e.Events.OnPressReloadButton, e.Events.OnPressRackButton = event, event, event
        e.Events.OnWeaponSwingHitPoint, e.Events.OnPlayerAttackFinished = event, event
        e.Hook = { Attack = event }
        for _, name in ipairs({ "ClimbThroughWindowState", "ClimbOverFenceState", "ClimbOverWallState",
            "ClimbState", "ClimbDownState", "CloseWindowState", "OpenWindowState", "ForceOpenState" }) do
            e[name] = { instance = function() return {} end }
        end
        e.isClient, e.isServer = function() return false end, function() return false end
        e.instanceof = function(value, name)
            if name == "IsoGameCharacter" or name == "IsoPlayer" then return value == p end
            if name == "HandWeapon" then return value == gun end
            error("unexpected native instanceof type: " .. tostring(name))
        end
        e.CharacterActionAnims = { Reload = "Reload", InsertBullets = "InsertBullets", RemoveBullets = "RemoveBullets" }
        e.Metabolics = { LightDomestic = "LightDomestic" }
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
        function p:getPlayerNum() return 0 end
        function p:isDead() return false end
        function p:isAsleep() return false end
        function p:isFarming() return false end
        function p:isLocalPlayer() return true end
        function p:isDraggingCorpse() return false end
        function p:isAttacking() return false end
        function p:getCharacterActions() return { isEmpty = function() return #engine.handles == 0 end } end
        function p:getCurrentState() return nil end
        function p:setVariable(name, value)
            if name == "ReloadSpeed" then self.speed = value
            elseif name == "UpdateLoadBulletsTime" then self.loadingTime = value
            else error("unexpected player variable: " .. tostring(name)) end
        end
        function p:setMetabolicTarget(value) expect(value == e.Metabolics.LightDomestic, "native metabolic target") end
        function p:getAnimationTimeDelta() return 0.1 end
        function p:getVariableFloat(name, default) expect(name == "ReloadSpeed", "reload speed variable"); return self.speed or default end
        function p:setIsFarming() end
        function p:StartAction(h)
            engine.handles = { h }
            local ok = pcall(function()
                assert(h.lua:isValidStart() and h.lua:isValid(), "invalid native start")
                h.lua:start()
            end)
            if not ok then engine.startErrors = engine.startErrors + 1 end
        end
        function p:reportEvent() end
        function p:clearVariable() end
        function p:isAiming() return false end
        function p:playSound(sound) self.sound = sound end
        function p:removeFromHands() end
        function gun:getWeaponReloadType() return "handgun" end
        function gun:isRanged() return true end
        function gun:isInPlayerInventory() return true end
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
        function gun:getEjectAmmoSound() return "eject-sound" end
        function gun:getEjectAmmoStopSound() return nil end
        function gun:needToBeClosedOnceReload() return false end
        function gun:isInsertAllBulletsReload() return false end
        function gun:setContainsClip(v) self.containsClip = v end
        function gun:isContainsClip() return self.containsClip or false end
        function inv:Remove() self.reserve = self.reserve - 1 end
        function inv:containsWithModule(key) expect(key == "bullet", "magazine ammo key"); return self.reserve > 0 end
        function inv:RemoveOneOf(key)
            expect(key == "bullet" and self.reserve > 0, "consume one magazine round")
            self.reserve = self.reserve - 1
            return { key = key }
        end
        function inv:AddItem(item) self.returned = (self.returned or 0) + 1; self.lastItem = item end
        e.instanceItem = function(key) return { key = key, setCurrentAmmoCount = function(item, count) item.rounds = count end } end
        e.sendAddItemToContainer, e.syncItemFields = noop, noop
        inv.items = {}
        function inv:contains(item) return self.items[item] == true end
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
        loadNative(s, "shared/TimedActions/ISEjectMagazine.lua")
        loadNative(s, "shared/TimedActions/ISLoadBulletsInMagazine.lua")
        loadNative(s, "shared/TimedActions/ISUnloadBulletsFromFirearm.lua")
        loadNative(s, "shared/TimedActions/ISUnloadBulletsFromMagazine.lua")
        assertNativeFixture(e)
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
        if withFallback then
            local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-reload/AutoReload.lua"))
            setfenv(chunk, e)
            chunk()
            s.safety = e.require("modelus-core/FirearmActionSafety")
            expect(e.require("modelus-core/FirearmActionSafety") == s.safety, "cached scan returns same core")
            for _, handler in ipairs(s.events.OnGameStart.handlers) do handler() end
            for _, handler in ipairs(s.events.OnPlayerUpdate.handlers) do handler(p) end
            for i = #s.logs, 1, -1 do s.logs[i] = nil end
        end
        function engine:frame()
            local h = self.handles[1]
            local ok = pcall(h.lua.update, h.lua)
            if not ok then self.frameErrors = self.frameErrors + 1 end
        end
        function engine:complete()
            local h = self.handles[1]
            expect(h.done, "native completion requested")
            h.lua:perform()
            if h.lua.complete then expect(h.lua:complete() == true, "native completion succeeds") end
            for i, current in ipairs(self.handles) do
                if current == h then table.remove(self.handles, i); break end
            end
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
        expect(s.engine.startErrors == 0 and #s.logs == 1 and s.logs[1]:find("phase=decorate result=decorated action=ISReloadWeaponAction", 1, true), "matching tag delegates to native")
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
        function followerClass:isValid() return true end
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
        s.engine:frame()
        expect(s.engine.frameErrors == 0, "native rack update succeeds")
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
        gun.magazine = "Base.Magazine"
        p.equipped[e.ItemTag.RELOAD_FAST_MAGAZINES] = true
        local mag = { rounds = 3 }
        s.inventory.items[mag] = true
        function mag:getCurrentAmmoCount() return self.rounds end
        function mag:setJobDelta() end
        local a = e.ISInsertMagazine:new(p, gun, mag)
        local q = e.ISTimedActionQueue.add(a)
        local otherClass = e.ISBaseTimedAction:derive("InsertFollower")
        function otherClass:isValid() return true end
        function otherClass:start() self.starts = (self.starts or 0) + 1 end
        local other = otherClass:new(p)
        e.ISTimedActionQueue.add(other)
        expect(q.current == a and s.engine.startErrors == 0, "native direct insert starts")
        near(p.speed, 1.15, "magazine insert preserves native matching gear bonus")
        s.engine:frame()
        expect(s.engine.frameErrors == 0, "native insert update succeeds")
        a:animEvent("playReloadSound", "load")
        a:animEvent("loadFinished")
        expect(gun.current == 3 and gun.containsClip and mag.rounds == 3, "native insert clip and magazine counts")
        expect(p.xp == 4 and p.sound == "load-sound", "native insert XP and sound")
        expect(getmetatable(q.queue[2]) == e.ISRackFirearm and q.queue[3] == other, "native insert schedules rack before follower")
        s.engine:complete()
        s.engine:frame()
        expect(s.engine.frameErrors == 0, "insert follow-up rack update succeeds")
        q.current:animEvent("rackBullet")
        q.current:animEvent("rackingFinished")
        s.engine:complete()
        expect(q.current == other and other.starts == 1, "insert follower starts once")
        other:forceComplete()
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
    local function follower(s)
        local class = s.env.ISBaseTimedAction:derive("UnrelatedFollower")
        function class:isValid() return true end
        function class:start() self.starts = (self.starts or 0) + 1 end
        return class:new(s.player)
    end
    local function finishFollower(s, queue, nextAction)
        expect(queue.current == nextAction and nextAction.starts == 1, "unrelated follower starts once")
        nextAction:forceComplete()
        s.engine:complete()
        expect(#queue.queue == 0 and queue.current == nil and #s.engine.handles == 0
            and s.engine.forcedCleanup == 0 and s.engine.startErrors == 0 and s.engine.frameErrors == 0,
            "native and engine queues release without errors or cleanup")
    end
    do
        local s = nativeScenario(true)
        local e, p, gun = s.env, s.player, s.gun
        gun.magazine, gun.containsClip, gun.current = "Base.Magazine", true, 3
        p.equipped[e.ItemTag.RELOAD_FAST_MAGAZINES] = true
        local a = e.ISEjectMagazine:new(p, gun)
        local q = e.ISTimedActionQueue.add(a)
        local nextAction = follower(s); e.ISTimedActionQueue.add(nextAction)
        near(p.speed, 1.15, "native eject retains magazine bonus")
        s.engine:frame()
        a:animEvent("unloadFinished")
        expect(not gun.containsClip and gun.current == 0 and s.inventory.returned == 1
            and s.inventory.lastItem.rounds == 3, "native eject returns one magazine with original rounds")
        s.engine:complete()
        finishFollower(s, q, nextAction)
    end
    do
        local s = nativeScenario(true)
        local e, p, gun = s.env, s.player, s.gun
        gun.current = 1
        local first = follower(s)
        local q = e.ISTimedActionQueue.add(first)
        local a = e.ISUnloadBulletsFromFirearm:new(p, gun)
        e.ISTimedActionQueue.add(a)
        local nextAction = follower(s); e.ISTimedActionQueue.add(nextAction)
        expect(q.current == first and rawget(a, "initVars") and #q.queue == 3, "firearm unload deferred behind real predecessor")
        first:forceComplete(); s.engine:complete()
        expect(q.current == a and s.engine.startErrors == 0, "deferred firearm unload starts")
        s.engine:frame()
        a:animEvent("playReloadSound", "unload")
        a:animEvent("playReloadSound", "unload")
        a:animEvent("unloadFinished")
        s.engine:frame()
        expect(gun.current == 0 and s.inventory.returned == 1 and p.sound == "eject-sound", "firearm unload returns exactly one round")
        s.engine:complete()
        finishFollower(s, q, nextAction)
    end
    for _, loading in ipairs({ true, false }) do
        local s = nativeScenario(true)
        local e, p = s.env, s.player
        local mag = { rounds = loading and 0 or 1 }
        s.inventory.items[mag] = true
        function mag:getAmmoType() return s.gun.ammo end
        function mag:getCurrentAmmoCount() return self.rounds end
        function mag:setCurrentAmmoCount(value) self.rounds = value end
        function mag:getMaxAmmo() return 1 end
        function mag:setJobType() end
        function mag:setJobDelta() end
        local a = loading and e.ISLoadBulletsInMagazine:new(p, mag, 1) or e.ISUnloadBulletsFromMagazine:new(p, mag)
        local q = e.ISTimedActionQueue.add(a)
        local nextAction = follower(s); e.ISTimedActionQueue.add(nextAction)
        expect(q.current == a and s.engine.startErrors == 0, "native magazine action starts")
        near(p.speed, 1.0, "magazine operation uses unsafe held firearm fallback")
        s.engine:frame()
        local eventName = loading and "InsertBullet" or "RemoveBullet"
        a:animEvent(eventName); a:animEvent(eventName)
        a:animEvent(loading and "loadFinished" or "unloadFinished")
        s.engine:frame()
        expect(mag.rounds == (loading and 1 or 0), "native magazine round transition")
        expect(loading and s.inventory.reserve == 7 or not loading and s.inventory.returned == 1,
            "native magazine transfer occurs once")
        s.engine:complete()
        finishFollower(s, q, nextAction)
    end
end
return assertions
