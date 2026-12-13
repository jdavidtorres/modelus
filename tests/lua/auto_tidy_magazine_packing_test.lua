local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local setChunkEnvironment = setfenv or function(chunk, environment)
    for index = 1, math.huge do
        local name = debug.getupvalue(chunk, index)
        if not name then break end
        if name == "_ENV" then debug.upvaluejoin(chunk, index, (function()
            return function() return environment end
        end)(), 1); break end
    end
    return chunk
end

local function testRecoveredFirearmPackingHelper()
    local assertionsBefore = assertions
    local magazine, ammoA, ammoB, ammoC = {}, {}, {}, {}
    local items = { magazine, ammoA, ammoB, ammoC }
    local root = {
        getItemCountRecurse=function() return 3 end,
        getSomeTypeRecurse=function() return { ammoA, ammoB, ammoC } end,
    }
    local ammoType = { getItemKey=function() return "Base.Bullets9mm" end }
    function magazine:getFullType() return "Base.Magazine9mm" end
    function magazine:getAmmoType() return ammoType end
    function magazine:getMaxAmmo() return 5 end
    function magazine:getCurrentAmmoCount() return 2 end
    local weapon = {
        getMagazineType=function() return "Base.Magazine9mm" end,
        isRanged=function() return true end,
        getAmmoType=function() return ammoType end,
    }
    local player = {
        getPrimaryHandItem=function() return weapon end,
        getInventory=function() return root end,
    }
    local origins = {
        { item=magazine, container=root },
        { item=ammoA, container=root },
        { item=ammoB, container=root },
        { item=ammoC, container=root },
    }
    local byItem = { [magazine]=origins[1], [ammoA]=origins[2], [ammoB]=origins[3], [ammoC]=origins[4] }
    local inventory = {
        root=function(value) return value == player and root end,
        carriedItemOrigins=function() return origins, byItem end,
        containsDirect=function(container, item)
            if container ~= root then return false end
            for _, value in ipairs(items) do if value == item then return true end end
            return false
        end,
    }
    local queue = {}
    local transfers = {
        newGuardedBatch=function() return nil end,
        enqueue=function(action, predicate)
            if predicate() then queue[#queue + 1] = action; return true, nil end
            return false, nil
        end,
        isPending=function(_, action)
            for _, value in ipairs(queue) do if value == action then return true end end
            return false
        end,
    }
    local env = {
        require=function(name)
            if name == "modelus-core/Inventory" then return inventory end
            if name == "modelus-core/InventoryTransfers" then return transfers end
            if name == "modelus-core/Lists" then return { values=function(value) return value end } end
            error("unexpected FirearmReloading require " .. tostring(name))
        end,
        instanceof=function(value, class) return value == weapon and class == "HandWeapon" end,
        ISLoadBulletsInMagazine={
            new=function(_, character, target, count)
                local action = { character=character, magazine=target, count=count }
                function action:start() self.started=true end
                function action:isValid() return true end
                function action:update() self.updated=true end
                function action:isLoadFinished() return false end
                function action:forceComplete() self.completed=true end
                return action
            end,
        },
    }
    setmetatable(env, { __index=_G })
    env.__MODELUS_CORE_LOADER_INSTALLED = true
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/modelus-core/FirearmReloading.lua"))
    setChunkEnvironment(chunk, env)
    local firearms = chunk()
    local candidate = firearms.findPackCandidate(player, weapon)
    expect(candidate and candidate.magazine == magazine and candidate.count == 3
        and candidate.initial == 2 and candidate.deficit == 3 and candidate.origin == root,
        "recovered native packing helper selects the carried matching magazine and available round count")
    local action, actions = firearms.queueMagazinePack(player, candidate, function() return true end)
    expect(action and #actions == 1 and queue[1] == action and action.count == 3,
        "recovered packing helper queues the native magazine action under its continuation guard")
    action:start()
    expect(action.started and action:isValid() and not action:isLoadFinished(),
        "queued native magazine action validates and starts against its captured ammo count")
    return assertions - assertionsBefore
end

local function scenario()
    local player, weapon, magazine = {}, {}, {}
    local candidate = { weapon=weapon, magazine=magazine, initial=2, count=3, origin={} }
    local permitted, queueAllowed, seated, clear = true, true, true, true
    local localPlayerChecks, eligibilityChecks = 0, 0
    local queueCalls, packCalls = 0, 0
    local queuedAction, packedActions
    local inventory = {
        isLocalSinglePlayer=function(value) localPlayerChecks=localPlayerChecks+1; return value == player end,
        carriedItemOrigins=function()
            return {}, { [magazine]={ item=magazine, container=candidate.origin } }
        end,
    }
    local transfers = { isPending=function(_, action)
        return action == queuedAction and true or false
    end }
    local restWork = { canStart=function() return seated end }
    local firearms = {
        getPrimaryRanged=function(value) return value == player and weapon end,
        findPackCandidate=function(value, currentWeapon)
            return value == player and currentWeapon == weapon and candidate or nil
        end,
        queueMagazinePack=function(value, valueCandidate, mayContinue)
            packCalls = packCalls + 1
            if not queueAllowed then return nil, {} end
            queuedAction = {}
            packedActions = { queuedAction }
            expect(mayContinue(), "packing operation remains guarded by its active runtime transaction")
            return queuedAction, packedActions
        end,
    }
    local runtime = { transactions={} }
    runtime.withOperation = function(value, _, _, _, callback)
        queueCalls = queueCalls + 1
        local transaction = { state="active", canRestoreWhileSeated=function() return true end }
        runtime.transactions[value], runtime.context = transaction, transaction
        callback()
        runtime.context = nil
        if not queueAllowed then
            transaction.state = "finished"
            runtime.transactions[value] = nil
        end
    end
    local environment = {
        require=function(name)
            if name == "modelus-core/RestWork" then return restWork end
            if name == "modelus-core/Inventory" then return inventory end
            if name == "modelus-core/InventoryTransfers" then return transfers end
            if name == "modelus-core/FirearmReloading" then return firearms end
            if name == "TimedActions/ISLoadBulletsInMagazine" then return end
            error("unexpected require " .. tostring(name))
        end,
        __MODELUS_CORE_LOADER_INSTALLED=true,
    }
    setmetatable(environment, { __index=_G })
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyMagazinePacking.lua"))
    setChunkEnvironment(chunk, environment)
    local packing = chunk()
    local function update()
        packing.update(player, function() eligibilityChecks=eligibilityChecks+1; return permitted end,
            function() return clear end, runtime)
    end
    local function poll()
        for _ = 1, 30 do update() end
    end
    return {
        player=player, weapon=weapon, magazine=magazine, candidate=candidate,
        packing=packing, runtime=runtime, update=update, poll=poll,
        setEligible=function(value) permitted=value end,
        setQueueAccepted=function(value) queueAllowed=value end,
        setSeated=function(value) seated=value end,
        setContextClear=function(value) clear=value end,
        counts=function() return queueCalls, packCalls end,
        checks=function() return localPlayerChecks, eligibilityChecks, seated end,
        action=function() return queuedAction end,
        actions=function() return packedActions end,
    }
end

local s = scenario()
testRecoveredFirearmPackingHelper()
s.setEligible(false)
s.poll()
expect(s.counts() == 0, "disabled Auto Tidy cannot run magazine packing")
s.setEligible(true)
s.setContextClear(false)
s.poll()
expect(s.counts() == 0, "an active menu/runtime context blocks magazine packing")
s.setContextClear(true)
s.setSeated(false)
s.poll()
expect(s.counts() == 0, "magazine packing requires a seated, idle player")
s.setSeated(true)
for _ = 1, 29 do s.update() end
expect(s.counts() == 0, "magazine packing waits for its thirty-update idle interval")
s.update()
local operations, attempts = s.counts()
expect(operations == 1 and attempts == 1 and s.action() ~= nil,
    "eligible magazine packing is queued in one managed firearm operation (operations="
        .. operations .. ", attempts=" .. attempts .. ", action=" .. tostring(s.action())
        .. ", local-checks=" .. tostring((s.checks()))
        .. ", eligible-checks=" .. tostring(select(2, s.checks())) .. ")")
expect(s.runtime.transactions[s.player] ~= nil and #s.actions() == 1,
    "packing retains its transaction and accepted action for completion tracking")
s.packing.reset(s.player)
expect(s.action() ~= nil, "reset revokes the active packing token without altering the queued action")

local failed = scenario()
failed.setQueueAccepted(false)
failed.poll()
failed.poll()
failed.poll()
local failedOperations, failedAttempts = failed.counts()
expect(failedOperations == 1 and failedAttempts == 1,
    "a failed magazine candidate is not retried on every polling interval")

return assertions
