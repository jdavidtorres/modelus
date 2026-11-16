ModelusItemIdentification = ModelusItemIdentification or {}

local ItemSelection = require "modelus-core/ItemSelection"
ModelusItemIdentification.getSelectedItem = ItemSelection.getSelectedItem
ModelusItemIdentification.getEquippedItem = ItemSelection.getEquippedItem
