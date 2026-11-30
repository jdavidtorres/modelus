local TimedActionQueue = {}

function TimedActionQueue.tryAdd(action)
    return pcall(ISTimedActionQueue.add, action)
end

function TimedActionQueue.recoverFailedAdd(action, afterEngineStop)
    local character = action.character
    local engineOK, engineError = pcall(function()
        local actions = character:getCharacterActions()
        local size = actions:size()
        local found = false
        for i = 0, size - 1 do
            if actions:get(i) == action.action and action.action ~= nil then found = true end
        end
        if not found then return end
        if size ~= 1 then error("failed action shares engine queue") end
        local original = rawget(action, "stop")
        rawset(action, "stop", function() end)
        local ok, err = pcall(character.StopAllActionQueue, character)
        rawset(action, "stop", original)
        if not ok then error(err) end
        if afterEngineStop then afterEngineStop(character, action) end
    end)
    local queueOK, queueError = pcall(function()
        local queue = ISTimedActionQueue.getTimedActionQueue(character)
        local index
        for i, entry in ipairs(queue.queue) do if entry == action then index = i; break end end
        if not index then
            if queue.current == action then queue.current = nil end
            return
        end
        if queue.current ~= action then queue:removeFromQueue(action); return end
        local successor = queue.queue[index + 1]
        if not successor then
            queue:removeFromQueue(action)
            if queue.current == action then queue.current = nil end
            return
        end
        local actions = character:getCharacterActions()
        if actions:size() == 0 then
            queue:onCompleted(action)
        elseif successor.action and actions:size() == 1 and actions:get(0) == successor.action then
            queue:removeFromQueue(action)
            queue.current = successor
        else
            queue:removeFromQueue(action)
            if queue.current == action then queue.current = nil end
            error("unsafe successor transition")
        end
    end)
    return engineOK, engineError, queueOK, queueError
end

return TimedActionQueue
