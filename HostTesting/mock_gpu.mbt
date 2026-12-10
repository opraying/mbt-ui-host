///|
/// Headless in-memory GPU Surface plugin (`ui:custom:gpu`) and default plugin
/// bundle (`register_default_plugins`) for `MockNativeHost` (`native+js`).

///|
priv struct MockGpuState {
  id : Int32
  mut format : @UiGpu.GpuPixelFormat
  mut handle : Int32
  mut prop_w : Double
  mut prop_h : Double
  mut layout_w : Double
  mut layout_h : Double
  mut scale_override : Double
  mut last_px_w : Int32
  mut last_px_h : Int32
  mut dirty : Bool
  mut ready_emitted : Bool
  mut resizes : Int32
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
}

///|
fn mock_gpu_scale(st : MockGpuState) -> Double {
  if st.scale_override > 0.0 {
    st.scale_override
  } else {
    1.0
  }
}

///|
fn mock_gpu_sync(st : MockGpuState, emit_events : Bool) -> Unit {
  let (w, h) = @UiGpu.gpu_effective_size(
    st.layout_w,
    st.layout_h,
    st.prop_w,
    st.prop_h,
  )
  st.dirty = false
  if w <= 0.0 || h <= 0.0 {
    return
  }
  let scale = mock_gpu_scale(st)
  let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
  let changed = px_w != st.last_px_w || px_h != st.last_px_h
  if changed {
    st.last_px_w = px_w
    st.last_px_h = px_h
    st.resizes += 1
  }
  if emit_events {
    match st.emit {
      Some(emit) => {
        if !st.ready_emitted {
          st.ready_emitted = true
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
}

///|
/// Register the headless testing GPU Surface plugin (`ui:custom:gpu`) on
/// `session` backed by `host`.
pub fn register_gpu_view(
  host : MockNativeHost,
  session : @UiHost.UiHostSession[Int32],
) -> Unit {
  let states : Map[Int32, MockGpuState] = Map([])
  session.define_view(
    @UiGpu.GPU_VIEW_NAME,
    @UiHostCore.HostCustomViewSpec::make(
      create=fn() {
        let id = host.alloc_custom_node(@UiGpu.GPU_VIEW_NAME)
        states[id] = {
          id,
          format: Bgra8Unorm,
          handle: -1,
          prop_w: 0.0,
          prop_h: 0.0,
          layout_w: 0.0,
          layout_h: 0.0,
          scale_override: 0.0,
          last_px_w: 0,
          last_px_h: 0,
          dirty: false,
          ready_emitted: false,
          resizes: 0,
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
          CustomProp("format", Str(s)) =>
            st.format = @UiGpu.parse_gpu_pixel_format(s)
          CustomProp("rgba", Bytes(_bs)) => ()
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
          "format" => st.format = Bgra8Unorm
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
            let (w, h) = @UiGpu.gpu_effective_size(
              st.layout_w,
              st.layout_h,
              st.prop_w,
              st.prop_h,
            )
            let scale = mock_gpu_scale(st)
            let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
            Ok(
              Str(
                @UiGpu.gpu_surface_info_json(
                  "testing-gpu",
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
                ),
              ),
            )
          }
          ("configure", Str(fmt_str)) => {
            let fmt = @UiGpu.parse_gpu_pixel_format(fmt_str)
            st.format = fmt
            Ok(Str(@UiGpu.gpu_pixel_format_name(fmt)))
          }
          ("present_rgba", Bytes(_bs)) => Ok(Bool(true))
          ("clear", _) => {
            st.handle = -1
            Ok(Bool(true))
          }
          _ => Err("unknown gpu command: \{name}")
        }
      },
      destroy=fn(id) { states.remove(id) },
    ),
  )
  ignore(
    session.add_after_flush_hook(fn() {
      for _, st in states {
        if st.dirty {
          mock_gpu_sync(st, true)
        }
      }
    }),
  )
  session.register_op_namespace(@UiGpu.GPU_OP_PREFIX, fn(name, _t, _arg) {
    match name {
      "gpu:info" =>
        Ok(
          Str(@UiGpu.gpu_plugin_info_json("testing-gpu", states.length(), true)),
        )
      _ => Err("unknown gpu op: \{name}")
    }
  })
  ignore(
    session.add_dispose_hook(fn() {
      for _, st in states {
        st.emit = None
      }
      states.clear()
    }),
  )
}

///|
/// Default headless testing plugin bundle (`ui:custom:canvas`, `ui:custom:gpu`,
/// `ui:custom:webview`, `ui:custom:video`).
pub fn register_default_plugins(
  host : MockNativeHost,
  session : @UiHost.UiHostSession[Int32],
) -> Unit {
  register_canvas_view(host, session)
  register_gpu_view(host, session)
  register_webview_view(host, session)
  register_video_view(host, session)
}
