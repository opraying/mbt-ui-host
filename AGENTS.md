# ui-host (`mbt-ui-host`)

`opraying/ui-host` (`native+js`) provides the 6-platform UI/WebGPU backends and compositor motion bridges backed by `opraying/ui-runtime` (retained session) and `opraying/ui-core` (pure protocols). It depends on `opraying/ui-core`, `opraying/ui-runtime`, `opraying/fabric`, `taffy`, `tailwind`, `reactive`, and `motion`. It does not depend on `opraying/ui` or `opraying/ui-kit`.

## Layout

| Path | Role |
| --- | --- |
| `HostAppKit/`, `HostAppleCg/`, `HostUIKit/`, `HostAndroid/`, `HostGtk/`, `HostWinUI3/`, `HostDom/` | Platform backends (`HostWinUI3` is the Windows host) |
| `HostSegoeIcons/` | SF Symbol → Segoe Fluent glyph table for `HostWinUI3` (`native+js`) |
| `HostMotionCommon/`, `HostMotionAppKit/`, `HostMotionUIKit/`, `HostMotionDom/`, `HostMotionSampler/`, `HostMotionWinUI3/`, `HostMotionGtk/`, `HostMotionAndroid/` | Compositor bridges over `opraying/motion`; GTK / WinUI 3 / Android share `HostMotionSampler.PresentationMotion` |
| `HostWebGPU/`, `HostWebGPUDom/`, `UiCanvasWebGPU/` | WebGPU canvas & surface backends |
| `HostAppKitTesting/` | AppKit film recorder (real offscreen frames on `HostTesting`) |
| `scripts/` | `ci.sh`, `check-fmt.sh`, `setup-env.sh` |
| `docs/system-views.md` | System extended views (`ui:custom:radio`, …) per-backend support matrix and fallback contract |
| `docs/platform-gaps.md` | What only AppKit does so far, per platform, and where its code is |
| `README.md`, `CHANGELOG.md` | Introduction and release notes. Design notes are in `mbt-platforms/mbt-ui-host/DESIGN.md` |

## Invariants

- **No UI-framework dependency**: Do not import `opraying/ui` or `opraying/ui-kit`, and do not link a JS VM.
- **One Windows host**: `HostWinUI3` is the only Windows backend (the Win32 backend was removed). It runs on Windows 10 1809+ with the Windows App Runtime shipped next to the app (`opraying/win32` `WinAppRuntime::ensure`).
- **Backends do not ship test code**: platform backends import `HostTesting` only `for "test"`; recorders and fixtures that need a real backend go in a `Host<Platform>Testing` package.
- **CI runs every testable package**: a new package goes into `scripts/ci.sh` (`native_pkgs` and, when portable, the js list) in the same change.
- **Core stays portable**: `HostMotionCommon`, `HostMotionSampler`, `HostSegoeIcons`, and `UiCanvasWebGPU` must pass both `--target native` and `--target js`. Pure protocols live in `opraying/ui-core` and portable session/testing packages (`UiHost`, `HostDriverCore`, `UiGuest`, `HostTesting`, `HostSsr`) live in `opraying/ui-runtime`.
- **Gaps are written down**: A new `HostOps` entry, prop, effect or event that not every host gets adds or updates a row in `docs/platform-gaps.md` in the same change.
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

## Workspace & Temporary Files

- **Shared workspace**: Build/test via `source "$HOME/.cache/mbt/workspaces/core/env.sh"` (one shared `_build/` + `ccache`). Never leave in-repo `_build/`, `.mooncakes/`, or `moon.work` (`mbt-workspace ws hygiene --clean`), and keep registry pins only in `moon.mod`.
- **Temp files (`scratchpad/`)**: Put all agent temp files, logs, screenshots, and probes in `scratchpad/` (gitignored & `.moonignore`d) — never `/tmp`, `$TMPDIR`, or `$HOME`. Never commit or import it.
- **Ephemeral workspaces (exception, must expire)**: A non-core workspace is allowed ONLY for an isolated branch override, a custom member subset absent from core, or parallel-session isolation. It MUST be named with task + date (`$HOME/.cache/mbt/workspaces/<task>-<MMDD>` or `scratchpad/<task>-ws-<MMDD>`) and MUST be deleted at task end. Backstop collector: `mbt-workspace ws gc --clean` (default expiry 48h; `core` and `proofs/` are never collected). Unnamed or undated workspaces are garbage by definition.
- **Task-end cleanup contract (proof-only retention)**: A task is NOT done until cleanup runs. Delete every build workspace/directory you created (cache workspaces, trial `*-ws` dirs, in-repo `_build/`, introduced `node_modules/`/`target/`), then run `mbt-workspace ws hygiene --clean`. Retain ONLY acceptance/handoff proof under `scratchpad/proofs/<MMDD>-<task>/`: screenshots of finished pages, trimmed logs for failures/blockers, and a short report — enough for a human to verify the result and continue the work. Limits per proof dir: at most 20 files and 100 MB total (one representative screenshot per page; tail logs and redact secrets). Everything else left in `scratchpad/` becomes garbage. The final reply MUST carry a cleanup line — `Cleanup: deleted <dirs>; proofs retained at <path> (<n> files, <size>)` — no cleanup line means the task is incomplete.
- **Recovery**: Missing/moved repo → re-run `mbt-workspace ws init ...`; isolated branch build → `mbt-workspace ws init --workspace-dir "$HOME/.cache/mbt/workspaces/<branch>" --override <mod>=<dir>`.

## Development & Release Workflow

- **Daily loop**: Load workspace env → edit across repos → run checks/tests → sync `pkg.generated.mbti` (`moon info`) → commit with Conventional Commits (`feat:`, `fix:`, `feat!:`/`BREAKING CHANGE:` for public API changes, `docs:`/`test:`/`chore:` for non-release changes).
- **No manual versioning**: Never bump `moon.mod` `version`, tag `v*`, or run `moon publish` manually; keep `.moonignore` / `.mbtx` prebuilds clean (`mbt-workspace ci package-audit`).
- **Milestones**: Versioning, `CHANGELOG.md`, `moon work sync` pins, `MOON_WORK=off` gating, consumer acceptance, and publishing are automated in `mbt-workspace` (`milestone plan` → `run` → `remote`; see `mbt-workspace/RELEASE_FLOW.md`).
