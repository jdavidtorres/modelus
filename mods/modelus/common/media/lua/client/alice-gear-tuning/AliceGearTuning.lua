local Reconciler = require "modelus-core/CarriedContainerReconciler"
local Definitions = require "modelus-core/ContainerDefinitionTuning"

local packs = {"Base.Bag_ALICEpack", "Base.Bag_ALICEpack_Army", "Base.Bag_ALICEpack_DesertCamo"}
local belts = {"Base.Bag_ALICE_BeltSus", "Base.Bag_ALICE_BeltSus_Green", "Base.Bag_ALICE_BeltSus_Camo"}
local reductionTypes, capacities, definitions = {}, {}, {}
for _, fullType in ipairs(packs) do
    reductionTypes[fullType], capacities[fullType] = true, 35
    definitions[fullType] = {RunSpeedModifier = 0.99}
end
for _, fullType in ipairs(belts) do
    reductionTypes[fullType], capacities[fullType] = true, 20
    definitions[fullType] = {RunSpeedModifier = 0.99, CombatSpeedModifier = 1.03, MaxItemSize = 2}
end
Reconciler.install(reductionTypes, capacities, "AliceGearTuning")
Definitions.install(definitions, "AliceGearTuning")
