///|
/// Host side of `HostOps::set_handled_events` on AppKit: plain containers
/// with their own `click` / `press` handler become press targets, and
/// Escape reaches the key handler of the front-most top-layer overlay.
///
/// Native dispatch is target-only (React Native semantics, no DOM bubbling):
/// the host picks one target per input. A click goes to the deepest view that
/// handles presses, so a dialog/sheet panel with a (no-op) click handler keeps
/// clicks on its text from reaching the backdrop button behind it, and a
/// `ui:vstack` backdrop with a click handler is clickable. AppKit only sends
/// key events to the first responder, so Escape is routed here instead.

///|
fn is_plain_container_kind(kind : @UiHostCore.NativeKind) -> Bool {
  match kind {
    Root | VStack | HStack | ZStack | Grid | Spacer | Image => true
    _ => false
  }
}

///|
/// `HostOps::set_handled_events`.
fn AppKitSurface::set_handled_events(
  self : AppKitSurface,
  node_id : Int32,
  mask : UInt32,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  node.handled_events = mask
  if !is_plain_container_kind(node.kind) {
    // Buttons, rows, links, inputs and custom views already own their clicks.
    return
  }
  if (mask & @HostDriverCore.HOST_HANDLES_PRESS) != 0U {
    ignore(
      node.view.set_first_mouse_behavior(@AppKit.FirstMouseBehavior::Accept),
    )
    set_view_press_handler(
      node.view,
      Some(fn(ev) {
        match self.nodes.get(node_id) {
          Some(n) =>
            match ev {
              PressOut => self.emit_event(node_id, ev)
              _ => if !n.disabled { self.emit_event(node_id, ev) }
            }
          None => ()
        }
      }),
      accepts=fn() {
        match self.nodes.get(node_id) {
          // `pointer-events: none` / `box-none` (RN): the container itself is
          // not a hit target, so clicks bubbling up from children pass by.
          Some(n) =>
            !n.disabled && n.pointer_events is (Auto | BoxOnly) && !n.is_hidden
          None => false
        }
      },
    )
  } else if view_has_press_handler(node.view) {
    set_view_press_handler(node.view, None)
    if !node.pan_enabled {
      ignore(
        node.view.set_first_mouse_behavior(
          @AppKit.FirstMouseBehavior::PropagateToSuperview,
        ),
      )
    }
  }
}

///|
fn AppKitSurface::node_handles_key(self : AppKitSurface, id : Int32) -> Bool {
  match self.nodes.get(id) {
    Some(n) => (n.handled_events & @HostDriverCore.HOST_HANDLES_KEY) != 0U
    None => false
  }
}

///|
/// Whether `id` is `ancestor_id` or one of its (logical) descendants.
fn AppKitSurface::node_within(
  self : AppKitSurface,
  id : Int32,
  ancestor_id : Int32,
) -> Bool {
  let mut cur = id
  let mut guard_steps = 0
  while guard_steps < 4096 {
    if cur == ancestor_id {
      return true
    }
    match self.nodes.get(cur) {
      Some(n) if n.parent_id != cur && n.parent_id >= 0 => cur = n.parent_id
      _ => return false
    }
    guard_steps += 1
  }
  false
}

///|
/// First node with a key handler in `root_id`'s subtree, pre-order (the
/// outermost one: a dialog panel before the inputs inside it).
fn AppKitSurface::first_key_handler(
  self : AppKitSurface,
  root_id : Int32,
) -> Int32? {
  let stack = [root_id]
  while stack.pop() is Some(id) {
    guard self.nodes.get(id) is Some(n) else { continue }
    if n.is_hidden {
      continue
    }
    if (n.handled_events & @HostDriverCore.HOST_HANDLES_KEY) != 0U {
      return Some(id)
    }
    for i = n.children.length() - 1; i >= 0; i = i - 1 {
      stack.push(n.children[i])
    }
  }
  None
}

///|
/// Where Escape goes while top-layer overlays are open: in the front-most
/// overlay that has a key handler, the nearest key handler at or above the
/// focused node (when focus is inside that overlay), else its outermost key
/// handler. Text inputs are skipped: AppKit's field editor never reports
/// Escape as a `KeyDown`, so an input cannot consume it and Escape in a
/// focused input still closes the overlay. `None` = leave the key alone.
fn AppKitSurface::overlay_escape_target(self : AppKitSurface) -> Int32? {
  for i = self.top_layer_ids.length() - 1; i >= 0; i = i - 1 {
    let root_id = self.top_layer_ids[i]
    guard self.nodes.get(root_id) is Some(root) else { continue }
    if root.is_hidden || root.view.superview() is None {
      continue
    }
    match self.focused_node {
      Some(fid) if self.node_within(fid, root_id) => {
        let mut cur = fid
        while true {
          guard self.nodes.get(cur) is Some(n) else { break }
          if n.kind != TextField &&
            n.kind != SearchField &&
            self.node_handles_key(cur) {
            return Some(cur)
          }
          if cur == root_id {
            break
          }
          cur = n.parent_id
        }
      }
      _ => ()
    }
    match self.first_key_handler(root_id) {
      Some(id) => return Some(id)
      None => ()
    }
  }
  None
}

///|
/// Deliver Escape to the front-most overlay (see `overlay_escape_target`).
/// Returns `true` when it was delivered here, so the caller swallows the
/// native key event. A focused view that is itself the target keeps its
/// native key path (it receives the key directly), as does an input with
/// marked (IME composition) text.
fn AppKitSurface::route_overlay_escape(self : AppKitSurface) -> Bool {
  if self.closed || self.top_layer_ids.is_empty() {
    return false
  }
  guard self.overlay_escape_target() is Some(target) else { return false }
  if self.focused_node == Some(target) {
    return false
  }
  self.emit_event(target, KeyDown("Escape"))
  true
}

///|
fn responder_has_marked_text(responder : @AppKit.NSResponder) -> Bool {
  guard @AppKit.NSTextView::static_class() is Some(cls) else { return false }
  let obj = responder.as_object()
  @Foundation.nsobject_is_kind_of(obj, cls) &&
  @AppKit.NSTextView::from_object(obj).has_marked_text()
}

///|
/// Window-local key monitor routing Escape to open top-layer overlays (key
/// events otherwise only reach the first responder, never a dialog panel).
fn AppKitSurface::bind_overlay_escape(
  self : AppKitSurface,
  window : @AppKit.NSWindow,
) -> Unit {
  let win_addr = window.as_object().raw_ptr().addr()
  self.add_window_sub(
    @AppKit.NSEvent::on_local_events(@AppKit.NSEventMask::key_down(), fn(ev) {
      if self.closed || self.top_layer_ids.is_empty() || ev.key_code() != 53 {
        return Some(ev)
      }
      match ev.window() {
        Some(w) if w.as_object().raw_ptr().addr() == win_addr => ()
        _ => return Some(ev)
      }
      match window.first_responder() {
        Some(r) if responder_has_marked_text(r) => return Some(ev)
        _ => ()
      }
      if self.route_overlay_escape() {
        None
      } else {
        Some(ev)
      }
    }),
  )
}

///|
/// A transient popover closes on the mouse-down outside it. When that click
/// lands in the popover's anchor group (its parent: the trigger next to the
/// anchor), remember it so the trigger's press from the same click does not
/// toggle the popover straight back open (dismiss sets `open = false`, the
/// trigger would then flip it to `true`). Same idea as a menu button that
/// closes its own open menu.
fn AppKitSurface::note_popover_dismiss_click(
  self : AppKitSurface,
  popover_id : Int32,
) -> Unit {
  self.popover_dismiss_guard = None
  guard self.nodes.get(popover_id) is Some(pop) else { return }
  guard pop.parent_id != popover_id &&
    self.nodes.get(pop.parent_id) is Some(group) else {
    return
  }
  guard @AppKit.NSApplication::shared_application().current_event() is Some(ev) else {
    return
  }
  if ev.type_() != @AppKit.NSEventType::left_mouse_down() {
    return
  }
  let same_window = match (ev.window(), self.window) {
    (Some(w), Some(mine)) =>
      w.as_object().raw_ptr().addr() == mine.as_object().raw_ptr().addr()
    _ => false
  }
  if !same_window {
    return
  }
  let pt = group.view.convert_layer_point_from_view(ev.location_in_window())
  if point_in_view_bounds(group.view, pt) {
    self.popover_dismiss_guard = Some((pop.parent_id, ev.timestamp()))
  }
}

///|
/// Whether `event` for `node_id` is the press of the click that dismissed a
/// popover in the guarded anchor group (then it is dropped). The guard ends at
/// the first press, or when a new click starts.
fn AppKitSurface::swallow_popover_reopen_press(
  self : AppKitSurface,
  node_id : Int32,
  event : @UiHostCore.HostEvent,
) -> Bool {
  guard self.popover_dismiss_guard is Some((group_id, down_ts)) else {
    return false
  }
  let cur = @AppKit.NSApplication::shared_application().current_event()
  match event {
    PressIn => {
      match cur {
        Some(ev) if ev.timestamp() == down_ts => ()
        _ => self.popover_dismiss_guard = None
      }
      false
    }
    Press => {
      self.popover_dismiss_guard = None
      let same_click = match cur {
        Some(ev) =>
          ev.type_() == @AppKit.NSEventType::left_mouse_up() &&
          ev.timestamp() >= down_ts &&
          ev.timestamp() - down_ts < 2.0
        None => false
      }
      same_click && self.node_within(node_id, group_id)
    }
    _ => false
  }
}
