///|
test "HostMotionSampler interpolates layout frames through UiHostSession" {
  let sampler = @HostMotionSampler.SamplerMotion::new()
  let mock = @HostTesting.MockNativeHost::new(
    viewport_w=300.0,
    viewport_h=200.0,
  )
  mock.set_motion_ops(Some(sampler.motion_ops()))
  let ops = mock.host_ops()
  let session = @UiHost.UiHostSession::new(ops)
  session.begin_batch()
  let box = session.create_node(VStack)
  session.set_prop(box, Width(80.0))
  session.set_prop(box, Height(40.0))
  session.set_prop(
    box,
    CustomProp(
      "__motion_transition",
      Str(@UiHostCore.anim_timing(duration_ms=100.0, easing=Linear).encode()),
    ),
  )
  session.set_prop(box, CustomProp("__motion_layout", Bool(true)))
  session.insert_before(session.root_node().id, box)
  session.end_batch()

  session.begin_batch()
  session.set_prop(box, Height(120.0))
  session.end_batch()

  ignore(sampler.step(0.05))
  match session.host_node_of(box) {
    Some(nid) => {
      let mid = sampler.motion_ops().presentation_frame
      match mid(nid) {
        Some(r) => assert_true(r.h > 45.0 && r.h < 115.0)
        None => fail("expected in-flight presentation frame")
      }
    }
    None => fail("missing box node")
  }
  ignore(sampler.step(0.06))
  session.dispose()
}
