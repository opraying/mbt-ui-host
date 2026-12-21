///|
test "app_lifecycle_state_for maps NSApplication hidden/active onto AppLifecycleState" {
  assert_eq(app_lifecycle_state_for(hidden=false, active=true), Active)
  assert_eq(app_lifecycle_state_for(hidden=false, active=false), Inactive)
  assert_eq(app_lifecycle_state_for(hidden=true, active=false), Background)
  assert_eq(app_lifecycle_state_for(hidden=true, active=true), Background)
}

///|
test "attach_device_hub syncs layout direction; headless surfaces leave app_state alone" {
  let surface = AppKitSurface::new_headless(width=200.0, height=100.0)
  let hub = @UiHostCore.HostDeviceHub::new()
  hub.set_layout_direction(Rtl)
  hub.set_app_state(Background)
  surface.root_view.set_user_interface_layout_direction(
    @AppKit.NSUserInterfaceLayoutDirection::left_to_right(),
  )
  let dirs : Array[@UiHostCore.LayoutDirection] = []
  let unsub = hub.on_direction(fn(d) { dirs.push(d) })
  surface.attach_device_hub(hub)
  assert_eq(hub.state().direction, Ltr)
  assert_eq(hub.state().app_state, Background)
  surface.root_view.set_user_interface_layout_direction(
    @AppKit.NSUserInterfaceLayoutDirection::right_to_left(),
  )
  surface.sync_device_hub()
  assert_eq(hub.state().direction, Rtl)
  assert_eq(dirs, [Ltr, Rtl])
  unsub()
  surface.close()
}

///|
test "__dark_mode applies the effective appearance; the hub keeps reporting the system one" {
  let surface = AppKitSurface::new_headless(width=200.0, height=100.0)
  let hub = @UiHostCore.HostDeviceHub::new()
  surface.attach_device_hub(hub)
  let system : @UiHostCore.ColorScheme = if system_appearance_is_dark() {
    Dark
  } else {
    Light
  }
  assert_eq(hub.state().color_scheme, system)
  // The session's effect pins the window to the opposite of the system; the
  // window shows it, while what the host reports stays the system appearance.
  let pinned = !system_appearance_is_dark()
  ignore(
    (surface.host_ops().run_host_effect)(
      "__dark_mode",
      None,
      if pinned {
        "1"
      } else {
        "0"
      },
    ),
  )
  assert_eq(surface.window_is_dark(), pinned)
  assert_eq(surface.is_dark_mode(), system_appearance_is_dark())
  assert_eq(hub.state().color_scheme, system)
  surface.set_appearance(None)
  surface.close()
}

///|
test "set_app_appearance requests reach attached hubs as the app preference" {
  let surface = AppKitSurface::new_headless(width=200.0, height=100.0)
  let hub = @UiHostCore.HostDeviceHub::new()
  surface.attach_device_hub(hub)
  let seen : Array[@UiHostCore.ColorScheme?] = []
  let unsub = hub.on_app_appearance(fn(p) { seen.push(p) })
  let app = @AppKit.NSApplication::shared_application()
  set_app_appearance(app, Some(true))
  set_app_appearance(app, None)
  assert_eq(seen, [Some(Dark), None])
  // A closed surface's hub no longer receives requests.
  surface.close()
  set_app_appearance(app, Some(false))
  assert_eq(seen, [Some(Dark), None])
  set_app_appearance(app, None)
  unsub()
}
