///|
/// Win32 motion: `@HostMotionSampler.PresentationMotion` sampled on
/// the surface frame timer (`schedule_frame`) and written to `@HostWin32.Win32Surface`'s
/// presentation layer: the child HWND frame (offset, scale about the centre, size) and its background brush; opacity and hit testing stay with the model; Windows "Animation effects" off snaps.
///
/// Mount via `@UiWin32.mount_window(..., motion=true)`, or attach in the `setup`
/// hook (`ignore(@HostMotionWin32.Win32Motion::attach(s))`) so the ops exist before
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
  @HostMotionSampler.presentation_target(surface)
}
