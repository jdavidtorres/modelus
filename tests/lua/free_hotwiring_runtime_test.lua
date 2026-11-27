local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
local function load(path, env)
    local chunk = assert(loadfile(path))
    setfenv(chunk, env)
    return chunk()
end
local function snapshot(menu)
    local result = { slices = menu.slices, entries = {} }
    for i, slice in ipairs(menu.slices) do
        local command = slice.command
        local args = {}
        if type(command) == "table" then
            for key, value in pairs(command) do args[key] = value end
        end
        result.entries[i] = { slice = slice, text = slice.text, texture = slice.texture,
            command = command, args = args }
    end
    return result
end
local function assertPreserved(before, menu, promoted, handler, actor, label)
    expect(menu.slices == before.slices and #menu.slices == #before.entries, label .. ": slice table and count")
    for i, original in ipairs(before.entries) do
        local slice = menu.slices[i]
        expect(slice == original.slice, label .. ": slice identity and order " .. i)
        if i == promoted then
            expect(original.text == "ContextMenu_VehicleHotwireSkill" and original.command[1] == nil,
                label .. ": native disabled candidate")
            expect(slice.text == "ContextMenu_VehicleHotwire"
                and slice.texture == "media/ui/vehicles/vehicle_ignitionON.png"
                and slice.command[1] == handler and slice.command[2] == actor
                and slice.command[3] == nil, label .. ": promoted native action")
        else
            expect(slice.text == original.text and slice.texture == original.texture
                and slice.command == original.command, label .. ": display and command identity " .. i)
            if type(original.command) == "table" then
                for key, value in pairs(original.args) do
                    expect(slice.command[key] == value, label .. ": command argument preserved " .. i)
                end
                for key, value in pairs(slice.command) do
                    expect(original.args[key] == value, label .. ": no added command argument " .. i)
                end
            end
        end
    end
end
local marker = { modelusFreeHotwiringTempBurglar = true }
local actor = { getVehicle = function(self) return self.vehicle end, getPlayerNum = function() return 0 end,
    getModData = function() error("unexpected ModData access") end }
actor.legacyData = marker
actor.vehicle = {}
local menu = { slices = {}, visible = false }
function menu:setSliceText(i, text) self.slices[i].text = text end
function menu:setSliceTexture(i, texture) self.slices[i].texture = texture end
function menu:clear() self.slices = {} end
function menu:isReallyVisible() return self.visible end
function menu:addToUIManager() self.pending = true end
function menu:undisplay() self.visible = false; self.pending = false end
local calls, selections, debugLines = 0, 0, {}
local mode, multiplayer, paused = "disabled", false, false
local portableState = {}
local portableBefore
local handler = function(player) expect(player == actor, "handler receives actor"); selections = selections + 1 end
local other = function() end
local env = setmetatable({
    isClient = function() return multiplayer end,
    getPlayerRadialMenu = function() return menu end,
    getText = function(key) return key end,
    getTexture = function(path) return path end,
    getDebug = function() return true end,
    print = function(line) debugLines[#debugLines + 1] = line; error("sink failure") end,
    ISVehicleMenu = { onHotwire = handler },
    Events = setmetatable({}, { __index = function() error("unexpected event registration") end }),
    SyncXp = function() error("unexpected XP synchronization") end,
}, { __index = _G })
env.ISVehicleMenu.showRadialMenu = function()
    calls = calls + 1
    if mode == "error" then error("stock builder failure") end
    if mode == "stale" then return "stale" end
    if paused then return "paused", nil, 7 end
    if mode == "matrix" and not actor.vehicle then return "outside", nil, 7 end
    menu:clear()
    if menu:isReallyVisible() then menu:undisplay(); return "closed", nil, 7 end
    menu.slices = {
        { text = "other", texture = "other", command = { other, actor, "extra", false, 17 } },
    }
    local offer = mode
    if mode == "matrix" then
        local s = portableState
        offer = (s.passenger or s.key or s.ignition or s.started or s.running or s.hotwired or s.easy)
            and "none" or ((s.burglar or (s.electricity or 0) >= 1 and (s.mechanics or 0) >= 2)
                and "enabled" or "disabled")
    end
    if offer == "disabled" or offer == "ambiguous" then
        menu.slices[#menu.slices + 1] = { text = "ContextMenu_VehicleHotwireSkill", command = { nil, actor } }
        if offer == "ambiguous" then
            menu.slices[#menu.slices + 1] = { text = "ContextMenu_VehicleHotwireSkill", command = {} }
        end
    elseif offer == "enabled" then
        menu.slices[#menu.slices + 1] = { text = "ContextMenu_VehicleHotwire", command = { handler, actor } }
    elseif offer == "mixed" then
        menu.slices[#menu.slices + 1] = { text = "ContextMenu_VehicleHotwireSkill", command = { nil, actor } }
        menu.slices[#menu.slices + 1] = { text = "ContextMenu_VehicleHotwire", command = { handler, actor } }
    elseif offer == "foreign" then
        menu.slices[#menu.slices + 1] = { text = "ContextMenu_VehicleHotwireSkill", command = { other, actor } }
    end
    menu.slices[#menu.slices + 1] = { text = "last", texture = "last-texture",
        command = { other, "last-argument", actor } }
    menu:addToUIManager()
    portableBefore = snapshot(menu)
    return "opened", nil, 7
end
loader.install(env, function() end)
local adapter = env.require("modelus-core/VehicleRadial")
load("mods/modelus/common/media/lua/client/free-hotwiring/FreeHotwiring.lua", env)
local wrapped = env.ISVehicleMenu.showRadialMenu
expect(adapter.installHotwireOptionOverride(function() error("replaced callback") end)
    and adapter.installHotwireOptionOverride() and wrapped == env.ISVehicleMenu.showRadialMenu,
    "reinstallation does not wrap or replace callback")
local a, b, c = wrapped(actor)
expect(a == "opened" and b == nil and c == 7 and calls == 1, "original called once and returns preserved")
expect(menu.pending and not menu.visible and menu.slices[2].command[1] == handler
    and menu.slices[2].command[2] == actor and selections == 0, "deferred menu is promoted without action")
assertPreserved(portableBefore, menu, 2, handler, actor, "portable cold open")
expect(menu.slices[1].text == "other" and menu.slices[1].texture == "other"
    and menu.slices[1].command[1] == other and menu.slices[1].command[2] == actor,
    "other slice remains unchanged")
expect(menu.slices[2].text == "ContextMenu_VehicleHotwire"
    and menu.slices[2].texture == "media/ui/vehicles/vehicle_ignitionON.png", "native presentation")
expect(debugLines[1] == "[Modelus][FreeHotwiring] enabled native hotwire option", "debug prefix and throwing sink")
menu.slices[2].command[1](menu.slices[2].command[2])
expect(selections == 1 and marker.modelusFreeHotwiringTempBurglar, "selection only calls native handler; marker unchanged")
menu.visible, menu.pending = true, false
wrapped(actor)
expect(not menu.visible and #menu.slices == 0, "second invocation closes without reopening")
wrapped(actor)
expect(menu.slices[2].command[1] == handler, "next invocation reopens")
paused = true
local stale = menu.slices
local pausedBefore = snapshot(menu)
wrapped(actor)
expect(menu.slices == stale, "paused menu untouched")
assertPreserved(pausedBefore, menu, nil, handler, actor, "portable pause")
paused = false
mode = "ambiguous"
wrapped(actor)
expect(menu.slices[2].command[1] == nil and menu.slices[3].command[1] == nil, "ambiguous entries untouched")
mode = "enabled"
local count = #debugLines
wrapped(actor)
expect(menu.slices[2].command[1] == handler and #debugLines == count, "already enabled entry unchanged")
mode = "disabled"
multiplayer = true
wrapped(actor)
expect(menu.slices[2].command[1] == nil, "multiplayer delegates")
multiplayer = false
actor.vehicle = nil
wrapped(actor)
expect(menu.slices[2].command[1] == nil, "outside vehicle delegates")
actor.vehicle = {}
mode = "mixed"
wrapped(actor)
assertPreserved(portableBefore, menu, nil, handler, actor, "portable existing handler and disabled candidate")
mode = "foreign"
wrapped(actor)
assertPreserved(portableBefore, menu, nil, handler, actor, "portable unrelated handler")
mode = "disabled"
local setter = menu.setSliceTexture
menu.setSliceTexture = false
wrapped(actor)
assertPreserved(portableBefore, menu, nil, handler, actor, "portable missing setter")
menu.setSliceTexture = setter
local textSetter = menu.setSliceText
menu.setSliceText = false
wrapped(actor)
assertPreserved(portableBefore, menu, nil, handler, actor, "portable missing text setter")
menu.setSliceText = textSetter
menu.slices = nil
wrapped(actor)
assertPreserved(portableBefore, menu, nil, handler, actor, "portable unsupported snapshot")
mode = "stale"
local staleBefore = snapshot(menu)
wrapped(actor)
assertPreserved(staleBefore, menu, nil, handler, actor, "portable stale populated slices")
mode = "error"
local ok, err = pcall(wrapped, actor)
expect(not ok and tostring(err):find("stock builder failure", 1, true), "stock errors propagate")
mode = "disabled"
menu.visible = false
wrapped(actor)
local firstBuild = menu.slices
expect(menu.pending and not menu.visible and menu.slices[2].command[1] == handler,
    "portable first deferred build is promoted")
wrapped(actor)
expect(menu.pending and not menu.visible and menu.slices ~= firstBuild
    and menu.slices[2].command[1] == handler, "portable rebuilt before UI tick is promoted")
assertPreserved(portableBefore, menu, 2, handler, actor, "portable deferred rebuild")
menu.visible, menu.pending = true, false
wrapped(actor)
expect(#menu.slices == 0 and not menu.visible, "portable UI tick followed by close clears")
local unavailable = setmetatable({ ISVehicleMenu = {}, require = function() end }, { __index = _G })
loader.install(unavailable, function() end)
local missingAdapter = unavailable.require("modelus-core/VehicleRadial")
expect(not missingAdapter.installHotwireOptionOverride(), "missing stock hook rejected")
unavailable.ISVehicleMenu.showRadialMenu = function() end
expect(not missingAdapter.installHotwireOptionOverride(), "missing stock handler rejected")

local portableCases = {
    { "low skills", {}, 2 }, { "burglar", { burglar = true } },
    { "skills", { electricity = 1, mechanics = 2 } },
    { "passenger", { passenger = true } }, { "matching key", { key = true } },
    { "ignition key", { ignition = true } }, { "engine starting", { started = true } },
    { "engine running", { running = true } }, { "hotwired", { hotwired = true } },
    { "easy use", { easy = true } },
}
for _, case in ipairs(portableCases) do
    mode, portableState, menu.visible, menu.pending = "matrix", case[2], false, false
    local oldCalls, oldDebug = calls, #debugLines
    wrapped(actor)
    expect(calls == oldCalls + 1 and menu.pending and not menu.visible, case[1] .. ": one deferred build")
    assertPreserved(portableBefore, menu, case[3], handler, actor, "portable " .. case[1])
    expect(#debugLines == oldDebug + (case[3] and 1 or 0), case[1] .. ": only promotions log")
end
actor.vehicle = nil
local outsideBefore = snapshot(menu)
local beforeCalls = calls
wrapped(actor)
expect(calls == beforeCalls + 1, "portable outside delegates once")
assertPreserved(outsideBefore, menu, nil, handler, actor, "portable outside")
actor.vehicle = {}

local sourceRoot = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not sourceRoot or sourceRoot == "" then
    print("SKIP Free Hotwiring native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
else
    local function derive(self)
        local class = {}
        class.__index = class
        return setmetatable(class, { __index = self })
    end
    local base = { derive = derive }
    function base.new(class, character) return setmetatable({ character = character }, class) end
    local panel = { derive = derive }
    local queue, attempts, nativeLines = {}, {}, {}
    local state = { driver = true }
    local nativeEnv = setmetatable({
        require = function() end, ISPanelJoypad = panel, ISBaseTimedAction = base,
        Vector3f = { new = function() return {} end },
        Events = { OnFillWorldObjectContextMenu = { Add = function() end },
            OnKeyPressed = { Add = function() end }, OnKeyStartPressed = { Add = function() end } },
        isClient = function() return false end, getText = function(key) return key end,
        getTexture = function(path) return path end, getDebug = function() return true end,
        print = function(line) nativeLines[#nativeLines + 1] = line end,
        Perks = { Electricity = "electricity", Mechanics = "mechanics" },
        CharacterTrait = { BURGLAR = "burglar" }, CharacterStat = { FATIGUE = "fatigue" },
        SandboxVars = { VehicleEasyUse = false },
        UIManager = { getSpeedControls = function() return { getCurrentGameSpeed = function()
            return state.paused and 0 or 1
        end } end },
        Joypad = { Texture = { AButton = {} } }, JoypadState = { players = {} },
        ISVehiclePartMenu = {}, VehicleUtils = { getChildWindow = function() return nil end },
        getPlayerScreenLeft = function() return 0 end, getPlayerScreenTop = function() return 0 end,
        getPlayerScreenWidth = function() return 800 end, getPlayerScreenHeight = function() return 600 end,
        getSoundManager = function() return { playUISound = function() end } end,
        ISTimedActionQueue = { add = function(action) queue[#queue + 1] = action end },
    }, { __index = _G })
    local function native(path)
        return load(sourceRoot .. "/" .. path, nativeEnv)
    end
    native("client/ISUI/ISRadialMenu.lua")
    native("shared/Vehicles/TimedActions/ISHotwireVehicle.lua")
    native("client/Vehicles/ISUI/ISVehicleMenu.lua")
    local nativeMenu = setmetatable({ slices = {}, sounds = {}, visible = false }, nativeEnv.ISRadialMenu)
    local nativeCalls = {}
    nativeMenu.javaObject = {
        clear = function() end, addSlice = function() end,
        setSliceText = function(_, i, text) nativeCalls.text = { i, text } end,
        setSliceTexture = function(_, i, texture) nativeCalls.texture = { i, texture } end,
        getSliceIndexFromMouse = function() return state.selected - 1 end,
    }
    function nativeMenu:isReallyVisible() return self.visible end
    function nativeMenu:addToUIManager() self.pending = true end
    function nativeMenu:removeFromUIManager() self.visible = false; self.pending = false end
    function nativeMenu:setX() end
    function nativeMenu:setY() end
    function nativeMenu:getWidth() return 200 end
    function nativeMenu:getHeight() return 200 end
    nativeEnv.getPlayerRadialMenu = function() return nativeMenu end
    local vehicle = {
        getSeat = function() return 0 end, isDriver = function() return state.driver end,
        isEngineWorking = function() return true end, isEngineRunning = function() return state.running end,
        isEngineStarted = function() return state.started end, isHotwired = function() return state.hotwired end,
        isKeysInIgnition = function() return state.ignition end, getKeyId = function() return 1 end,
        hasHeadlights = function() return false end, getPartById = function() return nil end,
        hasHorn = function() return false end, hasLightbar = function() return false end,
        getPartCount = function() return 0 end, getPassengerDoor = function() return nil end,
        isAnyDoorLocked = function() return false end, isStopped = function() return true end,
        tryHotwire = function(_, level) attempts[#attempts + 1] = level end,
    }
    local nativeActor = {
        getVehicle = function() if state.outside then return nil end return vehicle end,
        getPlayerNum = function() return 0 end,
        getInventory = function() return { haveThisKeyId = function() return state.key end } end,
        getPerkLevel = function(_, perk) return state[perk] or 0 end,
        hasTrait = function() return state.burglar or false end,
        getModData = function() error("unexpected native ModData access") end,
        legacyData = marker,
        isTimedActionInstant = function() return false end,
        getStats = function() return { getNumVisibleZombies = function() return 0 end,
            getNumChasingZombies = function() return 0 end, getNumVeryCloseZombies = function() return 0 end,
            get = function() return 0 end } end,
    }
    loader.install(nativeEnv, function() end)
    local nativeBuilder = nativeEnv.ISVehicleMenu.showRadialMenu
    local nativeBefore, nativeBuilderCalls = nil, 0
    nativeEnv.ISVehicleMenu.showRadialMenu = function(...)
        nativeBuilderCalls = nativeBuilderCalls + 1
        local result = nativeBuilder(...)
        nativeBefore = snapshot(nativeMenu)
        return result
    end
    load("mods/modelus/common/media/lua/client/free-hotwiring/FreeHotwiring.lua", nativeEnv)
    local function hotwireIndex()
        local found, count = nil, 0
        for i, slice in ipairs(nativeMenu.slices) do
            if slice.command[1] == nativeEnv.ISVehicleMenu.onHotwire then
                found, count = i, count + 1
            end
        end
        expect(count <= 1, "native menu has at most one hotwire handler")
        return found
    end
    nativeEnv.ISVehicleMenu.showRadialMenu(nativeActor)
    local index = hotwireIndex()
    expect(index and nativeMenu.pending and not nativeMenu.visible, "native deferred open promoted")
    expect(nativeBuilderCalls == 1, "native builder called exactly once")
    assertPreserved(nativeBefore, nativeMenu, index, nativeEnv.ISVehicleMenu.onHotwire, nativeActor,
        "native cold open")
    expect(nativeCalls.text[1] == index - 1 and nativeCalls.texture[1] == index - 1,
        "native visual setters invoked with zero-based index")
    expect(#queue == 0 and #attempts == 0, "native action not queued on open")
    local firstNativeBuild = nativeMenu.slices
    nativeEnv.ISVehicleMenu.showRadialMenu(nativeActor)
    index = hotwireIndex()
    expect(nativeBuilderCalls == 2 and index and nativeMenu.slices ~= firstNativeBuild
        and nativeMenu.pending and not nativeMenu.visible, "native rebuild before UI tick promotes once")
    assertPreserved(nativeBefore, nativeMenu, index, nativeEnv.ISVehicleMenu.onHotwire, nativeActor,
        "native deferred rebuild")
    expect(#queue == 0 and #attempts == 0, "native rebuild does not dispatch action")
    nativeMenu.visible, nativeMenu.pending = true, false
    nativeEnv.ISVehicleMenu.showRadialMenu(nativeActor)
    expect(not nativeMenu.visible and #nativeMenu.slices == 0, "native close clears without reopening")
    assertPreserved(nativeBefore, nativeMenu, nil, nativeEnv.ISVehicleMenu.onHotwire, nativeActor, "native close")
    nativeEnv.ISVehicleMenu.showRadialMenu(nativeActor)
    state.selected = assert(hotwireIndex())
    assertPreserved(nativeBefore, nativeMenu, state.selected, nativeEnv.ISVehicleMenu.onHotwire, nativeActor,
        "native reopen")
    nativeMenu:onMouseDown(0, 0)
    expect(#queue == 1 and queue[1].character == nativeActor and queue[1].maxTime == 200
        and queue[1]:isValid() and #attempts == 0, "native mouse dispatch queues stock action")
    state.electricity = 3
    expect(queue[1]:complete() and #attempts == 1 and attempts[1] == 3,
        "stock complete passes exact electrical level")
    state.electricity = 0
    for _, name in ipairs({ "key", "ignition", "started", "running", "hotwired" }) do
        state[name] = true
        nativeEnv.ISVehicleMenu.showRadialMenu(nativeActor)
        expect(not hotwireIndex(), "native gate preserved: " .. name)
        assertPreserved(nativeBefore, nativeMenu, nil, nativeEnv.ISVehicleMenu.onHotwire, nativeActor,
            "native " .. name)
        nativeMenu.pending = false
        state[name] = false
    end
    state.driver = false
    nativeEnv.ISVehicleMenu.showRadialMenu(nativeActor)
    expect(not hotwireIndex(), "native passenger gate preserved")
    assertPreserved(nativeBefore, nativeMenu, nil, nativeEnv.ISVehicleMenu.onHotwire, nativeActor, "native passenger")
    state.driver = true
    nativeEnv.SandboxVars.VehicleEasyUse = true
    nativeEnv.ISVehicleMenu.showRadialMenu(nativeActor)
    expect(not hotwireIndex(), "native easy-use gate preserved")
    assertPreserved(nativeBefore, nativeMenu, nil, nativeEnv.ISVehicleMenu.onHotwire, nativeActor, "native easy use")
    nativeEnv.SandboxVars.VehicleEasyUse = false
    for _, eligible in ipairs({ "burglar", "skills" }) do
        state.burglar = eligible == "burglar"
        state.electricity, state.mechanics = 1, eligible == "skills" and 2 or 0
        local before = #nativeLines
        nativeEnv.ISVehicleMenu.showRadialMenu(nativeActor)
        expect(hotwireIndex() and #nativeLines == before, "native eligible entry unchanged: " .. eligible)
        assertPreserved(nativeBefore, nativeMenu, nil, nativeEnv.ISVehicleMenu.onHotwire, nativeActor,
            "native " .. eligible)
    end
    state.paused = true
    local before = nativeMenu.slices
    local beforePause = snapshot(nativeMenu)
    nativeEnv.ISVehicleMenu.showRadialMenu(nativeActor)
    expect(nativeMenu.slices == before, "native paused branch leaves existing menu alone")
    assertPreserved(beforePause, nativeMenu, nil, nativeEnv.ISVehicleMenu.onHotwire, nativeActor, "native pause")
    state.paused = false
    nativeActor.getVehicle = function() return nil end
    local outsideCalls = 0
    nativeEnv.ISVehicleMenu.showRadialMenuOutside = function() outsideCalls = outsideCalls + 1 end
    before = nativeMenu.slices
    local nativeOutsideBefore = snapshot(nativeMenu)
    nativeEnv.ISVehicleMenu.showRadialMenu(nativeActor)
    expect(outsideCalls == 1 and nativeMenu.slices == before, "native outside branch delegates untouched")
    assertPreserved(nativeOutsideBefore, nativeMenu, nil, nativeEnv.ISVehicleMenu.onHotwire, nativeActor,
        "native outside")
end
return assertions
