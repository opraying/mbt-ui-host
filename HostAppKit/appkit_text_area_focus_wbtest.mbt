///|
test "the frame around a text area knows that it has the keyboard" {
  let win = make_vibrant_window(
    title="A frame",
    width=300.0,
    height=200.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  register_system_views(surface)
  session.begin_batch()
  let frame = session.create_node(VStack)
  session.set_class(
    frame, "w-[200px] h-[100px] opacity-50 focus-within:opacity-100",
  )
  session.set_prop(frame, TestId("frame"))
  let area = session.create_node(Custom("text_area"))
  session.set_class(area, "w-full h-full")
  session.set_prop(area, TestId("area"))
  session.insert_before(session.root_node().id, frame)
  session.insert_before(frame, area)
  session.end_batch()
  let seen = fn() {
    surface.nodes.get(surface.node_by_testid("frame").unwrap()).unwrap().view.alpha_value()
  }
  assert_eq(seen(), 0.5)
  let sv = @AppKit.NSScrollView::from_object(
    surface
    .view_of(surface.node_by_testid("area").unwrap())
    .unwrap()
    .as_object(),
  )
  let tv = sv.document_view().unwrap()
  assert_true(win.make_first_responder(Some(tv.as_nsresponder())))
  assert_eq(seen(), 1.0)
  assert_true(win.make_first_responder(None))
  assert_eq(seen(), 0.5)
  win.close()
}
