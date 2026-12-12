///|
/// GTK 4 GPU surface plugin (`ui:custom:gpu`): each node is a
/// `GtkDrawingArea` that shows the last presented frame, a Cairo image
/// surface at the view's device-pixel size. Same protocol as the AppKit
/// `CAMetalLayer`, WinUI 3 `SwapChainPanel` and DOM `<canvas>` plugins:
/// `surface_info`, `configure`, `present_rgba` (premultiplied RGBA8),
/// `present_batch` (`"HDB1"`), `clear`, `stats`, `set_backend`,
/// `readback_rgba`, `ready` / `resize` events and the
/// `on_surface_ready` / `on_surface_resize` / `on_surface_destroy`
/// callbacks.
///
/// Renderers (`backend` prop, `@UiGpu` selection): `"native"` rasterizes
/// the batch with Cairo (+ PangoCairo text) into the frame surface;
/// `"webgpu"` hands it to the installed `@UiGpu.GpuBatchRenderer` with a
/// `GpuNativeSurface::Readback` surface and paints the pixels it delivers
/// (`@UiGpu.deliver_gpu_readback`). GTK 4 widgets have no native child
/// windows, so a wgpu surface would cover the whole toplevel; the readback
/// keeps the GPU frame inside the widget tree (clipping, stacking, motion).
/// Without an installed renderer, or when it fails, the view falls back to
/// Cairo and `stats` reports the error.

///|
/// Snapshot passed to the surface callbacks when a GTK `ui:custom:gpu`
/// view becomes ready or resizes.
pub(all) struct GtkGpuSurfaceEvent {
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
priv struct GtkGpuCallbacks {
  mut on_ready : ((GtkGpuSurfaceEvent) -> Unit)?
  mut on_resize : ((GtkGpuSurfaceEvent) -> Unit)?
  mut on_destroy : ((Int32, Int32) -> Unit)?
}

///|
priv struct GtkGpuState {
  id : Int32
  area : @Gtk.DrawingArea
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
  mut px_w : Int32
  mut px_h : Int32
  /// `backend` prop (`"native"` | `"webgpu"`)
  mut backend : String
  /// Last presented frame (Cairo ARGB32, `frame_w` x `frame_h` px)
  mut frame : @Cairo.Surface?
  mut frame_w : Int32
  mut frame_h : Int32
  /// Retained batch, re-presented when the view resizes
  mut batch : Bytes?
  mut renderer_label : String
  mut batch_error : String
  mut presents : Int64
  mut batch_presents : Int32
  mut rgba_presents : Int32
  mut last_batch_ops : Int32
  mut last_ms : Double
  mut total_ms : Double
  mut draws : Int32
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
}

///|
fn gtk_gpu_now_ms() -> Double {
  @GLib.get_monotonic_time().to_double() / 1000.0
}

///|
fn GtkGpuState::size(self : GtkGpuState) -> (Double, Double) {
  let (w, h) = @UiGpu.gpu_effective_size(
    self.layout_w,
    self.layout_h,
    self.prop_w,
    self.prop_h,
  )
  if w > 0.0 && h > 0.0 {
    return (w, h)
  }
  // Not laid out by UiHost (a plain GTK parent): the allocation.
  let aw = self.area.width().to_double()
  let ah = self.area.height().to_double()
  (if w > 0.0 { w } else { aw }, if h > 0.0 { h } else { ah })
}

///|
fn GtkGpuState::scale(self : GtkGpuState) -> Double {
  if self.scale_override > 0.0 {
    self.scale_override
  } else {
    let sf = self.area.scale_factor()
    if sf > 0 {
      sf.to_double()
    } else {
      1.0
    }
  }
}

///|
/// Escape `s` for a JSON string body.
fn gtk_gpu_json_escape(s : String) -> String {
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
fn gtk_gpu_stats_json(st : GtkGpuState) -> String {
  "{\"backend\":\"gtk-cairo\",\"renderer\":\"\{gtk_gpu_json_escape(st.renderer_label)}\",\"gpu_backend\":\"\{st.backend}\",\"nodeId\":\{st.id},\"pixelWidth\":\{st.frame_w},\"pixelHeight\":\{st.frame_h},\"scale\":\{st.scale()},\"presents\":\{st.presents},\"batchPresents\":\{st.batch_presents},\"rgbaPresents\":\{st.rgba_presents},\"lastBatchOps\":\{st.last_batch_ops},\"lastPresentMs\":\{st.last_ms},\"totalPresentMs\":\{st.total_ms},\"draws\":\{st.draws},\"hasDevice\":true,\"error\":\"\{gtk_gpu_json_escape(st.batch_error)}\"}"
}

///|
/// Paint the last frame into the drawing area (`width` x `height` DIPs).
fn gtk_gpu_draw(
  st : GtkGpuState,
  cr : @Cairo.Context,
  width : Int32,
  height : Int32,
) -> Unit {
  guard st.frame is Some(img) else { return }
  if st.frame_w <= 0 || st.frame_h <= 0 || width <= 0 || height <= 0 {
    return
  }
  cr.save()
  cr.scale(
    width.to_double() / st.frame_w.to_double(),
    height.to_double() / st.frame_h.to_double(),
  )
  cr.set_source_surface(img)
  cr.paint()
  cr.restore()
  st.draws += 1
}

///|
/// Recompute the pixel size and fire the `ready` / `resize` callbacks and
/// events; re-present the retained batch at the new size.
fn gtk_gpu_sync(st : GtkGpuState, cbs : GtkGpuCallbacks) -> Unit {
  st.dirty = false
  let (w, h) = st.size()
  if w <= 0.0 || h <= 0.0 {
    return
  }
  let scale = st.scale()
  let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
  let was_first = !st.ready_emitted
  let changed = px_w != st.px_w || px_h != st.px_h
  st.px_w = px_w
  st.px_h = px_h
  st.ready_emitted = true
  if changed && !was_first {
    st.resizes += 1
  }
  let ev : GtkGpuSurfaceEvent = {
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
    match st.batch {
      Some(b) => ignore(gtk_gpu_present_batch(st, b))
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
fn gtk_gpu_show(
  st : GtkGpuState,
  img : @Cairo.Surface,
  px_w : Int32,
  px_h : Int32,
  ms : Double,
) -> Unit {
  st.frame = Some(img)
  st.frame_w = px_w
  st.frame_h = px_h
  st.presents += 1L
  st.last_ms = ms
  st.total_ms = st.total_ms + ms
  st.area.queue_draw()
}

///|
/// Rasterize decoded `"HDB1"` commands with Cairo into a new
/// `px_w` x `px_h` ARGB32 surface (`scale` px per DIP).
fn gtk_gpu_cairo_frame(
  cmds : Array[@UiCanvas.DrawBatchCmd],
  px_w : Int32,
  px_h : Int32,
  scale : Double,
) -> @Cairo.Surface {
  let img = @Cairo.Surface::create_image(@Cairo.Format::Argb32, px_w, px_h)
  let cr = @Cairo.Context::from_surface(img)
  cr.scale(scale, scale)
  ignore(replay_hdb1_on_cairo(cr, cmds))
  img.flush()
  img
}

///|
/// Rasterize an `"HDB1"` draw batch of `width` x `height` DIPs with the
/// Cairo replay the `native` gpu backend uses, at `scale` px per DIP:
/// `(px_w, px_h, premultiplied RGBA8 rows top to bottom)`, `None` for a
/// non-HDB1 buffer.
pub fn gtk_render_hdb1_to_rgba(
  width : Int32,
  height : Int32,
  hdb1 : Bytes,
  scale~ : Double = 1.0,
) -> (Int32, Int32, Bytes)? {
  guard @UiCanvas.draw_batch_decode(hdb1) is Some(cmds) else { return None }
  let s = if scale > 0.0 { scale } else { 1.0 }
  let (px_w, px_h) = @UiGpu.gpu_pixel_size(
    width.to_double(),
    height.to_double(),
    s,
  )
  let img = gtk_gpu_cairo_frame(cmds, px_w, px_h, s)
  let data = img.data_bytes()
  let stride = img.stride()
  let out = Bytes::makei(px_w * px_h * 4, fn(i) {
    let px = i / 4
    let off = px / px_w * stride + px % px_w * 4
    // Cairo ARGB32 is BGRA in memory (little endian).
    match i % 4 {
      0 => data[off + 2]
      1 => data[off + 1]
      2 => data[off]
      _ => data[off + 3]
    }
  })
  Some((px_w, px_h, out))
}

///|
/// Render `hdb1` with the renderer the view's `backend` selects and show
/// it. Returns the command count.
fn gtk_gpu_present_batch(
  st : GtkGpuState,
  hdb1 : Bytes,
) -> Result[Int32, String] {
  st.batch = Some(hdb1)
  let (w, h) = st.size()
  if w <= 0.0 || h <= 0.0 {
    return Err("gpu surface has zero dimensions")
  }
  let scale = st.scale()
  let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
  match @UiGpu.gpu_batch_renderer_for(st.backend) {
    Some(r) => {
      let t0 = gtk_gpu_now_ms()
      let got : Ref[(Int32, Int32, Bytes)?] = { val: None, }
      @UiGpu.set_gpu_readback_sink(
        st.id,
        Some(fn(rw, rh, px) { got.val = Some((rw, rh, px)) }),
      )
      let res = (r.present)(st.id, Readback, px_w, px_h, scale, hdb1)
      @UiGpu.set_gpu_readback_sink(st.id, None)
      match (res, got.val) {
        (Ok(frame), Some((rw, rh, px))) if rw > 0 &&
          rh > 0 &&
          px.length() >= rw * rh * 4 => {
          let img = @Cairo.Surface::from_rgba8(px, rw, rh, premultiplied=true)
          st.renderer_label = (r.label)()
          st.batch_error = ""
          st.batch_presents += 1
          st.last_batch_ops = frame.ops
          gtk_gpu_show(st, img, rw, rh, gtk_gpu_now_ms() - t0)
          return Ok(frame.ops)
        }
        (Ok(_), _) =>
          st.batch_error = "\{(r.label)()}: no readback frame delivered"
        (Err(e), _) => st.batch_error = e
      }
    }
    None =>
      st.batch_error = if st.backend == @UiGpu.GPU_BACKEND_NATIVE {
        ""
      } else {
        "no \"\{st.backend}\" batch renderer installed"
      }
  }
  guard @UiCanvas.draw_batch_decode(hdb1) is Some(cmds) else {
    return Err("present_batch: not an HDB1 draw batch")
  }
  let t0 = gtk_gpu_now_ms()
  let img = gtk_gpu_cairo_frame(cmds, px_w, px_h, scale)
  st.renderer_label = "Cairo"
  st.batch_presents += 1
  st.last_batch_ops = cmds.length()
  gtk_gpu_show(st, img, px_w, px_h, gtk_gpu_now_ms() - t0)
  Ok(cmds.length())
}

///|
fn gtk_gpu_present_rgba(st : GtkGpuState, bs : Bytes) -> Result[Unit, String] {
  let (w, h) = st.size()
  if w <= 0.0 || h <= 0.0 {
    return Err("gpu surface has zero dimensions")
  }
  let (pw, ph) = @UiGpu.gpu_pixel_size(w, h, st.scale())
  if bs.length() < pw * ph * 4 {
    return Err(
      "present_rgba expects \{pw}x\{ph} RGBA8 (\{pw * ph * 4} bytes), got \{bs.length()}",
    )
  }
  let t0 = gtk_gpu_now_ms()
  st.batch = None
  let img = @Cairo.Surface::from_rgba8(bs, pw, ph, premultiplied=true)
  st.rgba_presents += 1
  gtk_gpu_show(st, img, pw, ph, gtk_gpu_now_ms() - t0)
  Ok(())
}

///|
/// The shown frame as premultiplied RGBA8 (rows top to bottom).
fn gtk_gpu_readback(st : GtkGpuState) -> (Int32, Int32, Bytes)? {
  guard st.frame is Some(img) else { return None }
  let w = st.frame_w
  let h = st.frame_h
  let data = img.data_bytes()
  let stride = img.stride()
  if w <= 0 || h <= 0 || data.length() < stride * h {
    return None
  }
  let out = Bytes::makei(w * h * 4, fn(i) {
    let px = i / 4
    let c = i % 4
    let off = px / w * stride + px % w * 4
    // Cairo ARGB32 is BGRA in memory (little endian).
    match c {
      0 => data[off + 2]
      1 => data[off + 1]
      2 => data[off]
      _ => data[off + 3]
    }
  })
  Some((w, h, out))
}

///|
/// Live GTK `ui:custom:gpu` views managed by `register_gpu_view`.
pub struct GtkGpuRegistry {
  priv states : Map[Int32, GtkGpuState]
  priv cbs : GtkGpuCallbacks
}

///|
pub fn GtkGpuRegistry::node_count(self : GtkGpuRegistry) -> Int32 {
  self.states.length()
}

///|
/// Cairo always draws, so a GTK gpu view always has a device.
pub fn GtkGpuRegistry::has_device(_self : GtkGpuRegistry) -> Bool {
  true
}

///|
/// Frame size `(pixel_width, pixel_height, scale)` of a node.
pub fn GtkGpuRegistry::surface_size_of(
  self : GtkGpuRegistry,
  host_node_id : Int32,
) -> (Int32, Int32, Double)? {
  match self.states.get(host_node_id) {
    Some(st) if st.px_w > 0 => Some((st.px_w, st.px_h, st.scale()))
    _ => None
  }
}

///|
/// Frames shown on a node (batches and RGBA uploads).
pub fn GtkGpuRegistry::presents_of(
  self : GtkGpuRegistry,
  host_node_id : Int32,
) -> Int64 {
  match self.states.get(host_node_id) {
    Some(st) => st.presents
    None => 0L
  }
}

///|
/// CPU time of the last present in ms: Cairo rasterization, or the WebGPU
/// renderer's encode + submit + readback plus the Cairo upload.
pub fn GtkGpuRegistry::last_present_ms_of(
  self : GtkGpuRegistry,
  host_node_id : Int32,
) -> Double {
  match self.states.get(host_node_id) {
    Some(st) => st.last_ms
    None => 0.0
  }
}

///|
/// Renderer that drew a node's last batch (`"Cairo"`, `"WebGPU (Vulkan)"`).
pub fn GtkGpuRegistry::renderer_of(
  self : GtkGpuRegistry,
  host_node_id : Int32,
) -> String? {
  match self.states.get(host_node_id) {
    Some(st) => Some(st.renderer_label)
    None => None
  }
}

///|
/// Why the selected renderer last fell back to Cairo (`""` when it did
/// not).
pub fn GtkGpuRegistry::renderer_error_of(
  self : GtkGpuRegistry,
  host_node_id : Int32,
) -> String {
  match self.states.get(host_node_id) {
    Some(st) => st.batch_error
    None => ""
  }
}

///|
/// Select a node's renderer (`"native"` = Cairo, `"webgpu"` = the
/// installed WebGPU batch renderer); same as the `backend` prop.
pub fn GtkGpuRegistry::set_backend(
  self : GtkGpuRegistry,
  host_node_id : Int32,
  backend : String,
) -> Unit {
  match self.states.get(host_node_id) {
    Some(st) => st.backend = @UiGpu.normalize_gpu_backend(backend)
    None => ()
  }
}

///|
/// Render an `"HDB1"` draw batch (DIP coordinates) and show it. Returns
/// the command count.
pub fn GtkGpuRegistry::present_batch(
  self : GtkGpuRegistry,
  host_node_id : Int32,
  hdb1 : Bytes,
) -> Result[Int32, String] {
  match self.states.get(host_node_id) {
    Some(st) => gtk_gpu_present_batch(st, hdb1)
    None => Err("gpu node not found: \{host_node_id}")
  }
}

///|
/// The shown frame of a node as `(width, height, premultiplied RGBA8)`.
pub fn GtkGpuRegistry::readback_rgba(
  self : GtkGpuRegistry,
  host_node_id : Int32,
) -> (Int32, Int32, Bytes)? {
  match self.states.get(host_node_id) {
    Some(st) => gtk_gpu_readback(st)
    None => None
  }
}

///|
/// Install or replace surface lifecycle callbacks after registration.
pub fn GtkGpuRegistry::set_surface_callbacks(
  self : GtkGpuRegistry,
  on_ready? : (GtkGpuSurfaceEvent) -> Unit,
  on_resize? : (GtkGpuSurfaceEvent) -> Unit,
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
/// Register the GTK 4 gpu surface plugin (`ui:custom:gpu`) on `session`
/// backed by `surface`.
pub fn register_gpu_view(
  surface : GtkSurface,
  session : @UiHost.UiHostSession[Int32],
  on_surface_ready? : (GtkGpuSurfaceEvent) -> Unit,
  on_surface_resize? : (GtkGpuSurfaceEvent) -> Unit,
  on_surface_destroy? : (Int32, Int32) -> Unit,
) -> GtkGpuRegistry {
  let states : Map[Int32, GtkGpuState] = Map([])
  let cbs : GtkGpuCallbacks = {
    on_ready: on_surface_ready,
    on_resize: on_surface_resize,
    on_destroy: on_surface_destroy,
  }
  let registry : GtkGpuRegistry = { states, cbs, }
  let release = fn(st : GtkGpuState) {
    match @UiGpu.gpu_batch_renderer_for(@UiGpu.GPU_BACKEND_WEBGPU) {
      Some(r) => (r.release)(st.id)
      None => ()
    }
    @UiGpu.set_gpu_readback_sink(st.id, None)
    st.area.set_draw_func(None)
    st.emit = None
    st.frame = None
  }
  session.define_view(
    @UiGpu.GPU_VIEW_NAME,
    @UiHostCore.HostCustomViewSpec::make(
      create=fn() {
        let area = @Gtk.DrawingArea::new()
        let id = surface.register_widget(area.as_gtk_widget())
        let st : GtkGpuState = {
          id,
          area,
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
          px_w: 0,
          px_h: 0,
          backend: @UiGpu.default_gpu_backend(),
          frame: None,
          frame_w: 0,
          frame_h: 0,
          batch: None,
          renderer_label: "Cairo",
          batch_error: "",
          presents: 0L,
          batch_presents: 0,
          rgba_presents: 0,
          last_batch_ops: 0,
          last_ms: 0.0,
          total_ms: 0.0,
          draws: 0,
          emit: None,
        }
        area.set_draw_func(
          Some(fn(_a, cr, w, h) { gtk_gpu_draw(st, cr, w, h) }),
        )
        states[id] = st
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
          CustomProp("rgba", Bytes(bs)) => ignore(gtk_gpu_present_rgba(st, bs))
          CustomProp("batch", Bytes(bs)) =>
            ignore(gtk_gpu_present_batch(st, bs))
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
          "rgba" | "batch" => {
            st.batch = None
            st.frame = None
            st.area.queue_draw()
          }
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
            let scale = st.scale()
            let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
            Ok(
              Str(
                @UiGpu.gpu_surface_info_json(
                  "gtk-cairo",
                  st.id,
                  w,
                  h,
                  px_w,
                  px_h,
                  scale,
                  st.format,
                  true,
                  st.handle,
                  st.resizes,
                  renderer=st.renderer_label,
                ),
              ),
            )
          }
          ("configure", Str(fmt_str)) => {
            let fmt = @UiGpu.parse_gpu_pixel_format(fmt_str)
            st.format = fmt
            gtk_gpu_sync(st, cbs)
            Ok(Str(@UiGpu.gpu_pixel_format_name(fmt)))
          }
          ("present_rgba", Bytes(bs)) =>
            match gtk_gpu_present_rgba(st, bs) {
              Ok(_) => Ok(Bool(true))
              Err(e) => Err(e)
            }
          ("present_batch", Bytes(bs)) =>
            match gtk_gpu_present_batch(st, bs) {
              Ok(n) => Ok(Num(n.to_double()))
              Err(e) => Err(e)
            }
          ("readback_rgba", _) =>
            match gtk_gpu_readback(st) {
              Some((_, _, px)) => Ok(Bytes(px))
              None => Err("gpu surface has no frame")
            }
          ("stats", _) => Ok(Str(gtk_gpu_stats_json(st)))
          ("set_backend", Str(s)) => {
            st.backend = @UiGpu.normalize_gpu_backend(s)
            Ok(Str(st.backend))
          }
          ("clear", _) => {
            st.handle = -1
            st.batch = None
            st.frame = None
            st.area.queue_draw()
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
            release(st)
            states.remove(id)
          }
          None => ()
        }
      },
      should_recycle=fn(_id) { false },
    ),
  )
  ignore(
    session.add_after_flush_hook(fn() {
      for _, st in states {
        if st.dirty {
          gtk_gpu_sync(st, cbs)
        }
      }
    }),
  )
  session.register_op_namespace(@UiGpu.GPU_OP_PREFIX, fn(name, _target, _arg) {
    match name {
      "gpu:info" =>
        Ok(Str(@UiGpu.gpu_plugin_info_json("gtk-cairo", states.length(), true)))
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
        release(st)
      }
      states.clear()
    }),
  )
  registry
}
