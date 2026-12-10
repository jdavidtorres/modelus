local root = os.getenv("MODELUS_VANILLA_LUA_DIR")
if root == nil then
    print("SKIP multi-satchel native-source suite: MODELUS_VANILLA_LUA_DIR is not set")
    return 0
end
assert(root ~= "", "multi-satchel native-source suite: MODELUS_VANILLA_LUA_DIR fixture is empty")
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, "multi-satchel native-source suite: " .. message)
end
local expectedBindings = {
    Bag_Satchel = "container", Bag_SatchelPhoto = "container",
    Bag_Satchel_Fishing = "container", Bag_Satchel_Medical = "container",
    Bag_Satchel_Military = "container", Bag_Satchel_Mail = "container",
    Bag_Satchel_Leather = "container", Bag_ClothSatchel_Burlap = "container",
    Bag_ClothSatchel_Cotton = "container", Bag_ClothSatchel_Denim = "container",
    Bag_ClothSatchel_DenimBlack = "container", Bag_ClothSatchel_DenimLight = "container",
    Bag_HideSatchel = "container", Bag_LeatherWaterBag = "clothing",
    CanteenCowboy = "clothing",
}
local bindings, seenItems = {}, {}
local function readSatchelBindings(filename)
    local path = root .. "/../scripts/generated/items/" .. filename
    local file = io.open(path, "r")
    expect(file ~= nil, "fixture missing " .. path)
    local source = file:read("*a")
    file:close()
    source = source:gsub("/%*.-%*/", ""):gsub("//[^\n]*", "")
    expect(source:match("^%s*module%s+Base%s*{") ~= nil, "expected module Base in " .. path)
    local depth, name, itemDepth, fields = 0, nil, nil, nil
    for line in (source .. "\n"):gmatch("([^\n]*)\n") do
        local itemName = line:match("^%s*item%s+([%w_]+)%s*$")
        if itemName and depth == 1 then
            if expectedBindings[itemName] then
                expect(not seenItems[itemName], "duplicate item identity Base." .. itemName)
                seenItems[itemName] = true
            end
            name, fields = itemName, {}
        end
        local opens = select(2, line:gsub("{", ""))
        local closes = select(2, line:gsub("}", ""))
        if name and not itemDepth and opens > 0 then itemDepth = depth + 1 end
        if name and itemDepth and depth == itemDepth then
            local key, value = line:match("^%s*([%w_]+)%s*=%s*([^,]+),")
            if key and (key == "ItemType" or key == "CanBeEquipped"
                    or key == "BodyLocation" or key == "Tags") then
                fields[key] = value:match("^%s*(.-)%s*$")
            end
        end
        depth = depth + opens - closes
        if name and itemDepth and depth < itemDepth then
            if fields.CanBeEquipped == "base:satchel" or fields.BodyLocation == "base:satchel" then
                local kind = expectedBindings[name]
                expect(kind ~= nil, "unexpected SATCHEL binding Base." .. name .. " in " .. path)
                expect(bindings[name] == nil, "duplicate SATCHEL binding Base." .. name)
                expect(fields.ItemType == "base:" .. kind, "incorrect ItemType for Base." .. name)
                expect((kind == "container" and fields.CanBeEquipped == "base:satchel"
                        and fields.BodyLocation ~= "base:satchel")
                    or (kind == "clothing" and fields.BodyLocation == "base:satchel"
                        and fields.CanBeEquipped ~= "base:satchel"),
                    "incorrect SATCHEL property for Base." .. name)
                bindings[name] = fields
            end
            name, itemDepth, fields = nil, nil, nil
        end
    end
    expect(depth == 0 and name == nil, "unbalanced item source " .. path)
end
readSatchelBindings("container.txt")
readSatchelBindings("clothing.txt")
local containerCount, clothingCount = 0, 0
for name, kind in pairs(expectedBindings) do
    expect(bindings[name] ~= nil, "missing SATCHEL binding Base." .. name)
    if kind == "container" then containerCount = containerCount + 1 else clothingCount = clothingCount + 1 end
end
expect(containerCount == 13 and clothingCount == 2, "incorrect SATCHEL binding totals")
local files = {
    ["ISBaseObject"] = "shared/ISBaseObject.lua",
    ["TimedActions/ISBaseTimedAction"] = "shared/TimedActions/ISBaseTimedAction.lua",
    ["TimedActions/ISWearClothing"] = "shared/TimedActions/ISWearClothing.lua",
    ["TimedActions/ISUnequipAction"] = "shared/TimedActions/ISUnequipAction.lua",
    ["TimedActions/ISEquipWeaponAction"] = "shared/TimedActions/ISEquipWeaponAction.lua",
    ["TimedActions/ISTransferAction"] = "shared/TimedActions/ISTransferAction.lua",
    ["TimedActions/ISDropWorldItemAction"] = "shared/TimedActions/ISDropWorldItemAction.lua",
    ["NPCs/BodyLocations"] = "shared/NPCs/BodyLocations.lua",
    ["ISUI/ISInventoryPaneContextMenu"] = "client/ISUI/ISInventoryPaneContextMenu.lua",
    ["BuildingObjects/ISPlace3DItemCursor"] = "server/BuildingObjects/ISPlace3DItemCursor.lua",
}
for name, path in pairs(files) do
    local file = io.open(root .. "/" .. path, "r")
    expect(file ~= nil, "fixture missing " .. path .. " under " .. root)
    file:close()
end

local function fixture()
    local env, cache, groups, logs = {}, {}, {}, {}
    for _, key in ipairs({"assert", "error", "ipairs", "pairs", "next", "pcall", "xpcall",
            "type", "tostring", "tonumber", "select", "setmetatable", "getmetatable",
            "rawget", "rawset", "rawequal", "unpack"}) do
        env[key] = _G[key]
    end
    env.unpack = table.unpack or unpack
    env.table = {insert = table.insert, remove = table.remove, sort = table.sort,
        concat = table.concat, unpack = table.unpack or unpack}
    env.string = {byte = string.byte, char = string.char, find = string.find, format = string.format,
        gmatch = string.gmatch, gsub = string.gsub, len = string.len, lower = string.lower,
        match = string.match, sub = string.sub, upper = string.upper}
    env.math = {abs = math.abs, ceil = math.ceil, floor = math.floor, max = math.max,
        min = math.min, random = math.random, huge = math.huge}
    env._G = env
    env.ItemBodyLocation = setmetatable({}, {__index = function(t, key)
        local token = {}; rawset(t, key, token); return token
    end})
    env.ItemTag = {WEARABLE = {}, REPLACE_PRIMARY = {}}
    local function makeGroup()
        local slots, group = {}, {order = {}, exclusive = {}}
        function group:getOrCreateLocation(id)
            assert(id ~= nil, "location id required")
            if not slots[id] then
                local slot = {multi = false, writes = 0, index = #group.order + 1}
                function slot:setMultiItem(value) self.multi = value; self.writes = self.writes + 1 end
                function slot:isMultiItem() return self.multi end
                slots[id] = slot
                group.order[#group.order + 1] = id
            end
            return slots[id]
        end
        function group:getLocation(id) return slots[id] end
        function group:setMultiItem(id, value) assert(slots[id], "unregistered location"):setMultiItem(value) end
        function group:isMultiItem(id) return assert(slots[id], "unregistered location"):isMultiItem() end
        function group:setExclusive(first, second)
            self.exclusive[first] = self.exclusive[first] or {}
            self.exclusive[second] = self.exclusive[second] or {}
            self.exclusive[first][second], self.exclusive[second][first] = true, true
        end
        function group:setHideModel() end
        function group:setAltModel() end
        return group
    end
    env.BodyLocations = {reset = function() groups = {} end, getGroup = function(name)
        if not groups[name] then groups[name] = makeGroup() end
        return groups[name]
    end}
    local function event()
        local callbacks = {}
        local result = {callbacks = callbacks, addCalls = 0}
        result.Add = function(callback) result.addCalls = result.addCalls + 1; callbacks[#callbacks + 1] = callback end
        result.Remove = function(callback)
            for index, value in ipairs(callbacks) do
                if value == callback then table.remove(callbacks, index); return end
            end
        end
        return result
    end
    env.Events = {OnGameBoot = event(), OnGameStart = event()}
    env.isClient = function() return false end
    env.isServer = function() return false end
    env.getSpecificPlayer = function() return nil end
    env.getCell = function() return {} end
    env.triggerEvent = function() end
    env.instanceof = function() return false end
    env.print = function(line) logs[#logs + 1] = line end
    env.require = function(name)
        if cache[name] ~= nil then return cache[name] end
        local path = files[name]
        if not path then error("multi-satchel native-source suite: unexpected require " .. tostring(name)) end
        local fullPath = root .. "/" .. path
        local chunk = assert(loadfile(fullPath), "multi-satchel native-source suite: fixture " .. fullPath)
        setfenv(chunk, env)
        local result = chunk()
        cache[name] = result == nil and true or result
        return cache[name]
    end
    local function loadFeature()
        local chunk = assert(loadfile("mods/modelus/common/media/lua/client/multi-satchel/MultiSatchel.lua"))
        setfenv(chunk, env)
        return chunk()
    end
    return env, logs, loadFeature
end

do
    local old = rawget(_G, "__modelus_satchel_host_sentinel")
    _G.__modelus_satchel_host_sentinel = true
    local env = fixture()
    local probe = assert((loadstring or load)("return __modelus_satchel_host_sentinel, _G == _G._G"))
    setfenv(probe, env)
    local sentinel, ownGlobal = probe()
    _G.__modelus_satchel_host_sentinel = old
    expect(sentinel == nil and ownGlobal, "sandbox does not inherit host globals")
    env.require("TimedActions/ISWearClothing")
    expect(env.ISWearClothing ~= _G.ISWearClothing, "native action table belongs to sandbox")
    expect(env.getPlayerInventory == nil, "unset game API stays unset in sandbox")
end

do
    local env, _, loadFeature = fixture()
    loadFeature()
    local inventory = env.require("modelus-core/Inventory")
    local a, b, location = {}, {}, {}
    local entries = {a, b}
    local worn = {}
    function worn:size(...) assert(select("#", ...) == 0); return #entries end
    function worn:getItemByIndex(index, ...) assert(select("#", ...) == 0); return entries[index + 1] end
    function worn:getLocation(item, ...) assert(select("#", ...) == 0); return location end
    local player = {getWornItems = function() return worn end}
    local snapshot, collection = inventory.wornEntries(player)
    expect(collection == worn and #snapshot == 2 and snapshot[1].item == a and snapshot[2].item == b
        and snapshot[1].location == location and snapshot[2].location == location,
        "ordered worn snapshot uses native arity and distinct object identities")
    entries = {}
    snapshot = inventory.wornEntries(player)
    expect(snapshot ~= nil and #snapshot == 0, "readable empty worn collection is distinct from failure")
    entries = {a, a}
    expect(inventory.wornEntries(player) == nil, "duplicate worn object fails closed")
    function worn:size() return -1 end
    expect(inventory.wornEntries(player) == nil, "invalid worn size fails closed")
end

do
    local oldEnv, _, oldFeature = fixture()
    oldFeature()
    local oldGroup = oldEnv.BodyLocations.getGroup("Human")
    local oldSlot = oldGroup:getLocation(oldEnv.ItemBodyLocation.SATCHEL)
    local a, b = {contents = "saved A"}, {contents = "saved B"}
    local function saveReferences(records)
        if #records > 127 then error("too many worn items") end
        local saved = {}
        for index, record in ipairs(records) do saved[index] = {item = record.item, location = "SATCHEL"} end
        return saved
    end
    local saved = saveReferences({{item = a}, {item = b}})
    local tooMany = {}
    for index = 1, 128 do tooMany[index] = {item = {}} end
    expect(not pcall(saveReferences, tooMany), "native-style save rejects more than 127 worn references")
    local env, _, feature = fixture()
    local group = env.BodyLocations.getGroup("Human")
    local id = env.ItemBodyLocation.SATCHEL
    local records, locations = {}, {}
    local worn = {}
    function worn:getBodyLocationGroup() return group end
    function worn:size() return #records end
    function worn:getItemByIndex(index) return records[index + 1] end
    function worn:getLocation(item) return locations[item] end
    function worn:setItem(location, item)
        if not group:getLocation(location):isMultiItem() then
            for index, prior in ipairs(records) do
                if locations[prior] == location then
                    locations[prior] = nil
                    table.remove(records, index)
                    break
                end
            end
        end
        if item == nil then return end
        for index, prior in ipairs(records) do
            if prior == item then table.remove(records, index); break end
        end
        records[#records + 1], locations[item] = item, location
    end
    local player = {getPlayerNum = function() return 0 end, getWornItems = function() return worn end}
    feature()
    local slot = group:getLocation(id)
    expect(env ~= oldEnv and group ~= oldGroup and slot ~= oldSlot and slot:isMultiItem(),
        "fresh Lua state activates new group and slot before replay")
    local freshWear = env.ISWearClothing.complete
    oldSlot:setMultiItem(false)
    env.Events.OnGameBoot.callbacks[1]()
    expect(slot:isMultiItem(), "old slot state does not affect the fresh group before replay")
    for _, entry in ipairs(saved) do worn:setItem(env.ItemBodyLocation[entry.location], entry.item) end
    env.getSpecificPlayer = function() return player end
    env.Events.OnGameBoot.callbacks[1]()
    env.Events.OnGameStart.callbacks[1]()
    env.Events.OnGameBoot.callbacks[1]()
    env.Events.OnGameStart.callbacks[1]()
    expect(worn:size() == 2 and worn:getItemByIndex(0) == a and worn:getItemByIndex(1) == b
        and worn:getLocation(a) == id and worn:getLocation(b) == id
        and a.contents == "saved A" and b.contents == "saved B", "new worn collection replays exact references")
    expect(#env.Events.OnGameBoot.callbacks == 1 and #env.Events.OnGameStart.callbacks == 1
        and env.Events.OnGameBoot.addCalls == 1 and env.Events.OnGameStart.addCalls == 1
        and env.ISWearClothing.complete == freshWear and #oldEnv.Events.OnGameBoot.callbacks == 1,
        "fresh state owns one independent hook set")
end

do
    local env, _, loadFeature = fixture()
    local global = env.BodyLocations.getGroup("Human")
    local playerGroup = env.BodyLocations.getGroup("PlayerFixture")
    local worn = {getBodyLocationGroup = function() return playerGroup end}
    local player = {getPlayerNum = function() return 0 end, getWornItems = function() return worn end}
    env.getSpecificPlayer = function() return player end
    loadFeature()
    local id = env.ItemBodyLocation.SATCHEL
    expect(global ~= playerGroup and global:getLocation(id):isMultiItem()
        and playerGroup:getLocation(id):isMultiItem(), "distinct global and player groups are both activated")
    expect(global:getLocation(id).writes == 1 and playerGroup:getLocation(id).writes == 1,
        "distinct groups receive one activation each")
end

do
    local env, _, loadFeature = fixture()
    local global = env.BodyLocations.getGroup("Human")
    local worn = {getBodyLocationGroup = function() return global end}
    local player = {getPlayerNum = function() return 0 end, getWornItems = function() return worn end}
    env.getSpecificPlayer = function() return player end
    loadFeature()
    local slot = global:getLocation(env.ItemBodyLocation.SATCHEL)
    expect(slot:isMultiItem() and slot.writes == 1, "shared player and global group has one write")
end

do
    local env, _, loadFeature = fixture()
    loadFeature()
    local id = env.ItemBodyLocation.SATCHEL
    local oldGroup = env.BodyLocations.getGroup("Human")
    local oldSlot = oldGroup:getLocation(id)
    local first, second = {contents = "first"}, {contents = "second"}
    env.BodyLocations.reset()
    local newGroup = env.BodyLocations.getGroup("Human")
    expect(newGroup ~= oldGroup and newGroup:getLocation(id) == nil, "reset discards prior group")
    env.Events.OnGameBoot.callbacks[1]()
    local newSlot = newGroup:getLocation(id)
    expect(newSlot ~= oldSlot and newSlot:isMultiItem(), "new group is multi before saved identities replay")
    local replay = {}
    local function setItem(item)
        if not newSlot:isMultiItem() then replay = {} end
        replay[#replay + 1] = item
    end
    setItem(first); setItem(second)
    env.Events.OnGameStart.callbacks[1]()
    expect(#replay == 2 and replay[1] == first and replay[2] == second
        and first.contents == "first" and second.contents == "second",
        "replay retains both original references and their contents")
    expect(#env.Events.OnGameBoot.callbacks == 1 and #env.Events.OnGameStart.callbacks == 1,
        "reset callbacks do not register duplicates")
end

do
    local env, logs, loadFeature = fixture()
    local group = env.BodyLocations.getGroup("Human")
    local slotId = env.ItemBodyLocation.SATCHEL
    expect(group:getLocation(slotId) == nil, "SATCHEL starts unregistered")
    expect(not pcall(function() group:isMultiItem(slotId) end), "group rejects unregistered lookup")
    expect(not pcall(function() group:setMultiItem(slotId, true) end), "group rejects unregistered write")
    env.require("TimedActions/ISWearClothing")
    env.require("TimedActions/ISUnequipAction")
    env.require("TimedActions/ISEquipWeaponAction")
    env.require("TimedActions/ISTransferAction")
    local originals = {env.ISWearClothing.complete, env.ISWearClothing.isAlreadyEquipped,
        env.ISUnequipAction.complete, env.ISEquipWeaponAction.complete,
        env.ISTransferAction.removeItemOnCharacter}
    local feature = loadFeature()
    local slot = group:getLocation(slotId)
    expect(slot ~= nil and slot:isMultiItem(), "feature activates slot before vanilla declaration")
    local wrappers = {env.ISWearClothing.complete, env.ISWearClothing.isAlreadyEquipped,
        env.ISUnequipAction.complete, env.ISEquipWeaponAction.complete,
        env.ISTransferAction.removeItemOnCharacter}
    for index = 1, 5 do expect(wrappers[index] ~= originals[index], "native method wrapped " .. index) end
    expect(type(feature.install) == "function" and feature.install() == true and feature.install() == true,
        "equivalent feature install succeeds repeatedly")
    expect(#env.Events.OnGameBoot.callbacks == 1 and #env.Events.OnGameStart.callbacks == 1
        and env.Events.OnGameBoot.addCalls == 1 and env.Events.OnGameStart.addCalls == 1,
        "equivalent install registers each event once")
    env.require("NPCs/BodyLocations")
    expect(group:getLocation(slotId) == slot and slot:isMultiItem(), "vanilla retains early slot and flag")
    local declarations = 0
    for _, id in ipairs(group.order) do if id == slotId then declarations = declarations + 1 end end
    expect(declarations == 1 and not (group.exclusive[slotId] or {})[env.ItemBodyLocation.BACK]
        and not (group.exclusive[env.ItemBodyLocation.BACK] or {})[slotId],
        "vanilla retains one SATCHEL without BACK exclusivity")
    local vanilla = fixture()
    vanilla.require("NPCs/BodyLocations")
    local baselineGroup = vanilla.BodyLocations.getGroup("Human")
    for name, baselineId in pairs(vanilla.ItemBodyLocation) do
        local baselineSlot = baselineGroup:getLocation(baselineId)
        if baselineSlot then
            local currentId = env.ItemBodyLocation[name]
            local currentSlot = group:getLocation(currentId)
            expect(currentSlot ~= nil and (name == "SATCHEL" or currentSlot:isMultiItem() == baselineSlot:isMultiItem()),
                "early activation preserves native flag for " .. name)
            for otherName, baselineOther in pairs(vanilla.ItemBodyLocation) do
                local oldEdge = (baselineGroup.exclusive[baselineId] or {})[baselineOther] == true
                local newEdge = (group.exclusive[currentId] or {})[env.ItemBodyLocation[otherName]] == true
                expect(oldEdge == newEdge, "early activation preserves native exclusivity "
                    .. name .. "/" .. otherName)
            end
        end
    end
    expect(group:isMultiItem(env.ItemBodyLocation.BANDAGE) and group:isMultiItem(env.ItemBodyLocation.WOUND)
        and group:isMultiItem(env.ItemBodyLocation.ZED_DMG), "vanilla multi flags retained")
    expect(not group:isMultiItem(env.ItemBodyLocation.BACK), "BACK remains singleton")
    expect(#logs > 0 and logs[1]:find("event=install slot=base:satchel cap=2 multi=true", 1, true),
        "installation diagnostic emitted")
    expect(type(env.ISWearClothing.complete) == "function" and type(env.ISWearClothing.isAlreadyEquipped) == "function"
        and type(env.ISUnequipAction.complete) == "function" and type(env.ISEquipWeaponAction.complete) == "function"
        and type(env.ISTransferAction.removeItemOnCharacter) == "function", "real timed-action entrypoints load")
    slot:setMultiItem(false)
    env.Events.OnGameBoot.callbacks[1]()
    expect(slot:isMultiItem(), "boot independently restores multi flag")
    slot:setMultiItem(false)
    env.Events.OnGameStart.callbacks[1]()
    expect(slot:isMultiItem(), "start independently restores multi flag")
    expect(env.ISWearClothing.complete == wrappers[1] and env.ISWearClothing.isAlreadyEquipped == wrappers[2]
        and env.ISUnequipAction.complete == wrappers[3] and env.ISEquipWeaponAction.complete == wrappers[4]
        and env.ISTransferAction.removeItemOnCharacter == wrappers[5]
        and env.Events.OnGameBoot.addCalls == 1 and env.Events.OnGameStart.addCalls == 1,
        "lifecycle callbacks do not duplicate hooks")
end

do
    local env, _, loadFeature = fixture()
    env.require("NPCs/BodyLocations")
    local group = env.BodyLocations.getGroup("Human")
    local slot = group:getLocation(env.ItemBodyLocation.SATCHEL)
    expect(slot ~= nil and not slot:isMultiItem(), "vanilla initializes SATCHEL as singleton")
    local slotIndex = slot.index
    local nativeFlags = {}
    for name, id in pairs(env.ItemBodyLocation) do
        local other = group:getLocation(id)
        if other then nativeFlags[name] = other:isMultiItem() end
    end
    local back = group:isMultiItem(env.ItemBodyLocation.BACK)
    local feature = loadFeature()
    expect(feature.install() and group:getLocation(env.ItemBodyLocation.SATCHEL) == slot and slot.index == slotIndex
        and slot:isMultiItem(), "late installation preserves and activates slot")
    expect(group:isMultiItem(env.ItemBodyLocation.BACK) == back
        and group:isMultiItem(env.ItemBodyLocation.BANDAGE), "late installation preserves other flags")
    for name, flag in pairs(nativeFlags) do
        if name ~= "SATCHEL" then
            expect(group:getLocation(env.ItemBodyLocation[name]):isMultiItem() == flag,
                "late activation preserves native flag for " .. name)
        end
    end
end

do
    local env, _, loadFeature = fixture()
    env.require("TimedActions/ISWearClothing")
    local original = env.ISWearClothing.complete
    env.getCell = false
    local group = env.BodyLocations.getGroup("Human")
    local feature = loadFeature()
    expect(feature.install() == false, "missing engine API rejects installation")
    expect(group:getLocation(env.ItemBodyLocation.SATCHEL) == nil
        and #env.Events.OnGameBoot.callbacks == 0 and #env.Events.OnGameStart.callbacks == 0
        and env.ISWearClothing.complete == original,
        "failed preflight leaves slot and event hooks unchanged")
end

for _, mode in ipairs({"client", "server"}) do
    local env, _, loadFeature = fixture()
    if mode == "client" then env.isClient = function() return true end
    else env.isServer = function() return true end end
    local feature = loadFeature()
    expect(feature.install() == false and #env.Events.OnGameBoot.callbacks == 0
        and #env.Events.OnGameStart.callbacks == 0
        and env.BodyLocations.getGroup("Human"):getLocation(env.ItemBodyLocation.SATCHEL) == nil,
        mode .. " mode does not install hooks or activate slot")
end

for _, maintenanceFirst in ipairs({true, false}) do
    local env, _, loadFeature = fixture()
    env.require("TimedActions/ISEquipWeaponAction")
    local nativeCalls, maintenanceCalls = 0, 0
    env.ISEquipWeaponAction.complete = function(self, marker)
        nativeCalls = nativeCalls + 1
        return self, marker, "tail"
    end
    local function installMaintenance()
        local original = env.ISEquipWeaponAction.complete
        env.ISEquipWeaponAction.complete = function(self, ...)
            maintenanceCalls = maintenanceCalls + 1
            return original(self, ...)
        end
    end
    if maintenanceFirst then installMaintenance() end
    local feature = loadFeature()
    if not maintenanceFirst then installMaintenance() end
    local action = {item = {}, character = {}}
    local first, second, third = env.ISEquipWeaponAction.complete(action, "marker")
    expect(feature.install() and nativeCalls == 1 and maintenanceCalls == 1
        and first == action and second == "marker" and third == "tail",
        "hand completion composes with maintenance wrapper in either installation order")
end

do
    local env, _, loadFeature = fixture()
    env.require("TimedActions/ISWearClothing")
    env.require("TimedActions/ISUnequipAction")
    env.require("TimedActions/ISEquipWeaponAction")
    env.require("TimedActions/ISTransferAction")
    local slot = env.BodyLocations.getGroup("Human"):getOrCreateLocation(env.ItemBodyLocation.SATCHEL)
    slot.multi, slot.setMultiItem = true, false
    local originals = {env.ISWearClothing.complete, env.ISWearClothing.isAlreadyEquipped,
        env.ISUnequipAction.complete, env.ISEquipWeaponAction.complete,
        env.ISTransferAction.removeItemOnCharacter}
    local feature = loadFeature()
    expect(feature.install() == false and slot.multi == true, "read-only true slot rejects installation")
    expect(env.ISWearClothing.complete == originals[1] and env.ISWearClothing.isAlreadyEquipped == originals[2]
        and env.ISUnequipAction.complete == originals[3] and env.ISEquipWeaponAction.complete == originals[4]
        and env.ISTransferAction.removeItemOnCharacter == originals[5],
        "failed read-only installation restores all captured methods")
    expect(#env.Events.OnGameBoot.callbacks == 0 and #env.Events.OnGameStart.callbacks == 0,
        "failed read-only installation removes callbacks")
end

do
    local env, _, loadFeature = fixture()
    env.require("TimedActions/ISWearClothing")
    env.require("TimedActions/ISUnequipAction")
    env.require("TimedActions/ISEquipWeaponAction")
    env.require("TimedActions/ISTransferAction")
    local originals = {env.ISWearClothing.complete, env.ISWearClothing.isAlreadyEquipped,
        env.ISUnequipAction.complete, env.ISEquipWeaponAction.complete,
        env.ISTransferAction.removeItemOnCharacter}
    local slot = env.BodyLocations.getGroup("Human"):getOrCreateLocation(env.ItemBodyLocation.SATCHEL)
    local nativeRead = slot.isMultiItem
    local failRead = true
    function slot:isMultiItem()
        if self.multi and failRead then failRead = false; return false end
        return nativeRead(self)
    end
    local feature = loadFeature()
    expect(slot.multi == false and #env.Events.OnGameBoot.callbacks == 0
        and #env.Events.OnGameStart.callbacks == 0, "failed activation readback restores flag and callbacks")
    expect(env.ISWearClothing.complete == originals[1] and env.ISWearClothing.isAlreadyEquipped == originals[2]
        and env.ISUnequipAction.complete == originals[3] and env.ISEquipWeaponAction.complete == originals[4]
        and env.ISTransferAction.removeItemOnCharacter == originals[5],
        "failed activation readback restores all captured methods")
    expect(feature.install() == true and slot.multi == true, "later activation succeeds after readback recovery")
end

do
    local env, logs, loadFeature = fixture()
    env.require("TimedActions/ISWearClothing")
    local calls = 0
    env.ISWearClothing.complete = function()
        calls = calls + 1
        return true, "native-tag", nil, "tail"
    end
    local group = env.BodyLocations.getGroup("Human")
    local worn = {size = function() return 0 end, getItemByIndex = function() end,
        getLocation = function() end, getBodyLocationGroup = function() return group end}
    local item = {}
    local rootInventory = {getItems = function() return {item} end, contains = function() return true end}
    function item:getFullType() return "Base.Bag_Satchel_Medical" end
    function item:canBeEquipped() return env.ItemBodyLocation.SATCHEL end
    function item:getContainer() return rootInventory end
    function item:isBroken() return false end
    local player = {getPlayerNum = function() return 0 end, getWornItems = function() return worn end,
        getInventory = function() return rootInventory end}
    env.instanceof = function(value, kind) return value == item and kind == "InventoryContainer" end
    env.getSpecificPlayer = function() return player end
    loadFeature()
    local action = setmetatable({item = item, character = player}, {__index = env.ISWearClothing})
    local result, tag, missing, tail = action:complete()
    expect(result == true and tag == "native-tag" and missing == nil and tail == "tail" and calls == 1,
        "unverified captured Wear preserves tagged returns and is called once")
    action:complete()
    local warnings, successes = 0, 0
    for _, line in ipairs(logs) do
        if line:find("reason=wear%-verify") then warnings = warnings + 1 end
        if line:find("event=wear status=equipped", 1, true) then successes = successes + 1 end
    end
    expect(warnings == 1 and successes == 0, "unverified native success emits one bounded warning and no success")
end

for _, carrierName in ipairs({"CanteenCowboy", "Bag_LeatherWaterBag"}) do
    local env, logs, loadFeature = fixture()
    env.require("NPCs/BodyLocations")
    local group = env.BodyLocations.getGroup("Human")
    local satchel = env.ItemBodyLocation.SATCHEL
    local values, locations = {}, {}
    local worn = {}
    function worn:size() return #values end
    function worn:getItemByIndex(index) return values[index + 1] end
    function worn:getLocation(item) return locations[item] end
    function worn:getBodyLocationGroup() return group end
    function worn:setItem(location, item)
        if not group:isMultiItem(location) then
            for index, prior in ipairs(values) do
                if locations[prior] == location then
                    locations[prior] = nil
                    table.remove(values, index)
                    break
                end
            end
        end
        if item then values[#values + 1], locations[item] = item, location end
    end
    local rootInventory = {items = {}}
    function rootInventory:getItems() return self.items end
    function rootInventory:contains(item)
        for _, value in ipairs(self.items) do if value == item then return true end end
        return false
    end
    function rootInventory:setDrawDirty() end
    local player = {}
    function player:getPlayerNum() return 0 end
    function player:getInventory() return rootInventory end
    function player:getWornItems() return worn end
    function player:getWornItem(location)
        for _, item in ipairs(values) do if locations[item] == location then return item end end
    end
    function player:setWornItem(location, item) worn:setItem(location, item) end
    function player:removeFromHands() end
    function player:setIsFarming() end
    function player:getHumanVisual()
        return {getHairModel = function() return {contains = function() return false end} end}
    end
    local function item(name, container)
        local result = {container = container}
        function result:getFullType() return name end
        function result:getContainer() return rootInventory end
        function result:isBroken() return false end
        function result:hasTag() return false end
        function result:IsInventoryContainer() return self.container end
        function result:canBeEquipped() return self.container and satchel or "" end
        function result:getCategory() return self.container and "Container" or "Clothing" end
        function result:getBodyLocation() return satchel end
        function result:setJobDelta() end
        rootInventory.items[#rootInventory.items + 1] = result
        return result
    end
    local special = item("Base.Bag_Satchel_Medical", true)
    local carrier = item("Base." .. carrierName, false)
    env.instanceof = function(value, kind) return kind == "InventoryContainer" and value.container end
    env.getSpecificPlayer = function() return player end
    env.ISInventoryPage = {}
    env.ISLogSystem = {logAction = function() end}
    env.getPlayerInventory = function() return {refreshBackpacks = function() end} end
    env.ISTimedActionQueue = {getTimedActionQueue = function()
        return {onCompleted = function() end}
    end}
    loadFeature()
    local function wear(value)
        local action = setmetatable({item = value, character = player}, {__index = env.ISWearClothing})
        action:perform()
        return action:complete()
    end
    expect(bindings[carrierName].ItemType == "base:clothing" and wear(carrier)
        and logs[#logs]:find("event=wear status=equipped worn=1 special=0", 1, true),
        carrierName .. " empty wear logs the Clothing count")
    expect(wear(special) and logs[#logs]:find("event=wear status=replaced worn=1 special=1", 1, true)
        and locations[carrier] == nil and locations[special] == satchel,
        carrierName .. " to special logs native replacement counts")
    expect(wear(carrier) and logs[#logs]:find("event=wear status=replaced worn=1 special=0", 1, true)
        and locations[special] == nil and locations[carrier] == satchel,
        "special to " .. carrierName .. " logs native replacement counts")
end

local function runActionMatrix(early)
    local env, logs, loadFeature = fixture()
    if early then loadFeature() end
    env.require("NPCs/BodyLocations")
    local group = env.BodyLocations.getGroup("Human")
    local satchel, back = env.ItemBodyLocation.SATCHEL, env.ItemBodyLocation.BACK
    local list, locations, processRemoved, dropped = {}, {}, {}, {}
    local worn = {}
    function worn:size() return #list end
    function worn:getItemByIndex(i) return list[i + 1] end
    function worn:getLocation(item) return locations[item] end
    function worn:contains(item) return locations[item] ~= nil end
    function worn:getBodyLocationGroup() return group end
    function worn:remove(item)
        for i, value in ipairs(list) do if value == item then table.remove(list, i); break end end
        locations[item] = nil
    end
    function worn:setItem(location, item)
        if not group:isMultiItem(location) then
            for _, prior in ipairs(list) do
                if locations[prior] == location then self:remove(prior); break end
            end
        end
        for index = #list, 1, -1 do
            local prior = list[index]
            if group.exclusive[location] and group.exclusive[location][locations[prior]] then
                self:remove(prior)
            end
        end
        if item == nil then return end
        self:remove(item)
        local targetIndex = group:getLocation(location).index
        local index = #list + 1
        for i, prior in ipairs(list) do
            if group:getLocation(locations[prior]).index > targetIndex then index = i; break end
        end
        table.insert(list, index, item)
        locations[item] = location
    end
    local inventory = {items = {}}
    function inventory:getItems() return self.items end
    function inventory:contains(item)
        for _, value in ipairs(self.items) do if item == value then return true end end
        return false
    end
    function inventory:hasRoomFor(_, item) return item ~= self.deniedItem end
    function inventory:setDrawDirty() end
    function inventory:getType() return "inventory" end
    function inventory:getParent() return nil end
    function inventory:DoRemoveItem(item)
        for index, value in ipairs(self.items) do
            if value == item then table.remove(self.items, index); break end
        end
        item.owner = nil
    end
    function inventory:AddItem(item) self.items[#self.items + 1] = item; item.owner = self end
    function inventory:Remove(item) self:DoRemoveItem(item) end
    local process = {
        addToProcessItems = function() end,
        addToProcessItemsRemove = function(_, item) processRemoved[#processRemoved + 1] = item end,
    }
    local player = {}
    function player:getPlayerNum() return 0 end
    function player:getWornItems() return worn end
    function player:getInventory() return inventory end
    function player:getCell() return process end
    function player:removeFromHands(item)
        if self.primary == item then self.primary = nil end
        if self.secondary == item then self.secondary = nil end
        return true
    end
    function player:onWornItemsChanged() end
    function player:setIsFarming() end
    function player:getPrimaryHandItem() return self.primary end
    function player:getSecondaryHandItem() return self.secondary end
    function player:setPrimaryHandItem(item) self.primary = item end
    function player:setSecondaryHandItem(item) self.secondary = item end
    function player:getClothingItem_Back() return nil end
    function player:getHumanVisual()
        return {getHairModel = function() return {contains = function() return false end} end}
    end
    function player:getCurrentSquare() return nil end
    function player:getZ() return 0 end
    function player:isSeatedInVehicle() return false end
    function player:isTimedActionInstant() return true end
    function player:getVehicle() return nil end
    function player:isHandItem(item) return self.primary == item or self.secondary == item end
    function player:getJoypadBind() return -1 end
    function player:isEquippedClothing(item) return worn:getLocation(item) ~= nil end
    function player:removeWornItem(item)
        local location = worn:getLocation(item)
        self:setWornItem(location, nil)
    end
    function player:removeAttachedItem() end
    function player:isEquipped(item) return self:isEquippedClothing(item) or self:isHandItem(item) end
    function player:getWornItem(location)
        for _, item in ipairs(list) do if locations[item] == location then return item end end
    end
    function player:setWornItem(location, item, dropPrevious)
        local old = self:getWornItem(location)
        if old == item then return end
        if old then
            processRemoved[#processRemoved + 1] = old
            if dropPrevious ~= false and not inventory:hasRoomFor(self, old) then
                dropped[#dropped + 1] = old
                inventory:DoRemoveItem(old)
            end
        end
        worn:setItem(location, item)
    end
    env.getSpecificPlayer = function() return player end
    env.instanceof = function(value, name) return value and value.container == true and name == "InventoryContainer" end
    env.ISInventoryPage = {}
    local refreshes, updates, completed = 0, 0, 0
    env.getPlayerInventory = function() return {refreshBackpacks = function() refreshes = refreshes + 1 end} end
    env.triggerEvent = function(name) if name == "OnClothingUpdated" then updates = updates + 1 end end
    env.ISTimedActionQueue = {getTimedActionQueue = function()
        return {onCompleted = function() completed = completed + 1 end, resetQueue = function() end}
    end}
    env.ISLogSystem = {logAction = function() end}
    env.ItemContainer = {chainContainsContainingItem = function() return false end}
    env.ZombRandFloat = function() return 0.5 end
    env.getCore = function() return {getOptionDropItemsOnSquareCenter = function() return false end} end
    env.sendEquip = function() end
    env.isForceDropHeavyItem = function() return false end
    local function bag(fullType, location)
        local result = {container = true, fullType = fullType, contents = {}, owner = inventory}
        local inner = {items = result.contents}
        function inner:getContainingItem() return result end
        function inner:getItems() return self.items end
        function result:getInventory() return inner end
        function result:getFullType() return self.fullType end
        function result:getType() return self.fullType end
        function result:getID() return self end
        function result:canBeEquipped() return location or satchel end
        function result:getContainer() return self.owner end
        function result:isBroken() return false end
        function result:isForceDropHeavyItem() return false end
        function result:canBeActivated() return false end
        function result:getCurrentUsesFloat() return 1 end
        function result:isTwoHandWeapon() return false end
        function result:isRequiresEquippedBothHands() return false end
        function result:getClothingItem() return nil end
        function result:hasTag() return false end
        function result:IsInventoryContainer() return true end
        function result:setJobDelta() end
        inventory.items[#inventory.items + 1] = result
        return result
    end
    local a, b, c = bag("Base.Bag_Satchel_Medical"), bag("Base.Bag_Satchel_Military"), bag("Base.Bag_Satchel_Fishing")
    for _, name in ipairs({"Bag_Satchel_Medical", "Bag_Satchel_Military", "Bag_Satchel_Fishing"}) do
        local row = bindings[name]
        expect(row and row.ItemType == "base:container" and row.CanBeEquipped == "base:satchel",
            "special originates from native container binding Base." .. name)
    end
    local backpack = bag("Base.Bag_Backpack", back)
    if early then group:getLocation(satchel):setMultiItem(false) end
    inventory.deniedItem = a
    worn:setItem(satchel, a)
    player:setWornItem(satchel, b)
    expect(worn:getLocation(a) == nil and worn:getLocation(b) == satchel, "singleton baseline replaces first")
    expect(dropped[1] == a and processRemoved[1] == a, "native setter model drops denied previous item")
    inventory:AddItem(a)
    group:getLocation(satchel):setMultiItem(true)
    worn:setItem(satchel, nil)
    expect(worn:getLocation(b) == satchel, "nil set does not clear multi baseline")
    player:setWornItem(satchel, a, false)
    expect(processRemoved[#processRemoved] == b and worn:getLocation(b) == satchel,
        "multi native setter still queues prior item even without dropPrevious")
    inventory.deniedItem = b
    player:setWornItem(satchel, c)
    expect(dropped[#dropped] == b and not inventory:contains(b),
        "multi native setter drops denied prior item by default")
    inventory:AddItem(b)
    inventory.deniedItem = a
    group:getLocation(satchel):setMultiItem(false)
    list, locations, processRemoved, dropped = {}, {}, {}, {}
    a.contents[1], b.contents[1] = "first payload", "second payload"
    worn:setItem(back, backpack)
    if early then group:getLocation(satchel):setMultiItem(true) else loadFeature() end
    env.Events.OnGameStart.callbacks[1]()
    expect(logs[#logs]:find("event=ready worn=0 special=0 cap=2", 1, true) ~= nil,
        "local game start logs empty SATCHEL membership")
    local function action(item)
        return setmetatable({item = item, character = player}, {__index = env.ISWearClothing})
    end
    local function completeWear(item)
        local wear = action(item)
        wear:perform()
        return wear:complete()
    end
    local first = action(a)
    first:perform()
    expect(worn:getLocation(a) == nil and completed == 1 and refreshes == 1 and updates == 1,
        "first perform refreshes before first mutation")
    expect(first:complete() == true and worn:getLocation(a) == satchel and refreshes == 2 and updates == 2,
        "real Wear completes first special and refreshes after mutation")
    expect(logs[#logs]:find("event=wear status=equipped worn=1 special=1", 1, true) ~= nil,
        "first special logs its actual equipped counts")
    local second = action(b)
    second:perform()
    expect(worn:getLocation(b) == nil and worn:getLocation(a) == satchel and refreshes == 3 and updates == 3,
        "second perform refreshes before mutation")
    expect(second:complete() == true and refreshes == 4 and updates == 4,
        "real Wear completes second special and refreshes after mutation")
    expect(logs[#logs]:find("event=wear status=added worn=2 special=2", 1, true) ~= nil,
        "second special logs its actual added counts")
    env.Events.OnGameStart.callbacks[1]()
    expect(logs[#logs]:find("event=ready worn=2 special=2 cap=2", 1, true) ~= nil
        and worn:getLocation(a) == satchel and worn:getLocation(b) == satchel,
        "repeated start reports pair without changing membership")
    expect(worn:getLocation(a) == satchel and worn:getLocation(b) == satchel
        and worn:getLocation(backpack) == back, "both bags and backpack remain equipped")
    local equipped = env.require("modelus-core/Inventory").equippedContainers(player)
    local equippedByItem = {}
    for _, entry in ipairs(equipped) do equippedByItem[entry.item] = entry.container end
    expect(equippedByItem[a] == a:getInventory() and equippedByItem[b] == b:getInventory()
        and equippedByItem[backpack] == backpack:getInventory()
        and equippedByItem[a] ~= equippedByItem[b], "both bags and backpack have distinct accessible containers")
    a:getInventory().items[2] = "first marker"
    expect(b:getInventory().items[2] == nil and backpack:getInventory().items[2] == nil,
        "writing first container leaves the other containers unchanged")
    b:getInventory().items[2] = "second marker"
    expect(a:getInventory().items[2] == "first marker" and backpack:getInventory().items[2] == nil,
        "writing second container leaves the other containers unchanged")
    expect(#dropped == 0 and #processRemoved == 0, "append does not drop or stop first bag")
    expect(a.contents[1] == "first payload" and b.contents[1] == "second payload", "bag contents remain distinct")
    expect(second:isAlreadyEquipped(b) == true, "second worn identity is recognized")
    expect(second:complete() == false and worn:size() == 3, "rewear is no-op")
    expect(action(c):complete() == false and worn:size() == 3, "third special is capped")
    expect(refreshes >= 4 and updates >= 4, "pre- and post-completion refreshes and events occur")
    expect(logs[#logs]:find("reason=cap", 1, true) ~= nil, "cap diagnostic recorded")
    local removedBeforeCancel, droppedBeforeCancel = #processRemoved, #dropped
    action(c):stop()
    local cancelUnequip = setmetatable({item = a, character = player}, {__index = env.ISUnequipAction})
    cancelUnequip:stop()
    expect(worn:getLocation(a) == satchel and worn:getLocation(b) == satchel
        and #processRemoved == removedBeforeCancel and #dropped == droppedBeforeCancel
        and group:getLocation(satchel):isMultiItem(),
        "native Wear and Unequip cancellation preserves membership, process, world and slot flag")
    local normal = bag("Base.Bag_Satchel")
    expect(action(normal):complete() == false and worn:getLocation(a) == satchel
        and worn:getLocation(b) == satchel, "ordinary variant cannot displace a full pair")
    local adapter = env.require("modelus-core/SatchelWear")
    local sameType = bag("Base.Bag_Satchel_Medical")
    expect(adapter.canRestorePair(player, satchel, {a, b})
        and adapter.canRestorePair(player, satchel, {a, sameType}), "restore pair allows distinct special instances")
    expect(not adapter.canRestorePair(player, satchel, {a, normal})
        and not adapter.canRestorePair(player, satchel, {a}), "restore pair rejects ordinary or missing member")
    expect(not adapter.permitsSingletonRestore(player, satchel, a, b)
        and adapter.permitsSingletonRestore(player, satchel, normal, b), "singleton restoration follows wear policy")
    local broken = bag("Base.Bag_Satchel_Medical")
    function broken:isBroken() return true end
    expect(action(broken):complete() == false and worn:size() == 3, "broken candidate cannot change equipment")
    local nested = bag("Base.Bag_Satchel_Medical")
    function nested:getContainer() return {} end
    expect(action(nested):complete() == false and worn:size() == 3, "nested candidate cannot change equipment")
    local stale = bag("Base.Bag_Satchel_Medical")
    table.remove(inventory.items)
    expect(action(stale):complete() == false and worn:size() == 3, "stale candidate cannot change equipment")
    local function unequip(item)
        return setmetatable({item = item, character = player}, {__index = env.ISUnequipAction})
    end
    expect(unequip(a):complete() == true and worn:getLocation(a) == nil
        and worn:getLocation(b) == satchel, "native Unequip removes first identity without disturbing follower")
    expect(logs[#logs]:find("event=detach path=unequip status=removed worn=1 special=1", 1, true) ~= nil,
        "unequip logs exact remaining identity count")
    expect(processRemoved[#processRemoved] == a, "first identity queued for process removal")
    expect(action(a):complete() == true and worn:getLocation(a) == satchel, "first special can be re-equipped")
    expect(unequip(b):complete() == true and worn:getLocation(b) == nil
        and worn:getLocation(a) == satchel, "native Unequip removes follower without ghost")
    expect(processRemoved[#processRemoved] == b, "follower identity queued for process removal")
    expect(action(b):complete() == true and worn:getLocation(b) == satchel, "follower can be re-equipped")
    local transfer = setmetatable({}, {__index = env.ISTransferAction})
    expect(transfer:removeItemOnCharacter(player, a) == true and worn:getLocation(a) == nil
        and worn:getLocation(b) == satchel, "native transfer helper detaches first identity")
    expect(processRemoved[#processRemoved] == a, "transfer detaches exact identity")
    expect(action(a):complete() == true, "re-equip after transfer helper")
    local hand = setmetatable({item = b, character = player, primary = true, twoHands = false},
        {__index = env.ISEquipWeaponAction})
    expect(hand:complete() == true and player:getPrimaryHandItem() == b
        and worn:getLocation(b) == nil and worn:getLocation(a) == satchel,
        "real hand completion moves only selected worn identity")
    expect(action(b):complete() == true, "re-equip follower before complete transfers")
    local chest = {items = {}}
    function chest:getType() return "crate" end
    function chest:getParent() return nil end
    function chest:setDrawDirty() end
    function chest:AddItem(item) self.items[#self.items + 1] = item; item.owner = self end
    expect(transfer:transferItem(player, a, inventory, chest) == a
        and chest.items[1] == a and worn:getLocation(a) == nil and worn:getLocation(b) == satchel
        and a.contents[1] == "first payload", "real transfer moves worn bag to chest without ghost")
    chest.items = {}
    inventory:AddItem(a)
    expect(action(a):complete() == true, "re-equip chest-returned bag")
    local floor = {items = {}}
    function floor:getType() return "floor" end
    function floor:getParent() return nil end
    function floor:setDrawDirty() end
    function floor:DoAddItemBlind(item) self.items[#self.items + 1] = item; item.owner = self end
    local world = {items = {}}
    function world:getApparentZ() return 0 end
    function world:getZ() return 0 end
    function world:AddWorldInventoryItem(item) self.items[#self.items + 1] = item end
    expect(transfer:transferItem(player, a, inventory, floor, world) == a
        and world.items[1] == a and floor.items[1] == a and worn:getLocation(a) == nil
        and worn:getLocation(b) == satchel and a.contents[1] == "first payload",
        "real floor transfer inserts exact bag in world without ghost")
    floor.items = {}; inventory:AddItem(a)
    expect(action(a):complete() == true, "prepare pair for native producers")
    local queued = {}
    env.ISTimedActionQueue.add = function(value) queued[#queued + 1] = value end
    env.getPlayerHotbar = function() return nil end
    env.sendRemoveItemFromContainer = function() end
    env.getTextManager = function() return {getFontHeight = function() return 12 end} end
    env.UIFont = {Small = {}, Medium = {}}
    env.ISToolTip = env.ISBaseObject:derive("ISToolTip")
    env.ISInventoryPage.GetFloorContainer = function() return floor end
    env.ISInventoryTransferUtil = {newInventoryTransferAction = function(_, item)
        return {item = item, transfer = true}
    end}
    env.getCore = function() return {
        isTutorial = function() return false end,
        getOptionDropItemsOnSquareCenter = function() return false end,
    } end
    local priorRequire = env.require
    env.require = function(name)
        if name == "ISUI/ISToolTip" or name == "TimedActions/ISInventoryTransferUtil"
                or name == "BuildingObjects/ISBuildingObject" then return true end
        return priorRequire(name)
    end
    local menuChunk = assert(loadfile(root .. "/client/ISUI/ISInventoryPaneContextMenu.lua"),
        "multi-satchel native-source suite: fixture ISInventoryPaneContextMenu.lua")
    setfenv(menuChunk, env)
    menuChunk()
    env.ISInventoryPaneContextMenu.dropItem(a, 0)
    expect(#queued == 2 and queued[1].item == a and queued[1].reason == nil and queued[2].transfer,
        "worn Drop enqueues native Unequip without reason before transfer")
    local beforeStop = #processRemoved
    queued[1]:stop()
    expect(worn:getLocation(a) == satchel and worn:getLocation(b) == satchel
        and #processRemoved == beforeStop and group:getLocation(satchel):isMultiItem(),
        "stopping queued Drop unequip leaves worn and process unchanged")
    queued = {}
    env.ISInventoryPaneContextMenu.dropItem(a, 0)
    expect(queued[1]:complete() == true and worn:getLocation(a) == nil and worn:getLocation(b) == satchel,
        "queued worn Drop unequip detaches exact identity")
    world.items, floor.items = {}, {}
    transfer:transferItem(player, queued[2].item, inventory, floor, world)
    expect(world.items[1] == a and a.contents[1] == "first payload" and worn:getLocation(b) == satchel,
        "worn Drop transfer reaches world with contents and other bag intact")
    floor.items = {}; inventory:AddItem(a); expect(action(a):complete(), "restore pair after worn Drop")
    player.primary = a
    queued = {}
    env.ISInventoryPaneContextMenu.dropItem(a, 0)
    expect(#queued == 2 and queued[1].item == a and queued[1].reason == "drop",
        "hand Drop enqueues native Unequip with drop reason")
    expect(queued[1]:complete() == true and worn:getLocation(a) == nil
        and player.primary == nil and worn:getLocation(b) == satchel, "hand Drop unequips exact identity")
    world.items, floor.items = {}, {}
    transfer:transferItem(player, queued[2].item, inventory, floor, world)
    expect(world.items[1] == a and a.contents[1] == "first payload", "hand Drop reaches world intact")
    floor.items = {}; inventory:AddItem(a); expect(action(a):complete(), "restore pair after hand Drop")
    env.ISBuildingObject = env.ISBaseObject:derive("ISBuildingObject")
    env.getTextManager = function() return {getFontHeight = function() return 12 end} end
    env.UIFont = {Medium = {}}
    env.showDebugInfoInChat = function() end
    env.isShiftKeyDown = function() return false end
    env.luautils = {walkAdjAltTest = function() return true end}
    env.ISWorldObjectContextMenu = {transferIfNeeded = function() end}
    local dropChunk = assert(loadfile(root .. "/shared/TimedActions/ISDropWorldItemAction.lua"),
        "multi-satchel native-source suite: fixture ISDropWorldItemAction.lua")
    setfenv(dropChunk, env); dropChunk()
    local cursorChunk = assert(loadfile(root .. "/server/BuildingObjects/ISPlace3DItemCursor.lua"),
        "multi-satchel native-source suite: fixture ISPlace3DItemCursor.lua")
    setfenv(cursorChunk, env); cursorChunk()
    local cursor = setmetatable({chr = player, items = {a}, selectedSqDrop = world,
        render3DItemXOffset = 0, render3DItemYOffset = 0, render3DItemZOffset = 0, render3DItemRot = 0},
        {__index = env.ISPlace3DItemCursor})
    queued = {}; world.items = {}
    cursor:create(0, 0, 0, false, nil)
    expect(#queued == 2 and queued[1].item == a and queued[1].reason == "place"
        and queued[2].isPlaceItem == true, "native Place cursor queues unequip before world action")
    expect(queued[1]:complete() and worn:getLocation(a) == nil and worn:getLocation(b) == satchel,
        "queued Place unequip preserves other worn bag")
    expect(queued[2]:complete() and world.items[1] == a and not inventory:contains(a)
        and a.contents[1] == "first payload", "native Place completes into world without worn ghost")
    inventory:AddItem(a)
    expect(unequip(b):complete() == true and action(a):complete() == true,
        "prepare single occupant for 127-entry checks")
    for index = 1, 125 do
        local extra = {}
        list[#list + 1], locations[extra] = extra, env.ItemBodyLocation.BANDAGE
    end
    expect(worn:size() == 127 and action(c):complete() == false
        and logs[#logs]:find("reason=save-limit", 1, true), "append at 127 entries is rejected")
    expect(action(normal):complete() == true and worn:size() == 127
        and worn:getLocation(normal) == satchel and worn:getLocation(a) == nil,
        "singleton replacement at 127 entries does not grow worn count")
    inventory.deniedItem = nil
    for _, item in ipairs({a, b, normal}) do
        if not inventory:contains(item) then inventory:AddItem(item) end
    end
    local photo = bag("Base.Bag_SatchelPhoto")
    for _, scenario in ipairs({
        {normal, photo, false}, {normal, a, true}, {a, normal, true}, {a, photo, false},
    }) do
        local previous, incoming, deny = scenario[1], scenario[2], scenario[3]
        for _, item in ipairs({previous, incoming}) do
            if not inventory:contains(item) then inventory:AddItem(item) end
        end
        list, locations, processRemoved, dropped = {}, {}, {}, {}
        inventory.deniedItem = deny and previous or nil
        worn:setItem(satchel, previous)
        expect(completeWear(incoming) == true and worn:size() == 1
            and worn:getLocation(previous) == nil and worn:getLocation(incoming) == satchel,
            "native singleton replacement preserves requested identity")
        expect(#processRemoved == 1 and processRemoved[1] == previous
            and ((deny and #dropped == 1 and dropped[1] == previous and not inventory:contains(previous))
                or (not deny and #dropped == 0 and inventory:contains(previous))),
            "native singleton replacement alone disposes the previous item")
    end
    inventory.deniedItem = nil
    for _, item in ipairs({a, b, normal}) do
        if not inventory:contains(item) then inventory:AddItem(item) end
    end
    local function carrier(name)
        local row = bindings[name]
        expect(row and row.ItemType == "base:clothing" and row.BodyLocation == "base:satchel"
            and not (row.Tags or ""):find("base:wearable", 1, true),
            "carrier originates from native Clothing binding " .. name)
        local item = bag("Base." .. name)
        item.container, item.fluid = false, {water = 0.5}
        function item:canBeEquipped() return "" end
        function item:getCategory() return "Clothing" end
        function item:getBodyLocation() return satchel end
        function item:IsInventoryContainer() return false end
        return item
    end
    local cowboy, leather = carrier("CanteenCowboy"), carrier("Bag_LeatherWaterBag")
    for _, item in ipairs({cowboy, leather}) do
        expect(not env.instanceof(item, "InventoryContainer") and not item:hasTag(env.ItemTag.WEARABLE)
            and item:canBeEquipped() == "" and item:getBodyLocation() == satchel,
            "carrier resolves only through Clothing branch")
        local other = item == cowboy and leather or cowboy
        for _, incoming in ipairs({normal, a, other}) do
            list, locations = {}, {}
            worn:setItem(satchel, item)
            local before = #logs
            expect(completeWear(incoming) == true and worn:getLocation(item) == nil
                and worn:getLocation(incoming) == satchel and worn:size() == 1,
                "carrier singleton " .. item.fullType .. " replaced by " .. incoming.fullType
                    .. " (" .. tostring(logs[#logs]) .. ")")
            expect((#logs == before + 1 and logs[#logs]:find("status=replaced", 1, true))
                or #logs == before, "carrier replacement emits at most one terminal trace")
            expect(item.fluid.water == 0.5, "carrier fluid is preserved on replacement")
        end
        for _, outgoing in ipairs({normal, a}) do
            list, locations = {}, {}
            worn:setItem(satchel, outgoing)
            expect(completeWear(item) == true and worn:getLocation(outgoing) == nil
                and worn:getLocation(item) == satchel, "carrier replaces normal or special")
            expect(item.fluid.water == 0.5, "incoming carrier fluid remains intact")
        end
        list, locations = {}, {}
        expect(completeWear(item) == true and worn:getLocation(item) == satchel,
            "carrier wears into empty slot")
        expect(unequip(item):complete() == true and worn:getLocation(item) == nil
            and item.fluid.water == 0.5, "carrier unequips by identity without fluid loss")
        list, locations = {}, {}
        worn:setItem(satchel, a); worn:setItem(satchel, b)
        expect(completeWear(item) == false and worn:getLocation(a) == satchel
            and worn:getLocation(b) == satchel and worn:getLocation(item) == nil,
            "full special pair rejects carrier without displacement")
    end
    list, locations = {}, {}
    worn:setItem(satchel, a); worn:setItem(satchel, b)
    expect(completeWear(photo) == false and worn:getLocation(a) == satchel
        and worn:getLocation(b) == satchel and worn:getLocation(photo) == nil,
        "full special pair rejects Photo without displacement")
    local dual = bag("Base.DualPropertyFixture", back)
    function dual:getBodyLocation() return satchel end
    function dual:getCategory() return "Clothing" end
    expect(completeWear(dual) == true and worn:getLocation(dual) == back
        and worn:getLocation(a) == satchel and worn:getLocation(b) == satchel,
        "container CanBeEquipped destination takes precedence over Clothing BodyLocation")
    inventory.deniedItem = a
    for _, follower in ipairs({c, sameType}) do
        list, locations, processRemoved, dropped = {}, {}, {}, {}
        expect(completeWear(a) and completeWear(follower)
            and worn:getLocation(a) == satchel and worn:getLocation(follower) == satchel
            and #processRemoved == 0 and #dropped == 0,
            "Fishing and distinct same-type instances can form safe special pairs")
    end
    inventory.deniedItem = nil
    for _, selected in ipairs({a, b}) do
        for _, primary in ipairs({true, false}) do
            list, locations = {}, {}
            player.primary, player.secondary = nil, nil
            worn:setItem(satchel, a); worn:setItem(satchel, b)
            local other = selected == a and b or a
            local handAction = setmetatable({item = selected, character = player,
                primary = primary, twoHands = false}, {__index = env.ISEquipWeaponAction})
            expect(handAction:complete() == true and worn:getLocation(selected) == nil
                and worn:getLocation(other) == satchel
                and (primary and player.primary == selected or not primary and player.secondary == selected),
                "hand equip detaches only the selected original into requested hand")
        end
    end
    player.primary, player.secondary = nil, nil
    list, locations = {}, {}
    worn:setItem(satchel, a); worn:setItem(satchel, b)
    local originalRemoveFromHands = player.removeFromHands
    player.removeFromHands = function() return false end
    floor.items, world.items = {}, {}
    transfer:transferItem(player, a, inventory, floor, world)
    player.removeFromHands = originalRemoveFromHands
    expect(#floor.items == 0 and #world.items == 0 and worn:getLocation(a) == nil
        and worn:getLocation(b) == satchel, "native floor transfer honors false removeFromHands return")
    for _, selected in ipairs({a, b}) do
        for _, destination in ipairs({chest, floor}) do
            if not inventory:contains(selected) then inventory:AddItem(selected) end
            list, locations, chest.items, floor.items, world.items = {}, {}, {}, {}, {}
            worn:setItem(satchel, a); worn:setItem(satchel, b)
            local other = selected == a and b or a
            expect(transfer:transferItem(player, selected, inventory, destination,
                    destination == floor and world or nil) == selected
                and worn:getLocation(selected) == nil and worn:getLocation(other) == satchel
                and destination.items[1] == selected
                and (destination ~= floor or world.items[1] == selected)
                and selected.contents[1] == (selected == a and "first payload" or "second payload"),
                "native transfer moves selected first or follower with its own contents")
        end
    end
    if not inventory:contains(a) then inventory:AddItem(a) end
    if not inventory:contains(normal) then inventory:AddItem(normal) end
    list, locations = {}, {}
    worn:setItem(satchel, a)
    local setter = player.setWornItem
    player.setWornItem = function() error("fixture native setter failure") end
    local ok, failure = pcall(function() return action(normal):complete() end)
    player.setWornItem = setter
    expect(not ok and tostring(failure):find("fixture native setter failure", 1, true)
        and group:getLocation(satchel):isMultiItem() and worn:getLocation(a) == satchel,
        "native singleton exception propagates and restores multi flag without removing previous item")
    list, locations = {}, {}
    for index = 1, 127 do
        local extra = {}
        list[#list + 1], locations[extra] = extra, env.ItemBodyLocation.BANDAGE
    end
    expect(completeWear(a) == false and worn:size() == 127 and worn:getLocation(a) == nil,
        "growth into an empty SATCHEL at the native save limit is rejected")
    list, locations = {}, {}
    worn:setItem(satchel, a); worn:setItem(satchel, b)
    for _ = 1, 40 do action(c):complete() end
    local outcomeLogs = 0
    for _, line in ipairs(logs) do
        if line:find("event=wear ", 1, true) or line:find("event=detach ", 1, true) then
            outcomeLogs = outcomeLogs + 1
        end
    end
    expect(outcomeLogs == 32 and worn:getLocation(a) == satchel and worn:getLocation(b) == satchel,
        "terminal outcome diagnostics are bounded to 32 without mutating the pair")
end
runActionMatrix(true)
runActionMatrix(false)

return assertions
