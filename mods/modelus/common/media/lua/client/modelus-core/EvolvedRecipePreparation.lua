require "ISUI/ISInventoryPaneContextMenu"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISInventoryTransferAction"
require "TimedActions/ISAddItemInRecipe"

local Inventory = require "modelus-core/Inventory"
local Lists = require "modelus-core/Lists"
local Transfers = require "modelus-core/InventoryTransfers"
local Diagnostics = require "modelus-core/Diagnostics"
local Preparation = {}

local function reachable(player, square)
    local current = player:getSquare()
    if not current or not square or current:getZ() ~= square:getZ()
            or math.abs(current:getX() - square:getX()) > 1
            or math.abs(current:getY() - square:getY()) > 1 then return false end
    return current == square or current:canReachTo(square) == true
end

local function accessible(player, container, root)
    local current, visited, anchor = container, {}, nil
    while current do
        if visited[current] or current:isLockedToCharacter(player) ~= false then return false end
        visited[current] = true
        if current == root then
            return container:getOutermostContainer() == root
        end
        local parent = current:getContainingItem()
        if not parent then break end
        if parent:getInventory() ~= current then return false end
        local owner = parent:getContainer()
        if not owner or not Inventory.containsDirect(owner, parent) then return false end
        anchor, current = parent, owner
    end
    if not current or container:getOutermostContainer() ~= current then return false end
    local part = current:getVehiclePart()
    if part then
        local vehicle = part:getVehicle()
        return vehicle ~= nil and vehicle:canAccessContainer(part:getIndex(), player) == true
    end
    local world = anchor and anchor:getWorldItem()
    if world then return reachable(player, world:getSquare()) end
    if current:getType() == "floor" then return anchor == nil end
    return reachable(player, current:getSquare())
end

local function place(player, item, containers, root)
    if not item then return nil end
    local source = item:getContainer()
    if not source or not Lists.contains(containers, source)
            or not Inventory.containsDirect(source, item)
            or not accessible(player, source, root) then return nil end
    local world = item:getWorldItem()
    if source:getType() == "floor" and not world then return nil end
    if world and not reachable(player, world:getSquare()) then return nil end
    return source
end

local function count(list, fullType)
    local total = 0
    for _, value in ipairs(Lists.values(list)) do
        if value == fullType then total = total + 1 end
    end
    return total
end

local function availableContainers(player, root)
    local native = ISInventoryPaneContextMenu.getContainers(player)
    if not native then return nil end
    local containers, seen = ArrayList.new(), {}
    for _, container in ipairs(Lists.values(native)) do
        if container and not seen[container] then
            seen[container] = true
            local ok, allowed = pcall(accessible, player, container, root)
            if ok and allowed then containers:add(container) end
        end
    end
    if not seen[root] and accessible(player, root, root) then containers:add(root) end
    return containers
end

local function snapshot(player, base)
    if not Inventory.isLocalSinglePlayer(player) or not base then return {} end
    local root = Inventory.root(player)
    if not root then return {} end
    local containers = availableContainers(player, root)
    if not containers then return {} end
    local source = place(player, base, containers, root)
    if not source or base:isNoRecipes(player) ~= false or player:isKnownPoison(base) ~= false then return {} end
    local recipes = RecipeManager.getEvolvedRecipe(base, player, containers, true)
    if not recipes then return {} end
    local rows = {}
    for _, recipe in ipairs(Lists.values(recipes)) do
        local candidates, candidateSeen = {}, {}
        local nativeCandidates = recipe:getItemsCanBeUse(player, base, containers)
        if not nativeCandidates then return {} end
        for _, item in ipairs(Lists.values(nativeCandidates)) do
            if item and item ~= base and not candidateSeen[item] then
                candidateSeen[item] = true
                local itemSource = place(player, item, containers, root)
                local frozen = false
                if instanceof(item, "Food") then frozen = item:isFrozen() end
                if itemSource and player:isKnownPoison(item) == false
                        and (frozen == false or (frozen == true and recipe:isAllowFrozenItem() == true))
                        and recipe:needToBeCooked(item) == true then
                    local fullType, secondary = item:getFullType(), item:isSpice()
                    if type(fullType) ~= "string" or type(secondary) ~= "boolean" then return {} end
                    local entries = secondary and (instanceof(base, "Food") and base:getSpices() or nil)
                        or (not secondary and base:getExtraItems() or nil)
                    candidates[#candidates + 1] = {
                        item = item, source = itemSource, fullType = fullType,
                        secondary = secondary, uses = count(entries, fullType),
                    }
                end
            end
        end
        if #candidates > 0 then
            local key = recipe:getUntranslatedName()
            local name = getTextOrNull("ContextMenu_EvolvedRecipe_" .. key) or recipe:getName() or key
            rows[#rows + 1] = { recipe = recipe, key = key, name = name,
                source = source, candidates = candidates }
        end
    end
    return rows
end

function Preparation.describe(player, base)
    local ok, rows = pcall(snapshot, player, base)
    if ok then return rows end
    return {}
end

local active

local function stop(session, reason, pending)
    if active ~= session then return end
    Diagnostics.log("AutoCook", "WARN", "stop reason=" .. reason .. " phase=" .. tostring(session.phase)
        .. " pending=" .. tostring(pending) .. " success=" .. tostring(session.success)
        .. " completed=" .. tostring(session.completed) .. " performed=" .. tostring(session.performed))
    active = nil
end

local function phase(session, nextPhase)
    Diagnostics.log("AutoCook", "INFO", "phase " .. tostring(session.phase) .. " -> " .. nextPhase)
    session.phase = nextPhase
end

local function ready(session)
    local player = session.player
    return active == session and Inventory.isLocalSinglePlayer(player)
        and Inventory.root(player) == session.root and player:getSquare() == session.square
        and player:isDead() == false and player:isAsleep() == false
        and player:isDraggingCorpse() == false and player:isPlayerMoving() == false
end

local function validReady(session)
    local ok, result = pcall(ready, session)
    return ok and result == true
end

local function rowFor(session)
    for _, row in ipairs(Preparation.describe(session.player, session.base)) do
        if row.recipe == session.recipe then return row end
    end
end

local function selectedEligible(session)
    local row = rowFor(session)
    if not row then return false end
    for _, candidate in ipairs(row.candidates) do
        if candidate.item == session.ingredient then return true end
    end
    return false
end

local function routeAvailable(session, container)
    local containers = availableContainers(session.player, session.root)
    return containers and Lists.contains(containers, container)
        and accessible(session.player, container, session.root)
end

local function originalFloorReachable(session)
    return (not session.ingredientFloorSquare or reachable(session.player, session.ingredientFloorSquare))
        and (not session.baseFloorSquare or reachable(session.player, session.baseFloorSquare))
end

local function routeBinding(container, root)
    local result, seen = {}, {}
    while container do
        if seen[container] then return nil end
        seen[container] = true
        local item = container:getContainingItem()
        local world = item and item:getWorldItem()
        result[#result + 1] = {
            container = container, item = item, parent = container:getParent(),
            vehiclePart = container:getVehiclePart(), world = world,
            worldSquare = world and world:getSquare(),
        }
        if container == root or not item then return result end
        container = item:getContainer()
    end
end

local function sameBinding(container, root, expected)
    local actual = routeBinding(container, root)
    if not actual or not expected or #actual ~= #expected then return false end
    for index, entry in ipairs(actual) do
        local previous = expected[index]
        if entry.container ~= previous.container or entry.item ~= previous.item
                or entry.parent ~= previous.parent or entry.vehiclePart ~= previous.vehiclePart
                or entry.world ~= previous.world or entry.worldSquare ~= previous.worldSquare then return false end
    end
    return true
end

local function transferReached(session, item, destination)
    if destination:getType() == "floor" then
        local world = item:getWorldItem()
        return world ~= nil and reachable(session.player, world:getSquare())
    end
    return Inventory.containsDirect(destination, item)
end

local function submit(session, action, guard)
    session.action, session.success = action, false
    local ok, submitted, queue = pcall(Transfers.enqueue, action, guard)
    if not ok then session.failure = "enqueue-exception:" .. tostring(submitted); return false end
    if submitted ~= true then session.failure = "enqueue-rejected"; return false end
    if not queue and not session.success then session.failure = "enqueue-no-queue"; return false end
    local pending = Transfers.isPending(session.player, action)
    if pending == nil then session.failure = "pending-unknown"; return false end
    if pending == false and session.success ~= true then session.failure = "enqueue-not-pending"; return false end
    return pending == true or (pending == false and session.success == true)
end

local function transfer(session, item, source, destination, inbound)
    local function guard()
        if not validReady(session) or not Inventory.containsDirect(source, item)
                or not routeAvailable(session, source) or not routeAvailable(session, destination)
                or not originalFloorReachable(session) then return false end
        if not sameBinding(session.ingredientOrigin, session.root, session.ingredientBinding)
                or not sameBinding(session.baseOrigin, session.root, session.baseBinding) then return false end
        if inbound then
            return selectedEligible(session)
                and Inventory.containsDirect(session.baseOrigin, session.base)
                and Inventory.containsDirect(item == session.ingredient and session.ingredientOrigin or session.root,
                    session.ingredient)
        end
        return Inventory.containsDirect(session.root, session.base)
    end
    local action = Transfers.newGuardedSingle(session.player, item, source, destination, guard)
    if not action then session.failure = "transfer-unavailable"; return false end
    action:setOnComplete(function()
        local ok, result = pcall(function()
            return active == session and session.action == action and action.modelusSkipped ~= true
                and validReady(session) and transferReached(session, item, destination)
        end)
        if ok and result then session.success = true end
    end)
    return submit(session, action, guard)
end

local function add(session)
    local player, base, ingredient = session.player, session.base, session.ingredient
    local action = ISAddItemInRecipe:new(player, session.recipe, base, ingredient)
    if not action then session.failure = "add-unavailable"; return false end
    local nativeStart, nativeComplete, nativePerform = action.isValidStart, action.complete, action.perform
    local function markSuccess()
        if session.completed == true and session.performed == true then session.success = true end
    end
    local function guard()
        return validReady(session) and session.action == action
            and action.character == player and action.recipe == session.recipe
            and action.baseItem == base and action.usedItem == ingredient
            and Inventory.containsDirect(session.root, base)
            and Inventory.containsDirect(session.root, ingredient)
            and sameBinding(session.ingredientOrigin, session.root, session.ingredientBinding)
            and sameBinding(session.baseOrigin, session.root, session.baseBinding)
            and routeAvailable(session, session.ingredientOrigin)
            and routeAvailable(session, session.baseOrigin)
            and originalFloorReachable(session)
            and selectedEligible(session) and nativeStart(action) == true
    end
    action.isValidStart = function() local ok, valid = pcall(guard); return ok and valid == true end
    action.complete = function(self)
        local ok, valid = pcall(guard)
        if not ok or not valid then return false end
        local beforeExtra = count(base:getExtraItems(), session.fullType)
        local beforeSpice = instanceof(base, "Food") and count(base:getSpices(), session.fullType) or 0
        local completed, result = pcall(nativeComplete, self)
        if not completed then
            Diagnostics.log("AutoCook", "ERROR", "native complete phase=" .. tostring(session.phase) .. " error=" .. tostring(result))
        end
        local checked, success = pcall(function()
            local dish = self.baseItem
            if not completed or result ~= true or not dish or not validReady(session)
                    or not Inventory.containsDirect(session.root, dish)
                    or session.recipe:isResultItem(dish) ~= true
                    or (dish ~= base and Inventory.containsDirect(session.root, base)) then return false end
            local extra = count(dish:getExtraItems(), session.fullType)
            local spice = instanceof(dish, "Food") and count(dish:getSpices(), session.fullType) or 0
            return extra > beforeExtra or spice > beforeSpice
        end)
        session.completed = checked and success == true
        markSuccess()
        Diagnostics.log("AutoCook", "INFO", "add result performed=" .. tostring(session.performed)
            .. " completed=" .. tostring(session.completed) .. " success=" .. tostring(session.success))
        if not self.baseItem then self.baseItem = base end
        return session.completed
    end
    action.perform = function(self)
        local ok, result = pcall(nativePerform, self)
        if ok and active == session and session.action == self then session.performed = true end
        markSuccess()
        Diagnostics.log("AutoCook", "INFO", "add result performed=" .. tostring(session.performed)
            .. " completed=" .. tostring(session.completed) .. " success=" .. tostring(session.success))
        if not ok then error(result) end
        return result
    end
    session.completed, session.performed = false, false
    session.action = action
    local ok, valid = pcall(guard)
    if not ok or not valid then session.failure = "add-guard-rejected"; return false end
    local submitted = submit(session, action, guard)
    if submitted then Diagnostics.log("AutoCook", "INFO", "add queued base=" .. tostring(base)
        .. " ingredient=" .. tostring(ingredient)) end
    return submitted
end

local function chooseNext(session)
    local row = rowFor(session)
    if not row then session.failure = "no-recipe-row"; return false end
    local ok, choice = pcall(session.choose, row.candidates)
    if not ok or not Lists.containsArray(row.candidates, choice) then session.failure = "invalid-choice"; return false end
    session.ingredient, session.fullType = choice.item, choice.fullType
    session.ingredientOrigin, session.baseOrigin = choice.source, row.source
    local ingredientWorld = choice.source:getType() == "floor" and choice.item:getWorldItem()
    local baseWorld = row.source:getType() == "floor" and session.base:getWorldItem()
    session.ingredientFloorSquare = ingredientWorld and ingredientWorld:getSquare() or nil
    session.baseFloorSquare = baseWorld and baseWorld:getSquare() or nil
    session.ingredientBinding = routeBinding(choice.source, session.root)
    session.baseBinding = routeBinding(row.source, session.root)
    if not session.ingredientBinding or not session.baseBinding then session.failure = "invalid-binding"; return false end
    session.originalBase = session.base
    phase(session, "ingredientIn")
    return true
end

local function advance(session)
    while validReady(session) do
        if session.phase == "choose" then
            if not chooseNext(session) then return false end
        elseif session.phase == "ingredientIn" then
            phase(session, "baseIn")
            if session.ingredientOrigin ~= session.root then
                return transfer(session, session.ingredient, session.ingredientOrigin, session.root, true)
            end
        elseif session.phase == "baseIn" then
            phase(session, "add")
            if session.baseOrigin ~= session.root then
                return transfer(session, session.base, session.baseOrigin, session.root, true)
            end
        elseif session.phase == "add" then
            phase(session, "ingredientReturn")
            return add(session)
        elseif session.phase == "ingredientReturn" then
            phase(session, "baseReturn")
            local ingredient = session.ingredient
            if session.player:hasTrait(CharacterTrait.DISORGANIZED) ~= true
                    and session.ingredientOrigin ~= session.root then
                if Inventory.containsDirect(session.root, ingredient) then
                    if not (ingredient:isFavorite() and not session.ingredientOrigin:isInCharacterInventory(session.player)) then
                        return transfer(session, ingredient, session.root, session.ingredientOrigin, false)
                    end
                else
                    local owner = ingredient:getContainer()
                    if ingredient:getWorldItem() or (owner and Inventory.containsDirect(owner, ingredient)) then
                        session.failure = "ingredient-moved"
                        return false
                    end
                end
            end
        elseif session.phase == "baseReturn" then
            phase(session, "choose")
            if session.base == session.originalBase and session.baseOrigin ~= session.root
                    and session.player:hasTrait(CharacterTrait.DISORGANIZED) ~= true
                    and not (session.base:isFavorite() and not session.baseOrigin:isInCharacterInventory(session.player)) then
                return transfer(session, session.base, session.root, session.baseOrigin, false)
            end
        else
            session.failure = "unknown-phase"
            return false
        end
    end
    session.failure = "not-ready"
    return false
end

function Preparation.start(player, base, recipe, source, choose)
    if active or type(choose) ~= "function" or not Transfers.isIdle(player) then
        Diagnostics.log("AutoCook", "WARN", "start rejected reason=" .. (active and "active" or type(choose) ~= "function" and "invalid-selector" or "not-idle"))
        return false
    end
    local ok, result = pcall(function()
        local root, square = Inventory.root(player), player:getSquare()
        if not root or not square then Diagnostics.log("AutoCook", "WARN", "start rejected reason=missing-root-or-square"); return false end
        local session = { player = player, root = root, square = square, base = base,
            recipe = recipe, choose = choose, phase = "choose" }
        active = session
        local row = rowFor(session)
        if not validReady(session) then stop(session, "start-not-ready", nil); return false end
        if not row then stop(session, "start-no-recipe-row", nil); return false end
        if row.source ~= source then stop(session, "start-source-changed", nil); return false end
        if not advance(session) then stop(session, session.failure or "advance-failed", nil); return false end
        Diagnostics.log("AutoCook", "INFO", "start accepted recipe=" .. tostring(recipe) .. " base=" .. tostring(base))
        return true
    end)
    if not ok then
        Diagnostics.log("AutoCook", "ERROR", "start exception=" .. tostring(result))
        if active then stop(active, "exception", nil) end
        return false
    end
    return result == true
end

function Preparation.update(player)
    local session = active
    if not session or player ~= session.player then return end
    local ok, err = pcall(function()
        if not validReady(session) then stop(session, "not-ready", nil); return end
        local pending = Transfers.isPending(player, session.action)
        if pending == true then return end
        if pending == nil then stop(session, "pending-unknown", pending); return end
        if not session.success then stop(session, "not-success", pending); return end
        if not Transfers.isIdle(player) then stop(session, "not-idle", pending); return end
        if session.phase == "ingredientReturn" then
            local result = session.action.baseItem
            if not Inventory.containsDirect(session.root, result) then stop(session, "result-outside-root", pending); return end
            session.base = result
        end
        if not advance(session) then stop(session, session.failure or "advance-failed", pending) end
    end)
    if not ok then
        Diagnostics.log("AutoCook", "ERROR", "update exception phase=" .. tostring(session.phase) .. " error=" .. tostring(err))
        stop(session, "exception", nil)
    end
end

function Preparation.cancel(player)
    if active and active.player == player then stop(active, "cancel", nil) end
end

function Preparation.reset()
    if active then stop(active, "reset", nil) end
end

return Preparation
