///|
/// Android GPU surface plugin (`ui:custom:gpu`): each node is a
/// `SurfaceView` (translucent, media-overlay z-order so transparent pixels
/// show the views behind it) whose surface is sized by layout in physical
/// pixels. Same protocol as the AppKit, WinUI 3 and DOM plugins:
/// `surface_info`, `configure`, `present_batch` (an `"HDB1"` draw batch,
/// DIPs), `present_rgba` (premultiplied RGBA8 at the surface size), `clear`,
/// `stats`, `set_backend`, `ready` / `resize` events and the
/// `on_surface_ready` / `on_surface_resize` / `on_surface_destroy`
/// callbacks. The `"native"` backend draws a batch on the surface's
/// hardware canvas (`lockHardwareCanvas`, rendered by HWUI on the GPU);
/// `"webgpu"` hands it with the surface's `ANativeWindow` to the installed
/// `@UiGpu.GpuBatchRenderer` (wgpu on Vulkan) and falls back to the
/// hardware canvas without one. A surface that a renderer has connected to
/// stays with it until the renderer releases the node. Frames sent before
/// the surface exists are drawn when it is created.

///|
/// Snapshot passed to the surface callbacks when a `ui:custom:gpu`
/// surface becomes ready or resizes.
pub(all) struct AndroidGpuSurfaceEvent {
  host_node_id : Int32
  handle : Int32
  width : Double
  height : Double
  pixel_width : Int32
  pixel_height : Int32
  scale : Double
  format : @UiGpu.GpuPixelFormat
  /// `ANativeWindow*` of the surface (`0` when it could not be acquired)
  native_window : UInt64
}

///|
priv struct AndroidGpuCallbacks {
  on_ready : ((AndroidGpuSurfaceEvent) -> Unit)?
  on_resize : ((AndroidGpuSurfaceEvent) -> Unit)?
  on_destroy : ((Int32, Int32) -> Unit)?
}

///|
priv enum AndroidGpuFrame {
  NoFrame
  Batch(Bytes)
  Rgba(Bytes)
}

///|
priv struct AndroidGpuState {
  id : Int32
  holder : @AndroidView.SurfaceHolder?
  mut callback : @AndroidView.SurfaceHolder_Callback?
  mut density : Double
  mut surface_ok : Bool
  mut window : UInt64
  mut px_w : Int32
  mut px_h : Int32
  mut format : @UiGpu.GpuPixelFormat
  mut handle : Int32
  mut prop_w : Double
  mut prop_h : Double
  mut layout_w : Double
  mut layout_h : Double
  mut scale_override : Double
  mut ready_emitted : Bool
  mut resizes : Int32
  mut presents : Int32
  mut batch_presents : Int32
  mut rgba_presents : Int32
  mut last_batch_ops : Int32
  mut last_ms : Double
  mut total_ms : Double
  mut last_error : String
  mut frame : AndroidGpuFrame
  /// `backend` prop (`"native"` | `"webgpu"`)
  mut backend : String
  /// Renderer that drew the last frame
  mut renderer : String
  /// Name of the batch renderer connected to the surface (`""` = none)
  mut external : String
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
}

///|
const ANDROID_GPU_NATIVE_LABEL : String = "Android Canvas (HWUI)"

///|
fn android_gpu_now_ms() -> Double {
  @AndroidOs.SystemClock::elapsed_realtime_nanos().to_double() / 1.0e6
}

///|
fn AndroidGpuState::size(self : AndroidGpuState) -> (Double, Double) {
  @UiGpu.gpu_effective_size(
    self.layout_w,
    self.layout_h,
    self.prop_w,
    self.prop_h,
  )
}

///|
fn AndroidGpuState::scale(self : AndroidGpuState) -> Double {
  if self.scale_override > 0.0 {
    self.scale_override
  } else {
    sanitize_density(self.density)
  }
}

///|
fn AndroidGpuState::event(self : AndroidGpuState) -> AndroidGpuSurfaceEvent {
  let (w, h) = self.size()
  {
    host_node_id: self.id,
    handle: self.handle,
    width: w,
    height: h,
    pixel_width: self.px_w,
    pixel_height: self.px_h,
    scale: self.scale(),
    format: self.format,
    native_window: self.window,
  }
}

///|
/// Drop the batch renderer's hold on the surface (it disconnects from the
/// `ANativeWindow`, so the hardware canvas can lock it again).
fn AndroidGpuState::release_external(self : AndroidGpuState) -> Unit {
  if self.external == "" {
    return
  }
  match @UiGpu.gpu_batch_renderer_for(self.external) {
    Some(r) => (r.release)(self.id)
    None => ()
  }
  self.external = ""
}

///|
fn AndroidGpuState::release_window(self : AndroidGpuState) -> Unit {
  self.release_external()
  if self.window != 0UL {
    @JniRuntime.native_window_release(self.window)
    self.window = 0UL
  }
}

///|
/// Run `draw` on the surface's hardware canvas (cleared to transparent),
/// then post it.
fn AndroidGpuState::draw_native(
  self : AndroidGpuState,
  draw : (@AndroidGraphics.Canvas) -> Int32,
) -> Result[Int32, String] {
  guard self.holder is Some(holder) else { return Err("no surface holder") }
  guard holder.lock_hardware_canvas() is Some(canvas) else {
    return Err("lockHardwareCanvas failed")
  }
  canvas.draw_color_blend_mode(0, @AndroidGraphics.BlendMode::get_clear()) catch {
    _ => ()
  }
  let n = draw(canvas)
  holder.unlock_canvas_and_post(canvas)
  Ok(n)
}

///|
/// Draw the pending frame now if the surface exists.
fn AndroidGpuState::present(self : AndroidGpuState) -> Result[Int32, String] {
  if !self.surface_ok || self.px_w <= 0 || self.px_h <= 0 {
    return Ok(0)
  }
  let t0 = android_gpu_now_ms()
  let res = match self.frame {
    NoFrame => self.draw_native(fn(_c) { 0 })
    Batch(hdb1) => {
      let ext = match @UiGpu.gpu_batch_renderer_for(self.backend) {
        Some(r) if self.window != 0UL => Some(r)
        _ => None
      }
      match ext {
        Some(r) => {
          if self.external != "" && self.external != r.name {
            self.release_external()
          }
          self.external = r.name
          match
            (r.present)(
              self.id,
              AndroidNativeWindow(self.window),
              self.px_w,
              self.px_h,
              self.scale(),
              hdb1,
            ) {
            Ok(frame) => {
              self.renderer = (r.label)()
              self.batch_presents += 1
              self.last_batch_ops = frame.ops
              Ok(frame.ops)
            }
            Err(e) => Err(e)
          }
        }
        None => {
          self.release_external()
          guard @UiCanvas.draw_batch_decode(hdb1) is Some(cmds) else {
            return Err("present_batch: not an HDB1 draw batch")
          }
          let s = self.scale()
          let r = self.draw_native(fn(canvas) {
            ignore(canvas.save())
            canvas.scale(Float::from_double(s), Float::from_double(s))
            let n = replay_hdb1_on_android(canvas, cmds)
            canvas.restore()
            n
          })
          if r is Ok(n) {
            self.renderer = ANDROID_GPU_NATIVE_LABEL
            self.batch_presents += 1
            self.last_batch_ops = n
          }
          r
        }
      }
    }
    Rgba(pix) => {
      self.release_external()
      let pw = self.px_w
      let ph = self.px_h
      if pix.length() < pw * ph * 4 {
        return Err(
          "present_rgba expects \{pw}x\{ph} RGBA8 (\{pw * ph * 4} bytes), got \{pix.length()}",
        )
      }
      guard android_canvas_bitmap(pix, pw, ph, true) is Some(bmp) else {
        return Err("present_rgba: bitmap allocation failed")
      }
      let r = self.draw_native(fn(canvas) {
        android_canvas_draw_bitmap(
          canvas,
          bmp,
          0.0,
          0.0,
          pw.to_double(),
          ph.to_double(),
          1.0,
        )
        1
      })
      bmp.recycle()
      if r is Ok(_) {
        self.renderer = ANDROID_GPU_NATIVE_LABEL
        self.rgba_presents += 1
      }
      r
    }
  }
  match res {
    Ok(_) => {
      let ms = android_gpu_now_ms() - t0
      self.presents += 1
      self.last_ms = ms
      self.total_ms += ms
      self.last_error = ""
    }
    Err(e) => self.last_error = e
  }
  res
}

///|
fn AndroidGpuState::set_frame_and_present(
  self : AndroidGpuState,
  frame : AndroidGpuFrame,
) -> Result[Int32, String] {
  self.frame = frame
  with_jni_frame(fn() { self.present() })
}

///|
/// `surfaceChanged`: record the pixel size, fire `ready` / `resize` and
/// redraw the pending frame.
fn AndroidGpuState::on_surface_changed(
  self : AndroidGpuState,
  cbs : AndroidGpuCallbacks,
  px_w : Int32,
  px_h : Int32,
) -> Unit {
  let changed = px_w != self.px_w || px_h != self.px_h
  self.px_w = px_w
  self.px_h = px_h
  self.surface_ok = true
  if self.window == 0UL {
    match self.holder {
      Some(h) =>
        match h.surface() {
          Some(s) if s.is_valid() =>
            self.window = @JniRuntime.native_window_from_surface(s.as_jobject()) catch {
              _ => 0UL
            }
          _ => ()
        }
      None => ()
    }
  }
  let was_first = !self.ready_emitted
  self.ready_emitted = true
  if changed && !was_first {
    self.resizes += 1
  }
  let ev = self.event()
  if was_first {
    match cbs.on_ready {
      Some(cb) => cb(ev)
      None => ()
    }
  } else if changed {
    match cbs.on_resize {
      Some(cb) => cb(ev)
      None => ()
    }
  }
  match self.emit {
    Some(emit) =>
      if was_first {
        emit(
          Custom("ready", [
            Num(px_w.to_double()),
            Num(px_h.to_double()),
            Num(ev.scale),
          ]),
        )
      } else if changed {
        emit(
          Custom("resize", [
            Num(ev.width),
            Num(ev.height),
            Num(px_w.to_double()),
            Num(px_h.to_double()),
            Num(ev.scale),
          ]),
        )
      }
    None => ()
  }
  ignore(self.present())
}

///|
fn AndroidGpuState::on_surface_destroyed(self : AndroidGpuState) -> Unit {
  self.surface_ok = false
  self.release_window()
}

///|
/// JSON returned by the gpu `stats` command.
fn android_gpu_stats_json(st : AndroidGpuState) -> String {
  let err = @UiGpu.gpu_renderer_json_field(st.last_error).replace(
    old="\"renderer\"",
    new="\"error\"",
  )
  "{\"backend\":\"android-surfaceview\",\{@UiGpu.gpu_renderer_json_field(st.renderer)},\"gpu_backend\":\"\{st.backend}\",\"nodeId\":\{st.id},\"pixelWidth\":\{st.px_w},\"pixelHeight\":\{st.px_h},\"scale\":\{st.scale()},\"presents\":\{st.presents},\"batchPresents\":\{st.batch_presents},\"rgbaPresents\":\{st.rgba_presents},\"lastBatchOps\":\{st.last_batch_ops},\"lastPresentMs\":\{st.last_ms},\"totalPresentMs\":\{st.total_ms},\"hasSurface\":\{st.surface_ok},\"hasNativeWindow\":\{st.window != 0UL},\{err}}"
}

///|
/// The `ui:custom:gpu` host view spec (see the file comment).
fn AndroidSurface::make_android_gpu_spec(
  self : AndroidSurface,
  cbs : AndroidGpuCallbacks,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  let states : Map[Int32, AndroidGpuState] = Map([])
  let free = fn(st : AndroidGpuState) {
    match cbs.on_destroy {
      Some(cb) => cb(st.id, st.handle)
      None => ()
    }
    with_jni_frame(fn() {
      match (st.holder, st.callback) {
        (Some(h), Some(cb)) => h.remove_callback(cb)
        _ => ()
      }
      st.release_window()
    })
    st.callback = None
    st.emit = None
    st.frame = NoFrame
  }
  @UiHostCore.HostCustomViewSpec::make(
    create=fn() {
      with_jni_frame(fn() {
        let sv = @AndroidView.SurfaceView::new(self.activity)
        let holder = sv.holder()
        sv.set_z_order_media_overlay(true)
        match holder {
          Some(h) => h.set_format(@AndroidGraphics.PixelFormat_TRANSLUCENT)
          None => ()
        }
        let id = self.register_view(sv.as_view())
        let st : AndroidGpuState = {
          id,
          holder,
          callback: None,
          density: self.density,
          surface_ok: false,
          window: 0UL,
          px_w: 0,
          px_h: 0,
          format: Bgra8Unorm,
          handle: -1,
          prop_w: 0.0,
          prop_h: 0.0,
          layout_w: 0.0,
          layout_h: 0.0,
          scale_override: 0.0,
          ready_emitted: false,
          resizes: 0,
          presents: 0,
          batch_presents: 0,
          rgba_presents: 0,
          last_batch_ops: 0,
          last_ms: 0.0,
          total_ms: 0.0,
          last_error: "",
          frame: NoFrame,
          backend: @UiGpu.default_gpu_backend(),
          renderer: ANDROID_GPU_NATIVE_LABEL,
          external: "",
          emit: None,
        }
        match holder {
          Some(h) =>
            try {
              let cb = @AndroidView.SurfaceHolder_Callback::implement(
                surface_created=fn(_h) { () },
                surface_changed=fn(_h, _fmt, w, hh) {
                  st.on_surface_changed(cbs, w, hh)
                },
                surface_destroyed=fn(_h) { st.on_surface_destroyed() },
              )
              h.add_callback(cb)
              st.callback = Some(cb)
            } catch {
              e => st.last_error = "SurfaceHolder.Callback: \{e}"
            }
          None => st.last_error = "SurfaceView has no holder"
        }
        states[id] = st
        id
      })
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
        Width(n) | CustomProp("width", Num(n)) => st.prop_w = n
        Height(n) | CustomProp("height", Num(n)) => st.prop_h = n
        CustomProp("scale", Num(n)) => st.scale_override = n
        CustomProp("handle", Num(n)) => st.handle = n.to_int()
        CustomProp("backend", Str(s)) =>
          st.backend = @UiGpu.normalize_gpu_backend(s)
        CustomProp("format", Str(s)) =>
          st.format = @UiGpu.parse_gpu_pixel_format(s)
        CustomProp("rgba", Bytes(bs)) =>
          ignore(st.set_frame_and_present(Rgba(bs)))
        CustomProp("batch", Bytes(bs)) =>
          ignore(st.set_frame_and_present(Batch(bs)))
        _ => ()
      }
    },
    unset_prop=fn(id, key) {
      guard states.get(id) is Some(st) else { return }
      match key {
        "width" => st.prop_w = 0.0
        "height" => st.prop_h = 0.0
        "scale" => st.scale_override = 0.0
        "handle" => st.handle = -1
        "backend" => st.backend = @UiGpu.default_gpu_backend()
        "format" => st.format = Bgra8Unorm
        "rgba" | "batch" => ignore(st.set_frame_and_present(NoFrame))
        _ => ()
      }
    },
    set_frame=fn(id, _x, _y, w, h) {
      guard states.get(id) is Some(st) else { return }
      st.density = self.density
      st.layout_w = w
      st.layout_h = h
    },
    run_command=fn(id, name, arg) {
      guard states.get(id) is Some(st) else {
        return Err("gpu node not found: \{id}")
      }
      match (name, arg) {
        ("surface_info", _) => {
          let (w, h) = st.size()
          let scale = st.scale()
          let (px_w, px_h) = if st.px_w > 0 {
            (st.px_w, st.px_h)
          } else {
            @UiGpu.gpu_pixel_size(w, h, scale)
          }
          Ok(
            Str(
              @UiGpu.gpu_surface_info_json(
                "android-surfaceview",
                st.id,
                w,
                h,
                px_w,
                px_h,
                scale,
                st.format,
                st.surface_ok,
                st.handle,
                st.resizes,
                renderer=st.renderer,
              ),
            ),
          )
        }
        ("configure", Str(fmt_str)) => {
          st.format = @UiGpu.parse_gpu_pixel_format(fmt_str)
          Ok(Str(@UiGpu.gpu_pixel_format_name(st.format)))
        }
        ("present_rgba", Bytes(bs)) =>
          match st.set_frame_and_present(Rgba(bs)) {
            Ok(_) => Ok(Bool(true))
            Err(e) => Err(e)
          }
        ("present_batch", Bytes(bs)) =>
          match st.set_frame_and_present(Batch(bs)) {
            Ok(n) => Ok(Num(n.to_double()))
            Err(e) => Err(e)
          }
        ("stats", _) => Ok(Str(android_gpu_stats_json(st)))
        ("set_backend", Str(s)) => {
          st.backend = @UiGpu.normalize_gpu_backend(s)
          Ok(Str(st.backend))
        }
        ("clear", _) => {
          st.handle = -1
          ignore(
            with_jni_frame(fn() {
              st.release_external()
              st.set_frame_and_present(NoFrame)
            }),
          )
          Ok(Bool(true))
        }
        _ => Err("unknown gpu command: \{name}")
      }
    },
    destroy=fn(id) {
      guard states.get(id) is Some(st) else { return }
      free(st)
      states.remove(id)
    },
    should_recycle=fn(_id) { false },
  )
}

///|
/// Register the `SurfaceView` GPU surface plugin (`ui:custom:gpu`) on
/// `session` with surface lifecycle callbacks (`AndroidSurface::new`
/// already registers one without callbacks; this definition wins).
pub fn register_gpu_view(
  surface : AndroidSurface,
  session : @UiHost.UiHostSession[Int32],
  on_surface_ready? : (AndroidGpuSurfaceEvent) -> Unit,
  on_surface_resize? : (AndroidGpuSurfaceEvent) -> Unit,
  on_surface_destroy? : (Int32, Int32) -> Unit,
) -> Unit {
  let cbs : AndroidGpuCallbacks = {
    on_ready: on_surface_ready,
    on_resize: on_surface_resize,
    on_destroy: on_surface_destroy,
  }
  session.define_view(@UiGpu.GPU_VIEW_NAME, surface.make_android_gpu_spec(cbs))
}
