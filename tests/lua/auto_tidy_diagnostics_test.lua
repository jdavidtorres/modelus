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

local enumPart = { toString=function() return "Torso Upper=Layer" end }
local enumGarment = manualItem(31, "Base.Jacket")
trace.emit("tailoring.state", { job="job-7", item=enumGarment, part=enumPart,
    partIndex=2, phase="after-repair", scratch=4.5, expectedScratch=5 })
local enumLine
for _, line in ipairs(output) do
    if line:find("event=tailoring.state", 1, true) and line:find("job=job-7", 1, true) then enumLine = line end
end
expect(enumLine and enumLine:find("part=Torso_Upper_Layer", 1, true)
        and enumLine:find("partIndex=2", 1, true)
        and enumLine:find("itemId=31", 1, true)
        and enumLine:find("scratch=4.5", 1, true),
    "rendered state keeps enum label, covered-list index, garment identity and observed values")
local longPart = { toString=function() return string.rep("BodyPart", 20) end }
trace.emit("tailoring.resource", { job="job-boundary", phase="after-repair", role="thread",
    item=manualItem(32, string.rep("Base.LongType", 12)), part=longPart,
    partIndex=7, uses=2.5, inInventory=true })
local boundaryLine
for _, line in ipairs(output) do
    if line:find("event=tailoring.resource", 1, true)
            and line:find("job=job-boundary", 1, true) then boundaryLine = line end
end
expect(boundaryLine and #boundaryLine <= 1024
        and boundaryLine:find("partIndex=7", 1, true)
        and boundaryLine:find("itemId=32", 1, true)
        and boundaryLine:find("uses=2.5", 1, true),
    "bounded long-part/resource record retains covered index, item identity and uses")
local throwingEnum = setmetatable({}, { __tostring=function() error("bad enum tostring") end })
throwingEnum.toString = function() error("bad enum method") end
trace.emit("tailoring.state", { part=throwingEnum, partIndex=3 })
local unknownPart, stringPart = false, false
trace.emit("tailoring.state", { part="Torso_Upper", partIndex=4 })
for _, line in ipairs(output) do
    if line:find("event=tailoring.state", 1, true) and line:find("part=unknown", 1, true)
            and line:find("partIndex=3", 1, true) then unknownPart = true end
    if line:find("event=tailoring.state", 1, true) and line:find("part=Torso_Upper", 1, true)
            and line:find("partIndex=4", 1, true) then stringPart = true end
end
expect(unknownPart and stringPart, "throwing enum conversion is isolated and primitive parts remain unchanged")
trace.emit("tailoring.job", { job="part-one", item=garment, part="Torso_Upper", partIndex=1 })
trace.emit("tailoring.job", { job="part-two", item=garment, part="Torso_Lower", partIndex=2 })
trace.emit("tailoring.job", { job="repeat-one", item=garment, part="Torso_Upper", partIndex=1 })
local partOne, partTwo, repeatedPart = false, false, false
for _, line in ipairs(output) do
    if line:find("job=part-one", 1, true) and line:find("itemId=21", 1, true)
            and line:find("partIndex=1", 1, true) then partOne = true end
    if line:find("job=part-two", 1, true) and line:find("itemId=21", 1, true)
            and line:find("partIndex=2", 1, true) then partTwo = true end
    if line:find("job=repeat-one", 1, true) and line:find("itemId=21", 1, true)
            and line:find("partIndex=1", 1, true) then repeatedPart = true end
end
expect(partOne and partTwo and repeatedPart,
    "rendered identity distinguishes different covered positions and separate jobs on one part")
for i=1,520 do trace.emit("standalone.detail", { index=i }) end
trace.emit("tailoring.poll", { resetStandalone=true, materials=6 })
trace.emit("tailoring.job", { phase="selected", job="after-reset" })
local resetPoll, resetSelection = false, false
for _, line in ipairs(output) do
    if line:find("event=tailoring.poll", 1, true) and line:find("materials=6", 1, true) then resetPoll = true end
    if line:find("event=tailoring.job", 1, true) and line:find("job=after-reset", 1, true) then resetSelection = true end
end
expect(resetPoll and resetSelection, "actual poll reset reopens the standalone budget for its selection")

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
