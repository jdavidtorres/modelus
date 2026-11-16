ModelusClothingComfort = ModelusClothingComfort or {}
local Comfort = ModelusClothingComfort

local CoreDiagnostics = require "modelus-core/Diagnostics"
local state = {
    player = nil, active = false, ledger = nil, restorePending = false, busy = false, suspended = false,
    optionSnapshot = nil, diagnostics = {}, session = 0
}
local function diagnostic(stage, err)
    if state.diagnostics[stage] or #state.diagnostics >= 3 then return end
    state.diagnostics[stage] = true
    CoreDiagnostics.writeLine("[Modelus] clothing-comfort " .. stage .. " failed: " .. tostring(err))
end
local Numbers = require "modelus-core/Numbers"
local function finite(value)
    return Numbers.isFinite(value)
end
local function option()
    local opts = getSandboxOptions()
    local value = opts:getOptionByName("DiscomfortFactor")
    local current = value:getValue()
    if not finite(current) or current < 0 or current > 10 then error("invalid DiscomfortFactor") end
    return value, current
end
local function readRaw(entries)
    local setting, original = option()
    local result, readError = {}, nil
    local ok, err = pcall(function()
        if original ~= 1 then setting:setValue(1) end
        if setting:getValue() ~= 1 then error("DiscomfortFactor factor-1 readback mismatch") end
        for i, entry in ipairs(entries) do
            local raw = entry.script:getDiscomfortModifier()
            if not finite(raw) then error("nonfinite discomfort for " .. tostring(entry.fullName)) end
            result[i] = raw
        end
    end)
    if not ok then readError = err end
    local restored, restoreError = pcall(function()
        if original ~= 1 then setting:setValue(original) end
        if setting:getValue() ~= original then error("DiscomfortFactor restore mismatch") end
    end)
    if not restored then state.optionSnapshot = { setting = setting, value = original }; error(restoreError) end
    if readError then error(readError) end
    return result
end
local function retryOption()
    local pending = state.optionSnapshot
    if not pending then return true end
    local ok = pcall(function()
        pending.setting:setValue(pending.value)
        if pending.setting:getValue() ~= pending.value then error("option restore mismatch") end
    end)
    if ok then state.optionSnapshot = nil end
    return ok
end
local function recalculate(player)
    player:updateDiscomfortModifiers()
end
local function restoreDefinitions()
    local ledger = state.ledger
    if not ledger then state.active = false; state.restorePending = false; return true end
    local failed = false
    for _, entry in ipairs(ledger) do
        local ok, err = pcall(function() entry.script:DoParam("DiscomfortModifier", entry.restoreLiteral) end)
        if not ok then failed = true; diagnostic("restore", err) end
    end
    if failed or not retryOption() then state.restorePending = true; return false end
    local values
    local ok, err = pcall(function()
        local scripts = {}
        for _, entry in ipairs(ledger) do scripts[#scripts + 1] = {script=entry.script, fullName=entry.fullName} end
        values = readRaw(scripts)
        for i, entry in ipairs(ledger) do
            if values[i] ~= entry.originalRaw then error("raw restoration mismatch: " .. entry.fullName) end
        end
    end)
    if not ok then diagnostic("restore", err); state.restorePending = true; return false end
    state.ledger, state.active, state.restorePending = nil, false, false
    return true
end
local function eligible(player)
    if isClient() or isServer() or not player or player ~= getSpecificPlayer(0) then return false end
    local ok, result = pcall(function()
        return player:getPlayerNum() == 0 and not player:isDead()
            and player:getPerkLevel(Perks.Nimble) >= 5
            and player:getPerkLevel(Perks.Strength) >= 5
    end)
    return ok and result
end
local function activate(player)
    local list = getAllItems()
    local entries, seen = {}, {}
    for i = 0, list:size() - 1 do
        local script = list:get(i)
        if script and not seen[script] and
                (script:isItemType(ItemType.CLOTHING) or script:isItemType(ItemType.ALARM_CLOCK_CLOTHING)) then
            seen[script] = true
            entries[#entries + 1] = {script=script, fullName=script:getFullName()}
        end
    end
    local values = readRaw(entries)
    local ledger = {}
    for i, raw in ipairs(values) do
        if raw > 0 then
            ledger[#ledger + 1] = {script=entries[i].script, fullName=entries[i].fullName,
                originalRaw=raw, restoreLiteral=string.format("%.9g", raw)}
        end
    end
    state.ledger = ledger
    local ok, err = pcall(function()
        for _, entry in ipairs(ledger) do entry.script:DoParam("DiscomfortModifier", "0") end
        recalculate(player)
    end)
    if not ok then
        diagnostic("apply", err)
        if not restoreDefinitions() then state.restorePending = true; state.suspended = true; return false end
        local refreshed = pcall(recalculate, player)
        state.suspended = true
        if not refreshed then diagnostic("restore", "unmasked cache refresh failed") end
        return false
    end
    state.active, state.player = true, player
    return true
end
function Comfort.reset()
    if state.busy then return false end
    state.busy = true
    local ok, clean = pcall(function()
        if not retryOption() or not restoreDefinitions() then return false end
        if state.player then
            local refreshed = pcall(recalculate, state.player)
            if not refreshed then return false end
        end
        state.player, state.active = nil, false
        return true
    end)
    state.busy = false
    if not ok then diagnostic("restore", clean); return false end
    return clean
end
function Comfort.refresh(player)
    if state.busy then return false end
    state.busy = true
    local ok, result = pcall(function()
        if not retryOption() then state.suspended = true; return false end
        if state.restorePending then
            if not restoreDefinitions() then state.suspended = true; return false end
            state.suspended = true
        end
        local current = getSpecificPlayer(0)
        if state.player and (state.player ~= current or state.player:isDead()) then
            local old = state.player
            if not restoreDefinitions() then state.suspended = true; return false end
            if not pcall(recalculate, old) then state.suspended = true; return false end
            state.player, state.active = nil, false
        end
        if player ~= current or not player or player:getPlayerNum() ~= 0 then return false end
        if state.player and state.player ~= player then return false end
        local qualifies = eligible(player)
        if state.active and qualifies then
            local refreshed, refreshError = pcall(recalculate, player)
            if refreshed then return true end
            diagnostic("apply", refreshError)
            if not restoreDefinitions() then state.suspended = true; return false end
            state.suspended = true
            local cleanRefresh = pcall(recalculate, player)
            if not cleanRefresh then diagnostic("restore", "unmasked cache refresh failed") end
            return false
        end
        if state.active and not qualifies then
            if not restoreDefinitions() then state.suspended = true; return false end
            state.active = false
            return pcall(recalculate, player)
        end
        if state.suspended then return pcall(recalculate, player) end
        if qualifies then return activate(player) end
        return false
    end)
    state.busy = false
    if not ok then diagnostic(state.ledger and "apply" or "snapshot", result); state.suspended = true; return false end
    return result
end
local function onGameStart()
    if not Comfort.reset() then state.suspended = true; return end
    state.suspended, state.diagnostics = false, {}
    Comfort.refresh(getSpecificPlayer(0))
end
local function onCreatePlayer(index, player)
    if index == 0 and player == getSpecificPlayer(0) then Comfort.refresh(player) end
end
local function onLevelPerk(player, perk)
    if perk == Perks.Nimble or perk == Perks.Strength then Comfort.refresh(player) end
end
local function onPlayerDeath(player)
    if player == state.player then Comfort.reset() end
end
Events.OnPlayerUpdate.Add(function(player) Comfort.refresh(player) end)
Events.OnClothingUpdated.Add(function(player) Comfort.refresh(player) end)
Events.OnGameStart.Add(onGameStart)
Events.OnCreatePlayer.Add(onCreatePlayer)
Events.LevelPerk.Add(onLevelPerk)
Events.OnPlayerDeath.Add(onPlayerDeath)
Events.OnMainMenuEnter.Add(function() Comfort.reset() end)
return Comfort
