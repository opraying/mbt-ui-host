///|
fn typed_key(chars : String, code : UInt16) -> @AppKit.NSEvent {
  @AppKit.NSEvent::key_event_with_type(
    @AppKit.NSEventType::key_down(),
    location=@CoreFoundation.CGPoint::new(0.0, 0.0),
    modifier_flags=@Objc2Runtime.Bitflags::empty(),
    timestamp=0.0,
    window_number=0L,
    context=None,
    characters=chars,
    characters_ignoring_modifiers=chars,
    is_a_repeat=false,
    key_code=code,
  ).unwrap()
}

///|
test "typed letters go to the current list only when it asks for them" {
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
  surface.note_key_scope(row)
  let m = typed_key("m", 46)
  assert_true(types_text(m))
  assert_false(surface.route_typed(m))
  surface.set_prop(list, CustomProp("type_select", Bool(true)))
  assert_true(surface.route_typed(m))
  assert_eq(seen, [KeyDown("m")])
  // A closed select that is focused, and an open menu before anything else.
  let button = surface.create_node(RowButton)
  surface.insert_before(0, button, None)
  surface.set_handled_events(button, @HostDriverCore.HOST_HANDLES_KEY)
  surface.nodes.get(button).unwrap().listener = Some(fn(ev) { seen.push(ev) })
  surface.set_prop(button, CustomProp("type_select", Bool(true)))
  surface.focused_node = Some(button)
  seen.clear()
  assert_true(surface.route_typed(typed_key("b", 11)))
  assert_eq(seen, [KeyDown("b")])
  let pop = surface.create_node(Popover)
  let menu = surface.create_node(VStack)
  surface.insert_before(0, pop, None)
  surface.insert_before(pop, menu, None)
  surface.nodes.get(menu).unwrap().aria_role = "menu"
  surface.set_handled_events(menu, @HostDriverCore.HOST_HANDLES_KEY)
  surface.open_popovers.push(pop)
  seen.clear()
  assert_false(surface.route_typed(m))
  surface.set_prop(menu, CustomProp("type_select", Bool(true)))
  assert_true(surface.route_typed(m))
  assert_eq(seen, [])
  // The arrows, Space and Delete are no text.
  assert_false(types_text(typed_key("\u{F701}", 125)))
  assert_false(types_text(typed_key(" ", 49)))
  assert_false(types_text(typed_key("\u{7f}", 51)))
}
