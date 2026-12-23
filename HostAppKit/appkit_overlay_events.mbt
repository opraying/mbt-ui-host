///|
/// A custom view (an icon, a drawing) that hears neither presses nor the
/// pointer, inside something that is pressed: the press is for that.
fn AppKitSurface::is_picture_in_button(
  self : AppKitSurface,
  id : Int32,
) -> Bool {
  let own = @HostDriverCore.HOST_HANDLES_PRESS |
    @HostDriverCore.HOST_HANDLES_POINTER
  guard self.nodes.get(id) is Some(node) else { return false }
  if (node.handled_events & own) != 0U || node.pan_enabled {
    return false
  }
  let mut at = node.parent_id
  for _ in 0..<128 {
    guard self.nodes.get(at) is Some(n) else { return false }
    if (n.handled_events & @HostDriverCore.HOST_HANDLES_PRESS) != 0U {
      return true
    }
    if n.parent_id == at {
      return false
    }
    at = n.parent_id
  }
  false
}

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
  if node.handled_events != mask {
    self.key_view_loop_dirty = true
  }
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
/// Return in an open dialog where no control of its own has the keyboard: the
/// dialog decides (its default button).
fn AppKitSurface::route_overlay_return(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  let root = self.key_view_root()
  if !(ev.key_code() is (36 | 76)) ||
    root == 0 ||
    (self.focused_node is Some(id) && self.node_within(id, root)) {
    return false
  }
  guard self.overlay_escape_target() is Some(target) else { return false }
  self.emit_event(target, KeyDown("Enter"))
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
/// A press beside a word the input method still works on takes the word as it
/// stands, as in a browser: a button must not act on less text than is shown.
/// A press in the text itself is one for the input method.
fn commit_marked_text(
  window : @AppKit.NSWindow,
  pressed : @AppKit.NSView?,
) -> Bool {
  guard window.first_responder() is Some(r) && responder_has_marked_text(r) else {
    return false
  }
  let tv = @AppKit.NSTextView::from_object(r.as_object())
  if pressed is Some(hit) && hit.is_descendant_of(tv.as_nsview()) {
    return false
  }
  // This reports the text: what is still marked is not told.
  tv.as_nstextinputclient().unmark_text()
  if tv.as_nsview().input_context() is Some(input) {
    input.discard_marked_text()
  }
  true
}

///|
/// AppKit says nothing about the text of a field while an input method is still
/// at a word, only that the selection moved. A browser reports such text as
/// `input`, so this does: a search follows what is typed.
fn AppKitSurface::bind_composed_text(self : AppKitSurface) -> Unit {
  let name = @AppKit.ns_text_view_did_change_selection_notification().unwrap_or(
    "NSTextViewDidChangeSelectionNotification",
  )
  let waiting = Ref(false)
  self.add_window_sub(
    @Foundation.NSNotificationCenter::default_center().on_notification(name, fn(
      _,
    ) {
      if waiting.val || self.closed || self.composed_text() is None {
        return
      }
      // The input method is in the middle of its change: the app must not touch
      // the field before it is through.
      waiting.val = true
      ignore(
        @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
          0.0,
          false,
          block=fn(_) {
            waiting.val = false
            if !self.closed {
              self.tell_composed_text()
            }
          },
        ),
      )
    }),
  )
}

///|
/// The focused field and its text, when that is not what was last told.
fn AppKitSurface::composed_text(
  self : AppKitSurface,
) -> (Int32, AppKitNode, String)? {
  guard self.focused_node is Some(id) &&
    self.nodes.get(id) is Some(node) &&
    node.kind is (TextField | SearchField) &&
    !node.secure_field &&
    !node.applying.val &&
    node.field is Some(tf) &&
    tf.as_nscontrol().current_editor() is Some(editor) else {
    return None
  }
  let text = editor.string()
  if text == node.last_text_value {
    None
  } else {
    Some((id, node, text))
  }
}

///|
fn AppKitSurface::tell_composed_text(self : AppKitSurface) -> Unit {
  if self.composed_text() is Some((id, node, text)) {
    node.last_text_value = text
    self.emit_event(id, Edit(text))
  }
}

///|
/// Return in a text area. A field editor would take it as the end of the edit
/// and select everything, so the next letter replaced the whole text.
fn AppKitSurface::insert_field_newline(self : AppKitSurface) -> Bool {
  guard self.focused_node is Some(id) &&
    self.nodes.get(id) is Some(node) &&
    node.multiline &&
    node.field is Some(tf) &&
    tf.as_nscontrol().current_editor() is Some(editor) else {
    return false
  }
  @AppKit.NSStandardKeyBindingResponding::from_object(editor.as_object()).insert_newline_ignoring_field_editor()
  true
}

///|
/// Up / Down in a focused single-line input that listens for keys (a search box
/// over a list). The field editor would only jump the caret with them and never
/// reports them. With `arrow_keys` also Left and Right, which then leave the
/// caret alone. Returns `true` when delivered.
fn AppKitSurface::route_field_arrow(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  let key = match ev.key_code() {
    125 => "ArrowDown"
    126 => "ArrowUp"
    123 => "ArrowLeft"
    124 => "ArrowRight"
    _ => return false
  }
  guard self.focused_node is Some(id) &&
    self.nodes.get(id) is Some(node) &&
    (node.kind == TextField || node.kind == SearchField) &&
    (node.arrow_keys || key is ("ArrowDown" | "ArrowUp")) &&
    self.node_handles_key(id) else {
    return false
  }
  self.emit_event(id, KeyDown(key))
  true
}

///|
/// Up / Down on a focused button that listens for keys (a closed select opens),
/// and all the keys that step a slider or a like value; there Shift may be held.
fn AppKitSurface::route_button_arrow(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  guard self.focused_node is Some(id) &&
    self.nodes.get(id) is Some(node) &&
    node.kind is (RowButton | Button) &&
    self.node_handles_key(id) else {
    return false
  }
  let code = ev.key_code()
  let steps = if self.is_key_value(id, node) {
    // Arrows, Home, End, Page Up, Page Down.
    code is (123..<=126 | 115 | 119 | 116 | 121)
  } else {
    code is (125 | 126) && !only_shift(ev)
  }
  if !steps {
    return false
  }
  self.emit_event(id, KeyDown(input_key_name(ev)))
  true
}

///|
/// The menu or option list of the innermost open popover. While it is open it
/// has the keyboard, wherever the focus is, unless the popover has a text field
/// of its own that is being typed in.
fn AppKitSurface::popup_key_list(self : AppKitSurface) -> Int32? {
  guard self.open_popovers.last() is Some(pop) else { return None }
  if self.focused_node is Some(fid) &&
    self.nodes.get(fid) is Some(f) &&
    !(f.kind is (RowButton | Button | Link | VStack | HStack)) &&
    self.node_within(fid, pop) {
    return None
  }
  let stack = [pop]
  while stack.pop() is Some(id) {
    guard self.nodes.get(id) is Some(node) && !node.is_hidden else { continue }
    if node.aria_role is ("menu" | "listbox") && self.is_key_list(id, node) {
      return Some(id)
    }
    for i = node.children.length() - 1; i >= 0; i = i - 1 {
      stack.push(node.children[i])
    }
  }
  None
}

///|
fn AppKitSurface::route_popup_key(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  guard self.popup_key_list() is Some(id) else { return false }
  self.emit_event(id, KeyDown(input_key_name(ev)))
  true
}

///|
/// The list, tree or table the keyboard acts on after `from_id` was pressed or
/// focused: its nearest ancestor (or itself) with a list role and a key handler.
/// A click on a row does not move the native focus, yet the arrow keys have to
/// work from there.
fn AppKitSurface::note_key_scope(self : AppKitSurface, from_id : Int32) -> Unit {
  self.key_scope = None
  let mut cur = from_id
  while self.nodes.get(cur) is Some(n) {
    if self.is_key_list(cur, n) {
      self.key_scope = Some(cur)
      return
    }
    if n.parent_id == cur {
      return
    }
    cur = n.parent_id
  }
}

///|
/// A press on a row gives its list the keyboard, one on a slider or a stepped
/// field gives it to that; a press anywhere else takes the focus (and its ring)
/// off a button that was reached with Tab.
fn AppKitSurface::move_focus_for_click(
  self : AppKitSurface,
  pressed : Int32,
) -> Unit {
  guard self.window is Some(win) &&
    current_event_is(@AppKit.NSEventType::left_mouse_down()) else {
    return
  }
  if self.key_scope is Some(list) {
    if self.nodes.get(list) is Some(n) && n.key_focus {
      ignore(win.make_first_responder(Some(n.view.as_nsresponder())))
    }
  } else if self.nodes.get(pressed) is Some(n) &&
    n.key_focus &&
    self.is_key_value(pressed, n) {
    ignore(win.make_first_responder(Some(n.view.as_nsresponder())))
  } else if self.focused_node is Some(fid) &&
    fid != pressed &&
    self.nodes.get(fid) is Some(f) &&
    f.key_focus {
    self.focus_nothing(win)
  }
}

///|
/// A press anywhere else, blank space included, ends the focus of a button that
/// was reached with Tab. Text fields and lists keep theirs, as on the Mac.
fn AppKitSurface::drop_focus_for_press(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Unit {
  guard !self.closed &&
    self.open_popovers.is_empty() &&
    self.focused_node is Some(id) &&
    self.nodes.get(id) is Some(node) &&
    node.key_focus &&
    !self.is_key_list(id, node) &&
    self.window is Some(win) &&
    ev.window() is Some(w) &&
    w.as_object().raw_ptr().addr() == win.as_object().raw_ptr().addr() else {
    return
  }
  let pt = node.view.convert_layer_point_from_view(ev.location_in_window())
  if !point_in_view_bounds(node.view, pt) {
    self.focus_nothing(win)
  }
}

///|
/// A press in another pane, a scroll view the current list is not in, takes the
/// keys off the list: they scroll the pane then. A press beside it leaves them.
/// So it is with a text field, unless what is pressed does something itself: a
/// button beside a field may act on it.
fn AppKitSurface::leave_list_for_pane(
  self : AppKitSurface,
  pressed : Int32,
) -> Unit {
  if self.open_popovers.is_empty() &&
    self.focused_node is Some(field) &&
    self.nodes.get(field) is Some({ kind: TextField | SearchField, .. }) &&
    self.window is Some(win) &&
    self.blank_pane_around(pressed) is Some(pane) &&
    !self.node_within(field, pane) {
    self.focus_nothing(win)
    return
  }
  guard self.key_scope is Some(list) && !self.node_within(pressed, list) else {
    return
  }
  let pane = if self.nodes.get(pressed) is Some(n) && n.kind == Scroll {
    Some(pressed)
  } else {
    self.enclosing_scroll_id(pressed)
  }
  guard pane is Some(pane) && !self.node_within(list, pane) else { return }
  self.key_scope = None
  if self.focused_node == Some(list) && self.window is Some(win) {
    self.focus_nothing(win)
  }
}

///|
/// The scroll view around `id` when nothing up to it answers a press or keys.
fn AppKitSurface::blank_pane_around(self : AppKitSurface, id : Int32) -> Int32? {
  let mut at = id
  while self.nodes.get(at) is Some(n) {
    if n.kind == Scroll {
      return Some(at)
    }
    if n.key_focus ||
      n.pan_enabled ||
      n.kind is (TextField | SearchField | Custom(_)) ||
      (n.handled_events & @HostDriverCore.HOST_HANDLES_PRESS) != 0U ||
      n.parent_id == at {
      return None
    }
    at = n.parent_id
  }
  None
}

///|
fn focus_key_stop(node : AppKitNode, win : @AppKit.NSWindow) -> Bool {
  guard win.make_first_responder(Some(focusable_responder(node))) else {
    return false
  }
  // A field selects its text when it gets the focus. In a text area that is one
  // key away from losing it: put the caret at the end instead.
  if node.multiline && node.field is Some(tf) {
    tf.set_selection_range(tf.text().length(), 0)
  }
  true
}

///|
/// The area of keys (`is_key_area`), or the app's own control with keys, that a
/// mouse-down lands in.
fn AppKitSurface::pressed_area(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Int32? {
  guard self.view_under(ev) is Some(hit) else { return None }
  let mut found : Int32? = None
  self.nodes.each(fn(id, n) {
    if n.key_focus &&
      !n.disabled &&
      (
        self.is_key_area(id, n) ||
        (self.is_own_stop(id, n) && self.node_handles_key(id))
      ) &&
      hit.is_descendant_of(n.view) {
      found = Some(id)
    }
  })
  found
}

///|
/// Any key for the focused area of keys or the app's own control. Tab goes on to
/// the next stop, Escape closes the dialog it is in, and a shortcut with Command
/// also reaches the menus. Of a control the page keeps Page Up and Page Down.
fn AppKitSurface::route_area_key(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  guard self.open_popovers.is_empty() &&
    self.focused_node is Some(id) &&
    self.nodes.get(id) is Some(node) &&
    (
      self.is_key_area(id, node) ||
      (self.is_own_stop(id, node) && self.node_handles_key(id))
    ) &&
    self.window is Some(win) &&
    ev.window() is Some(w) &&
    w.as_object().raw_ptr().addr() == win.as_object().raw_ptr().addr() else {
    return false
  }
  let code = ev.key_code()
  if code == 48 || (code == 53 && self.dialog_is_open()) {
    return false
  }
  self.emit_event(id, KeyDown(input_key_name(ev)))
  !input_mods_of(ev).meta &&
  (self.is_key_area(id, node) || !(code is (116 | 121)))
}

///|
/// Where a node is on the page: its place among its siblings, from the top down.
fn AppKitSurface::place_of(self : AppKitSurface, id : Int32) -> Array[Int32]? {
  let place : Array[Int32] = []
  let mut cur = id
  while cur != 0 {
    guard self.nodes.get(cur) is Some(n) &&
      n.parent_id != cur &&
      self.nodes.get(n.parent_id) is Some(parent) &&
      parent.logical_children.search(cur) is Some(at) else {
      return None
    }
    place.push(at)
    cur = n.parent_id
  }
  place.rev_in_place()
  Some(place)
}

///|
/// The innermost node around a view.
fn AppKitSurface::node_around(
  self : AppKitSurface,
  view : @AppKit.NSView,
) -> Int32? {
  let around : Map[Int64, Int32] = Map([])
  let mut cur = Some(view)
  while cur is Some(v) {
    around[v.as_object().raw_ptr().addr()] = around.length()
    cur = v.superview()
  }
  let mut best : (Int32, Int32)? = None
  self.nodes.each(fn(id, n) {
    if id != 0 &&
      around.get(n.view.as_object().raw_ptr().addr()) is Some(far) &&
      !(best is Some((near, _)) && near <= far) {
      best = Some((far, id))
    }
  })
  best.map(b => b.1)
}

///|
/// Where Tab starts with nothing focused: at what was pressed last, while it is
/// still there, or where a node was that had the focus when it was removed.
fn AppKitSurface::pressed_place(self : AppKitSurface) -> Array[Int32]? {
  match self.pressed_node {
    Some(id) => self.place_of(id)
    None => self.gone_place
  }
}

///|
/// Call before `id` leaves the tree: when the focus is in it, Tab goes on from
/// its place, to what comes after it or before it.
fn AppKitSurface::note_focus_gone(self : AppKitSurface, id : Int32) -> Unit {
  if self.focused_node is Some(fid) && (fid == id || self.node_within(fid, id)) {
    self.gone_place = self.place_of(id)
    self.pressed_node = None
  }
}

///|
/// The index in the Tab loop from which one step leads to the stop after
/// `place`, or before it: as in a browser, Tab goes on from what was pressed,
/// also when that takes no focus itself.
fn AppKitSurface::stop_beside(
  self : AppKitSurface,
  place : Array[Int32],
  back~ : Bool,
) -> Int32 {
  let ids = self.key_view_loop_members
  for i, id in ids {
    guard self.place_of(id) is Some(stop) else { continue }
    let mut order = 0
    for k, at in stop {
      if k >= place.length() {
        order = 1
        break
      }
      if at != place[k] {
        order = at.compare(place[k])
        break
      }
    }
    if order == 0 && stop.length() < place.length() {
      // The stop is around what was pressed: it counts as pressed itself.
      if back {
        return i
      }
      continue
    }
    // What stands where the removed one was comes next.
    let taken = order == 0 && self.pressed_node is None
    if order > 0 || (order == 0 && back) || taken {
      return if back { i } else { i - 1 }
    }
  }
  if back {
    ids.length()
  } else {
    -1
  }
}

///|
/// Tab / Shift+Tab along the loop. AppKit's own walk starts from wherever the
/// window last was, so it can leave an open dialog and skip the first stop.
/// Returns `false` for keys that are not ours: a text editor or a web view
/// keeps its Tab.
fn AppKitSurface::step_key_focus(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
  win : @AppKit.NSWindow,
) -> Bool {
  let flags = ev.modifier_flags()
  let addr = fn(o : @Objc2Runtime.Object) { o.raw_ptr().addr() }
  let win_addr = addr(win.as_object())
  guard ev.window() is Some(w) && addr(w.as_object()) == win_addr else {
    return false
  }
  if flags.intersects(
      @AppKit.NSEventModifierFlags::command() |
      @AppKit.NSEventModifierFlags::option() |
      @AppKit.NSEventModifierFlags::control(),
    ) {
    return false
  }
  let ids = self.key_view_loop_members
  let trapped = self.key_view_root() != 0
  let responder = win.first_responder().map(fn(r) { addr(r.as_object()) })
  let mut at = -1
  for i, id in ids {
    if self.focused_node == Some(id) ||
      (
        self.nodes.get(id) is Some(n) &&
        Some(addr(focusable_view(n).as_object())) == responder
      ) {
      at = i
      break
    }
  }
  if at < 0 &&
    !trapped &&
    !(responder is None ||
    responder == Some(win_addr) ||
    responder == Some(addr(self.root_view.as_object()))) {
    return false
  }
  let back = flags.contains(@AppKit.NSEventModifierFlags::shift())
  let n = ids.length()
  let mut i = if at >= 0 {
    at
  } else {
    match self.pressed_place() {
      Some(place) => self.stop_beside(place, back~)
      None => if back { n } else { -1 }
    }
  }
  // A radio group or tab list is one stop; Tab leaves it as a whole.
  let from = if at < 0 { None } else { self.roving_group(ids[at]) }
  for _ in 0..<n {
    i = if back { (i - 1 + n) % n } else { (i + 1) % n }
    if self.roving_group(ids[i]) is Some(g) &&
      (from == Some(g) || self.group_stop(g) != Some(ids[i])) {
      continue
    }
    if self.nodes.get(ids[i]) is Some(node) &&
      focusable_view(node).can_become_key_view() &&
      focus_key_stop(node, win) {
      return true
    }
  }
  trapped || from is Some(_)
}

///|
/// Arrow keys, Home and End for the current list (`note_key_scope`). Returns
/// `true` when delivered.
fn AppKitSurface::route_list_key(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  guard self.key_scope is Some(id) &&
    self.nodes.get(id) is Some(node) &&
    !node.is_hidden &&
    node.view.window() is Some(_) &&
    self.node_handles_key(id) else {
    return false
  }
  if self.focused_node is Some(fid) &&
    (
      !self.node_within(fid, id) ||
      (
        self.nodes.get(fid) is Some(f) &&
        !(f.kind is (RowButton | Button | Link | VStack | HStack))
      )
    ) {
    // A field or a slider has the keyboard and uses these keys itself.
    return false
  }
  self.emit_event(id, KeyDown(input_key_name(ev)))
  true
}

///|
/// Return for the current list, unless something in it has the focus itself.
fn AppKitSurface::route_list_return(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  (self.focused_node is None || self.focused_node == self.key_scope) &&
  self.route_list_key(ev)
}

///|
/// Whether something above the page takes keys. A message in a corner lies
/// there too and takes none.
fn AppKitSurface::dialog_is_open(self : AppKitSurface) -> Bool {
  self.top_layer_ids
  .iter()
  .any(fn(id) {
    self.nodes.get(id) is Some(n) &&
    !n.is_hidden &&
    self.first_key_handler(id) is Some(_)
  })
}

///|
/// Tab or Escape in a focused field that listens for keys: Tab only with
/// `edit_keys`, Escape also without in a field outside dialogs (there it closes
/// the dialog). The field editor reports neither.
fn AppKitSurface::route_edit_key(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  guard self.focused_node is Some(id) &&
    self.nodes.get(id) is Some(node) &&
    node.kind is (TextField | SearchField) &&
    self.node_handles_key(id) &&
    (node.edit_keys || (ev.key_code() == 53 && !self.dialog_is_open())) else {
    return false
  }
  // Escape ends a composition first.
  if ev.window() is Some(win) &&
    win.first_responder() is Some(r) &&
    responder_has_marked_text(r) {
    return false
  }
  self.emit_event(id, KeyDown(input_key_name(ev)))
  // Without `edit_keys` the field still does what it does with Escape itself
  // (a search field empties).
  node.edit_keys
}

///|
fn only_option(ev : @AppKit.NSEvent) -> Bool {
  input_mods_of(ev) == { shift: false, control: false, alt: true, meta: false, }
}

///|
fn only_shift(ev : @AppKit.NSEvent) -> Bool {
  input_mods_of(ev) == { shift: true, control: false, alt: false, meta: false, }
}

///|
fn is_select_all(ev : @AppKit.NSEvent) -> Bool {
  input_mods_of(ev) == { shift: false, control: false, alt: false, meta: true, } &&
  ev.characters_ignoring_modifiers() == Some("a")
}

///|
fn is_copy(ev : @AppKit.NSEvent) -> Bool {
  input_mods_of(ev) == { shift: false, control: false, alt: false, meta: true, } &&
  ev.characters_ignoring_modifiers() == Some("c")
}

///|
/// The innermost node with a `copy` handler around what has the keyboard.
fn AppKitSurface::copy_node(self : AppKitSurface) -> Int32? {
  let scope = match self.key_scope {
    Some(_) => self.key_scope
    None => self.focused_node
  }
  guard scope is Some(from) else { return None }
  let mut cur = from
  while self.nodes.get(cur) is Some(n) {
    if (n.handled_events & @HostDriverCore.HOST_HANDLES_COPY) != 0U {
      return Some(cur)
    }
    if n.parent_id == cur {
      return None
    }
    cur = n.parent_id
  }
  None
}

///|
/// The Copy command for a list, table or anything else that is not text.
fn AppKitSurface::route_copy(self : AppKitSurface) -> Bool {
  guard !self.closed && self.copy_node() is Some(id) else { return false }
  self.emit_event(id, Custom("copy", []))
  true
}

///|
/// Text with the keyboard copies its own selection.
fn responder_copies(responder : @AppKit.NSResponder) -> Bool {
  @Objc2Runtime.object_responds_to_selector(
    responder.as_object(),
    @Objc2Runtime.sel_register(b"copy:"),
  )
}

///|
/// Answer the menu's Copy at the end of the window's responder chain. AppKit
/// greys the item out while `copy_node` finds nothing.
fn AppKitSurface::bind_copy_command(
  self : AppKitSurface,
  window : @AppKit.NSWindow,
) -> Unit {
  let made = @Objc2Runtime.ClassDecl::deriving_anonymous(
      @AppKit.NSResponder::static_class(),
    )
    .action("copy:", fn(_, _) { ignore(self.route_copy()) })
    .with_methods(fn(m) {
      m.add_bool_id("validateMenuItem:", fn(_, _) {
        !self.closed && self.copy_node() is Some(_)
      })
    })
    .instance()
  guard made is Some(obj) else { return }
  let link = @AppKit.NSResponder::from_object(obj)
  let own = window.as_nsresponder()
  link.set_next_responder(own.next_responder())
  own.set_next_responder(Some(link))
  // The chain does not keep its members.
  let kept : Ref[@AppKit.NSResponder?] = Ref(Some(link))
  self.add_window_sub(
    @Objc2Runtime.Subscription::with_active(
      fn() {
        if kept.val is Some(link) {
          kept.val = None
          if own.next_responder() is Some(r) && r == link {
            own.set_next_responder(link.next_responder())
          }
        }
      },
      fn() { kept.val is Some(_) },
    ),
  )
}

///|
/// Whether the key writes something: no shortcut, no function key.
fn types_text(ev : @AppKit.NSEvent) -> Bool {
  let mods = input_mods_of(ev)
  if mods.meta || mods.control {
    return false
  }
  match ev.characters().unwrap_or("").get_char(0) {
    Some(c) => c > ' ' && c != '\u{7f}' && !(c is ('\u{F700}'..<='\u{F8FF}'))
    None => false
  }
}

///|
/// A typed letter for what looks its rows up by them: the open menu, else a
/// focused button (a closed select) or stepped field, else the current list.
fn AppKitSurface::route_typed(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  if self.popup_key_list() is Some(menu) {
    return self.nodes.get(menu) is Some(n) &&
      n.type_select &&
      self.route_popup_key(ev)
  }
  if self.focused_node is Some(id) &&
    self.nodes.get(id) is Some(button) &&
    button.kind is (RowButton | Button) &&
    (button.type_select || button.aria_role == "spinbutton") &&
    self.node_handles_key(id) {
    self.emit_event(id, KeyDown(input_key_name(ev)))
    return true
  }
  guard self.key_scope is Some(id) &&
    self.nodes.get(id) is Some(list) &&
    list.type_select else {
    return false
  }
  self.route_list_key(ev)
}

///|
fn has_shortcut_modifier(ev : @AppKit.NSEvent) -> Bool {
  ev
  .modifier_flags()
  .intersects(
    @AppKit.NSEventModifierFlags::command() |
    @AppKit.NSEventModifierFlags::option() |
    @AppKit.NSEventModifierFlags::shift() |
    @AppKit.NSEventModifierFlags::control(),
  )
}

///|
/// From a plain key on the focus shows, until the next press. Tab and Escape
/// lead away from where it is.
fn AppKitSurface::note_key_use(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Unit {
  let mods = input_mods_of(ev)
  if mods.meta || mods.control || mods.alt {
    return
  }
  self.by_key = true
  if !(ev.key_code() is (48 | 53)) {
    self.show_quiet_focus()
  }
}

///|
/// Monitors hear the keys of every window of the app. One typed in `at` is not
/// for this surface unless it is its `window` or one of its popovers.
fn AppKitSurface::is_key_of_other_window(
  self : AppKitSurface,
  at : @AppKit.NSWindow?,
  window : @AppKit.NSWindow,
) -> Bool {
  at is Some(at) && !same_window(at, window) && !self.owns_popover_window(at)
}

///|
/// Window-local key monitor routing Escape to open top-layer overlays (key
/// events otherwise only reach the first responder, never a dialog panel).
fn AppKitSurface::bind_overlay_escape(
  self : AppKitSurface,
  window : @AppKit.NSWindow,
) -> Unit {
  self.add_window_sub(
    @AppKit.NSEvent::on_local_events(
      @AppKit.NSEventMask::left_mouse_dragged() |
      @AppKit.NSEventMask::left_mouse_up(),
      fn(ev) {
        if !self.closed && forward_detached_drag(ev) {
          None
        } else {
          Some(ev)
        }
      },
    ),
  )
  self.add_window_sub(
    @AppKit.NSEvent::on_local_events(@AppKit.NSEventMask::key_down(), fn(ev) {
      match self.route_key(ev, window) {
        // Nothing wanted it: it may scroll the page.
        Some(left) if self.route_scroll_key(left) => None
        left => left
      }
    }),
  )
}

///|
/// Give a key to what it is for. `None` when it was delivered.
fn AppKitSurface::route_key(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
  window : @AppKit.NSWindow,
) -> @AppKit.NSEvent? {
  let win_addr = window.as_object().raw_ptr().addr()
  let code = ev.key_code()
  if self.closed || self.is_key_of_other_window(ev.window(), window) {
    return Some(ev)
  }
  self.note_key_use(ev)
  if self.key_taker is Some(take) &&
    !(ev.window() is Some(w) &&
    w.first_responder() is Some(r) &&
    responder_has_marked_text(r)) &&
    take(ev) {
    return None
  }
  // What is held is let go before anything else hears Escape.
  if code == 53 && cancel_press_with_key() {
    return None
  }
  if self.route_area_key(ev) {
    return None
  }
  if code == 48 && self.route_edit_key(ev) {
    return None
  }
  if code == 48 {
    // Tab leaves an open menu: it closes and the focus moves on.
    while self.popup_key_list() is Some(_) && self.dismiss_top_popover() {

    }
    // The loop has to be current: handlers may be set after the last commit.
    if self.key_view_loop_dirty {
      self.rebuild_key_view_loop()
    }
    let from = self.focused_node
    guard self.step_key_focus(ev, window) else { return Some(ev) }
    self.close_popovers_left_by_focus(from)
    return None
  }
  // Command+A in a list where several rows can be chosen, instead of the
  // menu's Select All.
  let all = is_select_all(ev)
  let copy = is_copy(ev)
  let typed = types_text(ev)
  // Escape, the arrows, Home, End, Page Up and Down; Return, Enter and
  // Space for a menu.
  if !all &&
    !copy &&
    !typed &&
    !(code is (53 | 123..<=126 | 115 | 119 | 116 | 121 | 36 | 76 | 49)) {
    return Some(ev)
  }
  guard ev.window() is Some(key_win) else { return Some(ev) }
  let in_popover = self.owns_popover_window(key_win)
  if key_win.as_object().raw_ptr().addr() != win_addr && !in_popover {
    return Some(ev)
  }
  match key_win.first_responder() {
    Some(r) if responder_has_marked_text(r) => return Some(ev)
    _ => ()
  }
  if typed {
    // Text goes on being typed under a list of suggestions, not under a
    // context menu.
    let menu_at_point = self.open_popovers.last() is Some(pop) &&
      self.nodes.get(pop) is Some(n) &&
      n.popover_at_x >= 0.0
    return if (
        menu_at_point ||
        !(key_win.first_responder() is Some(r) && responder_copies(r))
      ) &&
      self.route_typed(ev) {
      None
    } else {
      Some(ev)
    }
  }
  if copy {
    // Also without an Edit menu.
    return if !(key_win.first_responder() is Some(r) && responder_copies(r)) &&
      self.route_copy() {
      None
    } else {
      Some(ev)
    }
  }
  if all {
    return if self.key_scope is Some(id) &&
      self.nodes.get(id) is Some(list) &&
      list.aria_multiselectable &&
      self.route_list_key(ev) {
      None
    } else {
      Some(ev)
    }
  }
  if self.route_context_menu_key(ev) {
    return None
  }
  if code != 53 {
    let confirm = code is (36 | 76 | 49)
    let plain = !has_shortcut_modifier(ev)
    if plain && (self.route_field_arrow(ev) || self.route_popup_key(ev)) {
      return None
    }
    // Shift+Return as well: many type it out of habit.
    let newline = code is (36 | 76) &&
      !ev
      .modifier_flags()
      .intersects(
        @AppKit.NSEventModifierFlags::command() |
        @AppKit.NSEventModifierFlags::option() |
        @AppKit.NSEventModifierFlags::control(),
      )
    if newline && self.insert_field_newline() {
      return None
    }
    // Shift with an arrow extends what is chosen.
    if !confirm &&
      only_shift(ev) &&
      (self.route_button_arrow(ev) || self.route_list_key(ev)) {
      return None
    }
    // Option with Up or Down moves what is chosen.
    if code is (125 | 126) && only_option(ev) && self.route_list_key(ev) {
      return None
    }
    return if plain &&
      (
        self.route_overlay_return(ev) ||
        (code is (36 | 76) && self.route_list_return(ev)) ||
        (
          !confirm &&
          (
            self.route_group_key(ev) ||
            self.route_button_arrow(ev) ||
            self.route_list_key(ev)
          )
        )
      ) {
      None
    } else {
      Some(ev)
    }
  }
  if self.dismiss_top_popover() || self.route_edit_key(ev) {
    return None
  }
  if self.top_layer_ids.is_empty() {
    return Some(ev)
  }
  if self.route_overlay_escape() {
    None
  } else {
    Some(ev)
  }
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
