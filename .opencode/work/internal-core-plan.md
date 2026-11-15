# Internal Modelus Core

Revision: 1 (proposed; requires orchestrator/user approval before implementation).

## Objective

Start a small internal Lua library that reduces verified duplication and gives Modelus features a common, reliable diagnostic output mechanism. Preserve gameplay behavior and feature-specific recovery policies. This is not a separate mod or a general-purpose modding framework.

## Scope

- Create `shared/modelus-core/Tables.lua` and `shared/modelus-core/Diagnostics.lua` under `mods/modelus/common/media/lua/`.
- Adopt table-map detection in the two existing Nearby consumers.
- Adopt diagnostic output in Weight Reducer and Auto Tailoring.
- Add isolated core tests, update affected runtime fixtures, register tests, document the contracts, and synchronize release metadata.
- Validate using Lua and the existing deployment checks. Deployment is a later, separately authorized operation.

### Non-goals

- No independent package, mod ID, public third-party API, global service locator, dependency injection container, event bus, scheduler, or lifecycle manager.
- No bulk migration of all features, generic native-method wrapper, general transaction/context abstraction, or global protected event wrapper.
- No telemetry, error-report UI, persistent error history, file sink, guaranteed stack traces, debug console tooling, automatic feature disabling, or global retries.
- No changes to inventory rules, action queues, cleanup, suspension, restoration, polling intervals, saved data, Auto Loot diagnostic budgets, or Clothing Comfort transactions.
- No Java, bridges, JARs, Gradle, multiplayer, third-party-mod compatibility, commit, push, or memory sync.

## Source Evidence

Observations refer to the current working tree, not necessarily HEAD.

- Engram #3249 records the user's explicit choice: internal Modelus library, not an independent mod. Engram #3199 and #3244 record absent Kahlua `xpcall`/`next` and the existing compatibility fix. No memories required lifecycle review.
- `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua`: local `hasEntries(values)` at approximately 20–23 uses `pairs`; `Transfer.capture(player, items, rowsByItem)` at 92–104 rejects empty records; `preflight(batch)` at 106–118 rejects empty raw records.
- `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua`: identical local `hasEntries(values)` at 17–20; `Integration.rejectDrag(page)` at 73–117 uses it for stale drag-helper maps at 105–106.
- `mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua`: `_LOG_PREFIX` at 1 is `[Modelus][WeightReducer]`; local `report(level, message)` at 15–17 prints that prefix, bracketed level, and message. Catalog startup reports occur at 33–34; exclusion deduplication at 69–75; rollback/restoration diagnostics at 144–174; reconcile error output at 219. Its local `safeCall(object, method, ...)` returns status and values.
- `mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua`: local `fail(message)` at 253–258 suspends once, clears pending state, and prints the error. `protectedAction(fallback, callback)` at 260–267 handles action failures; `Auto.onPlayerUpdate(player)` at 579–582 catches update failures; `Auto.onGameStart()` at 584–588 resets suspension and pending state.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua`: local `safeCall(object, method, ...)` at 5–9 returns only a successful value or nil, unlike Weight Reducer's status-returning helper.
- `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua`: local `call(object, method, ...)` at 7–13 protects both method lookup and invocation and returns status/value. These native-access helpers are not interchangeable.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`: `withContext(transaction, callback, ...)` at 18–26 restores context before rethrow; `trackedAction` wrappers at 127 onward abort on native failure. Nearby's `withBatch` and `withMenuOrigin` likewise restore their own state before rethrow. Do not replace these with blanket exception swallowing.
- `mods/modelus/common/media/lua/client/auto-loot/AutoLootDiagnostics.lua`: local `report(reason, blocked, rec)` at 171–203 owns report budgets, interval rules, structured feature state, line truncation, and protected printing. Its diagnostics are deliberately not migrated in this slice.
- `mods/modelus/common/media/lua/shared/auto-tailoring/TailoringPolicy.lua` returns a module table; `AutoTailoring.lua` consumes it with `require "auto-tailoring/TailoringPolicy"`. Reuse this module-loading approach.
- `tests/lua/run.lua`: `syntaxFiles` at 18 onward, `suites` at 97 onward, and a `setfenv` shim at 1–15 support Lua sandboxes on newer hosts.
- `tests/lua/weight_reducer_runtime_test.lua`: `environment.require` at 49 is a stub and `environment.print` at 50 captures logs; a new dependency must be loaded explicitly in the same environment.
- `tests/lua/auto_tailoring_runtime_test.lua`: sandbox `environment`, module load at 321–323, and `reset()` at 286–293 model inventory/action behavior.
- Read-only explorer inventory found exactly four test files that execute the changed runtime modules: `nearby_loot_drag_test.lua`, `nearby_loot_vanilla_test.lua`, `weight_reducer_runtime_test.lua`, and `auto_tailoring_runtime_test.lua`. Other Nearby tests and `weight_reducer_fuel_test.lua` use independent modules/stubs and need no loader changes. `catalog_guard_test.lua:120–133` text-scans WeightReducer for forbidden bridge tokens and remains an unchanged regression consumer.
- `tests/lua/weight_reducer_runtime_test.lua` loads WeightReducer in six environments, including `missingEnv` whose require stub deliberately raises for missing catalog paths. That test must distinguish the new required Diagnostics module from the deliberately missing catalog.
- `tests/lua/auto_tailoring_runtime_test.lua:266–277` returns boolean true for unknown requires. Leaving that stub unchanged would make the new Diagnostics reference a boolean rather than the production module.
- `mods/modelus/common/media/lua/client/ModelusMainScreen.lua:17` contains `local versionText = "Modelus v0.13.1"`.
- `mods/modelus/common/mod.info:7` currently declares `modversion=0.13.1`. The main-screen `local versionText` must match.
- `deploy.ps1`: `Get-ModelusVersion` at 5–23 checks matching metadata/display; `Assert-LuaPayload` at 25–47 rejects compiled artifacts/bridge references; `-ValidateOnly` at 51–54 avoids deployment; 85–110 stage and replace the Lua tree with backup/rollback. No deploy-script change is needed.
- `README.md`: Lua commands at 40–63, optional native-source integration at 49–63, and explicit distinction between source tests and live-game verification at 55–57.
- The working tree already has uncommitted Kahlua changes in Nearby, Auto Tidy, three tests, version files, and a separate plan. Preserve them. They are not work completed by this plan.
- Environment discovery found `lua` and `pwsh`, no `lua5.1` or `luajit` executable on PATH, and installed native Lua sources at `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua`. No tests were executed while planning.

## Architectural Decisions

1. **Two small shared modules, no facade.** Require `modelus-core/Tables` or `modelus-core/Diagnostics` explicitly. Each file returns a local module table, has no event registrations, mutates no gameplay state, and creates no global namespace. This keeps dependencies visible and avoids creating a framework before there are consumers.
2. **Extract only identical contracts.** `Tables.hasEntries(values)` accepts a Lua table and implements the existing early-return `pairs` loop. Empty table returns false; any key, including a sparse numeric or object key and a false value, returns true. Invalid input remains a programmer error; do not silently treat nil as empty. Do not use `next` or length-based map detection.
3. **Diagnostic output is infrastructure, not recovery policy.** Add exactly `Diagnostics.log(component, level, message) -> boolean`. Valid component is a nonempty string matching `^[%w_-]+$`; valid levels are `INFO`, `WARN`, `ERROR`. Invalid component/level returns false without printing. The component identifies the reporting subsystem, not a proven root cause. Reserve `Core` for explicitly core-owned reports; feature failures use their feature name. Do not automatically relabel a feature's native/API failure as a core defect.
4. **Bounded, nonthrowing logging.** Valid calls emit `[Modelus][<component>] [<level>] <message>`. Convert arbitrary messages with protected `tostring`; use `<unprintable>` if conversion fails. Replace CR and LF with spaces and truncate the complete line to at most 1024 bytes. Use protected printing with exactly one string argument; resolve `print` from the module environment at call time rather than caching the sink. Return true only if printing completed, otherwise false. Missing/throwing `print` must not recurse, rethrow, or mutate feature state. Do not promise a traceback or add fallback file I/O. No timers, deduplication, or buffers in the core.
5. **Preserve control flow, consciously standardize only one log prefix.** Weight Reducer's existing normal diagnostic strings remain byte-identical for messages within the line limit. Auto Tailoring switches from `[Modelus] auto-tailoring suspended after error: ...` to the shared `[Modelus][AutoTailoring] [ERROR] ...` format with the original error as its message. Its suspension, pending cleanup, once-per-suspension reporting, fallback values, and reset behavior stay unchanged. Other feature logs remain unchanged.
6. **Kahlua-compatible subset.** Runtime modules may use existing Lua 5.1-compatible primitives such as `pairs`, `type`, `pcall`, `tostring`, `string`, and `print`. Do not depend on `next`, `xpcall`, `table.unpack`, `table.pack`, `debug`, `io`, `os`, or `package`. Do not install global polyfills. Tests load real core modules inside restricted environments so a modern host cannot accidentally supply missing APIs.
7. **No data migration.** The slice adds no saved state and changes no persisted-data contract, so neither SQL remediation nor save rewriting is applicable.
8. **Release as 0.14.0.** This is a new internal development capability, not an additional Kahlua hotfix. Bump the minor version from the observed 0.13.1, keep both version locations synchronized, and leave `versionMin=42.0.0` unchanged. If another approved release changes the baseline before execution, stop the metadata step for a bounded plan revision rather than choosing a version independently.

## Implementation Steps

### S1 - Create map inspection utility

**PLAN-001**
- **Action:** Create.
- **Target / File:** `mods/modelus/common/media/lua/shared/modelus-core/Tables.lua`.
- **Symbol:** New local module table `Tables`; `Tables.hasEntries(values)`.
- **Location:** New file.
- **Change:** Implement decision 2 exactly; return the module table. No nil fallback, globals, events, native APIs, or other table helpers.
- **Dependencies:** None.
- **Verification:** PLAN-003's empty, sparse, object-keyed, false-value, and invalid-input cases; no mutation of input.

### S2 - Create shared diagnostic sink

**PLAN-002**
- **Action:** Create.
- **Target / File:** `mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua`.
- **Symbol:** New local module table `Diagnostics`; `Diagnostics.log(component, level, message)`.
- **Location:** New file.
- **Change:** Implement decisions 3–4 exactly. Keep sanitization/string conversion private. Return one boolean; export no recovery, reset, configuration, native-call, or event API.
- **Dependencies:** None.
- **Verification:** PLAN-003 checks exact formatting, validation, length, conversion failures, print failures, and absence of feature-state side effects.

### S3 - Test core contracts in a restricted runtime

**PLAN-003**
- **Action:** Create.
- **Target / File:** `tests/lua/modelus_core_test.lua`.
- **Symbol:** New isolated module loader and table/diagnostic contract cases.
- **Location:** New suite, following existing `loadfile`/`setfenv`/assertion conventions.
- **Change:**
  - Load both production modules in fresh environments containing only the permitted primitives and a captured `print`; do not inherit `_G`. Missing `next`, `xpcall`, `debug`, `table.unpack`, `table.pack`, `io`, `os`, and `package` must actually resolve nil.
  - Assert table results for `{}`, a sparse index, string key with false value, and an object key; assert no input changes. Calling with nil/non-table must fail under `pcall`.
  - Assert all three levels, `Core` versus `AutoTailoring` attribution, exact WeightReducer-style formatting, nil/boolean/number messages, and return value exactly true on successful output.
  - Assert empty/invalid component and unknown level return false without output. Assert multiline messages produce one line and oversized output is at most 1024 bytes.
  - Use a failing `__tostring` object and assert `<unprintable>` is logged successfully.
  - Test missing and throwing `print`: no escaped error, exactly false, at most one attempted print, no recursive reporting.
  - Assert loading/reloading and logging create no environment globals, register no events, and modify no dummy feature state. Do not claim these doubles certify all Kahlua bindings.
- **Dependencies:** PLAN-001, PLAN-002.
- **Verification:** New suite succeeds through the runner; temporarily removing a required module dependency or using a forbidden missing API makes the suite fail rather than inherit host behavior.

### S4 - Adopt shared map inspection in Nearby transfers

**PLAN-004**
- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua`.
- **Symbol:** Module dependencies; local `hasEntries`; `Transfer.capture`; local `preflight`.
- **Location:** Header and approximately 20–23, 92–118.
- **Change:** Require `modelus-core/Tables` into a local reference, remove the duplicate helper, and replace its two call sites with `Tables.hasEntries`. Preserve all guards, return values, scope unwinding, varargs, native rethrows, and the existing Kahlua fix.
- **Dependencies:** PLAN-001.
- **Verification:** Empty capture still returns nil; populated capture/preflight still reach existing transfer behavior with `next`/`xpcall` absent; relevant Nearby suites remain unchanged in their gameplay assertions.

### S5 - Adopt shared map inspection in drag rejection

**PLAN-005**
- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua`.
- **Symbol:** Module dependencies; local `hasEntries`; `Integration.rejectDrag(page)`.
- **Location:** Header, approximately 17–20 and 104–109.
- **Change:** Require `modelus-core/Tables`, remove the duplicate helper, and use it for the two stale-helper map checks. Preserve type guards, cleanup/reset conditions, reentrancy flags, drag consumption, and all UI/native wrapper behavior.
- **Dependencies:** PLAN-001.
- **Verification:** Sparse stale `items` and `itemNotOK` maps trigger the same native/helper reset behavior; repeated release still creates no transfer or walking action.

### S6 - Route Weight Reducer diagnostics through the core

**PLAN-006**
- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua`.
- **Symbol:** Module dependencies; `_LOG_PREFIX`; local `report(level, message)`.
- **Location:** Approximately 1–17.
- **Change:** Require `modelus-core/Diagnostics`; keep the local `report` adapter and delegate to `Diagnostics.log("WeightReducer", level, message)`. Remove only the now-unused local prefix. Preserve every report call, exclusion deduplication, multiplier, catalog load/fallback, lifecycle event, native-call helper, tracking snapshot, and rollback decision.
- **Dependencies:** PLAN-002.
- **Verification:** Existing startup and restoration log expectations stay byte-identical for ordinary strings. A failing output sink does not interrupt initialization, reconciliation, or restoration.

### S7 - Route Auto Tailoring failure diagnostics through the core

**PLAN-007**
- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua`.
- **Symbol:** Module dependencies; local `fail(message)`.
- **Location:** Header and approximately 253–258.
- **Change:** Require `modelus-core/Diagnostics`; replace only the direct print with `Diagnostics.log("AutoTailoring", "ERROR", message)`. Pass the raw error without concatenating or calling `tostring` outside the logger. Preserve the existing early return when suspended, assignment order, pending cleanup, native action protection/fallbacks, and `onGameStart` reset.
- **Dependencies:** PLAN-002.
- **Verification:** An update/action exception still suspends only Auto Tailoring and clears pending state; one error is logged until reset. An unprintable error or throwing sink cannot interrupt that cleanup or alter another feature.

### S8A - Load the real table utility in portable Nearby fixtures

**PLAN-008A**
- **Action:** Modify.
- **Target / File:** `tests/lua/nearby_loot_drag_test.lua`.
- **Symbol:** `env.require`, `env2.require`; capture and drag regressions.
- **Location:** `env` at 45–73 with require at 67; `env2` at 351–418 with require at 411; runtime loads at 74–76 and 419–422.
- **Change:** Add explicit `modelus-core/Tables` branches that load the new production file with `loadfile`/`setfenv` in their respective environment and return its module table. Cache within each environment only; preserve existing nil stubs for other dependencies and existing `_G` fallback filters for absent APIs. Keep empty/populated capture and stale sparse-map cleanup assertions. Keep exact original-error rethrow tests at 122–149 and 312–325. Do not replace Tables with a fake or change host package paths.
- **Dependencies:** PLAN-003, PLAN-004, PLAN-005.
- **Verification:** Both fixtures execute actual `Tables.hasEntries` with `next` and `xpcall` nil; original error identity and scope-unwind assertions still succeed.

### S8B - Load the real table utility in native-source fixtures

**PLAN-008B**
- **Action:** Modify.
- **Target / File:** `tests/lua/nearby_loot_vanilla_test.lua`.
- **Symbol:** `featureEnv.require`, `buttonEnv.require`, `nativeAdapterEnvironment.require`.
- **Location:** Requires at approximately 293, 437, and 535; runtime loads at 321–323, 452–454, and 680–688.
- **Change:** Add real `modelus-core/Tables` loading in each listed environment, cached per environment, using `loadfile`/`setfenv`. Preserve existing other-dependency nil stubs and missing-global filters. Both runtime files in `nativeAdapterEnvironment` share that environment's returned module; other environments remain isolated. Do not edit native fixture environments that do not load a changed feature file. Preserve native merge tokens, queue decoration, item identities, and source/destination assertions.
- **Dependencies:** PLAN-003, PLAN-004, PLAN-005.
- **Verification:** With `MODELUS_VANILLA_LUA_DIR` set, all three environments load actual Tables and native-source integration executes rather than skips. No regression in queue/merge/drag assertions.

### S8C - Exercise production diagnostics across Weight Reducer fixture variants

**PLAN-008C**
- **Action:** Modify.
- **Target / File:** `tests/lua/weight_reducer_runtime_test.lua`.
- **Symbol:** Require handlers in `environment`, `loadEnv`, `emptyEnv`, `missingEnv`, `badMultiplierEnv`, `failedEnv`; log assertions.
- **Location:** Main require at 49 and replacements at 132–139; other fixture requires around 337, 436, 444, 451, and 472; existing log assertions at 442 and 457–463.
- **Change:**
  - Give every listed require handler an explicit branch returning the real Diagnostics module loaded by `loadfile`/`setfenv` in that fixture's own environment. Include the temporary main-environment require replacement simulating unavailable fuel support. Cache per environment only and keep each fixture's print capture as the sink.
  - In `missingEnv`, resolve Diagnostics normally before applying its existing deliberate missing-catalog exception. Do not add optional/fallback production core loading merely to accommodate this stub.
  - Preserve fuel-module-only fixture stubs, catalog success/failure paths, single-string print capture, existing exclusion deduplication and no-false-success checks.
  - Add exact `[Modelus][WeightReducer] [INFO] Loaded catalog entries: 272` startup assertion. Trigger the existing restore failure and require its ERROR prefix and retained snapshot. Add a case using a throwing print sink, then apply and restore an existing eligible ordinary-item fixture; assert expected weights and tracked-snapshot lifecycle still hold. Restore the sink before subsequent assertions.
- **Dependencies:** PLAN-003, PLAN-006.
- **Verification:** All six WeightReducer environments initialize using actual Diagnostics; deliberately missing catalogs still disable reduction rather than aborting on the new dependency. Existing rollback, fuel, and lifecycle assertions and new sink-failure cases succeed.

### S8D - Prove diagnostic failures do not alter Auto Tailoring recovery

**PLAN-008D**
- **Action:** Modify.
- **Target / File:** `tests/lua/auto_tailoring_runtime_test.lua`.
- **Symbol:** `environment.require`, `environment.print`; new failure cases exercising `auto.onPlayerUpdate` and native-action protection.
- **Location:** Environment at 220–284, print at 265, require at 266–277, runtime load at 321–323, normal repair completion around 368, final suite return at 471.
- **Change:**
  - Resolve `modelus-core/Diagnostics` to the real module via `loadfile`/`setfenv` in the feature fixture environment, cached locally. Preserve the existing TailoringPolicy loader and native-dependency true stubs.
  - Capture log strings instead of dropping them. Start each new case with `auto.onGameStart()`.
  - For deterministic update failure, pass `auto.onPlayerUpdate` a test player table whose `getPlayerNum` throws a unique string with `error(marker, 0)`; this fails inside the existing protected update before polling or inventory checks. Seed `auto.pending` with a sentinel first. Assert suspension, cleared pending, one exact `[Modelus][AutoTailoring] [ERROR] <marker>` line, and no repeated line until reset. Reset and repeat to prove a new failure may report.
  - Repeat with `getPlayerNum` throwing a table whose `__tostring` raises; assert `<unprintable>` output and unchanged cleanup. Repeat with a throwing print sink; assert no escaped error and unchanged suspension/cleanup. Unrelated sentinel state remains unchanged.
  - Retain a reference to a queued repair action from an existing successful repair setup. After resetting suspension, temporarily replace the fixture base `ISRepairClothing.stop` with a function throwing a unique marker and invoke the retained derived action's `stop()`. Assert no escaped error, nil fallback, suspension, cleared pending, and one feature-attributed diagnostic. Restore the base method and call `auto.onGameStart()` before continuing normal cases.
  - Keep existing normal repair, cancellation, material consumption, and pending-state assertions. Do not expose private production classes/functions for testing.
- **Dependencies:** PLAN-003, PLAN-007.
- **Verification:** Update and derived-action error boundaries retain their prior behavior independently of sink/message failure; normal suite behavior still succeeds after fixture restoration.

### S9 - Register syntax and contract coverage

**PLAN-009**
- **Action:** Modify.
- **Target / File:** `tests/lua/run.lua`.
- **Symbol:** `syntaxFiles`; `suites`.
- **Location:** Approximately 18–84 and 97–127.
- **Change:** Add both new production files and `tests/lua/modelus_core_test.lua` to `syntaxFiles`; add the core suite once to `suites`, before feature runtime suites. Preserve the runner's `setfenv` compatibility shim and native-source skip/fail policy.
- **Dependencies:** PLAN-003, PLAN-008A, PLAN-008B, PLAN-008C, PLAN-008D.
- **Verification:** Runner output includes syntax checks for all three additions and executes the core suite once. A core contract assertion failure produces a failing run.

### S10 - Document the internal library and error ownership

**PLAN-010**
- **Action:** Modify.
- **Target / File:** `README.md`.
- **Symbol:** Layout, new internal core section, Tests.
- **Location:** Layout at 5–12 and testing guidance at 40–63.
- **Change:** Document the two require paths, exact signatures/return contracts, a short usage example, `Core` versus feature attribution, 1024-byte single-line output, failure-return semantics, and feature ownership of recovery/deduplication. State this is internal, only pilots are migrated, logs are not root-cause classification, stack traces are not guaranteed, and no global catch-all is installed. Document restricted-runtime coverage and the continued need for live B42 testing.
- **Dependencies:** PLAN-001 through PLAN-007, PLAN-008A through PLAN-008D, PLAN-009.
- **Verification:** Documentation examples match actual exported functions; no independent-mod installation or Java tooling is introduced.

### S11 - Update release metadata

**PLAN-011**
- **Action:** Modify.
- **Target / File:** `mods/modelus/common/mod.info`.
- **Symbol:** `modversion`.
- **Location:** Approximately line 7.
- **Change:** Set `modversion=0.14.0`; preserve all other metadata.
- **Dependencies:** PLAN-008A through PLAN-008D, PLAN-009.
- **Verification:** Metadata declares one valid 0.14.0 version and matches PLAN-012.

### S12 - Synchronize the displayed release

**PLAN-012**
- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol:** Existing `local versionText`.
- **Location:** Approximately line 17 inside the existing `MainScreen.render` override.
- **Change:** Set the existing display literal to `Modelus v0.14.0`; do not change screen behavior.
- **Dependencies:** PLAN-011.
- **Verification:** `pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly` validates the matching version without deploying.

## Acceptance Criteria

### AC1 - Internal and Lua-only structure

- Assertion: Both core files exist under the existing mod's shared Lua tree, return module tables, and export only their planned public functions. No separate mod metadata, compiled artifacts, global polyfills, engine events, new build dependencies, or persisted state are introduced.
- **Verification:** Core suite environment assertions, source/diff inspection, deployment validation.

### AC2 - Kahlua-safe map behavior

- **Given:** The core and Nearby sandbox have no `next` or `xpcall`.
- **When:** Empty and sparse/object-keyed/false-valued maps are inspected and existing Nearby capture/drag operations run.
- **Then:** Map existence checks match the old helper; empty capture is refused; populated/stale maps preserve the existing transfer and cleanup decisions.
- **Verification:** Core cases and existing Nearby portable/native-source regressions.

### AC3 - Reliable, attributable diagnostics

- **Given:** Valid `Core`, `WeightReducer`, and `AutoTailoring` reports at each supported level.
- **When:** Logging succeeds, messages contain newlines/oversized content, conversion throws, or the print sink is missing/throws.
- **Then:** Successful output has the specified component/severity, one line of at most 1024 bytes, and true status; unprintable messages use the fallback. Sink failure returns false without escaping or recursion; invalid labels produce no output.
- **Verification:** Isolated core suite with exact assertions.

### AC4 - Feature recovery remains feature-owned

- **Given:** A Weight Reducer restoration failure or Auto Tailoring update/action exception.
- **When:** Existing error paths execute with a normal or failing log sink.
- **Then:** Weight Reducer retains failed-restore snapshots; Auto Tailoring suspends once and clears pending state until reset. No core/global suspension, retry, swallowed native rethrow, inventory-policy change, or unrelated-feature mutation is introduced.
- **Verification:** Extended runtime cases, existing full regression suite, focused diff inspection.

### AC5 - Core dependencies are tested, not replaced with doubles

- Assertion: Every existing test fixture that loads a changed runtime file resolves the new dependency to the actual production module in that fixture's own environment; host-only APIs and module caches do not satisfy it.
- **Verification:** Fixture inventory inspection, restricted core environment, all affected runtime/native-source suites executed through `tests/lua/run.lua`.

### AC6 - Release and deployment gate

- **Given:** Approved implementation and successful independent automated verification.
- **When:** Metadata validation runs and, only with separate orchestrator authorization, deployment runs.
- **Then:** Both version locations are 0.14.0; validation does not deploy; actual deployment copies the Lua payload without compilation and reports destination, copied status, version, and the core change summary. Deployment and live-game checks are not claimed before execution.
- **Verification:** Existing deployment regression script, `-ValidateOnly` output, separately authorized deploy output, live smoke-test record.

## Verification Strategy

1. Record the starting dirty-tree delta; preserve the already-present Kahlua work. Build/test execution belongs to the authorized implementer, not this planning session.
2. From the repository root run `lua tests/lua/run.lua`. Require all syntax checks, the new core suite, and all portable suites to succeed (AC1–AC5).
3. Run `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`; required installed-source suites must execute rather than skip (AC2, AC4, AC5). Record the game-source version and any external failure explicitly.
4. Run `pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly` and `pwsh -NoProfile -File tests/deploy_validation_test.ps1` (AC1, AC6).
5. Independent verifier checks every PLAN identifier, exported contract, baseline delta, and acceptance criterion. Passing host tests alone do not certify Kahlua or live event delivery.
6. Only after that verification and explicit orchestrator authorization, use existing `pwsh ./deploy.ps1` without editing the script. Record whether copying succeeded, destination, 0.14.0, and a brief change summary. Do not commit, push, sync memory files, or deploy as a side effect of tests.
7. Restart B42 in single player with Modelus enabled. Record game version, mod version, `isClient()` and `isServer()`; check startup WeightReducer logs, an eligible ordinary item's reduction and restoration on leaving inventory, one normal Auto Tailoring repair, and Nearby empty/nonempty capture plus a rejected drop onto the Nearby square with no native transfer/walk. In the existing debug console, explicitly require both new modules, check `Tables.hasEntries({ probe = false }) == true`, and emit distinguishable `Core` and `AutoTailoring` diagnostic probes. Do not install permanent test hooks. Record outcomes and item identity/weights; leave unexecuted cases unverified (AC1–AC4, AC6).
8. Final acceptance follows the live record. If game access is unavailable, automated implementation may be ready but live verification remains incomplete; never invent successful deployment or game results.

## Risks and Open Questions

- No unresolved product decision blocks this deliberately limited proposal: internal ownership is already explicit. Approval must cover the slice as a whole; full-repository adoption, error UI, structured history, and automatic recovery are not implicitly promised.
- A larger desired definition of “centralize” would require a revised scope, not silent migration of every feature by the builder.
- Modern Lua can mask Kahlua incompatibilities. The restricted sandbox is required, but it is not equivalent to running the game.
- Uncommitted Kahlua fixes overlap Nearby/version/test targets. Establish their approval status with the orchestrator before implementation; preserve them and do not merge their verification/ownership into this task.
- Feature errors can originate in native code or shared helpers. Component attribution identifies context, not fault ownership. Do not claim automatic root-cause classification.
- Bounded output intentionally truncates very long diagnostic lines; Auto Tailoring's output prefix intentionally changes, while gameplay/error-control contracts do not.
- If `print` is unavailable, no console logger can guarantee delivery. Returning false without recursion is the explicit contract.
- The optional native source suite and live game remain external verification dependencies. No Java-only validation is required for this slice.
