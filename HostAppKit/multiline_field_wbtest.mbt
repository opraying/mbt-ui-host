///|
test "field: natural width fits the placeholder and does not follow the text" {
  let win = make_vibrant_window(
    title="field width",
    width=600.0,
    height=200.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  session.begin_batch()
  let row = session.create_node(HStack)
  session.set_class(row, "flex-row items-start")
  let field = session.create_node(TextField)
  session.set_prop(field, TestId("f"))
  session.set_prop(
    field,
    Placeholder("Filter the whole list by keyword or tag"),
  )
  session.insert_before(session.root_node().id, row)
  session.insert_before(row, field)
  session.end_batch()
  let width = fn() {
    surface.nodes.get(surface.node_by_testid("f").unwrap()).unwrap().view.bounds().size.width
  }
  let empty = width()
  assert_true(empty > 200.0 && empty < 400.0)
  session.begin_batch()
  session.set_prop(field, Value("a"))
  session.end_batch()
  assert_eq(width(), empty)
  session.begin_batch()
  session.set_prop(field, Value("a long text ".repeat(10)))
  session.end_batch()
  assert_eq(width(), empty)
}

///|
test "text area: Return adds a line, Tab puts the caret at the end; a secure field stays on one line" {
  let win = make_vibrant_window(
    title="multiline",
    width=400.0,
    height=300.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  let events : Array[@UiHostCore.HostEvent] = []
  session.begin_batch()
  let first = session.create_node(TextField)
  session.set_prop(first, TestId("first"))
  session.set_prop(first, CustomProp("__secure", Bool(true)))
  session.set_class(first, "w-[200px] h-[32px]")
  let area = session.create_node(TextField)
  session.set_prop(area, TestId("area"))
  session.set_prop(area, CustomProp("__multiline", Bool(true)))
  session.set_prop(area, Value("one"))
  session.set_class(area, "w-[200px] h-[80px]")
  session.set_event_listener(area, Some(fn(ev) { events.push(ev) }))
  session.insert_before(session.root_node().id, first)
  session.insert_before(session.root_node().id, area)
  session.end_batch()
  let node = fn(id : String) {
    surface.nodes.get(surface.node_by_testid(id).unwrap()).unwrap()
  }
  let one_line = fn(n : AppKitNode) {
    n.field.unwrap().as_nscontrol().cell().unwrap().uses_single_line_mode()
  }
  assert_true(one_line(node("first")))
  assert_false(one_line(node("area")))
  assert_false(surface.insert_field_newline())
  assert_true(
    win.make_first_responder(Some(focusable_responder(node("first")))),
  )
  assert_false(surface.insert_field_newline())
  assert_true(focus_key_stop(node("area"), win))
  let area_field = node("area").field.unwrap()
  assert_true(area_field.as_nsview().is_first_responder_or_field_editor())
  assert_eq(area_field.selection_range(), Some((3, 0)))
  assert_eq(surface.focused_node, surface.node_by_testid("area"))
  assert_true(area_field.as_nscontrol().current_editor() is Some(_))
  assert_true(surface.insert_field_newline())
  assert_true(events.contains(Edit("one\n")))
}
