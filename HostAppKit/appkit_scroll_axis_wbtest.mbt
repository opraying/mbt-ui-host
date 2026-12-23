///|
/// A page that scrolls down with a strip in it that scrolls sideways, and a
/// text that can be selected.
fn strip_page() -> (AppKitSurface, (String) -> (Double, Double)) {
  let win = make_vibrant_window(
    title="A strip in a page",
    width=400.0,
    height=200.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  session.begin_batch()
  let page = session.create_node(Scroll)
  session.set_class(page, "w-[400px] h-[200px]")
  session.set_prop(page, TestId("page"))
  let strip = session.create_node(Scroll)
  session.set_class(strip, "w-full h-[100px] shrink-0")
  session.set_prop(strip, Horizontal(true))
  session.set_prop(strip, TestId("strip"))
  let wide = session.create_node(VStack)
  session.set_class(wide, "w-[1200px] h-[100px] shrink-0")
  let rest = session.create_node(VStack)
  session.set_class(rest, "w-full h-[900px] shrink-0")
  let words = session.create_node(Label)
  session.set_prop(words, Selectable(true))
  session.set_prop(words, Text("To copy"))
  session.set_prop(words, TestId("words"))
  session.insert_before(session.root_node().id, page)
  session.insert_before(page, strip)
  session.insert_before(strip, wide)
  session.insert_before(page, rest)
  session.insert_before(rest, words)
  session.end_batch()
  let at = fn(testid : String) {
    let id = surface.node_by_testid(testid).unwrap()
    let sv = surface.nodes.get(id).unwrap().scroll_view.unwrap()
    let o = sv.document_visible_rect().origin
    (o.x, o.y)
  }
  (surface, at)
}

///|
test "a strip that scrolls sideways leaves the upright wheel to the page" {
  let (surface, at) = strip_page()
  assert_true(surface.send_wheel_testid("strip", 50.0, 50.0, 0.0, -40.0))
  assert_eq(at("strip"), (0.0, 0.0))
  assert_true(at("page").1 > 0.0)
  let down = at("page")
  // The strip itself moves with the frames that follow; the page stays.
  assert_true(surface.send_wheel_testid("strip", 50.0, 50.0, -40.0, 0.0))
  assert_eq(at("page"), down)
  surface.close()
}

///|
test "text keeps its colours and line height while it is selected" {
  let (surface, _) = strip_page()
  let id = surface.node_by_testid("words").unwrap()
  let field = surface.nodes.get(id).unwrap().field.unwrap()
  assert_true(field.allows_editing_text_attributes())
  surface.close()
}
