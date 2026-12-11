# System extended views — backend contract

`opraying/ui-kit` `UiKitSystem/extended.mbt` emits six OS-native controls as
`ui:custom:<name>` nodes (plus `secure_field`, a `TextField` carrying the
`__secure` prop). This file is the per-backend contract for them. The names are
listed in `@UiHostCore.system_view_names()`.

## Wire shape (same on every backend)

`HostAppKit/appkit_system_views.mbt` is the reference. Every other mapping,
native or fallback, accepts the same props and emits the same events, so app
code is portable.

| View | Props read | Event emitted |
| --- | --- | --- |
| `text_area` | `value`, `placeholder`, `disabled`, `nativeControlSize` | `Edit(text)` on committed text change |
| `radio` | `title`, `checked` (controlled), `disabled`, `color` | `Press` on click (never toggles locally) |
| `stepper` | `num_value`, `min`, `max`, `step`, `disabled` | `ChangeNum(value)`, clamped to `[min, max]` |
| `date_picker` | `num_value` (epoch ms), `dateMode` / `dateModeCode` (`date` 0, `time` 1, `datetime` 2), `disabled` | `ChangeNum(epoch_ms)` |
| `color_well` | `value` (hex), `disabled` | `ChangeStr("#rrggbb")` (lowercase, no alpha) |
| `glass_view` | `material` (`regular` / `clear` / …), `corner_radius`, `padding`; children | none |
| `secure_field` | `TextField` + `__secure: true` | the `TextField` events (`Edit`, `KeyDown`, …) |

The wire helpers `format_date_wire`, `parse_date_wire`, `normalize_hex_color`
and `date_mode_from_code` live in `UiHostCore/system_views.mbt`.

## Support matrix

Each cell is one of:

- **native**: the backend registers a `define_view` backed by the named OS widget.
- **fallback**: no backend registration. `UiHostSession` installs the portable
  `system_view_fallback_spec` (see below) on first use.
- **gap**: the prop is ignored, so the view renders as a plain widget.

| View | AppKit | UIKit | Dom | Android | GTK4 | Win32 | WinUI3 | holt TUI / HostTesting |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `text_area` | native `NSTextView` in `NSScrollView` | native `UITextView` | native `<textarea>` | fallback | fallback | fallback | fallback | fallback |
| `radio` | native `NSButton` radio | fallback (UIKit has no radio control) | native `<input type=radio>` | fallback | fallback | fallback | fallback | fallback |
| `stepper` | native `NSStepper` | native `UIStepper` | native `<input type=number>` | fallback | fallback | fallback | fallback | fallback |
| `date_picker` | native `NSDatePicker` | native `UIDatePicker` (compact) | native `<input type=date/time/datetime-local>` | fallback | fallback | fallback | fallback | fallback |
| `color_well` | native `NSColorWell` | native `UIColorWell` (iOS 14+) | native `<input type=color>` | fallback | fallback | fallback | fallback | fallback |
| `glass_view` | native `NSGlassEffectView` (macOS 26) / `NSVisualEffectView` | native `UIVisualEffectView` (`UIGlassEffect` on iOS 26, else `UIBlurEffect`) | native `div.uin-glass` (`backdrop-filter`) | fallback | fallback | fallback | fallback | fallback |
| `secure_field` | native `NSSecureTextField` | native `secureTextEntry` | native `type=password` | gap | gap | gap | gap | gap (holt TUI masks `custom:secure`, not `__secure`) |

`UiHostSession::has_native_view(name)` and `UiHostSession::is_fallback_view(name)`
report which column applies at runtime. A host `define_view`, made before or
after the backend registers its views, always wins.

Dates: AppKit and UIKit show local wall-clock time. Dom and the fallback format
and parse the wire value in UTC. The emitted value is always epoch milliseconds.

## Portable fallback (`UiHost/system_view_fallback.mbt`)

When `UiHostSession::create_host_node` sees an unregistered `ui:custom:<name>`
whose name is a system view, it registers `system_view_fallback_spec(host, name)`
on the session's `HostOps` instead of rendering an empty view. Truly unknown
names still log the one-time dev diagnostic.

The spec's `create` builds a plain container with `host.create_node`. It then
adds spec-owned child parts that the session never sees, using only standard
`NativeKind`s. The spec listens to the parts with `host.set_listener` and
translates their events into the wire shape above. On engine-layout hosts,
`measure_leaf` and `set_frame` measure and position the parts. CSS hosts lay
them out through the container's flex class.

| View | Container | Parts | Translation |
| --- | --- | --- | --- |
| `text_area` | `VStack` | `TextField` | `Edit` passes through. AppKit's 240×96 box. Single-line on backends without multiline fields |
| `radio` | `HStack` | `Checkbox` (`role=radio`) | `ChangeBool` → re-assert controlled `checked`, emit `Press` |
| `stepper` | `HStack` | `Button("−")`, `Label(value)`, `Button("+")` | `Press` → value ± `step`, clamped → `ChangeNum` (only on change) |
| `date_picker` | `HStack` | `TextField` (ISO text, placeholder per mode) | valid `parse_date_wire` text → `ChangeNum(epoch_ms)`. Invalid or impossible dates are ignored |
| `color_well` | `HStack` | 20×20 `ZStack` swatch (painted with `apply_visuals`), hex `TextField` | valid hex → `ChangeStr("#rrggbb")` and a swatch repaint |
| `glass_view` | `VStack` with `Surface(SubtleCard)` | none: session children render inside | none |

Fallback nodes are never recycled (`should_recycle` is `false`). `destroy`
releases the parts. While the spec itself writes a prop to a part, echo events
from that part are suppressed.
