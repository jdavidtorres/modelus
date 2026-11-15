# Modelus

Modelus is a Project Zomboid mod whose active behavior is implemented in Lua. It uses the game's normal launcher and requires no custom Java launcher, bridge, or JAR.

## Layout

```text
mods/modelus/common/media/lua/   Mod behavior, UI, and game integration
mods/modelus/common/media/lua/shared/modelus-core/  Internal shared Lua utilities
mods/modelus/common/mod.info     Mod metadata and version source of truth
tests/lua/                       Lua 5.1 policy, runtime, and catalog tests
java/                            Retained historical Java sources; not shipped or required
```

The Lua catalog files are maintained directly and retain their existing runtime names. The weight catalog uses a multiplier of `0.01` (1% of vanilla weight), but runtime coverage is intentionally partial: only catalog-listed ordinary noncustom `InventoryItem` instances carried by the local player, including items in nested bags, are reduced. Hand weapons, food, drainable combo items, inventory containers, fluid-containing items, and preexisting custom-weight instances are excluded. Weapon reduction is not supported. Reduced instances restore their original weights when they leave the carried inventory, within at most 30 local-player update callbacks; this is a callback-count bound, not a fixed duration. Save/load starts from vanilla instance weights and reapplies the reduction on game start. This does not alter quantities, capacities, or save metadata.

The catalog now has 272 bounded candidate types, including 65 verified ordinary-item additions such as sheets, plates, empty baking pans, everyday materials, and plastic or wooden utensils. Catalog membership is not a guarantee that every item instance is reducible: native classes, custom weight, fluid contents, and other existing safety checks still apply. Pan, Fork, and Spoon weapon types remain unsupported; fluid Bowl and Pot types, clothing, and food outputs are not added. For tracked fuel-dependent candidates such as Sheet, a client-only integration preserves native fuel-duration calculations from the original instance weight. Those new combustible types fail closed if the native Camping integration cannot be installed. No `customWeight`, script definition, or persistent weight override is written. Run `lua tests/lua/run.lua` for catalog and instance lifecycle checks; native fuel actions, cooking outputs, and save/restart behavior still require the documented in-game validation.

## Dual Back Slots

Modelus adds a permanent **Back 2** hotbar slot for a second long weapon while preserving the vanilla **Back** slot. Attach one weapon to each slot and use the normal Project Zomboid draw and stow actions; this does not add dual-wielding, straps, or combat bonuses. The second weapon keeps its weapon family's vanilla orientation and is shifted laterally outward; this does not guarantee every combination will look parallel. Compatible attachment types are BigWeapon, BigBlade, Rifle, Shovel, and Sword; baseball bats and spears use Shovel. The new slot is appended to preserve existing save indices. Number-key hotkeys remain the vanilla 1–8; if Back 2 is beyond slot 8, use the hotbar interface.

Auto Cook has been removed.

The dual-back Lua tests include an integration suite that loads the installed vanilla hotbar and character-model attachment data. Set `MODELUS_VANILLA_LUA_DIR` to the game's `media/lua` directory to run it explicitly; without an installed game, the suite reports a skip. Restart the game after deploying the mod; live Lua reload is not supported.

## Install and deploy

Enable Modelus in the game's mod menu and start Project Zomboid normally. For local deployment from this repository:

```powershell
pwsh ./deploy.ps1
```

The script validates and stages the Lua mod before replacing the installed copy, preserving the previous copy as a backup. To validate without resolving the Windows profile or writing to the game installation:

```powershell
pwsh ./deploy.ps1 -ValidateOnly
```

## Tests

### Internal Lua core

The internal `modelus-core` modules are loaded explicitly by the migrated pilots:

```lua
local Tables = require "modelus-core/Tables"
local Diagnostics = require "modelus-core/Diagnostics"

if Tables.hasEntries(records) then
    Diagnostics.log("NearbyLoot", "INFO", "Records are available")
end
```

`Tables.hasEntries(values)` returns true when a table has any key, including sparse keys and false-valued entries; non-table inputs are programmer errors. `Diagnostics.log(component, level, message)` accepts a nonempty alphanumeric/underscore/hyphen component and `INFO`, `WARN`, or `ERROR`, emits one sanitized line of at most 1024 bytes, and returns true only when the print sink completes. Invalid labels or sink/conversion failures return false. Use `Core` only for core-owned reports; feature failures retain feature attribution. Diagnostics are contextual output, not root-cause classification, and do not guarantee stack traces. Recovery, suspension, and deduplication remain feature-owned. This is an internal library, not an independently installable mod; only Nearby transfers, Weight Reducer, and Auto Tailoring are migrated in this slice. No global catch-all is installed.

The core suite exercises the production modules in restricted Lua environments; it does not certify all Kahlua bindings. Run the documented single-player B42 checks in-game before claiming runtime compatibility.

Run the Lua suite from the repository root. It uses native `setfenv` on Lua 5.1 and includes a test-runner compatibility shim for newer Lua versions:

```bash
lua tests/lua/run.lua
pwsh -NoProfile -File tests/deploy_validation_test.ps1
```

Nearby container verification also uses the optional installed native-source suite:

```bash
MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua
```

That suite checks native Lua contracts with explicitly identified doubles, not a live single-player run. In-game, verify identity/counts for ordinary items and bags; explored and unexplored corpse/furniture sources; stale items, full destinations, repeated native drags, range/Z/wall boundaries, Auto Tidy absent/idle/active, close/reopen and death. Record the installed game version, `isClient()`/`isServer()` values, and before/after item IDs. These scenarios remain unverified until executed in-game.

The Lua tests exercise policy and runtime behavior with game API doubles; actual Project Zomboid API/event behavior still requires in-game verification.

To require the vanilla integration suite rather than allowing it to skip:

```bash
MODELUS_VANILLA_LUA_DIR="/path/to/ProjectZomboid/media/lua" lua tests/lua/run.lua
```

## Auto Loot

Select exactly one item in the player inventory and use its context-menu Auto Loot action to enable that exact full type; save to persist the selection. While the player is idle and on foot, Auto Loot scans nearby reachable containers and floor items for configured types, including contents nested at any depth in bags. An unselected bag is never transferred as a proxy for its contents. Owned, locked, or inaccessible containers are skipped; the vanilla one-tile range and transfer action remain unchanged. The inventory UI can be closed. Polling occurs every 60 eligible local-player update callbacks, not a fixed number of seconds.

## Nearby container contents

Choose **Nearby containers** from a world or inventory context menu, or click the `N` square in the native right loot-panel container strip. The existing native inventory list shows direct contents from reachable corpses and furniture in the existing same-Z 3×3 scan. It uses the same native pane, including selection, stacks, sorting, scrolling, tooltips and outgoing drag-and-drop. Bags are listed as direct items and are not recursively expanded. Each moved item remains tied to its original source and uses the game's native transfer or special action.

Dropping items onto the Nearby square does nothing: items remain in their original containers, with no floor fallback, transfer, or walking action. Choose a specific physical container icon as the destination instead. While Nearby is active, dropping onto the aggregate list and implicit Put/Transfer All/Transfer Same Type destinations are also refused. Physical floor icons and eligible drops outside all UI retain their separate native behavior.

Nearby is a source view, not a destination. It is details-only while selected; selecting a physical container returns to its normal native view. The view covers direct contents of reachable corpses and furniture in the existing same-Z 3×3 source footprint. It does not include floor/vehicle/animal source expansion, recursive bag browsing, multiplayer, third-party-mod compatibility, or changes to Auto Loot policy or Auto Tidy design. A live Auto Tidy transaction blocks a Nearby transfer. Native walking, action durations, transformations, cancellation, and partial batch behavior remain authoritative; a cancelled batch is not retried or made transactional.

Run `lua tests/lua/run.lua` for portable checks and set `MODELUS_VANILLA_LUA_DIR` to the installed game's `media/lua` directory to run the native-source suite. In-game checks are still required for the actual B42 UI hit-testing and rendering, same-name items from multiple sources, native selection/dragging, physical bag/floor destinations, Nearby-square no-op in active and inactive modes, world drops versus unrelated UI, native heavy/body actions, cancellation, window resizing/icon sizes, and Auto Tidy coexistence. Source fixtures do not certify engine event delivery or live placement behavior.

## Clothing Comfort

When the local single-player character has both Nimble and Strength at level 5 or higher, Modelus temporarily sets positive discomfort modifiers on native Clothing and AlarmClockClothing script definitions to zero. This includes unworn and unowned garments; the native discomfort tooltip row for those garments disappears while qualified and returns after restoration. Because definitions are shared, other instances and NPCs can observe the same source change. This is not per-instance behavior and third-party-mod compatibility is not promised.

Inventory containers are excluded, including visually garment-like chest rigs. No clothing category or protection filter is applied. Other discomfort causes and unrelated clothing penalties remain native. Existing DISCOMFORT/STRESS are not reset or compensated, so stress may continue during native recovery. Original script values are restored on perk loss, death, character replacement, and return to the main menu; restart reloads the original definitions. Restart after deployment; live reload is unsupported.

Run `lua tests/lua/run.lua`, `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`, `pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly`, and `pwsh -NoProfile -File tests/deploy_validation_test.ps1`. Lua doubles verify modeled transitions only. Native binding, exact source restoration at discomfort factors 0, 0.7, 1 and 2, same-frame model rebuilds, source/cache measurements, other discomfort causes, and the lifecycle matrix require an authorized in-game single-player validation; these checks have not been certified by the Lua suite.

For live validation, record the installed game version, `isClient()`/`isServer()`, mod version, native source getters, discomfort cache and stats. In an isolated dry, thermally neutral, awake save without DESENSITIZED, test `Base.Hat_Army` at Nimble/Strength 4/5, 5/4, 5/5 and 6/6; repeat with `Base.Bag_ChestRig_Tarp` and confirm its container source stays unchanged (expected container contribution about 0.05 at factor 1). Capture every positive Clothing/AlarmClockClothing raw value before activation and require exact same-registry equality after loss at factors 0, 0.7, 1 and 2, over multiple cycles; confirm neither the live factor nor SandboxVars changes. Trigger equip, repair/patch removal, wash and hair actions that synchronously rebuild the model, checking masked sources at the same-frame native cache consumption rather than only next tick. Compare matched wetness, temperature, bed/floor sleep, vehicle and corpse-dragging causes; accumulate discomfort before qualification and verify no stat/stress reset while native recovery continues. Exercise perk changes, equipment changes, death/new character, menu, save/restart, switching saves in one process, and reload/qualification; check the approved shared tooltip effect on an unworn same-type garment. If precise same-frame observation or exact restoration cannot be measured, leave that result unverified.

## Auto Reload and Unjamming

Auto Reload reloads an empty primary-hand firearm when reserve ammunition is available, including ammunition in nested inventory containers. Jammed primary firearms use the game's native rack action even while aiming and without reserve ammunition; native unjamming failures and re-jamming probabilities are preserved. After an action disappears from the queue, another attempt waits at least 60 local-player update callbacks (not a fixed duration). Restart the game after deploying; live Lua reload is not supported.

## Auto Tidy

Auto Tidy is enabled by default per character and can be toggled from an inventory context menu. It scopes restoration to supported inventory-context firearm operations (magazine and ammunition handling, racking, and weapon-part attach/detach) and eating, opening food for eating, and drinking. It restores affected hand and worn equipment, and returns surviving borrowed items only when the original container or floor location remains accessible. Native return actions remain enabled and take precedence. The Disorganized trait suppresses borrowed-item returns; interruption, death, cancellation, later player or Modelus queue activity, and unavailable origins cancel restoration rather than guessing. Transactions are transient and do not resume after loading.

The wrapped native entrypoints are `onEjectMagazine`, `onInsertMagazine`, `onRackGun`, `onLoadBulletsIntoFirearm`, `onUnloadBulletsFromFirearm`, `onLoadBulletsInMagazine`, `onUnloadBulletsFromMagazine`, `onRemoveUpgradeWeapon`, `onUpgradeWeapon`, `eatItem`, `onDrinkFluid`, and `onDrinkForThirst`. General equip/unequip, drag/drop, placement, manual wear, and `onEatItems` are not wrapped.

Replacement tracking is limited to an opened-food output whose exact consumed input and created output references are verified by the native crafting data. It does not cover arbitrary replace-on-use/deplete containers, unrelated crafting outputs, manual transfers/equips, arbitrary timed actions, multiplayer, or third-party mods. Run `lua tests/lua/run.lua` and, with the installed game sources, `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`. In-game B42.22.2 scenarios for equipment, containers, floor geometry, replacement lineage, interruption, and automation coexistence remain required and are not claimed as verified by source tests.
