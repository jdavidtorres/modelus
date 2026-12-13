local UnitEnvironment = ...
local environment = UnitEnvironment.new()
UnitEnvironment.loadFile("mods/modelus/common/media/lua/shared/auto-tidy/AutoTidyPolicy.lua", environment)
local policy = environment.ModelusAutoTidyPolicy
local assertions = 0
local function expect(value, message)
    assertions = assertions + 1
    assert(value, message)
end

expect(policy.isEnabled(nil), "missing setting defaults on")
expect(policy.isEnabled(true), "true setting remains enabled")
expect(not policy.isEnabled(false), "explicit false remains disabled")
expect(policy.canFinalize({ state = "ready", collectionClosed = true, allActionsSettled = true, pendingNativeWork = false }), "settled transaction finalizes")
for _, state in ipairs({
    { state = "ready", collectionClosed = false, allActionsSettled = true, pendingNativeWork = false },
    { state = "ready", collectionClosed = true, allActionsSettled = false, pendingNativeWork = false },
    { state = "ready", collectionClosed = true, allActionsSettled = true, pendingNativeWork = true },
    { state = "ready", collectionClosed = true, allActionsSettled = true, pendingNativeWork = false, cancelled = true },
    { state = "ready", collectionClosed = true, allActionsSettled = true, pendingNativeWork = false, superseded = true },
    { state = "running", collectionClosed = true, allActionsSettled = true, pendingNativeWork = false },
}) do expect(not policy.canFinalize(state), "unsafe transaction must not finalize") end

local original, expected, changed = {}, {}, {}
expect(not policy.canRestoreSlot(original, expected, original, true), "already-correct slot is a no-op")
expect(policy.canRestoreSlot(original, expected, expected, true), "expected slot state permits restoring original")
expect(not policy.canRestoreSlot(original, expected, changed, true), "external slot change wins")
expect(not policy.canRestoreSlot(original, expected, nil, false), "unavailable original cannot be restored")
expect(policy.selectOpeningReplacement(true, { { item = original, provenance = true, food = true, inInventory = true } }) == original,
    "unique proven output is selected by identity")
expect(policy.selectOpeningReplacement(false, { { item = original, provenance = true, food = true, inInventory = true } }) == nil,
    "unconsumed subject provides no replacement")
expect(policy.selectOpeningReplacement(true, {}) == nil, "missing output is not guessed")
expect(policy.selectOpeningReplacement(true, {
    { item = original, provenance = true, food = true, inInventory = true },
    { item = {}, provenance = true, food = true, inInventory = true },
}) == nil, "ambiguous outputs are rejected")
expect(policy.selectOpeningReplacement(true, {
    { item = original, provenance = true, food = true, inInventory = false },
}) == nil, "output dropped from inventory is rejected")

return assertions
