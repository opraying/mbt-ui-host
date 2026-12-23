///|
/// A frame that takes sideways swipes. The parts of a swipe are given to it
/// directly: a scroll view that gets the start of one waits for a trackpad.
fn swiped_frame(
  how : String,
) -> (AppKitSurface, @AppKit.NSView, Array[(@UiHostCore.PanPhase, Double)]) {
  let win = make_vibrant_window(
    title="A frame to swipe",
    width=400.0,
    height=200.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  let told : Array[(@UiHostCore.PanPhase, Double)] = []
  session.begin_batch()
  let frame = session.create_node(VStack)
  session.set_class(frame, "w-[400px] h-[200px]")
  session.set_prop(frame, TestId("frame"))
  session.set_prop(frame, CustomProp("pan_swipe", Str(how)))
  session.set_event_listener(
    frame,
    Some(fn(ev) { if ev is Pan(p, g) { told.push((p, g.dx)) } }),
  )
  session.insert_before(session.root_node().id, frame)
  session.end_batch()
  let view = surface.nodes
    .get(surface.node_by_testid("frame").unwrap())
    .unwrap().view
  (surface, view, told)
}

///|
test "two fingers moved sideways drag the view, up and down they do not" {
  let (surface, view, told) = swiped_frame("always")
  let key = view.as_object().raw_ptr().addr()
  let swipe = view_swipe_of(view).unwrap()
  let mut now = 0.0
  let send = fn(phase : @UiHostCore.PanPhase, dx : Double, dy : Double) {
    now += 8.0
    swipe.sample(key, phase, 50.0, 50.0, dx, dy, now)
  }
  // Fingers that only rest are nobody's yet.
  assert_false(send(Start, 0.0, 0.0))
  assert_true(send(Move, 10.0, 1.0))
  assert_true(send(Move, 20.0, 5.0))
  // It stays a sideways swipe.
  assert_true(send(Move, 2.0, 9.0))
  assert_true(send(End, 0.0, 0.0))
  assert_eq(told, [(Start, 10.0), (Move, 30.0), (Move, 32.0), (End, 32.0)])
  assert_eq(swipe_taken_by.val, Some(key))
  told.clear()
  assert_false(send(Start, 1.0, -10.0))
  assert_false(send(Move, 30.0, -2.0))
  assert_false(send(End, 0.0, 0.0))
  assert_true(told.is_empty())
  assert_true(swipe_taken_by.val is None)
  surface.close()
}

///|
test "a view with pan_swipe asks scroll views for sideways events" {
  let (surface, view, _) = swiped_frame("always")
  let r = view.as_nsresponder()
  let sideways = @AppKit.NSEventGestureAxis::horizontal()
  assert_true(r.wants_forwarded_scroll_events_for_axis(sideways))
  assert_true(r.wants_scroll_events_for_swipe_tracking_on_axis(sideways))
  assert_false(
    r.wants_forwarded_scroll_events_for_axis(
      @AppKit.NSEventGestureAxis::vertical(),
    ),
  )
  surface.close()
  // Between pages the setting of the system decides.
  let (surface, view, _) = swiped_frame("pages")
  assert_eq(
    view.as_nsresponder().wants_forwarded_scroll_events_for_axis(sideways),
    @AppKit.NSEvent::is_swipe_tracking_from_scroll_events_enabled(),
  )
  surface.close()
}
