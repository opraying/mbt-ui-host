///|
test "canvas_placeholder_spec sizes from props and reports unavailable" {
  let labels : Array[String] = []
  let destroyed : Array[Int32] = []
  let spec = @UiCanvas.canvas_placeholder_spec(
    backend="test",
    label="Canvas unavailable on Test",
    create_label=fn(text) {
      labels.push(text)
      7
    },
    destroy_node=fn(id) { destroyed.push(id) },
  )
  let id = (spec.create)()
  assert_eq(id, 7)
  assert_eq(labels, ["Canvas unavailable on Test"])
  assert_eq((spec.measure_leaf)(id, None, None), (0.0, 0.0))
  (spec.set_prop)(id, Width(160.0))
  (spec.set_prop)(id, CustomProp("height", Num(90.0)))
  assert_eq((spec.measure_leaf)(id, Some(500.0), None), (160.0, 90.0))
  (spec.set_frame)(id, 0.0, 0.0, 200.0, 100.0)
  let run = spec.run_command.unwrap()
  match run(id, "stats", Bool(true)) {
    Ok(Str(s)) => assert_true(s.contains("\"backend\":\"test-unavailable\""))
    _ => fail("stats")
  }
  assert_true(
    run(id, "set_batch", Bytes(b"HDB1\x00\x00\x00\x00")) is Ok(Num(0.0)),
  )
  assert_true(run(id, "readback_rgba", Bool(true)) is Err(_))
  match spec.unset_prop {
    Some(f) => f(id, "width")
    None => fail("unset_prop")
  }
  assert_eq((spec.measure_leaf)(id, None, None), (0.0, 90.0))
  (spec.destroy)(id)
  assert_eq(destroyed, [7])
}

///|
test "canvas_stats_size reads the drawn size back from stats JSON" {
  let json = @UiCanvas.canvas_stats_json("dom-2d", 412.5, 180.0, 2.0, 9, 3)
  assert_eq(@UiCanvas.canvas_stats_size(json), Some((412.5, 180.0)))
  // Host extras appended after the protocol keys are ignored.
  assert_eq(
    @UiCanvas.canvas_stats_size(
      "{\"backend\":\"x\",\"width\":64,\"height\":32,\"gpu_backend\":\"webgpu\"}",
    ),
    Some((64.0, 32.0)),
  )
  // Unlaid-out views (0 x 0) and malformed JSON give no size.
  assert_eq(
    @UiCanvas.canvas_stats_size(
      @UiCanvas.canvas_stats_json("dom-2d", 0.0, 0.0, 1.0, 0, 0),
    ),
    None,
  )
  assert_eq(@UiCanvas.canvas_stats_size("not json"), None)
  assert_eq(@UiCanvas.canvas_stats_size("{\"width\":10}"), None)
}
