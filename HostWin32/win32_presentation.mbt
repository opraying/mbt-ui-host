///|
/// Presentation layer for compositor motion backends (`HostMotionWin32`).
///
/// The session writes terminal *model* values through `host_ops`
/// (`set_frame`, `apply_visuals`); a motion backend then overrides the
/// rendered *presentation* of a node for the duration of an animation and
/// restores the model when it settles. Child windows have no compositor
/// transform, so the presentation moves and resizes the window itself:
///
/// - position offset + affine transform: the window rect (translation and
///   axis scale; rotation and skew are not representable)
/// - size: the window size
/// - paint: the background fill
/// - opacity: not representable on child windows (ignored)
/// - hit testing: `EnableWindow` stays as is; retiring nodes keep input

///|
/// Presentation overrides of one node.
priv struct Win32Presentation {
  /// Offset added to the model translation (pure-translation transforms).
  mut offset : (Double, Double)
  /// Top-left-origin `(scale_x, scale_y, tx, ty)` replacing the model transform.
  mut affine : (Double, Double, Double, Double)?
  mut size : (Double, Double)?
  /// Model background saved while the fill is overridden.
  mut model_bg : @TailwindTokens.RgbaColor??
}

///|
fn Win32Surface::presentation_of(
  self : Win32Surface,
  id : Int32,
) -> Win32Presentation {
  match self.presentations.get(id) {
    Some(p) => p
    None => {
      let p : Win32Presentation = {
        offset: (0.0, 0.0),
        affine: None,
        size: None,
        model_bg: None,
      }
      self.presentations[id] = p
      p
    }
  }
}

///|
/// Drop `id`'s presentation entry once nothing overrides it.
fn Win32Surface::prune_presentation(self : Win32Surface, id : Int32) -> Unit {
  match self.presentations.get(id) {
    Some(p) if p.offset == (0.0, 0.0) &&
      p.affine is None &&
      p.size is None &&
      p.model_bg is None => self.presentations.remove(id)
    _ => ()
  }
}

///|
/// Frame inputs of `node` with its presentation applied:
/// `(w, h, translate_x, translate_y, scale_x, scale_y)`.
fn Win32Surface::presented_frame(
  self : Win32Surface,
  node : Win32Node,
) -> (Double, Double, Double, Double, Double, Double) {
  match self.presentations.get(node.id) {
    None =>
      (
        node.frame_w,
        node.frame_h,
        node.translate_x,
        node.translate_y,
        node.scale_x,
        node.scale_y,
      )
    Some(p) => {
      let (w, h) = p.size.unwrap_or((node.frame_w, node.frame_h))
      match p.affine {
        // `compute_win32_frame_px` scales about the centre.
        Some((sx, sy, tx, ty)) =>
          (w, h, tx + (w * sx - w) * 0.5, ty + (h * sy - h) * 0.5, sx, sy)
        None =>
          (
            w,
            h,
            node.translate_x + p.offset.0,
            node.translate_y + p.offset.1,
            node.scale_x,
            node.scale_y,
          )
      }
    }
  }
}

///|
/// Model frame `(x, y, w, h)` of `id` in its parent's coordinates (the last
/// `set_frame`), or `None` for an unknown node.
pub fn Win32Surface::model_frame_of(
  self : Win32Surface,
  id : Int32,
) -> (Double, Double, Double, Double)? {
  match self.nodes.get(id) {
    Some(n) if !n.disposed => Some((n.frame_x, n.frame_y, n.frame_w, n.frame_h))
    _ => None
  }
}

///|
/// Whether the OS "Animation effects" setting is off (reduce motion).
pub fn Win32Surface::reduce_motion(self : Win32Surface) -> Bool {
  ignore(self)
  @Winuser.is_reduce_motion_enabled()
}

///|
/// Run `cb(frame_ms)` on the next frame tick (the surface's 16 ms timer).
pub fn Win32Surface::request_frame(
  self : Win32Surface,
  cb : (Double) -> Unit,
) -> Unit {
  self.schedule_frame(cb)
}

///|
/// Opacity has no per-window equivalent on child windows: ignored.
pub fn Win32Surface::set_presentation_opacity(
  self : Win32Surface,
  id : Int32,
  opacity : Double?,
) -> Unit {
  ignore(self)
  ignore(id)
  ignore(opacity)
}

///|
/// Override the rendered 2D transform of `id` (`(a, b, c, d, e, f)` in
/// node-local points, origin at the top-left; `None` restores the model
/// transform). A pure translation offsets the model transform; otherwise the
/// axis scales and translation replace it (rotation and skew are dropped).
pub fn Win32Surface::set_presentation_transform(
  self : Win32Surface,
  id : Int32,
  m : (Double, Double, Double, Double, Double, Double)?,
) -> Unit {
  guard self.nodes.get(id) is Some(node) && !node.disposed else { return }
  let p = self.presentation_of(id)
  match m {
    None => {
      p.offset = (0.0, 0.0)
      p.affine = None
    }
    Some((1.0, 0.0, 0.0, 1.0, ox, oy)) => {
      p.offset = (ox, oy)
      p.affine = None
    }
    Some((a, b, c, d, e, f)) => {
      let sx = (a * a + b * b).sqrt()
      let sy = (c * c + d * d).sqrt()
      p.offset = (0.0, 0.0)
      p.affine = Some((sx, sy, e, f))
    }
  }
  self.prune_presentation(id)
  self.apply_node_frame(node)
}

///|
/// Override the rendered size of `id` (`None` restores the model size).
pub fn Win32Surface::set_presentation_size(
  self : Win32Surface,
  id : Int32,
  size : (Double, Double)?,
) -> Unit {
  guard self.nodes.get(id) is Some(node) && !node.disposed else { return }
  let p = self.presentation_of(id)
  p.size = size.map(fn(s) { (s.0.max(0.0), s.1.max(0.0)) })
  self.prune_presentation(id)
  self.apply_node_frame(node)
}

///|
fn win32_unit_rgba(
  c : (Double, Double, Double, Double),
) -> @TailwindTokens.RgbaColor {
  let byte = fn(v : Double) {
    (clamp_double(v, 0.0, 1.0) * 255.0 + 0.5).to_int()
  }
  let (r, g, b, a) = c
  @TailwindTokens.RgbaColor::rgba(byte(r), byte(g), byte(b), a=byte(a))
}

///|
/// Override the rendered background of `id` (`(r, g, b, a)` in `0..1`).
/// Corner radius and border animate in steps with the model (child windows
/// repaint them from the model).
pub fn Win32Surface::set_presentation_paint(
  self : Win32Surface,
  id : Int32,
  background? : (Double, Double, Double, Double),
  corner_radius? : Double,
  border_width? : Double,
  border_color? : (Double, Double, Double, Double),
) -> Unit {
  ignore(corner_radius)
  ignore(border_width)
  ignore(border_color)
  guard self.nodes.get(id) is Some(node) && !node.disposed else { return }
  guard background is Some(c) else { return }
  let p = self.presentation_of(id)
  if p.model_bg is None {
    p.model_bg = Some(node.visual_bg)
  }
  node.visual_bg = Some(win32_unit_rgba(c))
  win32_invalidate_hwnd(node.outer_hwnd())
}

///|
/// Restore the model background of `id`.
pub fn Win32Surface::reset_presentation_paint(
  self : Win32Surface,
  id : Int32,
) -> Unit {
  guard self.presentations.get(id) is Some(p) else { return }
  guard p.model_bg is Some(bg) else { return }
  p.model_bg = None
  self.prune_presentation(id)
  match self.nodes.get(id) {
    Some(node) if !node.disposed => {
      node.visual_bg = bg
      win32_invalidate_hwnd(node.outer_hwnd())
    }
    _ => ()
  }
}

///|
/// Child windows keep taking input while they retire: ignored.
pub fn Win32Surface::set_presentation_interactive(
  self : Win32Surface,
  id : Int32,
  interactive : Bool,
) -> Unit {
  ignore(self)
  ignore(id)
  ignore(interactive)
}

///|
pub impl @UiHostCore.PresentationHost for Win32Surface with fn model_frame_of(
  self,
  id,
) {
  Win32Surface::model_frame_of(self, id)
}

///|
pub impl @UiHostCore.PresentationHost for Win32Surface with fn set_presentation_opacity(
  self,
  id,
  v,
) {
  Win32Surface::set_presentation_opacity(self, id, v)
}

///|
pub impl @UiHostCore.PresentationHost for Win32Surface with fn set_presentation_transform(
  self,
  id,
  m,
) {
  Win32Surface::set_presentation_transform(self, id, m)
}

///|
pub impl @UiHostCore.PresentationHost for Win32Surface with fn set_presentation_size(
  self,
  id,
  s,
) {
  Win32Surface::set_presentation_size(self, id, s)
}

///|
pub impl @UiHostCore.PresentationHost for Win32Surface with fn set_presentation_paint_parts(
  self,
  id,
  bg,
  radius,
  bw,
  bc,
) {
  self.set_presentation_paint(
    id,
    background?=bg,
    corner_radius?=radius,
    border_width?=bw,
    border_color?=bc,
  )
}

///|
pub impl @UiHostCore.PresentationHost for Win32Surface with fn reset_presentation_paint(
  self,
  id,
) {
  Win32Surface::reset_presentation_paint(self, id)
}

///|
pub impl @UiHostCore.PresentationHost for Win32Surface with fn set_presentation_interactive(
  self,
  id,
  on,
) {
  Win32Surface::set_presentation_interactive(self, id, on)
}

///|
pub impl @UiHostCore.PresentationHost for Win32Surface with fn request_frame(
  self,
  cb,
) {
  Win32Surface::request_frame(self, cb)
}

///|
pub impl @UiHostCore.PresentationHost for Win32Surface with fn reduce_motion(
  self,
) {
  Win32Surface::reduce_motion(self)
}

///|
pub impl @UiHostCore.PresentationHost for Win32Surface with fn set_motion_ops(
  self,
  ops,
) {
  Win32Surface::set_motion_ops(self, ops)
}
