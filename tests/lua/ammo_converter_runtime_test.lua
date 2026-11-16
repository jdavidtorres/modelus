local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local callbacks, queued, lines, removed, added = {}, {}, {}, {}, {}
local items = {}
local function list(values)
    return {
        size = function() return #values end,
        get = function(_, index) return values[index + 1] end,
    }
end
local function newItem(fullType, inventory)
    local item = { fullType = fullType, container = inventory }
    function item:getContainer() return self.container end
    return item
end
local inventory = {}
function inventory:getItemCountRecurse(key)
    local count = 0
    for _, item in ipairs(items) do
        if item.fullType == "Base." .. key then count = count + 1 end
    end
    return count
end
function inventory:getSomeTypeRecurse(key, requested)
    local result = {}
    for _, item in ipairs(items) do
        if item.fullType == "Base." .. key and #result < requested then result[#result + 1] = item end
    end
    return list(result)
end
function inventory:DoRemoveItem(item)
    removed[#removed + 1] = item
    for index, current in ipairs(items) do
        if current == item then table.remove(items, index); return end
    end
    error("item not in inventory")
end
function inventory:AddItem(fullType)
    local item = newItem(fullType, inventory)
    items[#items + 1] = item
    added[#added + 1] = item
    return item
end

local weapon = {
    getAmmoType = function() return "Base.Bullets9mm" end,
    isRanged = function() return true end,
}
local player = {
    getInventory = function() return inventory end,
    getPrimaryHandItem = function(self) return self.weapon end,
    isAttacking = function() return false end,
    isStrafing = function() return false end,
    isRunning = function() return false end,
}
player.weapon = weapon
local baseAction = {
    derive = function(base, name)
        local derived = { Type = name }
        derived.__index = derived
        return setmetatable(derived, { __index = base })
    end,
    new = function(self, character) return setmetatable({ character = character }, self) end,
    start = function() end, stop = function() end,
    perform = function(self) self.nativePerformed = true end,
}
local environment
environment = setmetatable({
    require = function(name)
        if name == "TimedActions/ISBaseTimedAction" or name == "TimedActions/ISTimedActionQueue" then
            return true
        end
        if name == "ammo-converter/AmmoConverterCatalog.generated"
                or name == "AmmoConverterCatalog.generated" then
            local catalogChunk = assert(loadfile(
                "mods/modelus/common/media/lua/shared/ammo-converter/AmmoConverterCatalog.generated.lua"))
            setfenv(catalogChunk, environment)
            catalogChunk()
            return true
        end
        return nil
    end,
    Events = {
        OnPlayerUpdate = { Add = function(callback) callbacks.update = callback end },
        OnContainerUpdate = { Add = function(callback) callbacks.container = callback end },
    },
    ISBaseTimedAction = baseAction,
    ISTimedActionQueue = {
        isPlayerDoingAction = function() return false end,
        add = function(action) queued[#queued + 1] = action end,
    },
    instanceof = function(value, class)
        return class == "HandWeapon" and type(value) == "table"
            and type(value.getAmmoType) == "function" and type(value.isRanged) == "function"
    end,
    print = function(line) lines[#lines + 1] = line end,
    sendRemoveItemFromContainer = function() end,
}, { __index = _G })
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/ammo-converter/AmmoConverter.lua"))
setfenv(chunk, environment)
chunk()
expect(type(callbacks.update) == "function" and type(callbacks.container) == "function",
    "converter registers update and container callbacks")
expect(#lines > 0 and lines[1]:find("[Modelus][AmmoConverter]", 1, true) == 1,
    "successful Lua catalog load emits the established startup prefix")

items[#items + 1] = newItem("Base.Bullets45", inventory)
items[#items + 1] = newItem("Base.Bullets45", inventory)
callbacks.update(player)
expect(#queued == 0, "converter waits for the initial poll interval")
callbacks.container({})
callbacks.update(player)
expect(#queued == 1, "container update nudges the idle conversion poll")
local conversion = queued[1]
expect(conversion.plan.totalToCreate == 2 and conversion.plan.sources[1].srcType == "Base.Bullets45",
    "actual Lua catalog builds a two-round compatible-source conversion plan")
local originalOne, originalTwo = items[1], items[2]
conversion:perform()
expect(#removed == 2 and removed[1] == originalOne and removed[2] == originalTwo,
    "conversion removes the exact original source item references")
expect(#added == 2 and added[1].fullType == "Base.Bullets9mm" and added[2].fullType == "Base.Bullets9mm",
    "conversion adds two target rounds through the Lua inventory API")
expect(conversion.nativePerformed == true, "successful conversion completes the native timed action")

local beforeQueue = #queued
player.weapon = nil
callbacks.container({})
callbacks.update(player)
expect(#queued == beforeQueue, "missing weapon creates no action")
player.weapon = {
    getAmmoType = function() return "Base.UnknownAmmo" end,
    isRanged = function() return true end,
}
callbacks.container({})
callbacks.update(player)
expect(#queued == beforeQueue, "unknown target creates no action")

player.weapon = {
    getAmmoType = function() return "Base.Bullets9mm" end,
    isRanged = function() return true end,
}
callbacks.container({})
for _ = 1, 180 do callbacks.update(player) end
for _ = 1, 180 do callbacks.update(player) end
expect(#queued == beforeQueue, "no compatible source creates no action")
local noSourceCount = 0
for _, line in ipairs(lines) do
    if line:find("reason=no-sources", 1, true) then noSourceCount = noSourceCount + 1 end
end
expect(noSourceCount == 1, "no-source diagnostics remain deduplicated: "
    .. tostring(noSourceCount) .. " / " .. table.concat(lines, " || "))

environment.print = function() error("deliberate converter diagnostic sink failure") end
items[#items + 1] = newItem("Base.Bullets45", inventory)
items[#items + 1] = newItem("Base.Bullets45", inventory)
callbacks.container({})
callbacks.update(player)
expect(#queued == beforeQueue + 1, "throwing converter log sink does not block queueing")
queued[#queued]:perform()
expect(#removed == 4 and #added == 4 and queued[#queued].nativePerformed == true,
    "throwing converter log sink does not interrupt item conversion or timed-action completion")

local fallbackLines, fallbackRegistrations = {}, 0
local fallbackActionBase = {
    derive = function(base, name)
        local derived = { Type = name }
        derived.__index = derived
        return setmetatable(derived, { __index = base })
    end,
}
local fallbackEnvironment = setmetatable({
    AmmoConverterCatalog_Generated = nil,
    require = function(name)
        if name == "TimedActions/ISBaseTimedAction"
                or name == "TimedActions/ISTimedActionQueue" then return true end
        return nil
    end,
    ISBaseTimedAction = fallbackActionBase,
    Events = {
        OnPlayerUpdate = { Add = function() fallbackRegistrations = fallbackRegistrations + 1 end },
        OnContainerUpdate = { Add = function() fallbackRegistrations = fallbackRegistrations + 1 end },
    },
    print = function(line) fallbackLines[#fallbackLines + 1] = line end,
}, { __index = _G })
local fallbackChunk = assert(loadfile("mods/modelus/common/media/lua/client/ammo-converter/AmmoConverter.lua"))
setfenv(fallbackChunk, fallbackEnvironment)
fallbackChunk()
expect(fallbackRegistrations == 2 and #fallbackLines == 2
    and fallbackLines[1] == "[Modelus][AmmoConverter] [ERROR] AmmoConverterCatalog.generated.lua not found or invalid."
    and fallbackLines[2] == "[Modelus][AmmoConverter] loaded (idle targetMin=500)",
    "missing Lua catalog emits the exact fallback/startup messages and retains both event registrations")
return assertions
