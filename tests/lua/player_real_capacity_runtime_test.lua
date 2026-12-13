local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function fixture()
    local callbacks, logs = {create = {}, start = {}}, {}
    local current, client, server = nil, false, false
    local env = {
        require = function(name) error("unexpected dependency " .. name) end,
        Events = {
            OnCreatePlayer = {Add = function(fn) callbacks.create[#callbacks.create + 1] = fn end},
            OnGameStart = {Add = function(fn) callbacks.start[#callbacks.start + 1] = fn end},
        },
        isClient = function() return client end,
        isServer = function() return server end,
        getSpecificPlayer = function(index) assert(index == 0); return current end,
        print = function(line) logs[#logs + 1] = line end,
    }
    setmetatable(env, {__index = _G})
    local function load()
        local chunk = assert(loadfile("mods/modelus/common/media/lua/client/player-real-capacity/PlayerRealCapacity.lua"))
        setfenv(chunk, env)
        chunk()
    end
    local function player(capacity)
        local root = {capacity = capacity or 50, writes = 0, reads = 0}
        function root:getCapacity() self.reads = self.reads + 1; return self.capacity end
        function root:setCapacity(value) self.writes = self.writes + 1; self.capacity = value end
        local p = {root = root, accesses = 0, dead = false, number = 0}
        function p:getPlayerNum() return self.number end
        function p:isDead() return self.dead end
        function p:getInventory() self.accesses = self.accesses + 1; return self.root end
        local function forbidden() error("unrelated API accessed") end
        p.setMaxWeight, p.getMaxWeight, p.getModData, p.save = forbidden, forbidden, forbidden, forbidden
        p.setWeight, p.getInventoryWeight = forbidden, forbidden
        p.nested = {setCapacity = forbidden}
        p.world = {setCapacity = forbidden}
        return p, root
    end
    return {
        env = env, callbacks = callbacks, logs = logs, load = load, player = player,
        setPlayer = function(p) current = p end,
        setClient = function(v) client = v end,
        setServer = function(v) server = v end,
        create = function(index, p) for _, cb in ipairs(callbacks.create) do cb(index, p) end end,
        start = function() for _, cb in ipairs(callbacks.start) do cb() end end,
    }
end

for _, event in ipairs({"create", "start"}) do
    local f = fixture()
    local other = 0
    f.callbacks[event][1] = function() other = other + 1 end
    f.load(); f.load()
    expect(#f.callbacks.create == (event == "create" and 2 or 1)
        and #f.callbacks.start == (event == "start" and 2 or 1), "additive idempotent registration")
    local p, root = f.player(); f.setPlayer(p)
    if event == "create" then f.create(0, p); f.create(0, p) else f.start(); f.start() end
    expect(root.capacity == 100 and root.writes == 1 and root.reads == 3 and other == 2,
        "initial write/readback, repeated event and existing listener")
end

do
    local f = fixture(); f.load(); f.start(); f.create(0, nil)
    local p, root = f.player(); p.root = nil; f.setPlayer(p); f.start()
    p.root = root; f.create(0, p)
    expect(root.writes == 1, "later available root is initialized")
    p.dead = true
    local replacement, nextRoot = f.player(); f.setPlayer(replacement); f.create(0, replacement)
    f.create(0, p)
    expect(root.writes == 1 and nextRoot.writes == 1, "replacement initialized without old root mutation")
    local loaded, loadedRoot = f.player(100); f.setPlayer(loaded); f.start()
    expect(loadedRoot.writes == 0 and loadedRoot.reads == 1, "loaded 100 root unchanged")
end

do
    local f = fixture(); f.load()
    local p, root = f.player(); f.setPlayer(p)
    f.setClient(true); f.start(); f.setClient(false)
    f.setServer(true); f.start(); f.setServer(false)
    f.setClient(nil); f.start(); f.setClient(false)
    f.setServer(nil); f.start(); f.setServer(false)
    f.env.isClient = false; f.start(); f.env.isClient = function() return false end
    f.env.isServer = false; f.start(); f.env.isServer = function() return false end
    p.dead = true; f.start(); p.dead = false
    f.create(1, p)
    p.number = 1; f.start(); p.number = 0
    local stale, staleRoot = f.player(); f.create(0, stale)
    f.setPlayer(nil); f.start(); f.create(0, nil)
    expect(root.writes == 0 and p.accesses == 0 and stale.accesses == 0 and staleRoot.writes == 0
        and #f.logs == 0, "ineligible players never access roots and remain silent")
end

do
    local f = fixture()
    local loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
    loader.install(f.env, f.env.require)
    local core = f.env.require("modelus-core/RootInventoryCapacity")
    for _, invalid in ipairs({0, 101, 1.5, "100"}) do core.install(invalid) end
    expect(#f.callbacks.create == 0 and #f.callbacks.start == 0 and #f.logs == 1, "invalid policies rejected")
    core.install(100); core.install(50)
    local p, root = f.player(); f.setPlayer(p); f.start()
    expect(root.capacity == 100 and root.writes == 1 and #f.callbacks.start == 1, "valid policy retained")
end

for _, event in ipairs({"OnCreatePlayer", "OnGameStart"}) do
    for _, mode in ipairs({"missing", "throw"}) do
        local f = fixture()
        if mode == "missing" then f.env.Events[event] = nil
        else f.env.Events[event].Add = function() error("private") end end
        f.load(); f.load()
        local p, root = f.player(); f.setPlayer(p)
        if event == "OnCreatePlayer" then f.start() else f.create(0, p) end
        expect(root.writes == 1 and #f.logs == 1 and not f.logs[1]:find("private", 1, true),
            "independent registration with bounded warning")
    end
end

for _, mode in ipairs({"missing read", "throw read", "invalid read", "missing write", "throw write", "mismatch", "throw readback"}) do
    local f = fixture(); f.load()
    local p, root = f.player(); f.setPlayer(p)
    if mode == "missing read" then root.getCapacity = false
    elseif mode == "throw read" then root.getCapacity = function() error("private") end
    elseif mode == "invalid read" then root.getCapacity = function() return 101 end
    elseif mode == "missing write" then root.setCapacity = false
    elseif mode == "throw write" then root.setCapacity = function(self) self.writes = self.writes + 1; error("private") end
    elseif mode == "mismatch" then root.setCapacity = function(self) self.writes = self.writes + 1 end
    else root.getCapacity = function(self) self.reads = self.reads + 1; if self.reads > 1 then error("private") end; return 50 end end
    f.start()
    expect(root.writes <= 1 and #f.logs == 1 and not f.logs[1]:find("private", 1, true),
        mode .. " is contained and diagnosed")
    if mode:find("read", 1, true) and mode ~= "throw readback" then
        expect(root.writes == 0, "bad preread cannot write")
    end
    if mode ~= "throw readback" then f.start(); expect(#f.logs == 1, "warnings are bounded") end
end

return assertions
