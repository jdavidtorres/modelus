local ok, Diagnostics = pcall(require, "modelus-core/Diagnostics")
if not ok or type(Diagnostics) ~= "table" or type(Diagnostics.log) ~= "function" then
    Diagnostics = nil
end

local Trace = { enabled = true }
local ids = setmetatable({}, { __mode = "k" })
local transactions = setmetatable({}, { __mode = "k" })
local active, nextId = {}, 0
local standalone = { count = 0, dropped = 0, limited = false }
local structural = {
    install=true, ["operation.entry"]=true, ["operation.bypass"]=true,
    ["transaction.begin"]=true, ["transaction.close"]=true, ["transaction.abort"]=true,
    ["transaction.end"]=true, ["trace.limit"]=true,
}
local referenceFields = {
    source=true, destination=true, player=true, subject=true, parts=true,
    fabric=true, thread=true, needle=true, secondFabric=true, secondThread=true,
    clothing=true, garment=true,
}

local function scalar(value)
    local kind = type(value)
    if kind == "string" or kind == "number" or kind == "boolean" then
        return tostring(value):gsub("[%s=]", "_"):sub(1, 96)
    end
    return nil
end

local function partText(value)
    if scalar(value) then return scalar(value) end
    local ok, converted = pcall(function()
        if value and type(value.toString) == "function" then return value:toString() end
    end)
    if ok and type(converted) == "string" then return scalar(converted) or "unknown" end
    ok, converted = pcall(tostring, value)
    if ok and type(converted) == "string" then return scalar(converted) or "unknown" end
    return "unknown"
end

local function refId(object)
    if object == nil then return "unknown" end
    local kind = type(object)
    if kind ~= "table" and kind ~= "userdata" and kind ~= "function" then return "unknown" end
    local id = ids[object]
    if not id then nextId = nextId + 1; id = nextId; ids[object] = id end
    return tostring(id)
end

local function safe(object, method)
    local success, value = pcall(function()
        if object and type(object[method]) == "function" then return object[method](object) end
    end)
    if success then return value end
end

local function itemFields(item)
    return {
        item=refId(item),
        itemId=scalar(safe(item, "getID")) or "unknown",
        type=scalar(safe(item, "getFullType")) or "unknown",
        container=refId(safe(item, "getContainer")),
        uses=scalar(safe(item, "getCurrentUses")) or "unknown",
    }
end

local function actionFields(action)
    local fields = { action=refId(action), actionType=scalar(action and action.Type) or "unknown" }
    if action then
        fields.item = refId(action.item)
        fields.source = refId(action.srcContainer)
        fields.destination = refId(action.destContainer)
        fields.internal = action.modelusAutoTidyInternal == true
        local itemSummary = itemFields(action.item)
        fields.itemId = itemSummary.itemId
        fields.itemType = itemSummary.type
        fields.itemContainer = itemSummary.container
        fields.itemUses = itemSummary.uses
        local okComplete, complete = pcall(function() return action.complete end)
        local okDirect, direct = pcall(rawget, action, "complete")
        local okBase, inherited = pcall(function()
            return type(ISBaseTimedAction) == "table" and complete == ISBaseTimedAction.complete
        end)
        fields.completeResolved = okComplete and type(complete) == "function" or false
        fields.completeDirect = okDirect and direct ~= nil or false
        fields.completeInheritedBase = okBase and inherited or false
    end
    return fields
end

local function transactionId(value)
    if value == nil then return nil end
    local direct = transactions[value]
    if direct then return direct end
    for _, key in ipairs({ "transaction", "record", "action", "item", "target" }) do
        local object = value[key]
        if object ~= nil and transactions[object] then return transactions[object] end
    end
end

local function line(event, fields, id)
    local parts = { "diagnostics=tailoring-v1", "event=" .. tostring(event):gsub("[^%w_.%-]", "_") }
    if id then parts[#parts + 1] = "transaction=" .. id end
    if type(fields) == "table" then
        local keys = {}
        for key in pairs(fields) do
            if key ~= "transaction" and key ~= "record" and key ~= "action"
                    and key ~= "item" and key ~= "target" and key ~= "resetStandalone" then
                keys[#keys + 1] = key
            end
        end
        table.sort(keys)
        for _, key in ipairs(keys) do
            local value = fields[key]
            local text
            if key == "part" then
                text = partText(value)
            elseif referenceFields[key] then
                text = refId(value)
            else
                text = scalar(value)
            end
            if text then parts[#parts + 1] = tostring(key):gsub("[^%w_.%-]", "_") .. "=" .. text end
        end
        if fields.kind == "manual-single" or fields.kind == "manual-all" then
            for _, key in ipairs({ "clothing", "fabric", "thread", "needle" }) do
                local item = fields[key]
                if item ~= nil then
                    local okSource, source = pcall(function()
                        return item:getContainer()
                    end)
                    parts[#parts + 1] = key .. "Source=" .. refId(okSource and source or nil)
                end
            end
        end
        for _, key in ipairs({ "record", "action", "item", "target" }) do
            if fields[key] ~= nil then
                parts[#parts + 1] = key .. "=" .. refId(fields[key])
                if key == "item" then
                    local summary = itemFields(fields[key])
                    for _, itemKey in ipairs({ "itemId", "type", "container", "uses" }) do
                        parts[#parts + 1] = itemKey .. "=" .. summary[itemKey]
                    end
                elseif key == "action" then
                    local summary = actionFields(fields[key])
                    for _, actionKey in ipairs({ "actionType", "item", "source", "destination", "internal",
                        "itemId", "itemType", "itemContainer", "itemUses",
                        "completeResolved", "completeDirect", "completeInheritedBase" }) do
                        parts[#parts + 1] = actionKey .. "=" .. tostring(summary[actionKey])
                    end
                end
            end
        end
    end
    local result = table.concat(parts, " ")
    if #result > 850 then result = result:sub(1, 850) end
    return result
end

function Trace.emit(event, fields)
    pcall(function()
        if not Trace.enabled or not Diagnostics or type(event) ~= "string" then return end
        fields = type(fields) == "table" and fields or {}
        local id = transactionId(fields)
        if event == "tailoring.poll" and fields.resetStandalone == true and id == nil then
            standalone = { count=0, dropped=0, limited=false }
        end
        local budget = id and active[id] or standalone
        if not structural[event] and event ~= "trace.limit" then
            if budget.count >= 512 then
                budget.dropped = budget.dropped + 1
                if not budget.limited then
                    budget.limited = true
                    Diagnostics.log("AutoTidyTrace", "INFO", line("trace.limit", { dropped=budget.dropped }, id))
                end
                return
            end
            budget.count = budget.count + 1
        end
        Diagnostics.log("AutoTidyTrace", "INFO", line(event, fields, id))
    end)
end

function Trace.id(object) return refId(object) end
function Trace.item(item)
    local fields = itemFields(item)
    return fields.item
end
function Trace.action(action)
    local fields = actionFields(action)
    return fields.action
end
function Trace.isInternal(action)
    local okInternal, internal = pcall(function()
        return action and action.modelusAutoTidyInternal == true
    end)
    return okInternal and internal or false
end
function Trace.queueContains(action)
    local okContains, contains = pcall(function()
        local player = action and action.character
        local queue = player and ISTimedActionQueue and ISTimedActionQueue.queues
            and ISTimedActionQueue.queues[player]
        if not queue or type(queue.queue) ~= "table" then return nil end
        for _, queued in ipairs(queue.queue) do
            if queued == action then return true end
        end
        return false
    end)
    if not okContains or contains == nil then return "unknown" end
    return contains
end
function Trace.begin(transaction)
    local id = tostring(nextId + 1)
    nextId = nextId + 1
    active[id] = { count=0, dropped=0, limited=false }
    transactions[transaction] = id
    Trace.emit("transaction.begin", { transaction=transaction, id=id })
    return id
end
function Trace.associate(transaction, object)
    local id = transaction and transactions[transaction]
    if id and object and (type(object) == "table" or type(object) == "userdata") then
        transactions[object] = id
    end
end
function Trace.finish(transaction, outcome)
    pcall(function()
        local id = transactions[transaction]
        if not id then return end
        local counts = { ["at-origin"]=0, root=0, elsewhere=0, unavailable=0 }
        for item, record in pairs(transaction.origins or {}) do
            local current = safe(item, "getContainer")
            local location = current == nil and "unavailable"
                or (current == record.container and "at-origin"
                or (current == safe(transaction.player, "getInventory") and "root" or "elsewhere"))
            counts[location] = counts[location] + 1
            Trace.emit("restore.observed", { transaction=transaction, item=item, location=location,
                source=record.container })
        end
        Trace.emit("transaction.end", { transaction=transaction, outcome=outcome or transaction.state,
            atOrigin=counts["at-origin"], root=counts.root, elsewhere=counts.elsewhere,
            unavailable=counts.unavailable, dropped=active[id].dropped })
        active[id] = nil
    end)
end

return Trace
