# opraying/ui-host

Framework-agnostic retained UI host and seven platform backends (`AppKit`, `UIKit`, `Android`, `GTK4`, `Win32`, `WinUI3`, `DOM`), plus headless `HostTesting` and compositor motion bridges (`HostMotion*`). `supported_targets = "native+js"`.

No dependency on `opraying/ui`, `opraying/ui-kit`, or a JS VM. Shared by `opraying/ui-native` and Holt.

## Scripts

`./scripts/ci.sh` is the full gate. Commands and invariants are in [`AGENTS.md`](AGENTS.md).

## Changelog

See [`CHANGELOG.md`](CHANGELOG.md).

## License

Apache-2.0 (see [LICENSE](LICENSE)).
