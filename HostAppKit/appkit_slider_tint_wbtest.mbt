///|
test "a slider's track takes its own colour before the design's" {
  let surface = AppKitSurface::new_headless(width=300.0, height=100.0)
  let id = surface.create_node(Slider)
  surface.insert_before(0, id, None)
  let node = surface.nodes.get(id).unwrap()
  let fill = fn() { node.slider.unwrap().track_fill_color() }
  let teal = @AppKit.NSColor::system_teal_color()
  let orange = @AppKit.NSColor::system_orange_color()
  node.slider_accent = Some(teal)
  refresh_slider_track(node)
  assert_true(fill() is Some(c) && c == teal)
  surface.set_prop(id, Color(Orange))
  assert_true(fill() is Some(c) && c == orange)
  // A new look from the design leaves the colour alone.
  node.slider_accent = None
  refresh_slider_track(node)
  assert_true(fill() is Some(c) && c == orange)
  surface.set_prop(id, Color(Primary))
  assert_true(fill() is None)
}
