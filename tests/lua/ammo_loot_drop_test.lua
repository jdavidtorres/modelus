local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local modules = {
    { path = "mods/modelus/common/media/lua/server/ammo-loot-drop/AmmoLootDrop.lua",
        global = "AmmoLootDrop", typeField = "AMMO_TYPES", rate = 0.5, prefix = "[Modelus][AmmoLootDrop]" },
    { path = "mods/modelus/common/media/lua/server/ammo-loot-drop-box/AmmoLootDropBox.lua",
        global = "AmmoLootDropBox", typeField = "AMMO_BOX_TYPES", rate = 1.0, prefix = "[Modelus][AmmoLootDropBox]" },
    { path = "mods/modelus/common/media/lua/server/ammo-loot-drop-carton/AmmoLootDropCarton.lua",
        global = "AmmoLootDropCarton", typeField = "AMMO_CARTON_TYPES", rate = 0.1, prefix = "[Modelus][AmmoLootDropCarton]" },
}

local function loadModule(spec, options)
    options = options or {}
    local lines, parseCalls, callback, sinkAttempts = {}, 0, nil, 0
    local function distribution()
        return { items = {} }
    end
    local distributions = options.distributions or {
        all = { inventorymale = distribution(), inventoryfemale = distribution() }
    }
    local picker
    if not options.noPicker then
        picker = { Parse = function() parseCalls = parseCalls + 1 end }
    end
    local function sink(line)
        sinkAttempts = sinkAttempts + 1
        if options.throwingSink then error("deliberate loot logger sink failure") end
        lines[#lines + 1] = line
    end
    local environment = setmetatable({
        require = function() end,
        SuburbsDistributions = distributions,
        Events = { OnInitGlobalModData = { Add = function(fn) callback = fn end } },
        ItemPickerJava = picker,
        getDebug = function() return false end,
        print = sink,
    }, { __index = _G })
    local chunk = assert(loadfile(spec.path))
    setfenv(chunk, environment)
    chunk()
    return {
        module = environment[spec.global], environment = environment, callback = callback,
        distributions = distributions, lines = lines,
        parseCalls = function() return parseCalls end,
        sinkAttempts = function() return sinkAttempts end,
    }
end

local function assertPair(spec, loaded)
    local module = loaded.module
    local expected = {}
    for _, fullType in ipairs(module[spec.typeField]) do
        expected[#expected + 1] = fullType
        expected[#expected + 1] = spec.rate
    end
    local male = loaded.distributions.all.inventorymale.items
    local female = loaded.distributions.all.inventoryfemale.items
    expect(#male == #expected and #female == #expected, spec.global .. " injects every configured type/rate")
    for index, value in ipairs(expected) do
        expect(male[index] == value and female[index] == value,
            spec.global .. " preserves configured ordering and rates at index " .. tostring(index))
    end
end

for _, spec in ipairs(modules) do
    local loaded = loadModule(spec)
    expect(type(loaded.callback) == "function", spec.global .. " registers exactly one initialization callback")
    loaded.callback()
    assertPair(spec, loaded)
    local beforeMale = #loaded.distributions.all.inventorymale.items
    local beforeFemale = #loaded.distributions.all.inventoryfemale.items
    loaded.module.apply()
    expect(#loaded.distributions.all.inventorymale.items == beforeMale
        and #loaded.distributions.all.inventoryfemale.items == beforeFemale,
        spec.global .. " second apply injects nothing")
    expect(loaded.parseCalls() == 1, spec.global .. " parses distributions once")

    local throwingSink = loadModule(spec, { throwingSink = true, noPicker = true })
    local applyOk = pcall(throwingSink.module.apply)
    expect(applyOk and throwingSink.module._applied == true,
        spec.global .. " injection completes when the diagnostic sink throws")
    assertPair(spec, throwingSink)
    expect(throwingSink.sinkAttempts() == 1,
        spec.global .. " missing-picker warning reaches the throwing diagnostic sink exactly once")

    local absentPicker = loadModule(spec, { noPicker = true })
    absentPicker.module.apply()
    assertPair(spec, absentPicker)
    expect(absentPicker.parseCalls() == 0 and #absentPicker.lines == 1
        and absentPicker.lines[1]:find(spec.prefix, 1, true) == 1,
        spec.global .. " logs missing ItemPickerJava after injection without aborting")

    for _, missing in ipairs({ "all", "male", "female" }) do
        local tables = {}
        if missing ~= "all" then
            tables.all = {}
            if missing ~= "male" then tables.all.inventorymale = { items = {} } end
            if missing ~= "female" then tables.all.inventoryfemale = { items = {} } end
        end
        local skipped = loadModule(spec, { distributions = tables })
        skipped.module.apply()
        expect(skipped.parseCalls() == 0, spec.global .. " missing " .. missing .. " table skips Parse")
        expect(#skipped.lines == 1 and skipped.lines[1]:find(spec.prefix, 1, true) == 1,
            spec.global .. " missing " .. missing .. " table emits its warning")
    end
end
return assertions
