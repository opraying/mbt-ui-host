# Changelog

All notable changes to this project are documented here. The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

- `UiGuest`: `HostGuestUi::create` routes every non-`ui:` tag to the `ComponentHost` (bare component names such as `Dialog`, namespaced `acme:Counter`); the `kit:` prefix is no longer special. The component host owns naming validation (ui-native rejects `kit:`). Part of the Component Authoring wire switch (spec §5.3).

## 0.1.18

- `UiHostCore`: add `DeviceChange` (one variant per `HostDeviceHub::set_*` setter) with `HostDeviceHub::apply` / `apply_all`, so engines push environment changes through the device hub alone.
- New `UiGuest` package (`native+js`): the engine-neutral guest UI contract (`GuestUi`, `GuestEvent`, `HostGuestUi`, `ComponentHost`), moved from `opraying/ui-hermes/GuestUi`.
- `ComponentHost::command` now takes a `@HostValue.HostArg` and returns `@HostValue.HostRet`. `HostGuestUi::run_op` forwards the argument unchanged, so `Bytes` reach kit components intact instead of becoming `""`. On the string `GuestUi::command` surface, non-scalar results are a `BadArgs` error.
- Depend on `opraying/host-value@0.1.0`.

## 0.1.2

- Version currently recorded in `moon.mod`. Earlier changes are in the git history.
