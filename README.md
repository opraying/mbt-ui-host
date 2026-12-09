# `opraying/ui-host`

Framework-agnostic imperative retained UI host engine and 7 pure-UI platform backends (`AppKit`, `UIKit`, `Android`, `GTK4`, `Win32`, `WinUI3`, `DOM`) plus headless `HostTesting` and compositor motion bridges (`HostMotion*`).

Zero `opraying/ui`, zero `opraying/ui-kit`, zero JS VM / Hermes coupling — built to be shared directly by `opraying/ui-native` (MoonBit Effect UI) and `Holt` (Mode 3 Native + Hermes Guest JS/TSX).
