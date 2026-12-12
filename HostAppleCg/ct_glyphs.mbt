///|
/// CoreText `CanvasTextRasterizer` for the GPU canvas renderers (glyph
/// atlas): Helvetica Neue / Helvetica Neue Bold like the CoreGraphics HDB1
/// replay, CoreText shaping (kerning, fallback fonts), per-glyph 8-bit
/// coverage with quarter-pixel horizontal positioning.

///|
#borrow(utf8, ids, xs, ys)
extern "C" fn c_ct_shape(
  utf8 : Bytes,
  len : Int32,
  size : Double,
  weight : Int32,
  ids : FixedArray[Int32],
  xs : FixedArray[Double],
  ys : FixedArray[Double],
  cap : Int32,
) -> Int32 = "uih_ct_shape"

///|
#borrow(meta)
extern "C" fn c_ct_glyph_raster(
  id : Int32,
  px_size : Double,
  phase : Double,
  smooth : Int32,
  meta : FixedArray[Int32],
) -> Int32 = "uih_ct_glyph_raster"

///|
#borrow(out)
extern "C" fn c_ct_glyph_copy(out : FixedArray[Byte], n : Int32) -> Unit = "uih_ct_glyph_copy"

///|
/// CoreText glyph source for `@UiCanvasWebGPU` (and any atlas renderer).
pub struct CoreTextCanvasText {
  /// CoreGraphics font smoothing (stem darkening) when rasterizing glyphs;
  /// on by default to match the CoreGraphics HDB1 replay
  smooth : Bool
  priv meta : FixedArray[Int32]
}

///|
pub fn CoreTextCanvasText::new(smooth~ : Bool = true) -> CoreTextCanvasText {
  { smooth, meta: FixedArray::make(4, 0), }
}

///|
pub impl @UiCanvas.CanvasTextRasterizer for CoreTextCanvasText with fn shape_text(
  _self,
  text,
  font_size,
  weight,
) {
  if text == "" {
    return []
  }
  let utf8 = @utf8.encode(text)
  let cap = text.length() + 8
  let ids : FixedArray[Int32] = FixedArray::make(cap, 0)
  let xs : FixedArray[Double] = FixedArray::make(cap, 0.0)
  let ys : FixedArray[Double] = FixedArray::make(cap, 0.0)
  let n = c_ct_shape(utf8, utf8.length(), font_size, weight, ids, xs, ys, cap)
  let out : Array[@UiCanvas.CanvasGlyph] = Array(capacity=n.max(0))
  for i in 0..<n {
    out.push({ id: ids[i].reinterpret_as_uint(), x: xs[i], y: ys[i], })
  }
  out
}

///|
pub impl @UiCanvas.CanvasTextRasterizer for CoreTextCanvasText with fn rasterize_glyph(
  self,
  id,
  font_size,
  _weight,
  px_per_dip,
  subpixel_x,
) {
  let n = c_ct_glyph_raster(
    id.reinterpret_as_int(),
    font_size * px_per_dip,
    subpixel_x,
    if self.smooth {
      1
    } else {
      0
    },
    self.meta,
  )
  if n <= 0 {
    return None
  }
  let buf : FixedArray[Byte] = FixedArray::make(n, b'\x00')
  c_ct_glyph_copy(buf, n)
  Some({
    width: self.meta[0],
    height: self.meta[1],
    left: self.meta[2],
    top: self.meta[3],
    coverage: Bytes::makei(n, fn(i) { buf[i] }),
  })
}

///|
pub impl @UiCanvas.CanvasTextRasterizer for CoreTextCanvasText with fn text_backend_name(
  _self,
) {
  "CoreText"
}
