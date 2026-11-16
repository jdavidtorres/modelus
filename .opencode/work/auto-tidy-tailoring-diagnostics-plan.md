# Diagnose stranded tailoring resources in the live engine

Revision: 0.2 — source-grounded and internally reviewed; proposed, not implementation or deployment authorization.

## Objective

Obtain attributable runtime evidence explaining why the reported 0.15.1 clothing operation leaves thread and needle outside their original backpack. Ship a bounded, behavior-preserving diagnostic patch, 0.15.2, if the current evidence cannot establish that operation's cause. Do not represent passing source tests as proof of working gameplay.

## Scope

- Trace supported manual single/batch repair and Modelus AutoTailoring from entry through transaction retirement, including bypass, cancellation and restoration rejection.
- Identify exact item, action and source-container references, native lifecycle callbacks, queue/engine state, origin commitment and observed return outcomes.
- Strengthen portable and installed-source characterization tests around the actual diagnostic boundaries.
- Synchronize patch metadata/display, document reproduction, and gate deployment/capture on approval and game shutdown.
- Preserve all existing tracked and untracked work. No commit, push, reset, stash, cleanup or deployment during planning.

### Non-goals

- Guessing a root cause or implementing a speculative repair; changing completion, interruption, queue-ownership, consumption, trait or origin-safety policies.
- Returning already-stranded items by type or inferred backpack, editing saves, recreating resources, SQL/backfills, or persistent transaction recovery.
- Java/JAR/Gradle dependencies, multiplayer, third-party compatibility, unrelated automation changes, or a general observability framework.

## Source Evidence

### Current installation and report

- User reports both thread and needle remain outside the backpack after testing 0.15.1. That report is not invalidated by automated checks.
- `diff -qr mods/modelus /mnt/c/Users/jesu_/Zomboid/mods/modelus` produced no differences during this investigation. `mods/modelus/common/mod.info` contains `modversion=0.15.1`; deployed payload matches it.
- Windows `Get-Process -Name ProjectZomboid*,java*` showed `ProjectZomboid64`, PID 4700, started 2026-11-15 18:05:07. Never deploy into that process. Recheck process state immediately before a future deployment.
- `/mnt/c/Users/jesu_/Zomboid/console.txt:58,107` identifies build 42.22.2, revision `3d39148846`; lines 293/295 register AutoTailoring and tailoring coverage in Auto Tidy. Registration is not an operation trace.
- The console and `Logs/2026-11-15_18-05_DebugLog.txt` contain no identifiable Tidy transaction, resource origin, tailoring callback sequence or restoration decision for the reported attempt.
- Debug log line 238 warns that `ISInventoryTransferUtil` could not require `TimedActions/ISInventoryTransferAction`; console has the same warning among other startup require warnings. Its causal relevance is unproven; do not label it the cause or silently remove it.
- Existing worktree has 14 modified and 11 untracked entries, including prior consumption, tailoring and Change Bandage work. Preserve their contents, not merely their filenames.

### Repository execution paths

- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidy.lua`: `Auto.install():37–59`, `Auto.isEnabled(player):11–15`, `Auto.setEnabled(player,enabled):17–24`. Tidy is per-character enabled unless explicitly false; installation registers `Runtime.update` on `OnPlayerUpdate`.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua`: `bind(name,wrap):6–11`, `Adapters.install(runtime):13–96`; exact native `repairClothing(player,clothing,part,fabric,thread,needle)` and `repairAllClothing(player,clothing,parts,fabric,thread,needle,onlyHoles)` are already wrapped at 82–93. Do not reimplement the previous missing-adapter fix.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`: `Runtime.withOperation(player,kind,subject,openingRecipe,callback,...):293–320` reuses nested context and otherwise bypasses for nonlocal, disabled, dead/asleep, existing transaction, nonidle queue, or unavailable equipment snapshot.
- Same file: `observeTransfer(action,transaction):168–196` captures origins before enqueue and commits after `perform` only if the exact item is in root inventory; `trackedAction(action,transaction):127–166` wraps lifecycle callbacks, settles on successful `complete` or `perform` when no complete method exists; cancellation/errors abort.
- Same file: `installQueueHooks():235–291` observes `add`/`addAfter` and queue reset/clear, rejecting external insertions; `Runtime.update(player):322–382` checks queued/engine membership, stalled actions, settlement and idleness; then builds and enqueues restoration. `Runtime.abort(player,reason):42–51` currently records a reason only in transient memory.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua`: `safeCall(object,method,...):5–9` silently returns nil for missing/throwing APIs; `captureOrigin(player,item,source):49–66`; `accessibleContainer(player,destination,item):68–83`; `canReturn(player,record,item):95–129` checks identity, membership, original destination existence/accessibility, capacity, acceptance and removal permission.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyActions.lua`: `guardAction(action,transaction,predicate):20–79`, `eligible(...):81–95`, `buildRestoration(player,transaction):120–end`. The builder is already enqueue-free; Disorganized and original hand items are excluded from borrowed-resource return. Guards may deliberately skip an action rather than return an error.
- `mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua`: `queueJob(player,job):407–444` prepares unique reservations then queues removal/repair; derived repair `complete():500–505` delegates native effects; `perform():514–533` may add fallback with `addAfter`; `safeUpdate(player):552–587` defers for active Tidy and wraps the full job; `fail(message):256–261` suspends automation.
- `mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua`: `Diagnostics.log(component,level,message):9–22` already protects the print sink, removes newlines and bounds lines to 1024 characters. Reuse it without modifying this shared logger.
- `deploy.ps1`: Lua-only staged copy with rollback, version/display consistency, `-ValidateOnly`, and WSL target-user resolution already exist. No deploy-script change is needed.

### Verification baseline and limitations

- Executed by read-only test subagent: portable and installed-source `lua tests/lua/run.lua` both exit 0; 80 syntax files and 36 unique suites; no worktree status changes.
- Relevant assertions: tailoring policy 15/runtime 39; Tidy policy 19/runtime 102; combined tailoring 106; installed tailoring 54 and installed Tidy 21 when enabled. Native tests use engine doubles and do not reproduce the user's running process.
- `tests/lua/auto_tidy_tailoring_vanilla_test.lua:361–365` substitutes native `transferIfNeeded`; `completeFirstRepairBatch():413–429` explicitly invokes each available `complete`, then `perform`, then `queue:onCompleted`. This is a test driver, not evidence that the engine uses this sequence.
- `tests/lua/auto_tailoring_runtime_test.lua:78–89,330–341` supplies base lifecycle methods and explicitly drives completion before perform. Engine identity/method exposure and inventory/container APIs are also doubles.

### Installed engine/source inspection

Installed game root is `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid`; inspecting engine bytecode is evidence gathering only, not a new mod/test/build dependency.

- `media/lua/client/TimedActions/ISTimedActionQueue.lua`: `add(action):157–201` returns queue or nil; `addAfter(previous,action):203–222` returns queue/action or nil, and only inserts when previous remains queued. `onCompleted(action):60–98` advances and validates the next action, resetting the queue if it cannot start. `tick():115–131` may reset when current Lua action is no longer in engine actions.
- Same file, `isPlayerDoingAction(player):269–276`, observes engine actions and character states, not simply `#queue.queue`. The standalone fixture's queueBusy conflates these notions.
- `media/lua/shared/TimedActions/ISBaseTimedAction.lua` has no `complete` method; `stop():63–66` resets the queue and `perform():68–76` participates in native queue advancement. A fixture that gives every base action `complete` is not evidence of the installed base class.
- `media/lua/client/TimedActions/ISInventoryTransferAction.lua`: `checkQueueList():712–744`, called from start/perform, can merge later same-source/destination transfer actions and remove/wipe their tables. The current native tailoring test replaces this method and native validity, so it cannot establish merge/validity behavior.
- `media/lua/client/ISUI/ISInventoryPaneContextMenu.lua`: native `repairClothing(...):1625–1649` prepares fabric/thread/needle/clothing before repair; `transferIfNeeded(playerObj,item,preventTransferWorldObjects):1910–1930` uses `ISInventoryTransferUtil.newInventoryTransferAction`. Replace the test's local approximation with this source function in the added characterization cases.
- `media/lua/shared/TimedActions/ISRepairClothing.lua:63–82` applies patch/cloth removal/thread use in `complete`; `perform():52–61` is distinct. Therefore callback order changes what the automatic fallback observes; the complete-first fixture cannot certify the fallback against the engine.
- Read-only bytecode inspection of installed `projectzomboid.jar` establishes the finished-action path in `IsoGameCharacter.updateInternal`: offset 1334 invokes `BaseAction.perform`; offsets 1337–1344 invoke `BaseAction.complete` only when `GameClient.client` is false. `LuaTimedActionNew.perform` invokes the Lua perform callback; its complete method invokes the Lua complete callback on the non-client path. Native base Lua perform at 68–72 calls queue `onCompleted` synchronously. Thus that path advances/starts the next Lua action before applying this action's complete effects. The complete-first fixtures invert this boundary. Preserve it in characterization and capture actual callbacks for the user's attempt; static proof of a mismatch is not attribution of that attempt.
- Reproduce the read-only bytecode inspection with `javap -p -c -classpath "/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/projectzomboid.jar" zombie.characters.IsoGameCharacter` and the same command for `zombie.characters.CharacterTimedActions.LuaTimedActionNew` and `zombie.characters.CharacterTimedActions.BaseAction`. These are investigation commands only, not required mod validation/deployment dependencies.
- Inspecting `LuaManager.RunLuaInternal` also confirms loaded/loadedReturn caching; do not redesign around the incorrect assumption that every Kahlua require reexecutes the chunk. A failed require searches the available paths, warns and returns nil; the startup context behind this report's warning remains unproven.
- A failed require warning alone establishes neither a permanently absent transfer class nor uncached module loading, and does not prove which client/server loading context emitted it. Do not change load order or require caching as part of this patch.

## Architectural Decisions

1. **Evidence-first diagnostic patch, not an asserted fix.** Current logs cannot identify the failing transaction. Implement tracing and characterization only. A later behavioral fix requires a new bounded plan based on captured evidence.
2. **Instrument existing boundaries rather than adding global action interception.** Observe the existing adapters, queue/lifecycle hooks, origin decisions and automatic-job dispatcher. Do not wrap unrelated menu callbacks or transfer utilities just to broaden coverage.
3. **Diagnostics are default-on for this temporary patch and fail-open.** Use a small independent Lua helper and the existing shared logger. Logger/read failures must not alter queue membership, validation, native callback results, exceptions, item state or scheduling. No logger dependency on Runtime/Origins/Actions.
4. **Correlate identities, not types.** Assign process-local diagnostic IDs to reference objects using weak-key tables; include protected game item IDs/full types where available. Never retain completed transactions or inventory objects solely for logging. Unknown/missing API results remain explicitly unknown, not false or successful.
5. **Bound traces without losing terminal evidence.** At most 512 detail events per transaction; one truncation record and an always-emitted terminal summary with event/drop counts. Standalone API/decision details also have a 512-event budget between operation entries (and from startup until the first entry); installation, entry, bypass and terminal records remain visible. Wait-state messages only on changed reason or every 600 updates of the active transaction. Automatic no-job/gate messages only on changed signature. No all-inventory scans, per-frame lifecycle success spam, or new timers.
6. **Preserve existing safety and native authority exactly.** No forced completion, queue reset, retry/requeue, destination fallback, changed timeout or artificial success. Log why the current rule rejects work; do not relax that rule. Preserve callback invocation count, order, all return values including interior nil, and thrown errors.
7. **Patch remains in 0.15.x.** Baseline 0.15.1 becomes 0.15.2 in metadata and display together. If baseline advances concurrently, stop and request revision rather than overwrite it.
8. **Separate diagnostic completion from gameplay repair.** A trace proving failure is a successful diagnostic capture, not a successful resource return. Deployment and live reproduction remain separate, explicit gates.

## Implementation Steps

### S1 - Create the bounded diagnostic transport

**PLAN-001**

**Target**
- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyDiagnostics.lua`.
- **Symbol:** New returned module `Trace`, with `Trace.emit(event,fields)`, `Trace.id(object)`, `Trace.item(item)`, `Trace.action(action)`, `Trace.begin(transaction)`, `Trace.associate(transaction,object)`, `Trace.finish(transaction,outcome)`.
- **Location:** New file.

**Change**
- Require only `modelus-core/Diagnostics`; expose `Trace.enabled=true` for tests/temporary diagnostic disable, not a new player setting.
- Each consumer loads this helper with `pcall(require,"auto-tidy/AutoTidyDiagnostics")`, validates a table with all seven callable functions above, and otherwise uses a local no-op table with those exact functions (`id`/`item`/`action` return `"unknown"`). Missing helper or initialization failure must not prevent module installation, native operations or standalone tailoring. Do not introduce a helper require into shared `AutoTidyPolicy.lua`.
- `emit` writes stable `diagnostics=tailoring-v1 event=...` key/value records using component `AutoTidyTrace`, level INFO; protect formatting, reference access and sink calls. Fit each record within the existing 1024-character logger bound; split item/decision details into separate correlated records instead of silently truncating important fields. Call sites pass references and already available primitive observations; any additional diagnostic getter/index access belongs inside the helper's protected boundary.
- Reserved fields are `transaction`, `record`, `action`, `item`, `target` (references, not recursively serialized), and `resetStandalone` (control boolean). `begin` allocates scalar transaction ID plus counter state; `associate(transaction,object)` stores only that numeric ID in a weak-key object map. `emit` resolves the transaction from explicit `transaction`, otherwise associated `record`, `action`, `item`, `target`, in that order, and uses that active transaction's budget; unknown/retired IDs use the standalone budget. No ambient global transaction context is introduced.
- Runtime associates player, transfer item/source and action before calling Origins or native code, and associates the returned origin record immediately after capture. Restoration actions are associated before guard/native validation. This allows Origins/Actions to emit correlated events without changing public function signatures. `finish` deletes active counter state; weak mappings contain only scalar IDs, never retained transaction/item values.
- Only Runtime's outermost `withOperation` entry sends `resetStandalone=true`; nested adapter entries do not reset the standalone budget. `emit` performs this reset before logging the entry. Budget-exempt structural events are `install`, `operation.entry`, `operation.bypass`, `transaction.begin`, `transaction.close`, `transaction.abort`, `transaction.end`, and the single `trace.limit` notice per exhausted budget. Other events consume detail budget; summaries include suppressed-event counts.
- Use event names `install`, `operation.entry`, `operation.bypass`, `transaction.begin`, `transaction.close`, `transaction.abort`, `transaction.end`, `queue.request`, `queue.result`, `origin.pending`, `origin.commit`, `origin.reject`, `api.unavailable`, `api.error`, `action.track`, `action.enter`, `action.exit`, `transaction.wait`, `restore.build`, `restore.submit`, `restore.exclude`, `restore.guard-skip`, `restore.observed`, `tailoring.gate`, `tailoring.poll`, `tailoring.job`, `tailoring.fallback`, `tailoring.cleanup`, `tailoring.suspended` and `trace.limit`. Include transaction/action/item/source/destination IDs where applicable; encode subtype/reason/phase as fields rather than unbounded event names.
- Reference IDs are process-local monotonic numbers in weak-key tables. Item summaries contain ref ID, protected `getID`, `getFullType`, `getContainer` ref, and protected `getCurrentUses` when available (already used by `Auto.reserveResources` at 166). Missing getters produce unknown observations. Action summaries contain ref ID, `Type`, item/source/destination refs, and internal-return marker.
- `begin` assigns diagnostic transaction ID/counters only. `finish` emits per-item `restore.observed` details within the event budget, then one always-emitted terminal state/reason/count summary, then releases diagnostic transaction state. Summary includes aggregate observed `at-origin`, `root`, `elsewhere`, `unavailable` counts and dropped-detail count. Never equate enqueue with return or hide incomplete detail after reaching the budget.
- Implement decision 5 bounds. Exported diagnostic functions swallow only their own failures and never mutate player/items/queues or throw into callers.

**Dependencies:** None.

**Verification:** New PLAN-005 unit tests demonstrate bounded output, distinct same-type identities, weak-key reference maps, disabled/throwing sinks, unprintable values, and terminal output after budget exhaustion.

### S2 - Trace transaction and queue lifecycle without changing it

**PLAN-002**

**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`.
- **Symbol:** `withOperation`, `makeTransaction`, `observeTransfer`, `rejectObservedTransfer`, `trackedAction`, `installQueueHooks`, `Runtime.abort`, `Runtime.update`, `Runtime.install`.
- **Location:** Ranges listed in Source Evidence.

**Change**
- Require the helper. For tailoring operation entry, emit operation kind, subject identity, local player, enabled/state gates, existing transaction, queue length and engine membership/emptiness when already available. Emit the exact first existing bypass reason, nested-context reuse, snapshot failure, creation and callback close/error.
- Emit origin pending/capture failure/commit/rejected or not-committed after actual native transfer execution, with exact item/source/destination refs. Do not introduce an additional transfer or force commitment.
- Before installing per-action wrappers, record whether complete is resolved, directly defined or equal to the inherited base method, plus action type. Record actual start/perform/complete/performRecipe/stop/forceCancel entry and exit, complete result classification, settled/failed/cancelled flags and errors. Capture entry before snapshotting equipment so a failing snapshot does not hide the callback's arrival.
- Around existing `add`/`addAfter`, log requested action/context, previous-action identity, original return presence and post-insertion membership. Log external insertions and reset/clear with the incoming action before aborting; native work and return values stay unchanged.
- Log abort immediately, including original state/reason and the unresolved tracked action identities. Emit retirement before each removal from `transactions`; cover callback-error removal and aborted cleanup as well as normal finish. Preserve the existing state assignments even if diagnostics reveal an undesirable transition.
- `update` emits changed/periodic wait records with unsettled action, queue membership, engine membership/stalled observation, completeSeen and current state. Emit restoration-build count, each submission result and observed terminal outcome. A missing engine observation is explicitly unknown.
- Trace all operations when they own a transaction, not just tailoring, so an overlapping food/drink/firearm transaction can be correlated with a bypass or external insertion. Do not log repeated non-tailoring passthrough attempts.

**Dependencies:** PLAN-001.

**Verification:** PLAN-005 cases distinguish bypass/no transaction, pending origin without commit, successful commit, missing completion, false completion, stalled/disappeared action, external insertion, reset, build-empty, return rejection and normal retirement. Instrumentation on/off produces identical native calls, results and item/queue states.

### S3 - Explain original-destination and restoration-guard decisions

**PLAN-003**

**Target**
- **Action:** Modify.
- **Files:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua`; `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyActions.lua`.
- **Symbols:** Origins `safeCall`, `captureOrigin`, `accessibleContainer`, `canReturn`; Actions `eligible`, `guardAction`, `buildRestoration`.
- **Location:** Ranges listed in Source Evidence.

**Change**
- Require the helper. Report missing/throwing safe-call method and target identity without changing its original nil/error-suppression contract.
- Emit distinct rejection reasons for wrong item/ID, missing world square/geometry, item not in expected root, missing source, missing/replaced world square, source nonexistent, inaccessible containing-chain/cycle, capacity, item acceptance, and removal permission. Preserve existing call order and short circuiting; do not make duplicate business API calls to obtain logs.
- Preserve every existing return signature, including the existing `already-returned` second result. Record rejection reasons through diagnostics rather than changing public return values.
- Emit builder exclusions for Disorganized, originally held item, no committed origins and moved/consumed/unavailable items. Include observed trait boolean and the original source ref; no inferred destination.
- Guard skips include phase (`valid`, `start`, `complete`, `transferItem`), predicate/native validity reason, action/item refs and transaction state. Deduplicate repeated identical guard decisions; never run native effects just to inspect them.
- Trace actual return transfer execution and resulting container, not merely action creation/acceptance.

**Dependencies:** PLAN-001, PLAN-002 correlation IDs.

**Verification:** PLAN-005 table-driven tests distinguish missing/throwing API from an actual false result; denied/full/inaccessible/missing origin; already returned/consumed/moved item; Disorganized; false native validity and guard skip. Assertions prove native call counts/order and return signatures remain unchanged.

### S4 - Establish installation and automatic-job entry evidence

**PLAN-004**

**Target**
- **Action:** Modify.
- **Files:** `mods/modelus/common/media/lua/client/auto-tidy/AutoTidy.lua`; `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua`; `mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua`.
- **Symbols:** `Auto.install`, `Auto.setEnabled`, `Adapters.install`, both repair wrappers; tailoring `queueJob`, `safeUpdate`, `cleanup`, `fail`, `ModelusRepairClothing:perform`, `Auto.onGameStart`.
- **Location:** Tidy installation 37–59; adapters 82–95; tailoring ranges listed above.

**Change**
- Emit one installation/readiness record naming helper marker, Tidy Runtime/Adapters installation status, native queue/transfer constructor availability, single/all callback availability and actual binding status. Emit truthful failure records for existing installation failures without adding requirements or disabling optional adapters.
- Both manual adapters emit entry with single/all mode, garment/thread/needle/fabric refs and their current source refs before invoking the unchanged operation wrapper. This must work even when no transaction is created. Preserve native parameters/results and one invocation.
- Log Tidy toggle changes. In AutoTailoring log game-start readiness including whether the optional runtime loaded, is installed and equals the global runtime; preserve its protected optional-loading behavior.
- Log automatic gate changes (`suspended`, own pending, Tidy transaction, player unavailable, busy queue), poll counts of targets/materials/threads/needles/candidates already collected, selected resource identities, job phase, cleanup, suspension and fallback request/result. Do not scan resources early or change polling/candidate selection.
- Logging may fail or be disabled without making optional Tidy mandatory for AutoTailoring.

**Dependencies:** PLAN-001, PLAN-002.

**Verification:** PLAN-005 covers missing optional runtime, installed/disabled runtime, absent optional callback, idempotent install, manual entry with bypass, automated no-candidate vs selected job, pending deferral, fallback and suspended state. No additional event subscription or native operation call is introduced.

### S5 - Add diagnostic regressions and characterize native test boundaries

**PLAN-005**

**Target**
- **Action:** Create/Modify as enumerated.
- **Create:** `tests/lua/auto_tidy_diagnostics_test.lua` — new isolated helper/runtime/decision diagnostic suite.
- **Modify:** `tests/lua/auto_tidy_runtime_test.lua`; `tests/lua/auto_tidy_tailoring_test.lua`; `tests/lua/auto_tidy_tailoring_vanilla_test.lua`; `tests/lua/auto_tailoring_runtime_test.lua`; `tests/lua/auto_consumption_vanilla_test.lua`; `tests/lua/change_bandage_vanilla_test.lua`; `tests/lua/run.lua`.
- **Symbols:** Isolated require/module fixtures, `completeFirstRepairBatch`, suite scenario drivers; runner `syntaxFiles`/`suites`.
- **Location:** Combined loader 16–45; installed tailoring require map 304–328, transferIfNeeded fixture 361–365, driver 413–429; other suite-local require dispatchers.

**Change**
- Add explicit cached loading of the real new helper and real `modelus-core/Diagnostics` to affected fixtures; keep environments/sinks isolated. Do not silently satisfy unexpected requires or replace the new helper with a no-op in diagnostic tests. Preserve all existing assertions.
- Register new helper and suite in syntax validation and the new suite once in `suites`, preserving concurrent entries.
- Implement every PLAN-001 through PLAN-004 scenario with assertions on event names, transaction/action/item/container correlation and actual state. Include distinct same-type spools in different bags, different needle origin, consumed cloth and removed final-use spool.
- Compare enabled and disabled tracing for native callback count/order, nil-interior returns and original exceptions, successful single/batch and fallback behavior, cancellation and unsafe return exclusions.
- In `auto_tidy_tailoring_vanilla_test.lua`, retain existing successful reference cases and their assertions, but label their complete-first driver as a synthetic ordering. Add a separate engine-order characterization driver: execute native `perform`, then the available native `complete`, without injecting a second `onCompleted` when native base perform already advances the queue. The Java finished-action boundary remains explicitly mocked; no Java runtime/build dependency is added.
- In a separate characterization environment, extract the exact `perform` and `stop` definitions from `shared/TimedActions/ISBaseTimedAction.lua`, from each line-anchored `function ISBaseTimedAction:METHOD(` declaration to the next line-anchored `function ISBaseTimedAction:` declaration, and execute those definitions against the fixture base class. Load `client/TimedActions/ISTimedActionQueue.lua`, `client/TimedActions/ISInventoryTransferAction.lua`, `shared/TimedActions/ISRepairClothing.lua`, and extracted native `transferIfNeeded` plus repair callbacks from `client/ISUI/ISInventoryPaneContextMenu.lua`. Use the existing assigned-function extractor for menu callbacks; do not copy/retype native methods. The base begin/new and Java action/list objects remain identified engine doubles, not a simulated replacement for these native perform/stop/queue methods.
- Characterization cases must exercise actual next-action start validation/reset, independent Lua queue vs engine-list idleness, and actual `checkQueueList` for small items from the same bag. Do not stub `checkQueueList`/`isValid` in these additional cases; supply their engine/container read dependencies as doubles and identify them as such.
- Add no-complete transfer, complete-first reference and perform-before-complete repair/removal/fallback cases, plus delayed/incremental transfer observations. Assert diagnostic discrimination and unchanged current runtime behavior, including an abort/reset when that is the observed characterized behavior; do not force completion, fabricate success, or weaken production safety to make a new characterization test pass. The supported exposed callback branch is selected by native code and observed availability, not by unconditional completion of every queued object.
- Exact additional characterization assertions:
  - A transfer class with no complete method executes native perform, commits origin only after actual movement, and settles on perform; a delayed transfer with no observed movement has no committed origin at the same boundary.
  - A native single repair driven perform-before-complete observes no consumption/patch effect at perform entry, then exactly one native thread use/cloth removal/patch effect at complete. Trace callback order matches the driver, and engine/Lua queue lists are controlled independently.
  - Native queue advancement to an explicitly invalid next action invokes native reset, cancels/discards remaining work, and records the reset/abort; it must not be presented as a successful completed job.
  - A derived automatic fallback setup with `removePatch=true`, `restoreFallback=true`, no current patch, zero hole and available reserved second resources evaluates fallback before native repair completion. Record actual `addAfter` result, any next-action validation/reset, complete effect and final pending/transaction/queue state. Require the same state with tracing enabled/disabled, plus exact observed perform-before-complete order; do not assert an invented successful second repair.
  - The existing synthetic complete-first cases retain their prior success assertions and are labelled separately, making the ordering discrepancy visible rather than overwriting the old evidence.
- Explicit helper-loading tests supply absent module, require throwing during initialization, non-table return and missing exported function. Each uses the prescribed no-op fallback and still performs the same native operation; throwing sinks/optional getters are separate cases, not substitutes for load-failure coverage.
- Native-source suite skips only when `MODELUS_VANILLA_LUA_DIR` is absent, and fails when configured source files/callbacks are missing. Identify substituted API behavior in test names/output; native-source results must not be labelled in-game validation.

**Dependencies:** PLAN-001 through PLAN-004.

**Verification:** Both runner commands in Verification Strategy exit 0; new diagnostic assertions execute; installed-source assertions execute nonzero when configured; existing portable tailoring 39/combined 106/runtime Tidy 102 baseline assertions are preserved or augmented, not removed to hide a failure.

### S6 - Version and document the diagnostic release

**PLAN-006**

**Target**
- **Action:** Modify.
- **Files:** `mods/modelus/common/mod.info`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`; `README.md`.
- **Symbols:** `modversion`; `local versionText`; `## Auto Tidy`.
- **Location:** Current 0.15.1 metadata/display; README 119–125.

**Change**
- Change 0.15.1 to 0.15.2 and `Modelus v0.15.2` together; stop for revision if the actual baseline differs.
- Describe this as an evidence-gathering release, not a proven repair. Document default-on bounded `AutoTidyTrace` records, exact manual/automatic reproduction, native-source limitations, required full restart and fresh before/after item observations.
- Explain that historical stranded items lack persisted origins: move them manually to the intended bag before reproducing, never infer an origin from their type. Preserve all unrelated README content.

**Dependencies:** PLAN-001 through PLAN-005.

**Verification:** Both version strings agree at 0.15.2; documentation contains no unsupported claim of live success or known cause; diff preserves unrelated work.

### S7 - Verify and deploy the approved diagnostic patch

**PLAN-007**

**Target**
- **Action:** Execute existing checks/deployment; no script modification.
- **File:** `deploy.ps1`.
- **Symbol:** Existing script entrypoint and `-ValidateOnly`.
- **Location:** Repository root.

**Change**
- Record worktree status/diff against preimplementation contents; do not restore or stage unrelated work.
- After independent verification and orchestrator authorization, run `pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly`.
- Recheck Windows processes. If PZ is running, stop deployment and request normal shutdown; never kill it. Only when closed, run `pwsh -NoProfile -File ./deploy.ps1` from the WSL repository, allowing its existing Windows-user resolution; Windows-native equivalent is `.\deploy.ps1`.
- Compare the entire deployed payload with `mods/modelus`, verify metadata/display 0.15.2 and no compiled artifacts, and record actual exit status/copy result. Preserve existing startup logs before restart in the authorized evidence location outside the mod payload.
- Do not restart/operate the game without authorization or claim this refreshed already-loaded closures.

**Dependencies:** PLAN-001 through PLAN-006; independent verification; deployment authorization; game closed.

**Verification:** Deployment exits 0; copied Lua files and full payload match; both deployed version strings are 0.15.2; report explicitly distinguishes copy success from live reproduction.

### S8 - Capture one attributable live failure before proposing a repair

**PLAN-008**

**Target**
- **Action:** Execute live checks and capture evidence; no source/save modification.
- **File:** `/mnt/c/Users/jesu_/Zomboid/console.txt`; matching fresh `Logs/*_DebugLog.txt`.
- **Symbol:** `AutoTidyTrace` events and existing native diagnostics.
- **Location:** New process after approved deployment.

**Change**
- Record process start, game/mod versions, readiness marker, actual Tidy toggle, Disorganized state and exact interaction (manual single, all-parts, or automatic). Do not assume the original interaction from the symptom.
- Put a surviving partly used identified thread spool in a specific nested bag, needle in a separately identified bag, and a same-type control spool elsewhere; note initial identity/uses/container and worn garment state. Prefer an isolated safe single-player setup; do not edit saves to fabricate results.
- First reproduce the user's exact interaction with ordinary automation left as used. Avoid intervening movement/inventory actions until the queue drains or the trace explicitly aborts. Capture console/debug log immediately; do not overwrite logs with another launch.
- Separately test manual single/all and AutoTailoring if not already covered. Capture fallback only when its conditions naturally occur; mark unexercised branches unverified.
- For a surviving-resource failure, produce the correlated timeline: entry/bypass -> preparation/commit -> actual lifecycle -> wait/abort -> eligibility/build -> submission -> observed location. If any link is absent, state the evidence gap and identify the absent marker, not a guessed cause.
- Report cancellation/trait/full-bag exclusions separately from an uninterrupted eligible failure. Do not disable competing automation as the first experiment; if logs identify interference, a separately authorized controlled comparison can isolate it.
- Hand the captured result to the planner. No speculative follow-on fix is authorized by this plan.

**Dependencies:** PLAN-007; authorized live interaction/operator availability.

**Verification:** Fresh startup marker and at least one attempted operation are attributable to the same process; exact resource before/after state and diagnostic timeline are retained. An unresolved trace is labelled unresolved. Without live access, mark this step and AC7 blocked, not complete.

## Acceptance Criteria

### AC1 - Current failure is not replaced by an unsupported causal claim

The report and release notes distinguish user-observed failure, source-proven behavior, test-driver assumptions and unverified live causes. No speculative behavior fix is included.

**Verification:** Scope/diff/release-note inspection and PLAN-008 evidence review.

### AC2 - Entry and bypass are distinguishable

Given manual/automatic tailoring with disabled Tidy, an existing transaction, busy queue or unavailable snapshot, when the operation is attempted, logs show its entry and exact existing bypass/gate reason without changing native execution.

**Verification:** PLAN-005 assertions; live trace when exercised.

### AC3 - Exact borrowed-resource and lifecycle lineage is observable

Given two same-type spools and a distinct needle origin, when preparation and repair execute, records correlate the selected references, source, transfer commitment, actual callbacks, settlement and abort/retirement. Pending capture is never reported as committed movement.

**Verification:** Portable/native-source identity assertions and PLAN-008 capture.

### AC4 - Return prevention and actual return are distinguishable

Given an unsafe/full/missing source, API failure, trait exclusion, guard skip, return rejection or successful native return, when restoration is evaluated, logs identify the specific stage/reason and observed resulting container. Enqueue acceptance alone is not logged as success.

**Verification:** PLAN-005 decision table and terminal-observation assertions.

### AC5 - Diagnostics preserve behavior and remain bounded

Enabled, disabled and throwing diagnostic sinks, missing helper and helper-initialization errors produce identical native calls/order/returns/errors, queue/item state and safety outcomes. Lines fit 1024 characters; detail budget is at most 512 per transaction (and per standalone interval), with only the enumerated structural exemptions and one truncation notice per exhausted budget; idle polling does not spam or retain item/transaction references.

**Verification:** PLAN-005 differential, budget, sink-failure and weak-reference tests; diff inspection for unplanned timers/scans.

### AC6 - Verified patch payload is 0.15.2 and unrelated work survives

Metadata/display agree, Lua checks pass with named diagnostic assertions, deployed tree matches the approved source, and preexisting unrelated content remains. No Java/build dependency, commit, push, reset or forced game shutdown occurs.

**Verification:** Both Lua runners, deployment validation/copy comparison, baseline-relative diff and execution report.

### AC7 - Live evidence can support the next decision

Given the approved deployed patch and a fresh process, when the reported interaction is repeated, a captured timeline and exact before/after resource observations establish either the failing boundary, a supported exclusion, successful return, or a precisely named remaining evidence gap. The result is not inferred from tests or absence of exceptions.

**Verification:** PLAN-008 retained logs and operator observations; remains blocked without live access.

## Verification Strategy

- Portable: `lua tests/lua/run.lua` — syntax plus named diagnostic/behavior regressions, AC2–AC6.
- Installed-source: `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua` — source-backed lifecycle/queue characterization and diagnostic distinction, AC2–AC5; not live certification.
- Payload validation: `pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly`; version comparison, no compiled dependencies, baseline-relative diff review, AC1/AC6.
- Authorized deploy only after normal game shutdown; full payload comparison, AC6.
- New-process single-player reproduction with exact identity/container observations and paired fresh console/debug log, AC3/AC4/AC7.
- Builder report uses PLAN-001–008 statuses and actual evidence. Missing live verification remains explicit; diagnostic delivery is not a claim the gameplay defect is fixed.

## Risks and Open Questions

- Root cause and original interaction remain unresolved from present logs. Do not choose depletion, trait, cancellation, load failure or lifecycle ordering as the answer without attributable evidence.
- Native-source tests still mock Java/Kahlua scheduling, inventory APIs and source exposure; they can characterize exercised Lua branches, not certify engine callback order.
- Extra logging can perturb timing; bound and deduplicate it, and preserve the native path. If the failure disappears under tracing, report that rather than infer a fix.
- The running game blocks deployment until normal shutdown. Live capture requires an authorized operator if no game-control interface is available.
- Existing 0.15.1 origins are transient and cannot safely repair previously stranded items automatically. No persisted-data migration applies; manual relocation before a fresh attempt is the controlled remediation.
- Any concurrent version/source change conflicting with these targets requires a plan revision; preserve unrelated tracked/untracked work throughout.
- The exact local-player engine trigger of Lua `start` was not established during bytecode exploration. Capture actual lifecycle entries instead of assigning an unverified start order in tests or changing start behavior.

### Planning completion check

- Required changes are enumerated as PLAN-001–008; existing targets are source-grounded and new files/APIs are explicitly marked.
- Correlation, budget ownership, optional helper failure, lifecycle test boundary, release version and deployment/live gates are decided here, not delegated to the Builder.
- AC1–AC7 have observable evidence paths; unavailable gameplay access is an explicit verification blocker.
- No application code, deploy, commit or push was performed during planning. Only this plan artifact was created/updated.
