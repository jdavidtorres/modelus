local assertions = 0
local output = {}
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

local diagnosticsChunk = assert(loadfile("mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua"))
local diagnosticsEnv = setmetatable({ print=function(line) output[#output + 1] = line end },
    { __index=_G })
setfenv(diagnosticsChunk, diagnosticsEnv)
local diagnostics = diagnosticsChunk()

local helperChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua"))
local helperEnv = setmetatable({
    require=function(name)
        assert(name == "modelus-core/Diagnostics")
        return diagnostics
    end,
    print=function(line) output[#output + 1] = line end,
}, { __index=_G })
setfenv(helperChunk, helperEnv)
local trace = helperChunk()

local first = { getID=function() return 11 end, getFullType=function() return "Base.Thread" end }
local second = { getID=function() return 12 end, getFullType=function() return "Base.Thread" end }
expect(trace.item(first) ~= trace.item(second), "same-type item references receive distinct identifiers")
local unprintable = setmetatable({}, { __tostring=function() error("unprintable") end })
local throwingItem = { getID=function() error("getter failure") end }
expect(pcall(trace.emit, "api.error", { error=unprintable, item=throwingItem }),
    "unprintable values and throwing item getters are isolated")

local tx = { state="running", player={ getInventory=function() return {} end }, origins={}, tracked={} }
trace.begin(tx)
trace.emit("operation.entry", { transaction=tx, resetStandalone=true, kind="tailoring" })
for i=1,520 do trace.emit("detail", { transaction=tx, index=i }) end
trace.finish(tx, "aborted")
local limit, terminal, detail = false, false, 0
for _, line in ipairs(output) do
    expect(#line <= 1024, "diagnostic record remains within logger bound")
    if line:find("event=trace.limit", 1, true) then limit = true end
    if line:find("event=transaction.end", 1, true) then terminal = true end
    if line:find("event=detail", 1, true) then detail = detail + 1 end
end
expect(limit and terminal and detail == 512, "budget reports truncation and always retains terminal record")

local actionTx = { player={}, origins={}, tracked={}, state="running" }
trace.begin(actionTx)
local action = { Type="ISRepairClothing", item=first, complete=function() return true end }
trace.associate(actionTx, action)
trace.emit("action.track", { transaction=actionTx, action=action })
trace.emit("action.enter", { transaction=actionTx, action=action, phase="perform" })
trace.emit("action.exit", { transaction=actionTx, action=action, phase="complete",
    result="true", settled=true })
trace.finish(actionTx, "finished")
local actionTrack, actionEnter, actionExit = false, false, false
for _, line in ipairs(output) do
    if line:find("event=action.track", 1, true) and line:find("actionType=ISRepairClothing", 1, true) then
        actionTrack = true
    end
    if line:find("event=action.enter", 1, true) and line:find("phase=perform", 1, true) then
        actionEnter = true
    end
    if line:find("event=action.exit", 1, true) and line:find("phase=complete", 1, true)
            and line:find("settled=true", 1, true) then
        actionExit = true
    end
end
expect(actionTrack and actionEnter and actionExit,
    "real helper emits action identity, callback phase and completion outcome records")

local sourceContainer = {}
local function manualItem(id, fullType)
    return {
        getID=function() return id end,
        getFullType=function() return fullType end,
        getContainer=function() return sourceContainer end,
    }
end
local garment = manualItem(21, "Base.Jacket")
local fabric = manualItem(22, "Base.RippedSheets")
local thread = manualItem(23, "Base.Thread")
local needle = manualItem(24, "Base.Needle")
trace.emit("operation.entry", { kind="manual-single", target=garment, clothing=garment,
    part="Torso_Upper", fabric=fabric, thread=thread, needle=needle })
local manualEntry
for _, line in ipairs(output) do
    if line:find("event=operation.entry", 1, true)
            and line:find("kind=manual-single", 1, true)
            and line:find("part=Torso_Upper", 1, true) then
        manualEntry = line
    end
end
local sourceId = trace.id(sourceContainer)
expect(manualEntry and manualEntry:find("clothingSource=" .. sourceId, 1, true)
    and manualEntry:find("fabricSource=" .. sourceId, 1, true)
    and manualEntry:find("threadSource=" .. sourceId, 1, true)
    and manualEntry:find("needleSource=" .. sourceId, 1, true),
    "manual entry preserves the native part string and protected source-container identities")

local weakTx = { player={}, origins={}, tracked={}, state="finished" }
trace.begin(weakTx)
local weakObject = {}
local weakRef = setmetatable({ weakObject }, { __mode="v" })
trace.associate(weakTx, weakObject)
weakObject = nil
collectgarbage("collect")
expect(weakRef[1] == nil, "diagnostic correlation map does not retain associated objects")
trace.finish(weakTx, "finished")

local beforeDisabled = #output
trace.enabled = false
trace.emit("operation.entry", {})
expect(#output == beforeDisabled, "disabled tracing emits no records")
trace.enabled = true

local throwing = { log=function() error("sink failure") end }
local throwingChunk = assert(loadfile("mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua"))
local throwingEnv = setmetatable({ require=function() return throwing end }, { __index=_G })
setfenv(throwingChunk, throwingEnv)
local throwingTrace = throwingChunk()
expect(pcall(throwingTrace.emit, "test", {}), "throwing diagnostic sink is swallowed")

return assertions
