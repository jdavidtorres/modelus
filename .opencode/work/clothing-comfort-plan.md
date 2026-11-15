# Clothing Comfort Exemption — Shared Definition Mask

Revision: 3
Status: Implementation-ready proposal; requires orchestrator approval before implementation.

Replaces revisions 1 and 2. Their call-scoped cache-mask architecture and implementation instructions are withdrawn. This revision uses the subsequently verified shared-definition alternative.

## Objective

In single player, when the local character has **Nimble >= 5 AND Strength >= 5**, remove the real positive discomfort contribution of all equipped native Clothing. Preserve worn-container contributions, all other discomfort causes, accumulated DISCOMFORT/STRESS, and native recovery.

The user explicitly approved:
- Shared definition changes affecting all same-type instances and NPCs while the local character qualifies.
- Temporary disappearance of the native discomfort tooltip row for masked garments.

That approval permits these shared effects; it does not authorize implementation, deployment, or stat/history resets.

## Scope

Expected implementation files:
1. Create `mods/modelus/common/media/lua/client/clothing-comfort/ClothingComfort.lua`.
2. Create `tests/lua/clothing_comfort_runtime_test.lua`.
3. Modify `tests/lua/run.lua`.
4. Modify `mods/modelus/common/media/lua/shared/ModelusBootstrap.lua`.
5. Modify `mods/modelus/common/mod.info`.
6. Modify `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
7. Modify `README.md`.

Select script definitions whose native factory type is `ItemType.CLOTHING` or `ItemType.ALARM_CLOCK_CLOTHING`, and whose raw discomfort is positive. Mask all such definitions, including presently unworn/unowned items, so newly equipped garments and synchronous native model rebuilds cannot reintroduce the source. Restore exact raw values on eligibility loss, death, player replacement, and session cleanup.

### Non-goals

- No containers, including visually garment-like chest rigs; no protection/category/full-type allowlist.
- No change to temperature, wetness, beds, vehicles, corpse dragging, intoxication, protection, insulation, weight, movement, vision, or hearing.
- No stat/moodle compensation, instant cure, history backfill, persistent metadata, sandbox save/publish, or game-file modification.
- No Java/bridge/reflection/runtime harness dependency. Native bytecode/probes were investigation evidence only.
- No multiplayer, split screen, third-party-mod compatibility, live reload, world/NPC enumeration, custom tooltip compensation, Nearby changes, deployment, commits, or pushes.

## Source Evidence

### Repository observations

- `mods/modelus/common/media/lua/client/auto-reload/AutoReload.lua:148-190`: client `OnPlayerUpdate` convention and local player number 0.
- `mods/modelus/common/media/lua/shared/ModelusBootstrap.lua:1-26`: `modelusBootstrap()` registration diagnostics.
- `tests/lua/run.lua:18-82,95+`: explicit `syntaxFiles` and `suites`; runner supplies `setfenv` compatibility. Existing tests use isolated `loadfile` environments.
- `mods/modelus/common/mod.info:7`: current `modversion=0.12.1`.
- `mods/modelus/common/media/lua/client/ModelusMainScreen.lua:17`: current `local versionText = "Modelus v0.12.1"`.
- `deploy.ps1:5-46,49-54,89-92`: version synchronization/Lua-only validation and whole-tree copy; no deployment changes needed.
- `tests/deploy_validation_test.ps1`: existing isolated, version-agnostic packaging regression checks.
- The working tree contains unrelated Nearby/automation edits to shared runner/bootstrap/README/version files. Preserve them.

### Verified installed native game

Investigated `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/projectzomboid.jar` and its installed Lua/scripts using read-only bytecode inspection. Jar SHA-256: `3c4a7c5f149d784758c6fb5f8fa85f3a21d572e38bc081400e89035f8120d287`.

- Lua global `getAllItems()` returns `ArrayList<Item>` from `ScriptManager.instance.getAllItems()`. This is a live script list; copy references into an owned Lua table before mutation. Vanilla precedents: `client/ISUI/AdminPanel/ISItemsListViewer.lua:42`, `shared/Foraging/forageSystem.lua:679`.
- `Item.getFullName(): String`, `getItemType(): ItemType`, `isItemType(ItemType): boolean`, `getDiscomfortModifier(): float`, and both `DoParam(String)` / `DoParam(String,String)` are public and Lua-exposed.
- `ItemType` is a class with exposed public static instances, not a Java enum. `Item.InstanceItem(String,boolean)` maps `ItemType.CLOTHING` to `Clothing` and `ALARM_CLOCK_CLOTHING` to `AlarmClockClothing`. The latter is the only native Clothing subclass found. Use `script:isItemType(ItemType.CLOTHING)` / `...ALARM_CLOCK_CLOTHING`, not translated labels.
- `InventoryContainer` is final and extends `InventoryItem`, not Clothing; `AlarmClock` also is not Clothing. Visual clothing data/worn location do not change class identity. Generated `container.txt` gives `Bag_ChestRig_Tarp` raw discomfort 0.05.
- `Item.discomfortModifier` is a **public float**. `Item.DoParam("DiscomfortModifier", value)` parses a Java float and assigns this shared field; no unrelated attribute is modified by that branch.
- `InventoryItem.getDiscomfortModifier()` delegates to its shared script Item; Clothing does not override it. The Item getter returns zero for native factor <= 0, otherwise `(float)(raw * nativeFactor)`.
- `IsoGameCharacter.updateDiscomfortModifiers(): void` clears the cache, returns zero for DESENSITIZED, adds scaled Clothing getters and separately **raw** container script fields, then clamps the sum to >= 0. It invokes no Lua callbacks.
- `BodyDamage.UpdateDiscomfort()` consumes that cache, adds external causes, applies native target/recovery and actual stress consequences. The cache is not accumulated history.
- Revision-1 failure: normal frame order is `OnPlayerUpdate` -> timed-action `perform/complete` -> `BodyDamage.Update`. Synchronous `resetModel()` inside action completion can invoke native `OnClothingUpdated()` -> recalculate the cache before consumption. No Lua hook exists in that gap. **A sustained zero definition closes this hole because every recalculation reads zero**, regardless of hook ordering.
- Lua `OnClothingUpdated` handlers only refresh UI; the native similarly named method does not dispatch that Lua event. Deferred model resets run after the frame's body-damage consumption, not in the problematic interval.
- `getSandboxOptions():getOptionByName("DiscomfortFactor")` returns the live Lua-exposed `DoubleSandboxOption`; its limits are [0,10]. `getValue()` reads it; valid `setValue(double)` only assigns the field, without callbacks, persistence, or SandboxVars publication.
- Therefore, briefly setting native factor to **1** makes the getter expose exact raw float values even when the user's original factor is zero. Restore the exact per-call double snapshot before any definition mutation/logging.
- Java Float -> Kahlua number conversion preserves the exact binary32 value in a double. A probe using the installed Kahlua verified `string.format("%.9g", raw)` round-trips through Java `Float.parseFloat` exactly. Default `%g` is lossy; fixed `%.9f` is unsafe. Use `%.9g`.
- Native tooltips omit the discomfort row when the getter returns zero. This approved shared UI effect is real source removal, not a retained penalty hidden by UI.
- `InventoryItem.save/load` does not serialize this modifier; it remains definition-backed. `IngameState.exit()` calls `ScriptManager.Reset()` then `Load()` before main-menu entry, recreating definitions from disk. Old script references are stale after reload. Re-enumerate/re-snapshot for every new activation/game; never restore by looking up an old full name in the new registry.
- Native events exist: `OnGameStart`, `OnCreatePlayer`, `OnPlayerUpdate`, `OnClothingUpdated`, `OnPlayerDeath`, `OnMainMenuEnter`, `LevelPerk`.
- Native perk gain/loss emits `LevelPerk(player, perk, level, increased)` after changing the level. Both `Perks.Nimble`, `Perks.Strength` and `getPerkLevel(Perk)` exist. Vanilla handlers are registered in `shared/Logs/ISPerkLog.lua` and `server/XpSystem/XpUpdate.lua`.
- No vanilla Lua `DoParam` usage was found. Binding/public parser evidence is verified, but actual in-game binding/lifecycle validation remains mandatory.

## Architectural Decisions

### D1 — Mask shared Clothing definitions throughout eligibility

Set only positive raw modifiers of both native Clothing types to zero for the qualified interval. Preserve zero/negative values and every other type, especially containers. Keep immutable original values/restore strings and strong references until restoration succeeds.

This explicitly supersedes revision 2's prohibition on sustained definition mutation, based on the user's approval of shared instance/NPC/tooltip effects. No attempt is made to emulate per-instance behavior or preserve the native tooltip row while qualified.

### D2 — Obtain and verify raw values through a bounded factor-1 read transaction

A private `readRaw(entries)` helper obtains the current native option object/value, validates a finite value in [0,10], temporarily sets it to 1 if necessary, reads each script getter in a protected operation, then restores the exact option snapshot in a finally-style path. Verify the option readback before returning.

During that interval perform only the inspected setter/getters and result collection: no definition writes, event dispatch, yielding, action queuing, saving, logging, or other gameplay work. Do not assign SandboxVars or save/publish options. A getter failure still restores the option. Keep an unresolved option-restore snapshot for recovery rather than silently forgetting it.

Use this same helper after restoring definitions to verify exact raw equality. Reading at the user's factor zero or dividing a scaled float by a nonunit factor is not an acceptable snapshot/verification algorithm.

### D3 — Atomic activation; idempotent restoration with retained originals

Copy/deduplicate the relevant live script references, read/validate all raw values, and compute all `string.format("%.9g", originalRaw)` restore literals **before** zeroing any definition. Retain only positive entries in an immutable restoration ledger. Assign that complete ledger before the first write.

Apply `script:DoParam("DiscomfortModifier", "0")` to every ledger entry. Then refresh the player's native cache. Mark active only when all writes and that refresh succeed. An empty ledger is a valid active interval; do not rescan each frame.

On deactivation/rollback, attempt every ledger entry's original literal, including entries not yet zeroed when application failed. Verify exact originals via D2, then clear the ledger only if every write/read/option restoration succeeded. Repeating restoration is safe.

On an error suspend new masking for the gameplay session, retain originals/pending restoration state, and retry outstanding restoration first on later callbacks. Never re-snapshot an unresolved mask's zeros as originals, discard a failed ledger, or claim native baseline while some rows remain masked. Report bounded diagnostics: at most one per failure stage (snapshot/apply/restore), maximum three per gameplay session, emitted outside the option transaction.

If native cache refresh fails, roll back definitions and suspend. After clean rollback, attempt unmasked cache refresh protectedly; do not compensate stats. Unrecoverable restoration is a runtime failure requiring explicit reporting, not an accepted degraded result.

### D4 — Per-character eligibility, sustained sources, and lifecycle

Require `not isClient()`, `not isServer()`, `player == getSpecificPlayer(0)`, player number 0, alive, and both perks >= 5. No idle, queue, awake, vehicle, movement, or inventory-window restriction.

On each local update evaluate current eligibility. Activate only on an inactive -> eligible transition; while active refresh the native player cache without rewriting definitions. On loss restore sources first, then recalculate the current cache unmasked. Perk gain/loss uses `LevelPerk` as well as next-update detection. No world/NPC cache traversal is added; approved shared sources affect other actors as their native caches recalculate.

Track one local player reference. Restore the previous interval and old player's cache before handling a different current player. Initialize/clean on game start; handle death and main menu; clear old script references only after clean restoration. Restore stored objects, never new definitions found by an old name. On menu native reload already restores new definitions; restoring old referenced objects is harmless, and the next activation enumerates the new registry.

No save handler is needed: masks are not serialized, native sandbox values are never left altered, and reload reconstructs source definitions. Do not temporarily unmask to save and create another source window.

### D5 — Preserve history and use honest verification

Production code must not read/write DISCOMFORT/STRESS, modify moodles, call BodyDamage.UpdateDiscomfort manually, or estimate historical clothing fractions. Existing discomfort may continue producing stress during native recovery.

Use Lua semantic doubles for deterministic tests, explicitly not the native engine. Require in-game cache/source/trajectory measurements, including a synchronous model rebuild, before final acceptance. No Java test/build dependency is introduced.

## Implementation Steps

### S1 — Implement exact source transactions and restoration

**PLAN-001 — Create the definition-mask module**

- **Action:** Create.
- **Target / File:** `mods/modelus/common/media/lua/client/clothing-comfort/ClothingComfort.lua`.
- **Symbol:** New `ModelusClothingComfort` table; private `readRaw(entries)`, `activate(player)`, `restoreDefinitions()` helpers; `ModelusClothingComfort.refresh(player)` and `reset()`.
- **Location:** New auto-loaded client Lua file.
- **Change:**
  - Implement D1-D3 with private state: tracked player, active flag, immutable ledger of `{script, fullName, originalRaw, restoreLiteral}`, reentrancy guard, suspension/diagnostic state, and any unresolved option snapshot.
  - Use `getAllItems():size()/get(index)` and `ItemType.CLOTHING` / `ItemType.ALARM_CLOCK_CLOTHING`; copy/deduplicate script identities before modification. Use `getFullName()` for diagnostics only, not restoration lookup.
  - Reject nonfinite getter values; preserve zero/negative raw values unchanged. Retain only positive raw entries in the ledger. Take every raw snapshot under D2 before the first zero write.
  - Use only the two-string `DoParam` overload with `"0"` or the prepared `"%.9g"` original literal. Do not directly assign Java fields, alter other script parameters, create replacement instances, or use reflection.
  - Keep definitions zero throughout the interval, including between callbacks and during action completion. Do not restore after each cache recalculation.
  - `refresh(player)` implements D4 eligibility transitions and native cache recalculation. Reentrant callbacks return without changing transaction state. Invalid/NPC/nonprimary events must not adopt/reset the tracked player.
  - If restoration is pending, retry it before any new activation. While suspended, do not reapply a mask; use native cache refresh only after clean restoration. Distinguish an unresolved restore from a clean inactive state.
  - `reset()` returns whether cleanup was clean, restores stored script objects and pending option state, attempts old-player native cache refresh, and clears player/ledger state only after required restoration succeeds. Never clear unresolved originals merely to initialize a new session.
  - No history/stat/moodle APIs, persistent metadata, SandboxVars mutation, queue integration, or user setting/UI.
- **Dependencies:** None.
- **Verification:** PLAN-003 proves exact restoration, complete snapshot-before-write, factor restoration on exceptions, rollback/retry, selective types, and sustained source behavior during synchronous recalculation. Source inspection finds no forbidden mutations.

### S2 — Wire transitions and cleanup events

**PLAN-002 — Integrate character, skill, and session lifecycle**

- **Action:** Modify the file created by PLAN-001.
- **Target / File:** `mods/modelus/common/media/lua/client/clothing-comfort/ClothingComfort.lua`.
- **Symbol:** `onGameStart()`, `onCreatePlayer(playerIndex, player)`, `onLevelPerk(player, perk, level, increased)`, `onPlayerDeath(player)`; event registration.
- **Location:** New module's final lifecycle/event section.
- **Change:**
  - Register `refresh` for `OnPlayerUpdate` and `OnClothingUpdated`, once at module load. Do not rely on clothing-event timing for source correctness.
  - `onLevelPerk` handles Nimble/Strength only and calls `refresh(player)` using actual current levels, not the event's reported value as authority. Register with `LevelPerk`.
  - `onGameStart` first runs cleanup of old state; only after clean restoration reset session suspension/diagnostic state, then refresh `getSpecificPlayer(0)` if present. Re-enumerate sources on activation; do not reuse an old registry snapshot.
  - `onCreatePlayer` handles index 0 and the actual current player only; initialize through `refresh`. Do not clear session suspension on same-session character replacement. If current-player identity is not yet established, game start/first update performs initialization.
  - Before adopting a replacement current player, finish prior definition restoration and refresh the old cache normally. If cleanup fails, suspend and do not activate for the new player.
  - On tracked-player death, including death noticed in `refresh`, restore then clean. Ignore other actors' deaths.
  - Register `reset` for `OnMainMenuEnter`. Native registry reload may precede this event; never restore a new registry item by an old name.
  - Do not register an OnSave unmask/reapply routine. Masks do not serialize, and sandbox is already restored at callback boundaries.
- **Dependencies:** PLAN-001.
- **Verification:** PLAN-003 drives all seven events and replacements; PLAN-006 verifies actual save/reload/menu, perk loss, sleeping, and death. No event-registration ordering workaround is required.

### S3 — Create deterministic Lua behavior and failure tests

**PLAN-003 — Cover source persistence, precision contract, and cleanup**

- **Action:** Create.
- **Target / File:** `tests/lua/clothing_comfort_runtime_test.lua`.
- **Symbol:** New isolated scenario/module loader and named tests below.
- **Location:** New suite using the existing `loadfile`/`setfenv` convention.
- **Change:**
  - Provide independent fake globals, seven event lists, current-player identity, perk tokens, live script registry, native option separate from immutable SandboxVars, script objects with DoParam write logs, and spies that fail on production stats/history APIs.
  - Model native cache aggregation explicitly: scaled Clothing/AlarmClockClothing; raw InventoryContainer; DESENSITIZED shortcut; max(0,sum). Label it a bytecode-informed semantic double.
  - Use exact comparisons for source snapshots/option restoration; tolerance 1e-6 for modeled sums/targets. Fake DoParam's known float fixtures must map valid restore literals back to their canonical binary32-valued Lua numbers; do not mistake plain Lua `tonumber` for Java's binary32 parser. These tests validate the formatting/transaction contract; native roundtrip remains a PLAN-006 gate.
  - Add these independently observable cases:
    - `test_threshold_matrix`: (4,4), (4,5), (5,4), (5,5), (10,10). A raw-0.5 Clothing item at factor0.8 gives baseline0.4; only the final two states mask sources/cache.
    - `test_type_filter_and_shared_effects`: CLOTHING and ALARM_CLOCK_CLOTHING positive definitions mask regardless of category, ownership, or current equipment. CONTAINER, ALARM_CLOCK, NORMAL, zero and negative modifiers remain unchanged. Another same-type instance and an NPC-side modeled recalculation observe zero while active; restoration returns original values.
    - `test_container_preserved`: raw0.5 garment plus raw0.05 chest-rig container at factor0.8 produces0.05 while qualified and0.45 after loss, including when the container has clothing visuals/worn location.
    - `test_snapshot_factor_and_exact_restore`: original native factors0,0.7,1,2; raw source fixtures including0.05f,0.1f and a tiny positive binary32 value. Snapshot reads happen at factor1; all definition writes and logs occur after factor restoration; restore literals equal `string.format("%.9g", originalRaw)`. Restored raw fixtures equal originals exactly, including when the user's factor is0. SandboxVars stays unchanged. Changing sandbox factor while active must not change the old source originals or overwrite the new factor on cleanup.
    - `test_no_resnapshot_while_active`: repeated updates do not call getAllItems/getter-snapshot or rewrite sources; ledger originals never become zero. Empty positive-source set also activates without repeated scans.
    - `test_same_frame_native_rebuild`: mimic OnPlayerUpdate -> perform/UI clothing event -> complete equipping a previously unworn garment -> synchronous resetModel/native cache recalculation -> BodyDamage-side cache read. Include repair/hair-style reset without a later Lua event. Every consumption sees clothing0; a new instance of an already masked definition also yields0. This explicitly reproduces the revision-1 failure schedule, not merely next-tick repair.
    - `test_history_external_causes_and_native_trait`: callbacks leave fixture DISCOMFORT60/STRESS20 unchanged. A separate test-side cause0.3 plus qualified equipment cache0.05 yields target35, not0. DESENSITIZED and empty equipment retain native modeled behavior.
    - `test_eligibility_and_equipment_transitions`: LevelPerk gain/loss and update detection toggle5/5 vs5/4; source originals and current-equipment cache restore on loss. Equipment changes while qualified need no new source snapshot.
    - `test_player_death_and_menu`: A qualified -> B unqualified using same definitions restores A before adopting B; death/menu cleanup restores sources and cache, does not reset history. Invalid/NPC/player1/stale/client/server callbacks cannot activate or replace local state.
    - `test_registry_reload`: replace the live registry with new script objects having the same full names but different originals before menu/game-start callbacks. Old-ledger cleanup must not write the new objects. A new eligible game captures the new originals, and later restores those rather than old values.
    - `test_getter_failure_restores_option`: throw during raw reads; option restored before logging, no zero writes, feature suspended.
    - `test_apply_failure_rolls_back_every_original`: throw once after a zero write; all ledger originals restore, option restores, baseline cache recalculates, no new masking in that gameplay session.
    - `test_restore_failure_retains_ledger_and_retries`: one restore throws after partial progress or gives mismatching raw readback; immutable ledger survives, no new snapshots/masks, next callback retries original literals for all rows. Only a fully verified restore clears ledger. Diagnostics obey stage caps.
    - `test_cache_failure_and_reentrancy`: native cache call throws after application; source rollback occurs. Nested refresh during a fake getter/native recalculation does not replace the option snapshot or ledger.
    - `test_session_suspension`: player replacement does not clear suspension; clean OnGameStart does. Unresolved option/definition restoration prevents reset from claiming clean success. Missing API/nonfinite raw values fail closed without source writes.
  - Include an explicit option-restoration readback failure fixture: retain its recovery snapshot, report failure, prohibit source activation until restoration succeeds. Do not claim arbitrary native/VM failure is automatically recoverable.
- **Dependencies:** PLAN-001, PLAN-002.
- **Verification:** Suite runs under the existing Lua-only runner; assertions discriminate actual modeled source/cache changes from tooltip/moodle hiding and exercise rollback paths.

### S4 — Register verification and diagnostics

**PLAN-004 — Integrate the new suite and registration message**

- **Action:** Modify.
- **Target / File:** `tests/lua/run.lua`; `mods/modelus/common/media/lua/shared/ModelusBootstrap.lua`.
- **Symbol:** `syntaxFiles`, `suites`; `modelusBootstrap()`.
- **Location:** Existing runner arrays; bootstrap feature lines before completion.
- **Change:** Add new production/test files to syntax checks and the new test file to suites. Add one English diagnostic saying clothing-comfort is **registered** at Nimble5 AND Strength5, not already runtime-verified. Preserve all existing entries/diagnostics, particularly concurrent Nearby work.
- **Dependencies:** PLAN-003.
- **Verification:** Runner syntax-checks both files and executes the named suite; full existing Lua regressions remain registered and pass, with any pre-existing failure explicitly separated. Registration diagnostic occurs once.

### S5 — Document approved shared effects and synchronized version

**PLAN-005 — Publish the precise feature contract**

- **Action:** Modify.
- **Target / File:** `README.md`; `mods/modelus/common/mod.info`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol:** New README `Clothing Comfort` section; `modversion`; `local versionText`.
- **Location:** README feature/verification sections; mod.info line7; main-screen line17.
- **Change:**
  - Document automatic AND thresholds; native Clothing including AlarmClockClothing; container/chest-rig exclusion; no protection/category filter.
  - Explicitly document user-approved shared instance/NPC effects and disappearance/reappearance of the discomfort tooltip row. Do not claim per-instance source mutation or unaffected tooltips.
  - Explain no instant cure/history reset; stress may continue during native recovery; other discomfort causes and all unrelated clothing penalties remain native.
  - Explain originals restore on loss/death/replacement/menu and scripts reload on restart; no permanent save change. State SP-only, no third-party compatibility promise, restart required after deployment.
  - Add exact verification commands and PLAN-006 scenarios, distinguishing semantic mocks from live-engine validation.
  - Set `modversion=0.13.0` and display `local versionText = "Modelus v0.13.0"` for this new feature. If concurrent authorized work changes the observed0.12.1 baseline first, stop this version portion and request a bounded plan revision rather than silently selecting/downgrading a version.
  - Do not change deployment logic or unrelated feature text.
- **Dependencies:** PLAN-004.
- **Verification:** Version/display equality and Lua-only package accepted by `deploy.ps1 -ValidateOnly`; docs match approved shared effects and do not falsely claim live validation.

### S6 — Validate native binding, same-frame behavior, and exact lifecycle restoration

**PLAN-006 — Record actual in-game evidence**

- **Action:** Modify documentation only to record verification; execute approved checks.
- **Target / File:** `README.md`.
- **Symbol:** Clothing Comfort verification subsection.
- **Location:** Section created in PLAN-005.
- **Change:**
  - Deployment/game access requires explicit orchestrator/user authorization, not granted by this plan. If unavailable mark this step BLOCKED and report partial verification.
  - Record installed `getCore():getVersionNumber()`, `isClient()`/`isServer()`, modversion, scenarios, native source/cache/stat measurements, and tests not run.
  - Isolated SP save, no DESENSITIZED, dry/thermally neutral/awake, no vehicle/dragging. At factor1 equip `Base.Hat_Army` alone: at4/5 and5/4 native cache approximately0.2; at5/5 and6/6 zero. Its script getter/tooltip and another same-type item's tooltip reflect the approved source mask; both restore after loss.
  - Add `Base.Bag_ChestRig_Tarp`: qualified cache approximately0.05, not0. At factor0.7, unqualified combined cache approximately0.19 and qualified0.05. Verify actual container classification/source is never changed.
  - Before activation, under a bounded debug-only factor1 read capture exact Lua numeric raw values for every definition that will mask. Restore debug setup immediately. After deactivation repeat reads and require **exact equality**, not an epsilon, for every captured name in the same registry. Repeat at original factors0,0.7,1,2 and across multiple eligibility cycles. Record no native factor or SandboxVars change at callback boundaries. This test-side measurement must not become production history/stat compensation.
  - Reproduce the old hole: with Mohawk hair equip headwear that triggers synchronous reset; also perform native repair/patch-removal or wash/hair actions with synchronous resetModel. Capture native cache at/after same-frame recalculation through debug inspection when available; confirm garment definitions remain0 throughout, actual DISCOMFORT from zero does not increase from clothing alone. Next-tick-only observations do not prove absence at consumption; if precise native observation is unavailable, report that part unverified rather than passing it from mocks.
  - Accumulate discomfort while unqualified, then qualify: no synchronous stat reset or stress erasure; native recovery continues. Run matched controlled external-cause scenarios for wetness, hypo/hyperthermia, bad bed/floor sleep, vehicle discomfort and corpse dragging. Other-cause native trajectories remain with qualified garments; inspect sleeping and immediately after waking.
  - Test perk gain/loss, native equip/unequip/replacement, death/new character, menu, and a different unqualified save in the same process. Verify originals and current-character eligibility; revisit the first save and requalify. Save while qualified, restart the process and load unqualified: source originals must come from scripts, not retained zeros. Load qualified and confirm fresh capture/masking.
  - Record the approved shared tooltip effect on unworn/unowned same-type garments. No requirement to enumerate/rewrite existing NPC caches; they follow native recalculation cadence.
  - If binding, exact restoration, reload isolation or same-frame source consumption fails, stop and request a bounded correction/revision. Do not conceal it with stat compensation or a tooltip-only patch.
- **Dependencies:** PLAN-001 through PLAN-005; authorized game/deployment access.
- **Verification:** Native measurements satisfy AC1-AC6. Without them, automated success alone does not permit final implementation acceptance.

## Acceptance Criteria

### AC1 — Real garment source removed at consumption
- **Given:** Eligible local SP character and positive Clothing/AlarmClockClothing definitions.
- **When:** Native cache recalculates, including synchronous model rebuild between action completion and BodyDamage consumption.
- **Then:** Their source getters return0 and their cache contribution remains absent at that consumption point; either perk below5 restores originals/native contribution.
- **Verification:** PLAN-003 threshold/same-frame tests and PLAN-006 native evidence; not moodle visibility alone.

### AC2 — Containers and unrelated causes remain native
- **Given:** Raw0.5 garment and raw0.05 worn container at factor0.8.
- **When:** Eligibility activates.
- **Then:** Garment definition masks, container definition remains original and cache is approximately0.05. Other types/attributes and BodyDamage external causes remain untouched.
- **Verification:** Type fixtures, direct source inspection and chest-rig/external-cause live comparisons.

### AC3 — Exact reversible state, including factor zero
- **Given:** Current native factor F in [0,10] and original binary32 modifier values.
- **When:** Activation, deactivation, failed snapshot/application, or rollback occurs.
- **Then:** The bounded raw-read transaction restores that call's exact F; originals are retained until verified exact source restoration. No SandboxVars/persistent metadata mutation or resnapshot of masked zeros.
- **Verification:** PLAN-003 fault/format/option tests and PLAN-006 exact raw comparisons at factor0/nonunit factors. Unresolved restoration is a failed criterion, not an accepted success.

### AC4 — No history cure
- **Given:** Existing DISCOMFORT/STRESS.
- **When:** Any production feature callback runs.
- **Then:** No production stat/history/moodle call changes them; native recovery and resulting stress continue.
- **Verification:** Throwing API spies, source inspection and live trajectories.

### AC5 — Character/session isolation and registry renewal
- **Given:** Active sources followed by loss, death, replacement, menu, or registry reload.
- **When:** Corresponding callback/next local update executes.
- **Then:** Originals restore before another character activates; old snapshots never write new same-name definitions; fresh games capture current objects/values. Save/restart cannot persist mask data.
- **Verification:** PLAN-003 replacement/reload/failure cases and PLAN-006 lifecycle matrix.

### AC6 — Approved shared effects are explicit and reversible
- **Assertion:** Every same-type instance reads masked sources while eligible; native tooltip discomfort row disappears and returns after restoration. Other actors may observe the shared change at native cache-refresh cadence.
- **Verification:** Shared-instance/NPC semantic tests, native getter/tooltips and README contract. No claim of per-instance behavior.

### AC7 — Bounded Lua-only integration
- **Assertion:** Only the seven implementation files in Scope change; no Java/bridge/build/runtime dependency or deployment logic change. New suite is registered, existing tests preserved, metadata/display both0.13.0.
- **Verification:** Diff inspection, full Lua suite, packaging validation and isolated deployment test.

## Verification Strategy

From repository root after approval:
1. `lua tests/lua/run.lua` — new syntax/runtime suite plus existing regressions; AC1-AC7 deterministic coverage.
2. `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua` — existing native-Lua integration regression checks; not proof of native discomfort calculation.
3. `pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly` — synchronized version/Lua payload, no deployment; AC7.
4. `pwsh -NoProfile -File tests/deploy_validation_test.ps1` — isolated packaging regression; AC7.
5. Inspect bounded diff for type selection, snapshot-before-write, exact finally-style option restore, immutable ledger/rollback retention, no restore-by-name, no history mutation, and preservation of concurrent changes; AC2-AC7.
6. PLAN-006 live measurements are mandatory for final acceptance of native binding, same-frame source consumption, exact restoration and lifecycle behavior; AC1-AC6.

Planning performed source investigation and used previously reported native/Kahlua probe evidence. It did not implement, deploy, run the application Lua suites, or perform live gameplay validation.

## Risks and Open Questions

- No remaining product decision: shared instance/NPC effects and temporary tooltip-row disappearance were explicitly accepted. Plan approval/implementation authorization remains with the orchestrator.
- `DoParam` is public/exposed and its branch is verified, but has no vanilla Lua usage precedent. Installed-build compatibility is source-grounded, not an upstream stability guarantee; actual binding must pass PLAN-006.
- Shared source mutation is intentionally broader than equipped instances. It is bounded by local eligibility and cleanup, not per-instance storage; third-party runtime script mutation/MP are unsupported.
- Native script reload replaces objects before menu event. Restore stored references only, clear after clean cleanup, and enumerate new objects on activation. Never restore old snapshots into new definitions by name.
- Fatal VM/process interruption cannot execute Lua rollback, but the mask is not serialized and scripts reload from disk. Recoverable failures must retain originals/suspend/retry; unresolved restoration is never reported complete.
- Raw readback requires factor1 even if the original factor was0. Using scaled reads, default `%g`, fixed `%.9f`, or approximate restoration is prohibited.
- Existing history can continue causing stress after qualification; that required behavior must not be mistaken for a retained clothing source.
- Precise same-frame native observation may require debug tooling/access. If unavailable, keep PLAN-006/AC1 unverified, not silently satisfied by semantic mocks.
- Concurrent release/README/bootstrap/runner edits must be preserved. A changed0.12.1 version baseline requires release-step revision.
- No historical backfill is appropriate: no persisted source data is changed and existing discomfort/stress must remain intact.

## Planning Completion Check

Exact source APIs, type mapping, shared effects, scheduling fix, numeric restoration and lifecycle constraints are verified. New files/symbols are marked for creation; existing targets and consumers are identified. Decisions and failure handling are explicit, steps independently actionable, acceptance criteria observable, and engine-only checks are not misrepresented as already passed. No application implementation or deployment is authorized by this artifact alone.
