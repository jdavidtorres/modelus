local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local env = setmetatable({}, { __index = _G })
env.require = function() return true end
local function list(values)
    local result = { values = values or {} }
    function result:size() return #self.values end
    function result:isEmpty() return #self.values == 0 end
    function result:get(index) return self.values[index + 1] end
    function result:add(value) self.values[#self.values + 1] = value end
    return result
end
env.ArrayList = { new = function() return list() end }
local square = {
    getX = function() return 0 end, getY = function() return 0 end,
    getZ = function() return 0 end, canReachTo = function() return true end,
}
local function container()
    local value = { items = list() }
    function value:getItems() return self.items end
    function value:isLockedToCharacter() return false end
    function value:getContainingItem() return nil end
    function value:getParent() return nil end
    function value:getOutermostContainer() return self end
    function value:getVehiclePart() return nil end
    function value:getSquare() return square end
    function value:getType() return "inventory" end
    return value
end
local root, fridge = container(), container()
local player = {}
function player:getInventory() return root end
function player:getPlayerNum() return 0 end
function player:getSquare() return square end
function player:isKnownPoison(item) return item.poison == true end
function player:isDead() return false end
function player:isAsleep() return false end
function player:isDraggingCorpse() return false end
function player:isPlayerMoving() return false end
function player:hasTrait() return false end
function player:getCharacterActions() return list() end
env.isClient = function() return false end
env.isServer = function() return false end
env.getSpecificPlayer = function() return player end
env.instanceof = function(item, kind)
    return kind == "InventoryItem" or item.food == true and kind == "Food"
end
env.getTextOrNull = function() return nil end
env.getText = function(_, name) return "Auto Cook: " .. name end
env.CharacterTrait = { DISORGANIZED = {} }
local function item(fullType, owner, food)
    local value = { fullType = fullType, owner = owner, food = food, extras = list(), spices = list() }
    function value:getContainer() return self.owner end
    function value:getWorldItem() return nil end
    function value:isNoRecipes() return false end
    function value:getFullType() return self.fullType end
    function value:getExtraItems() return self.extras end
    function value:getSpices() return self.spices end
    function value:isSpice() return self.spice == true end
    function value:isFrozen() return self.frozen == true end
    function value:isFavorite() return false end
    owner.items:add(value)
    return value
end
local base = item("Base.Burger", root, true)
base.extras:add("Base.Steak")
local steak = item("Base.Steak", root, true)
local bacon = item("Base.Bacon", root, true)
local recipe = {}
function recipe:getUntranslatedName() return "Burger2" end
function recipe:getName() return "Burger" end
function recipe:getItemsCanBeUse()
    if base.extras:size() >= 2 then return list() end
    return list({ steak, bacon })
end
function recipe:needToBeCooked(value) return value.allowed ~= false end
function recipe:isAllowFrozenItem() return false end
function recipe:isResultItem(value) return value == base end
env.RecipeManager = { getEvolvedRecipe = function() return list({ recipe }) end }
env.ISInventoryPaneContextMenu = { getContainers = function() return list({ root, fridge }) end }
env.ISInventoryPane = { getActualItems = function(items) return items end }
local queue = { queue = {} }
env.ISTimedActionQueue = { queues = { [player] = queue } }
env.ISTimedActionQueue.add = function(action)
    queue.queue[#queue.queue + 1] = action
    return queue
end
env.ISAddItemInRecipe = {}
local replacementNext = false
local completionMode
local consumeNext = false
local rejectNativeStart = false
function env.ISAddItemInRecipe:new(character, selected, dish, used)
    local action = { character = character, recipe = selected, baseItem = dish, usedItem = used, maxTime = 90 }
    function action:isValidStart() return not rejectNativeStart end
    function action:complete()
        if completionMode == "throw" then error("simulated native completion failure") end
        if completionMode == "noop" then return true end
        if replacementNext then
            replacementNext = false
            local old = self.baseItem
            local replacement = item("Base.PreparedBurger", root, true)
            for _, entry in ipairs(old.extras.values) do replacement.extras:add(entry) end
            for index, entry in ipairs(root.items.values) do
                if entry == old then table.remove(root.items.values, index); break end
            end
            old.owner = nil
            self.baseItem, base = replacement, replacement
        end
        local entries = self.usedItem:isSpice() and self.baseItem.spices or self.baseItem.extras
        entries:add(self.usedItem:getFullType())
        if self.usedItem.remaining then self.usedItem.remaining = self.usedItem.remaining - 1 end
        if consumeNext then
            consumeNext = false
            for index, entry in ipairs(root.items.values) do
                if entry == self.usedItem then table.remove(root.items.values, index); break end
            end
            self.usedItem.owner = nil
        end
        if completionMode == "invalid-owner" then
            for index, entry in ipairs(root.items.values) do
                if entry == self.baseItem then table.remove(root.items.values, index); break end
            end
            self.baseItem.owner = nil
        end
        return true
    end
    function action:perform() table.remove(queue.queue, 1) end
    return action
end
env.Events = {}
for _, name in ipairs({ "OnFillInventoryObjectContextMenu", "OnPlayerUpdate", "OnPlayerDeath", "OnGameStart" }) do
    local handlers = {}
    env.Events[name] = { handlers = handlers, Add = function(callback) handlers[#handlers + 1] = callback end }
end
local loader = assert(loadfile("tests/lua/support/modelus_core_loader.lua"))()
loader.install(env, env.require)
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-cook/AutoCook.lua"))
setfenv(chunk, env)
local feature = chunk()
expect(feature.install(), "reinstall succeeds")
expect(#env.Events.OnPlayerUpdate.handlers == 1, "install does not duplicate hooks")
local options = {}
local context = { addOption = function(_, text, _, callback)
    options[#options + 1] = { text = text, callback = callback }
end }
feature.onFillInventoryObjectContextMenu(0, context, { base })
expect(#options == 1 and options[1].text == "Auto Cook: Burger", "one menu option")
options[1].callback()
expect(#queue.queue == 1, "one native action queued")
expect(queue.queue[1].usedItem == bacon and queue.queue[1].maxTime == 90, "variety and native timing")
options[1].callback()
expect(#queue.queue == 1, "second click cannot reenter")
local action = queue.queue[1]
action:perform()
expect(action:complete(), "native completion observed")
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.extras:size() == 2, "native limit ends preparation")
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
expect(#options == 0, "empty recipe has no menu option")
base.extras.values = { "Base.Steak" }
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
expect(#options == 1, "option returns for eligible dish")
bacon.poison = true
steak.allowed = false
options[1].callback()
expect(#queue.queue == 0, "stale menu does not queue an ineligible ingredient")
bacon.poison = false
steak.allowed = true
options[1].callback()
expect(#queue.queue == 1, "fresh click starts after stale selection")
action = queue.queue[1]
bacon.allowed = false
expect(action:complete() == false, "completion rechecks native candidate gate")
expect(base.extras:size() == 1, "rejected completion does not mutate dish")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0, "rejected completion does not continue")
bacon.allowed = true
options[1].callback()
expect(#queue.queue == 1, "manual retry may start")
action = queue.queue[1]
env.Events.OnPlayerDeath.handlers[1](player)
expect(action:complete() == false, "canceled action cannot mutate")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.extras:size() == 1, "cancellation does not continue")
local function move(value, destination)
    local values = value.owner.items.values
    for index, entry in ipairs(values) do
        if entry == value then table.remove(values, index); break end
    end
    value.owner = destination
    destination.items:add(value)
end
function root:getType() return "inventory" end
function fridge:getType() return "fridge" end
function fridge:isInCharacterInventory() return false end
env.ISInventoryTransferAction = {}
function env.ISInventoryTransferAction:derive()
    local class = {}
    class.__index = class
    return setmetatable(class, { __index = self })
end
function env.ISInventoryTransferAction:new(character, value, source, destination)
    return setmetatable({ character = character, item = value, srcContainer = source,
        destContainer = destination, maxTime = 40 }, { __index = self })
end
function env.ISInventoryTransferAction:isValid() return true end
function env.ISInventoryTransferAction:start() end
function env.ISInventoryTransferAction:update() end
function env.ISInventoryTransferAction:transferItem(value) move(value, self.destContainer) end
function env.ISInventoryTransferAction:setOnComplete(callback) self.callback = callback end
function env.ISInventoryTransferAction:perform()
    self:transferItem(self.item)
    table.remove(queue.queue, 1)
    if self.callback then self.callback() end
end
move(bacon, fridge)
steak.allowed = false
options[1].callback()
expect(#queue.queue == 1 and queue.queue[1].item == bacon, "fridge ingredient moves first")
action = queue.queue[1]
expect(action.maxTime == 40, "transfer keeps native timing")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 1 and queue.queue[1].usedItem == bacon, "add follows observed transfer")
action = queue.queue[1]
expect(action:complete(), "transferred ingredient can complete")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 1 and queue.queue[1].item == bacon, "surviving ingredient returns after add")
queue.queue[1]:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == fridge, "return completes before exhaustion")
base.extras.values = { "Base.Steak" }
function fridge:getType() return "floor" end
function fridge:getSquare() return nil end
local world = { getSquare = function() return square end }
function bacon:getWorldItem() return world end
local preparation = env.require("modelus-core/EvolvedRecipePreparation")
local rows = preparation.describe(player, base)
expect(#rows == 1 and rows[1].candidates[1].item == bacon,
    "floor proxy uses actual world-item square")
world = nil
expect(#preparation.describe(player, base) == 0, "floor proxy alone is not item location evidence")
world = { getSquare = function() return square end }
bacon.frozen = true
expect(#preparation.describe(player, base) == 0, "frozen ingredient is rejected by native recipe gate")
function recipe:isAllowFrozenItem() return true end
expect(#preparation.describe(player, base) == 1, "synthetic frozen-allowed recipe accepts ingredient")
bacon.poison = true
expect(#preparation.describe(player, base) == 0, "known poison is rejected")
bacon.poison, bacon.frozen, bacon.allowed = false, false, false
expect(#preparation.describe(player, base) == 0, "false needToBeCooked gate rejects ingredient")
function fridge:getType() return "fridge" end
function fridge:getSquare() return square end
world, bacon.allowed = nil, true
move(bacon, root)
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
local original = base
replacementNext = true
options[1].callback()
expect(#queue.queue == 1 and queue.queue[1].baseItem == original, "replacement starts with exact original")
action = queue.queue[1]
expect(action:complete(), "native replacement has observable progress")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(base ~= original and base.owner == root and original.owner == nil and #queue.queue == 0,
    "replacement stays in root and original is not returned")
base.extras.values = { "Base.Steak" }
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
expect(#queue.queue == 1, "fresh run after replacement")
table.remove(queue.queue, 1)
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.extras:size() == 1, "silent dequeue does not advance")
options[1].callback()
action = queue.queue[1]
expect(action and action:complete(), "new explicit click works after silent dequeue")
action:perform()
local foreign = {}
queue.queue[1] = foreign
env.Events.OnPlayerUpdate.handlers[1](player)
expect(queue.queue[1] == foreign and #queue.queue == 1, "foreign queue is left untouched at handoff")
table.remove(queue.queue, 1)

base.extras.values = { "Base.Steak" }
steak.allowed = false
local alternate = setmetatable({}, { __index = recipe })
function alternate:getUntranslatedName() return "AlternateBurger" end
function alternate:getName() return "Alternate Burger" end
env.RecipeManager.getEvolvedRecipe = function() return list({ recipe, alternate }) end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
expect(#options == 2 and options[1].text ~= options[2].text, "each eligible recipe has its own option")
options[2].callback()
expect(#queue.queue == 1 and queue.queue[1].recipe == alternate, "option retains exact recipe identity")
action = queue.queue[1]
env.Events.OnGameStart.handlers[1]()
expect(action:complete() == false and base.extras:size() == 1, "new game invalidates late completion")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0, "late action after reset cannot continue")

options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base, bacon })
expect(#options == 0, "multiple actual items do not offer auto cook")
feature.onFillInventoryObjectContextMenu(1, context, { base })
expect(#options == 0, "nonlocal player does not offer auto cook")
env.isClient = function() return true end
feature.onFillInventoryObjectContextMenu(0, context, { base })
expect(#options == 0, "network client does not offer auto cook")
env.isClient = function() return false end

env.RecipeManager.getEvolvedRecipe = function() return list({ recipe }) end
move(bacon, fridge)
function fridge:isLockedToCharacter() return true end
expect(#preparation.describe(player, base) == 0, "locked refrigerator is excluded")
function fridge:isLockedToCharacter() return false end
local distant = {
    getX = function() return 4 end, getY = function() return 0 end,
    getZ = function() return 0 end,
}
function fridge:getSquare() return distant end
expect(#preparation.describe(player, base) == 0, "out-of-range refrigerator is excluded")
function fridge:getSquare() return square end
expect(#preparation.describe(player, base) == 1, "reachable refrigerator is rediscovered")

options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
move(base, fridge)
options[1].callback()
expect(#queue.queue == 0, "stale base source does not start a transfer")
move(base, root)
move(bacon, root)
bacon.rotten = true
expect(#preparation.describe(player, base) == 1, "native-eligible rotten ingredient is not additionally excluded")
bacon.rotten = false
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
for _, mode in ipairs({ "noop", "throw" }) do
    completionMode = mode
    options[1].callback()
    action = queue.queue[1]
    expect(action ~= nil, mode .. " completion scenario queues an add")
    action:complete()
    action:perform()
    env.Events.OnPlayerUpdate.handlers[1](player)
    expect(#queue.queue == 0 and base.extras:size() == 1, mode .. " completion does not retry or mutate")
end
completionMode = nil
options[1].callback()
action = queue.queue[1]
expect(action and action:complete(), "manual click succeeds after failed native completions")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.extras:size() == 2, "successful retry records native progress once")

local salt = item("Base.Salt", root, true)
salt.spice = true
steak.allowed = true
local cap = 2
function recipe:getItemsCanBeUse()
    local available = {}
    if base.extras:size() < cap then
        available[#available + 1] = steak
        available[#available + 1] = bacon
    end
    if base.spices:size() == 0 then available[#available + 1] = salt end
    return list(available)
end
for _, limit in ipairs({ 2, 4, 6 }) do
    cap = limit
    base.extras.values, base.spices.values = {}, {}
    options = {}
    feature.onFillInventoryObjectContextMenu(0, context, { base })
    options[1].callback()
    local used = {}
    while #queue.queue > 0 do
        expect(#queue.queue == 1, "cap " .. limit .. " has exactly one pending action")
        action = queue.queue[1]
        expect(action.usedItem ~= nil, "already-owned ingredients need no transfer")
        used[#used + 1] = action.usedItem
        expect(action:complete(), "native candidate progresses under cap " .. limit)
        action:perform()
        env.Events.OnPlayerUpdate.handlers[1](player)
        expect(#used <= limit + 1, "native cap and spice duplicate gate terminate")
    end
    expect(base.extras:size() == limit and base.spices:size() == 1,
        "cap " .. limit .. " allows exactly one independent spice")
    expect(used[1] == steak and used[2] == bacon and used[limit + 1] == salt,
        "variety precedes repeated mains and spice follows mains")
    if limit >= 4 then
        expect(used[3] == steak and used[4] == bacon,
            "the same partially available ingredient references can repeat")
    end
end

base.extras.values, base.spices.values = {}, {}
cap = 0
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
expect(#queue.queue == 1 and queue.queue[1].usedItem == salt,
    "native-listed secondary can initialize when no main is available")
action = queue.queue[1]
expect(action:complete(), "secondary-only initialization completes")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.spices:size() == 1, "duplicate secondary is not queued")

cap = 2
base.extras.values, base.spices.values = { "Base.Steak" }, { "Base.Salt" }
local bag = container()
local bagItem = item("Base.Bag", root, false)
function bagItem:getInventory() return bag end
function bag:getContainingItem() return bagItem end
function bag:getOutermostContainer() return bagItem.owner == root and root or fridge end
env.ISInventoryPaneContextMenu.getContainers = function() return list({ root, fridge, bag }) end
move(bacon, bag)
steak.allowed = false
expect(#preparation.describe(player, base) == 1, "carried bag exposes its exact contained ingredient")
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
expect(#queue.queue == 1 and queue.queue[1].item == bacon, "bag ingredient queues inbound transfer")
move(bagItem, fridge)
queue.queue[1]:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == bag, "moving bag invalidates the original route before transfer")
move(bagItem, root)
move(base, fridge)
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
local expectedMoves = {
    { bacon, bag, root }, { base, fridge, root },
}
for _, route in ipairs(expectedMoves) do
    action = queue.queue[1]
    expect(#queue.queue == 1 and action.item == route[1]
        and action.srcContainer == route[2] and action.destContainer == route[3],
        "inbound transfer preserves exact item and container identities")
    action:perform()
    env.Events.OnPlayerUpdate.handlers[1](player)
end
action = queue.queue[1]
expect(#queue.queue == 1 and action.baseItem == base and action.usedItem == bacon,
    "add follows both inbound transfers using exact references")
expect(action:complete(), "same-object addition completes")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
for _, route in ipairs({ { bacon, root, bag }, { base, root, fridge } }) do
    action = queue.queue[1]
    expect(#queue.queue == 1 and action.item == route[1]
        and action.srcContainer == route[2] and action.destContainer == route[3],
        "return follows native order using exact surviving references")
    action:perform()
    env.Events.OnPlayerUpdate.handlers[1](player)
end
expect(#queue.queue == 0 and bacon.owner == bag and base.owner == fridge,
    "same-object base and surviving ingredient return to exact origins")

move(base, root)
base.extras.values = { "Base.Steak" }
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
local enqueue = env.ISTimedActionQueue.add
env.ISTimedActionQueue.add = function() return nil end
options[1].callback()
expect(#queue.queue == 0 and bacon.owner == bag, "rejected enqueue leaves queue and ingredient untouched")
env.ISTimedActionQueue.add = enqueue
options[1].callback()
action = queue.queue[1]
expect(action and action.item == bacon, "manual retry starts after rejected enqueue")
local nativeTransfer = env.ISInventoryTransferAction.transferItem
env.ISInventoryTransferAction.transferItem = function() end
action:perform()
env.ISInventoryTransferAction.transferItem = nativeTransfer
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == bag and base.extras:size() == 1,
    "transfer callback without movement cannot advance")
options[1].callback()
queue.queue[1]:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
consumeNext = true
expect(action and action:complete(), "native add may consume the transferred ingredient")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == nil and base.extras:size() == 2,
    "consumed exact ingredient is not returned")

bacon.owner = root
root.items:add(bacon)
move(bacon, bag)
base.extras.values = { "Base.Steak" }
function player:hasTrait(trait) return trait == env.CharacterTrait.DISORGANIZED end
options[1].callback()
queue.queue[1]:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
expect(action and action:complete(), "disorganized player completes native add")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == root, "disorganized player does not return ingredient")
function player:hasTrait() return false end

move(bacon, bag)
base.extras.values = { "Base.Steak" }
options[1].callback()
queue.queue[1]:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
expect(action and action:complete(), "add completes before origin is lost")
action:perform()
move(bagItem, fridge)
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == root and base.extras:size() == 2,
    "lost return route stops without undoing the completed add")
move(bagItem, root)
move(bacon, root)
move(bacon, bag)
base.extras.values = { "Base.Steak" }
options[1].callback()
action = queue.queue[1]
env.Events.OnPlayerDeath.handlers[1](player)
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == bag and base.extras:size() == 1,
    "cancellation during transfer prevents movement and later additions")

options[1].callback()
action = queue.queue[1]
local substitute = item("Base.Bacon", bag, true)
move(bacon, fridge)
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and substitute.owner == bag and bacon.owner == fridge,
    "matching replacement cannot substitute for moved exact ingredient")
move(bacon, root)
local floorSquare = {
    getX = function() return 1 end, getY = function() return 0 end,
    getZ = function() return 0 end,
}
local floorReachable = true
function square:canReachTo(target) return target == floorSquare and floorReachable end
function fridge:getType() return "floor" end
for _, loseBeforeHandoff in ipairs({ true, false }) do
    base.extras.values, base.spices.values = { "Base.Steak" }, { "Base.Salt" }
    move(bacon, fridge)
    world = { getSquare = function() return floorSquare end }
    floorReachable = true
    options = {}
    feature.onFillInventoryObjectContextMenu(0, context, { base })
    expect(#options == 1, "reachable original floor square offers a recipe")
    options[1].callback()
    expect(#queue.queue == 1 and queue.queue[1].item == bacon, "floor ingredient queues pickup")
    queue.queue[1]:perform()
    world = nil
    expect(bacon.owner == root, "floor ingredient reaches root before reach is lost")
    if loseBeforeHandoff then floorReachable = false end
    env.Events.OnPlayerUpdate.handlers[1](player)
    if not loseBeforeHandoff then
        action = queue.queue[1]
        expect(action and action.usedItem == bacon, "reachable original floor square allows add to queue")
        floorReachable = false
        expect(action:complete() == false, "add completion rechecks original floor square")
        action:perform()
        env.Events.OnPlayerUpdate.handlers[1](player)
    end
    expect(#queue.queue == 0 and base.extras:size() == 1 and bacon.owner == root,
        "lost original floor reach prevents add and leaves the completed pickup intact")
end
function square:canReachTo() return true end
function fridge:getType() return "fridge" end

local partial = item("Base.PartialSteak", root, true)
partial.remaining = 2
base.extras.values, base.spices.values = {}, {}
function recipe:getItemsCanBeUse()
    return partial.remaining > 0 and list({ partial }) or list()
end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
for remaining = 1, 0, -1 do
    action = queue.queue[1]
    expect(#queue.queue == 1 and action.usedItem == partial, "remaining portions use the same exact object")
    expect(action:complete() and partial.remaining == remaining, "native add consumes one modeled portion")
    action:perform()
    env.Events.OnPlayerUpdate.handlers[1](player)
end
expect(#queue.queue == 0 and base.extras:size() == 2 and partial.owner == root,
    "partial item repeats until its native quantity is exhausted")

local nonFood = item("Base.NonFoodInput", root, false)
base.food = false
base.extras.values = {}
function recipe:getItemsCanBeUse()
    return base.extras:size() == 0 and list({ nonFood }) or list()
end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
expect(#options == 1, "non-Food base and input are offered when native recipe allows them")
options[1].callback()
action = queue.queue[1]
expect(action and action.usedItem == nonFood and action:complete(), "non-Food input completes native add")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.extras:size() == 1, "non-Food add exhausts normally")
base.food = true

partial.remaining = 2
base.extras.values, base.spices.values = {}, {}
function recipe:getItemsCanBeUse()
    return partial.remaining > 0 and list({ partial }) or list()
end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
local replaced = base
replacementNext = true
options[1].callback()
action = queue.queue[1]
expect(action and action.baseItem == replaced and action:complete(), "first native add replaces original")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(base ~= replaced and replaced.owner == nil and base.owner == root,
    "native replacement is root-owned and old reference is removed")
action = queue.queue[1]
expect(action and action.baseItem == base and action.usedItem == partial,
    "continuation targets the exact replacement and remaining portion")
expect(action:complete(), "replacement accepts subsequent addition")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.extras:size() == 2 and partial.remaining == 0,
    "replacement continuation terminates on native exhaustion")

base.extras.values, base.spices.values = {}, {}
partial.remaining = 1
local showFridge = false
env.ISInventoryPaneContextMenu.getContainers = function()
    return showFridge and list({ root, fridge }) or list({ root })
end
function recipe:getItemsCanBeUse()
    if base.extras:size() == 0 then return list({ partial }) end
    if base.extras:size() == 1 then return list({ bacon }) end
    return list()
end
move(bacon, fridge)
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
action = queue.queue[1]
expect(action and action.usedItem == partial and action:complete(), "first add uses initial container snapshot")
action:perform()
showFridge = true
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 1 and queue.queue[1].item == bacon,
    "newly displayed refrigerator is rediscovered after addition")
queue.queue[1]:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
expect(action and action.usedItem == bacon and action:complete(), "newly discovered ingredient is added")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 1 and queue.queue[1].item == bacon, "refreshed origin is used for return")
queue.queue[1]:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == fridge and base.extras:size() == 2,
    "refreshed-container run completes and preserves destination")

move(bacon, root)
base.extras.values = {}
function recipe:getItemsCanBeUse() return list({ bacon }) end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
action = queue.queue[1]
bacon.poison = true
expect(action and action:complete() == false and base.extras:size() == 0,
    "newly known poison blocks queued add at completion")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0, "poison guard does not retry")
bacon.poison = false
options[1].callback()
action = queue.queue[1]
move(base, fridge)
expect(action and action:complete() == false and base.extras:size() == 0,
    "lost exact base ownership blocks native completion")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0, "ownership failure does not enqueue more work")
move(base, root)
options[1].callback()
action = queue.queue[1]
rejectNativeStart = true
expect(action and action:complete() == false, "native start rejection is honored at completion")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.extras:size() == 0, "native refusal causes no mutation or retry")
rejectNativeStart = false
options[1].callback()
action = queue.queue[1]
completionMode = "invalid-owner"
expect(action and action:complete() == false, "native result outside root is rejected")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.extras:size() == 1 and base.owner == nil,
    "invalid result ownership stops while preserving native mutation")
completionMode = nil
base.owner = root
root.items:add(base)
base.extras.values = {}
move(bacon, fridge)
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
action = queue.queue[1]
expect(action and action.item == bacon, "displayed refrigerator ingredient starts transfer")
showFridge = false
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == fridge and base.extras:size() == 0,
    "removed container is rediscovered as unavailable before transfer")

showFridge = true
move(bacon, root)
local normalize = env.ISInventoryPane.getActualItems
env.ISInventoryPane.getActualItems = function(selected)
    local actual, seen = {}, {}
    for _, row in ipairs(selected) do
        for _, value in ipairs(row.items or { row }) do
            if not seen[value] then
                seen[value] = true
                actual[#actual + 1] = value
            end
        end
    end
    return actual
end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { { items = { base, base } } })
expect(#options == 1, "grouped row normalized to one exact base offers one option")
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { { items = { base, bacon } } })
expect(#options == 0, "grouped row containing two distinct items is rejected")
env.ISInventoryPane.getActualItems = normalize

move(base, fridge)
base.extras.values = {}
function recipe:getItemsCanBeUse()
    return base.extras:size() == 0 and list({ bacon }) or list()
end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
local externalOriginal = base
replacementNext = true
options[1].callback()
action = queue.queue[1]
expect(action and action.item == externalOriginal and action.srcContainer == fridge
    and action.destContainer == root, "external base is transferred before replacement")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
expect(action and action.baseItem == externalOriginal and action:complete(),
    "native add replaces the transferred original base")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and externalOriginal.owner == nil and base ~= externalOriginal
    and base.owner == root and base.extras:size() == 1,
    "replacement stays in root and neither replacement nor removed original is returned")

base.extras.values = {}
move(bacon, fridge)
function fridge:getType() return "floor" end
floorReachable = true
function square:canReachTo(target) return target == floorSquare and floorReachable end
world = { getSquare = function() return floorSquare end }
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
action = queue.queue[1]
expect(action and action.item == bacon, "floor ingredient queues pickup for return scenario")
action:perform()
world = nil
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
expect(action and action.usedItem == bacon and action:complete(), "floor ingredient add completes")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
expect(action and action.item == bacon and action.destContainer == fridge,
    "return to original floor proxy queues while square remains reachable")
floorReachable = false
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == root and base.extras:size() == 1,
    "losing floor reach during queued return prevents movement without undoing add")
function square:canReachTo() return true end
function fridge:getType() return "fridge" end
base.extras.values = {}
function recipe:isAllowFrozenItem() return false end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
expect(#options == 1, "unfrozen ingredient offers a fresh option")
options[1].callback()
action = queue.queue[1]
expect(action and action.usedItem == bacon, "unfrozen ingredient queues native add")
bacon.frozen = true
expect(action:complete() == false and base.extras:size() == 0,
    "ingredient frozen before completion is rejected without mutation")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0, "frozen completion does not retry")
bacon.frozen = false
options[1].callback()
action = queue.queue[1]
expect(action and action.usedItem == bacon and action:complete(),
    "fresh explicit retry succeeds after ingredient unfreezes")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.extras:size() == 1,
    "unfrozen retry records exactly one addition")

-- Readiness is checked both before the first action and at its completion.
base.extras.values = {}
for _, method in ipairs({ "isDead", "isAsleep", "isDraggingCorpse", "isPlayerMoving" }) do
    local originalMethod = player[method]
    player[method] = function() return true end
    expect(not preparation.start(player, base, recipe, root, function(rows) return rows[1] end)
        and #queue.queue == 0, method .. " prevents starting")
    player[method] = originalMethod
    expect(preparation.start(player, base, recipe, root, function(rows) return rows[1] end),
        method .. " fixture starts when ready")
    action = queue.queue[1]
    player[method] = function() return true end
    expect(action:complete() == false and base.extras:size() == 0,
        method .. " prevents mutation at completion")
    action:perform()
    env.Events.OnPlayerUpdate.handlers[1](player)
    expect(#queue.queue == 0, method .. " terminates without retry")
    player[method] = originalMethod
end
local originalSquare = player.getSquare
expect(preparation.start(player, base, recipe, root, function(rows) return rows[1] end),
    "square-change fixture starts")
action = queue.queue[1]
player.getSquare = function() return distant end
expect(action:complete() == false and base.extras:size() == 0, "square change blocks completion")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0, "square change terminates session")
player.getSquare = originalSquare
local originalInventory = player.getInventory
expect(preparation.start(player, base, recipe, root, function(rows) return rows[1] end),
    "root-change fixture starts")
action = queue.queue[1]
player.getInventory = function() return fridge end
expect(action:complete() == false and base.extras:size() == 0, "root change blocks completion")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0, "root change terminates session")
player.getInventory = originalInventory

-- A displayed vehicle container is usable only while its exact part remains accessible.
move(bacon, fridge)
local vehicleAllowed = false
local vehicle = { canAccessContainer = function(_, index, who)
    return vehicleAllowed and index == 7 and who == player
end }
local part = { getVehicle = function() return vehicle end, getIndex = function() return 7 end }
function fridge:getVehiclePart() return part end
expect(#preparation.describe(player, base) == 0, "inaccessible vehicle part is excluded")
vehicleAllowed = true
expect(#preparation.describe(player, base) == 1, "accessible displayed vehicle part is eligible")
expect(preparation.start(player, base, recipe, root, function(rows) return rows[1] end),
    "vehicle transfer starts")
action = queue.queue[1]
vehicleAllowed = false
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == fridge and base.extras:size() == 0,
    "lost vehicle access blocks queued transfer")
function fridge:getVehiclePart() return nil end
move(bacon, root)

local emptyRecipe = setmetatable({}, { __index = recipe })
function emptyRecipe:getItemsCanBeUse() return list() end
env.RecipeManager.getEvolvedRecipe = function() return list({ emptyRecipe, recipe }) end
local later = preparation.describe(player, base)
expect(#later == 1 and later[1].recipe == recipe, "empty first recipe does not suppress later eligible recipe")
env.RecipeManager.getEvolvedRecipe = function() return list({ recipe }) end
for _, selector in ipairs({ function() return nil end, function() return {} end,
        function() error("selector failure") end }) do
    expect(not preparation.start(player, base, recipe, root, selector) and #queue.queue == 0,
        "invalid selector cannot queue an action")
end

-- Variety is based on current dish contents, including after a completed stage.
base.extras.values, base.spices.values = { "Base.Steak" }, {}
steak.allowed = true
move(bacon, fridge)
function recipe:getItemsCanBeUse()
    if base.extras:size() >= 2 then return list() end
    return list({ steak, bacon })
end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
action = queue.queue[1]
expect(#queue.queue == 1 and action.item == bacon and action.srcContainer == fridge,
    "fridge Bacon precedes already-present Steak even when Steak is first in native order")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
expect(action and action.usedItem == bacon and action:complete(), "fridge Bacon is added")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 1 and queue.queue[1].item == bacon, "fridge Bacon returns")
queue.queue[1]:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and bacon.owner == fridge and base.extras:size() == 2,
    "fridge variety run ends at native limit")

move(bacon, root)
base.extras.values = {}
function recipe:getItemsCanBeUse()
    return base.extras:size() < 2 and list({ steak, bacon }) or list()
end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
options[1].callback()
action = queue.queue[1]
expect(action and action.usedItem == steak and action:complete(), "first native addition uses Steak")
action:perform()
base.extras.values = { "Base.Bacon" }
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
expect(action and action.usedItem == steak,
    "next rank uses current dish contents rather than the previously attempted Steak")
expect(action:complete(), "current-contents choice completes")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.extras:size() == 2, "current-contents run terminates at native limit")

for _, performFirst in ipairs({ true, false }) do
    base.extras.values = {}
    options = {}
    feature.onFillInventoryObjectContextMenu(0, context, { base })
    options[1].callback()
    local first = queue.queue[1]
    expect(first and first.usedItem == steak, "order contract queues first ingredient")
    if performFirst then first:perform() end
    expect(first:complete(), "order contract completes first ingredient")
    if not performFirst then first:perform() end
    env.Events.OnPlayerUpdate.handlers[1](player)
    local nextAction = queue.queue[1]
    expect(nextAction and nextAction.usedItem == bacon, "both native orders queue the same next ingredient")
    nextAction:perform()
    expect(nextAction:complete(), "order contract completes second ingredient")
    env.Events.OnPlayerUpdate.handlers[1](player)
    expect(#queue.queue == 0 and base.extras:size() == 2, "both native orders finish identically")
end

base.extras.values = {}
function recipe:getItemsCanBeUse()
    return base.extras:size() == 0 and list({ bacon }) or list()
end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
expect(#options == 1, "sole physical candidate offers an option")
for index, entry in ipairs(root.items.values) do
    if entry == bacon then table.remove(root.items.values, index); break end
end
bacon.owner = nil
options[1].callback()
expect(#queue.queue == 0 and base.extras:size() == 0 and bacon.owner == nil,
    "stale menu cannot transfer or add a physically removed sole candidate")
bacon.owner = root
root.items:add(bacon)

move(base, fridge)
move(bacon, fridge)
function player:hasTrait(trait) return trait == env.CharacterTrait.DISORGANIZED end
options = {}
feature.onFillInventoryObjectContextMenu(0, context, { base })
expect(#options == 1, "disorganized external-base fixture offers an option")
options[1].callback()
action = queue.queue[1]
expect(#queue.queue == 1 and action.item == bacon and action.srcContainer == fridge
    and action.destContainer == root, "disorganized player transfers external ingredient first")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
expect(#queue.queue == 1 and action.item == base and action.srcContainer == fridge
    and action.destContainer == root, "disorganized player transfers external base second")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
action = queue.queue[1]
expect(#queue.queue == 1 and action.baseItem == base and action.usedItem == bacon
    and action:complete(), "disorganized external-base addition completes")
action:perform()
env.Events.OnPlayerUpdate.handlers[1](player)
expect(#queue.queue == 0 and base.owner == root and bacon.owner == root and base.extras:size() == 1,
    "disorganized player returns neither the same external base nor the surviving ingredient")
function player:hasTrait() return false end

-- Discovery is read-only and stable for an unchanged native snapshot.
base.extras.values = { "Base.Steak" }
base.spices.values = { "Base.Salt" }
function recipe:getItemsCanBeUse() return list({ bacon }) end
local function copyValues(values)
    local copy = {}
    for index, value in ipairs(values) do copy[index] = value end
    return copy
end
local function sameValues(actual, expected)
    if #actual ~= #expected then return false end
    for index, value in ipairs(expected) do
        if actual[index] ~= value then return false end
    end
    return true
end
local beforeExtras, beforeSpices = copyValues(base.extras.values), copyValues(base.spices.values)
local beforeRoot, beforeFridge = copyValues(root.items.values), copyValues(fridge.items.values)
local firstDescription, secondDescription = preparation.describe(player, base), preparation.describe(player, base)
expect(#firstDescription == 1 and #secondDescription == 1, "unchanged snapshot has stable row count")
local firstRow, secondRow = firstDescription[1], secondDescription[1]
expect(firstRow.recipe == secondRow.recipe and firstRow.key == secondRow.key
    and firstRow.name == secondRow.name and firstRow.source == secondRow.source,
    "unchanged snapshot preserves recipe row identity and metadata")
local firstCandidate, secondCandidate = firstRow.candidates[1], secondRow.candidates[1]
expect(#firstRow.candidates == 1 and #secondRow.candidates == 1
    and firstCandidate.item == secondCandidate.item and firstCandidate.source == secondCandidate.source
    and firstCandidate.fullType == secondCandidate.fullType
    and firstCandidate.secondary == secondCandidate.secondary and firstCandidate.uses == secondCandidate.uses,
    "unchanged snapshot preserves candidate order, identity and ranking")
expect(sameValues(base.extras.values, beforeExtras) and sameValues(base.spices.values, beforeSpices)
    and sameValues(root.items.values, beforeRoot) and sameValues(fridge.items.values, beforeFridge)
    and base.owner == root and bacon.owner == root and #queue.queue == 0,
    "describe leaves dish contents, inventory membership and queue unchanged")

local existingForeign = { foreign = true }
queue.queue[1] = existingForeign
expect(not preparation.start(player, base, recipe, root, function(rows) return rows[1] end),
    "start rejects a non-idle native Lua queue")
expect(#queue.queue == 1 and queue.queue[1] == existingForeign,
    "busy start preserves the exact foreign action")
queue.queue[1] = nil

-- Native favorite veto applies only when returning to an external container.
function bacon:isFavorite() return true end
function bag:isInCharacterInventory() return true end
env.ISInventoryPaneContextMenu.getContainers = function() return list({ root, fridge, bag }) end
for _, origin in ipairs({ fridge, bag }) do
    base.extras.values, base.spices.values = {}, {}
    move(bacon, origin)
    function recipe:getItemsCanBeUse()
        return base.extras:size() == 0 and list({ bacon }) or list()
    end
    expect(preparation.start(player, base, recipe, root, function(rows) return rows[1] end),
        "favorite fixture starts for exact origin")
    action = queue.queue[1]
    expect(action and action.item == bacon and action.srcContainer == origin,
        "favorite ingredient transfers from its original container")
    action:perform()
    env.Events.OnPlayerUpdate.handlers[1](player)
    action = queue.queue[1]
    expect(action and action.usedItem == bacon and action:complete(), "favorite native addition completes")
    action:perform()
    env.Events.OnPlayerUpdate.handlers[1](player)
    if origin == fridge then
        expect(#queue.queue == 0 and bacon.owner == root and base.extras:size() == 1,
            "favorite is not returned to external origin and stays in root")
    else
        action = queue.queue[1]
        expect(#queue.queue == 1 and action and action.item == bacon and action.destContainer == bag,
            "favorite return to carried inventory bag is queued")
        action:perform()
        env.Events.OnPlayerUpdate.handlers[1](player)
        expect(#queue.queue == 0 and bacon.owner == bag and base.extras:size() == 1,
            "favorite returns to its carried inventory origin")
    end
end
function bacon:isFavorite() return false end

move(bacon, root)
function base:isFavorite() return true end
for _, origin in ipairs({ fridge, bag }) do
    base.extras.values, base.spices.values = {}, {}
    move(base, origin)
    expect(preparation.start(player, base, recipe, origin, function(rows) return rows[1] end),
        "favorite base fixture starts for exact origin")
    action = queue.queue[1]
    expect(action and action.item == base and action.srcContainer == origin,
        "favorite base transfers from its original container")
    action:perform()
    env.Events.OnPlayerUpdate.handlers[1](player)
    action = queue.queue[1]
    expect(action and action.baseItem == base and action.usedItem == bacon and action:complete(),
        "same favorite base completes native addition")
    action:perform()
    env.Events.OnPlayerUpdate.handlers[1](player)
    if origin == fridge then
        expect(#queue.queue == 0 and base.owner == root and base.extras:size() == 1,
            "favorite base is not returned to external origin and stays in root")
    else
        action = queue.queue[1]
        expect(#queue.queue == 1 and action and action.item == base and action.destContainer == bag,
            "favorite base return to carried inventory bag is queued")
        action:perform()
        env.Events.OnPlayerUpdate.handlers[1](player)
        expect(#queue.queue == 0 and base.owner == bag and base.extras:size() == 1,
            "favorite base returns to its carried inventory origin")
    end
end
function base:isFavorite() return false end
print("Auto Cook portable: menu, variety, native actions, eligibility, revalidation and cancellation")
return assertions
