///|
/// AppKit CoreGraphics 2D Canvas plugin (`ui:custom:canvas`) built on top of
/// `UiHostSession` extensibility (`define_view`, `HostPropValue::Bytes`,
/// `HostEvent::Custom`, `run_command`, `register_op_namespace`,
/// `add_after_flush_hook`, `add_dispose_hook`).

///|
const APPKIT_CANVAS_TWO_PI : Double = 6.283185307179586

///|
fn default_appkit_ct_font(
  font_weight : Int32,
  size : Double,
) -> @Objc2Runtime.CFRetained[@CoreText.CTFont]? {
  let font_name = if font_weight >= 600 {
    "HelveticaNeue-Bold"
  } else {
    "HelveticaNeue"
  }
  match @CoreText.ct_font_with_name(font_name, size) {
    Some(f) => Some(f)
    None => @CoreText.ct_font_with_name("Helvetica", size)
  }
}

///|
fn appkit_flush_cg_batch(
  batch : @CoreGraphics.CGDrawBatch,
  ctx : @CoreGraphics.CGContext,
) -> Int32 {
  if batch.len() == 0 {
    return 0
  }
  let n = batch.replay(ctx)
  batch.clear()
  if n < 0 {
    0
  } else {
    n
  }
}

///|
fn appkit_cg_draw_text_at(
  ctx : @CoreGraphics.CGContext,
  text : String,
  x : Double,
  y : Double,
  font_size : Double,
  font_weight : Int32,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
  resolve_font : (Int32, Double) -> @Objc2Runtime.CFRetained[@CoreText.CTFont]?,
) -> Unit {
  if text == "" {
    return
  }
  let sz = if font_size > 0.0 { font_size } else { 14.0 }
  let cf_text = match @CoreFoundation.cfstring_from_string(text) {
    Some(s) => s
    None => return
  }
  let dict = match @CoreFoundation.cf_mutable_dictionary() {
    Some(d) => d
    None => {
      cf_text.release()
      return
    }
  }
  let font_opt = resolve_font(font_weight, sz)
  match (@CoreText.k_ct_font_attribute_name(), font_opt) {
    (Some(key), Some(font)) =>
      @CoreFoundation.cf_dictionary_set_value(dict.raw(), key, font.raw())
    _ => ()
  }
  let col_opt = @CoreGraphics.cg_color_srgb(r, g, b, a)
  match (@CoreText.k_ct_foreground_color_attribute_name(), col_opt) {
    (Some(ckey), Some(col)) =>
      @CoreFoundation.cf_dictionary_set_value(dict.raw(), ckey, col.raw())
    _ => ()
  }
  let attr = match
    @CoreFoundation.cf_attributed_string_create(cf_text.raw(), dict.raw()) {
    Some(at) => at
    None => {
      dict.release()
      cf_text.release()
      return
    }
  }
  let line = match @CoreText.ct_line_create_with_attributed_string(attr.raw()) {
    Some(ln) => ln
    None => {
      attr.release()
      dict.release()
      cf_text.release()
      return
    }
  }
  ctx.with_gstate(fn() {
    @CoreGraphics.cg_context_translate_ctm(Some(ctx), x, y)
    @CoreGraphics.cg_context_scale_ctm(Some(ctx), 1.0, -1.0)
    @CoreGraphics.cg_context_set_text_matrix(
      Some(ctx),
      @CoreGraphics.cg_affine_transform_make(1.0, 0.0, 0.0, 1.0, 0.0, 0.0),
    )
    @CoreGraphics.cg_context_set_text_position(Some(ctx), 0.0, 0.0)
    @CoreText.ct_line_draw(line.raw(), ctx)
  })
  line.release()
  attr.release()
  match font_opt {
    Some(f) => f.release()
    None => ()
  }
  match col_opt {
    Some(c) => c.release()
    None => ()
  }
  dict.release()
  cf_text.release()
}

///|
fn appkit_append_arc_to_cg_batch(
  batch : @CoreGraphics.CGDrawBatch,
  cx : Double,
  cy : Double,
  rad : Double,
  start_angle : Double,
  end_angle : Double,
  lw : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
  stroke : Bool,
  ccw : Bool,
) -> Unit {
  if rad <= 0.0 {
    return
  }
  let diff = (end_angle - start_angle).abs()
  if diff >= APPKIT_CANVAS_TWO_PI - 1.0e-4 {
    if stroke {
      batch.stroke_circle(cx, cy, rad, lw, r, g, b, a)
    } else {
      batch.fill_circle(cx, cy, rad, r, g, b, a)
    }
    return
  }
  let sweep = if ccw {
    if end_angle <= start_angle {
      end_angle - start_angle
    } else {
      end_angle - start_angle - APPKIT_CANVAS_TWO_PI
    }
  } else if end_angle >= start_angle {
    end_angle - start_angle
  } else {
    end_angle - start_angle + APPKIT_CANVAS_TWO_PI
  }
  let steps = (sweep.abs() / 0.15).ceil().to_int().clamp(min=6, max=64)
  let stroke_w = if stroke { lw.max(1.0) } else { 2.0 }
  let mut px = cx + rad * @math.cos(start_angle)
  let mut py = cy + rad * @math.sin(start_angle)
  for i in 1..<=steps {
    let ang = start_angle + sweep * (i.to_double() / steps.to_double())
    let nx = cx + rad * @math.cos(ang)
    let ny = cy + rad * @math.sin(ang)
    batch.draw_line(px, py, nx, ny, stroke_w, r, g, b, a)
    px = nx
    py = ny
  }
}

///|
/// Translate canonical `"HDB1"` commands into `@CoreGraphics.CGDrawBatch` and
/// replay onto `ctx`. Non-text frames cross FFI **exactly once**.
pub fn replay_hdb1_on_cg_context(
  ctx : @CoreGraphics.CGContext,
  height : Int32,
  cmds : Array[@UiCanvas.DrawBatchCmd],
  scale~ : Double = 1.0,
) -> Int32 {
  let batch = @CoreGraphics.CGDrawBatch::new(capacity=cmds.length() * 44 + 64)
  let s = if scale > 0.0 { scale } else { 1.0 }
  if height > 0 {
    let ph = (height.to_double() * s).round().to_int().max(1).to_double()
    batch.translate(0.0, ph)
    batch.scale(s, -s)
  } else if s != 1.0 {
    batch.scale(s, s)
  }
  let mut has_text = false
  for cmd in cmds {
    if cmd is DrawText(_, _, _, _, _, _, _, _, _) {
      has_text = true
      break
    }
  }
  let mut ctx_save_depth = 0
  let mut total = 0
  for cmd in cmds {
    match cmd {
      Save =>
        if has_text {
          total += appkit_flush_cg_batch(batch, ctx)
          @CoreGraphics.cg_context_save_g_state(Some(ctx))
          ctx_save_depth += 1
          total += 1
        } else {
          batch.save()
        }
      Restore =>
        if has_text {
          total += appkit_flush_cg_batch(batch, ctx)
          if ctx_save_depth > 0 {
            @CoreGraphics.cg_context_restore_g_state(Some(ctx))
            ctx_save_depth -= 1
          }
          total += 1
        } else {
          batch.restore()
        }
      Translate(tx, ty) => batch.translate(tx, ty)
      Scale(sx, sy) => batch.scale(sx, sy)
      Rotate(ang) => batch.rotate(ang)
      SetAlpha(alpha) => batch.set_alpha(alpha)
      ClipRect(x, y, w, h) => batch.clip_rect(x, y, w, h)
      ClipRoundRect(x, y, w, h, rx, ry) =>
        batch.clip_rounded_rect(x, y, w, h, rx, ry)
      ClearRect(x, y, w, h) => batch.clear_rect(x, y, w, h)
      FillRect(x, y, w, h, r, g, b, a) =>
        batch.fill_rect(x, y, w, h, r, g, b, a)
      StrokeRect(x, y, w, h, lw, r, g, b, a) =>
        batch.stroke_rect(x, y, w, h, lw, r, g, b, a)
      FillRoundRect(x, y, w, h, rx, ry, r, g, b, a) =>
        batch.fill_rounded_rect(x, y, w, h, rx, ry, r, g, b, a)
      StrokeRoundRect(x, y, w, h, rx, ry, lw, r, g, b, a) =>
        batch.stroke_rounded_rect(x, y, w, h, rx, ry, lw, r, g, b, a)
      DrawLine(x1, y1, x2, y2, lw, r, g, b, a) =>
        batch.draw_line(x1, y1, x2, y2, lw, r, g, b, a)
      FillCircle(cx, cy, rad, r, g, b, a) =>
        batch.fill_circle(cx, cy, rad, r, g, b, a)
      StrokeCircle(cx, cy, rad, lw, r, g, b, a) =>
        batch.stroke_circle(cx, cy, rad, lw, r, g, b, a)
      DrawArc(cx, cy, rad, a0, a1, lw, r, g, b, a, stroke, ccw) =>
        appkit_append_arc_to_cg_batch(
          batch, cx, cy, rad, a0, a1, lw, r, g, b, a, stroke, ccw,
        )
      DrawText(text, x, y, font_size, weight, r, g, b, a) => {
        total += appkit_flush_cg_batch(batch, ctx)
        appkit_cg_draw_text_at(
          ctx, text, x, y, font_size, weight, r, g, b, a, default_appkit_ct_font,
        )
        total += 1
      }
      DrawBitmapRgba(dx, dy, dw, dh, iw, ih, pix, _alpha, premul) => {
        batch.save()
        batch.translate(dx, dy + dh)
        batch.scale(1.0, -1.0)
        batch.blit_rgba8(
          0.0,
          0.0,
          dw,
          dh,
          iw,
          ih,
          pix,
          premultiplied=premul,
          srgb=true,
        )
        batch.restore()
      }
    }
  }
  total += appkit_flush_cg_batch(batch, ctx)
  while ctx_save_depth > 0 {
    @CoreGraphics.cg_context_restore_g_state(Some(ctx))
    ctx_save_depth -= 1
  }
  total
}

///|
/// Rasterize canonical `"HDB1"` bytes into an offscreen premultiplied sRGB
/// `CGBitmapContext` and return `(executed_ops, rgba8_bytes)`.
pub fn render_hdb1_to_rgba(
  width : Int32,
  height : Int32,
  hdb1 : Bytes,
  scale~ : Double = 1.0,
) -> (Int32, Bytes)? {
  if width <= 0 || height <= 0 {
    return None
  }
  let cmds = match @UiCanvas.draw_batch_decode(hdb1) {
    Some(xs) => xs
    None => return None
  }
  let s = if scale > 0.0 { scale } else { 1.0 }
  let pw = (width.to_double() * s).round().to_int().max(1)
  let ph = (height.to_double() * s).round().to_int().max(1)
  let ctx = match
    @CoreGraphics.cg_bitmap_context_rgba8_srgb(pw, ph, premultiplied=true) {
    Some(c) => c
    None => return None
  }
  let executed = ctx.with_raw(fn(raw) {
    replay_hdb1_on_cg_context(raw, height, cmds, scale=s)
  })
  let rgba = match ctx.with_raw(fn(raw) { raw.read_rgba8() }) {
    Some((_, _, pix)) => Some(pix)
    None => None
  }
  ctx.release()
  match rgba {
    Some(pix) => Some((executed, pix))
    None => None
  }
}

///|
/// Rasterize canonical `"HDB1"` bytes into `(executed_ops, retained_CGImage)`.
pub fn render_hdb1_to_cg_image(
  width : Int32,
  height : Int32,
  hdb1 : Bytes,
  scale~ : Double = 1.0,
) -> (Int32, @Objc2Runtime.CFRetained[@CoreGraphics.CGImage])? {
  if width <= 0 || height <= 0 {
    return None
  }
  let cmds = match @UiCanvas.draw_batch_decode(hdb1) {
    Some(xs) => xs
    None => return None
  }
  let s = if scale > 0.0 { scale } else { 1.0 }
  let pw = (width.to_double() * s).round().to_int().max(1)
  let ph = (height.to_double() * s).round().to_int().max(1)
  let ctx = match
    @CoreGraphics.cg_bitmap_context_rgba8_srgb(pw, ph, premultiplied=true) {
    Some(c) => c
    None => return None
  }
  let mut executed = 0
  let cg_opt = ctx.with_raw(fn(raw) {
    executed = replay_hdb1_on_cg_context(raw, height, cmds, scale=s)
    @CoreGraphics.cg_bitmap_to_image(raw)
  })
  ctx.release()
  match cg_opt {
    Some(cg) => Some((executed, cg))
    None => None
  }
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
