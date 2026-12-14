///|
/// Win32 motion: `@HostMotionSampler.PresentationMotion` sampled on
/// the surface frame timer (`schedule_frame`) and written to `@HostWin32.Win32Surface`'s
/// presentation layer: the child HWND frame (offset, scale about the centre, size) and its background brush; opacity and hit testing stay with the model; Windows "Animation effects" off snaps.
///
/// Mount via `@UiWin32.mount_window(..., motion=true)`, or attach in the `setup`
/// hook (`ignore(@HostMotionWin32.attach(s))`) so the ops exist before
/// `host_ops()` is captured.

///|
pub type Win32Motion = @HostMotionSampler.PresentationMotion

///|
pub type Win32MotionTarget = @HostMotionSampler.PresentationTarget

///|
pub type Win32MotionStats = @HostMotionSampler.PresentationMotionStats

///|
/// `Win32MotionTarget` writing to `surface`'s presentation layer.
pub fn surface_target(surface : @HostWin32.Win32Surface) -> Win32MotionTarget {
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
/// Attach a `Win32Motion` to `surface`, registering its `MotionOps[Int32]`
/// via `surface.set_motion_ops(...)`. Call before `surface.host_ops()` is
/// captured (the `setup` hook of `mount_window` / `mount_session`).
pub fn attach(surface : @HostWin32.Win32Surface) -> Win32Motion {
  let host = Win32Motion::new(surface_target(surface))
  surface.set_motion_ops(Some(host.motion_ops()))
  host
}
