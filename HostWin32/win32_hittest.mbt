// ---------------------------------------------------------------------------
// Hit-testing for Scroll, Pan, and Hover in device-independent coordinates
// ---------------------------------------------------------------------------

///|
fn Win32Surface::node_screen_origin_dp(
  self : Win32Surface,
  id : Int32,
) -> (Double, Double) {
  let mut ox = 0.0
  let mut oy = 0.0
  let mut cur : Int32? = Some(id)
  let mut depth = 0
  while depth < 64 {
    depth += 1
    match cur {
      Some(nid) =>
        match self.nodes.get(nid) {
          Some(node) => {
            ox += node.frame_x + node.translate_x
            oy += node.frame_y + node.translate_y
            match node.parent_id {
              Some(pid) => {
                match self.nodes.get(pid) {
                  Some(parent) =>
                    match parent.widget {
                      WScroll(_) => {
                        ox -= parent.scroll_x
                        oy -= parent.scroll_y
                      }
                      _ => ()
                    }
                  None => ()
                }
                cur = Some(pid)
              }
              None => break
            }
          }
          None => break
        }
      None => break
    }
  }
  (ox, oy)
}

///|
fn Win32Surface::hit_test_matching(
  self : Win32Surface,
  id : Int32,
  dp_x : Double,
  dp_y : Double,
  origin_x : Double,
  origin_y : Double,
  pred : (Win32Node) -> Bool,
) -> Int32? {
  let node = match self.nodes.get(id) {
    Some(n) if !n.disposed => n
    _ => return None
  }
  let nx = origin_x + node.frame_x + node.translate_x
  let ny = origin_y + node.frame_y + node.translate_y
  let inside = id == 0 ||
    (
      dp_x >= nx &&
      dp_y >= ny &&
      dp_x <= nx + node.frame_w &&
      dp_y <= ny + node.frame_h
    )
  if !inside {
    return None
  }
  let child_ox = match node.widget {
    WScroll(_) => nx - node.scroll_x
    _ => nx
  }
  let child_oy = match node.widget {
    WScroll(_) => ny - node.scroll_y
    _ => ny
  }
  // Search children in reverse z-order (front-most first)
  let len = node.children.length()
  let mut i = len - 1
  while i >= 0 {
    let cid = node.children[i]
    match self.hit_test_matching(cid, dp_x, dp_y, child_ox, child_oy, pred) {
      Some(found) => return Some(found)
      None => ()
    }
    i -= 1
  }
  if pred(node) {
    Some(id)
  } else {
    None
  }
}

///|
fn Win32Surface::handle_mouse_wheel(
  self : Win32Surface,
  dp_x : Double,
  dp_y : Double,
  delta : Int32,
) -> Unit {
  match
    self.hit_test_matching(0, dp_x, dp_y, 0.0, 0.0, fn(n) {
      match n.widget {
        WScroll(_) => true
        _ => false
      }
    }) {
    Some(scroll_id) =>
      match self.nodes.get(scroll_id) {
        Some(node) => {
          // Standard Win32 WHEEL_DELTA is 120 -> ~48 dp per notch
          let step_dp = -delta.to_double() / 120.0 * 48.0
          let prev_x = node.scroll_x
          let prev_y = node.scroll_y
          if node.scroll_horizontal && !node.scroll_vertical {
            node.scroll_x = clamp_scroll_offset(
              node.scroll_x + step_dp,
              node.content_w,
              node.frame_w,
            )
          } else {
            node.scroll_y = clamp_scroll_offset(
              node.scroll_y + step_dp,
              node.content_h,
              node.frame_h,
            )
          }
          if node.scroll_x != prev_x || node.scroll_y != prev_y {
            self.cancel_active_pointer()
            self.reposition_scroll_children(node)
            node.emit(Scroll(node.scroll_x, node.scroll_y))
          }
        }
        None => ()
      }
    None => ()
  }
}

///|

///|
fn Win32Surface::cancel_active_pointer(self : Win32Surface) -> Unit {
  let prev_pressed = self.pressed_node
  let prev_pan = self.active_pan_node
  self.pressed_node = None
  self.active_pan_node = None
  match prev_pressed {
    Some(pid) =>
      match self.nodes.get(pid) {
        Some(node) if !node.disposed => {
          let was_pressed = node.pressed
          node.pressed = false
          if node.pressed_surface != None {
            win32_invalidate_hwnd(node.outer_hwnd())
          }
          if was_pressed {
            node.emit(PressOut)
          }
          node.emit(PointerCancel)
        }
        _ => ()
      }
    None => ()
  }
  match prev_pan {
    Some(pid) =>
      match self.nodes.get(pid) {
        Some(node) if !node.disposed => {
          node.pressed = false
          if node.pressed_surface != None {
            win32_invalidate_hwnd(node.outer_hwnd())
          }
          if prev_pressed != Some(pid) {
            node.emit(PointerCancel)
          }
          match node.pan_recognizer {
            Some(rec) =>
              match rec.cancel() {
                Some((phase, g)) => node.emit(Pan(phase, g))
                None => ()
              }
            None => ()
          }
        }
        _ => ()
      }
    None => ()
  }
}

///|
fn Win32Surface::handle_pointer_down(
  self : Win32Surface,
  dp_x : Double,
  dp_y : Double,
  ts : Double,
) -> Bool {
  match
    self.hit_test_matching(0, dp_x, dp_y, 0.0, 0.0, fn(n) {
      n.pan_enabled ||
      (match n.widget {
        WRowButton(_, _) => !n.disabled
        _ => false
      })
    }) {
    Some(target_id) =>
      match self.nodes.get(target_id) {
        Some(node) => {
          node.pressed = true
          self.pressed_node = Some(target_id)
          if node.pressed_surface != None {
            win32_invalidate_hwnd(node.outer_hwnd())
          }
          node.emit(PointerDown(dp_x, dp_y, ts))
          if node.pan_enabled {
            let rec = match node.pan_recognizer {
              Some(r) => r
              None => {
                let r = @UiHostCore.PanRecognizer::new(
                  config=@UiHostCore.PanConfig::make(
                    threshold=node.pan_threshold,
                    axis=node.pan_axis,
                    capture=node.pan_capture,
                    cancelable=node.pan_cancelable,
                  ),
                )
                node.pan_recognizer = Some(r)
                r
              }
            }
            self.active_pan_node = Some(target_id)
            match rec.on_down(dp_x, dp_y, ts) {
              Some((phase, g)) => node.emit(Pan(phase, g))
              None => ()
            }
          }
          match node.widget {
            WRowButton(_, _) => node.emit(PressIn)
            _ => ()
          }
          true
        }
        None => false
      }
    None => false
  }
}

///|
fn Win32Surface::handle_pointer_move(
  self : Win32Surface,
  dp_x : Double,
  dp_y : Double,
  ts : Double,
) -> Unit {
  match self.active_pan_node {
    Some(pid) =>
      match self.nodes.get(pid) {
        Some(node) if !node.disposed => {
          node.emit(PointerMove(dp_x, dp_y, ts))
          match node.pan_recognizer {
            Some(rec) =>
              match rec.on_move(dp_x, dp_y, ts) {
                Some((phase, g)) => {
                  if phase == Start {
                    if self.pressed_node == Some(pid) {
                      self.pressed_node = None
                    }
                    if node.pressed {
                      node.pressed = false
                      if node.pressed_surface != None {
                        win32_invalidate_hwnd(node.outer_hwnd())
                      }
                      node.emit(PressOut)
                    }
                  }
                  node.emit(Pan(phase, g))
                }
                None => ()
              }
            None => ()
          }
        }
        _ => self.active_pan_node = None
      }
    None => ()
  }
  let next_hover = self.hit_test_matching(0, dp_x, dp_y, 0.0, 0.0, fn(n) {
    n.hover_enabled ||
    n.hover_surface != None ||
    (n.tracked_states & @UiHostCore.TRACKED_STATE_HOVERED) != 0U
  })
  if next_hover != self.hovered_node {
    match self.hovered_node {
      Some(prev_id) =>
        match self.nodes.get(prev_id) {
          Some(prev) if !prev.disposed => {
            prev.hovered = false
            if prev.hover_surface != None {
              win32_invalidate_hwnd(prev.outer_hwnd())
            }
            prev.emit(Hover(false))
          }
          _ => ()
        }
      None => ()
    }
    self.hovered_node = next_hover
    match next_hover {
      Some(nid) =>
        match self.nodes.get(nid) {
          Some(node) if !node.disposed => {
            node.hovered = true
            if node.hover_surface != None {
              win32_invalidate_hwnd(node.outer_hwnd())
            }
            node.emit(Hover(true))
          }
          _ => ()
        }
      None => ()
    }
  }
}

///|
fn Win32Surface::handle_pointer_up(
  self : Win32Surface,
  dp_x : Double,
  dp_y : Double,
  ts : Double,
) -> Bool {
  let prev_pressed = self.pressed_node
  self.pressed_node = None
  match self.active_pan_node {
    Some(pid) => {
      self.active_pan_node = None
      match self.nodes.get(pid) {
        Some(node) if !node.disposed => {
          let was_pressed = node.pressed
          node.pressed = false
          if node.pressed_surface != None {
            win32_invalidate_hwnd(node.outer_hwnd())
          }
          if was_pressed {
            node.emit(PressOut)
          }
          node.emit(PointerUp(dp_x, dp_y, ts))
          match node.pan_recognizer {
            Some(rec) =>
              match rec.on_up(dp_x, dp_y, ts) {
                Some((phase, g)) => node.emit(Pan(phase, g))
                None => ()
              }
            None => ()
          }
          return true
        }
        _ => return false
      }
    }
    None =>
      match prev_pressed {
        Some(pid) =>
          match self.nodes.get(pid) {
            Some(node) if !node.disposed => {
              let was_pressed = node.pressed
              node.pressed = false
              if node.pressed_surface != None {
                win32_invalidate_hwnd(node.outer_hwnd())
              }
              if was_pressed {
                node.emit(PressOut)
              }
              node.emit(PointerUp(dp_x, dp_y, ts))
              true
            }
            _ => false
          }
        None => false
      }
  }
}

///|
fn Win32Surface::set_tracked_states(
  self : Win32Surface,
  id : Int32,
  mask : UInt32,
) -> Unit {
  match self.nodes.get(id) {
    Some(node) => node.tracked_states = mask
    None => ()
  }
}
