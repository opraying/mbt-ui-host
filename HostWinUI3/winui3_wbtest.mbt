///|
test "winui3 c stubs and event dispatch registry are host-safe" {
  c_scb_set_color(0UL, b'\xFF', b'\x00', b'\x67', b'\xC0')
  c_tb_set_fw(0UL, (600 : UInt16))
  let mut fired = 0
  let cb_id = register_event_cb(fn() { fired += 1 })
  assert_eq(c_subscribe_event(0UL, 14, cb_id), 0L)
  dispatch_winui3_event(cb_id)
  assert_eq(fired, 1)
  event_callbacks.remove(cb_id)
}

///|
test "WinUI3Surface::define_view and host_ops custom_views signature type-checks" {
  let register_and_extract : (WinUI3Surface) -> @UiHostCore.HostOps[Int32] = fn(
    surface,
  ) {
    surface.define_view(
      "gpu-canvas",
      @UiHostCore.HostCustomViewSpec::make(create=fn() { 42 }, measure_leaf=fn(
        _id,
        _aw,
        _ah,
      ) {
        (120.0, 80.0)
      }),
    )
    surface.host_ops()
  }
  ignore(register_and_extract)
}
