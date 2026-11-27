local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function list(values)
    return { size = function() return #values end, get = function(_, index) return values[index + 1] end }
end
local catalogEnv = setmetatable({}, { __index = _G })
local catalogChunk = assert(loadfile("mods/modelus/common/media/lua/shared/auto-eat/CannedFoodCatalog.lua"))
setfenv(catalogChunk, catalogEnv)
catalogChunk()
local items = {}
local inventory = { getItems = function() return list(items) end }
local player = {
    getInventory = function() return inventory end,
    getStats = function() return { get = function() return 0.9 end } end
}
local action
local logic = {
    setContainers = function() end,
    setRecipeFromContextClick = function() end,
    canPerformCurrentRecipe = function() return true end,
    getRecipeData = function(self) return self.recipeData end,
    startCraftAction = function() end,
    stopCraftAction = function() end
}
local eaten = {}
local lastHunger
local diagnostics = {}
local environment = {
    AutoEatCans = {},
    ModelusCannedFoodCatalog = catalogEnv.ModelusCannedFoodCatalog,
    require = function() end,
    ISEntityUI = { HandcraftStart = function()
        action.logic = logic
        return action
    end },
    HandcraftLogic = { new = function() return logic end },
    ArrayList = { new = function()
        local values = {}
        return { add = function(_, value) values[#values + 1] = value end,
            size = function() return #values end, get = function(_, index) return values[index + 1] end }
    end },
    getScriptManager = function() return { getCraftRecipe = function(_, name) return name end } end,
    instanceof = function(value, className) return className == "InventoryContainer" and value.containerItem end,
    ISTimedActionQueue = { add = function() end, hasAction = function() return true end },
    AutoEat = { HUNGER_THRESHOLD = 0.25,
        trace = function(_, code) diagnostics[#diagnostics + 1] = code end,
        isAllowedFood = function(_, _, expected) return expected == "Base.OpenBeans" end,
        queueEatAction = function(_, item, hunger) eaten[#eaten + 1] = item; lastHunger = hunger end },
    CharacterStat = { HUNGER = "hunger" },
    ISEatFoodAction = {},
    print = function() end,
    pcall = pcall, ipairs = ipairs, pairs = pairs, type = type, tostring = tostring,
    string = string, table = table, math = math, setmetatable = setmetatable
}
setmetatable(environment, { __index = _G })
local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-eat/AutoEatCans.lua"))
setfenv(chunk, environment)
chunk()
local cans = environment.AutoEatCans
local function canned(fullType, recipe)
    return { getFullType = function() return fullType end,
        getOpeningRecipe = function() return recipe end }
end
local function created(fullType)
    return { getFullType = function() return fullType end }
end
local function begin(outputItems)
    action = {
        setOnStart = function(self, callback, data) self.onStart, self.attempt = callback, data end,
        setOnComplete = function(self, callback, data) self.onComplete, self.attempt = callback, data end,
        setOnCancel = function(self, callback, data) self.onCancel, self.attempt = callback, data end
    }
    logic.recipeData = { getAllCreatedItems = function() return list(outputItems) end }
    expect(cans.queueOpenAction(player, canned("Base.TinnedBeans", "OpenCannedFood"),
        { recipeName = "OpenCannedFood", expectedType = "Base.OpenBeans" }), "compatible can queues vanilla action")
    action.onStart(action.attempt, action)
    return action.attempt
end

expect(not cans.queueBestCan(player, 0.25), "can opening is rejected at equality")
local setup = begin({})
action.onCancel(setup)
items = { canned("Base.TinnedBeans", "OpenCannedFood") }
expect(cans.queueBestCan(player, 0.2500000298023224), "can opening is accepted above threshold")
action.onCancel(action.attempt)

items = { canned("Base.TinnedBeans", "DifferentRecipe") }
expect(not cans.queueBestCan(player, 0.9), "can with mismatched native opening recipe is rejected")
expect(diagnostics[#diagnostics] == "can_not_found", "incompatible can diagnostic is specific")

items = {}
local output = created("Base.OpenBeans")
items[1] = output
local success = begin({ output })
action.onComplete(success)
expect(success.pending:getState() == "SUCCEEDED" and eaten[1] == output,
    "recipe completion consumes the exact single created item (state="
        .. tostring(success.pending:getState()) .. ", eaten=" .. tostring(#eaten) .. ")")
expect(diagnostics[#diagnostics] == "can_food_dispatch", "valid exact output reports food dispatch")
expect(not success.pending:finish() and success.pending:getState() == "SUCCEEDED",
    "pending can permits only one terminal transition")

local function rejected(outputs, expectedState)
    cans.pending = nil
    items = outputs
    local attempt = begin(outputs)
    action.onComplete(attempt)
    expect(attempt.pending:getState() == expectedState, "invalid recipe output fails safely")
    expect(#eaten == 1, "invalid output is never auto-eaten")
end
rejected({}, "FAILED")
expect(diagnostics[#diagnostics] == "can_output_invalid", "invalid output is diagnosed")
rejected({ created("Base.OpenBeans"), created("Base.OpenBeans") }, "FAILED")
rejected({ created("Base.CannedBologneseOpen") }, "FAILED")

cans.pending = nil
items = {}
local cancelled = begin({})
action.onCancel(cancelled)
action.onComplete(cancelled)
expect(cancelled.pending:getState() == "CANCELLED", "cancelled attempt cannot transition on completion")
expect(diagnostics[#diagnostics] == "can_cancelled", "cancellation is observed")

cans.pending = nil
items = {}
local missing = created("Base.OpenBeans")
local notCarried = begin({ missing })
action.onComplete(notCarried)
expect(notCarried.pending:getState() == "FAILED" and diagnostics[#diagnostics] == "can_output_not_carried",
    "output absent from inventory is diagnosed without dispatch")
cans.pending = nil
local invalid = created("Base.OpenBeans")
items = { invalid }
local originalAllowed = environment.AutoEat.isAllowedFood
environment.AutoEat.isAllowedFood = function() return false end
local ineligible = begin({ invalid })
action.onComplete(ineligible)
expect(ineligible.pending:getState() == "FAILED" and diagnostics[#diagnostics] == "can_output_ineligible",
    "ineligible output is diagnosed without dispatch")
environment.AutoEat.isAllowedFood = originalAllowed
cans.pending = nil
items = { invalid }
local lowHunger = begin({ invalid })
local originalStats = player.getStats
player.getStats = function() return { get = function() return 0.25 end } end
action.onComplete(lowHunger)
expect(lowHunger.pending:getState() == "FAILED" and diagnostics[#diagnostics] == "can_hunger_below",
    "completion hunger gate remains authoritative")
player.getStats = originalStats
cans.pending = nil
items = { invalid }
local aboveHunger = begin({ invalid })
player.getStats = function() return { get = function() return 0.2500000298023224 end } end
action.onComplete(aboveHunger)
expect(aboveHunger.pending:getState() == "SUCCEEDED" and eaten[#eaten] == invalid
    and lastHunger == 0.2500000298023224, "completion passes exact item and current hunger above threshold")
player.getStats = originalStats
cans.pending = nil
local removed = begin({})
environment.ISTimedActionQueue.hasAction = function() return false end
cans.update(player)
expect(removed.pending:getState() == "CANCELLED" and diagnostics[#diagnostics] == "can_removed",
    "removed opening action retains cancellation state")
environment.ISTimedActionQueue.hasAction = function() return true end
cans.pending = nil
local originalManager = environment.getScriptManager
environment.getScriptManager = function() return { getCraftRecipe = function() return nil end } end
expect(not cans.queueOpenAction(player, canned("Base.TinnedBeans", "OpenCannedFood"),
    { recipeName = "OpenCannedFood", expectedType = "Base.OpenBeans" })
    and diagnostics[#diagnostics] == "can_recipe_missing", "missing recipe branch is diagnosed")
environment.getScriptManager = originalManager
logic.canPerformCurrentRecipe = function() return false end
expect(not cans.queueOpenAction(player, canned("Base.TinnedBeans", "OpenCannedFood"),
    { recipeName = "OpenCannedFood", expectedType = "Base.OpenBeans" })
    and diagnostics[#diagnostics] == "can_recipe_not_executable", "unexecutable recipe is diagnosed")
logic.canPerformCurrentRecipe = function() return true end
environment.ISEntityUI.HandcraftStart = function() return nil end
expect(not cans.queueOpenAction(player, canned("Base.TinnedBeans", "OpenCannedFood"),
    { recipeName = "OpenCannedFood", expectedType = "Base.OpenBeans" })
    and diagnostics[#diagnostics] == "can_action_missing", "missing opening action is diagnosed")
environment.ISEntityUI.HandcraftStart = function()
    action.logic = logic
    return action
end
local originalTrace = environment.AutoEat.trace
environment.AutoEat.trace = function() error("broken diagnostic") end
local finalOutput = created("Base.OpenBeans")
items = { finalOutput }
local failOpen = begin({ finalOutput })
action.onComplete(failOpen)
expect(failOpen.pending:getState() == "SUCCEEDED" and eaten[#eaten] == finalOutput,
    "throwing diagnostics preserves can state and output identity")
environment.AutoEat.trace = originalTrace

local originalData = logic.getRecipeData
for _, getter in ipairs({
    function() return nil end,
    function() error("private recipe error") end,
}) do
    cans.pending = nil
    logic.getRecipeData = getter
    local before = #eaten
    local attempt = begin({})
    expect(attempt.pending:getState() == "FAILED" and cans.pending == nil
        and diagnostics[#diagnostics] == "can_start_failed" and #eaten == before,
        "missing or unreadable start recipe data fails without food dispatch")
end
logic.getRecipeData = originalData
local originalStart = logic.startCraftAction
logic.startCraftAction = function() error("private start error") end
cans.pending = nil
local failedStart = begin({})
expect(failedStart.pending:getState() == "FAILED" and cans.pending == nil
    and diagnostics[#diagnostics] == "can_start_failed", "craft-start exception is diagnosed and terminal")
logic.startCraftAction = originalStart

cans.pending = nil
local pending = begin({})
expect(not cans.queueBestCan(player, 0.9) and diagnostics[#diagnostics] == "can_pending",
    "pending attempt prevents a second can")
expect(not cans.queueOpenAction(player, canned("Base.TinnedBeans", "OpenCannedFood"),
    { recipeName = "OpenCannedFood", expectedType = "Base.OpenBeans" })
    and diagnostics[#diagnostics] == "can_pending", "direct opening respects pending attempt")
action.onCancel(pending)

for _, getter in ipairs({
    function() return nil end,
    function() error("private hunger error") end,
}) do
    cans.pending = nil
    local candidate = created("Base.OpenBeans")
    items = { candidate }
    local attempt = begin({ candidate })
    local before = #eaten
    player.getStats = function() return { get = getter } end
    action.onComplete(attempt)
    expect(attempt.pending:getState() == "FAILED" and #eaten == before
        and diagnostics[#diagnostics] == "can_hunger_unavailable",
        "unavailable completion hunger fails without dispatch")
end
player.getStats = originalStats
cans.pending = nil
local candidate = created("Base.OpenBeans")
items = { candidate }
local noEatClass = begin({ candidate })
local eatClass = environment.ISEatFoodAction
environment.ISEatFoodAction = nil
local before = #eaten
action.onComplete(noEatClass)
expect(noEatClass.pending:getState() == "FAILED" and #eaten == before
    and diagnostics[#diagnostics] == "can_dispatch_unavailable", "unavailable eat action does not dispatch")
environment.ISEatFoodAction = eatClass
cans.pending = nil
local noRecipeData = begin({})
noRecipeData.recipeData = nil
action.onComplete(noRecipeData)
expect(noRecipeData.pending:getState() == "FAILED" and diagnostics[#diagnostics] == "can_output_invalid",
    "missing completion recipe data fails with a bounded reason")

for _, mode in ipairs({ "active", "missing", "throw" }) do
    if mode == "active" then environment.AutoEat.trace = originalTrace
    elseif mode == "missing" then environment.AutoEat.trace = nil
    else environment.AutoEat.trace = function() error("private diagnostic failure") end end
    for _, result in ipairs({ "success", "cancel", "start_failure" }) do
        cans.pending = nil
        local exact = created("Base.OpenBeans")
        items = { exact }
        local beforeCount = #eaten
        if result == "start_failure" then
            logic.startCraftAction = function() error("private craft failure") end
        end
        local attempt = begin({ exact })
        logic.startCraftAction = originalStart
        if result == "success" then action.onComplete(attempt)
        elseif result == "cancel" then action.onCancel(attempt) end
        local expectedState = result == "success" and "SUCCEEDED"
            or (result == "cancel" and "CANCELLED" or "FAILED")
        expect(attempt.pending:getState() == expectedState and cans.pending == nil,
            mode .. " preserves can terminal state for " .. result)
        expect(#eaten == beforeCount + (result == "success" and 1 or 0)
            and (result ~= "success" or eaten[#eaten] == exact),
            mode .. " preserves exact food dispatch for " .. result)
    end
end
environment.AutoEat.trace = originalTrace
return assertions
