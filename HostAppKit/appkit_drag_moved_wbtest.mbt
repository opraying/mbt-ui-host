///|
/// Two rows, the second one can be dragged; gives what it hears.
fn drag_rows(
  title : String,
) -> (
  @AppKit.NSWindow,
  @UiHost.UiHostSession[Int32],
  Array[@UiHostCore.HostEvent],
  @AppKit.NSView,
  () -> Unit,
) {
  let win = make_vibrant_window(
    title~,
    width=300.0,
    height=200.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  let heard : Array[@UiHostCore.HostEvent] = []
  session.begin_batch()
  let list = session.create_node(VStack)
  session.set_class(list, "w-[300px] flex-col")
  let first = session.create_node(RowButton)
  session.set_class(first, "w-full h-[30px]")
  let second = session.create_node(RowButton)
  session.set_class(second, "w-full h-[30px]")
  session.set_prop(second, TestId("moved-row"))
  session.set_prop(second, PanEnabled(true))
  session.set_prop(second, PanThreshold(4.0))
  session.set_event_listener(
    second,
    Some(fn(ev) { if ev is (Pan(_, _) | Press) { heard.push(ev) } }),
  )
  session.insert_before(list, first)
  session.insert_before(list, second)
  session.insert_before(session.root_id(), list)
  session.end_batch()
  let view = surface
    .view_of(surface.node_by_testid("moved-row").unwrap())
    .unwrap()
  let to_front = fn() {
    session.begin_batch()
    session.insert_before(list, second, before_id=first)
    session.end_batch()
  }
  (win, session, heard, view, to_front)
}

///|
test "a pressed view keeps the drag when it is moved among its siblings" {
  let (win, session, heard, view, to_front) = drag_rows("Moved drag")
  let at = view_point_in_window(view, 10.0, 10.0)
  let event = fn(ty, dx : Double, t : Double) {
    make_test_mouse_event(
      ty,
      @CoreFoundation.CGPoint::new(at.x + dx, at.y),
      t,
      win,
    )
  }
  let dragged = @AppKit.NSEventType::left_mouse_dragged()
  view
  .as_nsresponder()
  .mouse_down(event(@AppKit.NSEventType::left_mouse_down(), 0.0, 1.0))
  view.as_nsresponder().mouse_dragged(event(dragged, 10.0, 1.1))
  assert_true(heard.last() is Some(Pan(Start, _)))
  // AppKit still delivers: nothing to forward.
  assert_false(forward_detached_drag(event(dragged, 12.0, 1.2)))
  to_front()
  assert_true(forward_detached_drag(event(dragged, 30.0, 1.3)))
  assert_true(heard.last() is Some(Pan(Move, g)) && (g.dx - 30.0).abs() < 0.5)
  let up = event(@AppKit.NSEventType::left_mouse_up(), 40.0, 1.4)
  assert_true(forward_detached_drag(up))
  assert_true(heard.iter().any(fn(e) { e is Pan(End, _) }))
  assert_false(forward_detached_drag(up))
  assert_false(cancel_press_with_key())
  session.dispose()
}

///|
test "Escape takes a drag back, and letting go presses nothing" {
  let (win, session, heard, view, _) = drag_rows("Escape drag")
  let at = view_point_in_window(view, 10.0, 10.0)
  let event = fn(ty, dx : Double, t : Double) {
    make_test_mouse_event(
      ty,
      @CoreFoundation.CGPoint::new(at.x + dx, at.y),
      t,
      win,
    )
  }
  assert_false(cancel_press_with_key())
  view
  .as_nsresponder()
  .mouse_down(event(@AppKit.NSEventType::left_mouse_down(), 0.0, 1.0))
  view
  .as_nsresponder()
  .mouse_dragged(event(@AppKit.NSEventType::left_mouse_dragged(), 10.0, 1.1))
  assert_true(cancel_press_with_key())
  assert_true(heard.last() is Some(Pan(Cancel, _)))
  let n = heard.length()
  view
  .as_nsresponder()
  .mouse_dragged(event(@AppKit.NSEventType::left_mouse_dragged(), 20.0, 1.2))
  view
  .as_nsresponder()
  .mouse_up(event(@AppKit.NSEventType::left_mouse_up(), 20.0, 1.3))
  assert_eq(heard.length(), n)
  session.dispose()
}
