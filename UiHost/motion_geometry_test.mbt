///|
test "matched_geometry nested cross-container exit records root-space frame and preserves exact dx delta" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=600.0,
    viewport_h=400.0,
  )
  let anim_calls : Array[(Int32, @Taffy.Rect, @Taffy.Rect)] = []
  mock.set_motion_ops(
    Some(
      @UiHostCore.HostMotionOps::make(
        animate_frame=fn(node, from_rect, to_rect, _tr) {
          anim_calls.push((node, from_rect, to_rect))
        },
        animate_visuals=fn(_n, _prev, _next, _patch, _tr) { () },
        presentation_frame=fn(node) { mock.frame_of(node) },
      ),
    ),
  )
  let session = @UiHost.UiHostSession::new(mock.host_ops())

  session.begin_batch()
  let root_col = session.create_node(VStack)
  let top_bar = session.create_node(VStack)
  session.set_prop(top_bar, Padding(@UiHostCore.Insets::all(12.0)))
  let tab_row = session.create_node(HStack)
  session.set_prop(tab_row, Spacing(20.0))

  let tab0 = session.create_node(VStack)
  session.set_prop(tab0, Width(80.0))
  session.set_prop(tab0, Height(28.0))
  let tab1 = session.create_node(VStack)
  session.set_prop(tab1, Width(80.0))
  session.set_prop(tab1, Height(28.0))

  let pill0 = session.create_node(VStack)
  session.set_prop(pill0, Width(80.0))
  session.set_prop(pill0, Height(28.0))
  session.set_prop(pill0, CustomProp("__matched_geometry", Str("top-tab")))
  session.set_prop(
    pill0,
    CustomProp(
      "__matched_transition",
      Str(@UiHostCore.anim_timing(duration_ms=200.0, easing=EaseOut).encode()),
    ),
  )

  session.insert_before(session.root_node().id, root_col)
  session.insert_before(root_col, top_bar)
  session.insert_before(top_bar, tab_row)
  session.insert_before(tab_row, tab0)
  session.insert_before(tab_row, tab1)
  session.insert_before(tab0, pill0)
  session.end_batch()
  session.flush()

  let tab0_rect = mock.frame_of(session.host_node_of(tab0).unwrap()).unwrap()
  let tab1_rect = mock.frame_of(session.host_node_of(tab1).unwrap()).unwrap()
  assert_true(tab1_rect.x > tab0_rect.x)

  // Verify imperative presentation_frame_of returns root-space coordinates including top_bar padding.
  let pill0_abs = session.presentation_frame_of(pill0).unwrap()
  assert_eq(pill0_abs.x, 12.0 + tab0_rect.x)
  assert_eq(pill0_abs.y, 12.0)

  // Move matched_geometry pill from tab0 -> tab1 across nested containers.
  anim_calls.clear()
  session.begin_batch()
  let pill1 = session.create_node(VStack)
  session.set_prop(pill1, Width(80.0))
  session.set_prop(pill1, Height(28.0))
  session.set_prop(pill1, CustomProp("__matched_geometry", Str("top-tab")))
  session.set_prop(
    pill1,
    CustomProp(
      "__matched_transition",
      Str(@UiHostCore.anim_timing(duration_ms=200.0, easing=EaseOut).encode()),
    ),
  )
  session.destroy_node(pill0)
  session.insert_before(tab1, pill1)
  session.end_batch()
  session.flush()

  let pill1_host = session.host_node_of(pill1).unwrap()
  let matched = anim_calls.filter(fn(c) { c.0 == pill1_host })
  assert_eq(matched.length(), 1)
  let (_node, from_r, to_r) = matched[0]
  assert_eq(from_r.x, tab0_rect.x - tab1_rect.x)
  assert_eq(from_r.y, 0.0)
  assert_eq(to_r.x, 0.0)
  assert_eq(to_r.y, 0.0)

  // Verify imperative forwarding triggers HostMotionOps::animate_frame.
  let before_imp = anim_calls.length()
  assert_true(
    session.animate_frame_imperative(
      pill1,
      from_r,
      to_r,
      @UiHostCore.anim_timing(duration_ms=150.0, easing=EaseOut),
    ),
  )
  assert_eq(anim_calls.length(), before_imp + 1)

  session.dispose()
}

///|
test "retiring node clears TestId immediately and finalizes when parent is destroyed" {
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=400.0,
    viewport_h=300.0,
  )
  let retire_cbs : Array[(Int32, () -> Unit)] = []
  let cancelled : Array[Int32] = []
  mock.set_motion_ops(
    Some(
      @UiHostCore.HostMotionOps::make(
        animate_frame=fn(_n, _from, _to, _tr) { () },
        animate_visuals=fn(_n, _prev, _next, _patch, _tr) { () },
        retire_node=fn(node, _fx, _tr, finalize) {
          retire_cbs.push((node, finalize))
          true
        },
        cancel_node=fn(node) { cancelled.push(node) },
      ),
    ),
  )
  let session = @UiHost.UiHostSession::new(mock.host_ops())

  session.begin_batch()
  let container = session.create_node(VStack)
  let card = session.create_node(VStack)
  session.set_prop(card, Width(120.0))
  session.set_prop(card, Height(40.0))
  session.set_prop(card, TestId("retiring-card"))
  session.set_prop(card, CustomProp("__presence_exit", Str("fade")))
  session.set_prop(
    card,
    CustomProp(
      "__presence_transition",
      Str(@UiHostCore.anim_timing(duration_ms=200.0, easing=EaseOut).encode()),
    ),
  )
  session.insert_before(session.root_node().id, container)
  session.insert_before(container, card)
  session.end_batch()
  session.flush()

  let container_host = session.host_node_of(container).unwrap()
  let card_host = session.host_node_of(card).unwrap()
  assert_eq(mock.node_by_testid("retiring-card"), Some(card_host))

  // 1. Retiring card must clear TestId immediately before completion callback fires.
  session.begin_batch()
  session.destroy_node(card)
  session.end_batch()
  assert_eq(retire_cbs.length(), 1)
  assert_eq(mock.node_by_testid("retiring-card"), None)
  // Retiring child stays physically under container until finalize() or parent teardown.
  assert_eq(mock.children_of(container_host), [card_host])

  // 2. Destroying the parent container while card is mid-retire must immediately finalize
  //    the retiring child (cancelling its CA animation, detaching, destroying) before
  //    container is recycled or destroyed.
  let destroys_before = mock.destroyed_count()
  session.begin_batch()
  session.destroy_node(container)
  session.end_batch()
  assert_true(cancelled.contains(card_host))
  assert_eq(mock.children_of(container_host), [])
  let destroys_after_parent = mock.destroyed_count()
  assert_true(destroys_after_parent >= destroys_before + 1)

  // 3. Stale compositor completion callback firing later is an idempotent no-op.
  (retire_cbs[0].1)()
  assert_eq(mock.destroyed_count(), destroys_after_parent)

  session.dispose()
}
