///|
/// AppKit CoreGraphics 2D Canvas plugin (`ui:custom:canvas`) built on top of
/// `UiHostSession` extensibility (`define_view`, `HostPropValue::Bytes`,
/// `HostEvent::Custom`, `run_command`, `register_op_namespace`,
/// `add_after_flush_hook`, `add_dispose_hook`).

///|
pub using @HostAppleCg {
  replay_hdb1_on_cg_context,
  render_hdb1_to_rgba,
  render_hdb1_to_cg_image,
}

///|
priv struct AppKitCanvasState {
  view : @AppKit.NSView
  mut content_layer : @QuartzCore.CALayer?
  mut batch : Bytes?
  mut rgba : Bytes?
  mut rgba_w : Int32
  mut rgba_h : Int32
  mut prop_w : Double
  mut prop_h : Double
  mut layout_w : Double
  mut layout_h : Double
  mut scale_override : Double
  mut dirty : Bool
  mut last_ops : Int32
  mut renders : Int32
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
}

///|
fn AppKitCanvasState::new(view : @AppKit.NSView) -> AppKitCanvasState {
  {
    view,
    content_layer: None,
    batch: None,
    rgba: None,
    rgba_w: 0,
    rgba_h: 0,
    prop_w: 0.0,
    prop_h: 0.0,
    layout_w: 0.0,
    layout_h: 0.0,
    scale_override: 0.0,
    dirty: false,
    last_ops: 0,
    renders: 0,
    emit: None,
  }
}

///|
fn appkit_canvas_backing_scale(st : AppKitCanvasState) -> Double {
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
fn appkit_canvas_ensure_layer(
  st : AppKitCanvasState,
  w : Double,
  h : Double,
) -> @QuartzCore.CALayer? {
  guard st.view.ensure_layer() is Some(host) else { return None }
  let cl = match st.content_layer {
    Some(existing) => existing
    None => {
      let fresh = @QuartzCore.CALayer::layer()
      fresh.set_z_position(0.0)
      host.add_sublayer(fresh)
      st.content_layer = Some(fresh)
      fresh
    }
  }
  @QuartzCore.CATransaction::without_actions(fn() {
    if cl.superlayer() != Some(host) {
      host.add_sublayer(cl)
    }
    cl.set_masks_to_bounds(true)
    cl.set_frame_rect(0.0, 0.0, w.max(0.0), h.max(0.0))
  })
  Some(cl)
}

///|
fn appkit_canvas_clear_layer(st : AppKitCanvasState) -> Unit {
  match st.content_layer {
    Some(cl) =>
      @QuartzCore.CATransaction::without_actions(fn() { cl.set_contents(None) })
    None => ()
  }
}

///|
fn appkit_canvas_paint(st : AppKitCanvasState, emit_event : Bool) -> Int32 {
  let (w, h) = @UiCanvas.canvas_effective_size(
    st.layout_w,
    st.layout_h,
    st.prop_w,
    st.prop_h,
  )
  if w <= 0.0 || h <= 0.0 {
    return 0
  }
  let scale = appkit_canvas_backing_scale(st)
  let pw = w.round().to_int().max(1)
  let ph = h.round().to_int().max(1)
  let mut ops = 0
  match st.batch {
    Some(hdb1) =>
      match render_hdb1_to_cg_image(pw, ph, hdb1, scale~) {
        Some((executed, cg)) => {
          ops = executed
          match appkit_canvas_ensure_layer(st, w, h) {
            Some(cl) =>
              @QuartzCore.CATransaction::without_actions(fn() {
                cl.set_contents_gravity("resize")
                cl.set_contents_scale(scale)
                cg.with_raw(fn(raw) { cl.set_contents_cgimage(Some(raw)) })
              })
            None => ()
          }
          cg.release()
        }
        None => appkit_canvas_clear_layer(st)
      }
    None =>
      match st.rgba {
        Some(bytes) => {
          let rw = if st.rgba_w > 0 { st.rgba_w } else { pw }
          let rh = if st.rgba_h > 0 { st.rgba_h } else { ph }
          match
            @CoreGraphics.CGImage::create_rgba8(
              rw,
              rh,
              bytes,
              premultiplied=true,
            ) {
            Some(cg) => {
              ops = 1
              match appkit_canvas_ensure_layer(st, w, h) {
                Some(cl) =>
                  @QuartzCore.CATransaction::without_actions(fn() {
                    cl.set_contents_gravity("resize")
                    cl.set_contents_scale(1.0)
                    cg.with_raw(fn(raw) { cl.set_contents_cgimage(Some(raw)) })
                  })
                None => ()
              }
              cg.release()
            }
            None => appkit_canvas_clear_layer(st)
          }
        }
        None => appkit_canvas_clear_layer(st)
      }
  }
  st.dirty = false
  st.last_ops = ops
  st.renders += 1
  if emit_event {
    match st.emit {
      Some(emit) =>
        emit(Custom("rendered", [Num(ops.to_double()), Num(w), Num(h)]))
      None => ()
    }
  }
  ops
}

///|
/// Register the built-in CoreGraphics 2D Canvas plugin (`ui:custom:canvas`) on
/// `session` backed by `surface`'s `NSView`/`CALayer` tree.
pub fn register_canvas_view(
  surface : AppKitSurface,
  session : @UiHost.UiHostSession[Int32],
) -> Unit {
  let states : Map[Int32, AppKitCanvasState] = Map([])
  session.define_view(
    @UiCanvas.CANVAS_VIEW_NAME,
    @UiHostCore.HostCustomViewSpec::make(
      create=fn() {
        let (id, view) = surface.create_custom_view(
          name=@UiCanvas.CANVAS_VIEW_NAME,
        )
        view.set_wants_layer(true)
        states[id] = AppKitCanvasState::new(view)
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
          CustomProp("batch", Bytes(bs)) => {
            st.batch = Some(bs)
            st.rgba = None
            st.dirty = true
          }
          CustomProp("rgba", Bytes(bs)) => {
            st.rgba = Some(bs)
            st.batch = None
            st.dirty = true
          }
          CustomProp("rgba_width", Num(n)) => {
            st.rgba_w = n.to_int()
            st.dirty = true
          }
          CustomProp("rgba_height", Num(n)) => {
            st.rgba_h = n.to_int()
            st.dirty = true
          }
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
          CustomProp("clear", Bool(true)) => {
            st.batch = None
            st.rgba = None
            st.last_ops = 0
            st.dirty = true
          }
          _ => ()
        }
      },
      unset_prop=fn(id, key) {
        guard states.get(id) is Some(st) else { return }
        match key {
          "batch" => {
            st.batch = None
            st.dirty = true
          }
          "rgba" => {
            st.rgba = None
            st.dirty = true
          }
          "rgba_width" => {
            st.rgba_w = 0
            st.dirty = true
          }
          "rgba_height" => {
            st.rgba_h = 0
            st.dirty = true
          }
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
          return Err("canvas node not found: \{id}")
        }
        match (name, arg) {
          ("set_batch", Bytes(bs)) => {
            st.batch = Some(bs)
            st.rgba = None
            st.dirty = true
            let ops = appkit_canvas_paint(st, true)
            Ok(Num(ops.to_double()))
          }
          ("flush", _) => {
            let ops = if st.dirty {
              appkit_canvas_paint(st, true)
            } else {
              st.last_ops
            }
            Ok(Num(ops.to_double()))
          }
          ("clear", _) => {
            st.batch = None
            st.rgba = None
            st.last_ops = 0
            st.dirty = false
            appkit_canvas_clear_layer(st)
            Ok(Bool(true))
          }
          ("readback_rgba", _) => {
            let (w, h) = @UiCanvas.canvas_effective_size(
              st.layout_w,
              st.layout_h,
              st.prop_w,
              st.prop_h,
            )
            let pw = w.round().to_int()
            let ph = h.round().to_int()
            if pw <= 0 || ph <= 0 {
              return Err("canvas has zero dimensions")
            }
            let scale = appkit_canvas_backing_scale(st)
            match st.batch {
              Some(hdb1) =>
                match render_hdb1_to_rgba(pw, ph, hdb1, scale~) {
                  Some((_, pix)) => Ok(Bytes(pix))
                  None => Err("failed to rasterize HDB1 batch")
                }
              None =>
                match st.rgba {
                  Some(bs) => Ok(Bytes(bs))
                  None => Err("canvas has no batch or rgba")
                }
            }
          }
          ("stats", _) => {
            let (w, h) = @UiCanvas.canvas_effective_size(
              st.layout_w,
              st.layout_h,
              st.prop_w,
              st.prop_h,
            )
            let scale = appkit_canvas_backing_scale(st)
            Ok(
              Str(
                @UiCanvas.canvas_stats_json(
                  "appkit-cg",
                  w,
                  h,
                  scale,
                  st.last_ops,
                  st.renders,
                ),
              ),
            )
          }
          _ => Err("unknown canvas command: \{name}")
        }
      },
      destroy=fn(id) {
        match states.get(id) {
          Some(st) => {
            appkit_canvas_clear_layer(st)
            match st.content_layer {
              Some(cl) => {
                cl.remove_from_superlayer()
                st.content_layer = None
              }
              None => ()
            }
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
          ignore(appkit_canvas_paint(st, true))
        }
      }
    }),
  )
  session.register_op_namespace(@UiCanvas.CANVAS_OP_PREFIX, fn(
    name,
    _target,
    _arg,
  ) {
    match name {
      "canvas:info" =>
        Ok(Str(@UiCanvas.canvas_info_json("appkit-cg", states.length())))
      _ => Err("unknown canvas op: \{name}")
    }
  })
  ignore(
    session.add_dispose_hook(fn() {
      for _, st in states {
        appkit_canvas_clear_layer(st)
        st.emit = None
      }
      states.clear()
    }),
  )
}
