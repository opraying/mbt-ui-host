///|
/// Pure-MoonBit macOS AppKit widget helpers: flipped frame-driven containers,
/// flipped scroll clip views, passthrough hairline borders, semantic
/// color/font/alignment resolvers, and Light/Dark-aware button & symbol styling.

///|
let passthrough_box_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
let interactive_view_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
priv struct InteractiveMouseState {
  handler : (@UiHostCore.HostEvent) -> Unit
  // True for button-role interactive views (RowButton & co.): these are
  // exposed to assistive tech as activatable elements and must answer
  // `accessibilityPerformPress` (and Space/Return when focused).
  ax_pressable : Bool
  // A view without handlers of its own leaves the mouse to what is around it.
  lets_through : () -> Bool
  mut passing : Bool
  mut active : Bool
  mut inside_press_rect : Bool
  mut cancelled : Bool
  mut cleared_hover : Bool
  mut has_drag_origin : Bool
  mut origin_win_x : Double
  mut origin_win_y : Double
  mut origin_local_x : Double
  mut origin_local_y : Double
  mut y_sign : Double
}

///|
let interactive_view_handlers : Map[Int64, InteractiveMouseState] = Map([])

///|
let active_interactive_press_count : Ref[Int32] = { val: 0, }

///|
priv struct PanContainerMouseState {
  handler : (@UiHostCore.HostEvent) -> Unit
  mut active : Bool
  mut origin_win_x : Double
  mut origin_win_y : Double
  mut origin_local_x : Double
  mut origin_local_y : Double
  mut y_sign : Double
}

///|
let pan_container_handlers : Map[Int64, PanContainerMouseState] = Map([])

///|
priv struct PressContainerMouseState {
  handler : (@UiHostCore.HostEvent) -> Unit
  /// Whether a mouse-down may start a press now (not disabled, hit-testable).
  accepts : () -> Bool
  mut active : Bool
  mut inside : Bool
}

///|
/// Plain container views whose node has its own `click` / `press` handler.
let press_container_handlers : Map[Int64, PressContainerMouseState] = Map([])

///|
let active_pan_container_count : Ref[Int32] = { val: 0, }

///|
let view_cursors : Map[Int64, @AppKit.NSCursor] = Map([])

///|
let view_drag_cursors : Map[Int64, @AppKit.NSCursor] = Map([])

///|
let view_zoom_handlers : Map[Int64, (@UiHostCore.HostEvent) -> Unit] = Map([])

///|
fn set_view_cursor(view : @AppKit.NSView, cursor : @AppKit.NSCursor?) -> Unit {
  if cursor is None && view_cursors.is_empty() {
    return
  }
  let key = view.as_object().raw_ptr().addr()
  match cursor {
    Some(c) => {
      view_cursors[key] = c
      view.set_cursor(c)
    }
    None => {
      let had = view_cursors.contains(key)
      view_cursors.remove(key)
      if had {
        view.clear_cursor()
      }
    }
  }
  match view.window() {
    Some(win) => win.invalidate_cursor_rects_for_view(view)
    None => ()
  }
}

///|
fn set_view_drag_cursor(
  view : @AppKit.NSView,
  cursor : @AppKit.NSCursor?,
) -> Unit {
  if cursor is None && view_drag_cursors.is_empty() {
    return
  }
  let key = view.as_object().raw_ptr().addr()
  match cursor {
    Some(c) => view_drag_cursors[key] = c
    None => view_drag_cursors.remove(key)
  }
}

///|
fn restore_cursor_after_drag(
  view : @AppKit.NSView,
  inside_bounds : Bool,
) -> Unit {
  if view_drag_cursors.is_empty() && view_cursors.is_empty() {
    return
  }
  let key = view.as_object().raw_ptr().addr()
  if !view_drag_cursors.contains(key) && !view_cursors.contains(key) {
    return
  }
  match view.window() {
    Some(win) => win.invalidate_cursor_rects_for_view(view)
    None => ()
  }
  if inside_bounds {
    match view_cursors.get(key) {
      Some(c) => {
        c.set()
        return
      }
      None => ()
    }
  }
  @AppKit.NSCursor::arrow().set()
}

///|
fn apply_active_drag_cursor(view : @AppKit.NSView) -> Unit {
  if view_drag_cursors.is_empty() && view_cursors.is_empty() {
    return
  }
  let key = view.as_object().raw_ptr().addr()
  match view_drag_cursors.get(key) {
    Some(c) => c.set()
    None =>
      match view_cursors.get(key) {
        Some(c) => c.set()
        None => ()
      }
  }
}

///|
fn set_view_zoom_handler(
  view : @AppKit.NSView,
  handler : ((@UiHostCore.HostEvent) -> Unit)?,
) -> Unit {
  if handler is None && view_zoom_handlers.is_empty() {
    return
  }
  let key = view.as_object().raw_ptr().addr()
  match handler {
    Some(cb) => {
      ensure_callback_container_class(view)
      view_zoom_handlers[key] = cb
    }
    None => view_zoom_handlers.remove(key)
  }
}

///|
fn nsevent_zoom_phase(ev : @AppKit.NSEvent) -> @UiHostCore.ZoomPhase {
  let ph = ev.phase()
  if ph.contains(@AppKit.NSEventPhase::began()) ||
    ph.contains(@AppKit.NSEventPhase::may_begin()) {
    Start
  } else if ph.contains(@AppKit.NSEventPhase::ended()) {
    End
  } else if ph.contains(@AppKit.NSEventPhase::cancelled()) {
    Cancel
  } else {
    Move
  }
}

///|
fn dispatch_view_magnify(view : @AppKit.NSView, ev : @AppKit.NSEvent) -> Bool {
  if view_zoom_handlers.is_empty() {
    return false
  }
  let key = view.as_object().raw_ptr().addr()
  guard view_zoom_handlers.get(key) is Some(cb) else { return false }
  let delta = ev.magnification()
  let pt = view.convert_layer_point_from_view(ev.location_in_window())
  let phase = nsevent_zoom_phase(ev)
  cb(
    @UiHostCore.HostEvent::zoom(
      @UiHostCore.ZoomGesture::make(
        phase~,
        source=Pinch,
        delta~,
        x=pt.x,
        y=pt.y,
      ),
    ),
  )
  true
}

///|
fn dispatch_view_cmd_wheel(view : @AppKit.NSView, ev : @AppKit.NSEvent) -> Bool {
  if !ev.modifier_flags().contains(@AppKit.NSEventModifierFlags::command()) {
    return false
  }
  if view_zoom_handlers.is_empty() {
    return false
  }
  let key = view.as_object().raw_ptr().addr()
  guard view_zoom_handlers.get(key) is Some(cb) else { return false }
  let raw_delta = if ev.has_precise_scrolling_deltas() {
    ev.scrolling_delta_y() * 0.005
  } else {
    ev.scrolling_delta_y() * 0.05
  }
  let delta = raw_delta.clamp(min=-0.5, max=0.5)
  let phase = nsevent_zoom_phase(ev)
  if delta != 0.0 || phase != Move {
    let pt = view.convert_layer_point_from_view(ev.location_in_window())
    cb(
      @UiHostCore.HostEvent::zoom(
        @UiHostCore.ZoomGesture::make(
          phase~,
          source=Wheel,
          delta~,
          x=pt.x,
          y=pt.y,
        ),
      ),
    )
  }
  true
}

///|
fn set_view_pan_handler(
  view : @AppKit.NSView,
  handler : ((@UiHostCore.HostEvent) -> Unit)?,
) -> Unit {
  if handler is None && pan_container_handlers.is_empty() {
    return
  }
  let key = view.as_object().raw_ptr().addr()
  match pan_container_handlers.get(key) {
    Some(prev) if prev.active =>
      if active_pan_container_count.val > 0 {
        active_pan_container_count.val -= 1
      }
    _ => ()
  }
  match handler {
    Some(cb) => {
      ensure_callback_container_class(view)
      pan_container_handlers[key] = {
        handler: cb,
        active: false,
        origin_win_x: 0.0,
        origin_win_y: 0.0,
        origin_local_x: 0.0,
        origin_local_y: 0.0,
        y_sign: -1.0,
      }
    }
    None => pan_container_handlers.remove(key)
  }
}

///|
/// Make a plain container view the press target for clicks inside it (its
/// node has its own `click` / `press` handler; `HostOps::set_handled_events`).
/// Mouse-down / mouse-up then emit `PressIn` / `PressOut` / `Press` and the
/// click is consumed here instead of travelling up the responder chain to an
/// ancestor button (native dispatch is target-only, like React Native).
fn set_view_press_handler(
  view : @AppKit.NSView,
  handler : ((@UiHostCore.HostEvent) -> Unit)?,
  accepts? : () -> Bool,
) -> Unit {
  if handler is None && press_container_handlers.is_empty() {
    return
  }
  let key = view.as_object().raw_ptr().addr()
  match handler {
    Some(cb) => {
      ensure_callback_container_class(view)
      press_container_handlers[key] = {
        handler: cb,
        accepts: accepts.unwrap_or(fn() { true }),
        active: false,
        inside: false,
      }
    }
    None => press_container_handlers.remove(key)
  }
}

///|
fn view_has_press_handler(view : @AppKit.NSView) -> Bool {
  !press_container_handlers.is_empty() &&
  press_container_handlers.contains(view.as_object().raw_ptr().addr())
}

///|
/// Drive a press-target container's press cycle (`phase`: 0 down, 1 drag,
/// 2 up). Returns `true` when the view consumed the mouse event.
fn dispatch_container_press_mouse(
  view : @AppKit.NSView,
  ev : @AppKit.NSEvent,
  phase : Int32,
) -> Bool {
  if press_container_handlers.is_empty() {
    return false
  }
  let key = view.as_object().raw_ptr().addr()
  guard press_container_handlers.get(key) is Some(st) else { return false }
  let pt = view.convert_layer_point_from_view(ev.location_in_window())
  match phase {
    0 => {
      if !(st.accepts)() {
        return false
      }
      st.active = true
      st.inside = true
      (st.handler)(PressIn)
    }
    1 => {
      if !st.active {
        return false
      }
      let now_in = point_in_view_bounds(view, pt)
      if now_in != st.inside {
        st.inside = now_in
        (st.handler)(if now_in { PressIn } else { PressOut })
      }
    }
    _ => {
      if !st.active {
        return false
      }
      st.active = false
      let was_in = st.inside
      st.inside = false
      if was_in {
        (st.handler)(PressOut)
      }
      if point_in_view_bounds(view, pt) {
        (st.handler)(Press)
      }
    }
  }
  true
}

///|
/// Take a press on a container back: Escape, or the window lost the keyboard.
fn cancel_container_presses() -> Bool {
  let mut any = false
  for _, st in press_container_handlers {
    if st.active {
      st.active = false
      any = true
      if st.inside {
        st.inside = false
        (st.handler)(PressOut)
      }
    }
  }
  any
}

///|
/// The view Space is held on.
let space_press : Ref[@AppKit.NSView?] = { val: None, }

///|
/// Space or Return on a focused button. As in a browser Return presses at once,
/// Space when it is let go, and the button looks pressed until then; keys that
/// repeat press nothing more. `false` when the view is no button.
fn dispatch_interactive_key_press(
  view : @AppKit.NSView,
  space~ : Bool,
  repeats~ : Bool,
) -> Bool {
  guard interactive_view_handlers.get(view.as_object().raw_ptr().addr())
    is Some(st) &&
    st.ax_pressable else {
    return false
  }
  if repeats || st.active || st.cancelled {
    return true
  }
  if !space {
    return dispatch_interactive_ax_press(view)
  }
  st.active = true
  active_interactive_press_count.val += 1
  st.inside_press_rect = true
  space_press.val = Some(view)
  (st.handler)(PressIn)
  true
}

///|
/// Space is let go on `view`, or (`press=false`) `view` lost the keyboard while
/// it was held. `false` when it was not held there.
fn end_space_press(view : @AppKit.NSView, press~ : Bool) -> Bool {
  let key = view.as_object().raw_ptr().addr()
  guard space_press.val is Some(held) &&
    held.as_object().raw_ptr().addr() == key else {
    return false
  }
  space_press.val = None
  guard interactive_view_handlers.get(key) is Some(st) else { return true }
  let was_active = st.active
  st.active = false
  st.cancelled = false
  st.inside_press_rect = false
  if was_active {
    if active_interactive_press_count.val > 0 {
      active_interactive_press_count.val -= 1
    }
    (st.handler)(PressOut)
    if press {
      (st.handler)(Press)
    }
  }
  true
}

///|
/// The view that has the mouse button. AppKit gives a drag to the view it began
/// in, but forgets it once that view leaves its superview, also when it is only
/// put at another place among its siblings: `detached` says that happened.
priv struct MousePress {
  mut view : @AppKit.NSView?
  mut detached : Bool
}

///|
let mouse_press : MousePress = { view: None, detached: false, }

///|
/// Call before `view` leaves its superview.
fn note_view_detached(view : @AppKit.NSView) -> Unit {
  if mouse_press.view is Some(pressed) && pressed.is_descendant_of(view) {
    mouse_press.detached = true
  }
}

///|
/// Give a drag or release that AppKit has no view for any more to the pressed
/// view. `true` when it was.
fn forward_detached_drag(ev : @AppKit.NSEvent) -> Bool {
  guard mouse_press.detached && mouse_press.view is Some(view) else {
    return false
  }
  let up = ev.type_() == @AppKit.NSEventType::left_mouse_up()
  let phase = if up { 2 } else { 1 }
  if up {
    mouse_press.view = None
    mouse_press.detached = false
  }
  dispatch_view_input_mouse(view, ev, phase)
  if !dispatch_interactive_mouse(view, ev, phase) {
    ignore(dispatch_container_pan_mouse(view, ev, phase))
    ignore(dispatch_container_press_mouse(view, ev, phase))
  }
  true
}

///|
/// Escape while the button is down takes the press or drag back. `false` when
/// there is none.
fn cancel_press_with_key() -> Bool {
  let container = cancel_container_presses()
  if active_interactive_press_count.val <= 0 &&
    active_pan_container_count.val <= 0 {
    return container
  }
  cancel_all_interactive_presses()
  true
}

///|
fn cancel_interactive_press_for_view(view : @AppKit.NSView) -> Unit {
  if active_interactive_press_count.val == 0 {
    return
  }
  let key = view.as_object().raw_ptr().addr()
  match interactive_view_handlers.get(key) {
    Some(st) if st.active && !st.cancelled => {
      st.cancelled = true
      st.active = false
      if active_interactive_press_count.val > 0 {
        active_interactive_press_count.val -= 1
      }
      let was_in = st.inside_press_rect
      st.inside_press_rect = false
      st.cleared_hover = false
      st.has_drag_origin = false
      if was_in {
        (st.handler)(PressOut)
      }
      (st.handler)(PointerCancel)
      restore_cursor_after_drag(view, true)
    }
    _ => ()
  }
  match pan_container_handlers.get(key) {
    Some(st) if st.active => {
      st.active = false
      if active_pan_container_count.val > 0 {
        active_pan_container_count.val -= 1
      }
      (st.handler)(PointerCancel)
      restore_cursor_after_drag(view, true)
    }
    _ => ()
  }
}

///|
fn cancel_all_interactive_presses() -> Unit {
  ignore(cancel_container_presses())
  if active_interactive_press_count.val <= 0 &&
    active_pan_container_count.val <= 0 {
    return
  }
  if active_interactive_press_count.val > 0 {
    for _, st in interactive_view_handlers {
      if st.active && !st.cancelled {
        st.cancelled = true
        st.active = false
        let was_in = st.inside_press_rect
        st.inside_press_rect = false
        st.cleared_hover = false
        st.has_drag_origin = false
        if was_in {
          (st.handler)(PressOut)
        }
        (st.handler)(PointerCancel)
      }
    }
    active_interactive_press_count.val = 0
  }
  if active_pan_container_count.val > 0 {
    for _, st in pan_container_handlers {
      if st.active {
        st.active = false
        (st.handler)(PointerCancel)
      }
    }
    active_pan_container_count.val = 0
  }
}

///|
/// Desktop mouse `PressRect`: view bounds expanded by symmetric retention slop
/// (`left=14, top=14, right=14, bottom=14`), absorbing small pointer jitter while
/// releasing crisply when dragging downward off a button.
fn point_in_press_rect(
  view : @AppKit.NSView,
  pt : @CoreFoundation.CGPoint,
) -> Bool {
  let b = view.bounds()
  pt.x >= b.origin.x - 14.0 &&
  pt.x <= b.origin.x + b.size.width + 14.0 &&
  pt.y >= b.origin.y - 14.0 &&
  pt.y <= b.origin.y + b.size.height + 14.0
}

///|
fn point_in_view_bounds(
  view : @AppKit.NSView,
  pt : @CoreFoundation.CGPoint,
) -> Bool {
  let b = view.bounds()
  pt.x >= b.origin.x &&
  pt.x <= b.origin.x + b.size.width &&
  pt.y >= b.origin.y &&
  pt.y <= b.origin.y + b.size.height
}

///|
fn dispatch_interactive_mouse(
  view : @AppKit.NSView,
  ev : @AppKit.NSEvent,
  phase : Int32,
) -> Bool {
  let key = view.as_object().raw_ptr().addr()
  guard interactive_view_handlers.get(key) is Some(st) else { return false }
  if phase == 0 {
    st.passing = (st.lets_through)()
  }
  if st.passing {
    return false
  }
  let win_pt = ev.location_in_window()
  let t = ev.timestamp() * 1000.0
  match phase {
    0 => {
      let pt = view.convert_layer_point_from_view(win_pt)
      if !st.active {
        st.active = true
        active_interactive_press_count.val += 1
      }
      st.inside_press_rect = true
      st.cancelled = false
      st.cleared_hover = false
      st.has_drag_origin = true
      st.origin_win_x = win_pt.x
      st.origin_win_y = win_pt.y
      st.origin_local_x = pt.x
      st.origin_local_y = pt.y
      st.y_sign = if view.is_flipped() { -1.0 } else { 1.0 }
      mouse_press.view = Some(view)
      mouse_press.detached = false
      (st.handler)(PressIn)
      apply_active_drag_cursor(view)
      (st.handler)(PointerDown(pt.x, pt.y, t))
    }
    1 => {
      let pt = if st.has_drag_origin {
        @CoreFoundation.CGPoint::new(
          st.origin_local_x + (win_pt.x - st.origin_win_x),
          st.origin_local_y + st.y_sign * (win_pt.y - st.origin_win_y),
        )
      } else {
        view.convert_layer_point_from_view(win_pt)
      }
      if st.active && !st.cancelled {
        let now_in = point_in_press_rect(view, pt)
        if st.inside_press_rect && !now_in {
          st.inside_press_rect = false
          st.cleared_hover = true
          // Clear hover BEFORE PressOut so the button transitions directly from
          // active to neutral idle instead of lifting into hover and dropping on mouseUp.
          (st.handler)(Hover(false))
          (st.handler)(PressOut)
        } else if !st.inside_press_rect && now_in {
          st.inside_press_rect = true
          if st.cleared_hover && point_in_view_bounds(view, pt) {
            st.cleared_hover = false
            (st.handler)(Hover(true))
          }
          (st.handler)(PressIn)
        }
      }
      apply_active_drag_cursor(view)
      (st.handler)(PointerMove(pt.x, pt.y, t))
    }
    _ => {
      let pt = if st.has_drag_origin {
        @CoreFoundation.CGPoint::new(
          st.origin_local_x + (win_pt.x - st.origin_win_x),
          st.origin_local_y + st.y_sign * (win_pt.y - st.origin_win_y),
        )
      } else {
        view.convert_layer_point_from_view(win_pt)
      }
      mouse_press.view = None
      mouse_press.detached = false
      let was_active = st.active
      let was_in = st.inside_press_rect
      let was_cancelled = st.cancelled
      if st.active {
        st.active = false
        if active_interactive_press_count.val > 0 {
          active_interactive_press_count.val -= 1
        }
      }
      st.inside_press_rect = false
      st.cancelled = false
      st.cleared_hover = false
      st.has_drag_origin = false
      (st.handler)(PointerUp(pt.x, pt.y, t))
      let in_bounds = point_in_view_bounds(view, pt)
      restore_cursor_after_drag(view, in_bounds)
      if was_active && !was_cancelled {
        let release_in = point_in_press_rect(view, pt)
        if !in_bounds {
          (st.handler)(Hover(false))
        }
        if was_in {
          (st.handler)(PressOut)
        }
        if release_in {
          (st.handler)(Press)
        }
      } else if !in_bounds {
        (st.handler)(Hover(false))
      }
    }
  }
  true
}

///|
fn dispatch_container_pan_mouse(
  view : @AppKit.NSView,
  ev : @AppKit.NSEvent,
  phase : Int32,
) -> Bool {
  let key = view.as_object().raw_ptr().addr()
  guard pan_container_handlers.get(key) is Some(st) else { return false }
  let win_pt = ev.location_in_window()
  let t = ev.timestamp() * 1000.0
  match phase {
    0 => {
      let pt = view.convert_layer_point_from_view(win_pt)
      if !st.active {
        st.active = true
        active_pan_container_count.val += 1
      }
      st.origin_win_x = win_pt.x
      st.origin_win_y = win_pt.y
      st.origin_local_x = pt.x
      st.origin_local_y = pt.y
      st.y_sign = if view.is_flipped() { -1.0 } else { 1.0 }
      mouse_press.view = Some(view)
      mouse_press.detached = false
      apply_active_drag_cursor(view)
      (st.handler)(PointerDown(pt.x, pt.y, t))
    }
    1 => {
      if !st.active {
        return false
      }
      let pt = @CoreFoundation.CGPoint::new(
        st.origin_local_x + (win_pt.x - st.origin_win_x),
        st.origin_local_y + st.y_sign * (win_pt.y - st.origin_win_y),
      )
      apply_active_drag_cursor(view)
      (st.handler)(PointerMove(pt.x, pt.y, t))
    }
    _ => {
      if !st.active {
        return false
      }
      let pt = @CoreFoundation.CGPoint::new(
        st.origin_local_x + (win_pt.x - st.origin_win_x),
        st.origin_local_y + st.y_sign * (win_pt.y - st.origin_win_y),
      )
      st.active = false
      mouse_press.view = None
      mouse_press.detached = false
      if active_pan_container_count.val > 0 {
        active_pan_container_count.val -= 1
      }
      (st.handler)(PointerUp(pt.x, pt.y, t))
      restore_cursor_after_drag(view, point_in_view_bounds(view, pt))
    }
  }
  true
}

///|
let overflow_hit_views : Map[Int64, Bool] = Map([])

///|
let overflow_hit_subview_scans : Ref[Int32] = { val: 0, }

///|
fn set_view_has_overflow_hit(view : @AppKit.NSView, has : Bool) -> Unit {
  view.set_container_overflow_hit(has)
  if !has && overflow_hit_views.is_empty() {
    ignore(overflow_hit_subview_scans.val)
    return
  }
  let key = view.as_object().raw_ptr().addr()
  if has {
    overflow_hit_views[key] = true
  } else {
    overflow_hit_views.remove(key)
  }
}

///|

///|
/// Synthesize a full press cycle (PressIn -> Press -> PressOut) through
/// the view's interactive handler for assistive-tech activation
/// (`accessibilityPerformPress`) and keyboard activation (Space/Return
/// while focused). Returns `false` when the view has no pressable
/// handler, so callers fall back to the superclass implementation.
fn dispatch_interactive_ax_press(view : @AppKit.NSView) -> Bool {
  let key = view.as_object().raw_ptr().addr()
  match interactive_view_handlers.get(key) {
    Some(st) if st.ax_pressable && !st.cancelled => {
      if !st.active {
        st.active = true
        active_interactive_press_count.val += 1
      }
      (st.handler)(PressIn)
      (st.handler)(Press)
      (st.handler)(PressOut)
      st.active = false
      if active_interactive_press_count.val > 0 {
        active_interactive_press_count.val -= 1
      }
      true
    }
    _ => false
  }
}

///|
fn make_interactive_flipped_view(
  on_event : (@UiHostCore.HostEvent) -> Unit,
  track_pointer~ : Bool = true,
  role_button~ : Bool = false,
  lets_through~ : () -> Bool = fn() { false },
) -> (@AppKit.NSView, @Objc2Runtime.Subscription) {
  let decl = match interactive_view_decl.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "MbtUiAppKitInteractiveView_\{@Objc2Runtime.image_id()}",
          Some(@AppKit.NSView::flipped_container_class()),
        ).with_const_bool("mouseDownCanMoveWindow", false)
        |> @AppKit.NSResponder::on_magnify_with_event(fn(r, ev) {
          let view = @AppKit.NSView::from_object(r.as_object())
          if !dispatch_view_input_magnify(view, ev) &&
            !dispatch_view_magnify(view, ev) {
            if interactive_view_decl.val is Some(cls) {
              cls.call_super_void_id(
                r.as_object(),
                "magnifyWithEvent:",
                Some(ev.as_object()),
              )
            }
          }
        })
        |> @AppKit.NSResponder::on_wants_forwarded_scroll_events_for_axis(
          view_wants_swipes,
        )
        |> @AppKit.NSResponder::on_wants_scroll_events_for_swipe_tracking_on_axis(
          view_wants_swipes,
        )
        |> @AppKit.NSResponder::on_scroll_wheel(fn(r, ev) {
          let view = @AppKit.NSView::from_object(r.as_object())
          if !dispatch_view_swipe(view, ev) &&
            !dispatch_view_input_wheel(view, ev) &&
            !dispatch_view_cmd_wheel(view, ev) {
            if interactive_view_decl.val is Some(cls) {
              cls.call_super_void_id(
                r.as_object(),
                "scrollWheel:",
                Some(ev.as_object()),
              )
            }
          }
        })
        |> @AppKit.NSResponder::on_mouse_down(fn(r, ev) {
          dispatch_view_input_mouse(
            @AppKit.NSView::from_object(r.as_object()),
            ev,
            0,
          )
          if !dispatch_interactive_mouse(
              @AppKit.NSView::from_object(r.as_object()),
              ev,
              0,
            ) {
            if interactive_view_decl.val is Some(cls) {
              cls.call_super_void_id(
                r.as_object(),
                "mouseDown:",
                Some(ev.as_object()),
              )
            }
          }
        })
        |> @AppKit.NSResponder::on_mouse_dragged(fn(r, ev) {
          dispatch_view_input_mouse(
            @AppKit.NSView::from_object(r.as_object()),
            ev,
            1,
          )
          if !dispatch_interactive_mouse(
              @AppKit.NSView::from_object(r.as_object()),
              ev,
              1,
            ) {
            if interactive_view_decl.val is Some(cls) {
              cls.call_super_void_id(
                r.as_object(),
                "mouseDragged:",
                Some(ev.as_object()),
              )
            }
          }
        })
        |> @AppKit.NSResponder::on_mouse_up(fn(r, ev) {
          dispatch_view_input_mouse(
            @AppKit.NSView::from_object(r.as_object()),
            ev,
            2,
          )
          if !dispatch_interactive_mouse(
              @AppKit.NSView::from_object(r.as_object()),
              ev,
              2,
            ) {
            if interactive_view_decl.val is Some(cls) {
              cls.call_super_void_id(
                r.as_object(),
                "mouseUp:",
                Some(ev.as_object()),
              )
            }
          }
        })
        |> @AppKit.NSAccessibility::on_accessibility_perform_press(fn(me) {
          dispatch_interactive_ax_press(
            @AppKit.NSView::from_object(me.as_object()),
          )
        })
        |> @AppKit.NSResponder::on_key_down(fn(r, ev) {
          if dispatch_view_input_key(
              @AppKit.NSView::from_object(r.as_object()),
              ev,
              true,
            ) {
            return
          }
          let kc = ev.key_code()
          let chars = ev.characters_ignoring_modifiers().unwrap_or("")
          if (
              kc == 49 ||
              kc == 36 ||
              kc == 76 ||
              chars == " " ||
              chars == "\r" ||
              chars == "\n"
            ) &&
            dispatch_interactive_key_press(
              @AppKit.NSView::from_object(r.as_object()),
              space=kc == 49 || chars == " ",
              repeats=ev.is_a_repeat(),
            ) {
            ()
          } else if interactive_view_decl.val is Some(cls) {
            cls.call_super_void_id(
              r.as_object(),
              "keyDown:",
              Some(ev.as_object()),
            )
          }
        })
        |> @AppKit.NSResponder::on_key_up(fn(r, ev) {
          if !dispatch_view_input_key(
              @AppKit.NSView::from_object(r.as_object()),
              ev,
              false,
            ) &&
            !(ev.key_code() == 49 &&
            end_space_press(
              @AppKit.NSView::from_object(r.as_object()),
              press=true,
            )) {
            if interactive_view_decl.val is Some(cls) {
              cls.call_super_void_id(
                r.as_object(),
                "keyUp:",
                Some(ev.as_object()),
              )
            }
          }
        })
        |> @AppKit.NSResponder::on_accepts_first_responder(fn(r) {
          if view_accepts_input_focus(
              @AppKit.NSView::from_object(r.as_object()),
            ) {
            true
          } else {
            match interactive_view_decl.val {
              Some(cls) =>
                cls.call_super_bool(r.as_object(), "acceptsFirstResponder")
              None => false
            }
          }
        })
        |> @AppKit.NSResponder::on_become_first_responder(fn(r) {
          let ok = match interactive_view_decl.val {
            Some(cls) =>
              cls.call_super_bool(r.as_object(), "becomeFirstResponder")
            None => true
          }
          if ok {
            dispatch_view_input_focus(
              @AppKit.NSView::from_object(r.as_object()),
              true,
            )
          }
          ok
        })
        |> @AppKit.NSResponder::on_resign_first_responder(fn(r) {
          let ok = match interactive_view_decl.val {
            Some(cls) =>
              cls.call_super_bool(r.as_object(), "resignFirstResponder")
            None => true
          }
          if ok {
            dispatch_view_input_focus(
              @AppKit.NSView::from_object(r.as_object()),
              false,
            )
          }
          ok
        })
      interactive_view_decl.val = Some(d)
      d
    }
  }
  let view = match decl.instance() {
    Some(obj) => @AppKit.NSView::from_object(obj)
    None => make_flipped_container_view()
  }
  view.set_translates_autoresizing_mask_into_constraints(false)
  view.set_autoresizes_subviews(false)
  ignore(view.set_first_mouse_behavior(@AppKit.FirstMouseBehavior::Accept))
  let key = view.as_object().raw_ptr().addr()
  interactive_view_handlers[key] = {
    handler: on_event,
    ax_pressable: role_button,
    lets_through,
    passing: false,
    active: false,
    inside_press_rect: false,
    cancelled: false,
    cleared_hover: false,
    has_drag_origin: false,
    origin_win_x: 0.0,
    origin_win_y: 0.0,
    origin_local_x: 0.0,
    origin_local_y: 0.0,
    y_sign: -1.0,
  }
  if role_button {
    let ax = @AppKit.NSAccessibility::from_object(view.as_object())
    ax.set_accessibility_element(true)
    ax.set_accessibility_role(
      Some(
        @Foundation.NSString::of(
          @AppKit.ns_accessibility_button_role().unwrap_or("AXButton"),
        ),
      ),
    )
  }
  // A plain pressable row needs no tracking area (hover tracking is attached
  // on demand by `sync_hover_tracking`); custom views get pointer moves.
  let track_sub = if track_pointer {
    let weak_view = @Objc2Runtime.WeakRef::new(view)
    view.on_mouse_tracking(
      on_moved=fn(ev) {
        guard weak_view.get() is Some(v) else { return }
        let pt = v.convert_layer_point_from_view(ev.location_in_window())
        on_event(PointerMove(pt.x, pt.y, ev.timestamp() * 1000.0))
      },
      on_entered=fn(_) { on_event(Hover(true)) },
      on_exited=fn(_) { on_event(Hover(false)) },
      occlusion_guard=true,
    )
  } else {
    @Objc2Runtime.Subscription::empty()
  }
  let cleaned = Ref(false)
  let dealloc_slot : Ref[@Objc2Runtime.Subscription?] = { val: None, }
  let cleanup = fn() {
    if !cleaned.val {
      cleaned.val = true
      track_sub.cancel()
      match interactive_view_handlers.get(key) {
        Some(st) if st.active =>
          if active_interactive_press_count.val > 0 {
            active_interactive_press_count.val -= 1
          }
        _ => ()
      }
      interactive_view_handlers.remove(key)
      view_cursors.remove(key)
      view_drag_cursors.remove(key)
      view_zoom_handlers.remove(key)
      match dealloc_slot.val {
        Some(d) => {
          dealloc_slot.val = None
          d.cancel()
        }
        None => ()
      }
    }
  }
  dealloc_slot.val = Some(
    @Objc2Runtime.on_dealloc(view.as_object(), fn() { cleanup() }),
  )
  let sub = @Objc2Runtime.Subscription::with_active(cleanup, fn() {
    !cleaned.val
  })
  (view, sub)
}

///|
let flipped_container_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
let callback_container_cls : Ref[@Objc2Runtime.Class?] = { val: None, }

///|
let window_drag_views : Map[Int64, Bool] = Map([])

///|
fn get_callback_container_class() -> @Objc2Runtime.Class? {
  match callback_container_cls.val {
    Some(c) => Some(c)
    None => {
      let decl = match flipped_container_decl.val {
        Some(d) => d
        None => {
          let d = @Objc2Runtime.ClassDecl::deriving(
              "MbtUiAppKitCallbackContainerView_\{@Objc2Runtime.image_id()}",
              Some(@AppKit.NSView::flipped_container_class()),
            )
            |> @AppKit.NSResponder::on_magnify_with_event(fn(r, ev) {
              let view = @AppKit.NSView::from_object(r.as_object())
              if !dispatch_view_input_magnify(view, ev) &&
                !dispatch_view_magnify(view, ev) {
                if flipped_container_decl.val is Some(cls) {
                  cls.call_super_void_id(
                    r.as_object(),
                    "magnifyWithEvent:",
                    Some(ev.as_object()),
                  )
                }
              }
            })
            |> @AppKit.NSResponder::on_wants_forwarded_scroll_events_for_axis(
              view_wants_swipes,
            )
            |> @AppKit.NSResponder::on_wants_scroll_events_for_swipe_tracking_on_axis(
              view_wants_swipes,
            )
            |> @AppKit.NSResponder::on_scroll_wheel(fn(r, ev) {
              let view = @AppKit.NSView::from_object(r.as_object())
              if !dispatch_view_swipe(view, ev) &&
                !dispatch_view_input_wheel(view, ev) &&
                !dispatch_view_cmd_wheel(view, ev) {
                if flipped_container_decl.val is Some(cls) {
                  cls.call_super_void_id(
                    r.as_object(),
                    "scrollWheel:",
                    Some(ev.as_object()),
                  )
                }
              }
            })
            |> @AppKit.NSResponder::on_mouse_down(fn(r, ev) {
              let view = @AppKit.NSView::from_object(r.as_object())
              dispatch_view_input_mouse(view, ev, 0)
              if !handle_window_drag_event(view, ev) {
                let panned = dispatch_container_pan_mouse(view, ev, 0)
                let pressed = dispatch_container_press_mouse(view, ev, 0)
                if !panned && !pressed {
                  if flipped_container_decl.val is Some(cls) {
                    cls.call_super_void_id(
                      r.as_object(),
                      "mouseDown:",
                      Some(ev.as_object()),
                    )
                  }
                }
              }
            })
            |> @AppKit.NSResponder::on_mouse_dragged(fn(r, ev) {
              let view = @AppKit.NSView::from_object(r.as_object())
              dispatch_view_input_mouse(view, ev, 1)
              let panned = dispatch_container_pan_mouse(view, ev, 1)
              let pressed = dispatch_container_press_mouse(view, ev, 1)
              if !panned && !pressed {
                if flipped_container_decl.val is Some(cls) {
                  cls.call_super_void_id(
                    r.as_object(),
                    "mouseDragged:",
                    Some(ev.as_object()),
                  )
                }
              }
            })
            |> @AppKit.NSResponder::on_mouse_up(fn(r, ev) {
              let view = @AppKit.NSView::from_object(r.as_object())
              dispatch_view_input_mouse(view, ev, 2)
              let panned = dispatch_container_pan_mouse(view, ev, 2)
              let pressed = dispatch_container_press_mouse(view, ev, 2)
              if !panned && !pressed {
                if flipped_container_decl.val is Some(cls) {
                  cls.call_super_void_id(
                    r.as_object(),
                    "mouseUp:",
                    Some(ev.as_object()),
                  )
                }
              }
            })
            |> @AppKit.NSResponder::on_key_down(fn(r, ev) {
              if !dispatch_view_input_key(
                  @AppKit.NSView::from_object(r.as_object()),
                  ev,
                  true,
                ) {
                if flipped_container_decl.val is Some(cls) {
                  cls.call_super_void_id(
                    r.as_object(),
                    "keyDown:",
                    Some(ev.as_object()),
                  )
                }
              }
            })
            |> @AppKit.NSResponder::on_key_up(fn(r, ev) {
              if !dispatch_view_input_key(
                  @AppKit.NSView::from_object(r.as_object()),
                  ev,
                  false,
                ) {
                if flipped_container_decl.val is Some(cls) {
                  cls.call_super_void_id(
                    r.as_object(),
                    "keyUp:",
                    Some(ev.as_object()),
                  )
                }
              }
            })
            |> @AppKit.NSResponder::on_accepts_first_responder(fn(r) {
              if view_accepts_input_focus(
                  @AppKit.NSView::from_object(r.as_object()),
                ) {
                true
              } else {
                match flipped_container_decl.val {
                  Some(cls) =>
                    cls.call_super_bool(r.as_object(), "acceptsFirstResponder")
                  None => false
                }
              }
            })
            |> @AppKit.NSResponder::on_become_first_responder(fn(r) {
              let ok = match flipped_container_decl.val {
                Some(cls) =>
                  cls.call_super_bool(r.as_object(), "becomeFirstResponder")
                None => true
              }
              if ok {
                dispatch_view_input_focus(
                  @AppKit.NSView::from_object(r.as_object()),
                  true,
                )
              }
              ok
            })
            |> @AppKit.NSResponder::on_resign_first_responder(fn(r) {
              let ok = match flipped_container_decl.val {
                Some(cls) =>
                  cls.call_super_bool(r.as_object(), "resignFirstResponder")
                None => true
              }
              if ok {
                dispatch_view_input_focus(
                  @AppKit.NSView::from_object(r.as_object()),
                  false,
                )
              }
              ok
            })
          flipped_container_decl.val = Some(d)
          d
        }
      }
      let cls_opt = decl.register_default()
      callback_container_cls.val = cls_opt
      cls_opt
    }
  }
}

///|
fn ensure_callback_container_class(view : @AppKit.NSView) -> Unit {
  if !view.is_flipped_container() {
    return
  }
  match get_callback_container_class() {
    Some(cls) => ignore(view.upgrade_container_subclass(cls))
    None => ()
  }
}

///|
fn set_view_window_drag(view : @AppKit.NSView, enabled : Bool) -> Unit {
  if !enabled && window_drag_views.is_empty() {
    return
  }
  let key = view.as_object().raw_ptr().addr()
  if enabled {
    ensure_callback_container_class(view)
    window_drag_views[key] = true
  } else {
    window_drag_views.remove(key)
  }
}

///|
fn is_view_window_drag(view : @AppKit.NSView) -> Bool {
  window_drag_views.contains(view.as_object().raw_ptr().addr())
}

///|
fn handle_window_drag_event(
  view : @AppKit.NSView,
  ev : @AppKit.NSEvent,
) -> Bool {
  let key = view.as_object().raw_ptr().addr()
  if !window_drag_views.contains(key) {
    return false
  }
  guard view.window() is Some(win) else { return false }
  if ev.click_count() >= 2L {
    match
      @Foundation.NSUserDefaults::standard_user_defaults().string_for_key(
        "AppleActionOnDoubleClick",
      ) {
      Some("Minimize") => win.miniaturize()
      _ => win.zoom()
    }
  } else {
    win.perform_window_drag_with_event(ev)
  }
  true
}

///|
fn make_flipped_container_view() -> @AppKit.NSView {
  let v = @AppKit.NSView::flipped_container()
  v.set_translates_autoresizing_mask_into_constraints(false)
  v.set_autoresizes_subviews(false)
  v
}

///|
fn make_flipped_clip_view() -> @AppKit.NSClipView {
  @AppKit.NSClipView::flipped()
}

///|
fn make_passthrough_border_box(corner_radius : Double) -> @AppKit.NSBox {
  let decl = match passthrough_box_decl.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "MbtUiAppKitBorderBox_\{@Objc2Runtime.image_id()}",
          @AppKit.NSBox::static_class(),
        )
        |> @AppKit.NSView::on_hit_test(fn(_me, _pt) { None })
      passthrough_box_decl.val = Some(d)
      d
    }
  }
  let bx = match decl.instance() {
    Some(obj) => @AppKit.NSBox::from_object(obj)
    None => @AppKit.NSBox::new()
  }
  bx.set_box_type(@AppKit.NSBoxType::custom())
  bx.set_border_width(1.0)
  bx.set_border_color(@AppKit.NSColor::separator_color())
  bx.set_fill_color(@AppKit.NSColor::clear_color())
  bx.set_corner_radius(corner_radius)
  bx.as_nsview().set_translates_autoresizing_mask_into_constraints(false)
  bx
}

///|
fn resolve_color(color : @UiHostCore.ColorToken) -> @AppKit.NSColor {
  match color {
    Primary => @AppKit.NSColor::label_color()
    Secondary => @AppKit.NSColor::secondary_label_color()
    Tertiary => @AppKit.NSColor::tertiary_label_color()
    Accent => @AppKit.NSColor::control_accent_color()
    Blue => @AppKit.NSColor::system_blue_color()
    Green => @AppKit.NSColor::system_green_color()
    Orange => @AppKit.NSColor::system_orange_color()
    Teal => @AppKit.NSColor::system_teal_color()
    Purple => @AppKit.NSColor::system_purple_color()
    Pink => @AppKit.NSColor::system_pink_color()
    Danger => @AppKit.NSColor::system_red_color()
  }
}

///|
fn font_weight_raw(weight : @UiHostCore.FontWeight) -> Double {
  match weight {
    Regular => 0.0
    Medium => 0.23
    Semibold => 0.30
    Bold => 0.40
  }
}

///|
fn resolve_font(
  role : @UiHostCore.TextRole,
  explicit_size : Double,
  explicit_weight : @UiHostCore.FontWeight?,
) -> @AppKit.NSFont {
  let sz = if explicit_size > 0.0 {
    explicit_size
  } else {
    role.default_font_size()
  }
  let weight = explicit_weight.unwrap_or(role.default_weight())
  let w = font_weight_raw(weight)
  if role == Mono {
    @AppKit.NSFont::monospaced_system_font_of_size(sz, weight=w)
  } else if w == 0.0 {
    @AppKit.NSFont::system_font_of_size(sz)
  } else {
    @AppKit.NSFont::system_font_of_size_weight(sz, w)
  }
}

///|
/// `NSTextAlignment` raw values differ by ABI: arm64 macOS uses the iOS numbering
/// (center = 1, right = 2) while x86_64 macOS keeps the classic one (right = 1,
/// center = 2).
let appkit_text_alignment_ios_values : Ref[Int32] = { val: -1, }

///|
fn appkit_text_alignment_uses_ios_values() -> Bool {
  if appkit_text_alignment_ios_values.val < 0 {
    // NSBundleExecutableArchitectureARM64 = 0x0100000c
    let arch = @AppKit.NSRunningApplication::current_application().executable_architecture()
    appkit_text_alignment_ios_values.val = if arch == 0x0100000cL {
      1
    } else {
      0
    }
  }
  appkit_text_alignment_ios_values.val == 1
}

///|
fn appkit_text_alignment_center() -> @AppKit.NSTextAlignment {
  @AppKit.NSTextAlignment(
    if appkit_text_alignment_uses_ios_values() {
      1L
    } else {
      2L
    },
  )
}

///|
fn appkit_text_alignment_right() -> @AppKit.NSTextAlignment {
  @AppKit.NSTextAlignment(
    if appkit_text_alignment_uses_ios_values() {
      2L
    } else {
      1L
    },
  )
}

///|
fn resolve_text_alignment(align : @UiHostCore.Align) -> @AppKit.NSTextAlignment {
  match align {
    Start => @AppKit.NSTextAlignment::left()
    Center => appkit_text_alignment_center()
    End => appkit_text_alignment_right()
    Stretch => @AppKit.NSTextAlignment::justified()
  }
}

///|
fn is_filled_button_variant(variant : String) -> Bool {
  match variant {
    "accent" | "primary" | "danger" | "destructive" => true
    _ => false
  }
}

///|
fn configure_button_variant(btn : @AppKit.NSButton, variant : String) -> Unit {
  btn.set_bezel_color(None)
  match variant {
    "plain" | "ghost" | "borderless" => btn.set_bordered(false)
    "glass" => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::glass())
    }
    "capsule" | "pill" => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::accessory_bar_action())
    }
    "accent" | "primary" => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::push())
      btn.set_bezel_color(Some(@AppKit.NSColor::control_accent_color()))
    }
    "danger" | "destructive" => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::push())
      btn.set_bezel_color(Some(@AppKit.NSColor::system_red_color()))
    }
    "toolbar" | "textured" => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::toolbar())
    }
    _ => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::push())
    }
  }
}

///|
/// The choice whose name stands on a menu button: the one it was told, or the
/// one that reads like its title.
fn menu_button_choice(node : AppKitNode) -> String {
  if !node.selected_id.is_empty() {
    return node.selected_id
  }
  for pair in node.items {
    if pair.1 == node.button_title && !pair.1.is_empty() {
      return pair.0
    }
  }
  ""
}

///|
/// A menu button shows that there is a menu: up and down for one that names a
/// choice, down for one that holds actions. A symbol of its own comes first.
fn sync_menu_button_mark(node : AppKitNode) -> Unit {
  guard node.kind == MenuButton && node.button is Some(btn) else { return }
  if !node.button_symbol.is_empty() || node.button_title.is_empty() {
    return
  }
  let name = if menu_button_choice(node).is_empty() {
    "chevron.down"
  } else {
    "chevron.up.chevron.down"
  }
  guard @AppKit.NSImage::image_with_system_symbol_name(name) is Some(img) else {
    return
  }
  let small = @AppKit.NSImageSymbolConfiguration::configuration_with_point_size(
    9.0,
    weight=0.3,
  )
  let img = img.image_with_symbol_configuration(small).unwrap_or(img)
  img.set_template(true)
  btn.set_image(Some(img))
  btn.set_image_position(@AppKit.NSCellImagePosition::image_trailing())
  btn.set_image_hugs_title(false)
}

///|
fn configure_button_symbol(
  btn : @AppKit.NSButton,
  symbol : String,
  has_title : Bool,
) -> Unit {
  if symbol.is_empty() {
    btn.set_image(None)
    btn.set_image_position(@AppKit.NSCellImagePosition::no_image())
    return
  }
  match @AppKit.NSImage::image_with_system_symbol_name(symbol) {
    Some(img) => {
      img.set_template(true)
      btn.set_image(Some(img))
      if has_title {
        btn.set_image_position(@AppKit.NSCellImagePosition::image_leading())
        btn.set_image_hugs_title(true)
      } else {
        btn.set_image_position(@AppKit.NSCellImagePosition::image_only())
      }
    }
    None => ()
  }
}

///|
fn insert_backdrop_behind(
  parent : @AppKit.NSView,
  backdrop : @AppKit.NSView,
) -> Unit {
  backdrop.set_translates_autoresizing_mask_into_constraints(false)
  backdrop.set_frame(parent.bounds())
  let subs = parent.subviews()
  match subs.get_as(0) {
    Some(first) =>
      parent.add_subview_positioned(
        backdrop,
        @AppKit.NSWindowOrderingMode::below(),
        relative_to=first,
      )
    None => parent.add_subview(backdrop)
  }
}

///|
fn snap_slider_value(
  raw : Double,
  min_val : Double,
  max_val : Double,
  step : Double,
) -> Double {
  let clamped = if raw < min_val {
    min_val
  } else if raw > max_val {
    max_val
  } else {
    raw
  }
  if step <= 0.0 {
    return clamped
  }
  let steps = ((clamped - min_val) / step + 0.5).floor()
  let snapped = min_val + steps * step
  if snapped < min_val {
    min_val
  } else if snapped > max_val {
    max_val
  } else {
    snapped
  }
}
