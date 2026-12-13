# Local development

Run commands from the repository root. The Lua unit suite requires only Lua;
it does not use game source files or an installed game:

```sh
lua tests/lua/run.lua
```

## Syntax validation

Check Lua syntax separately without emitting compiled files:

```sh
find mods/modelus tests/lua -type f -name '*.lua' -print0 | xargs -0 -r -n 1 luac -p
```

## Local deployment

Validate the source without reading the destination, then inspect the
read-only byte-level preview. Deployment requires Windows PowerShell and an
existing `USERPROFILE\Zomboid\mods` directory. Close the game first and run
only one publisher at a time.

```powershell
.\deploy.ps1 -ValidateOnly
.\deploy.ps1 -Preview
.\deploy.ps1
```

From WSL, invoke the same script using Windows-native PowerShell:

```sh
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$(wslpath -w "$PWD/deploy.ps1")" -Preview
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$(wslpath -w "$PWD/deploy.ps1")"
```

Add `-AdoptInstalledFingerprint <digest>` to the apply command only when
required as described below. `-ExecutionPolicy Bypass` affects that process
only; it does not change machine policy. No Git baseline manifest or
release-specific script edits are needed.

## Existing installations and failed deployments

For an unmanaged installation, compare the preview fingerprint with the
independently verified installed baseline and inspect every proposed change.
Only after approving both, apply with `-AdoptInstalledFingerprint <digest>`.
Never use adoption to silence unexplained differences. Subsequent managed
deployments maintain a hash-only sidecar beside the mod and reject drift,
including missing, modified, and added files.

If a release is blocked, inspect the reported paths and permissions, close the
game, and rerun the read-only preview. Stop on unexplained drift or permission
errors. In-memory reversal is attempted after caught failures, but is not
crash-atomic: a killed process or power loss may leave a partial installation.
If reversal fails, leave the mod out of service until inspected; do not bypass
safety checks or restore unverified files.

For disposable deployment verification, keep the repository as the working
directory. Create a test-owned temporary profile with a `Zomboid/mods` child;
set fake `USERPROFILE` only in the child PowerShell process, assert the
printed target is that fixture, control PowerShell profile/cache side effects,
and remove the test-owned directory in `finally`, including on failure. Do not
use a real installation or saves as a fixture.

## In-game checks

After automated checks, independent review, and a safe deployment, verify the
main menu displays `0.20.0` without a Lua load error. Only on an explicitly
authorized test save, check ordinary root transfers past 50 kg and at/beyond
100 kg, unchanged encumbrance/HUD and bag limits, and gasoline-can tare and
fuel mass. The 100 kg root-capacity field can persist after a normal save;
disabling the mod does not restore 50 kg. Back up the save before testing.
Automated checks do not establish that these in-game scenarios passed.
