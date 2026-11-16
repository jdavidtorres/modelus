# Restore borrowed tailoring resources

Revision: 0.2 — proposed; implementation and deployment require orchestrator approval.

## Objective

Return surviving thread borrowed for clothing repair/padding to its exact original backpack/container after successful completion. Cover native manual tailoring and Modelus AutoTailoring without changing native consumption, protection calculations, or interruption policy.

## Scope

- Correct the existing restoration-builder enqueue defect that would prevent the new integration from returning items.
- Integrate native `repairClothing`/`repairAllClothing` and complete AutoTailoring jobs with existing Auto Tidy transactions.
- Restore surviving borrowed resources, including needles and unconsumed reserved fabric, using existing origin/safety rules.
- Add combined portable and installed-native-source regressions.
- Update documented coverage, bootstrap coverage text, and patch version; deploy only after approval and successful verification.
- Preserve unrelated working-tree changes, including auto-consumption and Change Bandage work.

### Non-goals

- Generic crafting integration, patch-removal-only manual commands, multiplayer, or other-mod compatibility.
- Reimplementing native repair/consumption, changing tailoring selection/protection logic, returning consumed items, synthesizing replacement spools, or matching items by type.
- Recovering origins from older sessions, repairing previously stranded inventory by guessing a backpack, or persisting transactions across saves.
- Changing the existing Disorganized exception, originally-held-item handling, or no-restoration-after-interruption policy.
- Java, JARs, Gradle, legacy tooling migration unrelated to these Lua paths, commits, or pushes.

## Source Evidence

Line numbers are observations of the current working tree.

### Proven repository behavior

- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua:13–95`, `Adapters.install(runtime)`/`Adapters.canInstall()`: only food/drink/firearm callbacks are wrapped. Neither native clothing-repair callback is integrated.
- `client/auto-tidy/AutoTidyRuntime.lua:293–319`, `Runtime.withOperation(player, kind, subject, openingRecipe, callback, ...)`: creates a transaction only for enabled, awake player 0 with idle queue and no existing transaction; nested operations reuse the active context; callback results and errors are preserved.
- Same file, `observeTransfer(action, transaction):168–196`: captures the source before queue insertion, disables transfer merging, and commits origin only after successful `perform` leaves the same item in root inventory. No origin is inferred from type or later inventory scans.
- Same file, `trackedAction(action, transaction):127–166`: observes authoritative `complete`, cancellation, errors, and dynamic work added from native lifecycle methods. `perform` alone does not settle actions that have `complete`.
- Same file, `Runtime.update(player):322–382`: waits for all tracked actions and both queue/engine idleness; builds returns at line 366, then enqueues returned actions through `queueOriginals.add` at 374–377.
- `client/auto-tidy/AutoTidyActions.lua:20–25,121–126,218–223`: `buildRestoration(player, transaction)` also calls `addGuarded` -> `queueAction` -> hooked `ISTimedActionQueue.add` for container/floor returns. This happens outside a runtime context, so the runtime treats its own return as external insertion; it then schedules the returned action again. This is a source-proven defect independent of the absent tailoring adapters.
- Same file, `Actions.guardAction:27–85` and `eligible:88–101`: revalidate before native transfer/effects; skip unsafe work instead of mutating inventory directly.
- `client/auto-tidy/AutoTidyOrigins.lua`, `Origins.captureOrigin(player,item,source):49–66`, `Origins.canReturn(player,record,item):95–129`: exact object/ID, original source container, accessibility, existence, capacity, acceptance, removal permission; no alternative destination.
- `client/auto-tailoring/AutoTailoring.lua`, `queueJob(player,job):405–442`: queues unique reserved-resource transfers first, then optional removal and repair; no Auto Tidy context exists.
- Same file, `ModelusRepairClothing:perform():512–531`: may insert conditional second padding with `addAfter`; `safeUpdate(player):550–578` starts another job when its own pending state and local queue allow. It does not currently defer for Auto Tidy finalization.
- `tests/lua/auto_tailoring_runtime_test.lua:114–146,248–255,363–384`: repair/transfer doubles; nested-bag test checks remaining thread uses, not return to source. Auto Tidy is not loaded in this suite.
- `tests/lua/auto_tidy_runtime_test.lua`: existing adapter contract tests and runtime/origin/action tests, but the main runtime fixture stubs `buildRestoration` as an empty result.
- `tests/lua/auto_tidy_vanilla_test.lua:60–123`: executes installed native queue and transfer paths but not clothing repairs.
- `tests/lua/auto_consumption_vanilla_test.lua`: established patterns for extracting installed assigned menu functions, loading real native classes, and combining real Auto Tidy Actions/Runtime with a native queue. Reuse patterns, not its unrelated behavior or files.
- `tests/lua/run.lua`: explicit syntax-file and suite lists, with assertion-count-returning suites; existing `setfenv` compatibility permits the installed Lua 5.5.1 runner.
- `shared/ModelusBootstrap.lua:21`: coverage message currently names only firearm/eating/drinking.
- Current working-tree and deployed `mods/modelus/common/mod.info`/`client/ModelusMainScreen.lua:17` show `0.15.0`; HEAD is older. Version changes must start from the current tree, not HEAD.
- `deploy.ps1`: existing Lua-only deployment and metadata/display validation; no script redesign is needed.

Paths abbreviated with `client/` or `shared/` above are relative to `mods/modelus/common/media/lua/`.

### Installed native game

Root: `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid`; build `42.22.2`, revision `3d39148846`.

- `media/lua/client/ISUI/ISInventoryPaneContextMenu.lua:1625–1648`: `repairClothing(player, clothing, part, fabric, thread, needle)` queues fabric/thread/needle/clothing transfers before `ISRepairClothing:new(...)`. It does not return the thread.
- Same file, `repairAllClothing(player,clothing,parts,fabric,thread,needle,onlyHoles):1651–1681`: repeatedly invokes `repairClothing`. Wrap the outer batch as well as the single callback so later parts do not become external insertions.
- `media/lua/client/ISUI/ISGarmentUI.lua:130,146,151`: garment UI routes through these menu callbacks.
- `media/lua/shared/TimedActions/ISRepairClothing.lua`: constructor at 93; `complete():63–82` applies patch, removes fabric, invokes `thread:UseAndSync()` once, and grants XP. `perform():52–61` handles UI/queue, not consumption.
- `media/scripts/generated/items/drainable.txt:2277–2319`: Base.Thread has `UseDelta=0.05`; alternative thread types have `0.1`. This does not establish the remaining uses or exhaustion of the user's particular spool.
- `media/lua/client/TimedActions/ISInventoryTransferAction.lua:477–550`: authoritative SP transfers happen in `perform`; merges can change `self.item`. Existing transaction observation disables merging. Preserve this behavior.

### Logs and baseline verification

- Current `console.txt` and `Logs/2026-11-15_17-01_DebugLog.txt` under `/mnt/c/Users/jesu_/Zomboid` show 2026-11-15 bootstrap registration for both modules, including old restricted Auto Tidy coverage. No attributable Modelus repair error or per-item transaction trace was found.
- Repository/deployed mod trees were byte-identical at inspection; deployed version was `0.15.0`. The game was running during investigation.
- Registration messages and absence of a disabled/error line do not prove an individual transaction ran successfully.
- The reported repair and spool state are not recorded in those logs. Exhaustion, cancellation, trait state, and the exact player interaction remain unproven. No live-game reproduction was performed.
- Executed baseline: `lua tests/lua/run.lua` and the same command with `MODELUS_VANILLA_LUA_DIR` set to installed `media/lua`; both exited 0, 76 syntax files and 34 suite entries. Relevant assertions: tailoring policy 15/runtime 35; Tidy policy 19/runtime 95; native Tidy 21 when enabled. Some unrelated optional parity scenarios skipped.
- Therefore the missing integrations and enqueue defect are proven; the exact historical event sequence is not. Passing baseline suites do not cover this combined behavior.
- An additional controlled reproduction executed `lua /tmp/opencode/auto-tidy-builder-repro.lua` with production Actions/Runtime/Policy and queue/engine/origin doubles, exit 0: builder-only `add_calls=1 returned_actions=1`; runtime update `add_calls=2 queued=2 duplicate_reference=true abort=external-queue-insertion superseded=true state_after_update=restoring`; the real return guard set `modelusGuardSkipped=true`. The update overwrites the aborted state, but its superseded flag still suppresses return. This is executed Lua evidence, not a live-game reproduction.

## Architectural Decisions

1. **Explicit operation integration, not universal transfer tracking.** Add two native tailoring adapters and wrap one complete AutoTailoring job. This captures intent before transfers without returning deliberately acquired loot or unrelated items.
2. **Reuse transaction origin/lifecycle/safety machinery unchanged.** Return the same surviving item to its captured source after authoritative completion and queue idleness. Exhausted/removed items are not recreated; untouched root items have no borrowed origin. Native action effects remain authoritative.
3. **Runtime owns enqueueing returns exactly once.** Remove the builder's queue side effect. Keep guards and existing equipment/world-geometry behavior; do not rewrite restoration ordering or safety policy.
4. **One transaction per native batch/job.** Wrap both native single and all-part callbacks; nested wrappers reuse context. AutoTailoring's context encloses all preparation, removal and repair scheduling. Existing lifecycle wrapping captures dynamically inserted fallback padding.
5. **AutoTailoring yields until a previous Tidy transaction is retired.** Prevent a new automated job from inserting external actions during the one-frame finalization window or active restoration, regardless of event-registration order.
6. **Do not disable unrelated Auto Tidy adapters if an optional tailoring callback is missing.** Use existing `bind` function's function check/idempotence for these additions; do not extend the global all-or-nothing `canInstall()` prerequisite list. Installed-game tests must confirm both callbacks are available on the supported install.
7. **No historical automatic migration.** Original sources were not persisted for past unsupported repairs. Safe remediation is manual relocation by the player; inventing origins or modifying saves would risk ownership/inventory integrity. No database/SQL backfill applies.
8. **Patch release and gated deployment.** Observed target is `0.15.1`. If another approved task changes the version first, stop and request a plan revision rather than overwrite/decrement it. Do not deploy into the currently running game.
9. **Optional runtime dependency must not break standalone tailoring.** Load Tidy Runtime with `pcall(require, ...)`, normalize failed/non-table results to nil, and use it only when installed. Its extra native restoration dependencies must not prevent the pre-existing tailoring feature from loading if unavailable.

## Implementation Steps

### S1 - Remove restoration builder enqueue side effects

**PLAN-001**

- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyActions.lua`
- **Symbol:** `queueAction(action)`, `addGuarded(action,player,transaction,item,record,operation)`, `Actions.buildRestoration(player,transaction)`.
- **Location:** Approximately 20–25,121–126,200–228.
- **Change:** Remove `queueAction` and its invocation from `addGuarded`. `addGuarded` must only attach existing guards; `buildRestoration` must return the constructed guarded actions without adding them to any queue. Preserve `guardAction`'s internal marker and all original identity, trait, equipment and geometry rules. Leave `Runtime.update` as the sole enqueue owner; do not bypass its tracking.
- **Dependencies:** None.
- **Verification:** Builder returns a container-return action with zero queue insertions. Runtime update enqueues that action once; transaction is not marked `superseded` and does not acquire `external-queue-insertion` from its own restoration.

### S2 - Register native single and batch tailoring adapters

**PLAN-002**

- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua`
- **Symbol:** `Adapters.install(runtime)`, existing `bind(name,wrap)`.
- **Location:** Alongside existing operation adapters, before `Adapters.installed=true` around 82.
- **Change:** Bind `repairClothing(player,clothing,part,fabric,thread,needle)` and `repairAllClothing(player,clothing,parts,fabric,thread,needle,onlyHoles)` through `ModelusAutoTidyRuntime.withOperation(player,"tailoring",clothing,nil,original,...)`. Forward every parameter in native order and return the original results through the runtime. Call original exactly once. Keep both bindings idempotent, independently optional via `bind`, and preserve the existing `canInstall` prerequisite list. No changes to vanilla callbacks or native action prototypes.
- **Dependencies:** PLAN-001 for functional returns.
- **Verification:** Adapter contract tests prove parameter/reference/return preservation, single native call, one shared nested batch transaction, safe missing callback, and repeated install without double wrapping.

### S3 - Enclose automated jobs and defer while restoration is active

**PLAN-003**

- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua`
- **Symbol:** New module-local `TidyRuntime`; existing `safeUpdate(player)`, `queueJob(player,job)`, `ModelusRepairClothing:perform()`.
- **Location:** Requires around 10–11; `safeUpdate` around 550–578 and its `queueJob` call at 576.
- **Change:**
  - Load `auto-tidy/AutoTidyRuntime` into a local `TidyRuntime` using `pcall(require, "auto-tidy/AutoTidyRuntime")`; normalize failed/non-table results to nil. Do not require/reinstall `AutoTidy` recursively or add event registrations.
  - Keep pending-job cleanup first. Before advancing toward a new job, return while the available, installed `TidyRuntime` has `transactions[player]`. Let the existing Tidy updater retire it; do not force-finalize or clear another module's transaction.
  - At the existing job dispatch, if `TidyRuntime` exists and `TidyRuntime.installed` is true, invoke `TidyRuntime.withOperation(player,"tailoring",candidate.target.clothing,nil,queueJob,player,candidate)`; otherwise invoke `queueJob` directly. Disabled Tidy continues through the runtime's existing passthrough.
  - Keep every resource preparation and native action insertion inside the existing `queueJob`; preserve pending state, resource deduplication, action order, and conditional fallback. The runtime's lifecycle context must capture `addAfter` fallback; do not add bespoke thread-return code.
- **Dependencies:** PLAN-001.
- **Verification:** Actual combined modules capture sources before the first transfer, track optional removal and fallback, and return only after the last authoritative completion. A pending/running/restoring Tidy transaction prevents a second automatic job; automatic jobs resume after retirement. Uninstalled/disabled Tidy leaves native automation behavior intact.

### S4 - Extend portable contract and combined lifecycle tests

**PLAN-004**

- **Action:** Modify existing tests; create combined suite.
- **File:** `tests/lua/auto_tidy_runtime_test.lua`; `tests/lua/auto_tailoring_runtime_test.lua`; new `tests/lua/auto_tidy_tailoring_test.lua`.
- **Symbol:** Existing suite environments/adapter assertions; new combined suite chunk and scenario helpers.
- **Location:** Tidy fixture and adapter assertions around 39–77,300–372; tailoring `require` fixture and nested-bag case around 363–384; new file.
- **Change:**
  - Extend the Tidy adapter fixture/assertions for both exact native signatures, nil-interior return preservation, nested batch context, missing optional callbacks, and idempotent installation.
  - Adapt the standalone tailoring fixture to supply the new runtime dependency as a passthrough stub with `installed=false` and `transactions={}`. Add an unavailable-runtime require-error case that proves standalone tailoring still loads/runs; disabled/uninstalled behavior still pulls necessary resources to root and does not return them. Preserve all existing assertions rather than silently turning standalone tests into integrated coverage.
  - New suite must load real Origins, Actions, Runtime, Adapters and AutoTailoring in one isolated environment; use queue/engine doubles only where native-source coverage is provided by PLAN-005. Run operation callbacks and lifecycle callbacks, not direct origin injection for the primary success cases.
  - Cover a surviving thread in a nested original bag, a second same-type spool in a different bag, needle from another bag, and consumed fabric. Assert exact original spool/container identities, one native use, and one return per borrowed survivor.
  - Cover native-style batch repeated single callbacks, automated remove/repair/fallback with shared or separate spools, and unused second fabric/thread reservation returning unchanged.
  - Assert no return before authoritative `complete`, before fallback completion, or while queue/engine work remains. Explicitly reproduce an idle-queue/unretired-transaction window and both possible updater orders.
  - Assert no capture/return for initial root thread, no fabricated item after depletion, no return after cancellation/reset/external insertion/disabled Tidy, existing Disorganized exception, denied/full/removed original bag, and manual relocation of the item before restoration. Failed transfers must not commit origins.
  - Assert builder queue-insertion count zero and Runtime enqueue count one for each returned container action; exercise real builder rather than a stub that returns no actions.
- **Dependencies:** PLAN-001, PLAN-002, PLAN-003.
- **Verification:** Registered portable suite executes all named cases and fails against the original missing-integration/enqueue behavior; existing tailoring/Tidy assertions continue to execute.

### S5 - Exercise installed native repair callbacks and action effects

**PLAN-005**

- **Action:** Create.
- **File:** `tests/lua/auto_tidy_tailoring_vanilla_test.lua`
- **Symbol:** New environment-gated native-source suite, callback extraction/loading and repair scenarios.
- **Location:** New file; follow source-root discovery and extraction patterns in `auto_tidy_vanilla_test.lua` and `auto_consumption_vanilla_test.lua`.
- **Change:**
  - When `MODELUS_VANILLA_LUA_DIR` is absent, explicitly report skip and return zero assertions; when supplied, require the actual files and fail on missing expected callback/class rather than fall back to copied doubles.
  - Load real installed `ISTimedActionQueue`, `ISInventoryTransferAction`, `ISRepairClothing`, and the installed assigned functions `repairClothing`/`repairAllClothing` extracted at their top-level function boundaries. Include source paths in failure diagnostics.
  - Combine with real Modelus Origins/Actions/Runtime/Adapters. Engine-only doubles may implement inventory membership, patch effects, sounds/garment UI, XP, and `UseAndSync`; record these effects and exact references.
  - Execute single manual repair and multi-part repair with a surviving spool; exercise original automatic derived actions with the native repair class, including the conditional fallback.
  - Execute actual native transfer `perform`, not immediate transfer at callback construction, and verify preparation precedes repair validity, origins commit only after movement, transfer merging remains disabled, and no return occurs mid-batch.
  - Verify native `complete` removes the exact fabric and invokes `UseAndSync` exactly once per repair; `perform` does not apply a second use. Simulate both surviving-use and final-use engine outcomes explicitly; test surviving spool returns to original bag and removed spool has no return/replacement.
  - Drive queue and authoritative completion separately to prove no early settlement; assert each return action is scheduled/executed once and no self-abort/supersession occurs.
- **Dependencies:** PLAN-001, PLAN-002, PLAN-003.
- **Verification:** Native-enabled runner executes these assertions using the installed files, not merely source-string matching. This remains an engine-double integration test, not a claimed in-game reproduction.

### S6 - Register the new Lua validation suites

**PLAN-006**

- **Action:** Modify.
- **File:** `tests/lua/run.lua`
- **Symbol:** `syntaxFiles`, `suites`.
- **Location:** Existing explicit syntax and suite lists.
- **Change:** Add both new PLAN-004/005 test paths to syntax validation and their corresponding suite entries. Preserve all concurrent additions and existing ordering conventions. No Java/build dependencies.
- **Dependencies:** PLAN-004, PLAN-005.
- **Verification:** Portable runner reports the combined suite assertions and explicit native-suite skip; native-enabled runner reports nonzero assertions for both and no tailoring native skip.

### S7 - Document coverage and increment the patch version

**PLAN-007**

- **Action:** Modify.
- **File:** `README.md`; `mods/modelus/common/media/lua/shared/ModelusBootstrap.lua`; `mods/modelus/common/mod.info`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol:** README Auto Tidy coverage; `modelusBootstrap()` coverage line; `modversion`; `local versionText`.
- **Location:** Existing README `## Auto Tidy` around 119–125, including wrapped-entrypoint list at 123; bootstrap line 21; version metadata; main-screen line 17.
- **Change:** Document native clothing repair/padding (single/all) and AutoTailoring integration, surviving-resource returns to exact captured source, authoritative completion requirement, and unchanged interruption/Disorganized/unavailable-origin exceptions. Extend bootstrap coverage text with tailoring, without presenting registration as successful runtime execution. Set `modversion=0.15.1` and display `Modelus v0.15.1` together, preserving other-task content. Stop for revision if the baseline version changed.
- **Dependencies:** PLAN-001 through PLAN-006.
- **Verification:** Both version strings agree; documentation names supported paths and exclusions; bootstrap syntax check passes; diff contains no reverted concurrent work.

### S8 - Deploy and verify the approved patch in single player

**PLAN-008**

- **Action:** Execute existing deployment; no source modification.
- **File:** `deploy.ps1`
- **Symbol:** Existing script entrypoint and version/copy validation.
- **Location:** Repository root.
- **Change:** Only after explicit approval, automated verification, and confirmation the game is closed, run `.\deploy.ps1` in the target Windows user environment. Do not overwrite a running game's files or force-stop the game. Verify copied Lua files and deployed metadata/display are `0.15.1`. Restart normally for new closures/hooks.
- **Dependencies:** PLAN-001 through PLAN-007; orchestrator deployment authorization; game closed.
- **Verification:**
  - Report actual deployment command, exit status, copied Lua-tree comparison, and deployed version.
  - In single player with Auto Tidy enabled and no Disorganized trait, use a distinguishable partially full thread spool from a nested backpack, needle from another bag, and carried cloth. Run manual single repair and all-part repair/padding; then reproduce through AutoTailoring on worn clothing. Confirm the surviving same spool returns only after the full job/fallback and needle returns to its own bag.
  - Repeat with one-use thread, cancellation, Auto Tidy disabled, and original bag removed/full before return; confirm native use/no duplication and no unsafe relocation. Avoid arbitrary world-save edits.
  - Record exact scenario, game/mod versions, before/after item identity/uses/container observations and any relevant errors. If live interaction is unavailable, report AC8 unverified and do not claim full completion.

## Acceptance Criteria

### AC1 - Restoration has one queue owner

Calling real `Actions.buildRestoration` for a borrowed container item adds zero actions to the queue. `Runtime.update` then adds each returned action exactly once and does not supersede/abort its own transaction.

**Verification:** PLAN-004/005 insertion counters and transaction state assertions.

### AC2 - Native single and batch tailoring preserve origins

- **Given:** Enabled Tidy, idle player 0, distinct surviving spools in different bags.
- **When:** Native single repair or all-part repair/padding borrows one spool.
- **Then:** The exact selected survivor returns to its captured original container after the whole operation; the other spool is untouched and native effects occur once per repair.
- **Verification:** Portable/native combined suites and PLAN-008 manual checks.

### AC3 - AutoTailoring includes fallback and waits for finalization

- **Given:** An automatic job requiring resource preparation and optional removal/second padding.
- **When:** It runs and another poll occurs during native work or Tidy finalization/restoration.
- **Then:** All job actions belong to one transaction, no early resource return or new job insertion occurs, and later automation resumes after transaction retirement.
- **Verification:** PLAN-004 updater-order tests and PLAN-005 native-derived action execution.

### AC4 - Native consumption and identity remain authoritative

One `UseAndSync` is invoked per successful native repair; removed fabric is not restored. A surviving spool returns with its remaining uses. A consumed/removed spool produces no return or replacement. Initial root resources are not assigned inferred backpack origins; same-type items are not substitutes.

**Verification:** PLAN-004/005 effect, membership, identity and item-count assertions.

### AC5 - Existing safety and interruption policies hold

Cancelled/reset/superseded transactions do not restore; disabled Tidy retains native behavior; Disorganized retains existing item-return exclusion. A full/denied/missing/inaccessible original container or externally moved item is not forcibly returned or redirected.

**Verification:** PLAN-004 guarded failure scenarios; PLAN-008 cancellation/full-bag checks.

### AC6 - Adapter contracts and unrelated behavior remain compatible

Both callback signatures, results, native call counts, nested context and install idempotence are preserved. Missing optional tailoring callbacks do not disable unrelated existing adapters. Existing AutoTailoring protection/resource tests and Tidy firearm/food/drink tests still execute successfully.

**Verification:** PLAN-004 contract assertions and complete portable/native-enabled runner.

### AC7 - Patch is Lua-only and version-consistent

Only approved files change; behavior remains Lua under the existing media tree. Metadata/display equal `0.15.1`; coverage documentation is accurate; all concurrent changes remain intact.

**Verification:** Final diff inspection, Lua runner and deploy validation; stop for plan revision on changed version baseline.

### AC8 - Authorized deployment and live checks are evidenced

Following deployment approval and game shutdown, existing Lua-only deploy succeeds with verified copied files/version. Manual native and automatic repair scenarios record surviving resource return and final-use/cancellation safety after restart.

**Verification:** Actual PLAN-008 deployment and single-player evidence. Automation-only results cannot satisfy this criterion.

## Verification Strategy

- Before edits, record working-tree status and rerun the known baseline if concurrent changes have progressed; distinguish pre-existing failures.
- Execute `lua tests/lua/run.lua` from repository root (AC1–AC7; native suite must explicitly skip).
- Execute `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua` (AC1–AC7; new native suite must actually execute).
- Preserve existing suite assertions, including Tidy policy/runtime/native and tailoring policy/runtime. Review skipped optional scenarios separately; do not report them as passed.
- Inspect the final diff against every PLAN ID: no native game edits, Java changes, save modifications, arbitrary origin inference, or unrelated working-tree reversions (AC6/AC7).
- After independent verification and approval, run the existing Windows deployment and restart for exact PLAN-008 scenarios (AC8). Deployment is not implementation authorization and neither substitutes for live behavior checks.

## Risks and Open Questions

- The reported incident has not been reproduced in-game; the particular repair path, trait state, interruption, and thread exhaustion are unknown. Both verified missing paths are included so the implementer need not guess which was used.
- Current logs are silent about transactions. Do not claim an absence of errors proves correct return or hook installation.
- Current game session is running; deployment and live checks are blocked until approval and shutdown.
- Working tree already contains other tasks and a version bump to `0.15.0`. Reinspect before implementation; stop for revision if target symbols or version diverge.
- The enqueue correction affects all supported borrowed-item returns, so existing firearm/food/drink regression suites are mandatory despite the bounded tailoring objective.
- Native-source tests necessarily double engine inventory/consumption outcomes. Final-use thread behavior and event timing still require the explicit single-player verification gate.
- Old stranded items lack proven origin data. They remain where they are until the player manually moves them; no speculative backfill is authorized.

Completion gate: target symbols and contracts are source-grounded; new files are explicitly marked; steps specify changes, dependencies and evidence; architectural ownership and policies are fixed. Implementation remains unauthorized pending plan approval.
