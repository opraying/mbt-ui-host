///|
test "a press on a drawing is a press on the button around it" {
  let win = make_vibrant_window(
    title="Picture in a button",
    width=300.0,
    height=200.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  register_canvas_view(surface, session)
  let got : Array[String] = []
  session.begin_batch()
  let root = session.create_node(VStack)
  session.set_class(root, "flex flex-col w-full h-full p-4 bg-white")
  let button = session.create_node(RowButton)
  session.set_prop(button, TestId("pic-button"))
  session.set_class(button, "w-[80px] h-[40px]")
  session.set_event_listener(
    button,
    Some(fn(ev) { if ev is Press { got.push("button") } }),
  )
  // It covers the button, so every press lands on it.
  let picture = session.create_node(Custom("canvas"))
  session.set_prop(picture, TestId("pic-canvas"))
  session.set_class(picture, "w-[80px] h-[40px]")
  session.set_event_listener(
    picture,
    Some(fn(ev) { if ev is Press { got.push("picture") } }),
  )
  session.insert_before(session.root_node().id, root)
  session.insert_before(root, button)
  session.insert_before(button, picture)
  session.end_batch()
  let button_id = surface.node_by_testid("pic-button").unwrap()
  let picture_id = surface.node_by_testid("pic-canvas").unwrap()
  surface.set_handled_events(button_id, @HostDriverCore.HOST_HANDLES_PRESS)
  assert_true(surface.click_through_window_testid("pic-button"))
  assert_eq(got, ["button"])
  // One that is drawn on keeps the mouse.
  surface.set_handled_events(picture_id, @HostDriverCore.HOST_HANDLES_POINTER)
  assert_true(surface.click_through_window_testid("pic-button"))
  assert_eq(got, ["button", "picture"])
  win.close()
}
