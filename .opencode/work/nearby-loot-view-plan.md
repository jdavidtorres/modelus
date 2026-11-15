# Unified nearby container contents

Revision: 2 — implementation-ready proposal; approval and implementation authorization remain with the orchestrator.

This task-specific plan supersedes the interrupted investigation draft `.opencode/work/unified-loot-view-plan.md` revision 0.1 upon approval. That draft is not an implementation authorization. In particular, its vehicle expansion, double-click shortcut, background Auto Loot suspension and acceptance of interrupting Auto Tidy are not requirements of this bounded plan.

## Objective

Provide a single interactive Lua view of the direct contents of nearby corpses and furniture. Taking an item must use its original instance and real source through the game's timed-action machinery, without creating a substitute inventory, duplicating items, or changing Auto Loot's rules.

## Scope

- A dedicated single-player window, opened from a context-menu entry, with one selectable row per real item and an explicit Take selected action.
- Existing reachable 3×3, same-Z discovery; native-discoverable non-animal corpses and furniture only. Include all direct item types rather than applying Auto Loot's allowlist.
- Display a bag as an item, not a recursively flattened second inventory.
- Initialize included unexplored containers using the native search helper; refresh while the window is visible.
- Preserve native permissions, capacity, transaction behavior and item identity.
- Bounded compatibility with the current partial Auto Tidy implementation.
- Lua tests, native-source contract tests, English translations, documentation and synchronized feature version.

### Non-goals

- No synthetic `ItemContainer`, item cloning, direct inventory movement, native inventory-pane replacement, multiplayer or other-mod compatibility.
- No floor items, vehicle storage, remote storage, expanded range, recursive bag contents, bulk Take all, drag/drop, full native item context menus, automatic collection, reference-mod settings or reference-mod assets.
- No Auto Loot policy/discovery changes or completion/redesign of Auto Tidy.
- No Java implementation, bridge, compiled artifacts, build dependencies, database/save migration, deployment, commits or cleanup of unrelated dirty work.

## Source Evidence

Line references are observations; symbols and signatures are authoritative.

### Repository

- `mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua`
  - `Sources.collectSnapshot(player, refreshFloor)` at 257–415 returns `{roots, rootSet, worldItems, worldItemList, floor}`. Each root is `{container=..., floor=boolean}`; `rootSet[container]` refers to that same root record (172,197–198).
  - Reachability: same-Z 3×3 scan and `current:canReachTo(square)` at 286–298; corpse discovery at 301–329, furniture container indices at 332–348, vehicles at 350–366.
  - The second parameter also controls root initialization: `addRoot(..., initialize, ...)` calls `pcall(helper,ISInventoryPage,container,player)` at 186. Passing true additionally rebuilds the shared floor container using `clear`/`AddItem` at 378–404. Passing false skips initialization and only reads an existing floor cache at 406–410. The planner inspected the complete `collectSnapshot` body and `addRoot`, closing the native explorer's dependency on previously summarized evidence.
  - `Sources.validateCandidate(player,item,expectedSource,expectedRoot,snapshot)` at 497–516 checks real chain membership, expected root/source, discovery membership, ownership, locks and removal permission. Reuse it independently of Auto Loot's allowlist.
- `mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua`
  - `ModelusAutoLoot.isEligible` at 88 includes automatic-collection policy, unsuitable for a manual all-items view.
  - The guarded native transfer implementation at 345–388 disables action merging and records expected instance/source/root; `tryQueueFromSource` at 420 uses original item references. Do not alter this feature.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`
  - Global `ModelusAutoTidyRuntime`, `transactions[player]` at 3–11; native/Lua queue idle checks at 28–33.
  - Origins are recorded only inside an operation context (`observeTransfer` 168–195, queue hooks 235–275, `withOperation` 293–320).
  - An external queue insertion aborts a live transaction even if its action queue is momentarily empty (241–245). The new view must wait rather than insert then repair/restore.
  - No transaction should be created merely to open the view or manually acquire an item.
- `tests/lua/run.lua`: Lua-version compatibility shim at 1–13, explicit `syntaxFiles` and `suites` arrays. Tests use isolated `loadfile`/`setfenv` environments and return assertion counts.
- `tests/lua/auto_loot_sources_test.lua`, `tests/lua/auto_loot_runtime_test.lua`, `tests/lua/auto_tidy_runtime_test.lua`, `tests/lua/auto_tidy_vanilla_test.lua`: reusable doubles/real-native-source loading patterns.
- `mods/modelus/common/media/lua/shared/Translate/EN/ContextMenu.json` and `IG_UI.json` are active translations; do not update the legacy `media/Translate/EN/*_EN.txt` instead.
- `mods/modelus/common/media/lua/shared/ModelusBootstrap.lua` prints feature availability. `README.md` has Auto Loot, Auto Tidy, Tests and Install/deploy sections.
- `mods/modelus/common/mod.info`: current `modversion=0.11.0`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua:17`: current display `Modelus v0.11.0`.
- `deploy.ps1` already validates a Lua-only payload and matching versions, and copies mod files directly. No deployment-script change is required.

### Native game and recovered investigation

Native Lua root: `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua`. Inspected installed version: `42.22.2 3d39148846`.

- `client/ISUI/ISInventoryPage.lua:1511–1523`: **colon method** `ISInventoryPage:checkExplored(container,playerObj)` returns early if explored; otherwise requests server items only when `isClient()`, locally calls `ItemPicker.fillContainer` otherwise, then marks explored and triggers `SearchNewContainer` for a local player. Call with the class receiver, as existing Auto Loot does. The floor container is constructed with a nil parent around 1531.
- `client/ISUI/ISCollapsableWindow.lua`: `new(x,y,width,height)` at 366–403, `initialise` at 14, `setTitle` at 18, `createChildren` at 26–93, `close` at 134–136 (hides only), `setResizable` at 326.
- `client/ISUI/ISScrollingListBox.lua`: `new(x,y,width,height)` at 725–764; `addItem(name,payload,tooltip)` at 141–152 stores payload in the returned entry's `.item`; `getItem(index)` at 714–716 returns the selected entry when index is omitted; `clear` at 340–345; native mouse-down assigns integer `.selected` at 577–594. `scrollToSelected` is a no-op; do not depend on it.
- `client/ISUI/ISButton.lua`: `new(x,y,width,height,title,clicktarget,onclick,onmousedown,allowMouseUpProcessing)`. Use the normal target/callback form for Take.
- `client/ISUI/ISContextMenu.lua:873–887`: `addOption(name,target,onSelect,param1..param10)`. World context event payload `(playerNum,context,worldobjects,test)` is emitted by `ISWorldObjectContextMenu.lua:213`; inventory event payload `(playerNum,context,items)` is emitted by `ISInventoryPaneContextMenu.lua:935`. World dry-run returns `ISWorldObjectContextMenu.Test` at 216.
- `client/TimedActions/ISTimedActionQueue.lua`: `getTimedActionQueue(character)` at 148–155 returns an object with `.queue`; `add(action)` at 157–201 returns that queue or nil on refusal; it can start work synchronously. `isPlayerDoingAction(player)` at 269–276 includes native character actions/climb states.
- `client/TimedActions/ISInventoryTransferAction.lua`: `new(character,item,srcContainer,destContainer,time)` at 764–862; `isValid` at 11–127; `start` at 258–318; `update` at 129–178; `stop` at 448–459; `perform` at 477–561; `transferItem(item)` around 567–680; `canMergeAction(action)` at 702–710.
  - `isValid` can return true with `dontAdd=true` when the source no longer contains the item (38–41); own stale-row validation must precede native validation before start.
  - In the non-client branch, `perform` delegates actual movement to native `transferItem` at 501–503; `transactionId==0` is normal and is not evidence of rejection in SP.
  - The client-only branch in `start` creates transactions at 306–314; `update` handles acknowledgement/rejection at 162–165. Do not confuse that branch with SP.
  - There is no transfer `complete()` method. Existing `setOnComplete(func,arg1..arg8)` at 693–696 is a callback setter; native `perform` invokes it at 543–546. This feature does not need that callback.
- `shared/luautils.lua:312` and `client/ISUI/LootWindow/ISLootWindowContainerControls.lua:212`: `container:getVehiclePart()` identifies vehicle containers.
- `shared/TimedActions/ISInventoryTransferUtil.lua:14–21`: `newInventoryTransferAction(character,item,srcContainer,destContainer,time)` substitutes `ISGrabCorpseItem` only when the item itself is a human body and the destination is the player's inventory. This does not affect ordinary contents taken from a corpse. Do not assume every returned action has `srcContainer`/`destContainer`.
- `shared/TimedActions/ISGrabCorpseItem.lua`: `new(character,item)` at 98–103 stores `.item` but no source/destination fields; `isValid` at 5–19, `start` at 35–41. **Actual body movement is in its existing `complete()` at 59–89**, not `perform()` (48–53 only advances the queue). Preserve this real native method; the prohibition on fabricating transfer completion methods does not remove it.
- `shared/TimedActions/ISBaseTimedAction.lua:28–30`: `forceStop()` delegates to the engine action; use for a failed pre-start guard. Preserve normal native cancellation semantics, even where native stop itself resets a queue; the feature must never issue a queue reset/clear directly.
- Native `getTimestampMs()` is used by `ISInventoryPage.lua:557` and `ISInventoryTransferAction.lua:253`. Native source-container selection changes only the native loot pane; it neither hides nor captures the separate window, so no focus suppression is necessary.
- Recovered memories #3042/#3045 reject a synthetic native inventory pane: native pane population/selection assumes one real container, and adding originals to a synthetic container can move them. A standalone reference-only list avoids that contract mismatch.
- Recovered #3024 remains evidence that Auto Tidy is partial/unaccepted, but the SP-branch explanation in #3018/#3024 is contradicted by current native investigation and must not be reused as fact.
- The explorer inspected the installed jar: `isClient()` reads `GameClient.client`; assignments to true occur on multiplayer/co-op connection, while menu/SP return resets it false. `isServer()` reads the dedicated-server flag. Thus the inspected SP path is **`isClient=false,isServer=false`**. The `isClient=false` native Lua transfer tests exercise the SP/direct branch, not an exclusively server branch. Confirm the flags with an actual in-game probe during manual verification; bytecode inspection is not an in-game run.

An explorer reported `lua tests/lua/run.lua` and the environment-enabled run passing during investigation. This is baseline evidence only, not verification of this proposed feature or proof of live single-player transaction ordering.

## Architectural Decisions

### D1 — Reference-only standalone window

Use a dedicated native Lua window/list rather than inserting an aggregate inventory into `ISInventoryPane`. Rows carry original object references; the list never owns items. This gives the confirmed unified view and manual acquisition without implementing unrequested drag/drop, menus or settings.

### D2 — Reuse discovery unchanged; initialize only included roots

Use `Sources.collectSnapshot(player,false)`, exclude floor/vehicle roots and classify the remaining real parents. Initialize only included unexplored roots with the native search helper before enumerating their direct items. Never call the true variant from this feature. Accept bounded read-only floor/vehicle discovery overhead rather than modifying shared discovery. Failed discovery/required checks fail closed and clear stale rows.

### D3 — Identity and fresh source validation

Each row stores `{item,itemId,source,root,kind,label}` with `source==root` for this direct-content scope. Deduplicate by object identity, not full type/name. Revalidate with a fresh read-only snapshot and exact ID/source/root before queuing and before native action start. Do not apply automatic-loot filtering or claim success merely because an action was queued.

### D4 — Serialize manual acquisition and respect partial Auto Tidy

Allow Take only for the live local player 0 with empty Lua and native character action queues and no `ModelusAutoTidyRuntime.transactions[player]` entry, when that optional runtime exists. Do not require/initialize Auto Tidy, invoke its operation API, change queue hooks, reset queues or cancel transactions. Block a second click while native work is pending.

### D5 — Native action lifecycle is authoritative

Use the verified native action factory and retain its special item semantics. Compose action-local guards rather than overriding native global prototypes or inventing completion methods. Do not reject a started successful transaction merely because it has already moved the item out of its old source. Retain native transaction/capacity/permission checks and ordinary native container focus behavior.

### D6 — No persistent state or historical remediation

The window, rows and selection are session-only. No mod-data key, inventory migration or historical-record backfill is needed. The feature release changes source metadata to 0.12.0; deployment remains separately authorized.

## Implementation Steps

### S1 — Build the source-preserving row model

**PLAN-001**

- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua`.
- **Symbol:** New module `ModelusNearbyLootModel`; `collectRows(player)`, `validateRow(player,row)`.
- **Location:** New file; reuse `AutoLootSources.collectSnapshot` and `validateCandidate` at the locations above.
- **Change:**
  - Require the existing source helper. `collectRows` returns `{rows=array,available=boolean}`; unavailable player/discovery/API errors return an empty unavailable result.
  - Take a false/read-only snapshot. Exclude `root.floor`, `container:getType()=="floor"`, non-nil `getVehiclePart()`, and nil/unknown parents. Classify `IsoDeadBody` as corpse; a non-vehicle `IsoObject` parent as furniture. Protect required native calls; do not guess a class or permission after an error.
  - For included unexplored roots, call native `ISInventoryPage:checkExplored(container,player)` once, using the class receiver (`pcall(ISInventoryPage.checkExplored,ISInventoryPage,container,player)`); verify exploration afterward. Do not initialize excluded roots, call the fill API yourself, duplicate the helper's music event, or synthesize items. Keep a weak-key session set of failed initialization attempts: a thrown/failed initialization must not be retried on every refresh, because generation may have partially happened. Such a root stays unavailable until an external native search establishes `isExplored()==true`; do not set that flag manually.
  - Read direct `getItems():size()/get(index)` entries. Include each original item once only when fresh `validateCandidate` returns that root as both source and root and `getID()` is available.
  - Store exact references/ID, kind and an English-translatable source label with a per-snapshot container index, making identical item names from different roots distinguishable. Preserve scan order; do not introduce item stacks.
  - `validateRow` takes a new false snapshot, verifies the same ID and real item/container membership, reclassifies the root into scope and requires `validateCandidate(player,row.item,row.source,row.root,snapshot)` to return those originals. Return a boolean; do not initialize/search from validation.
  - Never call item container setters, inventory Add/Remove functions, cloning/factory APIs, Auto Loot eligibility or Auto Tidy APIs.
- **Dependencies:** None.
- **Verification:** PLAN-006 model cases; explored source arrays and item container references remain unchanged after opening/refreshing; only included unexplored roots are searched.

### S2 — Implement the guarded manual acquisition controller

**PLAN-002**

- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLoot.lua`.
- **Symbol:** New `ModelusNearbyLoot.isIdle(player)`, `take(player,row)`, `open(player)`, `onFillWorldObjectContextMenu(playerNum,context,worldobjects,test)`, `onFillInventoryObjectContextMenu(playerNum,context,items)`, `install()`; local `validateForAction(player,row)` and `decorateAction(action,player,row)`.
- **Location:** New file; reuse native timed queue and transfer factory.
- **Change:**
  - Require `TimedActions/ISTimedActionQueue`, `TimedActions/ISInventoryTransferUtil`, the new model and window modules. Use the global-plus-return pattern with an installation flag.
  - Implement D4 with `ISTimedActionQueue.getTimedActionQueue(player).queue` empty, `ISTimedActionQueue.isPlayerDoingAction(player)==false` and optional `ModelusAutoTidyRuntime.transactions[player]==nil`. Resolve the optional runtime at invocation time; do not require it. Validate `getSpecificPlayer(0)==player`, player number 0 and alive/not-in-vehicle state. Missing required safety APIs deny acquisition. Do not treat `isClient()==false` as server-only or block SP with a client-mode test.
  - `validateForAction` checks current actor safety, `Model.validateRow`, destination `isItemAllowed(item)` and `hasRoomFor(player,item)`; it does not test queue emptiness. `take` first checks `isIdle` and this validator.
  - Construct through `ISInventoryTransferUtil.newInventoryTransferAction(player,row.item,row.source,player:getInventory())`; retain native duration and special body-item dispatch. Before submission copy expected item/source/root/ID into action-local Lua metadata captured by the guards, independently of the action's source/destination fields and the mutable selected-row reference. This copies metadata only, never an inventory item; selecting/replacing another row must not retarget an accepted action.
  - Decorate the returned instance only. Capture native methods first. `isValid` requires `self.item==expectedItem` and `validateForAction` before start, then delegates native `isValid`; after `modelusNearbyLootStarted` is true it delegates native validity without the pre-start membership test. `start` performs the same fresh pre-start validator and native validity check, calls `self:forceStop()` and returns without native start on failure, otherwise sets the feature-specific started flag before delegating native start.
  - Protect the actual local movement boundary as well: for an ordinary factory result wrap its existing `transferItem(item)` so it delegates only for the exact expected item after fresh `validateForAction`. For the human-body factory branch, decorate its **existing** `complete()` similarly before invoking native complete. A failed boundary returns false without invoking native movement or native body-dropping side effects. Never create a `complete` method for an ordinary transfer action. This closes access/source changes during a timed animation without misclassifying a completed client transaction.
  - Set this instance's `canMergeAction` to return false. Preserve all delegated method arguments/returns; do not alter native global prototypes, focus behavior, transaction IDs or queue functions.
  - Keep the pre-start item/source/destination validator separate from `isIdle`: once this action is queued, its own queue membership must not invalidate it. Install every guard and expected-reference field before `ISTimedActionQueue.add`, since insertion can start the action synchronously.
  - Install all guards before `ISTimedActionQueue.add(action)`. That call returns a queue on acceptance and nil on refusal: `take` returns true only for non-nil accepted submission and false for refusal/errors. Do not clear/reset queues, retry automatically or remove items manually after any result.
  - Do not replace `perform`, install a completion callback, register borrowed origins or assert transfer completion from queue acceptance. Refreshed original membership determines subsequent display; engine queue/native-action state blocks repeated Take.
  - Open/reuse one window for player 0; replace an old player's window when the player instance changes. Instantiate with the constructor in PLAN-003, `initialise`, `addToUIManager` and `setVisible(true)`; do not add a second visible instance.
  - Register both verified context events exactly once. Both add `ContextMenu_ModelusNearbyLoot` using `context:addOption(label,nil,function() Auto.open(player) end)` for the live primary player. They need no selected-item traversal or source inference.
  - In the world callback's `test==true` path, set `ISWorldObjectContextMenu.Test=true` for that eligible primary player and return without adding a real option, scanning or searching containers. In non-test paths add only the opening option, not an eager scan. The inventory-context entry is the reliable fallback if a corpse click opens native looting rather than a world menu.
- **Dependencies:** PLAN-001, PLAN-003.
- **Verification:** PLAN-006/007; exact identity/source/factory arguments; synchronous-startup acceptance; duplicate-click, changed-source, capacity and active-Auto-Tidy denials enqueue nothing.

### S3 — Create the unified native Lua window

**PLAN-003**

- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootWindow.lua`.
- **Symbol:** New `ModelusNearbyLootWindow`, derived from `ISCollapsableWindow`; `new(x,y,width,height,player,controller)`, `createChildren()`, `update()`, `refreshRows()`, `onTakeSelected()`, `close()`.
- **Location:** New file; native UI constructors and selection contracts listed in Source Evidence.
- **Change:**
  - Require `ISUI/ISCollapsableWindow`, `ISUI/ISScrollingListBox`, `ISUI/ISButton` and the new model. Delegate construction to `ISCollapsableWindow.new(self,x,y,width,height)`, save the actor/controller, and set the translated title. `createChildren` delegates native base creation before adding controls.
  - Construct the list with `ISScrollingListBox:new(x,y,width,height)` and the button with `ISButton:new(x,y,width,height,title,self,ModelusNearbyLootWindow.onTakeSelected)`. Initialise/add child controls using native UI methods. Use the native close control; no additional feature settings.
  - Inject the controller into the constructor; do not require the controller from the window and create a dependency cycle.
  - For each row call `list:addItem(originalDisplayName.." — "..row.label,row)`. A selected `list:getItem()` returns the list entry; its `.item` is the model row. Never confuse integer `.selected`, list entry and original `row.item`. Use native single-selection/highlighting and restore `.selected` by identity after rebuilding; do not rely on the native no-op `scrollToSelected`.
  - Refresh immediately on open and every 500 ms while visible using the native millisecond clock. Preserve selection only by original item identity; clear it if that row disappears or discovery becomes unavailable.
  - Disable Take without selection or while the idle gate is false. A failed validation/enqueue refreshes the list and displays a translated failure message. Queue acceptance must not display a successful-transfer claim.
  - Opening/refreshing performs no transfer. In `close`, delegate `ISCollapsableWindow.close(self)` to hide and remove the window from the UI manager; never cancel an accepted native action. `update` delegates native update and does no discovery when hidden; death closes the window. A reopened hidden window is reattached once. No custom dragging of inventory items, double-click transfer or native item context menus.
- **Dependencies:** PLAN-001.
- **Verification:** PLAN-006 UI cases and manual checks: one window, stable identity selection, live updates, disabled controls, close/death cleanup.

### S4 — Add translations and feature bootstrap reporting

**PLAN-004**

- **Action:** Modify.
- **Files:** `mods/modelus/common/media/lua/shared/Translate/EN/ContextMenu.json`; `mods/modelus/common/media/lua/shared/Translate/EN/IG_UI.json`; `mods/modelus/common/media/lua/shared/ModelusBootstrap.lua`.
- **Symbol:** New `ContextMenu_ModelusNearbyLoot`; new `IGUI_ModelusNearbyLootTitle`, `IGUI_ModelusNearbyLootTake`, `IGUI_ModelusNearbyLootEmpty`, `IGUI_ModelusNearbyLootUnavailable`, `IGUI_ModelusNearbyLootTakeFailed`, `IGUI_ModelusNearbyLootCorpse`, `IGUI_ModelusNearbyLootFurniture`; existing bootstrap print function.
- **Location:** Existing JSON objects and existing per-feature bootstrap messages.
- **Change:** Add English copy for Nearby containers, Take selected, empty/unavailable/failure states and corpse/furniture source labels. Add one bootstrap message identifying the manual nearby-contents view. Preserve every existing translation and feature message; do not change legacy translation files.
- **Dependencies:** PLAN-001–003 for final consumed keys.
- **Verification:** JSON parses; every referenced new key resolves; no existing keys removed; bootstrap syntax check passes.

### S5 — Document the feature and synchronize its version

**PLAN-005**

- **Action:** Modify.
- **Files:** `README.md`; `mods/modelus/common/mod.info`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol:** New nearby-contents README subsection; `modversion`; `local versionText`.
- **Location:** README adjacent to Auto Loot; existing version declarations.
- **Change:** Document entrypoint, separate window, selection/Take workflow, native nearby scope, direct contents, source identity, native capacity/action behavior and waiting for Auto Tidy. Explicitly distinguish manual acquisition from Auto Loot allowlisting and explain unsupported extras. Preserve the current partial Auto Tidy qualification. Set both source/display versions from 0.11.0 to 0.12.0. If these declarations changed before implementation, stop for a bounded revision rather than overwriting another release.
- **Dependencies:** PLAN-002–004.
- **Verification:** Matching version declarations and deploy validation; documentation describes the implemented controls and does not claim broad Auto Tidy or multiplayer support.

### S6 — Add portable behavior and UI regressions

**PLAN-006**

- **Action:** Create.
- **Files:** `tests/lua/nearby_loot_model_test.lua`; `tests/lua/nearby_loot_runtime_test.lua`; `tests/lua/nearby_loot_ui_test.lua`.
- **Symbol:** New isolated suites returning assertion counts.
- **Location:** New files, following existing Lua test environments.
- **Change:**
  - Model: corpse plus multi-index furniture, two identical types with distinct IDs/origins, duplicate same-instance entries, direct bag row without nested rows, floor/vehicle/player-owned/inaccessible/locked roots, missing APIs, ID/source changes and failed discovery. Verify only false snapshots, original refs and scoped one-time native search; forbid source/item mutations and excluded-root initialization. A throwing partially successful search is not automatically retried on later refreshes.
  - Runtime: constructor/factory exact arguments; idle/native-action/Auto-Tidy gating; destination permission/capacity failure; stale row before click and changed source before native start; source/access loss after start but before real local movement; repeated click; cancelled/rejected transfer; preservation of native action returns and post-start transaction validation. Test ordinary `transferItem` and the special item's existing `complete` guard, including special actions without source/destination fields. Simulate existing background Auto Loot acquiring the displayed original before Take: fresh source validation must deny another transfer, without pausing or reconfiguring Auto Loot.
  - UI: idempotent entrypoint/window reuse, opening without transfer, exact payload on selection, 500-ms refresh, selection preservation/removal, unavailable/empty/failure states, button gating, close/death behavior and no callback after close.
  - Load real existing Auto Tidy runtime queue hooks in a bounded integration fixture: manual Take creates no transaction/origin/return work; an existing transaction even with empty queues blocks Take without changing its state, origins, superseded flag or queue.
- **Dependencies:** PLAN-001–004.
- **Verification:** All named scenarios assert counts, original object identity and untouched unrelated state; new suites pass under the repository runner.

### S7 — Exercise actual native transfer Lua contracts

**PLAN-007**

- **Action:** Create.
- **File:** `tests/lua/nearby_loot_vanilla_test.lua`.
- **Symbol:** New native-source contract suite.
- **Location:** New file, using `MODELUS_VANILLA_LUA_DIR` like existing native tests.
- **Change:**
  - Load installed `client/TimedActions/ISInventoryTransferAction.lua`, `shared/TimedActions/ISInventoryTransferUtil.lua` and `shared/TimedActions/ISGrabCorpseItem.lua` with their native base/queue dependencies through isolated native doubles, not a replacement transfer action. Test the required SP branch as `isClient=false,isServer=false`.
  - SP branch: constructor gives a finite positive duration and `transactionId==0`; start calls no item-transaction creation/wait-for-server API. Exercise real native `perform`/`transferItem`, asserting the native engine movement boundary receives the original and applies one move to the fixture's source/destination. Clearly identify native engine doubles; do not replace `perform` with a mock that supplies movement. Source count decreases once; destination contains that exact instance once. Moving the original externally before native update must stop safely.
  - Keep a defensive `isClient=true` branch labelled **client/MP, unsupported gameplay**. Start must create a transaction using exact original references. Before explicitly simulated acknowledgement assert no local move; real native client perform must not locally transfer the item. Test delayed acknowledgement, rejection, refusal/ID zero and cancellation. Stub `isItemTransactionDone(0)` false to avoid the native empty-transaction/allMatch hazard; do not patch native code or present this simulation as SP proof.
  - Cover canonical human-body dispatch with real `ISGrabCorpseItem` methods: its `perform` only advances the queue; its existing `complete` owns body movement. Test the guarded existing completion without inventing a completion method for `ISInventoryTransferAction`, and without assuming the special action has source/destination fields.
  - With no native path, report explicit skipped native verification; with an explicitly supplied missing/invalid root, fail. An environment-enabled run must execute nonzero branch assertions, not count a skip as success.
- **Dependencies:** PLAN-002, PLAN-006.
- **Verification:** Environment-enabled native suite exercises both branches and exact-instance/no-duplicate assertions. A simulation is labelled as such and never presented as live in-game single-player verification.

### S8 — Register checks and record reproducible game verification

**PLAN-008**

- **Action:** Modify.
- **Files:** `tests/lua/run.lua`; `README.md`.
- **Symbol:** `syntaxFiles`, `suites`, nearby-contents verification instructions.
- **Location:** Existing runner arrays and README Tests/nearby-contents sections.
- **Change:** Register all three new runtime modules and four test files for syntax checks; register the four suites for execution using the established optional-native-path convention. Document required commands and the manual scenarios below, including the distinction between native simulations and game verification.
- **Dependencies:** PLAN-001–007.
- **Verification:** Run portable/full-native Lua checks and deployment validation. Record exact tested game version and all manual outcomes; if game execution is unavailable, mark the affected acceptance criteria unverified rather than complete.

## Acceptance Criteria

### AC1 — One unified, identity-preserving view

- **Given:** Two explored nearby corpses and furniture roots, including two identically named items and one bag.
- **When:** The player opens/refreshes the view.
- **Then:** All eligible direct originals appear once, distinct instances remain distinct, source labels distinguish roots, and no contained item changes real container/count. The bag appears as one row without flattened children.
- **Verification:** Model/UI suites plus manual source inventory/ID inspection.

### AC2 — Search and scope remain native and bounded

- **Given:** An unexplored included root and excluded floor/vehicle/owned/out-of-range/other-Z/blocked roots.
- **When:** The view refreshes.
- **Then:** Included unexplored storage is searched through the native helper; excluded sources are not initialized or shown. The view never rebuilds or clears native floor storage.
- **Verification:** Model call counters, existing source regressions and same-Z/wall/manual checks.

### AC3 — Taking uses the original native action

- **Given:** A valid selected original, permitted destination and idle actor.
- **When:** Take selected is clicked.
- **Then:** Exactly one canonical native action receives that original and real source. Successful ordinary-item completion removes one original from the source and leaves that same instance in the destination, without another instance being created. Special items retain canonical native pickup behavior.
- **Verification:** Runtime/native suites and live single-player identity/count check.

### AC4 — Stale or unsafe work is denied

- **Given:** A moved/removed item, changed ID, lost source access, full/disallowed destination, missing safety API, busy queue or dead/in-vehicle actor.
- **When:** Take is clicked or pre-start validation runs.
- **Then:** No manual inventory mutation or unsafe new transaction occurs. A stale pre-start action is cancelled; a second click while pending cannot queue another acquisition.
- **Verification:** Targeted runtime/native cases and move-away/capacity manual checks.

### AC5 — Auto Tidy is not accidentally cancelled or invoked

- **Given:** Auto Tidy is absent, idle, or has a transaction entry during an empty-queue gap.
- **When:** The view opens/refreshes or Take is attempted.
- **Then:** Listing does not create any transaction; ordinary idle manual acquisition is not borrowed/returned; active Auto Tidy blocks Take without aborting or modifying the transaction.
- **Verification:** Real-runtime-hook integration fixtures plus bounded live enabled/disabled and active-operation checks. This does not certify all of Auto Tidy.

### AC6 — UI lifetime and selection are safe

- **Given:** An open window with a selected item.
- **When:** Time advances, the item disappears, discovery fails, the window closes, or the player dies.
- **Then:** Visible contents refresh within the 500-ms interval plus one UI update, selection is retained only for the exact surviving original, unavailable state clears stale rows, and closed/dead windows stop refreshing without cancelling already accepted native work.
- **Verification:** Clock-controlled UI suite and live UI checks.

### AC7 — Existing mod contracts and Lua-only delivery remain intact

- Existing Auto Loot and Auto Tidy application files remain unchanged; existing suites pass.
- No new settings, persistent inventory state, Java/Gradle dependencies or compiled payloads.
- English translations resolve and source/display versions both equal 0.12.0.
- **Verification:** Diff against preimplementation dirty baseline, runner, JSON/version assertions and deployment validation.

### AC8 — Native-source evidence is not misreported as live SP

- The native-source suite exercises and labels both branches with nonzero assertions when configured.
- Live single-player verification records the actual game version, success and refusal/cancellation scenarios with before/after item IDs/counts.
- Missing game access is reported as unverified and prevents claiming those manual acceptance criteria complete.

## Verification Strategy

From repository root:

1. `lua tests/lua/run.lua` — portable syntax/behavior/UI suites; AC1–AC7. Explicit native skips do not establish AC8.
2. `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua` — nonzero native-source branch assertions; AC3/AC4/AC8 simulations plus all regressions.
3. `pwsh -NoProfile -File tests/deploy_validation_test.ps1` — matching versions/Lua-only package; AC7. Do not deploy as part of this command.
4. Parse changed translation JSON and inspect consumed keys; compare final diff against the recorded dirty baseline. Do not discard unrelated working-tree changes.
5. After separate game-install/test authorization, use an actual single-player save:
   - Prepare explored corpse/furniture sources with known distinct IDs, duplicate names and a bag; open the view and check identity/count invariants.
   - Open near an unexplored cupboard; verify native search occurs and floor/vehicle containers remain excluded.
   - Take an ordinary item and bag separately; verify same-instance source decrement/destination increment once.
   - Repeat-click, fill destination, move an item in native UI, leave range, change Z and test a wall-blocked source. Confirm denied/vanishing stale rows and no duplication.
   - Record a diagnostic runtime probe of `isClient()` and `isServer()` in the actual single-player session (expected both false for the inspected build). Verify successful local timed transfer and refused/cancelled attempts. Do not infer live SP behavior from a simulated `isClient=true` multiplayer transaction.
   - With Auto Tidy enabled, confirm manual loot stays acquired. During a supported active native operation, attempt Take and confirm operation/tidying is not aborted; repeat with Auto Tidy disabled.
   - Close/reopen, wait through refresh, kill/recreate the local player and check no stale window work.
   - Record actual game version, scenario outcomes and item IDs/counts. Deployment and save modification require their own authorization.

## Risks and Open Questions

- **Planning status:** No unresolved implementation architecture or native-signature blocker remains. Source and bytecode evidence resolve the prior draft's outstanding decisions. Approval does not constitute implementation or manual acceptance.
- **Execution gate:** Native Lua sources are accessible, but live game verification has not been performed. Actual SP mode flags, timed transfer and special-body engine completion cannot be proven solely by mocked native boundaries.
- **World-context reachability:** Native world-context events can be skipped by native early-return/menu routing. Both context entrypoints are implemented, so the inventory-item menu provides the fallback. Manual verification must record which route a corpse/furniture click uses; do not add native loot-page injection to compensate.
- **Existing partial feature:** Auto Tidy remains independently unaccepted with known broader coverage gaps. This plan establishes narrow noninterference, not full feature acceptance or release certification.
- **Concurrent background changes:** Auto Loot remains enabled according to its existing configuration. It can legitimately acquire a displayed allowlisted item; the list must refresh and fresh Take validation must reject the vanished source membership. A stable snapshot or paused Auto Loot is not promised.
- **Dirty baseline:** Numerous feature, version, translation and test changes predate this task. Preserve them; isolate this task's diff. A deployment would also ship those changes and is not authorized by plan approval alone.
- **Native search side effect:** Searching an unexplored included container legitimately initializes native loot; it is not a read-only save operation. Only eligible in-scope roots may be searched.
- **Historical memory correction:** The old claim that this installed build runs SP with `isClient=true` is contradicted by native source/bytecode. Do not convert normal SP `transactionId==0` into a transfer failure. No runtime-source changes to Auto Tidy are authorized by correcting that explanation.
- **Compatibility:** Only inspected native APIs and single-player are supported. If signatures differ in the target installed build, stop the affected step for a bounded plan revision.
