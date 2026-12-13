local Lists = require "modelus-core/Lists"
local Inventory = require "modelus-core/Inventory"
local Tables = require "modelus-core/Tables"
local Categories = {}
local cached

local function valid(key)
    return type(key) == "string" and string.match(key, "%S") ~= nil
end

function Categories.key(item)
    local ok, key = pcall(function() return item:getDisplayCategory() or item:getCategory() end)
    if ok and valid(key) then return key end
end

function Categories.clearCache() cached = nil end

local function scripts()
    if cached then return cached end
    local ok, keys = pcall(function()
        local result = {}
        local items = getScriptManager():getAllItems()
        if not items then return nil end
        for _, item in ipairs(Lists.values(items)) do
            local key = item:getDisplayCategory()
            if valid(key) then result[key] = true end
        end
        return result
    end)
    if ok and keys and Tables.hasEntries(keys) then cached = keys end
    return cached
end

function Categories.list(root, selected)
    local baseline = scripts()
    if not baseline then return {} end
    local keys = {}
    for key in pairs(baseline) do keys[key] = true end
    for _, item in ipairs(Inventory.directItems(root)) do
        local key = Categories.key(item)
        if key then keys[key] = true end
    end
    if type(selected) == "table" then
        for key, value in pairs(selected) do
            if value == true and valid(key) then keys[key] = true end
        end
    end
    local result = {}
    for key in pairs(keys) do
        local ok, label = pcall(getTextOrNull, "IGUI_ItemCat_" .. key)
        if not ok or type(label) ~= "string" or label == "" then label = key end
        local entry = { key=key, label=label }
        local index = #result + 1
        while index > 1 do
            local previous = result[index - 1]
            if previous.label < label or (previous.label == label and previous.key < key) then break end
            result[index] = previous
            index = index - 1
        end
        result[index] = entry
    end
    return result
end

function Categories.addCheckedSubmenu(context, labelKey, entries, selected, onToggle)
    if not context or type(context.addOption) ~= "function" or type(context.addSubMenu) ~= "function"
            or type(entries) ~= "table" or #entries == 0 or type(onToggle) ~= "function"
            or type(ISContextMenu) ~= "table" or type(ISContextMenu.getNew) ~= "function" then return false end
    local ok, result = pcall(function()
        local submenu = ISContextMenu:getNew(context)
        if not submenu or type(submenu.addOption) ~= "function"
                or type(submenu.setOptionChecked) ~= "function" then return false end
        local parent = context:addOption(getText(labelKey), nil, nil)
        context:addSubMenu(parent, submenu)
        for _, entry in ipairs(entries) do
            local key = entry.key
            local label = entry.label
            if entry.labelKey and entry.label == nil then
                local okLabel, localized = pcall(getText, entry.labelKey)
                if okLabel and type(localized) == "string" and localized ~= "" then label = localized end
            end
            local option = submenu:addOption(label, nil, function() onToggle(key) end)
            submenu:setOptionChecked(option, type(selected) == "table" and selected[key] == true)
            if entry.disabled == true then option.isDisabled = true end
        end
        return true
    end)
    return ok and result == true
end

return Categories
