# Complete internal core migration

Revision: 1 — proposed; not approved for implementation or deployment.

## Objective

Finish migrating the genuinely common mechanisms in the active Modelus Lua tree into its internal library. Make future features reuse those mechanisms without importing another feature's policy, state machine, diagnostics recorder, persistence format, or recovery decisions. Preserve gameplay, native callback contracts, and the concurrent Auto Tidy diagnostic investigation.

This is a migration of common infrastructure, not a rewrite of every feature into a framework. “Complete” means every active module has an explicit disposition and every identified equivalent mechanism has an adoption step; it does not mean every algorithm must use a generic abstraction.

## Scope

- Extend existing `Diagnostics` with a raw sink and debug-gated output.
- Add five returned-table core modules: `Varargs`, `Numbers`, `Lists`, `ItemSelection`, and `Inventory`.
- Adopt these mechanisms at all equivalent sites identified below, including all existing runtime log sinks.
- Retain the old item-identification path/global as a thin compatibility adapter.
- Add missing Lua execution coverage before migrating previously untested consumers; update existing isolated dependency loaders.
- Document ownership boundaries and synchronize one final patch release in the current `0.15.x` series.
- Provide staged source verification and a separately authorized deployment/live-validation gate.

### Non-goals

- No independent library mod, public third-party API, global service locator, scheduler, event bus, lifecycle manager, persistence/configuration framework, generic native-call wrapper, generic transaction manager, or global exception handler.
- No feature-policy relocation: selection ranking, food/fluid safety, allowlists, resource reservation, native action construction, equipment restoration, item mutation, loot rates, comfort masking, and hotbar rules remain feature-owned.
- No changes to saved keys, serialized values, polling intervals, event sets, native method installation order, automatic retries, suspension behavior, or action queue ordering.
- No changes to `AutoTidyDiagnostics.lua`, its diagnostic schema/correlation/budgets, or the diagnosis/fix of the reported tailoring return issue.
- No generated catalog changes, translation changes, Java/bridges/JAR/Gradle dependencies, multiplayer, unrelated cleanup, commit, push, memory sync, or deployment authorization.

## Source Evidence

Evidence is from the working tree on 2026-11-15, including uncommitted work, not only HEAD. Line numbers are observations; symbols are authoritative.

1. The active tree contains 50 `.lua` files under `mods/modelus/common/media/lua/`; `client/auto-cook/` contains no Lua implementation. All 50 appear in the disposition table below.
2. `shared/modelus-core/Tables.lua:3` exports `Tables.hasEntries(values)` using `pairs`; nil/non-table is an error. Existing consumers are `NearbyLootTransfer.lua:20` and `NearbyLootInventoryPage.lua:17`.
3. `shared/modelus-core/Diagnostics.lua:9–22` exports `Diagnostics.log(component, level, message) -> boolean`. It validates component/level, protects `tostring`, replaces CR/LF, bounds the complete line to 1024 bytes, and resolves/protects `print` at call time. Existing users are Weight Reducer, Auto Tailoring, and the concurrent optional Auto Tidy recorder.
4. Six equivalent tagged-vararg definitions exist in `AutoLootSources.lua:9–14`, `AutoTidyRuntime.lua:27–30`, `NearbyLootTransfer.lua:15–18`, `NearbyLootPane.lua:7–11`, `NearbyLootInventoryPage.lua:12–15`, and `WeightReducerFuel.lua:2–6`. Weight Reducer's `safeCall` is different: `{...}` without an `n` field, with unpacking inside its protected invocation.
5. `AutoTidyRuntime.withContext`, `trackedAction`, queue hooks, Nearby `withBatch`/`withMenuOrigin` and UI wrappers, Auto Loot's native-call helper, and the fuel wrapper preserve multiple returns, explicit nils, and native errors. Installed `ISTimedActionQueue.add` returns one result; `addAfter` can return two. They must not be normalized.
6. Equivalent finite-number predicates exist in `AutoDrink.lua:91–93`, `ClothingComfort.lua:13–15`, `ConsolidationPolicy.lua:5–7`, and `AutoLootSources.lua:100–103`. `TailoringPolicy.lua:5–11` adds a nonnegative constraint. Auto Loot's `validCount` and Nearby's size validation require a nonnegative integer. `AmmoConverter.numberFromJava` is coercion, not the same predicate.
7. `ChangeBandagePolicy.listValues:3–12` supports native `size/get` lists then Lua arrays. `AutoTidyRuntime.listValues:111–117` supports native lists only. Both append in index order and propagate native list errors. `ChangeBandage.listContains:10–18` uses native-list scan then array scan; `ChangeBandageAction.containsIdentity:7–12` instead prefers native `contains`, then arrays only. `AutoTidyOrigins.listContains:30–46` protects the native `contains` call, returns immediately on any successful result (`result == true`, including false), and falls back only after failure. These dispatch differences are real.
8. `ItemIdentification.lua:3–14` and `AutoLoot.lua:289–295` contain the same distinct-append loop and “at most one selected item” adapter. Their row handling differs: a row without `items` is ignored by selected-item resolution but rejected by Auto Loot context matching. Do not merge the row algorithms.
9. `shared/item-identification/ItemIdentification.lua:35–71` contains feature-neutral `getSelectedItem()` and `getEquippedItem()`. Only Auto Loot consumes the former; the latter currently has no caller but remains an existing contract. Selection reads player-zero inventory UI; equipped means the primary hand returned through `getPlayer()`, not all equipped items. Existing Auto Loot fixtures substitute the global rather than loading the real implementation.
10. `AutoEat.collectFoodItems:241–269` and `AutoDrink.collectDrinkItems:191–221` have the same native-reading and method-based recursive mechanism: protect `getItems`, protect assignment of `size` into a zero default, protect each `get`, visit before descending, protect `IsInventoryContainer` and `getInventory`, and skip failed reads. They have no visited sets. Their candidate filters differ and must stay local.
11. `AutoConsolidate.collectFromContainer:25–52` and `AutoTailoring.collectFromContainer:61–75` use raw native reads, class-based descent, container/item identity visited sets, and depth-first traversal. Consolidation processes an item **after** its children; tailoring records it **before** its children, with root-item depth zero. Exceptions currently reach each feature's existing suspension boundary.
12. Remaining traversal algorithms are not equivalent: Weight Reducer protects `getItems` but **does not individually protect `size/get`**, tracks containers only, and performs eligibility/mutation during traversal; Change Bandage scans roots and one child level; Auto Loot validates five ownership/membership conditions and emits diagnostic evidence; Auto Eat Cans uses catalog-specific class descent, searches and early returns. These remain local.
13. Native helpers differ in lookup guards, return counts, missing-method behavior and failure recording. Weight Reducer returns the `pcall` tuple; Nearby returns status/first result and sometimes only false; Auto Loot preserves the whole tuple with `currentScan` failure classification; Origins returns a value with three trace cases; the Auto Tidy recorder has its own no-argument silent getter. No interchangeable native wrapper exists.
14. There are 77 direct `print(...)` sites in 20 non-core files, plus `AutoLootDiagnostics.report`'s `pcall(print, line)`. Ten files have debug-gated helpers; Auto Eat/Drink explicitly stringify their helper argument, while the others normally receive already-built strings. Log prefixes are not uniform and must not be normalized.
15. `AutoLootDiagnostics.lua:4–6,171–215` owns the `[Modelus][AutoLoot][diag]` format, complete-line limit 2048, report/blocked limits 20/4, interval 120, heartbeat 600, snapshots and reset. The sink alone is infrastructure.
16. Concurrent `AutoTidyDiagnostics.lua` optionally consumes `.log`; it owns weak identity maps, transaction correlation, its own serializer/line bound, the 512-event budget, and fail-open fallback. Its no-op trace contract is duplicated across the same feature family; that contract is **not** general core functionality.
17. Persistence is not interchangeable: Auto Loot uses protected access and serialized `modelusAutoLootAllowlist`; Auto Tidy stores default-on `modelusAutoTidyEnabled`, optionally transmits, emits a trace and aborts on disable; Free Hotwiring stores/removes `modelusFreeHotwiringTempBurglar` around trait/XP effects. No save schema changes are required.
18. Event registration/reset contracts differ: guarded versus unguarded registration, one-time native wrappers, pending-job cleanup, comfort restoration, reducer death cleanup, and trait cleanup. Registration remains in the current files, in its current order.
19. Existing `tests/lua/run.lua` has explicit `syntaxFiles`/`suites` and a modern-host `setfenv` shim. Fixtures sandbox native APIs and commonly stub unknown `require` calls with nil/true. A newly required core table must be returned explicitly in **each** environment. Diagnostics must execute in the same environment as its consumer's captured/throwing `print`.
20. `tests/lua/modelus_core_test.lua` deliberately omits many globals. Installed-runtime evidence in the prior Kahlua plan confirms `select`, global `unpack`, `math`, `ipairs`, `setmetatable`, and ordinary table operations are available, while `next`, `xpcall`, `table.pack`, `table.unpack`, `debug`, `io`, `os`, and `package` are unavailable. Extending a test's explicit allowlist with verified available globals does not justify adding unavailable APIs.
21. Lua 5.5.1 and PowerShell are available; Lua 5.1/LuaJIT executables are not. Installed vanilla sources exist at `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua`. Host parsing and restricted environments are not a real Kahlua parser or live game.
22. `java/build.gradle` labels that tree legacy/inactive. Legacy AmmoCounter text checks and Auto Loot parser tests are not an approved build path. Required behavioral checks must run in Lua; do not claim a text scan is equivalent to the legacy target parser.
23. `deploy.ps1` already deploys Lua directly and provides `-ValidateOnly`, metadata synchronization checks, payload guards, staging/backup/rollback. `tests/deploy_validation_test.ps1` tests those guards. Neither file needs modification.
24. `mod.info` and `ModelusMainScreen.lua` were observed synchronized at `0.15.2`, **while concurrent work was changing them**. This is an observation, not the release target. Engram #3288 records the explicit `0.15.x` constraint.

### Active-file disposition

Paths in this table are relative to `mods/modelus/common/media/lua/`. “Keep” is a deliberate ownership decision, not deferred implementation.

| Files | Core adoption / retained ownership |
| --- | --- |
| `shared/modelus-core/Tables.lua` | Keep existing contract; no source change. |
| `shared/modelus-core/Diagnostics.lua` | Add raw/debug output; preserve `.log`. |
| `shared/item-identification/ItemIdentification.lua` | Compatibility-only adapter to new ItemSelection. |
| `shared/auto-consolidate/ConsolidationPolicy.lua`; `shared/auto-tailoring/TailoringPolicy.lua` | Adopt finite predicate; keep all policy. |
| `shared/change-bandage/ChangeBandagePolicy.lua` | Adopt list copy; keep depth, material, ordering and injury policy. |
| `shared/auto-loot/AutoLootPolicy.lua`; `shared/auto-tidy/AutoTidyPolicy.lua`; `shared/dual-back/DualBackPolicy.lua`; `shared/dual-back/DualBackLocations.lua` | Keep, no extraction. |
| `shared/auto-eat/CannedFoodCatalog.lua`; `shared/ammo-converter/AmmoConverterCatalog.generated.lua`; `shared/weight-reducer/WeightReducerCatalog.generated.lua` | Keep data/source-of-truth contracts, no edits. |
| `shared/weight-reducer/WeightReducer.lua` | Already uses Diagnostics; adopt only shared unpack alias without changing untagged argument-length behavior. Keep native calls, eligibility, traversal, tracking and restoration. |
| `shared/ModelusBootstrap.lua`; `client/ModelusMainScreen.lua` | Raw log sink; keep banner/render ownership. Main screen also receives final version. |
| `client/auto-eat/AutoEat.lua`; `client/auto-drink/AutoDrink.lua` | Shared guarded traversal/debug output; Drink also finite predicate. Keep selection, native callbacks and safety. |
| `client/auto-eat/AutoEatCans.lua` | Keep, no extraction. |
| `client/auto-consolidate/AutoConsolidate.lua`; `client/auto-tailoring/AutoTailoring.lua` | Shared distinct traversal with different visit order; keep recovery, jobs and action classes. Consolidation raw error sink; tailoring already uses `.log`. |
| `client/auto-loot/AutoLoot.lua` | Local ItemSelection dependency, distinct append, raw output; keep strict context-row logic, persistence, validation and queueing. |
| `client/auto-loot/AutoLootSources.lua` | Varargs, finite/count predicates, raw warnings; keep native-call classification, scans and validation. |
| `client/auto-loot/AutoLootDiagnostics.lua` | Raw sink only; recorder remains local. |
| `client/auto-tidy/AutoTidyRuntime.lua` | Varargs and guarded dispatch to common list copy; keep transactions, queue hooks, abort/finalize/rethrow and trace. |
| `client/auto-tidy/AutoTidyOrigins.lua` | List scan primitives and finite predicate only; keep fallback dispatch, trace events, geometry and accessibility. |
| `client/auto-tidy/AutoTidy.lua` | Raw warning sink only; keep settings, installation and lifecycle. |
| `client/auto-tidy/AutoTidyActions.lua`; `client/auto-tidy/AutoTidyAdapters.lua`; `client/auto-tidy/AutoTidyDiagnostics.lua` | Keep, no planned edits. Preserve concurrent diagnostic work. |
| `client/nearby-loot/NearbyLootTransfer.lua`; `client/nearby-loot/NearbyLootPane.lua`; `client/nearby-loot/NearbyLootInventoryPage.lua` | Varargs; page also raw warning sink. Keep scopes, error identity, drawing return tuples, drag semantics and Tables usage. |
| `client/nearby-loot/NearbyLootModel.lua` | Common count predicate only; keep native helper and row validation. |
| `client/nearby-loot/NearbyLoot.lua` | Keep, no edits. |
| `client/weight-reducer/WeightReducerFuel.lua` | Varargs only; keep original-weight compensation. |
| `client/change-bandage/ChangeBandage.lua`; `client/change-bandage/ChangeBandageAction.lua` | Common list scans with original dispatch retained; keep native medical action guards. |
| `client/clothing-comfort/ClothingComfort.lua` | Finite predicate and raw diagnostic sink; keep entire snapshot/restore transaction and lifecycle. |
| `client/ammo-converter/AmmoConverter.lua` | Raw sink only; keep conversion and dedicated DEBUG_AMMO_CONVERTER gate. |
| `client/ammo-counter/AmmoCounter.lua`; `client/auto-reload/AutoReload.lua`; `client/better-condition/BetterCondition.lua`; `client/casual-reloading/CasualReloading.lua`; `client/free-hotwiring/FreeHotwiring.lua` | Shared debug output only; keep HUD, reload, equip, traits, persistence and events. |
| `client/dual-back/DualBackModels.lua` | Raw sink only; keep model registration. |
| `client/dual-back/DualBack.lua` | Keep, no edits. |
| `server/ammo-loot-drop/AmmoLootDrop.lua`; `server/ammo-loot-drop-box/AmmoLootDropBox.lua`; `server/ammo-loot-drop-carton/AmmoLootDropCarton.lua` | Shared debug/raw sink only. Rates, lists, injection, `_applied`, event and native Parse stay local. |

## Architectural Decisions

### D1 — Explicit leaf modules, not a framework

New modules live in `shared/modelus-core/`, return local tables, and introduce no globals, events, player caches, timers or persisted state. Consumers require their actual dependencies. `ItemSelection` and `Inventory` may access game APIs **when called**, not at import. Core must not require feature modules. Core ownership does not imply the function is pure: list append and traversal visitors have explicit, bounded caller-requested effects.

### D2 — One sink, existing output formats

Add `Diagnostics.writeLine(message, maxBytes) -> boolean`. Omitted limit means 1024; explicit limit must be an integer from 1 through 2048, otherwise return false without converting/printing. Protect string conversion, replace CR/LF with spaces, truncate the entire line, resolve/protect the sink at call time, make exactly one string-argument print attempt, return false on missing/throwing sink. No prefix is added.

Keep `.log` validation/format/1024 behavior and delegate final emission to `writeLine`. Add `Diagnostics.debug(component, message) -> boolean`: same component validation; protected `getDebug` evaluation; absent/non-function/throwing/false gate returns false without converting the message or printing; a truthy successful gate emits `[Modelus][<component>] <message>` through `writeLine`. No `[DEBUG]` token is inserted.

Private feature `logDebug` adapters keep their names/call sites but delegate to `.debug`. Existing supported messages remain byte-identical. Deliberate diagnostic-only differences are bounded/single-line output and fail-open behavior for a failing sink/debug gate; no feature recovery is triggered by these failures. Existing string expressions outside the logger are not rewritten or claimed to become exception-safe.

Auto Loot passes its own `MAX_LINE` (2048) to the raw sink and retains all budgeting/serialization. Auto Tidy's recorder is not edited; existing `.log` remains its compatible dependency.

### D3 — Preserve exact vararg length, including the existing untagged exception

`Varargs.pack(...) -> table` returns `{n=select("#", ...), ...}`. `Varargs.unpack(values, first, last)` delegates to verified global `unpack`; default first is 1, default last is `values.n` if present, otherwise `#values`. An explicit end smaller than start returns zero values through native unpack. No `table.pack`/`table.unpack`, no global polyfill.

Use local aliases at the six tagged sites. Weight Reducer retains `args={...}` and only replaces its local unpack resolution with `Varargs.unpack`; it must **not** acquire an `n` field or change historical untagged length behavior. Do not modify pcall boundaries, result indexes, rethrows, success flags or current UI return tuples.

### D4 — Numeric validity is infrastructure; thresholds remain policy

`Numbers.isFinite(value)` implements exactly `type(value)=="number" and value==value and value~=math.huge and value~=-math.huge`.

`Numbers.isNonNegativeInteger(value)` implements exactly the existing count predicate: numeric, `>=0`, `%1==0`. No coercion, rounding, clamping, or “fix” of invalid inputs.

Tailoring retains its nonnegative adapter as `Numbers.isFinite(value) and value>=0`. Origins retains the existing loop and replaces only its invalid-number expression with `not Numbers.isFinite(value)`, without fixing its nil/`ipairs` handling. All feature ranges and thresholds stay local.

### D5 — Share list mechanics, retain dispatch/error contracts

`Lists.values(list)` copies native `size/get` lists in zero-based order, otherwise copies `ipairs` values; falsy list returns a fresh empty array. It does not protect native accesses or validate counts. Nil native elements have the same append behavior as the original helpers.

`Lists.containsArray(values, expected)` uses the original `ipairs` equality scan; `Lists.contains(list, expected)` returns false for falsy input, scans `size/get` when both methods exist, otherwise delegates to `containsArray`. Neither invokes native `contains`.

`Lists.appendUnique(values, value) -> boolean` appends a non-nil value only if no `ipairs` element equals it; returns true only on append. False is a legitimate array value. Selection callers retain their local adapter: falsy item returns true; otherwise return `not Lists.appendUnique(items,item) or #items<=1`. This preserves the original duplicate/nil/at-most-one behavior without putting selection policy in Lists.

Runtime retains its native-list-only capability guard before `Lists.values`. Origins retains protected native-contains preference, success-false short circuit, fallback checks and unsupported-object false. Change Bandage Action retains its **unprotected** native-contains preference and **array-only** fallback. No broader capabilities or exception swallowing are added.

### D6 — Move selection implementation, preserve compatibility and row differences

`ItemSelection.getSelectedItem()` and `.getEquippedItem()` preserve the current function bodies and lookup timing. The module returns a local table. It uses `Lists.appendUnique` through the selection adapter in D5. It creates no legacy global.

The old shared file keeps `ModelusItemIdentification = ModelusItemIdentification or {}`, assigns the two core functions into that existing table, and otherwise has no implementation. Preserve its existing no-explicit-return import behavior. Keeping both the path and existing table identity avoids changing old consumers merely to remove a tiny adapter.

Auto Loot uses a local required ItemSelection table, not a global service locator. Its own context-row rejection remains separate. Retain `getEquippedItem` even without current consumers: deleting that established contract is unrelated cleanup.

### D7 — Two demonstrated traversal contracts, not an option-heavy universal walker

Create `Inventory.walkGuarded(container, onItem)` and `Inventory.walkDistinct(container, onItem, order)`. Both return no values and invoke `onItem(item, depth)` with root-item depth zero.

- `walkGuarded` copies precisely the reading/recursion structure common to Auto Eat/Drink: protected assignment of `getItems`; zero default plus protected assignment of `size`; protected assignment of each `get`; callback for each truthy item **before** method-based protected descent; protected `IsInventoryContainer` and `getInventory`; recurse in native order. No visited sets, count normalization, broad catch around the visitor, filtering, or cycle-handling changes. A visitor exception propagates.
- `walkDistinct` copies the raw class-based native-reading/identity-dedup traversal common to Consolidation/Tailoring. Fresh container/item visited maps per top-level call. `"pre"` visits before descent; `"post"` visits after descent. Reject another order with a programmer error before traversal. Mark identities at the same points as the existing functions, use raw `instanceof(item,"InventoryContainer")` and `item:getInventory`, and propagate errors unchanged. Visitors own all outputs/filtering.

Adopt only these four equivalent consumers. Weight Reducer, Change Bandage, Auto Loot, and Auto Eat Cans retain the materially different algorithms recorded in evidence 12. A generic walker parameterizing every protection, ownership check, depth cap, visitation set and output format would obscure rather than remove policy.

### D8 — Explicitly retain feature-owned duplication where the contract is specific

Do not create NativeCall, TraceStub, Persistence, Config, Events or Lifecycle core modules. Lua already supplies `pcall`; the feature wrappers add incompatible contracts. Auto Tidy's seven-method trace/no-op interface is an Auto Tidy diagnostic contract, not shared mod infrastructure. Similar-looking reset/serialization/trace code does not establish a common responsibility. No generic optional-module loader is added solely to relocate that contract.

### D9 — Real dependency loading in isolated tests

Create a test-only loader with a per-environment cache of actual production core modules. It must not use host `require`/`package.path` for those modules, leak modules between fixtures, or move the sink into another environment. Preserve each fixture's old handling for non-core requires. Core restricted-runtime tests remain independently constructed and must not inherit `_G`.

Permit only verified available globals needed by the new core modules (`math`, `ipairs`, `select`, global `unpack`, etc.). Tests may supply host `table.unpack` **as the sandbox's global `unpack`**, never as a production API. All unavailable globals remain absent. Adding verified globals is not evidence that native bindings work.

### D10 — Serialize integration with the concurrent diagnosis

No implementation may start until the orchestrator supplies a stable accepted baseline for Auto Tidy's diagnostic work and authorizes this plan. Record the baseline diff/path inventory and version before edits; do not reset, stash, overwrite or attribute that work to this migration. If source contracts changed, stop the affected step for a bounded plan revision. A different patch number alone is handled by D11.

Do not migrate trace schemas, budgets, optional failure fallbacks or the tailored probe. Run its accepted regression suites unchanged after each stage. The original incident remains open unless its own investigation proves otherwise.

### D11 — One patch in the latest accepted 0.15 baseline

After all source stages and independent source verification, read synchronized working-tree metadata from the orchestrator-accepted baseline. For `0.15.P`, release this migration as `0.15.(P+1)`. Do not use HEAD's stale version and do not hardcode 0.15.3. Stop if the current major/minor is not `0.15`, either location disagrees, or another writer is modifying release metadata. Both literals change together in the final stage; `versionMin` is unchanged.

### D12 — No persisted-data migration; deployment is a separate gate

No saved key/value format changes or historical inconsistency is introduced/fixed. SQL, save rewrites and automatic historical reprocessing are inapplicable. Existing mod-data and native effect cleanup are regression contracts.

One final payload is deployed only after approval and with the game closed, using the existing script. No partial-stage deployment or live Lua reload. Source-ready and live-accepted are distinct outcomes.

## Implementation Steps

Every path below is project-relative. Repeated groups explicitly enumerate all authorized files. Source line ranges come from the evidence above; do not edit by line number alone.

### S1 — Establish the accepted integration baseline

**PLAN-001**
**Target**
- **Action:** Inspect; no application file change.
- **File:** `mods/modelus/common/mod.info`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`; the working-tree paths in D10.
- **Symbol / Location:** `modversion`, `versionText`, current Auto Tidy diagnostic functions and test registries.
- **Change:** Obtain orchestrator confirmation that concurrent diagnostic editing has stopped and its baseline is accepted. Record existing changed/untracked paths and accepted diagnostic test evidence in the implementation report. Read this complete plan and compare named contracts with source. Execute the portable/native-source Lua suites and both validation commands from Verification Strategy before edits. Report pre-existing failures rather than fixing them under this plan.
- **Dependencies:** Plan approval and stable diagnostic baseline.
- **Verification:** Baseline version and per-command results are recorded; no baseline content is removed. If the baseline is failing/unstable, implementation is BLOCKED rather than silently repaired.

### S2 — Create a same-environment core fixture loader

**PLAN-002**
**Target**
- **Action:** Create.
- **File:** `tests/lua/support/modelus_core_loader.lua`.
- **Symbol / Location:** New `Loader.install(environment, fallbackRequire)`; new support file.
- **Change:** Return a test-only table. Install an `environment.require` wrapper resolving the seven explicit production core paths (Tables, Diagnostics, Varargs, Numbers, Lists, ItemSelection, Inventory) with `loadfile`/`setfenv`, cached per environment. Unknown paths call the supplied fallback exactly, preserving return values/errors; no fallback means return nil. Resolve dependent core modules through the same wrapper. Provide global `environment.unpack` from host `unpack or table.unpack` only if absent; do not change host globals or `package.path`. Do not use this convenience loader for the restricted core contract tests.
- **Dependencies:** PLAN-001.
- **Verification:** Two environments get different module tables and different captured sinks; repeated require in one environment returns the same table. Unknown require stubs still return/throw their existing sentinel. Add these assertions in PLAN-006.

### S3 — Extend the existing diagnostic module

**PLAN-003**
**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/shared/modelus-core/Diagnostics.lua`.
- **Symbol / Location:** `printableMessage`, `Diagnostics.log` at 3–22; new `writeLine` and `debug`.
- **Change:** Implement D2 with one private component validator and one final sink implementation. `.log` retains all current validation, bytes, return values and conversion fallback; do not introduce feature state or budgets.
- **Dependencies:** PLAN-001.
- **Verification:** PLAN-006 checks current exact `.log` assertions plus raw/debug contracts, including sink replacement after import and no formatting when debug is disabled.

### S4 — Create vararg and numeric primitives

**PLAN-004**
**Target**
- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/shared/modelus-core/Varargs.lua`; `mods/modelus/common/media/lua/shared/modelus-core/Numbers.lua`.
- **Symbol / Location:** New `Varargs.pack(...)`, `Varargs.unpack(values, first, last)`, `Numbers.isFinite(value)`, `Numbers.isNonNegativeInteger(value)`.
- **Change:** Implement D3/D4 exactly; return local tables. No host-only unpack fallback or coercion.
- **Dependencies:** PLAN-001.
- **Verification:** PLAN-006 verifies zero/trailing/interior-nil tuples, explicit slices, untagged table length, nonfinite/invalid counts and absent forbidden APIs.

### S5 — Create list, selection and traversal modules

**PLAN-005**
**Target**
- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/shared/modelus-core/Lists.lua`; `mods/modelus/common/media/lua/shared/modelus-core/ItemSelection.lua`; `mods/modelus/common/media/lua/shared/modelus-core/Inventory.lua`.
- **Symbol / Location:** New D5 list functions, D6 selection functions and D7 traversal functions.
- **Change:** Implement the stated APIs and algorithms without feature names, candidate filters, native queue calls, logging, caches, saved state or event registration. ItemSelection requires Lists locally. Inventory visitor exceptions propagate; it must not silently broaden guarded reads, add cycle handling to walkGuarded, or change visit order.
- **Dependencies:** PLAN-001.
- **Verification:** PLAN-006 and PLAN-007 cover all exports and both failure/ordering contracts.

### S6 — Extend restricted core contract tests

**PLAN-006**
**Target**
- **Action:** Modify.
- **File:** `tests/lua/modelus_core_test.lua`.
- **Symbol / Location:** Existing isolated `loadModule`/contract cases at approximately 1–82; new explicit sandbox factories.
- **Change:** Preserve existing Tables/log assertions. Add explicit permitted primitives for the new modules without `_G` inheritance. Keep `next`, `xpcall`, `table.pack/unpack`, `debug`, `io`, `os`, `package` absent. Test:
  - Raw sink: no prefix, default/exact limits 1/1024/2048, invalid limits (0, negative, fraction, string, NaN, infinity, >2048), CR/LF, nil/non-string/unprintable messages, one print argument, missing/throwing/replaced sink.
  - Debug: all valid components, invalid component, absent/false/throwing gate, truthy gate, exact prefix and lazy message conversion. `.log` remains capped at 1024 regardless of raw-sink 2048 support.
  - Varargs: 0 versus 1 nil result, `(nil,false,"x",nil)`, slices excluding a pcall status, explicit empty slice, untagged contiguous array. Verify both `n` and `select("#", returned values)`.
  - Numbers: nil/string/bool/table, zero/negative/fraction/large finite, NaN and both infinities; nonnegative integer rejects negative/fraction/nonfinite without coercion.
  - Lists: native/array order, fresh empty copies, sparse-array `ipairs` semantics, nil native elements, native throwing lookup/size/get propagates unchanged; contains never calls native `contains`; append preserves reference identity and distinguishes nil from false.
  - Loader isolation from PLAN-002.
  - Importing every core module creates no environment globals, registers no events and requires no feature module.
- **Dependencies:** PLAN-002 through PLAN-005.
- **Verification:** All cases execute actual production modules in restricted environments; failures cause the runner to fail. Existing sink-error and Tables invalid-input contracts still pass.

### S7 — Add selection and traversal behavior contracts

**PLAN-007**
**Target**
- **Action:** Create tests; Modify runner.
- **File:** `tests/lua/modelus_core_selection_test.lua`; `tests/lua/modelus_core_inventory_test.lua`; modify `tests/lua/run.lua`.
- **Symbol / Location:** New isolated fixtures for D6/D7.
- **Change:**
  - Selection: absent UI/player globals; hidden/throwing-visibility page; absent pane/selection; empty, sparse, repeated identical item, group, mixed and two-distinct-item selections; row without `items` remains ignorable; primary-hand getter success/failure and no secondary-hand fallback. Compare returned **references**, not IDs. Test legacy shim preserves a preexisting global table and the two required functions.
  - Guarded traversal: nested native order; callback-before-descend call trace; getItems failure truncates subtree, size failure leaves zero default, one get failure skips that element and proceeds, predicate/nested-getter failure skips descent. Visitor errors escape as the original error object. Do not add an infinite-cycle test to a contract without cycle handling.
  - Distinct traversal: duplicate item/container and cycle suppression; exact pre/post order; root/child depth 0/1; fresh visited maps each call; invalid order rejected before reads; getter/class-check/visitor errors escape unchanged.
  - Register these two new suites and their source/support syntax entries in the runner now, so Stage A executes them. PLAN-018 later reconciles complete coverage; it must not register them again.
- **Dependencies:** PLAN-005, PLAN-006.
- **Verification:** Both suites run without native game, use real core code, and distinguish raw versus protected failure policies and pre versus post order.

### S8 — Adopt varargs in every existing matching site

**PLAN-008**
**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua`; `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`; `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootTransfer.lua`; `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootPane.lua`; `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua`; `mods/modelus/common/media/lua/client/weight-reducer/WeightReducerFuel.lua`; `mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua`.
- **Symbol / Location:** Existing local `pack`, `unpackValues`; WeightReducer `safeCall` at 36–41.
- **Change:** Require Varargs and bind local aliases in the six tagged modules, deleting only their duplicate implementations. In WeightReducer replace only unpack resolution as D3 specifies. Leave all call sites, packing indexes, scope restoration, UI success-flag return behavior, original-error rethrows and native invocation timing unchanged.
- **Dependencies:** PLAN-004, PLAN-006.
- **Verification:** Tests in PLAN-012 demonstrate zero/nil/multiple callback returns, native addAfter's two results, scope/context restoration on original-error rethrow, and unchanged fuel fallback. Source contains no production `table.unpack` fallback after this step.

### S9 — Adopt numeric validity at equivalent sites

**PLAN-009**
**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-drink/AutoDrink.lua`; `mods/modelus/common/media/lua/client/clothing-comfort/ClothingComfort.lua`; `mods/modelus/common/media/lua/shared/auto-consolidate/ConsolidationPolicy.lua`; `mods/modelus/common/media/lua/shared/auto-tailoring/TailoringPolicy.lua`; `mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua`; `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootModel.lua`; `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua`.
- **Symbol / Location:** `finiteNumber`, `finite`, `isFinite`, `isFiniteNonNegative`, `validCoordinate`, `validCount`, `Model.collectRows` size guard, `Origins.captureOrigin` geometry loop.
- **Change:** Require Numbers; alias identical finite/count predicates or replace their exact expressions. Keep Tailoring's sign test and Origins' loop/negation local. Do not change validation ordering, error messages, boundary values or AmmoConverter coercion.
- **Dependencies:** PLAN-004, PLAN-006.
- **Verification:** Existing fluid/comfort/consolidation/tailoring/Auto Loot/Nearby/Origins invalid-number paths and PLAN-012 boundary tests return the same outcomes; all policy ranges remain outside core.

### S10 — Adopt list and item-selection mechanisms

**PLAN-010**
**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/shared/item-identification/ItemIdentification.lua`; `mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua`; `mods/modelus/common/media/lua/shared/change-bandage/ChangeBandagePolicy.lua`; `mods/modelus/common/media/lua/client/change-bandage/ChangeBandage.lua`; `mods/modelus/common/media/lua/client/change-bandage/ChangeBandageAction.lua`; `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua`; `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyOrigins.lua`.
- **Symbol / Location:** Legacy global/helper exports; AutoLoot `addDistinct`, `contextMatchesSelected`; existing list helpers from evidence 7–9.
- **Change:** Implement D5/D6 adoption with thin adapters retaining all capability/type guards, contains short circuits, original return arity and error propagation. Auto Loot's local `ItemSelection.getSelectedItem()` replaces only the legacy global read; keep strict `addContextRow`. Use real ItemSelection in integration fixtures, not a substituted result-only table.
- **Dependencies:** PLAN-005 through PLAN-007.
- **Verification:** PLAN-007 plus PLAN-012 prove compatibility-table identity, selected-item/context-row difference, native-only Runtime behavior, successful native contains false versus thrown contains fallback, and unchanged bandage material ordering/guards.

### S11 — Adopt the two equivalent traversal contracts

**PLAN-011**
**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-eat/AutoEat.lua`; `mods/modelus/common/media/lua/client/auto-drink/AutoDrink.lua`; `mods/modelus/common/media/lua/client/auto-consolidate/AutoConsolidate.lua`; `mods/modelus/common/media/lua/client/auto-tailoring/AutoTailoring.lua`.
- **Symbol / Location:** `collectFoodItems`, `collectDrinkItems`, both `collectFromContainer` implementations; `findBestFood`, `findBestDrink`, `collectEntries`, `sortedEntries`.
- **Change:** Keep the two consumption collector adapters but delegate traversal to `Inventory.walkGuarded`; their visitors contain exactly their existing protected Food/fluid checks and append to the existing output. Consolidation calls `walkDistinct(...,"post")` with its current eligibility/enrichment body as visitor. Tailoring calls `walkDistinct(...,"pre")`, records `{item=item,depth=depth}`, and retains sorting/filtering/reservation. Delete only replaced recursion/visited mechanics. No automatic state reset, action queue or Trace edits.
- **Dependencies:** PLAN-005, PLAN-007.
- **Verification:** PLAN-012 proves identical selected references, tie ordering, depth/resource order, duplicate/cycle behavior, and each feature's original failure containment. Native consumption/tailoring integration assertions remain unchanged.

### S12 — Update all affected existing fixture dependencies and regressions

**PLAN-012**
**Target**
- **Action:** Modify.
- **File:** All explicitly listed files in the fixture matrix below.
- **Symbol / Location:** Their existing sandbox constructors/require handlers, module-loading helpers and named regression scenarios; see Source Evidence 19.
- **Change:** Install PLAN-002's real same-environment core loader in **every** sandbox that loads a changed production module, including secondary/failure/native-source environments, while preserving non-core stubs and intentional optional-dependency failure cases. Do not replace real core exports with permissive true/nil stubs.
  - Replace the two fake `ModelusItemIdentification`-only selection setups in `auto_loot_runtime_test.lua` with modeled player-zero page selections consumed by real ItemSelection; add duplicate-reference success and malformed-context-row rejection.
  - Add original-error-object and `(nil,false,value,nil)` callback tuple assertions to the existing Nearby and Auto Tidy scope/queue tests, without correcting preexisting wrapper return conventions.
  - Add native-list-only rejection of plain arrays for Runtime; successful `contains=false` must not trigger fallback, throwing contains must trigger its old fallback, and raw list exceptions must still escape to existing boundaries.
  - Add consumption native-read failures and nested candidate-order/tie checks; consolidation/tailoring raw read errors must still suspend only their own feature and clear the same pending state. Preserve all newly accepted Auto Tidy diagnostics/return tests.
  - Keep all existing exact log/budget/resource/medical/rollback/native-action assertions.
- **Dependencies:** PLAN-002, PLAN-008 through PLAN-011; log migration steps also depend on this loader coverage.
- **Verification:** Run the entire portable suite, then the installed-source suite with no native-source skips. Each fixture expecting logs must assert at least one captured real-sink line; throwing-sink cases must actually reach the same environment's sink.

| Exact test file | Changed dependency coverage |
| --- | --- |
| `tests/lua/auto_consolidate_policy_test.lua` | Numbers in policy |
| `tests/lua/auto_tailoring_policy_test.lua` | Numbers in policy |
| `tests/lua/auto_consolidate_runtime_test.lua` | policy, Inventory, raw logger |
| `tests/lua/auto_tailoring_runtime_test.lua` | policy, Inventory, Diagnostics; preserve optional trace cases |
| `tests/lua/auto_drink_runtime_test.lua` | Numbers, Inventory, debug sink |
| `tests/lua/auto_eat_runtime_test.lua` | Inventory, debug sink |
| `tests/lua/clothing_comfort_runtime_test.lua` | Numbers, raw sink |
| `tests/lua/auto_reload_runtime_test.lua` | debug sink |
| `tests/lua/auto_loot_runtime_test.lua` | real selection/Lists, Sources Varargs/Numbers, both loggers |
| `tests/lua/auto_loot_sources_test.lua` | Sources Varargs/Numbers and logger |
| `tests/lua/auto_loot_diagnostics_test.lua` | same-environment raw sink in each fresh/throwing fixture |
| `tests/lua/auto_tidy_runtime_test.lua` | Runtime Varargs/Lists, Origins Lists/Numbers, entrypoint logger |
| `tests/lua/auto_tidy_tailoring_test.lua` | Runtime/Origins primitives; preserve diagnostic absence cases |
| `tests/lua/auto_tidy_tailoring_vanilla_test.lua` | Runtime/Origins/Tailoring primitives, real same-env Diagnostics |
| `tests/lua/auto_tidy_diagnostics_test.lua` | unchanged recorder against extended actual Diagnostics; no trace expectation relaxation |
| `tests/lua/auto_consumption_vanilla_test.lua` | Runtime primitives and preserved native consumer callbacks |
| `tests/lua/change_bandage_runtime_test.lua` | Lists in all three bandage modules |
| `tests/lua/change_bandage_vanilla_test.lua` | bandage Lists and Runtime primitives |
| `tests/lua/nearby_loot_drag_test.lua` | Varargs and page sink in both environments, existing Tables |
| `tests/lua/nearby_loot_vanilla_test.lua` | Varargs/page sink in feature/button/native-adapter environments |
| `tests/lua/nearby_loot_ui_test.lua` | Pane Varargs |
| `tests/lua/nearby_loot_model_test.lua` | Numbers |
| `tests/lua/weight_reducer_runtime_test.lua` | Varargs/Diagnostics in all six reducer environments and fuel loads |
| `tests/lua/weight_reducer_fuel_test.lua` | Varargs |
| `tests/lua/dual_back_models_test.lua` | raw sink |
| `tests/lua/dual_back_vanilla_hotbar_test.lua` | raw sink when loading actual model module |

### S13 — Add Lua coverage before migrating legacy-only consumers

**PLAN-013**
**Target**
- **Action:** Create tests; Modify runner.
- **File:** `tests/lua/ammo_counter_runtime_test.lua`; `tests/lua/legacy_client_modules_test.lua`; `tests/lua/ammo_loot_drop_test.lua`; `tests/lua/bootstrap_smoke_test.lua`; `tests/lua/ammo_converter_runtime_test.lua`; modify `tests/lua/run.lua`.
- **Symbol / Location:** New sandbox fixtures executing the actual production modules, not the Java mirrors.
- **Change:**
  - Ammo counter: invoke the captured `OnRenderTick` callback (the module is local and has no returned table). Assert no draw when not aiming/dead/unarmed; jammed/empty/loaded text; reserve refresh over the 30-frame throttle; cached text object; `setDefaultColors(1,1,1,0.9)`, `ReadString(UIFont.Small,text,-1)`, `AddBatchedDraw(x,y,true)` and no inventory mutation. Do not expose private production functions.
  - Legacy clients: BetterCondition invokes original complete once, preserves its result, restores only successful HandWeapon equips; CasualReloading constructor preserves returned action and modifies only supported weapons, both hands on game start; FreeHotwiring grants/removes temporary trait with exact mod-data flag and XP synchronization, keeps profession Burglar, respects native radial-menu duplication guards and cleanup events. Debug output must be silent when off and use existing prefixes when on.
  - Loot drops: each real module registers once; both distributions gain the same nine types in the same order and rates 0.5/1.0/0.1; second apply adds nothing; missing all/male/female tables are no-op; absent ItemPicker logs but retains completed injection; Parse call count remains once per successful module apply. Assert exact warning/debug prefixes.
  - Bootstrap/main screen: snapshot the 23 existing bootstrap lines verbatim/in order and one boot callback; load MainScreen patch with a real metadata-derived expected version, assert original render runs and existing draw coordinates/text/font/colors remain, plus the existing startup log. No fixed patch literal in this test.
  - Converter: load actual Lua catalog into the environment; verify startup catalog success and deliberate catalog-unavailable fallback logs. Invoke captured `OnContainerUpdate` then `OnPlayerUpdate` callbacks to cover no-weapon/unknown-target/no-source no-queue/no-mutation paths and existing no-source log dedup. Queue and perform a conversion of two `Base.Bullets45` loose rounds into two `Base.Bullets9mm` rounds, retaining source reference identity. Use current `getSomeTypeRecurse`, `DoRemoveItem`, `AddItem` Lua APIs, not legacy Java transaction assumptions. The local `doConvert` is not a public test entrypoint and must not be exported. Add a throwing-sink case only after PLAN-016 so logging cannot block the same queue path.
  - Register all five suites and their syntax entries immediately in `tests/lua/run.lua`, before migrating those consumers; retain every existing suite registration.
- **Dependencies:** PLAN-002, PLAN-003, PLAN-006. Initial normal-behavior assertions must pass before PLAN-016/017.
- **Verification:** All new suites execute real Lua and assert nonzero event/wrapper activity. Required coverage no longer depends on Java text/parser/bridge tests. Host parsing plus these doubles is explicitly not advertised as Kahlua certification.

### S14 — Migrate already-tested gameplay logging sinks

**PLAN-014**
**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-drink/AutoDrink.lua`; `mods/modelus/common/media/lua/client/auto-eat/AutoEat.lua`; `mods/modelus/common/media/lua/client/auto-reload/AutoReload.lua`; `mods/modelus/common/media/lua/client/auto-consolidate/AutoConsolidate.lua`; `mods/modelus/common/media/lua/client/clothing-comfort/ClothingComfort.lua`; `mods/modelus/common/media/lua/client/dual-back/DualBackModels.lua`.
- **Symbol / Location:** Existing `logDebug`, consolidation suspension log, comfort `diagnostic`, model `register` error output.
- **Change:** Require core Diagnostics locally. The first three local debug adapters delegate to `.debug` using their existing component names. Replace remaining direct sinks with `.writeLine` around the same complete string expressions. Preserve all conditions, dedup maps, cleanup assignment order and message text. Remove a prefix constant only if the replaced helper was its only use.
- **Dependencies:** PLAN-003, PLAN-012.
- **Verification:** Existing normal/error paths and captured prefix assertions pass with real logger; a failing sink does not interrupt existing cleanup/mutation. Comfort output remains outside its option transaction.

### S15 — Migrate ownership-sensitive integration logging

**PLAN-015**
**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-loot/AutoLoot.lua`; `mods/modelus/common/media/lua/client/auto-loot/AutoLootSources.lua`; `mods/modelus/common/media/lua/client/auto-loot/AutoLootDiagnostics.lua`; `mods/modelus/common/media/lua/client/auto-tidy/AutoTidy.lua`; `mods/modelus/common/media/lua/client/nearby-loot/NearbyLootInventoryPage.lua`.
- **Symbol / Location:** Existing startup/initialization/install warnings; `AutoLootDiagnostics.report` final sink at approximately 198–202.
- **Change:** Use a distinct local `CoreDiagnostics` where the feature already calls its own Diagnostics recorder. Replace only direct output with `.writeLine`; AutoLootDiagnostics passes `MAX_LINE` and retains its existing truncation, budgets, counters, state updates, returned true and prefix. Do not edit AutoTidyDiagnostics or the trace no-op/load contracts.
- **Dependencies:** PLAN-003, PLAN-012.
- **Verification:** Auto Loot exact diagnostics prefix, 2048-byte bound, 20/4/120/600 behavior and throwing-sink cases remain. Existing Auto Tidy install/trace/fallback tests pass without weakened expectations; Nearby warning and drag tests remain unchanged.

### S16 — Migrate legacy client and converter output

**PLAN-016**
**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/ammo-counter/AmmoCounter.lua`; `mods/modelus/common/media/lua/client/better-condition/BetterCondition.lua`; `mods/modelus/common/media/lua/client/casual-reloading/CasualReloading.lua`; `mods/modelus/common/media/lua/client/free-hotwiring/FreeHotwiring.lua`; `mods/modelus/common/media/lua/client/ammo-converter/AmmoConverter.lua`.
- **Symbol / Location:** Four private `logDebug` helpers; all 20 converter direct print sites.
- **Change:** Adopt `.debug` in the four helpers with exact existing component names. Converter uses `.writeLine` on the same expressions and keeps its separate DEBUG_AMMO_CONVERTER checks, startup messages, plan/action mutation order and no-source dedup. No conversion algorithm changes.
- **Dependencies:** PLAN-003, PLAN-013 normal-behavior coverage.
- **Verification:** PLAN-013 remains green; enabled debug messages keep prefixes, disabled debug stays silent, throwing sinks cannot prevent tested equip/trait/render/conversion work. No new public globals or Java checks.

### S17 — Migrate server and startup output without changing initialization

**PLAN-017**
**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/server/ammo-loot-drop/AmmoLootDrop.lua`; `mods/modelus/common/media/lua/server/ammo-loot-drop-box/AmmoLootDropBox.lua`; `mods/modelus/common/media/lua/server/ammo-loot-drop-carton/AmmoLootDropCarton.lua`; `mods/modelus/common/media/lua/shared/ModelusBootstrap.lua`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol / Location:** Server `logDebug` and `apply` sinks; `modelusBootstrap`; main-screen startup print.
- **Change:** Adopt `.debug` and `.writeLine` as appropriate, retaining complete messages, registration order, injection/Parse timing, `_applied` guards and rendering. Do not turn the bootstrap banner into a runtime status registry or add new feature lines.
- **Dependencies:** PLAN-003, PLAN-013 normal-behavior coverage.
- **Verification:** PLAN-013 verifies identical banner order, startup messages and loot-table contents/guards, including with a throwing sink. Metadata is not bumped here.

### S18 — Register complete syntax/execution coverage and ownership guards

**PLAN-018**
**Target**
- **Action:** Create and Modify.
- **File:** New `tests/lua/modelus_core_adoption_test.lua`; existing `tests/lua/run.lua`.
- **Symbol / Location:** New explicit active-source/core adoption manifest; `syntaxFiles`, `suites`.
- **Change:** In the new test enumerate all 50 existing Lua paths from the disposition table plus the five new core files; inspect them with host file APIs. Assert each path is in the runner syntax list, each planned new suite is registered once, no non-core source retains a direct `print(...)` or `pcall(print,...)` sink, and no migrated module retains local tagged-pack implementations or production `table.unpack`. Assert core dependency strings reference only core modules and no core file registers Events. Exempt only the documented old item-identification global adapter from the no-new-core-globals rule, not a feature implementation in core.
  - Add the new files/support and all previously missing active files to `syntaxFiles`; add PLAN-007/013/018 suites to `suites` and keep the current core suite once. Preserve all accepted concurrent suite registrations.
  - Keep host compatibility shim and optional-native-source behavior. No shell invocation, Java parser, invented Lua-5.1 grammar scanner or automatic source regeneration.
- **Dependencies:** PLAN-006 through PLAN-017.
- **Verification:** All 55 production Lua files are host syntax checked; new suites execute once. A deliberately retained old sink or duplicate local pack fails the adoption test. Final manual diff review verifies only the ownership/migration edits authorized here.

### S19 — Document reusable contracts and retained responsibilities

**PLAN-019**
**Target**
- **Action:** Modify.
- **File:** `README.md`.
- **Symbol / Location:** Layout, Internal Lua core at approximately 43–58, Tests and relevant release instructions.
- **Change:** Replace the pilot-only description with the seven explicit module paths/APIs and their actual adopters. Document sink failure/line limits/debug behavior, exact varargs and untagged compatibility, list capability dispatch, selection semantics, guarded versus distinct traversal/order, and retained feature ownership. State “check core before implementing common mechanisms.” Preserve diagnostic investigation documentation, saved keys and all feature behavior descriptions. Explain restricted-host/native-source/live verification limits and the separate authorized release gate.
- **Dependencies:** PLAN-018.
- **Verification:** Every documented export exists and matches D2–D7; no claim that a source scanner/host Lua certifies Kahlua or that this migration fixes the Auto Tidy incident.

### S20 — Synchronize the final patch release

**PLAN-020**
**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/mod.info`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol / Location:** `modversion` at approximately 7; `local versionText` inside MainScreen render at approximately 17.
- **Change:** After the orchestrator's source-verification checkpoint, perform D11 exactly: accepted synchronized `0.15.P` becomes `0.15.(P+1)` in both places. No intermediate stage versions, minor bump, other metadata changes, or stale HEAD value.
- **Dependencies:** PLAN-018, PLAN-019 and independent source verification.
- **Verification:** Both deployment validation commands pass, MainScreen smoke test derives and displays the new matching version, and the implementation report records baseline/target.

### S21 — Complete the independently verifiable source handoff

**PLAN-021**
**Target**
- **Action:** Verify; no further application changes.
- **File:** All planned source/test/documentation files and `deploy.ps1` read-only.
- **Symbol / Location:** PLAN-001–020, AC1–AC11, final diff.
- **Change:** Run the four commands below from the final tree. Record exact results and source-native skips (none expected with the available installation), compare the final diff to baseline and every plan step, and report status/evidence using the required PLAN-ID table. Do not include concurrent work as migration output. Hand off to independent verification; do not commit or deploy.
- **Dependencies:** PLAN-020.
- **Verification:** AC1–AC11 have external test/diff evidence; no unauthorized edits, no changed saved data contracts, no hidden failing/skipped required integration checks. Otherwise report partial/blocked, not released.

### S22 — Execute an authorized deployment/live acceptance campaign

**PLAN-022**
**Target**
- **Action:** Verify/Deploy only on separate explicit authorization; no planned source file change.
- **File:** `deploy.ps1` existing deployment entrypoint; installed Lua payload and game logs read-only for comparison.
- **Symbol / Location:** Script copy/staging/rollback contract; AC12 scenarios.
- **Change:** The orchestrator must first accept independent source verification and authorize the target deployment with the game closed. Run `pwsh -NoProfile -File ./deploy.ps1`, report copied payload/version/summary, compare source and installed tree, then restart the game (no Lua reload) and execute AC12 on backed-up test saves. Preserve the accepted Auto Tidy diagnostic schema and baseline scenario for comparison. Never deploy an intermediate stage or claim an unperformed in-game check.
- **Dependencies:** PLAN-021, verifier approval, explicit deployment/live-test authorization.
- **Verification:** AC12 evidence identifies actual build, payload version, save/scenario and log outcome. Without authorization, report this step as INCOMPLETE (deployment/live acceptance not authorized); source-ready is not live-accepted or overall plan completion.

## Acceptance Criteria

### AC1 — Internal, Lua-only ownership

All five new modules exist under the stated shared path, return local tables, import no feature modules, register no events and add no saved state/global polyfills. Tables and legacy selection contracts remain. Verify with restricted imports, adoption guard and diff review (PLAN-006/007/018).

### AC2 — Vararg and exception fidelity

- **Given:** native callbacks returning zero values, nils, false, multiple values, or throwing an object.
- **When:** migrated queue/context/UI/fuel wrappers run.
- **Then:** existing result arity/indexing, original error identity and cleanup order remain, including two-result addAfter, no-added-success-flag conventions, and WeightReducer's untagged length behavior.
- **Verification:** PLAN-006/012 portable and native-source regression cases; direct inspection of unchanged wrapper call sites.

### AC3 — Numeric boundaries unchanged

Finite/count invalid cases produce identical eligibility/safety outcomes without coercion. Feature sign/range tests remain local and unchanged. Verify core numeric matrix and affected policy/runtime suites (PLAN-006/009/012).

### AC4 — List capabilities and failure policy unchanged

- **Given:** native lists, arrays, unsupported objects, successful native contains false, or native failures.
- **When:** migrated list consumers execute.
- **Then:** original dispatch, order, return values and propagation/fallback remain; Runtime does not newly accept arrays and Action does not newly accept native size/get-only input through its array fallback.
- **Verification:** PLAN-006/010/012 capability matrix.

### AC5 — Selection compatibility without context weakening

Unique identical selected references resolve; multiple distinct references do not. Ignorable selected rows and rejected Auto Loot context rows remain different. Old path/global-table identity and primary-hand-only equipped lookup remain. Verify real selection and Auto Loot integration tests (PLAN-007/010/012).

### AC6 — Traversal preserves ordering and containment

Consumption keeps method-based, per-read guarded, no-new-dedup traversal and the same food/fluid candidates. Consolidation remains post-order; tailoring remains pre-order with the same depths/sorting/reservations and original suspension behavior. Other seven distinct traversal/search implementations remain feature-owned. Verify PLAN-007/011/012 and unchanged native consumption/tailoring tests.

### AC7 — One safe sink without changing feature recorder contracts

No non-core direct runtime sink remains. Existing normal prefixes/messages/gates are byte-identical within their bounds. `.log` remains 1024, Auto Loot remains 2048 and preserves 20/4/120/600 controls. Disabled debug does not stringify; failed gate/sink does not interrupt tested feature work. Auto Tidy trace schema, weak refs, budgets and optional fallbacks are unchanged. Verify PLAN-006/012–018 and existing diagnostic suites.

### AC8 — Persistence and lifecycle remain owned by features

No saved key/default/serialization, trait cleanup, native restoration, event set/order or action state machine changes appear in the diff. Existing allowlist, default-on toggle/disable-abort, Free Hotwiring flag/trait, comfort and reducer lifecycle tests retain their assertions. Verify PLAN-012/013/021 and source diff.

### AC9 — Every active module is accounted for and checked

All 50 baseline source files have the stated disposition; all 55 post-change files are in syntax coverage. Every matching mechanism listed in scope is adopted. Every new suite is registered/executed once; unchanged feature-specific algorithms are not silently moved or left “for the builder to decide.” Verify explicit manifest/adoption tests and review (PLAN-018/021).

### AC10 — Lua verification does not depend on legacy tooling

The portable and installed-source suites pass without Java/Gradle/compiled artifacts, including real execution of formerly uncovered logging consumers. Forbidden runtime APIs stay absent in restricted tests. No test/report claims target-parser or engine certification from host parsing/doubles. Verify command output and test environment definitions.

### AC11 — Coherent patch payload and preserved concurrent work

The final synchronized version is exactly one patch above the accepted `0.15.P` baseline. Both deployment validation commands pass without copying a payload. Final diff/report separates concurrent diagnostic changes and leaves its recorder file unchanged by this migration. Verify metadata, baseline/final diff and PLAN-020/021 evidence.

### AC12 — Authorized live release acceptance

- **Given:** source verification accepted, deployment explicitly authorized, game closed, backed-up single-player saves.
- **When:** the final payload is copied and the game restarted.
- **Then:** installed tree/version match; boot/menu render have no new errors; unchanged prefixes/debug gates are observable without extra spam; the scenarios below retain their baseline behavior.
- **Verification:** Actual game/build/version/scenario/log evidence, not sandbox assertions:
  1. Boot/new session plus return to menu and load a second save: no duplicate callbacks, stale contexts, retained comfort masks, reducer weights or temporary trait state.
  2. Nested prepared food and safe legacy/fluid drinks retain selected references/priority and native consumption; unsafe fluid/fullness/busy/combat cases remain refused.
  3. Consolidation and worn-clothing tailoring preserve materials, depth ordering, native queues and interruption. Repeat the Auto Tidy investigation's accepted manual/automatic tailoring scenarios and retain its diagnostic evidence; do not classify an existing return defect as fixed by core migration.
  4. Auto Loot selection/context matching, allowlist save/reload, native source initialization and bounded diagnostics; Nearby drag/context/native addAfter and Auto Tidy coexistence without duplicate transfers.
  5. Auto Tidy enabled/disabled persistence, supported firearm/eat/drink/tailoring transaction behavior and cancellation; the same trace schema remains.
  6. Weight reduction/fuel original-weight duration and leave-inventory/death/menu restoration; comfort threshold activation and restoration remain unchanged.
  7. Ammo HUD states/draw, auto reload, converter idle/manual operation, equip-condition/casual-reload wrappers, Free Hotwiring grant/cleanup and both back slots.
  8. Single-player distribution initialization retains the three type/rate sets and one-apply behavior; no extra Parse calls are introduced by the migration.

Without authorized live testing, AC12 is unverified and release acceptance remains pending. This is not permission to deploy.

## Verification Strategy

Run each stage before proceeding to the next:

1. **Stage A: foundation** — PLAN-002–007; targeted new core suites plus existing core tests. No feature migration is accepted with failing contract tests.
2. **Stage B: mechanism adoption** — PLAN-008–012; full portable/native-source regression. Compare tuple/call-order/reference/error evidence before logging changes.
3. **Stage C: output adoption** — establish PLAN-013 normal coverage, then PLAN-014–018; full suites plus throwing-sink/debug and recorder budget cases. Preserve the concurrent diagnostic tests.
4. **Stage D: release preparation** — documentation, independent source checkpoint, dynamic patch update, final checks and handoff.
5. **Stage E: separately authorized deployment/live acceptance** — PLAN-022/AC12 only after independent verification. Record source-ready versus live-accepted separately.

Exact final commands, from repository root:

```sh
lua tests/lua/run.lua
MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua
pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly
pwsh -NoProfile -File tests/deploy_validation_test.ps1
```

The first two cover AC1–AC10; metadata/deployment validation covers AC11. Inspect actual suite output: aggregate success alone is not evidence that an installed-source suite executed. Required native-source skips/failures block the source-ready verdict until the installation/source path is supplied or the orchestrator approves a documented limitation. Tests may use host file APIs; production may not.

No Java parser is run or replaced with a misleading regex-based Lua grammar “certifier.” New runtime files must stay within verified Lua 5.1/Kahlua primitives and be inspected for syntax/API compatibility. Actual Kahlua/native event/UI behavior is validated by AC12.

## Risks and Open Questions

- **Execution blocker, not a missing design decision:** Auto Tidy diagnostic work is concurrent and source files changed during investigation. The orchestrator must provide a stable accepted baseline before implementation. Revalidate symbols and preserve that work; do not use these line numbers as patches.
- **Target-runtime validation:** Only host Lua 5.5 and restricted/native-source doubles are presently automated. There is no approved Lua-only actual Kahlua parser command in this repository. Live acceptance cannot be claimed until authorized and performed.
- **Traversal preservation:** Differences in preorder/postorder, protected versus raw reads and duplicate sets are observable. The two explicit algorithms and call-trace tests are mandatory; a universal walker is not an acceptable substitution.
- **Sink identity:** Cross-environment module caching can silently bypass fixture log captures. Per-environment real loaders and positive captured-output assertions are required.
- **Diagnostic-only intentional changes:** Newly centralized legacy sinks become bounded/single-line/fail-open. Existing supported messages, frequency gates and recorder budgets remain. Call-site string-expression failures are not automatically cured.
- **Version drift:** The observed `0.15.2` is not a reservation. Use the accepted working-tree baseline formula, never a stale committed value; the orchestrator serializes metadata/deployment.
- **No unresolved business requirement:** The scope excludes feature algorithms because their verified contracts differ, not because migration is deferred. No essential architecture or behavior choice is delegated to the implementer.

Completion review: all changes have explicit targets/adopters/tests; proposed new symbols are marked new; acceptance criteria have observable evidence; ownership and compatibility decisions are fixed; implementation and deployment still require orchestration approval.
