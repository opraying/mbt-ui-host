///|
test "keys typed in another window of the app are left alone" {
  let make = fn() {
    let window = @AppKit.NSWindow::create_secondary(200.0, 100.0)
    window.set_released_when_closed(false)
    window
  }
  let own = make()
  let other = make()
  let surface = AppKitSurface::new(own)
  assert_false(surface.is_key_of_other_window(Some(own), own))
  assert_true(surface.is_key_of_other_window(Some(other), own))
  assert_false(surface.is_key_of_other_window(None, own))
  surface.close()
}
