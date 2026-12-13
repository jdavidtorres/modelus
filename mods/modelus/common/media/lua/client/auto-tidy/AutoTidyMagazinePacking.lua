local RestWork = require "modelus-core/RestWork"
local Inventory = require "modelus-core/Inventory"
local Transfers = require "modelus-core/InventoryTransfers"
local Firearms = require "modelus-core/FirearmReloading"
require "TimedActions/ISLoadBulletsInMagazine"

local Packing = {}
local states = {}

function Packing.reset(player)
    if player then
        local state = states[player]
        if state and state.token then state.token.revoked = true end
        states[player] = nil
    else
        for _, state in pairs(states) do if state.token then state.token.revoked = true end end
        states = {}
    end
end

function Packing.update(player, eligible, contextClear, runtime)
    if not Inventory.isLocalSinglePlayer(player) then return end
    local state = states[player]
    if not state then state = { count=0 }; states[player] = state end
    if state.token then
        state.token.mayContinue()
        local pending = false
        for _, action in ipairs(state.token.actions or {}) do
            if Transfers.isPending(player, action) ~= false then pending = true end
        end
        if pending or runtime.transactions[player] == state.token.transaction then return end
        state.token = nil
    end
    local ok, allowed = pcall(eligible, player)
    local clearOk, clear = pcall(contextClear, player)
    if not ok or allowed ~= true or not clearOk or clear ~= true or not RestWork.canStart(player) then
        state.count = 0
        if not ok or allowed ~= true then state.failed = nil end
        return
    end
    state.count = state.count + 1
    if state.count < 30 then return end
    state.count = 0
    local weapon = Firearms.getPrimaryRanged(player)
    local candidate = weapon and Firearms.findPackCandidate(player, weapon)
    if not candidate then state.failed = nil; return end
    local failed = state.failed
    if failed and failed.magazine == candidate.magazine and failed.initial == candidate.initial
            and failed.count == candidate.count and failed.origin == candidate.origin and failed.weapon == weapon then return end
    if not eligible(player) or not contextClear(player) or not RestWork.canStart(player) then return end
    local token = { actions={}, candidate=candidate }
    state.token = token
    token.mayContinue = function()
        if token.revoked then return false end
        local success, allowedNow = pcall(function()
            local _, carried = Inventory.carriedItemOrigins(player)
            local transaction = token.transaction
            return states[player] == state and state.token == token and eligible(player) == true
                and Firearms.getPrimaryRanged(player) == weapon and carried[candidate.magazine] ~= nil
                and transaction and runtime.transactions[player] == transaction
                and transaction.state ~= "aborted" and transaction.state ~= "finished"
                and not transaction.superseded
        end)
        if not success or not allowedNow then token.revoked = true; return false end
        return true
    end
    local success = pcall(runtime.withOperation, player, "firearm", candidate.magazine, nil, function()
        local transaction = runtime.context
        if not transaction or runtime.transactions[player] ~= transaction
                or type(transaction.canRestoreWhileSeated) ~= "function" then token.revoked = true; return end
        token.transaction = transaction
        local original = transaction.canRestoreWhileSeated
        transaction.canRestoreWhileSeated = function()
            return original() and token.mayContinue()
        end
        local action, actions = Firearms.queueMagazinePack(player, candidate, token.mayContinue)
        token.actions = actions or {}
        if not action then token.revoked = true; state.failed = candidate end
    end)
    if not success or not token.transaction then token.revoked = true; state.failed = candidate end
end

return Packing
