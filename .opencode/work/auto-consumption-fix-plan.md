# Auto consumption compatibility fix

Revision: 2 (implementation-ready proposal; approval and implementation authorization pending)

## Objective

Restore automatic consumption of eligible carried food and drinks on installed Project Zomboid 42.22.2, following the reported Modelus 0.14.0 failure with hunger and thirst at 1. Distinguish selection, dispatch, native action acceptance, native completion, and actual consumption.

## Scope

- Correct only demonstrated consumption compatibility defects.
- Preserve food eligibility, normal-food-before-chips ranking, portions, thresholds, polling, local-player scope, and canned-output identity checks.
- Cover native fluid-container beverages as well as the existing hydrating Food path.
- Exercise Auto Tidy enabled and disabled without assuming it caused the reported failures.
- Add portable Lua tests and installed-native-source checks, synchronize the patch version, and verify deployment only after approval.

### Non-goals

- No Java, bridges, compiled artifacts, Gradle, multiplayer, or other-mod compatibility.
- No changes to installed game sources, save data, hunger/thirst values, native durations, or action validity rules.
- No unrelated food-policy expansion, Auto Tidy redesign, scheduling framework, or deployment rewrite.
- No claim that successful construction, a nonthrowing dispatch, or queue insertion proves consumption.
- No new automatic opening/crafting flow for sealed fluid containers that cannot currently be emptied; skip those candidates. Existing canned-Food opening remains unchanged.

## Source Evidence

### Reported run and deployment

- `/mnt/c/Users/jesu_/Zomboid/console.txt:58,70` identifies game version `42.22.2`, revision `3d39148846`.
- Lines 1121–1173 repeatedly report `hunger=1 eating Base.Crisps4`, followed by `queued ISEatFoodAction`, interspersed with idle/busy checks. Lines 1128,1131,1148,1152,1155 report `thirsty but no valid drink found`. There is no consumption-related exception in this window.
- These records do not include item IDs, source containers, action validity/completion, remaining quantity, or before/after thirst. Repeated full types do not prove repeated attempts on one identical instance. Hunger alone does not establish whether the debug test locks stats.
- Byte comparisons returned zero for repository versus deployed `AutoEat.lua` and `AutoDrink.lua`; a subsequent recursive diff of the entire `common/media/lua` tree also returned zero, including Auto Tidy. The `42` override directory contains only icons/posters. Both repository and deployed `common/mod.info` report `0.14.0`. The working tree was initially clean.

### Current Lua execution and tests

- `mods/modelus/common/media/lua/client/auto-eat/AutoEat.lua:29–35`: hunger threshold `0.30`, full-portion boundary `0.60`, polling interval `180`.
- `AutoEat.findBestFood(player)` (271–296) searches nested bags, retains normal food priority above exact chip fallback types.
- `AutoEat.queueEatAction(player, item, hunger)` (304–325) directly constructs `ISEatFoodAction`, adds it without preparing the item's container, ignores the return of `ISTimedActionQueue.add`, and reports `queued` even when acceptance is unknown.
- `onPlayerUpdate(player)` (331–375) checks the local player, updates pending cans, checks normalized hunger, queue idleness, and combat/running state before dispatch.
- `mods/modelus/common/media/lua/client/auto-drink/AutoDrink.lua:23,26`: thirst threshold `0.1`, polling interval `180`.
- `AutoDrink.isAllowedDrink(item, player)` (90–116) requires `instanceof(item, "Food")` and negative `getThirstChange()`. `collectFoodItems` (133–161) also excludes all non-Food items. `queueDrinkAction(player,item)` (192–205) always constructs `ISEatFoodAction`.
- The same log records `Base.WaterBottle: contains fluid` at line 1108. This establishes a fluid-containing bottle existed earlier, not that it was still present, nonempty, safe, or carried when Auto Drink polled.
- `mods/modelus/common/media/lua/client/auto-eat/AutoEatCans.lua:156–192`: successful opening checks exact created output identity, carried containment, eligibility, and current hunger, then delegates to `AutoEat.queueEatAction`. Its pending success describes opening, not proven eating.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyAdapters.lua:52–68` wraps native `onDrinkFluid`, `onDrinkForThirst`, and `eatItem`; `eatItem` receives a player number, the drinking callbacks receive a player object.
- `mods/modelus/common/media/lua/client/auto-tidy/AutoTidyRuntime.lua:235–290` preserves native queue returns; direct automatic action additions run without a tidy operation context and may abort an existing transaction, but are still forwarded. `withOperation` (293–320) wraps supported native operations; `update` (322–382) requires authoritative settlement rather than queue disappearance.
- `tests/lua/auto_eat_runtime_test.lua:newScenario` (54–115) currently appends to its `queued` array inside the constructor and mocks queue `add` as a no-op. Existing passing tests prove selection/arguments, not native queue acceptance, container preparation, completion, or consumption.
- `tests/lua/auto_eat_cans_runtime_test.lua` tests exact output and cancellation using a mocked `queueEatAction`; preserve that contract.
- `tests/lua/run.lua:18–87,100–131` registers syntax files and suites. Auto Drink currently has no registered syntax/runtime suite.
- `tests/lua/auto_tidy_vanilla_test.lua` uses `MODELUS_VANILLA_LUA_DIR`, executes the actual installed queue and transfer methods with engine doubles, and explicitly skips without the variable.
- `mods/modelus/common/media/lua/client/ModelusMainScreen.lua:17` displays `Modelus v0.14.0`; `mods/modelus/common/mod.info:7` is the authoritative `modversion`.

### Existing deployment contract

- `deploy.ps1:Get-ModelusVersion` (5–23) checks metadata/display agreement; `Assert-LuaPayload` (25–47) rejects compiled payloads and Java/Gradle dependencies.
- `deploy.ps1:49–54` supports `-ValidateOnly`; 56–79 resolves the Windows profile correctly under WSL; 85–117 stages, validates, backs up, and replaces the installed Lua mod.
- `tests/deploy_validation_test.ps1` checks valid payloads, no deployment during validation, compiled/bridge rejection, and version mismatch rejection in a temporary fixture.
- Lua, PowerShell Core, Windows PowerShell, and `wslpath` are available. No deployment or application modification was performed during investigation.

### Installed game — verified primary sources

Native root: `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua/`. Paths in this subsection are relative to that root.

- `shared/TimedActions/ISEatFoodAction.lua:13–34`: `isValidStart()` requires `FOOD_EATEN < 3`; `isValid()` requires direct root-inventory `contains(item)` in the nonclient branch, or `containsID(item:getID())` in the client branch. `complete()` (173–175) calls `character:Eat(item,percentage,useUtensil)`; `perform()` (155–170) advances the queue without eating. `serverStop()` (141–152) can apply native partial consumption, but also requires root containment.
- Independent `javap` inspection of installed `projectzomboid.jar` confirms `ItemContainer.contains(InventoryItem)` delegates to direct `ArrayList.contains`, not recursive lookup. Explorer also inspected nonrecursive `containsID`, recursive `getItemById`, and the engine's validity/stop dispatch. Thus recursive selection plus direct eat dispatch is a demonstrated defect for nested items, not proof that the logged chip was nested.
- `client/ISUI/ISInventoryPaneContextMenu.lua:3552–3618`: `eatItem(item,percentage,playerNumber,openingRecipe,eatPercentage)` resolves the player, calls `transferIfNeeded` first, handles eating masks/required items, then queues `ISEatFoodAction`; native return actions follow. `transferIfNeeded` (1910–1917) uses the item's immediate container and queues a native transfer to the player's root inventory.
- Same menu file (2258–2273): `onDrinkFluid(item,percent,playerObj,openingRecipe,realItem)` transfers first, optionally crafts, handles the mask, queues `ISDrinkFluidAction:new(playerObj,item,percent)`, and requests native return. For directly usable carried fluids, call it with `(item,1,player,nil,item)`.
- `shared/TimedActions/ISDrinkFluidAction.lua:5–23` requires a nonempty fluid component, `FOOD_EATEN < 3`, and direct containment for carried items. `update()` (26–29) can consume progressively before completion. `updateEat(delta)` (109–119) requires root containment and invokes `character:DrinkFluid`; `complete()` (104–106) settles the remaining requested fraction. Constructor (126–177) requires an explicit fraction and captures the starting fluid ratio.
- Menu `doDrinkFluidMenu` (2276–2337) verifies a usable opening recipe or `canPlayerEmpty()`, capacity at most `3.0`, and relevant fullness limits. Its All option uses fraction `1`; do not invent uses-based or hydration-conversion arithmetic.
- Menu `onDrinkForThirst` (2359–2369) references undeclared `item` in both optional crafting and unconditional native return. Avoid this callback and the legacy `ISDrinkFromBottle` uses-based path; do not patch the game.
- Installed `FluidContainer` public/bound APIs were independently verified with `javap`: `isEmpty()`, `canPlayerEmpty()`, `getAmount()`, `getCapacity()`, `getProperties()`, `isTainted()`, `isPoisonous()`, `getPrimaryFluid()`, `isCategory(FluidCategory)`, `isAllCategory(FluidCategory)`. Bytecode proves `isCategory` matches **any** contained fluid and `isAllCategory` requires **every** contained fluid; checking only the primary fluid would miss dilute alcohol/hazardous mixtures.
- Bound `SealedFluidProperties` methods include `getThirstChange()`, `getAlcohol()`, `getPoison()`, and **`getFoodSicknessChange()`**, not `getFoodSickness()`. `Fluid:getFluidTypeString()` and categories `Beverage`, `Water`, `Alcoholic`, `Hazardous`, `Poisons` are verified. `LuaManager$Exposer` registers `FluidContainer`, `FluidCategory`, and `SealedFluidProperties`; live Kahlua invocation still requires the live check below.
- `media/scripts/generated/items/normal.txt` at game root defines actual `Base.Pop`, `Base.Pop2`, `Base.Pop3` (7025–7100) as `base:normal` with fluid components; `Base.WaterBottle` (13346–13373) is `base:normal`, capacity `1.0`, filled with water/carbonated water. Use these actual types in live tests; `WaterBottleFull` is the observed world model name, not the verified item declaration.
- Native fluid scripts `media/scripts/generated/fluids.txt:3–53` classify clean water/carbonated water as both Beverage and Water, and tainted water as Hazardous as well. `fluids_Beverages.txt:206–239` defines SodaPop as Beverage with negative thirst change.
- `client/ISUI/ISCraftingUI.lua:9–22` queues native return using the item's source container captured during callback construction; return actions allow missing consumed items and skip Disorganized characters.
- The explorer's temporary reproduction modeled native semantics rather than loading native action implementations. Treat its output as a model demonstration only. Revision 2 explicitly requires regression tests executing actual installed action methods.

## Architectural Decisions

1. **Keep the fix in existing Lua consumption modules.** Preserve public `AutoEat.queueEatAction(player,item,hunger)`, `AutoDrink.isAllowedDrink(item,player)`, `AutoDrink.scoreDrink(item)`, and `AutoDrink.findBestDrink(player)` signatures. Do not add an action framework, Java dependency, or cross-feature scheduler.
2. **Preserve existing food policy.** Correct execution/preparation independently of selection. Do not broaden the food allowlist or change portions, priorities, thresholds, or poll intervals to conceal a dispatch defect.
3. **Do not bypass installed Auto Tidy operation adapters.** Resolve supported native menu callbacks at dispatch time rather than caching pre-wrapper references. Routing automatic consumption through those callbacks intentionally lets existing Auto Tidy adapters observe the supported operation; document and test that integration rather than silently preserving the old direct-action bypass. No Auto Tidy implementation redesign is authorized. Do not disable Auto Tidy, reset its queues, replace its completion wrappers, or assume its transaction abort means a native action was suppressed.
4. **Retain hydrating Food support independently of strict Auto Eat eligibility.** A valid hydrating Food may remain an Auto Drink candidate even when it is not an allowed prepared meal. Do not route drink eligibility through `AutoEat.isAllowedFood`.
5. **Keep diagnostics honest.** Selection and successfully submitted requests are not completed consumption. Do not add a success message based solely on constructor calls, protected-call success, or queue insertion. Native effect calls with doubles and live engine effects must be reported separately.
6. **Use the existing deployment contract unchanged.** A patch release is `0.14.1` in metadata and display. Deployment is authorized only after plan approval and successful automated verification. It does not constitute live runtime acceptance, which requires a restart and recorded in-game checks.
7. **No historical-data migration.** The proposed correction concerns transient selection/action dispatch; no demonstrated persisted corruption requires repair. Do not edit saves or fabricate successful past actions.
8. **Delegate preparation/execution to current native operations.** Use `eatItem` for food and `onDrinkFluid` for fluid drinks, including mask and return handling, rather than adding another transfer/action abstraction. `AutoEat.queueEatAction` retains a boolean result meaning request submission without error, not acceptance or consumption. This preserves its previous practical contract without overstating it.
9. **Use conservative, content-based fluid safety.** Require every fluid to be Beverage; reject any Alcoholic, Hazardous, or Poisons category, tainted/poisonous mixtures, positive alcohol/poison/food-sickness effects, nonhydrating contents, unusable sealed components, and capacity over 3 L. Validate numeric values and fail closed when a required new fluid API fails. Preserve existing Food eligibility checks independently.
10. **Keep full-drink semantics and native partial effects.** Submit fraction `1`, as the old Food drink path did; use native progressive consumption and cancellation behavior, not custom stat updates or rollback. Native fullness gating is respected, including water when the native timed action itself refuses to start. Existing thirst comparison remains `>= 0.1`, not a new threshold.
11. **Keep public selection results stable.** `findBestDrink` still returns the original carried item, not a descriptor. New fluid helpers remain local to AutoDrink. All-water fluid contents are fallback tier 1 regardless of bottle label; otherwise retain existing preference keywords, additionally considering the native primary-fluid type string. Safety always considers all contents, never merely the label or primary fluid.

## Implementation Steps

### S1 - Submit automatic food through the native prepared operation

**PLAN-001 — Correct root-inventory preparation for food**

**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-eat/AutoEat.lua`.
- **Symbol:** `AutoEat.queueEatAction(player, item, hunger)`; `onPlayerUpdate(player)` selection diagnostic.
- **Location:** Existing require block around 26; dispatch at 304–325; selection log at 374.

**Change**
- Explicitly require `ISUI/ISInventoryPaneContextMenu` using the game's normal Lua module path.
- Keep `portion=0.5` below hunger `0.60`, otherwise `1`. Before submission, require native `FOOD_EATEN` moodle below `3`; if unavailable/error, log a debug refusal and return `false`, without building work. Apply the same check in `onPlayerUpdate` before food selection/canned fallback so a full player does not begin unnecessary can opening; retain the dispatch check for callers completing an already-opened can.
- In the existing protected dispatch, resolve the current `ISInventoryPaneContextMenu.eatItem` function at call time and invoke exactly once as `eatItem(item,portion,player:getPlayerNum(),nil,nil)`. Return `false` if missing or throwing, `true` after nonthrowing submission. Do not directly construct/add an eat action or directly transfer/edit the inventory.
- Replace “eating”/“queued ISEatFoodAction” assertions with “selected food”/“submitted native eat request”; log selected full type, exact item ID, requested fraction, and whether the source is root or another carried container. Do not emit consumed/completed status.
- Preserve selection, thresholds, guards, polling, and `AutoEatCans` calls. Do not replace canned opening callbacks or change the meaning of its opening-success state.

**Dependencies**
- None.

**Verification**
- Runtime forwarding tests prove exact item identity, player number, fractions, missing/throwing callback refusal, and fullness refusal.
- Native-source regression proves nested selection alone is invalid, native preparation transfers before execution, and actual `complete()` invokes `Eat` on that same instance.
- Existing policy/can suites retain their assertions. No direct automatic `ISEatFoodAction:new` dispatch remains in this function.

### S2 - Recognize safe B42 fluids and dispatch the correct native action

**PLAN-002 — Add the fluid candidate branch without losing Food drinks**

**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/auto-drink/AutoDrink.lua`.
- **Symbol:** New local `describeFluidDrink(item)`; existing `drinkTier(item)`, `collectFoodItems(container,out)`, `AutoDrink.isAllowedDrink(item,player)`, `AutoDrink.scoreDrink(item)`, `AutoDrink.findBestDrink(player)`, `queueDrinkAction(player,item)`, `onPlayerUpdate(player)`.
- **Location:** Selection at 57–125, collection at 133–161, dispatch at 192–205, poll at 211–250.

**Change**
- Explicitly require `ISUI/ISInventoryPaneContextMenu`. Rename the local collection helper to `collectDrinkItems(container,out)` and recurse as before, retaining original Food instances and items with a fluid component; never collect floor/world containers or transfer bags as proxies.
- Implement protected, read-only `describeFluidDrink(item)` returning `(descriptor,hasComponent)`, where descriptor is `{container,thirstChange,primaryType,allWater}` or nil. Return `(nil,false)` only for a successfully read absent component; return `(nil,true)` for a present but invalid/unsafe component or failed component read. Thus only confirmed absence permits legacy Food fallback.
- Require nonempty contents, finite positive amount/capacity with amount at most capacity and capacity at most `3.0`, `canPlayerEmpty()==true`, and finite negative `getProperties():getThirstChange()`. Do not require `item:isSealed()==false` separately: native directly usable cans/bottles are governed by `canPlayerEmpty()`.
- Require `isAllCategory(FluidCategory.Beverage)` and reject `isCategory` of Alcoholic, Hazardous, or Poisons; reject `isTainted()` or `isPoisonous()`, positive properties `getAlcohol()`, `getPoison()`, or `getFoodSicknessChange()`. Required booleans/numbers must be valid; a thrown/missing binding fails closed. Use the exact verified `getFoodSicknessChange` spelling.
- Populate `allWater` via `isAllCategory(FluidCategory.Water)` and `primaryType` via `getPrimaryFluid():getFluidTypeString()`. For fluid tiering, all-water contents always rank 1; otherwise apply the existing preferred keywords to primary type plus existing item-name/full-type fields, then tier 2. Preserve all existing Food-only tier/safety rules.
- Preserve `isAllowedDrink(item,player)` as boolean and `findBestDrink(player)` as original item/nil. `scoreDrink(item)` keeps `tier*1000 + positive hydration`, reading fluid property thirst for fluid candidates and Food thirst for the legacy branch. Do not add custom units conversions or use script text values as runtime properties.
- Before dispatch, require the same native `FOOD_EATEN < 3` guard. Re-read fluid eligibility at submission. Fluid items call the **current** `onDrinkFluid(item,1,player,nil,item)` exactly once; legacy Food drinks call current `eatItem(item,1,player:getPlayerNum(),nil,nil)`. Do not call `AutoEat.isAllowedFood`, `onDrinkForThirst`, `ISDrinkFromBottle`, `character:DrinkFluid`, or stat setters directly.
- Preserve poll interval, normalized threshold, local-player scope, and busy/combat guards. Use honest selected/submitted diagnostics with item ID/source and `kind=fluid|food`; keep failures attributed to AutoDrink. Do not claim zero consumption after cancellation: native fluid actions may already have consumed progressively.

**Dependencies**
- None; must share the dispatch convention from PLAN-001 without introducing a shared abstraction.

**Verification**
- New runtime tests select non-Food water/soda from root/nested containers and route to the fluid callback, while hydrating Food still uses eatItem.
- Unsafe mixture tests reject a minor alcoholic/hazardous component even when primary fluid and bottle labels look safe.
- Legacy priorities, safety, thresholds, and no-action guards remain testable; no automatic direct eat-action constructor remains here.

### S3 - Replace construction-only food fixtures with dispatch assertions

**PLAN-003 — Make the existing food suite measure the right contract**

**Target**
- **Action:** Modify.
- **File:** `tests/lua/auto_eat_runtime_test.lua`.
- **Symbol:** `newScenario(options)`, `makeFood(fullType,options)`, `test_chips_queue_native_portions`, `test_poll_thresholds_and_guards`; new dispatch-failure/fullness cases.
- **Location:** Fixture 25–115 and portion/poll tests.

**Change**
- Update require handling for the native menu module. Supply stable root/container identities, exact item IDs, player number, and moodle state in fixtures.
- Record native callback invocations separately from constructed/queued actions. Never append to a “queued” record in an action constructor or treat a no-op `add` as execution.
- Keep existing Food eligibility, ranking, recursion, tie, chip fallback, portion, and canned-fallback tests. Preserve zero hunger values in the fixture instead of replacing them with the default.
- Add root and two-level-bag cases at hunger `0.30`, `0.60`, and `1`; assert the exact item/player-number/fraction passed once to the current eatItem callback, not consumed state.
- Add callback missing/throwing, native fullness `3` (including no prepared food with an otherwise available canned fallback), below-threshold hunger, busy queue, combat/running, and nonlocal-player cases. Refusals submit no eat/open request; successful submission alone leaves fixture stats unchanged.

**Dependencies**
- PLAN-001.

**Verification**
- The suite returns nonzero assertions and passes under the normal runner. Constructor-only behavior cannot satisfy its submission assertions.

### S4 - Add fluid and legacy drink regression coverage

**PLAN-004 — Cover B42 drinks, safety, priority, and submission guards**

**Target**
- **Action:** Create.
- **File:** `tests/lua/auto_drink_runtime_test.lua`.
- **Symbol:** New isolated fixture/suite following `auto_eat_runtime_test.lua` and returning an assertion count.
- **Location:** New file.

**Change**
- Provide separate Food and non-Food fluid fixtures, direct parent containers, fluid properties/categories, moodles, `CharacterStat.THIRST`, callbacks, and OnPlayerUpdate capture.
- Assert safe non-Food water, carbonated water, soda, and safe beverage mixtures are found from root and two-level bags. Assert soda/preferred drinks beat all-water fallback in either inventory order; water in a renamed soda bottle remains fallback, while alcohol in a water bottle is rejected.
- Reject empty/no component, no thirst benefit, unemptyable sealed component, capacity over 3 L, invalid numeric values, API exceptions, tainted/poisonous contents, any alcoholic/hazardous/poison-category mixture, positive alcohol/poison/food-sickness effects, and nonbeverage mixtures.
- Assert exact fluid forwarding `(item,1,player,nil,item)` versus Food `(item,1,playerNumber,nil,nil)` and no invocation of the legacy bottle callback/action. Keep rotten/known-poison/alcohol Food rejection and eligible hydrating Food behavior, including a Food that strict Auto Eat would reject.
- Assert 179 updates do not dispatch; update 180 at thirst `0.1` or `1` does; below `0.1`, fullness `3`, busy, combat/running, or nonlocal player does not. Missing/throwing callback refuses without a claimed consumption event.

**Dependencies**
- PLAN-002.

**Verification**
- The suite returns nonzero assertions and fails against the old Food-only implementation for safe non-Food water/soda.

### S5 - Execute installed consumption methods and Auto Tidy integration

**PLAN-005 — Prove preparation and native effects separately from dispatch**

**Target**
- **Action:** Create.
- **File:** `tests/lua/auto_consumption_vanilla_test.lua`.
- **Symbol:** New native-source suite; installed `ISEatFoodAction`, `ISDrinkFluidAction`, `ISInventoryPaneContextMenu.eatItem/onDrinkFluid`, `ISTimedActionQueue`; Modelus consumption modules and Auto Tidy adapters/runtime.
- **Location:** New file using the installed-source fixture pattern in `tests/lua/auto_tidy_vanilla_test.lua`.

**Change**
- Use `MODELUS_VANILLA_LUA_DIR` and the existing optional-skip convention only when unset. If set, missing native files must fail. Load actual installed Lua action/menu/queue implementations in isolated environments; stub engine/UI dependencies, not the consumption methods or native operation bodies being asserted.
- Create direct-containment container doubles and stable exact item identities. Assert the actual native `isValid()` rejects nested items, accepts the same item after a native transfer preparation, and does not rely on recursive `getItemById`.
- Drive the current native eatItem callback through automatic submission. Assert transfer precedes eat; root items do not need a preparatory transfer. Execute actual native eat `complete()` with an engine `Eat` spy: exactly the selected instance/fraction reaches the engine effect. Check dispatch/construction/queue advancement alone does not call that effect.
- For fluid items, construct the actual native action through onDrinkFluid and exercise actual `updateEat`/`complete` with an engine `DrinkFluid` double that updates the fixture fluid ratio. Nested unprepared guards must produce no effect; after preparation, progressive update plus completion must consume the requested total **once**, not add the entire amount again at completion. Never claim the engine double proves real game stat changes.
- Repeat supported automatic food/fluid operations with actual Modelus Auto Tidy wrappers installed and enabled, and with tidy disabled. Verify original callback execution exactly once, root preparation retained, native effects retained, and surviving identity returned only after native work settles. Consumed food must not be recreated; native returns already performed must not be duplicated.
- Exercise cancellation/action disappearance separately from completion: preserve native partial effects, forbid synthetic late full consumption/restoration, and ensure an unrelated active transaction is not mistaken for proof of a consumed action. Retain existing Auto Tidy regression suites unchanged.
- Use verified canonical `Base.Pop`/`Base.WaterBottle` item identities in fluid fixtures and live instructions; do not use `Base.WaterBottleFull` (the observed world model name) as the canonical item type.

**Dependencies**
- PLAN-001, PLAN-002, PLAN-003, PLAN-004.

**Verification**
- With the installed path set, the suite reports a nonzero assertion count and exercises actual native method bodies. Its nested-no-transfer control demonstrates why the old dispatch fails.
- Portable mocks, installed Lua with engine doubles, and live engine checks are labeled distinctly in the report.

### S6 - Register consumption syntax and suites

**PLAN-006 — Include the new coverage in repository validation**

**Target**
- **Action:** Modify.
- **File:** `tests/lua/run.lua`.
- **Symbol:** `syntaxFiles`, `suites`.
- **Location:** Lists at 18–87 and 100–131.

**Change**
- Add `mods/modelus/common/media/lua/client/auto-drink/AutoDrink.lua` and both new test files to `syntaxFiles`.
- Add `tests/lua/auto_drink_runtime_test.lua` and `tests/lua/auto_consumption_vanilla_test.lua` to `suites`, preserving existing suites and fail-on-error behavior.

**Dependencies**
- PLAN-004, PLAN-005.

**Verification**
- Runner output includes syntax checks for Auto Drink and both tests, nonzero portable drink assertions, and nonzero native-consumption assertions when the installed path is set.

### S7 - Increment the authoritative patch version

**PLAN-007 — Release the behavior fix as 0.14.1**

**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/mod.info`.
- **Symbol:** `modversion`.
- **Location:** Line 7.

**Change**
- Change only `modversion=0.14.0` to `modversion=0.14.1`; preserve `versionMin` and other metadata. If the baseline version has changed before implementation, stop and request a plan revision rather than overwriting another release.

**Dependencies**
- PLAN-001, PLAN-002.

**Verification**
- Exactly one valid `modversion=0.14.1` declaration exists.

### S8 - Synchronize the visible version

**PLAN-008 — Keep the menu display consistent**

**Target**
- **Action:** Modify.
- **File:** `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol:** Local `versionText` within `MainScreen.render`.
- **Location:** Line 17.

**Change**
- Change only `Modelus v0.14.0` to `Modelus v0.14.1`.

**Dependencies**
- PLAN-007.

**Verification**
- `deploy.ps1 -ValidateOnly` verifies metadata/display agreement.

### S9 - Document the compatibility boundary and live checks

**PLAN-009 — Explain automatic native consumption without overstating verification**

**Target**
- **Action:** Modify.
- **File:** `README.md`.
- **Symbol:** New `Automatic food and drink consumption` section adjacent to existing `Auto Tidy` documentation.
- **Location:** Existing Auto Tidy section around 111 onward.

**Change**
- Document root/nested carried-item preparation, safe B42 fluid support plus legacy Food drinks, full drink requests, unchanged food portions/thresholds, native fullness/cancellation/partial effects, and directly usable fluid scope (no new sealed-fluid crafting).
- State that these native operations are now observed by enabled Auto Tidy adapters; native returns remain authoritative and Disorganized behavior is preserved.
- Document the installed-native test command and exact root/bag food/fluid plus tidy on/off live checks; do not say live verification passed until actually recorded.

**Dependencies**
- PLAN-001, PLAN-002, PLAN-005, PLAN-006.

**Verification**
- Documentation distinguishes request, native execution with engine doubles, and live consumption, and matches the approved implementation scope.

## Acceptance Criteria

### AC1 - Nested food is prepared before native consumption

- **Given:** One eligible chip/prepared Food in root or a two-level carried bag, hunger at least `0.30`, native fullness below 3, and an idle eligible local player.
- **When:** Automatic consumption polls and its native actions run.
- **Then:** The exact nested item transfers to root before the eat action; the exact selected item/fraction reaches native `Eat`. Root items do not gain an unnecessary preparatory transfer. Live hunger/quantity reflect native consumption.
- **Verification:** PLAN-003/005 tests and recorded live root/nested checks.

### AC2 - Portions and food selection remain unchanged

- **Given:** Existing normal foods, exact supported chips, canned fallback, and rejected Food fixtures.
- **When:** Selection/dispatch runs at hunger `0.29`, `0.30`, `0.59`, `0.60`, or `1`.
- **Then:** No request below `0.30`; fractions are `0.5` through below `0.60` and `1` from `0.60`; normal food outranks chip fallback, all existing eligibility/canned identity/cancellation checks remain unchanged.
- **Verification:** Existing food/catalog/can suites plus PLAN-003.

### AC3 - Safe B42 fluids execute as fluid drinks

- **Given:** A safe, directly usable, nonempty non-Food water or soda container of at most 3 L in root/a carried bag, thirst at least `0.1`, and an eligible player.
- **When:** Auto Drink selects and executes it.
- **Then:** Current onDrinkFluid receives the original item and fraction 1, native preparation precedes ISDrinkFluidAction, and progressive plus final native effects consume no more than that one requested total. Live volume/thirst change confirms actual consumption.
- **Verification:** PLAN-004/005 and live water/soda checks using verified actual item types.

### AC4 - Unsafe fluids and false Food fallbacks are rejected

- **Given:** Empty/unusable/oversized/nonhydrating fluid, failed API reads, tainted/poisonous contents, or any minor alcoholic/hazardous/poison fluid component.
- **When:** Drink selection runs, including misleading bottle names and a safe-looking primary fluid.
- **Then:** No drink request is submitted for that item, and an invalid existing component is not treated as a legacy hydrating Food.
- **Verification:** PLAN-004 matrix; live empty, alcohol, and contaminated-water checks.

### AC5 - Existing guards and hydrating Food behavior are preserved

- **Given:** Below-threshold stats, nonlocal player, busy queue, combat/running, or native fullness at least 3.
- **When:** An automatic poll occurs.
- **Then:** No inappropriate native request is submitted. With guards cleared, eligible hydrating Food still uses native eatItem, independent of strict prepared-meal policy; both stats at 1 eventually produce valid sequential requests rather than nested-item invalid retries.
- **Verification:** PLAN-003/004 plus combined live scenario.

### AC6 - Auto Tidy does not suppress or duplicate native effects

- **Given:** Supported automatic consumption with tidy enabled/disabled, a borrowed surviving item, eating mask, and occupied hands.
- **When:** Native work completes, cancels, or disappears.
- **Then:** Successful native effects execute once; surviving items/equipment follow existing native/tidy policy after settlement; consumed items are not recreated; cancellation preserves native partial effects without synthetic full consumption or late tidy restoration.
- **Verification:** PLAN-005, existing Auto Tidy suites, and live on/off/mask/cancellation/firearm coexistence checks.

### AC7 - Evidence does not confuse requests with consumption

- **Assertion:** Selection/submission logs do not assert native execution or consumption; constructors and nonthrowing/accepted queue calls alone cannot satisfy native-effect regression assertions. Native tests execute installed action bodies and identify engine doubles.
- **Verification:** Source/test inspection, PLAN-003/004/005 output, and live before/after item IDs, quantities, volume, stats.

### AC8 - The Lua-only 0.14.1 release is deployed and verified only after authorization

- **Assertion:** Only the nine planned implementation files change; all syntax/portable/installed-native/deploy validations pass; metadata/display both read 0.14.1. After authorized deployment, the resolved installed payload equals `mods/modelus/`, contains no compiled/bridge dependency, and a restarted live game runs the documented cases.
- **Verification:** Final diff, runner output, deployment validation tests, deployment exit/output and full payload comparison, recorded live checks. Until deployment/live checks occur, release/runtime acceptance remains unverified.

## Verification Strategy

### Automated checks after approval

- Run `lua tests/lua/run.lua` from the repository root; the final implementation must register the changed Auto Drink runtime and all new suites for syntax and execution. Keep existing food-policy, canned-opening, Auto Tidy, Auto Loot, reload, and other regression suites enabled.
- Run the installed-native suites explicitly with `MODELUS_VANILLA_LUA_DIR="/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/media/lua" lua tests/lua/run.lua`. Report nonzero assertions for the new consumption suite, not a successful skip. Identify engine doubles in the report.
- Run `TMPDIR=/tmp/opencode pwsh -NoProfile -File tests/deploy_validation_test.ps1` and `pwsh -NoProfile -File deploy.ps1 -ValidateOnly`. These checks do not authorize deploying.
- Review the final diff against the exact approved step/file list. No changes to game sources, saves, Java legacy, or unrelated feature policy are allowed.

### Authorized deployment and live validation

Only after plan approval, implementation, and automated verification:

1. Stop the running game; preserve the existing installation backup generated by the deploy script.
2. Execute `pwsh -NoProfile -File deploy.ps1` (equivalent to `.\deploy.ps1` in PowerShell) using its existing Windows-profile resolution. Do not substitute a direct copy or invent another target.
3. Record exit status, resolved destination, generated backup, successful Lua-copy result, and `modversion=0.14.1`. Compare the entire source `mods/modelus/` payload against that resolved installation and verify metadata/display agreement there. A success banner alone is insufficient.
4. Restart the game normally with Modelus as the only enabled mod. Record game/mod versions, enabled Auto Tidy state, and whether hunger/thirst debug locks or native automatic drinking could affect observations. Set each stat to 1 once; do not continuously force the values.
5. Test exact item identities in root inventory and two-level carried bags. Capture pre/post hunger, thirst, food quantity or removal, fluid volume, source/destination, and observed native action. Constructor/request logs do not satisfy this check. An unchanged stat under a debug lock is not by itself proof of no consumption.
6. Repeat with both stats at 1, then with one eligible category at a time. Verify that a valid drink is eventually executed and a nested food does not enter an endless invalid-action retry loop. Allow native durations; 180 updates is a poll bound, not a fixed wall-clock duration.
7. Repeat nested partial food and surviving drink-container cases with Auto Tidy enabled and disabled, including an eating mask and occupied hands. Verify no item duplication/resurrection, no premature returns, no lost equipment, and no duplicate restoration when native code already restored state. Preserve native Disorganized return behavior.
8. Test running/combat, an already-busy queue, cancellation, removal of the selected item, and an active supported firearm/tidy operation. Automatic consumption must not bypass native validity, force through canceled work, or report a queue disappearance as success.
9. Report any unexecuted live scenario as unverified. Do not mark implementation fully complete or live-compatible based only on the portable/native-source suites.

## Risks and Open Questions

- The log does not establish the selected chip's container or that a safe nonempty carried bottle existed at the failing poll. A native regression fixture and a controlled in-game rerun are required; do not present a plausible code defect as a uniquely proven reconstruction of the user's run.
- The report's hunger/thirst test may also have locked stats or native fullness at 3. Preserve native guards and record these values in live checks rather than forcing consumption.
- Whole-container fluid requests preserve existing full-drink policy; they can consume more than strictly needed for thirst. A new thirst-sized-portion policy is not part of this repair.
- New fluid checks use verified public/bound APIs, but Kahlua execution and native menu/engine timing still require live verification. A safe native mixture is not inferred from its bottle name or dominant fluid.
- Directly unusable sealed-fluid containers are intentionally skipped. Supporting new fluid-opening recipes would require a separately approved provenance/crafting scope; this does not change existing canned-Food opening.
- Native onDrinkForThirst has an upstream undeclared-variable defect. This plan avoids it entirely; game-source modification is prohibited.
- Native-engine/in-game acceptance remains pending until someone executes and records the specified scenario. Portable tests cannot certify Kahlua or game event delivery.
- No architectural blocker remains for the bounded repair. Approval, implementation authorization, automated execution, deployment authorization, and live verification are still pending.
