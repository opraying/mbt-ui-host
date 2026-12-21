///|
/// Host side of `HostOps::set_top_layer` and `HostOps::set_handled_events` on
/// GTK4: hoisted `position: fixed` widgets live directly in `root_fixed`,
/// plain containers with their own press handler claim clicks via
/// `@Gtk.GestureClick`, and Escape routes to the front-most top-layer overlay.

///|
fn is_plain_container_kind(kind : @UiHostCore.NativeKind) -> Bool {
  match kind {
    Root | VStack | HStack | ZStack | Grid | Spacer | Image => true
    _ => false
  }
}

///|
fn gtk_overlay_accepts_press(
  disabled : Bool,
  is_hidden : Bool,
  pointer_events : @FabricStyle.PointerEventsMode,
) -> Bool {
  !disabled && !is_hidden && pointer_events is (Auto | BoxOnly)
}

///|
fn gtk_node_accepts_press(node : GtkNode) -> Bool {
  gtk_overlay_accepts_press(node.disabled, node.is_hidden, node.pointer_events)
}

///|
fn remove_gtk_id(arr : Array[Int32], target : Int32) -> Unit {
  for i in 0..<arr.length() {
    if arr[i] == target {
      ignore(arr.remove(i))
      return
    }
  }
}

///|
fn clear_gtk_overlay_click(node : GtkNode) -> Unit {
  for sub in node.overlay_click_subs {
    sub.cancel()
  }
  node.overlay_click_subs.clear()
  match node.overlay_click_ctrl {
    Some(ctrl) => {
      node.outer_widget().remove_controller(ctrl)
      node.overlay_click_ctrl = None
    }
    None => ()
  }
}

///|
/// Keep hoisted widgets above root children attached or raised after them.
fn GtkSurface::raise_top_layer(self : GtkSurface) -> Unit {
  for id in self.top_layer_ids {
    match self.nodes.get(id) {
      Some(n) => {
        let outer = n.outer_widget()
        match self.root_fixed.last_child() {
          Some(last) =>
            outer.insert_after(
              self.root_fixed.as_gtk_widget(),
              previous_sibling=last,
            )
          None => ()
        }
      }
      None => ()
    }
  }
}

///|
/// `HostOps::set_top_layer`: move a `position: fixed` widget between its
/// logical parent's `GtkFixed` and `root_fixed`.
fn GtkSurface::set_top_layer(
  self : GtkSurface,
  node_id : Int32,
  on : Bool,
) -> Bool {
  guard node_id > 0 && self.nodes.get(node_id) is Some(node) else {
    return false
  }
  if node.top_layer == on {
    return true
  }
  node.top_layer = on
  remove_gtk_id(self.top_layer_ids, node_id)
  if on {
    self.top_layer_ids.push(node_id)
  }
  let outer = node.outer_widget()
  let attached = outer.parent() is Some(_)
  if attached {
    if on {
      match node.parent_id {
        Some(pid) =>
          match self.nodes.get(pid) {
            Some(parent) =>
              match GtkSurface::container_fixed_of(parent) {
                Some(fixed) => fixed.remove(outer)
                None => ()
              }
            None => ()
          }
        None => ()
      }
      self.root_fixed.put(outer, node.frame_x, node.frame_y)
      self.apply_node_frame(node)
    } else {
      self.root_fixed.remove(outer)
      match node.parent_id {
        Some(pid) =>
          match self.nodes.get(pid) {
            Some(parent) =>
              match GtkSurface::container_fixed_of(parent) {
                Some(fixed) => {
                  fixed.put(outer, node.frame_x, node.frame_y)
                  let mut insert_idx = parent.children.length()
                  for i in 0..<parent.children.length() {
                    if parent.children[i] == node_id {
                      insert_idx = i
                      break
                    }
                  }
                  let mut prev_w : @Gtk.Widget? = None
                  for i = insert_idx - 1; i >= 0; i = i - 1 {
                    match self.nodes.get(parent.children[i]) {
                      Some(prev_n) =>
                        if !prev_n.top_layer {
                          prev_w = Some(prev_n.outer_widget())
                          break
                        }
                      None => ()
                    }
                  }
                  match prev_w {
                    Some(pw) => outer.insert_after(fixed, previous_sibling=pw)
                    None => {
                      let mut next_w : @Gtk.Widget? = None
                      for i = insert_idx + 1
                          i < parent.children.length()
                          i = i + 1 {
                        match self.nodes.get(parent.children[i]) {
                          Some(next_n) =>
                            if !next_n.top_layer {
                              next_w = Some(next_n.outer_widget())
                              break
                            }
                          None => ()
                        }
                      }
                      match next_w {
                        Some(nw) => outer.insert_before(fixed, next_sibling=nw)
                        None => ()
                      }
                    }
                  }
                  self.apply_node_frame(node)
                  if pid == 0 {
                    self.raise_top_layer()
                  }
                }
                None => ()
              }
            None => ()
          }
        None => ()
      }
    }
  }
  true
}

///|
/// `HostOps::set_handled_events`.
fn GtkSurface::set_handled_events(
  self : GtkSurface,
  node_id : Int32,
  mask : UInt32,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  node.handled_events = mask
  if !is_plain_container_kind(node.kind) {
    return
  }
  if (mask & @HostDriverCore.HOST_HANDLES_PRESS) != 0U {
    if node.overlay_click_ctrl is None {
      let ctrl = @Gtk.GestureClick::new()
      let s_press = ctrl
        .connect_pressed(fn(g, _n, _x, _y) {
          if gtk_node_accepts_press(node) {
            ignore(g.set_state(@Gtk.EventSequenceState::Claimed))
            node.emit(PressIn)
          }
        })
        .to_subscription(ctrl)
      let s_rel = ctrl
        .connect_released(fn(_g, _n, _x, _y) {
          node.emit(PressOut)
          if gtk_node_accepts_press(node) {
            node.emit(Press)
          }
        })
        .to_subscription(ctrl)
      let s_cancel = ctrl
        .connect_cancel(fn(_g, _seq) { node.emit(PressOut) })
        .to_subscription(ctrl)
      let s_stop = ctrl
        .connect_stopped(fn(_g) { node.emit(PressOut) })
        .to_subscription(ctrl)
      let s_unpaired = ctrl
        .connect_unpaired_release(fn(_g, _x, _y, _btn, _seq) {
          node.emit(PressOut)
        })
        .to_subscription(ctrl)
      node.overlay_click_subs.push(s_press)
      node.overlay_click_subs.push(s_rel)
      node.overlay_click_subs.push(s_cancel)
      node.overlay_click_subs.push(s_stop)
      node.overlay_click_subs.push(s_unpaired)
      node.outer_widget().add_controller(ctrl)
      node.overlay_click_ctrl = Some(ctrl)
    }
  } else {
    clear_gtk_overlay_click(node)
  }
}

///|
/// Pure Escape-target resolver shared by `GtkSurface` and unit tests.
fn resolve_gtk_overlay_escape_target(
  top_layer_ids : Array[Int32],
  focused_node : Int32?,
  is_hidden~ : (Int32) -> Bool,
  is_attached~ : (Int32) -> Bool,
  parent_of~ : (Int32) -> Int32?,
  children_of~ : (Int32) -> Array[Int32],
  handles_key~ : (Int32) -> Bool,
  is_text_input~ : (Int32) -> Bool,
) -> Int32? {
  let node_within = fn(id : Int32, ancestor_id : Int32) -> Bool {
    let mut cur = id
    let mut steps = 0
    while steps < 4096 {
      if cur == ancestor_id {
        return true
      }
      match parent_of(cur) {
        Some(pid) if pid != cur && pid >= 0 => cur = pid
        _ => return false
      }
      steps += 1
    }
    false
  }
  let first_key_handler = fn(root_id : Int32) -> Int32? {
    let stack = [root_id]
    while stack.pop() is Some(id) {
      if is_hidden(id) {
        continue
      }
      if handles_key(id) {
        return Some(id)
      }
      let kids = children_of(id)
      for i = kids.length() - 1; i >= 0; i = i - 1 {
        stack.push(kids[i])
      }
    }
    None
  }
  for i = top_layer_ids.length() - 1; i >= 0; i = i - 1 {
    let root_id = top_layer_ids[i]
    if is_hidden(root_id) || !is_attached(root_id) {
      continue
    }
    match focused_node {
      Some(fid) if node_within(fid, root_id) => {
        let mut cur = fid
        while true {
          if !is_text_input(cur) && handles_key(cur) {
            return Some(cur)
          }
          if cur == root_id {
            break
          }
          match parent_of(cur) {
            Some(pid) => cur = pid
            None => break
          }
        }
      }
      _ => ()
    }
    match first_key_handler(root_id) {
      Some(id) => return Some(id)
      None => ()
    }
  }
  None
}

///|
fn GtkSurface::overlay_escape_target(self : GtkSurface) -> Int32? {
  resolve_gtk_overlay_escape_target(
    self.top_layer_ids,
    self.focused_node,
    is_hidden=fn(id) {
      match self.nodes.get(id) {
        Some(n) => n.is_hidden
        None => true
      }
    },
    is_attached=fn(id) {
      match self.nodes.get(id) {
        Some(n) => n.outer_widget().parent() is Some(_)
        None => false
      }
    },
    parent_of=fn(id) {
      match self.nodes.get(id) {
        Some(n) => n.parent_id
        None => None
      }
    },
    children_of=fn(id) {
      match self.nodes.get(id) {
        Some(n) => n.children
        None => []
      }
    },
    handles_key=fn(id) {
      match self.nodes.get(id) {
        Some(n) => (n.handled_events & @HostDriverCore.HOST_HANDLES_KEY) != 0U
        None => false
      }
    },
    is_text_input=fn(id) {
      match self.nodes.get(id) {
        Some(n) => n.kind == TextField || n.kind == SearchField
        None => false
      }
    },
  )
}

///|
fn GtkSurface::route_overlay_escape(self : GtkSurface) -> Bool {
  if self.closed || self.top_layer_ids.is_empty() {
    return false
  }
  guard self.overlay_escape_target() is Some(target) else { return false }
  if self.focused_node == Some(target) {
    return false
  }
  match self.nodes.get(target) {
    Some(n) => {
      n.emit(KeyDown("Escape"))
      true
    }
    None => false
  }
}

///|
fn GtkSurface::bind_overlay_escape(self : GtkSurface) -> Unit {
  let key_ctrl = @Gtk.EventControllerKey::new()
  let sub = key_ctrl
    .connect_key_pressed(fn(_ctrl, keyval, _keycode, _state) {
      if self.closed || self.top_layer_ids.is_empty() {
        return false
      }
      if normalize_gdk_key_name(keyval) != "Escape" {
        return false
      }
      self.route_overlay_escape()
    })
    .to_subscription(key_ctrl)
  self.device_subs.push(sub)
  match self.window {
    Some(win) => win.add_controller(key_ctrl)
    None => self.root_fixed.add_controller(key_ctrl)
  }
}
