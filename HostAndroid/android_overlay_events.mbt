///|
/// Host side of `HostOps::set_top_layer` and `HostOps::set_handled_events` on
/// Android: hoisted `position: fixed` views live directly under `root_frame`,
/// plain containers with their own press handler become press targets, and
/// Escape routes to the front-most top-layer overlay's key handler.

///|
fn is_plain_container_kind(kind : @UiHostCore.NativeKind) -> Bool {
  match kind {
    Root | VStack | HStack | ZStack | Grid | Spacer | Image => true
    _ => false
  }
}

///|
fn android_overlay_accepts_press(
  disabled : Bool,
  is_hidden : Bool,
  pointer_events : @FabricStyle.PointerEventsMode,
) -> Bool {
  !disabled && !is_hidden && pointer_events is (Auto | BoxOnly)
}

///|
fn android_node_accepts_press(node : AndroidNode) -> Bool {
  android_overlay_accepts_press(
    node.disabled,
    node.is_hidden,
    node.pointer_events,
  )
}

///|
fn remove_android_id(arr : Array[Int32], target : Int32) -> Unit {
  for i in 0..<arr.length() {
    if arr[i] == target {
      ignore(arr.remove(i))
      return
    }
  }
}

///|
fn sync_android_overlay_clickability(node : AndroidNode) -> Unit {
  if !node.press_listener_bound || !is_plain_container_kind(node.kind) {
    return
  }
  let want = (node.handled_events & @HostDriverCore.HOST_HANDLES_PRESS) != 0U &&
    android_node_accepts_press(node)
  node.outer_view().set_clickable(want)
}

///|
fn AndroidSurface::make_android_layout_params(
  self : AndroidSurface,
  node : AndroidNode,
) -> @AndroidWidget.FrameLayout_LayoutParams {
  let lp = @AndroidWidget.FrameLayout_LayoutParams::new(
    self.px(node.frame_w).max(0),
    self.px(node.frame_h).max(0),
  )
  lp.set_gravity(@AndroidView.Gravity_TOP | @AndroidView.Gravity_LEFT)
  lp.set_margins(self.px(node.frame_x), self.px(node.frame_y), 0, 0)
  lp
}

///|
/// Keep hoisted views above root children attached or raised after them.
fn AndroidSurface::raise_top_layer(self : AndroidSurface) -> Unit {
  for id in self.top_layer_ids {
    match self.nodes.get(id) {
      Some(n) => n.outer_view().bring_to_front()
      None => ()
    }
  }
}

///|
/// `HostOps::set_top_layer`: move a `position: fixed` node's view into the
/// root `FrameLayout` (frames arrive in window coordinates), or back under its
/// logical parent at its non-top-layer index.
fn AndroidSurface::set_top_layer(
  self : AndroidSurface,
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
  remove_android_id(self.top_layer_ids, node_id)
  if on {
    self.top_layer_ids.push(node_id)
  }
  if node.parent_id is Some(pid) {
    with_jni_frame(fn() {
      let outer = node.outer_view()
      if on {
        match self.nodes.get(pid) {
          Some(parent) =>
            match parent.container_frame() {
              Some(fl) => fl.remove_view(outer)
              None => ()
            }
          None => ()
        }
        let lp = self.make_android_layout_params(node)
        self.root_frame.add_view_layout_params(outer, lp)
      } else {
        self.root_frame.remove_view(outer)
        match self.nodes.get(pid) {
          Some(parent) =>
            match parent.container_frame() {
              Some(fl) => {
                let mut android_idx = 0
                for cid in parent.children {
                  if cid == node_id {
                    break
                  }
                  match self.nodes.get(cid) {
                    Some(sib) => if !sib.top_layer { android_idx += 1 }
                    None => ()
                  }
                }
                let lp = self.make_android_layout_params(node)
                fl.add_view_int_layout_params(outer, android_idx, lp)
                if pid == 0 {
                  self.raise_top_layer()
                }
              }
              None => ()
            }
          None => ()
        }
      }
    })
  }
  true
}

///|
/// `HostOps::set_handled_events`.
fn AndroidSurface::set_handled_events(
  self : AndroidSurface,
  node_id : Int32,
  mask : UInt32,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  node.handled_events = mask
  if !is_plain_container_kind(node.kind) {
    return
  }
  with_jni_frame(fn() {
    let outer = node.outer_view()
    if (mask & @HostDriverCore.HOST_HANDLES_PRESS) != 0U {
      if !node.press_listener_bound {
        node.press_listener_bound = true
        let disp = node.disposed
        let sync = node.syncing
        let lis = node.listener
        try {
          let click = @AndroidView.View_OnClickListener::implement(fn(_v) {
            match self.nodes.get(node_id) {
              Some(n) =>
                if (n.handled_events & @HostDriverCore.HOST_HANDLES_PRESS) != 0U &&
                  android_node_accepts_press(n) {
                  emit_node_event(disp, sync, lis, Press)
                }
              None => ()
            }
          })
          outer.set_on_click_listener(Some(click))
        } catch {
          _ => ()
        }
        self.ensure_touch_listener(node_id, node)
      }
      sync_android_overlay_clickability(node)
    } else if node.press_listener_bound {
      node.press_listener_bound = false
      node.press_active = false
      outer.set_clickable(false)
      let null_click : @AndroidView.View_OnClickListener? = None
      outer.set_on_click_listener(null_click)
    }
  })
}

///|
/// Pure Escape-target resolver shared by `AndroidSurface` and unit tests.
fn resolve_android_overlay_escape_target(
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
fn AndroidSurface::overlay_escape_target(self : AndroidSurface) -> Int32? {
  resolve_android_overlay_escape_target(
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
fn AndroidSurface::route_overlay_escape(self : AndroidSurface) -> Bool {
  if self.closed || self.top_layer_ids.is_empty() {
    return false
  }
  guard self.overlay_escape_target() is Some(target) else { return false }
  if self.focused_node == Some(target) {
    return false
  }
  match self.nodes.get(target) {
    Some(n) => {
      emit_node_event(n.disposed, n.syncing, n.listener, KeyDown("Escape"))
      true
    }
    None => false
  }
}

///|
fn AndroidSurface::bind_overlay_escape(self : AndroidSurface) -> Unit {
  try {
    let kl = @AndroidView.View_OnKeyListener::implement(fn(
      _v,
      keycode,
      ev_opt,
    ) {
      if self.closed || self.top_layer_ids.is_empty() {
        return false
      }
      if keycode != @AndroidView.KeyEvent_KEYCODE_ESCAPE {
        return false
      }
      match ev_opt {
        Some(ev) if ev.action() == @AndroidView.KeyEvent_ACTION_DOWN =>
          self.route_overlay_escape()
        _ => false
      }
    })
    self.root_frame.as_view().set_on_key_listener(kl)
  } catch {
    _ => ()
  }
}
