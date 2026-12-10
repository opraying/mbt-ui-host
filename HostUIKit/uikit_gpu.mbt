///|
/// UIKit `CAMetalLayer` GPU Surface plugin (`ui:custom:gpu`) for iOS / visionOS.

///|
/// Snapshot emitted when a UIKit `ui:custom:gpu` `CAMetalLayer` becomes ready or resizes.
pub(all) struct UIKitGpuSurfaceEvent {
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
priv struct UIKitGpuCallbacks {
  mut on_ready : ((UIKitGpuSurfaceEvent) -> Unit)?
  mut on_resize : ((UIKitGpuSurfaceEvent) -> Unit)?
  mut on_destroy : ((Int32, Int32) -> Unit)?
}

///|
fn uikit_to_mtl_pixel_format(
  fmt : @UiGpu.GpuPixelFormat,
) -> @Metal.MTLPixelFormat {
  match fmt {
    Bgra8Unorm => @Metal.MTLPixelFormat::bgra8_unorm()
    Bgra8UnormSrgb => @Metal.MTLPixelFormat::bgra8_unorms_rgb()
    Rgba8Unorm => @Metal.MTLPixelFormat::rgba8_unorm()
    Rgba8UnormSrgb => @Metal.MTLPixelFormat::rgba8_unorms_rgb()
  }
}

///|
priv struct UIKitGpuState {
  id : Int32
  view : @UIKit.UIView
  metal_layer : @QuartzCore.CAMetalLayer
  size_cache : @QuartzCore.DrawableSizeCache
  has_device : Bool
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
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
}

///|
fn uikit_gpu_scale(surface : UIKitSurface, st : UIKitGpuState) -> Double {
  if st.scale_override > 0.0 {
    st.scale_override
  } else {
    let raw = surface.window().as_uiview().backing_scale_factor()
    if raw > 0.0 {
      raw
    } else {
      2.0
    }
  }
}

///|
fn uikit_gpu_sync(
  surface : UIKitSurface,
  st : UIKitGpuState,
  cbs : UIKitGpuCallbacks,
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
  let scale = uikit_gpu_scale(surface, st)
  let layer = st.metal_layer.as_calayer()
  let host = st.view.layer()
  @QuartzCore.CATransaction::without_actions(fn() {
    if layer.superlayer() != Some(host) {
      host.add_sublayer(layer)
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
  let surf_ev : UIKitGpuSurfaceEvent = {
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
pub struct UIKitGpuRegistry {
  priv states : Map[Int32, UIKitGpuState]
  priv cbs : UIKitGpuCallbacks
  priv has_device : Bool
}

///|
pub fn UIKitGpuRegistry::metal_layer_of(
  self : UIKitGpuRegistry,
  host_node_id : Int32,
) -> @QuartzCore.CAMetalLayer? {
  match self.states.get(host_node_id) {
    Some(st) => Some(st.metal_layer)
    None => None
  }
}

///|
pub fn UIKitGpuRegistry::drawable_size_of(
  self : UIKitGpuRegistry,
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
pub fn UIKitGpuRegistry::node_count(self : UIKitGpuRegistry) -> Int32 {
  self.states.length()
}

///|
pub fn UIKitGpuRegistry::has_device(self : UIKitGpuRegistry) -> Bool {
  self.has_device
}

///|
pub fn UIKitGpuRegistry::set_surface_callbacks(
  self : UIKitGpuRegistry,
  on_ready? : (UIKitGpuSurfaceEvent) -> Unit,
  on_resize? : (UIKitGpuSurfaceEvent) -> Unit,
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
/// Register the UIKit `CAMetalLayer` GPU Surface plugin (`ui:custom:gpu`) on
/// `session` backed by `surface`.
pub fn register_gpu_view(
  surface : UIKitSurface,
  session : @UiHost.UiHostSession[Int32],
  on_surface_ready? : (UIKitGpuSurfaceEvent) -> Unit,
  on_surface_resize? : (UIKitGpuSurfaceEvent) -> Unit,
  on_surface_destroy? : (Int32, Int32) -> Unit,
) -> UIKitGpuRegistry {
  let states : Map[Int32, UIKitGpuState] = Map([])
  let cbs : UIKitGpuCallbacks = {
    on_ready: on_surface_ready,
    on_resize: on_surface_resize,
    on_destroy: on_surface_destroy,
  }
  let default_device = @Metal.mtl_create_system_default_device()
  let has_device = default_device is Some(_)
  let registry : UIKitGpuRegistry = { states, cbs, has_device, }

  session.define_view(
    @UiGpu.GPU_VIEW_NAME,
    @UiHostCore.HostCustomViewSpec::make(
      create=fn() {
        let (id, view) = surface.create_custom_view(name=@UiGpu.GPU_VIEW_NAME)
        let metal_layer = @QuartzCore.CAMetalLayer::new()
        metal_layer.set_device(default_device)
        metal_layer.set_pixel_format(uikit_to_mtl_pixel_format(Bgra8Unorm))
        metal_layer.set_framebuffer_only(true)
        @QuartzCore.CATransaction::without_actions(fn() {
          view.layer().add_sublayer(metal_layer.as_calayer())
        })
        states[id] = {
          id,
          view,
          metal_layer,
          size_cache: @QuartzCore.DrawableSizeCache::new(),
          has_device,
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
          CustomProp("format", Str(s)) => {
            let fmt = @UiGpu.parse_gpu_pixel_format(s)
            st.format = fmt
            st.metal_layer.set_pixel_format(uikit_to_mtl_pixel_format(fmt))
          }
          CustomProp("framebuffer_only", Bool(b)) =>
            st.metal_layer.set_framebuffer_only(b)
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
              uikit_gpu_scale(surface, st),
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
          "format" => {
            st.format = Bgra8Unorm
            st.metal_layer.set_pixel_format(
              uikit_to_mtl_pixel_format(Bgra8Unorm),
            )
          }
          "rgba" =>
            @QuartzCore.CATransaction::without_actions(fn() {
              st.metal_layer.as_calayer().set_contents(None)
            })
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
            let scale = uikit_gpu_scale(surface, st)
            let (px_w, px_h) = @UiGpu.gpu_pixel_size(w, h, scale)
            Ok(
              Str(
                @UiGpu.gpu_surface_info_json(
                  "uikit-metal",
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
                ),
              ),
            )
          }
          ("configure", Str(fmt_str)) => {
            let fmt = @UiGpu.parse_gpu_pixel_format(fmt_str)
            st.format = fmt
            st.metal_layer.set_pixel_format(uikit_to_mtl_pixel_format(fmt))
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
              uikit_gpu_scale(surface, st),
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
          ("clear", _) => {
            st.handle = -1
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
          uikit_gpu_sync(surface, st, cbs, true)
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
              "uikit-metal",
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
