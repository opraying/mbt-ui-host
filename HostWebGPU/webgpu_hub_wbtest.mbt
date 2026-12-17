///|
test "srgb preferred surface formats are configured as their UNORM twin" {
  assert_eq(hub_surface_format(BGRA8UnormSrgb), BGRA8Unorm)
  assert_eq(hub_surface_format(RGBA8UnormSrgb), RGBA8Unorm)
  assert_eq(hub_surface_format(BGRA8Unorm), BGRA8Unorm)
  assert_eq(hub_surface_format(RGBA16Float), RGBA16Float)
}

///|
test "a Readback view gets its WebGPU frame through the UiGpu readback sink" {
  let hub = WebGpuCanvasHub::new()
  if !hub.has_device() {
    // No adapter on this machine (no GPU, no software Vulkan).
    return
  }
  let got : Array[(Int32, Int32, Bytes)] = []
  @UiGpu.set_gpu_readback_sink(7, Some(fn(w, h, px) { got.push((w, h, px)) }))
  let batch = @UiCanvas.DrawBatchBuilder::new()
  batch.fill_rect(0.0, 0.0, 8.0, 4.0, 1.0, 0.0, 0.0, a=1.0)
  let frame = hub.present(7, Readback, 8, 4, 1.0, batch.to_bytes())
  @UiGpu.set_gpu_readback_sink(7, None)
  guard frame is Ok(f) else { fail("present failed: \{hub.last_error}") }
  assert_eq(f.ops, 1)
  assert_eq(got.length(), 1)
  let (w, h, px) = got[0]
  assert_eq((w, h, px.length()), (8, 4, 128))
  assert_eq(px[0:4].to_owned(), b"\xff\x00\x00\xff")
  hub.release(7)
  hub.destroy()
}

///|
test "acquire_engine_surface acquires, resizes, and idempotently releases on Readback" {
  let hub = WebGpuCanvasHub::new()
  if !hub.has_device() {
    return
  }
  assert_true(hub.device() is Ok(_))
  let handle = match hub.acquire_engine_surface(1, Readback, 64, 32) {
    Ok(h) => h
    Err(e) => fail("acquire_engine_surface failed: \{e}")
  }
  assert_eq(handle.pixel_size(), (64U, 32U))
  assert_true(handle.resize(128, 64) is Ok(_))
  assert_eq(handle.pixel_size(), (128U, 64U))
  assert_true(handle.present() is Ok(_))
  handle.release()
  handle.release()
  assert_true(handle.resize(32, 32) is Err(_))
  hub.destroy()
}

///|
test "engine surface stays lazy-renderer and coexists with HDB1 present via rebind" {
  let hub = WebGpuCanvasHub::new()
  if !hub.has_device() {
    return
  }
  let handle = match hub.acquire_engine_surface(10, Readback, 32, 16) {
    Ok(h) => h
    Err(e) => fail("acquire_engine_surface failed: \{e}")
  }
  // Acquiring an engine surface must NOT allocate CanvasWebGpuRenderer.
  assert_true(hub.renderer is None)
  assert_true(handle.present() is Ok(_))
  assert_true(handle.resize(64, 32) is Ok(_))

  let got : Array[(Int32, Int32, Bytes)] = []
  @UiGpu.set_gpu_readback_sink(20, Some(fn(w, h, px) { got.push((w, h, px)) }))
  let batch = @UiCanvas.DrawBatchBuilder::new()
  batch.fill_rect(0.0, 0.0, 8.0, 8.0, 0.0, 1.0, 0.0, a=1.0)
  let frame = hub.present(20, Readback, 8, 8, 1.0, batch.to_bytes())
  @UiGpu.set_gpu_readback_sink(20, None)
  assert_true(frame is Ok(_))
  assert_true(hub.renderer is Some(_))
  assert_eq(got.length(), 1)

  assert_true(handle.rebind(Readback, 48, 24) is Ok(_))
  assert_eq(handle.pixel_size(), (48U, 24U))
  assert_true(handle.present() is Ok(_))
  handle.release()
  hub.release(20)
  hub.destroy()
}
