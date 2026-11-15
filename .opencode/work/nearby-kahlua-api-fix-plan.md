# Fix unavailable Kahlua APIs in Nearby and shared client runtime

Revision: 1. Status: proposed; requires orchestrator approval and implementation authorization.

## Objective

Fix the Modelus 0.13.0 Nearby context-menu exception caused by calling the unavailable global `next`, close the same defect in Nearby transfer/drag rejection, and remove the verified unavailable `xpcall` calls from the co-loaded Auto Tidy runtime. Make existing Lua regression suites reproduce these missing APIs rather than inheriting them from desktop Lua. Prepare patch 0.13.1 for deployment after independent automated verification so the user can test in-game.

## Scope

Expected application changes, and no others:

- `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua`: `Transfer.capture(player, items, rowsByItem)`, local `preflight(batch)`, new local `hasEntries(values)`.
- `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua`: `Integration.rejectDrag(page)`, new local `hasEntries(values)`.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`: local `withContext(transaction, callback, ...)`, protected callback in local `trackedAction(action, transaction)`, `Runtime.withOperation(player, kind, subject, openingRecipe, callback, ...)`.
- `mods/modelus/common/mod.info`: `modversion`.
- `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`: local `versionText`.

Expected test changes:

- `tests/lua/nearby_loot_drag_test.lua`: `env`, `env2`, capture/batch/rejected-drag cases.
- `tests/lua/nearby_loot_vanilla_test.lua`: `featureEnv`, `buttonEnv`, `nativeAdapterEnvironment`, associated native menu/transfer/rejection cases.
- `tests/lua/auto_tidy_runtime_test.lua`: `environment`, protected-operation/action regressions.

Execute existing validation/deployment scripts without editing them. Deployment is a separate authorized post-verification phase, not part of planning or an excuse to claim gameplay verification.

### Non-goals

- No global `next`/`xpcall` polyfill, Java implementation, JAR/build dependency, native game-file edits, or general Kahlua emulator.
- No new UI, transfer policy, container discovery policy, queue ownership policy, Auto Tidy redesign, Clothing Comfort change, or unrelated cleanup.
- No changes to the public batch/proxy contracts, empty drag sentinel, native callback return values, exception propagation, or cleanup semantics.
- No test-runner rewrite, new test library, or broad unrelated fixture migration.
- No save-data migration/backfill: these failures affect transient capture/protected-call execution, not a persisted schema or a saved record transformation. There is no evidence of historical saved records requiring repair.
- No commit, push, game termination, or deployment before authorization and verification.

## Source Evidence

Line references are observations of the investigated baseline, not permanent identifiers.

### Observed failure and source alignment

- `/mnt/c/Users/jesu_/Zomboid/console.txt:58,128` identifies build `42.22.2`.
- Lines 1099–1112 report `Object tried to call nil in capture`, with `NearbyLootTransfer.lua:97`, `NearbyLootInventoryPage.lua:487`, native `ISInventoryPane.onRightMouseUp`, and `Transfer.withMenuOrigin`.
- `cmp` confirms repository and deployed `NearbyLootTransfer.lua` are byte-identical. Installed `common/mod.info` reports `0.13.0`. Initial working tree was clean.
- `NearbyLootInventoryPage.lua:480–492`: native `createMenu(...)` runs first; the wrapper captures a batch only for an active Nearby page whose pane equals `Transfer.menuOrigin`, then wraps callbacks using `Transfer.withBatch`.

### Actual installed Kahlua runtime

Inspected installation: `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid`.

- `projectzomboid.jar`, `zombie/Lua/LuaManager.class`: the execution runtime is `se.krka.kahlua.vm.KahluaThread`. `org.luaj.kahluafork` classes in this installation are compiler classes, not evidence of a standard desktop Lua runtime.
- `se/krka/kahlua/stdlib/BaseLib.class` registers `pcall`, `select`, `unpack`, `type`, `error`, metatable/raw functions and other base functions, but neither `next` nor `xpcall`.
- Installed `stdlib.lua:25–26` assigns `ipairs = table.ipairs` and `pairs = table.pairs`.
- `TableLib.class` implements iteration with a native `KahluaTableIterator`; `pairs` does not depend on a global `next`.
- `table.unpack` is absent but global `unpack` is available. Existing mod uses of `table.unpack` are guarded fallbacks; they do not require source changes.
- Inspection of `LuaManager`/its Exposer found no global injection of the missing functions. `Iterator.next` references are Java collection traversal, not Lua `next`.
- This is artifact inspection plus the observed in-game failure, not a claim that a new live Kahlua execution or gameplay test was performed during planning.

### Exact affected behavior

- `NearbyLootTransfer.lua:87–99`: `Transfer.capture` deduplicates original item identities into a keyed `records` map; line 97 calls `next(records)`.
- `NearbyLootTransfer.lua:101–113`: `preflight` calls `next(state.rawRecords)` at 103, then checks primary actor, active Tidy transaction, snapshot availability and every row's validity.
- `makeBatch`, 58–84, exposes an immutable empty proxy at `batch.records`; its real map is private `batchStates[batch].rawRecords`. Iterating the public proxy or using sequence length is NOT equivalent.
- `captureDrag`, 141–147, deliberately creates an empty batch if capture fails, so the gesture can later be rejected rather than falling through to native transfer.
- `NearbyLootInventoryPage.lua:68–111`, `Integration.rejectDrag`: lines 100–101 call `next(helper.items)` and `next(helper.itemNotOK)` to detect helper caches still populated after native mouse-up. Existing type guards, reset handling, consumed-release state and no-op destination behavior must remain.
- These are all four global `next` calls found under the mod Lua tree.
- `AutoTidyRuntime.lua:22,140–142,308–310`: all three global `xpcall` calls use an identity error handler. `withContext` restores the previous context and rethrows; the tracked wrapper aborts with `native-action-error`; `withOperation` aborts with `native-operation-error`, removes the transaction and rethrows.
- This is a separately verified latent compatibility defect, not the cause of the reported menu stack. Auto Tidy and Nearby load in the same client bootstrap; `NearbyLootTransfer.hasTidyTransaction`, 34–37, consults the Tidy runtime. A successful user scenario does not establish that all protected Tidy branches work.
- No `next`/`xpcall` calls were found in Auto Loot. No additional unguarded unavailable standard API was identified in the inspected mod API usage.

### Existing test and deployment contracts

- Local runner is desktop Lua 5.5.1, not Kahlua.
- `nearby_loot_drag_test.lua:68` explicitly supplies host `next`; its `env` and `env2` fallback functions, 70–73 and 406–409, hide only `xpcall`. Both must also hide `next`, and the explicit binding must be removed.
- Existing drag tests around 197–202 already construct and reject an empty drag batch. Cases around 419–425 and 468–469 exercise stale helper cleanup.
- The same portable suite's `env2` binds the real `transfer` module at 343. Its `createMenu` dependency is a test double at 369–377; actual page integration then captures and guards a selection menu at 518–526. This exercises the reported mod wrapper and deferred batch callback, but is not execution of the full vanilla menu builder.
- `nearby_loot_vanilla_test.lua`: `featureEnv` explicitly supplies `next` at 312 and falls back to `environment`; `buttonEnv` falls back to `_G` at 441; `nativeAdapterEnvironment` explicitly supplies `next` at 611 and falls back to `_G` at 614. The latter loads the real transfer module at 665–667 and page integration at 670–673. Restricting only `featureEnv` would leave the main native integration path unprotected.
- `auto_tidy_runtime_test.lua:40–71` creates a plain `environment` table, NOT a metatable fallback. It explicitly injects host `xpcall` at 68. Removing that binding makes `xpcall` genuinely absent; no new fallback is needed.
- Host-side assertions legitimately call host `next`. Do not remove host APIs or modify global `_G`.
- `tests/lua/run.lua` already registers all three affected modules and all three affected suites in its syntax/suite lists. No registration edit is necessary.
- `mod.info` and `ModelusMainScreen.lua:17` currently agree on `0.13.0`.
- `deploy.ps1` already deploys the Lua payload with staging/backup. `Assert-LuaPayload` checks version agreement, rejects compiled artifacts and legacy Java/Gradle references. WSL target discovery is already implemented.

## Architectural Decisions

1. **Use a private `pairs`-based emptiness helper in each of the two Nearby modules.** Define `local function hasEntries(values)` returning true on the first key and false after an empty traversal. `pairs` is available in the actual runtime and portable tests. A shared utility module, `#map`, `table.isempty` dependency or global shim adds unnecessary coupling or changes the contract.
2. **Inspect real maps, not immutable proxies.** Capture checks `records`; preflight checks `state.rawRecords`. Preserve guard ordering and all row validation. In page cleanup retain `type(...) == "table"` before calling the helper.
3. **Replace the three identity-handler `xpcall` calls with `pcall` closures.** Keep existing packing, argument forwarding, nil slots, cleanup, abort reasons, transaction deletion and `error(..., 0)` unchanged. This is the same established protection pattern used by Nearby's `withBatch` and `withMenuOrigin`; no new exception abstraction is needed.
4. **Harden only fixtures that load the affected implementations.** In each affected Nearby sandbox, explicitly deny `next` and `xpcall` in its existing metatable fallback before delegating to its current parent; remove explicit missing-API bindings. In the plain Tidy environment remove its explicit `xpcall` binding. Keep host assertions and unaffected fixtures unchanged. This is a targeted missing-API compatibility profile, not full Kahlua conformance.
5. **Release 0.13.1 only after independent automated verification.** Deployment follows verification and must be evidenced separately. In-game acceptance happens after deployment, so it cannot be a prerequisite for giving the user the corrected build. Do not close or kill the game to make deployment succeed.
6. **Use existing compositional menu/native coverage rather than adding a new full vanilla menu fixture.** The portable page integration already calls real capture and batch guarding around a menu double; native tests separately execute real selection/queue/transfer/release code. Harden both, and leave the complete vanilla right-click interaction to the post-deployment gameplay check. A new full menu-builder fixture would expand this compatibility fix substantially.

## Implementation Steps

### S1 - Harden portable Nearby regression coverage

**PLAN-001 — Reproduce the missing-API failure in existing portable fixtures**

- **Action:** Modify.
- **Target / File:** `tests/lua/nearby_loot_drag_test.lua`.
- **Symbol:** `env`, `env2`, existing capture/batch/rejected-drag assertions.
- **Location:** Environment construction around 45–74 and 406–413; invalid drag batch around 197–202; cleanup assertions around 419–425 and 468–469.
- **Change:**
  - Remove explicit `next = next` from `env`. Make both fallback functions return nil for `key == "next" or key == "xpcall"` before accessing `_G[key]`.
  - Before loading the corresponding implementation, assert each sandbox resolves both names to nil and still has callable `pairs` and `pcall`. Do not change host `_G`.
  - Add captures for empty item input, a selected item with no matching row, and a mismatched row identity; all return nil without throwing. Retain/add a valid item-keyed capture with duplicate selected identities and verify original row/source identity and immutable record behavior.
  - Retain explicit coverage that `withBatch` rejects the existing empty captured-drag sentinel, never invokes its callback and never inserts a queue action; valid nonempty batches must still invoke the callback.
  - Cover rejection cleanup with only `helper.items` stale, only `helper.itemNotOK` stale, both empty, and non-table cache values. Ensure stale caches trigger reset after native cleanup, successfully cleaned empty caches do not cause an unnecessary reset, and repeated rejection does not repeat cleanup. Reuse the existing live-drag fixture, resetting gesture identity/counters between independent cases.
  - Preserve existing native-destination no-op and physical-target assertions.
  - Keep the existing real page-wrapper selection-menu test at 518–526 under the hardened `env`/`env2`: the menu dependency returns its options, real capture succeeds, and invoking the wrapped option calls its original once with the same arguments and nil returns. Retain ordinary-menu assertions at 543–548. These are menu-double integration checks, not full vanilla menu-builder execution.
- **Dependencies:** None.
- **Verification:** With only this test change against baseline source, the suite must fail on unavailable `next` in actual affected code. Record that red result. After PLAN-002/003, all new and existing cases pass with the missing names still nil.

### S2 - Remove unavailable map iteration calls from transfer capture

**PLAN-002 — Replace both transfer map emptiness checks**

- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua`.
- **Symbol:** New local `hasEntries(values)`; `Transfer.capture(player, items, rowsByItem)`; local `preflight(batch)`.
- **Location:** Local helper section; current `next` calls at 97 and 103.
- **Change:** Add a local helper equivalent to `for _ in pairs(values) do return true end; return false`. Replace `next(records) == nil` with `not hasEntries(records)`, and `next(state.rawRecords) == nil` with `not hasEntries(state.rawRecords)`. Preserve the short circuit when `state` is absent. Do not change capture deduplication, proxy construction, private maps, actor/Tidy/source validation, scopes, queue decoration or empty drag batches.
- **Dependencies:** PLAN-001 regression coverage.
- **Verification:** Valid object-keyed maps produce usable immutable batches; empty/unmatched capture returns nil; empty drag batches and stale/invalid rows reject before invoking callbacks or queueing actions. No global `next` call remains in this file.

### S3 - Remove the same defect from rejected-drag cleanup

**PLAN-003 — Make helper cache cleanup safe without `next`**

- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua`.
- **Symbol:** New local `hasEntries(values)`; `Integration.rejectDrag(page)`.
- **Location:** Local helper section; stale-cache predicates at 100–101.
- **Change:** Add the same private `pairs`-based helper as PLAN-002. Replace only the two `next(...) ~= nil` expressions with `hasEntries(...)`, preserving their table type guards. Preserve native mouse-up ordering, the `sourceCleaned` condition, protected reset calls, rejected-gesture deduplication, pressed state, drag-batch disposal and consumed-release flag. Do not alter context-menu wrapping or destination policy.
- **Dependencies:** PLAN-001 regression coverage.
- **Verification:** The four cache-shape scenarios in PLAN-001 complete with `env2.next == nil`; stale caches reset, fully cleaned caches are not reset redundantly, no transfer is queued, and repeated rejection is idempotent. No global `next` call remains anywhere under the mod Lua tree.

### S4 - Cover real native paths with the same missing-API profile

**PLAN-004 — Prevent native integration fixtures from leaking desktop APIs**

- **Action:** Modify.
- **Target / File:** `tests/lua/nearby_loot_vanilla_test.lua`.
- **Symbol:** `featureEnv`, `buttonEnv`, `nativeAdapterEnvironment`; native capture/transfer/release regressions.
- **Location:** Around 292–318, 431–443, 522–614, 665–673, and existing native gesture assertions later in the suite.
- **Change:**
  - Remove explicit host `next` bindings from `featureEnv` and `nativeAdapterEnvironment`.
  - Replace each of the three sandboxes' existing fallback with a function that first returns nil for `next`/`xpcall`, then delegates to its original parent (`environment` for `featureEnv`, `_G` for the other two). Preserve every other dependency and fixture/native-source fingerprint.
  - Assert both APIs are nil before affected module loading. Do not alter native-only class metatables or host-side assertions using `next`.
  - Retain existing installed-native-source acquisition, queue decoration, implicit Put rejection/ordinary-mode passthrough, and release tests under the hardened environments. In particular, the capture and real timed-action insertion at 744–755 must still use the captured original and source.
  - Keep existing native release tests for the Nearby square, active and inactive, with no queue insertion, native floor fallback or item movement, and existing valid guarded native-transfer and empty/stale-batch rejection assertions.
  - Do not introduce a new full vanilla `createMenu` fixture; reported menu-wrapper regression coverage is PLAN-001, and actual full menu behavior is AC8.
- **Dependencies:** PLAN-002, PLAN-003.
- **Verification:** Native-enabled runner executes this suite without a skip against installed B42.22.2 sources; the hardened mod environments resolve missing APIs to nil throughout. Existing native acquisition, queue, ordinary Put and no-op rejection assertions pass. Portable-only execution may skip native tests and is not sufficient evidence for this step.

### S5 - Cover and repair the verified protected-call defect in Auto Tidy

**PLAN-005 — Add unavailable-`xpcall` regression coverage**

- **Action:** Modify.
- **Target / File:** `tests/lua/auto_tidy_runtime_test.lua`.
- **Symbol:** `environment`; operation/nesting/action tests exercising `Runtime.withOperation` and wrapped native methods.
- **Location:** Environment around 40–74; current nested operation/action case at 78–99; append isolated cases before adapter-only tests starting around 233.
- **Change:**
  - Remove explicit `xpcall = xpcall`. This environment is a plain table; do not add a permissive `_G` fallback. Assert `environment.xpcall == nil`, `environment.next == nil`, and callable `environment.pcall` before module loading.
  - Preserve existing successful nested-operation, synchronous-start, settlement, origin and queue-interruption assertions.
  - Add a successful enabled operation returning three values with an interior nil. Check packed arity/value preservation, context present inside the callback, context restored afterward, and finalization after `runtime.update(player)`.
  - Add a nested callback throwing a distinctive string using `error(message, 0)`, caught inside the outer callback. Assert exact error propagation, restoration of the outer transaction context, and eventual restoration of the pre-operation context.
  - Add an uncaught operation callback failure. Capture the transaction reference inside the callback; assert caller receives the original error string, captured state is aborted with `native-operation-error`, `runtime.transactions[player]` is nil and context is restored.
  - Add tracked native completion success with interior-nil return values and completion failure that throws. Invoke the wrapped method after the collection callback returns. Assert callback context identity, exact return/error propagation, success settlement, and on error `native-action-error` with no successful settlement; clear the queue and use update to discard the aborted transaction.
  - Isolate queue/transaction state between cases using existing reset/abort/update patterns. Do not expose private runtime helpers just for tests.
- **Dependencies:** None; tests intentionally reproduce the second verified defect before PLAN-006.
- **Verification:** Against baseline source, enabled protected operations fail because `xpcall` is nil. After PLAN-006, all new assertions and existing Tidy regressions pass without injecting it.

### S6 - Use supported protected calls without changing Tidy lifecycle

**PLAN-006 — Replace all three identity-handler calls with `pcall`**

- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`.
- **Symbol:** `withContext(transaction, callback, ...)`; callback wrapper inside `trackedAction(action, transaction)`; `Runtime.withOperation(player, kind, subject, openingRecipe, callback, ...)`.
- **Location:** Existing protected calls at 22, 140–142 and 308–310.
- **Change:** Replace `xpcall(function() ... end, function(err) return err end)` with `pcall(function() ... end)` at exactly these three sites. Keep existing `pack`/`unpackValues`, argument counts, restored context, native error aborts, collection state transitions, result extraction and rethrow levels unchanged. Do not change adapters, origins, equipment restoration rules or queue hook behavior.
- **Dependencies:** PLAN-005.
- **Verification:** PLAN-005 passes with `xpcall` absent. Error reason, transaction retention/deletion and nil return arity match the specified cases. No `xpcall` call remains under the mod Lua tree.

### S7 - Synchronize the patch release metadata

**PLAN-007 — Set the authoritative patch version**

- **Action:** Modify.
- **Target / File:** `mods/modelus/common/mod.info`.
- **Symbol:** `modversion`.
- **Location:** Existing `modversion=0.13.0`.
- **Change:** Change only that value to `0.13.1`; retain `versionMin` and all other metadata.
- **Dependencies:** PLAN-002, PLAN-003, PLAN-006.
- **Verification:** Exactly one `modversion=0.13.1` is present.

**PLAN-008 — Match the in-game version display**

- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol:** Local `versionText`.
- **Location:** Around line 17.
- **Change:** Change `"Modelus v0.13.0"` to `"Modelus v0.13.1"` without changing rendering or UI behavior.
- **Dependencies:** PLAN-007.
- **Verification:** Existing deployment validation recognizes identical metadata/UI versions and passes for 0.13.1.

### S8 - Verify independently, then deploy for user gameplay testing

**PLAN-009 — Validate and stage the corrected Lua release through the existing workflow**

- **Action:** Execute existing validation/deployment; do not modify the target script.
- **Target / File:** `deploy.ps1`.
- **Symbol:** Existing `Assert-LuaPayload`, `ValidateOnly` parameter, staging/backup/copy flow.
- **Location:** Existing root script.
- **Change / execution:**
  - Builder executes the verification commands below and reports each original PLAN identifier with evidence, including recorded red/green regressions.
  - Orchestrator invokes independent verifier; require PASS on AC1–AC6 and scope review before authorizing the deployment command. Do not require pre-deployment gameplay confirmation.
  - Once authorized, use `pwsh -NoProfile -File ./deploy.ps1` from the repository root. Its current WSL target resolution is sufficient; do not replace it with ad hoc copying.
  - If deployment fails, report the failure and actual installed version. Do not force-close the game or silently mark deployment complete. Ask the user to save/close it if a lock prevents replacement.
  - On success compare all five changed application payload files byte-for-byte against the deployed equivalents under `/mnt/c/Users/jesu_/Zomboid/mods/modelus/`; report installed `modversion`, display value, and successful Lua copy status.
  - Give the user the AC8 scenarios to run after reloading the mod/game. Treat these as pending until observed; do not represent deployment as gameplay proof.
- **Dependencies:** PLAN-001 through PLAN-008; independent verifier PASS and deployment authorization.
- **Verification:** AC7 evidence proves a deployed 0.13.1 payload matching the verified source. AC8 remains separately pending until the user supplies gameplay results.

## Acceptance Criteria

### AC1 - Capture works with no `next` or `xpcall`

- **Given:** Portable transfer sandbox resolves both globals to nil and has working `pairs`.
- **When:** Capture receives empty, unmatched, mismatched or valid duplicated item selections.
- **Then:** Invalid/empty cases return nil without error; valid cases return one immutable record per original item with unchanged source identity.
- **Verification:** `nearby_loot_drag_test.lua`; baseline red result and corrected green result.

### AC2 - Batch validation retains fail-closed semantics

- **Given:** Valid, empty-sentinel, stale-row and Tidy-conflicted batches in the missing-API sandbox.
- **When:** `Transfer.withBatch` is invoked.
- **Then:** Valid callbacks execute once; invalid callbacks are not invoked and insert no actions. Existing scope cleanup and multi-return behavior remain unchanged.
- **Verification:** Portable drag suite and native guarded transfer assertions.

### AC3 - Rejected drag cleanup works without unavailable APIs

- **Given:** A live drag targets the Nearby square, active or inactive, with each specified helper-cache shape.
- **When:** `Integration.rejectDrag` and native release paths run.
- **Then:** Stale caches are reset; successful native cleanup with empty caches is not reset redundantly; repeat rejection is idempotent; items stay in their original containers with no transfer, floor fallback or navigation activation.
- **Verification:** Portable cache matrix and native release cases.

### AC4 - Menu-wrapper capture and native acquisition retain their contracts

- **Given:** Hardened portable menu-wrapper fixtures and separately the installed B42.22.2 native UI/action fixtures.
- **When:** The real page wrapper captures an active Nearby selection and its deferred menu option is invoked; separately, native acquisition/queue and ordinary-mode Put paths execute.
- **Then:** Capture and the wrapped option complete without missing-API errors, preserving callback count/arguments/return arity; native acquisition retains original/source identity and ordinary physical-mode behavior.
- **Verification:** Menu-wrapper cases at `nearby_loot_drag_test.lua` around 518–548 plus executed, non-skipped `nearby_loot_vanilla_test.lua`. Full vanilla menu construction is explicitly not certified by these automated checks.

### AC5 - Tidy protection uses available APIs and preserves lifecycle

- **Given:** Tidy test environment has no `xpcall`.
- **When:** Enabled/nested operations and tracked native callbacks return interior nils or throw.
- **Then:** Arity and original errors are preserved; previous context is restored; failure abort reasons are exactly `native-operation-error`/`native-action-error`; transaction deletion/retention and settlement match PLAN-005.
- **Verification:** `auto_tidy_runtime_test.lua` red/green and existing regressions.

### AC6 - Verified source is a synchronized Lua-only patch

- **Assertion:** No global `next`/`xpcall` calls remain in mod Lua; only the eight authorized implementation/test files change; no compiled artifact, game-file modification or new build dependency is introduced; metadata and UI read 0.13.1.
- **Verification:** Diff inspection, Lua syntax/full suites, deployment contract tests and ValidateOnly.

### AC7 - Corrected build is actually deployed after verification

- **Given:** Independent automated verifier PASS and deployment authorization.
- **When:** Existing deployment script succeeds.
- **Then:** Installed metadata/UI read 0.13.1 and all five changed application payload files match verified source bytes. The completion message explicitly states whether Lua copying succeeded.
- **Verification:** Deployment exit result, installed file reads and byte comparisons.

### AC8 - User can validate the observed interaction after deployment

- **Given:** The user has loaded the deployed 0.13.1 build in single player.
- **When:** They open Nearby, right-click a corpse/furniture item, execute acquisition, then drag another original onto the Nearby square while active and inactive.
- **Then:** Menu/acquisition produce no `capture` nil-call error, acquisition uses the real source, rejected drops leave originals in place and clear drag visuals; ordinary physical-container acquisition still works. Exercise one supported Auto Tidy operation with it enabled and confirm its return-to-origin behavior still works.
- **Verification:** User-reported exact scenarios and fresh console segment without a new relevant missing-API stack. This is post-deployment gameplay acceptance, not an automated test claim.

## Verification Strategy

Run from `/home/local/modelus` after authorized implementation:

1. `lua tests/lua/run.lua`
   - Includes registered Lua syntax checks and portable regression suites.
   - Required for AC1–AC3, AC5–AC6.
   - Existing runner supplies `setfenv` compatibility; do not invoke suite files directly under desktop Lua.
2. `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`
   - Require actual native suite execution, existing source-fingerprint checks and no native-suite skip.
   - Required for AC2–AC4 and regression coverage; no Java/Gradle compilation.
3. `pwsh -NoProfile -File tests/deploy_validation_test.ps1`
4. `pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly`
   - Both are required for AC6. ValidateOnly is not deployment.
5. `git diff --check`, inspect exact changed-file list and complete diff; inspect mod Lua for any remaining `next`/`xpcall` calls.
   - Required for AC6 and plan compliance. Host-side test uses of `next` remain permitted.
6. Independent verifier reviews PLAN-001–008 and AC1–AC6 before deployment authorization.
7. Authorized `pwsh -NoProfile -File ./deploy.ps1`, then installed-file checks from PLAN-009.
   - Required for AC7. No claim of gameplay verification.
8. User runs AC8 after deployment. Capture scenario/results separately from automated PASS.

No tests, deployment or new gameplay scenarios were executed as part of this planning task. Runtime-library inspection and the existing failing gameplay log are evidence, not execution of the proposed regressions.

## Risks and Open Questions

- No unresolved architectural blocker remains for implementation.
- `batch.records` is an empty immutable proxy: checking it with `pairs` instead of checking private `rawRecords` would reject valid batches. PLAN-002 explicitly prohibits this substitution.
- Setting a sandbox key to nil does not hide a permissive parent fallback; PLAN-001/004 must filter the fallback and remove explicit injected values.
- Native fixture coverage has multiple independent sandboxes, including the explicit `next` binding at vanilla-test line 611. Hardening only the first fixture would leave the dominant native integration path masked.
- Auto Tidy's missing `xpcall` is independently verified despite the user reporting some Tidy scenarios work. Do not claim that report is false or that this defect caused the Nearby menu stack.
- Desktop tests with missing globals validate the exercised Lua paths but do not certify every Kahlua semantic or actual game integration.
- The deployed payload may be locked while the game is running. Do not terminate it; report a blocked deployment truthfully and request that the user close it if required.
- Native-source fingerprints are version-sensitive. If installed sources change before execution, stop the affected native verification rather than weakening checks.
- Implementation approval and later deployment authorization belong to the orchestrator. This plan is not implementation authorization.

Completion gate: every required change has an exact target and observable verification; source-grounded symbols and compatibility boundaries are recorded; decisions are explicit. No application source was modified during planning.
