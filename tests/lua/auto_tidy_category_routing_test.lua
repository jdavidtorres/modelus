local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local root = { items={} }
local function container(items)
    local result = { items=items or {} }
    function result:getItems() return self.items end
    function result:isRemoveItemAllowed() return true end
    function result:isItemAllowed() return true end
    function result:hasRoomFor() return true end
    function result:getFreeCapacity() return self.free or 20 end
    return result
end
root = container()
local player = { data={} }
local observations = {}
local function observe(method, expected, ...)
    local count = select("#", ...)
    observations[#observations + 1] = { method=method, count=count, supplied=(...) }
    if count ~= expected then error(method .. " expected " .. expected .. " arguments, got " .. count) end
end
function player:getInventory() return root end
function player:getPlayerNum() return 0 end
function player:isDead() return false end
function player:isAsleep() return false end
function player:isGhostMode() return false end
function player:isPlayerMoving() return false end
function player:isDraggingCorpse() return false end
function player:getVehicle() return nil end
function player:pressedMovement() return false end
function player:getVariableBoolean(name) return name == "SitOnFurnitureStarted" end
function player:getCurrentActionContextStateName() return "sitonfurniture" end
function player:isSitOnGround() return false end
function player:isSittingOnFurniture() return true end
function player:isEquipped(...)
    observe("isEquipped", 1, ...)
    local value = ...
    return value.equipped == true
end
function player:getModData() return self.data end
local engine = {}
function player:getCharacterActions()
    return {
        isEmpty=function() return #engine == 0 end,
        size=function() return #engine end,
        get=function(_, index) return engine[index + 1] end,
    }
end

local function item(category, isBag)
    local value = { category=category, bag=isBag, owner=root, data={}, actual=1, unequipped=1 }
    function value:getContainer() return self.owner end
    function value:getDisplayCategory() return self.category end
    function value:getCategory() return self.category end
    function value:getAttachedSlot(...) observe("getAttachedSlot", 0, ...); return self.slot == nil and -1 or self.slot end
    function value:isFavorite(...) observe("isFavorite", 0, ...); if self.favorite == nil then return false end; return self.favorite end
    function value:isHumanCorpse(...) observe("isHumanCorpse", 0, ...); if self.corpse == nil then return false end; return self.corpse end
    function value:getIsCraftingConsumed(...) observe("getIsCraftingConsumed", 0, ...); if self.consumed == nil then return false end; return self.consumed end
    function value:getActualWeight() return self.actual end
    function value:getUnequippedWeight() return self.unequipped end
    function value:getWeight(...) observe("getWeight", 0, ...); return 0.1 end
    function value:getCount(...) observe("getCount", 0, ...); return 1 end
    function value:getFullType() return "Base." .. self.category end
    function value:isUnwanted(...) observe("isUnwanted", 1, ...); return self.unwanted == true end
    function value:hasModData() return next(self.data) ~= nil end
    function value:getModData() return self.data end
    function value:getID() return self.id end
    function value:getInventory() return self.inner end
    function value:isKeyRing() return self.ring == true end
    function value:isItemType(kind) return self.key == true and kind == "key" end
    function value:hasTag(tag) return tag == "lock" and self.lock == true end
    return value
end
local bag = item("Container", true)
bag.equipped, bag.id, bag.inner = true, 1, container()
function bag.inner:getContainingItem() return bag end
local food = item("Food", false)
root.items = { bag, food }

local queue = { queue={} }
local queueApi = { queues={[player]=queue}, calls=0 }
function queueApi.add(action)
    queueApi.calls = queueApi.calls + 1
    queue.queue[#queue.queue + 1] = action
    queue.current = action
    return queue
end
local native = {}
function native:derive(name)
    local derived = { Type=name }
    setmetatable(derived, { __index=self })
    return derived
end
function native:new(character, value, source, destination)
    return setmetatable({ character=character, item=value, srcContainer=source,
        destContainer=destination, maxTime=10, queueList={{items={value}, type=value:getFullType(), time=10}} }, { __index=self })
end
function native:isValid() return true end
function native:start() end
function native:update() end
function native:perform()
    for _, group in ipairs(self.queueList) do
        for _, value in ipairs(group.items) do
            self.item = value
            if not self:isValid() then break end
            self:transferItem(value)
        end
    end
end
function native:transferItem(value)
    if value.noMove then return end
    for index, existing in ipairs(self.srcContainer.items) do
        if existing == value then table.remove(self.srcContainer.items, index); break end
    end
    self.destContainer.items[#self.destContainer.items + 1] = value
    value.owner = self.destContainer
end

local scripts = {}
for index = 1, 82 do
    local key = index == 1 and "Food" or string.format("Category%02d", index)
    scripts[#scripts + 1] = { getDisplayCategory=function() return key end }
end
local menus = {}
local traceLines = {}
local env = setmetatable({
    math=math, string=string, table={sort=table.sort, concat=table.concat},
    ISTimedActionQueue=queueApi, ISInventoryTransferAction=native,
    ItemType={KEY="key"}, ItemTag={LOCK="lock"},
    isClient=function() return false end, isServer=function() return false end,
    round=function(value, places) local n = 10 ^ places; return math.floor(value * n + 0.5) / n end,
    getSpecificPlayer=function() return player end,
    print=function(line) traceLines[#traceLines + 1] = line end,
    instanceof=function(value, kind)
        return kind == "InventoryItem" and value and value.owner ~= nil
            or kind == "InventoryContainer" and value and value.bag == true
    end,
    getScriptManager=function() return { getAllItems=function() return scripts end } end,
    getTextOrNull=function(key) return key end, getText=function(key) return key end,
    ISInventoryPane={ getActualItems=function(items) return items end },
    ISContextMenu={ getNew=function()
        local menu = { options={} }
        function menu:addOption(label, target, callback)
            local option = { label=label, callback=callback }
            self.options[#self.options + 1] = option
            return option
        end
        function menu:setOptionChecked(option, checked) option.checked = checked end
        menus[#menus + 1] = menu
        return menu
    end },
}, { __index=function(_, key) if key ~= "next" then return _G[key] end end })
local loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
local trace
loader.install(env, function(name)
    if name == "auto-tidy/AutoTidyDiagnostics" then
        if not trace then
            local traceChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua"))
            setfenv(traceChunk, env)
            trace = traceChunk()
        end
        return trace
    end
    if name == "ISUI/ISInventoryPane" or name == "TimedActions/ISInventoryTransferAction" then return true end
    error("unexpected require: " .. name)
end)
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyCategoryRouting.lua"))
setfenv(chunk, env)
local routing = chunk()
local categories = env.require("modelus-core/InventoryCategories")
local selection = env.require("modelus-core/ItemSelection")
local inventory = env.require("modelus-core/Inventory")
local transfers = env.require("modelus-core/InventoryTransfers")
observations = {}
local ordinaryProtected = inventory.isProtectedRoutingItem(player, food)
expect(observations[2] and observations[2].method == "getAttachedSlot" and observations[2].count == 0,
    "getAttachedSlot expected zero explicit arguments, got "
        .. tostring(observations[2] and observations[2].count))
local expectedMethods = {"isEquipped", "getAttachedSlot", "isFavorite", "isHumanCorpse", "getIsCraftingConsumed"}
expect(#observations == #expectedMethods and not ordinaryProtected, "ordinary item is unprotected after all reads")
for index, method in ipairs(expectedMethods) do
    local seen = observations[index]
    expect(seen.method == method and seen.count == (index == 1 and 1 or 0)
        and (index ~= 1 or seen.supplied == food), "exact native call " .. method)
end
observations = {}
expect(not pcall(function() food:getAttachedSlot(nil) end), "getter rejects explicit nil")
expect(not pcall(function() player:isEquipped() end), "isEquipped rejects missing item")
observations = {}
local protectedCases = {
    {name="container", value=item("Food", true)},
    {name="equipped", field="equipped", setting=true},
    {name="attached", field="slot", setting=0},
    {name="favorite", field="favorite", setting=true},
    {name="corpse", field="corpse", setting=true},
    {name="consumed", field="consumed", setting=true},
    {name="invalid slot", field="slot", setting=0/0},
    {name="non-boolean", field="favorite", setting="false"},
}
for _, case in ipairs(protectedCases) do
    local candidate = case.value or item("Food", false)
    if case.field then candidate[case.field] = case.setting end
    observations = {}
    expect(inventory.isProtectedRoutingItem(player, candidate), case.name .. " is protected")
    for _, seen in ipairs(observations) do
        expect(seen.count == (seen.method == "isEquipped" and 1 or 0), case.name .. " has valid arity")
    end
end
local throwing = item("Food", false)
throwing.isFavorite = function() error("unavailable") end
observations = {}
expect(inventory.isProtectedRoutingItem(player, throwing), "throwing native read is protected")
for _, seen in ipairs(observations) do
    expect(seen.count == (seen.method == "isEquipped" and 1 or 0), "throwing read has valid prior arities")
end
observations = {}
expect(env.next == nil, "routing fixture has no global next")
expect(routing.canInstall(), "routing prerequisites available")
expect(not routing.categorySelected(bag, "Food") and next(bag.data) == nil,
    "unconfigured bag reads without allocating a rule")
expect(inventory.equippedContainer(player, bag) == bag.inner, "exact direct equipped bag resolves")
bag.equipped = false
expect(not inventory.equippedContainer(player, bag), "merely carried bag is not a destination")
bag.equipped = true
expect(selection.getSingleContextItem({bag}) == bag and not selection.getSingleContextItem({bag, food}),
    "single reference accepted and multiple references rejected")
local actualItems = env.ISInventoryPane.getActualItems
env.ISInventoryPane.getActualItems = function() error("unavailable") end
expect(not selection.getSingleContextItem({bag}), "throwing native selection fails closed")
env.ISInventoryPane.getActualItems = actualItems
expect(routing.toggleCategory(player, bag, "Food"), "equipped bag rule can be selected")
expect(routing.categorySelected(bag, "Food"), "per-instance rule stored")
local another = item("Container", true)
another.equipped, another.inner = true, container()
function another.inner:getContainingItem() return another end
root.items[#root.items + 1] = another
expect(not routing.categorySelected(another, "Food"), "same category bags keep independent item data")
expect(routing.toggleCategory(player, another, "Food") and routing.categorySelected(another, "Food"),
    "a second equipped instance can be configured independently")
expect(routing.toggleCategory(player, another, "Food") and not routing.categorySelected(another, "Food")
    and another.data.modelusAutoTidyCategories == nil, "last toggle removes only the rules field")
another.data.unrelated = "keep"
expect(routing.toggleCategory(player, another, "Food") and routing.toggleCategory(player, another, "Food")
    and another.data.unrelated == "keep", "toggling preserves unrelated item data")
table.remove(root.items)
bag.data.modelusAutoTidyCategories.SavedOnly = true
local context = {}
function context:addOption(label) return {label=label} end
function context:addSubMenu(_, submenu) self.submenu = submenu end
expect(routing.addContextMenu(player, context, {bag}), "single equipped bag opens menu")
expect(#context.submenu.options == 85, "All plus all script keys, live key and saved key appear")
expect(context.submenu.options[85] ~= nil, "last category reaches the native submenu")
expect(context.submenu.options[1].label == "ContextMenu_ModelusAutoTidyCategoriesAll",
    "All is the first and translated category row")
context.submenu.options[1].callback()
expect(bag.data.modelusAutoTidyAllCategories == true, "All uses a separate bag-only modData field")
expect(routing.categorySelected(bag, "FutureCategory"), "All matches categories not present when enabled")
local allContext = {}
function allContext:addOption(label) return {label=label} end
function allContext:addSubMenu(_, submenu) self.submenu = submenu end
expect(routing.addContextMenu(player, allContext, {bag}), "All bag reopens its category menu")
expect(allContext.submenu.options[1].checked, "All remains checked across reopening")
for index = 2, #allContext.submenu.options do
    expect(allContext.submenu.options[index].checked and allContext.submenu.options[index].isDisabled,
        "All mode checks and disables individual categories")
end
expect(routing.toggleAll(player, bag), "All can be disabled through its bag rule")
expect(bag.data.modelusAutoTidyAllCategories == nil, "turning All off removes only the All field")
expect(routing.categorySelected(bag, "FutureCategory") == false,
    "turning All off restores the preserved manual selection")
local saved, selected = false, false
for _, option in ipairs(context.submenu.options) do
    if option.label == "IGUI_ItemCat_SavedOnly" then saved = true; selected = option.checked end
end
expect(saved and selected, "saved key absent from scripts remains checked and removable")
expect(not routing.addContextMenu(player, context, {bag, food}), "ambiguous context has no category menu")
expect(not routing.addContextMenu(player, context, {food}), "ordinary item has no category menu")
expect(categories.key({getDisplayCategory=function() return nil end,
    getCategory=function() return "Teddy Bear" end}) == "Teddy Bear", "native category fallback retains spaces")
expect(not categories.key({getDisplayCategory=function() error("broken") end,
    getCategory=function() return "Fallback" end}), "throwing display-category read does not imply fallback")
local originalManager = env.getScriptManager
env.getScriptManager = function() error("read after cache") end
expect(#categories.list(root, bag.data.modelusAutoTidyCategories) == 84, "successful script catalogue cached")
categories.clearCache()
expect(#categories.list(root, {}) == 0, "cache reset requires a fresh successful catalogue")
env.getScriptManager = originalManager
local enabled = function() return true end
local clear = function() return true end
for _ = 1, 29 do routing.update(player, enabled, clear) end
expect(queueApi.calls == 0, "no action after 29 idle callbacks")
queue.queue = {{ sentinel=true }}
routing.update(player, enabled, clear)
queue.queue = {}
for _ = 1, 29 do routing.update(player, enabled, clear) end
expect(queueApi.calls == 0, "busy callback resets accumulated cadence")
routing.update(player, enabled, clear)
expect(queueApi.calls == 1, "30th idle callback submits one action")
local pending = queue.queue[1]
expect(pending.item == food and pending.destContainer == bag.inner, "route targets exact item and bag")
food.favorite = true
observations = {}
local mutations, transferItem = 0, native.transferItem
native.transferItem = function() mutations = mutations + 1 end
pending:perform()
expect(not transfers.batchAttempted(pending, food) and mutations == 0,
    "new favorite is skipped before native transfer")
local favoriteRead
for _, seen in ipairs(observations) do
    expect(seen.count == ((seen.method == "isEquipped" or seen.method == "isUnwanted") and 1 or 0), "guard uses valid native arity")
    if seen.method == "isFavorite" then favoriteRead = seen end
end
expect(favoriteRead and favoriteRead.count == 0, "guard checks favorite with zero arguments")
native.transferItem, food.favorite = transferItem, nil
queue.queue, queue.current = {}, nil
routing.reset(player)
for _ = 1, 30 do routing.update(player, enabled, clear) end
expect(queueApi.calls == 2, "fresh action queued after favorite guard")
for _ = 1, 60 do routing.update(player, enabled, clear) end
expect(queueApi.calls == 2, "pending action prevents additional submissions")
expect(queue.queue[1]:isValid(), "queued route has non-destructive validator")
bag.equipped = false
queue.queue[1]:perform()
expect(not transfers.batchAttempted(queue.queue[1], food),
    "unequipped destination invalidates only the route")
expect(not routing.toggleCategory(player, bag, "Food"), "stale callback cannot edit bag")
queue.queue, queue.current = {}, nil
bag.equipped = true
routing.reset(player)
local other = { getPlayerNum=function() return 1 end }
local count = queueApi.calls
for _ = 1, 30 do routing.update(other, enabled, clear) end
for _ = 1, 29 do routing.update(player, enabled, clear) end
expect(queueApi.calls == count, "nonlocal callbacks did not trigger work")
local engineSentinel = { getTable=function() return {} end }
engine[1] = engineSentinel
routing.update(player, enabled, clear)
engine[1] = nil
for _ = 1, 29 do routing.update(player, enabled, clear) end
expect(queueApi.calls == count, "engine-only busy callback resets 29 idle callbacks")
routing.update(player, enabled, clear)
expect(queueApi.calls == count + 1, "engine idle restarts full cadence")
local held = queue.queue[1]
held.action = {}
engine[1] = { getTable=function() return held end }
queue.queue, queue.current = {}, nil
for _ = 1, 60 do routing.update(player, enabled, clear) end
expect(queueApi.calls == count + 1, "engine-only pending action prevents new work")
engine[1] = nil
food.noMove = true
held:perform()
food.noMove = nil
for _ = 1, 30 do routing.update(player, enabled, clear) end
expect(queueApi.calls == count + 1, "unchanged unsuccessful action is suppressed")
food.unequipped = 2
for _ = 1, 30 do routing.update(player, enabled, clear) end
expect(queueApi.calls == count + 2, "changed unequipped weight retries unsuccessful action")
queue.queue, queue.current = {}, nil
routing.reset(player)
local calls = 0
local function lateGate()
    calls = calls + 1
    return calls < 3
end
local before = queueApi.calls
for _ = 1, 30 do routing.update(player, enabled, lateGate) end
expect(queueApi.calls == before, "late context gate blocks submission")
for _ = 1, 30 do routing.update(player, enabled, clear) end
expect(queueApi.calls == before + 1, "blocked submission creates no failure fingerprint")
queue.queue, queue.current = {}, nil
routing.reset(player)
local valid = true
local guarded = transfers.newGuardedSingle(player, food, root, bag.inner, function() return valid end)
expect(guarded and guarded:canMergeAction({}) == false, "guarded action uses nonmergeable derived class")
local zeroes = 0
guarded.action = { setTime=function(_, value) if value == 0 then zeroes = zeroes + 1 end end }
valid = false
expect(guarded:isValid() and #guarded.queueList == 0 and zeroes == 1,
    "stale action stays publicly valid, clears only its list and sets zero time")
valid = true
guarded:start()
guarded:update()
expect(guarded.modelusSkipped and #guarded.queueList == 0 and zeroes >= 3,
    "skip is sticky even if the original eligibility returns")
local beforeAdd = queueApi.calls
local attempted = transfers.enqueue(guarded, function() error("gate failure") end)
expect(not attempted and queueApi.calls == beforeAdd, "throwing submission gate does not touch queue")
expect(not transfers.newGuardedSingle(player, food, root, bag.inner, function() return false end),
    "failed preflight does not construct a submittable action")
expect(transfers.room(player, root, bag.inner, food) == 20, "native room permission returns live free capacity")
local permission = bag.inner.hasRoomFor
bag.inner.hasRoomFor = function() return false end
expect(transfers.room(player, root, bag.inner, food) == nil, "native item capacity veto is authoritative")
bag.inner.hasRoomFor = permission
local favorite = item("Food", false)
favorite.favorite = true
local equippedFood = item("Food", false)
equippedFood.equipped = true
local protectedBag = item("Food", true)
root.items = {favorite, equippedFood, protectedBag, bag, another, food}
another.data.modelusAutoTidyCategories = {Food=true}
bag.id, another.id = 10, 5
local function choose()
    queue.queue, queue.current = {}, nil
    routing.reset(player)
    for _ = 1, 30 do routing.update(player, enabled, clear) end
    return queue.queue[1]
end
local ring = item("Container", true)
ring.ring, ring.inner, ring.id = true, container(), 42
function ring.inner:getContainingItem() return ring end
ring.inner.free = 100
local key = item("Security", false)
key.key = true
function key:getCategory() return "Key" end
root.items = {ring, key}
expect(inventory.isKeyRing(ring) and inventory.routingContainer(player, ring) == ring.inner,
    "unequipped direct native ring is a destination")
for _, name in ipairs({"house", "vehicle", "padlock-key", "blank"}) do
    local specimen = item("Security", false)
    specimen.key = true
    function specimen:getCategory() return "Key" end
    expect(inventory.isLooseKey(specimen), name .. " key qualifies")
end
expect(#inventory.routingContainers(player) == 1 and not inventory.equippedContainer(player, ring),
    "ring appears once without changing equipped helper")
expect(routing.categorySelected(ring, "Security") and next(ring.data) == nil, "default is read without write")
local ringContext = {}
function ringContext:addOption(label) return {label=label} end
function ringContext:addSubMenu(_, submenu) self.submenu = submenu end
expect(routing.addContextMenu(player, ringContext, {ring}), "unequipped ring gets categories")
local security
for _, option in ipairs(ringContext.submenu.options) do
    if option.label == "IGUI_ItemCat_Security" then security = option end
end
expect(security and security.checked, "default Security is checked")
security.callback()
expect(ring.data.modelusAutoTidyCategories.Security == false and not routing.categorySelected(ring, "Security"),
    "unchecked persists explicit false")
expect(routing.toggleCategory(player, ring, "Food") and ring.data.modelusAutoTidyCategories.Security == false,
    "unrelated toggle preserves opt-out")
routing.reset(player)
expect(not routing.categorySelected(ring, "Security"), "opt-out survives reset")
expect(routing.toggleCategory(player, ring, "Security") and ring.data.modelusAutoTidyCategories.Security == true,
    "recheck persists explicit true")
ring.data.modelusAutoTidyCategories = nil
expect(choose().item == key, "loose key routes to default ring")
key.owner = ring.inner
expect(not choose(), "nested source is not routed")
key.owner = root
ring.favorite = true
expect(choose().destContainer == ring.inner, "favorite ring remains a destination")
ring.favorite = nil
ring.equipped = true
expect(inventory.routingContainer(player, ring) == ring.inner and #inventory.routingContainers(player) == 1,
    "equipped ring has no duplicate destination")
ring.equipped = nil
local secondRing = item("Container", true)
secondRing.ring, secondRing.inner, secondRing.id = true, container(), 2
secondRing.inner.free = 100
function secondRing.inner:getContainingItem() return secondRing end
root.items = {ring, secondRing, key}
expect(choose().destContainer == secondRing.inner, "equal default capacities use item ID")
root.items = {ring, key}
ring.inner.getContainingItem = function() return secondRing end
expect(not inventory.routingContainer(player, ring), "incorrect backlink rejects ring")
ring.inner.getContainingItem = function() return ring end
ring.owner = secondRing.inner
expect(not inventory.routingContainer(player, ring), "nested ring rejected")
ring.owner = nil
expect(not inventory.routingContainer(player, ring), "dropped ring rejected")
ring.owner = root
ring.inner.hasRoomFor = function() return false end
expect(not choose(), "native capacity veto rejects ring")
ring.inner.hasRoomFor = function() return true end
root.isRemoveItemAllowed = function() return false end
expect(not choose(), "native removal veto rejects key")
root.isRemoveItemAllowed = function() return true end
key.favorite = true
expect(not choose(), "favorite key does not route")
key.favorite = nil
key.slot = 0
expect(not choose(), "attached key does not route")
key.slot = nil
key.equipped = true
expect(not choose(), "equipped key does not route")
key.equipped = nil
key.lock = true
expect(not choose(), "lock tag is rejected")
key.lock = nil
key.key = false
expect(not choose(), "tag-only non-key is rejected")
key.key = true
bag.data.modelusAutoTidyCategories = {Security=true}
bag.inner.free = 1
root.items = {ring, bag, key}
expect(choose().destContainer == bag.inner, "explicit bag outranks larger implicit ring")
bag.inner.isItemAllowed = function() return false end
expect(choose().destContainer == ring.inner, "native rejection falls back to ring")
bag.inner.isItemAllowed = function() return true end
root.items = {ring, key}
local stale = choose()
ring.data.modelusAutoTidyCategories = {Security=true}
stale:perform()
expect(not transfers.batchAttempted(stale, key), "changed implicit tier vetoes pending action")
ring.data.modelusAutoTidyCategories = nil
stale = choose()
ring.data.modelusAutoTidyCategories = {Security=false}
stale:perform()
expect(not transfers.batchAttempted(stale, key), "preference change vetoes pending action")
ring.data.modelusAutoTidyCategories = nil
stale = choose()
ring.owner = nil
stale:perform()
expect(not transfers.batchAttempted(stale, key), "moving ring vetoes pending action")
ring.owner = root
stale = choose()
key.favorite = true
stale:perform()
expect(not transfers.batchAttempted(stale, key), "newly protected key vetoes pending action")
key.favorite = nil
ring.data.modelusAutoTidyCategories = "invalid"
expect(not routing.categorySelected(ring, "Security") and not routing.toggleCategory(player, ring, "Security")
    and ring.data.modelusAutoTidyCategories == "invalid", "malformed rules fail closed without overwrite")
ring.data.modelusAutoTidyCategories = nil
ring.hasModData = function() return nil end
expect(not routing.categorySelected(ring, "Security") and not choose(), "unreadable rules fail closed")
ring.hasModData = function(self) return next(self.data) ~= nil end
root.items = {favorite, equippedFood, protectedBag, bag, another, food}
bag.data.modelusAutoTidyCategories = {Food=true}
bag.inner.free, another.inner.free = 40, 20
local selectedAction = choose()
expect(selectedAction and selectedAction.item == food and selectedAction.destContainer == bag.inner,
    "first eligible exact food goes to greatest free capacity; protected items remain")
expect(favorite.owner == root and equippedFood.owner == root and protectedBag.owner == root
    and root.items[1] == favorite and root.items[2] == equippedFood and root.items[3] == protectedBag,
    "favorite, equipped item and container remain direct and untouched")
bag.inner.free, another.inner.free = 10, 30
selectedAction = choose()
expect(selectedAction and selectedAction.destContainer == another.inner, "changed free capacity changes winner")
bag.inner.free, another.inner.free = 30, 30
selectedAction = choose()
expect(selectedAction and selectedAction.destContainer == another.inner, "equal capacity chooses lower numeric ID")
bag.id, another.id = 5, 5
selectedAction = choose()
expect(selectedAction and selectedAction.destContainer == bag.inner, "equal capacity and ID choose root order")
bag.inner.isItemAllowed = function() return false end
selectedAction = choose()
expect(selectedAction and selectedAction.destContainer == another.inner, "native-restricted bag excluded")
bag.inner.isItemAllowed = function() return true end
bag.inner.free = 50
local originalValid = native.isValid
native.isValid = function(self) return self.destContainer ~= bag.inner end
selectedAction = choose()
expect(selectedAction and selectedAction.destContainer == another.inner,
    "failed native preflight for best candidate tries next admissible bag")
native.isValid = originalValid
root.items = {bag, food}
bag.id, bag.inner.free = 1, nil
queue.queue, queue.current = {}, nil
routing.reset(player)
local callbacks = {}
env.Events = {}
for _, name in ipairs({"OnPlayerUpdate", "OnGameStart", "OnPlayerDeath", "OnFillInventoryObjectContextMenu"}) do
    env.Events[name] = { Add=function(callback) callbacks[name] = callback end }
end
local runtime = { transactions={}, update=function() end, abort=function() end, install=function() return true end }
local adapters = { canInstall=function() return true end, install=function() return true end }
local loadedRequire = env.require
env.require = function(name)
    if name == "auto-tidy/AutoTidyRuntime" then return runtime end
    if name == "auto-tidy/AutoTidyAdapters" then return adapters end
    if name == "auto-tidy/AutoTidyCategoryRouting" then return routing end
    if name == "ISUI/ISInventoryPaneContextMenu" then return true end
    if name == "auto-tidy/AutoTidyDiagnostics" then return trace end
    return loadedRequire(name)
end
env.ISInventoryPaneContextMenu = {}
local autoChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidy.lua"))
setfenv(autoChunk, env)
local auto = autoChunk()
expect(callbacks.OnPlayerUpdate and callbacks.OnFillInventoryObjectContextMenu
    and callbacks.OnGameStart and callbacks.OnPlayerDeath, "real Auto Tidy registers lifecycle callbacks")
before = queueApi.calls
runtime.transactions[player] = { state="ready" }
for _ = 1, 30 do callbacks.OnPlayerUpdate(player) end
expect(queueApi.calls == before, "registered updates respect live transaction")
runtime.transactions[player] = nil
runtime.context = {}
for _ = 1, 30 do callbacks.OnPlayerUpdate(player) end
expect(queueApi.calls == before, "registered updates respect context without transaction")
runtime.context = nil
for _ = 1, 30 do callbacks.OnPlayerUpdate(player) end
expect(queueApi.calls == before + 1, "registered updates route after gates clear")
expect(auto.setEnabled(player, false), "real global toggle disables routing")
queue.queue[1]:perform()
expect(not transfers.batchAttempted(queue.queue[1], food),
    "disable invalidates already queued route without invalidating queue")
callbacks.OnGameStart()
expect(auto.setEnabled(player, true), "routing re-enabled for lifecycle checks")
for _, eventName in ipairs({"OnPlayerDeath", "OnGameStart"}) do
    queue.queue, queue.current = {}, nil
    routing.reset(player)
    for _ = 1, 30 do callbacks.OnPlayerUpdate(player) end
    local pending = queue.queue[1]
    expect(pending ~= nil and routing.categorySelected(bag, "Food"), eventName .. " has pending route and saved rule")
    local mutations = 0
    local transferItem = native.transferItem
    native.transferItem = function() mutations = mutations + 1 end
    if eventName == "OnPlayerDeath" then callbacks[eventName](player) else callbacks[eventName]() end
    pending:perform()
    expect(not transfers.batchAttempted(pending, food) and routing.categorySelected(bag, "Food"),
        eventName .. " invalidates pending action without deleting rule")
    pending:transferItem(food)
    expect(mutations == 0 and food.owner == root, eventName .. " prevents stale transfer")
    native.transferItem = transferItem
end

for _, unavailable in ipairs({"require-error", "canInstall-false"}) do
    local seen, diagnostics = {}, 0
    local localEvents = {}
    for _, name in ipairs({"OnPlayerUpdate", "OnGameStart", "OnPlayerDeath", "OnFillInventoryObjectContextMenu"}) do
        localEvents[name] = { Add=function(callback) seen[name] = callback end }
    end
    local isolated = setmetatable({ ModelusAutoTidy={}, Events=localEvents }, {__index=env})
    isolated.require = function(name)
        if name == "modelus-core/Diagnostics" then
            return {writeLine=function() diagnostics = diagnostics + 1 end}
        end
        if name == "auto-tidy/AutoTidyCategoryRouting" then
            if unavailable == "require-error" then error("missing routing") end
            return {canInstall=function() return false end}
        end
        return env.require(name)
    end
    local fresh = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidy.lua"))
    setfenv(fresh, isolated)
    local diagnostic = isolated.require("modelus-core/Diagnostics")
    local originalWrite = diagnostic.writeLine
    diagnostic.writeLine = function() diagnostics = diagnostics + 1 end
    local legacy = fresh()
    local menuContext = { options={} }
    function menuContext:addOption(label, _, callback)
        local option = {label=label, callback=callback}
        self.options[#self.options + 1] = option
        return option
    end
    function menuContext:setOptionChecked(option, checked) option.checked = checked end
    seen.OnFillInventoryObjectContextMenu(0, menuContext, {bag})
    expect(legacy.installed and #menuContext.options == 1 and menuContext.options[1].checked,
        unavailable .. " preserves installed legacy checked toggle")
    menuContext.options[1].callback()
    expect(not legacy.isEnabled(player), unavailable .. " legacy toggle remains functional")
    legacy.setEnabled(player, true)
    legacy.install()
    expect(diagnostics == 1, unavailable .. " produces at most one install diagnostic")
    diagnostic.writeLine = originalWrite
end
queue.queue, queue.current, engine = {}, nil, {}
routing.reset(player)
bag.owner, bag.equipped = root, true
bag.data.modelusAutoTidyCategories = {Food=true}
bag.inner.items, bag.inner.free = {}, 20
root.items = {bag}
local mass = {}
for i = 1, 100 do
    mass[i] = item("Food", false)
    root.items[#root.items + 1] = mass[i]
end
local massStart = queueApi.calls
for _ = 1, 30 do routing.update(player, enabled, function() return false end) end
expect(queueApi.calls == massStart, "occupied context blocks mass group")
for _ = 1, 29 do routing.update(player, enabled, clear) end
expect(queueApi.calls == massStart, "mass routing waits 30 ticks")
for group = 1, 5 do
    routing.update(player, enabled, clear)
    local action = queue.queue[1]
    expect(queueApi.calls == massStart + group and #transfers.batchItems(action) == 20, "mass group has 20 originals")
    for _ = 1, 40 do routing.update(player, enabled, clear) end
    expect(queueApi.calls == massStart + group, "multi-object pending blocks another group")
    if group == 1 then
        queue.queue, queue.current = {}, nil
        local getActions = player.getCharacterActions
        player.getCharacterActions = function() error("engine membership unavailable") end
        for _ = 1, 30 do routing.update(player, enabled, clear) end
        expect(queueApi.calls == massStart + group, "unknown membership blocks a second group")
        player.getCharacterActions = getActions
    end
    action:perform()
    queue.queue, queue.current = {}, nil
    if group < 5 then for _ = 1, 29 do routing.update(player, enabled, clear) end end
end
for _, value in ipairs(mass) do
    expect(inventory.containsDirect(bag.inner, value) and not inventory.containsDirect(root, value),
        "mass original reached bag directly")
end
queue.queue, queue.current = {}, nil
routing.reset(player)
bag.inner.items = {}
local a, b, c = item("Food", false), item("Food", false), item("Food", false)
root.items = {bag, a, b, c}
for _ = 1, 30 do routing.update(player, enabled, clear) end
local partial = queue.queue[1]
expect(#transfers.batchItems(partial) == 3, "partial group captures three originals")
b.noMove = true
local originalRoom = bag.inner.hasRoomFor
bag.inner.hasRoomFor = function(_, _, value) return value ~= c end
partial:perform()
expect(transfers.batchMoved(partial, a) and transfers.batchAttempted(partial, b)
    and not transfers.batchAttempted(partial, c), "partial outcomes are per original")
bag.inner.hasRoomFor = originalRoom
queue.queue, queue.current = {}, nil
for _ = 1, 30 do routing.update(player, enabled, clear) end
local retry = queue.queue[1]
expect(retry and retry.item == c and #transfers.batchItems(retry) == 1, "unattempted C retries; failed B and moved A do not")
retry:perform()
queue.queue, queue.current = {}, nil
b.noMove = nil
b.unequipped = 2
for _ = 1, 30 do routing.update(player, enabled, clear) end
expect(queue.queue[1] and queue.queue[1].item == b, "changed B fingerprint permits retry")
queue.queue, queue.current = {}, nil
routing.reset(player)
bag.inner.items, another.inner.items = {}, {}
another.owner, another.equipped = root, true
another.data.modelusAutoTidyCategories = {Tools=true}
bag.data.modelusAutoTidyCategories = {Food=true}
bag.inner.free, another.inner.free = 40, 20
local anchor, follower = item("Food", false), item("Tools", false)
function follower:getFullType() return "Base.Food" end
root.items = {bag, another, anchor, follower}
expect(bag.inner:isItemAllowed(follower), "anchor bag physically accepts the differently routed follower")
for _ = 1, 30 do routing.update(player, enabled, clear) end
local preferred = queue.queue[1]
expect(preferred and preferred.destContainer == bag.inner and #transfers.batchItems(preferred) == 1
    and transfers.batchItems(preferred)[1] == anchor, "follower preferring another bag is not coerced")
preferred:perform()
queue.queue, queue.current = {}, nil
for _ = 1, 30 do routing.update(player, enabled, clear) end
expect(queue.queue[1] and queue.queue[1].item == follower
    and queue.queue[1].destContainer == another.inner, "follower routes to its own bag in the next cycle")
queue.queue, queue.current = {}, nil
routing.reset(player)

do
    local function setupTraceCase()
        trace.emit("tailoring.poll", {resetStandalone=true})
        traceLines = {}
        queue.queue, queue.current, engine = {}, nil, {}
        routing.reset(player)
        bag.inner.items = {}
        bag.data.modelusAutoTidyCategories = {Food=true}
        local first, second = item("Food", false), item("Food", false)
        root.items = {bag, first, second}
        return first, second
    end
    local function batches()
        local lines = {}
        for _, line in ipairs(traceLines) do
            if line:find("event=routing.batch", 1, true) then lines[#lines + 1] = line end
        end
        return lines
    end
    local function checkFields(line, fields)
        expect(line ~= nil, "routing settlement emits batch line")
        for key, value in pairs(fields) do
            expect(line:match(key .. "=([^%s]+)") == tostring(value), "routing settlement field " .. key)
        end
    end
    setupTraceCase()
    for _ = 1, 30 do routing.update(player, enabled, clear) end
    local action = queue.queue[1]
    expect(action and #transfers.batchItems(action) == 2, "trace case enqueues two originals")
    action:perform()
    queue.queue, queue.current = {}, nil
    routing.update(player, enabled, clear)
    expect(#batches() == 1, "accepted batch emits one terminal line")
    checkFields(batches()[1], {actions=1, itemType="Base.Food", objects=2,
        attempted=2, moved=2, units=2, movedUnits=2})

    setupTraceCase()
    local originalAdd = queueApi.add
    queueApi.add = function() queueApi.calls = queueApi.calls + 1; return nil end
    for _ = 1, 30 do routing.update(player, enabled, clear) end
    queueApi.add = originalAdd
    expect(#batches() == 1, "definitively rejected add emits one terminal line")
    checkFields(batches()[1], {actions=0, itemType="Base.Food", objects=2,
        attempted=0, moved=0, units=2, movedUnits=0})

    setupTraceCase()
    local gateCalls = 0
    local function rejectLate() gateCalls = gateCalls + 1; return gateCalls < 3 end
    local beforeCalls = queueApi.calls
    for _ = 1, 30 do routing.update(player, enabled, rejectLate) end
    expect(queueApi.calls == beforeCalls and #batches() == 0, "submission predicate emits no batch line")

    for _, mode in ipairs({"disabled", "budget"}) do
        setupTraceCase()
        if mode == "disabled" then trace.enabled = false
        else
            for _ = 1, 511 do trace.emit("detail", {}) end
        end
        for _ = 1, 30 do routing.update(player, enabled, clear) end
        action = queue.queue[1]
        expect(action ~= nil, mode .. " trace does not prevent enqueue")
        action:perform()
        queue.queue, queue.current = {}, nil
        routing.update(player, enabled, clear)
        expect(#batches() == 0, mode .. " suppresses the actual routing batch call")
        trace.enabled = true
    end
end
categories.clearCache()

local function clearAllCase()
    queue.queue, queue.current, engine = {}, nil, {}
    player.isPlayerMoving = function() return false end
    player.isAsleep = function() return false end
    player.isSittingOnFurniture = function() return true end
    player.getCurrentActionContextStateName = function() return "sitonfurniture" end
    routing.reset(player)
    root.items = {}
end
local function makeAllBag(id, rules)
    local value = item("Container", true)
    value.equipped, value.id, value.inner = true, id, container()
    value.data.modelusAutoTidyCategories = rules
    function value.inner:getContainingItem() return value end
    root.items[#root.items + 1] = value
    return value
end
local function makeAllMenu(value, selection)
    local result = {}
    function result:addOption(label) return {label=label} end
    function result:addSubMenu(_, submenu) self.submenu = submenu end
    expect(routing.addContextMenu(player, result, selection or {value}), "eligible bag menu builds")
    return result
end
local function runAllTicks(enabledCheck, contextCheck, ticks)
    for _ = 1, ticks or 30 do routing.update(player, enabledCheck or enabled, contextCheck or clear) end
end

do
    clearAllCase()
    local allBag = makeAllBag(1, {Food=true})
    allBag.data.unrelated = "preserve"
    local realAllCategory = item("All", false)
    root.items[#root.items + 1] = realAllCategory
    local secondBag = makeAllBag(2, {Tools=true})
    local menu = makeAllMenu(allBag)
    local allRow, collisionRow
    for _, option in ipairs(menu.submenu.options) do
        if option.label == "ContextMenu_ModelusAutoTidyCategoriesAll" then allRow = option end
        if option.label == "IGUI_ItemCat_All" then collisionRow = option end
    end
    expect(menu.submenu.options[1] == allRow and collisionRow and collisionRow ~= allRow,
        "special All token cannot collide with a real All category row")
    allRow.callback()
    expect(allBag.data.modelusAutoTidyAllCategories == true
        and allBag.data.modelusAutoTidyCategories.Food == true
        and allBag.data.unrelated == "preserve"
        and secondBag.data.modelusAutoTidyAllCategories == nil
        and routing.categorySelected(secondBag, "Tools"),
        "All is per bag and preserves manual and unrelated item data")
    expect(not routing.toggleCategory(player, allBag, "All")
        and not routing.toggleCategory(player, allBag, "Food"),
        "stale individual category callbacks cannot mutate rules while All is active")
    local activeMenu = makeAllMenu(allBag)
    for _, option in ipairs(activeMenu.submenu.options) do
        if option ~= activeMenu.submenu.options[1] then
            expect(option.checked and option.isDisabled, "all visible categories are checked and disabled")
        end
    end
    expect(routing.toggleAll(player, allBag), "All off toggle accepted")
    expect(allBag.data.modelusAutoTidyAllCategories == nil
        and allBag.data.modelusAutoTidyCategories.Food == true
        and not routing.categorySelected(allBag, "Tools"),
        "turning All off restores only the explicit manual map")
    expect(routing.toggleAll(player, allBag) and routing.categorySelected(allBag, "NewCategory"),
        "All can be enabled again for future categories")
    local rehydrated = makeAllBag(3, {Food=true})
    rehydrated.data.modelusAutoTidyAllCategories = true
    routing.reset(player)
    expect(routing.categorySelected(rehydrated, "RehydratedFuture"),
        "rehydrated item modData survives runtime reset")
    local reopened = makeAllMenu(rehydrated)
    expect(reopened.submenu.options[1].checked, "All remains checked after rehydration and menu reopen")
    reopened.submenu.options[1].callback()
    expect(rehydrated.data.modelusAutoTidyAllCategories == nil
        and rehydrated.data.modelusAutoTidyCategories.Food == true,
        "rehydrated All can be disabled without losing old selections")

    local ring = item("Container", true)
    ring.ring, ring.inner, ring.owner = true, container(), root
    function ring.inner:getContainingItem() return ring end
    root.items[#root.items + 1] = ring
    local ringMenu = {}
    function ringMenu:addOption(label) return {label=label} end
    function ringMenu:addSubMenu(_, submenu) self.submenu = submenu end
    expect(routing.addContextMenu(player, ringMenu, {ring})
        and ringMenu.submenu.options[1].label ~= "ContextMenu_ModelusAutoTidyCategoriesAll"
        and not routing.toggleAll(player, ring),
        "key ring keeps Security policy and rejects All")
    local plain = item("Food", false)
    expect(not routing.addContextMenu(player, {}, {plain}) and not routing.toggleAll(player, plain),
        "plain inventory item cannot expose or enable All")
    local unequipped = makeAllBag(4, nil)
    unequipped.equipped = false
    expect(not routing.addContextMenu(player, {}, {unequipped})
        and not routing.toggleAll(player, unequipped),
        "unequipped bag cannot expose or enable All")
    expect(not routing.addContextMenu(player, {}, {allBag, realAllCategory}),
        "multi-selection cannot expose the All submenu")
    allBag.equipped = false
    expect(not routing.toggleAll(player, allBag), "stale All callback rejects a bag no longer equipped")
end

do
    clearAllCase()
    local allBag = makeAllBag(1, {})
    expect(routing.toggleAll(player, allBag), "All-only bag enables without a category map")
    local first = item("Tools", false)
    root.items[#root.items + 1] = first
    local later = item("FirstSeenLater", false)
    root.items[#root.items + 1] = later
    runAllTicks()
    local action = queue.queue[1]
    expect(action and transfers.batchItems(action)[1] == first,
        "All-only routing admits the first distinct root category")
    action:perform()
    queue.queue, queue.current = {}, nil
    routing.reset(player)
    runAllTicks()
    action = queue.queue[1]
    expect(action and action.item == later,
        "All-only routing admits a second type whose category first appeared after opt-in")
    action:perform()
    expect(first.owner == allBag.inner and later.owner == allBag.inner,
        "All-only routing transfers both valid categories")

    local function staysRoot(specimen, label, rejectDestination)
        clearAllCase()
        local destinationBag = makeAllBag(1, {})
        routing.toggleAll(player, destinationBag)
        specimen.owner = root
        root.items[#root.items + 1] = specimen
        if rejectDestination == "veto" then destinationBag.inner.isItemAllowed = function() return false end end
        if rejectDestination == "full" then destinationBag.inner.hasRoomFor = function() return false end end
        runAllTicks()
        local pending = queue.queue[1]
        if pending then pending:perform() end
        expect(specimen.owner == root, label .. " remains untouched by All routing")
    end
    local unreadable = item("Unreadable", false)
    unreadable.getDisplayCategory = function() error("unreadable category") end
    unreadable.getCategory = function() error("unreadable category") end
    staysRoot(unreadable, "unreadable category")
    local missingCategory = item(nil, false)
    missingCategory.getDisplayCategory = function() return nil end
    missingCategory.getCategory = function() return nil end
    staysRoot(missingCategory, "missing category")
    local favoriteItem = item("Favorite", false); favoriteItem.favorite = true
    staysRoot(favoriteItem, "favorite item")
    local attached = item("Attached", false); attached.slot = 0
    staysRoot(attached, "attached protected item")
    clearAllCase()
    local nestedDestination = makeAllBag(1, {})
    routing.toggleAll(player, nestedDestination)
    local nestedBag = item("Container", true)
    nestedBag.owner, nestedBag.inner = root, container()
    function nestedBag.inner:getContainingItem() return nestedBag end
    local nestedItem = item("Nested", false)
    nestedItem.owner, nestedBag.inner.items = nestedBag.inner, {nestedItem}
    root.items[#root.items + 1] = nestedBag
    runAllTicks()
    expect(nestedItem.owner == nestedBag.inner, "nested-source item remains untouched by All routing")
    local capacityItem = item("NoRoom", false)
    staysRoot(capacityItem, "native-rejected destination item", "veto")
    local fullItem = item("FullDestination", false)
    staysRoot(fullItem, "full destination item", "full")

    clearAllCase()
    local allChoice = makeAllBag(1, {})
    local explicitChoice = makeAllBag(2, {Priority=true})
    routing.toggleAll(player, allChoice)
    allChoice.inner.free, explicitChoice.inner.free = 20, 20
    local prioritized = item("Priority", false)
    root.items[#root.items + 1] = prioritized
    runAllTicks()
    expect(queue.queue[1] and queue.queue[1].destContainer == allChoice.inner
        and queue.queue[1].item == prioritized,
        "All candidate has tier 1 and follows existing deterministic tie-break")
end

do
    clearAllCase()
    local allBag = makeAllBag(1, {})
    routing.toggleAll(player, allBag)
    local candidate = item("PendingAll", false)
    root.items[#root.items + 1] = candidate
    runAllTicks()
    local pending = queue.queue[1]
    expect(pending ~= nil, "All transfer enters pending state")
    routing.toggleAll(player, allBag)
    pending:perform()
    expect(candidate.owner == root, "unchecking All invalidates an unconfigured pending item")

    clearAllCase()
    allBag = makeAllBag(1, {})
    routing.toggleAll(player, allBag)
    candidate = item("PendingStanding", false)
    root.items[#root.items + 1] = candidate
    runAllTicks()
    pending = queue.queue[1]
    player.isPlayerMoving = function() return true end
    pending:perform()
    player.isPlayerMoving = function() return false end
    expect(candidate.owner == root, "standing invalidates pending All transfer")

    local function gated(label, enabledCheck, contextCheck, playerSetup)
        clearAllCase()
        local destination = makeAllBag(1, {})
        routing.toggleAll(player, destination)
        root.items[#root.items + 1] = item("GateItem", false)
        if playerSetup then playerSetup() end
        local beforeCalls = queueApi.calls
        runAllTicks(enabledCheck, contextCheck)
        local blocked = queueApi.calls == beforeCalls
        player.isPlayerMoving = function() return false end
        player.isAsleep = function() return false end
        expect(blocked, label .. " blocks All admission")
    end
    gated("disabled feature", function() return false end, clear)
    gated("active context", enabled, function() return false end)
    gated("busy queue", enabled, clear, function() queue.queue = {{sentinel=true}} end)
    gated("standing player", enabled, clear, function() player.isPlayerMoving = function() return true end end)
    gated("non-idle sleeping player", enabled, clear, function() player.isAsleep = function() return true end end)
    gated("not seated per RestWork gate", enabled, clear, function()
        player.isSittingOnFurniture = function() return false end
        player.getCurrentActionContextStateName = function() return "standing" end
    end)
end

categories.clearCache()
return assertions
