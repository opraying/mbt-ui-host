///|
/// Native Direct2D replay (`winui3_d2d.cpp`): a `WinUI3D2dPanel` wraps one
/// XAML `SwapChainPanel` whose DXGI composition swap chain is sized in
/// physical pixels; `render_cmds` replays a `plan_d2d_ops` list into it
/// with the shared D3D11 device's Direct2D context and presents. Used by the
/// `ui:custom:canvas` view (`winui3_canvas.mbt`) and the `ui:custom:gpu`
/// view (`winui3_gpu.mbt`).

///|
extern "C" fn c_d2d_device_ok() -> Int32 = "uin_winui3_d2d_device_ok"

///|
extern "C" fn c_d2d_device_hr() -> Int32 = "uin_winui3_d2d_device_hr"

///|
extern "C" fn c_d2d_is_warp() -> Int32 = "uin_winui3_d2d_is_warp"

///|
extern "C" fn c_d2d_adapter_name() -> String = "uin_winui3_d2d_adapter_name"

///|
extern "C" fn c_d2d_panel_new(panel_raw : UInt64) -> UInt64 = "uin_winui3_d2d_panel_new"

///|
extern "C" fn c_d2d_panel_free(h : UInt64) -> Unit = "uin_winui3_d2d_panel_free"

///|
extern "C" fn c_d2d_panel_resize(
  h : UInt64,
  pw : Int32,
  ph : Int32,
  scale : Double,
  fmt : Int32,
) -> Int32 = "uin_winui3_d2d_panel_resize"

///|
extern "C" fn c_d2d_begin(h : UInt64) -> Int32 = "uin_winui3_d2d_begin"

///|
extern "C" fn c_d2d_end(h : UInt64) -> Int32 = "uin_winui3_d2d_end"

///|
extern "C" fn c_d2d_clear(h : UInt64) -> Int32 = "uin_winui3_d2d_clear"

///|
extern "C" fn c_d2d_set_transform(
  a : Double,
  b : Double,
  c : Double,
  d : Double,
  e : Double,
  f : Double,
) -> Unit = "uin_winui3_d2d_set_transform"

///|
extern "C" fn c_d2d_push_clip(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  rx : Double,
  ry : Double,
) -> Unit = "uin_winui3_d2d_push_clip"

///|
extern "C" fn c_d2d_pop_clip() -> Unit = "uin_winui3_d2d_pop_clip"

///|
extern "C" fn c_d2d_clear_rect(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Unit = "uin_winui3_d2d_clear_rect"

///|
extern "C" fn c_d2d_fill_rect(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> Unit = "uin_winui3_d2d_fill_rect"

///|
extern "C" fn c_d2d_stroke_rect(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  lw : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> Unit = "uin_winui3_d2d_stroke_rect"

///|
extern "C" fn c_d2d_round_rect(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  rad : Double,
  lw : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
  stroke : Int32,
) -> Unit = "uin_winui3_d2d_round_rect"

///|
extern "C" fn c_d2d_line(
  x1 : Double,
  y1 : Double,
  x2 : Double,
  y2 : Double,
  lw : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> Unit = "uin_winui3_d2d_line"

///|
extern "C" fn c_d2d_ellipse(
  cx : Double,
  cy : Double,
  rad : Double,
  lw : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
  stroke : Int32,
) -> Unit = "uin_winui3_d2d_ellipse"

///|
extern "C" fn c_d2d_arc(
  cx : Double,
  cy : Double,
  rad : Double,
  a0 : Double,
  sweep : Double,
  lw : Double,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
  stroke : Int32,
) -> Unit = "uin_winui3_d2d_arc"

///|
#borrow(text)
extern "C" fn c_d2d_text(
  text : String,
  len : Int32,
  x : Double,
  y : Double,
  size : Double,
  weight : Int32,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> Unit = "uin_winui3_d2d_text"

///|
#borrow(pix)
extern "C" fn c_d2d_bitmap(
  pix : Bytes,
  iw : Int32,
  ih : Int32,
  premul : Int32,
  dx : Double,
  dy : Double,
  dw : Double,
  dh : Double,
  opacity : Double,
) -> Unit = "uin_winui3_d2d_bitmap"

///|
#borrow(pix)
extern "C" fn c_d2d_present_rgba(
  h : UInt64,
  pix : Bytes,
  len : Int32,
  pw : Int32,
  ph : Int32,
) -> Int32 = "uin_winui3_d2d_present_rgba"

///|
extern "C" fn c_d2d_presents(h : UInt64) -> Int64 = "uin_winui3_d2d_presents"

///|
extern "C" fn c_d2d_last_ms(h : UInt64) -> Double = "uin_winui3_d2d_last_ms"

///|
extern "C" fn c_d2d_total_ms(h : UInt64) -> Double = "uin_winui3_d2d_total_ms"

///|
extern "C" fn c_now_ms() -> Double = "uin_winui3_now_ms"

///|
fn d2d_flag(b : Bool) -> Int32 {
  if b {
    1
  } else {
    0
  }
}

///|
/// Run the planned ops on the frame opened by `c_d2d_begin`.
fn d2d_execute(ops : Array[D2dOp]) -> Unit {
  for op in ops {
    match op {
      SetTransform(m) => c_d2d_set_transform(m.a, m.b, m.c, m.d, m.e, m.f)
      PushClip(x, y, w, h, rx, ry) => c_d2d_push_clip(x, y, w, h, rx, ry)
      PopClip => c_d2d_pop_clip()
      ClearRect(x, y, w, h) => c_d2d_clear_rect(x, y, w, h)
      FillRect(x, y, w, h, r, g, b, a) =>
        c_d2d_fill_rect(x, y, w, h, r, g, b, a)
      StrokeRect(x, y, w, h, lw, r, g, b, a) =>
        c_d2d_stroke_rect(x, y, w, h, lw, r, g, b, a)
      RoundRect(x, y, w, h, rad, lw, r, g, b, a, stroke) =>
        c_d2d_round_rect(x, y, w, h, rad, lw, r, g, b, a, d2d_flag(stroke))
      Line(x1, y1, x2, y2, lw, r, g, b, a) =>
        c_d2d_line(x1, y1, x2, y2, lw, r, g, b, a)
      Ellipse(cx, cy, rad, lw, r, g, b, a, stroke) =>
        c_d2d_ellipse(cx, cy, rad, lw, r, g, b, a, d2d_flag(stroke))
      Arc(cx, cy, rad, a0, sweep, lw, r, g, b, a, stroke) =>
        c_d2d_arc(cx, cy, rad, a0, sweep, lw, r, g, b, a, d2d_flag(stroke))
      Text(text, x, y, size, weight, r, g, b, a) =>
        c_d2d_text(text, text.length(), x, y, size, weight, r, g, b, a)
      Bitmap(dx, dy, dw, dh, iw, ih, pix, premul, opacity) =>
        if pix.length() >= iw * ih * 4 {
          c_d2d_bitmap(pix, iw, ih, d2d_flag(premul), dx, dy, dw, dh, opacity)
        }
    }
  }
}

///|
/// Swap chain pixel format code for `c_d2d_panel_resize` (`1` =
/// `R8G8B8A8_UNORM`, else `B8G8R8A8_UNORM`). Flip-model composition swap
/// chains have no sRGB formats, so the `-srgb` variants map to UNORM.
fn d2d_format_code(fmt : @UiGpu.GpuPixelFormat) -> Int32 {
  match fmt {
    Rgba8Unorm | Rgba8UnormSrgb => 1
    Bgra8Unorm | Bgra8UnormSrgb => 0
  }
}

///|
/// One XAML `SwapChainPanel` plus its native Direct2D swap chain state.
priv struct WinUI3D2dPanel {
  raw : @Win32Runtime.ComPtr
  handle : UInt64
  mut px_w : Int32
  mut px_h : Int32
  mut scale : Double
  mut last_hr : Int32
}

///|
/// Activate a `SwapChainPanel` and wrap it; `None` when WinUI or the
/// native interop interface is unavailable (off Windows, old runtimes).
fn WinUI3D2dPanel::create() -> WinUI3D2dPanel? {
  let raw = @Roapi.ro_activate_instance(
    "Microsoft.UI.Xaml.Controls.SwapChainPanel",
  ) catch {
    _ => return None
  }
  let handle = c_d2d_panel_new(raw.raw())
  if handle == 0UL {
    ignore(raw.release())
    return None
  }
  Some({ raw, handle, px_w: 0, px_h: 0, scale: 1.0, last_hr: 0, })
}

///|
/// Size the swap chain for `w` x `h` DIPs at `scale`; `false` when the
/// size is empty or the device / swap chain cannot be created.
fn WinUI3D2dPanel::ensure(
  self : WinUI3D2dPanel,
  w : Double,
  h : Double,
  scale : Double,
  format~ : Int32 = 0,
) -> Bool {
  let (pw, ph) = @UiGpu.gpu_pixel_size(w, h, scale)
  if pw <= 0 || ph <= 0 {
    return false
  }
  let hr = c_d2d_panel_resize(self.handle, pw, ph, scale, format)
  self.last_hr = hr
  if hr < 0 {
    return false
  }
  self.px_w = pw
  self.px_h = ph
  self.scale = scale
  true
}

///|
/// Replay `ops` into the panel and present. Returns the HRESULT.
fn WinUI3D2dPanel::render_ops(
  self : WinUI3D2dPanel,
  ops : Array[D2dOp],
) -> Int32 {
  let hr = c_d2d_begin(self.handle)
  if hr < 0 {
    self.last_hr = hr
    return hr
  }
  d2d_execute(ops)
  let hr2 = c_d2d_end(self.handle)
  self.last_hr = hr2
  hr2
}

///|
fn WinUI3D2dPanel::clear(self : WinUI3D2dPanel) -> Unit {
  if self.px_w > 0 && self.px_h > 0 {
    self.last_hr = c_d2d_clear(self.handle)
  }
}

///|
fn WinUI3D2dPanel::presents(self : WinUI3D2dPanel) -> Int64 {
  c_d2d_presents(self.handle)
}

///|
fn WinUI3D2dPanel::last_ms(self : WinUI3D2dPanel) -> Double {
  c_d2d_last_ms(self.handle)
}

///|
fn WinUI3D2dPanel::total_ms(self : WinUI3D2dPanel) -> Double {
  c_d2d_total_ms(self.handle)
}

///|
fn WinUI3D2dPanel::free(self : WinUI3D2dPanel) -> Unit {
  c_d2d_panel_free(self.handle)
}

///|
/// `(has_device, adapter_name, is_warp)` of the shared D3D11 device
/// (created on first use).
fn d2d_device_info() -> (Bool, String, Bool) {
  let ok = c_d2d_device_ok() == 1
  (ok, c_d2d_adapter_name(), c_d2d_is_warp() == 1)
}

///|
/// Format an HRESULT as `0x8007000E`.
fn d2d_hr_hex(hr : Int32) -> String {
  let digits = "0123456789ABCDEF"
  let u = hr.reinterpret_as_uint()
  let buf = StringBuilder()
  buf.write_string("0x")
  for i = 7; i >= 0; i = i - 1 {
    let nib = ((u >> (i * 4)) & 0xFU).reinterpret_as_int()
    buf.write_char(digits.get_char(nib).unwrap_or('0'))
  }
  buf.to_string()
}
