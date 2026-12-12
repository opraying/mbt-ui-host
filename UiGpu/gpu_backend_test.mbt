///|
test "gpu backend selection protocol" {
  assert_eq(@UiGpu.normalize_gpu_backend(" WebGPU "), "webgpu")
  assert_eq(@UiGpu.normalize_gpu_backend("wgpu"), "webgpu")
  assert_eq(@UiGpu.normalize_gpu_backend("metal"), "native")
  assert_eq(@UiGpu.normalize_gpu_backend(""), "native")
  assert_true(@UiGpu.gpu_batch_renderer_for("webgpu") is None)
  @UiGpu.install_gpu_batch_renderer({
    name: "webgpu",
    label: fn() { "WebGPU (Test)" },
    present: fn(_n, _s, _w, _h, _sc, _b) {
      Ok({ ops: 1, draw_calls: 1, cpu_ms: 0.5, })
    },
    release: fn(_n) { () },
  })
  assert_true(@UiGpu.gpu_batch_renderer_for("native") is None)
  guard @UiGpu.gpu_batch_renderer_for("WebGPU") is Some(r) else {
    fail("renderer not installed")
  }
  assert_eq((r.label)(), "WebGPU (Test)")
  assert_eq(@UiGpu.installed_gpu_batch_renderers(), ["webgpu"])
  let frame = @json.parse(
    @UiGpu.gpu_batch_frame_json("WebGPU (\"D3D12\")", "webgpu", {
      ops: 7,
      draw_calls: 2,
      cpu_ms: 1.5,
    }),
  )
  assert_eq(frame, {
    "renderer": "WebGPU (\"D3D12\")",
    "backend": "webgpu",
    "ops": 7,
    "draw_calls": 2,
    "cpu_ms": 1.5,
  })
  let stats = @json.parse(
    @UiGpu.gpu_batch_stats_json("Direct2D", "native", 3, 0.25, "lost"),
  )
  assert_eq(stats, {
    "renderer": "Direct2D",
    "backend": "native",
    "frames": 3,
    "last_ms": 0.25,
    "error": "lost",
  })
  let info = @json.parse(
    @UiGpu.gpu_surface_info_json(
      "appkit-metal",
      1,
      10.0,
      10.0,
      20,
      20,
      2.0,
      Bgra8Unorm,
      true,
      -1,
      0,
      renderer="WebGPU (Metal)",
    ),
  )
  guard info is Object(o) else { fail("surface_info must be an object") }
  assert_eq(o.get("renderer"), Some(Json::string("WebGPU (Metal)")))
  @UiGpu.uninstall_gpu_batch_renderer("webgpu")
  assert_true(@UiGpu.gpu_batch_renderer_for("webgpu") is None)
}
