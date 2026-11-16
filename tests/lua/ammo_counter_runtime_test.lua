local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local callback
local draws, lines, countReads, mutations = {}, {}, 0, 0
local debugEnabled = false
local weapon = {
    isRanged = function() return true end,
    getCurrentAmmoCount = function() return 4 end,
    getMaxAmmo = function() return 12 end,
    getAmmoType = function() return "Base.Bullets9mm" end,
    isJammed = function() return false end,
    isRoundChambered = function() return true end,
}
local inventory = {
    getCountTypeRecurse = function(_, key)
        expect(key == "Bullets9mm", "reserve query strips the Base namespace")
        countReads = countReads + 1
        return 7
    end,
    DoRemoveItem = function() mutations = mutations + 1 end,
    AddItem = function() mutations = mutations + 1 end,
}
local player = {
    aiming = true, dead = false,
    isDead = function(self) return self.dead end,
    isAiming = function(self) return self.aiming end,
    getPrimaryHandItem = function() return weapon end,
    getInventory = function() return inventory end,
}
local drawObject
local environment = setmetatable({
    Events = { OnRenderTick = { Add = function(fn) callback = fn end } },
    getSpecificPlayer = function(index) expect(index == 0, "render callback reads only player zero"); return player end,
    getMouseX = function() return 100 end, getMouseY = function() return 200 end,
    instanceof = function(value, class) return class == "HandWeapon" and value == weapon end,
    UIFont = { Small = "small" },
    TextDrawObject = { new = function()
        drawObject = {
            setDefaultColors = function(_, ...) drawObject.colors = {...} end,
            ReadString = function(_, ...) drawObject.read = {...} end,
            AddBatchedDraw = function(_, ...) draws[#draws + 1] = {...} end,
        }
        return drawObject
    end },
    getDebug = function() return debugEnabled end,
    print = function(line) lines[#lines + 1] = line end,
}, { __index = _G })
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/ammo-counter/AmmoCounter.lua"))
setfenv(chunk, environment)
chunk()
expect(type(callback) == "function", "OnRenderTick registers one callable callback")

player.aiming = false
callback()
player.aiming, player.dead = true, true
callback()
player.dead = false
weapon.isRanged = function() return false end
callback()
expect(#draws == 0, "not aiming, dead, and unarmed/non-ranged states draw nothing")
weapon.isRanged = function() return true end

callback()
expect(#draws == 1 and drawObject.read[1] == "small" and drawObject.read[2] == "4 / 12 + 7"
    and drawObject.read[3] == -1, "loaded state uses the existing text and ReadString contract")
expect(draws[1][1] == 115 and draws[1][2] == 215 and draws[1][3] == true,
    "render uses cursor offsets and batched draw")
expect(drawObject.colors[1] == 1 and drawObject.colors[2] == 1 and drawObject.colors[3] == 1
    and drawObject.colors[4] == 0.9, "text object initializes its default color once")
local originalObject = drawObject
debugEnabled = true
for _ = 1, 29 do callback() end
expect(countReads == 1, "reserve cache is reused before the 30-frame refresh")
callback()
expect(countReads == 2 and drawObject == originalObject, "reserve refreshes at the 30-frame boundary and reuses text object")
expect(#lines == 1 and lines[1]:find("[Modelus][AmmoCounter] reserve scan:", 1, true) == 1,
    "enabled debug output preserves the AmmoCounter prefix")

weapon.isJammed = function() return true end
callback()
expect(drawObject.read[2] == "JAMMED", "jammed state takes precedence in HUD text")
weapon.isJammed = function() return false end
weapon.getCurrentAmmoCount = function() return 0 end
weapon.isRoundChambered = function() return false end
callback()
expect(drawObject.read[2] == "EMPTY", "unchambered zero-ammo state renders EMPTY")
expect(mutations == 0, "ammo HUD does not mutate inventory")
return assertions
