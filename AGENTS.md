# ui-host (`mbt-ui-host`)

Framework-agnostic retained UI host (`UiHostSession`) and platform backends. No `opraying/ui`, `opraying/ui-kit`, or JS VM.

## Layout

| Path | Role |
| --- | --- |
| `UiHostCore/` | `HostOps`, `HostMotionOps`, device hub, gestures, `AnimValue` (`native+js`) |
| `UiHost/` | `UiHostSession`: retained tree, Fabric style, Taffy layout, frame loop (`native+js`) |
| `HostAppKit/`, `HostUIKit/`, `HostAndroid/`, `HostGtk/`, `HostWin32/`, `HostWinUI3/`, `HostDom/` | Platform backends |
| `HostMotionAppKit/`, `HostMotionUIKit/`, `HostMotionDom/`, `HostMotionSampler/`, `HostMotionCommon/` | `HostMotionOps` bridges over `opraying/motion` |
| `HostTesting/` | Headless host (`native+js`) |
| `scripts/` | `ci.sh`, `check-fmt.sh`, `setup-env.sh` |
| `README.md`, `moon.mod` | Introduction and module manifest. Design notes live in `/Users/kee/Workspace/mbt-platforms/mbt-ui-host/DESIGN.md` |

## Invariants

- **No UI-framework dependency**: Do not import `opraying/ui` or `opraying/ui-kit`.
- **Core stays portable**: `UiHostCore`, `UiHost`, `HostTesting`, `HostMotionCommon`, and `HostMotionSampler` must pass `native` and `js`.
- **Motion is optional**: Hosts that supply `HostMotionOps` write terminal values immediately and leave interpolation to the backend.

## Forced Recipes

| # | Situation | Command (from repo root) | Forbidden substitutes |
| --- | --- | --- | --- |
| R1 | Formatting | `./scripts/check-fmt.sh` | skipping the format gate |
| R2 | Full CI gate (**once** at end) | `./scripts/ci.sh` | bare `moon check` that also walks `.mooncakes` |
