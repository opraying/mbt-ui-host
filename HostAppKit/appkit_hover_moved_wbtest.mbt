///|
test "a row moved from under a pointer that rests is no longer hovered" {
  let win = make_vibrant_window(
    title="Rows",
    width=300.0,
    height=200.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  session.begin_batch()
  let page = session.create_node(VStack)
  session.set_class(page, "w-[300px] h-[200px] flex-col")
  let gap = session.create_node(VStack)
  session.set_class(gap, "w-full h-0 shrink-0")
  let row = session.create_node(VStack)
  session.set_class(
    row, "w-full h-[40px] shrink-0 opacity-50 hover:opacity-100",
  )
  session.set_prop(row, TestId("row"))
  session.insert_before(session.root_node().id, page)
  session.insert_before(page, gap)
  session.insert_before(page, row)
  session.end_batch()
  let id = surface.node_by_testid("row").unwrap()
  let node = surface.nodes.get(id).unwrap()
  let over = fn() {
    let (x0, y0, x1, y1) = window_box(node.view)
    @CoreFoundation.CGPoint::new((x0 + x1) / 2.0, (y0 + y1) / 2.0)
  }
  let at = over()
  let rest = fn() { at }
  node.is_hovered = true
  surface.note_hovered(id)
  // Nothing moved: whoever says so is believed.
  surface.leave_moved_hovers(fn() { @CoreFoundation.CGPoint::new(-9.0, -9.0) })
  assert_true(node.is_hovered)
  // It moved, but not away.
  node.view.set_frame_origin(@CoreFoundation.CGPoint::new(0.0, 10.0))
  surface.leave_moved_hovers(rest)
  assert_true(node.is_hovered)
  node.view.set_frame_origin(@CoreFoundation.CGPoint::new(0.0, 80.0))
  surface.leave_moved_hovers(rest)
  assert_false(node.is_hovered)
  assert_true(surface.hovered_nodes.is_empty())
  win.close()
}
