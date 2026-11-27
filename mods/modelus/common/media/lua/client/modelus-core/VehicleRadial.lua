local Varargs = require "modelus-core/Varargs"
local VehicleRadial = {}
local installed = false

function VehicleRadial.installHotwireOptionOverride(onEnabled)
    if installed then return true end
    if not ISVehicleMenu or type(ISVehicleMenu.showRadialMenu) ~= "function"
            or type(ISVehicleMenu.onHotwire) ~= "function" then return false end

    local original = ISVehicleMenu.showRadialMenu
    ISVehicleMenu.showRadialMenu = function(playerObj, ...)
        local menu, previous
        if playerObj and playerObj:getVehicle() and not isClient()
                and type(getPlayerRadialMenu) == "function" then
            menu = getPlayerRadialMenu(playerObj:getPlayerNum())
            if menu and type(menu.slices) == "table" then previous = menu.slices end
        end
        local results = Varargs.pack(original(playerObj, ...))
        if previous and type(menu.slices) == "table" and menu.slices ~= previous
                and #menu.slices > 0 and type(menu.setSliceText) == "function"
                and type(menu.setSliceTexture) == "function" then
            local candidate, count = nil, 0
            local disabledText = getText("ContextMenu_VehicleHotwireSkill")
            for index, slice in ipairs(menu.slices) do
                if type(slice.command) == "table" then
                    if slice.command[1] == ISVehicleMenu.onHotwire then
                        return Varargs.unpack(results)
                    end
                    if slice.text == disabledText and slice.command[1] == nil then
                        candidate, count = index, count + 1
                    end
                end
            end
            if count == 1 then
                menu:setSliceText(candidate, getText("ContextMenu_VehicleHotwire"))
                menu:setSliceTexture(candidate, getTexture("media/ui/vehicles/vehicle_ignitionON.png"))
                menu.slices[candidate].command = { ISVehicleMenu.onHotwire, playerObj }
                if onEnabled then onEnabled() end
            end
        end
        return Varargs.unpack(results)
    end
    installed = true
    return true
end

return VehicleRadial
