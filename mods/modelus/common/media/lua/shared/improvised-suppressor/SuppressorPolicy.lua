local SuppressorPolicy = {}

SuppressorPolicy.CHOKE_TYPES = { "Base.ChokeTubeImproved", "Base.ChokeTubeFull" }
SuppressorPolicy.BOTTLE_TYPES = { "Base.PopBottle", "Base.PopBottleRare" }
SuppressorPolicy.PISTOL_TYPES = { "Base.Pistol", "Base.Pistol2", "Base.Pistol3" }
SuppressorPolicy.MARKER_KEY = "ModelusImprovisedSuppressorV1"
SuppressorPolicy.WORLD_RADIUS_MULTIPLIER = 0.30
SuppressorPolicy.SHOT_GAIN = 0.50
SuppressorPolicy.TAPE_CHARGES = 1
SuppressorPolicy.TAPE_TYPE = "Base.DuctTape"
SuppressorPolicy.DISPLAY_NAME = "Improvised Suppressor"

local function contains(list, expected)
    if type(list) ~= "table" then return false end
    for _, value in ipairs(list) do
        if value == expected then return true end
    end
    return false
end

function SuppressorPolicy.isConverted(facts)
    return facts ~= nil and facts.converted == true
end

function SuppressorPolicy.isSupportedChoke(fullType)
    return contains(SuppressorPolicy.CHOKE_TYPES, fullType)
end

function SuppressorPolicy.isEligibleChoke(facts)
    if facts == nil then return false end
    if not SuppressorPolicy.isSupportedChoke(facts.fullType) then return false end
    if facts.partType ~= "Canon" then return false end
    if facts.broken ~= false then return false end
    if facts.converted ~= false then return false end
    return true
end

function SuppressorPolicy.isEmptySodaBottle(facts)
    if facts == nil then return false end
    if not contains(SuppressorPolicy.BOTTLE_TYPES, facts.fullType) then return false end
    return facts.fluidEmpty == true
end

function SuppressorPolicy.isUsableTape(facts)
    if facts == nil then return false end
    if facts.fullType ~= SuppressorPolicy.TAPE_TYPE then return false end
    if facts.currentUses == nil then return false end
    return facts.currentUses >= SuppressorPolicy.TAPE_CHARGES
end

function SuppressorPolicy.isSupportedPistol(fullType)
    return contains(SuppressorPolicy.PISTOL_TYPES, fullType)
end

function SuppressorPolicy.canConvert(chokeFacts, bottleFacts, tapeFacts)
    if not SuppressorPolicy.isEligibleChoke(chokeFacts) then return false end
    if not SuppressorPolicy.isEmptySodaBottle(bottleFacts) then return false end
    if not SuppressorPolicy.isUsableTape(tapeFacts) then return false end
    return true
end

function SuppressorPolicy.conversionDisplayName()
    return SuppressorPolicy.DISPLAY_NAME
end

return SuppressorPolicy
