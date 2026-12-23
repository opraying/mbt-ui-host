///|
/// Prop `pan_swipe`: two fingers moved sideways on a trackpad are a drag of the
/// view (`pan_start`, `pan_move`, `pan_end`, `pan_cancel`), without a press.
/// With `"pages"` only while the system lets swipes go between pages; with any
/// other text always.
priv struct ViewSwipe {
  between_pages : Bool
  emit : (@UiHostCore.HostEvent) -> Unit
  pan : @UiHostCore.PanRecognizer
  /// Where the fingers would be, had they moved the pointer.
  mut x : Double
  mut y : Double
  mut stage : SwipeStage
}

///|
priv enum SwipeStage {
  Idle
  Taken
  /// Went up or down first: the views around it have it to the end.
  Refused
}

///|
let view_swipes : Map[Int64, ViewSwipe] = Map([])

///|
/// The view that took the last swipe. What runs on after the fingers lift is
/// its own too, even when it takes no more swipes by then.
let swipe_taken_by : Ref[Int64?] = Ref(None)

///|
fn set_view_swipe_handler(
  view : @AppKit.NSView,
  how : String,
  emit : (@UiHostCore.HostEvent) -> Unit,
) -> Unit {
  let key = view.as_object().raw_ptr().addr()
  if view_swipes.get(key) is Some(prev) &&
    !how.is_empty() &&
    prev.between_pages == (how == "pages") {
    return
  }
  if how.is_empty() {
    if view_swipes.get(key) is Some(swipe) && swipe.pan.cancel() is Some((p, g)) {
      (swipe.emit)(Pan(p, g))
    }
    view_swipes.remove(key)
    return
  }
  ensure_callback_container_class(view)
  view_swipes[key] = {
    between_pages: how == "pages",
    emit,
    pan: @UiHostCore.PanRecognizer::new(
      config=@UiHostCore.PanConfig::make(threshold=0.0, axis=Horizontal),
    ),
    x: 0.0,
    y: 0.0,
    stage: Idle,
  }
}

///|
/// The view goes away, or to another node.
fn forget_view_swipe(view : @AppKit.NSView) -> Unit {
  if !view_swipes.is_empty() {
    view_swipes.remove(view.as_object().raw_ptr().addr())
  }
}

///|
fn view_swipe_of(view : @AppKit.NSView) -> ViewSwipe? {
  guard !view_swipes.is_empty() &&
    view_swipes.get(view.as_object().raw_ptr().addr()) is Some(swipe) else {
    return None
  }
  if swipe.between_pages &&
    !@AppKit.NSEvent::is_swipe_tracking_from_scroll_events_enabled() {
    return None
  }
  Some(swipe)
}

///|
/// A scroll view keeps the wheel events of an axis it does not scroll, unless
/// a view around it asks for them.
fn view_wants_swipes(
  r : @AppKit.NSResponder,
  axis : @AppKit.NSEventGestureAxis,
) -> Bool {
  axis == @AppKit.NSEventGestureAxis::horizontal() &&
  view_swipe_of(@AppKit.NSView::from_object(r.as_object())) is Some(_)
}

///|
/// Returns `true` when the view took the event as part of a swipe.
fn dispatch_view_swipe(view : @AppKit.NSView, ev : @AppKit.NSEvent) -> Bool {
  if view_swipes.is_empty() && swipe_taken_by.val is None {
    return false
  }
  let key = view.as_object().raw_ptr().addr()
  if !ev.momentum_phase().is_empty() {
    return swipe_taken_by.val == Some(key)
  }
  let phase = ev.phase()
  // A wheel with notches has no swipes.
  if phase.is_empty() {
    return false
  }
  guard view_swipe_of(view) is Some(swipe) else { return false }
  let at = view.convert_layer_point_from_view(ev.location_in_window())
  swipe.sample(
    key,
    if phase.contains(@AppKit.NSEventPhase::ended()) {
      End
    } else if phase.contains(@AppKit.NSEventPhase::cancelled()) {
      Cancel
    } else if phase.contains(@AppKit.NSEventPhase::began()) {
      Start
    } else {
      Move
    },
    at.x,
    at.y,
    ev.scrolling_delta_x(),
    ev.scrolling_delta_y(),
    ev.timestamp() * 1000.0,
  )
}

///|
fn ViewSwipe::sample(
  self : ViewSwipe,
  key : Int64,
  phase : @UiHostCore.PanPhase,
  x : Double,
  y : Double,
  dx : Double,
  dy : Double,
  time_ms : Double,
) -> Bool {
  let tell = fn(step : (@UiHostCore.PanPhase, @UiHostCore.PanGesture)?) {
    if step is Some((p, g)) {
      (self.emit)(Pan(p, g))
    }
  }
  if phase is Start {
    tell(self.pan.cancel())
    self.stage = Idle
    swipe_taken_by.val = None
  }
  if self.stage is Idle && phase is (Start | Move) && (dx != 0.0 || dy != 0.0) {
    if dx.abs() > dy.abs() {
      self.stage = Taken
      self.x = x
      self.y = y
      swipe_taken_by.val = Some(key)
      ignore(self.pan.on_down(x, y, time_ms))
    } else {
      self.stage = Refused
    }
  }
  let taken = self.stage is Taken
  if taken {
    self.x += dx
    self.y += dy
    match phase {
      Start | Move => tell(self.pan.on_move(self.x, self.y, time_ms))
      End => tell(self.pan.on_up(self.x, self.y, time_ms))
      Cancel => tell(self.pan.cancel())
    }
  }
  if phase is (End | Cancel) {
    self.stage = Idle
  }
  taken
}
