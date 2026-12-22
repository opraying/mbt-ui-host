///|
test "Tab loop: drawn buttons are stops, a key list is one stop, its rows are none" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let press = @HostDriverCore.HOST_HANDLES_PRESS
  let button = surface.create_node(RowButton)
  let inert = surface.create_node(RowButton)
  let list = surface.create_node(VStack)
  let row = surface.create_node(RowButton)
  surface.insert_before(0, button, None)
  surface.insert_before(0, inert, None)
  surface.insert_before(0, list, None)
  surface.insert_before(list, row, None)
  surface.set_handled_events(button, press)
  surface.set_handled_events(row, press)
  surface.set_handled_events(list, @HostDriverCore.HOST_HANDLES_KEY)
  surface.nodes.get(list).unwrap().aria_role = "tree"
  surface.commit()
  assert_eq(surface.key_view_loop_members, [button, list])
  assert_true(surface.nodes.get(list).unwrap().view.can_become_key_view())
  assert_false(surface.nodes.get(row).unwrap().key_focus)
  // A press on a row aims the arrow keys at its list.
  surface.note_key_scope(row)
  assert_eq(surface.key_scope, Some(list))
  surface.note_key_scope(button)
  assert_eq(surface.key_scope, None)
  // Leaving the tree unregisters the view.
  surface.detach_node(button)
  surface.commit()
  assert_false(surface.nodes.get(button).unwrap().key_focus)
  assert_eq(surface.key_view_loop_members, [list])
}

///|
test "an open popover's menu has the keyboard, unless its own field is focused" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let pop = surface.create_node(Popover)
  let field = surface.create_node(TextField)
  let menu = surface.create_node(VStack)
  surface.insert_before(0, pop, None)
  surface.insert_before(pop, field, None)
  surface.insert_before(pop, menu, None)
  surface.set_handled_events(menu, @HostDriverCore.HOST_HANDLES_KEY)
  surface.nodes.get(menu).unwrap().aria_role = "menu"
  assert_eq(surface.popup_key_list(), None)
  surface.open_popovers.push(pop)
  assert_eq(surface.popup_key_list(), Some(menu))
  surface.focused_node = Some(field)
  assert_eq(surface.popup_key_list(), None)
}

///|
test "revealing a row scrolls only as far as it has to" {
  // Viewport of 100 at 50: a row in view stays, others come to the near edge.
  assert_eq(nearest_scroll_y(50.0, 100.0, 80.0, 30.0), 50.0)
  assert_eq(nearest_scroll_y(50.0, 100.0, 20.0, 30.0), 16.0)
  assert_eq(nearest_scroll_y(50.0, 100.0, 140.0, 30.0), 74.0)
  // Taller than the viewport: its start wins.
  assert_eq(nearest_scroll_y(0.0, 100.0, 200.0, 300.0), 196.0)
}
