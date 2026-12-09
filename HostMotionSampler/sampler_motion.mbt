///|
/// Cross-platform zero-FFI `UiNativeReconciler.MotionOps[Int32]` bridge
/// (`opraying/ui-native/UiMotionSampler`) backed by `@MotionUi.SamplerBackend`.
/// Works identically on `native` and `js` for Linux GTK4, Windows/Android fallback
/// hosts, and headless `UiNativeTesting` E2E verification.

///|
/// Telemetry counters recorded by `SamplerMotion`.
#derive(Eq, Debug)
pub(all) struct SamplerMotionStats {
  frame_anims : Int32
  visual_anims : Int32
  enter_anims : Int32
  retire_anims : Int32
}

///|
pub impl Show for SamplerMotionStats with fn output(self, logger) {
  logger.write_string(
    "SamplerMotionStats(frame=\{self.frame_anims}, visual=\{self.visual_anims}, enter=\{self.enter_anims}, retire=\{self.retire_anims})",
  )
}

///|
/// Cross-platform `MotionOps[Int32]` driver backed by `@MotionUi.SamplerBackend`.
pub struct SamplerMotion {
  backend : @MotionUi.SamplerBackend
  priv resolve_size : ((Int32) -> (Double, Double))?
  priv resolve_frame : ((Int32) -> @Taffy.Rect?)?
  priv mut frame_anims : Int32
  priv mut visual_anims : Int32
  priv mut enter_anims : Int32
  priv mut retire_anims : Int32
}

///|
/// Construct a `SamplerMotion` bridge. Optionally supply `resolve_frame` (used
/// as fallback for `presentation_frame` on nodes that have not animated yet,
/// e.g. `matched_geometry` source views) and/or `resolve_size` for centered
/// scale/rotation transforms.
pub fn SamplerMotion::new(
  resolve_size? : (Int32) -> (Double, Double),
  resolve_frame? : (Int32) -> @Taffy.Rect?,
) -> SamplerMotion {
  {
    backend: @MotionUi.SamplerBackend::new(),
    resolve_size,
    resolve_frame,
    frame_anims: 0,
    visual_anims: 0,
    enter_anims: 0,
    retire_anims: 0,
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
fn SamplerMotion::node_size(
  self : SamplerMotion,
  node_id : Int32,
) -> (Double, Double) {
  if self.resolve_size is Some(f) {
    return f(node_id)
  }
  match self.backend.presentation_rect(node_id) {
    Some((_, _, w, h)) => (w, h)
    None =>
      match self.resolve_frame {
        Some(f) =>
          match f(node_id) {
            Some(r) => (r.w, r.h)
            None => (0.0, 0.0)
          }
        None => (0.0, 0.0)
      }
  }
}

///|
/// Advance all active sampler tracks by `dt` seconds and return the merged
/// zero-layout visual updates for this frame.
pub fn SamplerMotion::step(
  self : SamplerMotion,
  dt : Double,
) -> Array[@MotionUi.SampledUpdate] {
  self.backend.step(dt)
}

///|
/// Return `true` while any channel animation is still in flight.
pub fn SamplerMotion::has_active(self : SamplerMotion) -> Bool {
  self.backend.has_active()
}

///|
/// Snapshot cumulative delegation counters on `self`.
pub fn SamplerMotion::stats(self : SamplerMotion) -> SamplerMotionStats {
  {
    frame_anims: self.frame_anims,
    visual_anims: self.visual_anims,
    enter_anims: self.enter_anims,
    retire_anims: self.retire_anims,
  }
}

///|
/// Build the `@UiHostCore.HostMotionOps[Int32]` vtable backed by `self`.
pub fn SamplerMotion::motion_ops(
  self : SamplerMotion,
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
        fn() { self.node_size(node_id) },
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
      let (w, h) = self.node_size(node_id)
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
      let (w, h) = self.node_size(node_id)
      let changes = @HostMotionCommon.build_presence_changes(
        w, h, effect, curve, false,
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
        None =>
          match self.resolve_frame {
            Some(f) => f(node_id)
            None => None
          }
      }
    },
    cancel_node=fn(node_id) { self.backend.cancel(node_id) },
  )
}
