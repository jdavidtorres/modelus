if ModelusFirearmActionSafety then return ModelusFirearmActionSafety end
local Diagnostics = require "modelus-core/Diagnostics"
local FirearmActionSafety = {}

local function readAmmoStrap(player)
    if not ItemBodyLocation or not ItemBodyLocation.AMMO_STRAP then error("ammo strap location unavailable") end
    return player:getWornItem(ItemBodyLocation.AMMO_STRAP)
end

function FirearmActionSafety.readReloadEquipment(player, weapon)
    local strap = readAmmoStrap(player)
    local magazine = weapon:getMagazineType()
    return strap, magazine
end

function FirearmActionSafety.hasFastReloadGear(player)
    if not ItemTag or not ItemTag.RELOAD_FAST_SHELLS then error("shell tag unavailable") end
    if not ItemTag.RELOAD_FAST_BULLETS then error("bullet tag unavailable") end
    if not ItemTag.RELOAD_FAST_MAGAZINES then error("magazine tag unavailable") end
    local shells = player:hasEquippedTag(ItemTag.RELOAD_FAST_SHELLS)
    assert(type(shells) == "boolean", "equipped tag read unavailable")
    local bullets = player:hasEquippedTag(ItemTag.RELOAD_FAST_BULLETS)
    assert(type(bullets) == "boolean", "equipped tag read unavailable")
    local magazines = player:hasEquippedTag(ItemTag.RELOAD_FAST_MAGAZINES)
    assert(type(magazines) == "boolean", "equipped tag read unavailable")
    local worn = player:hasWornTag(ItemTag.RELOAD_FAST_MAGAZINES)
    assert(type(worn) == "boolean", "worn tag read unavailable")
    return shells or bullets or magazines or worn
end

function FirearmActionSafety.clearFailedStart(character, action, kind)
    character:clearVariable("isLoading")
    character:clearVariable("WeaponReloadType")
    if kind == "reload" then
        action.gun:setJobDelta(0)
    else
        character:clearVariable("isRacking")
        character:clearVariable("isUnloading")
        character:clearVariable("RackAiming")
    end
end

local inspectionTerm
local function booleanRead(value)
    if type(value) ~= "boolean" then error("invalid boolean") end
    return value
end

local function needsMissingStrapFallback(character)
    inspectionTerm = "getPrimaryHandItem"
    local gun = character:getPrimaryHandItem()
    if not gun then return false end
    inspectionTerm = "ItemBodyLocation.AMMO_STRAP"
    if not ItemBodyLocation or not ItemBodyLocation.AMMO_STRAP then error("missing") end
    inspectionTerm = "getWornItem"
    if character:getWornItem(ItemBodyLocation.AMMO_STRAP) then return false end
    inspectionTerm = "ItemTag.RELOAD_FAST_SHELLS"
    if not ItemTag or not ItemTag.RELOAD_FAST_SHELLS then error("missing") end
    inspectionTerm = "hasEquippedTag.RELOAD_FAST_SHELLS"
    local gate = booleanRead(character:hasEquippedTag(ItemTag.RELOAD_FAST_SHELLS))
    if not gate then
        inspectionTerm = "ItemTag.RELOAD_FAST_BULLETS"
        if not ItemTag.RELOAD_FAST_BULLETS then error("missing") end
        inspectionTerm = "hasEquippedTag.RELOAD_FAST_BULLETS"
        gate = booleanRead(character:hasEquippedTag(ItemTag.RELOAD_FAST_BULLETS))
    end
    if not gate then
        inspectionTerm = "ItemTag.RELOAD_FAST_MAGAZINES"
        if not ItemTag.RELOAD_FAST_MAGAZINES then error("missing") end
        inspectionTerm = "hasEquippedTag.RELOAD_FAST_MAGAZINES"
        gate = booleanRead(character:hasEquippedTag(ItemTag.RELOAD_FAST_MAGAZINES))
        if not gate then
            inspectionTerm = "hasWornTag.RELOAD_FAST_MAGAZINES"
            gate = booleanRead(character:hasWornTag(ItemTag.RELOAD_FAST_MAGAZINES))
        end
    end
    if not gate then return false end
    inspectionTerm = "AmmoType.SHOTGUN_SHELLS"
    if not AmmoType or not AmmoType.SHOTGUN_SHELLS then error("missing") end
    inspectionTerm = "getAmmoType"
    if gun:getAmmoType() == AmmoType.SHOTGUN_SHELLS then
        inspectionTerm = "hasEquippedTag.RELOAD_FAST_SHELLS"
        if booleanRead(character:hasEquippedTag(ItemTag.RELOAD_FAST_SHELLS)) then return false end
        inspectionTerm = "hasWornTag.RELOAD_FAST_SHELLS"
        return not booleanRead(character:hasWornTag(ItemTag.RELOAD_FAST_SHELLS))
    end
    inspectionTerm = "getMagazineType"
    if gun:getMagazineType() then return false end
    inspectionTerm = "ItemTag.RELOAD_FAST_BULLETS"
    if not ItemTag.RELOAD_FAST_BULLETS then error("missing") end
    inspectionTerm = "hasEquippedTag.RELOAD_FAST_BULLETS"
    if booleanRead(character:hasEquippedTag(ItemTag.RELOAD_FAST_BULLETS)) then return false end
    inspectionTerm = "hasWornTag.RELOAD_FAST_BULLETS"
    return not booleanRead(character:hasWornTag(ItemTag.RELOAD_FAST_BULLETS))
end

local function setNoBonusReloadSpeed(character, rack)
    inspectionTerm = "Perks.Reloading"
    if not Perks or not Perks.Reloading then error("missing") end
    inspectionTerm = "getPerkLevel"
    local level = character:getPerkLevel(Perks.Reloading)
    if type(level) ~= "number" or level ~= level or level == math.huge or level == -math.huge then error("invalid") end
    local speed = 0.8 + level * (rack and 0.04 or 0.10)
    if not rack then
        inspectionTerm = "MoodleType.PANIC"
        if not MoodleType or not MoodleType.PANIC then error("missing") end
        inspectionTerm = "getMoodles"
        local moodles = character:getMoodles()
        inspectionTerm = "getMoodleLevel"
        local panic = moodles:getMoodleLevel(MoodleType.PANIC)
        if type(panic) ~= "number" or panic ~= panic or panic == math.huge or panic == -math.huge then error("invalid") end
        speed = speed - panic * 0.05
    end
    inspectionTerm = "getVehicle"
    local vehicle = character:getVehicle()
    if vehicle then
        inspectionTerm = "getDriver"
        if vehicle:getDriver() == character then speed = speed * 0.8 end
    end
    inspectionTerm = "setVariable"
    if type(character.setVariable) ~= "function" then error("missing") end
    return speed
end

local function initializeLooseAmmo(action)
    local ammoType = action.gun:getAmmoType()
    if ammoType then
        local key = ammoType:getItemKey()
        local inventory = action.character:getInventory()
        local count = math.min(inventory:getItemCountRecurse(key), action.gun:getMaxAmmo() - action.gun:getCurrentAmmoCount())
        local bullets = inventory:getSomeType(key, count)
        if bullets and not bullets:isEmpty() then
            action.bullets = bullets
            action.ammoCount = count
        end
    end
end

local function hasOwnInitVars(action)
    for key in pairs(action) do
        if key == "initVars" then return true end
    end
    return false
end

local actionDiagnostics = {}
local function actionLog(level, key, message)
    if actionDiagnostics[key] then return end
    actionDiagnostics[key] = true
    Diagnostics.log("FirearmActionSafety", level, message)
end

local function expectedClass(name)
    if name == "ISReloadWeaponAction" then return ISReloadWeaponAction
    elseif name == "ISInsertMagazine" then return ISInsertMagazine
    elseif name == "ISRackFirearm" then return ISRackFirearm
    elseif name == "ISEjectMagazine" then return ISEjectMagazine
    elseif name == "ISLoadBulletsInMagazine" then return ISLoadBulletsInMagazine
    elseif name == "ISUnloadBulletsFromFirearm" then return ISUnloadBulletsFromFirearm
    elseif name == "ISUnloadBulletsFromMagazine" then return ISUnloadBulletsFromMagazine end
end

local function decorateNativeAction(action)
    if type(action) ~= "table" then return end
    local class = getmetatable(action)
    local kind
    if type(ISReloadWeaponAction) == "table" and class == ISReloadWeaponAction then kind = "ISReloadWeaponAction"
    elseif type(ISInsertMagazine) == "table" and class == ISInsertMagazine then kind = "ISInsertMagazine"
    elseif type(ISRackFirearm) == "table" and class == ISRackFirearm then kind = "ISRackFirearm"
    elseif type(ISEjectMagazine) == "table" and class == ISEjectMagazine then kind = "ISEjectMagazine"
    elseif type(ISLoadBulletsInMagazine) == "table" and class == ISLoadBulletsInMagazine then kind = "ISLoadBulletsInMagazine"
    elseif type(ISUnloadBulletsFromFirearm) == "table" and class == ISUnloadBulletsFromFirearm then kind = "ISUnloadBulletsFromFirearm"
    elseif type(ISUnloadBulletsFromMagazine) == "table" and class == ISUnloadBulletsFromMagazine then kind = "ISUnloadBulletsFromMagazine"
    else
        local name = action.Type
        local expected = expectedClass(name)
        local ancestor = class
        while type(ancestor) == "table" do
            for _, className in ipairs({ "ISReloadWeaponAction", "ISInsertMagazine", "ISRackFirearm",
                    "ISEjectMagazine", "ISLoadBulletsInMagazine", "ISUnloadBulletsFromFirearm",
                    "ISUnloadBulletsFromMagazine" }) do
                if ancestor == expectedClass(className) then
                    local typeSource = "inherited"
                    for key in pairs(class) do
                        if key == "Type" then typeSource = "own"; break end
                    end
                    actionLog("WARN", className .. ":class-derived:" .. typeSource,
                        "phase=decorate result=blocked action=" .. className .. " term=class-derived")
                    return
                end
            end
            ancestor = getmetatable(ancestor)
        end
        if expected ~= nil or name == "ISReloadWeaponAction" or name == "ISInsertMagazine"
                or name == "ISRackFirearm" or name == "ISEjectMagazine"
                or name == "ISLoadBulletsInMagazine" or name == "ISUnloadBulletsFromFirearm"
                or name == "ISUnloadBulletsFromMagazine" then
            local term = type(expected) ~= "table" and "class-unavailable" or "class-identity"
            actionLog("WARN", name .. ":" .. term,
                "phase=decorate result=blocked action=" .. name .. " term=" .. term)
        end
        return
    end
    if hasOwnInitVars(action) then return end
    local modeOk, multiplayer = pcall(function() return isMultiplayer() end)
    if not modeOk or type(multiplayer) ~= "boolean" then
        actionLog("WARN", kind .. ":isMultiplayer", "phase=decorate result=blocked action=" .. kind .. " term=isMultiplayer")
        return
    end
    if multiplayer then return end
    local ok, player = pcall(getSpecificPlayer, 0)
    if not ok or not player or action.character ~= player then return end
    local native = action.initVars
    if type(native) ~= "function" then
        actionLog("WARN", kind .. ":initVars", "phase=decorate result=blocked action=" .. kind .. " term=initVars")
        return
    end
    action.initVars = function(self, ...)
        local live, mode = pcall(function() return isMultiplayer() end)
        if not live or type(mode) ~= "boolean" then
            actionLog("WARN", kind .. ":isMultiplayer", "phase=init result=blocked action=" .. kind .. " term=isMultiplayer")
            return native(self, ...)
        end
        if mode then return native(self, ...) end
        local readable, unsafe = pcall(needsMissingStrapFallback, self.character)
        if not readable then
            actionLog("WARN", kind .. ":" .. inspectionTerm,
                "phase=init result=blocked action=" .. kind .. " term=" .. inspectionTerm)
            return native(self, ...)
        end
        if not unsafe then return native(self, ...) end
        local speedOk, speed = pcall(setNoBonusReloadSpeed, self.character, kind == "ISRackFirearm")
        if not speedOk then
            actionLog("WARN", kind .. ":" .. inspectionTerm,
                "phase=init result=blocked action=" .. kind .. " term=" .. inspectionTerm)
            return native(self, ...)
        end
        self.character:setVariable("ReloadSpeed", speed)
        if kind == "ISReloadWeaponAction" then initializeLooseAmmo(self) end
        actionLog("INFO", "init:" .. kind,
            "phase=init result=fallback-applied reason=missing-ammo-strap-fallback action=" .. kind)
    end
    actionLog("INFO", "decorate:" .. kind, "phase=decorate result=decorated action=" .. kind)
end

local installedQueues = {}
local firstUpdate = true

local function callable(value)
    if type(value) == "function" then return true end
    local ok, mt = pcall(getmetatable, value)
    return ok and type(mt) == "table" and type(mt.__call) == "function"
end

local function failure(term, reason, value, skipped)
    return { term = term, reason = reason, value = value, skipped = skipped }
end

local function probe()
    if isMultiplayer == nil then return nil, failure("isMultiplayer", "missing", nil) end
    if not callable(isMultiplayer) then return nil, failure("isMultiplayer", "not-callable", isMultiplayer) end
    local ok, mode = pcall(isMultiplayer)
    if not ok then return nil, failure("isMultiplayer", "call-error", mode) end
    if type(mode) ~= "boolean" then return nil, failure("isMultiplayer", "invalid-result", mode) end
    if mode then return nil, failure("isMultiplayer", "unsupported", mode, true) end
    if getCore == nil then return nil, failure("getCore", "missing", nil) end
    if not callable(getCore) then return nil, failure("getCore", "not-callable", getCore) end
    local core
    ok, core = pcall(getCore)
    if not ok then return nil, failure("getCore", "call-error", core) end
    if core == nil then return nil, failure("getCore", "invalid-result", core) end
    local versionMethod
    ok, versionMethod = pcall(function() return core.getVersion end)
    if not ok then return nil, failure("getCore():getVersion", "lookup-error", versionMethod) end
    if versionMethod == nil then return nil, failure("getCore():getVersion", "missing", nil) end
    if not callable(versionMethod) then return nil, failure("getCore():getVersion", "not-callable", versionMethod) end
    local version
    ok, version = pcall(versionMethod, core)
    if not ok then return nil, failure("getCore():getVersion", "call-error", version) end
    if type(version) ~= "string" then return nil, failure("getCore():getVersion", "invalid-result", version) end
    local token = version:match("^(%S+)")
    if token ~= "42.22.2" then return nil, failure("version-token", "unsupported", token, true) end
    local queue = ISTimedActionQueue
    if queue == nil then return nil, failure("ISTimedActionQueue", "missing", nil) end
    if type(queue) ~= "table" then return nil, failure("ISTimedActionQueue", "wrong-type", queue) end
    local add, addAfter
    ok, add = pcall(function() return queue.add end)
    if not ok then return nil, failure("ISTimedActionQueue.add", "lookup-error", add) end
    if type(add) ~= "function" then return nil, failure("ISTimedActionQueue.add", add == nil and "missing" or "wrong-type", add) end
    ok, addAfter = pcall(function() return queue.addAfter end)
    if not ok then return nil, failure("ISTimedActionQueue.addAfter", "lookup-error", addAfter) end
    if type(addAfter) ~= "function" then return nil, failure("ISTimedActionQueue.addAfter", addAfter == nil and "missing" or "wrong-type", addAfter) end
    return queue
end

local function report(phase, problem, check)
    local result = problem.skipped and "skipped" or "blocked"
    Diagnostics.log("FirearmActionSafety", problem.skipped and "INFO" or "WARN",
        "phase=" .. phase .. (check and " check=" .. check or "") .. " result=" .. result
        .. " term=" .. problem.term .. " reason=" .. problem.reason
        .. " observed-type=" .. type(problem.value) .. " observed=" .. tostring(problem.value))
end

local function attempt(phase)
    local queue, problem = probe()
    if not queue then report(phase, problem); return false end
    if installedQueues[queue] then
        Diagnostics.log("FirearmActionSafety", "INFO", "phase=" .. phase .. " result=already-installed")
        return true
    end
    local add, addAfter = queue.add, queue.addAfter
    queue.add = function(action, ...)
        decorateNativeAction(action)
        return add(action, ...)
    end
    queue.addAfter = function(previousAction, action, ...)
        decorateNativeAction(action)
        return addAfter(previousAction, action, ...)
    end
    installedQueues[queue] = true
    Diagnostics.log("FirearmActionSafety", "INFO", "phase=" .. phase .. " result=installed")
    return true
end

function FirearmActionSafety.installNativeReloadFallback()
    return attempt("manual")
end

local function auditLegacy()
    local queue, problem = probe()
    if not queue then report("game-start", problem, "legacy-0.18.5"); return end
    local function classTerm(class, name)
        if type(class) ~= "table" then return failure(name, class == nil and "missing" or "wrong-type", class) end
        local ok, method = pcall(function() return class.initVars end)
        if not ok then return failure(name .. ".initVars", "lookup-error", method) end
        if not callable(method) then return failure(name .. ".initVars", method == nil and "missing" or "not-callable", method) end
    end
    problem = classTerm(ISReloadWeaponAction, "ISReloadWeaponAction")
        or classTerm(ISInsertMagazine, "ISInsertMagazine") or classTerm(ISRackFirearm, "ISRackFirearm")
    local function member(parent, key, term)
        local ok, value = pcall(function() return parent and parent[key] end)
        if not ok then return failure(term, "lookup-error", value) end
        if not value then return failure(term, "missing", value) end
    end
    problem = problem or member(ItemBodyLocation, "AMMO_STRAP", "ItemBodyLocation.AMMO_STRAP")
        or member(ItemTag, "RELOAD_FAST_SHELLS", "ItemTag.RELOAD_FAST_SHELLS")
        or member(ItemTag, "RELOAD_FAST_BULLETS", "ItemTag.RELOAD_FAST_BULLETS")
        or member(ItemTag, "RELOAD_FAST_MAGAZINES", "ItemTag.RELOAD_FAST_MAGAZINES")
        or member(AmmoType, "SHOTGUN_SHELLS", "AmmoType.SHOTGUN_SHELLS")
        or member(Perks, "Reloading", "Perks.Reloading")
        or member(MoodleType, "PANIC", "MoodleType.PANIC")
    if problem then report("game-start", problem, "legacy-0.18.5"); return end
    Diagnostics.log("FirearmActionSafety", "INFO", "phase=game-start check=legacy-0.18.5 result=eligible")
end

local function onGameStart()
    actionDiagnostics = {}
    firstUpdate = true
    auditLegacy()
    attempt("game-start")
end

local function onFirstPlayerUpdate(player)
    if not firstUpdate or player == nil or not callable(getSpecificPlayer) then return end
    local ok, localPlayer = pcall(getSpecificPlayer, 0)
    if not ok or player ~= localPlayer then return end
    firstUpdate = false
    if not installedQueues[ISTimedActionQueue] then attempt("first-player-update") end
end

local function register(event, term, handler)
    local ok, add = pcall(function() return event and event.Add end)
    if not ok or not callable(add) then
        Diagnostics.log("FirearmActionSafety", "WARN", "phase=module-load result=blocked term=" .. term
            .. " reason=" .. (not ok and "lookup-error" or add == nil and "missing" or "not-callable"))
        return
    end
    local registered, err = pcall(add, handler)
    if not registered then
        Diagnostics.log("FirearmActionSafety", "WARN", "phase=module-load result=blocked term=" .. term
            .. " reason=call-error observed=" .. tostring(err))
    end
end

ModelusFirearmActionSafety = FirearmActionSafety
register(Events and Events.OnGameStart, "Events.OnGameStart.Add", onGameStart)
register(Events and Events.OnPlayerUpdate, "Events.OnPlayerUpdate.Add", onFirstPlayerUpdate)
attempt("module-load")

return FirearmActionSafety
