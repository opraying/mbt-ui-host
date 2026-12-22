///|
test "Copy goes to the innermost node with a handler around the keyboard" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let list = surface.create_node(VStack)
  let row = surface.create_node(RowButton)
  let other = surface.create_node(RowButton)
  surface.insert_before(0, list, None)
  surface.insert_before(list, row, None)
  surface.insert_before(0, other, None)
  surface.nodes.get(list).unwrap().aria_role = "table"
  surface.set_handled_events(
    list,
    @HostDriverCore.HOST_HANDLES_KEY | @HostDriverCore.HOST_HANDLES_COPY,
  )
  surface.set_handled_events(other, @HostDriverCore.HOST_HANDLES_PRESS)
  let seen : Array[@UiHostCore.HostEvent] = []
  surface.nodes.get(list).unwrap().listener = Some(fn(ev) { seen.push(ev) })
  surface.commit()
  assert_false(surface.route_copy())
  surface.note_key_scope(row)
  assert_true(surface.route_copy())
  assert_eq(seen, [Custom("copy", [])])
  surface.note_key_scope(other)
  assert_false(surface.route_copy())
}

///|
test "the menu's Copy finds the handler at the end of the responder chain" {
  let surface = AppKitSurface::new_headless(width=400.0, height=300.0)
  let list = surface.create_node(VStack)
  surface.insert_before(0, list, None)
  surface.nodes.get(list).unwrap().aria_role = "table"
  surface.set_handled_events(
    list,
    @HostDriverCore.HOST_HANDLES_KEY | @HostDriverCore.HOST_HANDLES_COPY,
  )
  let seen : Array[@UiHostCore.HostEvent] = []
  surface.nodes.get(list).unwrap().listener = Some(fn(ev) { seen.push(ev) })
  let window = @AppKit.NSWindow::alloc().init_with_content_rect(
    @CoreFoundation.CGRect::new(0.0, 0.0, 200.0, 100.0),
    style_mask=@AppKit.NSWindowStyleMask::titled(),
    backing=@AppKit.NSBackingStoreBuffered,
    defer_=true,
  )
  window.set_released_when_closed(false)
  let own = window.as_nsresponder()
  let before = own.next_responder()
  surface.bind_copy_command(window)
  let link = own.next_responder().unwrap()
  assert_true(responder_copies(link))
  assert_false(responder_copies(own))
  let copy = @Objc2Runtime.sel_register(b"copy:")
  surface.note_key_scope(list)
  assert_true(own.try_to_perform(copy))
  assert_eq(seen, [Custom("copy", [])])
  assert_true(before is None)
}
