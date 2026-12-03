# Modelus

Modelus is a Project Zomboid mod whose active behavior is implemented in Lua. It uses the game's normal launcher and requires no custom Java launcher, bridge, or JAR.

**Improvised Suppressor:** Right-click a choke with an empty soda bottle and duct tape to make a suppressor.

## Layout

```text
mods/modelus/common/media/lua/   Mod behavior, UI, and game integration
mods/modelus/common/media/lua/shared/modelus-core/  Internal shared Lua utilities
mods/modelus/common/mod.info     Mod metadata and version source of truth
tests/lua/                       Lua 5.1 policy, runtime, and catalog tests
java/                            Retained historical Java sources; not shipped or required
```

The Lua catalog files are maintained directly and retain their existing runtime names. The weight catalog uses a multiplier of `0.01` (1% of vanilla weight), but runtime coverage is intentionally partial: only catalog-listed ordinary noncustom `InventoryItem` instances carried by the local player, including items in nested bags, are reduced. Hand weapons, food, drainable combo items, inventory containers, fluid-containing items, and preexisting custom-weight instances are excluded. Weapon reduction is not supported. Reduced instances restore their original weights when they leave the carried inventory, within at most 30 local-player update callbacks; this is a callback-count bound, not a fixed duration. Save/load starts from vanilla instance weights and reapplies the reduction on game start. This does not alter quantities, capacities, or save metadata.

The catalog now has 273 bounded candidate types, including 66 verified ordinary-item additions such as Splint, sheets, plates, empty baking pans, everyday materials, and plastic or wooden utensils. Catalog membership is not a guarantee that every item instance is reducible: native classes, custom weight, fluid contents, and other existing safety checks still apply. Pan, Fork, and Spoon weapon types remain unsupported; fluid Bowl and Pot types, clothing, and food outputs are not added. For tracked fuel-dependent candidates such as Sheet, a client-only integration preserves native fuel-duration calculations from the original instance weight. Those new combustible types fail closed if the native Camping integration cannot be installed. The ordinary reducer writes no `customWeight`, script definition, or persistent weight override. Run `lua tests/lua/run.lua` for catalog and instance lifecycle checks; native fuel actions, cooking outputs, and save/restart behavior still require the documented in-game validation.

Separately from the carried catalog, Modelus changes the shared `Base.Coffee2` script weight from 1.0 to 0.01 throughout the enabled single-player world, including external storage and ground items. Native consumption and portions remain unchanged. Drinks using coffee as a recorded extra ingredient can also become lighter through the native recipe weight calculation. After a full restart with Modelus disabled, ordinary coffee uses the vanilla definition again.

## Hiking Backpack Reduction

The four vanilla hiking backpack variants—`Base.Bag_NormalHikingBag` and
`Base.Bag_HikingBag_Travel` (Hiking Bag), and `Base.Bag_BigHikingBag` and
`Base.Bag_BigHikingBag_Travel` (Big Hiking Bag)—are updated when carried,
including existing, newly acquired, worn, and nested items. World and external
containers are not scanned. Their native weight reduction becomes 100, so
contents no longer add to equipped encumbrance; empty shell weight does not
change. The two Hiking Bag variants increase inner capacity from 20 to 50;
the two Big Hiking Bag variants retain capacity 22. Native tooltip and inventory
panel capacity displays can differ (typically 48 and 50 respectively) because
the tooltip accounts for the shell. Unlike the preceding non-persistent
WeightReducer behavior, reduction and changed capacity persist on the backpack instance.

The same carried-item behavior applies to all six vanilla waist packs:
`Base.Bag_FannyPackFront`, `Base.Bag_FannyPackBack`,
`Base.Bag_FannyPackFront_Hide`, `Base.Bag_FannyPackBack_Hide`,
`Base.Bag_FannyPackFront_Tarp`, and `Base.Bag_FannyPackBack_Tarp`.
Their inner capacity increases from 1 to 50 and weight reduction becomes 100.
The native tooltip typically displays 49 while the inventory panel displays 50,
because the tooltip accounts for the shell. Changes persist on each instance
after dropping it, saving and reloading, or disabling Modelus. Changing front/back
orientation creates a new instance that is normalized on a subsequent scan.

Back up your save before the first load with this feature. Dropping the bag,
saving and reloading, or disabling Modelus does not restore its previous
reduction or capacity. Restoring a pre-feature backup also loses progress made after that
backup.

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

The shared Lua core is an internal library, not a separate mod. Check it before implementing a common mechanism; feature policy, recovery, persistence, event lifecycle, and native action decisions remain with the owning feature.

```lua
local Diagnostics = require "modelus-core/Diagnostics"
local Inventory = require "modelus-core/Inventory"

Inventory.walkGuarded(container, function(item, depth)
    -- Keep feature-specific eligibility and effects here.
end)
```

The seven explicit modules and their current consumers are:

- `modelus-core/Tables`: `Tables.hasEntries(values)` detects any table key, including sparse keys and false-valued entries; non-tables are programmer errors. Used by Nearby Loot.
- `modelus-core/Diagnostics`: `Diagnostics.log(component, level, message)` retains validated INFO/WARN/ERROR reports, sanitization, and a 1024-byte line limit. `Diagnostics.writeLine(message, maxBytes)` emits one sanitized, bounded raw line (1024 bytes by default; explicit limits are 1–2048). `Diagnostics.debug(component, message)` prints `[Modelus][<component>] ...` only when the protected `getDebug()` gate is truthy; disabled or failing gates do not stringify the message. All migrated runtime log sinks use this module. Sink/gate failures return false and do not own feature recovery, suspension, or deduplication. Auto Loot keeps its 2048-byte report budget; the Auto Tidy recorder retains its separate schema, limits, and fallback behavior.
- `modelus-core/Varargs`: `Varargs.pack(...)` stores exact tuple length in `n`; `Varargs.unpack(values, first, last)` preserves explicit nils and supports slices. Used by Auto Loot Sources, Auto Tidy Runtime, Nearby transfer/pane/page wrappers, Weight Reducer Fuel, and Weight Reducer. Weight Reducer's historical untagged argument table intentionally retains its existing length semantics.
- `modelus-core/Numbers`: `Numbers.isFinite(value)` and `Numbers.isNonNegativeInteger(value)` validate without coercion. Used by Auto Drink, Clothing Comfort, Consolidation and Tailoring policies, Auto Loot Sources, Nearby Loot Model, and Auto Tidy Origins. Feature thresholds, ranges, and safety decisions remain local.
- `modelus-core/Lists`: `Lists.values(list)` copies native `size/get` lists or Lua arrays; `Lists.containsArray`, `Lists.contains`, and `Lists.appendUnique` provide equality-based primitives. Used by Change Bandage, Auto Tidy Runtime/Origins, and Item Selection. Each consumer keeps its original capability guards, dispatch preference, and error behavior.
- `modelus-core/ItemSelection`: `ItemSelection.getSelectedItem()` resolves exactly one distinct selected reference from the player-zero inventory UI; `ItemSelection.getEquippedItem()` returns the primary-hand item only. Auto Loot uses it, while the old Item Identification path/global remains a compatibility adapter.
- `modelus-core/Inventory`: `walkGuarded(container, onItem)` performs native-order, per-read-protected method-based traversal without deduplication; `walkDistinct(container, onItem, order)` deduplicates identities and supports `"pre"` or `"post"` visitation. Auto Eat/Drink use guarded traversal; Auto Consolidate uses post-order and Auto Tailoring pre-order. Their candidate filters, resource rules, and recovery behavior remain feature-owned.

All modules live under `mods/modelus/common/media/lua/shared/modelus-core/` and return local tables; they add no event registrations, saved state, global service locator, or global API polyfills. The restricted-host tests and optional installed-source fixtures exercise Lua contracts with doubles; they do not certify Kahlua bindings or replace an authorized in-game single-player validation. Deployment and live acceptance remain separate approval gates.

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

## Change bandage

On an injured, stitched, or splinted part that is already bandaged, choose **Change bandage** from its health context menu and select a native-eligible material type. Materials are discovered from the game's reachable inventory and loot containers, including one nested-container level; native item names and icons are retained. The selected type is prepared, the existing dressing is removed, and the replacement is applied through native timed actions. Native handling determines the old dressing output.

Dirty or infected materials are not silently filtered when the game permits them. A healed bandaged part does not offer the action. This is not an atomic swap: interruption after removal can leave the wound uncovered.

Run the installed-source checks with `MODELUS_VANILLA_LUA_DIR` set as above. They execute installed native Lua bodies with engine doubles; they are not live-game observations. Live mouse/joypad menus, carried/loot sources, replacement effects, and interruption behavior still require in-game verification.

## Auto Loot

Select exactly one item in the player inventory and use its context-menu Auto Loot action to enable that exact full type; save to persist the selection. While the player is idle and on foot, Auto Loot scans nearby reachable containers and floor items for configured types, including contents nested at any depth in bags. An unselected bag is never transferred as a proxy for its contents. Owned, locked, or inaccessible containers are skipped; the vanilla one-tile range and transfer action remain unchanged. The inventory UI can be closed. Polling occurs every 60 eligible local-player update callbacks, not a fixed number of seconds.

## Nearby container contents

Choose **Nearby containers** from a world or inventory context menu, or click the `N` square in the native right loot-panel container strip. The existing native inventory list shows contents from reachable corpses, furniture and the native ground container in the existing reachable same-Z 3×3 footprint, including items inside nested bags and key rings. You can access a contained item without moving its parent. The player's own inventory and carried or equipped containers are excluded. Ground roots use the native floor cache refreshed by the game; viewing them does not move items. Each moved item remains tied to its original source and uses the game's native transfer or special action.

Dropping items onto the Nearby square does nothing: items remain in their original containers, with no floor fallback, transfer, or walking action. Choose a specific physical container icon as the destination instead. While Nearby is active, dropping onto the aggregate list and implicit Put/Transfer All/Transfer Same Type destinations are also refused. Physical floor icons and eligible drops outside all UI retain their separate native behavior.

Nearby is a source view, not a destination. It is details-only while selected; selecting a physical container returns to its normal native view. It does not include vehicle or animal sources, multiplayer support, or third-party-mod compatibility. Loose ground items released outside UI remain on the ground; items inside ground bags or rings and other eligible records retain native world-drop behavior. No source row becomes eligible merely because it is displayed: real-source validation still applies. A live Auto Tidy transaction blocks a Nearby transfer. Native walking, action durations, transformations, cancellation, and partial batch behavior remain authoritative; a cancelled batch is not retried or made transactional.

Run `lua tests/lua/run.lua` for portable checks and set `MODELUS_VANILLA_LUA_DIR` to the installed game's `media/lua` directory to run the native-source suite. In-game checks are still required for the actual B42 UI hit-testing and rendering, same-name items from multiple sources, native selection/dragging, physical bag/floor destinations, Nearby-square no-op in active and inactive modes, world drops versus unrelated UI, native heavy/body actions, cancellation, window resizing/icon sizes, and Auto Tidy coexistence. Source fixtures do not certify engine event delivery or live placement behavior.

## Clothing Comfort

When the local single-player character has both Nimble and Strength at level 5 or higher, Modelus temporarily sets positive discomfort modifiers on native Clothing and AlarmClockClothing script definitions to zero. This includes unworn and unowned garments; the native discomfort tooltip row for those garments disappears while qualified and returns after restoration. Because definitions are shared, other instances and NPCs can observe the same source change. This is not per-instance behavior and third-party-mod compatibility is not promised.

Inventory containers are excluded, including visually garment-like chest rigs. No clothing category or protection filter is applied. Other discomfort causes and unrelated clothing penalties remain native. Existing DISCOMFORT/STRESS are not reset or compensated, so stress may continue during native recovery. Original script values are restored on perk loss, death, character replacement, and return to the main menu; restart reloads the original definitions. Restart after deployment; live reload is unsupported.

Run `lua tests/lua/run.lua`, `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`, `pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly`, and `pwsh -NoProfile -File tests/deploy_validation_test.ps1`. Lua doubles verify modeled transitions only. Native binding, exact source restoration at discomfort factors 0, 0.7, 1 and 2, same-frame model rebuilds, source/cache measurements, other discomfort causes, and the lifecycle matrix require an authorized in-game single-player validation; these checks have not been certified by the Lua suite.

For live validation, record the installed game version, `isClient()`/`isServer()`, mod version, native source getters, discomfort cache and stats. In an isolated dry, thermally neutral, awake save without DESENSITIZED, test `Base.Hat_Army` at Nimble/Strength 4/5, 5/4, 5/5 and 6/6; repeat with `Base.Bag_ChestRig_Tarp` and confirm its container source stays unchanged (expected container contribution about 0.05 at factor 1). Capture every positive Clothing/AlarmClockClothing raw value before activation and require exact same-registry equality after loss at factors 0, 0.7, 1 and 2, over multiple cycles; confirm neither the live factor nor SandboxVars changes. Trigger equip, repair/patch removal, wash and hair actions that synchronously rebuild the model, checking masked sources at the same-frame native cache consumption rather than only next tick. Compare matched wetness, temperature, bed/floor sleep, vehicle and corpse-dragging causes; accumulate discomfort before qualification and verify no stat/stress reset while native recovery continues. Exercise perk changes, equipment changes, death/new character, menu, save/restart, switching saves in one process, and reload/qualification; check the approved shared tooltip effect on an unworn same-type garment. If precise same-frame observation or exact restoration cannot be measured, leave that result unverified.

## Auto Reload and Unjamming

Auto Reload reloads an empty primary-hand firearm when reserve ammunition is available, including ammunition in nested inventory containers. Jammed primary firearms use the game's native rack action even while aiming and without reserve ammunition; native unjamming failures and re-jamming probabilities are preserved. After an action disappears from the queue, another attempt waits at least 60 local-player update callbacks (not a fixed duration). Restart the game after deploying; live Lua reload is not supported.

## Auto Tidy

Auto Tidy is enabled by default per character and can be toggled from an inventory context menu. It scopes restoration to supported inventory-context firearm operations (magazine and ammunition handling, racking, and weapon-part attach/detach), eating, opening food for eating, drinking, native single/all clothing repair, and Modelus AutoTailoring jobs. After authoritative completion and queue idleness, it returns surviving borrowed items—including thread, needles, and unconsumed reserved resources—to their exact captured original container or floor location when it remains accessible. Consumed items are not recreated or substituted. Native repair effects remain authoritative. The Disorganized trait suppresses borrowed-item returns; interruption, death, cancellation, later player or Modelus queue activity, and unavailable origins cancel restoration rather than guessing. Transactions are transient and do not resume after loading.

The wrapped native entrypoints are `onEjectMagazine`, `onInsertMagazine`, `onRackGun`, `onLoadBulletsIntoFirearm`, `onUnloadBulletsFromFirearm`, `onLoadBulletsInMagazine`, `onUnloadBulletsFromMagazine`, `onRemoveUpgradeWeapon`, `onUpgradeWeapon`, `eatItem`, `onDrinkFluid`, `onDrinkForThirst`, `repairClothing`, and `repairAllClothing`. Automatic tailoring jobs are enclosed as one operation, including optional patch removal and fallback padding. Dependent automatic tailoring stages are submitted only after successful native completion, so the next stage validates post-effect clothing state rather than racing native completion. Existing worn-only eligibility, original protection baseline, native restoration/padding behavior and no-restoration-after-genuine-abort contract remain. With Auto Tidy installed and enabled, automatic consolidation is also one managed operation: it owns nested-item preparation, consolidation, and any eligible restoration, and waits until the preceding Tidy transaction has retired. If Tidy is absent, uninstalled, or disabled, the existing standalone consolidation scheduling remains. General equip/unequip, drag/drop, placement, manual wear, and `onEatItems` are not wrapped. No restoration is attempted after interruption, for Disorganized players, or when the exact original destination is unavailable.

Replacement tracking is limited to an opened-food output whose exact consumed input and created output references are verified by the native crafting data. It does not cover arbitrary replace-on-use/deplete containers, unrelated crafting outputs, manual transfers/equips, arbitrary timed actions, multiplayer, or third-party mods. Run `lua tests/lua/run.lua` and, with the installed game sources, `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`. In-game B42.22.2 scenarios for equipment, containers, floor geometry, replacement lineage, interruption, and automation coexistence remain required and are not claimed as verified by source tests.

### Tailoring restoration diagnostics (introduced in 0.15.2)

This is a bounded, default-on evidence-gathering release for investigating reported tailoring-resource locations. It does not establish a cause or claim to repair gameplay. `AutoTidyTrace` records correlate item references, operation entry/bypass, transfer-origin commitment, action lifecycle, restoration decisions, and observed terminal locations; diagnostic output is not proof of a successful live return.

Version 0.15.7 adds bounded AutoTailoring evidence and corrects diagnostic material totals and continuation outcomes; it is not a gameplay-cycle fix. In the inspected 0.15.6 capture, successful continuation ordering was observed for that segment, but repeated work on the same body part versus legitimate work on different parts remains unresolved. Idle `clearQueue` records are not tailoring jobs and do not identify a conflicting caller. The old `materials=0` values did not prove material exhaustion.

Tailoring job records correlate a transient `job` identity with the native garment `itemId`, readable `part`, and one-based covered-list `partIndex`; the index is the garment's covered-list position, not a global enum ordinal. State records distinguish observed post-completion hole, patch, protection, condition, and Tailoring level from `expectedScratch`/`expectedBite` predictions. Polls report total material items plus cotton, denim, and leather counts. Resource records identify the actual fabric/thread/needle, inventory membership, container, and remaining uses at observed boundaries. The existing per-transaction and standalone budgets and line limits still apply; `trace.limit`, missing records, or truncated identities make a capture incomplete evidence.

Transaction IDs are in-memory diagnostic associations, not proof that an operation is still active: a record may carry an association retained from an earlier operation, and a record may be suppressed when its associated transaction budget is exhausted. An ID alone cannot establish transaction liveness. Correlate tailoring attempts by `job` + garment `itemId` + `partIndex`.

For a fresh capture, deploy only after independent verification and explicit operator authorization, close the game, then fully restart and confirm the displayed version is 0.15.7. Reproduce the exact reported interaction first, avoid unrelated inventory actions, and preserve the full console plus matching timestamped debug log. Group selected/queued/state/stage/cleanup records by job and then garment `itemId` + `partIndex`; compare successive observed post-effect garment state, material uses, skill, and candidate polls. Capture through several idle eligible polls with zero candidates or document a repeated unchanged same-part selection. If records are missing, limited, or the interaction stops earlier, retain an unresolved verdict. Do not alter patches, refund materials, or infer historical resource origins.

After a full game restart with this version, reproduce the exact reported interaction first (manual single repair, manual all-parts repair, or AutoTailoring). Before the attempt, record the identity, remaining uses, and container of a partly used thread spool and needle, plus a same-type control spool in another bag and the garment state. Avoid moving items or performing other inventory actions until the queue drains or the trace records an abort, then preserve the fresh console and debug log. Existing stranded items have no persisted origin; move them manually to the intended bags before a new attempt and never infer their original location from item type. Portable and installed-source Lua checks use engine doubles and do not establish in-game callback order or successful gameplay.

### Automatic tailoring

Automatic tailoring targets only the exact clothing identities currently present in the player's worn-items registry. Worn garments may also appear in root inventory and remain eligible; all otherwise eligible worn layers are retained. Carried materials may be sourced from inventory bags, but carried, reserve, or merely hand-held garments are not automatic targets. If a selected garment is no longer worn before preparation, execution, completion, or fallback insertion, that automatic stage is rejected. Deliberate manual repair of unworn clothing remains supported.

Source-backed checks are not live gameplay acceptance. Fresh in-game verification must confirm post-completion stage ordering, stable improved protection, native material use, and surviving thread/needle returns to their original bags. Old origin locations are not persisted, so place supplies in known bags before testing; no historical refunds, patch rollback, or inferred recovery is performed.

The historical report of a patch being applied to unworn clothing is unconfirmed: the earlier capture did not record the garment identity or worn state. New tailoring traces identify the target item and record current worn checks at relevant boundaries. Prior patches and material use are not automatically removed or refunded because historical automatic work cannot be distinguished from legitimate manual repair. The captured 0.15.4 resource-loss sequence shows an external queue insertion after a completed repair, followed by aborted restoration; it does not identify the caller, so Auto Consolidate cannot be attributed as the source. In the native timed-action lifecycle, `perform` advances the queue and can start/validate the next action before the current action's `complete` applies its effects. A queued dependent repair can therefore be checked against the still-existing old patch and trigger the native reset/cancellation path. Automatic tailoring now waits for successful completion before submitting its dependent stage. Fresh in-game restoration evidence is required before claiming the correction succeeds in gameplay.

## Automatic food and drink consumption

Auto Eat considers eligible perishable food first, then other eligible ready-to-eat food, including verified shelf-stable types, and uses the four original bagged potato-chip types only as backups. Dry macaroni, pasta, and ramen are excluded. Supported sealed cans are opened only when no eligible ready-to-eat food remains, using the existing canned-food identity checks. Portions, the hunger threshold, and the polling interval are unchanged. Food and fluid drinks are submitted through the current native inventory-menu operations, which prepare nested carried items in the root inventory before the native timed action. Auto Drink supports directly usable B42 fluid containers, including safe water and soda, as well as the existing hydrating `Food` path. Fluid requests consume the full selected container; native fullness limits, cancellation, and progressive partial effects remain authoritative. Unemptyable sealed fluid containers are skipped; automatic fluid-opening recipes are not added.

These operations are observed by the supported Auto Tidy adapters when enabled. Native item-return actions remain authoritative, including Disorganized behavior; request submission does not imply that native consumption completed. Run the portable checks with `lua tests/lua/run.lua` and installed-source checks with `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`. Source tests use engine doubles and do not certify live stat or fluid changes.

Auto Eat writes bounded `autoeat-v1` summaries through the existing `[Modelus][AutoEatTrace]` log. They report the first blocking check, native callback and read-only queue observations without character names, inventory IDs, raw errors, health or save paths. The `q`, `m`, `s`, and `d` fields indicate whether the queue, movement, selection, and dispatch stages were reached; `not_checked` is not a negative result. A returned callback or a missing observed action does not establish consumption or failure. A surviving item's hunger-value change may be compatible with partial consumption, including cancellation, but does not prove completion; unavailable or missing evidence is inconclusive.

After deployment and restart, verify root-inventory and two-level-bag food (including partial portions) and `Base.WaterBottle`/`Base.Pop` fluid consumption with Auto Tidy enabled and disabled. Record item identity/quantity or fluid volume and hunger/thirst before and after; also verify cancellation, fullness, mask, and occupied-hands behavior. Live checks have not been performed as part of this implementation.
