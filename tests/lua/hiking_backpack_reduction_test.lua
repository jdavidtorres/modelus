local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local function fixture(disabled)
    local callbacks, logs = {}, {}
    local client, server, player = false, false, nil
    local env = {
        require = function(name) error("unexpected dependency " .. name) end,
        Events = setmetatable({
            OnGameStart = { Add = function(fn) assert(not callbacks.start); callbacks.start = fn end },
            OnPlayerUpdate = { Add = function(fn) assert(not callbacks.update); callbacks.update = fn end },
        }, { __index = function(_, name) error("unexpected event " .. name) end }),
        isClient = function() return client end,
        isServer = function() return server end,
        getSpecificPlayer = function(index) assert(index == 0); return player end,
        instanceof = function(item, kind) return kind == "InventoryContainer" and item.container == true end,
        print = function(line) logs[#logs + 1] = line end,
    }
    setmetatable(env, { __index = _G })
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/hiking-backpack-reduction/HikingBackpackReduction.lua"))
    setfenv(chunk, env)
    if not disabled then chunk() end
    local function container(items)
        return { getItems = function()
            return {size=function() return #items end, get=function(_, index) return items[index+1] end}
        end, getWeightReduction=function(self) return self.reduction end,
        capacity=20, capacityWrites=0, reductionWrites=0,
        getCapacity=function(self) return self.capacity end,
        setCapacity=function(self, value) self.capacityWrites=self.capacityWrites+1; self.capacity=value end }
    end
    local function bag(fullType, value, children)
        local inner = container(children or {})
        inner.reduction = value
        if fullType == "Base.Bag_Satchel" or fullType == "Base.Bag_SatchelPhoto"
                or fullType == "Base.Bag_Satchel_Medical" or fullType == "Base.Bag_Satchel_Military"
                or fullType == "Base.Bag_Satchel_Fishing" then inner.capacity = 12 end
        if fullType == "Base.Bag_BigHikingBag" or fullType == "Base.Bag_BigHikingBag_Travel" then inner.capacity = 22 end
        local item = {container=true, reduction=value, writes=0}
        function item:getFullType() return fullType end
        function item:getInventory() return inner end
        function item:getWeightReduction() return self.reduction end
        function item:setWeightReduction(value)
            self.writes = self.writes + 1
            if self.fail then error("private") end
            self.reduction, inner.reduction = value, value
            inner.reductionWrites = inner.reductionWrites + 1
        end
        local function unexpected() error("unexpected item mutation or capability access") end
        item.setActualWeight, item.setWeight, item.setCapacity = unexpected, unexpected, unexpected
        item.getScriptItem, item.getModData = unexpected, unexpected
        inner.setWeight, inner.getModData = unexpected, unexpected
        if fullType == "Base.Bag_Satchel" then
            item.capacity, item.capacityWrites = 12, 0
            function item:getCapacity() return inner:getCapacity() end
            function item:setCapacity(value)
                self.capacityWrites = self.capacityWrites + 1
                self.capacity = value
                inner:setCapacity(value)
            end
        end
        return item
    end
    local function ring(fullType, children)
        local item = bag(fullType, 0, children)
        local inner = item:getInventory()
        inner.capacity = 1
        item.reductionAccesses = 0
        local function poison()
            item.reductionAccesses = item.reductionAccesses + 1
            error("unexpected reduction access")
        end
        item.getWeightReduction, item.setWeightReduction, inner.getWeightReduction = poison, poison, poison
        return item
    end
    return {
        callbacks=callbacks, logs=logs, bag=bag, ring=ring, container=container,
        setPlayer=function(value) player=value end,
        setClient=function(value) client=value end,
        setServer=function(value) server=value end,
        player=function(root) return {getInventory=function() return root end, isDead=function(self) return self.dead end} end,
        update=function(who, count) for _=1,count do if callbacks.update then callbacks.update(who) end end end,
        start=function() if callbacks.start then callbacks.start() end end,
    }
end

local f = fixture()
expect(type(f.callbacks.start) == "function" and type(f.callbacks.update) == "function", "events registered")
local names = {"Base.Bag_NormalHikingBag", "Base.Bag_HikingBag_Travel", "Base.Bag_BigHikingBag", "Base.Bag_BigHikingBag_Travel"}
local bags = {}
for index, name in ipairs(names) do bags[index] = f.bag(name, ({70,75,80,80})[index]) end
bags[1].worn = true
local unrelated = f.bag("Base.OtherBag", 75, {bags[4]})
local lookalike = f.bag("Other.Bag_NormalHikingBag", 75)
local nonContainer = {getFullType=function() return names[1] end}
local correct = f.bag(names[4], 100)
local offTree = f.bag(names[3], 75)
local items = {bags[1], bags[2], bags[3], unrelated, correct, bags[1], lookalike, nonContainer}
local player = f.player(f.container(items))
f.setPlayer(player)
f.callbacks.start()
for _, bag in ipairs(bags) do
    expect(bag.reduction == 100 and bag:getInventory():getWeightReduction() == 100 and bag.writes == 1
        and bag:getInventory().reductionWrites == 1 and bag:getInventory().capacity == 50
        and bag:getInventory().capacityWrites == 1, "target normalized once")
end
expect(correct:getInventory().capacity == 50 and correct:getInventory().capacityWrites == 1
    and correct.writes == 0 and correct:getInventory().reductionWrites == 0,
    "already reduced big travel bag receives capacity without reduction writes")
expect(unrelated.reduction == 75 and offTree.reduction == 75 and offTree:getInventory().reduction == 75
    and offTree:getInventory().capacity == 22 and offTree.writes == 0
    and offTree:getInventory().capacityWrites == 0 and offTree:getInventory().reductionWrites == 0 and lookalike.writes == 0,
    "untargeted objects unchanged")
local acquired = f.bag(names[3], 75)
items[#items+1] = acquired
f.update(player, 29)
expect(acquired.writes == 0 and acquired:getInventory().capacity == 22
    and acquired:getInventory().capacityWrites == 0 and acquired:getInventory().reductionWrites == 0,
    "no scan before 30th callback")
f.update(player, 1)
expect(acquired.writes == 1 and acquired.reduction == 100 and acquired:getInventory().reduction == 100
    and acquired:getInventory().reductionWrites == 1 and acquired:getInventory().capacityWrites == 1
    and acquired:getInventory().capacity == 50, "30th callback scans")
f.update(player, 30)
for _, bag in ipairs(bags) do
    expect(bag.writes == 1 and bag:getInventory().reductionWrites == 1
        and bag:getInventory().capacityWrites == 1, "startup bag remains normalized")
end
expect(acquired.writes == 1 and acquired:getInventory().reductionWrites == 1
    and acquired:getInventory().capacityWrites == 1 and correct.writes == 0
    and correct:getInventory().reductionWrites == 0 and correct:getInventory().capacityWrites == 1,
    "subsequent scan does not rewrite normalized bags")
local failing = f.bag(names[2], 75)
local sibling = f.bag(names[3], 75)
failing.fail = true
items[#items+1], items[#items+2] = failing, sibling
f.update(player, 30)
expect(failing.reduction == 75 and sibling.reduction == 100, "failed setter isolates sibling")
f.update(player, 30)
expect(#f.logs == 1 and failing.writes == 2, "warnings bounded and write retried")
failing.fail = false
f.update(player, 30)
expect(failing.reduction == 100, "retry succeeds")
failing.fail = true
failing.reduction, failing:getInventory().reduction = 75, 75
f.callbacks.start()
expect(#f.logs == 2, "game start resets warning latch")
failing.fail = false
local fresh = fixture()
fresh.callbacks.start()
local delayed = fresh.bag(names[1], 75)
local delayedPlayer = fresh.player(fresh.container({delayed}))
fresh.setPlayer(delayedPlayer)
fresh.update(delayedPlayer, 1)
expect(delayed.reduction == 100, "first eligible update scans when start lacks player")
local controls = fixture()
local target = controls.bag(names[1], 75)
local controlledPlayer = controls.player(controls.container({target}))
controls.setPlayer(controlledPlayer)
controls.setClient(true)
controls.callbacks.start()
controls.update(controlledPlayer, 31)
controls.setClient(false)
controls.setServer(true)
controls.callbacks.start()
controls.update(controlledPlayer, 31)
controls.setServer(false)
controlledPlayer.dead = true
controls.update(controlledPlayer, 31)
controlledPlayer.dead = false
controls.update(nil, 31)
controls.update(controls.player(controls.container({})), 31)
expect(target.writes == 0, "client, server, dead, nil and other players do nothing")
controls.update(controlledPlayer, 1)
expect(target.writes == 1, "eligible player receives initial scan")
local cycles = fixture()
local cycleBag = cycles.bag(names[1], 75)
local cycleItems = {cycleBag}
local cycleRoot = cycles.container(cycleItems)
cycleBag.getInventory = function() return cycleRoot end
cycleRoot.reduction = 75
cycleBag.setWeightReduction = function(self, value)
    self.writes = self.writes + 1
    self.reduction, cycleRoot.reduction = value, value
end
local cyclePlayer = cycles.player(cycleRoot)
cycles.setPlayer(cyclePlayer)
cycles.callbacks.start()
expect(cycleBag.writes == 1 and cycleBag.reduction == 100, "cyclic tree visited once")
local bad = fixture()
local broken = bad.bag(names[1], 75)
local good = bad.bag(names[2], 75)
local originalGetter = broken.getWeightReduction
broken.getWeightReduction = function() return -1 end
local badPlayer = bad.player(bad.container({broken,good}))
bad.setPlayer(badPlayer)
bad.callbacks.start()
expect(broken.writes == 0 and good.writes == 1 and #bad.logs == 1, "invalid reads isolated")
broken.getWeightReduction = originalGetter
bad.update(badPlayer, 30)
expect(broken.writes == 1, "invalid read retried")
for _, invalid in ipairs({ -1, 101, 0.5, math.huge, 0/0, "75" }) do
    for _, innerInvalid in ipairs({false, true}) do
        local invalidFixture = fixture()
        local invalidBag = invalidFixture.bag(names[1], 75)
        local survivor = invalidFixture.bag(names[2], 75)
        if innerInvalid then
            invalidBag:getInventory().getWeightReduction = function() return invalid end
        else
            invalidBag.getWeightReduction = function() return invalid end
        end
        local invalidPlayer = invalidFixture.player(invalidFixture.container({invalidBag, survivor}))
        invalidFixture.setPlayer(invalidPlayer)
        invalidFixture.start()
        expect(invalidBag.writes == 0 and survivor.writes == 1 and #invalidFixture.logs == 1,
            "invalid " .. (innerInvalid and "inner" or "outer") .. " reduction isolates sibling")
    end
end
local anonymous = fixture()
local unreadable = anonymous.bag(names[1], 75)
local anotherUnreadable = anonymous.bag(names[2], 75)
local anonymousSibling = anonymous.bag(names[3], 75)
local originalType = unreadable.getFullType
unreadable.getFullType = function() error("private save identifier") end
anotherUnreadable.getFullType = unreadable.getFullType
local anonymousPlayer = anonymous.player(anonymous.container({unreadable, anotherUnreadable, anonymousSibling}))
anonymous.setPlayer(anonymousPlayer)
anonymous.start()
expect(anonymousSibling.writes == 1 and #anonymous.logs == 1
    and anonymous.logs[1]:find("item_read unknown", 1, true)
    and not anonymous.logs[1]:find("private", 1, true), "generic type warning is bounded and sanitized")
anonymous.update(anonymousPlayer, 30)
expect(#anonymous.logs == 1 and unreadable.writes == 0, "generic warning remains bounded on retry")
unreadable.getFullType = originalType
anonymous.update(anonymousPlayer, 30)
expect(unreadable.writes == 1 and #anonymous.logs == 1, "unreadable type retried after recovery")
anonymous.start()
expect(#anonymous.logs == 2 and anonymous.logs[2]:find("item_read unknown", 1, true),
    "generic warning resets on game start")
local readback = fixture()
local mismatch = readback.bag(names[1], 75)
local companion = readback.bag(names[2], 75)
local setter = mismatch.setWeightReduction
mismatch.setWeightReduction = function(self, value) self.writes = self.writes + 1 end
local readbackPlayer = readback.player(readback.container({mismatch,companion}))
readback.setPlayer(readbackPlayer)
readback.callbacks.start()
expect(mismatch.writes == 1 and companion.writes == 1 and #readback.logs == 1, "bad readback isolated")
mismatch.setWeightReduction = setter
readback.update(readbackPlayer, 30)
expect(mismatch.reduction == 100 and mismatch.writes == 2, "bad readback retried")
local traversal = fixture()
local treeTarget = traversal.bag(names[1], 75)
local normalRoot = traversal.container({treeTarget})
local unavailable = true
local unstableRoot = {getItems=function() if unavailable then error("private") end; return normalRoot:getItems() end}
local treePlayer = traversal.player(unstableRoot)
traversal.setPlayer(treePlayer)
traversal.callbacks.start()
traversal.update(treePlayer, 1)
expect(treeTarget.writes == 0 and #traversal.logs == 1, "traversal error contained and warning bounded")
unavailable = false
traversal.update(treePlayer, 30)
expect(treeTarget.writes == 1, "failed traversal retried after interval")
local failedUpdate = fixture()
local retryBag = failedUpdate.bag(names[1], 75)
local retryRoot = failedUpdate.container({retryBag})
local attempts, rootFails = 0, true
local retryPlayer = failedUpdate.player({getItems=function()
    attempts = attempts + 1
    if rootFails then error("private") end
    return retryRoot:getItems()
end})
failedUpdate.setPlayer(retryPlayer)
failedUpdate.start()
failedUpdate.update(retryPlayer, 1)
failedUpdate.update(retryPlayer, 29)
expect(attempts == 2 and retryBag.writes == 0 and #failedUpdate.logs == 1,
    "failed initial update waits for a full interval and bounds traversal warning")
rootFails = false
failedUpdate.update(retryPlayer, 1)
expect(attempts == 3 and retryBag.writes == 1, "failed update retries at callback 30")
local rootless = fixture()
local rootTarget = rootless.bag(names[1], 75)
local rootValue
local rootPlayer = {getInventory=function() return rootValue end, isDead=function() return false end}
rootless.setPlayer(rootPlayer)
rootless.callbacks.start()
rootValue = rootless.container({rootTarget})
rootless.update(rootPlayer, 1)
expect(rootTarget.writes == 1, "missing root at start retries on first update")
local disabled = fixture(true)
local untouched = disabled.bag(names[1], 75)
local disabledItems = {untouched}
local disabledPlayer = disabled.player(disabled.container(disabledItems))
disabled.setPlayer(disabledPlayer)
disabled.start()
local disabledAcquired = disabled.bag(names[2], 80)
disabledItems[2] = disabledAcquired
disabled.update(disabledPlayer, 90)
expect(not disabled.callbacks.start and not disabled.callbacks.update and #disabled.logs == 0
    and untouched.writes == 0 and untouched.reduction == 75 and untouched:getInventory().reduction == 75
    and disabledAcquired.writes == 0 and disabledAcquired.reduction == 80
    and disabledAcquired:getInventory().reduction == 80,
    "without feature loading, game start and updates cannot alter existing or acquired bags")
items[1], items[6] = lookalike, lookalike
local previousWrites = bags[1].writes
f.update(player, 30)
expect(bags[1].reduction == 100 and bags[1].writes == previousWrites, "processed dropped bag remains unchanged")
local capacityTests = fixture()
local brokenCapacity = capacityTests.bag(names[1], 100)
local mappedSibling = capacityTests.bag(names[2], 100, {brokenCapacity})
local stable = capacityTests.bag(names[1], 100)
stable:getInventory().capacity = 50
local capPlayer = capacityTests.player(capacityTests.container({mappedSibling, brokenCapacity, stable}))
capacityTests.setPlayer(capPlayer)
local brokenInner = brokenCapacity:getInventory()
local getter, setter = brokenInner.getCapacity, brokenInner.setCapacity
brokenInner.getCapacity = function() return -1 end
capacityTests.start()
expect(mappedSibling:getInventory().capacity == 50 and brokenInner.capacityWrites == 0
    and stable:getInventory().capacityWrites == 0 and stable.writes == 0 and #capacityTests.logs == 1,
    "invalid capacity isolates sibling and already normalized is untouched")
capacityTests.update(capPlayer, 30)
expect(#capacityTests.logs == 1, "capacity warning bounded")
brokenInner.getCapacity = getter
brokenInner.setCapacity = function() error("private") end
capacityTests.update(capPlayer, 30)
expect(#capacityTests.logs == 1, "warning limiter remains bounded per bag")
brokenInner.setCapacity = function(self) self.capacityWrites = self.capacityWrites + 1 end
capacityTests.update(capPlayer, 30)
expect(brokenInner.capacity == 20, "no-op setter fails readback")
brokenInner.setCapacity = setter
capacityTests.update(capPlayer, 30)
expect(brokenInner.capacity == 50 and brokenInner.capacityWrites == 2 and brokenCapacity.writes == 0,
    "capacity retry succeeds without reduction writes")
for _, invalid in ipairs({-1, 51, 0.5, math.huge, 0/0, "20"}) do
    local x = fixture()
    local b, siblingBag = x.bag(names[1], 100), x.bag(names[2], 100)
    b:getInventory().getCapacity = function() return invalid end
    x.setPlayer(x.player(x.container({b, siblingBag})))
    x.start()
    expect(b:getInventory().capacityWrites == 0 and siblingBag:getInventory().capacity == 50
        and x.logs[1]:find("capacity_read", 1, true), "invalid capacity fails closed")
end
local missing = fixture()
local missingBag = missing.bag(names[1], 100)
missingBag:getInventory().getCapacity = false
missing.setPlayer(missing.player(missing.container({missingBag})))
missing.start()
expect(#missing.logs == 1 and missing.logs[1]:find("capacity_read", 1, true), "missing capacity getter fails closed")
for _, mode in ipairs({"throw", "noop"}) do
    local x = fixture()
    local b, siblingBag = x.bag(names[1], 100), x.bag(names[2], 100)
    local inner = b:getInventory()
    local originalSetter = inner.setCapacity
    inner.setCapacity = function(self)
        self.capacityWrites = self.capacityWrites + 1
        if mode == "throw" then error("private") end
    end
    local p = x.player(x.container({b, siblingBag}))
    x.setPlayer(p)
    x.start(); x.update(p, 30)
    expect(#x.logs == 1 and x.logs[1]:find(mode == "throw" and "capacity_write" or "capacity_verify", 1, true)
        and siblingBag:getInventory().capacity == 50 and inner.capacityWrites == 2,
        "capacity failure stage bounded and siblings continue")
    inner.setCapacity = originalSetter
    x.update(p, 30)
    expect(inner.capacity == 50, "capacity failure retried")
end
local nestedCapacity = fixture()
local nestedTravel = nestedCapacity.bag(names[2], 100)
local nestedHolder = nestedCapacity.bag("Base.OtherBag", 75, {nestedTravel, nestedTravel})
nestedCapacity.setPlayer(nestedCapacity.player(nestedCapacity.container({nestedHolder})))
nestedCapacity.start()
expect(nestedTravel:getInventory().capacity == 50 and nestedTravel:getInventory().capacityWrites == 1
    and nestedHolder:getInventory().capacityWrites == 0, "nested aliased travel bag changes once")
local waist = fixture()
local waistTypes = {
    {"Base.Bag_FannyPackFront", "Base.Bag_FannyPackBack", 85},
    {"Base.Bag_FannyPackFront_Hide", "Base.Bag_FannyPackBack_Hide", 65},
    {"Base.Bag_FannyPackFront_Tarp", "Base.Bag_FannyPackBack_Tarp", 60},
}
local waistItems, waistBags = {}, {}
for _, pair in ipairs(waistTypes) do
    for index = 1, 2 do
        local pack = waist.bag(pair[index], pair[3])
        pack:getInventory().capacity = 1
        waistBags[#waistBags + 1] = pack
    end
end
local waistHolder = waist.bag("Base.OtherBag", 75, {waistBags[2], waistBags[4], waistBags[6], waistBags[2]})
waistItems[1], waistItems[2], waistItems[3], waistItems[4] = waistBags[1], waistBags[3], waistBags[5], waistHolder
local foreign = waist.bag("Other.Bag_FannyPackFront", 85)
local outside = waist.bag("Base.Bag_FannyPackFront", 85)
foreign:getInventory().capacity, outside:getInventory().capacity = 1, 1
waistItems[5] = foreign
local waistPlayer = waist.player(waist.container(waistItems))
waist.setPlayer(waistPlayer)
waist.start()
for _, pack in ipairs(waistBags) do
    expect(pack.reduction == 100 and pack:getInventory().reduction == 100 and pack.writes == 1
        and pack:getInventory().capacity == 50 and pack:getInventory().capacityWrites == 1,
        "each carried waist pack is normalized once including nested aliases")
end
waist.update(waistPlayer, 30)
for _, pack in ipairs(waistBags) do
    expect(pack.writes == 1 and pack:getInventory().capacityWrites == 1, "waist pack normalization is idempotent")
end
expect(foreign.reduction == 85 and foreign:getInventory().capacity == 1 and foreign.writes == 0
    and outside.reduction == 85 and outside:getInventory().capacity == 1 and outside.writes == 0
    and waistHolder.reduction == 75 and waistHolder:getInventory().capacityWrites == 0,
    "other modules and outside inventory remain unchanged")
for _, pair in ipairs(waistTypes) do
    for index = 1, 2 do
        local opposite = waist.bag(pair[3 - index], pair[3])
        opposite:getInventory().capacity = 1
        waistItems[#waistItems + 1] = opposite
        waist.update(waistPlayer, 29)
        expect(opposite.reduction == pair[3] and opposite:getInventory().capacity == 1
            and opposite.writes == 0 and opposite:getInventory().capacityWrites == 0,
            "replacement opposite orientation stays vanilla until update 30")
        waist.update(waistPlayer, 1)
        expect(opposite.reduction == 100 and opposite:getInventory().reduction == 100
            and opposite:getInventory().capacity == 50 and opposite.writes == 1
            and opposite:getInventory().capacityWrites == 1, "replacement normalized on update 30")
    end
end
local satchels = fixture()
local satchel = satchels.bag("Base.Bag_Satchel", 65)
local photo = satchels.bag("Base.Bag_SatchelPhoto", 65)
local outsideSatchel = satchels.bag("Base.Bag_Satchel", 100)
outsideSatchel:getInventory().capacity = 20
local controlsSatchel = {
    satchels.bag("Base.Wallet_Female", 65),
    satchels.bag("Base.Handbag", 65),
    satchels.bag("Other.Bag_Satchel", 100),
}
controlsSatchel[3]:getInventory().capacity = 20
local specials = {}
for _, name in ipairs({"Medical", "Military", "Fishing", "Medical"}) do
    specials[#specials + 1] = satchels.bag("Base.Bag_Satchel_" .. name, 65)
end
local satchelItems = {satchel, photo, controlsSatchel[1], controlsSatchel[2], controlsSatchel[3]}
for _, item in ipairs(specials) do satchelItems[#satchelItems + 1] = item end
local satchelPlayer = satchels.player(satchels.container(satchelItems))
satchels.setPlayer(satchelPlayer)
satchels.start()
satchels.update(satchelPlayer, 30)
expect(satchel.reduction == 65 and satchel:getInventory().reduction == 65 and satchel.writes == 0
    and satchel:getInventory().capacity == 12 and satchel:getInventory().capacityWrites == 0
    and satchel.capacityWrites == 0, "fresh normal remains vanilla")
expect(photo.reduction == 65 and photo:getInventory().reduction == 65 and photo.writes == 0
    and photo:getInventory().capacity == 12 and photo:getInventory().capacityWrites == 0
    and outsideSatchel.reduction == 100 and outsideSatchel.writes == 0
    and outsideSatchel:getInventory().capacity == 20 and outsideSatchel.capacityWrites == 0,
    "photo and uncarried satchel remain unchanged")
for _, item in ipairs(controlsSatchel) do
    expect(item.writes == 0 and item:getInventory().capacityWrites == 0,
        "other item types remain unchanged")
end
for _, item in ipairs(specials) do
    expect(item.reduction == 100 and item:getInventory().reduction == 100 and item.writes == 1
        and item:getInventory().reductionWrites == 1 and item:getInventory().capacity == 20
        and item:getInventory().capacityWrites == 1, "each special normalized once")
end
expect(#satchels.logs == 0, "fresh normal and photo produce no warnings")

for _, startPath in ipairs({false, true}) do
    local x = fixture()
    local contents = {}
    for i = 1, 13 do contents[i] = {} end
    local old = x.bag("Base.Bag_Satchel", 100, contents)
    old:getInventory().capacity = 20
    old.worn = true
    local p = x.player(x.container({old}))
    x.setPlayer(p)
    if startPath then x.start() else x.update(p, 1) end
    expect(old.capacity == 12 and old:getCapacity() == 12 and old:getInventory().capacity == 12
        and old.reduction == 65 and old:getInventory().reduction == 65
        and old.capacityWrites == 1 and old:getInventory().capacityWrites == 1
        and old.writes == 1 and old:getInventory().reductionWrites == 1,
        "exact signature restored via outer setters on " .. (startPath and "start" or "live update"))
    expect(old.worn and old:getInventory():getItems():size() == 13
        and old:getInventory():getItems():get(0) == contents[1], "overfilled contents and worn identity preserved")
    x.update(p, 30)
    expect(old.capacityWrites == 1 and old:getInventory().capacityWrites == 1
        and old.writes == 1 and old:getInventory().reductionWrites == 1 and #x.logs == 0,
        "restoration is idempotent and silent")
end

for _, values in ipairs({{12,65,65}, {50,100,100}, {20,65,65}, {20,100,65}, {20,30,30}}) do
    local x = fixture()
    local old = x.bag("Base.Bag_Satchel", values[2])
    old:getInventory().capacity, old:getInventory().reduction = values[1], values[3]
    local p = x.player(x.container({old}))
    x.setPlayer(p); x.start(); x.update(p, 30)
    expect(old:getInventory().capacity == values[1] and old.reduction == values[2]
        and old:getInventory().reduction == values[3] and old.capacityWrites == 0
        and old:getInventory().capacityWrites == 0 and old.writes == 0
        and old:getInventory().reductionWrites == 0 and #x.logs == 0, "nonmatching signature is silent no-op")
end

for _, mode in ipairs({"throw", "noop", "partial"}) do
    local x = fixture()
    local old = x.bag("Base.Bag_Satchel", 100)
    old:getInventory().capacity = 20
    local original = old.setCapacity
    old.setCapacity = function(self, value)
        if mode == "partial" then original(self, value); error("private") end
        self.capacityWrites = self.capacityWrites + 1
        if mode == "throw" then error("private") end
    end
    local sibling = x.bag("Base.Bag_Satchel_Medical", 65)
    local p = x.player(x.container({old, sibling}))
    x.setPlayer(p); x.start(); x.update(p, 30)
    expect(#x.logs == 1 and x.logs[1]:find("[Modelus][HikingBackpackReduction] [WARN]", 1, true)
        and x.logs[1]:find((mode == "noop" and "restore_capacity_verify" or "restore_capacity_write")
            .. " Base.Bag_Satchel", 1, true)
        and not x.logs[1]:find("private", 1, true) and old.writes == 0
        and sibling:getInventory().capacity == 20 and sibling.reduction == 100,
        "restore failure is bounded and sibling continues")
    expect(old.capacityWrites == (mode == "partial" and 1 or 2),
        "partial restore is not forced on a nonmatching signature")
end

for _, entry in ipairs({{"Base.Bag_NormalHikingBag", 51}, {"Base.Bag_BigHikingBag", 51},
        {"Base.Bag_BigHikingBag_Travel", 51}, {"Base.Bag_FannyPackFront", 51}, {"Base.KeyRing", 11}}) do
    local x = fixture()
    local item = entry[1] == "Base.KeyRing" and x.ring(entry[1]) or x.bag(entry[1], 100)
    item:getInventory().capacity = entry[2]
    x.setPlayer(x.player(x.container({item}))); x.start()
    expect(item:getInventory().capacity == entry[2] and item:getInventory().capacityWrites == 0
        and #x.logs == 1 and x.logs[1]:find("capacity_read " .. entry[1], 1, true),
        "legacy capacity above target is never lowered")
end

local rings = fixture()
local ringNames = {
    "Base.KeyRing", "Base.KeyRing_CarDealer", "Base.KeyRing_Bass", "Base.KeyRing_BlueFox",
    "Base.KeyRing_Bug", "Base.KeyRing_Clover", "Base.KeyRing_EagleFlag", "Base.KeyRing_EightBall",
    "Base.KeyRing_Hotdog", "Base.KeyRing_Kitty", "Base.KeyRing_Nolans", "Base.KeyRing_Panther",
    "Base.KeyRing_PineTree", "Base.KeyRing_PrayingHands", "Base.KeyRing_RabbitFoot",
    "Base.KeyRing_RainbowStar", "Base.KeyRing_RubberDuck", "Base.KeyRing_SecurityPass",
    "Base.KeyRing_Sexy", "Base.KeyRing_Spiffos", "Base.KeyRing_StinkyFace", "Base.KeyRing_WestMaple",
    "Base.KeyRing_Racing12", "Base.KeyRing_Racing34", "Base.KeyRing_Racing58",
    "Base.KeyRing_Forged", "Base.KeyRing_Forged_Gold", "Base.KeyRing_Forged_Silver",
}
local key = {}
local ringItems, positives = {}, {}
for i, name in ipairs(ringNames) do
    positives[i] = rings.ring(name, {key})
    if i ~= 2 then ringItems[#ringItems + 1] = positives[i] end
end
local holder = rings.bag("Base.OtherBag", 75, {positives[2], positives[2]})
local large = rings.ring("Base.KeyRing_Large")
large:getInventory().capacity = 2
local foreign, future = rings.ring("Other.KeyRing"), rings.ring("Base.KeyRing_Future")
local above, loaded, offTree = rings.ring("Base.KeyRing"), rings.ring("Base.KeyRing"), rings.ring("Base.KeyRing")
above:getInventory().capacity, loaded:getInventory().capacity = 11, 10
local nonRing = {getFullType=function() return "Base.KeyRing" end}
for _, item in ipairs({holder, large, foreign, future, above, loaded, nonRing, positives[1]}) do
    ringItems[#ringItems + 1] = item
end
local ringPlayer = rings.player(rings.container(ringItems))
rings.setPlayer(ringPlayer)
rings.start()
for _, item in ipairs(positives) do
    local inner = item:getInventory()
    expect(inner.capacity == 10 and inner.capacityWrites == 1 and inner:getItems():get(0) == key
        and item.reductionAccesses == 0, "ordinary ring capacity only, once, with contents preserved")
end
expect(large:getInventory().capacity == 2 and large:getInventory().capacityWrites == 0
    and foreign:getInventory().capacityWrites == 0 and future:getInventory().capacityWrites == 0
    and above:getInventory().capacity == 11 and above:getInventory().capacityWrites == 0
    and loaded:getInventory().capacityWrites == 0 and offTree:getInventory().capacityWrites == 0,
    "large, foreign, future, higher, loaded and outside items are not written")
rings.update(ringPlayer, 30)
for _, item in ipairs(positives) do
    expect(item:getInventory().capacityWrites == 1 and item.reductionAccesses == 0, "ring scan is idempotent")
end
ringItems[#ringItems + 1] = offTree
rings.update(ringPlayer, 29)
expect(offTree:getInventory().capacity == 1 and offTree:getInventory().capacityWrites == 0, "acquired ring waits")
rings.update(ringPlayer, 1)
expect(offTree:getInventory().capacity == 10 and offTree:getInventory().capacityWrites == 1, "acquired ring scanned at 30")

local ringFallback = fixture()
ringFallback.start()
local fallbackRing = ringFallback.ring("Base.KeyRing")
local fallbackPlayer = ringFallback.player(ringFallback.container({fallbackRing}))
ringFallback.setPlayer(fallbackPlayer)
ringFallback.update(fallbackPlayer, 1)
expect(fallbackRing:getInventory().capacity == 10, "ring first eligible update fallback")

local ringControls = fixture()
local controlledRing = ringControls.ring("Base.KeyRing")
local ringControlledPlayer = ringControls.player(ringControls.container({controlledRing}))
ringControls.setPlayer(ringControlledPlayer)
ringControls.setClient(true); ringControls.start(); ringControls.update(ringControlledPlayer, 31)
ringControls.setClient(false); ringControls.setServer(true); ringControls.start(); ringControls.update(ringControlledPlayer, 31)
ringControls.setServer(false); ringControlledPlayer.dead = true; ringControls.update(ringControlledPlayer, 31)
ringControlledPlayer.dead = false; ringControls.update(nil, 31)
ringControls.update(ringControls.player(ringControls.container({})), 31)
expect(controlledRing:getInventory().capacityWrites == 0, "ring player guards prevent writes")
ringControls.update(ringControlledPlayer, 1)
expect(controlledRing:getInventory().capacity == 10, "eligible ring player scans")

local ringErrors = fixture()
local brokenRing, siblingRing = ringErrors.ring("Base.KeyRing_Bass", {key}), ringErrors.ring("Base.KeyRing_Bug", {key})
local brokenRingInner = brokenRing:getInventory()
local ringSetter = brokenRingInner.setCapacity
brokenRingInner.setCapacity = function(self) self.capacityWrites = self.capacityWrites + 1; error("private") end
local errorPlayer = ringErrors.player(ringErrors.container({brokenRing, siblingRing}))
ringErrors.setPlayer(errorPlayer)
ringErrors.start()
ringErrors.update(errorPlayer, 30)
expect(brokenRingInner.capacity == 1 and brokenRingInner.capacityWrites == 2
    and siblingRing:getInventory().capacity == 10 and #ringErrors.logs == 1
    and ringErrors.logs[1]:find("capacity_write Base.KeyRing_Bass", 1, true)
    and not ringErrors.logs[1]:find("private", 1, true)
    and brokenRing.reductionAccesses == 0 and siblingRing.reductionAccesses == 0
    and brokenRingInner:getItems():get(0) == key, "ring setter failure is isolated and sanitized")
brokenRingInner.setCapacity = ringSetter
ringErrors.update(errorPlayer, 30)
expect(brokenRingInner.capacity == 10 and brokenRingInner.capacityWrites == 3, "ring setter recovers at interval")
return assertions
