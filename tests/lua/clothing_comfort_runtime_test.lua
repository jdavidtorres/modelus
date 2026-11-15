local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end
local function equal(actual, expected, message)
    expect(actual == expected, message .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end
local function near(actual, expected, message)
    expect(math.abs(actual - expected) <= 1e-6, message .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
end

local float32 = {
    ["0.0500000007"] = 0.05000000074505806,
    ["0.100000001"] = 0.10000000149011612,
    ["1.40129846e-45"] = 1.401298464324817e-45
}
local function fixture(options)
    options = options or {}
    local callbacks = {}
    for _, name in ipairs({"OnPlayerUpdate", "OnClothingUpdated", "OnGameStart",
            "OnCreatePlayer", "LevelPerk", "OnPlayerDeath", "OnMainMenuEnter"}) do
        local event = {}
        function event.Add(fn) event[#event + 1] = fn end
        callbacks[name] = event
    end
    local outputs, outputFactors, sandbox = {}, {}, {DiscomfortFactor=options.factor or 0.8}
    local option = {value=options.factor or 0.8, writes=0, failRestore=0, brokenReadback=0, rejectOne=0}
    function option:getValue() return self.value end
    function option:setValue(value)
        self.writes = self.writes + 1
        if value == 1 and self.rejectOne > 0 then
            self.rejectOne = self.rejectOne - 1
            return
        end
        if value ~= 1 and self.failRestore > 0 then
            self.failRestore = self.failRestore - 1
            self.value = 1
            error("injected option restore failure")
        end
        self.value = value
        if value ~= 1 and self.brokenReadback > 0 then
            self.brokenReadback = self.brokenReadback - 1
            self.value = value + 0.01
        end
    end
    local current, scans, module, firstWriteSnapshotCounts
    local registry = {}
    function registry:size() return #registry end
    function registry:get(index) return registry[index + 1] end
    local function script(name, kind, raw, config)
        config = config or {}
        local entry = {name=name, kind=kind, value=raw, writes={}, instances=0}
        entry.writeFactors, entry.getterFactors = {}, {}
        function entry:getFullName() return self.name end
        function entry:isItemType(token) return self.kind == token end
        function entry:getDiscomfortModifier()
            if config.getterFail and config.getterFail > 0 then
                config.getterFail = config.getterFail - 1
                if config.nested then module.refresh(current) end
                error("injected getter failure")
            end
            if config.nested then module.refresh(current) end
            local factor = option.value
            self.getterFactors[#self.getterFactors + 1] = factor
            self.getterCount = (self.getterCount or 0) + 1
            if factor <= 0 or self.value <= 0 then return 0 end
            return self.value * factor
        end
        function entry:raw() return self.value end
        function entry:DoParam(key, value)
            equal(key, "DiscomfortModifier", "only discomfort attribute is changed")
            self.writes[#self.writes + 1] = value
            self.writeFactors[#self.writeFactors + 1] = option.value
            if not firstWriteSnapshotCounts then
                firstWriteSnapshotCounts = {}
                for index, item in ipairs(registry) do
                    firstWriteSnapshotCounts[index] = item.getterCount or 0
                end
            end
            self.getterCountsAtWrite = self.getterCountsAtWrite or {}
            self.getterCountsAtWrite[#self.getterCountsAtWrite + 1] = self.getterCount or 0
            if value == "0" then
                self.value = 0
                if config.applyFail and config.applyFail > 0 then
                    config.applyFail = config.applyFail - 1
                    error("injected apply failure")
                end
            else
                if config.restoreFail and config.restoreFail > 0 then
                    config.restoreFail = config.restoreFail - 1
                    error("injected restore failure")
                end
                if config.restoreMismatch and config.restoreMismatch > 0 then
                    config.restoreMismatch = config.restoreMismatch - 1
                    self.value = (float32[value] or tonumber(value)) + 0.01
                else
                    self.value = float32[value] or tonumber(value)
                end
            end
        end
        registry[#registry + 1] = entry
        return entry, config
    end
    local function newPlayer(number, nimble, strength)
        local player = {
            number=number or 0, nimble=nimble or 0, strength=strength or 0,
            dead=false, refreshes=0, worn={}, desensitized=false, history={discomfort=60, stress=20}
        }
        function player:getPlayerNum() return self.number end
        function player:isDead() return self.dead end
        function player:getPerkLevel(perk)
            if perk == "Nimble" then return self.nimble end
            return self.strength
        end
        function player:updateDiscomfortModifiers()
            self.refreshes = self.refreshes + 1
            if options.reentrant then module.refresh(self) end
            if options.cacheFail and options.cacheFail > 0 then
                options.cacheFail = options.cacheFail - 1
                error("injected native cache refresh failure")
            end
            self.cache = self.desensitized and 0 or self:modeledCache()
            if options.onCache then options.onCache(self) end
        end
        function player:modeledCache()
            local sum = 0
            for _, worn in ipairs(self.worn) do
                if worn.kind == "CONTAINER" then sum = sum + worn.script:raw()
                else sum = sum + worn.script:getDiscomfortModifier() end
            end
            return math.max(0, sum)
        end
        function player:addWorn(scriptObject, kind)
            self.worn[#self.worn + 1] = {script=scriptObject, kind=kind or scriptObject.kind}
        end
        return player
    end
    local function fire(name, ...)
        for _, callback in ipairs(callbacks[name]) do callback(...) end
    end
    local env = {
        Events=callbacks,
        ItemType={CLOTHING="CLOTHING", ALARM_CLOCK_CLOTHING="ALARM_CLOCK_CLOTHING"},
        Perks={Nimble="Nimble", Strength="Strength"},
        isClient=function() return options.client == true end,
        isServer=function() return options.server == true end,
        getSpecificPlayer=function(index) return index == 0 and current or nil end,
        getAllItems=function()
            scans = (scans or 0) + 1
            if options.missingRegistry then return nil end
            return registry
        end,
        getSandboxOptions=function()
            return {getOptionByName=function(_, key)
                equal(key, "DiscomfortFactor", "reads only the native discomfort option")
                return option
            end}
        end,
        SandboxVars={DiscomfortFactor=sandbox.DiscomfortFactor},
        getBodyDamage=function() error("forbidden production history API") end,
        getMoodles=function() error("forbidden production moodle API") end,
        print=function(message)
            outputs[#outputs + 1] = tostring(message)
            outputFactors[#outputFactors + 1] = option.value
        end,
        ipairs=ipairs, pairs=pairs, type=type, tostring=tostring, tonumber=tonumber,
        string=string, math=math, pcall=pcall, error=error, setmetatable=setmetatable,
        select=select, table=table
    }
    setmetatable(env, {__index=_G})
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/clothing-comfort/ClothingComfort.lua"))
    setfenv(chunk, env)
    module = chunk()
    return {
        callbacks=callbacks, fire=fire, option=option, sandbox=sandbox, outputs=outputs,
        outputFactors=outputFactors,
        script=script, player=newPlayer, registry=registry, current=function(value)
            if value ~= nil then current = value end
            return current
        end,
        module=function() return module end, scans=function() return scans or 0 end,
        firstWriteSnapshotCounts=function() return firstWriteSnapshotCounts end
    }
end
local function qualify(f, player)
    f.current(player)
    f.module().refresh(player)
end
local function lose(f, player)
    player.strength = 4
    f.module().refresh(player)
end

local function test_threshold_matrix()
    for _, levels in ipairs({{4,4,false},{4,5,false},{5,4,false},{5,5,true},{10,10,true}}) do
        local f = fixture()
        local coat = f.script("Base.Coat", "CLOTHING", 0.5)
        local player = f.player(0, levels[1], levels[2])
        player:addWorn(coat)
        f.current(player)
        f.module().refresh(player)
        local cache = player.cache or player:modeledCache()
        near(cache, levels[3] and 0 or 0.4, "threshold matrix cache")
        equal(coat:raw(), levels[3] and 0 or 0.5, "threshold matrix source")
    end
end

local function test_event_registration_and_diagnostics_outside_option_transaction()
    local f = fixture()
    for _, name in ipairs({"OnPlayerUpdate", "OnClothingUpdated", "OnGameStart",
            "OnCreatePlayer", "LevelPerk", "OnPlayerDeath", "OnMainMenuEnter"}) do
        equal(#f.callbacks[name], 1, name .. " registers exactly once")
    end
    local _, config = f.script("Base.ThrowDuringRead", "CLOTHING", 0.5, {getterFail=1})
    local player = f.player(0, 5, 5)
    qualify(f, player)
    for _, value in ipairs(f.outputFactors) do
        equal(value, 0.8, "diagnostic is emitted after option transaction")
    end
end

local function test_type_filter_and_shared_effects()
    local f = fixture()
    local coat = f.script("Base.Coat", "CLOTHING", 0.5)
    local alarm = f.script("Base.Alarm", "ALARM_CLOCK_CLOTHING", 0.25)
    local container = f.script("Base.Rig", "CONTAINER", 0.05)
    local clock = f.script("Base.Clock", "ALARM_CLOCK", 0.2)
    local normal = f.script("Base.Normal", "NORMAL", 0.2)
    local zero = f.script("Base.Zero", "CLOTHING", 0)
    local negative = f.script("Base.Negative", "CLOTHING", -0.1)
    local player = f.player(0, 5, 5)
    player:addWorn(coat)
    player:addWorn(alarm)
    qualify(f, player)
    equal(coat:raw(), 0, "clothing source masked")
    equal(alarm:raw(), 0, "alarm-clock clothing source masked")
    equal(container:raw(), 0.05, "container remains unchanged")
    equal(clock:raw(), 0.2, "alarm clock remains unchanged")
    equal(normal:raw(), 0.2, "normal item remains unchanged")
    equal(zero:raw(), 0, "zero remains unchanged")
    equal(negative:raw(), -0.1, "negative remains unchanged")
    near(coat:getDiscomfortModifier(), 0, "same-type instance shares mask")
    local npc = f.player(1, 0, 0)
    npc:addWorn(coat)
    npc:updateDiscomfortModifiers()
    near(npc.cache, 0, "NPC native recalculation observes shared definition")
    lose(f, player)
    equal(coat:raw(), 0.5, "shared source restored")
end

local function test_container_preserved()
    local f = fixture({factor=0.8})
    local coat = f.script("Base.Coat", "CLOTHING", 0.5)
    local rig = f.script("Base.Bag_ChestRig_Tarp", "CONTAINER", 0.05)
    local player = f.player(0, 5, 5)
    player:addWorn(coat)
    player:addWorn(rig, "CONTAINER")
    qualify(f, player)
    near(player.cache, 0.05, "qualified container-only contribution")
    lose(f, player)
    near(player.cache, 0.45, "unqualified garment and container contributions")
end

local function test_snapshot_factor_and_exact_restore()
    local values = {0.5, float32["0.0500000007"], float32["0.100000001"], float32["1.40129846e-45"]}
    for _, factor in ipairs({0, 0.7, 1, 2}) do
        local f = fixture({factor=factor})
        local entries = {}
        for index, raw in ipairs(values) do
            entries[index] = f.script("Base.Float" .. index, "CLOTHING", raw)
        end
        local player = f.player(0, 5, 5)
        qualify(f, player)
        equal(f.option.value, factor, "factor restored after factor-1 snapshot")
        for index, reads in ipairs(f.firstWriteSnapshotCounts()) do
            equal(reads, 1, "every script snapshot completes before first definition write")
        end
        for _, entry in ipairs(entries) do equal(entry:raw(), 0, "positive binary32 source masked") end
    for _, entry in ipairs(entries) do
        equal(entry.getterFactors[1], 1, "raw snapshot getter runs at factor one")
        equal(entry.writeFactors[1], factor, "definition writes happen after factor restoration")
        end
        lose(f, player)
        for _, entry in ipairs(entries) do
            local literals = {}
            for _, value in ipairs(entry.writes) do if value ~= "0" then literals[#literals + 1] = value end end
            equal(literals[1], string.format("%.9g", values[tonumber(entry.name:match("Float(%d+)"))]),
                "restore literal uses nine significant digits")
            equal(entry.writeFactors[#entry.writeFactors], factor, "restoration write happens at original factor")
        end
        for index, entry in ipairs(entries) do equal(entry:raw(), values[index], "binary32 source restored exactly") end
        equal(f.option.value, factor, "factor preserved through exact restore")
        equal(f.sandbox.DiscomfortFactor, factor, "SandboxVars remains unchanged")
    end
    local f = fixture({factor=0.7})
    local coat = f.script("Base.ChangeFactor", "CLOTHING", 0.5)
    local player = f.player(0, 5, 5)
    qualify(f, player)
    f.option.value = 2
    f.sandbox.DiscomfortFactor = 2
    lose(f, player)
    equal(coat:raw(), 0.5, "active snapshot remains original after factor change")
    equal(f.option.value, 2, "cleanup does not overwrite current native factor")
end

local function test_no_resnapshot_while_active()
    local f = fixture()
    local coat = f.script("Base.Coat", "CLOTHING", 0.5)
    local player = f.player(0, 5, 5)
    qualify(f, player)
    local initialScans, initialWrites = f.scans(), #coat.writes
    for _ = 1, 10 do f.module().refresh(player) end
    equal(f.scans(), initialScans, "active updates do not rescan definitions")
    equal(#coat.writes, initialWrites, "active updates do not rewrite definitions")
    equal(coat:raw(), 0, "original ledger does not become masked zero")
    local empty = fixture()
    empty.script("Base.Zero", "CLOTHING", 0)
    local noSources = empty.player(0, 5, 5)
    qualify(empty, noSources)
    local scans = empty.scans()
    for _ = 1, 5 do empty.module().refresh(noSources) end
    equal(empty.scans(), scans, "empty ledger does not trigger repeated scans")
end

local function test_same_frame_native_rebuild()
    local f = fixture()
    local coat = f.script("Base.UnwornCoat", "CLOTHING", 0.5)
    local player = f.player(0, 5, 5)
    qualify(f, player)
    local consumption = {}
    local function nativeRebuild()
        player:addWorn(coat)
        player:updateDiscomfortModifiers()
        consumption[#consumption + 1] = player.cache
    end
    f.fire("OnPlayerUpdate", player)
    f.fire("OnClothingUpdated", player)
    nativeRebuild() -- timed action completion and synchronous native resetModel
    nativeRebuild() -- repair/hair action with no later Lua callback
    for _, value in ipairs(consumption) do near(value, 0, "same-frame native source remains masked") end
    local sameTypeInstance = {getDiscomfortModifier=function() return coat:getDiscomfortModifier() end}
    near(sameTypeInstance:getDiscomfortModifier(), 0, "new same-type instance remains masked")
end

local function test_history_external_causes_and_native_trait()
    local f = fixture({factor=0.8})
    local coat = f.script("Base.Coat", "CLOTHING", 0.5)
    local rig = f.script("Base.Rig", "CONTAINER", 0.05)
    local player = f.player(0, 5, 5)
    player:addWorn(coat)
    player:addWorn(rig, "CONTAINER")
    qualify(f, player)
    equal(player.history.discomfort, 60, "discomfort history unchanged")
    equal(player.history.stress, 20, "stress history unchanged")
    near(player.cache + 0.3, 0.35, "external cause remains outside equipment source")
    local target = (player.cache + 0.3) * 100
    near(target, 35, "semantic native target includes external cause")
    player.desensitized = true
    player:updateDiscomfortModifiers()
    equal(player.cache, 0, "DESENSITIZED native shortcut is preserved")
    local empty = f.player(0, 5, 5)
    empty:updateDiscomfortModifiers()
    equal(empty.cache, 0, "empty equipment remains zero")
end

local function test_eligibility_and_equipment_transitions()
    local f = fixture()
    local coat = f.script("Base.Coat", "CLOTHING", 0.5)
    local player = f.player(0, 5, 4)
    player:addWorn(coat)
    qualify(f, player)
    equal(coat:raw(), 0.5, "5/4 remains unqualified")
    player.strength = 5
    f.fire("LevelPerk", player, "Strength", 999, true)
    equal(coat:raw(), 0, "perk event uses actual current level")
    player:addWorn(coat)
    f.module().refresh(player)
    equal(coat:raw(), 0, "equipment changes do not resnapshot or unmask")
    player.strength = 4
    f.module().refresh(player)
    equal(coat:raw(), 0.5, "update detects perk loss")
    f.fire("LevelPerk", player, "Nimble", 6, false)
    equal(coat:raw(), 0.5, "irrelevant perk event does not activate")
end

local function test_player_death_and_menu()
    local f = fixture()
    local coat = f.script("Base.Coat", "CLOTHING", 0.5)
    local first = f.player(0, 5, 5)
    first:addWorn(coat)
    qualify(f, first)
    local second = f.player(0, 4, 4)
    f.current(second)
    f.module().refresh(second)
    equal(coat:raw(), 0.5, "replacement restores shared definitions before adopting player")
    equal(first.cache, 0.4, "replacement refreshes old player's native cache")
    second.nimble, second.strength = 5, 5
    f.module().refresh(second)
    equal(coat:raw(), 0, "current replacement may activate when eligible")
    second.dead = true
    f.module().refresh(second)
    equal(coat:raw(), 0.5, "death restores definitions")
    equal(second.history.discomfort, 60, "death cleanup preserves history")
    local third = f.player(0, 5, 5)
    qualify(f, third)
    f.fire("OnMainMenuEnter")
    equal(coat:raw(), 0.5, "main menu cleanup restores definitions")
    equal(third.history.stress, 20, "menu cleanup preserves history")
    f.fire("OnPlayerDeath", third)
    equal(coat:raw(), 0.5, "unqualified player death is harmless")
end

local function test_registry_reload()
    local f = fixture()
    local old = f.script("Base.SameName", "CLOTHING", 0.5)
    local player = f.player(0, 5, 5)
    qualify(f, player)
    f.registry[1] = f.script("Base.SameName", "CLOTHING", 0.25)
    local replacementDefinition = f.registry[2]
    f.fire("OnMainMenuEnter")
    equal(old:raw(), 0.5, "menu cleanup restores original script reference")
    equal(replacementDefinition:raw(), 0.25, "old ledger never writes new same-name object")
    f.current(player)
    f.fire("OnGameStart")
    equal(replacementDefinition:raw(), 0, "new game snapshots fresh registry")
    lose(f, player)
    equal(replacementDefinition:raw(), 0.25, "fresh registry value is restored")
end

local function test_getter_failure_restores_option()
    local f = fixture()
    local config
    local coat
    coat, config = f.script("Base.Throwing", "CLOTHING", 0.5, {getterFail=1})
    local player = f.player(0, 5, 5)
    qualify(f, player)
    equal(f.option.value, 0.8, "option restored after getter failure")
    equal(#coat.writes, 0, "snapshot failure happens before definition writes")
    equal(coat:raw(), 0.5, "getter failure leaves source unchanged")
    f.module().refresh(player)
    equal(coat:raw(), 0.5, "snapshot failure suspends masking until new game")
    f.fire("OnGameStart")
    equal(coat:raw(), 0, "clean game start clears suspension")
end

local function test_apply_failure_rolls_back_every_original()
    local f = fixture()
    local first = f.script("Base.First", "CLOTHING", 0.5)
    local second, config = f.script("Base.Second", "CLOTHING", 0.25, {applyFail=1})
    local player = f.player(0, 5, 5)
    player:addWorn(first)
    qualify(f, player)
    equal(first:raw(), 0.5, "earlier successful write rolled back")
    equal(second:raw(), 0.25, "throwing write's original is also restored")
    near(player.cache, 0.4, "rollback refreshes unmasked player cache")
    equal(f.option.value, 0.8, "option remains restored after apply rollback")
    f.module().refresh(player)
    equal(first:raw(), 0.5, "failed apply suspends reapplication")
end

local function test_restore_failure_retains_ledger_and_retries()
    local f = fixture()
    local first = f.script("Base.First", "CLOTHING", 0.5)
    local second = f.script("Base.Second", "CLOTHING", 0.25, {restoreFail=1})
    local player = f.player(0, 5, 5)
    qualify(f, player)
    lose(f, player)
    equal(first:raw(), 0.5, "restore attempts all ledger rows despite one throwing")
    equal(second:raw(), 0, "failed source remains masked until retry")
    local before = #first.writes
    f.module().refresh(player)
    equal(second:raw(), 0.25, "next callback retries original literals")
    equal(first:raw(), 0.5, "retry preserves already-restored value")
    expect(#first.writes > before, "retry writes retained ledger entries")
    f.module().refresh(player)
    equal(first:raw(), 0.5, "suspended session does not resnapshot or reactivate")
    local restoreDiagnostics = 0
    for _, message in ipairs(f.outputs) do if message:find("restore failed", 1, true) then restoreDiagnostics = restoreDiagnostics + 1 end end
    equal(restoreDiagnostics, 1, "restore diagnostics are stage-bounded")
    local unresolved = fixture()
    local blocked = unresolved.script("Base.Blocked", "CLOTHING", 0.5, {restoreFail=2})
    local blockedPlayer = unresolved.player(0, 5, 5)
    qualify(unresolved, blockedPlayer)
    lose(unresolved, blockedPlayer)
    expect(not unresolved.module().reset(), "reset refuses unresolved definition restoration")
    equal(blocked:raw(), 0, "failed cleanup retains the still-masked source")
    unresolved.module().refresh(blockedPlayer)
    equal(blocked:raw(), 0.5, "later callback completes retained definition restoration")
    local mismatch = fixture()
    local mismatchClothing = mismatch.script("Base.Mismatch", "CLOTHING", 0.5, {restoreMismatch=1})
    local mismatchPlayer = mismatch.player(0, 5, 5)
    qualify(mismatch, mismatchPlayer)
    lose(mismatch, mismatchPlayer)
    expect(mismatchClothing:raw() ~= 0.5, "mismatched raw readback prevents ledger clearing")
    mismatch.module().refresh(mismatchPlayer)
    equal(mismatchClothing:raw(), 0.5, "mismatched restoration retries retained original")
end

local function test_cache_failure_and_reentrancy()
    local f = fixture({cacheFail=1, reentrant=true})
    local coat, config = f.script("Base.Reentrant", "CLOTHING", 0.5, {nested=true})
    local player = f.player(0, 5, 5)
    qualify(f, player)
    equal(coat:raw(), 0.5, "cache failure rolls back sources")
    f.module().refresh(player)
    equal(coat:raw(), 0.5, "cache failure suspends reapplication")
    local nested = fixture()
    local other, nestedConfig = nested.script("Base.Nested", "CLOTHING", 0.5, {nested=true})
    local actor = nested.player(0, 5, 5)
    qualify(nested, actor)
    equal(other:raw(), 0, "reentrant refresh during getter cannot replace mask ledger")
    equal(nested.option.value, 0.8, "reentrancy preserves option snapshot")
end

local function test_session_suspension()
    local f = fixture()
    local coat, config = f.script("Base.Recover", "CLOTHING", 0.5, {restoreFail=1})
    local first = f.player(0, 5, 5)
    qualify(f, first)
    lose(f, first)
    local replacement = f.player(0, 5, 5)
    f.current(replacement)
    f.module().refresh(replacement)
    equal(coat:raw(), 0.5, "replacement callback retries unresolved restoration")
    f.module().refresh(replacement)
    equal(coat:raw(), 0.5, "replacement does not clear suspension")
    f.fire("OnGameStart")
    equal(coat:raw(), 0, "clean game start clears session suspension")
end

local function test_option_restore_failure_blocks_activation()
    local f = fixture()
    local coat = f.script("Base.OptionFailure", "CLOTHING", 0.5)
    local player = f.player(0, 5, 5)
    f.option.failRestore = 2
    qualify(f, player)
    equal(coat:raw(), 0.5, "option readback failure prevents source writes")
    expect(f.option.value ~= 0.8, "fixture confirms unresolved option snapshot")
    expect(not f.module().reset(), "reset refuses unresolved option restoration")
    f.module().refresh(player)
    equal(coat:raw(), 0.5, "pending option snapshot is retried before activation")
    equal(f.option.value, 0.8, "later callback recovers exact option value")
    f.fire("OnGameStart")
    equal(coat:raw(), 0, "clean session can activate after option recovery")
    local mismatch = fixture()
    local mismatchSource = mismatch.script("Base.OptionReadback", "CLOTHING", 0.5)
    local mismatchPlayer = mismatch.player(0, 5, 5)
    mismatch.option.brokenReadback = 1
    qualify(mismatch, mismatchPlayer)
    equal(mismatchSource:raw(), 0.5, "option readback mismatch prevents source masking")
    expect(mismatch.option.value ~= 0.8, "option readback mismatch retains recovery snapshot")
    mismatch.module().refresh(mismatchPlayer)
    equal(mismatch.option.value, 0.8, "later callback restores mismatched option snapshot")
    equal(mismatchSource:raw(), 0.5, "suspended feature does not mask after option recovery")
end

local function test_factor_one_silent_rejection_fails_closed()
    local f = fixture({factor=0.8})
    local coat = f.script("Base.SilentOption", "CLOTHING", 0.5)
    local player = f.player(0, 5, 5)
    f.option.rejectOne = 1
    qualify(f, player)
    equal(f.option.value, 0.8, "silent factor-one rejection still restores original factor")
    equal(#coat.getterFactors, 0, "no source getter runs unless factor-one readback succeeds")
    equal(#coat.writes, 0, "factor-one readback failure performs no definition writes")
    equal(coat:raw(), 0.5, "factor-one readback failure preserves raw source")
    expect(#f.outputs > 0, "factor-one mismatch is reported after restoring the option")
    for _, factor in ipairs(f.outputFactors) do
        equal(factor, 0.8, "factor-one failure diagnostic is outside the transaction")
    end
    f.module().refresh(player)
    equal(coat:raw(), 0.5, "factor-one failure suspends activation for the session")
end

local function test_nonfinite_and_invalid_actors_fail_closed()
    for _, options in ipairs({{client=true}, {server=true}}) do
        local f = fixture(options)
        local coat = f.script("Base.Invalid", "CLOTHING", 0.5)
        local player = f.player(0, 5, 5)
        qualify(f, player)
        equal(coat:raw(), 0.5, "client/server callbacks do not activate")
    end
    local f = fixture()
    local npcClothing = f.script("Base.Npc", "CLOTHING", 0.5)
    local npc = f.player(1, 5, 5)
    f.current(npc)
    f.module().refresh(npc)
    equal(npcClothing:raw(), 0.5, "player one cannot activate")
    local invalid = f.player(0, 5, 5)
    f.current(invalid)
    f.fire("OnCreatePlayer", 1, invalid)
    equal(npcClothing:raw(), 0.5, "nonprimary create-player event is ignored")
    f.fire("OnCreatePlayer", 0, invalid)
    f.module().refresh(invalid)
    invalid.dead = true
    f.module().refresh(invalid)
    equal(npcClothing:raw(), 0.5, "dead local player cannot activate")
    local nonfinite = fixture()
    local bad = nonfinite.script("Base.NaN", "CLOTHING", 0/0)
    local actor = nonfinite.player(0, 5, 5)
    qualify(nonfinite, actor)
    equal(bad:raw() ~= 0, true, "nonfinite getter fails closed")
    equal(#bad.writes, 0, "nonfinite source causes no definition writes")
    local missing = fixture({missingRegistry=true})
    local missingSource = missing.script("Base.Missing", "CLOTHING", 0.5)
    local missingPlayer = missing.player(0, 5, 5)
    qualify(missing, missingPlayer)
    equal(missingSource:raw(), 0.5, "missing registry fails closed")
    equal(#missingSource.writes, 0, "missing registry does not write any definition")
    local stale = f.player(0, 5, 5)
    local valid = fixture()
    local trackedSource = valid.script("Base.Tracked", "CLOTHING", 0.5)
    local tracked = valid.player(0, 5, 5)
    qualify(valid, tracked)
    valid.fire("OnPlayerUpdate", stale)
    equal(trackedSource:raw(), 0, "stale player update cannot replace local tracked state")
end

local tests = {
    test_threshold_matrix,
    test_event_registration_and_diagnostics_outside_option_transaction,
    test_type_filter_and_shared_effects,
    test_container_preserved,
    test_snapshot_factor_and_exact_restore,
    test_no_resnapshot_while_active,
    test_same_frame_native_rebuild,
    test_history_external_causes_and_native_trait,
    test_eligibility_and_equipment_transitions,
    test_player_death_and_menu,
    test_registry_reload,
    test_getter_failure_restores_option,
    test_apply_failure_rolls_back_every_original,
    test_restore_failure_retains_ledger_and_retries,
    test_cache_failure_and_reentrancy,
    test_session_suspension,
    test_option_restore_failure_blocks_activation,
    test_factor_one_silent_rejection_fails_closed,
    test_nonfinite_and_invalid_actors_fail_closed
}
for _, test in ipairs(tests) do test() end
return assertions
