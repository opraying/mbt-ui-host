///|
/// WinUI 3 GPU surface plugin (`ui:custom:gpu`): each node is a XAML
/// `SwapChainPanel` backed by a D3D11 flip-model composition swap chain
/// (`winui3_d2d.cpp`), sized in physical pixels from the layout frame and
/// `dpi_scale` (or a `scale` prop). Same protocol as the AppKit
/// `CAMetalLayer` and DOM `<canvas>` plugins: `surface_info`,
/// `configure`, `present_rgba` (premultiplied RGBA8 uploaded straight into
/// the back buffer), `clear`, `ready` / `resize` events and
/// `on_surface_ready` / `on_surface_resize` / `on_surface_destroy`
/// callbacks. WinUI 3 additions: `present_batch` renders an `"HDB1"` draw
/// batch on the GPU with Direct2D (no CPU raster) and `stats` reports
/// present counts and timings. The swap chain is the surface a WebGPU
/// backend can present into later.

///|
/// Snapshot passed to the surface callbacks when a WinUI 3 `ui:custom:gpu`
/// swap chain becomes ready or resizes.
pub(all) struct WinUI3GpuSurfaceEvent {
  host_node_id : Int32
  handle : Int32
  width : Double
  height : Double
  pixel_width : Int32
  pixel_height : Int32
  scale : Double
  format : @UiGpu.GpuPixelFormat
}

///|
priv struct WinUI3GpuCallbacks {
  mut on_ready : ((WinUI3GpuSurfaceEvent) -> Unit)?
  mut on_resize : ((WinUI3GpuSurfaceEvent) -> Unit)?
  mut on_destroy : ((Int32, Int32) -> Unit)?
}

///|
priv struct WinUI3GpuState {
  id : Int32
  panel : WinUI3D2dPanel
  mut format : @UiGpu.GpuPixelFormat
  mut handle : Int32
  mut prop_w : Double
  mut prop_h : Double
  mut layout_w : Double
  mut layout_h : Double
  mut scale_override : Double
  mut dirty : Bool
  mut ready_emitted : Bool
  mut resizes : Int32
  mut batch_presents : Int32
  mut rgba_presents : Int32
  mut last_batch_ops : Int32
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
  /// `backend` prop (`"native"` | `"webgpu"`)
  mut backend : String
}

///|
fn WinUI3GpuState::size(self : WinUI3GpuState) -> (Double, Double) {
  @UiGpu.gpu_effective_size(
    self.layout_w,
    self.layout_h,
    self.prop_w,
    self.prop_h,
  )
}

///|
fn winui3_gpu_scale(st : WinUI3GpuState, surface : WinUI3Surface) -> Double {
  if st.scale_override > 0.0 {
    st.scale_override
  } else {
    surface.scale
  }
}

///|
/// Escape `s` for a JSON string body.
fn winui3_json_escape(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    match ch {
      '"' => buf.write_string("\\\"")
      '\\' => buf.write_string("\\\\")
      c if c.to_int() < 0x20 => buf.write_char(' ')
      c => buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
/// JSON returned by the gpu `stats` command.
fn winui3_gpu_stats_json(
  renderer : String,
  node_id : Int32,
  px_w : Int32,
  px_h : Int32,
  scale : Double,
  presents : Int64,
  batch_presents : Int32,
  rgba_presents : Int32,
  last_batch_ops : Int32,
  last_ms : Double,
  total_ms : Double,
  has_device : Bool,
  adapter : String,
  warp : Bool,
  last_hr : Int32,
) -> String {
  "{\"backend\":\"winui3-d3d11\",\"renderer\":\"\{winui3_json_escape(renderer)}\",\"nodeId\":\{node_id},\"pixelWidth\":\{px_w},\"pixelHeight\":\{px_h},\"scale\":\{scale},\"presents\":\{presents},\"batchPresents\":\{batch_presents},\"rgbaPresents\":\{rgba_presents},\"lastBatchOps\":\{last_batch_ops},\"lastPresentMs\":\{last_ms},\"totalPresentMs\":\{total_ms},\"hasDevice\":\{has_device},\"adapter\":\"\{winui3_json_escape(adapter)}\",\"warp\":\{warp},\"lastHr\":\"\{d2d_hr_hex(last_hr)}\"}"
}

///|
/// Resize the swap chain to the current layout / scale and fire the
/// `ready` / `resize` callbacks and events (like `dom_gpu_sync`).
fn winui3_gpu_sync(
  st : WinUI3GpuState,
  surface : WinUI3Surface,
  cbs : WinUI3GpuCallbacks,
) -> Unit {
  st.dirty = false
  let (w, h) = st.size()
  if w <= 0.0 || h <= 0.0 {
    return
  }
  let scale = winui3_gpu_scale(st, surface)
  let before_w = st.panel.px_w
  let before_h = st.panel.px_h
  if !st.panel.ensure(w, h, scale, format=d2d_format_code(st.format)) {
    return
  }
  let px_w = st.panel.px_w
  let px_h = st.panel.px_h
  let was_first = !st.ready_emitted
  let changed = px_w != before_w || px_h != before_h
  if changed {
    st.resizes += 1
  }
  st.ready_emitted = true
  let ev : WinUI3GpuSurfaceEvent = {
    host_node_id: st.id,
    handle: st.handle,
    width: w,
    height: h,
    pixel_width: px_w,
    pixel_height: px_h,
    scale,
    format: st.format,
  }
  if was_first {
    match cbs.on_ready {
      Some(cb) => cb(ev)
      None => ()
    }
  }
  if changed {
    match cbs.on_resize {
      Some(cb) => cb(ev)
      None => ()
    }
  }
  match st.emit {
    Some(emit) => {
      if was_first {
        emit(
          Custom("ready", [
            Num(px_w.to_double()),
            Num(px_h.to_double()),
            Num(scale),
          ]),
        )
      }
      if changed {
        emit(
          Custom("resize", [
            Num(w),
            Num(h),
            Num(px_w.to_double()),
            Num(px_h.to_double()),
            Num(scale),
          ]),
        )
      }
    }
    None => ()
  }
}

///|
/// Make sure the swap chain matches the current size before a present.
fn winui3_gpu_ensure(
  st : WinUI3GpuState,
  surface : WinUI3Surface,
) -> Result[(Double, Double), String] {
  let (w, h) = st.size()
  if w <= 0.0 || h <= 0.0 {
    return Err("gpu surface has zero dimensions")
  }
  let scale = winui3_gpu_scale(st, surface)
  if st.panel.ensure(w, h, scale, format=d2d_format_code(st.format)) {
    Ok((w, h))
  } else {
    Err(
      "D3D11 swap chain unavailable (\{d2d_hr_hex(st.panel.last_hr)}, device \{d2d_hr_hex(c_d2d_device_hr())})",
    )
  }
}

///|
fn winui3_gpu_present_rgba(
  st : WinUI3GpuState,
  surface : WinUI3Surface,
  bs : Bytes,
) -> Result[Unit, String] {
  st.panel.release_external(st.id)
  match winui3_gpu_ensure(st, surface) {
    Err(e) => Err(e)
    Ok(_) => {
      let pw = st.panel.px_w
      let ph = st.panel.px_h
      if bs.length() < pw * ph * 4 {
        return Err(
          "present_rgba expects \{pw}x\{ph} RGBA8 (\{pw * ph * 4} bytes), got \{bs.length()}",
        )
      }
      let hr = c_d2d_present_rgba(st.panel.handle, bs, bs.length(), pw, ph)
      st.panel.last_hr = hr
      if hr < 0 {
        Err("present_rgba failed: \{d2d_hr_hex(hr)}")
      } else {
        st.rgba_presents += 1
        Ok(())
      }
    }
  }
}

///|
fn winui3_gpu_present_batch(
  st : WinUI3GpuState,
  surface : WinUI3Surface,
  hdb1 : Bytes,
) -> Result[Int32, String] {
  let (w, h) = st.size()
  if w > 0.0 && h > 0.0 {
    let scale = winui3_gpu_scale(st, surface)
    match st.panel.present_external(st.id, st.backend, w, h, scale, hdb1) {
      Some(frame) => {
        st.batch_presents += 1
        st.last_batch_ops = frame.ops
        return Ok(frame.ops)
      }
      None => ()
    }
  }
  guard @UiCanvas.draw_batch_decode(hdb1) is Some(cmds) else {
    return Err("present_batch: not an HDB1 draw batch")
  }
  match winui3_gpu_ensure(st, surface) {
    Err(e) => Err(e)
    Ok(_) => {
      let hr = st.panel.render_ops(plan_d2d_ops(cmds))
      if hr < 0 {
        Err("present_batch failed: \{d2d_hr_hex(hr)}")
      } else {
        st.batch_presents += 1
        st.last_batch_ops = cmds.length()
        Ok(cmds.length())
      }
    }
  }
}

///|
/// Live WinUI 3 `ui:custom:gpu` swap chains managed by `register_gpu_view`.
pub struct WinUI3GpuRegistry {
  priv surface : WinUI3Surface
  priv states : Map[Int32, WinUI3GpuState]
  priv cbs : WinUI3GpuCallbacks
}

///|
pub fn WinUI3GpuRegistry::node_count(self : WinUI3GpuRegistry) -> Int32 {
  self.states.length()
}

///|
/// Whether the shared D3D11 device exists (created on first use).
pub fn WinUI3GpuRegistry::has_device(_self : WinUI3GpuRegistry) -> Bool {
  c_d2d_device_ok() == 1
}

///|
/// DXGI adapter description of the shared device (`""` without one).
pub fn WinUI3GpuRegistry::adapter_name(_self : WinUI3GpuRegistry) -> String {
  let (_, name, _) = d2d_device_info()
  name
}

///|
/// Whether the shared device is the WARP software rasterizer.
pub fn WinUI3GpuRegistry::is_warp(_self : WinUI3GpuRegistry) -> Bool {
  let (_, _, warp) = d2d_device_info()
  warp
}

///|
/// Swap chain size `(pixel_width, pixel_height, scale)` of a node.
pub fn WinUI3GpuRegistry::surface_size_of(
  self : WinUI3GpuRegistry,
  host_node_id : Int32,
) -> (Int32, Int32, Double)? {
  match self.states.get(host_node_id) {
    Some(st) if st.panel.px_w > 0 =>
      Some((st.panel.px_w, st.panel.px_h, st.panel.scale))
    _ => None
  }
}

///|
/// Successful presents (batches and RGBA uploads) of a node.
pub fn WinUI3GpuRegistry::presents_of(
  self : WinUI3GpuRegistry,
  host_node_id : Int32,
) -> Int64 {
  match self.states.get(host_node_id) {
    Some(st) => st.panel.presents()
    None => 0L
  }
}

///|
/// CPU time of the last present (record + submit + `Present`), in ms, on
/// whichever renderer drew it.
pub fn WinUI3GpuRegistry::last_present_ms_of(
  self : WinUI3GpuRegistry,
  host_node_id : Int32,
) -> Double {
  match self.states.get(host_node_id) {
    Some(st) => st.panel.frame_ms()
    None => 0.0
  }
}

///|
/// Renderer that drew a node's last batch (`"Direct2D"`,
/// `"WebGPU (D3D12)"`).
pub fn WinUI3GpuRegistry::renderer_of(
  self : WinUI3GpuRegistry,
  host_node_id : Int32,
) -> String? {
  match self.states.get(host_node_id) {
    Some(st) => Some(st.panel.renderer_label)
    None => None
  }
}

///|
/// Why the installed batch renderer last fell back to Direct2D (`""` when
/// it did not).
pub fn WinUI3GpuRegistry::renderer_error_of(
  self : WinUI3GpuRegistry,
  host_node_id : Int32,
) -> String {
  match self.states.get(host_node_id) {
    Some(st) => st.panel.batch_error
    None => ""
  }
}

///|
/// Select a node's renderer (`"native"` = Direct2D, `"webgpu"` = the
/// installed WebGPU batch renderer); same as the `backend` prop.
pub fn WinUI3GpuRegistry::set_backend(
  self : WinUI3GpuRegistry,
  host_node_id : Int32,
  backend : String,
) -> Unit {
  match self.states.get(host_node_id) {
    Some(st) => st.backend = @UiGpu.normalize_gpu_backend(backend)
    None => ()
  }
}

///|
/// Upload premultiplied RGBA8 (exactly the swap chain size) and present.
pub fn WinUI3GpuRegistry::present_rgba(
  self : WinUI3GpuRegistry,
  host_node_id : Int32,
  rgba : Bytes,
) -> Result[Unit, String] {
  match self.states.get(host_node_id) {
    Some(st) => winui3_gpu_present_rgba(st, self.surface, rgba)
    None => Err("gpu node not found: \{host_node_id}")
  }
}

///|
/// Render an `"HDB1"` draw batch (DIP coordinates) on the GPU with
/// Direct2D and present. Returns the command count.
pub fn WinUI3GpuRegistry::present_batch(
  self : WinUI3GpuRegistry,
  host_node_id : Int32,
  hdb1 : Bytes,
) -> Result[Int32, String] {
  match self.states.get(host_node_id) {
    Some(st) => winui3_gpu_present_batch(st, self.surface, hdb1)
    None => Err("gpu node not found: \{host_node_id}")
  }
}

///|
/// Install or replace surface lifecycle callbacks after registration.
pub fn WinUI3GpuRegistry::set_surface_callbacks(
  self : WinUI3GpuRegistry,
  on_ready? : (WinUI3GpuSurfaceEvent) -> Unit,
  on_resize? : (WinUI3GpuSurfaceEvent) -> Unit,
  on_destroy? : (Int32, Int32) -> Unit,
) -> Unit {
  if on_ready is Some(_) {
    self.cbs.on_ready = on_ready
  }
  if on_resize is Some(_) {
    self.cbs.on_resize = on_resize
  }
  if on_destroy is Some(_) {
    self.cbs.on_destroy = on_destroy
  }
}

///|
/// Register the WinUI 3 D3D11 `SwapChainPanel` GPU surface plugin
/// (`ui:custom:gpu`) on `session` backed by `surface`.
pub fn register_gpu_view(
  surface : WinUI3Surface,
  session : @UiHost.UiHostSession[Int32],
  on_surface_ready? : (WinUI3GpuSurfaceEvent) -> Unit,
  on_surface_resize? : (WinUI3GpuSurfaceEvent) -> Unit,
  on_surface_destroy? : (Int32, Int32) -> Unit,
) -> WinUI3GpuRegistry {
  let states : Map[Int32, WinUI3GpuState] = Map([])
  let cbs : WinUI3GpuCallbacks = {
    on_ready: on_surface_ready,
    on_resize: on_surface_resize,
    on_destroy: on_surface_destroy,
  }
  let registry : WinUI3GpuRegistry = { surface, states, cbs, }
  surface.scale_listeners.push(fn(_scale) {
    for _, st in states {
      if st.scale_override <= 0.0 {
        winui3_gpu_sync(st, surface, cbs)
      }
    }
  })
  session.define_view(
    @UiGpu.GPU_VIEW_NAME,
    @UiHostCore.HostCustomViewSpec::make(
      create=fn() {
        let placeholder = fn() {
          let id = surface.create_node(Label)
          surface.set_prop(id, Text("GPU surface unavailable on WinUI 3"))
          id
        }
        guard WinUI3D2dPanel::create() is Some(panel) else {
          return placeholder()
        }
        let id = surface.register_native_view(@UiGpu.GPU_VIEW_NAME, panel.raw) catch {
          _ => {
            panel.free()
            return placeholder()
          }
        }
        states[id] = {
          id,
          panel,
          format: Bgra8Unorm,
          handle: -1,
          prop_w: 0.0,
          prop_h: 0.0,
          layout_w: 0.0,
          layout_h: 0.0,
          scale_override: 0.0,
          dirty: false,
          ready_emitted: false,
          resizes: 0,
          batch_presents: 0,
          rgba_presents: 0,
          last_batch_ops: 0,
          emit: None,
          backend: @UiGpu.default_gpu_backend(),
        }
        id
      },
      attach=fn(id, emit) {
        match states.get(id) {
          Some(st) => st.emit = Some(emit)
          None => ()
        }
      },
      measure_leaf=fn(id, _aw, _ah) {
        match states.get(id) {
          Some(st) => (st.prop_w.max(0.0), st.prop_h.max(0.0))
          None => (0.0, 0.0)
        }
      },
      set_prop=fn(id, prop) {
        guard states.get(id) is Some(st) else { return }
        match prop {
          Width(n) | CustomProp("width", Num(n)) => {
            st.prop_w = n
            st.dirty = true
          }
          Height(n) | CustomProp("height", Num(n)) => {
            st.prop_h = n
            st.dirty = true
          }
          CustomProp("scale", Num(n)) => {
            st.scale_override = n
            st.dirty = true
          }
          CustomProp("handle", Num(n)) => st.handle = n.to_int()
          CustomProp("backend", Str(s)) =>
            st.backend = @UiGpu.normalize_gpu_backend(s)
          CustomProp("format", Str(s)) => {
            st.format = @UiGpu.parse_gpu_pixel_format(s)
            st.dirty = true
          }
          CustomProp("rgba", Bytes(bs)) =>
            ignore(winui3_gpu_present_rgba(st, surface, bs))
          CustomProp("batch", Bytes(bs)) =>
            ignore(winui3_gpu_present_batch(st, surface, bs))
          _ => ()
        }
      },
      unset_prop=fn(id, key) {
        guard states.get(id) is Some(st) else { return }
        match key {
          "width" => {
            st.prop_w = 0.0
            st.dirty = true
          }
          "height" => {
            st.prop_h = 0.0
            st.dirty = true
          }
          "scale" => {
            st.scale_override = 0.0
            st.dirty = true
          }
          "handle" => st.handle = -1
          "backend" => st.backend = @UiGpu.default_gpu_backend()
          "format" => {
            st.format = Bgra8Unorm
            st.dirty = true
          }
          "rgba" | "batch" => st.panel.clear()
          _ => ()
        }
      },
      set_frame=fn(id, _x, _y, w, h) {
        guard states.get(id) is Some(st) else { return }
        if st.layout_w != w || st.layout_h != h {
          st.layout_w = w
          st.layout_h = h
          st.dirty = true
        }
      },
      run_command=fn(id, name, arg) {
        guard states.get(id) is Some(st) else {
          return Err("gpu node not found: \{id}")
        }
        match (name, arg) {
          ("surface_info", _) => {
            let (w, h) = st.size()
            let scale = winui3_gpu_scale(st, surface)
            let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
            Ok(
              Str(
                @UiGpu.gpu_surface_info_json(
                  "winui3-d3d11",
                  st.id,
                  w,
                  h,
                  px_w,
                  px_h,
                  scale,
                  st.format,
                  c_d2d_device_ok() == 1,
                  st.handle,
                  st.resizes,
                  renderer=st.panel.renderer_label,
                ),
              ),
            )
          }
          ("configure", Str(fmt_str)) => {
            let fmt = @UiGpu.parse_gpu_pixel_format(fmt_str)
            st.format = fmt
            winui3_gpu_sync(st, surface, cbs)
            Ok(Str(@UiGpu.gpu_pixel_format_name(fmt)))
          }
          ("present_rgba", Bytes(bs)) =>
            match winui3_gpu_present_rgba(st, surface, bs) {
              Ok(_) => Ok(Bool(true))
              Err(e) => Err(e)
            }
          ("present_batch", Bytes(bs)) =>
            match winui3_gpu_present_batch(st, surface, bs) {
              Ok(n) => Ok(Num(n.to_double()))
              Err(e) => Err(e)
            }
          ("stats", _) => {
            let (ok, adapter, warp) = d2d_device_info()
            Ok(
              Str(
                winui3_gpu_stats_json(
                  st.panel.renderer_label,
                  st.id,
                  st.panel.px_w,
                  st.panel.px_h,
                  st.panel.scale,
                  st.panel.presents(),
                  st.batch_presents,
                  st.rgba_presents,
                  st.last_batch_ops,
                  st.panel.frame_ms(),
                  st.panel.total_ms(),
                  ok,
                  adapter,
                  warp,
                  st.panel.last_hr,
                ),
              ),
            )
          }
          ("set_backend", Str(s)) => {
            st.backend = @UiGpu.normalize_gpu_backend(s)
            Ok(Str(st.backend))
          }
          ("clear", _) => {
            st.handle = -1
            st.panel.release_external(st.id)
            st.panel.clear()
            Ok(Bool(true))
          }
          _ => Err("unknown gpu command: \{name}")
        }
      },
      destroy=fn(id) {
        match states.get(id) {
          Some(st) => {
            match cbs.on_destroy {
              Some(cb) => cb(st.id, st.handle)
              None => ()
            }
            st.emit = None
            states.remove(id)
            st.panel.release_external(st.id)
            st.panel.free()
          }
          None => ()
        }
        surface.destroy_node(id)
      },
      should_recycle=fn(_id) { false },
    ),
  )
  ignore(
    session.add_after_flush_hook(fn() {
      for _, st in states {
        if st.dirty {
          winui3_gpu_sync(st, surface, cbs)
        }
      }
    }),
  )
  session.register_op_namespace(@UiGpu.GPU_OP_PREFIX, fn(name, _target, _arg) {
    match name {
      "gpu:info" =>
        Ok(
          Str(
            @UiGpu.gpu_plugin_info_json(
              "winui3-d3d11",
              states.length(),
              c_d2d_device_ok() == 1,
            ),
          ),
        )
      _ => Err("unknown gpu op: \{name}")
    }
  })
  ignore(
    session.add_dispose_hook(fn() {
      for _, st in states {
        match cbs.on_destroy {
          Some(cb) => cb(st.id, st.handle)
          None => ()
        }
        st.emit = None
        st.panel.release_external(st.id)
        st.panel.free()
      }
      states.clear()
    }),
  )
  registry
}
