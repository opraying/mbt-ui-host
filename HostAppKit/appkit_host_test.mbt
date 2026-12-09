///|
test "HostAppKit mount_session drives chrome, safe area, rich_text, drag, a11y, secure field, and cache trim" {
  let win = @HostAppKit.make_vibrant_window(
    title="HostAppKit Session Test",
    width=440.0,
    height=300.0,
    chromeless=true,
    fit_screen=false,
    material=@AppKit.NSVisualEffectMaterial::sidebar(),
    chrome={
      ..@HostAppKit.WindowChromeOptions::default(),
      window_level: Some(@HostAppKit.WindowLevel::Floating),
      exclude_from_capture: Some(true),
      traffic_light_offset: Some((20.0, 0.0)),
    },
  )
  assert_eq(win.level(), 3L)
  assert_eq(win.sharing_type(), @AppKit.NSWindowSharingType::none())

  let hub = @UiHostCore.HostDeviceHub::new()
  let (surface, session) = @HostAppKit.mount_session(win, device_hub=hub)
  session.begin_batch()
  let root_col = session.create_node(VStack)
  session.set_class(root_col, "flex flex-col p-3 gap-2 bg-white")

  let hdr = session.create_node(HStack)
  session.set_prop(hdr, TitlebarSafeArea(true))
  session.set_prop(hdr, Padding(@UiHostCore.Insets::all(6.0)))
  session.set_prop(hdr, CustomProp("__window_drag", Bool(true)))
  session.set_prop(hdr, TestId("host-hdr"))
  let hdr_lbl = session.create_node(Label)
  session.set_prop(hdr_lbl, Text("Studio Header"))
  session.set_prop(hdr_lbl, TestId("host-hdr-lbl"))

  let rt = session.create_node(Paragraph)
  session.set_class(rt, "text-sm text-slate-900")
  session.set_prop(rt, TestId("host-rt"))
  session.set_prop(
    rt,
    CustomProp(
      "__rich_runs",
      Str(
        @UiHostCore.encode_rich_runs([
          @UiHostCore.text_run("Pure "),
          @UiHostCore.text_run("UiHost", class="font-mono font-bold"),
        ]),
      ),
    ),
  )

  let sec = session.create_node(TextField)
  session.set_prop(sec, Value("token-123"))
  session.set_prop(sec, CustomProp("__secure", Bool(true)))
  session.set_prop(sec, TestId("host-sec"))

  session.insert_before(session.root_node().id, root_col)
  session.insert_before(root_col, hdr)
  session.insert_before(hdr, hdr_lbl)
  session.insert_before(root_col, rt)
  session.insert_before(root_col, sec)
  session.end_batch()

  assert_true(
    surface.is_window_drag(surface.node_by_testid("host-hdr").unwrap()),
  )
  assert_true(surface.frame_by_testid("host-hdr-lbl").unwrap().x >= 90.0)
  assert_true(surface.frame_by_testid("host-rt").unwrap().width() > 40.0)
  assert_eq(
    session.run_host_effect("accessibility_announce", "Host Ready"),
    "true",
  )
  assert_eq(surface.last_announcement(), "Host Ready")

  let sec_host = surface
    .view_of(surface.node_by_testid("host-sec").unwrap())
    .unwrap()
  let sec_sub : @AppKit.NSView = sec_host.subviews().get_as(0).unwrap()
  let tf = @AppKit.NSTextField::from_object(sec_sub.as_object())
  assert_true(@AppKit.NSSecureTextField::cast(tf.as_object()) is Some(_))
  assert_eq(tf.text(), "token-123")

  surface.trim_caches()
  session.relayout()
  session.dispose()
  surface.close()
}
