///|
/// Host text shaping + glyph rasterization for GPU canvas renderers (the
/// WebGPU `"HDB1"` renderer keeps a glyph atlas; the glyph shapes come from
/// the platform: CoreText on Apple, DirectWrite on Windows, Canvas 2D on the
/// web). Units: `font_size` and glyph positions are DIPs, masks are device
/// pixels.

///|
/// One positioned glyph of a shaped run. `id` is an opaque host key (it
/// names the font face as well as the glyph); `x` / `y` are the pen
/// position in DIPs relative to the run origin on the alphabetic baseline
/// (`y` grows down).
#derive(Eq, Debug)
pub(all) struct CanvasGlyph {
  id : UInt32
  x : Double
  y : Double
}

///|
/// 8-bit coverage mask of one glyph rasterized at a device scale. The mask's
/// top-left pixel sits `left` px right of and `top` px above the pen
/// position on the baseline; rows run top to bottom.
#derive(Eq, Debug)
pub(all) struct CanvasGlyphMask {
  width : Int32
  height : Int32
  left : Int32
  top : Int32
  coverage : Bytes
}

///|
/// Platform text backend for GPU canvas renderers.
pub(open) trait CanvasTextRasterizer {
  /// Shape `text` at `font_size` DIPs and `weight` (`0` = regular,
  /// `>= 600` = bold) into positioned glyphs.
  fn shape_text(Self, String, Double, Int32) -> Array[CanvasGlyph]
  /// Rasterize glyph `id` (from `shape_text` with the same size and
  /// weight) at `px_per_dip` device pixels per DIP, shifted right by
  /// `subpixel_x` (`0 <= subpixel_x < 1`) device pixels.
  fn rasterize_glyph(Self, UInt32, Double, Int32, Double, Double) -> CanvasGlyphMask?
  /// Short name of the backend (`"CoreText"`, `"DirectWrite"`, ...).
  fn text_backend_name(Self) -> String = _
}

///|
impl CanvasTextRasterizer with fn text_backend_name(_self) {
  "text"
}

///|
/// A rasterizer without fonts: text draws nothing.
pub struct NoCanvasText {}

///|
pub fn NoCanvasText::new() -> NoCanvasText {
  NoCanvasText::{ }
}

///|
pub impl CanvasTextRasterizer for NoCanvasText with fn shape_text(
  _self,
  _,
  _,
  _,
) {
  []
}

///|
pub impl CanvasTextRasterizer for NoCanvasText with fn rasterize_glyph(
  _self,
  _,
  _,
  _,
  _,
  _,
) {
  None
}

///|
pub impl CanvasTextRasterizer for NoCanvasText with fn text_backend_name(_self) {
  "none"
}

///|
/// Deterministic block-glyph rasterizer for tests and headless runs: every
/// non-space character is a glyph advancing `0.6 * font_size` whose mask is
/// a solid box from the cap height to the baseline.
pub struct BoxCanvasText {}

///|
pub fn BoxCanvasText::new() -> BoxCanvasText {
  BoxCanvasText::{ }
}

///|
pub impl CanvasTextRasterizer for BoxCanvasText with fn shape_text(
  _self,
  text,
  font_size,
  _weight,
) {
  let out : Array[CanvasGlyph] = []
  let adv = font_size * 0.6
  let mut x = 0.0
  for ch in text {
    if ch != ' ' {
      out.push({ id: ch.to_int().reinterpret_as_uint(), x, y: 0.0, })
    }
    x = x + adv
  }
  out
}

///|
pub impl CanvasTextRasterizer for BoxCanvasText with fn rasterize_glyph(
  _self,
  _id,
  font_size,
  _weight,
  px_per_dip,
  _subpixel_x,
) {
  let s = if px_per_dip > 0.0 { px_per_dip } else { 1.0 }
  let w = (font_size * 0.5 * s).round().to_int().max(1)
  let h = (font_size * 0.7 * s).round().to_int().max(1)
  Some({
    width: w,
    height: h,
    left: 0,
    top: h,
    coverage: Bytes::make(w * h, b'\xff'),
  })
}

///|
pub impl CanvasTextRasterizer for BoxCanvasText with fn text_backend_name(_self) {
  "box"
}
