# Auto Tidy implementation plan

Revision: 0.1 — investigation complete; proposed bounded implementation, NOT approved for execution.

## Objective

Add an original, single-player, Lua-only Modelus feature that restores equipment and returns temporarily borrowed items after supported operations. Preserve explicit player choices, exact item identity, vanilla action effects, and existing Modelus automation. Provide a persistent toggle per character.

This is not a source port of Tidy Up Meister. Its Workshop description is behavioral reference only; its implementation was not available locally. This revision deliberately distinguishes verified feasibility from product coverage still requiring approval.

## Scope

Proposed first-release scope, requiring orchestrator/user approval as a whole:

- Inventory-context firearm operations: rack; insert/eject magazine; load/unload firearm; load/unload magazine; attach/detach weapon part.
- Inventory-context eating, opening food for eating, and drinking, including temporarily removed eating masks.
- Restore primary and secondary hands, including initially empty hands and a two-handed original item. Restore worn slots affected by those supported preparations. Already-restored native equipment is a no-op.
- Return surviving borrowed items to their exact original container. Restore borrowed world inventory items to their original square, offsets and X/Y/Z rotations.
- Follow a replacement only when a supported food-opening action provides its actual created item references. Partially consumed food retaining its identity is not a replacement.
- Per-character inventory-context toggle, proposed enabled by default. Proposed cancellation policy: no restoration after interruption. Proposed Disorganized policy: preserve vanilla's exclusion from automatic item return; equipment restoration remains enabled.
- Complement native return actions rather than disable or replace them.

### Non-goals

- Universal compatibility with arbitrary timed actions, heuristics that treat every transfer/equip as temporary, multiplayer, other-mod support, third-party compatibility APIs, Mod Options panel, dismantling-output collection, or generic crafting-output relocation.
- Returning an empty container produced by arbitrary Java replace-on-use/deplete paths: no verified Lua provenance callback was found. Approval of this exclusion is a release blocker if “replacements” means every such case.
- Interruption recovery; persistence/resumption of unfinished restoration transactions across loading; finding a new destination when the original one is unavailable; walking the character back to an old location.
- Changes to existing AutoEat/AutoReload/AutoLoot/Tailoring/Consolidate behavior, cleanup of Java legacy, deployment, commits or deployment execution.

## Source Evidence

### Repository

- `AGENTS.md`: single player, Lua-only behavior under `mods/modelus/common/media/lua/`; native API behavior requires in-game validation; version metadata/display must match. Existing unrelated working-tree changes must be preserved.
- `mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua`: `loadAllowlist(player)` around 27 and `saveAllowlist(player, types)` around 42 use `player:getModData()`; `onFillInventoryObjectContextMenu(playerNum, context, items)` around 321 uses `context:addOption` and `context:setOptionChecked` around 339–342. Reuse this persistence/UI pattern, not its item-specific selection restriction.
- `mods/modelus/common/media/lua/shared/Translate/EN/ContextMenu.json`: active English context translations. Existing AutoLoot keys are asserted by deployment tests and must remain unchanged.
- `mods/modelus/common/media/lua/shared/item-identification/ItemIdentification.lua`: `getSelectedItem()` around 35 returns a single selected inventory item; `getEquippedItem()` around 60 returns only the primary hand. Neither is a full equipment snapshot API; do not extend it for this task.
- `mods/modelus/common/media/lua/client/better-condition/BetterCondition.lua:15–33`: wraps `ISEquipWeaponAction.complete`. Restoration must retain this wrapper and its weapon-condition behavior, not call an earlier cached vanilla implementation.
- `mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua:443–529`: `ModelusRemovePatch`/`ModelusRepairClothing` derive native actions; `perform()` can insert a fallback using `addAfter`. `queueJob` around 404 borrows materials through `transferIfNeeded`.
- `mods/modelus/common/media/lua/client/auto-consolidate/AutoConsolidate.lua`: `queuePair` around 128 borrows items; `ModelusConsolidateDrainable` created around 79. Its multi-update automation must not be classified as user-requested temporary preparation.
- `mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua:345+`: `ModelusAutoLootTransferAction` deliberately disables merging and revalidates source identity. Its acquisitions must not be returned.
- `mods/modelus/common/media/lua/client/auto-eat/AutoEatCans.lua:195–228`: `queueOpenAction(player, canItem, containers, attempt)` uses `ISEntityUI.HandcraftStart(..., false, false, 0)` and owns start/complete/cancel callbacks. Do not replace those callbacks or change this existing automation in this release.
- `mods/modelus/common/media/lua/shared/auto-tailoring/TailoringPolicy.lua`, `shared/auto-consolidate/ConsolidationPolicy.lua`: reusable pattern is a global Modelus policy table, pure functions, and returned table.
- `mods/modelus/common/media/lua/shared/ModelusBootstrap.lua:3–24`: prints enabled-feature summaries; modules register their own events.
- `tests/lua/run.lua`: explicit `syntaxFiles` and `suites` lists; suite files return assertion counts. `tests/lua/auto_tailoring_runtime_test.lua` supplies isolated globals and queue/native-action doubles using `setfenv`.
- `tests/lua/dual_back_vanilla_hotbar_test.lua:15–31`: established `MODELUS_VANILLA_LUA_DIR` source-discovery pattern for native-source integration tests.
- `mods/modelus/common/mod.info:7–8`: observed `modversion=0.10.5`, `versionMin=42.0.0`; `client/ModelusMainScreen.lua:17`: `Modelus v0.10.5`.
- `deploy.ps1`: already Lua-only; validates matching version strings and rejects Java/compiled payloads. No deploy-script change is justified.

### Installed game — primary source

Root: `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid`. Paths below are relative to `media/lua/`. Explorer verified the installed build as 42.22.2 (`console.txt`, revision `3d39148846`); Core initializer independently confirms 42.22/revision. Older project memories referencing 42.21 are not evidence for this install.

- `client/TimedActions/ISTimedActionQueue.lua:9–19`: `addToQueue(action)` starts the first action synchronously. `onCompleted(action)` at 60–98 removes it and immediately begins the next action. `resetQueue()` at 101–105 cancels/wipes the queue. `clearQueue()` at 46–58 also has a special “currently adding actions” branch. `tick()` at 115–130 may advance stalled actions.
- Same file: static `add(action)` at 157–201 returns the queue or nil; `addAfter(previousAction, action)` at 203–222 returns `(queue, action)` or nil. `queueActions(character, addActionsFunction, arg1..arg10)` at 224–227 creates `ISQueueActionsAction`. `queue` is a per-character array, not a function.
- `shared/TimedActions/ISBaseTimedAction.lua`: `perform()` advances the queue; `stop()` resets it; `forceCancel()` is for never-started actions. SP executes both `perform()` and authoritative `complete()`; advancing the queue is not proof that mutation has completed. Do not gate SP behavior on `isServer()`.
- `client/ISUI/ISInventoryPaneContextMenu.lua`: operation entrypoints and character argument are enumerated below. `transferIfNeeded(playerObj,item,preventTransferWorldObjects)` around 1910 queues native transfers; `equipWeapon(weapon,primary,twoHands,player,alwaysTurnOn)` around 3704 is shared with explicit equip. Neither function alone identifies temporary intent.
- `client/ISUI/ISCraftingUI.lua:3–22`: `ReturnItemToContainer(playerObj,item,cont)` schedules native return with `setAllowMissingItems(true)` and skips `CharacterTrait.DISORGANIZED`. Many eat/drink/craft menu operations already use it.
- `client/TimedActions/ISInventoryTransferAction.lua:11–127`: native validation checks identity/presence, container existence, room, removal permission, item permission, and containment. It does not generally prove nearby destination access; Modelus must add that check. Merge logic around 702–744 can combine transfers.
- `shared/TimedActions/ISEquipWeaponAction.lua`: `new(character,item,maxTimeInit,primary,twoHands,alwaysTurnOn)`; authoritative effects in `complete()`. Equipping can remove worn items and displace both hands.
- `shared/TimedActions/ISUnequipAction.lua`: `new(character,item,maxTimeInit,reason)`; native unequip can drop heavy items. `shared/TimedActions/ISWearClothing.lua`: `new(character,item)`; use native effects rather than direct equipment setters.
- `client/Entity/ISEntityUI.lua:107–133`: `HandcraftStart(player,logic,force,addToQueue,eatPercentage)` creates `ISHandcraftAction.FromLogic`, not legacy `ISCraftAction`.
- `shared/Entity/TimedActions/ISHandcraftAction.lua:89–155`: `start()` creates `self.logic`. `stop()` at 158–175 invokes BOTH cancel and complete callbacks. `perform()` at 177–205 invokes `performRecipe()` in SP before `ISBaseTimedAction.perform`. `complete()` at 207–223 invokes the complete callback. `performRecipe()` at 225–254 gets real created outputs and applies them via `Actions.addOrDropItem`.
- `CraftRecipeData:getAllCreatedItems()` is verified against the installed game class signatures and returns the actual produced instances. Use `action.logic:getRecipeData()`; the logic originally passed into `HandcraftStart` is not necessarily the execution logic.
- `shared/ActionManager.lua:4–24`: `Actions.addOrDropItem` can put outputs on the floor under inventory-capacity pressure. Do not assume a craft output entered inventory.
- `shared/TimedActions/ISDropWorldItemAction.lua:157–172`: `new(character,item,sq,xoffset,yoffset,zoffset,rotation,isMultiple)`. `isValid()` at 5–19 checks floor weight and item presence; `complete()` at 49–112 creates native world placement and handles special lit-item replacements/radios. It obtains an InventoryItem from `sq:AddWorldInventoryItem(...)`, then calls `getWorldItem()` on that item. `perform()` advances the queue separately.
- `shared/TimedActions/ISTransferAction.lua:67+`: ordinary floor transfers randomize drop offsets; therefore they cannot alone restore geometry.
- Verified game-exposed methods: `player:getPrimaryHandItem()`, `getSecondaryHandItem()`, `getWornItems()`; worn collection `size()`, `getItemByIndex(i)`, `getLocation(item)`; `item:getID()`, `getContainer()`, `getWorldItem()`, `getWorldXRotation()`, `getWorldYRotation()`, `getWorldZRotation()` and corresponding setters; world object `getSquare()`, `getOffX/Y/Z()`, `setOffset(x,y,z)`, `setExtendedPlacement(bool)`.
- World-item construction zeroes X/Y rotation and may randomize zero X/Y offsets and negative Z rotation. Correct all saved geometry AFTER native placement. Rotation units are degrees (`ISExtendedPlacementUI` sliders use 0–360).
- `OnContainerUpdate` is not a generic inventory-mutation callback; no generic Lua replacement-provenance event was verified. Matching a newly discovered item by type or inventory delta is not sufficient proof.

### Verified operation adapter matrix

All functions are on `ISInventoryPaneContextMenu`; preserve each native signature/return values and call it exactly once.

| Function | Observed line | Character resolution |
| --- | --- | --- |
| `onEjectMagazine(playerObj, weapon)` | 1932 | argument 1 |
| `onInsertMagazine(playerObj, weapon, magazine)` | 1947 | argument 1 |
| `onRackGun(playerObj, weapon)` | 1953 | argument 1 |
| `onLoadBulletsIntoFirearm(playerObj, weapon)` | 1958 | argument 1 |
| `onUnloadBulletsFromFirearm(playerObj, weapon)` | 1965 | argument 1 |
| `onLoadBulletsInMagazine(playerObj, magazine, ammoCount)` | 1993 | argument 1 |
| `onUnloadBulletsFromMagazine(playerObj, magazine)` | 2003 | argument 1 |
| `onDrinkFluid(item, percent, playerObj, openingRecipe, realItem)` | 2258 | argument 3 |
| `onDrinkForThirst(waterContainer, playerObj, percent, openingRecipe)` | 2359 | argument 2 |
| `eatItem(item, percentage, player, openingRecipe, eatPercentage)` | 3552 | `getSpecificPlayer(argument 3)` |
| `onRemoveUpgradeWeapon(weapon, part, playerObj)` | 3762 | argument 3 |
| `onUpgradeWeapon(weapon, part, player)` | 3771 | argument 3 |

Do not wrap `onEatItems` as well: it delegates to `eatItem`. `getEatingMask(playerObj,true)` around 4490 queues mask removal; eat/drink already queue its wear restoration. Do not wrap general `equipWeapon`, `onUnEquip`, drag/drop, placement or manual wear as supported operations.

## Architectural Decisions

### D1 — Provenance-scoped observation, not universal inference

Wrap only the matrix entrypoints to establish a synchronous operation context. Observe queue insertion and action lifecycle within that context. A transfer to inventory is classified as temporary ONLY inside this supported context. Generic equip/transfer methods remain semantically unchanged. This trades breadth for deterministic protection of manual intent. Approval of the bounded matrix is a product blocker; the Builder cannot broaden it silently.

### D2 — One transient transaction per character

Start only for local player 0, when enabled/alive/awake and both Lua and engine queues are idle. Nested supported calls join the outer context; separate later operations do not merge. Snapshot equipment before invoking the native operation, since `add` may start synchronously. Keep item/container references in transient memory, never player modData. State is `collecting -> running -> ready -> restoring -> finished`, with terminal `aborted`. Track action identities and authoritative completion separately from queue removal.

Only the boolean toggle is persisted. Proposed new-character default is true. Missing key means default; explicit false must remain false. No database or historical data backfill applies. Existing characters need no migration beyond lazy defaulting; unfinished transactions intentionally do not survive load/death.

### D3 — Fail closed on ambiguity or later intent

Any external queue insertion for that character outside a tracked native lifecycle/operation scope supersedes the transaction, including existing Modelus automation. It must not be blocked or removed. Reset/clear/stop/forceCancel with unfinished tracked work aborts; native idle `clearQueue()` after successful drain must not abort a ready transaction. A missing completion callback, stalled/removed action, unsupported replacement, unavailable destination, native validation failure or unexpected item location means skip/abort, never guess. No retry loop.

Lifecycle context propagation covers `start`, `perform`, `complete`, and `performRecipe` where present, allowing native follow-up actions (including craft-generated eating and queueActions callbacks) to inherit the transaction. Reentrant wrapping must restore context on errors. Preserve callback ownership and every native return value, including nil/multiple returns. Native errors remain errors; suspend/discard only Modelus bookkeeping, not vanilla behavior.

### D4 — Native actions own all inventory/equipment mutations

Restoration uses native equip/unequip/wear/transfer/drop action instances with instance-local guards, not direct equipment assignments or Remove/Add transfers. Capture the most-derived/current implementation, retaining BetterCondition. A guarded restoration that becomes invalid is a successful no-op, not a forced stop that wipes a player's queue. Mark restoration actions internal and prohibit transfer merging for tracked borrow/return actions. Never enqueue restoration from `onCompleted`, `perform`, or a craft completion callback; wait for a subsequent player update after all tracked authoritative work has completed and both queues are idle.

### D5 — Identity and origins

Record an origin once, before the first inbound transfer to main inventory: original item reference/ID, source container reference, and optionally world square plus offsets/rotations. Commit the borrow only if the native transfer actually moved that same item into main inventory. Keep original origins across repeated scoped transfers. Ignore rejected add/addAfter attempts. Items inserted into a weapon, consumed, destroyed, currently equipped, or moved elsewhere are not recreated or extracted.

Opening-food replacement adapter: for a tracked `ISHandcraftAction` belonging to an eating/drinking operation with an opening recipe, inspect real outputs after `performRecipe`. Require the action's `craftRecipe` to equal the operation's opening-recipe reference, `action.logic:getRecipeData():getAllConsumedItems()` to contain the exact borrowed subject, and the subject to have left its former container. Filter `getAllCreatedItems()` by `instanceof(item, "Food")`; only exactly one Food output still directly present in the player's main inventory can inherit the origin. Use object identity, never an arbitrary matching inventory item. Multiple candidates, unproven input association or output dropped by capacity pressure are skipped. A later native eating action using that exact output remains in the transaction. No assumption that an original item ID survives replacement.

### D6 — Complement vanilla and preserve access constraints

Run after all native return actions. An item already in its recorded container is a no-op. An item already returned to the recorded world square needs only geometry correction. A surviving item still in main inventory can be returned using a guarded native action. Any other location is not reclaimed.

For container return, require live source/destination, exact current item membership, destination capacity/permission, cycle prevention, and current access. Access is proven by destination/containing-item chain being owned by the player's root inventory or terminating in the current `ISInventoryPaneContextMenu.getContainers(player)` list; validate every link's actual membership and reject cycles. Native `isValid` remains required but is not sufficient for access. For floor return require loaded original square, same/adjacent accessible player square, original floor capacity and native placement validation. Do not walk or choose another square. Respect the proposed Disorganized item-return exclusion, including floor geometry correction.

### D7 — Restoration ordering and conflict handling

Record equipment changes attributable to tracked native equip/unequip/wear `complete` calls using before/after snapshots. Maintain expected post-operation item identities for affected slots. Restore only affected slots still matching that expected state; unknown changes take precedence. Restore original worn items first, then hands, then borrowed items not required by restored equipment. After each eligible restoration mutation, update expected slot identities from its verified before/after delta so a native side effect does not invalidate a later planned restoration; do not overwrite expectations from unrelated actions. Skip already-correct slots. Initially empty hands are restored by unequipping only the known temporary item. A shared original hand item is re-equipped once using `twoHands=true`; distinct hands use separate native primary/secondary equips. Do not replace a missing original item with another item of the same type.

For floor geometry, save world offsets and all three item rotations before pickup. After native drop, call `placedItem:getWorldItem():setOffset(x,y,z)` and the three rotation setters; set extended placement true so nonstandard geometry is represented. This also corrects zero-offset randomization. Do not treat `AddWorldInventoryItem`'s return as a world object. Preserve special native drop behavior; if it changes identity, continue only with the native action's resulting item reference and existing proof of lineage.

### D8 — Compatibility boundary

Use feature detection for required native methods/functions. On an incompatible build, disable only Auto Tidy with one diagnostic and no installed partial hooks. Do not claim the existing `versionMin=42.0.0` proves this feature works on all B42 versions. This release is certified only on the installed 42.22.2 baseline after source-backed and in-game tests. Changing the entire mod's versionMin is excluded pending a separate compatibility decision.

## Implementation Steps

All new symbols and files below are explicitly proposed creations, not existing project APIs. Steps are executable only after the product blockers are resolved and this revision is approved.

### S1 — Define pure transaction eligibility and restoration policy

- **ID:** PLAN-001
- **Action:** Create
- **File:** `mods/modelus/common/media/lua/shared/auto-tidy/AutoTidyPolicy.lua`
- **Symbol:** new `ModelusAutoTidyPolicy`; `isEnabled(value)`, `canFinalize(state)`, `canRestoreSlot(original, expected, current, available)`, `selectOpeningReplacement(subjectConsumed, outputs)`.
- **Location:** New module, following `TailoringPolicy.lua` table/return convention.
- **Change:** Implement the proposed default, terminal/ready state rules, identity-based slot guard and zero/one/multiple replacement-output rules using plain Lua values/descriptors. `canFinalize` requires collection closed, all accepted actions settled successfully, no cancellation/supersession, and no pending native work. Replacement descriptors must carry verified input/output provenance from the runtime; policy must not infer it from fullType.
- **Dependencies:** None.
- **Verification:** PLAN-007 asserts explicit false vs nil; each failed finalization predicate; identical/already-correct vs externally changed slots; consumed/missing original; zero/one/multiple eligible output identities.

### S2 — Capture equipment, source identity and exact floor geometry

- **ID:** PLAN-002
- **Action:** Create
- **File:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua`
- **Symbol:** new `ModelusAutoTidyOrigins`; `snapshotEquipment(player)`, `captureOrigin(player,item,source)`, `canReturn(player,record,item)`, `restoreGeometry(item,record)`.
- **Location:** New module.
- **Change:** Implement D5–D7. Snapshot worn locations with the verified worn collection methods, not the primary-hand-only identification utility. Capture floor metadata from `item:getWorldItem()` and item rotation getters before native pickup. Validate live container ancestry/membership/access and native permission/capacity predicates without referencing AutoLoot's allowlist or global diagnostics. Geometry restoration must operate on the supplied exact item/world reference on the recorded square; missing APIs or invalid/non-finite metadata return failure without mutation. Preserve exact zero offsets with post-placement `setOffset`.
- **Dependencies:** PLAN-001.
- **Verification:** PLAN-007 tests primary/secondary/worn identities; nested owned and accessible external bags; removed/disconnected/cyclic containers; full/forbidden destination; stale source; blocked/unloaded/distant square; zero offsets and nonzero X/Y/Z rotation round-trip. No fallback destination is used.

### S3 — Implement guarded native restoration actions

- **ID:** PLAN-003
- **Action:** Create
- **File:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyActions.lua`
- **Symbol:** new `ModelusAutoTidyActions`; `buildRestoration(player,transaction)`, `guardAction(action,transaction,predicate)`.
- **Location:** New module requiring native equip, unequip, wear, transfer-util and drop actions.
- **Change:** Produce D7's ordered, deduplicated native actions. Build instances through the verified constructors and current native implementations. Store per-instance original methods before decorating them. Recheck transaction/token, enabled flag, player availability, slot expectations, exact item presence and destination access before start and before authoritative mutation; transfer guards must also wrap `transferItem` because a transfer can mutate there. If a guard/native validity check fails, mark the action skipped, allow queue validity, force-complete without invoking native start/mutation, and use base perform to advance safely. Never call native stop for a skipped restoration. Native cancellation still aborts the transaction. Internal return actions cannot merge. Post-drop geometry operates on the resulting native action item and validates world-square identity. Native callbacks/BetterCondition must run exactly once for eligible actions.
- **Dependencies:** PLAN-001, PLAN-002.
- **Verification:** PLAN-007 covers invalidation before start and between start/mutation, no whole-queue clearing on skip, surviving later user actions, both-empty/one-empty/two-distinct/two-handed hands, worn+hand conflicts, native special drop item reference, no duplicate transfers and BetterCondition wrapper execution.

### S4 — Observe native operation/lifecycle boundaries safely

- **ID:** PLAN-004
- **Action:** Create
- **File:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`
- **Symbol:** new `ModelusAutoTidyRuntime`; `install()`, `withOperation(player,kind,subject,openingRecipe,callback,...)`, `observeAction(action,previousAction)`, `update(player)`, `abort(player,reason)`.
- **Location:** New client module.
- **Change:** Implement D1–D5 transaction state, reentrant context stack, insertion wrappers for queue `add`/`addAfter`, and reset/clear observation. Wrap tracked instance lifecycle before calling insertion because add can start immediately; commit tracking only for accepted insertions, retaining synchronous lifecycle observations. Roll back rejected insertions without leaving pending records. Preserve every original return arity/value and thrown error. Track perform and complete separately; only actions with no complete implementation may settle at successful perform. A queue disappearance/stall without required authoritative completion aborts. Record equip/worn deltas around native mutation, not animation-only hand overrides. Track inbound item transfers and prevent their merge. Track dynamically generated descendants through lifecycle contexts. Capture replacement lineage around the tracked `ISHandcraftAction.performRecipe`, without replacing setOnComplete/onStart/onCancel callbacks. Finalize only from later `update`, never inline queue advancement. Superseding external insertions abort pending restoration and make already-queued guarded restoration actions harmless; do not remove or clear unrelated actions. Install once and retain exact original functions. Unsupported APIs leave feature disabled with one warning.
- **Dependencies:** PLAN-001 through PLAN-003.
- **Verification:** PLAN-007 tests synchronous first-start, add rejection and addAfter multi-return preservation, exceptions/nested contexts, queueActions-generated actions, complete-after-next-start, dynamic addAfter, native early/duplicate callbacks, craft cancellation invoking complete callback, stalled action, reset, partial clear, idle clear, external supersession and no feedback-loop restoration.

### S5 — Bind only supported operation entrypoints

- **ID:** PLAN-005
- **Action:** Create
- **File:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua`
- **Symbol:** new `ModelusAutoTidyAdapters.install(runtime)` and the twelve wrappers in the verified adapter matrix.
- **Location:** New client module.
- **Change:** Use the exact matrix signatures/character positions and preserve native returns. Resolve item subject/opening recipe from each eat/drink call's actual arguments; record firearm subjects as supplied, not a selected UI item. Start a transaction only through `withOperation`; unsupported/busy/disabled calls delegate unchanged. Do not wrap general equipWeapon, transferIfNeeded, onEatItems, manual wear, unequip, transfer or place entrypoints. Nested supported calls join the same context. AutoEatCans and other Modelus automations remain outside this matrix; their later insertions supersede, rather than join, an outstanding user transaction.
- **Dependencies:** PLAN-004.
- **Verification:** PLAN-008 calls the actual native matrix functions with the correct character arguments and records transaction scopes; direct equip/unequip/drag/place create no transaction; onEatItems delegation produces one scope per eatItem; each native operation executes once.

### S6 — Expose the character toggle and feature registration

- **ID:** PLAN-006
- **Action:** Create/Modify
- **File:** Create `mods/modelus/common/media/lua/client/auto-tidy/AutoTidy.lua`; modify `mods/modelus/common/media/lua/shared/Translate/EN/ContextMenu.json`; modify `mods/modelus/common/media/lua/shared/ModelusBootstrap.lua`.
- **Symbol:** new `ModelusAutoTidy`, `MOD_DATA_KEY = "modelusAutoTidyEnabled"`, `isEnabled(player)`, `setEnabled(player,enabled)`, `onFillInventoryObjectContextMenu(playerNum,context,items)`; new translation `ContextMenu_ModelusAutoTidy`; existing `modelusBootstrap`.
- **Location:** New client entrypoint; append a key to current JSON; feature log block in bootstrap.
- **Change:** Load/install runtime and adapters once; register OnPlayerUpdate, OnPlayerDeath and inventory-context callbacks using existing event patterns. Persist only a strict boolean to character modData. Add one checked option `Auto Tidy` for local player 0, without requiring exactly one selected item. Disabling immediately aborts pending restoration; re-enabling does not resurrect an old transaction. Death/loading discards transient state. Bootstrap output must accurately describe bounded feature coverage, not universal support. Preserve existing translation keys.
- **Dependencies:** PLAN-004, PLAN-005.
- **Verification:** PLAN-007 asserts two distinct character modData tables remain independent, explicit false persists, nil defaults, exactly one context option and checked state, duplicate install protection, immediate disable/death cleanup and no retroactive restoration after re-enable.

### S7 — Add isolated deterministic regression suites

- **ID:** PLAN-007
- **Action:** Create/Modify
- **File:** Create `tests/lua/auto_tidy_policy_test.lua`, `tests/lua/auto_tidy_runtime_test.lua`; modify `tests/lua/run.lua` `syntaxFiles`/`suites`.
- **Symbol:** new suites returning assertion counts; existing runner lists.
- **Location:** Follow isolated environment setup in `auto_tailoring_runtime_test.lua`; runner lists around 18 and 76.
- **Change:** Register all six new runtime/shared Lua modules and both suites for syntax checks. Implement every scenario listed in PLAN-001–006 using identity-bearing item/container/world doubles. Make the fake engine execute perform before complete and permit next action begin within perform. Include vanilla already-returned container and floor cases; original vs identical-type unrelated output; opened food partially eaten; fully consumed output; capacity-dropped output; multiple craft outputs; exhausted/inserted magazine; AutoLoot acquisition and Tailoring/Consolidate/AutoEat/AutoReload supersession. Count native mutations and assert conservation of items/no duplication/no extra consumptions. Do not reproduce a false perform=complete lifecycle in the test harness.
- **Dependencies:** PLAN-001 through PLAN-006.
- **Verification:** `lua tests/lua/run.lua` executes both suites with nonzero assertions. Each regression fails when its relevant guard is removed. Existing suites keep passing; report the pre-existing optional AutoLoot parity skip accurately.

### S8 — Verify native-source contracts and actual integration

- **ID:** PLAN-008
- **Action:** Create/Modify
- **File:** Create `tests/lua/auto_tidy_vanilla_test.lua`; modify `tests/lua/run.lua` `syntaxFiles`/`suites`.
- **Symbol:** new native-source integration suite and runner registration.
- **Location:** Use vanilla discovery convention in `dual_back_vanilla_hotbar_test.lua`.
- **Change:** Load the real queue/base/action/menu functions needed for the matrix into isolated environments, supplying only game object/UI collaborators as doubles. Exercise native add/addAfter/reset/clear, actual matrix entrypoints, handcraft performRecipe output linkage, and native floor placement's InventoryItem return contract. Native fixtures must not replace the queue/menu function under test with a fake equivalent. Verify calls through existing callbacks and BetterCondition layering. With an explicit MODELUS_VANILLA_LUA_DIR, missing sources are a failure; without available sources report a clearly named skip, never a pass. Keep this Lua-only, with no javap/JAR requirement for tests.
- **Dependencies:** PLAN-007.
- **Verification:** `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua` runs the native suite with nonzero assertions and no Auto Tidy native-source skip on this machine.

### S9 — Document supported scope and bump the feature version

- **ID:** PLAN-009
- **Action:** Modify
- **File:** `README.md`; `mods/modelus/common/mod.info`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol:** README feature/test sections; `modversion`; `local versionText`.
- **Location:** README feature sections; mod.info around 7; screen around 17.
- **Change:** Document exact matrix coverage, character toggle/default, vanilla coexistence, Disorganized and interruption policies, unsupported arbitrary replacements/actions, transient transaction behavior and source/in-game verification commands. Change observed version 0.10.5 to 0.11.0 in metadata/display. If the branch version has changed, stop this step and request revision rather than overwrite unrelated version work. Do not change versionMin or deployment scripts. Mark unexecuted game scenarios pending, not verified.
- **Dependencies:** PLAN-006 through PLAN-008.
- **Verification:** Lua suite, `pwsh -NoProfile -File tests/deploy_validation_test.ps1`, and `pwsh -NoProfile -File deploy.ps1 -ValidateOnly` succeed; only a matching 0.11.0 is accepted. No deployment is performed by validation.

## Acceptance Criteria

### AC1 — Supported firearm preparation restores hands

- **Given:** A different original primary/secondary pair (or two-handed original), a supported firearm operation, and enabled character.
- **When:** All native work completes normally without subsequent player intent.
- **Then:** Exact original hand identities return once; originally empty slots are empty; the intended firearm mutation remains applied once.
- **Verification:** PLAN-007/008 counters and native tests; game checks for rack, insert/eject, attach/detach and reload from a bag. Also confirm BetterCondition remains active.

### AC2 — Worn equipment is restored without touching unrelated slots

- **Given:** An eating-blocking mask and other worn items.
- **When:** Supported eat/drink finishes, including vanilla's own re-wear action.
- **Then:** The exact original mask is worn once; unrelated equipment is unchanged; no duplicate restoration is queued.
- **Verification:** PLAN-007/008 and masked eating/drinking in game.

### AC3 — Borrowed container items return without duplicating vanilla

- **Given:** A borrowed surviving tool/food from an accessible bag or external/nested container.
- **When:** Supported work and native return actions finish.
- **Then:** The exact surviving item is in the original container, at most one effective return occurs, and consumed/attached/inserted items are not recreated.
- **Verification:** PLAN-007/008 membership and mutation counts; game firearm tool/food scenarios from owned and external containers.

### AC4 — Floor square, offsets and rotations round-trip

- **Given:** A normal borrowed world inventory item with saved square, zero/nonzero offsets and arbitrary X/Y/Z rotations.
- **When:** Supported work finishes and its original placement remains accessible/capacity-valid.
- **Then:** The same surviving/proven replacement item is on that exact square with offsets and rotations equal within 0.0001; native return randomization is corrected.
- **Verification:** PLAN-007/008 numeric assertions; game extended-placement scenario, including a vanilla return and a Modelus drop. Capture before/after geometry, not only visual impressions.

### AC5 — Replacement lineage is proven

- **Given:** A borrowed canned food opened through a supported menu operation, another pre-existing identical opened food, and zero/one/multiple actual output candidates.
- **When:** Opening and any queued partial eating finish.
- **Then:** Only the uniquely proven surviving food output can inherit the original location. Unrelated, ambiguous, fully consumed or capacity-dropped items are not moved.
- **Verification:** PLAN-007/008 actual created-reference tests; game open-and-eat with a duplicate food already in inventory.

### AC6 — Explicit intent and other automations take precedence

- **Given:** Manual equip/wear/unequip/drag/place alone, or queued after tracked work; AutoLoot and other Modelus actions.
- **When:** Actions execute.
- **Then:** Manual-only actions create no transaction; later external work supersedes restoration; no acquisitions are returned, no action is removed and no external queue is cleared.
- **Verification:** PLAN-007/008 and manual/automation game scenarios.

### AC7 — Toggle is per character and cancellation is safe

- **Given:** Two characters with independent flags and an unfinished transaction.
- **When:** One is disabled, dies, interrupts, resets or cancels work.
- **Then:** That transaction does not restore later; the other character flag does not change; re-enable/load cannot revive it.
- **Verification:** PLAN-007 persistence/queue tests; game disable-mid-action, interruption, save/load and two-character checks.

### AC8 — Unavailable origins fail safely

- **Given:** Removed/full/locked/inaccessible container, moved item, changed slot, full/distant/blocked/unloaded floor, unsupported API, or incompatible source contract.
- **When:** Restoration is considered or becomes invalid before mutation.
- **Then:** No duplication, teleport, fallback destination, forced walking, unrelated item substitution or user-queue reset occurs. Unsupported APIs disable the feature cleanly.
- **Verification:** PLAN-007/008 race tests; in-game move-away/full-container checks. Respect proposed Disorganized exclusion for item returns while equipment restoration still works.

### AC9 — Lua-only delivery and honest compatibility claims

- All new behavior is Lua under the existing mod tree; no Java/bridge/JAR/build dependencies or existing legacy extensions are introduced.
- Metadata and display both read 0.11.0; deploy remains direct-copy and validates without deploying.
- **Verification:** changed-file inspection, complete Lua suite/native suite, both PowerShell validation commands and documentation audit. In-game acceptance is explicitly pending until performed.

## Verification Strategy

1. Preserve and inspect pre-existing working-tree changes before implementation; scope review maps every changed file to PLAN-001–009.
2. `lua tests/lua/run.lua`: syntax plus policy/runtime regressions for AC1–AC9. Explorer reported existing baseline green; this planner did not independently rerun it. Existing AutoLoot optional parity skip is not evidence of parity success.
3. `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`: native source-backed scenarios, especially AC1–AC6/AC8. No Java runtime/build tooling is required for delivered validation.
4. `pwsh -NoProfile -File tests/deploy_validation_test.ps1` and `pwsh -NoProfile -File deploy.ps1 -ValidateOnly`: AC9. Report missing pwsh as unverified, not passed.
5. In-game B42.22.2 checks are mandatory for AC1–AC8: two-handed/distinct/empty hands; masked eat/drink; food/tool from bags/external/nested containers; extended placement with all rotation axes; opening/partial/full consumption and duplicate pre-existing food; later manual intent; AutoLoot/AutoTailoring/AutoConsolidate/AutoEat/AutoReload coexistence; interruption/death/toggle/load; inaccessible/full origins; Disorganized. Record exact scenario/build, before/after item IDs and placement values, plus errors. Source inspection alone cannot certify rendering or event-order behavior.
6. Never execute deploy, environment-changing remediation, commits or implementation before orchestrator authorization. If game access is unavailable, automated work can be reported separately but full feature acceptance remains incomplete.

## Risks and Open Questions

### Blocking product approval

1. The requested five categories do not specify an action matrix. This plan proposes deterministic bounded coverage rather than Tidy Up Meister V2's broad queue heuristics. If universal coverage is required, revision 0.1 is not an implementation-ready solution to that broader requirement. More verified operation adapters/policies and tests must be designed first; do not ask the Builder to invent classification.
2. “Replacements” may include arbitrary replace-on-use/deplete empty food/drink containers, not just opened-food outputs. No generic Lua provenance hook has been verified for those Java-created outputs. Require acceptance of the explicitly bounded replacement contract, or further source investigation per concrete case.
3. Approve the proposed product defaults together with the complete plan: enabled by default, no restore after interruption, and respect Disorganized for item return. They are recommendations, not facts about the user's desired behavior.

### Technical/release risks

- Native action timing, synchronous queue start and callback cancellation behavior are unusually easy to model incorrectly. Native-source integration tests must precede claims of correctness.
- InventoryItem rotation APIs are verified, but exact rendered placement and X/Y tilt preservation still require in-game checks. The earlier claim that rotation was unavailable was corrected by inspecting the correct class.
- Existing documentation/memory and some explorer notes conflict on SP isServer flags. This plan makes no dependency on that disputed flag: use verified SP lifecycle and do not gate behavior on isServer. No multiplayer claim follows from SP investigation.
- Native per-instance decoration can expose methods to Java's Lua bridge; the actual integration must be confirmed by native source/game tests, not only ordinary Lua doubles.
- Subsequent explicit intent deliberately favors cancellation over broader restoration. This may leave temporary equipment/items in inventory when another automation intervenes; it is an intentional safety trade-off, not a hidden retry policy.
- Native operations may update objects inside animations rather than complete; the approved matrix and tests must account for firearm effects without invoking them twice.
- A broad versionMin remains pre-existing. Feature detection plus tested-baseline documentation is not a promise of all-B42 support. Raising the whole mod minimum requires separate authorization.
- No original mod source was inspected; do not copy its code, claim parity or guarantee its entire action coverage.

## Completion Gate

- Required changes, target modules, method signatures, adapter call sites, dependencies and verification scenarios are explicit for the proposed bounded release.
- Existing targets are source-grounded; new targets are explicitly marked for creation.
- Acceptance criteria are independently observable; implementation self-report is insufficient.
- No application source was changed during planning.
- This revision is BLOCKED pending product acceptance of scope/replacements/defaults. The orchestrator owns approval and implementation authorization; the Builder must not resolve these blockers by silently choosing broader or narrower behavior.
