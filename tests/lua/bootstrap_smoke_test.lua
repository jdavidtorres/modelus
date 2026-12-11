local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local bootCallback, bootAdds, bootLines = nil, 0, {}
local bootstrapEnvironment = setmetatable({
    require = function() end,
    print = function(line) bootLines[#bootLines + 1] = line end,
    Events = { OnGameBoot = { Add = function(callback)
        bootAdds = bootAdds + 1
        bootCallback = callback
    end } },
}, { __index = _G })
local bootstrapChunk = assert(loadfile("mods/modelus/common/media/lua/shared/ModelusBootstrap.lua"))
setfenv(bootstrapChunk, bootstrapEnvironment)
bootstrapChunk()
expect(bootAdds == 1 and type(bootCallback) == "function", "bootstrap registers one OnGameBoot callback")
bootCallback()
local expectedLines = {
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
    "[Modelus] casual-reloading: active",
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
expect(#bootLines == 24, "bootstrap emits all 24 messages")
for index, line in ipairs(expectedLines) do
    expect(bootLines[index] == line, "bootstrap line " .. tostring(index) .. " remains byte-identical and ordered")
end
local throwingBootAttempts = 0
local throwingBootEnv = setmetatable({
    require = function() end,
    print = function() throwingBootAttempts = throwingBootAttempts + 1; error("deliberate bootstrap sink failure") end,
    Events = { OnGameBoot = { Add = function(callback) bootCallback = callback end } },
}, { __index = _G })
local throwingBootChunk = assert(loadfile("mods/modelus/common/media/lua/shared/ModelusBootstrap.lua"))
setfenv(throwingBootChunk, throwingBootEnv)
throwingBootChunk()
local bootOk = pcall(bootCallback)
expect(bootOk and throwingBootAttempts == 24,
    "throwing bootstrap output sink does not interrupt the full boot callback")

local metadata = assert(io.open("mods/modelus/common/mod.info", "r"))
local metadataText = metadata:read("*a")
metadata:close()
local expectedVersion = assert(metadataText:match("modversion=([%d%.]+)"))
local expectedText = expectedVersion
local originalCalls, drawn = 0, nil
local mainScreen = {
    render = function() originalCalls = originalCalls + 1 end,
    drawTextRight = function(_, ...)
        drawn = {...}
    end,
}
local mainLines = {}
local mainEnvironment = setmetatable({
    require = function() end,
    MainScreen = mainScreen,
    UIFont = { Medium = "medium" },
    getCore = function() return {
        getScreenWidth = function() return 800 end,
        getScreenHeight = function() return 600 end,
    } end,
    getTextManager = function() return {
        getFontFromEnum = function(_, font) expect(font == "medium", "MainScreen uses the existing font"); return {
            getLineHeight = function() return 12 end,
        } end,
        MeasureStringX = function(_, font, text)
            expect(font == "medium", "MainScreen measures text with the existing font")
            expect(text == expectedText, "rendered version and hint match mod metadata")
            return 50
        end,
    } end,
    print = function(line) mainLines[#mainLines + 1] = line end,
}, { __index = _G })
local mainChunk = assert(loadfile("mods/modelus/common/media/lua/client/ModelusMainScreen.lua"))
setfenv(mainChunk, mainEnvironment)
mainChunk()
mainScreen:render()
expect(originalCalls == 1, "patched MainScreen render invokes the original once")
expect(drawn[1] == expectedText and drawn[2] == 790 and drawn[3] == 563
    and drawn[4] == 0.4 and drawn[5] == 0.8 and drawn[6] == 1.0 and drawn[7] == 1.0
    and drawn[8] == "medium", "MainScreen retains version text, coordinates, font, and colors")
expect(#mainLines == 1
    and mainLines[1] == "[Modelus] MainScreen monkey patched to show Modelus version.",
    "MainScreen startup line remains unchanged")
return assertions
