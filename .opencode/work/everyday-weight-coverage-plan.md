# Everyday inventory weight coverage

Revision: 1 — proposed; implementation and deployment not authorized.

## Objective

Expand the existing single-player, per-instance, carried-inventory 99% weight reducer to useful everyday materials, bedding and cooking implements, without supporting weapons or changing native food, fluid, fuel, reload or collection behavior.

## Scope

- Add exactly 65 verified B42.21 Normal full types, taking the existing catalog from 207 to 272 unique entries.
- Include Sheet rather than silently deferring the user's main example. Preserve its native fuel duration through a narrowly scoped Lua integration.
- Retain existing catalog memberships, runtime exclusions, multiplier 0.01, recursive inventory traversal, reconciliation interval and restoration contracts.
- Modify only the eight files specified below. Preserve all preexisting dirty work. Metadata/display version remain unchanged under the present no-version-change authorization; release/version authorization is separate.

### Non-goals

- No weapon support, Food/Drainable/InventoryContainer support, new clothing support, empty fluid-container additions, global script-item mutations, customWeight writes, persistent snapshots, Java/Gradle changes, save remediation, deployments or private save inspection.
- No claim of universal inventory coverage, multiplayer/mod compatibility or elimination of encumbrance from excluded items.
- No general redesign of existing tracked-item mutation handling. Existing empty-fluid catalog entries and clothing behavior are separate concerns, not expanded here.

## Source Evidence

Repository paths below are project-relative; line numbers are observations, not stable identifiers.

- `mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua`: `readWeights`/`writeWeights` lines 42–56 read back both native getters; `eligibility(item)` 82–122 requires catalog membership and rejects HandWeapon, Food, DrainableComboItem, InventoryContainer, preexisting customWeight, nonempty fluid and unavailable safety checks. `applyItem(item)` 124–149 snapshots instance actual/display weights; `restoreItem(item)` 151–166 restores/retains failed snapshots. `reconcile(player)` 186–204 restores failed/departed instances; it does NOT recheck eligibility of tracked instances. `apply()` 210–222 and `onPlayerUpdate(player)` 224–242 start/repeat scanning; death restores at 244–247. Three existing event registrations only.
- `mods/modelus/common/media/lua/shared/weight-reducer/WeightReducerCatalog.generated.lua`: lines 1–3 already identify direct Lua maintenance despite filename; lines 9–231 contain seven families/207 types; lines 233–243 derive `ITEMS` and `_lookup`. No active generator required. Runtime consumers use `WeightReducerCatalog_Generated` and its existing require path.
- `tests/lua/catalog_guard_test.lua`: family counts line 17; totals lines 36,43,49; membership/projection/duplicate and five forbidden fuel-type checks; keep ammo assertions intact.
- `tests/lua/weight_reducer_runtime_test.lua`: count at line 38; `makeItem(fullType, actual, weight, options)` lines 56–90; fixtures already exercise setter verification, nested containers, failed restoration, repeated scans, death and excluded classes.
- `tests/lua/run.lua`: compatibility shim lines 1–15; syntax path lists and suite entries include catalog/runtime. Add new helper/test to those existing lists.
- `README.md:14`: already documents directly maintained Lua, partial instance-only 1% weights, exclusions, recursive carried bags and delayed restoration. `deploy.ps1` already copies Lua directly and rejects compiled payloads; no change needed.
- Inactive `java/src/main/java/com/modelus/validation/LuaFallbackGenerator.java:50–97` uses stale Java catalog and `%.1f`; Java catalog multiplier is 0.1. Do NOT invoke or extend it. `java/build.gradle:1–3` marks Java inactive.

Native root: `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid`. `projectzomboid.jar` Core initializer verifies version 42.21. Read-only javap inspected native classes; no Java implementation is proposed.

- `media/scripts/generated/items/normal.txt`: Sheet 10516–10526; Plate 3795–3803; cooking utensils approximately 3319–4388; materials 1120–1767,3414–3759,7381–7390,8469–8516,9149–9392,10316–10777; tools 3492–3523,3738–3746,10728–11302. Every addition below declares `ItemType = base:normal`, without fluid components or OnCreate callbacks. Fourteen additions have fuel/tinder tags, listed below.
- `media/scripts/generated/items/weapon.txt`: Pan 4074, Fork 16257, Spoon 18463 are HandWeapon, not supported cookware. Normal Plastic/Wooden alternatives are distinct full types. Pot normal.txt 4008–4034 and Bowl 3770–3793 have fluid components; neither is added.
- Native `Item` factory maps NORMAL to ComboItem; ComboItem has no overridden weight methods. InventoryItem getters/setters read/write instance fields; neither setter sets customWeight. Save writes the actual-weight override only with customWeight=true (save offsets 530–568); load resets customWeight and only restores custom override under flag 128 (load offsets 702–742). Do not add persistence based on an unverified restart bug.
- Native Clothing.getWeight derives wetness-weight; generic snapshot verification is not a valid basis for expanding Clothing. No clothing additions in this plan.
- `media/lua/shared/Camping/ISCampingMenu.lua:63–85`, `ISCampingMenu.getFuelDurationForItemInHours(item)`: selects legacy cap in category-light/category-fuel/type-light/type-fuel order; burnRatio defaults to local 2/3, uses positive `getFireFuelRatio()`, otherwise clothing/container/literature/map ratio 0.25; returns `min(cap,actualWeight*ratio)` or the uncapped product. The minutes helper and actual fuel/tinder actions dynamically call this function. Direct weight reduction otherwise makes Sheet burn for 0.15 rather than 15 minutes.
- Camping module requires client `Camping/CCampfireSystem`; fuel globals originate in server `Camping/camping_fuel.lua`. Single-player client installation must validate availability, never assume event callback order.
- `media/scripts/generated/recipes/recipes_baking.txt:132–148,242–252,274+,334+` consume empty cookware into preparations. Native EvolvedRecipe.addItem creates fresh results and never copies weight; CraftRecipeData only inherits under explicit InheritWeight, whose sole installed script occurrence is excluded FishFillet (`recipes_cooking.txt:676`). Empty cookware is therefore included; resulting Food remains excluded. In-game lifecycle confirmation is still required.

Baseline actually executed: Lua 5.5.1; `lua tests/lua/run.lua` exit 0, all 42 syntax checks, reducer 59 assertions, catalog 877, AutoEat 103, AutoReload 110, AutoLoot runtime 322. Optional AutoLoot parity ran zero scenarios because its baseline fixtures/environment were unavailable; do not describe this as passed parity. Before planning, 13 tracked files were dirty plus six untracked Lua files; no source changes were made during investigation.

## Architectural Decisions

1. **Bounded exact catalog, not category wildcard.** All 65 additions below are verified Normal classes. Display categories cross weapon/fluid/mutable boundaries; a wildcard cannot provide the same safety. Keep existing global/filename to avoid migration and modify the existing Lua truth, not legacy Java.
2. **Compensate fuel using original snapshots, not temporary item mutation.** A client helper wraps exactly the native hours function. It delegates untouched for untracked items; for tracked items it uses the original actual weight and otherwise the verified native formula. Do not temporarily restore/reduce items during fuel queries, change native eligibility predicates, or blanket multiply the final duration by 100: legacy caps make that incorrect.
3. **Fail closed for the 14 newly added combustible types.** Reduction of those types requires a successfully installed/validated fuel integration. Noncombustible additions and baseline catalog remain usable if Camping cannot load. The wrapper uses snapshots for any tracked type, also protecting existing tracked fuel items without adding types or compensation metadata. Do not retroactively broaden class eligibility.
4. **No new mutable classes or persistence.** Empty cookware results are separate native instances; Food is never reduced. Restoration and scanning stay unchanged. Fresh-session native instances start from native weights and are reduced once again. This claim must be verified on a disposable test save; no migration of historical data is indicated by the inspected native format.
5. **No version/deploy operation in this authorization.** Release version policy must be reconciled by the orchestrator before any release; do not silently bump existing dirty metadata.

## Implementation Steps

### S1 / PLAN-001 — Extend the authoritative Lua catalog

- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/shared/weight-reducer/WeightReducerCatalog.generated.lua`.
- **Symbol:** `WeightReducerCatalog_Generated.ITEMS_BY_FAMILY`, new `FUEL_DEPENDENT_TYPES` boolean lookup.
- **Location:** Existing family table lines 9–231, derived projections lines 233–243.
- **Change:** Preserve all existing entries/memberships and add the following exact full types (every name below has the `Base.` prefix). Do not reorder families for a promised ordering contract: current projection uses pairs.

  New KITCHEN (31):
  `P38 JarLid Chopsticks Plate BakingPan BakingTray MuffinTray CocktailUmbrella Corkscrew CuttingBoardPlastic CuttingBoardWooden GrillBrush KitchenTongs OvenMitt Spatula Timer TinOpener BastingBrush Whisk Ladle CheeseGrater Strainer SkewersWooden PizzaCutter BottleOpener BottleOpener_Keychain PlasticFork PlasticKnife PlasticSpoon WoodenFork WoodenSpoon`.

  Extend METAL by 13, to 41:
  `SteelBlock IronBlock CopperSheet SmallCopperSheet CopperScrap AluminumScrap BrassScrap IronScrap SteelScrap NutsBolts Doorknob Hinge Aluminum`.

  Extend TOOLS by 6, to 39:
  `MeasuringTape KnittingNeedles Pliers RubberHose SmallSaw ViseGrips`.

  New MISC (15):
  `CheeseCloth String Scotchtape Tarp TarpPiece Pillow Pillow_Crafted Sheet SheetRope Buckle Button BurlapPiece Sponge Paperclip PaperclipBox`.

  `FUEL_DEPENDENT_TYPES` contains exactly these 14 new full types with true values:
  `Chopsticks CuttingBoardPlastic CuttingBoardWooden OvenMitt SkewersWooden WoodenFork WoodenSpoon Tarp TarpPiece Pillow Pillow_Crafted Sheet SheetRope Sponge`.

  Keep multiplier 0.01. Derive existing ITEMS/_lookup as before. Do not duplicate already present Nails/Screws/SheetMetal/SmallSheetMetal/ScrapMetal/Twigs/Rope/GardenSaw/Saw/Needle/Tongs.
- **Dependencies:** None.
- **Verification:** 272 unique types; nine families with WOOD18/METAL41/TOOLS39/GARDENING16/WEAPONS29/AMMO27/FOOD56/KITCHEN31/MISC15; exactly 65 new members and 14 compensation-gated entries.

### S2 / PLAN-002 — Install native-equivalent snapshot-aware fuel compensation

- **Action:** Create.
- **File:** `mods/modelus/common/media/lua/client/weight-reducer/WeightReducerFuel.lua`.
- **Symbol:** new global/module table `WeightReducerFuel`, `WeightReducerFuel.install(reducer)` returning boolean.
- **Location:** New client-only helper; no new event registration.
- **Change:** Require `Camping/ISCampingMenu` inside install under pcall. Validate global ISCampingMenu, its hours function, and all four native category/type fuel tables before changing anything. Return false without wrapping on unavailable dependencies; allow later install attempts. Successful repeated calls must be no-ops returning true, not nested wrappers. Capture original hours function and install one wrapper. For nil/untracked items call the captured function directly with the original arguments and return values. For a tracked item with a numeric snapshot.actual, use that weight in the exact native formula recorded in Source Evidence. Include retained, unverified snapshots after failed rollback/restoration because the live item may still be reduced. Do not change item fields, snapshots, customWeight, global fuel tables, isValidFuel/isValidTinder/shouldBurn, or action scheduling. Only this new client module may require Camping. Do not add a server-side require of a client system.
- **Dependencies:** Existing reducer snapshot contract; S1 needed for final integration, not isolated helper implementation.
- **Verification:** Native-equivalent tracked duration and identical untracked delegation; installation failure is nonmutating/retryable; installed function identity is stable across repeated successful calls. Sheet 15 minutes, SheetRope12, Chopsticks5 despite reduced actual weights. Native class ratio and legacy minimum ordering retained.

### S3 / PLAN-003 — Gate newly combustible additions before mutation

- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua`.
- **Symbol:** `WeightReducer.applyItem(item)`; private new `ensureFuelSupport()`.
- **Location:** Immediately after existing eligibility and tracked-item early return, before readWeights/snapshot/setters at approximately 125–129.
- **Change:** For a type in the catalog's FUEL_DEPENDENT_TYPES only, synchronously pcall require `weight-reducer/WeightReducerFuel`, then require its global install function and successful boolean result from `install(WeightReducer)`. If any operation fails, emit a deduplicated exclusion reason through existing exclusion helper and return false BEFORE snapshot, setter or successful-change count. Do not cache failures permanently: later scans retry. Successful installation remains idempotent in S2. Do not eagerly load client code at shared-file load time. Non-gated types follow the current path unchanged. Leave eligibility, mutation/rollback, _tracked schema, restoration, nested traversal, events, tick interval and first-scan behavior unchanged.
- **Dependencies:** S1,S2.
- **Verification:** Missing Camping support leaves Sheet at both original weights, untracked and count unchanged, while Plate still reduces. Once dependencies become available, next reconcile reduces Sheet exactly once with correct fuel duration. Direct applyItem calls cannot bypass the gate. No new events or script/global weight mutations.

### S4 / PLAN-004 — Lock exact coverage and instance lifecycle

- **Action:** Modify.
- **File:** `tests/lua/catalog_guard_test.lua`; `tests/lua/weight_reducer_runtime_test.lua`.
- **Symbol:** family/count/projection assertions; existing makeItem fixture and reducer isolated environments.
- **Location:** Guard lines 17–49; runtime initial count line38 and existing lifecycle scenarios.
- **Change:** Assert exact S1 families, total272 and all 65 explicit added types (not just counts). Assert all preexisting memberships retained; compare an explicit baseline fixture containing the current207 family lists, kept locally in this test rather than another production catalog. Assert FUEL_DEPENDENT_TYPES exactly14, subset of additions, all true. Retain five forbidden fuel entries and ammo assertions. Replace the repeated flat lookupCount assertion with actual flattened cardinality. Update reducer initial catalog count only. Extend fixtures to load real S2 helper with stub Camping globals, not an always-true fake gate. Iterate all65 new types as ordinary instances: actual/display multiplied0.01, repeated reconcile does not call setters again, leaving inventory restores both. Add nested Sheet/Plate, same-type external unchanged, death restoration, nonempty-fluid/preexisting-custom/class-failed/new-type HandWeapon/Food/Drainable/Container instances not changed. Add gate failure/retry and setter rollback on Sheet. Keep all existing rollback/death/first-scan/nested-cycle tests, plus assertions customWeight/modData/script setters remain untouched. Do not relax existing exclusions to make fixtures pass.
- **Dependencies:** S1–S3.
- **Verification:** Targeted cases assert their specific weight/count/tracking effects; full existing runtime and guard suite pass without changing unrelated fixtures or auto-feature production code.

### S5 / PLAN-005 — Test compensation and include it in the Lua runner

- **Action:** Create test; Modify runner.
- **File:** `tests/lua/weight_reducer_fuel_test.lua`; `tests/lua/run.lua`.
- **Symbol:** new isolated fuel test suite; existing syntax-path and suite arrays.
- **Location:** New test; runner existing lists near lines32–59 and91–92.
- **Change:** Use the real helper/reducer snapshot contract in isolated environments. Test nil/untracked delegation with a sentinel and call count; tracked Sheet1.0/ratio.25/legacy.25 => .25hours, SheetRope.8/ratio.25 => .2hours, Chopsticks.2/default2/3/cap5/60 =>5/60hours; tracked Plate/default/no cap; category lookup precedence; positive ratio vs class fallback; each Clothing/InventoryContainer/Literature/Map fallback branch; actual fields/custom flags and snapshots unchanged by queries; repeated install function identity; absent/throwing require, missing function and each missing fuel table => false/no wrapper; dependency recovery => true; retained unverified snapshot still uses original actual weight; restored/untracked item delegates again. Use tolerance1e-6 for numeric comparisons. Add new production/helper-test paths to existing syntax list and new suite to runner. No shell or Java prerequisites.
- **Dependencies:** S2,S3.
- **Verification:** `lua tests/lua/run.lua` executes the new suite; errors in formula, min cap, lookup precedence, reinstallation or failure gate each produce a failing assertion.

### S6 / PLAN-006 — Document bounded support and perform authorized verification

- **Action:** Modify documentation; execute nonmutating verification. No deployment.
- **File:** `README.md`.
- **Symbol:** existing weight-reducer feature description near line14.
- **Location:** Same feature section; preserve unrelated dirty documentation.
- **Change:** Document272 catalog entries as candidates, not272 guaranteed runtime reductions;65 new Normal additions; examples Sheet/Plate/empty BakingPan/materials and Plastic/Wooden utensils; explicitly Pan/Fork/Spoon weapons, Bowl/Pot fluids excluded. Describe Sheet's fuel-duration preservation and fail-closed Camping dependency. State no clothing/food expansion and no customWeight/persistence writes. Keep Lua source-of-truth instruction; do not suggest legacy generation. Record test commands and bounded manual scenarios below in the implementation report, not as claims already completed.
- **Dependencies:** S1–S5.
- **Verification:** Review diff restricted to these eight files; no metadata/display version, deploy script, Java or other feature modifications. Execute syntax command and full Lua runner below. Manual game validation requires separate authorization to use a disposable test save and load the proposed payload; if unavailable report pending rather than complete/release-ready.

## Acceptance Criteria

### AC1 — Exact bounded expansion
- Assertion: existing207 unchanged plus precisely65 S1 types, nine families/272 unique lookup and flat entries; multiplier0.01; guard checks exact membership and compensation subset.
- Verification: S4 catalog assertions, native definition comparison against installed42.21 scripts.

### AC2 — Instance-only behavior and restoration
- Given each new eligible instance is carried directly or inside a carried bag, and an identical external instance exists;
- When reconciled, repeatedly reconciled, transferred outside, or player dies;
- Then only carried instances get0.01 of both weights once; external instances and script definitions remain unchanged; departure/death restore snapshots; setter failure retains existing rollback rules.
- Verification: S4 tests and disposable-save scenarios below.

### AC3 — Native fuel outcome remains unchanged
- Given tracked Sheet/SheetRope/Chopsticks and untouched counterparts;
- When duration is queried or native add-fuel action is queued;
- Then duration equals the native original-weight result (15/12/5minutes respectively), including native caps, while inventory weight stays1%; native fuel/tinder/equipment/favorite filtering is unchanged.
- Verification: S5 formula/immutability tests; in-game displayed and actual fuel increase.

### AC4 — Dependency failure is safe and recoverable
- Given absent/failed Camping dependencies;
- When applying to Sheet and Plate;
- Then Sheet has no snapshot/setter/count change, Plate follows baseline reduction; a later valid installation permits Sheet exactly once, without stacked wrappers.
- Verification: S4/S5 failure, retry and identity tests.

### AC5 — Unsafe classes and native cooking outputs remain excluded
- Given Pan/Fork/Spoon, Pot/Bowl, Food/drainable/container/custom-weight examples, and new empty cookware;
- When collected and a cake/pie/cookie/biscuit recipe transforms cookware;
- Then no excluded-class addition occurs; empty listed cookware reduces, resulting native food has ordinary fresh-instance weight/custom state, is not tracked, and native eating/cooking works. Empty returned cookware is independently eligible, never assigned a food snapshot.
- Verification: S4 exclusion fixtures and native recipe/in-game output comparison; native food result check cannot be certified solely by generic Lua mocks.

### AC6 — Restart and integration safety
- Given a disposable test save with a reduced Sheet/Plate and no native customWeight before reduction;
- When saved, quit and loaded with the mod, then compared after removing/transferring the item in a controlled second test;
- Then no compounded1% reduction, persistent customWeight override or invisible residual reduction occurs; script weights unchanged; native restoration works. Existing reload/unjam, AutoLoot and AutoEat still operate.
- Verification: native save/getter evidence plus actual disposable-save session; existing Lua regression suites. Crash testing only if explicitly authorized on disposable data; do not manipulate private saves or assert tested crash safety.

### AC7 — Authorized scope preserved
- Assertion: implementation diff is only S1–S6 eight files; no Java, metadata/display version, deployment, game/save modifications without separate authorization. Current dirty feature changes retained rather than reset.
- Verification: baseline-aware final diff review and implementation report listing each step/test/manual check.

## Verification Strategy

From repository root:

```sh
lua -v
lua -e 'for _,p in ipairs({"mods/modelus/common/media/lua/shared/weight-reducer/WeightReducerCatalog.generated.lua","mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua","mods/modelus/common/media/lua/client/weight-reducer/WeightReducerFuel.lua","tests/lua/catalog_guard_test.lua","tests/lua/weight_reducer_runtime_test.lua","tests/lua/weight_reducer_fuel_test.lua","tests/lua/run.lua"}) do assert(loadfile(p)) end'
lua tests/lua/run.lua
git diff --check
git diff --stat
```

- AC1–AC5: named Lua fixtures above; check new suite actually executed, not merely syntax-checked. No compiled artifacts produced.
- AC6: full runner preserves AutoEat, AutoReload/unjam, AutoLoot and other existing suites. Optional AutoLoot parity remains unverified unless its independent baseline fixture is supplied; record skip explicitly.
- Authorized in-game only, fresh disposable single-player42.21 save: spawn/obtain new Sheet, SheetRope, Plate, BakingPan/BakingTray/MuffinTray, one new metal and plastic utensil, excluded Pan/Fork/Spoon/Pot/Bowl; record original and carried actual/display/custom state. Test direct/nested pickup, drop, equip/hotbar where native permits, transfer, death; wait at most30 player-update callbacks after changes. No assumption that ordinary equipped multiplier changes the0.01 base target.
- Compare fuel preview and actual campfire fuel increment for Sheet15, SheetRope12, Chopsticks5 minutes; unchanged original counterparts are controls. Use fuel permitted by native menu, not forced acceptance.
- Perform native cookware preparation/cooking/return cycle and compare resulting Food weights to unmodified fresh output; food consumption and AutoEat unchanged. Test loaded firearm reload/unjam and AutoLoot collection with excluded items as controls, not as newly supported types.
- Save/restart and transfer control for AC6. No user saves, installs, deployments or game state touched until separately authorized. Missing game evidence blocks release-complete verdict, not source planning.

## Risks and Open Questions

- **Approval required:** source implementation, disposable in-game test setup, deployment and release/version are distinct authorizations. No implementation has started. Existing user restriction against uncontrolled version changes means no bump in this revision; ordinary repository release policy still requires explicit reconciliation before shipping.
- Fuel helper mirrors a verified42.21 native formula including local default2/3. Future game updates require comparison; do not claim arbitrary-build compatibility. Other mods are unsupported.
- Existing tracked instances can become ineligible or change weight without revocation. This preexisting limitation is not solved here; the new exact Normal/nonfluid set and verified fresh-output recipes avoid knowingly extending that path. Unexpected in-game mutation means stop and revise, not broaden guards speculatively.
- All65 candidates were verified for item class/metadata and key native action paths, not every possible game action. Crafting/cooking/fuel/restart manual acceptance remains mandatory; mocks do not establish native lifecycle safety.
- Existing catalog includes excluded weapons/foods/drainables and some fuel types. Counts describe candidates; no promise of every entry reducing. Snapshot-aware wrapper protects duration of already tracked fuel types too, without changing eligibility.
- Historical saves do not require SQL/backfill: this is local game data, no tenant/PostgreSQL model; native format does not serialize ordinary setter-only overrides. If an existing custom-weight contamination is discovered, stop and design controlled game-data remediation separately; do not alter it under this plan.

Completion gate: target changes, helper contract, family membership and tests are explicit and source-grounded; no implementation architecture is delegated. Native lifecycle verification and release authorization remain explicit gates rather than fabricated results.
