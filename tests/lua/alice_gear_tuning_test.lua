local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local names = {
    "Base.Bag_ALICEpack", "Base.Bag_ALICEpack_Army", "Base.Bag_ALICEpack_DesertCamo",
    "Base.Bag_ALICE_BeltSus", "Base.Bag_ALICE_BeltSus_Green", "Base.Bag_ALICE_BeltSus_Camo",
}
local function fixture(combatModel)
    local callbacks, logs, templates, lookups = {}, {}, {}, {}
    local combatApiAccesses = 0
    local client, server, player = false, false, nil
    local function event(name)
        return {Add=function(fn) callbacks[name] = callbacks[name] or {}; table.insert(callbacks[name], fn) end}
    end
    local env = {
        require=function(name) error("unexpected dependency " .. name) end,
        Events={OnInitWorld=event("init"), OnGameStart=event("start"), OnPlayerUpdate=event("update")},
        isClient=function() return client end, isServer=function() return server end,
        getSpecificPlayer=function() return player end,
        instanceof=function(item, kind) return kind == "InventoryContainer" and item.container == true end,
        getScriptManager=function() return {getItem=function(_, name) lookups[#lookups+1]=name; return templates[name] end} end,
        print=function(line) logs[#logs+1]=line end,
    }
    setmetatable(env, {__index=_G})
    local function template(name)
        local t = {writes={}, max=1.3, combat=name:find("^Base%.Bag_ALICE_BeltSus") and 0.98 or 1.00}
        function t:getFullName() return self.name or name end
        function t:DoParam(key, value)
            if self.fail == key then error("write") end
            self.writes[key] = value
            if key == "CombatSpeedModifier" then self.combat = tonumber(value) end
            if key == "MaxItemSize" and not self.noReadback then self.max = tonumber(value) end
        end
        function t:getMaxItemSize() if self.badRead then error("read") end; return self.max end
        return t
    end
    for _, name in ipairs(names) do templates[name] = template(name) end
    local chunk = assert(loadfile("mods/modelus/common/media/lua/client/alice-gear-tuning/AliceGearTuning.lua"))
    setfenv(chunk, env); chunk()
    local function fire(name, arg) for _, fn in ipairs(callbacks[name] or {}) do fn(arg) end end
    local function inventory(items)
        return {capacity=6, capacityWrites=0, reduction=80,
            getItems=function() return {size=function() return #items end, get=function(_, i) return items[i+1] end} end,
            getCapacity=function(self) return self.capacity end,
            setCapacity=function(self, value) self.capacityWrites=self.capacityWrites+1; self.capacity=value end,
            getWeightReduction=function(self) return self.reduction end}
    end
    local function bag(name, capacity, reduction, items)
        local inner = inventory(items or {}); inner.capacity, inner.reduction = capacity, reduction
        local b = {container=true, reduction=reduction, writes=0, template=templates[name]}
        local function trap(key)
            if key == "getCombatSpeedModifier" or key == "setCombatSpeedModifier" then
                combatApiAccesses = combatApiAccesses + 1
                error("container combat instance API unavailable")
            end
        end
        setmetatable(b, {__index=function(_, key) trap(key) end,
            __newindex=function(self, key, value) trap(key); rawset(self, key, value) end})
        function b:getFullType() return name end
        function b:getInventory() return inner end
        function b:getWeightReduction() return self.reduction end
        function b:setWeightReduction(value) self.writes=self.writes+1; self.reduction=value; inner.reduction=value end
        return b
    end
    return {callbacks=callbacks, logs=logs, templates=templates, lookups=lookups, template=template,
        fire=fire, bag=bag, inventory=inventory, env=env,
        combatApiAccesses=function() return combatApiAccesses end,
        player=function(items)
            local p={refreshes=0, root=inventory(items), worn={}, combatFactor=1}
            function p:getInventory() return self.root end
            function p:isDead() return self.dead end
            function p:updateSpeedModifiers()
                self.refreshes=self.refreshes+1
                if combatModel then
                    self.combatFactor = 1
                    for _, item in ipairs(self.worn) do
                        local modifier = item.container and item.template.combat or item.combat
                        self.combatFactor = self.combatFactor + modifier - 1
                    end
                end
            end
            player=p; return p
        end,
        setClient=function(v) client=v end, setServer=function(v) server=v end}
end

local f = fixture()
local items = {}
for i, name in ipairs(names) do items[i] = f.bag(name, i <= 3 and 28 or 6, i <= 3 and 85 or 80) end
local saved = f.bag(names[1], 28, 85)
local high = f.bag(names[4], 25, 80)
local exclusions = {f.bag("Base.Bag_SurvivorBag",28,85), f.bag("Base.Bag_ALICEpack_extra",28,85),
    f.bag("Other.Bag_ALICEpack",28,85)}
items[7], items[8] = saved, high
for _, item in ipairs(exclusions) do items[#items+1]=item end
local player = f.player(items)
f.fire("init"); f.fire("start")
expect(#f.lookups == 6, "six exact lookups")
local found = {}
for _, name in ipairs(f.lookups) do found[name]=(found[name] or 0)+1 end
for i, name in ipairs(names) do
    local t, b = f.templates[name], items[i]
    expect(found[name] == 1 and t.writes.RunSpeedModifier == "0.99", "exact run setting")
    expect(b.reduction == 100 and b:getInventory().capacity == (i <= 3 and 35 or 20), "instance setting")
    expect(t.writes.CombatSpeedModifier == (i > 3 and "1.03" or nil)
        and t.writes.MaxItemSize == (i > 3 and "2" or nil), "only belt combat and size")
    local count=0; for _ in pairs(t.writes) do count=count+1 end
    expect(count == (i > 3 and 3 or 1), "no extra writes")
end
expect(saved.reduction == 100 and saved:getInventory().capacity == 35, "saved vanilla instance")
expect(high.reduction == 100 and high:getInventory().capacity == 25 and high:getInventory().capacityWrites == 0, "higher capacity preserved")
for _, b in ipairs(exclusions) do expect(b.writes == 0 and b:getInventory().capacityWrites == 0, "excluded instance") end
expect(player.refreshes == 1, "startup refresh")
f.fire("start"); expect(player.refreshes == 1, "refresh only once")
local nestedItems = {}
local holder = f.bag("Base.Other", 6, 80, nestedItems)
items[#items+1] = holder
local acquired = f.bag(names[2],28,85); nestedItems[1]=acquired
for _=1,29 do f.fire("update",player) end
expect(acquired.writes == 0, "nested acquisition waits")
f.fire("update",player)
expect(acquired.writes == 1 and acquired:getInventory().capacity == 35, "nested acquisition reconciled")
for _=1,30 do f.fire("update",player) end
expect(acquired.writes == 1 and acquired:getInventory().capacityWrites == 1 and #f.lookups == 6, "idempotent and no template update")
for _, name in ipairs(names) do f.templates[name] = f.template(name) end
f.fire("init"); f.fire("start")
expect(#f.lookups == 12 and f.templates[names[6]].writes.MaxItemSize == "2" and player.refreshes == 2, "replacement world templates")

local failures = fixture()
local fp = failures.player({})
failures.templates[names[1]] = nil
failures.templates[names[2]].name = "Other.Bag_ALICEpack_Army"
failures.templates[names[4]].fail = "RunSpeedModifier"
failures.templates[names[5]].noReadback = true
failures.fire("init"); failures.fire("start")
expect(#failures.logs == 4 and failures.templates[names[2]].writes.RunSpeedModifier == nil, "lookup, mismatch, write and readback isolated")
expect(failures.templates[names[4]].writes.CombatSpeedModifier == "1.03"
    and failures.templates[names[6]].writes.MaxItemSize == "2" and fp.refreshes == 1, "remaining writes and refresh continue")
failures.fire("init")
expect(#failures.logs == 8, "warning state resets per world")
local multi = fixture()
local mp = multi.player({})
multi.setClient(true); multi.fire("init"); multi.fire("start")
multi.setClient(false); multi.setServer(true); multi.fire("init"); multi.fire("start")
expect(#multi.lookups == 0 and mp.refreshes == 0, "multiplayer untouched")

local policy = fixture()
local policyPlayer = policy.player({})
local tuning = policy.env.require("modelus-core/ContainerDefinitionTuning")
local invalid = "Base.InvalidPolicy"
policy.templates[invalid] = policy.template(invalid)
tuning.install({[invalid]={RunSpeedModifier=0/0, CombatSpeedModifier=-1, MaxItemSize=math.huge}}, "AliceGearTuning")
policy.fire("init")
expect(next(policy.templates[invalid].writes) == nil and #policy.logs == 3, "invalid nonpositive or nonfinite values rejected")
local empty = fixture()
for _, name in ipairs(names) do empty.templates[name] = nil end
local emptyPlayer = empty.player({})
empty.fire("init"); empty.fire("start")
expect(emptyPlayer.refreshes == 0, "no successful combat write means no refresh")
local dead = fixture()
local deadPlayer = dead.player({}); deadPlayer.dead = true
dead.fire("init"); dead.fire("start")
expect(deadPlayer.refreshes == 0, "dead player not refreshed")

-- Model of the verified B42 class dispatch; this does not substitute for an engine test.
local function close(actual, expected, message)
    expect(math.abs(actual - expected) <= 0.00001, message)
end
for i=4,6 do
    local model = fixture(true)
    local old = model.bag(names[i], 6, 80)
    local pack = model.bag(names[1], 28, 85)
    local p = model.player({old, pack})
    p.worn = {old}
    p:updateSpeedModifiers()
    close(p.combatFactor, 0.98, "old belt vanilla before initialization")
    model.fire("init")
    model.fire("start")
    close(p.combatFactor, 1.03, "startup refresh updates already worn belt")
    local fresh = model.bag(names[i], 6, 80)
    expect(fresh.template == old.template, "fresh and old belt share live definition")
    for _, belt in ipairs({old, fresh}) do
        for _, state in ipairs({
            {worn={belt}, expected=1.03},
            {worn={belt, pack}, expected=1.03},
            {worn={pack}, expected=1.00},
            {worn={}, expected=1.00},
            {worn={belt, {combat=0.95}}, expected=0.98},
        }) do
            p.worn = state.worn
            p:updateSpeedModifiers()
            close(p.combatFactor, state.expected, "native-model combat state")
            p:updateSpeedModifiers()
            close(p.combatFactor, state.expected, "native-model recalculation does not accumulate")
        end
    end
    local capacity, reduction = old:getInventory().capacity, old.reduction
    for _, name in ipairs(names) do model.templates[name] = model.template(name) end
    local loaded = model.bag(names[i], capacity, reduction)
    expect(loaded.template ~= old.template, "saved belt reconstructs against replacement template")
    p.worn = {loaded}
    p:updateSpeedModifiers()
    close(p.combatFactor, 0.98, "replacement world begins vanilla")
    model.fire("init"); model.fire("start")
    close(p.combatFactor, 1.03, "saved belt startup refresh uses replacement template")
    p:updateSpeedModifiers(); p:updateSpeedModifiers()
    close(p.combatFactor, 1.03, "saved belt recalculation remains absolute")
    expect(model.combatApiAccesses() == 0, "no container combat instance access")
end

local vanilla = os.getenv("MODELUS_VANILLA_LUA_DIR")
if not vanilla or vanilla == "" then
    print("SKIP ALICE installed vanilla source checks (MODELUS_VANILLA_LUA_DIR unset)")
else
    local function read(path)
        local file = assert(io.open(path, "r")); local data=file:read("*a"); file:close(); return data
    end
    local source = read(vanilla .. "/../scripts/generated/items/container.txt")
    local types = {}; for _, name in ipairs(names) do types[#types+1] = name:sub(6) end
    types[#types+1] = "Bag_SurvivorBag"
    for i, name in ipairs(types) do
        local block, count = nil, 0
        for item, body in source:gmatch("item%s+([%w_]+)%s*{(.-)}") do
            if item == name then block=body; count=count+1 end
        end
        expect(count == 1 and block:find("ItemType%s*=%s*base:container"), "distinct container " .. name)
        local function field(key)
            return tonumber(block:match("%f[%w_]" .. key .. "%s*=%s*([%d%.]+)"))
        end
        local pack = i <= 3 or i == 7
        expect(field("Capacity") == (pack and 28 or 6) and field("WeightReduction") == (pack and 85 or 80)
            and field("RunSpeedModifier") == (pack and 0.94 or 0.96), "vanilla baseline " .. name)
        if pack then
            expect(not block:match("%f[%w_]CombatSpeedModifier%s*="), "pack has no explicit combat modifier")
        else
            expect(field("CombatSpeedModifier") == 0.98 and field("MaxItemSize") == 1.3
                and block:match("%f[%w_]Tooltip%s*=%s*Tooltip_Webbing%f[%W]"), "vanilla belt baseline and tooltip")
        end
    end
    local transfer = read(vanilla .. "/client/TimedActions/ISInventoryTransferAction.lua")
    local count=0; for _ in transfer:gmatch(":hasRoomFor%s*%(") do count=count+1 end
    expect(count == 2, "both native transfer checks use hasRoomFor")
    local tooltip = read(vanilla .. "/client/ISUI/ISToolTipInv.lua")
    expect(tooltip:find("self.item:DoTooltip(self.tooltip)", 1, true), "native inventory tooltip dispatch")
    local context = read(vanilla .. "/client/ISUI/ISInventoryPaneContextMenu.lua")
    local startAt = assert(context:find("ISInventoryPaneContextMenu.doWearClothingTooltip = function", 1, true))
    local endAt = assert(context:find("ISInventoryPaneContextMenu.doWearClothingMenu = function", startAt, true))
    local wear = context:sub(startAt, endAt - 1)
    local getters = 0; for _ in wear:gmatch(":getCombatSpeedModifier%s*%(") do getters=getters+1 end
    local oldGuard = wear:match("if%s+item:IsClothing%(%)%s+then(.-)end")
    local newGuard = wear:match("if%s+newItem:IsClothing%(%)%s+then(.-)end")
    expect(getters == 2 and oldGuard and oldGuard:find("item:getCombatSpeedModifier()", 1, true)
        and newGuard and newGuard:find("newItem:getCombatSpeedModifier()", 1, true),
        "both wear tooltip combat getters guarded by clothing")
    expect(not wear:find("Tooltip_CombatSpeedModifier", 1, true), "wear tooltip has no combat row")
end
return assertions
