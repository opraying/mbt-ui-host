///|
/// Android motion: `@HostMotionSampler.PresentationMotion` sampled on
/// the Choreographer vsync (`post_vsync_frame`) and written to `@HostAndroid.AndroidSurface`'s
/// presentation layer: `View.setAlpha`, translation / rotation / scale, `LayoutParams` and a `GradientDrawable`; retiring views are disabled; the accessibility reduce-motion state snaps.
///
/// Mount via `@UiAndroid.mount_window(..., motion=true)`, or attach in the `setup`
/// hook (`ignore(@HostMotionAndroid.attach(s))`) so the ops exist before
/// `host_ops()` is captured.

///|
pub type AndroidMotion = @HostMotionSampler.PresentationMotion

///|
pub type AndroidMotionTarget = @HostMotionSampler.PresentationTarget

///|
pub type AndroidMotionStats = @HostMotionSampler.PresentationMotionStats

///|
/// `AndroidMotionTarget` writing to `surface`'s presentation layer.
pub fn surface_target(
  surface : @HostAndroid.AndroidSurface,
) -> AndroidMotionTarget {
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
/// Attach a `AndroidMotion` to `surface`, registering its `MotionOps[Int32]`
/// via `surface.set_motion_ops(...)`. Call before `surface.host_ops()` is
/// captured (the `setup` hook of `mount_window` / `mount_session`).
pub fn attach(surface : @HostAndroid.AndroidSurface) -> AndroidMotion {
  let host = AndroidMotion::new(surface_target(surface))
  surface.set_motion_ops(Some(host.motion_ops()))
  host
}
