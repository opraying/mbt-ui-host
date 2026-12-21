///|
/// page > backdrop (fixed, top layer) > panel (top-left 160x100) > inner box.
fn overlay_events_tree(
  session : @UiHost.UiHostSession[Int32],
  suffix : String,
) -> (Int32, Int32, Int32) {
  session.begin_batch()
  let backdrop = session.create_node(VStack)
  session.set_prop(backdrop, TestId("ov-backdrop" + suffix))
  session.set_class(backdrop, "fixed inset-0 z-50 flex flex-col p-4")
  let panel = session.create_node(VStack)
  session.set_prop(panel, TestId("ov-panel" + suffix))
  session.set_class(panel, "w-[160px] h-[100px] p-4 bg-white")
  let inner = session.create_node(VStack)
  session.set_prop(inner, TestId("ov-inner" + suffix))
  session.set_class(inner, "w-[80px] h-[40px] bg-slate-100")
  session.insert_before(session.root_node().id, backdrop)
  session.insert_before(backdrop, panel)
  session.insert_before(panel, inner)
  session.end_batch()
  (backdrop, panel, inner)
}

///|
fn overlay_events_listen(
  session : @UiHost.UiHostSession[Int32],
  id : Int32,
  name : String,
  log : Array[String],
) -> Unit {
  session.set_event_listener(
    id,
    has_events=true,
    Some(fn(ev) {
      match ev {
        Press => log.push(name + ":press")
        KeyDown(k) => log.push(name + ":" + k)
        _ => ()
      }
    }),
  )
}

///|
test "overlay events: a plain container with a press handler is the click target" {
  let win = make_vibrant_window(
    title="Overlay events",
    width=640.0,
    height=420.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  let (backdrop, panel, _inner) = overlay_events_tree(session, "")
  let log : Array[String] = []
  overlay_events_listen(session, backdrop, "backdrop", log)
  overlay_events_listen(session, panel, "panel", log)
  let backdrop_live = session.get_node(backdrop).unwrap()
  let panel_live = session.get_node(panel).unwrap()
  // Before: no press handlers known to the host, a plain view ignores clicks.
  assert_true(surface.click_through_window_testid("ov-backdrop"))
  assert_eq(log, [])
  session.set_host_node_handled_events(backdrop_live, press=true, key=false)
  session.set_host_node_handled_events(panel_live, press=true, key=true)
  // Plain-view backdrop click (the authoring Dialog backdrop is a ui:vstack).
  assert_true(surface.click_through_window_testid("ov-backdrop"))
  assert_eq(log, ["backdrop:press"])
  // A click on a non-interactive part of the panel stops at the panel.
  log.clear()
  assert_true(surface.click_through_window_testid("ov-inner"))
  assert_eq(log, ["panel:press"])
  // Without its own handler the panel lets the click reach the backdrop.
  log.clear()
  session.set_host_node_handled_events(panel_live, press=false, key=true)
  assert_true(surface.click_through_window_testid("ov-inner"))
  assert_eq(log, ["backdrop:press"])
  // pointer-events-none on the backdrop: it is no longer a press target.
  log.clear()
  session.begin_batch()
  session.set_class(
    backdrop, "fixed inset-0 z-50 flex flex-col p-4 pointer-events-none",
  )
  session.end_batch()
  ignore(surface.click_through_window_testid("ov-backdrop"))
  assert_eq(log, [])
  session.dispose()
  win.close()
}

///|
test "overlay events: Escape goes to the front-most overlay's key handler" {
  let win = make_vibrant_window(
    title="Overlay escape",
    width=640.0,
    height=420.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  let log : Array[String] = []
  // No overlay open: Escape is left alone.
  assert_false(surface.route_overlay_escape())
  let (b1, p1, i1) = overlay_events_tree(session, "-1")
  overlay_events_listen(session, p1, "panel1", log)
  overlay_events_listen(session, i1, "inner1", log)
  session.set_host_node_handled_events(
    session.get_node(p1).unwrap(),
    press=true,
    key=true,
  )
  assert_eq(surface.overlay_escape_target(), Some(p1))
  // A second, front-most overlay takes Escape; the one below does not.
  let (b2, p2, _i2) = overlay_events_tree(session, "-2")
  overlay_events_listen(session, p2, "panel2", log)
  session.set_host_node_handled_events(
    session.get_node(p2).unwrap(),
    press=true,
    key=true,
  )
  assert_true(surface.route_overlay_escape())
  assert_eq(log, ["panel2:Escape"])
  // Closing the top overlay hands Escape back to the one below.
  session.begin_batch()
  session.destroy_node(b2)
  session.end_batch()
  log.clear()
  assert_true(surface.route_overlay_escape())
  assert_eq(log, ["panel1:Escape"])
  // Focus inside the overlay: the nearest key handler at or above it wins,
  // but a text input never consumes Escape (AppKit's field editor eats it).
  session.set_host_node_handled_events(
    session.get_node(i1).unwrap(),
    press=false,
    key=true,
  )
  surface.focused_node = Some(i1)
  assert_eq(surface.overlay_escape_target(), Some(i1))
  // The focused view is the target itself: it keeps its native key path.
  assert_false(surface.route_overlay_escape())
  session.begin_batch()
  let field = session.create_node(TextField)
  session.insert_before(i1, field)
  session.end_batch()
  session.set_host_node_handled_events(
    session.get_node(field).unwrap(),
    press=false,
    key=true,
  )
  surface.focused_node = Some(field)
  assert_eq(surface.overlay_escape_target(), Some(i1))
  surface.focused_node = None
  ignore(b1)
  session.dispose()
  win.close()
}
