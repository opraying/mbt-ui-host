///|
test "what is under a pointer that rests is found anew" {
  let win = make_vibrant_window(
    title="Rest",
    width=300.0,
    height=200.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  let heard : Array[String] = []
  session.begin_batch()
  let page = session.create_node(VStack)
  session.set_class(page, "w-[300px] h-[200px] flex-col")
  let row = fn(name : String) {
    let row = session.create_node(VStack)
    session.set_class(
      row, "w-full h-[40px] shrink-0 opacity-50 hover:opacity-100",
    )
    session.set_prop(row, TestId(name))
    session.set_event_listener(
      row,
      Some(fn(ev) { if ev is Hover(on) { heard.push("\{name} \{on}") } }),
    )
    session.insert_before(page, row)
    row
  }
  let first = row("first")
  ignore(row("second"))
  session.insert_before(session.root_node().id, page)
  session.end_batch()
  let id = fn(name : String) { surface.node_by_testid(name).unwrap() }
  let at = {
    let (x0, y0, x1, y1) = window_box(
      surface.nodes.get(id("first")).unwrap().view,
    )
    @CoreFoundation.CGPoint::new((x0 + x1) / 2.0, (y0 + y1) / 2.0)
  }
  surface.hover_only(win, view_at(win, at))
  assert_eq(heard, ["first true"])
  // Asked again, nobody hears it twice.
  surface.hover_only(win, view_at(win, at))
  assert_eq(heard, ["first true"])
  // The row goes; the one that takes its place is under the pointer.
  heard.clear()
  session.begin_batch()
  session.destroy_node(first)
  session.end_batch()
  surface.hover_only(win, view_at(win, at))
  assert_true(heard.contains("second true"))
  heard.clear()
  surface.hover_only(win, None)
  assert_eq(heard, ["second false"])
  assert_true(surface.hovered_nodes.is_empty())
  win.close()
}
