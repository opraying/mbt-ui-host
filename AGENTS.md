# ui-host (`mbt-ui-host`)

`opraying/ui-host` (`native+js`) is the framework-agnostic retained UI host. It depends on `opraying/fabric`, `taffy`, `tailwind`, `reactive`, and `motion`. It does not depend on `opraying/ui` or `opraying/ui-kit`.

## Layout

| Path | Role |
| --- | --- |
| `UiHostCore/` | `HostOps`, `HostMotionOps`, device hub, gestures, `AnimValue` (`native+js`) |
| `UiHost/` | `UiHostSession`: retained tree, style, layout, frame loop (`native+js`) |
| `UiGuest/` | Engine-neutral guest UI contract: `GuestUi`, `HostGuestUi`, `ComponentHost` over `opraying/host-value` (`native+js`) |
| `HostAppKit/`, `HostUIKit/`, `HostAndroid/`, `HostGtk/`, `HostWin32/`, `HostWinUI3/`, `HostDom/` | Platform backends |
| `HostMotionCommon/`, `HostMotionAppKit/`, `HostMotionUIKit/`, `HostMotionDom/`, `HostMotionSampler/`, `HostMotionWinUI3/`, `HostMotionGtk/` | Compositor bridges over `opraying/motion` |
| `HostTesting/` | Headless host (`native+js`) |
| `scripts/` | `ci.sh`, `check-fmt.sh`, `setup-env.sh` |
| `docs/system-views.md` | System extended views (`ui:custom:radio`, …) per-backend support matrix and fallback contract |
| `README.md`, `CHANGELOG.md` | Introduction and release notes. Design notes are in `mbt-platforms/mbt-ui-host/DESIGN.md` |

## Invariants

- **No UI-framework dependency**: Do not import `opraying/ui` or `opraying/ui-kit`, and do not link a JS VM.
- **Core stays portable**: `UiHostCore`, `UiHost`, `UiGuest`, `HostTesting`, `HostMotionCommon`, and `HostMotionSampler` must pass both `--target native` and `--target js`.
- **Motion is optional**: A host that supplies `HostMotionOps` writes the terminal value immediately. Interpolation stays in the backend.
- **Single-process checking & loop bans**: Run `./scripts/ci.sh` once at the end. Do not loop `moon check` per package and do not delete `_build` as a first step.
- **No machine-local paths or credentials**: Resolve tools via `PATH` and `MOON_HOME`.

## Forced Recipes

| # | Situation | Command (from repo root) | Forbidden substitutes |
| --- | --- | --- | --- |
| R1 | Formatting | `./scripts/check-fmt.sh` | skipping the format gate |
| R2 | Rewrite formatting | `./scripts/check-fmt.sh write` | hand-wrapping tables |
| R3 | Full CI gate (**once** at end) | `./scripts/ci.sh` | bare `moon check` across `.mooncakes` |

## Guardrails

- **Write-if-changed**: Keep `moon fmt` idempotent so a warm `moon check` stays incremental.
- **Regression check**: After editing scripts or this file, run `../../mbt-platforms/verify-script-ux.sh` and `../../mbt-platforms/bench-platforms.py --help`.

## Workspace, Temp Artifacts & Release

- **Shared external workspace (`mbt-workspace`)**: Develop, check, and test this repo as a member of the shared external workspace (`source "$HOME/.cache/mbt/workspaces/core/env.sh"`, initialized via `mbt-workspace ws init`) so all 32 `opraying/*` modules and consumers share one external `_build/` + `ccache`. Do not create or commit in-repo `_build/`, `.mooncakes/`, or `moon.work` (`mbt-workspace ws hygiene` enforces zero in-repo build artifacts); committed `moon.mod` keeps registry version pins only (never `path =` or machine-local paths).
- **Project-local temp & verification artifacts (`scratchpad/`)**: Place all agent-generated temporary files, verification logs, screenshots, recordings, and one-off scripts inside this repo's gitignored & `.moonignore`d `scratchpad/` directory — **never** write to `/tmp`, `$TMPDIR`, or `$HOME`. Never import from or commit `scratchpad/`.
- **Zero-bump daily dev & milestone releases**: Do **not** manually bump `version` in `moon.mod`, edit `pub fn version()`, tag `v*`, or run `moon publish` after edits. Use Conventional Commits (`feat:`, `fix:`, `feat!:` / `BREAKING CHANGE:` for public API removals or signature changes, `docs:`/`test:`/`chore:` for non-release commits) and keep `pkg.generated.mbti` synced (`moon info`). Versioning (`0.x`: breaking → minor, feat/fix → patch), `CHANGELOG.md`, downstream `moon work sync` pins, isolated `MOON_WORK=off` registry gate + `ci package-audit`, consumer acceptance (`holt`, `verx-studio`, `design-studio`), and publishing are automated at milestones via `mbt-workspace` (`milestone plan` → `milestone run` → `milestone remote`; see `mbt-workspace/RELEASE_FLOW.md`).
