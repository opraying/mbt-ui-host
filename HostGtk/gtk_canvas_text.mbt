///|
/// Pango text for the WebGPU `"HDB1"` renderer on GTK 4
/// (`@UiCanvas.CanvasTextRasterizer`): runs are shaped per character with a
/// Pango layout (pen positions from `pango_layout_index_to_pos`, so kerning
/// and fallback fonts match what the Cairo canvas draws) and each glyph is
/// rasterized with PangoCairo into an `A8` Cairo surface whose alpha is the
/// coverage mask. Glyph ids are Unicode scalar values; the renderer keys its
/// atlas by id, size, weight and subpixel phase.

///|
pub struct PangoCanvasText {
  priv family : String
  priv scratch : @Cairo.Context
}

///|
/// `family` is the Pango font family (`"Sans"`, the Cairo canvas default).
pub fn PangoCanvasText::new(family~ : String = "Sans") -> PangoCanvasText {
  let surf = @Cairo.Surface::create_image(@Cairo.Format::A8, 4, 4)
  { family, scratch: @Cairo.Context::from_surface(surf), }
}

///|
fn pango_text_layout(
  cr : @Cairo.Context,
  family : String,
  text : String,
  size_px : Double,
  weight : Int32,
) -> @Pango.Layout {
  let layout = @PangoCairo.create_layout(cr)
  let fd = @Pango.FontDescription::new()
  fd.set_family(family)
  fd.set_absolute_size((if size_px > 0.0 { size_px } else { 14.0 }) * 1024.0)
  if weight >= 600 {
    fd.set_weight(@Pango.Weight::Bold)
  }
  layout.set_font_description(Some(fd))
  layout.set_text(text, -1)
  layout
}

///|
/// UTF-8 length of `cp` (Pango indexes text by byte).
fn pango_utf8_len(cp : Int32) -> Int32 {
  if cp < 0x80 {
    1
  } else if cp < 0x800 {
    2
  } else if cp < 0x10000 {
    3
  } else {
    4
  }
}

///|
pub impl @UiCanvas.CanvasTextRasterizer for PangoCanvasText with fn shape_text(
  self,
  text,
  font_size,
  weight,
) {
  if text == "" {
    return []
  }
  let layout = pango_text_layout(
    self.scratch,
    self.family,
    text,
    font_size,
    weight,
  )
  let out : Array[@UiCanvas.CanvasGlyph] = []
  let mut byte = 0
  for ch in text {
    let cp = ch.to_int()
    if ch != ' ' && ch != '\t' && ch != '\n' {
      let pos = layout.index_to_pos(byte)
      out.push({
        id: cp.reinterpret_as_uint(),
        x: pos.x().to_double() / 1024.0,
        y: 0.0,
      })
    }
    byte += pango_utf8_len(cp)
  }
  out
}

///|
pub impl @UiCanvas.CanvasTextRasterizer for PangoCanvasText with fn rasterize_glyph(
  self,
  id,
  font_size,
  weight,
  px_per_dip,
  subpixel_x,
) {
  let s = if px_per_dip > 0.0 { px_per_dip } else { 1.0 }
  let size_px = (if font_size > 0.0 { font_size } else { 14.0 }) * s
  let ch = Int32::unsafe_to_char(id.reinterpret_as_int())
  let text = ch.to_string()
  let layout = pango_text_layout(
    self.scratch,
    self.family,
    text,
    size_px,
    weight,
  )
  let (lw, lh) = layout.pixel_size()
  if lw <= 0 || lh <= 0 {
    return None
  }
  let pad = 2 + (size_px * 0.25).ceil().to_int()
  let w = lw + pad * 2 + 1
  let h = lh + pad * 2
  let surf = @Cairo.Surface::create_image(@Cairo.Format::A8, w, h)
  let cr = @Cairo.Context::from_surface(surf)
  let glyph_layout = pango_text_layout(cr, self.family, text, size_px, weight)
  let baseline = glyph_layout.baseline().to_double() / 1024.0
  let base_row = baseline.round().to_int()
  cr.set_source_rgba(1.0, 1.0, 1.0, 1.0)
  cr.move_to(
    pad.to_double() + subpixel_x,
    pad.to_double() + base_row.to_double() - baseline,
  )
  @PangoCairo.show_layout(cr, glyph_layout)
  surf.flush()
  let data = surf.data_bytes()
  let stride = surf.stride()
  let coverage = Bytes::makei(w * h, fn(i) {
    let off = i / w * stride + i % w
    if off < data.length() {
      data[off]
    } else {
      b'\x00'
    }
  })
  Some({ width: w, height: h, left: -pad, top: pad + base_row, coverage, })
}

///|
pub impl @UiCanvas.CanvasTextRasterizer for PangoCanvasText with fn text_backend_name(
  _self,
) {
  "Pango"
}
