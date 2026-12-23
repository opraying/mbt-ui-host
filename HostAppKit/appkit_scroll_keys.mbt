///|
/// Keys that scroll the page, as in a browser: Space and Shift+Space, Page Up
/// and Page Down, Home and End, the arrows, and Command with Up and Down. They
/// come here only when nothing else wanted them.

///|
/// How far an arrow key scrolls.
const SCROLL_KEY_LINE : Double = 40.0

///|
priv enum ScrollKey {
  Line(Int32, Int32)
  Page(Int32)
  End(Int32)
}

///|
fn scroll_key_of(
  code : UInt16,
  mods : @UiHostCore.InputModifiers,
) -> ScrollKey? {
  let plain = !(mods.shift || mods.control || mods.alt || mods.meta)
  let only_meta = mods.meta && !(mods.shift || mods.control || mods.alt)
  let maybe_shift = !(mods.control || mods.alt || mods.meta)
  match code {
    49 if maybe_shift => Some(Page(if mods.shift { -1 } else { 1 }))
    121 if plain => Some(Page(1))
    116 if plain => Some(Page(-1))
    115 if plain => Some(End(-1))
    119 if plain => Some(End(1))
    125 if plain => Some(Line(0, 1))
    126 if plain => Some(Line(0, -1))
    123 if plain => Some(Line(-1, 0))
    124 if plain => Some(Line(1, 0))
    125 if only_meta => Some(End(1))
    126 if only_meta => Some(End(-1))
    _ => None
  }
}

///|
/// Whether `node` is a scroll view that can still go this way.
fn scroll_has_room(node : AppKitNode, dx : Int32, dy : Int32) -> Bool {
  guard node.kind == Scroll && !node.is_hidden && node.clip_view is Some(clip) else {
    return false
  }
  let port = clip.as_nsview().bounds()
  let doc = node.content_view.frame().size
  let room = fn(way : Int32, at : Double, view : Double, size : Double) {
    (way < 0 && at > 0.5) || (way > 0 && at + view < size - 0.5)
  }
  room(dx, port.origin.x, port.size.width, doc.width) ||
  room(dy, port.origin.y, port.size.height, doc.height)
}

///|
/// The scroll view a key moves: the nearest one around what has the keyboard or
/// was pressed last that can go this way, else the largest one on the page.
fn AppKitSurface::scroll_for_key(
  self : AppKitSurface,
  dx : Int32,
  dy : Int32,
) -> Int32? {
  // A dialog keeps the page behind it still.
  let root = self.key_view_root()
  let start = match self.focused_node {
    Some(_) => self.focused_node
    None => self.pressed_node
  }
  let mut around = false
  if start is Some(from) && (root == 0 || self.node_within(from, root)) {
    let mut cur = from
    while self.nodes.get(cur) is Some(n) {
      if n.kind == Scroll {
        around = true
        if scroll_has_room(n, dx, dy) {
          return Some(cur)
        }
      }
      if cur == root || n.parent_id == cur {
        break
      }
      cur = n.parent_id
    }
  }
  if around {
    // It is at its end: another part of the page has nothing to do with it.
    return None
  }
  let mut best : (Double, Int32)? = None
  self.nodes.each(fn(id, n) {
    if scroll_has_room(n, dx, dy) &&
      !n.view.is_hidden_or_has_hidden_ancestor() &&
      (root == 0 || self.node_within(id, root)) {
      let area = n.last_w * n.last_h
      if !(best is Some((most, _)) && most >= area) {
        best = Some((area, id))
      }
    }
  })
  best.map(b => b.1)
}

///|
fn AppKitSurface::scroll_by_key(self : AppKitSurface, key : ScrollKey) -> Bool {
  let (dx, dy) = match key {
    Line(x, y) => (x, y)
    Page(y) | End(y) => (0, y)
  }
  guard self.scroll_for_key(dx, dy) is Some(id) &&
    self.nodes.get(id) is Some(node) &&
    node.clip_view is Some(clip) else {
    return false
  }
  let port = clip.as_nsview().bounds()
  let doc = node.content_view.frame().size
  // Quick keys add up: the next one starts from where this one leads.
  let (x, y) = match self.key_scroll {
    Some((at, x, y)) if at == id => (x, y)
    _ => (port.origin.x, port.origin.y)
  }
  let by = match key {
    Line(_, _) => SCROLL_KEY_LINE
    // Some of what was read stays in view.
    Page(_) => (port.size.height * 0.875).max(port.size.height - 80.0)
    End(_) => doc.height
  }
  let to = fn(from : Double, way : Int32, view : Double, size : Double) {
    (from + way.to_double() * by).min(size - view).max(0.0)
  }
  self.scroll_smoothly(
    id,
    node,
    to(x, dx, port.size.width, doc.width),
    to(y, dy, port.size.height, doc.height),
  )
  true
}

///|
/// Scroll as the user does: the app hears of it on the way.
fn AppKitSurface::scroll_smoothly(
  self : AppKitSurface,
  id : Int32,
  node : AppKitNode,
  x : Double,
  y : Double,
) -> Unit {
  guard node.scroll_view is Some(sv) && node.clip_view is Some(clip) else {
    return
  }
  let to = @CoreFoundation.CGPoint::new(x, y)
  if @AppKit.is_reduce_motion_enabled() || node.view.window() is None {
    clip.scroll_to_point(to)
    sv.reflect_scrolled_clip_view(clip)
    return
  }
  self.key_scroll = Some((id, x, y))
  @AppKit.NSAnimationContext::run_animation_group_completion_handler(
    fn(context) {
      context.set_duration(0.16)
      let moving = @AppKit.NSAnimatablePropertyContainer::from_object(
        clip.as_object(),
      ).animator()
      @AppKit.NSView::from_object(moving.as_object()).set_bounds_origin(to)
      sv.reflect_scrolled_clip_view(clip)
    },
    fn() {
      // Unless a later key leads further.
      if !self.closed &&
        self.key_scroll is Some((at, tx, ty)) &&
        at == id &&
        tx == x &&
        ty == y {
        self.key_scroll = None
        self.emit_event(id, Custom("scroll_end", []))
        self.hover_at_rest()
      }
    },
  )
}

///|
/// A key nothing else wanted. `true` when it scrolled something.
fn AppKitSurface::route_scroll_key(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  guard !self.closed &&
    scroll_key_of(ev.key_code(), input_mods_of(ev)) is Some(key) &&
    self.open_popovers.is_empty() &&
    self.window is Some(win) &&
    ev.window() is Some(own) &&
    same_window(own, win) else {
    return false
  }
  // Text, a web view and controls of the system use these keys themselves.
  let addr = fn(o : @Objc2Runtime.Object) { o.raw_ptr().addr() }
  let responder = win.first_responder().map(r => addr(r.as_object()))
  let drawn = responder is None ||
    responder == Some(addr(win.as_object())) ||
    responder == Some(addr(self.root_view.as_object())) ||
    (responder is Some(at) && key_focus_views.contains(at))
  if !drawn {
    return false
  }
  // Space presses a button.
  if ev.key_code() == 49 &&
    self.focused_node is Some(id) &&
    self.nodes.get(id) is Some(n) &&
    n.kind is (RowButton | Link) {
    return false
  }
  self.scroll_by_key(key)
}
