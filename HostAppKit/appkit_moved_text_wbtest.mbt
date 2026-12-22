///|
test "text outside a clip is drawn, for a translate may bring it into view" {
  let win = make_vibrant_window(
    title="Moved text",
    width=640.0,
    height=480.0,
    chromeless=true,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  session.begin_batch()
  let clip = session.create_node(HStack)
  session.set_class(clip, "w-[200px] h-[40px] flex-row overflow-hidden")
  let strip = session.create_node(HStack)
  session.set_class(strip, "w-[600px] h-full shrink-0 flex-row")
  let gap = session.create_node(HStack)
  session.set_class(gap, "w-[300px] h-full shrink-0")
  let label = session.create_node(Label)
  session.set_class(label, "truncate")
  session.set_prop(label, TestId("far"))
  session.set_prop(label, Text("far"))
  session.insert_before(session.root_node().id, clip)
  session.insert_before(clip, strip)
  session.insert_before(strip, gap)
  session.insert_before(strip, label)
  session.end_batch()
  win.display_if_needed()
  let far = surface.view_of(surface.node_by_testid("far").unwrap()).unwrap()
  assert_true(far.bounds().size.width > 0.0)
  // AppKit gives the view a picture of this size.
  assert_true(far.visible_rect().size.width >= far.bounds().size.width)
  session.dispose()
  surface.close()
}
