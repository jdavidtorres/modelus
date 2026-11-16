# Change Bandage

Revision: 1 — technically specified proposal; material-selection UX confirmation and orchestrator approval required. No implementation authorized.

## Objective

Add a health-context operation for an already-bandaged wound that automatically removes the existing dressing and applies a replacement selected through native-equivalent material choices. Preserve native medical effects and normal interruption risks without making up a material preference.

## Scope

- Add a “Change bandage” submenu to the existing local player's health context menu.
- Match native material eligibility, container reach, grouping, names, icons, and first-match selection within the chosen full type.
- Prepare the selected replacement before removing the old dressing.
- Use guarded native medical actions, preserving native duration, inventory effects, XP, infection, animation, and cancellation.
- Add portable and installed-native Lua coverage, documentation, and a next-minor release derived from the implementation-time version.
- Preserve concurrent auto-consumption work. Deployment occurs only after independent automated/source review and explicit authorization; live runtime acceptance follows deployment.

### Non-goals

- No automatic material ranking, clean-only filtering, quality/quantity previews, ongoing wound monitoring, fallback to another material type, dressing crafting, or automatic reuse of the removed dressing.
- No multiplayer, other-patient treatment, other-mod compatibility, Java implementation, bridges, JAR/Gradle dependencies, game-source edits, save edits, or cross-feature action scheduler.
- No AutoEat, AutoDrink, AutoTidy, native medical-menu, or deployment redesign.
- No instant/atomic swap guarantee. Cancellation after removal can leave the wound uncovered.

## Source Evidence

### Installed B42 primary sources

Native root: `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua/`. Paths below are relative to that root.

- `client/XpSystem/ISUI/ISHealthPanel.lua:1796–1883`, `ISHealthPanel:doBodyPartContextMenu(bodyPart,x,y)`: builds a local context, adds native handlers, hides it for `blockingMessage`, and establishes joypad focus. Argument `bodyPart` is the actual Java BodyPart, not a UI node. Right-click rows and joypad both call this method.
- No health-context fill event exists in the installed Lua sources. Do not register an invented `OnFillHealthContextMenu`.
- `ISHealthPanel.lua:1020,1145`: `BaseHandler` and `HApplyBandage` are file-local and unavailable to mod code.
- `ISHealthPanel.lua:1032–1071`: native application permits injury, stitches, or a positive splint factor and requires an unbandaged part. Handler inventory scanning uses `ISInventoryPaneContextMenu.getContainers(doctor)` and scans each returned root plus one nested-container level.
- `ISHealthPanel.lua:1081–1099,1153–1192`: material predicate is `item:getBandagePower() > 0`; group by full type in first-seen order; label with the first matching item's name and icon; resolve the first currently available matching full type at execution. There is no cleanliness/power ranking or count preview.
- `ISHealthPanel.lua:1137–1143`: doctor is `panel.otherPlayer or panel.character`; patient is `panel.character`. This proposal deliberately supports local self-treatment only.
- `ISHealthPanel.lua:1762–1794`: the panel's initial scanner mistakenly rescans `container` instead of `container2` at line 1774. Mirror the handler execution scanner, not this UI defect. Do not recursively broaden scanning beyond the handler's one-child-level contract.
- `ISHealthPanel.lua:982–1018`: public `HealthPanelAction:new(character,handler,arg1,...,arg8)` delegates validity and dispatch to a handler. Its `perform()` invokes the handler while the dispatcher remains queued, then calls base `perform()`.
- `ISHealthPanel.lua:1125–1133`: native handlers insert an optional `ISInventoryTransferUtil.newInventoryTransferAction(doctor,item,source,root)` before medical work. The native panel action map has a documented non-clearing leak; do not add feature entries to that map.
- `client/ISUI/ISInventoryPaneContextMenu.lua:2425–2444`, `getContainers(character)`: source roots include inventory and loot UI backpacks; locked thumpable inventories are excluded. Materials are not limited to carried bags.
- `client/ISUI/ISContextMenu.lua:1166–1196`: `ISContextMenu.get(player,x,y)` **clears the existing menu**. After native menu creation, use `getPlayerContextMenu(playerNum)` directly. Never call `ISContextMenu.get` a second time to append.
- `ISContextMenu.lua:1199–1223`: `context:getNew(context)` obtains a submenu. Option callbacks receive target first, then parameters; `option.itemForTexture` provides the native icon.
- `shared/TimedActions/ISApplyBandage.lua:173–192`, `ISApplyBandage:new(doctor,patient,item,bodyPart,doIt)`: nil item/false removes; nonnil item/true applies. Native walking/running flags and doctor-based duration must remain inherited.
- `ISApplyBandage.lua:5–22`: single-player apply validity requires the exact item directly in the doctor's root inventory; it does **not** reject an already-bandaged target. Removal validity checks bandaged state.
- `ISApplyBandage.lua:90–151`: `perform()` advances the queue; `complete()` performs health/inventory effects. Application can overwrite an existing dressing without returning it. Removal creates a fresh instance of the previous type, and destroys expired nonreusable dressing output. Preserve this native behavior; do not fabricate original-item restoration.
- `ISApplyBandage.lua:101–161`: native completion owns bandage life/randomness, dirty-item life zero, XP, infected-item effects, removal output, manipulation state, synchronization, and duration.
- `shared/TimedActions/ISBaseTimedAction.lua:8–14`: default `isValidStart()` is true. Explicit guarded start/completion checks are necessary; a portable queue mock that only calls `isValid()` is insufficient evidence.
- `client/TimedActions/ISTimedActionQueue.lua:157–222`: `add`/`addAfter` can refuse submission; successful `addAfter` returns queue and inserted action; a missing predecessor inserts nothing. Construct successors while the dispatcher remains queued.
- `client/TimedActions/ISInventoryTransferAction.lua:38–41`: a missing source item can become a successful no-op transfer. Recheck actual root containment before removal.
- Native cancellation clears pending actions through base stop/resetQueue. Do not restart cancelled operations.

### Modelus integration and baseline

- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidy.lua:26–61`: context-option and self-install conventions; no central client feature loader exists.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua:209–290`: queue wrappers observe external insertions and may abort a tidy transaction. Use current queue entry points; do not bypass wrappers or introduce medical tidy contexts.
- `mods/modelus/common/media/lua/shared/Translate/EN/ContextMenu.json`: current context translations are English JSON.
- `tests/lua/run.lua:18–90,103–136`: syntax and suite lists, already modified by concurrent consumption work.
- `tests/lua/auto_drink_runtime_test.lua:1–12,72–119` and `tests/lua/auto_tidy_vanilla_test.lua`: isolated environment and installed-native test conventions. Copy the existing Lua 5.2+ `setfenv` compatibility block where required; do not add a test-framework refactor.
- `mods/modelus/common/mod.info:7` and `mods/modelus/common/media/lua/client/ModelusMainScreen.lua:17`: current uncommitted version is `0.14.1`; display is a literal.
- `deploy.ps1:5–23,25–47,85–117`: validates the literal display against metadata, rejects compiled payloads, stages and copies the Lua mod. Keep its contract unchanged.
- Concurrent uncommitted changes include README, version metadata/display, AutoEat, AutoDrink, the runner, and consumption tests. Merge shared-file edits on top of the current contents, not HEAD.
- Explorer executed `lua tests/lua/run.lua`: passed with native suites skipped. Its installed-native run failed in existing `tests/lua/auto_consumption_vanilla_test.lua:226`: `menuEnvironment` lacks a require stub when loading AutoTidyAdapters. This is separately owned; do not repair that fixture under this plan or claim full regression success while it fails. Deployment validation and in-game checks were not executed during planning.

## Architectural Decisions

1. **Explicit native-equivalent material submenu, pending UX confirmation.** User chooses a full type once; the feature then chains removal/application. Native first-current-instance resolution within that type is retained. No custom material policy is introduced. If the user instead requires zero material selection, stop: a user-approved selection policy and plan revision are essential.
2. **Minimal additive native method wrapper.** Wrap only `ISHealthPanel.doBodyPartContextMenu`, call the saved original exactly once, then append through `getPlayerContextMenu`. Respect blocking state and preserve native options, return, visibility, and joypad handling. Self-install once; no global context-menu getter replacement or fictional event.
3. **Separate small Lua policy, guarded action, and integration modules.** Policy receives container lists and has no UI installation effects. The action subclasses the public native bandage action; integration owns the wrapper and one per-request handler. No persistent/global operation registry or generic transaction framework.
4. **Prepare before destruction; guard every destructive boundary.** A public native `HealthPanelAction` revalidates and resolves the selected type when executed. Its handler inserts optional transfer, guarded removal, guarded application using `addAfter`. The removal cannot execute unless application insertion succeeded. Both medical actions check exact item availability and target eligibility at start, while running, and immediately before native completion.
5. **Application itself is the post-removal verification boundary.** Its guard requires the target to be unbandaged. This supplies the missing native check without another dispatcher. Failed removal must never allow an apply-over-existing-bandage operation.
6. **Keep native effects and interruption semantics.** Only validity/completion preconditions are strengthened on the new subclass. Native complete performs every health/inventory mutation. No manual SetBandaged, item consumption, XP, infection changes, forced completion, rollback, artificial restoration, or cancellation recovery.
7. **Match native handler reach, not its defective initial UI scan.** Scan returned roots plus one child level, with container/item deduplication and first-seen ordering; do not add unlimited recursive world/bag discovery. A material absent from that native execution reach is ineligible.
8. **Keep concurrent automation untouched.** Medical actions use current wrapped queue APIs. Do not cache raw queue functions, modify tidy adapters, or call consumption operations.
9. **Dynamic release calculation, literal display retained.** At implementation start record authoritative `X.Y.Z`, release this feature as `X.(Y+1).0`, and synchronize the existing UI literal. Do not hardcode `0.15.0` or implement a new runtime version provider. If another release advances the recorded baseline during implementation, stop the release edits and coordinate with the orchestrator.
10. **No persisted-data migration.** This is a new transient player-requested operation; no historical save corruption is established. Do not modify saves or introduce SQL/backfill work.

## Implementation Steps

### S1 - Model native material reach and grouping

**PLAN-001 — Create the material policy**

**Target**
- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/shared/change-bandage/ChangeBandagePolicy.lua`.
- **Symbol:** New `ChangeBandagePolicy.isMaterial(item)`, `scan(containers)`, `group(items)`, `firstOfType(items,fullType)`, `hasTreatableCondition(bodyPart)`.
- **Location:** New file; native models listed above at ISHealthPanel lines 1032–1099 and 1153–1157.

**Change**
- `isMaterial` returns true only for a noncontainer item with positive bandage power. Do not reject dirty, infected, improvised, weak, or unfamiliar full types if native permits them.
- `scan` accepts the Java-style list returned by native `getContainers`; returns a Lua array. For each root, visit direct noncontainer items and collect its child-container inventories; then visit those children's direct noncontainer items only. Deduplicate container and item identities without reordering first sightings. No inventory mutations.
- `group` returns ordered `{fullType=...,item=...}` entries, first instance per distinct full type. `firstOfType` returns the first matching scanned item or nil.
- `hasTreatableCondition` returns `HasInjury() or stitched() or getSplintFactor()>0`; it does not mutate or test bandaged state.

**Dependencies:** None.

**Verification**
- PLAN-005 proves predicate parity, order, grouping, deduplication, and exact depth boundaries; no cleanliness ranking or mutation exists.

### S2 - Guard native removal and application

**PLAN-002 — Create the guarded native medical action**

**Target**
- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/client/change-bandage/ChangeBandageAction.lua`.
- **Symbol:** New `ModelusChangeBandageAction = ISApplyBandage:derive("ModelusChangeBandageAction")`; `new(operation,doIt)`, `isValidStart()`, `isValid()`, `complete()`.
- **Location:** New file; native superclass in `TimedActions/ISApplyBandage`.

**Change**
- Require native `TimedActions/ISApplyBandage` and the new policy.
- Define operation fields consumed by this class: `doctor`, `patient`, `bodyPart`, `item`, `armed`. The runtime owns creation; item is the exact instance resolved by its execution gate.
- Construct through `ISApplyBandage.new(self,doctor,patient,doIt and item or nil,bodyPart,doIt)`. Keep inherited durations, movement flags, callbacks, sound, and progress plumbing.
- Local operation guard requires: `armed==true`; single-player local self-treatment (`doctor==patient`, local player, not client/server); the patient's indexed body-part list still contains that exact bodyPart; positive native treatable condition; exact selected item remains directly in root inventory and still satisfies policy. Removal additionally requires bandaged; application additionally requires unbandaged.
- `isValid()` returns guard AND `ISApplyBandage.isValid(self)`. `isValidStart()` requires inherited start validity AND the same guarded validity. This prevents instant/start-only paths bypassing checks.
- `complete()` returns false without invoking the superclass when guarded validity fails; otherwise return `ISApplyBandage.complete(self)`. Do not claim completion from `perform()`. Do not change native stop/serverStop cleanup or add direct state changes.

**Dependencies:** PLAN-001.

**Verification**
- PLAN-005/006 prove no native completion call on invalid state; native removal/application effects execute exactly once on the valid path. Failed/no-op transfer cannot remove a dressing; failed removal cannot overwrite it.

### S3 - Append the submenu and dispatch a contiguous guarded sequence

**PLAN-003 — Create the self-installing health integration**

**Target**
- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/client/change-bandage/ChangeBandage.lua`.
- **Symbol:** New `ChangeBandage.install()`, `appendMenu(panel,bodyPart)`, `onSelect(request,fullType)`; local per-request handler `isValid(fullType)` / `perform(previousAction,fullType)`.
- **Location:** New file; wrap native `ISHealthPanel.doBodyPartContextMenu(bodyPart,x,y)`.

**Change**
- Require `XpSystem/ISUI/ISHealthPanel`, `ISUI/ISInventoryPaneContextMenu`, `TimedActions/ISInventoryTransferUtil`, the new policy, and guarded action. Follow global table + install-at-file-scope + return-module convention.
- Install once on the module table; save the current native method. Wrapper calls original once with the same self/arguments, appends only after successful original execution, and returns the original result.
- Append only for a bandaged, treatable, exact local patient's body part with `panel.otherPlayer` absent or equal to `panel.character`, no `panel.blockingMessage`, and single-player runtime. Obtain existing context with `getPlayerContextMenu(panel.character:getPlayerNum())`; never call the clearing `ISContextMenu.get`. Do not change visibility or joypad focus.
- Get current native containers, scan/group via policy, and omit the new option when no valid group exists. Add one translated parent option and one child per full type, using native name/icon, order, and callback target-first calling convention. Keep native Remove Bandage and all other entries.
- Create a per-menu request containing panel, patient, bodyPart, doctor. Selection queues exactly one `HealthPanelAction:new(doctor,handler,fullType)` through the current `ISTimedActionQueue.add`; clicking does not mutate the wound or move items immediately.
- Handler validity rechecks blocking/local/part/treatable/bandaged conditions, patient movement through native `DidPatientMove` using coordinates captured on request creation, and selected-type availability in a fresh native container scan. Handler `perform` repeats those checks explicitly before constructing any successors, rather than assuming engine validity was called.
- In `perform`, resolve first current matching full type once, store exact instance in a new operation with `armed=false`, and construct optional native transfer if its immediate source differs from root. Construct guarded remove then guarded apply.
- Insert each link with the **current** `ISTimedActionQueue.addAfter`, anchored first to the still-queued HealthPanelAction, then to the previous inserted link. Check both returned queue and exact returned action after every insertion. Abort further insertion on refusal; never reset or bypass the queue.
- Set `operation.armed=true` only after guarded application insertion is confirmed. Thus a partially submitted chain cannot remove a dressing. If transfer is a no-op because the item vanished, removal's root-containment guard refuses.
- Do not insert feature actions into `panel.actions`, return items to a guessed source, reselect a different instance after the execution gate, retry, or start an automatic monitor.

**Dependencies:** PLAN-001, PLAN-002, PLAN-004.

**Verification**
- PLAN-005/006 observe one wrapper, one native invocation, retained native entries, unchanged visibility/focus, exact order gate → optional transfer → removal → application, and disarmed partial submission safety.

### S4 - Add the context label

**PLAN-004 — Translate the new parent option**

**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/shared/Translate/EN/ContextMenu.json`.
- **Symbol:** New `ContextMenu_ModelusChangeBandage`.
- **Location:** Existing Modelus context-key object.

**Change**
- Add `"ContextMenu_ModelusChangeBandage": "Change bandage"`. Preserve existing keys and valid JSON. Use native item names for child entries; do not add guessed Spanish translations or material names.

**Dependencies:** None.

**Verification**
- JSON parses; runtime lookup uses that exact key; native labels remain unchanged.

### S5 - Cover policy, menus, queue admission, and interruptions

**PLAN-005 — Add portable behavior coverage**

**Target**
- **Action:** Create.
- **File:** `tests/lua/change_bandage_runtime_test.lua`.
- **Symbol:** New isolated policy/action/runtime test scenarios.
- **Location:** New file, matching current Lua compatibility/environment conventions.

**Change**
- Use Java-list/container/body-part doubles and explicit constructor-versus-queue-versus-completion tracking. Do not count action construction as an effect.
- Cover: positive/zero/negative power; dirty/infected positive-power candidates retained; unfamiliar native-valid type; container items excluded; repeated roots/items deduplicated; direct and one-child discovery; deeper-only candidates omitted; native order and first-type instance choice.
- Menu cases: bandaged injured/stitched/splinted part; healed bandaged part omitted; unbandaged part omitted; no material; blocking; foreign patient; client/server; repeated install; original return retained; existing Remove/other options remain; forbidden second `ISContextMenu.get` throws in the mock. Check child names/icons/type arguments and no UI-time health/inventory writes.
- Execute delayed gates after changing inventory: chosen type disappears, first instance changes, patient/part changes, or wound heals. Resolve only chosen full type from fresh reach, with no fallback to another type.
- Queue cases: root/no transfer; carried child and loot-source transfers; missing-source no-op transfer; add refusal; addAfter refusal at each boundary; unarmed removal cannot run if final insertion fails; existing following queue work remains behind this contiguous operation.
- Medical cases: exact native argument shape; guarded start/running/complete rejection; loss of selected item before or during removal; failed removal leaves still-bandaged part and forbids application; a newly bandaged target forbids application; cancellation before removal leaves old dressing, cancellation after removal leaves uncovered with replacement unconsumed; no automatic resumption.
- Queue spy represents already-wrapped APIs and proves the feature uses them, without injecting a tidy operation context or editing automation modules.

**Dependencies:** PLAN-001–004.

**Verification**
- `lua tests/lua/change_bandage_runtime_test.lua` exits successfully with assertions for all listed cases.

### S6 - Execute installed native bodies with engine doubles

**PLAN-006 — Add native-source regression coverage**

**Target**
- **Action:** Create.
- **File:** `tests/lua/change_bandage_vanilla_test.lua`.
- **Symbol:** New native `HealthPanelAction`, `ISApplyBandage`, context-getter, transfer, and queue integration assertions.
- **Location:** New suite using `MODELUS_VANILLA_LUA_DIR`, following existing native suite conventions.

**Change**
- Explicitly skip without the native-root variable; when present, load installed native queue/base/medical/transfer bodies using isolated environments with an explicit require stub where dependencies are supplied as doubles.
- Load the native health-panel definitions using UI/engine declaration doubles sufficient for file evaluation; do not copy native action implementations into the test. If a targeted function extraction is needed as existing suites do, extract verbatim source bounded by the verified native declaration, execute it, and fail if the expected declaration is absent.
- Prove native `ISContextMenu.get` clears existing options and that feature appending does not call it again. Preserve native Remove and sentinel native options.
- Exercise actual native dispatcher `perform` and queue `addAfter`, proving successor insertion occurs while dispatcher is queued, insertion refusals are observed, and native transfer no-op cannot trigger guarded removal.
- Execute actual native `ISApplyBandage.complete` via the subclass with engine doubles. Assert removal false-state effect precedes apply true-state effect; selected exact replacement removed once; old output is generated/reused/destroyed by native rules for clean reusable and expired nonreusable scenarios; dirty replacement life remains zero; infected material and eligible XP follow native effects; no effect from `perform` alone.
- Test guarded `isValidStart` and direct `complete`, including instant duration, to prove the missing native already-bandaged check is supplied by the subclass.
- Demonstrate ordinary wrapped queue use with existing AutoTidy enabled/disabled fixtures; medical actions are forwarded without a medical adapter and no consumption/tidy implementation changes.
- Output explicitly identifies native Lua execution with engine doubles, not a live-game test.

**Dependencies:** PLAN-005.

**Verification**
- `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/change_bandage_vanilla_test.lua` passes without skips.

### S7 - Register the added modules and suites without losing concurrent entries

**PLAN-007 — Merge runner registrations**

**Target**
- **Action:** Modify.
- **File:** `tests/lua/run.lua`.
- **Symbol:** Existing `syntaxFiles`, `suites`.
- **Location:** Observed lines 18–90 and 103–136.

**Change**
- Append the three new feature Lua files to syntax checks and the two new test files to suites. Preserve all current consumption/native registrations and existing compatibility code.

**Dependencies:** PLAN-005, PLAN-006.

**Verification**
- Portable full runner executes the new runtime suite, explicitly skips new native suite when unset, and retains consumption suites. Native full runner executes both new suites when configured. Any remaining unrelated baseline failure is reported rather than hidden.

### S8 - Derive the feature release from current metadata

**PLAN-008 — Advance authoritative version**

**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/mod.info`.
- **Symbol:** `modversion`.
- **Location:** Observed line 7.

**Change**
- Record the implementation-start authoritative `X.Y.Z` and set exactly `X.(Y+1).0`, leaving other metadata unchanged. Preserve the prior consumption release history/work; do not restore HEAD's older version.

**Dependencies:** PLAN-007 and orchestrator resolution of concurrent release ownership.

**Verification**
- One valid modversion declaration equals the calculated next minor, with its baseline recorded in the implementation report.

### S9 - Synchronize the existing visible literal

**PLAN-009 — Keep menu and metadata aligned**

**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol:** `local versionText` within `MainScreen.render`.
- **Location:** Observed line 17.

**Change**
- Change only the literal version to the value from PLAN-008, retaining `local versionText = "Modelus vX.Y.Z"` form and all concurrent edits. Do not add runtime metadata loading or change deploy parsing.

**Dependencies:** PLAN-008.

**Verification**
- `pwsh ./deploy.ps1 -ValidateOnly` accepts metadata/display agreement and Lua-only payload.

### S10 - Document explicit selection and non-atomic native behavior

**PLAN-010 — Explain the feature and verification boundaries**

**Target**
- **Action:** Modify.
- **File:** `README.md`.
- **Symbol:** New `Change bandage` section.
- **Location:** Add a standalone feature section without rewriting concurrent consumption documentation.

**Change**
- Document health-menu location, explicit native material-type selection, eligible nearby inventory sources, automatic prepare/remove/apply sequence, and native handling of old dressing output.
- State clearly that dirty/infected native-permitted material is not silently filtered, a healed part does not offer replacement, and interruption after removal may leave the wound uncovered.
- Document native-root test command and distinguish source/double assertions from live observations. Do not claim deployment or in-game success before recorded execution.

**Dependencies:** PLAN-003, PLAN-005, PLAN-006.

**Verification**
- Documentation matches approved behavior and preserves all concurrent README content.

## Acceptance Criteria

### AC1 - Additive, read-only contextual affordance

- **Given:** A local single-player injured/stitched/splinted bandaged part and reachable valid material.
- **When:** Its existing health context menu opens by mouse or joypad.
- **Then:** Exactly one Change bandage submenu appears with native options intact; opening does not change wound/inventory state, visibility, or focus.
- **Verification:** PLAN-005/006 plus live mouse/joypad check.

### AC2 - Native material choices, no invented selection policy

- **Given:** Multiple valid full types, duplicate instances, dirty/infected valid material, loot roots, and child/deeper containers.
- **When:** Choices are built and a full type is selected.
- **Then:** Positive-power noncontainers within native handler reach appear once per full type in first-seen order with native name/icon; execution selects the first current matching instance of that chosen type only.
- **Verification:** PLAN-005/006 candidate matrix and live two-material comparison with native Bandage choices on a suitable unbandaged part.

### AC3 - Preparation and admission precede removal

- **Given:** Replacement is nested/in loot, vanishes during transfer, or a successor queue insertion is refused.
- **When:** The operation is processed.
- **Then:** Successful transfer precedes removal; absent root item or unarmed partial chain produces no removal. An initial request refusal produces no effects.
- **Verification:** PLAN-005/006 queue and transfer tests; live root/carried/loot cases.

### AC4 - Safe native replacement effects

- **Given:** A valid replacement operation whose actions finish.
- **When:** Native completion executes.
- **Then:** Native removal effects occur before native application; replacement is consumed exactly once; old output, duration, life, XP, infection, and synchronization remain native. A failed removal or already-bandaged apply target is not overwritten.
- **Verification:** Actual installed native complete bodies in PLAN-006; live old-output/new-bandage observations.

### AC5 - Interruptions retain native consequences

- **Given:** Cancellation before removal, after removal, or loss of material while removing.
- **When:** Queue validity/stop handling runs.
- **Then:** No resumed operation or fabricated rollback occurs; before-removal failure preserves old dressing; after-removal cancellation may leave uncovered and does not consume the unexecuted replacement.
- **Verification:** PLAN-005/006 and recorded live interruption cases.

### AC6 - Unsupported and stale requests are inert

- **Given:** Unbandaged/healed/blocked/foreign-patient/multiplayer state, no material, or stale patient/body-part/material reach.
- **When:** UI generation or delayed dispatch is attempted.
- **Then:** No replacement operation mutates inventory or health; no other material type is chosen automatically.
- **Verification:** PLAN-005 rejection matrix and native-source guard assertions.

### AC7 - Concurrent features remain intact

- **Assertion:** AutoEat, AutoDrink, AutoTidy, and existing consumption test bodies have no feature-induced changes. Existing runner entries and README content remain. Wrapped queue APIs still receive medical insertion without a new tidy context.
- **Verification:** Baseline-relative diff inspection, PLAN-005/006, consumption/tidy regressions, and live tidy-on/off checks.

### AC8 - Release and deployment are controlled

- **Assertion:** Metadata and literal display equal the next minor calculated from the recorded current baseline; validation passes; no deployment precedes independent automated/source review plus explicit authorization.
- **Verification:** PLAN-008/009, deployment validation, review record, and authorized deployment report.

## Verification Strategy

1. Before implementation, record baseline dirty paths and full test results. Do not reset/stash/revert another workstream. Confirm the approved material-selection UX.
2. Run targeted new portable and installed-native commands from PLAN-005/006, then:
   - `lua tests/lua/run.lua`
   - `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`
   - `pwsh ./tests/deploy_validation_test.ps1`
   - `pwsh ./deploy.ps1 -ValidateOnly`
3. Map results to AC1–AC8; inspect baseline-relative diff for unauthorized changes. Portable native skips do not satisfy native criteria. The pre-existing consumption native-suite failure must be resolved by its owning workstream before claiming a clean full regression gate or authorizing deployment.
4. Independent verifier reviews source/automated evidence first. After that review passes and the orchestrator explicitly authorizes deployment, run the existing `deploy.ps1` with the game closed; do not rewrite it. Report Lua copy success, actual new modversion, and feature summary.
5. Restart game and record exact live cases: injured part with clean/dirty old dressing; root replacement; carried child replacement; reachable loot replacement; two distinct material choices; healed/no-material no-option; cancel before removal and after removal; material lost during preparation; tidy enabled and disabled; mouse and joypad menus. Observe replacement type/life, item counts/identities, old-output handling, queue order, and absence of duplicate application. Do not injure a production save without permission; use a disposable test save.
6. Live AC1–AC7 remain unverified until those observations are recorded. Deployment success alone is not runtime acceptance. No commits, pushes, memory sync, or deployment during planning.

## Risks and Open Questions

- **Blocking user-intent confirmation:** “¿Querés que «Cambiar vendaje» abra un submenú con los materiales que permite el juego, elijas uno y después se encadenen automáticamente quitar y colocar?” Native source determines the submenu semantics, but cannot prove the user intended a submenu rather than zero-selection automatic replacement. This plan specifies only the submenu interpretation. A zero-selection answer requires an explicit user material policy and revised plan, not builder discretion.
- **Concurrent baseline blocker:** Existing native consumption-suite fixture failure and release ownership must be resolved by the orchestrator/owning workstream. Do not fix unrelated tests or overwrite the pending consumption release here.
- Native private handlers cannot be reused directly. Predicate/reach/grouping duplication is bounded and protected by installed-native regression tests; future PZ source changes require revalidation.
- Native lower-level application does not check existing bandages, transfer can no-op, and submission can be refused. Guarded start/completion and armed-chain tests are mandatory, not optional robustness.
- Single-player action ordering and actual engine stop/completion timing still require live verification. Engine doubles are not evidence of animation, live Kahlua binding, or in-game cancellation timing.
- Replacement is not atomic healing protection: normal time elapses between removal and application, and interruptions may expose the wound. No save migration or synthetic recovery is authorized.
