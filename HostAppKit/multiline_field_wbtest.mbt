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
test "focus: a field below the fold is scrolled into view, through nested scrolls" {
  let win = make_vibrant_window(
    title="reveal",
    width=400.0,
    height=300.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  session.begin_batch()
  let scroll = fn(id : String, cls : String, parent : Int32) {
    let sc = session.create_node(Scroll)
    session.set_prop(sc, TestId(id))
    session.set_class(sc, cls)
    session.insert_before(parent, sc)
    let gap = session.create_node(VStack)
    session.set_class(gap, "w-full h-[900px] shrink-0")
    session.insert_before(sc, gap)
    sc
  }
  let outer = scroll(
    "outer",
    "w-full h-full flex flex-col",
    session.root_node().id,
  )
  let inner = scroll("inner", "w-full h-[200px] shrink-0 flex flex-col", outer)
  let field = session.create_node(TextField)
  session.set_prop(field, TestId("deep"))
  session.set_class(field, "w-[200px] h-[32px] shrink-0")
  session.insert_before(inner, field)
  session.end_batch()
  let node = fn(id : String) {
    surface.nodes.get(surface.node_by_testid(id).unwrap()).unwrap()
  }
  assert_true(focus_key_stop(node("deep"), win))
  for id in ["inner", "outer"] {
    let y = node(id).clip_view.unwrap().as_nsview().bounds().origin.y
    assert_true(y > 600.0)
  }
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

///|
test "field: text that wraps starts at the top of its box, a single line is in the middle" {
  let win = make_vibrant_window(
    title="field alignment",
    width=400.0,
    height=300.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  session.begin_batch()
  for item in [("line", false, "h-[90px]"), ("area", true, "h-[56px]")] {
    let (id, many, height) = item
    let field = session.create_node(TextField)
    session.set_prop(field, TestId(id))
    session.set_prop(field, CustomProp("__multiline", Bool(many)))
    session.set_prop(field, Value("one"))
    session.set_class(field, "w-[200px] shrink-0 px-3 py-2 " + height)
    session.insert_before(session.root_node().id, field)
  }
  session.end_batch()
  let frame = fn(id : String) {
    let node = surface.nodes.get(surface.node_by_testid(id).unwrap()).unwrap()
    let field = node.field.unwrap()
    field.set_bezeled(false)
    layout_text_child(node, node.last_w, node.last_h)
    field.as_nsview().frame()
  }
  let area = frame("area")
  assert_eq((area.origin.y, area.size.height), (8.0, 40.0))
  let line = frame("line")
  assert_true(line.size.height < 30.0)
  assert_eq(line.origin.y, (90.0 - line.size.height) / 2.0)
  // The node of a text area used for an ordinary field.
  session.remove_prop(
    surface.node_by_testid("area").unwrap(),
    "custom:__multiline",
  )
  let reused = frame("area")
  assert_eq(reused.origin.y, (56.0 - reused.size.height) / 2.0)
}
