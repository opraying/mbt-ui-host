///|
/// Host side of `HostOps::set_handled_events` on UIKit: plain containers
/// with their own `click` / `press` handler become press targets, and
/// Escape reaches the key handler of the front-most top-layer overlay.

///|
fn is_plain_container_kind(kind : @UiHostCore.NativeKind) -> Bool {
  match kind {
    Root | VStack | HStack | ZStack | Grid | Spacer | Image => true
    _ => false
  }
}

///|
fn uikit_overlay_accepts_press(
  disabled : Bool,
  is_hidden : Bool,
  pointer_events : @FabricStyle.PointerEventsMode,
) -> Bool {
  !disabled && !is_hidden && pointer_events is (Auto | BoxOnly)
}

///|
fn uikit_node_accepts_press(node : UIKitNode) -> Bool {
  uikit_overlay_accepts_press(
    node.disabled,
    node.is_hidden,
    node.pointer_events,
  )
}

///|
fn clear_uikit_press_gesture(node : UIKitNode) -> Unit {
  match node.press_sub {
    Some(sub) => {
      sub.cancel()
      node.press_sub = None
    }
    None => ()
  }
  match node.press_gr {
    Some(gr) => {
      node.view.remove_gesture_recognizer(gr.as_uigesturerecognizer())
      node.press_gr = None
    }
    None => ()
  }
}

///|
/// `HostOps::set_handled_events`.
fn UIKitSurface::set_handled_events(
  self : UIKitSurface,
  node_id : Int32,
  mask : UInt32,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  node.handled_events = mask
  if !is_plain_container_kind(node.kind) {
    return
  }
  if (mask & @HostDriverCore.HOST_HANDLES_PRESS) != 0U {
    if !node.pointer_events_none && uikit_node_accepts_press(node) {
      node.view.set_user_interaction_enabled(true)
    }
    if node.press_gr is None && is_uikit_available() {
      let tap = @UIKit.UITapGestureRecognizer::new()
      let gr = tap.as_uigesturerecognizer()
      gr.set_cancels_touches_in_view(true)
      let sub = tap.on_tap(fn(tp) {
        if tp.as_uigesturerecognizer().state() !=
          @UIKit.UIGestureRecognizerState::ended() {
          return
        }
        guard self.nodes.get(node_id) is Some(n) else { return }
        if uikit_node_accepts_press(n) {
          self.emit_event(node_id, PressIn)
          self.emit_event(node_id, PressOut)
          self.emit_event(node_id, Press)
        }
      })
      node.view.add_gesture_recognizer(gr)
      node.press_gr = Some(tap)
      node.press_sub = Some(sub)
    }
  } else {
    clear_uikit_press_gesture(node)
  }
}

///|
fn UIKitSurface::node_handles_key(self : UIKitSurface, id : Int32) -> Bool {
  match self.nodes.get(id) {
    Some(n) => (n.handled_events & @HostDriverCore.HOST_HANDLES_KEY) != 0U
    None => false
  }
}

///|
/// Whether `id` is `ancestor_id` or one of its (logical) descendants.
fn UIKitSurface::node_within(
  self : UIKitSurface,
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
fn UIKitSurface::first_key_handler(
  self : UIKitSurface,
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
/// handler. Text inputs are skipped so Escape inside a focused input still
/// closes the overlay. `None` = leave the key alone.
fn UIKitSurface::overlay_escape_target(self : UIKitSurface) -> Int32? {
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
/// key event. A focused node that is itself the target keeps its direct key
/// path.
fn UIKitSurface::route_overlay_escape(self : UIKitSurface) -> Bool {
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
