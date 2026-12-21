///|
/// Host side of `HostOps::set_top_layer` and `HostOps::set_handled_events` on
/// WinUI 3: hoisted `position: fixed` elements live directly in the root
/// `Canvas` (`parent_children_vec(0)`), plain containers with their own press
/// handler consume pointer press/release events, and Escape routes to the
/// front-most top-layer overlay's key handler.

///|
fn is_plain_container_kind(kind : @UiHostCore.NativeKind) -> Bool {
  match kind {
    Root | VStack | HStack | ZStack | Grid | Spacer | Image => true
    _ => false
  }
}

///|
fn winui3_overlay_accepts_press(
  disabled : Bool,
  is_hidden : Bool,
  pointer_events : @FabricStyle.PointerEventsMode,
) -> Bool {
  !disabled && !is_hidden && pointer_events is (Auto | BoxOnly)
}

///|
fn winui3_node_accepts_press(node : WinUI3Node) -> Bool {
  winui3_overlay_accepts_press(
    node.disabled,
    node.is_hidden,
    node.pointer_events,
  )
}

///|
fn remove_winui3_id(arr : Array[Int32], target : Int32) -> Unit {
  for i in 0..<arr.length() {
    if arr[i] == target {
      ignore(arr.remove(i))
      return
    }
  }
}

///|
fn clear_winui3_overlay_press(node : WinUI3Node) -> Unit {
  for reg in node.press_regs {
    c_unsubscribe_input(reg.0, reg.1, reg.2)
  }
  node.press_regs.clear()
  for cb_id in node.press_cb_ids {
    event_callbacks.remove(cb_id)
  }
  node.press_cb_ids.clear()
  node.press_active = false
}

///|
fn WinUI3Surface::apply_node_position(
  self : WinUI3Surface,
  node : WinUI3Node,
) -> Unit {
  let y_off = match node.widget {
    WLabel(_, _) if !node.multiline => -1.0
    _ => 0.0
  }
  self.canvas_statics.set_left(node.outer, node.frame_x) catch {
    _ => ()
  }
  self.canvas_statics.set_top(node.outer, node.frame_y + y_off) catch {
    _ => ()
  }
}

///|
/// Keep hoisted elements above root children attached or raised after them.
fn WinUI3Surface::raise_top_layer(self : WinUI3Surface) -> Unit {
  guard self.parent_children_vec(0) is Some(root_kids) else { return }
  for id in self.top_layer_ids {
    match self.nodes.get(id) {
      Some(n) =>
        match
          (@Microsoft_UI_Xaml.ivector_index_of(root_kids, n.outer.as_com()) catch {
            _ => None
          }) {
          Some(idx) => {
            @Microsoft_UI_Xaml.ivector_remove_at(root_kids, idx) catch {
              _ => ()
            }
            @Microsoft_UI_Xaml.ivector_append(root_kids, n.outer.as_com()) catch {
              _ => ()
            }
          }
          None => ()
        }
      None => ()
    }
  }
}

///|
/// `HostOps::set_top_layer`: move a `position: fixed` element between its
/// logical parent's `UIElementCollection` and root (node 0).
fn WinUI3Surface::set_top_layer(
  self : WinUI3Surface,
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
  remove_winui3_id(self.top_layer_ids, node_id)
  if on {
    self.top_layer_ids.push(node_id)
  }
  if node.parent_id is Some(pid) {
    let elem = node.outer.as_com()
    if on {
      match self.parent_children_vec(pid) {
        Some(kids) =>
          match
            (@Microsoft_UI_Xaml.ivector_index_of(kids, elem) catch {
              _ => None
            }) {
            Some(idx) =>
              @Microsoft_UI_Xaml.ivector_remove_at(kids, idx) catch {
                _ => ()
              }
            None => ()
          }
        None => ()
      }
      match self.parent_children_vec(0) {
        Some(root_kids) => {
          @Microsoft_UI_Xaml.ivector_append(root_kids, elem) catch {
            _ => ()
          }
          self.apply_node_position(node)
        }
        None => ()
      }
    } else {
      match self.parent_children_vec(0) {
        Some(root_kids) =>
          match
            (@Microsoft_UI_Xaml.ivector_index_of(root_kids, elem) catch {
              _ => None
            }) {
            Some(idx) =>
              @Microsoft_UI_Xaml.ivector_remove_at(root_kids, idx) catch {
                _ => ()
              }
            None => ()
          }
        None => ()
      }
      match (self.nodes.get(pid), self.parent_children_vec(pid)) {
        (Some(parent), Some(kids)) => {
          let mut xaml_idx = 0
          for cid in parent.children {
            if cid == node_id {
              break
            }
            match self.nodes.get(cid) {
              Some(sib) => if !sib.top_layer { xaml_idx += 1 }
              None => ()
            }
          }
          @Microsoft_UI_Xaml.ivector_insert_at(
            kids,
            xaml_idx.reinterpret_as_uint(),
            elem,
          ) catch {
            _ => @Microsoft_UI_Xaml.ivector_append(kids, elem) catch { _ => () }
          }
          self.apply_node_position(node)
          if pid == 0 {
            self.raise_top_layer()
          }
        }
        _ => ()
      }
    }
  }
  true
}

///|
/// `HostOps::set_handled_events`.
fn WinUI3Surface::set_handled_events(
  self : WinUI3Surface,
  node_id : Int32,
  mask : UInt32,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  node.handled_events = mask
  if !is_plain_container_kind(node.kind) {
    return
  }
  if (mask & @HostDriverCore.HOST_HANDLES_PRESS) != 0U {
    if node.press_regs.is_empty() {
      // Hit testing on an unfilled XAML Border passes through to the backdrop.
      match node.widget {
        WContainer(border, _) =>
          if node.visual_bg is None && node.surface_tok is None {
            match self.make_brush(b'\x00', b'\x00', b'\x00', b'\x00') {
              Some(br) => border.set_background(br) catch { _ => () }
              None => ()
            }
          }
        _ => ()
      }
      let raw = node.outer.as_com().raw()
      let sub = fn(slot : Int32, cb : () -> Unit) {
        let cb_id = register_event_cb(cb)
        node.press_cb_ids.push(cb_id)
        let token = c_subscribe_input(raw, slot, cb_id, 1)
        if token != 0L {
          node.press_regs.push((raw, slot + 1, token))
        }
      }
      sub(WINUI3_ADD_POINTER_PRESSED, fn() {
        match self.nodes.get(node_id) {
          Some(n) if winui3_node_accepts_press(n) => {
            n.press_active = true
            c_input_set_handled()
            self.emit_event(node_id, PressIn)
          }
          _ => ()
        }
      })
      sub(WINUI3_ADD_POINTER_RELEASED, fn() {
        match self.nodes.get(node_id) {
          Some(n) if n.press_active => {
            n.press_active = false
            c_input_set_handled()
            self.emit_event(node_id, PressOut)
            if winui3_node_accepts_press(n) {
              self.emit_event(node_id, Press)
            }
          }
          _ => ()
        }
      })
      let cancel = fn() {
        match self.nodes.get(node_id) {
          Some(n) if n.press_active => {
            n.press_active = false
            self.emit_event(node_id, PressOut)
          }
          _ => ()
        }
      }
      sub(WINUI3_ADD_POINTER_CANCELED, cancel)
      sub(WINUI3_ADD_POINTER_CAPTURE_LOST, cancel)
    }
  } else {
    clear_winui3_overlay_press(node)
  }
}

///|
/// Pure Escape-target resolver shared by `WinUI3Surface` and unit tests.
fn resolve_winui3_overlay_escape_target(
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
fn WinUI3Surface::overlay_escape_target(self : WinUI3Surface) -> Int32? {
  resolve_winui3_overlay_escape_target(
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
        Some(n) => n.parent_id is Some(_)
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
fn WinUI3Surface::route_overlay_escape(self : WinUI3Surface) -> Bool {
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
fn WinUI3Surface::bind_overlay_escape(self : WinUI3Surface) -> Unit {
  guard self.nodes.get(0) is Some(root) else { return }
  let raw = root.outer.as_com().raw()
  let cb_id = register_event_cb(fn() {
    if self.closed || self.top_layer_ids.is_empty() {
      return
    }
    if winui3_key_name(c_key_vk(), c_key_char()) == "Escape" &&
      self.route_overlay_escape() {
      c_input_set_handled()
    }
  })
  self.overlay_key_cb_ids.push(cb_id)
  let token = c_subscribe_input(raw, WINUI3_ADD_KEY_DOWN, cb_id, 2)
  if token != 0L {
    self.overlay_key_regs.push((raw, WINUI3_ADD_KEY_DOWN + 1, token))
  }
}
