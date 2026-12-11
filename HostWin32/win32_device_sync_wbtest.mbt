///|
test "win32_layout_direction_for_langid maps RTL UI languages" {
  // en-US, de-DE, ja-JP, LANG_NEUTRAL (off-Windows fallback)
  assert_eq(win32_layout_direction_for_langid((0x0409 : UInt16)), Ltr)
  assert_eq(win32_layout_direction_for_langid((0x0407 : UInt16)), Ltr)
  assert_eq(win32_layout_direction_for_langid((0x0411 : UInt16)), Ltr)
  assert_eq(win32_layout_direction_for_langid((0x0000 : UInt16)), Ltr)
  // ar-SA, he-IL, fa-IR, ur-PK, ar-EG
  assert_eq(win32_layout_direction_for_langid((0x0401 : UInt16)), Rtl)
  assert_eq(win32_layout_direction_for_langid((0x040D : UInt16)), Rtl)
  assert_eq(win32_layout_direction_for_langid((0x0429 : UInt16)), Rtl)
  assert_eq(win32_layout_direction_for_langid((0x0420 : UInt16)), Rtl)
  assert_eq(win32_layout_direction_for_langid((0x0C01 : UInt16)), Rtl)
  // pa-IN (Gurmukhi) is LTR, pa-Arab-PK is RTL; sd-Arab-PK is RTL
  assert_eq(win32_layout_direction_for_langid((0x0446 : UInt16)), Ltr)
  assert_eq(win32_layout_direction_for_langid((0x0846 : UInt16)), Rtl)
  assert_eq(win32_layout_direction_for_langid((0x0859 : UInt16)), Rtl)
}

///|
test "win32_activate_device_changes maps WM_ACTIVATE onto AppState + WindowActive" {
  let hub = @UiHostCore.HostDeviceHub::new()
  // WA_INACTIVE
  hub.apply_all(win32_activate_device_changes(0UL))
  assert_eq(hub.state().app_state, Inactive)
  assert_false(hub.window_active())
  // WA_CLICKACTIVE with a minimized-state high word
  hub.apply_all(win32_activate_device_changes(0x0001_0002UL))
  assert_eq(hub.state().app_state, Active)
  assert_true(hub.window_active())
  // WA_INACTIVE with a minimized-state high word
  hub.apply_all(win32_activate_device_changes(0x0001_0000UL))
  assert_eq(hub.state().app_state, Inactive)
  assert_false(hub.window_active())
  // WA_ACTIVE
  hub.apply_all(win32_activate_device_changes(1UL))
  assert_eq(hub.state().app_state, Active)
  assert_true(hub.window_active())
}
