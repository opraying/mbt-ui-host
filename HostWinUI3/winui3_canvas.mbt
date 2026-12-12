///|
/// WinUI 3 GPU 2D canvas (`ui:custom:canvas`): a XAML `SwapChainPanel`
/// whose DXGI composition swap chain is drawn with Direct2D / DirectWrite
/// (`winui3_d2d.cpp`). The node's canonical `"HDB1"` batch (`batch` prop
/// or `set_batch` command) is decoded, planned (`plan_d2d_ops`) and
/// replayed on the next composed frame, or its `rgba` pixels are drawn
/// stretched over the view. The swap chain is sized in physical pixels
/// (`dpi_scale`) and follows layout resizes and DPI changes. Same props,
/// commands (`set_batch`, `flush`, `clear`, `stats`) and `rendered`
/// event as the GTK Cairo canvas. Registered by `register_system_views`; a
/// session `define_view("canvas", …)` still wins. When the swap chain panel
/// or the D3D11 device is unavailable the view falls back to the
/// `canvas_placeholder_spec` label.

///|
priv struct WinUI3CanvasState {
  id : Int32
  panel : WinUI3D2dPanel
  /// `backend` prop (`"native"` | `"webgpu"`)
  mut backend : String
  mut batch : Bytes?
  mut rgba : Bytes?
  mut rgba_w : Int32
  mut rgba_h : Int32
  mut prop_w : Double
  mut prop_h : Double
  mut layout_w : Double
  mut layout_h : Double
  mut dirty : Bool
  mut scheduled : Bool
  mut alive : Bool
  mut last_ops : Int32
  mut renders : Int32
  mut last_ms : Double
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
}

///|
fn WinUI3CanvasState::size(self : WinUI3CanvasState) -> (Double, Double) {
  @UiCanvas.canvas_effective_size(
    self.layout_w,
    self.layout_h,
    self.prop_w,
    self.prop_h,
  )
}

///|
/// Ops to draw for the canvas content: the planned batch, the stretched
/// `rgba` image, or nothing. Returns `(ops, command_count)`.
fn winui3_canvas_ops(
  batch : Bytes?,
  rgba : Bytes?,
  rgba_w : Int32,
  rgba_h : Int32,
  w : Double,
  h : Double,
  scale : Double,
) -> (Array[D2dOp], Int32) {
  match batch {
    Some(hdb1) =>
      match @UiCanvas.draw_batch_decode(hdb1) {
        Some(cmds) => (plan_d2d_ops(cmds), cmds.length())
        None => ([], 0)
      }
    None =>
      match rgba {
        Some(pix) => {
          let (pw, ph) = @UiGpu.gpu_pixel_size(w, h, scale)
          let rw = if rgba_w > 0 { rgba_w } else { pw }
          let rh = if rgba_h > 0 { rgba_h } else { ph }
          if rw > 0 && rh > 0 && pix.length() >= rw * rh * 4 {
            ([Bitmap(0.0, 0.0, w, h, rw, rh, pix, true, 1.0)], 1)
          } else {
            ([], 0)
          }
        }
        None => ([], 0)
      }
  }
}

///|
fn WinUI3Surface::render_d2d_canvas(
  self : WinUI3Surface,
  st : WinUI3CanvasState,
) -> Unit {
  st.scheduled = false
  if !st.alive || self.closed {
    return
  }
  let (w, h) = st.size()
  let t0 = c_now_ms()
  let external = match st.batch {
    Some(hdb1) if w > 0.0 && h > 0.0 =>
      st.panel.present_external(st.id, st.backend, w, h, self.scale, hdb1)
    _ => {
      st.panel.release_external(st.id)
      None
    }
  }
  match external {
    Some(frame) => {
      st.last_ms = c_now_ms() - t0
      st.last_ops = frame.ops
      st.renders += 1
      if st.dirty {
        st.dirty = false
        match st.emit {
          Some(emit) =>
            emit(
              Custom("rendered", [Num(frame.ops.to_double()), Num(w), Num(h)]),
            )
          None => ()
        }
      }
      return
    }
    None => ()
  }
  if !st.panel.ensure(w, h, self.scale) {
    return
  }
  let (ops, n) = winui3_canvas_ops(
    st.batch,
    st.rgba,
    st.rgba_w,
    st.rgba_h,
    w,
    h,
    self.scale,
  )
  let hr = st.panel.render_ops(ops)
  st.last_ms = c_now_ms() - t0
  if hr < 0 {
    return
  }
  st.last_ops = n
  st.renders += 1
  if st.dirty {
    st.dirty = false
    match st.emit {
      Some(emit) =>
        emit(Custom("rendered", [Num(n.to_double()), Num(w), Num(h)]))
      None => ()
    }
  }
}

///|
fn WinUI3Surface::invalidate_d2d_canvas(
  self : WinUI3Surface,
  st : WinUI3CanvasState,
) -> Unit {
  st.dirty = true
  if !st.scheduled && st.alive {
    st.scheduled = true
    self.request_frame(fn(_now) { self.render_d2d_canvas(st) })
  }
}

///|
/// The `ui:custom:canvas` host view spec (see the file comment).
fn WinUI3Surface::make_winui3_canvas_spec(
  self : WinUI3Surface,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  let states : Map[Int32, WinUI3CanvasState] = Map([])
  let fallback = @UiCanvas.canvas_placeholder_spec(
    backend="winui3",
    label="Canvas unavailable on WinUI 3",
    create_label=fn(text) {
      let id = self.create_node(Label)
      self.set_prop(id, Text(text))
      id
    },
    destroy_node=fn(id) { self.destroy_node(id) },
  )
  self.scale_listeners.push(fn(_scale) {
    for _, st in states {
      self.invalidate_d2d_canvas(st)
    }
  })
  @UiHostCore.HostCustomViewSpec::make(
    create=fn() {
      guard WinUI3D2dPanel::create() is Some(panel) else {
        return (fallback.create)()
      }
      let id = self.register_native_view(@UiCanvas.CANVAS_VIEW_NAME, panel.raw) catch {
        _ => {
          panel.free()
          return (fallback.create)()
        }
      }
      states[id] = {
        id,
        panel,
        backend: @UiGpu.default_gpu_backend(),
        batch: None,
        rgba: None,
        rgba_w: 0,
        rgba_h: 0,
        prop_w: 0.0,
        prop_h: 0.0,
        layout_w: 0.0,
        layout_h: 0.0,
        dirty: false,
        scheduled: false,
        alive: true,
        last_ops: 0,
        renders: 0,
        last_ms: 0.0,
        emit: None,
      }
      id
    },
    attach=fn(id, emit) {
      match states.get(id) {
        Some(st) => st.emit = Some(emit)
        None => ()
      }
    },
    measure_leaf=fn(id, aw, ah) {
      match states.get(id) {
        Some(st) => (st.prop_w.max(0.0), st.prop_h.max(0.0))
        None => (fallback.measure_leaf)(id, aw, ah)
      }
    },
    set_prop=fn(id, prop) {
      guard states.get(id) is Some(st) else {
        (fallback.set_prop)(id, prop)
        return
      }
      match prop {
        CustomProp("batch", Bytes(bs)) => {
          st.batch = Some(bs)
          st.rgba = None
        }
        CustomProp("rgba", Bytes(bs)) => {
          st.rgba = Some(bs)
          st.batch = None
        }
        CustomProp("rgba_width", Num(n)) => st.rgba_w = n.to_int()
        CustomProp("rgba_height", Num(n)) => st.rgba_h = n.to_int()
        Width(n) | CustomProp("width", Num(n)) => st.prop_w = n
        Height(n) | CustomProp("height", Num(n)) => st.prop_h = n
        CustomProp("clear", Bool(true)) => {
          st.batch = None
          st.rgba = None
        }
        CustomProp("backend", Str(s)) =>
          st.backend = @UiGpu.normalize_gpu_backend(s)
        _ => return
      }
      self.invalidate_d2d_canvas(st)
    },
    unset_prop=fn(id, key) {
      guard states.get(id) is Some(st) else {
        match fallback.unset_prop {
          Some(f) => f(id, key)
          None => ()
        }
        return
      }
      match key {
        "batch" => st.batch = None
        "rgba" => st.rgba = None
        "rgba_width" => st.rgba_w = 0
        "rgba_height" => st.rgba_h = 0
        "width" => st.prop_w = 0.0
        "height" => st.prop_h = 0.0
        "backend" => st.backend = @UiGpu.default_gpu_backend()
        _ => return
      }
      self.invalidate_d2d_canvas(st)
    },
    set_frame=fn(id, x, y, w, h) {
      guard states.get(id) is Some(st) else {
        (fallback.set_frame)(id, x, y, w, h)
        return
      }
      if st.layout_w != w || st.layout_h != h {
        st.layout_w = w
        st.layout_h = h
        self.invalidate_d2d_canvas(st)
      }
    },
    run_command=fn(id, name, arg) {
      guard states.get(id) is Some(st) else {
        match fallback.run_command {
          Some(f) => return f(id, name, arg)
          None => return Err("canvas node not found: \{id}")
        }
      }
      match (name, arg) {
        ("set_batch", Bytes(bs)) => {
          st.batch = Some(bs)
          st.rgba = None
          self.invalidate_d2d_canvas(st)
          let n = match @UiCanvas.draw_batch_decode(bs) {
            Some(cmds) => cmds.length()
            None => 0
          }
          Ok(Num(n.to_double()))
        }
        ("flush", _) => {
          if st.dirty {
            self.render_d2d_canvas(st)
          }
          Ok(Num(st.last_ops.to_double()))
        }
        ("clear", _) => {
          st.batch = None
          st.rgba = None
          st.last_ops = 0
          self.invalidate_d2d_canvas(st)
          Ok(Bool(true))
        }
        ("stats", _) => {
          let (w, h) = st.size()
          let base = @UiCanvas.canvas_stats_json(
            "winui3-d2d",
            w,
            h,
            self.scale,
            st.last_ops,
            st.renders,
          )
          let json = if base.has_suffix("}") {
            let body = base
              .exact_view(start=0, end=base.length() - 1)
              .to_owned()
            "\{body},\{@UiGpu.gpu_renderer_json_field(st.panel.renderer_label)},\"gpu_backend\":\"\{st.backend}\",\"last_ms\":\{st.last_ms}}"
          } else {
            base
          }
          Ok(Str(json))
        }
        ("render_ms", _) => Ok(Num(st.last_ms))
        _ => Err("unknown canvas command: \{name}")
      }
    },
    destroy=fn(id) {
      match states.get(id) {
        Some(st) => {
          st.alive = false
          st.emit = None
          states.remove(id)
          st.panel.release_external(st.id)
          st.panel.free()
          self.destroy_node(id)
        }
        None => (fallback.destroy)(id)
      }
    },
    should_recycle=fn(_id) { false },
  )
}
