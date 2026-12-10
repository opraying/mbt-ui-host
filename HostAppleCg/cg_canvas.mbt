///|
/// Shared Apple CoreGraphics + CoreText 2D Canvas rasterizer for canonical
/// `"HDB1"` draw batches, shared between `HostAppKit` (macOS) and `HostUIKit` (iOS).

///|
const APPLE_CG_CANVAS_TWO_PI : Double = 6.283185307179586

///|
fn default_apple_ct_font(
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
fn apple_flush_cg_batch(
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
fn apple_cg_draw_text_at(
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
fn apple_append_arc_to_cg_batch(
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
  if diff >= APPLE_CG_CANVAS_TWO_PI - 1.0e-4 {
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
      end_angle - start_angle - APPLE_CG_CANVAS_TWO_PI
    }
  } else if end_angle >= start_angle {
    end_angle - start_angle
  } else {
    end_angle - start_angle + APPLE_CG_CANVAS_TWO_PI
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
          total += apple_flush_cg_batch(batch, ctx)
          @CoreGraphics.cg_context_save_g_state(Some(ctx))
          ctx_save_depth += 1
          total += 1
        } else {
          batch.save()
        }
      Restore =>
        if has_text {
          total += apple_flush_cg_batch(batch, ctx)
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
        apple_append_arc_to_cg_batch(
          batch, cx, cy, rad, a0, a1, lw, r, g, b, a, stroke, ccw,
        )
      DrawText(text, x, y, font_size, weight, r, g, b, a) => {
        total += apple_flush_cg_batch(batch, ctx)
        apple_cg_draw_text_at(
          ctx, text, x, y, font_size, weight, r, g, b, a, default_apple_ct_font,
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
  total += apple_flush_cg_batch(batch, ctx)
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
