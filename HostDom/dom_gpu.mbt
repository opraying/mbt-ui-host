///|
/// Browser DOM `<canvas data-gpu-surface="true">` GPU Surface plugin (`ui:custom:gpu`)
/// and unified `register_default_plugins` bundle for `HostDom`.

///|
extern "js" fn dom_gpu_dpr_js() -> Double =
  #|() => (typeof globalThis.devicePixelRatio === "number" && globalThis.devicePixelRatio > 0 ? globalThis.devicePixelRatio : 1.0)

///|
extern "js" fn dom_gpu_sync_canvas_js(
  el : @JsRuntime.Any,
  px_w : Int32,
  px_h : Int32,
  fmt : String,
) -> Unit =
  #|(el, px_w, px_h, fmt) => {
  #|  if (!el) return;
  #|  if (el.width !== px_w) el.width = px_w;
  #|  if (el.height !== px_h) el.height = px_h;
  #|  if (typeof el.setAttribute === "function") {
  #|    el.setAttribute("data-gpu-surface", "true");
  #|    el.setAttribute("data-gpu-format", fmt);
  #|  }
  #|}

///|
extern "js" fn dom_gpu_has_webgpu_js() -> Bool =
  #|() => Boolean(typeof navigator !== "undefined" && navigator && navigator.gpu)

///|
extern "js" fn dom_gpu_present_rgba_js(
  el : @JsRuntime.Any,
  pw : Int32,
  ph : Int32,
  bytes : Bytes,
) -> Bool =
  #|(el, pw, ph, bytes) => {
  #|  if (!el || typeof el.getContext !== "function" || el.__uhCtx === "webgpu") return false;
  #|  const ctx = el.getContext("2d");
  #|  if (!ctx || typeof ctx.putImageData !== "function" || typeof ImageData !== "function") return false;
  #|  el.__uhCtx = "2d";
  #|  const arr = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  #|  ctx.putImageData(new ImageData(new Uint8ClampedArray(arr.subarray(0, pw * ph * 4)), pw, ph), 0, 0);
  #|  return true;
  #|}

///|
/// CSS box of `el` in DIPs (`[w, h]`): the size of a view the browser lays
/// out (flex grow) when UiHost gave it no frame and no width / height prop.
extern "js" fn dom_gpu_css_size_js(el : @JsRuntime.Any) -> @JsRuntime.Any =
  #|(el) => {
  #|  if (!el || typeof el.getBoundingClientRect !== "function") return [0, 0];
  #|  const r = el.getBoundingClientRect();
  #|  return [r.width || 0, r.height || 0];
  #|}

///|
extern "js" fn dom_gpu_num_at_js(arr : @JsRuntime.Any, i : Int32) -> Double =
  #|(arr, i) => (arr && +arr[i]) || 0

///|
/// Re-run `cb` whenever the browser resizes `el` (`ResizeObserver`); returns
/// the disconnect function.
extern "js" fn dom_gpu_observe_resize_js(
  el : @JsRuntime.Any,
  cb : () -> Unit,
) -> () -> Unit =
  #|(el, cb) => {
  #|  if (!el || typeof ResizeObserver !== "function") return () => {};
  #|  let last = "";
  #|  const obs = new ResizeObserver((entries) => {
  #|    const r = entries && entries[0] && entries[0].contentRect;
  #|    const k = r ? (Math.round(r.width) + "x" + Math.round(r.height)) : "";
  #|    if (k === last) return;
  #|    last = k;
  #|    cb();
  #|  });
  #|  obs.observe(el);
  #|  return () => obs.disconnect();
  #|}

///|
/// Logical size of a gpu view: its UiHost frame, else its width / height
/// props, else (CSS-laid-out views) the element's CSS box.
fn dom_gpu_size(st : DomGpuState) -> (Double, Double) {
  let (w, h) = @UiGpu.gpu_effective_size(
    st.layout_w,
    st.layout_h,
    st.prop_w,
    st.prop_h,
  )
  if w > 0.0 && h > 0.0 {
    return (w, h)
  }
  let css = dom_gpu_css_size_js(st.el.as_any())
  let cw = dom_gpu_num_at_js(css, 0)
  let ch = dom_gpu_num_at_js(css, 1)
  (if w > 0.0 { w } else { cw }, if h > 0.0 { h } else { ch })
}

///|
/// Snapshot emitted when a DOM `ui:custom:gpu` `<canvas>` becomes ready or resizes.
pub(all) struct DomGpuSurfaceEvent {
  host_node_id : Int32
  handle : Int32
  element : @Dom.Element
  width : Double
  height : Double
  pixel_width : Int32
  pixel_height : Int32
  scale : Double
  format : @UiGpu.GpuPixelFormat
}

///|
priv struct DomGpuCallbacks {
  on_ready : ((DomGpuSurfaceEvent) -> Unit)?
  on_resize : ((DomGpuSurfaceEvent) -> Unit)?
  on_destroy : ((Int32, Int32) -> Unit)?
}

///|
priv struct DomGpuState {
  id : Int32
  el : @Dom.Element
  key : Int32
  mut backend : String
  mut batch : Bytes?
  stats : DomBatchStats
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
  mut unobserve : () -> Unit
}

///|
fn dom_gpu_scale(st : DomGpuState) -> Double {
  if st.scale_override > 0.0 {
    st.scale_override
  } else {
    dom_gpu_dpr_js()
  }
}

///|
fn dom_gpu_sync(
  st : DomGpuState,
  cbs : DomGpuCallbacks,
  emit_events : Bool,
) -> Unit {
  let (w, h) = dom_gpu_size(st)
  st.dirty = false
  if w <= 0.0 || h <= 0.0 {
    return
  }
  let scale = dom_gpu_scale(st)
  let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
  dom_gpu_sync_canvas_js(
    st.el.as_any(),
    px_w,
    px_h,
    @UiGpu.gpu_pixel_format_name(st.format),
  )
  let was_first = !st.ready_emitted
  let changed = px_w != st.last_px_w || px_h != st.last_px_h
  if changed {
    st.last_px_w = px_w
    st.last_px_h = px_h
    st.resizes += 1
  }
  st.ready_emitted = true
  let surf_ev : DomGpuSurfaceEvent = {
    host_node_id: st.id,
    handle: st.handle,
    element: st.el,
    width: w,
    height: h,
    pixel_width: px_w,
    pixel_height: px_h,
    scale,
    format: st.format,
  }
  if was_first {
    match cbs.on_ready {
      Some(cb) => cb(surf_ev)
      None => ()
    }
  }
  if changed {
    match cbs.on_resize {
      Some(cb) => cb(surf_ev)
      None => ()
    }
  }
  if emit_events {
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
  match st.batch {
    Some(b) => ignore(dom_gpu_present_batch(st, b))
    None => ()
  }
}

///|
/// Draw `hdb1` on the gpu view with the renderer its `backend` selects.
fn dom_gpu_present_batch(
  st : DomGpuState,
  hdb1 : Bytes,
) -> Result[@UiGpu.GpuBatchFrame, String] {
  let (w, h) = dom_gpu_size(st)
  dom_present_hdb1(
    st.el,
    st.key,
    st.id,
    st.backend,
    w,
    h,
    dom_gpu_scale(st),
    hdb1,
    st.stats,
  )
}

///|
/// Register the HTML5 `<canvas data-gpu-surface="true">` GPU Surface plugin
/// (`ui:custom:gpu`) on `session` backed by `surface`.
pub fn register_gpu_view(
  surface : DomNativeSurface,
  session : @UiHost.UiHostSession[Int32],
  on_surface_ready? : (DomGpuSurfaceEvent) -> Unit,
  on_surface_resize? : (DomGpuSurfaceEvent) -> Unit,
  on_surface_destroy? : (Int32, Int32) -> Unit,
) -> Unit {
  let states : Map[Int32, DomGpuState] = Map([])
  let cbs : DomGpuCallbacks = {
    on_ready: on_surface_ready,
    on_resize: on_surface_resize,
    on_destroy: on_surface_destroy,
  }
  session.define_view(
    @UiGpu.GPU_VIEW_NAME,
    @UiHostCore.HostCustomViewSpec::make(
      create=fn() {
        let el = create_el_or_abort(surface.doc, "canvas")
        let id = surface.register_view(el)
        dom_gpu_sync_canvas_js(el.as_any(), 0, 0, "bgra8unorm")
        states[id] = {
          id,
          el,
          key: dom_canvas_register_key(el),
          backend: @UiGpu.default_gpu_backend(),
          batch: None,
          stats: DomBatchStats::new(),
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
          unobserve: fn() {  },
        }
        match states.get(id) {
          Some(st) =>
            st.unobserve = dom_gpu_observe_resize_js(el.as_any(), fn() {
              st.dirty = true
              dom_gpu_sync(st, cbs, true)
            })
          None => ()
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
          CustomProp("format", Str(s)) => {
            st.format = @UiGpu.parse_gpu_pixel_format(s)
            st.dirty = true
          }
          CustomProp("backend", Str(s)) => {
            let b = @UiGpu.normalize_gpu_backend(s)
            if b != st.backend {
              dom_canvas_release_renderer(st.id, st.backend)
              st.backend = b
              if st.batch is Some(_) {
                st.dirty = true
              }
            }
          }
          CustomProp("batch", Bytes(bs)) => {
            st.batch = Some(bs)
            ignore(dom_gpu_present_batch(st, bs))
          }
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
          "format" => {
            st.format = Bgra8Unorm
            st.dirty = true
          }
          "backend" => {
            dom_canvas_release_renderer(st.id, st.backend)
            st.backend = @UiGpu.default_gpu_backend()
          }
          "batch" => st.batch = None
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
            let (w, h) = dom_gpu_size(st)
            let scale = dom_gpu_scale(st)
            let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
            Ok(
              Str(
                @UiGpu.gpu_surface_info_json(
                  "dom-webgpu",
                  st.id,
                  w,
                  h,
                  px_w,
                  px_h,
                  scale,
                  st.format,
                  dom_gpu_has_webgpu_js(),
                  st.handle,
                  st.resizes,
                ),
              ),
            )
          }
          ("configure", Str(fmt_str)) => {
            let fmt = @UiGpu.parse_gpu_pixel_format(fmt_str)
            st.format = fmt
            let (w, h) = dom_gpu_size(st)
            let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, dom_gpu_scale(st))
            dom_gpu_sync_canvas_js(
              st.el.as_any(),
              px_w,
              px_h,
              @UiGpu.gpu_pixel_format_name(fmt),
            )
            Ok(Str(@UiGpu.gpu_pixel_format_name(fmt)))
          }
          ("present_rgba", Bytes(bs)) => {
            let (w, h) = dom_gpu_size(st)
            let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, dom_gpu_scale(st))
            if px_w <= 0 || px_h <= 0 {
              return Err("gpu surface has zero dimensions")
            }
            if dom_gpu_present_rgba_js(st.el.as_any(), px_w, px_h, bs) {
              Ok(Bool(true))
            } else {
              Err("DOM 2D image upload unavailable for gpu present_rgba")
            }
          }
          ("clear", _) => {
            st.handle = -1
            st.batch = None
            dom_canvas_clear_js(st.el.as_any())
            Ok(Bool(true))
          }
          ("present_batch", Bytes(bs)) => {
            st.batch = Some(bs)
            match dom_gpu_present_batch(st, bs) {
              Ok(frame) => Ok(Num(frame.ops.to_double()))
              Err(e) => Err(e)
            }
          }
          ("set_backend", Str(s)) => {
            let b = @UiGpu.normalize_gpu_backend(s)
            if b != st.backend {
              dom_canvas_release_renderer(st.id, st.backend)
              st.backend = b
            }
            Ok(Str(st.backend))
          }
          ("stats", _) =>
            Ok(
              Str(
                @UiGpu.gpu_batch_stats_json(
                  st.stats.renderer_label,
                  st.backend,
                  st.stats.frames,
                  st.stats.last_ms,
                  st.stats.error,
                ),
              ),
            )
          ("readback_rgba", _) =>
            match dom_canvas_snapshot_rgba(st.el) {
              Some((bs, _, _)) => Ok(Bytes(bs))
              None => Err("gpu surface readback unavailable")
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
            (st.unobserve)()
            dom_canvas_release_renderer(st.id, st.backend)
            dom_canvas_unregister_key(st.key)
            dom_canvas_clear_js(st.el.as_any())
            states.remove(id)
          }
          None => ()
        }
      },
    ),
  )
  ignore(
    session.add_after_flush_hook(fn() {
      for _, st in states {
        if st.dirty {
          dom_gpu_sync(st, cbs, true)
        }
      }
    }),
  )
  session.register_op_namespace(@UiGpu.GPU_OP_PREFIX, fn(name, _t, _arg) {
    match name {
      "gpu:info" =>
        Ok(
          Str(
            @UiGpu.gpu_plugin_info_json(
              "dom-webgpu",
              states.length(),
              dom_gpu_has_webgpu_js(),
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
        (st.unobserve)()
        dom_canvas_release_renderer(st.id, st.backend)
        dom_canvas_unregister_key(st.key)
        dom_canvas_clear_js(st.el.as_any())
        st.emit = None
      }
      states.clear()
    }),
  )
}

///|
/// Default DOM horizontal plugin bundle (`ui:custom:canvas`, `ui:custom:gpu`,
/// `ui:custom:webview`, `ui:custom:video`).
pub fn register_default_plugins(
  surface : DomNativeSurface,
  session : @UiHost.UiHostSession[Int32],
) -> Unit {
  register_canvas_view(surface, session)
  register_gpu_view(surface, session)
  register_webview_view(surface, session)
  register_video_view(surface, session)
}
