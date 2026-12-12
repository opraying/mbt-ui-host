// Framework-agnostic retained UI host engine & cross-platform native backends (native + js).
// Consumed by `opraying/ui-native`, `Holt`, and `opraying/ui-kit` runtimes with zero `@Ui` or VM coupling.

name = "opraying/ui-host"

version = "0.1.66"

repository = "https://github.com/opraying/mbt-ui-host"

readme = "README.md"

license = "Apache-2.0"

keywords = [
  "ui",
  "ui-host",
  "native",
  "appkit",
  "uikit",
  "android",
  "gtk4",
  "win32",
  "winui3",
  "dom",
  "taffy",
  "fabric",
  "motion",
  "moonbit",
]

preferred_target = "native"

supported_targets = "native+js"

description = "Framework-agnostic imperative UI host engine (UiHost / FabricStyle / Taffy / motion) and 7 pure-UI platform backends (AppKit, UIKit, Android, GTK4, Win32, WinUI3, DOM) + headless HostTesting + the engine-neutral UiGuest contract, with zero opraying/ui, ui-kit, or VM dependencies."

import {
  "opraying/reactive@0.1.7",
  "opraying/taffy@0.3.16",
  "opraying/tailwind@0.5.12",
  "opraying/fabric@0.5.25",
  "opraying/motion@0.3.7",
  "opraying/objc2@0.9.7",
  "opraying/linux@0.1.12",
  "opraying/jni@0.1.13",
  "opraying/win32@0.1.19",
  "opraying/js@0.2.2",
  "opraying/host-value@0.2.0",
  "opraying/webgpu@0.6.6",
}
