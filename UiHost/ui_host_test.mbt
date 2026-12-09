///|
test "UiHostSession drives imperative retained tree, Tailwind cascade, Taffy layout, rich_text, and dark theme" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=400.0,
    viewport_h=300.0,
  )
  let dev = @HostTesting.TestDevice::new()
  let session = @UiHost.UiHostSession::new(mock.host_ops(), device=dev.hub())

  session.begin_batch()
  let col = session.create_node(VStack)
  session.set_class(col, "flex flex-col p-4 gap-2 bg-white dark:bg-slate-900")
  session.set_prop(col, TestId("root-col"))

  let btn = session.create_node(RowButton)
  session.set_class(btn, "h-10 bg-blue-500 hover:bg-blue-600 rounded-md px-3")
  session.set_prop(btn, TestId("action-btn"))
  let presses = Ref(0)
  session.set_event_listener(
    btn,
    has_events=true,
    Some(fn(ev) {
      match ev {
        Press => presses.val += 1
        _ => ()
      }
    }),
  )

  let rt = session.create_node(Paragraph)
  session.set_class(rt, "text-base text-slate-900 dark:text-slate-100")
  session.set_prop(rt, TestId("rich-p"))
  let encoded_runs = @UiHostCore.encode_rich_runs([
    @UiHostCore.text_run("Hello "),
    @UiHostCore.text_run("World", class="font-mono font-bold"),
  ])
  session.set_prop(rt, CustomProp("__rich_runs", Str(encoded_runs)))

  session.insert_before(session.root_node().id, col)
  session.insert_before(col, btn)
  session.insert_before(col, rt)
  session.end_batch()

  assert_eq(session.node_count(), 3)
  assert_true(session.layout_pass_count() >= 1)
  let btn_nid = mock.node_by_testid("action-btn").unwrap()
  let rt_nid = mock.node_by_testid("rich-p").unwrap()
  let bf = mock.frame_of(btn_nid).unwrap()
  assert_true((bf.x - 16.0).abs() <= 0.5)
  assert_true((bf.h - 40.0).abs() <= 0.5)

  // Resolved rich runs propagated from UiHost -> backend via __rich_resolved
  match mock.prop_of(rt_nid, "custom:__rich_resolved") {
    Some(CustomProp(_, Str(raw))) => {
      let decoded = @UiHostCore.decode_resolved_rich_runs(raw)
      assert_eq(decoded.length(), 2)
      assert_eq(decoded[0].text, "Hello ")
      assert_eq(decoded[1].font_weight, 700)
    }
    _ => fail("expected __rich_resolved prop on rich_text node")
  }

  // Hover state updates visual patch without failing, and Press fires listener
  mock.click(btn_nid)
  assert_eq(presses.val, 1)

  // Dark theme via TestDevice triggers restyle through HostDeviceHub listener
  dev.set_color_scheme(Dark)
  let col_nid = mock.node_by_testid("root-col").unwrap()
  let dark_vis = mock.visuals_of(col_nid).unwrap()
  assert_true(
    dark_vis.view.background.a() > 0 && dark_vis.view.background.r() < 50,
  )

  // Layout report callback receives rounded rect
  let reported_w = Ref(0.0)
  session.set_layout_listener(btn, Some(fn(r) { reported_w.val = r.w }))
  session.relayout()

  session.dispose()
  assert_eq(session.node_count(), 0)
}
