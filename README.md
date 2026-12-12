# opraying/ui-host

Framework-agnostic retained UI host and seven platform backends (`AppKit`, `UIKit`, `Android`, `GTK4`, `Win32`, `WinUI3`, `DOM`), plus headless `HostTesting` and compositor motion bridges (`HostMotion*`). `supported_targets = "native+js"`.

No dependency on `opraying/ui`, `opraying/ui-kit`, or a JS VM. Shared by `opraying/ui-native` (and downstream `opraying/design-studio`) and Holt Mode-3 (`holt/runtime/native` + `platforms/apple-macos/app_runner`).

## Package Layout

| Path | Role |
| :--- | :--- |
| `UiHostCore/` | Framework-neutral `HostOps`, `HostMotionOps`, `HostDeviceHub`, gestures, `AnimValue` (`native+js`) |
| `UiHost/` | `UiHostSession[Node]` combining retained tree, `@FabricStyle.StyleEngine`, `@Taffy.LayoutTree`, input, and `FrameProfiler` (`native+js`) |
| `HostAppKit/`, `HostUIKit/`, `HostAndroid/`, `HostGtk/`, `HostWin32/`, `HostWinUI3/`, `HostDom/` | 7 platform backends |
| `HostMotionCommon/`, `HostMotionAppKit/`, `HostMotionUIKit/`, `HostMotionDom/`, `HostMotionSampler/`, `HostMotionWinUI3/`, `HostMotionGtk/` | Compositor motion bridges over `opraying/motion` |
| `UiGuest/` | Engine-neutral guest UI contract (`GuestUi`, `HostGuestUi`, `ComponentHost`) over `opraying/host-value` (`native+js`) |
| `HostTesting/` | Headless in-memory host (`native+js`) |

## Scripts

`./scripts/ci.sh` is the full gate. Commands and invariants are in [`AGENTS.md`](AGENTS.md).

## Changelog

See [`CHANGELOG.md`](CHANGELOG.md).

## License

Apache-2.0 (see [LICENSE](LICENSE)).
