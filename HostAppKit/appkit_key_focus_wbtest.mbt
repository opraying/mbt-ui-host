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
  // A drag handle answers to keys only.
  let handle = surface.create_node(RowButton)
  surface.insert_before(0, handle, None)
  surface.insert_before(0, list, None)
  surface.insert_before(list, row, None)
  surface.set_handled_events(handle, @HostDriverCore.HOST_HANDLES_KEY)
  surface.set_handled_events(button, press)
  surface.set_handled_events(row, press)
  surface.set_handled_events(list, @HostDriverCore.HOST_HANDLES_KEY)
  surface.nodes.get(list).unwrap().aria_role = "tree"
  surface.commit()
  assert_eq(surface.key_view_loop_members, [button, handle, list])
  assert_true(surface.nodes.get(list).unwrap().view.can_become_key_view())
  assert_false(surface.nodes.get(row).unwrap().key_focus)
  // Focus on the list shows its selected row.
  assert_eq(surface.selected_row(list), None)
  surface.nodes.get(row).unwrap().aria_selected = "true"
  assert_eq(surface.selected_row(list), Some(row))
  // A press on a row aims the arrow keys at its list.
  surface.note_key_scope(row)
  assert_eq(surface.key_scope, Some(list))
  surface.note_key_scope(button)
  assert_eq(surface.key_scope, None)
  // Leaving the tree unregisters the view.
  surface.detach_node(button)
  surface.commit()
  assert_false(surface.nodes.get(button).unwrap().key_focus)
  assert_eq(surface.key_view_loop_members, [handle, list])
}

///|
test "radio group: one Tab stop, the arrows wrap and skip what is disabled" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let group = surface.create_node(VStack)
  surface.insert_before(0, group, None)
  surface.nodes.get(group).unwrap().aria_role = "radiogroup"
  let opts = Array::makei(4, i => {
    let id = surface.create_node(RowButton)
    surface.insert_before(group, id, None)
    surface.set_handled_events(id, @HostDriverCore.HOST_HANDLES_PRESS)
    let n = surface.nodes.get(id).unwrap()
    n.aria_role = "radio"
    n.aria_checked = if i == 2 { "true" } else { "false" }
    id
  })
  surface.set_prop(opts[1], Disabled(true))
  surface.commit()
  // Buttons are stops only with the system's keyboard navigation on.
  for i in [0, 2, 3] {
    let v = surface.nodes.get(opts[i]).unwrap().view
    ignore(v.set_can_become_key_view(Some(true)))
  }
  assert_eq(surface.roving_group(opts[0]), Some(group))
  assert_eq(surface.group_stop(group), Some(opts[2]))
  assert_eq(surface.group_target(opts[0], "ArrowDown"), Some(opts[2]))
  assert_eq(surface.group_target(opts[3], "ArrowRight"), Some(opts[0]))
  assert_eq(surface.group_target(opts[0], "ArrowLeft"), Some(opts[3]))
  assert_eq(surface.group_target(opts[0], "End"), Some(opts[3]))
  // Outside its container a radio is an ordinary button.
  surface.nodes.get(group).unwrap().aria_role = ""
  assert_eq(surface.roving_group(opts[0]), None)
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

///|
test "an open popover without a trigger is no Tab stop" {
  let surface = AppKitSurface::new_headless(width=320.0, height=240.0)
  let button = surface.create_node(RowButton)
  let popover = surface.create_node(Popover)
  surface.insert_before(0, button, None)
  surface.insert_before(0, popover, None)
  surface.set_handled_events(button, @HostDriverCore.HOST_HANDLES_PRESS)
  // A menu in it gets its keys while it is open; Tab does not go there.
  let menu = surface.create_node(VStack)
  surface.insert_before(popover, menu, None)
  surface.nodes.get(menu).unwrap().aria_role = "menu"
  surface.set_handled_events(menu, @HostDriverCore.HOST_HANDLES_KEY)
  surface.commit()
  assert_eq(surface.key_view_loop_members, [button])
}

///|
test "menu bar titles: one Tab stop, Left and Right move without opening" {
  let surface = AppKitSurface::new_headless(width=320.0, height=240.0)
  let bar = surface.create_node(HStack)
  surface.insert_before(0, bar, None)
  surface.nodes.get(bar).unwrap().aria_role = "menubar"
  let both = @HostDriverCore.HOST_HANDLES_PRESS |
    @HostDriverCore.HOST_HANDLES_KEY
  let titles = [0, 1, 2].map(fn(_) {
    let id = surface.create_node(RowButton)
    surface.insert_before(bar, id, None)
    surface.nodes.get(id).unwrap().aria_role = "menuitem"
    surface.set_handled_events(id, both)
    id
  })
  let popover = surface.create_node(Popover)
  surface.insert_before(bar, popover, None)
  let row = surface.create_node(RowButton)
  surface.insert_before(popover, row, None)
  surface.nodes.get(row).unwrap().aria_role = "menuitem"
  surface.commit()
  assert_eq(surface.roving_group(titles[1]), Some(bar))
  assert_eq(surface.roving_group(row), None)
  assert_eq(surface.group_target(titles[0], "ArrowRight"), Some(titles[1]))
  assert_eq(surface.group_target(titles[0], "ArrowLeft"), Some(titles[2]))
  assert_eq(surface.group_target(titles[0], "ArrowDown"), None)
}

///|
test "Control+Return: the context menu is the selected row's, inputs keep theirs" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let menu = @HostDriverCore.HOST_HANDLES_CONTEXT_MENU
  let area = surface.create_node(VStack)
  let button = surface.create_node(RowButton)
  let field = surface.create_node(TextField)
  let list = surface.create_node(VStack)
  let row = surface.create_node(RowButton)
  surface.insert_before(0, area, None)
  surface.insert_before(area, button, None)
  surface.insert_before(area, field, None)
  surface.insert_before(0, list, None)
  surface.insert_before(list, row, None)
  surface.set_handled_events(area, menu)
  surface.set_handled_events(button, @HostDriverCore.HOST_HANDLES_PRESS)
  surface.set_handled_events(list, @HostDriverCore.HOST_HANDLES_KEY)
  surface.set_handled_events(row, @HostDriverCore.HOST_HANDLES_PRESS | menu)
  surface.nodes.get(list).unwrap().aria_role = "tree"
  assert_eq(surface.context_menu_node(), None)
  // A list without a selection has none.
  surface.note_key_scope(row)
  assert_eq(surface.context_menu_node(), None)
  surface.nodes.get(row).unwrap().aria_selected = "true"
  assert_eq(surface.context_menu_node(), Some(row))
  // The focus is elsewhere: what is around it counts, not the list.
  surface.focused_node = Some(button)
  assert_eq(surface.context_menu_node(), Some(area))
  surface.focused_node = Some(field)
  assert_eq(surface.context_menu_node(), None)
}

///|
test "a list says that several of its rows can be chosen" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let list = surface.create_node(VStack)
  surface.insert_before(0, list, None)
  let multi = fn() { surface.nodes.get(list).unwrap().aria_multiselectable }
  assert_false(multi())
  // As the reconciler sends an HTML attribute it has no prop for.
  surface.set_prop(list, CustomProp("attr:aria-multiselectable", Str("true")))
  assert_true(multi())
  surface.set_prop(list, CustomProp("attr:aria-multiselectable", Str("false")))
  assert_false(multi())
}

///|
test "an area of keys is a stop whatever it is made of; without a handler it is none" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let board = surface.create_node(VStack)
  let still = surface.create_node(VStack)
  surface.insert_before(0, board, None)
  surface.insert_before(0, still, None)
  surface.nodes.get(board).unwrap().aria_role = "application"
  surface.nodes.get(still).unwrap().aria_role = "application"
  surface.set_handled_events(board, @HostDriverCore.HOST_HANDLES_KEY)
  surface.commit()
  assert_eq(surface.key_view_loop_members, [board])
  let node = surface.nodes.get(board).unwrap()
  assert_true(node.key_focus)
  assert_true(node.view.can_become_key_view())
}

///|
test "tabindex: below zero is no stop, zero is one, the style comes first" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let rows = Array::makei(3, _ => {
    let id = surface.create_node(RowButton)
    surface.insert_before(0, id, None)
    surface.set_handled_events(id, @HostDriverCore.HOST_HANDLES_PRESS)
    id
  })
  let box = surface.create_node(VStack)
  surface.insert_before(0, box, None)
  surface.set_prop(rows[1], CustomProp("tabindex", Str("-1")))
  surface.set_prop(rows[2], CustomProp("tabIndex", Num(-1.0)))
  surface.set_prop(box, CustomProp("tabindex", Str("0")))
  surface.commit()
  assert_eq(surface.key_view_loop_members, [rows[0], box])
  let row = surface.nodes.get(rows[1]).unwrap()
  row.tab_index_visual = Some(0)
  surface.sync_tab_index(row)
  surface.commit()
  assert_eq(surface.key_view_loop_members, [rows[0], rows[1], box])
}

///|
test "an app's own control: a stop, and quiet until keys are used" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let puck = surface.create_node(VStack)
  let plain = surface.create_node(VStack)
  surface.insert_before(0, puck, None)
  surface.insert_before(0, plain, None)
  surface.set_handled_events(puck, @HostDriverCore.HOST_HANDLES_KEY)
  surface.set_prop(puck, CustomProp("tabIndex", Num(0.0)))
  surface.set_prop(plain, CustomProp("tabIndex", Num(0.0)))
  surface.commit()
  let node = surface.nodes.get(puck).unwrap()
  assert_true(node.key_focus)
  assert_true(
    key_focus_views[node.view.as_object().raw_ptr().addr()].takes_click,
  )
  // Without keys of its own a press leaves the keyboard alone.
  let other = surface.nodes.get(plain).unwrap()
  assert_false(
    key_focus_views[other.view.as_object().raw_ptr().addr()].takes_click,
  )
  let seen : Array[@UiHostCore.HostEvent] = []
  node.listener = Some(fn(ev) { seen.push(ev) })
  surface.key_focus_changed(puck, true)
  assert_eq(surface.focused_node, Some(puck))
  assert_eq(seen, [@UiHostCore.HostEvent::quiet_focus()])
  surface.show_quiet_focus()
  surface.show_quiet_focus()
  assert_eq(seen, [@UiHostCore.HostEvent::quiet_focus(), Focus(true)])
  surface.key_focus_changed(puck, false)
  seen.clear()
  // Reached with Tab it shows at once.
  surface.by_key = true
  surface.key_focus_changed(puck, true)
  assert_eq(seen, [Focus(true)])
}

///|
test "Tab goes on from what was pressed" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let stop = fn(parent : Int32) {
    let id = surface.create_node(RowButton)
    surface.insert_before(parent, id, None)
    surface.set_handled_events(id, @HostDriverCore.HOST_HANDLES_PRESS)
    id
  }
  let box = fn() {
    let id = surface.create_node(VStack)
    surface.insert_before(0, id, None)
    id
  }
  let top = box()
  let a = stop(top)
  let text = box()
  let bottom = box()
  let b = stop(bottom)
  let c = stop(bottom)
  surface.commit()
  assert_eq(surface.key_view_loop_members, [a, b, c])
  let from = fn(id : Int32, back : Bool) {
    surface.pressed_node = Some(id)
    let at = surface.stop_beside(surface.pressed_place().unwrap(), back~)
    surface.key_view_loop_members.get(if back { at - 1 } else { at + 1 })
  }
  assert_eq(from(text, false), Some(b))
  assert_eq(from(text, true), Some(a))
  // The space around the last two: the first of them is next.
  assert_eq(from(bottom, false), Some(b))
  assert_eq(from(b, false), Some(c))
  assert_eq(from(b, true), Some(a))
  // Gone from the page: from the start.
  surface.pressed_node = Some(text)
  surface.detach_node(text)
  assert_true(surface.pressed_place() is None)
}

///|
test "the system's focus ring is left out when a part shows the focus" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let session = @UiHost.UiHostSession::new(surface.host_ops())
  session.begin_batch()
  let control = fn(id : String, part : String) {
    let root = session.create_node(@UiHostCore.NativeKind::RowButton)
    session.set_prop(root, TestId(id))
    session.set_class(root, "group/c w-[100px] h-6 flex-row")
    session.set_event_listener(root, has_events=true, Some(fn(_) {  }))
    let row = session.create_node(@UiHostCore.NativeKind::HStack)
    let thumb = session.create_node(@UiHostCore.NativeKind::HStack)
    session.set_class(thumb, "w-4 h-4 " + part)
    session.insert_before(row, thumb)
    session.insert_before(root, row)
    session.insert_before(session.root_node().id, root)
  }
  control("marked", "group-focus-visible/c:outline-2")
  control("bare", "")
  session.end_batch()
  surface.by_key = true
  let ring = fn(id : String) {
    let node = surface.node_by_testid(id).unwrap()
    surface.key_focus_changed(node, true)
    surface.nodes.get(node).unwrap().view.focus_ring_type() !=
    @AppKit.NSFocusRingType::none()
  }
  assert_false(ring("marked"))
  assert_true(ring("bare"))
  // Again, now that the part has lost its ring and got it back.
  assert_false(ring("marked"))
  session.dispose()
  surface.close()
}
