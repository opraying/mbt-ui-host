///|
test "keys that scroll: which way, and with which modifiers" {
  let none = @UiHostCore.InputModifiers::none()
  assert_true(scroll_key_of(49, none) is Some(Page(1)))
  assert_true(scroll_key_of(49, { ..none, shift: true, }) is Some(Page(-1)))
  assert_true(scroll_key_of(119, none) is Some(End(1)))
  assert_true(scroll_key_of(126, { ..none, meta: true, }) is Some(End(-1)))
  assert_true(scroll_key_of(126, { ..none, alt: true, }) is None)
  assert_true(scroll_key_of(125, { ..none, shift: true, }) is None)
  assert_true(scroll_key_of(0, none) is None)
}

///|
test "a key scrolls what is around the pressed place, then what is around that" {
  let win = make_vibrant_window(
    title="ScrollKeys",
    width=640.0,
    height=360.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  session.begin_batch()
  let row = session.create_node(HStack)
  session.set_class(row, "w-full h-full flex-row")
  let mk = fn(id : String, class : String, tall : String) {
    let scroll = session.create_node(Scroll)
    session.set_prop(scroll, TestId(id))
    session.set_class(scroll, class)
    let inner = session.create_node(VStack)
    session.set_prop(inner, TestId("\{id}-in"))
    session.set_class(inner, "w-full shrink-0 \{tall}")
    session.insert_before(scroll, inner)
    (scroll, inner)
  }
  let (side, _) = mk("side", "w-[100px] h-full", "h-[900px]")
  let (page, page_in) = mk("page", "w-[500px] h-full", "h-[1200px]")
  let (nested, _) = mk("nested", "w-[200px] h-[100px]", "h-[300px]")
  session.insert_before(session.root_node().id, row)
  session.insert_before(row, side)
  session.insert_before(row, page)
  session.insert_before(page_in, nested)
  session.end_batch()
  let node = fn(id : String) { surface.node_by_testid(id).unwrap() }
  let to = fn(id : String, y : Double) {
    surface.set_scroll_offset(node(id), 0.0, y)
  }
  // Nothing pressed: the largest, and only the way it can go.
  assert_eq(surface.scroll_for_key(0, 1), Some(node("page")))
  assert_eq(surface.scroll_for_key(0, -1), None)
  assert_eq(surface.scroll_for_key(1, 0), None)
  surface.pressed_node = Some(node("side-in"))
  assert_eq(surface.scroll_for_key(0, 1), Some(node("side")))
  surface.pressed_node = Some(node("nested-in"))
  assert_eq(surface.scroll_for_key(0, 1), Some(node("nested")))
  // At its end the one around it goes on, and at the end of that nothing does.
  to("nested", 1000.0)
  assert_eq(surface.scroll_for_key(0, 1), Some(node("page")))
  to("page", 5000.0)
  assert_eq(surface.scroll_for_key(0, 1), None)
  assert_true(surface.scroll_by_key(Line(0, -1)))
  session.dispose()
  surface.close()
}

///|
test "a press in another pane takes the keys off a list" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let mk = fn(kind : @UiHostCore.NativeKind, parent : Int32) {
    let id = surface.create_node(kind)
    surface.insert_before(parent, id, None)
    id
  }
  let side = mk(Scroll, 0)
  let list = mk(VStack, side)
  let row = mk(RowButton, list)
  let foot = mk(VStack, side)
  let bar = mk(VStack, 0)
  let page = mk(Scroll, 0)
  let text = mk(VStack, page)
  surface.nodes.get(list).unwrap().aria_role = "tree"
  surface.set_handled_events(list, @HostDriverCore.HOST_HANDLES_KEY)
  let after = fn(pressed : Int32) {
    surface.note_key_scope(row)
    surface.leave_list_for_pane(pressed)
    surface.key_scope
  }
  assert_eq(after(row), Some(list))
  assert_eq(after(foot), Some(list))
  assert_eq(after(bar), Some(list))
  assert_eq(after(text), None)
  assert_eq(after(page), None)
}

///|
test "Tab goes on from where the focused node was removed" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let ids = Array::makei(4, _ => {
    let id = surface.create_node(RowButton)
    surface.insert_before(0, id, None)
    surface.set_handled_events(id, @HostDriverCore.HOST_HANDLES_PRESS)
    id
  })
  surface.commit()
  surface.pressed_node = Some(ids[0])
  surface.focused_node = Some(ids[1])
  surface.detach_node(ids[1])
  surface.commit()
  assert_eq(surface.focused_node, None)
  let from = fn(back : Bool) {
    let at = surface.stop_beside(surface.pressed_place().unwrap(), back~)
    surface.key_view_loop_members.get(if back { at - 1 } else { at + 1 })
  }
  assert_eq(from(false), Some(ids[2]))
  assert_eq(from(true), Some(ids[0]))
}
