///|
fn AndroidSurface::viewport_size(
  self : AndroidSurface,
) -> (Double, Double, Double) {
  with_jni_frame(fn() {
    let v = self.root_frame.as_view()
    let rw = v.width() - v.padding_left() - v.padding_right()
    let rh = v.height() - v.padding_top() - v.padding_bottom()
    if rw > 0 && rh > 0 {
      return (
        px_to_dp(rw, self.density),
        px_to_dp(rh, self.density),
        self.density,
      )
    }
    let (d, _dark, _dir, vw, vh) = read_activity_density_and_dark(self.activity)
    self.density = d
    (vw, vh, d)
  })
}

///|
fn ceil_dp_to_density(v : Double, density : Double) -> Double {
  if v <= 0.0 {
    return 0.0
  }
  let d = if density > 0.0 { density } else { 1.0 }
  ((v + 0.001) * d).ceil() / d
}

///|
fn AndroidSurface::measure_leaf(
  self : AndroidSurface,
  id : Int32,
  avail_w : Double?,
  avail_h : Double?,
) -> (Double, Double) {
  with_jni_frame(fn() {
    let node = match self.nodes.get(id) {
      Some(n) => n
      None => return (0.0, 0.0)
    }
    let outer = node.outer_view()
    let w_spec = match avail_w {
      Some(aw) if aw > 0.0 =>
        measure_spec_make(self.px(aw), @AndroidView.View_MeasureSpec_AT_MOST)
      _ => measure_spec_make(0, @AndroidView.View_MeasureSpec_UNSPECIFIED)
    }
    let h_spec = match avail_h {
      Some(ah) if ah > 0.0 =>
        measure_spec_make(self.px(ah), @AndroidView.View_MeasureSpec_AT_MOST)
      _ => measure_spec_make(0, @AndroidView.View_MeasureSpec_UNSPECIFIED)
    }
    outer.measure(w_spec, h_spec)
    let raw_w = ceil_dp_to_density(
      px_to_dp(outer.measured_width(), self.density) + node.leaf_pad_w,
      self.density,
    )
    let raw_h = ceil_dp_to_density(
      px_to_dp(outer.measured_height(), self.density) + node.leaf_pad_h,
      self.density,
    )
    let w = match avail_w {
      Some(aw) if aw > 0.0 && raw_w > aw => aw
      _ => raw_w
    }
    (w.max(0.0), raw_h.max(0.0))
  })
}

///|
fn AndroidSurface::set_frame(
  self : AndroidSurface,
  id : Int32,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Unit {
  if !x.is_finite() || !y.is_finite() || !w.is_finite() || !h.is_finite() {
    return
  }
  let node = match self.nodes.get(id) {
    Some(n) => n
    None => return
  }
  let density = self.density
  if node.has_frame &&
    node.frame_x == x &&
    node.frame_y == y &&
    node.frame_w == w &&
    node.frame_h == h &&
    node.last_density == density {
    return
  }
  let size_changed = !node.has_frame ||
    node.frame_w != w ||
    node.frame_h != h ||
    node.last_density != density
  node.frame_x = x
  node.frame_y = y
  node.frame_w = w
  node.frame_h = h
  node.has_frame = true
  node.last_density = density
  if id == 0 {
    return
  }
  with_jni_frame(fn() {
    let w_px = self.px(w).max(0)
    let h_px = self.px(h).max(0)
    let lp = @AndroidWidget.FrameLayout_LayoutParams::new(w_px, h_px)
    lp.set_gravity(@AndroidView.Gravity_TOP | @AndroidView.Gravity_LEFT)
    lp.set_margins(self.px(x), self.px(y), 0, 0)
    node.outer_view().set_layout_params(lp)
    if size_changed && !node.transform_ops.is_empty() {
      self.apply_node_transform(node)
    }
  })
}

///|
fn AndroidSurface::set_scroll_content_size(
  self : AndroidSurface,
  id : Int32,
  w : Double,
  h : Double,
) -> Unit {
  with_jni_frame(fn() {
    match self.nodes.get(id) {
      Some(node) =>
        match node.widget {
          AScroll(_, _, _, inner, _) => {
            let lp = @AndroidWidget.FrameLayout_LayoutParams::new(
              self.px(w).max(0),
              self.px(h).max(0),
            )
            inner.as_view().set_layout_params(lp)
          }
          _ => ()
        }
      None => ()
    }
  })
}

///|
fn AndroidSurface::set_scroll_offset(
  self : AndroidSurface,
  id : Int32,
  x : Double,
  y : Double,
) -> Unit {
  with_jni_frame(fn() {
    match self.nodes.get(id) {
      Some(node) =>
        match node.widget {
          AScroll(_, sv, hsv, _, is_h) => {
            let prev = node.syncing.val
            node.syncing.val = true
            if is_h.val {
              hsv.scroll_to(self.px(x).max(0), self.px(y).max(0))
            } else {
              sv.scroll_to(self.px(x).max(0), self.px(y).max(0))
            }
            node.syncing.val = prev
          }
          _ => ()
        }
      None => ()
    }
  })
}

///|
fn AndroidSurface::bring_to_front(
  self : AndroidSurface,
  parent_id : Int32,
  child_id : Int32,
) -> Unit {
  with_jni_frame(fn() {
    match (self.nodes.get(parent_id), self.nodes.get(child_id)) {
      (Some(parent), Some(child)) => {
        if child.top_layer {
          return
        }
        child.outer_view().bring_to_front()
        let reordered : Array[Int32] = []
        for cid in parent.children {
          if cid != child_id {
            reordered.push(cid)
          }
        }
        reordered.push(child_id)
        parent.children.clear()
        for cid in reordered {
          parent.children.push(cid)
        }
        if parent_id == 0 {
          self.raise_top_layer()
        }
      }
      _ => ()
    }
  })
}

///|
/// Float `pop` next to its trigger: the sibling right before the node
/// (`[trigger, popover]`), else the node's own button. The window flips above
/// by itself when there is no room below.
fn AndroidSurface::show_anchored_popover(
  self : AndroidSurface,
  node : AndroidNode,
  id : Int32,
  pop : @AndroidWidget.PopupWindow,
  side : String,
) -> Unit {
  let mut anchor = node
  if node.parent_id is Some(pid) && self.nodes.get(pid) is Some(parent) {
    for cid in parent.children {
      if cid == id {
        break
      }
      if self.nodes.get(cid) is Some(n) &&
        !(n.widget is APopover(_, _, _, _)) &&
        n.frame_h > 0.0 {
        anchor = n
      }
    }
  }
  let (aw, ah) = (anchor.frame_w, anchor.frame_h)
  let (w, h, gap) = (node.popover_w, node.popover_h, node.popover_offset)
  let along = fn(room : Double, size : Double) {
    match node.popover_align {
      Center => (room - size) / 2.0
      End => room - size
      _ => 0.0
    }
  }
  // Offsets are from the anchor's bottom-left corner.
  let (dx, dy) = match side {
    "top" => (along(aw, w), -(ah + h + gap))
    "left" => (-(w + gap), along(ah, h) - ah)
    "right" => (aw + gap, along(ah, h) - ah)
    _ => (along(aw, w), gap)
  }
  pop.set_focusable(!node.popover_hint)
  pop.set_touchable(!node.popover_hint)
  let view = anchor.outer_view()
  // Next frame: the anchor may not be attached to the window yet.
  let show = @JavaLang.Runnable::implement(fn() {
    if self.closed || node.disposed.val || !node.is_open {
      return
    }
    with_jni_frame(fn() {
      if pop.is_showing() {
        pop.dismiss()
      }
      pop.show_as_drop_down_int_int(view, self.px(dx), self.px(dy))
    })
  }) catch {
    _ => return
  }
  ignore(self.root_frame.as_view().post_delayed(show, 0L))
}

///|
fn AndroidSurface::set_popover_frame(
  self : AndroidSurface,
  id : Int32,
  w : Double,
  h : Double,
) -> Unit {
  with_jni_frame(fn() {
    match self.nodes.get(id) {
      Some(node) => {
        node.popover_w = w
        node.popover_h = h
        match node.widget {
          APopover(_, pop, inner, _) => {
            let w_px = self.px(w).max(0)
            let h_px = self.px(h).max(0)
            let lp = @AndroidWidget.FrameLayout_LayoutParams::new(w_px, h_px)
            inner.as_view().set_layout_params(lp)
            pop.set_width(w_px)
            pop.set_height(h_px)
            if node.is_open && node.popover_placement is Some(side) {
              self.show_anchored_popover(node, id, pop, side)
            }
          }
          _ => ()
        }
      }
      None => ()
    }
  })
}
