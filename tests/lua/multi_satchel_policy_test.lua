local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local env = {
    require = function(name)
        error("unexpected dependency: " .. tostring(name))
    end,
    assert = assert, error = error, ipairs = ipairs, pairs = pairs, next = next,
    pcall = pcall, xpcall = xpcall, type = type, tostring = tostring,
    tonumber = tonumber, select = select, setmetatable = setmetatable,
    getmetatable = getmetatable, rawget = rawget, rawset = rawset,
    unpack = table.unpack or unpack, print = function() end,
    table = {insert = table.insert, remove = table.remove, sort = table.sort,
        concat = table.concat, unpack = table.unpack or unpack},
    string = {find = string.find, format = string.format, gsub = string.gsub,
        match = string.match, sub = string.sub},
    math = {abs = math.abs, floor = math.floor, huge = math.huge},
}
env._G = env
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/SatchelWear.lua"))
setfenv(chunk, env)
local policy = chunk()

local medical = "Base.Bag_Satchel_Medical"
local military = "Base.Bag_Satchel_Military"
local fishing = "Base.Bag_Satchel_Fishing"
local specials = {[medical] = true, [military] = true, [fishing] = true}
for _, fullType in ipairs({medical, military, fishing}) do
    expect(policy.isSpecial(fullType, specials) == true, "special: " .. fullType)
    expect(policy.isSpecial(fullType, nil) == false, "empty special set: " .. fullType)
end
for _, fullType in ipairs({
    "Base.Bag_Satchel", "Base.Bag_SatchelPhoto", "Base.Bag_LeatherWaterBag",
    "Base.CanteenCowboy", "Base.Pistol", "Base.DuctTape", "",
    "Base.Bag_Satchel_MedicalOld",
}) do
    expect(policy.isSpecial(fullType, specials) == false, "not special: " .. fullType)
end
expect(policy.isSpecial(nil, specials) == false, "nil type")
expect(policy.isSpecial(42, specials) == false, "non-string type")
expect(policy.isSpecial(medical, false) == false, "invalid set")

local function entry(fullType, item)
    return {fullType = fullType, item = item or {}}
end
local a, b = entry(medical), entry(military)
local normal = entry("Base.Bag_Satchel")
local water = entry("Base.CanteenCowboy")
local function decide(occupants, incoming, maxWorn, types)
    return policy.decideWear({
        occupants = occupants, incoming = incoming, maxWorn = maxWorn,
        specialTypes = types == false and nil or (types or specials),
    })
end
local same = decide({a, b}, entry(medical, b.item))
expect(same.kind == "already-worn", "identity takes precedence over cap")
local cap = decide({a, b}, entry(fishing))
expect(cap.kind == "reject" and cap.reason == "cap", "special rejected at cap")
cap = decide({a, b}, normal)
expect(cap.kind == "reject" and cap.reason == "cap", "non-special rejected at cap")
expect(decide({}, a).kind == "delegate", "empty delegates")
expect(decide({a}, b).kind == "append", "special pair appends")
expect(decide({a}, normal).kind == "replace", "special to normal replaces")
expect(decide({a}, water).kind == "replace", "special to water replaces")
expect(decide({normal}, a).kind == "replace", "normal to special replaces")
expect(decide({water}, a).kind == "replace", "water to special replaces")
expect(policy.decideWear(nil).kind == "delegate", "nil context delegates")
expect(policy.decideWear(false).kind == "delegate", "invalid context delegates")
expect(policy.decideWear({incoming = {}}).kind == "delegate", "missing type delegates")
expect(decide({a, b}, entry(fishing), "invalid").kind == "reject", "invalid cap defaults to two")
local emptySet = policy.decideWear({occupants = {a}, incoming = b})
expect(emptySet.kind == "replace", "missing special set replaces")
expect(emptySet.incomingSpecial == false and emptySet.occupantSpecials[1] == false,
    "missing special set flags are false")
local details = decide({a, normal}, entry(fishing))
expect(details.occupantCount == 2, "occupant count")
expect(details.incomingSpecial == true, "incoming special flag")
expect(#details.occupantSpecials == 2 and details.occupantSpecials[1] == true
    and details.occupantSpecials[2] == false, "occupant flags preserve order")
expect(policy.decideWear({incoming = a}).occupantCount == 0, "missing occupants defaults empty")

local wearAlready = function() end
local wearComplete = function() end
local unequipComplete = function() end
local handComplete = function() end
local transferRemove = function() end
env.ISWearClothing = {isAlreadyEquipped = wearAlready, complete = wearComplete}
env.ISUnequipAction = {complete = unequipComplete}
env.ISEquipWeaponAction = {complete = handComplete}
env.ISTransferAction = {removeItemOnCharacter = transferRemove}
expect(policy.install({specialTypes = specials, maxWorn = 3}) == false, "invalid config rejected")
expect(policy.install({specialTypes = specials, maxWorn = 2}) == false, "missing engine preflight rejected")
expect(env.ISWearClothing.isAlreadyEquipped == wearAlready and env.ISWearClothing.complete == wearComplete
    and env.ISUnequipAction.complete == unequipComplete and env.ISEquipWeaponAction.complete == handComplete
    and env.ISTransferAction.removeItemOnCharacter == transferRemove, "failed preflight leaves hooks unchanged")

local file = assert(io.open("mods/modelus/common/media/lua/client/modelus-core/SatchelWear.lua", "r"))
local source = file:read("*a")
file:close()
local instrumented, substitutions = source:gsub("return SatchelWear%s*$", "return detachWornItem")
expect(substitutions == 1, "expose private detach only in test fixture")
local detachChunk = assert((loadstring or load)(instrumented, "@satchel-detach-fixture"))
setfenv(detachChunk, env)
local detach = detachChunk()
local slot, otherSlot = {}, {}
env.ItemBodyLocation = {SATCHEL = slot}
local first, second = {}, {}
local entries = {first, second}
local locations = {[first] = slot, [second] = slot}
local removed, queued, changed = {}, {}, 0
local worn = {}
function worn:size() return #entries end
function worn:getItemByIndex(index) return entries[index + 1] end
function worn:getLocation(item) return locations[item] end
function worn:remove(item)
    removed[#removed + 1] = item
    for index, value in ipairs(entries) do
        if value == item then table.remove(entries, index); break end
    end
    locations[item] = nil
end
local cell = {addToProcessItemsRemove = function(_, item) queued[#queued + 1] = item end}
local character = {getCell = function() return cell end, onWornItemsChanged = function() changed = changed + 1 end}
expect(detach(character, worn, second) == true, "detach second succeeds")
expect(removed[1] == second and queued[1] == second, "exact object removed and queued")
expect(changed == 1 and locations[first] == slot and entries[1] == first, "first remains worn")
expect(detach(character, worn, second) == false, "unworn item is ignored")
locations[first] = otherSlot
expect(detach(character, worn, first) == false and #removed == 1, "other location ignored")
locations[first] = slot
worn.remove = false
expect(detach(character, worn, first) == false and #entries == 1, "missing remove fails before mutation")
worn.remove = function() end
expect(detach(character, worn, first) == false and #queued == 1, "failed readback does not queue")

do
    local logLines, nativeCalls, refreshes, clothingEvents = {}, 0, 0, 0
    local live, location = {}, {}
    local slotId = {}
    local localPlayer
    local testWorn = {}
    function testWorn:size() return #live end
    function testWorn:getItemByIndex(index) return live[index + 1] end
    function testWorn:getLocation(item) return location[item] end
    function testWorn:remove(item)
        self.lastRemoved = item
        for index, value in ipairs(live) do
            if value == item then table.remove(live, index); break end
        end
        location[item] = nil
    end
    function testWorn:setItem() error("slot clear must not be called") end
    local testCell = {addToProcessItemsRemove = function(self, item) self.lastQueued = item end}
    local player = {
        getWornItems = function() return testWorn end,
        getCell = function() return testCell end,
        onWornItemsChanged = function(self) self.changed = (self.changed or 0) + 1 end,
        getPlayerNum = function() return 0 end,
    }
    localPlayer = player
    local inventory = {
        isLocalSinglePlayer = function(actor) return actor == localPlayer end,
        wornEntries = function(actor)
            local result, wornItems = {}, actor:getWornItems()
            for index = 0, wornItems:size() - 1 do
                local item = wornItems:getItemByIndex(index)
                result[#result + 1] = {item = item, location = wornItems:getLocation(item)}
            end
            return result, wornItems
        end,
    }
    local testEnv = {
        ItemBodyLocation = {SATCHEL = slotId},
        instanceof = function(item) return item.container == true end,
        getPlayerInventory = function() return {refreshBackpacks = function() refreshes = refreshes + 1 end} end,
        ISInventoryPage = {},
        require = function(name)
            if name == "modelus-core/Inventory" then return inventory end
            if name == "modelus-core/Diagnostics" then
                return {log = function(_, _, message) logLines[#logLines + 1] = message end}
            end
            return {
                pack = function(...) return {n = select("#", ...), ...} end,
                unpack = function(values) return (unpack or table.unpack)(values, 1, values.n) end,
            }
        end,
    }
    setmetatable(testEnv, {__index = _G})
    local wrapperSource = source:gsub("local activeConfig\n", "local activeConfig = {specialTypes = {['"
        .. medical .. "'] = true, ['" .. military .. "'] = true}}\n")
    wrapperSource = wrapperSource:gsub("return SatchelWear%s*$", "return unequipCompleteWrapper")
    local wrapperChunk = assert((loadstring or load)(wrapperSource, "@satchel-unequip-fixture"))
    setfenv(wrapperChunk, testEnv)
    local wrap = wrapperChunk()
    local function item(fullType)
        return {
            container = true,
            getFullType = function() return fullType end,
            getContainer = function() return {setDrawDirty = function() end} end,
        }
    end
    local function native(self, marker)
        nativeCalls = nativeCalls + 1
        expect(location[self.item] == nil, "native runs after detach or for unworn item")
        expect(marker == "forwarded", "extra arguments forwarded")
        clothingEvents = clothingEvents + 1
        return true, nil, "native-return"
    end
    local wrapped = wrap(native)
    local normal, water, one, two = item("Base.Bag_Satchel"), item("Base.CanteenCowboy"),
        item(medical), item(military)
    local function wear(value)
        live[#live + 1] = value
        location[value] = slotId
    end
    local action = {character = player, item = normal}
    local result, middle, tail = wrapped(action, "forwarded")
    expect(result == true and middle == nil and tail == "native-return", "native returns preserved")
    expect(nativeCalls == 1 and testWorn.lastRemoved == nil and testCell.lastQueued == nil,
        "unworn normal delegates without detach")
    wear(one); wear(normal)
    wrapped(action, "forwarded")
    expect(testWorn.lastRemoved == normal and testCell.lastQueued == normal, "normal detached by identity")
    expect(location[one] == slotId and player.changed == 1, "other worn item remains")
    expect(refreshes == 1 and clothingEvents == 2, "one refresh and no extra clothing event")
    expect(logLines[#logLines] == "event=detach path=unequip status=removed worn=1 special=1",
        "post-detach counts")
    wear(water)
    action.item = water
    wrapped(action, "forwarded")
    expect(testCell.lastQueued == water and location[one] == slotId, "water carrier detached")
    wear(two)
    action.item = two
    wrapped(action, "forwarded")
    expect(testCell.lastQueued == two and location[one] == slotId, "second special detached")
    expect(logLines[#logLines] == "event=detach path=unequip status=removed worn=1 special=1",
        "remaining special counted")
    action.item = one
    local savedRemove = testWorn.remove
    testWorn.remove = false
    local before = nativeCalls
    expect(wrapped(action, "forwarded") == false and nativeCalls == before, "detach failure prevents native")
    testWorn.remove = savedRemove
    local foreign = item("Base.Pistol")
    action = {character = {}, item = foreign}
    wrapped(action, "forwarded")
    expect(nativeCalls == before + 1, "nonlocal actor delegates")
    local throwing = wrap(function() error("native exception") end)
    action = {character = player, item = one}
    local ok, err = pcall(throwing, action)
    expect(not ok and tostring(err):find("native exception", 1, true) ~= nil, "native exception propagates")
end

do
    local slotId, back = {}, {}
    local player, otherPlayer = {}, {}
    local first, second, absent, foreign = {}, {}, {}, {}
    local entries = {{item = first, location = slotId}, {item = second, location = slotId}}
    local delegated = 0
    local wearEnv = {
        ItemBodyLocation = {SATCHEL = slotId},
        ItemTag = {WEARABLE = {}},
        instanceof = function() return true end,
        require = function(name)
            if name == "modelus-core/Inventory" then
                return {
                    isLocalSinglePlayer = function(actor) return actor == player end,
                    wornEntries = function() return entries end,
                }
            end
            if name == "modelus-core/Diagnostics" then return {log = function() end} end
            return {}
        end,
    }
    setmetatable(wearEnv, {__index = _G})
    for _, value in ipairs({first, second, absent}) do
        value.canBeEquipped = function() return slotId end
    end
    foreign.canBeEquipped = function() return back end
    local wrapperSource = source:gsub("return SatchelWear%s*$", "return wearEquippedWrapper")
    local wrapperChunk = assert((loadstring or load)(wrapperSource, "@satchel-equipped-fixture"))
    setfenv(wrapperChunk, wearEnv)
    local wrap = wrapperChunk()
    local wrapped = wrap(function(_, item, marker)
        delegated = delegated + 1
        return item, marker
    end)
    expect(wrapped({character = player}, second) == true, "second identity is equipped")
    expect(wrapped({character = player}, absent) == false, "unworn identity is not equipped")
    local value, marker = wrapped({character = player}, foreign, "forwarded")
    expect(value == foreign and marker == "forwarded" and delegated == 1, "off-slot delegates once")
    wrapped({character = otherPlayer}, second)
    expect(delegated == 2, "nonlocal actor delegates")
    entries = nil
    expect(wrapped({character = player}, first) == false and delegated == 2, "unreadable worn state fails closed")
end

do
    local loc, elsewhere, log, events, nativeCalls = {}, {}, {}, 0, 0
    local values, locations = {}, {}
    local slot = {multi = true}
    function slot:isMultiItem() return self.multi end
    function slot:setMultiItem(value) self.multi = value end
    local group = {getOrCreateLocation = function() return slot end}
    local worn = {}
    function worn:size() return #values end
    function worn:getBodyLocationGroup() return group end
    function worn:setItem(location, value)
        if not slot.multi then
            for index = #values, 1, -1 do
                if locations[values[index]] == location then
                    locations[values[index]] = nil
                    table.remove(values, index)
                end
            end
        end
        values[#values + 1], locations[value] = value, location
    end
    local cell = {addToProcessItems = function() end}
    local player = {
        getInventory = function() return {} end,
        getCell = function() return cell end,
        removeFromHands = function() end,
        onWornItemsChanged = function() end,
        getPlayerNum = function() return 0 end,
    }
    local inventory = {
        isLocalSinglePlayer = function(value) return value == player end,
        containsDirect = function() return true end,
        wornEntries = function()
            local result = {}
            for _, value in ipairs(values) do result[#result + 1] = {item = value, location = locations[value]} end
            return result, worn
        end,
    }
    local fixture = {
        ItemBodyLocation = {SATCHEL = loc}, ItemTag = {WEARABLE = {}},
        ISWearClothing = {isValid = function() return true end},
        instanceof = function() return true end,
        triggerEvent = function() events = events + 1 end,
        require = function(name)
            if name == "modelus-core/Inventory" then return inventory end
            if name == "modelus-core/Diagnostics" then
                return {log = function(_, _, message) log[#log + 1] = message end}
            end
            return {
                pack = function(...) return {n = select("#", ...), ...} end,
                unpack = function(t) return (unpack or table.unpack)(t, 1, t.n) end,
            }
        end,
    }
    setmetatable(fixture, {__index = _G})
    local text = source:gsub("local activeConfig\n", "local activeConfig = {maxWorn = 2, specialTypes = {['"
        .. medical .. "'] = true, ['" .. military .. "'] = true, ['" .. fishing .. "'] = true}}\n")
    text = text:gsub("return SatchelWear%s*$", "return wearCompleteWrapper")
    local c = assert((loadstring or load)(text, "@satchel-wear-complete-fixture"))
    setfenv(c, fixture)
    local wrap = c()
    local function makeItem(name, target)
        return {
            getFullType = function() return name end,
            canBeEquipped = function() return target or loc end,
            getContainer = function() return nil end,
        }
    end
    local one, two, third = makeItem(medical), makeItem(military), makeItem(fishing)
    local normal = makeItem("Base.Bag_Satchel")
    local function native(self)
        nativeCalls = nativeCalls + 1
        worn:setItem(loc, self.item)
        return true, nil, "native"
    end
    local wrapped = wrap(native)
    worn:setItem(loc, one)
    expect(wrapped({item = two, character = player}) == true, "append succeeds")
    expect(#values == 2 and locations[one] == loc and locations[two] == loc and nativeCalls == 0,
        "append preserves both without native")
    expect(log[#log] == "event=wear status=added worn=2 special=2", "append counts")
    expect(wrapped({item = third, character = player}) == false and nativeCalls == 0, "cap rejects")
    expect(log[#log] == "event=wear status=rejected reason=cap worn=2 special=2", "cap counts")
    local before = #log
    expect(wrapped({item = two, character = player}) == false and #log == before, "rewear no-op")
    values, locations = {one}, {[one] = loc}
    local observed = false
    wrapped = wrap(function(self)
        observed = slot.multi == false
        return native(self)
    end)
    local value, gap, marker = wrapped({item = normal, character = player})
    expect(value and gap == nil and marker == "native" and observed and slot.multi, "replacement window and returns")
    expect(locations[one] == nil and locations[normal] == loc, "native replaces original")
    expect(log[#log] == "event=wear status=replaced worn=1 special=0", "replacement counts")
    expect(wrapped({item = one, character = player}) == true and locations[normal] == nil, "reverse replacement")
    local throwing = wrap(function() error("wear failure") end)
    local ok, err = pcall(throwing, {item = normal, character = player})
    expect(not ok and tostring(err):find("wear failure", 1, true) and slot.multi, "exception restores flag")
    values, locations = {}, {}
    for i = 1, 127 do local x = makeItem("Other." .. i); values[i], locations[x] = x, elsewhere end
    local calls = nativeCalls
    expect(wrapped({item = one, character = player}) == false and nativeCalls == calls, "empty slot save limit")
    expect(log[#log] == "event=wear status=rejected reason=save-limit worn=0 special=0", "empty limit counts")
    locations[values[1]] = nil; values[1] = one; locations[one] = loc
    expect(wrapped({item = two, character = player}) == false, "append save limit")
    expect(wrapped({item = normal, character = player}) == true and #values == 127, "replacement at limit")
    expect(events >= 3, "successful operations notify")
    local externalCalls = 0
    local external = wrap(function(_, extra) externalCalls = externalCalls + 1; return "native", extra end)
    local unrelated = makeItem("Base.Pistol", elsewhere)
    local externalResult, externalArg = external({item = unrelated, character = player}, "extra")
    expect(externalResult == "native" and externalArg == "extra" and externalCalls == 1,
        "unrelated item delegates with returns")
    external({item = one, character = {}}, "extra")
    expect(externalCalls == 2, "nonlocal actor delegates")
    values, locations = {one}, {[one] = loc}
    local nestedResult
    local reentrant
    reentrant = wrap(function(self)
        nestedResult = reentrant({item = third, character = player})
        return native(self)
    end)
    expect(reentrant({item = normal, character = player}) == true and nestedResult == false and slot.multi,
        "nested wear fails closed during replacement")
end

do
    local loc, values, locations, trace = {}, {}, {}, {}
    local events, refreshes, nativeCalls, rootPresent, inHand, equipped = 0, 0, 0, true, false, true
    local worn = {}
    function worn:size() return #values end
    function worn:getItemByIndex(i) return values[i + 1] end
    function worn:getLocation(item) return locations[item] end
    function worn:remove(item)
        trace[#trace + 1] = "detach"
        for i, value in ipairs(values) do if item == value then table.remove(values, i); break end end
        locations[item] = nil
    end
    function worn:setItem() error("multi slot clear forbidden") end
    local cell = {addToProcessItemsRemove = function(_, item) trace[#trace + 1] = item end}
    local player = {
        getInventory = function() return {} end,
        getCell = function() return cell end,
        onWornItemsChanged = function() trace[#trace + 1] = "changed" end,
        getPlayerNum = function() return 0 end,
        removeAttachedItem = function() trace[#trace + 1] = "attached" end,
        isEquipped = function() trace[#trace + 1] = "equipped"; return equipped end,
        removeFromHands = function() trace[#trace + 1] = "hands"; return false end,
    }
    local inventory = {
        isLocalSinglePlayer = function(actor) return actor == player end,
        containsDirect = function() return rootPresent end,
        wornEntries = function()
            local entries = {}
            for _, value in ipairs(values) do entries[#entries + 1] = {item = value, location = locations[value]} end
            return entries, worn
        end,
    }
    local logs = {}
    local fixture = {
        ItemBodyLocation = {SATCHEL = loc},
        instanceof = function() return true end,
        triggerEvent = function() events = events + 1 end,
        getPlayerInventory = function() return {refreshBackpacks = function() refreshes = refreshes + 1 end} end,
        require = function(name)
            if name == "modelus-core/Inventory" then return inventory end
            if name == "modelus-core/Diagnostics" then
                return {log = function(_, _, message) logs[#logs + 1] = message end}
            end
            return {}
        end,
    }
    setmetatable(fixture, {__index = _G})
    local text = source:gsub("local activeConfig\n", "local activeConfig = {specialTypes = {['" .. medical .. "'] = true}}\n")
    text = text:gsub("return SatchelWear%s*$", "return handCompleteWrapper, transferRemoveWrapper")
    local c = assert((loadstring or load)(text, "@satchel-hand-transfer-fixture"))
    setfenv(c, fixture)
    local handFactory, transferFactory = c()
    local item = {getFullType = function() return medical end, getContainer = function() return nil end}
    local function wear()
        values, locations, trace = {item}, {[item] = loc}, {}
    end
    local action = {item = item, character = player, isAlreadyEquipped = function() return inHand end}
    local hand = handFactory(function(self, extra)
        expect(self == action and extra == "extra", "hand forwards self and arguments")
        nativeCalls = nativeCalls + 1
        return "hand-result"
    end)
    wear(); inHand = true
    expect(hand(action, "extra") == "hand-result" and locations[item] == loc, "already in hand delegates")
    inHand = false; rootPresent = false
    expect(hand(action, "extra") == false and locations[item] == loc, "stale root fails closed")
    rootPresent = true
    expect(hand(action, "extra") == "hand-result" and locations[item] == nil, "hand detaches")
    expect(events == 1 and trace[1] == "detach" and trace[2] == item, "hand exact detach and event")
    expect(logs[#logs] == "event=detach path=hand status=removed worn=0 special=0", "hand log")
    wear(); local originalRemove = worn.remove; worn.remove = false
    local before = nativeCalls
    expect(hand(action, "extra") == false and nativeCalls == before, "hand detach failure blocks native")
    worn.remove = originalRemove
    values, locations = {}, {}
    expect(hand(action, "extra") == "hand-result", "unworn hand delegates")
    local transferSelf = {}
    local transfer = transferFactory(function(self, actor, value, extra)
        expect(self == transferSelf and actor == player and value == item and extra == "extra", "transfer forwards arguments")
        return "transfer-result"
    end)
    expect(transfer(transferSelf, player, item, "extra") == "transfer-result", "unworn transfer delegates")
    wear()
    expect(transfer(transferSelf, player, item) == false, "transfer preserves false removeFromHands")
    expect(trace[1] == "attached" and trace[2] == "equipped" and trace[3] == "hands"
        and trace[4] == "detach" and trace[5] == item, "transfer ordering and exact identity")
    expect(events == 2 and refreshes == 1 and locations[item] == nil, "transfer event and refresh")
    expect(logs[#logs] == "event=detach path=transfer status=removed worn=0 special=0", "transfer log")
    wear(); equipped = false
    expect(transfer(transferSelf, player, item) == true and locations[item] == loc, "unequipped transfer no-op")
    equipped = true; wear(); worn.remove = false
    expect(transfer(transferSelf, player, item) == false and locations[item] == loc,
        "transfer detach failure never calls dangerous native removal")
    worn.remove = originalRemove
    local guardedText = text:gsub("local wearWindow = false", "local wearWindow = true")
        :gsub("return handCompleteWrapper, transferRemoveWrapper%s*$",
            "return handCompleteWrapper, transferRemoveWrapper, unequipCompleteWrapper")
    local guardedChunk = assert((loadstring or load)(guardedText, "@satchel-reentry-fixture"))
    setfenv(guardedChunk, fixture)
    local guardedHand, guardedTransfer, guardedUnequip = guardedChunk()
    local delegated = 0
    local original = function() delegated = delegated + 1; return true end
    wear()
    expect(guardedHand(original)(action) == false, "nested hand fails closed")
    expect(guardedTransfer(original)(transferSelf, player, item) == false, "nested transfer fails closed")
    expect(guardedUnequip(original)(action) == false, "nested unequip fails closed")
    expect(delegated == 0 and locations[item] == loc and #trace == 0,
        "nested operations do not detach or delegate")
end

do
    local function setup(shared, failActivation, noPlayer)
        local location, log = {}, {}
        local function group(fail)
            local slot = {flag = false, writes = 0, fail = fail}
            function slot:isMultiItem()
                if self.fail and self.flag then self.fail = false; return false end
                return self.flag
            end
            function slot:setMultiItem(value) self.flag = value; self.writes = self.writes + 1 end
            return {slot = slot, getOrCreateLocation = function() return slot end,
                getLocation = function() return slot end}
        end
        local globalGroup = group(false)
        local playerGroup = shared and globalGroup or group(failActivation)
        local currentGroup = globalGroup
        local player
        local worn = {getBodyLocationGroup = function() return playerGroup end}
        player = {getWornItems = function() return worn end}
        local inventory = {
            isLocalSinglePlayer = function(value) return value == player end,
            wornEntries = function() return {}, worn end,
        }
        local function event()
            local e = {callbacks = {}, adds = 0, removes = 0}
            e.Add = function(callback) e.callbacks[#e.callbacks + 1] = callback; e.adds = e.adds + 1 end
            e.Remove = function(callback)
                for index, value in ipairs(e.callbacks) do
                    if value == callback then table.remove(e.callbacks, index); break end
                end
                e.removes = e.removes + 1
            end
            return e
        end
        local boot, start = event(), event()
        local original = function() return true end
        local e = {
            Events = {OnGameBoot = boot, OnGameStart = start},
            BodyLocations = {getGroup = function() return currentGroup end},
            ItemBodyLocation = {SATCHEL = location},
            ItemTag = {WEARABLE = {}},
            ISWearClothing = {complete = original, isAlreadyEquipped = original, isValid = original},
            ISUnequipAction = {complete = original},
            ISEquipWeaponAction = {complete = original},
            ISTransferAction = {removeItemOnCharacter = original},
            isClient = function() return false end, isServer = function() return false end,
            getSpecificPlayer = function() if not noPlayer then return player end end,
            getCell = function() return {} end, triggerEvent = function() end,
            instanceof = function(item) return item ~= nil and item.container == true end,
            require = function(name)
                if name == "modelus-core/Inventory" then return inventory end
                if name == "modelus-core/Diagnostics" then
                    return {log = function(_, _, message) log[#log + 1] = message end}
                end
                return {}
            end,
        }
        setmetatable(e, {__index = _G})
        local chunk = assert((loadstring or load)(source, "@satchel-install-fixture"))
        setfenv(chunk, e)
        return {module = chunk(), env = e, global = globalGroup, playerGroup = playerGroup,
            player = player, boot = boot, start = start, log = log, location = location,
            original = original, setGlobal = function(value) currentGroup = value end, makeGroup = group}
    end
    local config = {maxWorn = 2, specialTypes = specials}
    local f = setup(false, false, false)
    expect(f.module.canRestorePair(f.player, f.location, {}) == false, "inactive pair denied")
    expect(f.module.install({maxWorn = 3, specialTypes = specials}) == false, "invalid install config")
    expect(f.module.install(config) == true, "install succeeds")
    expect(f.global.slot.flag and f.playerGroup.slot.flag, "both groups active")
    expect(f.boot.adds == 1 and f.start.adds == 1, "one callback per event")
    expect(f.env.ISWearClothing.complete ~= f.original and f.env.ISWearClothing.isAlreadyEquipped ~= f.original
        and f.env.ISUnequipAction.complete ~= f.original and f.env.ISEquipWeaponAction.complete ~= f.original
        and f.env.ISTransferAction.removeItemOnCharacter ~= f.original, "all five wrappers installed")
    expect(f.log[#f.log - 1] == "event=install slot=base:satchel cap=2 multi=true"
        and f.log[#f.log] == "event=install slot=base:satchel cap=2 multi=true", "installation diagnostics")
    local saved = f.env.ISWearClothing.complete
    expect(f.module.install(config) == true and f.env.ISWearClothing.complete == saved
        and f.boot.adds == 1 and f.start.adds == 1, "equivalent install idempotent")
    expect(f.module.install({maxWorn = 2, specialTypes = {[medical] = true, [military] = true,
        ["Base.Other"] = true}}) == false, "changed configuration rejected")
    local nextGroup = f.makeGroup(false)
    f.setGlobal(nextGroup)
    f.boot.callbacks[1]()
    expect(nextGroup.slot.flag == true, "boot activates new group")
    f.start.callbacks[1]()
    expect(f.log[#f.log] == "event=ready worn=0 special=0 cap=2", "ready reports counts")
    local function bag(fullType)
        return {container = true, getFullType = function() return fullType end,
            canBeEquipped = function() return f.location end}
    end
    local special1, special2, same, normal = bag(medical), bag(military), bag(medical), bag("Base.Bag_Satchel")
    expect(f.module.canRestorePair(f.player, f.location, {special1, special2}), "distinct special pair")
    expect(f.module.canRestorePair(f.player, f.location, {special1, same}), "same type different identity")
    expect(not f.module.canRestorePair(f.player, f.location, {special1, normal}), "normal cannot join pair")
    expect(not f.module.canRestorePair(f.player, f.location, {special1}), "singleton not a pair")
    expect(f.module.permitsSingletonRestore(f.player, {}, special1, special2), "unrelated location unchanged")
    expect(not f.module.permitsSingletonRestore(f.player, f.location, special1, special2), "special singleton blocked")
    expect(f.module.permitsSingletonRestore(f.player, f.location, normal, special1), "ordinary singleton allowed")
    local sameGroup = setup(true, false, false)
    expect(sameGroup.module.install(config) and sameGroup.global.slot.writes == 1, "shared group written once")
    local failure = setup(false, true, false)
    expect(not failure.module.install(config), "failed slot activation rejects installation")
    expect(not failure.global.slot.flag and not failure.playerGroup.slot.flag, "failed activation restores flags")
    expect(failure.env.ISWearClothing.complete == failure.original
        and failure.env.ISWearClothing.isAlreadyEquipped == failure.original
        and failure.env.ISUnequipAction.complete == failure.original
        and failure.env.ISEquipWeaponAction.complete == failure.original
        and failure.env.ISTransferAction.removeItemOnCharacter == failure.original, "failed install restores hooks")
    expect(#failure.boot.callbacks == 0 and #failure.start.callbacks == 0, "failed install removes callbacks")
    local absent = setup(false, false, true)
    expect(absent.module.install(config), "install does not require player")
    local logCount = #absent.log
    absent.start.callbacks[1]()
    expect(#absent.log == logCount, "no ready without player")
end

return assertions
