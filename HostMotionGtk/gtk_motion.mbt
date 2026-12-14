///|
/// Gtk motion: `@HostMotionSampler.PresentationMotion` sampled on
/// the GTK frame clock (`gtk_widget_add_tick_callback`) and written to `@HostGtk.GtkSurface`'s
/// presentation layer: `gtk_widget_set_opacity`, the `GtkFixed` child transform (a GSK render transform, no relayout), the size request and a per-node CSS rule; retiring widgets drop `can-target`; `GTK_REDUCE_MOTION=1` snaps.
///
/// Mount via `@UiGtk.mount_window(..., motion=true)`, or attach in the `setup`
/// hook (`ignore(@HostMotionGtk.attach(s))`) so the ops exist before
/// `host_ops()` is captured.

///|
pub type GtkMotion = @HostMotionSampler.PresentationMotion

///|
pub type GtkMotionTarget = @HostMotionSampler.PresentationTarget

///|
pub type GtkMotionStats = @HostMotionSampler.PresentationMotionStats

///|
/// `GtkMotionTarget` writing to `surface`'s presentation layer.
pub fn surface_target(surface : @HostGtk.GtkSurface) -> GtkMotionTarget {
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
/// Attach a `GtkMotion` to `surface`, registering its `MotionOps[Int32]`
/// via `surface.set_motion_ops(...)`. Call before `surface.host_ops()` is
/// captured (the `setup` hook of `mount_window` / `mount_session`).
pub fn attach(surface : @HostGtk.GtkSurface) -> GtkMotion {
  let host = GtkMotion::new(surface_target(surface))
  surface.set_motion_ops(Some(host.motion_ops()))
  host
}
