# Nearby containers: native multi-source list and drag/drop

Revision: 3 — supersedes revision 2 destination semantics with the user's explicit no-op contract. Proposal pending orchestrator approval; no implementation authorization.

**Requirement correction:** the user rejected the custom list and Take selected interaction. Do not implement `NearbyLootPanel`, an `ISScrollingListBox`, a Take button, or another window. Use the SAME native `ISInventoryPane` with native selection, stacks, rendering and drag/drop.

**Authoritative drop clarification:** Nearby is a navigation control, not a recipient. An item released on its square stays in its original container. Consume that drag without selecting Nearby, moving an item, queuing any action or falling through to Floor. The interim Floor interpretation is superseded; this contract applies with Nearby selected or unselected.

## Objective

Add a Nearby containers square to the native right loot panel's container strip. Selecting it presents the direct contents of eligible nearby corpses/furniture in the existing native inventory list. The player selects and drags originals to real inventory, bags, physical container buttons or the world floor using native interaction and native timed actions, retaining each item's actual source.

## Scope

- Lua-only, primary local single-player, existing same-Z reachable 3×3 source footprint.
- Same `page.inventoryPane` instance: native details rows, sorting, collapse/expand, Ctrl/Shift/marquee selection, scrolling, tooltips, drag visuals and native drop targets.
- Multi-origin groups containing original `InventoryItem` references; bags remain direct items, not flattened recursively.
- Native double-click/context acquisition and existing native bulk entrypoints must use real per-item sources, not the UI backing container.
- No invented game container, item reparenting, cloned items, shared synthetic membership or Java bridge.
- Explicitly close every route that could interpret the aggregate as an implicit deposit destination.
- Preserve normal physical views and native explicit-target operations; preserve native SP movement, duration, special-action dispatch and transformations.
- Portable tests, tests executing installed native UI/action methods, in-game checks, documentation and synchronized version.

### Non-goals and semantic limit

- No new action button, separate window, alternative custom list, native-game file edits, Java/Gradle/build dependency, multiplayer, third-party-mod compatibility or deployment.
- No larger range, floor/vehicle/animal-source expansion, recursive contents, Auto Loot policy change or Auto Tidy redesign.
- Dropping ON the Nearby aggregate square is explicitly a no-op: originals remain in their inventory/source, with no floor fallback, transfer, walking action or automatic destination selection. The user must choose a specific physical container. This applies whether Nearby is currently selected or not.
- The active aggregate list is likewise not a physical recipient; implicit “put into selected right container” is refused. Specific real container icons, including the physical floor icon, retain native behavior. This destination policy is settled by the user's correction, not an open question.
- Details mode only while Nearby is active. Full aggregate joypad discovery/navigation is not promised; native physical modes remain available.
- No persistence/backfill, unrelated cleanup, commits or release deployment.

## Source Evidence

Line numbers describe the inspected on-disk sources, not permanent identifiers.

### Repository baseline

- `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua`
  - `Model.collectRows(player)`, 55–105: `{rows,available}`; original `item`, captured `itemId`, real `source/root`, kind and label.
  - Native exploration via `checkExplored`; failed individual searches are memoized/skipped. Sources are direct corpse/furniture contents, not vehicles/floor/animals or recursive bags.
  - `Model.validateRow(player,row)`, 107–116: ID, kind and fresh source/root validation.
- `mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua`
  - `Sources.collectSnapshot(player,refreshFloor)`, 257–415, reachable same-Z 3×3 roots.
  - `false` does not initialize roots or rebuild floor. `true` can clear/repopulate native floor: never request it from the aggregate model.
  - `Sources.validateCandidate(player,item,expectedSource,expectedRoot,snapshot)`, 497–516: actual membership, source/root identity, reachability/ownership/locks/removal.
- `mods/modelus/common/media/lua/client/nearby-loot/NearbyLoot.lua`
  - `isIdle`, 21–29, and `take`, 40–81, implement the old single-item/main-inventory-only workflow. They cannot be reused as a per-item gate for a native queued multi-item drop.
  - `open`, 83–101, constructs `NearbyLootWindow`; context callbacks, 103–116, call it; `install`, 118–125, registers callbacks.
- `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootWindow.lua`: obsolete separate `ISCollapsableWindow`, custom list and Take button.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`
  - Queue wrappers at 235–289 abort a live transaction on external queue insertion, even before native acceptance.
  - `observeTransfer`, 168–196, records real sources only within its transaction context; manual drag must not manufacture such a context.
- Existing Nearby suites are `tests/lua/nearby_loot_model_test.lua`, `nearby_loot_runtime_test.lua`, `nearby_loot_ui_test.lua`, `nearby_loot_vanilla_test.lua`. None currently certifies native drag/drop.
- `tests/lua/run.lua` explicitly registers syntax files/suites and supplies `setfenv` compatibility.
- Active translation files: `mods/modelus/common/media/lua/shared/Translate/EN/IG_UI.json`, `ContextMenu.json`.
- Version observed: `mods/modelus/common/mod.info` = `0.12.0`; `ModelusMainScreen.lua:17` = `Modelus v0.12.0`.
- Existing dirty/untracked work is extensive and must remain intact. `deploy.ps1` already implements Lua-only validation/copying.

### Actual installed native sources

Root: `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua`; recovered build B42.22.2. The game has no CodeGraph index; its actual Lua files were inspected directly. No live game/test run was performed during this planning revision.

Read-only source fingerprints, with CRLF normalized to LF (Adler-32 is an upgrade-detection checksum, not a security claim):

| Native file | LF bytes | Adler-32 |
| --- | ---: | ---: |
| `client/ISUI/ISInventoryPane.lua` | 111776 | 3795077573 |
| `client/ISUI/ISInventoryPage.lua` | 85163 | 757927438 |
| `client/ISUI/ISInventoryPaneContextMenu.lua` | 223035 | 3014839166 |

**`client/ISUI/ISInventoryPane.lua`**

- `refreshContainer()`, 2039–2208, has no item-provider hook: enumerates `self.inventory:getItems()` at 2098. Builds `itemindex`, `itemslist`, native group metadata/sort/collapse state. For N members a finalized group has `.items={first,first,second,...}` and `.count=N+1`: index 1 is a duplicate header sentinel.
- `getActualItems(items)`, 915 onward, expands from index 2 and deduplicates original references. Native multi-source payloads are valid.
- `update()`, 1836–1992, prunes individual selection using `item:getContainer() ~= self.inventory` at 1854; world release uses anchor type/ancestry at 1934/1938. Calling original then repairing is unsafe: it can remove selection or enqueue a drop.
- Private `isSelectAllPossible(page)`, 1825–1834, is an upvalue required when porting update: page exists, visible, not collapsed, mouse over, and native selection nonempty. Re-declare it in the active adapter.
- `renderdetails(doDragged)`, 2212–2604, renders `itemslist`, reconstructs visible `items`, and preserves native drawing closures. It dynamically calls `self:refreshContainer()` when anchor dirty or group classification changes. Its only anchor lock gate is `inventory:isLockedToCharacter(player)` at 2224. A permanent real unlocked external backing container permits reuse of the ORIGINAL renderer.
- Renderer-private locals: `favoriteRecipeInputStarSize`, `normalTextColor`, `unwantedTextColor`. Do not copy the renderer or try to import those locals.
- `onMouseDown(x,y)`, 1646–1754: native selection, stack expansion and drag payload creation at 1715–1726. `onMouseMove`, 747–810: native drag threshold >4 pixels.
- `saveSelection`, 1994–2013, and `restoreSelection`, 2015–2037, identify a group by its representative; blindly reusing this can add newly arrived same-name items to an existing selection.
- `onMouseUp(x,y)`, 1218–1279: foreign drag reception transfers to `self.inventory`; it then calls source `onMouseUp(0,0)` and clears globals. Source-local cleanup is a different branch and must keep working.
- `canPutIn()`, 1281–1321, singular destination; false is required for the active aggregate pane.
- `ISInventoryPaneDraggedItems:getDropContainer()`, 1326–1361: distinguishes real icon, left pane, right pane, outside-UI floor.
- Its `update()`, 1363–1461, must explicitly mark `itemNotOK[item]=true` for a rejected aggregate destination: nil container/empty map alone does NOT reject. Native physical-target capacity/favorites/containment logic can be retained. Shortcut at 1410 treats equal anchor/destination as self-drop.
- `transferItemsByWeight(items,container)`, 634–660, sorts natively and transfers from EACH `item:getContainer()` at 657. Floor calls native `dropItem`; corpse can directly create `ISGrabCorpseItem`.
- `lootAll()`, 690–716, reads only the anchor; active implementation must use aggregate items if invoked. `transferAll()`, 718–745, deposits into `getPlayerLoot(player).inventory`, requiring an aggregate-destination guard even on the LEFT pane.
- `onMouseDoubleClick`, 1148–1215, uses original per-item source, native heavy/body dispatch and optional clothing follow-up. Native direct `onContext` callbacks are bound to the CLASS function in `createChildren`; an instance override alone will not rebind existing row controls.
- `doButtons`, 409–549, classifies personal/bag/external using the anchor. A real external floor backing keeps native external Grab affordances; do not add custom controls.
- `rendericons`, 1803–1823, reads only anchor; `setMode(mode)`, 2799. Force details while active and restore previous mode when leaving.

**`client/ISUI/ISInventoryPage.lua`**

- `createChildren`, 68–195, creates the SAME native pane and container strip; calls `refreshBackpacks` before returning.
- Physical buttons are authoritative `backpacks`/`buttonPool` entries with `.inventory`; `addContainerButton(container,texture,name,tooltip)`, 1461–1509, cannot represent the aggregate.
- Native `GetFloorContainer(player)`, 1526–1534, returns the existing real floor container; it is an external, parentless UI backing object. Reading/binding it does not require replacing/rebuilding its items.
- `update`, 482–536, and `refreshBackpacks`, 1537–1907, overwrite strip scroll extent/selected button/native backing. Active integration must reassert its real floor backing and separate UI-only selection. Native physical/floor maintenance still runs.
- `selectContainer(button)`, 1088–1120, is explicit physical navigation. `selectButtonForContainer(container)`, 1143–1161, and `setForceSelectedContainer(container,ms)`, 555–558, are automatic focus routes; queued transfer calls these repeatedly.
- Deferred force selection applies directly during refresh at 1859–1870. Clear it on entry; suppress new automatic focus while active.
- `prerender`, 630–681, draws singular weight/title/capacity; `drawTextRight(str,x,y,r,g,b,a,font)`, 700–708, provides a narrow drawing interception point without falsifying title metadata.
- `onMouseWheel(del)`, 1302–1328, cycles registry containers rather than scrolling to arbitrary extra children. Use an extra logical UI position, not an extra registry entry; preserve lock skipping and 750-ms wrap behavior.
- `dropItemsInContainer(button)`, 990–1025, uses the REAL `button.inventory` and receiver pane/helper. `canPutIn()`, 2044–2077, checks hovered physical button. Do NOT globally disable page deposits just because aggregate mode is active.
- `onBackpackMouseUp(x,y)`, 1360–1366, is a button-instance method: calls `ISButton.onMouseUp`, then `page:dropItemsInContainer(self)`, then click selection if no drop. Physical buttons explicitly bind this method at 1489. A plain new ISButton does NOT inherit this physical reception path.
- `client/ISUI/ISButton.lua:onMouseUp(x,y)`, 33–49, invokes onclick only when pressed/allowMouseUpProcessing. A drag entering a plain square need not trigger its onclick. Therefore the aggregate needs an explicit drag-release handler, independent of its normal activation callback.
- Native target distinction is positional, not floor-container identity: pane helper `getDropContainer`, 1326–1360, returns `"button"` for a hovered physical icon, `"inventory"`/`"loot"` for panes, `"floor"` only when NO top-level UI is under the pointer, and nil over unrelated UI. Native source `update`, 1885–1963, schedules outside-UI floor drops only after event handlers, when no UI is under the pointer and the source is not floor. Releasing over a UI square is not natively a world-floor gesture.
- `keepSelectedButtonVisible`, 36–50, dereferences `selectedButton` before its nil check.
- Icon size changes: `onInventoryContainerSizeChanged()`, 2110–2130; sizes 32/40/48.

**Native consumers and action boundaries**

- `client/ISUI/ISInventoryPaneContextMenu.lua`
  - `getContainers(character)`, 2425–2443, and CraftTooltip at 3082–3101 enumerate every `button.inventory`, including recipe Java consumers. No aggregate descriptor belongs there.
  - `onGrabItems(items,player)`, 3866–3908; `onMoveItemsTo(items,dest,player)`, 2951–2965; `dropItem(item,player)`, 3804–3838: real per-item sources and real explicit destinations.
  - `onPutItems(items,player)`, 2870–2886, ignores `page.canPutIn` and uses `loot.inventory`.
  - Implicit put option sites: 679–682/718–722 and 925–929. Direct/stale callbacks also need a guard.
  - `createMenu(player,isInPlayerInventory,items,x,y,origin)`, 26; original pane mouse right-click does not supply `origin`. A wrapper around the originating pane callback must explicitly scope provenance while this menu is built.
  - `equipHeavyItem(playerObj,item)`, 4130–4147, queues native unequip/walk and `ISEquipHeavyItem`; `grabCorpseItem`, 4149–4160, queues native body action.
- `client/ISUI/ISContextMenu.lua`: options use `.onSelect`, `.notAvailable` and `.subOption`; recurse through `menu:getSubMenu(option.subOption)`. Callback wrappers must preserve native target/arguments/returns.
- `client/ISUI/LootWindow/ISLootWindowContainerControls.lua`
  - `getDisplayedContainer`, 197–205; `getDisplayedObject`, 207–219; `arrange`, 118–195; `handleJoypadContextMenu`, 221–242.
  - Returning nil from active displayed-container resolution suppresses physical stove/trash/fuel/mannequin handlers through original native arrangement, including gamepad menus.
- `client/ISUI/InventoryWindow/Handlers/TransferSameType.lua`
  - Table `ISInventoryWindowControlHandler_TransferSameType`: `shouldBeVisible`, 6; `perform`, 22; `getItemsToTransfer`, 51. Destination is the right pane anchor.
- `.../InventoryWindow/Handlers/TransferAll.lua`
  - `ISInventoryWindowControlHandler_TransferAll`: `shouldBeVisible`, 6; `perform`, 16, delegates native left `transferAll`.
- `.../InventoryWindow/Handlers/TransferSameTypeMultiContainer.lua`, 19–106: explicit native distribution over physical `backpacks`; remains valid and must not be blanket-disabled.
- `client/TimedActions/ISInventoryTransferAction.lua`
  - Native source/destination are real fields. `isValid`, 11–127, permits absent source as a no-op (`dontAdd=true` at 38–40); own source guard must not mistake that for a successful move.
  - `canMergeAction`, 702–709: same Type/source/destination; `checkQueueList`, 712–744, absorbs actions, changes current `.item`, and wipes absorbed action tables.
  - `perform`, 477–561, invokes native SP `transferItem` at 501–503; `transferItem`, 632–691, preserves transformations and native dirty/attachment effects.
  - `selectedContainer` also controls facing/orientation; keep it unchanged and handle view focus at page APIs.
- `shared/TimedActions/ISGrabCorpseItem.lua` and `ISEquipHeavyItem.lua`: item but no src/dest fields; actual movement is native `complete()`, not `perform()`. Preserve their real dispatch.
- `ISTimedActionQueue.add/addAfter`: first action can start synchronously. An interception must decorate/reject BEFORE delegating to the previously installed queue wrapper. Do not bypass Auto Tidy wrappers.
- Native `ISBaseTimedAction.stop`, 63–66, resets the queue. Native cancellation may end the remaining batch; do not promise transactionality or silently rebuild/retry it.

## Architectural Decisions

### D1 — Native pane, real stable backing, no fake membership

Keep the exact native pane object. During aggregate mode bind both pane/page inventory to the existing native floor container as a REAL, external, unlocked compatibility backing; do not display its items, capacity or title as aggregate content. Never add it again to registries or mutate its item list. This is not a new/synthetic container.

Reassert this binding inside active population and after native page maintenance, BEFORE delegating to native rendering. This invariant avoids copying the 393-line renderer and keeps native external-row affordances. Resolve the existing floor button's real title/capacity for semantic metadata; render the Nearby header separately. If a valid native floor backing cannot be obtained, fail closed instead of substituting a descriptor or a locked root.

The backing is permanent for the active mode, not swapped temporarily during rendering. When the user selects a physical button, exit aggregate mode and let native selection establish the real current container.

### D2 — Port only the two unavoidable single-source methods

Implement active-only equivalents of native `refreshContainer` and `update`. All ordinary calls delegate to captured vanilla functions unchanged. Preserve original `renderdetails` with a small wrapper; preserve its private closures, native headers/scroll/drag drawing and selection handlers. No debug upvalue manipulation.

The native floor draw-dirty flag is not the version of the aggregate. Source dirty state is independent: event-driven invalidation plus 500-ms read-only discovery fallback. Rebuild from a cached validated model when native sort/render requests population. Exploration/discovery occurs on activation/update, not per dragged render pass. Clearing the backing's UI draw-dirty flag as normal native population does is allowed; it is not an item-list mutation and must never clear the aggregate's independent dirty state.

### D3 — Freeze gestures, never enlarge selection silently

Native visible groups retain the sentinel contract and cross-source membership. Capture selected actual references before rebuilding. Restore a group only if all its current real members are in the retained selection; otherwise expand and select exact visible survivors. If a partial selection cannot be represented because of native stack render limits, clear that group's selection rather than selecting extra members.

Freeze actual drag references/source records at native mouse-down. Do not modify existing group tables referenced by that gesture. Defer structural population replacement while a drag is active, then refresh after cleanup. Source preflight always checks fresh eligibility, so a frozen display cannot authorize stale movement.

### D4 — Native movement with scoped provenance guards

Use native receiver callbacks, native sorting, native factory, native queue and real destinations. Capture an immutable batch map `{originalItem -> copied model row}` and preserve it across receiver cleanup through a protected operation scope.

Wrap the common queue add/addAfter boundary ONLY for a scoped aggregate operation: decorate actual native transfer/body/heavy actions before synchronous start; pass auxiliary native walk/unequip/wear actions unchanged. Outside that scope all arguments/returns/behavior are unchanged.

Preflight once before entering the native callback: primary alive SP actor on foot, no live Auto Tidy transaction, fresh rows/source membership. Do NOT require an empty action queue: multi-item/native walk/queued drops need normal native queuing. Do not wrap manual drag in Auto Tidy.withOperation or suspend Auto Loot.

For regular transfer actions, preserve native same-source batching within one gesture. Give guarded regular actions the distinct Type marker `ModelusNearbyLootTransferAction` so a preceding unguarded action cannot swallow their guards. Permit native merge only for the SAME immutable batch token plus native Type/source/destination rules. Validate whichever original `self.item` native batching currently selects; do not pin the whole merged action to its initial item alone. Different-source actions never merge.

Native completion can be partial or cancelled. No custom inventory movement, compensation, retry, queue reset or synthetic success. Native transforms are accepted; custom code never restores an old item afterward.

### D5 — An aggregate is an origin view, not an implicit recipient

Dropping onto the square is a consumed no-op, whether active or inactive: originals stay in their captured origin. Reject active aggregate-list reception likewise, with native drag cleanup and forbidden preview; do not auto-activate the square when an item drag is released on it. A normal click without an item drag still activates Nearby. Preserve drops to all real icons even while aggregate mode stays selected. Block implicit Put/Transfer All/Transfer Same Type into the right selection, including cached callbacks. Leave explicit-destination native operations and established multi-physical-container distribution unchanged.

No-op includes zero movement preparation: no factory call, walking/unequip/body/heavy action, queue add/addAfter, item/world-item mutation, native physical receiver or view-selection call. Existing queue entries and Auto Tidy state remain untouched. Cancellation does not require source discovery/preflight and must not enter withBatch; only ephemeral drag/helper/pressed/marquee/provenance state is cleaned.

Resolve targets by the actual visible, clipped widget under the cursor, not by backing identity or aggregate selection alone. The physical floor icon/pane, world outside all UI, unrelated UI, aggregate square and active aggregate list are distinct routes. Preserve ordinary physical-mode source update unchanged; the active aggregate update adapts source eligibility only for its real originals. Do not interpret every part of the right page, title bar, empty strip or unrelated UI as floor.

### D6 — Keep presentation and native object semantics separate

UI-only square child, no `.inventory`, no pool/registry insertion. Keep aggregate selected across automatic source focus/rebuild; explicit physical navigation exits. Hide physical contextual controls by native displayed-container resolution. Do not add an acquisition button. Native row controls/menus remain native where their original per-item semantics apply.

## Implementation Steps

### S1 — Add batched validation without changing source policy

**PLAN-001**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua`.
- **Symbol:** `Model.validateRow(player,row,snapshot)`; existing `collectRows`.
- **Location:** Existing validation at 107–116.
- **Change:** Add optional third snapshot parameter; omitted preserves existing fresh collection. A supplied snapshot is only for one synchronous fresh batch preflight, never retained for queued validity. Keep all ID/kind/direct-root/native membership checks. No changes to collection scope, search quarantine, allowlist independence or floor behavior.
- **Dependencies:** None.
- **Verification:** Model suite covers existing behavior plus one supplied snapshot for several real rows, mismatched source/ID rejection and fresh validation after the player/source changes.

### S2 — Implement scoped native-transfer provenance

**PLAN-002**
- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua`.
- **Symbol:** New `ModelusNearbyLootTransfer.install()`, `.capture(player,items,rowsByItem)`, `.withBatch(batch,callback,...)`, `.withMenuOrigin(pane,callback,...)`, `.captureDrag(pane,payload)`, `.getDragBatch(payload)`, `.finishDrag(payload)`.
- **Location:** New module using the verified native queue/action contracts.
- **Change:**
  - Capture actual items through native `getActualItems`; deduplicate by reference and copy item/ID/source/root/kind into immutable operation records. Keep drag snapshots keyed by native payload-table identity in a weak registry, not by mutable row index or display name.
  - Explicitly require native queue, transfer action/factory, body and heavy modules at their verified `TimedActions/...` paths. Classify normal actions by `ISInventoryTransferAction.Type` (or this module's guarded marker), special actions by their respective native Type; captured-item auxiliary actions such as ISWearClothing are not transfer actions.
  - `withBatch` preflights all captured source rows against one fresh read-only snapshot before any native walking/queue callback. Reject invalid/stale gesture or active Auto Tidy without changing its transaction/queue. A busy unrelated native queue is permitted.
  - Maintain a nested operation-scope stack and restore it through protected calls, including errors and nil/multiple return values.
  - Menu-origin scope marks only where a menu is being built; it does not preflight or queue anything. Capture the actual `createMenu` items argument after native right-click selection, then wrap its deferred callbacks in withBatch. Do not capture a stale pre-right-click selected row.
  - Chain global `ISTimedActionQueue.add/addAfter` once; only inspect actions inside the scope for its actor/captured originals. Never call a saved pre-Auto-Tidy queue implementation instead of the current chain.
  - Regular actions: require native src/dest fields; pin actor, real source, real explicit destination and batch. Reject a mismatched source before queue insertion. Decorate native `isValid/start/transferItem` before delegating; revalidate fresh original source/ID and native destination constraints at start/movement. Destination is not hardcoded to player inventory; floor uses native geometry, bag/seat capacity uses native rules.
  - Permit exact already-transferred originals in the pinned destination only through native no-op behavior; never classify missing membership elsewhere as successful movement. Keep a per-original movement-attempt guard; no second native move/retry after an attempt or exception.
  - Use D4 Type isolation and native merge delegation for the same batch. Shared batch records must survive native `table.wipe` of absorbed actions and native `.item` changes.
  - Direct native `ISGrabCorpseItem` and `ISEquipHeavyItem`: pin original/source separately, preserve their classes and guard their existing `isValid/start/complete`; do not invent transfer `complete` or assume src/dest fields. Movement remains original `complete`, once.
  - Pass auxiliary native actions unchanged. Do not globally decorate unrelated/background actions, alter durations/facing/sounds, fabricate acceptance, catch-and-retry, or clear/reset queues.
  - Keep live queued guards independent of whether the user subsequently switches physical views.
- **Dependencies:** PLAN-001.
- **Verification:** PLAN-008 portable/native tests exercise synchronous start, multi-source same-name items, actual merge absorption, prior unguarded actions, multiple/nil returns, real bag/floor targets, stale movement, native replacements, body/heavy completion, Auto Tidy refusal and ordinary queued gestures.

### S3 — Adapt the existing native pane for multi-source population

**PLAN-003**
- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootPane.lua`.
- **Symbol:** New `ModelusNearbyLootPane.install(page,state)`, `.refreshModel(pane)`, active population/update helpers; instance wrappers on the existing pane.
- **Location:** New module; port native `refreshContainer` 2039–2208 and `update` 1836–1992, not installed files.
- **Change:**
  - Store originals and attach state to the SAME pane. State includes active flag, real floor backing, cached rows/map, discovery dirty/time, population version and original mode.
  - Active `refreshContainer`: port original grouping/filter/name/category/weight/equipped/hotbar/collapse/sort/scroll/highlight/refresh-count logic, substituting cached real rows for anchor enumeration. Preserve hidden-item filtering, native Herbalist naming, sentinel/count and no duplicate references. Preserve distinction between `itemslist`, `itemindex` and visible `items`.
  - Restore selection under D3; do not call native representative-only restore blindly. Use native visible row ordering and `MAX_ITEMS_IN_STACK_TO_RENDER`; clear unrepresentable partial-group selection rather than widen it. Reset stale numeric range anchors after reorder.
  - Active `update`: port native behavior with local equivalent of private `isSelectAllPossible`. Replace container-equality selection pruning with current captured ID/actual source membership, including groups. Retain native controller handling, Ctrl+A, marquee, tooltip and cleanup behavior.
  - World release: decide eligibility per original/source, not backing type. Preserve native favorites, vehicle-window restrictions, moveable placement and drag cleanup. Wrap native drop scheduling in the captured drag batch; use native `dropItem`/placement dispatch, never direct item movement.
  - Poll/read model initially and every 500 ms, with `OnContainerUpdate` marking independent dirty state. No scans while page hidden/collapsed/dead. During active drag defer structural row replacement, not fresh movement validation; apply pending refresh after native cleanup. Both normal/drag render passes share one population.
  - Wrap `renderdetails` only to ensure active stable real floor backing/cache coherence and then call the ORIGINAL function. Keep its closures and drawing body. Do not fork renderer/prerender or mutate inventory only temporarily during draw.
  - On the non-dragged details pass, draw localized empty/unavailable status below native headers when appropriate, without inserting fake InventoryItems or actionable placeholder rows.
  - Force details on entry and while active (`setMode` wrapper); restore previous mode when leaving. No anchor-only icons rendering.
  - Wrap native `onMouseDown` AFTER original to freeze payload once created; leave native selection/threshold unchanged. Do not mutate group arrays already referenced by the payload.
  - Wrap foreign-drag `onMouseUp` reception to reject it, call native source cleanup once, reset receiver/source drag helpers and globals, and prevent update interpreting rejection as outside-UI drop. Source-local native cleanup from a successful real target continues through original.
  - Active pane `canPutIn` returns false; ordinary mode delegates. This is NOT a blanket guard on page real-icon deposits.
  - Wrap outgoing active native `onMouseDoubleClick`, `onContext` (including already-bound row-control callbacks), `doGrabOnJoypadSelected`, and right-click/menu construction in the captured provenance scope. Native body/heavy/wear dispatch remains unchanged. `onRightMouseUp`/`doContextOnJoypadSelected` identify the originating aggregate menu explicitly during creation.
  - Capture operands from the native operation, not indiscriminately from all selected rows: double-click uses `items[mouseOverOption]`; row context uses `items[buttonOption]`; joypad uses its current native row/selection; menu scope captures the actual menu items. Rebind existing `contextButton1/2/3.onclick` to guarded active-only delegates because createChildren stored class callbacks before instance adaptation.
  - Active `lootAll` if invoked: select cached aggregate originals, preserve native unwanted/heavy behavior, preflight actual roots and use native sorted transfer helper. Do not read floor contents or add a new UI button. Ordinary `lootAll` remains original.
- **Dependencies:** PLAN-001, PLAN-002.
- **Verification:** PLAN-006/008 execute native renderer/selection/drag against groups from two roots, representative replacement, expanded/collapsed stacks, render cap, sorting, Ctrl/Shift/Ctrl+A/marquee and frozen gestures; ordinary pane callbacks retain original behavior.

### S4 — Integrate UI-only selection and guard every destination boundary

**PLAN-004**
- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua`.
- **Symbol:** New `ModelusNearbyLootInventoryPage.install(controller)`, `.attach(page)`, `.activate(page,player)`, `.deactivate(page)`, `.isActive(page)`, `.syncLayout(page)`, `.onContainerUpdate()`, `.isAggregateDropTarget(page)`, `.rejectDrag(page)`; global native integration wrappers.
- **Location:** New module; native symbols in Source Evidence.
- **Change:**
  - Affect only the primary right page; attach once after original createChildren and tolerate its internal pre-attach refresh. Attach existing page on activation. Validate all required symbols before installing; fail closed with one diagnostic rather than partially patching.
  - `onContainerUpdate` marks that attached page's aggregate model dirty only; registration is idempotent and does not scan or mutate containers inside the event callback.
  - Add one plain square ISButton child of native `containerButtonPanel`, title `N` and Nearby tooltip; no `.inventory`, pool/registry entry or physical deposit/right-click handlers. Give it an instance `onMouseUp(x,y)` that consumes an existing item drag through rejectDrag before any ISButton onclick; clear its pressed state and return consumed without native button-click dispatch. Without an item drag delegate normal ISButton behavior/activation. Never bind native onBackpackMouseUp to this square. Repeated mouse-up after consumption must not become a late activation. Do not create a second content widget: the existing pane remains visible.
  - Obtain existing native floor backing without clearing/replacing its items. Bind pane/page inventory/lastinventory consistently while active; read real floor metadata for native semantic fields. Reassert binding inside active population and after update/refresh, including transient native reassignment.
  - Native createChildren/refreshBackpacks/update/icon-size wrappers delegate then reapply selector placement, stable backing, custom selectedButton/highlights and scroll. Y=`#backpacks*buttonSize-1`; size=current buttonSize; scroll includes square bottom even while inactive. Never selectedButton=nil.
  - Content remains the native pane rectangle, including native headers/scrollbars/resize widgets. Native physical-context controls resolve no displayed container while active: wrap `ISLootWindowContainerControls.getDisplayedContainer`, returning nil only for that page. Original arrange/gamepad resolution then hides physical handlers and recomputes height. Re-arrange natively when leaving.
  - Automatic source focus methods return without view changes while active; clear pending force selection on entry. Do not change action.selectedContainer. Explicit physical selection exits before native selection; preserve native maintenance depth so automatic hidden/backing repairs cannot eject the mode. Do not restore a stale saved physical container.
  - Header uses scoped native-prerender `drawTextRight` suppression and localized Nearby drawing, with protected flag restoration. Keep native stencil/dirty/window work and semantic physical metadata; no fictitious aggregate capacity.
  - Wheel adds one logical UI-only position after N real buttons; preserve native lock-aware next/prev, strip/cycle-key routing, timestamp and rapid-wrap calculation. Aggregate→previous reaches last unlocked real; aggregate→next wraps to first only when wrapping allowed; first→previous reaches aggregate only when wrapping allowed. No candidate means no selection change.
   - Create `.isAggregateDropTarget(page)` and `.rejectDrag(page)` in this module. The predicate recognizes the visible square regardless of active mode, or the active aggregate list; use actual visible/clipped hit-testing, excluding physical icons and unrelated UI, not a stale mouseOverButton reference. The square must not populate page.mouseOverButton (reserved for real physical buttons). Use the same predicate for preview and release guards.
   - Wrap `ISInventoryPaneDraggedItems.getDropContainer/update` for ALL helpers. For an actual aggregate target return `nil, "modelus-nearby-rejected"` (never a fake ItemContainer), and set EVERY current payload original in itemNotOK to true, including repeated cached updates. Initialize actual payload items using the native expansion/sort contract; restore native cache evaluation when leaving this target. Nil container alone is insufficient because original update clears itemNotOK and returns at 1390. Real physical targets delegate to native rules, including `"button"`, `"inventory"`, `"loot"` and outside-UI `"floor"` distinctions; no blanket rejection based on shared floor backing.
  - `rejectDrag(page)` first captures the payload/focus, marks this payload consumed and clears live ISMouseDrag.dragging/draggingFocus BEFORE a potentially reentrant source callback. Invoke the saved focus's source-local onMouseUp(0,0) exactly once with no live receiver payload; do not treat that synthetic callback as another user drop. Reset drag helpers/dragging/draggingMarquis and selectedSqDrop/render3DItems as native release cleanup requires, finish the captured provenance entry, and clear selector pressed state. Do not reset the same helper twice when source and receiver coincide. Repeated delivery is harmless and cannot call source cleanup again or dispatch a late click. Never call withBatch, source discovery/search, walkToContainer, transferItemsByWeight, dropItem, native physical-button drop, a transfer factory, add/addAfter, queue reset or item mutation. Apply to square and active-pane cancellation, including self-origin aggregate drags. Existing queues and Auto Tidy state are not cleanup targets.
   - Wrap receiver `ISInventoryPane.onMouseUp` and `ISInventoryPage.dropItemsInContainer(button)` to capture an aggregate-origin drag batch BEFORE native source/global cleanup and call the native receiver inside withBatch. Real icons remain available while active; do not globally return false from page.canPutIn. Aggregate square/list use rejectDrag without entering native physical reception; defensively consume a direct dropItemsInContainer call with the square argument before dereferencing inventory. Never route it to the backing.
  - Implicit destination guards: active-right `ISInventoryPane.transferAll` (including left pane), `ISInventoryPaneContextMenu.onPutItems`, and `ISInventoryWindowControlHandler_TransferSameType.perform/getItemsToTransfer` refuse without queue/drag/Tidy changes. Hide native left TransferAll/TransferSameType handlers through their shouldBeVisible while right aggregate active. A callback obtained before activation still checks current mode at execution.
  - Wrap `ISInventoryPaneContextMenu.createMenu`: disable implicit put options by native callback identity, not translated string; recurse through getSubMenu. Guard onPutItems directly too. Do not suppress explicit onMoveItemsTo destinations, onDropItems, or physical TransferSameTypeMultiContainer distribution.
  - For menus originating in the aggregate callback scope, wrap each native option callback with its immutable captured selection batch, preserving native arguments/returns and submenus; check source/Tidy before native execution. This scope prevents a menu used after a refresh/switch from selecting replacement items. Ordinary menus remain native except the necessary current-right implicit-destination guard.
  - Do not block explicit physical floor destinations just because they equal the real backing. The rejection concerns the visual aggregate destination, not ItemContainer identity.
- **Dependencies:** PLAN-002, PLAN-003.
- **Verification:** PLAN-007/008 cover overflow, repeated native refresh, left/right distinction, real-icon same-strip drops, source focus, controls, menu callback lifetime, every implicit deposit path and preview/cleanup transitions.

### S5 — Remove the rejected workflow and redirect entrypoints

**PLAN-005**
- **Action:** Modify and Delete.
- **Files / Symbols:**
  - `mods/modelus/common/media/lua/client/nearby-loot/NearbyLoot.lua`: requires, old isIdle/take/open/install, around 1–127.
  - `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootWindow.lua`: delete obsolete file.
- **Change:**
  - Replace window require with native-page integration. Keep `ModelusNearbyLoot` global/module pattern and idempotent install.
  - `open(player)` resolves actual primary `getPlayerLoot(0)`, activates the SAME native pane, shows/expands existing native page (`setVisible`, `isCollapsed=false`, `clearMaxDrawHeight`, collapseCounter=0), preserves pin preference and returns that pane; nil if unsupported/unavailable.
  - Keep world/inventory context shortcuts and world test-mode semantics; both activate the same native selector/list. No window singleton or UI-manager registration.
  - Remove old Take-only `take`, main-inventory destination/idle gate and unused window references. Their only verified consumers are the deleted window and replaced tests; new gestures use the transfer module and normal queue semantics.
  - Register container dirtiness for the active adapter; installation remains idempotent. No changes to Auto Loot or Auto Tidy modules.
- **Dependencies:** PLAN-004.
- **Verification:** Reopening/shortcuts reuse existing pane and square; no custom action button/window exists or is loaded. Normal multi-item gesture may queue multiple native actions.

### S6 — Replace custom-list tests with native-pane behavior tests

**PLAN-006**
- **Action:** Modify.
- **Files:**
  - `tests/lua/nearby_loot_model_test.lua`: optional batch-snapshot assertions.
  - `tests/lua/nearby_loot_ui_test.lua`: replace old window/list fixture with same-pane adaptation fixture.
  - `tests/lua/nearby_loot_runtime_test.lua`: replace window/open/Take fixtures with native-page opening and batch lifecycle.
- **Symbols / Location:** Existing isolated environments and assertion suites; no runtime application dependencies outside Lua.
- **Change:**
  - Model: unchanged root scope/search failures plus batched validation, no direct ownership/floor mutations.
  - UI: native group metadata/sentinel/count, hidden item filtering, same-name cross-root stacks, stable native pane identity, native original renderer invocation, exact selection restoration/no enlargement, partial capped selection clearing, sort/expand/scroll, delayed structural refresh while dragging.
  - Runtime: primary-page reuse/expansion, both shortcuts/dry-run, missing page/floor failure, no action button/window; queued gestures rather than per-item idle.
  - Retain real Auto Tidy hook integration: reject before entering a native transfer callback during live transaction/empty queue gap; idle manual batch creates no borrow context; ordinary queued actions remain permitted.
- **Dependencies:** PLAN-001 through PLAN-005.
- **Verification:** Runner reports nonzero assertions for the new contracts; old Take-specific assertions do not remain as false coverage.

### S7 — Add drag/drop and destination-boundary regression tests

**PLAN-007**
- **Action:** Create.
- **File:** `tests/lua/nearby_loot_drag_test.lua`.
- **Symbol:** New portable source/receiver/helper/queue fixture.
- **Location:** New suite.
- **Change:**
  - Drag two distinct same-type originals from corpse/furniture in one selection to main inventory, worn bag and physical same-right-strip icon; assert real src per item and explicit dest, each original at most once, sentinel not a duplicate.
  - Frozen payload survives sort/refresh/deleted representative/new same-name arrival; stale moved/removed ID/source is rejected, not replaced.
  - Real floor target and outside-UI drop use native drop dispatch; no anchor-based suppression, favorites/no-drop moveables/vehicle-window restrictions retained.
  - Aggregate receiver/list/square produces forbidden preview for every item, then source cleanup once/no queue/no later world-drop fallback. Cover square while Nearby active AND while a physical view is selected, and aggregate→own-square/self-list release. Include main inventory, worn bag, physical loot, corpse/furniture and mixed native group/sentinel payloads. Snapshot original reference/ID/getContainer/getWorldItem, source/destination memberships/counts, current selected physical container/mode, player position, existing queue entries and live Auto Tidy transaction state/origins. All snapshots remain unchanged apart from ephemeral drag cleanup. A subsequent ordinary click still activates Nearby.
  - Assert ZERO calls to transferItemsByWeight, dropItem, walkToContainer, transfer factory, queue add/addAfter, activate/selectContainer and Auto Tidy abort; unchanged final queue length alone is insufficient because an instant action could already have run. Also assert no direct add/remove/clone/ownership/world-item operation or source search occurred. Test with an existing queued action and an active Tidy empty-queue gap.
  - Deliver duplicate mouse-up and a synthetic source cleanup callback, then execute the original source update after moving the cursor outside UI. Assert source cleanup once, no late navigation/floor/transfer, no duplicate shared-helper reset, cleared drag globals/pressed/provenance and untouched item state.
   - Use a target-transition matrix: physical icon→square→physical icon, square→world outside all UI, square→unrelated UI, physical floor icon/pane versus active aggregate list sharing that floor backing. Release over square/list means no-op; release outside all UI uses native eligible-world dispatch; release over unrelated UI/title bar/empty strip means cleanup without inferred floor deposit. Run source update after each release to prove no delayed fallback. Preserve normal physical-mode source update and favorite/moveable/vehicle exceptions; do not assert all zones drop onto floor.
  - Test every ambiguous entrypoint directly and through menus/left handlers; cached callbacks after selecting aggregate cannot deposit to backing. Explicit-target native bag/floor/multi-physical distribution stays enabled.
  - Exercise queue merge: source A/source B cannot merge; light same-source items can merge within one batch; preceding unguarded action cannot absorb guarded actions; absorbed action wipe cannot remove provenance; source change before queued perform cannot move from a replacement source.
  - Exercise native-style synchronous start, busy unrelated queue, active Auto Tidy gap, error scope restoration, nil/multiple returns, cancellation/partial batch, ordinary inactive delegation and no fabricated retry/queue reset.
- **Dependencies:** PLAN-002 through PLAN-005.
- **Verification:** Portable runner executes suite; constructor/AddItem/setItems/remove/clone spies reject FEATURE-originated aggregate or direct movement, while permitting original native movement/physical maintenance.

### S8 — Execute installed native UI/action contracts, not only doubles

**PLAN-008**
- **Action:** Modify.
- **File:** `tests/lua/nearby_loot_vanilla_test.lua`.
- **Symbol:** Existing installed-native loadfile harness and assertion suite.
- **Location:** Native source loading/environment and transfer scenarios.
- **Change:**
  - Retain actual SP transfer/factory/body tests and extend harness to load real `ISInventoryPane.lua`, `ISInventoryPage.lua`, context/menu/control handler sources above, queue, `ISGrabCorpseItem` and `ISEquipHeavyItem`.
   - Execute ORIGINAL native onMouseDown/onMouseMove/renderdetails, receiver onMouseUp, real-icon drop, sortItemsByTypeAndWeight, getActualItems, helper preview and actual transfer `checkQueueList`/perform with engine/UI boundary doubles. Load actual ISButton:onMouseUp and execute square instance override for drag-enter/release without a prior square mouse-down, proving no accidental activation or movement. Execute source update afterward with controlled UIManager hits for square, unrelated UI and world; include inactive-square and same-source cases. Do not replace target native methods with hand-copied test versions.
  - Use two real-source doubles and native collapsed/expanded groups; verify native selection, threshold, drag globals, source-local cleanup and itemwise destinations end-to-end through adapter.
  - Execute native context implicit callbacks/left handlers and prove guards, including menus created before selection switches.
  - Execute action merge absorption and native direct SP movement; no transaction creation in SP, no invented transfer complete. Run native body/heavy complete branches once and native replacement semantics.
  - Native transfer update/perform retains facing fields but cannot eject aggregate through source focus; ordinary mode preserves original focus.
  - Assert the active update port's private helper exists locally and original renderer closures are retained. Before native integration tests, normalize CRLF to LF and check byte length plus Adler-32 for the three native files in Source Evidence. Compute Adler-32 in portable Lua using modulo 65521, with no external program/library. A mismatch is an explicit unsupported-baseline failure requiring source review and plan revision, not a skip or silent expected-value update. This conservatively detects drift in either ported method or surrounding native contracts.
  - Keep explicit skip without MODELUS_VANILLA_LUA_DIR, but a skipped suite cannot satisfy acceptance.
- **Dependencies:** PLAN-006, PLAN-007.
- **Verification:** Native-enabled runner executes nonzero UI/drag/action assertions. Report installed build/source root and which engine calls were doubled; no source-only result is called in-game verification.

### S9 — Register modules and replace obsolete syntax targets

**PLAN-009**
- **Action:** Modify.
- **File:** `tests/lua/run.lua`.
- **Symbol:** syntaxFiles/suites, existing Nearby entries.
- **Change:** Remove deleted Window target; add `NearbyLootTransfer.lua`, `NearbyLootPane.lua`, `NearbyLootInventoryPage.lua` syntax targets and `nearby_loot_drag_test.lua` to BOTH syntax/suite arrays. Preserve every unrelated suite and compatibility shim.
- **Dependencies:** PLAN-006 through PLAN-008.
- **Verification:** Portable and native-enabled runs load new modules/suite, never obsolete Window or uncreated revision-1 Panel.

### S10 — Document the actual native interaction and limits

**PLAN-010**
- **Action:** Modify.
- **Files / Symbols:**
  - `mods/modelus/common/media/lua/shared/Translate/EN/IG_UI.json`: Nearby title/status strings.
  - `mods/modelus/common/media/lua/shared/Translate/EN/ContextMenu.json`: existing Nearby shortcut label.
  - `README.md`: Nearby contents and verification sections, currently around 69–71.
- **Change:**
  - Title `Nearby containers`; reuse existing shortcut key. Remove obsolete custom Take/failed-Take copy once unused.
  - Add `IGUI_ModelusNearbyLootSelectorTooltip` = `Nearby containers. Dropping items on this icon does not move them.` and `IGUI_ModelusNearbyLootSelectionChanged` = `The selected items changed. Select them again.` Reuse existing empty/unavailable status copy in native-pane status drawing, not fake inventory rows. Cancelled square release needs no destination-required toast/modal, substitute action or new button.
  - Describe the square, SAME native list, native selection/stacks/outgoing drag, exact physical destinations and context shortcuts. No custom Take/button/window instruction.
   - Explicitly state that releasing an item on the Nearby square does nothing and leaves it in its origin; choose a specific physical destination instead. Never describe this as automatically dropping to floor. Document active-list/implicit-put refusal, unchanged native physical floor/world interactions, details-only mode, native cancellation/partial batches, unchanged source footprint, Auto Tidy busy gate and required in-game checks.
  - Do not change legacy translations or claim universal context/joypad/game-update parity.
- **Dependencies:** PLAN-005, PLAN-009.
- **Verification:** JSON parses; no obsolete separate-window/Take workflow remains in active docs/UI; square no-op and valid physical-target behavior are explicit and testable, not an unresolved limitation or implied Floor deposit.

### S11 — Synchronize correction version without deployment

**PLAN-011**
- **Action:** Modify.
- **Files / Symbols:**
  - `mods/modelus/common/mod.info`: modversion currently 0.12.0.
  - `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`: versionText currently Modelus v0.12.0.
- **Change:** Set both to 0.12.1 as correction of the existing feature requirement. If concurrent release changed baseline, stop for version-only revision; do not overwrite it.
- **Dependencies:** PLAN-010.
- **Verification:** Matching values; `pwsh -File ./deploy.ps1 -ValidateOnly` when available. No deployment authorized.

## Acceptance Criteria

### AC1 — Native list, not a replacement workflow
- **Given:** Primary SP player, native right page.
- **When:** Nearby square or shortcut selected repeatedly.
- **Then:** SAME native inventoryPane displays aggregate details; native row selection/drag works, no extra content widget/window/custom Take control.
- **Verification:** PLAN-006/008 and live hierarchy/UI observation.

### AC2 — Real multi-source transfer
- **Given:** Same-name originals in corpse and furniture, one native multiselection.
- **When:** Dragging to main inventory, bag or explicit physical icon.
- **Then:** Native actions use each original's pinned real source and explicit real destination; no sentinel duplication, fake container, reparenting on display or wrong-source substitution.
- **Verification:** PLAN-007/008 plus live destinations/identity counts.

### AC3 — Native selection and frozen gestures are safe
- **Given:** Collapsed/expanded groups, sorting, Ctrl/Shift/marquee and a refresh changing representatives/members.
- **When:** Selection is rebuilt or a drag continues.
- **Then:** Native visuals remain; retained selection never silently includes new originals, unrepresentable partial selection clears, and active drag membership/source records remain frozen.
- **Verification:** PLAN-006/007/008, including native render cap and source-ID changes.

### AC4 — Dropping onto the aggregate is an explicit no-op
- **Given:** Originals in player inventory, bag, physical loot or the aggregate's real source; Nearby square visible with either Nearby or a physical view selected.
- **When:** Dragging originals onto the square and releasing, including without a prior square mouse-down; or releasing over the active aggregate list.
- **Then:** Every original remains in its original source with unchanged identity/count, no walking/drop/transfer action is inserted, no automatic floor/root choice occurs, and no automatic view activation occurs. Preview rejects all payload originals; cleanup occurs once, and subsequent source update cannot schedule a world drop. Existing queue/Tidy state is untouched.
- **Exact evidence:** Original container/world-item references and all relevant memberships/counts are unchanged; counters for native transfer/drop/walk/factory/add/addAfter/activate/selectContainer/Tidy abort are zero. Duplicate release and synthetic cleanup followed by moving outside UI still produce no action. Only drag/helper/pressed/marquee/provenance state is cleared.
- **And:** Implicit Put/Transfer All/Transfer Same Type (including cached callbacks) cannot deposit to backing. Normal click still activates Nearby.
- **Verification:** PLAN-007/008 identity/membership and zero-side-effect spies, actual ISButton/source-update execution, and live active/inactive-square release checks.

### AC9 — Physical floor and world targets preserve distinct native semantics
- **Given:** Aggregate or ordinary physical origin with a native item drag, plus the real floor icon/pane, another physical icon and unrelated UI.
- **When:** Hover/release moves between the square and those targets, or outside all UI.
- **Then:** Specific physical targets retain native permission/transfer behavior even if destination equals the aggregate backing. Eligible outside-UI release follows native world-drop/placement dispatch. Unrelated UI/title bar/empty strip is not treated as world floor. Favorite, containment, moveable and ordinary physical-mode vehicle restrictions remain native; aggregate acquisition remains on-foot as already scoped.
- **Verification:** PLAN-007/008 target-transition matrix and native helper/update/receiver execution; live physical floor versus Nearby square versus outside-UI checks.

### AC5 — Native batching and special actions remain real
- **Given:** Light items from same/different roots, body/heavy item, capacity limit, native replacement or stale source.
- **When:** Native queue executes.
- **Then:** Same-gesture/source native merges preserve every captured record; cross-source/unguarded merges cannot lose guards; native special complete/transfer methods do the only movement, once. Native partial/cancellation behavior is reported without retries.
- **Verification:** PLAN-007/008 native merge/perform/complete and live heavy/transform/interruption checks.

### AC6 — Native page lifecycle remains usable
- **Given:** Many physical icons, small window, any supported icon size.
- **When:** Wheel/resize/turn/move/dirty refresh/transfer source focus occurs.
- **Then:** Nearby stays reachable/selected, no delayed force focus ejects it, truthful header/no physical controls masquerade as aggregate, physical click restores current native view.
- **Verification:** PLAN-006/007/008 plus live overflow/window/input checks.

### AC7 — Existing automation and ordinary panes remain intact
- **Given:** Ordinary physical panes, unrelated queued action, or live Auto Tidy transaction.
- **When:** Native operations or aggregate gesture begins.
- **Then:** Ordinary behavior delegates unchanged; aggregate native batch may queue behind unrelated actions; live Tidy gesture is rejected before side effects; manual drag creates no borrow transaction. Hidden/collapsed/dead aggregate stops discovery.
- **Verification:** PLAN-006/007/008 and full existing Auto Loot/source/Auto Tidy regression suites.

### AC8 — Evidence matches claims
- **Assertion:** Both portable/native-enabled suites execute successfully, native skip is not a pass, 0.12.1 metadata/display match, no application/game/legacy-source changes outside plan.
- **Verification:** Commands/diff review below, plus explicit live acceptance report. Missing live verification remains INCOMPLETE.

## Verification Strategy

1. `lua tests/lua/run.lua`: all syntax inputs and portable suites, including unchanged source/Auto Loot/Auto Tidy regression tests. AC1–AC7 and AC9.
2. `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`: native UI/drag/merge/transfer/special-action execution, not solely source strings. Require no Nearby native-suite skip. AC1–AC9.
3. JSON parsing and `pwsh -File ./deploy.ps1 -ValidateOnly` if available; version equality inspection. Do not deploy.
4. Diff review: only listed mod/test/docs files; no synthetic ItemContainer, setItems/AddItem/remove/clone in feature presentation, renderer fork, native-game edits, Java/Gradle, Auto Loot/Auto Tidy refactor, unrelated baseline cleanup or new custom acquisition button.
5. Required live B42 SP matrix:
   - Two furniture roots plus corpse; same-name stacks across roots, expanded group, Ctrl/Shift/marquee/Ctrl+A, tooltips/sort/scroll and drag threshold.
   - One gesture to main inventory, worn bag, physical icon in SAME right strip, physical floor and outside UI. Count originals/source removals and native duration/sounds/orientation.
   - Hover full bag, favorites, nested-container denial, prohibited moveable/floor placement and native vehicle-window rejection where applicable.
    - Release onto square with Nearby active and inactive, including left inventory/bag/physical loot and aggregate-origin payloads: unchanged source items, no movement/actions/view activation, clean next update. Repeat active aggregate-list rejection. Contrast physical floor icon/pane, other real icons, outside all UI and unrelated UI/title bar/empty strip; only the native eligible physical/world routes move items. Implicit left Put/Transfer All/Transfer Same Type and cached callbacks cannot deposit to backing; explicit native multi-physical distribution continues working. AC4/AC9.
   - Remove/move source or item, new same-name arrival, sort/refresh during drag, interrupted/partially completed batch, Auto Loot race, live Auto Tidy empty-queue gap.
   - Native light-item merge, body/heavy special action, corpse-worn item, native candle/lantern replacement if available; no duplicate/compensated movement.
   - Turn/walk/source-focus during transfer; long icon strip, all 32/40/48 sizes, resize/collapse/hide/reopen/real-container navigation, native left/right ordinary operations.
   - Record actual build, tested inputs/outcomes and untested cases. Source fixtures cannot certify engine hit-testing, LuaTimedAction lifecycle, rendering z-order or live placement tools.

## Risks and Open Questions

1. **Inbound policy is resolved:** the user's correction explicitly requires no-op on the square and choosing a specific physical destination. No recipient policy remains pending; any previous interpretation routing aggregate drops to floor is superseded. Actual clipped hit-testing/event order still requires the live AC4/AC9 matrix; Lua fixtures cannot certify the engine's event delivery.
2. **Two native forks are genuinely required:** population/update have no provider or membership hooks. Approximately 170 + 157 native lines must be maintained with narrow changes and a local private helper. The renderer can and should remain original through stable real floor backing.
3. **Version coupling:** source-contract assertions and actual installed-method tests must fail on meaningful game drift. No universal B42/future native parity claim.
4. **Anchor leakage is the primary safety risk:** receivers, helper previews, left transfer controls and implicit callbacks all need guards. A pane-only drop override is insufficient.
5. **Queue provenance:** native merges wipe actions/change item; a per-initial-item guard or disabled-merge workaround does not preserve normal batching. Type/token isolation and shared records are mandatory.
6. **Selection representation limit:** partial groups beyond native render cap cannot be preserved faithfully by current native selected rows; clear safely rather than silently widen. Active drag remains exact.
7. **Native walking/cancellation:** bulk routines walk to first source or destination, not each origin. Fresh per-item source checks may reject items no longer eligible; native invalidation may cancel remaining queue. Do not implement remote looting, new path planning or “atomic batch success.”
8. **Native contextual/placement tools:** retain native dispatch, but their full live engine lifecycle is not proven by Lua fixtures. Report untested heavy/body/placement/recipe cases explicitly; do not extend acquisition guards to unrelated gameplay globally.
9. **No tests or live sessions were run during planning.** Installed-source availability is evidence of contracts, not proof that the proposed adapter is implemented or visually correct.
10. Preserve unrelated dirty/untracked work. No persistence migration/backfill is needed because ownership and save schema are unchanged.

Completion gate: target symbols verified; new symbols explicitly created by plan; source/destination/selection/batching decisions fixed; tests observable; no implementation performed. Revision 1's custom-panel/Take architecture is rejected and must not be executed. Revision 3 settles square no-op semantics and distinguishes native physical/world routes; no automatic floor interpretation of the aggregate is authorized.
