///|
test "the anchor of a popover is where a translate has moved it" {
  let win = make_vibrant_window(
    title="Moved anchor",
    width=640.0,
    height=480.0,
    chromeless=true,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  session.begin_batch()
  let strip = session.create_node(HStack)
  session.set_class(strip, "w-[600px] h-[40px] flex-row")
  let box = session.create_node(HStack)
  session.set_class(box, "w-[100px] h-[20px]")
  session.set_prop(box, TestId("box"))
  session.insert_before(session.root_node().id, strip)
  session.insert_before(strip, box)
  session.end_batch()
  win.display_if_needed()
  let view = surface.view_of(surface.node_by_testid("box").unwrap()).unwrap()
  let before = view_rect_in_window(view, view.bounds())
  let by_frame = view.convert_rect_to_view(view.bounds())
  assert_true((before.origin.y - by_frame.origin.y).abs() < 0.01)
  session.set_prop(strip, TranslateX(-30.0))
  let after = view_rect_in_window(view, view.bounds())
  assert_true((after.origin.x - before.origin.x + 30.0).abs() < 0.01)
  assert_true((after.origin.y - before.origin.y).abs() < 0.01)
  assert_true((after.size.width - 100.0).abs() < 0.01)
  session.dispose()
  surface.close()
}
