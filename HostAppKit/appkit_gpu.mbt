///|
/// AppKit `CAMetalLayer` GPU Surface plugin (`ui:custom:gpu`) built on top of
/// `UiHostSession` extensibility with zero changes to `UiHost` or bridges.

///|
fn to_mtl_pixel_format(fmt : @UiGpu.GpuPixelFormat) -> @Metal.MTLPixelFormat {
  match fmt {
    Bgra8Unorm => @Metal.MTLPixelFormat::bgra8_unorm()
    Bgra8UnormSrgb => @Metal.MTLPixelFormat::bgra8_unorms_rgb()
    Rgba8Unorm => @Metal.MTLPixelFormat::rgba8_unorm()
    Rgba8UnormSrgb => @Metal.MTLPixelFormat::rgba8_unorms_rgb()
  }
}

///|
/// Snapshot emitted when an AppKit `ui:custom:gpu` `CAMetalLayer` becomes ready or resizes.
pub(all) struct AppKitGpuSurfaceEvent {
  host_node_id : Int32
  handle : Int32
  metal_layer : @QuartzCore.CAMetalLayer
  width : Double
  height : Double
  pixel_width : Int32
  pixel_height : Int32
  scale : Double
  format : @UiGpu.GpuPixelFormat
}

///|
priv struct AppKitGpuCallbacks {
  mut on_ready : ((AppKitGpuSurfaceEvent) -> Unit)?
  mut on_resize : ((AppKitGpuSurfaceEvent) -> Unit)?
  mut on_destroy : ((Int32, Int32) -> Unit)?
}

///|
priv struct AppKitGpuState {
  id : Int32
  view : @AppKit.NSView
  metal_layer : @QuartzCore.CAMetalLayer
  size_cache : @QuartzCore.DrawableSizeCache
  has_device : Bool
  mut format : @UiGpu.GpuPixelFormat
  mut contents_gravity : String
  mut iosurface_id : UInt32
  mut handle : Int32
  mut prop_w : Double
  mut prop_h : Double
  mut layout_w : Double
  mut layout_h : Double
  mut scale_override : Double
  mut dirty : Bool
  mut ready_emitted : Bool
  mut resizes : Int32
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
  /// `backend` prop (`"native"` | `"webgpu"`)
  mut backend : String
  /// The layer is currently owned by an installed batch renderer
  mut batch_live : Bool
  /// Dedicated presentation layer of the installed batch renderer
  mut batch_layer : @QuartzCore.CAMetalLayer?
  mut renderer_label : String
  mut batch_frames : Int32
  mut batch_ms : Double
  mut batch_error : String
}

///|
fn appkit_gpu_layer_ptr(layer : @QuartzCore.CAMetalLayer) -> UInt64 {
  let cf = @Objc2Runtime.bridge_to_cf(layer)
  @Objc2Runtime.ptr_addr(cf.as_cftype().as_ptr()).reinterpret_as_uint64()
}

///|
fn appkit_now_ms() -> Double {
  @Foundation.NSProcessInfo::process_info().system_uptime() * 1000.0
}

///|
/// Hand the layer back from an installed batch renderer (backend switched to
/// native, or the view is going away).
fn appkit_gpu_release_batch(st : AppKitGpuState) -> Unit {
  if st.batch_live {
    st.batch_live = false
    match @UiGpu.gpu_batch_renderer_for(@UiGpu.GPU_BACKEND_WEBGPU) {
      Some(r) => (r.release)(st.id)
      None => ()
    }
  }
  match st.batch_layer {
    Some(bl) => {
      @QuartzCore.CATransaction::without_actions(fn() {
        bl.as_calayer().remove_from_superlayer()
      })
      st.batch_layer = None
    }
    None => ()
  }
}

///|
/// The batch renderer's own `CAMetalLayer`, a full-size sublayer of the
/// view's layer. A layer whose `contents` CoreGraphics frames were assigned
/// to does not show presented drawables, so the two paths never share one.
fn appkit_gpu_batch_layer(
  st : AppKitGpuState,
  w : Double,
  h : Double,
  scale : Double,
) -> @QuartzCore.CAMetalLayer {
  let bl = match st.batch_layer {
    Some(bl) => bl
    None => {
      let bl = @QuartzCore.CAMetalLayer::new()
      bl.set_device(@Metal.mtl_create_system_default_device())
      bl.set_framebuffer_only(true)
      @QuartzCore.CATransaction::without_actions(fn() {
        st.metal_layer.as_calayer().add_sublayer(bl.as_calayer())
      })
      st.batch_layer = Some(bl)
      bl
    }
  }
  @QuartzCore.CATransaction::without_actions(fn() {
    let l = bl.as_calayer()
    l.set_frame_rect(0.0, 0.0, w, h)
    l.set_contents_scale(scale)
  })
  bl
}

///|
/// Draw an `"HDB1"` batch on the view: through the installed renderer
/// selected by the `backend` prop (WebGPU on the `CAMetalLayer`), else
/// with CoreGraphics into the layer's contents.
fn appkit_gpu_present_batch(
  st : AppKitGpuState,
  hdb1 : Bytes,
) -> Result[@UiGpu.GpuBatchFrame, String] {
  let (w, h) = @UiGpu.gpu_effective_size(
    st.layout_w,
    st.layout_h,
    st.prop_w,
    st.prop_h,
  )
  let scale = appkit_gpu_backing_scale(st)
  let (pw, ph) = @UiGpu.gpu_pixel_size(w, h, scale)
  if pw <= 0 || ph <= 0 {
    return Err("gpu surface has zero dimensions")
  }
  match @UiGpu.gpu_batch_renderer_for(st.backend) {
    Some(r) => {
      if !st.batch_live {
        @QuartzCore.CATransaction::without_actions(fn() {
          st.metal_layer.as_calayer().set_contents(None)
        })
        st.batch_live = true
      }
      let raw = appkit_gpu_layer_ptr(appkit_gpu_batch_layer(st, w, h, scale))
      match (r.present)(st.id, MetalLayer(raw), pw, ph, scale, hdb1) {
        Ok(frame) => {
          st.renderer_label = (r.label)()
          st.batch_frames += 1
          st.batch_ms = frame.cpu_ms
          st.batch_error = ""
          return Ok(frame)
        }
        Err(e) => {
          // Fall back to CoreGraphics for this frame.
          st.batch_error = e
          appkit_gpu_release_batch(st)
        }
      }
    }
    None => appkit_gpu_release_batch(st)
  }
  let t0 = appkit_now_ms()
  let dw = w.round().to_int().max(1)
  let dh = h.round().to_int().max(1)
  match @HostAppleCg.render_hdb1_to_cg_image(dw, dh, hdb1, scale~) {
    Some((ops, cg)) => {
      let layer = st.metal_layer.as_calayer()
      @QuartzCore.CATransaction::without_actions(fn() {
        layer.set_contents_gravity("resize")
        layer.set_contents_scale(scale)
        cg.with_raw(fn(raw) { layer.set_contents_cgimage(Some(raw)) })
      })
      cg.release()
      let ms = appkit_now_ms() - t0
      st.renderer_label = "CoreGraphics"
      st.batch_frames += 1
      st.batch_ms = ms
      Ok({ ops, draw_calls: 0, cpu_ms: ms, })
    }
    None => Err("failed to rasterize HDB1 batch")
  }
}

///|
fn appkit_gpu_backing_scale(st : AppKitGpuState) -> Double {
  if st.scale_override > 0.0 {
    st.scale_override
  } else {
    match st.view.window() {
      Some(w) => w.backing_scale_factor().max(1.0)
      None => 1.0
    }
  }
}

///|
fn appkit_gpu_sync(
  st : AppKitGpuState,
  cbs : AppKitGpuCallbacks,
  emit_events : Bool,
) -> Unit {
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
  let scale = appkit_gpu_backing_scale(st)
  let layer = st.metal_layer.as_calayer()
  @QuartzCore.CATransaction::without_actions(fn() {
    match st.view.ensure_layer() {
      Some(host) =>
        if layer.superlayer() != Some(host) {
          host.add_sublayer(layer)
        }
      None => ()
    }
    layer.set_masks_to_bounds(true)
    layer.set_frame_rect(0.0, 0.0, w, h)
  })
  let updated = st.metal_layer.update_drawable_size_if_changed(
    w,
    h,
    scale,
    st.size_cache,
  )
  let was_first = !st.ready_emitted
  let fire_resize = updated || st.resizes == 0
  if updated {
    st.resizes += 1
  }
  st.ready_emitted = true
  let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
  let surf_ev : AppKitGpuSurfaceEvent = {
    host_node_id: st.id,
    handle: st.handle,
    metal_layer: st.metal_layer,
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
  if fire_resize {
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
        if fire_resize {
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
/// Handle to live `CAMetalLayer` instances managed by `register_gpu_view`.
pub struct AppKitGpuRegistry {
  priv states : Map[Int32, AppKitGpuState]
  priv cbs : AppKitGpuCallbacks
  priv has_device : Bool
}

///|
pub fn AppKitGpuRegistry::metal_layer_of(
  self : AppKitGpuRegistry,
  host_node_id : Int32,
) -> @QuartzCore.CAMetalLayer? {
  match self.states.get(host_node_id) {
    Some(st) => Some(st.metal_layer)
    None => None
  }
}

///|
pub fn AppKitGpuRegistry::drawable_size_of(
  self : AppKitGpuRegistry,
  host_node_id : Int32,
) -> (Double, Double)? {
  match self.states.get(host_node_id) {
    Some(st) => {
      let sz = st.metal_layer.drawable_size()
      Some((sz.width, sz.height))
    }
    None => None
  }
}

///|
/// Label of the renderer that drew `host_node_id`'s last batch
/// (`"CoreGraphics"`, `"WebGPU (Metal)"`).
pub fn AppKitGpuRegistry::renderer_of(
  self : AppKitGpuRegistry,
  host_node_id : Int32,
) -> String? {
  match self.states.get(host_node_id) {
    Some(st) => Some(st.renderer_label)
    None => None
  }
}

///|
/// Draw an `"HDB1"` batch (DIPs) on a node with the renderer its
/// `backend` selects (CoreGraphics, or the installed WebGPU renderer on
/// the `CAMetalLayer`). Returns the decoded command count.
pub fn AppKitGpuRegistry::present_batch(
  self : AppKitGpuRegistry,
  host_node_id : Int32,
  hdb1 : Bytes,
) -> Result[Int32, String] {
  match self.states.get(host_node_id) {
    Some(st) =>
      match appkit_gpu_present_batch(st, hdb1) {
        Ok(frame) => Ok(frame.ops)
        Err(e) => Err(e)
      }
    None => Err("gpu node not found: \{host_node_id}")
  }
}

///|
/// CPU time of a node's last batch frame, in ms.
pub fn AppKitGpuRegistry::last_present_ms_of(
  self : AppKitGpuRegistry,
  host_node_id : Int32,
) -> Double {
  match self.states.get(host_node_id) {
    Some(st) => st.batch_ms
    None => 0.0
  }
}

///|
/// Why the installed batch renderer last fell back to CoreGraphics.
pub fn AppKitGpuRegistry::renderer_error_of(
  self : AppKitGpuRegistry,
  host_node_id : Int32,
) -> String {
  match self.states.get(host_node_id) {
    Some(st) => st.batch_error
    None => ""
  }
}

///|
/// Select a node's renderer (`"native"` | `"webgpu"`); same as the
/// `backend` prop.
pub fn AppKitGpuRegistry::set_backend(
  self : AppKitGpuRegistry,
  host_node_id : Int32,
  backend : String,
) -> Unit {
  match self.states.get(host_node_id) {
    Some(st) => {
      st.backend = @UiGpu.normalize_gpu_backend(backend)
      if @UiGpu.gpu_batch_renderer_for(st.backend) is None {
        appkit_gpu_release_batch(st)
      }
    }
    None => ()
  }
}

///|
pub fn AppKitGpuRegistry::node_count(self : AppKitGpuRegistry) -> Int32 {
  self.states.length()
}

///|
pub fn AppKitGpuRegistry::has_device(self : AppKitGpuRegistry) -> Bool {
  self.has_device
}

///|
/// Return the currently mirrored `IOSurfaceID` for `host_node_id` (`0U` when none).
pub fn AppKitGpuRegistry::iosurface_id_of(
  self : AppKitGpuRegistry,
  host_node_id : Int32,
) -> UInt32 {
  match self.states.get(host_node_id) {
    Some(st) => st.iosurface_id
    None => 0U
  }
}

///|
/// Look up `surface_id` via `IOSurfaceLookup` and bind it zero-copy onto the
/// `CAMetalLayer` registered for `host_node_id`.
pub fn AppKitGpuRegistry::present_iosurface_id(
  self : AppKitGpuRegistry,
  host_node_id : Int32,
  surface_id : UInt32,
  contents_gravity? : String,
) -> Bool {
  guard self.states.get(host_node_id) is Some(st) else { return false }
  match contents_gravity {
    Some(g) => st.contents_gravity = g
    None => ()
  }
  if present_iosurface_id_on_layer(
      st.metal_layer.as_calayer(),
      surface_id,
      contents_gravity=st.contents_gravity,
    ) {
    st.iosurface_id = surface_id
    true
  } else {
    st.iosurface_id = 0U
    false
  }
}

///|
/// Update or install surface lifecycle callbacks on an already-registered
/// `AppKitGpuRegistry` (intended for `caps_mount::GpuHost` wiring).
pub fn AppKitGpuRegistry::set_surface_callbacks(
  self : AppKitGpuRegistry,
  on_ready? : (AppKitGpuSurfaceEvent) -> Unit,
  on_resize? : (AppKitGpuSurfaceEvent) -> Unit,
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
/// Register the AppKit `CAMetalLayer` GPU Surface plugin (`ui:custom:gpu`) on
/// `session` backed by `surface`.
pub fn register_gpu_view(
  surface : AppKitSurface,
  session : @UiHost.UiHostSession[Int32],
  on_surface_ready? : (AppKitGpuSurfaceEvent) -> Unit,
  on_surface_resize? : (AppKitGpuSurfaceEvent) -> Unit,
  on_surface_destroy? : (Int32, Int32) -> Unit,
) -> AppKitGpuRegistry {
  let states : Map[Int32, AppKitGpuState] = Map([])
  let cbs : AppKitGpuCallbacks = {
    on_ready: on_surface_ready,
    on_resize: on_surface_resize,
    on_destroy: on_surface_destroy,
  }
  let default_device = @Metal.mtl_create_system_default_device()
  let has_device = default_device is Some(_)
  let registry : AppKitGpuRegistry = { states, cbs, has_device, }

  session.define_view(
    @UiGpu.GPU_VIEW_NAME,
    @UiHostCore.HostCustomViewSpec::make(
      create=fn() {
        let (id, view) = surface.create_custom_view(name=@UiGpu.GPU_VIEW_NAME)
        view.set_wants_layer(true)
        let metal_layer = @QuartzCore.CAMetalLayer::new()
        metal_layer.set_device(default_device)
        metal_layer.set_pixel_format(to_mtl_pixel_format(Bgra8Unorm))
        metal_layer.set_framebuffer_only(true)
        @QuartzCore.CATransaction::without_actions(fn() {
          match view.ensure_layer() {
            Some(host) => host.add_sublayer(metal_layer.as_calayer())
            None => ()
          }
        })
        states[id] = {
          id,
          view,
          metal_layer,
          size_cache: @QuartzCore.DrawableSizeCache::new(),
          has_device,
          format: Bgra8Unorm,
          contents_gravity: "resizeAspect",
          iosurface_id: 0U,
          handle: -1,
          prop_w: 0.0,
          prop_h: 0.0,
          layout_w: 0.0,
          layout_h: 0.0,
          scale_override: 0.0,
          dirty: false,
          ready_emitted: false,
          resizes: 0,
          emit: None,
          backend: @UiGpu.default_gpu_backend(),
          batch_live: false,
          batch_layer: None,
          renderer_label: "CoreGraphics",
          batch_frames: 0,
          batch_ms: 0.0,
          batch_error: "",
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
          CustomProp("backend", Str(s)) => {
            st.backend = @UiGpu.normalize_gpu_backend(s)
            if @UiGpu.gpu_batch_renderer_for(st.backend) is None {
              appkit_gpu_release_batch(st)
            }
          }
          CustomProp("batch", Bytes(bs)) =>
            ignore(appkit_gpu_present_batch(st, bs))
          CustomProp("format", Str(s)) => {
            let fmt = @UiGpu.parse_gpu_pixel_format(s)
            st.format = fmt
            st.metal_layer.set_pixel_format(to_mtl_pixel_format(fmt))
          }
          CustomProp("framebuffer_only", Bool(b)) =>
            st.metal_layer.set_framebuffer_only(b)
          CustomProp("presents_with_transaction", Bool(b)) =>
            st.metal_layer.set_presents_with_transaction(b)
          CustomProp("contents_gravity", Str(g)) => {
            let eff = if g.is_empty() { "resizeAspect" } else { g }
            st.contents_gravity = eff
            @QuartzCore.CATransaction::without_actions(fn() {
              st.metal_layer.as_calayer().set_contents_gravity(eff)
            })
          }
          CustomProp("iosurface_id", Num(n)) =>
            if n > 0.0 {
              let sid = n.to_int().reinterpret_as_uint()
              if present_iosurface_id_on_layer(
                  st.metal_layer.as_calayer(),
                  sid,
                  contents_gravity=st.contents_gravity,
                ) {
                st.iosurface_id = sid
              } else {
                st.iosurface_id = 0U
              }
            } else {
              st.iosurface_id = 0U
              @QuartzCore.CATransaction::without_actions(fn() {
                st.metal_layer.as_calayer().set_contents(None)
              })
            }
          CustomProp("rgba", Bytes(bs)) => {
            let (w, h) = @UiGpu.gpu_effective_size(
              st.layout_w,
              st.layout_h,
              st.prop_w,
              st.prop_h,
            )
            let (pw, ph) = @UiGpu.gpu_pixel_size(
              w,
              h,
              appkit_gpu_backing_scale(st),
            )
            if pw > 0 && ph > 0 {
              match
                @CoreGraphics.CGImage::create_rgba8(
                  pw,
                  ph,
                  bs,
                  premultiplied=true,
                ) {
                Some(cg) => {
                  let layer = st.metal_layer.as_calayer()
                  @QuartzCore.CATransaction::without_actions(fn() {
                    layer.set_contents_gravity("resize")
                    cg.with_raw(fn(raw) {
                      layer.set_contents_cgimage(Some(raw))
                    })
                  })
                  cg.release()
                }
                None => ()
              }
            }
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
          "backend" => {
            st.backend = @UiGpu.default_gpu_backend()
            appkit_gpu_release_batch(st)
          }
          "format" => {
            st.format = Bgra8Unorm
            st.metal_layer.set_pixel_format(to_mtl_pixel_format(Bgra8Unorm))
          }
          "rgba" | "iosurface_id" => {
            st.iosurface_id = 0U
            @QuartzCore.CATransaction::without_actions(fn() {
              st.metal_layer.as_calayer().set_contents(None)
            })
          }
          "contents_gravity" => st.contents_gravity = "resizeAspect"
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
            let scale = appkit_gpu_backing_scale(st)
            let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
            Ok(
              Str(
                @UiGpu.gpu_surface_info_json(
                  "appkit-metal",
                  st.id,
                  w,
                  h,
                  px_w,
                  px_h,
                  scale,
                  st.format,
                  st.has_device,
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
            st.metal_layer.set_pixel_format(to_mtl_pixel_format(fmt))
            Ok(Str(@UiGpu.gpu_pixel_format_name(fmt)))
          }
          ("present_rgba", Bytes(bs)) => {
            let (w, h) = @UiGpu.gpu_effective_size(
              st.layout_w,
              st.layout_h,
              st.prop_w,
              st.prop_h,
            )
            let (pw, ph) = @UiGpu.gpu_pixel_size(
              w,
              h,
              appkit_gpu_backing_scale(st),
            )
            if pw <= 0 || ph <= 0 {
              return Err("gpu surface has zero dimensions")
            }
            match
              @CoreGraphics.CGImage::create_rgba8(
                pw,
                ph,
                bs,
                premultiplied=true,
              ) {
              Some(cg) => {
                let layer = st.metal_layer.as_calayer()
                @QuartzCore.CATransaction::without_actions(fn() {
                  layer.set_contents_gravity("resize")
                  cg.with_raw(fn(raw) { layer.set_contents_cgimage(Some(raw)) })
                })
                cg.release()
                Ok(Bool(true))
              }
              None => Err("failed to upload RGBA8 image to CAMetalLayer")
            }
          }
          ("stats", _) =>
            Ok(
              Str(
                @UiGpu.gpu_batch_stats_json(
                  st.renderer_label,
                  st.backend,
                  st.batch_frames,
                  st.batch_ms,
                  st.batch_error,
                ),
              ),
            )
          ("present_batch", Bytes(bs)) =>
            match appkit_gpu_present_batch(st, bs) {
              Ok(frame) => Ok(Num(frame.ops.to_double()))
              Err(e) => Err(e)
            }
          ("set_backend", Str(s)) => {
            st.backend = @UiGpu.normalize_gpu_backend(s)
            if @UiGpu.gpu_batch_renderer_for(st.backend) is None {
              appkit_gpu_release_batch(st)
            }
            Ok(Str(st.backend))
          }
          ("present_iosurface", Num(n)) =>
            if n <= 0.0 {
              st.iosurface_id = 0U
              @QuartzCore.CATransaction::without_actions(fn() {
                st.metal_layer.as_calayer().set_contents(None)
              })
              Ok(Bool(true))
            } else {
              let sid = n.to_int().reinterpret_as_uint()
              if present_iosurface_id_on_layer(
                  st.metal_layer.as_calayer(),
                  sid,
                  contents_gravity=st.contents_gravity,
                ) {
                st.iosurface_id = sid
                Ok(Bool(true))
              } else {
                Err("failed to import IOSurface ID: \{sid}")
              }
            }
          ("clear", _) => {
            st.handle = -1
            st.iosurface_id = 0U
            @QuartzCore.CATransaction::without_actions(fn() {
              st.metal_layer.as_calayer().set_contents(None)
            })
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
            appkit_gpu_release_batch(st)
            let layer = st.metal_layer.as_calayer()
            @QuartzCore.CATransaction::without_actions(fn() {
              layer.set_contents(None)
            })
            layer.remove_from_superlayer()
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
          appkit_gpu_sync(st, cbs, true)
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
              "appkit-metal",
              states.length(),
              has_device,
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
        appkit_gpu_release_batch(st)
        let layer = st.metal_layer.as_calayer()
        layer.set_contents(None)
        layer.remove_from_superlayer()
        st.emit = None
      }
      states.clear()
    }),
  )
  registry
}
