# Modelus — Agent Instructions

## Project Overview

Project Zomboid mod implemented for the game's Lua modding environment. All mod behavior belongs in Lua under
`mods/modelus/common/media/lua/`. The project targets single player; multiplayer is not supported. The mod is not
intended to be compatible with other mods.

**Lua-only implementation policy:** always choose Lua for mod behavior. Do not add Java code, Java bridges, JAR
requirements, or Gradle-based implementation/build dependencies for the mod. Treat existing non-Lua mod logic and
tooling as legacy migration work: when a task touches it, port the required behavior and checks to Lua-compatible
solutions instead of extending the legacy path. The game's implementation language does not change this policy.

Modelus is a single-player mod that adds new gameplay features to Project Zomboid. The mod is implemented entirely in
Lua, and all behavior, UI, and event integration must be done within the Lua environment provided by the game. This mod
has an internal library to supply common functionality to the mod's features. Please check first if the library already
provides the functionality you need before implementing new code.

## Library-First Development

The mod MUST maintain its own internal library as the foundation for interacting with Project Zomboid. This library
serves as a bridge between the base game and the mod's features, encapsulating game-specific APIs, events, data access,
reusable operations, and integration logic.

- **Library ownership:** The library is an integral part of the mod and MUST NOT require independent installation or
  distribution.
- **Separation of responsibilities:** The library handles how to interact with the game, while features define what the
  mod does.
- **Library-first implementation:** Before implementing or modifying a feature, verify whether the internal library
  already provides the required capabilities. If a capability is missing, incomplete, or outdated, extend or fix the
  library first.
- **Encapsulation:** Features MUST consume the library rather than directly interacting with game internals or
  duplicating game integration logic.
- **Maintainability:** Game-specific changes and compatibility fixes MUST be addressed primarily within the library,
  minimizing their impact on existing features.
- **Pragmatism:** Build library capabilities based on actual mod requirements. Avoid speculative abstractions and
  unnecessary complexity.

The guiding principle is that features should depend on the internal library, and the internal library should manage the
dependency on Project Zomboid.

## Mod Implementation Language

**Lua only. Always.**
Implement all mod behavior, validation that runs in-game, UI, and event integration in Lua under
`mods/modelus/common/media/lua/`. Do not choose Java or another language as an alternative, even when it appears more
convenient. If existing behavior or tooling is outside Lua, treat it as legacy to migrate; do not add to or depend on it
for new mod behavior. You can found Java code in this mod but should be replaced using Lua and deleting the migrated
function until no java code exist in this mod.

```
mods/modelus/common/media/lua/    ← mod behavior, UI, and game integration
```

## Mod Version

The single source of truth for the mod version is `mods/modelus/common/mod.info` (`modversion=X.Y.Z`). Keep the version
displayed in:

- `mods/modelus/common/media/lua/client/ModelusMainScreen.lua` → `local versionText`

For a mod behavior fix, increment the patch version by 0.0.1; for a new feature, increment the minor version when
appropriate. Keep `mod.info` and the Lua display string in sync directly. Documentation-only changes do not require a
mod version bump.

Example: `0.6.9` → after a fix → `0.6.10`

## Deploy Script

`deploy.ps1` at the project root must deploy the Lua mod files directly:

1. Copy the contents of `mods/modelus/` to `$env:USERPROFILE\Zomboid\mods\modelus`.
2. Do not compile code, invoke Gradle, or require a JAR as part of deployment.

If the existing deployment script still requires compiled artifacts, migrate it to this Lua-only contract before using
it. After deployment, report:

- Whether the Lua mod files were copied successfully
- The new `modversion` value
- A brief summary of what changed (so it's easy to verify in-game)

```powershell
.\deploy.ps1
```

### Deployment for In-Game Validation

For approved mod behavior changes, deploy the verified build automatically
after implementation, automated checks, and independent review. The user
does not need to authorize each deployment separately.

In-game validation happens after deployment and must not be a prerequisite
for deploying a build that passed the available automated checks and review.
Report in-game checks as pending until actually performed; never claim they
passed based on automated tests.

Before deploying, verify the payload against the currently installed mod and
the approved changes. Do not overwrite unrelated, unapproved work or deploy
when there is a known blocking defect. If a safe deployment cannot be
performed, explain the specific blocker.

Do not modify or test the user's save files without explicit authorization.
When changes can persist in a save, warn the user and recommend a backup
before in-game testing.

After deployment, report the installed version, what changed, automated
validation results, and the exact scenarios still requiring in-game testing.

## Lua Validation & Test

- Keep mod tests and validation runnable without Java, Gradle, or compiled artifacts.
- Run the repository's Lua syntax checks and Lua tests for the files changed.
- When behavior depends on Project Zomboid APIs or events, verify it in-game and report the exact scenario tested.
- Migrate any existing Java/Gradle-only test, validation, generation, or deployment step needed by a change to a
  Lua-compatible solution; do not treat the legacy step as a reason to add more Java or Gradle dependencies.

## Conventions

- Conventional commits only (no AI attribution, no "Co-Authored-By")
- No unnecessary refactors — change only what the task requires
- Don't add comments or docstrings to code you didn't change
