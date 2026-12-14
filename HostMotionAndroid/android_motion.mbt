///|
/// Android motion bridge (`AndroidMotion`) implementing
/// `@UiHostCore.HostMotionOps[Int32]` for `@HostAndroid.AndroidSurface`.
///
/// Curves are sampled by the portable `@MotionUi.SamplerBackend` (the same
/// `@MotionCurve.Curve::progress` that Core Animation / WAAPI hosts play, so
/// springs, timing curves, additive residuals and retire lifecycles match
/// AppKit / UIKit / GTK / WinUI 3) on the display frame clock
/// (`AChoreographer` vsync via `AndroidSurface::request_frame`, only while
/// something animates). Each frame the sampled presentation is written to the
/// view:
///
/// - `Opacity` -> `View.setAlpha`
/// - `Position` (offset from the model frame) and `AffineTransform` -> the
///   view's translation / scale / rotation (render node, no layout pass)
/// - `Bounds` -> the view's layout size
/// - `BackgroundColor` / `CornerRadius` / `BorderWidth` / `BorderColor` ->
///   a `GradientDrawable` background
///
/// and the model value is restored once a channel settles. Retiring nodes stop
/// taking input. Reduce motion (animator duration scale 0) snaps.
///
/// Mount via `@UiAndroid.mount_activity(activity, props, setup=fn(s) {
///   ignore(@HostMotionAndroid.AndroidMotion::attach(s))
/// })` so the ops exist before `host_ops()` is captured.

///|
/// Telemetry counters recorded by `AndroidMotion`.
#derive(Eq, Debug)
pub(all) struct AndroidMotionStats {
  frame_anims : Int32
  visual_anims : Int32
  enter_anims : Int32
  retire_anims : Int32
  /// Frame-clock ticks that sampled the backend.
  frames : Int32
  /// Sampled `(node, channel)` values written to XAML.
  samples : Int32
  /// `(node, channel)` tracks animating right now.
  active : Int32
  /// Highest `active` seen.
  peak_active : Int32
}

///|
pub impl Show for AndroidMotionStats with fn output(self, logger) {
  logger.write_string(
    "AndroidMotionStats(frame=\{self.frame_anims}, visual=\{self.visual_anims}, enter=\{self.enter_anims}, retire=\{self.retire_anims}, frames=\{self.frames}, samples=\{self.samples}, active=\{self.active}, peak_active=\{self.peak_active})",
  )
}

///|
/// Where sampled presentation values go. `AndroidMotion::attach` wires it to a
/// `AndroidSurface`; tests pass a recording fake.
pub(all) struct AndroidMotionTarget {
  /// Model frame `(x, y, w, h)` in parent coordinates.
  model_frame : (Int32) -> (Double, Double, Double, Double)?
  /// `None` restores the model opacity.
  set_opacity : (Int32, Double?) -> Unit
  /// 2D affine `(a, b, c, d, e, f)`, node-local, top-left origin; `None` = identity.
  set_transform : (Int32, (Double, Double, Double, Double, Double, Double)?) -> Unit
  /// `None` restores the model size.
  set_size : (Int32, (Double, Double)?) -> Unit
  /// Background rgba, corner radius, border width, border rgba (`0..1`).
  set_paint : (
    Int32,
    (Double, Double, Double, Double)?,
    Double?,
    Double?,
    (Double, Double, Double, Double)?,
  ) -> Unit
  reset_paint : (Int32) -> Unit
  set_interactive : (Int32, Bool) -> Unit
  request_frame : ((Double) -> Unit) -> Unit
  reduce_motion : () -> Bool
}

///|
priv struct PaintAcc {
  mut bg : (Double, Double, Double, Double)?
  mut radius : Double?
  mut border_width : Double?
  mut border_color : (Double, Double, Double, Double)?
}

///|
/// Sampler-driven `MotionOps[Int32]` bridge for WinUI 3 surfaces.
pub struct AndroidMotion {
  surface : @HostAndroid.AndroidSurface?
  backend : @MotionUi.SamplerBackend
  priv target : AndroidMotionTarget
  priv pos_target : Map[Int32, (Double, Double)]
  priv pos_offset : Map[Int32, (Double, Double)]
  priv affine : Map[Int32, @MotionCore.Matrix]
  priv size_now : Map[Int32, (Double, Double)]
  priv live_keys : Map[(Int32, @MotionLower.Channel), Bool]
  priv keyframe_anims : Map[Int32, String]
  priv mut ticking : Bool
  priv mut last_ms : Double?
  priv mut speed_val : Double
  priv mut frame_anims : Int32
  priv mut visual_anims : Int32
  priv mut enter_anims : Int32
  priv mut retire_anims : Int32
  priv mut frames : Int32
  priv mut samples : Int32
  priv mut peak_active : Int32
}

///|
/// Convert `@UiHostCore.AnimTransition` into `@MotionCurve.Curve`.
pub fn curve_of_transition(
  tr : @UiHostCore.AnimTransition,
) -> @MotionCurve.Curve {
  @HostMotionCommon.curve_of_transition(tr)
}

///|
/// Construct a `AndroidMotion` writing presentation values through `target`.
pub fn AndroidMotion::new(target : AndroidMotionTarget) -> AndroidMotion {
  AndroidMotion::make(None, target)
}

///|
fn AndroidMotion::make(
  surface : @HostAndroid.AndroidSurface?,
  target : AndroidMotionTarget,
) -> AndroidMotion {
  {
    surface,
    backend: @MotionUi.SamplerBackend::new(),
    target,
    pos_target: Map([]),
    pos_offset: Map([]),
    affine: Map([]),
    size_now: Map([]),
    live_keys: Map([]),
    keyframe_anims: Map([]),
    ticking: false,
    last_ms: None,
    speed_val: 1.0,
    frame_anims: 0,
    visual_anims: 0,
    enter_anims: 0,
    retire_anims: 0,
    frames: 0,
    samples: 0,
    peak_active: 0,
  }
}

///|
/// `AndroidMotionTarget` writing to `surface`'s XAML elements.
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
pub fn AndroidMotion::attach(
  surface : @HostAndroid.AndroidSurface,
) -> AndroidMotion {
  let host = AndroidMotion::make(Some(surface), surface_target(surface))
  surface.set_motion_ops(Some(host.motion_ops()))
  host
}

///|
/// Playback speed (`1.0` = real time, `0.25` = slow motion for inspection).
pub fn AndroidMotion::set_speed(self : AndroidMotion, speed : Double) -> Unit {
  self.speed_val = if speed > 0.0 { speed } else { 1.0 }
}

///|
pub fn AndroidMotion::speed(self : AndroidMotion) -> Double {
  self.speed_val
}

///|
/// `true` while any channel animation is in flight.
pub fn AndroidMotion::has_active(self : AndroidMotion) -> Bool {
  self.backend.has_active()
}

///|
/// Active Tailwind keyframe animation recorded on `node` (not rendered yet).
pub fn AndroidMotion::active_keyframe_animation(
  self : AndroidMotion,
  node : Int32,
) -> String? {
  self.keyframe_anims.get(node)
}

///|
/// Snapshot cumulative counters and the live track count.
pub fn AndroidMotion::stats(self : AndroidMotion) -> AndroidMotionStats {
  {
    frame_anims: self.frame_anims,
    visual_anims: self.visual_anims,
    enter_anims: self.enter_anims,
    retire_anims: self.retire_anims,
    frames: self.frames,
    samples: self.samples,
    active: self.backend.active_count(),
    peak_active: self.peak_active,
  }
}

///|
fn AndroidMotion::write_transform(self : AndroidMotion, node : Int32) -> Unit {
  let (ox, oy) = self.pos_offset.get(node).unwrap_or((0.0, 0.0))
  match self.affine.get(node) {
    Some(m) =>
      (self.target.set_transform)(
        node,
        Some((m.a, m.b, m.c, m.d, m.e + ox, m.f + oy)),
      )
    None =>
      if ox == 0.0 && oy == 0.0 {
        (self.target.set_transform)(node, None)
      } else {
        (self.target.set_transform)(node, Some((1.0, 0.0, 0.0, 1.0, ox, oy)))
      }
  }
}

///|
/// Write sampled values to the target (one transform / paint write per node).
fn AndroidMotion::apply_updates(
  self : AndroidMotion,
  updates : Array[@MotionUi.SampledUpdate],
) -> Unit {
  let transform_dirty : Array[Int32] = []
  let paint : Map[Int32, PaintAcc] = Map([])
  let paint_of = fn(node : Int32) -> PaintAcc {
    match paint.get(node) {
      Some(p) => p
      None => {
        let p : PaintAcc = {
          bg: None,
          radius: None,
          border_width: None,
          border_color: None,
        }
        paint[node] = p
        p
      }
    }
  }
  for u in updates {
    let node = u.node
    let mut wrote = true
    match (u.channel, u.value) {
      (Opacity, Scalar(v)) => (self.target.set_opacity)(node, Some(v))
      (Position, Point(x, y)) => {
        let (tx, ty) = self.pos_target.get(node).unwrap_or((x, y))
        self.pos_offset[node] = (x - tx, y - ty)
        if !transform_dirty.contains(node) {
          transform_dirty.push(node)
        }
      }
      (AffineTransform, Affine(m)) => {
        self.affine[node] = m
        if !transform_dirty.contains(node) {
          transform_dirty.push(node)
        }
      }
      (Bounds, Point(w, h)) => {
        self.size_now[node] = (w, h)
        (self.target.set_size)(node, Some((w, h)))
      }
      (BackgroundColor, Rgba(r, g, b, a)) =>
        paint_of(node).bg = Some((r, g, b, a))
      (CornerRadius, Scalar(r)) => paint_of(node).radius = Some(r)
      (BorderWidth, Scalar(w)) => paint_of(node).border_width = Some(w)
      (BorderColor, Rgba(r, g, b, a)) =>
        paint_of(node).border_color = Some((r, g, b, a))
      _ => wrote = false
    }
    if wrote {
      self.samples += 1
    }
  }
  for node in transform_dirty {
    self.write_transform(node)
  }
  for node, p in paint {
    (self.target.set_paint)(
      node,
      p.bg,
      p.radius,
      p.border_width,
      p.border_color,
    )
  }
}

///|
/// Put the model value of a settled `(node, channel)` back on screen.
fn AndroidMotion::restore(
  self : AndroidMotion,
  node : Int32,
  channel : @MotionLower.Channel,
) -> Unit {
  match channel {
    Opacity => (self.target.set_opacity)(node, None)
    Position => {
      self.pos_offset.remove(node)
      self.pos_target.remove(node)
      self.write_transform(node)
    }
    AffineTransform => {
      self.affine.remove(node)
      self.write_transform(node)
    }
    Bounds => {
      self.size_now.remove(node)
      (self.target.set_size)(node, None)
    }
    BackgroundColor | CornerRadius | BorderWidth | BorderColor =>
      (self.target.reset_paint)(node)
    _ => ()
  }
}

///|
/// Drop all per-node presentation bookkeeping (node retired or cancelled).
fn AndroidMotion::forget(self : AndroidMotion, node : Int32) -> Unit {
  self.pos_target.remove(node)
  self.pos_offset.remove(node)
  self.affine.remove(node)
  self.size_now.remove(node)
  let stale : Array[(Int32, @MotionLower.Channel)] = []
  for key, _ in self.live_keys {
    if key.0 == node {
      stale.push(key)
    }
  }
  for key in stale {
    self.live_keys.remove(key)
  }
}

///|
/// Advance every track by `dt_sec` (scaled by `speed`), write the sampled
/// presentation, and restore channels that settled. Returns `has_active()`.
pub fn AndroidMotion::advance(self : AndroidMotion, dt_sec : Double) -> Bool {
  self.frames += 1
  let updates = self.backend.step(dt_sec.max(0.0) * self.speed_val)
  self.apply_updates(updates)
  let seen : Map[(Int32, @MotionLower.Channel), Bool] = Map([])
  for u in updates {
    seen[(u.node, u.channel)] = true
  }
  let settled : Array[(Int32, @MotionLower.Channel)] = []
  for key, _ in self.live_keys {
    if !seen.contains(key) {
      settled.push(key)
    }
  }
  let active = self.backend.has_active()
  if !active {
    // Everything emitted its landing value this step.
    for key, _ in seen {
      settled.push(key)
    }
  }
  self.live_keys.clear()
  if active {
    for key, _ in seen {
      self.live_keys[key] = true
    }
  }
  for key in settled {
    self.restore(key.0, key.1)
  }
  let n = self.backend.active_count()
  if n > self.peak_active {
    self.peak_active = n
  }
  active
}

///|
fn AndroidMotion::tick(self : AndroidMotion, now_ms : Double) -> Unit {
  let dt = match self.last_ms {
    Some(prev) => ((now_ms - prev) / 1000.0).max(0.0).min(0.1)
    None => 1.0 / 60.0
  }
  self.last_ms = Some(now_ms)
  if self.advance(dt) {
    (self.target.request_frame)(fn(t) { self.tick(t) })
  } else {
    self.ticking = false
    self.last_ms = None
  }
}

///|
fn AndroidMotion::ensure_ticking(self : AndroidMotion) -> Unit {
  if !self.ticking && self.backend.has_active() {
    self.ticking = true
    self.last_ms = None
    (self.target.request_frame)(fn(t) { self.tick(t) })
  }
}

///|
/// Show `node`'s first frame (its `from` values) right away, so the model
/// value written by the session never flashes before the first tick.
fn AndroidMotion::apply_now(self : AndroidMotion, node : Int32) -> Unit {
  let mine = self.backend.step(0.0).filter(fn(u) { u.node == node })
  self.apply_updates(mine)
  for u in mine {
    self.live_keys[(u.node, u.channel)] = true
  }
  let n = self.backend.active_count()
  if n > self.peak_active {
    self.peak_active = n
  }
  self.ensure_ticking()
}

///|
fn AndroidMotion::record_targets(
  self : AndroidMotion,
  node : Int32,
  changes : Array[@MotionUi.Change],
) -> Unit {
  for ch in changes {
    if ch.channel is Position && ch.to is Point(x, y) {
      self.pos_target[node] = (x, y)
    }
  }
}

///|
fn AndroidMotion::node_size(
  self : AndroidMotion,
  node : Int32,
) -> (Double, Double) {
  match self.size_now.get(node) {
    Some(s) => s
    None =>
      match (self.target.model_frame)(node) {
        Some((_, _, w, h)) => (w, h)
        None => (0.0, 0.0)
      }
  }
}

///|
fn AndroidMotion::start(
  self : AndroidMotion,
  node : Int32,
  changes : Array[@MotionUi.Change],
) -> Unit {
  self.record_targets(node, changes)
  self.backend.apply(node, changes)
  self.apply_now(node)
}

///|
/// Build the `@UiHostCore.HostMotionOps[Int32]` vtable backed by `self`.
pub fn AndroidMotion::motion_ops(
  self : AndroidMotion,
) -> @UiHostCore.HostMotionOps[Int32] {
  @UiHostCore.HostMotionOps::make(
    animate_frame=fn(node, from_rect, to_rect, tr) {
      if (self.target.reduce_motion)() {
        return
      }
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      let changes = @HostMotionCommon.build_frame_changes(
        from_rect, to_rect, curve,
      )
      if !changes.is_empty() {
        self.frame_anims += 1
        self.start(node, changes)
      }
    },
    animate_visuals=fn(node, prev_vis, next_vis, patch, tr) {
      if (self.target.reduce_motion)() {
        return
      }
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      let changes = @HostMotionCommon.build_visual_changes(
        prev_vis,
        next_vis,
        patch,
        curve,
        fn() { self.node_size(node) },
      )
      if !changes.is_empty() {
        self.visual_anims += 1
        self.start(node, changes)
      }
    },
    animate_presence_enter=fn(node, effect, tr) {
      if (self.target.reduce_motion)() {
        return
      }
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return
      }
      let (w, h) = self.node_size(node)
      let changes = @HostMotionCommon.build_presence_changes(
        w, h, effect, curve, true,
      )
      if !changes.is_empty() {
        self.enter_anims += 1
        self.start(node, changes)
      }
    },
    retire_node=fn(node, effect, tr, finalize) {
      if (self.target.reduce_motion)() {
        return false
      }
      let curve = curve_of_transition(tr)
      if curve.is_instant() {
        return false
      }
      let (w, h) = self.node_size(node)
      let changes = @HostMotionCommon.build_presence_changes(
        w, h, effect, curve, false,
      )
      if changes.is_empty() {
        return false
      }
      self.record_targets(node, changes)
      let accepted = self.backend.retire(node, changes, fn() {
        self.forget(node)
        finalize()
      })
      if accepted {
        self.retire_anims += 1
        (self.target.set_interactive)(node, false)
        self.apply_now(node)
      }
      accepted
    },
    presentation_frame=fn(node) {
      match (self.target.model_frame)(node) {
        Some((x, y, w, h)) => {
          let (ox, oy) = self.pos_offset.get(node).unwrap_or((0.0, 0.0))
          let (pw, ph) = self.size_now.get(node).unwrap_or((w, h))
          Some(@Taffy.Rect::new(x=x + ox, y=y + oy, w=pw, h=ph))
        }
        None => None
      }
    },
    cancel_node=fn(node) {
      self.keyframe_anims.remove(node)
      self.backend.cancel(node)
      let touched : Array[@MotionLower.Channel] = []
      for key, _ in self.live_keys {
        if key.0 == node {
          touched.push(key.1)
        }
      }
      for ch in touched {
        self.restore(node, ch)
      }
      if self.pos_offset.contains(node) || self.affine.contains(node) {
        self.pos_offset.remove(node)
        self.affine.remove(node)
        self.write_transform(node)
      }
      if self.size_now.contains(node) {
        self.size_now.remove(node)
        (self.target.set_size)(node, None)
      }
      self.forget(node)
    },
    sync_keyframe_animation=fn(node, raw_anim) {
      match @HostMotionCommon.parse_tailwind_keyframe(raw_anim) {
        Some(_) =>
          match raw_anim {
            Some(s) => self.keyframe_anims[node] = s
            None => self.keyframe_anims.remove(node)
          }
        None => self.keyframe_anims.remove(node)
      }
    },
  )
}
