local UnitEnvironment = ...
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local callback, registrations, lines = nil, 0, {}
local bootstrap = UnitEnvironment.new({
    Events = { OnGameBoot = { Add = function(fn)
        registrations = registrations + 1
        callback = fn
    end } },
}, { ["modelus-core/Diagnostics"] = { writeLine = function(line) lines[#lines + 1] = line end } })
UnitEnvironment.loadFile("mods/modelus/common/media/lua/shared/ModelusBootstrap.lua", bootstrap)
expect(registrations == 1 and type(callback) == "function", "one boot callback is registered")
callback()
local expected = {
    "[Modelus] Lua bootstrap started",
    "[Modelus] better-condition:   registered (condition on equip and melee zombie hits)",
    "[Modelus] ammo-converter:   active (auto-converts ammo on idle)",
    "[Modelus] weight-reducer:   registered (partial carried-item reduction; see reducer diagnostics)",
    "[Modelus] ammo-loot-drop:   active",
    "[Modelus] ammo-loot-drop-box: active",
    "[Modelus] ammo-loot-drop-carton: active",
    "[Modelus] auto-reload:      active (reloads empty equipped firearms and attempts native unjamming)",
    "[Modelus] dual-back:        registered (two long-weapon back slots)",
    "[Modelus] auto-drink:       active (drinks soda/juice/water when thirsty)",
    "[Modelus] auto-eat:         active (eats prepared meals when hungry)",
    "[Modelus] free-hotwiring:   active",
    "[Modelus] equipped-container-coupling: active (hotbar couples items inside equipped containers)",
    "[Modelus] strength-carry-bonus: configured (+5 kg per Strength level; single-player)",
    "[Modelus] ammo-hud-counter:     active (shows ammo near cursor while aiming)",
    "[Modelus] auto-consolidate:     active (combines partial drainable quantities)",
    "[Modelus] auto-tailoring: registered (worn clothing only)",
    "[Modelus] auto-loot:          active (collects selected item types)",
    "[Modelus] auto-tidy:          registered (supported firearm, eating, drinking and tailoring contexts)",
    "[Modelus] nearby-loot:        active (manual nearby container contents)",
    "[Modelus] clothing-comfort:   registered (Nimble 5 and Strength 5)",
    "[Modelus] improvised-suppressor: right-click a choke with an empty soda bottle and duct tape to make a suppressor",
    "[Modelus] Bootstrap complete (Lua-only runtime)",
}
expect(#lines == #expected, "bootstrap emits all messages")
for index, line in ipairs(expected) do
    expect(lines[index] == line, "bootstrap message remains ordered: " .. index)
end

local order, drawn, output = {}, nil, {}
local screen = {
    render = function() order[#order + 1] = "vanilla" end,
    drawTextRight = function(_, ...) order[#order + 1] = "draw"; drawn = { ... } end,
}
local environment = UnitEnvironment.new({
    MainScreen = screen,
    UIFont = { Medium = "medium" },
    getCore = function() return {
        getScreenWidth = function() return 800 end,
        getScreenHeight = function() return 600 end,
    } end,
    getTextManager = function() return {
        getFontFromEnum = function(_, font)
            expect(font == "medium", "screen uses existing font")
            return { getLineHeight = function() return 12 end }
        end,
        MeasureStringX = function(_, font, text)
            expect(font == "medium" and text == "0.21.0", "screen measures version with existing font")
            return 50
        end,
    } end,
}, { ["modelus-core/Diagnostics"] = { writeLine = function(line) output[#output + 1] = line end } })
UnitEnvironment.loadFile("mods/modelus/common/media/lua/client/ModelusMainScreen.lua", environment)
screen:render()
expect(#order == 2 and order[1] == "vanilla" and order[2] == "draw", "vanilla render precedes drawing")
expect(drawn[1] == "0.21.0" and drawn[2] == 790 and drawn[3] == 563
    and drawn[4] == 0.4 and drawn[5] == 0.8 and drawn[6] == 1 and drawn[7] == 1
    and drawn[8] == "medium", "screen retains version, coordinates, font, and colors")
expect(#output == 1 and output[1] == "[Modelus] MainScreen monkey patched to show Modelus version.",
    "screen startup message remains unchanged")
return assertions
