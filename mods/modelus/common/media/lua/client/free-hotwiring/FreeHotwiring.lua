local CoreDiagnostics = require "modelus-core/Diagnostics"
local VehicleRadial = require "modelus-core/VehicleRadial"

VehicleRadial.installHotwireOptionOverride(function()
    CoreDiagnostics.debug("FreeHotwiring", "enabled native hotwire option")
end)
