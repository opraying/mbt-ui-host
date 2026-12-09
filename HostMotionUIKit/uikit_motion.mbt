///|
/// UIKit (iOS / iPadOS / visionOS) UI Motion compositor bridge (`UIKitMotion`)
/// implementing `@UiHostCore.HostMotionOps[Int32]` over `@MotionCa.CABackend`
/// with `centered_anchor = true` matching UIKit's default `anchorPoint = (0.5, 0.5)`.
///
/// Mount via `@HostUIKit.mount_window(window, app, props, setup=fn(s) {
///   ignore(@UiMotionUIKit.UIKitMotion::attach(s))
/// })`.

///|
/// Telemetry counters recorded by `UIKitMotion`.
#derive(Eq, Debug)
pub(all) struct UIKitMotionStats {
  frame_anims : Int32
  visual_anims : Int32
  enter_anims : Int32
  retire_anims : Int32
}

///|
pub impl Show for UIKitMotionStats with fn output(self, logger) {
  logger.write_string(
    "UIKitMotionStats(frame=\{self.frame_anims}, visual=\{self.visual_anims}, enter=\{self.enter_anims}, retire=\{self.retire_anims})",
  )
}

///|
/// Live Core Animation `MotionOps[Int32]` bridge for UIKit surfaces.
pub struct UIKitMotion {
  surface : @HostUIKit.UIKitSurface?
  backend : @MotionCa.CABackend
  priv mut frame_anims : Int32
  priv mut visual_anims : Int32
  priv mut enter_anims : Int32
  priv mut retire_anims : Int32
}

///|
fn resolve_surface_layer(
  surface : @HostUIKit.UIKitSurface,
  node_id : Int32,
  channel : @MotionLower.Channel,
) -> @QuartzCore.CALayer? {
  let target_view = match channel {
    BackgroundColor | CornerRadius | BorderWidth | BorderColor =>
      surface.surface_view_of(node_id)
    _ => surface.view_of(node_id)
  }
  match target_view {
    Some(v) => Some(v.layer())
    None => None
  }
}

///|
/// Convert `@UiHostCore.AnimTransition` into `@MotionCurve.Curve`.
pub fn curve_of_transition(
  tr : @UiHostCore.AnimTransition,
) -> @MotionCurve.Curve {
  @HostMotionCommon.curve_of_transition(tr)
}

///|
/// Construct a `UIKitMotion` over a custom layer resolver (useful for headless
/// Core Animation tests with centered `anchorPoint = (0.5, 0.5)` layers).
pub fn UIKitMotion::new(
  resolve_layer : (Int32, @MotionLower.Channel) -> @QuartzCore.CALayer?,
  clock_origin? : Double,
) -> UIKitMotion {
  let backend = @MotionCa.CABackend::new(
    resolve_layer,
    clock_origin?,
    centered_anchor=true,
  )
  {
    surface: None,
    backend,
    frame_anims: 0,
    visual_anims: 0,
    enter_anims: 0,
    retire_anims: 0,
  }
}

///|
/// Attach a Core Animation `UIKitMotion` compositor driver to `surface`,
/// registering `MotionOps[Int32]` via `surface.set_motion_ops(...)`.
pub fn UIKitMotion::attach(
  surface : @HostUIKit.UIKitSurface,
  clock_origin? : Double,
) -> UIKitMotion {
  let backend = @MotionCa.CABackend::new(
    fn(id, ch) { resolve_surface_layer(surface, id, ch) },
    clock_origin?,
    centered_anchor=true,
  )
  let host : UIKitMotion = {
    surface: Some(surface),
    backend,
    frame_anims: 0,
    visual_anims: 0,
    enter_anims: 0,
    retire_anims: 0,
  }
  surface.set_motion_ops(Some(host.motion_ops()))
  host
}

///|
/// Set the Core Animation playback speed on the surface's window layer
/// (`1.0` = real time, `0.35` = slow-motion inspection).
pub fn UIKitMotion::set_speed(self : UIKitMotion, speed : Double) -> Unit {
  if self.surface is Some(surface) {
    surface
    .window()
    .as_uiview()
    .layer()
    .as_camediatiming()
    .set_speed(speed.max(0.0))
  }
}

///|
/// Snapshot cumulative compositor delegation counters on `self`.
pub fn UIKitMotion::stats(self : UIKitMotion) -> UIKitMotionStats {
  {
    frame_anims: self.frame_anims,
    visual_anims: self.visual_anims,
    enter_anims: self.enter_anims,
    retire_anims: self.retire_anims,
  }
}

///|
/// Build the `@UiHostCore.HostMotionOps[Int32]` vtable backed by `self`.
pub fn UIKitMotion::motion_ops(
  self : UIKitMotion,
) -> @UiHostCore.HostMotionOps[Int32] {
  @UiHostCore.HostMotionOps::make(
    animate_frame=fn(node_id, from_rect, to_rect, tr) {
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      let changes = @HostMotionCommon.build_frame_changes(
        from_rect,
        to_rect,
        curve,
        centered_anchor=true,
      )
      if !changes.is_empty() {
        self.frame_anims += 1
        self.backend.apply(node_id, changes)
      }
    },
    animate_visuals=fn(node_id, prev_vis, next_vis, patch, tr) {
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      // UIKit layers already have anchorPoint=(0.5, 0.5) so centered transforms use (0, 0).
      let changes = @HostMotionCommon.build_visual_changes(
        prev_vis,
        next_vis,
        patch,
        curve,
        fn() { (0.0, 0.0) },
      )
      if !changes.is_empty() {
        self.visual_anims += 1
        self.backend.apply(node_id, changes)
      }
    },
    animate_presence_enter=fn(node_id, effect, tr) {
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      let changes = @HostMotionCommon.build_presence_changes(
        0.0, 0.0, effect, curve, true,
      )
      if !changes.is_empty() {
        self.enter_anims += 1
        self.backend.apply(node_id, changes)
      }
    },
    retire_node=fn(node_id, effect, tr, finalize) {
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return false
      }
      let changes = @HostMotionCommon.build_presence_changes(
        0.0, 0.0, effect, curve, false,
      )
      if changes.is_empty() {
        return false
      }
      let accepted = self.backend.retire(node_id, changes, finalize)
      if accepted {
        self.retire_anims += 1
      }
      accepted
    },
    presentation_frame=fn(node_id) {
      match self.backend.presentation_rect(node_id) {
        Some((x, y, w, h)) => Some(@Taffy.Rect::new(x~, y~, w~, h~))
        None => None
      }
    },
    cancel_node=fn(node_id) { self.backend.cancel(node_id) },
  )
}
