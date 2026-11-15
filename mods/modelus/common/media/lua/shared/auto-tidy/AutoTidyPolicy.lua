ModelusAutoTidyPolicy = ModelusAutoTidyPolicy or {}

local Policy = ModelusAutoTidyPolicy

function Policy.isEnabled(value)
    return value ~= false
end

function Policy.canFinalize(state)
    return type(state) == "table"
        and state.state == "ready"
        and state.collectionClosed == true
        and state.allActionsSettled == true
        and state.cancelled ~= true
        and state.superseded ~= true
        and state.pendingNativeWork == false
end

function Policy.canRestoreSlot(original, expected, current, available)
    if not available or not original then return false end
    if current == original then return false end
    return current == expected
end

function Policy.selectOpeningReplacement(subjectConsumed, outputs)
    if subjectConsumed ~= true or type(outputs) ~= "table" then return nil end
    local candidate
    for _, output in ipairs(outputs) do
        if output and output.item ~= nil and output.provenance == true and output.food == true and output.inInventory == true then
            if candidate then return nil end
            candidate = output.item
        end
    end
    return candidate
end

return Policy
