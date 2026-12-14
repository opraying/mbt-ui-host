///|
/// WinUI3 motion: `@HostMotionSampler.PresentationMotion` sampled on
/// the WinUI frame clock (`CompositionTarget.Rendering`) and written to `@HostWinUI3.WinUI3Surface`'s
/// presentation layer: `UIElement.Opacity`, the composition-backed `UIElement.TransformMatrix`, `FrameworkElement.Width` / `Height` and `Border` / `Control` paint; Windows "Animation effects" off snaps.
///
/// Mount via `@UiWinUI3.mount_window(..., motion=true)`, or attach in the `setup`
/// hook (`ignore(@HostMotionWinUI3.attach(s))`) so the ops exist before
/// `host_ops()` is captured.

///|
pub type WinUI3Motion = @HostMotionSampler.PresentationMotion

///|
pub type WinUI3MotionTarget = @HostMotionSampler.PresentationTarget

///|
pub type WinUI3MotionStats = @HostMotionSampler.PresentationMotionStats

///|
/// `WinUI3MotionTarget` writing to `surface`'s presentation layer.
pub fn surface_target(
  surface : @HostWinUI3.WinUI3Surface,
) -> WinUI3MotionTarget {
  {
    model_frame: fn(id) { surface.model_frame_of(id) },
    set_opacity: fn(id, v) { surface.set_presentation_opacity(id, v) },
    set_transform: fn(id, m) { surface.set_presentation_transform(id, m) },
    set_size: fn(id, s) { surface.set_presentation_size(id, s) },
    set_paint: fn(id, bg, radius, bw, bc) {
      surface.set_presentation_paint(
        id,
        background?=bg,
        corner_radius?=radius,
        border_width?=bw,
        border_color?=bc,
      )
    },
    reset_paint: fn(id) { surface.reset_presentation_paint(id) },
    set_interactive: fn(id, on) { surface.set_presentation_interactive(id, on) },
    request_frame: fn(cb) { surface.request_frame(cb) },
    reduce_motion: fn() { surface.reduce_motion() },
  }
}

///|
/// Attach a `WinUI3Motion` to `surface`, registering its `MotionOps[Int32]`
/// via `surface.set_motion_ops(...)`. Call before `surface.host_ops()` is
/// captured (the `setup` hook of `mount_window` / `mount_session`).
pub fn attach(surface : @HostWinUI3.WinUI3Surface) -> WinUI3Motion {
  let host = WinUI3Motion::new(surface_target(surface))
  surface.set_motion_ops(Some(host.motion_ops()))
  host
}
