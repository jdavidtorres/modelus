# Unified Nearby Loot View — Implementation Plan

Revision: 0.2 (implementation-ready for orchestrator review; not approved or authorized).

Authority note: Engram observation #3051 records a concurrent unapproved proposal at `.opencode/work/nearby-loot-view-plan.md`, revision R2. This file does not replace it. They differ on vehicle inclusion, background Auto Loot suspension, Auto Tidy busy/interruption policy, and native focus behavior. The orchestrator must designate one authoritative contract before implementation; do not combine or implement both implicitly.

## Objective

Provide a single interactive Lua window showing the contents of multiple nearby external containers, including zombie corpses and kitchen furniture. The player can take an individual displayed item into their main inventory. Every displayed row refers to the original game item and its actual source container; the feature must not clone it or create duplicate loot. Preserve native transfer transformations, such as extinguishing/replacing a lit candle.

## Scope

- Single-player, primary local player, Lua-only behavior under `mods/modelus/common/media/lua/`.
- A dedicated window with a scrolling item list, visible source labels, selection, a Take button, double-click taking, and Close.
- Direct contents of eligible non-floor roots already discovered by `ModelusAutoLootSources.collectSnapshot(player, false)`: human corpse containers, furniture containers, and accessible vehicle containers already supported by that helper.
- Existing same-Z, reachable 3×3 discovery footprint, ownership, lock, and access checks.
- Native initialization of newly encountered unexplored roots, without rebuilding or modifying the vanilla floor-container cache.
- Native identity-preserving transfers, manual/background-loot coordination, and bounded coexistence with the existing partial Auto Tidy implementation.
- Automated Lua tests, installed-native-source contract tests, version synchronization, documentation, and explicit in-game acceptance.

### Non-goals

- Settings or optional features merely mentioned by an unnamed reference mod.
- Synthetic game containers, cloned inventory items, Java code, bridges, JARs, Gradle, or new build dependencies.
- Recursive flattening of bag contents; a bag itself remains an individual direct-content item.
- Loose ground items, whole-body pickup, animal-corpse expansion, larger scan radii, multiplayer, or compatibility with other mods.
- Native inventory-pane replacement, drag/drop, deposit, Take All, multiselect, filtering/search configuration, destination selectors, or full native context-menu parity.
- Completing, accepting, or repairing the existing Auto Tidy feature.
- Resetting existing working-tree changes, deploying without authorization, or modifying installed game sources.

## Source Evidence

### Repository and existing integration

- `mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua`:
  - `Sources.collectSnapshot(player, refreshFloor)`, observed at lines 257–415, discovers reachable roots in a same-Z 3×3 footprint.
  - Corpse discovery is at 301–330; furniture uses `getContainerCount()` and zero-based `getContainerByIndex()` at 332–349; accessible vehicle parts are at 350–366.
  - `refreshFloor=true` both initializes roots and clears/rebuilds the shared native floor container at 379–405. The new view must not use this mode.
  - `Sources.traceSource(player, source)`, 460–495, validates physical ancestry and ownership.
  - `Sources.validateCandidate(player, item, expectedSource, expectedRoot, snapshot)`, 497–516, checks identity of source/root, root-set membership, ancestor membership/removal permissions, and floor anchoring.
  - `safeTrace(player, item, refresh)`, 418–458, is local. No export is required for the planned direct-content view.
- `mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua`:
  - `ModelusAutoLoot.isEligible(player, source, item, allowedTypes, snapshot)`, 88–182, includes automatic allowlist and quality policy and therefore must not be reused for manual taking.
  - Local `ModelusAutoLootTransferAction`, 345–388, demonstrates native-action derivation, identity guards, native `isValid` delegation, and `canMergeAction() == false`. It is a precedent, not proof of the current single-player transaction contract.
  - Local `onPlayerUpdate(player)`, 450–470, performs background discovery and queue submission. This is the only existing behavior entrypoint that needs a view-coordination change.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`:
  - Local `installQueueHooks()`, 235–291, wraps `ISTimedActionQueue.add` and `addAfter`. External submission aborts an active transaction **before** native queue acceptance.
  - Local `observeTransfer(action, transaction)`, 168–196, only captures origins within an explicit transaction context.
  - `Runtime.withOperation(player, kind, subject, openingRecipe, callback, ...)`, 293 onward, is for temporary borrowing; the view must not invoke it.
  - Auto Tidy remains partial/unaccepted. Do not infer its acceptance from this task's tests. Earlier memory that labeled `isClient=false` a server-only branch was incorrect for this installed build.
- `tests/lua/run.lua`: explicit `syntaxFiles` and `suites` registration; suites return an assertion count; Lua 5.5 compatibility includes a `setfenv` shim.
- Existing source/runtime patterns: `tests/lua/auto_loot_sources_test.lua`, `tests/lua/auto_loot_runtime_test.lua`, `tests/lua/auto_tidy_runtime_test.lua`, `tests/lua/auto_tidy_vanilla_test.lua`.
- `mods/modelus/common/mod.info:8` currently has `modversion=0.11.0`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua:17` displays `Modelus v0.11.0`. `deploy.ps1 -ValidateOnly` checks equality.
- Existing English localization files are `mods/modelus/common/media/lua/shared/Translate/EN/ContextMenu.json` and `mods/modelus/common/media/lua/shared/Translate/EN/IG_UI.json`.
- `tests/deploy_validation_test.ps1` asserts the existing two Auto Loot context-menu strings; preserve their exact values.
- Working tree contains substantial modified/untracked Auto Loot, Auto Tidy, and unrelated feature work. Preserve it. Installed mod is still 0.10.5; repository 0.11.0 must not be mistaken for a deployed build.

### Installed Project Zomboid

Installed Lua root: `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua`.

Installed baseline verified as B42.22.2, revision `3d39148846`. Source and installed-jar bytecode investigation supersedes the contradictory inherited SP-client-transaction memory.

Relevant installed files:

- `client/ISUI/ISInventoryPage.lua`: native root initialization and floor-cache ownership.
- `client/ISUI/ISInventoryPane.lua`: native pane is coupled to one `self.inventory`; it is unsuitable as an unmodified multi-source view.
- `client/ISUI/ISScrollingListBox.lua`: dedicated display of Lua row records.
- `client/TimedActions/ISInventoryTransferAction.lua`: actual single-player action/movement lifecycle and native UI-focus behavior.
- `client/TimedActions/ISTimedActionQueue.lua`: synchronous submission/start behavior and queue membership.
- `shared/TimedActions/ISInventoryTransferUtil.lua`: special whole-body handling, excluded from this scope.

Exact installed contracts:

- `client/TimedActions/ISInventoryTransferAction.lua`:
  - `:new(character, item, srcContainer, destContainer, time)`, 764–861, creates a queue list with the original item, calculates native duration/traits, and defaults `transactionId` to 0. Preserve its normal duration.
  - `:isValid()`, 11–127, returns **true with `dontAdd=true`** when the source no longer contains the item (38–40). Therefore the subclass must reject missing membership before delegating. Native SP checks include `isExistYet()` (78), removed-corpse guard (85–87), capacity (110), removal (114), and destination allowance (117).
  - `:start()`, 258–318, creates an item transaction only inside `if isClient()` (306–314).
  - `:startActionAnim()`, 212–247, sets `selectedContainer` to the source at 237.
  - `:update()`, 129–178, focuses the native loot page only when `selectedContainer` is truthy (147–155); SP missing-source stop is at 175–177.
  - `:perform()`, 477–561, calls `self:checkQueueList()` in SP, validates each item at 497, and calls `self:transferItem(item)` when `not isClient()` at 501–503. Source-page selection is guarded by `if self.selectedContainer` (489). Native callback `setOnComplete(func, ...)` (693) fires at 543–546 before base queue completion (549). There is **no `complete()` method**.
  - `:stop()`, 448–459, delegates native queue cleanup and sounds. `:canMergeAction(action)`, 702–710, controls `checkQueueList()` (712 onward).
  - `:transferItem(item)`, 632–691, delegates the actual move to `ISTransferAction:transferItem` and updates native corpse attachments, sounds, overlays, and dirty state.
- `shared/TimedActions/ISTransferAction.lua:95–199`: normal physical-container → inventory transfer removes the original from its source (`DoRemoveItem`, 101) and adds it to destination (166) in one synchronous call, returning the resulting item (199). Native lit-candle and hurricane-lantern conversions at 171–185 can replace the original reference; custom code must not undo or duplicate them.
- Installed-jar evidence: `LuaManager$GlobalObject.isClient()` reads `GameClient.client`; MP connection paths set it true, SP startup/return paths set it false. SP has **`isClient()==false` and `isServer()==false`**. It does not use item-transaction acknowledgements. The engine validates actions each tick and starts a first queued action synchronously.
- `client/TimedActions/ISTimedActionQueue.lua`:
  - `getTimedActionQueue(character)`, 148, returns/creates a queue with `.queue` array.
  - `queue:indexOf(action)`, 21, returns a one-based index or `-1`; `ISTimedActionQueue.hasAction(action)`, 245, is its boolean wrapper.
  - `ISTimedActionQueue.add(action)`, 157–199, returns nil on rejection or a queue on acceptance and can synchronously invoke `action:begin()`.
  - `ISTimedActionQueue.isPlayerDoingAction(playerObj)`, 269, inspects native character actions, not just queued Lua entries.
- Native UI:
  - `ISPanel:new(x,y,width,height)`, `client/ISUI/ISPanel.lua:96`.
  - `ISButton:new(x,y,width,height,title,clicktarget,onclick,onmousedown,allowMouseUpProcessing)`, `client/ISUI/ISButton.lua:479`.
  - `ISScrollingListBox:new(x,y,width,height)`, `client/ISUI/ISScrollingListBox.lua:725`.
  - List `:addItem(name,payload,tooltip)` (141) stores payload verbatim in wrapper `.item`; `:getItem(index)` (714) returns the wrapper, not payload.
  - `:setOnMouseDownFunction(target,fct)` (277) and `:setOnMouseDoubleClick(target,fct)` (293) call `fct(target, wrapper.item)`. `:clear()` is at 340; `selected` is a one-based index.
  - Native button callbacks receive `(target, button, ...)`; `ISButton:setEnable(boolean)` (416) controls click gating and appearance. Inherited `setEnabled` is a different API and does not disable `ISButton` clicks.
  - Inherited native `ISUIElement` APIs: `initialise` (13), `setVisible` (657), `addToUIManager` (1365), `removeFromUIManager` (1373), `addChild` (1451), `bringToTop` (1548). Screen bounds use `getCore():getScreenWidth()` / `:getScreenHeight()`.
- `client/ISUI/ISWorldObjectContextMenu.lua`: event callback signature is `(playerNum,context,worldobjects,test)` (trigger at 213). In test mode, a handler offering a command must return `ISWorldObjectContextMenu.setTest()` (122–127), without adding the real command.
- `client/ISUI/ISInventoryPage.lua:1511–1525`: invoke initialization exactly as `ISInventoryPage.checkExplored(ISInventoryPage, container, player)`. SP uses `ItemPicker.fillContainer`. Installed `ItemPickerJava.fillContainerInternal` returns without filling when `container:getSourceGrid()` is nil: skip an **unexplored** gridless root with partial status, never mark it explored manually or treat failed initialization as an empty source. Already explored roots do not require generation.
- `InventoryItem.isEquipped()` includes corpse-worn items in this build; never use it as a manual-loot exclusion.
- No workshop/reference Auto Tidy mod is installed; the relevant integration is the repository's own partial Auto Tidy module.

## Architectural Decisions

1. **Use a dedicated presentation window, not a synthetic `ItemContainer`.** Rows contain original item/container references in ordinary Lua tables. Native inventory panes assume one backing container, including selection pruning; a fake aggregate violates that assumption and risks changing actual ownership.
2. **Show individual direct-content items, not name/type stacks.** Two same-type items in different sources remain two independent selectable identities. This satisfies taking from multiple roots without introducing unconfirmed recursive navigation or bulk-transfer behavior.
3. **Reuse source discovery and validation, not automatic looting policy.** Manual selection must not require an Auto Loot allowlist entry and must not hide rotten, broken, unwanted, or corpse-worn items merely because automatic looting avoids them. Removal restrictions, destination restrictions, capacity, actual membership, and native validation remain mandatory.
4. **Open/search nearby physical roots through native exploration, separately from floor refresh.** Use `collectSnapshot(player, false)`, initialize each accepted non-floor root using the native `ISInventoryPage.checkExplored` contract, then read real contents. Never call `collectSnapshot(player, true)` from the new feature. Do not manufacture loot or mark exploration successful manually.
5. **Use a dedicated native-transfer subclass.** Do not change Auto Loot's allowlist-bound action into a multimode action. Keep native SP movement authoritative; disable native bulk merging; preserve input source/destination/item identities; suppress native loot-page focus changes only for this subclass. Allow the delegate's documented resulting-item replacement, without treating it as a second take.
6. **Use the verified SP lifecycle, not inherited transaction assumptions.** Actual installed SP uses `isClient()==false` and `isServer()==false`; the move occurs inside native `perform()` → `transferItem()`. Tests load that actual native path, and the feature never calls transaction functions directly or adds a nonexistent `complete()`. Runtime support is explicitly restricted to these SP flags and primary player.
7. **Temporarily suspend background Auto Loot while the view or its action owns interaction.** Do not modify its allowlist, poll interval, eligibility, nested traversal, or settings. Release suspension after closing and native completion/cancellation, using action/queue state and actual final membership, never transaction IDs; do not clear the player's entire action queue.
8. **Manual acquisition is not an Auto Tidy borrow.** Submit outside `Runtime.withOperation`. Existing queue hooks may abort an active restoration even when the native submission is subsequently rejected. Document/test this bounded partial coexistence; do not promise full Auto Tidy acceptance.
9. **Keep state transient.** Window, selections, source identifiers, and pending transfers are session state only. No saved-data schema changes or historical backfill are required.

## Implementation Steps

### S1 / PLAN-001 — Create the real-reference source model

- **Action:** Create.
- **Target / File:** `mods/modelus/common/media/lua/client/loot-view/LootViewSources.lua`.
- **Symbol:** New `ModelusLootViewSources.collect(player, initialize)`, `.canTake(player, row, snapshot)`, and `.resetSession()`.
- **Location:** New file; consume existing `Sources.collectSnapshot` and `Sources.validateCandidate`, not private helpers.
- **Change:**
  - Require `auto-loot/AutoLootSources`; expose the new table using the project's global-plus-return module pattern.
  - `collect` returns exactly `{rows = rows, snapshot = snapshotOrNil, status = status}`. Status is `"ready"` for a complete valid result (including zero rows), `"partial"` when individual roots fail or are quarantined, or `"unavailable"` when discovery fails. Rows contain `{item = originalItem, source = originalContainer, root = originalRoot}`. Never store a clone or game-side aggregate.
  - Walk only `snapshot.roots` whose `floor` field is false; enumerate direct `getItems()` entries by zero-based Java-list indices. Do not descend into `InventoryContainer`.
  - Exclude `item:isHumanCorpse()==true` rows entirely: whole-body transfer is a different native action and is not container-content looting. Keep a defensive unsupported-item guard in `canTake`.
  - Deduplicate containers and original items by reference across the entire result. Only include entries whose actual `getContainer()` and source membership agree with that root.
  - Initialize eligible unexplored roots natively when requested; avoid all floor-cache writes. `initialize=true` is used on opening and subsequent presentation refreshes, so newly encountered roots are initialized too; action validation always uses `false`. Native explored state prevents refill.
  - For an unexplored root, require a non-nil `getSourceGrid()` before calling `ISInventoryPage.checkExplored(ISInventoryPage, root.container, player)`. Missing grid or failed observation skips the root with partial status and can be reconsidered on a later scan. Call neither `setExplored` nor `ItemPicker.fillContainer` directly. Already explored roots need no initialization/grid gate.
  - `checkExplored` is a void method whose successful return is nil. Treat its attempt as failed only if the protected call throws or a protected post-call `container:isExplored()` observation is not true. Quarantine an attempted initialization that fails this postcondition; never infer failure merely from the method returning nil.
  - Add `ModelusLootViewSources.resetSession()` to clear a private per-root initialization-failure set. A session is the interval between `OnGameStart` events. Closing/reopening does not clear quarantine. If initialization throws, exclude/quarantine that root rather than repeatedly retrying a possibly partially completed generation. A read/enumeration failure omits that root's rows and reports partial status but can be retried on a later read-only scan.
  - Treat failed discovery as unavailable, not a stale valid snapshot. Keep unavailable distinct from an empty valid result.
  - `canTake` returns `(true, nil)` or `(false, reasonCode)`. Use this failure precedence: missing/dead player, failed native observation or missing snapshot → `"unavailable"`; inconsistent item/source/root, floor source, non-direct row, or failed `validateCandidate` → `"source-unavailable"`; whole-body item → `"unsupported"`; destination rejection → `"destination-denied"`; insufficient room → `"capacity"`. Use strict boolean success for native predicates and fail closed on exceptions. The shared validator does not expose detailed removal/lock reasons: report source unavailable rather than inventing one.
  - Use a supplied snapshot when provided, otherwise collect a fresh read-only snapshot. Destination is always the current main inventory. Native action validity remains an additional action-layer requirement (`"native-rejected"`). Runtime queue/pending rejection uses `"busy"` before action construction.
  - Do not consult the automatic allowlist or quality filters; do not reject corpse-worn items solely through `item:isEquipped()`.
- **Dependencies:** None.
- **Verification:** Source suite proves simultaneous corpse/furniture rows, reference identity, same-type independence, global deduplication, no bag recursion/floor rows, initialization once, no floor writes, locked/unreachable roots excluded, and unavailable discovery not reused.

### S2 / PLAN-002 — Create the guarded native transfer action

- **Action:** Create.
- **Target / File:** `mods/modelus/common/media/lua/client/loot-view/LootViewTransferAction.lua`.
- **Symbol:** New `ModelusLootViewTransferAction`, derived from `ISInventoryTransferAction`.
- **Location:** New file; use the verified SP `perform()` lifecycle and the native signatures recorded above.
- **Change:**
  - Explicitly require `TimedActions/ISInventoryTransferAction`, `TimedActions/ISTransferAction`, and `loot-view/LootViewSources`. Define `:new(character, row)`. Call `ISInventoryTransferAction.new(self, character, row.item, row.source, character:getInventory())` with no custom time, then pin expected character/item/source/root/destination references and an immutable copy of the input row. Initialize `modelusFinished=false`, `modelusStartEntered=false`, `modelusPerformEntered=false`, `modelusTransferEntered=false`, `modelusOutcome=nil`, `modelusResultItem=nil`. Set pins before queue insertion.
  - Define `:isValid()`: reject finished actions, changed input character/item/source/destination, unsupported MP/server mode, and failed fresh `Sources.canTake`; then delegate to `ISInventoryTransferAction.isValid(self)` under `pcall` and require true. This preserves removed-corpse, existence and crafting-consumption checks and overrides native's permissive missing-source shortcut.
  - Define `:start()`: return if already entered/finished; if validity fails, record `"native-rejected"` and force-stop the action; otherwise set the start-entered flag and call native `start` once. Never alter native duration/stop-on-walk flags or call transaction APIs.
  - Define `:canMergeAction(action)` to always return false.
  - Define `:startActionAnim()` to call the native method and immediately set `self.selectedContainer=nil`. Define `:perform()` to clear it again before native delegation. Both native update and perform guard their loot-page selection with this field; do not copy native perform or patch page methods. Delegate update unchanged, preserving native stress/job/metabolic/source-removal behavior; the coupled selected-container auto-facing block is intentionally not used.
  - Define `:transferItem(item)`: require the pinned original item, a false transfer-entered flag, and fresh validity; set the flag immediately before delegating once to native `transferItem`. A refused guard records failure and returns without item mutation; native perform then completes normally. Save `self.item` as `modelusResultItem` after successful delegation because native candle/lantern handling can replace it. Do not revalidate the original membership after this synchronous move.
  - Define `:perform()` as a once-only wrapper: return if finished/already entered; set entered before invoking base; delegate under protected error handling, then classify success from actual final membership (original absent from source and original or native returned-result present in expected destination). Set outcome `"transferred"` or `"native-rejected"` and `modelusFinished=true` only after native delegation returns. Never call a second move, synthesize a completion method, or retry. On native error, record rejection, invoke only native stop cleanup if still necessary, and do not compensate by cloning/removing/adding items.
  - Define `:stop()` to run native cleanup and mark finished with `"cancelled"` unless final membership already proves native success. The wrapper must not overwrite a prior successful result. Cleanup callbacks/observations never move items.
  - `"cancelled"` is an internal outcome only. The runtime maps it to the existing `"native-rejected"` message code; never pass an unmapped internal outcome to the window.
  - Terminal success/failure is membership-based, not proof that a callback merely fired. Ordinary items preserve their exact identity; native replacement is accepted only as the result of the single delegated move.
- **Dependencies:** PLAN-001.
- **Verification:** Transfer and installed-native suites use `isClient=false,isServer=false`, prove no move in start/update and exactly one native move in perform, no transaction creation, no invented `complete`, immutable input pins, rejection/cancellation, same-type no-merge behavior, native replacement handling, no focus stealing, and no custom item mutation.

### S3 / PLAN-003 — Create the dedicated interactive window

- **Action:** Create.
- **Target / File:** `mods/modelus/common/media/lua/client/loot-view/LootViewWindow.lua`.
- **Symbol:** New `ModelusLootViewWindow`, derived from `ISPanel`: `:new(x,y,width,height,callbacks)`, `:initialise()`, `:setRows(rows, selectedItem, selectedSource)`, `:setStatus(modelStatus,messageCode,busy)`, and local Take/select/close callback methods.
- **Location:** New file; use installed `ISScrollingListBox` and `ISButton` contracts.
- **Change:**
  - Use one scrolling list with an individual original-item row and a visible source label. Item text is the original item's native name. Assign each distinct real root a monotonically increasing display ID for the open window's lifetime; render its label using `IGUI_ModelusLootView_Source` = `"Source %1"`. IDs stay attached to root references across refresh, never identify transfer targets, and reset after closing/reopening when no prior presentation state remains. Use ordinary Lua row payloads.
  - Require `ISUI/ISPanel`, `ISUI/ISScrollingListBox`, and `ISUI/ISButton`. Use `ISPanel.new(self,x,y,width,height)` and native `ISPanel.initialise(self)`. For **each** child, call its native constructor, then `child:initialise()`, then `self:addChild(child)`. Pass callbacks as `{onTake=function(row), onSelect=function(row), onClose=function()}`.
  - Define dot-style button handlers `ModelusLootViewWindow.onTakeClicked(window, button)` and `.onCloseClicked(window, button)`; register the window as button target and these functions as `onclick`. Equivalent colon syntax would take only `button` as the explicit argument, not a second target parameter.
  - Put the original model row in `list:addItem(itemName .. " — " .. sourceLabel, row)`. Register `setOnMouseDownFunction(self, handler)` and `setOnMouseDoubleClick(self, handler)`; each handler receives `(window, rowPayload)`. Button selection must nil-check `local wrapper = list:getItem(); local row = wrapper and wrapper.item` before calling the runtime. Never confuse the wrapper or its one-based index with an inventory item.
  - On rebuild, restore selection by original item/source pair; if none survives, set `list.selected=0` so a refresh cannot silently select the first row. Native double-click payload is selection-derived (`items[selected].item`), not hit-test-derived: pass that payload through current-model validation and never reuse a numeric index captured before refresh.
  - Provide Take and Close controls; double-click takes that exact row, not an index that may have changed during refresh.
  - Preserve selection by original item/source identity across refresh and clear it if the identity disappears.
  - Delegate taking/closing to supplied runtime callbacks. Do not discover sources, generate items, queue actions, or alter inventories during drawing.
  - Display model status and runtime messages using the exact translation/reason mapping in PLAN-006. A rejected-Take message persists until a new selection, another Take attempt, accepted transfer settlement, or Close; periodic refresh must not erase it. Pending/busy state takes priority over a prior rejection. Valid empty/partial/unavailable model status remains distinguishable when no runtime message is active.
  - Disable Take with `takeButton:setEnable(false)` for no selection, pending/busy transfer, or a known failed hard constraint; enable with `:setEnable(true)` otherwise. Do not use inherited `setEnabled`. Always revalidate again in the runtime/action.
  - `setStatus` only receives model states and message codes from PLAN-006; internal `"cancelled"` must already have been mapped by the runtime.
  - Implement native UI-manager attachment/removal using verified signatures; no native inventory-pane monkeypatch.
- **Dependencies:** PLAN-001.
- **Verification:** UI fixtures invoke actual callbacks and verify the selected original row is passed, reordering never changes the target identity, unavailable rows are cleared, Take disables while pending, and closing removes the window.

### S4 / PLAN-004 — Create opening, refresh, and pending-transfer coordination

- **Action:** Create.
- **Target / File:** `mods/modelus/common/media/lua/client/loot-view/LootView.lua`.
- **Symbol:** New `ModelusLootView.open(player)`, `.close()`, `.selectRow(row)`, `.requestTake(row)`, `.isBlockingAutoLoot(player)`, and local event callbacks.
- **Location:** New entrypoint using native world-menu and queue contracts recorded above.
- **Change:**
  - Require the three new view modules, native world-context module, and native timed-action queue. Register local `onFillWorldObjectContextMenu(playerNum,context,worldobjects,test)` on `Events.OnFillWorldObjectContextMenu`, `onPlayerUpdate(player)` on `Events.OnPlayerUpdate`, `onContainerUpdate()` on `Events.OnContainerUpdate`, and `onGameStart()` on `Events.OnGameStart`.
  - Support only `playerNum==0`, the actual `getSpecificPlayer(0)` reference, an alive player, `isClient()==false` and `isServer()==false`. On a supported world-menu test call, return `ISWorldObjectContextMenu.setTest()` without scanning or adding an option. On a normal call add `ContextMenu_ModelusLootView` with `context:addOption` and a closure invoking `open(player)`. Offer it even when the eventual result is empty; do not require a selected inventory item or clicked container.
  - `open` constructs one window, calls `initialise`, `addToUIManager`, and `setVisible(true)`; reopening uses `setVisible(true)`/`bringToTop()` on the same instance rather than creating another. Use a 600×440 panel clamped to `getCore():getScreenWidth()/getScreenHeight()` and positioned within those bounds; no persistence or configurable layout.
  - Opening is allowed while an unrelated action or previously queued Auto Loot action is running. Those actions continue unchanged; the new feature does not cancel, adopt, or claim them. Take remains disabled/busy until the native queue and character actions are idle. Reevaluate busy state each player update, not only at the 15-update source refresh cadence.
  - Set interaction ownership before the initial scan; open with native root exploration enabled.
  - Refresh on container-update dirtiness and every 15 primary-player updates while open, so movement and newly nearby roots update without scanning during render. Event callbacks only mark dirty; guard against reentrant refresh.
  - State contains player, window, current model/rows indexed by original item, selected item/source pair, runtime message, update counter/dirty/refreshing flags, and at most one pending action. `selectRow` accepts only the current item/source pair and clears a prior rejection message. Refresh rebinds a retained selection to the new current row record, not an old numeric list index.
  - `requestTake` verifies current item/source/root identity, no pending view action, an empty `ISTimedActionQueue.getTimedActionQueue(player).queue`, and `not ISTimedActionQueue.isPlayerDoingAction(player)`. Busy wins before constructing/submitting an action. Validate a fresh read-only snapshot through `canTake`, then construct/check the derived action; record pending ownership **before** `ISTimedActionQueue.add(action)` because submission can start synchronously.
  - Submit at most one item action. Do not queue bulk takes, clear unrelated actions, or wrap submission in Auto Tidy operations.
  - `add` returning nil means rejection: set `"native-rejected"`, release an unaccepted action, and never retry automatically. On acceptance, track action fields plus `ISTimedActionQueue.hasAction(action)`. A finished action that is no longer queued settles pending state; classify by its actual native outcome, clear a successful Take message, and mark the model dirty. Cancellation/rejection maps to `"native-rejected"` in the UI.
  - If an action disappears without `perform`/`stop`, keep the block while native character actions are active; when it is neither queued nor active, settle from final membership or cancellation. This handles queue reset/removal without requiring a nonexistent SP transaction event.
  - Keep Auto Loot blocked while the window is open or the above pending condition holds. Reconcile pending on every player update even when the window is closed. Do not use `transactionId`, `complete`, or remote acknowledgement.
  - Closing uses `setVisible(false)` and `removeFromUIManager`, clears presentation/selection state, but preserves any pending action record until completion/cancellation; it does not undo/repeat or forcibly cancel native movement. Death closes presentation and retains conservative pending cleanup until the native queue settles; game start resets old-world transient state.
  - On `OnGameStart`, call `ModelusLootViewSources.resetSession()` and reset the singleton's transient presentation/ownership state. Do not clear quarantine merely when closing a window.
- **Dependencies:** PLAN-001, PLAN-002, PLAN-003.
- **Verification:** Runtime fixtures cover opening without inventory selection, singleton behavior, refresh cadence/dirtiness, synchronous queue startup, repeat clicks, queued rejection, cancellation/reset cleanup, close-during-transfer, death, movement, and no stuck background-loot block.

### S5 / PLAN-005 — Add the narrow background-loot exclusion

- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua`.
- **Symbol:** Local `onPlayerUpdate(player)`.
- **Location:** Approximately 450–458, before poll counters and discovery.
- **Change:** Return early when the new global `ModelusLootView` exists and `ModelusLootView.isBlockingAutoLoot(player)` is true. Resolve the optional global at callback time to avoid circular `require` coupling. Preserve behavior when the new module is absent or inactive; leave allowlist, counters, scan mode, eligibility, and queue code otherwise unchanged.
- **Dependencies:** PLAN-004.
- **Verification:** Extend `tests/lua/auto_loot_runtime_test.lua` to prove active ownership causes no scan/queue submission or tick change; inactive/missing view preserves existing behavior; closing/settlement resumes the prior configuration.

### S6 / PLAN-006 — Add English strings and the bootstrap declaration

- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/shared/Translate/EN/ContextMenu.json`.
- **Symbol:** New `ContextMenu_ModelusLootView`.
- **Location:** Existing JSON dictionary.
- **Change:** Add `"Nearby container contents"`; preserve the existing Auto Loot and Auto Tidy keys/values.
- **Target / File:** `mods/modelus/common/media/lua/shared/Translate/EN/IG_UI.json`.
- **Symbol:** New `IGUI_ModelusLootView_*` keys.
- **Location:** Existing JSON dictionary.
- **Change:** Add exactly these keys/values and map codes as listed; do not add configuration labels:

  | Key suffix after `IGUI_ModelusLootView_` | English value | Use |
  | --- | --- | --- |
  | `Title` | `Nearby container contents` | Window title |
  | `Take` | `Take` | Take button |
  | `Close` | `Close` | Close button |
  | `Source` | `Source %1` | Stable presentation-only root ID |
  | `Empty` | `No nearby container contents.` | Ready result with zero rows |
  | `Partial` | `Some nearby containers are unavailable.` | Partial model |
  | `Unavailable` | `Nearby containers are unavailable.` | Unavailable model/reason |
  | `Busy` | `Wait for the current action to finish.` | `"busy"` |
  | `SourceUnavailable` | `This item is no longer available from its source.` | `"source-unavailable"` |
  | `DestinationDenied` | `This item cannot be placed in your inventory.` | `"destination-denied"` |
  | `Capacity` | `There is not enough room in your inventory.` | `"capacity"` |
  | `Unsupported` | `Whole-body pickup is not supported in this view.` | `"unsupported"` |
  | `NativeRejected` | `The transfer was not completed.` | `"native-rejected"` |
- **Target / File:** `mods/modelus/common/media/lua/shared/ModelusBootstrap.lua`.
- **Symbol:** Feature log declarations.
- **Location:** Existing feature print statements.
- **Change:** Add one declaration for the manual nearby-container view; do not initialize UI from shared bootstrap.
- **Dependencies:** PLAN-001–PLAN-004.
- **Verification:** All referenced translation keys resolve; JSON parses; existing deployment-string assertions remain green; bootstrap does not require client UI.

### S7 / PLAN-007 — Add source, transfer, UI, and installed-native tests

- **Action:** Create.
- **Targets / Files and Symbols:**
  - `tests/lua/loot_view_sources_test.lua`: source enumeration, native exploration, reference/deduplication and manual eligibility cases.
  - `tests/lua/loot_view_transfer_test.lua`: action/runtime submission, pending-state lifecycle, Auto Loot exclusion, and bounded Auto Tidy coexistence.
  - `tests/lua/loot_view_ui_test.lua`: opening callback, list payloads, selection/refresh/close behavior and translated states.
  - `tests/lua/loot_view_vanilla_test.lua`: actual installed native-action and UI-contract checks using `MODELUS_VANILLA_LUA_DIR`.
- **Location:** New suites, following existing isolated-environment/loadfile patterns; each returns an integer assertion count.
- **Change:**
  - Cover every acceptance criterion below with explicit fixture scenarios, not file-existence-only assertions.
  - Source cases include accessible and inaccessible vehicle roots as deliberate reuse of existing discovery, vehicle access changing before Take, same-type items from different roots, no recursive bag flattening, and quarantine surviving Close/reopen but clearing on game start.
  - In the native suite, load actual `ISInventoryTransferAction.lua`, `ISTransferAction.lua`, and the queue code with `isClient()==false,isServer()==false`. Stub engine objects, not the transfer algorithm. Calling native start/update must leave item membership unchanged; actual native perform must move it once. Stub transaction-creation/query functions to raise if called; native stop's `removeItemTransaction(0,true)` is allowed as cleanup. Assert the class does not define/use `complete`.
  - Exercise a stale source at native perform, removed-corpse native validation, changed destination capacity, input metadata changes, repeated perform/rapid clicks, stop/reset, and same-type neighboring actions that must not merge.
  - Execute actual native candle conversion with a fixture proving one final replacement in destination and original absent from both source and destination; no feature-created substitute or second transfer is allowed. Treat other game-native transformations as native results, not identity corruption.
  - Assert the feature modules themselves never call item/container constructors, item cloning, `AddItem`, `Remove`, `setContainer`, floor-cache mutation, or custom completion inventory mutation. Native delegated movement/exploration remains allowed and is observed explicitly in fixtures.
  - In Auto Tidy coexistence cases, load real current queue hooks. Verify ordinary queue submission supersedes an active transaction and does not register deliberate loot as a new borrowed origin. Include a native queue rejection **after** the hook aborts the transaction: rejection must not revive that interrupted Tidy operation. A prevalidation refusal that never calls queue insertion must not trigger this hook. Do not modify Tidy hooks or claim existing Auto Tidy restoration is accepted.
  - UI/runtime cases include opening during unrelated/preexisting Auto Loot activity without cancelling or adopting it; busy-state clearing on idle; stable source display IDs; rejection-message persistence and explicit clearing; exact model status/reason precedence; initialization of newly nearby roots during an already-open session.
  - Missing native-source environment produces an explicit skip; a configured but incompatible/missing source path fails rather than silently skipping.
- **Dependencies:** PLAN-001–PLAN-006.
- **Verification:** Each suite executes individually and through the runner; assertion counts and skip status are reported. Native actual-SP-path tests are mandatory for acceptance.

### S8 / PLAN-008 — Register all new Lua files and suites

- **Action:** Modify.
- **Target / File:** `tests/lua/run.lua`.
- **Symbol:** `syntaxFiles` and `suites`.
- **Location:** Approximately 18–72 and 85–109.
- **Change:** Add all four new mod Lua files to `syntaxFiles` and all four new test files to `suites`; preserve existing entries and Lua compatibility shim. Test-file syntax is checked when the runner loads each suite.
- **Dependencies:** PLAN-007.
- **Verification:** Runner output names each new syntax target and each new suite; no new file is left unregistered. Existing suites remain green with their prior explicit optional-skip behavior.

### S9 / PLAN-009 — Document the bounded feature and synchronize its version

- **Action:** Modify.
- **Target / File:** `README.md`.
- **Symbol:** New nearby-container-view section; existing Auto Loot/Auto Tidy/test sections.
- **Location:** Existing feature documentation, approximately 57–71.
- **Change:** Describe world-context opening, individual Take/double-click to main inventory, real source identity, direct-content/non-floor scope including existing accessible vehicle roots, native exploration, automatic refresh, busy rejection, temporary Auto Loot pause/resumption, and partial Auto Tidy interruption behavior. Explain native special-item transformations are preserved, not duplicated. State that a submitted action can interrupt Tidy even if the native queue then rejects it; the interrupted operation is not revived. State excluded reference-mod settings and unsupported whole-body/bag-recursion behavior. Document the actual SP flags/native-source test command and outstanding in-game verification honestly.
- **Target / File:** `mods/modelus/common/mod.info`.
- **Symbol:** `modversion`.
- **Location:** Approximately line 8.
- **Change:** New feature bump from observed 0.11.0 to 0.12.0.
- **Target / File:** `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol:** Local `versionText`.
- **Location:** Approximately line 17.
- **Change:** Synchronize to `"Modelus v0.12.0"`. If the baseline version has changed before authorized implementation, stop for plan revision rather than overwriting another task's version.
- **Dependencies:** PLAN-001–PLAN-008.
- **Verification:** Version pair matches; PowerShell deployment validation passes; documentation does not claim deployment, native engine acknowledgement, or in-game acceptance without evidence.

## Acceptance Criteria

### AC1 — One view contains multiple real sources

- **Given:** At least two reachable same-Z zombie corpses and two kitchen containers with known direct contents.
- **When:** The primary player opens the world-context view.
- **Then:** One window displays direct items from all eligible sources with distinguishable source labels, without requiring an Auto Loot allowlist.
- **Verification:** Source/UI suites and in-game scenario.

### AC2 — Presentation preserves identity and inventory state

- **Given:** Explored sources include same-type items in different containers and a bag containing another item.
- **When:** The window opens and refreshes repeatedly without taking.
- **Then:** Each direct item appears once by identity; each original `item:getContainer()` remains unchanged; no extra items are created; the bag appears but its contents are not flattened; native floor contents and selection are not changed by the new feature.
- **Verification:** Source fixtures, structural mutation guards, native UI-contract checks, and before/after in-game counts.

### AC3 — Taking moves exactly the selected original item

- **Given:** Two ordinary, non-transforming identical-type items remain in different displayed sources and main inventory has room.
- **When:** The player takes one selected row by button or double-click.
- **Then:** Exactly that original item reaches main inventory once through one native move; the other source/item remains unchanged. Rapid repeated clicks cannot submit a second transfer while the first is pending. For a lit-candle fixture, native conversion may replace the reference but leaves exactly one resulting item, never the original plus replacement.
- **Verification:** Transfer/SP-native suites and in-game identity/count checks.

### AC4 — Stale and forbidden takes do not invent success

- **Given:** A row's source is removed, moved away, locked, unreachable, on another Z, denies removal, or destination allowance/capacity fails before submission.
- **When:** The player requests Take.
- **Then:** No transfer is submitted; the view refreshes or reports the correct reason, and no item is created or moved by feature code. Whole-body pickup is explicitly unsupported.
- **Verification:** Source/transfer/UI test matrix and in-game source-removal/capacity scenarios.

### AC5 — Single-player movement uses the verified native perform path

- **Given:** Actual installed native code in SP mode (`isClient()==false,isServer()==false`).
- **When:** A Take action starts, updates, performs or is cancelled.
- **Then:** Start/update do not move the item; native perform delegates the single move. There is no created network transaction, custom inventory-mutating completion, invented `complete()` callback, or automatic resubmission on rejection/cancellation.
- **Verification:** Native suite using the real SP branch, plus actual B42.22.2 in-game take/cancel/rejection evidence and recorded SP flags.

### AC6 — Manual taking is independent of automatic quality policy

- **Given:** Direct loot includes a non-allowlisted item, rotten food, a broken item, an unwanted item, and corpse-worn clothing that native rules permit removing.
- **When:** The player selects and takes each with sufficient capacity.
- **Then:** Automatic quality/allowlist policy does not hide or forbid it; only real hard constraints and native transfer validity apply.
- **Verification:** Source/transfer fixtures and corpse-clothing in-game check.

### AC7 — The window updates and closes safely

- **Given:** The view is open and source contents/order or player location changes.
- **When:** A dirty event or scheduled refresh occurs, or the player closes/dies.
- **Then:** Rows reflect current nearby contents, selection follows identity rather than row index, stale rows cannot be taken, one instance exists, and closing removes the window without cancelling/repeating native inventory mutation or stealing native loot-page focus.
- **Verification:** UI/runtime/SP-native tests and in-game movement/close-during-transfer check.

### AC8 — Background Auto Loot cannot compete with the interaction

- **Given:** Auto Loot has an existing allowlist and polling state.
- **When:** The view is open or a view transfer remains pending.
- **Then:** Auto Loot performs no new discovery/submission; after closing and settlement/cancellation it resumes unchanged, including when the window closed during transfer.
- **Verification:** Existing Auto Loot runtime regression cases plus new transfer-runtime tests.

### AC9 — Partial Auto Tidy coexistence is explicit

- **Given:** Current Auto Tidy queue hooks are installed.
- **When:** Manual Take submits a native action outside a borrowing transaction.
- **Then:** The acquired item is not newly registered as temporary borrowed loot; an existing active Tidy transaction is superseded according to current external-submission behavior. No full Auto Tidy acceptance is inferred.
- **Verification:** Real-hook integration fixtures including post-hook native rejection, Auto Tidy source unchanged relative to the captured pre-implementation working tree (not Git HEAD), and bounded in-game coexistence check.

### AC10 — Lua delivery and version contracts remain intact

- **Assertion:** All new behavior is Lua; no native game files or compiled dependencies are added/modified; previous working-tree changes are preserved; version pair is 0.12.0; deployment checks validate the Lua-only contract without deployment and retain existing translation assertions. Actual copying occurs only after separate authorization for in-game verification.
- **Verification:** Scoped diff inspection, Lua runner, PowerShell validation, and version-pair check.

## Verification Strategy

1. **Baseline and scope:** Before implementation record current status, version pair, and preimages/hashes of already modified/untracked files in `/tmp/opencode/unified-loot-view-baseline` as verification evidence, not application changes. Compare authorized edits and preservation of unrelated work against this captured working-tree baseline, not solely Git HEAD. In particular Auto Tidy files must remain byte-identical to their pre-implementation baseline. Do not reset unrelated changes. AC9–AC10.
2. **Lua validation:** Run `lua tests/lua/run.lua`. Require the four new suites and source syntax checks, not just a zero exit code. AC1–AC10.
3. **Installed-source integration:** Run:
   ```sh
   MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua
   ```
   Require the new native SP-path suite to execute, not skip. Use `isClient=false,isServer=false` and actual native transfer algorithms. Existing Auto Tidy tests remain regression checks only, not proof of full AC9/in-game acceptance.
4. **Deployment contracts without deployment:**
   ```sh
   pwsh -NoProfile -File tests/deploy_validation_test.ps1
   pwsh -NoProfile -File deploy.ps1 -ValidateOnly
   ```
   AC10. Do not deploy or edit installed sources as part of planning.
5. **In-game gate:** After separate authorization for deployment of the **full current Lua payload** (which includes existing partial Auto Tidy work), run the existing Lua-only `deploy.ps1`, verify target `modversion=0.12.0` and copied payload matches the repository, then launch actual B42.22.2. Do not accidentally test stale deployed 0.10.5. Test the AC1 fixture; repeatedly refresh before taking; take one of two same-type objects; double-click rapidly; take corpse clothing/non-allowlisted items; fill inventory; remove a corpse; walk away/change floor; close during an in-flight timed action; cancel; enable existing Auto Loot and current partial Auto Tidy. Record actual `isClient()/isServer()` values, source/destination identity/counts, native move/cancellation outcome, native focus, resumed Auto Loot behavior, version, and exact scenarios. AC1–AC9.
6. **Independent compliance:** Verifier checks every PLAN identifier and acceptance criterion, including actual native SP-branch execution and no feature-side item mutation. Successful mocks or source inspection alone do not establish in-game acceptance.

## Risks and Open Questions

- **Native investigation closed:** Signatures, SP mode, move/terminal observation, and focus suppression are source-grounded. No native API decision remains for the Builder.
- **Approval blocker — concurrent proposals:** Observation #3051 records `.opencode/work/nearby-loot-view-plan.md` R2, with no vehicles, no Auto Loot pause, no active Auto Tidy overlap, and native focus preserved. This proposal intentionally makes different explicit choices. Neither is approved by the current task; the orchestrator must select the authoritative contract before authorizing implementation. This file does not supersede R2.
- **Partial Auto Tidy baseline:** Current implementation is unaccepted. Inherited claims that `isClient=false` is server-only were disproved by installed-bytecode investigation; this correction does not accept the feature's missing coverage or in-game behavior. Do not silently roll its unfinished work into this task.
- **Native exploration side effects:** Opening a newly encountered root can generate legitimate game loot/music through native `checkExplored`. Repeated refresh must not refill explored roots or automatically retry an initialization exception.
- **Busy/cancellation boundaries:** Queue insertion can start synchronously. Pending ownership must precede submission and survive presentation closure until action completion/removal; do not wait on a transaction ID that does not exist in SP.
- **Native special-item behavior:** Candle/lantern transfers may replace the input item through the native delegate. Observe the returned result; do not fabricate originals or promise identity preservation for native transformations. Native errors must not trigger custom retries or compensating clones.
- **Environment:** Native-source tests are possible locally, but actual game execution has not been performed by this planner. No in-game result is claimed.
- **Reference mod:** Its identity/source/options are not specified in this delegated task. This plan implements the confirmed outcome independently and does not promise option parity.
- **Saved data:** Only transient presentation/queue coordination is introduced. Existing source items remain authoritative; no persisted-record remediation or SQL backfill applies.
- **Approval:** The orchestrator owns plan approval, implementation authorization, and final acceptance. This plan authorizes none of them. There is no remaining product-option decision to delegate: reference-mod options are excluded, and the proposed minimal interaction/scope is accepted or rejected as a whole.
