///|
/// The key with this code, as the system makes it.
fn pressed_key(code : UInt16) -> @AppKit.NSEvent raise {
  let ev = @CoreGraphics.cg_event_create_keyboard_event(None, code, true).unwrap()
  @AppKit.NSEvent::event_with_cg_event(ev.raw()).unwrap()
}

///|
test "Tab and Escape go to a field that asks for them" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let field = surface.create_node(TextField)
  surface.insert_before(0, field, None)
  surface.set_handled_events(field, @HostDriverCore.HOST_HANDLES_KEY)
  let seen : Array[@UiHostCore.HostEvent] = []
  surface.nodes.get(field).unwrap().listener = Some(fn(ev) { seen.push(ev) })
  let tab = pressed_key(48)
  let escape = pressed_key(53)
  assert_false(surface.route_edit_key(tab))
  surface.focused_node = Some(field)
  // Tab moves the focus on; Escape is reported, and the field also gets it.
  assert_false(surface.route_edit_key(tab))
  assert_eq(seen, [])
  assert_false(surface.route_edit_key(escape))
  assert_eq(seen, [KeyDown("Escape")])
  seen.clear()
  surface.set_prop(field, CustomProp("edit_keys", Bool(true)))
  assert_true(surface.route_edit_key(tab))
  assert_true(surface.route_edit_key(escape))
  assert_eq(seen, [KeyDown("Tab"), KeyDown("Escape")])
}

///|
test "Return goes to the current list unless something in it is focused" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let list = surface.create_node(VStack)
  let row = surface.create_node(RowButton)
  surface.insert_before(0, list, None)
  surface.insert_before(list, row, None)
  surface.nodes.get(list).unwrap().aria_role = "listbox"
  surface.set_handled_events(list, @HostDriverCore.HOST_HANDLES_KEY)
  let seen : Array[@UiHostCore.HostEvent] = []
  surface.nodes.get(list).unwrap().listener = Some(fn(ev) { seen.push(ev) })
  surface.commit()
  let window = @AppKit.NSWindow::alloc().init_with_content_rect(
    @CoreFoundation.CGRect::new(0.0, 0.0, 200.0, 100.0),
    style_mask=@AppKit.NSWindowStyleMask::titled(),
    backing=@AppKit.NSBackingStoreBuffered,
    defer_=true,
  )
  window.set_released_when_closed(false)
  window.set_content_view(Some(surface.root_view))
  let enter = pressed_key(36)
  surface.note_key_scope(row)
  assert_true(surface.route_list_return(enter))
  assert_eq(seen, [KeyDown("Enter")])
  surface.focused_node = Some(row)
  assert_false(surface.route_list_return(enter))
}

///|
test "a value set under the caret leaves the caret behind it" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let field = surface.create_node(TextField)
  surface.insert_before(0, field, None)
  surface.set_frame(field, 10.0, 10.0, 200.0, 24.0)
  surface.commit()
  let window = @AppKit.NSWindow::alloc().init_with_content_rect(
    @CoreFoundation.CGRect::new(0.0, 0.0, 400.0, 300.0),
    style_mask=@AppKit.NSWindowStyleMask::titled(),
    backing=@AppKit.NSBackingStoreBuffered,
    defer_=true,
  )
  window.set_released_when_closed(false)
  window.set_content_view(Some(surface.root_view))
  surface.set_prop(field, Value("25"))
  let tf = surface.nodes.get(field).unwrap().field.unwrap()
  ignore(window.make_first_responder(Some(tf.as_nsview().as_nsresponder())))
  surface.set_prop(field, Value("130"))
  assert_eq(tf.selection_range(), Some((3, 0)))
  // The same text again moves nothing.
  tf.set_selection_range(1, 1)
  surface.set_prop(field, Value("130"))
  assert_eq(tf.selection_range(), Some((1, 1)))
}

///|
test "a stepped field takes the keyboard when it is pressed, and what is typed" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let make = fn(role : String) {
    let id = surface.create_node(RowButton)
    surface.nodes.get(id).unwrap().aria_role = role
    surface.insert_before(0, id, None)
    surface.set_handled_events(id, @HostDriverCore.HOST_HANDLES_KEY)
    id
  }
  let field = make("spinbutton")
  let slider = make("slider")
  let button = make("button")
  let is_value = fn(id : Int32) {
    surface.is_key_value(id, surface.nodes.get(id).unwrap())
  }
  assert_true(is_value(field))
  assert_true(is_value(slider))
  assert_false(is_value(button))
  let seen : Array[@UiHostCore.HostEvent] = []
  for id in [field, slider] {
    surface.nodes.get(id).unwrap().listener = Some(fn(ev) { seen.push(ev) })
  }
  surface.focused_node = Some(field)
  assert_true(surface.route_typed(pressed_key(18)))
  assert_eq(seen, [KeyDown("1")])
  // A slider has no use for letters.
  surface.focused_node = Some(slider)
  assert_false(surface.route_typed(pressed_key(18)))
}

///|
test "Left and Right go to a field that asks for them" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let field = surface.create_node(TextField)
  surface.insert_before(0, field, None)
  surface.set_handled_events(field, @HostDriverCore.HOST_HANDLES_KEY)
  let seen : Array[@UiHostCore.HostEvent] = []
  surface.nodes.get(field).unwrap().listener = Some(fn(ev) { seen.push(ev) })
  surface.focused_node = Some(field)
  let right = pressed_key(124)
  assert_false(surface.route_field_arrow(right))
  surface.set_prop(field, CustomProp("arrow_keys", Bool(true)))
  assert_true(surface.route_field_arrow(right))
  surface.set_prop(field, CustomProp("arrow_keys", Bool(false)))
  assert_false(surface.route_field_arrow(right))
  assert_eq(seen, [KeyDown("ArrowRight")])
}
