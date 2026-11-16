# Kahlua startup compatibility patch

Revision: 1 — proposed; implementation and deployment require approval.

## Objective

Fix the demonstrated Modelus 0.15.3 startup failure in shared vararg unpacking, release patch 0.15.4, and preserve the existing uncommitted working tree.

## Scope

Change only shared `Varargs.unpack`, its existing core regression tests, and the two version declarations. Validate existing consumers and deploy the Lua payload only after approval and confirmation that Project Zomboid is closed.

### Non-goals

- No commits, resets, stashing, unrelated cleanup, Java mod behavior, bridges, JAR payloads, or new Java-dependent validation.
- Do not alter WeightReducer policy, catalogs, multipliers, persistence, or its existing raw `{...}` argument capture.
- Do not repair unrelated font, map metadata, recipe, or fluid-script messages.
- Do not claim that every optional-parameter function is affected or that the exact internal VM defect has been established.

## Source Evidence

- `/mnt/c/Users/jesu_/Zomboid/console.txt`, last modified November 16, 2026, 13:27:37 local time: two Modelus exception events at lines 1295 and 1385. Both are `ClassCastException: BaseLib cannot be cast to Double` from native `BaseLib.unpack`, through `Varargs.lua:12` and `WeightReducer.lua:40`. The first runs through `reconcile` / `apply` at game entry; the second through `onPlayerUpdate` at frame 1. Repeated stack dumps describe those events, not separate root causes.
- `mods/modelus/common/media/lua/shared/modelus-core/Varargs.lua:3-12`: `pack(...)` preserves arity with `n`; `unpack(values, first, last)` defaults missing bounds and delegates to global `unpack(values, first, last)`.
- `mods/modelus/common/media/lua/shared/weight-reducer/WeightReducer.lua:37-40`: private `safeCall(object, method, ...)` captures `{...}` and returns `pcall(function() return object[method](object, Varargs.unpack(args)) end)`. Zero-argument getter calls use this path. The initial scan's “No eligible carried instances changed” message is not proof of a healthy scan when getter calls have failed.
- The deployed `common/media/lua/shared/modelus-core/Varargs.lua` is byte-identical to the repository file. This is not explained by a stale deployed copy of that module.
- Diagnostic-only execution against the installed `/mnt/d/SteamLibrary/steamapps/common/ProjectZomboid/projectzomboid.jar` reproduced the exception with the unchanged Lua module inside the exact `safeCall` closure shape. Standalone calls passed. A temporary in-memory diagnostic replacement of the function body observed `type(first) == "function"` and `type(last) == "function"` on entry in that nested call.
- Diagnostic bytecode inspection confirms native `BaseLib.unpack` converts its second and third non-nil arguments via `KahluaUtil.fromDouble`; the observed function-valued bounds explain its cast exception.
- An in-memory change to `function Varargs.unpack(values, ...)` followed by `local first, last = ...` passed the exact zero-argument `safeCall` reproducer. Merely adding an empty-range guard or removing the tail-call shape did not fix it. These were read-only diagnostic probes, not repository changes or a proposed Java validation dependency.
- `tests/lua/modelus_core_test.lua:8-29` loads real modules into a restricted environment. Its existing vararg contract cases at lines 90-101 cover zero values, nil arity, false, slices, and arrays, but not the nested method-call shape.
- `tests/lua/run.lua` already syntax-checks and executes `modelus_core_test.lua`, routes real core modules to consumers, and runs WeightReducer and other feature regressions. The host Lua is 5.5.1 and the runner supplies `setfenv` compatibility. Host Lua success alone does not prove Kahlua compatibility.
- `tests/lua/weight_reducer_runtime_test.lua` supplies real reducer loading, event callbacks, inventory/item fixtures, and weight/persistence regression assertions. Reuse it without changing policy expectations.
- `mods/modelus/common/mod.info:7` declares `modversion=0.15.3`; `mods/modelus/common/media/lua/client/ModelusMainScreen.lua:18` displays `Modelus v0.15.3`.
- `deploy.ps1` already validates matching versions and a Lua-only payload, supports `-ValidateOnly`, stages the complete payload, and preserves the previous installation as a backup. No deployment-script change is needed.
- The working tree contains many tracked modifications and untracked feature/library/test files predating this investigation. They must remain intact.

## Architectural Decisions

1. **Normalize optional bounds through a vararg tail.** Change the implementation declaration to `Varargs.unpack(values, ...)` and immediately capture `local first, last = ...`; retain the current defaulting and native unpack call. This preserves the external calling contract `(values[, first[, last]])` and return arity while avoiding the reproduced fixed-optional-parameter failure. No caller changes are needed. The declaration changes, not the public semantics.
2. **Fix the shared boundary, not each consumer.** WeightReducer is the observed caller; other migrated consumers use the same shared function. Do not spread explicit dummy nil arguments or private unpack implementations across features.
3. **Require both host and game-runtime evidence.** Extend existing Lua regressions, then run the exact Lua reproducer in the installed game's Lua debugger and exercise startup. Java tooling used during investigation is not added to the repository, deployment, or required test commands.
4. **Keep release/deployment separate from authorization.** Version is exactly 0.15.4. Deployment is gated on approved implementation, verification, and a closed game; launching the game afterward is a separate live verification action. Do not terminate the user's game automatically.
5. **No historical-data repair is justified by current evidence.** The demonstrated failure blocks getter execution during scanning; no persisted-data corruption has been demonstrated. Do not mutate saves or fabricate repairs. If live testing reveals inconsistent saved weights, stop and investigate that separately.

## Implementation Steps

### S1 - Normalize shared unpack bounds

**PLAN-001 — Modify the optional-argument capture**

- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/shared/modelus-core/Varargs.lua`.
- **Symbol:** `Varargs.unpack(values, ...)`.
- **Location:** Existing `Varargs.unpack`, approximately lines 7-12.
- **Change:** Replace only the fixed optional parameter declaration with a vararg tail and introduce the local bound capture:

  ```lua
  function Varargs.unpack(values, ...)
      local first, last = ...
  ```

  Keep `first = first or 1`, the `last == nil` / `values.n` / sequence-length logic, and `return unpack(values, first, last)` unchanged. Keep `Varargs.pack` unchanged. Do not add coercion, exception swallowing, recursion, slicing copies, or dependencies.
- **Dependencies:** None.
- **Verification:** Diff shows only this signature/capture change in the module. Existing zero/nil/slice tests and the nested cases from PLAN-002 pass. The game-runtime reproducer under AC3 no longer raises the recorded exception.

### S2 - Cover the nested method-call contract

**PLAN-002 — Extend the existing core test**

- **Action:** Modify.
- **Target / File:** `tests/lua/modelus_core_test.lua`.
- **Symbol:** Existing varargs assertions following `local Varargs = loadModule(...)`; add local test helpers in that block.
- **Location:** Approximately lines 90-101, before Numbers tests.
- **Change:**
  - Preserve all existing assertions.
  - Add a local `rawSafeCall(object, method, ...)` with the exact production structure: `local args = {...}` then `return pcall(function() return object[method](object, Varargs.unpack(args)) end)`.
  - Use a fake object method that asserts receiver identity and returns `select("#", ...), ...`. Check zero arguments yield `true, 0`; one numeric argument yields `true, 1, value`; repeat zero and one argument calls alternately at least ten times to exercise frame reuse.
  - Add a tagged equivalent using `Varargs.pack(...)` instead of `{...}`. Check one nil yields arity 1 and `(nil, false, "x", nil)` yields arity 4 with exact values.
  - Within `pcall` closures, call the fake method with `Varargs.unpack(tuple, 2, 3)` and assert two values `false, "x"`; call with bounds `4, 3` and assert zero values.
  - Assert `Varargs.unpack(tuple, nil, nil)` retains all four values and `Varargs.unpack(tuple, nil, 2)` retains exactly `nil, false`, covering explicitly nil optional bounds.
  - Wrap one invocation of `rawSafeCall` in an additional `pcall`; assert both protected-call statuses and the zero argument count. Add a throwing fake method and assert the inner protected call returns false, without prescribing host-dependent error formatting.
  - Keep the fixture restricted: no new game-runtime globals, production changes, or loader/runner registration changes.
- **Dependencies:** PLAN-001.
- **Verification:** `lua tests/lua/run.lua` executes this existing suite and every named scenario. Record that these host tests test the contract but are not themselves proof of the engine defect or its correction.

### S3 - Synchronize the patch version

**PLAN-003 — Set the metadata version**

- **Action:** Modify.
- **Target / File:** `mods/modelus/common/mod.info`.
- **Symbol:** `modversion`.
- **Location:** Approximately line 7.
- **Change:** Set `modversion=0.15.4`, with no other metadata changes.
- **Dependencies:** PLAN-001, PLAN-002.
- **Verification:** Metadata contains exactly one `modversion=0.15.4`.

**PLAN-004 — Set the displayed version**

- **Action:** Modify.
- **Target / File:** `mods/modelus/common/media/lua/client/ModelusMainScreen.lua`.
- **Symbol:** `MainScreen.render` local `versionText`.
- **Location:** Approximately line 18.
- **Change:** Set `local versionText = "Modelus v0.15.4"`; retain rendering behavior.
- **Dependencies:** PLAN-003.
- **Verification:** `pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly` reports version 0.15.4 without copying files.

### S4 - Verify and perform the authorized deployment

**PLAN-005 — Validate scope, deploy only when authorized, and verify live**

- **Action:** Modify deployment target only after explicit deployment approval; no additional repository source changes.
- **Target / File:** Existing `deploy.ps1`; destination resolved by the script, expected `/mnt/c/Users/jesu_/Zomboid/mods/modelus/`.
- **Symbol:** `Assert-LuaPayload`, existing staging/copy flow; game `OnGameStart` and `OnPlayerUpdate` consumers.
- **Location:** `deploy.ps1:25-46,49-118`; observed WeightReducer paths above.
- **Change:** Record the preimplementation working-tree state, run the verification strategy, and compare incremental edits with PLAN-001 through PLAN-004. Preserve all pre-existing changes. Ask for confirmation that the game is closed and obtain deployment approval before running `pwsh -NoProfile -File ./deploy.ps1`. Do not copy over a running game. Compare the deployed Lua tree with the source tree and verify deployed metadata/display strings. Keep the script's previous-installation backup. Relaunch only with authorization and run AC3/AC4.
- **Dependencies:** PLAN-001 through PLAN-004, approval, closed game.
- **Verification:** Record script success, version, Lua-tree comparison, exact live scenarios, and only the new session's log errors. No commit or source-tree cleanup. If live access is unavailable, report AC3/AC4 pending rather than complete.

## Acceptance Criteria

### AC1 - Preserve unpack semantics

- **Given:** Tagged tuples and ordinary Lua arrays.
- **When:** Default bounds, explicit bounds, nil bounds, and empty slices are unpacked.
- **Then:** Existing return counts and values, including false and trailing nil, are unchanged.
- **Verification:** Existing and expanded `modelus_core_test.lua` assertions; full runner.

### AC2 - Cover protected nested calls without regressions

- **Given:** Real shared Varargs and the production-shaped method/pcall closure fixture.
- **When:** Zero, numeric, tagged-nil, sliced, repeated, nested-protected, and throwing-method scenarios execute.
- **Then:** Successful calls retain correct receiver, argument count and values; throwing methods still return false from pcall.
- **Verification:** PLAN-002 assertions plus existing WeightReducer, fuel, Nearby, Auto Tidy, and Auto Loot suites through `lua tests/lua/run.lua`.

### AC3 - Correct the demonstrated engine failure

- **Given:** The deployed 0.15.4 module in the installed Project Zomboid runtime.
- **When:** Run the following Lua through the game's Lua debugger:

  ```lua
  local V = require "modelus-core/Varargs"
  local function call(object, method, ...)
      local args = {...}
      return pcall(function()
          return object[method](object, V.unpack(args))
      end)
  end
  local object = {probe = function(self, ...) return select("#", ...), ... end}
  for i = 1, 10 do
      local ok, count = call(object, "probe")
      assert(ok and count == 0)
      local okOne, countOne, value = call(object, "probe", 7)
      assert(okOne and countOne == 1 and value == 7)
  end
  print("[Modelus][VarargsProbe] PASS")
  ```

- **Then:** All assertions pass, the marker prints, and no `BaseLib`/`Double` cast exception occurs.
- **Verification:** Debugger output and fresh console log. This exact zero-argument closure shape failed against unchanged 0.15.3 during diagnosis.

### AC4 - Restore startup and observed consumers

- **Given:** Modelus 0.15.4 and a single-player save with an eligible carried catalog item.
- **When:** Load the save, leave the player updating for at least 60 seconds, inspect the eligible item's weight, then exercise Nearby inventory/context menu and a normal inventory transfer.
- **Then:** Startup and player updates do not produce the recorded unpack exception; the eligible carried item receives the existing 0.01 multiplier without compounding; Nearby and transfer operations complete without new shared-unpack errors.
- **Verification:** Fresh-session console inspection and recorded item original/reduced weight, menu and transfer results. Unrelated vanilla errors are recorded separately, not misrepresented as this patch's failure or success.

### AC5 - Preserve release and working-tree boundaries

- Assert both version declarations equal 0.15.4; deployment validates Lua-only files and deploys an identical Lua tree.
- Assert implementation edits are confined to the four planned repository files and preserve their prior edits. No git commit, reset, stash, or save-data modification occurs.
- **Verification:** Incremental before/after diff, deployment output, tree comparison, deployed version inspection.

## Verification Strategy

- Run `luac -p` separately for the changed Lua files and `tests/lua/modelus_core_test.lua` (one file per invocation; no generated output).
- Run `lua tests/lua/run.lua` for AC1/AC2 and feature regressions, including existing `weight_reducer_runtime_test.lua` and `weight_reducer_fuel_test.lua`.
- Run `pwsh -NoProfile -File ./deploy.ps1 -ValidateOnly` and `pwsh -NoProfile -File ./tests/deploy_validation_test.ps1` for AC5. Report actual failures; do not silently expand scope to repair unrelated pre-existing failures.
- After approval and game closure, deploy using the unchanged script; compare `mods/modelus/common/media/lua/` recursively with the installed `common/media/lua/`.
- Execute AC3/AC4 in the game. Distinguish automated PASS from live PENDING. Standard Lua syntax and tests cannot substitute for the game-runtime check.
- Review incremental edits against the pre-existing dirty tree, not against HEAD alone.

## Risks and Open Questions

- The observed corruption is demonstrated for this call shape in the installed Kahlua. Exact VM-internal register/frame mechanics remain unproven; this plan does not depend on identifying them.
- Live verification and deployment require approval and a closed game; neither has occurred during planning.
- Current logs do not establish save corruption. No backfill is authorized or indicated.
- Existing font failures, map metadata messages, and other vanilla warnings precede the Modelus failure and have distinct traces. They are not demonstrated consequences of Varargs and are excluded.
- The broad pre-existing uncommitted tree makes destructive git operations unacceptable and requires incremental scope verification.
