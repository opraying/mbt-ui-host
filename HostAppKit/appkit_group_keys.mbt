// Radio groups, tab lists, toggle groups and menu bars: one stop in the Tab loop, the arrow
// keys move inside (WAI-ARIA roving focus). Works from the roles alone.

///|
/// The group `id` is a member of. A button that handles keys itself is not.
fn AppKitSurface::roving_group(self : AppKitSurface, id : Int32) -> Int32? {
  guard self.nodes.get(id) is Some(node) &&
    node.kind is (RowButton | Button) &&
    (node.aria_role == "menuitem" || !self.node_handles_key(id)) else {
    return None
  }
  let role = if node.aria_role == "menuitem" {
    // The titles of a menu bar. They answer to Down themselves.
    "menubar"
  } else if node.aria_role == "radio" {
    "radiogroup"
  } else if node.aria_role == "tab" {
    "tablist"
  } else if !node.aria_pressed.is_empty() {
    "group"
  } else {
    return None
  }
  let mut cur = node
  for _ in 0..<64 {
    let up = cur.parent_id
    guard self.nodes.get(up) is Some(p) else { return None }
    if p.aria_role == role {
      return Some(up)
    }
    // The rows of an open menu are no titles of the bar it hangs from.
    if p.parent_id == up || p.kind == Popover {
      return None
    }
    cur = p
  }
  None
}

///|
fn AppKitSurface::group_members(
  self : AppKitSurface,
  group : Int32,
) -> Array[Int32] {
  self.key_view_loop_members.filter(id => {
    self.roving_group(id) == Some(group) &&
    self.nodes.get(id) is Some(n) &&
    focusable_view(n).can_become_key_view()
  })
}

///|
/// Where Tab enters a group: the chosen member, else the first.
fn AppKitSurface::group_stop(self : AppKitSurface, group : Int32) -> Int32? {
  let members = self.group_members(group)
  for id in members {
    if self.nodes.get(id) is Some(n) &&
      (
        n.aria_checked == "true" ||
        n.aria_selected == "true" ||
        n.aria_pressed == "true"
      ) {
      return Some(id)
    }
  }
  members.get(0)
}

///|
/// The member a key leads to. Tabs and toggles sit in a row and leave Up and
/// Down alone.
fn AppKitSurface::group_target(
  self : AppKitSurface,
  id : Int32,
  key : String,
) -> Int32? {
  guard self.roving_group(id) is Some(group) && self.nodes.get(id) is Some(node) else {
    return None
  }
  let members = self.group_members(group)
  let n = members.length()
  guard members.search(id) is Some(at) else { return None }
  let radio = node.aria_role == "radio"
  match key {
    "ArrowRight" => Some(members[(at + 1) % n])
    "ArrowLeft" => Some(members[(at + n - 1) % n])
    "ArrowDown" if radio => Some(members[(at + 1) % n])
    "ArrowUp" if radio => Some(members[(at + n - 1) % n])
    "Home" => Some(members[0])
    "End" => Some(members[n - 1])
    _ => None
  }
}

///|
/// Moves the focus; a radio or a tab is chosen by it, a toggle waits for Space
/// and a menu title for Down.
fn AppKitSurface::route_group_key(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  guard self.focused_node is Some(id) &&
    self.window is Some(win) &&
    self.group_target(id, input_key_name(ev)) is Some(next) &&
    self.nodes.get(next) is Some(node) else {
    return false
  }
  if next != id &&
    focus_key_stop(node, win) &&
    node.aria_pressed.is_empty() &&
    node.aria_role != "menuitem" {
    self.emit_event(next, Press)
  }
  true
}
