///|
/// AppKit UI Motion compositor bridge (`AppKitMotion`) implementing
/// `@UiHostCore.HostMotionOps[Int32]` over `@MotionCa.CABackend`.
///
/// Mount via `@HostAppKit.mount_window(window, app, props, setup=fn(s) {
///   ignore(@UiMotionAppKit.AppKitMotion::attach(s))
/// })`. Once attached, `UiNativeReconciler` writes instant final model values
/// and delegates layout FLIP residuals, Tailwind/transaction visual transitions,
/// `matched_geometry`, and delayed `retire` subtrees directly to Core Animation
/// with 0 main-thread `advance_frame` ticks.

///|
/// Telemetry counters recorded by `AppKitMotion` (used by `--verify-motion` and E2E tests).
#derive(Eq, Debug)
pub(all) struct MotionStats {
  frame_anims : Int32
  visual_anims : Int32
  enter_anims : Int32
  retire_anims : Int32
}

///|
pub impl Show for MotionStats with fn output(self, logger) {
  logger.write_string(
    "MotionStats(frame=\{self.frame_anims}, visual=\{self.visual_anims}, enter=\{self.enter_anims}, retire=\{self.retire_anims})",
  )
}

///|
/// Live Core Animation `MotionOps[Int32]` bridge bound to an `AppKitSurface`.
pub struct AppKitMotion {
  surface : @HostAppKit.AppKitSurface
  backend : @MotionCa.CABackend
  priv mut mirror_clock_origin : Double?
  priv mut frame_anims : Int32
  priv mut visual_anims : Int32
  priv mut enter_anims : Int32
  priv mut retire_anims : Int32
}

///|
fn resolve_surface_layer(
  surface : @HostAppKit.AppKitSurface,
  node_id : Int32,
  channel : @MotionLower.Channel,
) -> @QuartzCore.CALayer? {
  let target_view = match channel {
    BackgroundColor | CornerRadius | BorderWidth | BorderColor =>
      surface.surface_view_of(node_id)
    _ => surface.view_of(node_id)
  }
  match target_view {
    Some(v) => v.ensure_layer()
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
fn view_size_of(
  surface : @HostAppKit.AppKitSurface,
  node_id : Int32,
) -> (Double, Double) {
  match surface.view_of(node_id) {
    Some(v) => {
      let b = v.bounds()
      (b.size.width, b.size.height)
    }
    None => (0.0, 0.0)
  }
}

///|
/// Attach a Core Animation `AppKitMotion` compositor driver to `surface`,
/// registering `MotionOps[Int32]` via `surface.set_motion_ops(...)`.
pub fn AppKitMotion::attach(
  surface : @HostAppKit.AppKitSurface,
  clock_origin? : Double,
) -> AppKitMotion {
  let backend = @MotionCa.CABackend::new(
    fn(id, ch) { resolve_surface_layer(surface, id, ch) },
    clock_origin?,
  )
  let host : AppKitMotion = {
    surface,
    backend,
    mirror_clock_origin: clock_origin,
    frame_anims: 0,
    visual_anims: 0,
    enter_anims: 0,
    retire_anims: 0,
  }
  surface.set_motion_ops(Some(host.motion_ops()))
  host
}

///|
/// Override or clear the frozen test clock origin for both the main backend
/// and auxiliary `Bounds` mirror decoration layers (`None` = live window clock).
pub fn AppKitMotion::set_clock_origin(
  self : AppKitMotion,
  clock_origin : Double?,
) -> Unit {
  self.mirror_clock_origin = clock_origin
  self.backend.set_clock_origin(clock_origin)
}

///|
/// Set the Core Animation playback speed on the surface's root layer
/// (`1.0` = real time, `0.35` = slow-motion inspection).
pub fn AppKitMotion::set_speed(self : AppKitMotion, speed : Double) -> Unit {
  if self.surface.root_nsview().ensure_layer() is Some(layer) {
    layer.as_camediatiming().set_speed(speed.max(0.0))
  }
}

///|
/// Snapshot the cumulative compositor delegation counters on `self`.
pub fn AppKitMotion::stats(self : AppKitMotion) -> MotionStats {
  {
    frame_anims: self.frame_anims,
    visual_anims: self.visual_anims,
    enter_anims: self.enter_anims,
    retire_anims: self.retire_anims,
  }
}

///|
/// Build the `@UiHostCore.HostMotionOps[Int32]` vtable backed by `self`.
pub fn AppKitMotion::motion_ops(
  self : AppKitMotion,
) -> @UiHostCore.HostMotionOps[Int32] {
  @UiHostCore.HostMotionOps::make(
    animate_frame=fn(node_id, from_rect, to_rect, tr) {
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      let changes = @HostMotionCommon.build_frame_changes(
        from_rect, to_rect, curve,
      )
      if !changes.is_empty() {
        self.frame_anims += 1
        self.backend.apply(node_id, changes)
        let bounds_changes = changes.filter(fn(ch) { ch.channel is Bounds })
        if !bounds_changes.is_empty() {
          let mirrors = self.surface.bounds_mirror_layers_of(node_id)
          if !mirrors.is_empty() {
            let mirror_backend = @MotionCa.CABackend::new(
              fn(i, _ch) {
                let idx = i.to_int()
                if idx >= 0 && idx < mirrors.length() {
                  Some(mirrors[idx])
                } else {
                  None
                }
              },
              clock_origin?=self.mirror_clock_origin,
            )
            for idx in 0..<mirrors.length() {
              mirror_backend.apply(idx, bounds_changes)
            }
          }
        }
      }
    },
    animate_visuals=fn(node_id, prev_vis, next_vis, patch, tr) {
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      let changes = @HostMotionCommon.build_visual_changes(
        prev_vis,
        next_vis,
        patch,
        curve,
        fn() { view_size_of(self.surface, node_id) },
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
      let (w, h) = view_size_of(self.surface, node_id)
      let changes = @HostMotionCommon.build_presence_changes(
        w, h, effect, curve, true,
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
      let (w, h) = view_size_of(self.surface, node_id)
      let changes = @HostMotionCommon.build_presence_changes(
        w, h, effect, curve, false,
      )
      if changes.is_empty() {
        return false
      }
      if self.surface.view_of(node_id) is Some(view) {
        ignore(view.set_pointer_events(@AppKit.PointerEvents::None_))
        if view.layer() is Some(layer) {
          @QuartzCore.CATransaction::without_actions(fn() {
            layer.set_z_position(-100.0)
          })
        }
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
