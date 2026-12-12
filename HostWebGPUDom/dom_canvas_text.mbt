///|
/// Canvas 2D text for the browser WebGPU renderer: runs are shaped with
/// `measureText` (prefix advances, so kerning matches `fillText`) and glyphs
/// are rasterized with `fillText` into a scratch canvas whose alpha is the
/// coverage mask. The font stack matches HostDom's Canvas 2D replay, so both
/// backends draw the same faces.

///|
extern "js" fn dom_text_shape_js(
  text : String,
  size : Double,
  weight : Int32,
) -> @JsRuntime.Any =
  #|(text, size, weight) => {
  #|  const g = globalThis;
  #|  if (!g.__uhTextCtx) {
  #|    const cv = (typeof OffscreenCanvas === "function") ? new OffscreenCanvas(64, 64) : (typeof document !== "undefined" ? Object.assign(document.createElement("canvas"), { width: 64, height: 64 }) : null);
  #|    g.__uhTextCtx = cv ? cv.getContext("2d", { willReadFrequently: true }) : null;
  #|  }
  #|  const c = g.__uhTextCtx;
  #|  const out = [];
  #|  if (!c) return out;
  #|  c.font = `${weight || 400} ${size || 14}px -apple-system, BlinkMacSystemFont, sans-serif`;
  #|  let prefix = "";
  #|  for (const ch of text) {
  #|    if (ch !== " " && ch !== "\t" && ch !== "\n") {
  #|      out.push(ch.codePointAt(0), c.measureText(prefix).width);
  #|    }
  #|    prefix += ch;
  #|  }
  #|  return out;
  #|}

///|
extern "js" fn dom_text_raster_js(
  cp : Int32,
  size : Double,
  weight : Int32,
  px_per_dip : Double,
  subpixel_x : Double,
) -> @JsRuntime.Any =
  #|(cp, size, weight, pxPerDip, subX) => {
  #|  const g = globalThis;
  #|  const px = (size || 14) * (pxPerDip > 0 ? pxPerDip : 1);
  #|  const font = `${weight || 400} ${px}px -apple-system, BlinkMacSystemFont, sans-serif`;
  #|  if (!g.__uhGlyphCv) {
  #|    g.__uhGlyphCv = (typeof OffscreenCanvas === "function") ? new OffscreenCanvas(64, 64) : (typeof document !== "undefined" ? Object.assign(document.createElement("canvas"), { width: 64, height: 64 }) : null);
  #|    g.__uhGlyphCtx = g.__uhGlyphCv ? g.__uhGlyphCv.getContext("2d", { willReadFrequently: true }) : null;
  #|  }
  #|  let c = g.__uhGlyphCtx;
  #|  if (!c) return null;
  #|  const ch = String.fromCodePoint(cp);
  #|  c.font = font;
  #|  const m = c.measureText(ch);
  #|  const l = Math.ceil(Math.max(0, m.actualBoundingBoxLeft || 0)) + 1;
  #|  const r = Math.ceil(Math.max(0, m.actualBoundingBoxRight || 0)) + 2;
  #|  const a = Math.ceil(Math.max(0, m.actualBoundingBoxAscent || 0)) + 1;
  #|  const d = Math.ceil(Math.max(0, m.actualBoundingBoxDescent || 0)) + 1;
  #|  const w = l + r, h = a + d;
  #|  if (w <= 0 || h <= 0) return null;
  #|  const cv = g.__uhGlyphCv;
  #|  if (cv.width < w || cv.height < h) {
  #|    cv.width = Math.max(cv.width, w);
  #|    cv.height = Math.max(cv.height, h);
  #|    c = g.__uhGlyphCtx = cv.getContext("2d", { willReadFrequently: true });
  #|  }
  #|  c.setTransform(1, 0, 0, 1, 0, 0);
  #|  c.clearRect(0, 0, w, h);
  #|  c.font = font;
  #|  c.textBaseline = "alphabetic";
  #|  c.fillStyle = "#fff";
  #|  c.fillText(ch, l + subX, a);
  #|  const data = c.getImageData(0, 0, w, h).data;
  #|  const cov = new Uint8Array(w * h);
  #|  let any = 0;
  #|  for (let i = 0; i < w * h; i++) { const v = data[i * 4 + 3]; cov[i] = v; any |= v; }
  #|  if (!any) return null;
  #|  return [w, h, -l, a, cov];
  #|}

///|
extern "js" fn dom_text_num_at_js(arr : @JsRuntime.Any, i : Int32) -> Double =
  #|(arr, i) => (+arr[i] || 0)

///|
extern "js" fn dom_text_len_js(arr : @JsRuntime.Any) -> Int32 =
  #|(arr) => (arr && typeof arr.length === "number" ? arr.length | 0 : 0)

///|
extern "js" fn dom_text_bytes_at_js(arr : @JsRuntime.Any, i : Int32) -> Bytes =
  #|(arr, i) => arr[i]

///|
/// Canvas 2D text shaping + glyph rasterizer (`"Canvas2D"`).
pub struct DomCanvasText {}

///|
pub fn DomCanvasText::new() -> DomCanvasText {
  DomCanvasText::{ }
}

///|
pub impl @UiCanvas.CanvasTextRasterizer for DomCanvasText with fn shape_text(
  _self,
  text,
  font_size,
  weight,
) {
  if text == "" {
    return []
  }
  let flat = dom_text_shape_js(text, font_size, weight)
  let n = dom_text_len_js(flat) / 2
  let out : Array[@UiCanvas.CanvasGlyph] = Array(capacity=n)
  for i in 0..<n {
    let cp = dom_text_num_at_js(flat, i * 2).to_int()
    out.push({
      id: cp.reinterpret_as_uint(),
      x: dom_text_num_at_js(flat, i * 2 + 1),
      y: 0.0,
    })
  }
  out
}

///|
pub impl @UiCanvas.CanvasTextRasterizer for DomCanvasText with fn rasterize_glyph(
  _self,
  id,
  font_size,
  weight,
  px_per_dip,
  subpixel_x,
) {
  let r = dom_text_raster_js(
    id.reinterpret_as_int(),
    font_size,
    weight,
    px_per_dip,
    subpixel_x,
  )
  if @JsRuntime.is_nullish(r) {
    return None
  }
  Some({
    width: dom_text_num_at_js(r, 0).to_int(),
    height: dom_text_num_at_js(r, 1).to_int(),
    left: dom_text_num_at_js(r, 2).to_int(),
    top: dom_text_num_at_js(r, 3).to_int(),
    coverage: dom_text_bytes_at_js(r, 4),
  })
}

///|
pub impl @UiCanvas.CanvasTextRasterizer for DomCanvasText with fn text_backend_name(
  _self,
) {
  "Canvas2D"
}
