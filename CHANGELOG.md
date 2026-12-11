# Changelog

All notable changes to this project are documented here. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## 0.1.22

- Fix: `HostAppKit` ARIA sync no longer resets the accessibility label / role / element flag of `Custom(_)` views; `define_view` controls own their accessibility (e.g. a custom `NSSwitch` exposes its title as the accessibility label).

## 0.1.21

- `UiGuest`: `HostGuestUi::create` routes every non-`ui:` tag to the `ComponentHost` (bare component names such as `Dialog`, namespaced `acme:Counter`); the `kit:` prefix is no longer special. The component host owns naming validation (ui-native rejects `kit:`). Part of the Component Authoring wire switch (spec §5.3).

## 0.1.20

- Fix (regression in 0.1.19): `HostAppKit` labels with a transparent background lost the second `text-shadow` layer (the label CALayer shadow), because the background pass no longer creates their layer. `sync_label_shadow_layer` now creates the layer when it needs one.

## 0.1.19

- `HostAppKit`: the 6 macOS system extended views (`ui:custom:text_area`, `radio`, `stepper`, `date_picker`, `color_well`, `glass_view`) moved here from `opraying/ui-native`'s `UiAppKit` as `appkit_system_views.mbt` with `pub fn register_system_views(AppKitSurface)`. `AppKitSurface::new` / `new_headless` (and so `mount_session`) register them, so engine guests driving `HostAppKit` directly (Hermes) no longer render them as empty `NSView`s. Already-defined names are kept, so a host `define_view` still overrides them.
- `HostAppKit`: the device hub now also syncs layout direction (`userInterfaceLayoutDirection`) and, for window-backed surfaces, the app lifecycle state (`NSApplication` hidden → `Background`, active → `Active`, else `Inactive`); `bind_window_lifecycle` observes `NSApplicationDid{BecomeActive,ResignActive,Hide,Unhide}Notification`.
- `UiHost`: `UiHostSession::device_hub()` returns the `HostDeviceHub` the session was created with.
- `UiHost`: creating a `Custom(name)` node with no registered `define_view` emits one dev diagnostic per unknown name (`[ui-host] unknown custom view "ui:custom:<name>": ...`), to `eprintln` by default or to `UiHostSession::set_diagnostic_handler`. Behavior is otherwise unchanged.
- Perf: cache text measurement (bounded cross-node cache, `AppKitSurface::text_measure_cache_stats`), label attributed strings, and visuals state in `HostAppKit`, and memoize `UiHost` leaf layout measurement.
- Perf: cut cross-layer prop/diff/layout/commit overhead on mount and idle flushes in `UiHost` (skip `host.commit` when nothing changed).
- Fix: `HostAppKit` `destroy_node_inner` clears `label_dirty`, `label_attr`, and `label_measures` so recycled nodes never reuse stale text state.
- Tests: deterministic PRNG fuzz tests for `HostAppKit` and `UiHost`.

## 0.1.18

- `UiHostCore`: add `DeviceChange` (one variant per `HostDeviceHub::set_*` setter) with `HostDeviceHub::apply` / `apply_all`, so engines push environment changes through the device hub alone.
- New `UiGuest` package (`native+js`): the engine-neutral guest UI contract (`GuestUi`, `GuestEvent`, `HostGuestUi`, `ComponentHost`), moved from `opraying/ui-hermes/GuestUi`.
- `ComponentHost::command` now takes a `@HostValue.HostArg` and returns `@HostValue.HostRet`. `HostGuestUi::run_op` forwards the argument unchanged, so `Bytes` reach kit components intact instead of becoming `""`. On the string `GuestUi::command` surface, non-scalar results are a `BadArgs` error.
- Depend on `opraying/host-value@0.1.0`.

## 0.1.2

- Version currently recorded in `moon.mod`. Earlier changes are in the git history.