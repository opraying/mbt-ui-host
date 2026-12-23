# Platform gaps

What `HostAppKit` does for the retained session and the other hosts do not yet.
macOS comes first, so new behaviour usually lands there alone; this file is the
list to work through when another platform gets its turn.

**Rule:** a change that gives one host a new `HostOps` entry, prop, effect or
event adds or updates a row here in the same commit. A row goes away when every
host has it.

How to read a cell:

- **yes**: implemented.
- **no**: the code has nothing for it. The *Without it* column says what the
  user sees.
- **?**: there is code, but nobody has compared the behaviour with AppKit.
- **n/a**: the platform has no such thing.

Read from the source on 2026-12-23, not from running apps on those platforms.
`HostDom` is the host for a retained session in a browser; apps built with
`opraying/ui` for the web render through its `UiDom` and get these events from
the browser itself.

## Input events

| What | AppKit | UIKit | Android | GTK | WinUI 3 | Dom | Without it |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `event_modifiers` (Shift, Command, Control, Option on `click` and `keydown`) | yes | no | no | no | no | no | Command- and Shift-click choose one row; shortcuts with modifiers do not work |
| `event_clicks` (`dblclick`) | yes | no | no | no | no | no | `dblclick` never comes: no fit-to-content on a column edge |
| `wheel_enabled` prop (`wheel` without the rest of the input stream) | yes | no | no | no | no | no | A table with pinned columns cannot be scrolled sideways except by its scrollbar |
| `contextmenu` (`HOST_HANDLES_CONTEXT_MENU`, menu key, Control-click) | yes | no (should be a long press) | no (should be a long press) | no | no | no | Row menus and context menus cannot be opened |
| `type_select` prop (typed letters as `keydown` for the open menu, a focused closed select, the current list) | yes | no | no | no | no | ? | Typing does not find a row |
| Page Up, Page Down for the current list | yes | ? | ? | ? | no | ? | The selection moves one row at a time |
| `copy` (`HOST_HANDLES_COPY`; Command+C and the Edit menu, answered through `copy_clipboard`) | yes | no | no | no | no | no | Command+C on chosen rows does nothing |
| A press on a drawing (`canvas` without `HOST_HANDLES_PRESS` or `HOST_HANDLES_POINTER`) is a press on the button around it | yes | ? | ? | ? | ? | yes (the event bubbles) | Pressing the icon of a button does nothing |
| `keydown` for every key on a focused container (`HOST_HANDLES_KEY`) | yes | ? (Return and Escape seen) | ? | ? | no (Escape only) | ? | Arrow keys do nothing in lists, trees, tables, menus |
| Keyboard goes to a pressed `slider` / `separator` / `spinbutton`, and typed digits to the latter | yes | no | n/a | no | no | yes | The time field and sliders only follow the pointer |
| `role="application"` with a `keydown` handler: a press gives it the keyboard, then every key but Tab is its own (Command shortcuts also reach the menus) | yes | no | n/a | no | no | yes, with `tabIndex` | Boards, drawings and fields that record a shortcut get no keys |
| `tabindex` attribute (below zero: no Tab stop; zero: one; `tab-*` classes come first) | yes | no | n/a | no | no | yes (the browser) | Rows meant to be passed by Tab are stops |
| `elapse_ms` prop and `elapse` event (session frames, no host work) | yes | yes | yes | yes | yes | yes, but not in `opraying/ui`'s own `UiDom` | Messages of a `toaster` stay until they are closed |
| `animate_layout` prop (a new value moves what the change moves; needs the host's `animate_frame`) | yes | yes | ? | ? | ? | no | Folding sections open and close at once |
| `edit_keys` prop (Tab and Escape of a focused field as `keydown`; Escape also without it, outside dialogs) | yes | no | n/a | no | no | yes (the browser reports both) | Tab leaves the cell being edited, Escape does nothing |
| `arrow_keys` prop (Left and Right of a focused field as `keydown`, the caret stays) | yes | no | n/a | no | no | yes (the browser reports both) | The emoji picker goes up and down only |
| Return, and Option with Up or Down, for the current list | yes | no | no | no | no | ? | Return does not open the cell of the chosen row, rows are moved by dragging only |
| Escape during a drag (`PointerCancel`, so `pan_cancel`) | yes | n/a | n/a | no | no | no | A drag can only be taken back where the component handles the key itself |
| A pressed node keeps the drag when it is moved among its siblings | yes | ? | ? | ? | ? | ? | A drag that reorders the list it is in stops half way |
| The system's slider takes the colour it is given (`tint`) | yes | ? | ? | ? | ? | ? | The track keeps the accent of the design |
| A view moved from under a pointer that rests is told that it left | yes | ? | ? | ? | ? | ? | Two rows look hovered after one is moved with the keys |
| What comes under a pointer that rests is hovered: after a scroll, a removed row, a dialog over a button | yes | n/a | n/a | ? | ? | yes (the browser does) | Nothing is lit after a scroll until the mouse moves |
| A press on the blank of another pane takes the keyboard off a text field | yes | ? | ? | ? | ? | yes (any press does) | Arrow keys go on moving the caret, the page stays |
| `Edit` while an input method is still at a word, as `input` in a browser, and a value set meanwhile gets in when the word ends (the editor's `text_area` view waits for the word) | yes | yes (untried) | yes (untried) | no: the word is told when done | ? | yes (untried) | A search does nothing until the word is confirmed |
| A press elsewhere takes the word as it stands, before the press is reported | yes | ? | ? | ? | ? | yes (the browser does it) | A button acts on the text before the word |
| `pan_swipe` prop (two fingers sideways on a trackpad as `pan`; `pages`: only where the system lets them turn pages) | yes | no (an edge swipe would be its like) | no (the system's back gesture) | no | no | no | Pages of `nav_pages` go back only with the button |
| `Focus` and `Hover` events outside `input_enabled` nodes | yes | ? | ? | ? | no | ? | No hover cards, tooltips or `:focus` handling |
| Focus reached with the mouse: `focus:` applies, `focus-visible:` from the first key on (`HostEvent::quiet_focus`) | yes | no | no | no | no | no (every focus shows) | A ring appears after a press |
| A drawn view with `tabIndex` and `keydown` takes the keyboard when it is pressed | yes | ? | ? | ? | no | yes (the browser does) | Arrow keys need Tab first |
| Tab goes on from what was pressed last, or from where the focused view was removed | yes | n/a | n/a | ? | ? | yes (the browser does) | Tab starts at the top |
| Keys nothing else wanted scroll the pane with the focus or the last press (Space, Page Up and Down, Home, End, arrows) | yes | no | no | ? | no | yes (the browser does) | A page is scrolled with the pointer only |
| A press in another pane takes the keys off the current list | yes | n/a | n/a | ? | ? | yes (the browser does) | Arrow keys go on moving in the list |
| Space on a focused button looks pressed while held and presses when let go; a held key does not repeat | yes | ? | ? | ? | ? | yes, but Return repeats | `active:` does not show for the keyboard |

## Effects and scrolling

| What | AppKit | UIKit | Android | GTK | WinUI 3 | Dom | Without it |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `scroll_into_view` effect (the `reveal` prop) | yes | no | no | no | no | no | The row chosen with the keyboard leaves the visible part |
| `native_focus` effect | yes | yes | yes | yes | no | yes | Dialogs and popovers do not focus their first field |
| Focusing a field in a popover moves the keyboard to the popover's window | yes | ? | ? | ? | no | n/a | The field looks focused and gets no keys |
| `pan_scrolls` prop (a drag scrolls at the edge; in `opraying/ui-runtime`, needs `schedule_frame` and `set_scroll_offset`) | yes | ? | ? | ? | ? | ? | Only what is in view can be reached by a drag |
| `pan_hold` prop (event once a drag rests; in `opraying/ui-runtime`, needs `schedule_frame`) | yes | ? | ? | ? | ? | ? | A closed folder does not open under a drag |
| A strip that scrolls sideways passes the upright wheel on | yes | ? | ? | ? | ? | yes | The page stops scrolling with the pointer over the strip |
| Selected text keeps its runs (colours, line height) | yes | ? | ? | ? | ? | yes | The text jumps and turns one colour |
| Programmatic scroll while the user is scrolling | yes | no (dropped) | ? | ? | ? | ? | Content jumps or stays where it was |

## Text area (`ui:custom:text_area`)

| What | AppKit | UIKit | Android | GTK | WinUI 3 | Dom | Without it |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `text_runs` prop (style, size and colour of ranges) | yes | no | no | no | no | no | Source text in one style |
| `selection` prop and `select` event | yes | no | no | no | no | no | Format buttons act on nothing, and do not show where the caret is |
| `text_keys` prop and `text_key` event | yes | no | no | no | no | no | Tab leaves the field, Return does not continue a list |
| `bare`, `text_inset`, `font_size`, `font_mono`, `line_height`, `text_color` | yes | no | no | no | no | no | The system's own field inside the component's frame |
| Runs in one paragraph (`__rich_runs`) | yes | ? | ? | ? | ? | no | Plain text |
| Links inside such a paragraph | no | no | no | no | no | no | Styled as links, a press does nothing (`TextRun` has no `href`) |

## Video and web view

| What | AppKit | UIKit | Android | GTK | WinUI 3 | Dom | Without it |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `command` prop (`"3 seek 12.5"`; in `opraying/ui-runtime`, needs `run_command` of the view) | yes | yes | yes | yes | yes | yes, but not in `opraying/ui`'s own `UiDom` | A component cannot seek or go back |
| Video: `time` event (`now,length`) | yes | no | no | no | no | no | No position bar |
| Video: `load_error` event, `state` = `ended` | yes | no | no | no | no | no | A film that fails or ends says nothing |
| Video: `loop` | yes | ? | ? | ? | ? | ? | It stops at the end |
| Video: `data:` URLs | yes (through a temporary file) | no | no | no | no | ? | Nothing plays |
| Web view: `navigation` event (`loading,back,forward,progress,url,title`) | yes | no | no | no | no | no | Back and forward cannot be shown, no title |
| Web view: `load_error` when a page fails to load | yes | no | no | no | no | no | An empty page |

## Overlays

| What | AppKit | UIKit | Android | GTK | WinUI 3 | Dom | Without it |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Popover in a layer of its own, placed at its anchor | yes | yes | yes | yes | no (`set_popover_frame` does nothing) | yes | The panel is laid out in place |
| `anchor_x` (open at the pointer, for context menus) | yes | no | no | no | no | no | A context menu opens at the edge of the element |
| `placement` prop | yes | yes | yes | yes | no | yes | Always the default side |
| `grow_to_anchor` prop (no narrower than what it opens from) | yes | yes (untried) | yes (untried) | yes (untried) | no | yes (untried) | The list of a select is narrower than its field |
| Anchor position includes the transforms above it | yes | ? | ? | ? | ? | n/a | The popover opens where the anchor would be without the scroll |

## Drawing and motion

| What | AppKit | UIKit | Android | GTK | WinUI 3 | Dom | Without it |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `animate_presence_exit` (leave animation of a node that stays mounted) | yes | no | no | no | no | no | It disappears at once |
| Italic text on a canvas (`draw_text(italic=)`, `font = "italic …"`) | yes | yes (the same code) | yes, slanted; not run | yes, not run | no | yes | Upright text. The WebGPU canvas has none either, on any platform; widths are measured upright |
| `current_color` prop of a canvas (its `batch` in the colour of the text around it; in `opraying/ui-runtime`, no host work) | yes | yes | yes | yes | yes | yes, but not in `opraying/ui`'s own `UiDom` | Icons keep the light theme's ink |
| `cursor` prop | yes | n/a | n/a | yes | no | yes | The arrow stays over links and column edges |
| Text outside a clip is drawn before a transform brings it in | yes | ? | ? | ? | ? | n/a | Blank text after scrolling sideways |
| Text of a field that is edited where a transform brought it | yes | ? | ? | ? | ? | n/a | The field looks empty while it is edited |
| `__multiline` on a `TextField` | yes | no | no | no | no | yes | One line only |
| View recycling (`should_recycle` and its two hooks) | yes | no | no | no | no | no | Slower long lists, nothing visible |
| `leaf_baseline` | yes | yes | no | no | no | n/a | `items-baseline` falls back to the bottom of the box |

## Accessibility

| What | AppKit | UIKit | Android | GTK | WinUI 3 | Dom |
| --- | --- | --- | --- | --- | --- | --- |
| `role`, `aria-label` read from props | yes | ? (sets some labels, does not read these props) | ? (same) | no | no | yes |

## Where the AppKit code is

| What | Start here |
| --- | --- |
| Modifiers, click count, wheel | `HostAppKit/appkit_input.mbt` |
| Context menu | `HostAppKit/appkit_popover.mbt`, search `HOST_HANDLES_CONTEXT_MENU` |
| Popover anchor and focus | `HostAppKit/appkit_popover.mbt`: `view_rect_in_window`, `window_of_field` |
| `scroll_into_view`, `native_focus` | `HostAppKit/appkit_layout.mbt`, `run_host_effect` |
| Text area | `HostAppKit/appkit_text_area.mbt` |
| Video, web view | `HostAppKit/appkit_video.mbt`, `HostAppKit/appkit_webview.mbt` |
| Leave animation | `HostMotionAppKit/appkit_motion.mbt`, `animate_presence_exit` |

`HostOps` fields have defaults, so a host that lacks one still compiles: the
compiler will not point these out. The portable side (names, payloads, bubbling)
is in `opraying/ui-runtime`, `UiNativeReconciler`; its tests drive the mock host
and show what a host must report.

## System events (`mbt-caps` / `mbt-caps-native`)

What an app hears back from the system. macOS (`CapsMacos`) has all of the
events in this table.

| Event | API | Missing on |
| --- | --- | --- |
| Global shortcut pressed | `hotkey_register(on_trigger=)` | platforms without a `HotkeyDriver` (web, iOS, Android) |
| Menu bar / tray item chosen, with the new checked state | `tray_create(on_event=)` | platforms without a `TrayDriver` |
| Notification shown, clicked, action chosen, dismissed, refused | `notification_on_event` | Windows, Linux, web, iOS, Android: `NotificationDriver::on_event` keeps its default and reports nothing |
| Reading aloud is over; the microphone is open or closed, and why | `SpeechHost::on_event` | iOS and visionOS have it but do not wake the app for it; Android, Windows, Linux, web: `SpeechDriver::on_event` keeps its default and reports nothing |
| Secondary window closed by the user | `on_secondary_window_closed` | Windows, Linux: `WindowManagerDriver::on_window_closed` keeps its default; there the id also stays taken |

macOS details other drivers should match: `notification_show` fails without an
app bundle, asks for permission the first time, and reports a refusal as
`Failed`; `silent` leaves the sound out; menus show submenus as submenus and
accelerators as key equivalents. Choosing an entry of the dock menu
(`set_dock_menu`) wakes the app.

A further window holds a view tree of its own with `open_window` of
`opraying/caps-ui/CapsUi`: it shares signals with the rest of the app, follows
its theme, and keeps the keys typed in it to itself. The program that runs the
app says how with `set_window_presenter`; the macOS runner of `opraying/verx`
does. Without one, `open_window` is an `Err` and opens nothing.

| Also | macOS | Elsewhere |
| --- | --- | --- |
| Further windows with content (`open_window`) | yes | no: no runner sets a presenter |
| Several of them | each a window of its own, whatever "Prefer tabs" says; without a place given, beside the last one | not checked |
| Bring the app to the front (`activate_app`, also out of the Dock) | yes | no: the call answers false |
| Dock menu (`set_dock_menu`) | handed to the Dock | no Dock |
| Battery level, network path and its changes, sleep, wake and lock screen | from the system | not checked; without a driver the in-memory one gives a fixed answer |
| Local time (`utc_offset_ms`, for the time axes of charts) | the zone set now, with summer time | no: UTC |
| Programs an app starts (`Process`) | output while it runs, standard input, exit code | Linux has the same driver (`PosixProcessDriver`), not run there yet; Windows has its own |
| Dictation (`start_stt`) | asks for speech recognition and the microphone, and needs `speech` and `microphone` under `privacy`; after `stop_stt` the last transcript still comes | iOS, visionOS: the same code, not run there yet; others not checked |
| Permissions (`PermissionDriver`) | the real answer for each kind; asks for the camera, the microphone, photos, contacts and notifications; the location is asked for by its own driver | iOS: gives the state and never asks |
| Pick a colour from the screen (`EyedropperHost::pick`) | does not wait: the app goes on while the user chooses | the default calls `pick_color`, which may block |
| Share menu (`share`) | the system's menu, at the pointer | see each `ShareDriver` |

## Native controls

| What | AppKit | Elsewhere |
| --- | --- | --- |
| A menu button shows whether it chooses (two chevrons, a tick beside the item in its title) or acts (one chevron) | yes | no: a plain button |
| Gradients fade as in CSS when a stop is see-through (`css_gradient_stops` of `opraying/fabric`) | yes, and UIKit | canvas gradients everywhere take the stops as they are |
