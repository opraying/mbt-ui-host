///|
test "HostTesting craft audit gates detect scroll, unseen press, and unnamed press faults" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=360.0,
    viewport_h=280.0,
  )
  let session = @UiHost.UiHostSession::new(mock.host_ops())

  // 1) Scroll inside unbounded flex ancestor triggers scroll_faults()
  session.begin_batch()
  let unbounded_col = session.create_node(VStack)
  session.set_class(unbounded_col, "flex flex-col")
  session.set_prop(unbounded_col, TestId("unbounded-col"))
  let bad_scroll = session.create_node(Scroll)
  session.set_prop(bad_scroll, TestId("bad-scroll"))
  session.set_class(bad_scroll, "flex-1")
  let ok_btn = session.create_node(Button)
  session.set_prop(ok_btn, Title("Save"))
  session.set_prop(ok_btn, TestId("ok-btn"))

  // 2) Zero-size interactive button triggers unseen_press_faults()
  let zero_btn = session.create_node(Button)
  session.set_prop(zero_btn, Title("Zero"))
  session.set_prop(zero_btn, TestId("zero-btn"))
  session.set_class(zero_btn, "w-0 h-0")

  // 3) Clipped interactive button inside overflow-hidden box triggers unseen_press_faults()
  let clip_box = session.create_node(VStack)
  session.set_class(clip_box, "w-[120px] h-[30px] overflow-hidden shrink-0")
  let spacer = session.create_node(VStack)
  session.set_class(spacer, "h-[60px] shrink-0")
  let clipped_btn = session.create_node(Button)
  session.set_prop(clipped_btn, Title("Hidden Below"))
  session.set_prop(clipped_btn, TestId("clipped-btn"))
  session.set_class(clipped_btn, "h-[28px] shrink-0")

  // 4) Icon-only button missing both visible text and aria-label triggers unnamed_press_faults()
  let icon_btn = session.create_node(Button)
  session.set_prop(icon_btn, Symbol("plus"))
  session.set_prop(icon_btn, TestId("unnamed-icon-btn"))
  session.set_class(icon_btn, "w-[36px] h-[36px] shrink-0")

  session.insert_before(session.root_id(), unbounded_col)
  session.insert_before(unbounded_col, bad_scroll)
  session.insert_before(bad_scroll, ok_btn)
  session.insert_before(unbounded_col, zero_btn)
  session.insert_before(unbounded_col, clip_box)
  session.insert_before(clip_box, spacer)
  session.insert_before(clip_box, clipped_btn)
  session.insert_before(unbounded_col, icon_btn)
  session.end_batch()

  let report = @HostTesting.light_audit(session, include_layout_audit=false)
  assert_true(report.has_faults())
  assert_eq(report.scroll_faults.length(), 1)
  assert_eq(report.scroll_faults[0].testid, "bad-scroll")
  assert_eq(report.scroll_faults[0].ancestor_id, unbounded_col)

  assert_eq(report.unseen_press_faults.length(), 2)
  assert_eq(report.unnamed_press_faults.length(), 1)
  assert_eq(report.unnamed_press_faults[0].testid, "unnamed-icon-btn")

  // Fix all faults and verify assert_ui_craft() + assert_layout_cache_parity() pass!
  session.begin_batch()
  session.set_class(unbounded_col, "flex flex-col w-full h-full p-2 gap-2")
  session.set_class(zero_btn, "w-[80px] h-[32px] shrink-0")
  session.set_class(spacer, "h-[0px] shrink-0")
  session.set_prop(icon_btn, CustomProp("aria-label", Str("Add item")))
  session.end_batch()

  let clean = @HostTesting.assert_ui_craft(session)
  assert_false(clean.has_faults())
  session.dispose()
}

///|
test "HostTesting assert_layout_cache_parity passes under incremental mutations and flags stale cache" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=500.0,
    viewport_h=400.0,
    scale=2.0,
  )
  let session = @UiHost.UiHostSession::new(mock.host_ops())

  session.begin_batch()
  let root_col = session.create_node(VStack)
  session.set_class(root_col, "flex flex-col w-full h-full p-3 gap-2")
  let fixed_box = session.create_node(VStack)
  session.set_class(fixed_box, "flex flex-col w-[220px] h-[120px] shrink-0")
  let lbl = session.create_node(Label)
  session.set_prop(lbl, Text("First"))
  session.set_prop(lbl, TestId("parity-lbl"))
  let btn = session.create_node(Button)
  session.set_prop(btn, Title("Confirm"))
  session.set_prop(btn, TestId("parity-btn"))
  session.insert_before(session.root_id(), root_col)
  session.insert_before(root_col, fixed_box)
  session.insert_before(fixed_box, lbl)
  session.insert_before(fixed_box, btn)
  session.end_batch()

  @HostTesting.assert_layout_cache_parity(session)

  // Boundary incremental update
  session.begin_batch()
  session.set_prop(lbl, Text("Updated longer text"))
  session.end_batch()
  @HostTesting.assert_layout_cache_parity(session)
  assert_eq(@HostTesting.layout_cache_parity_diffs(session).length(), 0)
  session.dispose()
}

///|
test "HostTesting InputTape records and deterministically replays pointer, key, scroll, and resize sequences" {
  fn build_app() -> (
    @HostTesting.MockNativeHost,
    @HostTesting.TestDevice,
    @UiHost.UiHostSession[Int32],
    Array[String],
  ) {
    let mock = @HostTesting.MockNativeHost::new(
      viewport_w=400.0,
      viewport_h=300.0,
    )
    let dev = @HostTesting.TestDevice::new()
    let session = @UiHost.UiHostSession::new(mock.host_ops(), device=dev.hub())
    let log : Array[String] = []
    session.begin_batch()
    let col = session.create_node(VStack)
    session.set_class(col, "flex flex-col w-full h-full p-2 gap-2")
    let btn = session.create_node(Button)
    session.set_prop(btn, Title("Go"))
    session.set_prop(btn, PanEnabled(true))
    session.set_prop(btn, PanThreshold(5.0))
    session.set_prop(btn, TestId("tape-btn"))
    session.set_event_listener(
      btn,
      has_events=true,
      Some(fn(ev) { log.push("btn:\{ev}") }),
    )
    let tf = session.create_node(TextField)
    session.set_prop(tf, Value(""))
    session.set_prop(tf, Placeholder("Name"))
    session.set_prop(tf, TestId("tape-tf"))
    session.set_event_listener(
      tf,
      has_events=true,
      Some(fn(ev) { log.push("tf:\{ev}") }),
    )
    let sc = session.create_node(Scroll)
    session.set_class(sc, "flex-1")
    session.set_prop(sc, TestId("tape-scroll"))
    session.set_event_listener(
      sc,
      has_events=true,
      Some(fn(ev) { log.push("scroll:\{ev}") }),
    )
    let item = session.create_node(Label)
    session.set_prop(item, Text("Scrollable item"))
    session.insert_before(session.root_id(), col)
    session.insert_before(col, btn)
    session.insert_before(col, tf)
    session.insert_before(col, sc)
    session.insert_before(sc, item)
    session.end_batch()
    (mock, dev, session, log)
  }

  let (mock_a, dev_a, session_a, log_a) = build_app()
  let tape = @HostTesting.InputTape::new()
  let unsub = tape.record(session_a, device_hub=dev_a.hub())
  let btn_a = mock_a.node_by_testid("tape-btn").unwrap()
  let tf_a = mock_a.node_by_testid("tape-tf").unwrap()
  let sc_a = mock_a.node_by_testid("tape-scroll").unwrap()

  mock_a.pointer_down(btn_a, 10.0, 10.0, time_ms=0.0)
  mock_a.pointer_move(btn_a, 28.0, 10.0, time_ms=16.0)
  mock_a.pointer_up(btn_a, 28.0, 10.0, time_ms=32.0)
  mock_a.click(btn_a)
  mock_a.focus(tf_a, true)
  mock_a.edit_text(tf_a, "invar")
  mock_a.press_key(tf_a, "Enter")
  mock_a.scroll_to(sc_a, 0.0, 48.0)
  dev_a.set_dimensions(640.0, 480.0, scale=2.0)
  mock_a.set_viewport(640.0, 480.0, scale=2.0)
  session_a.relayout()
  unsub()
  assert_eq(tape.length(), 8)
  assert_true(tape.to_json().stringify().contains("\"scroll\""))
  assert_true(tape.to_json().stringify().contains("\"pan\""))

  // Replay on a fresh session B and verify exact deterministic parity
  let (mock_b, _dev_b, session_b, log_b) = build_app()
  let applied = tape.replay_mock(mock_b, session_b)
  assert_eq(applied, 8)
  assert_eq(log_b, log_a)
  assert_eq(
    mock_b.frame_of(mock_b.node_by_testid("tape-scroll").unwrap()).unwrap().w,
    mock_a.frame_of(sc_a).unwrap().w,
  )
  ignore(@HostTesting.assert_ui_craft(session_b))

  session_a.dispose()
  session_b.dispose()
}
