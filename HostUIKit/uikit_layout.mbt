///|
fn UIKitSurface::viewport_size(self : UIKitSurface) -> (Double, Double, Double) {
  self.sync_root_frame()
  let b = self.window.as_uiview().bounds()
  let w = if b.size.width > 0.0 { b.size.width } else { 393.0 }
  let h = if b.size.height > 0.0 { b.size.height } else { 852.0 }
  (w, h, self.display_scale())
}

///|
/// The window's display scale (3 on current iPhones): its trait collection's
/// `displayScale`, else its screen's scale, else 2. Not
/// `UIWindow.contentScaleFactor`, which stays 1 for a window that does not
/// draw its own content, so guests, canvases and GPU surfaces ran at 1x.
fn UIKitSurface::display_scale(self : UIKitSurface) -> Double {
  guard @UIKit.is_uikit_available() else { return 2.0 }
  let traits = self.window
    .as_uiview()
    .as_uitraitenvironment()
    .trait_collection()
  let ds = traits.display_scale()
  if ds > 0.0 {
    return ds
  }
  let s = self.window.screen().scale()
  if s > 0.0 {
    s
  } else {
    2.0
  }
}

///|
fn UIKitSurface::titlebar_safe_insets(
  self : UIKitSurface,
) -> @UiHostCore.Insets {
  insets_from_ui_edge_insets(self.root_view.safe_area_insets_or_zero())
}

///|
fn uikit_label_measures_lookup(
  node : UIKitNode,
  key : Double,
) -> (Double, Double)? {
  for e in node.label_measures {
    if e.0 == key {
      return Some((e.1, e.2))
    }
  }
  if key > 0.0 {
    for e in node.label_measures {
      if e.0 < 0.0 && key >= e.1 {
        return Some((e.1, e.2))
      }
    }
  }
  None
}

///|
fn uikit_label_measures_store(
  node : UIKitNode,
  key : Double,
  w : Double,
  h : Double,
) -> Unit {
  if node.label_measures.length() >= 8 {
    node.label_measures.clear()
  }
  node.label_measures.push((key, w, h))
}

///|
fn UIKitSurface::measure_leaf(
  self : UIKitSurface,
  node_id : Int32,
  avail_w : Double?,
  avail_h : Double?,
) -> (Double, Double) {
  guard self.nodes.get(node_id) is Some(node) else { return (0.0, 0.0) }
  match node.kind {
    Custom(name) =>
      match self.custom_views.get(name) {
        Some(spec) => return (spec.measure_leaf)(node_id, avail_w, avail_h)
        None => return (0.0, 0.0)
      }
    _ => ()
  }
  let pad_w = node.insets.left + node.insets.right
  let pad_h = node.insets.top + node.insets.bottom
  let aw = avail_w.unwrap_or(10000.0)
  let ah = avail_h.unwrap_or(10000.0)
  match node.kind {
    Label | Paragraph =>
      match node.label {
        Some(lbl) => {
          let key = match avail_w {
            Some(v) => v.max(1.0)
            None => -1.0
          }
          match uikit_label_measures_lookup(node, key) {
            Some(hit) => return hit
            None => ()
          }
          let inner_avail_w = match avail_w {
            Some(v) if v - pad_w > 1.0 => v - pad_w
            _ => 10000.0
          }
          let sz = lbl
            .as_uiview()
            .size_that_fits(@CoreFoundation.CGSize::new(inner_avail_w, 10000.0))
          let res = (sz.width.ceil() + pad_w, sz.height.ceil() + pad_h)
          uikit_label_measures_store(node, key, res.0, res.1)
          res
        }
        None => (pad_w, pad_h)
      }
    Icon => {
      let sz = if node.font_size > 0.0 { node.font_size } else { 16.0 }
      (sz + pad_w, sz + pad_h)
    }
    Button | MenuButton | Popover | Checkbox =>
      match node.button {
        Some(btn) => {
          let sz = btn
            .as_uiview()
            .size_that_fits(@CoreFoundation.CGSize::new(aw, ah))
          let extra_w = if node.kind == Checkbox { 8.0 } else { 0.0 }
          let w = if sz.width > 0.0 { sz.width.ceil() + extra_w } else { 28.0 }
          let h = if sz.height > 0.0 { sz.height.ceil() } else { 28.0 }
          (w, h)
        }
        None => (28.0, 28.0)
      }
    Switch =>
      match node.switch_ {
        Some(sw) => {
          let sw_sz = sw
            .as_uiview()
            .size_that_fits(@CoreFoundation.CGSize::new(aw, ah))
          let sw_w = if sw_sz.width > 0.0 { sw_sz.width.ceil() } else { 51.0 }
          let sw_h = if sw_sz.height > 0.0 { sw_sz.height.ceil() } else { 31.0 }
          match node.label {
            Some(lbl) if !lbl.text().unwrap_or("").is_empty() => {
              let lsz = lbl
                .as_uiview()
                .size_that_fits(@CoreFoundation.CGSize::new(aw, ah))
              (sw_w + 8.0 + lsz.width.ceil(), sw_h.max(lsz.height.ceil()))
            }
            _ => (sw_w, sw_h)
          }
        }
        None => (51.0, 31.0)
      }
    Segmented =>
      match node.segmented {
        Some(seg) => {
          let sz = seg
            .as_uiview()
            .size_that_fits(@CoreFoundation.CGSize::new(aw, ah))
          let w = if sz.width > 0.0 { sz.width.ceil() } else { 120.0 }
          let h = if sz.height > 0.0 { sz.height.ceil() } else { 32.0 }
          (w, h)
        }
        None => (120.0, 32.0)
      }
    SearchField | TextField =>
      match node.field {
        Some(tf) => {
          let sz = tf
            .as_uiview()
            .size_that_fits(@CoreFoundation.CGSize::new(aw, ah))
          let min_w = match avail_w {
            Some(v) => 120.0.min(v)
            None => 120.0
          }
          let w = sz.width.ceil().max(min_w)
          let h = sz.height.ceil().max(32.0)
          (w, h)
        }
        None => (120.0, 32.0)
      }
    Slider =>
      match node.slider {
        Some(sl) => {
          let sz = sl
            .as_uiview()
            .size_that_fits(@CoreFoundation.CGSize::new(aw, ah))
          let min_w = match avail_w {
            Some(v) => 120.0.min(v)
            None => 120.0
          }
          let w = sz.width.ceil().max(min_w)
          let h = sz.height.ceil().max(30.0)
          (w, h)
        }
        None => (120.0, 30.0)
      }
    Progress =>
      if node.indeterminate {
        (24.0, 24.0)
      } else {
        let w = match avail_w {
          Some(v) => 140.0.min(v)
          None => 140.0
        }
        (w, 8.0)
      }
    Image => {
      let w = if node.image_intrinsic_w > 0.0 {
        node.image_intrinsic_w.ceil()
      } else {
        64.0
      }
      let h = if node.image_intrinsic_h > 0.0 {
        node.image_intrinsic_h.ceil()
      } else {
        64.0
      }
      (w, h)
    }
    RefreshControl =>
      if node.checked {
        (avail_w.unwrap_or(140.0), 36.0)
      } else {
        (0.0, 0.0)
      }
    _ => (0.0, 0.0)
  }
}

///|
fn UIKitSurface::set_frame(
  self : UIKitSurface,
  node_id : Int32,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Unit {
  if !x.is_finite() || !y.is_finite() || !w.is_finite() || !h.is_finite() {
    return
  }
  guard self.nodes.get(node_id) is Some(node) else { return }
  let prev = node.last_frame
  let size_changed = prev.w != w ||
    prev.h != h ||
    prev.w <= 0.0 ||
    prev.h <= 0.0
  node.last_frame = @Taffy.Rect::new(x~, y~, w~, h~)
  let update_geom = fn() {
    let cur_origin = node.view.bounds().origin
    node.view.set_bounds(
      @CoreFoundation.CGRect::new(cur_origin.x, cur_origin.y, w, h),
    )
    node.view.set_center(@CoreFoundation.CGPoint::new(x + w * 0.5, y + h * 0.5))
  }
  if node.kind == Scroll {
    let prev_applying = node.applying.val
    node.applying.val = true
    update_geom()
    node.applying.val = prev_applying
  } else {
    update_geom()
  }
  if size_changed && uikit_node_has_transform(node) {
    apply_node_transform(node)
  }
  if node.kind != Popover {
    if size_changed {
      sync_uikit_corner_radius(node, w, h)
      sync_uikit_outline(node)
      sync_uikit_gradient(node)
      match node.backdrop_view {
        Some(bv) =>
          bv.as_uiview().set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
        None => ()
      }
      if !node.shadows_spec.is_empty() {
        sync_uikit_shadows(node)
      }
    }
    if node.border_sides_spec is Some(_) {
      sync_uikit_border_layers(node)
    }
  }
  if node.kind == RowButton {
    match node.button {
      Some(hit) =>
        hit.as_uiview().set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
      None => ()
    }
  } else if node.kind == Label || node.kind == Paragraph {
    layout_text_child(node, w, h)
  } else if node.kind == Switch {
    layout_switch_children(node, w, h)
  } else if node.kind == Progress {
    layout_progress_children(node, w, h)
  } else if node.kind == Popover && node.popover_shown {
    self.position_popover_overlay(node)
  }
}

///|

///|
fn uikit_scroll_user_active(sv : @UIKit.UIScrollView) -> Bool {
  is_uikit_available() &&
  (sv.is_tracking() || sv.is_dragging() || sv.is_decelerating())
}

///|
fn UIKitSurface::clear_pending_scroll_for(
  self : UIKitSurface,
  scroll_id : Int32,
) -> Unit {
  if !self.pending_scrolls.is_empty() {
    let keep : Array[(Int32, Double, Double)] = []
    for entry in self.pending_scrolls {
      if entry.0 != scroll_id {
        keep.push(entry)
      }
    }
    self.pending_scrolls.clear()
    for entry in keep {
      self.pending_scrolls.push(entry)
    }
  }
}

///|
fn UIKitSurface::apply_layout(
  self : UIKitSurface,
  node_id : Int32,
  layout : @Taffy.LayoutStyle?,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if node.kind != Label && node.kind != Paragraph && node.kind != TextField {
    return
  }
  let next_insets = match layout {
    Some(st) =>
      @UiHostCore.Insets::make(
        top=st.padding.top + st.border.top,
        right=st.padding.right + st.border.right,
        bottom=st.padding.bottom + st.border.bottom,
        left=st.padding.left + st.border.left,
      )
    None =>
      match node.props.get("padding") {
        Some(Padding(ins)) => ins
        _ => @UiHostCore.Insets::zero()
      }
  }
  if node.insets != next_insets {
    node.insets = next_insets
    node.label_measures.clear()
    if node.last_frame.w > 0.0 || node.last_frame.h > 0.0 {
      layout_text_child(node, node.last_frame.w, node.last_frame.h)
    }
  }
}

///|
fn UIKitSurface::label_first_baseline(
  self : UIKitSurface,
  node_id : Int32,
) -> Double? {
  guard is_uikit_available() else { return None }
  guard self.nodes.get(node_id) is Some(node) else { return None }
  if node.kind != Label && node.kind != Paragraph {
    return None
  }
  match node.label {
    Some(lbl) =>
      match lbl.font() {
        Some(font) => Some(font.ascender() + node.insets.top)
        None => None
      }
    None => None
  }
}

///|
fn UIKitSurface::set_scroll_content_size(
  self : UIKitSurface,
  node_id : Int32,
  doc_w : Double,
  doc_h : Double,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if node.kind != Scroll {
    return
  }
  let dw = doc_w.max(0.0)
  let dh = doc_h.max(0.0)
  node.content_view.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, dw, dh))
  guard node.scroll_view is Some(sv) else { return }
  let prev_applying = node.applying.val
  node.applying.val = true
  sv.set_content_size(@CoreFoundation.CGSize::new(dw, dh))
  let user_active = uikit_scroll_user_active(sv)
  let has_frame = node.last_frame.w > 0.0 || node.last_frame.h > 0.0
  let max_x = if has_frame { (dw - node.last_frame.w).max(0.0) } else { dw }
  let max_y = if has_frame { (dh - node.last_frame.h).max(0.0) } else { dh }
  let scale = self.display_scale().max(1.0)
  let mut emit_clamped : (Double, Double)? = None
  if !user_active {
    let cur = sv.content_offset()
    match (node.target_scroll_x, node.target_scroll_y) {
      (Some(tx), Some(ty)) => {
        let cx = tx.max(0.0).min(max_x)
        let cy = ty.max(0.0).min(max_y)
        if !@UiHostCore.native_scroll_landed(cur.x, cx, scale~) ||
          !@UiHostCore.native_scroll_landed(cur.y, cy, scale~) {
          sv.set_content_offset(@CoreFoundation.CGPoint::new(cx, cy))
        }
        node.has_last_scroll = true
        node.last_scroll_x = cx
        node.last_scroll_y = cy
        let has_controlled = node.props.contains("scroll_offset_x") ||
          node.props.contains("scroll_offset_y")
        if has_frame &&
          !has_controlled &&
          (
            !@UiHostCore.native_scroll_landed(tx, cx, scale~) ||
            !@UiHostCore.native_scroll_landed(ty, cy, scale~)
          ) {
          node.target_scroll_x = Some(cx)
          node.target_scroll_y = Some(cy)
          emit_clamped = Some((cx, cy))
        }
      }
      _ => ()
    }
  }
  node.applying.val = prev_applying
  match emit_clamped {
    Some((cx, cy)) => self.emit_event(node_id, Scroll(cx, cy))
    None => ()
  }
}

///|
fn UIKitSurface::apply_scroll_offset_on_node(
  self : UIKitSurface,
  node : UIKitNode,
  x : Double,
  y : Double,
) -> Unit {
  if node.kind != Scroll {
    return
  }
  guard node.scroll_view is Some(sv) else { return }
  if uikit_scroll_user_active(sv) {
    return
  }
  let content_sz = node.content_view.frame().size
  let has_frame = node.last_frame.w > 0.0 || node.last_frame.h > 0.0
  let tx = if content_sz.width > 0.0 && has_frame {
    x.max(0.0).min((content_sz.width - node.last_frame.w).max(0.0))
  } else {
    x.max(0.0)
  }
  let ty = if content_sz.height > 0.0 && has_frame {
    y.max(0.0).min((content_sz.height - node.last_frame.h).max(0.0))
  } else {
    y.max(0.0)
  }
  node.target_scroll_x = Some(tx)
  node.target_scroll_y = Some(ty)
  let cur = sv.content_offset()
  let scale = self.display_scale().max(1.0)
  if @UiHostCore.native_scroll_landed(cur.x, tx, scale~) &&
    @UiHostCore.native_scroll_landed(cur.y, ty, scale~) {
    return
  }
  let prev_applying = node.applying.val
  node.applying.val = true
  sv.set_content_offset(@CoreFoundation.CGPoint::new(tx, ty))
  node.has_last_scroll = true
  node.last_scroll_x = tx
  node.last_scroll_y = ty
  node.applying.val = prev_applying
}

///|
fn UIKitSurface::set_scroll_offset(
  self : UIKitSurface,
  node_id : Int32,
  x : Double,
  y : Double,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  self.apply_scroll_offset_on_node(node, x, y)
  self.pending_scrolls.push((node_id, x, y))
}

///|
fn UIKitSurface::flush_pending_scrolls(self : UIKitSurface) -> Unit {
  if self.pending_scrolls.is_empty() {
    return
  }
  let pending = self.pending_scrolls.copy()
  self.pending_scrolls.clear()
  for entry in pending {
    match self.nodes.get(entry.0) {
      Some(node) => self.apply_scroll_offset_on_node(node, entry.1, entry.2)
      None => ()
    }
  }
}

///|
fn UIKitSurface::bring_to_front(
  self : UIKitSurface,
  parent_id : Int32,
  child_id : Int32,
) -> Unit {
  guard self.nodes.get(parent_id) is Some(parent) else { return }
  guard self.nodes.get(child_id) is Some(child) else { return }
  parent.content_view.bring_subview_to_front(child.view)
  if child.parent_id == parent_id {
    remove_child_id(parent.children, child_id)
    parent.children.push(child_id)
  }
}

///|
fn UIKitSurface::set_popover_frame(
  self : UIKitSurface,
  node_id : Int32,
  pop_w : Double,
  pop_h : Double,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if node.kind != Popover {
    return
  }
  let w = if pop_w > 0.0 { pop_w } else { 1.0 }
  let h = if pop_h > 0.0 { pop_h } else { 1.0 }
  node.popover_width = w
  node.popover_height = h
  node.content_view.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
  sync_uikit_corner_radius(node, w, h)
  if node.border_sides_spec is Some(_) {
    sync_uikit_border_layers(node)
  }
  if node.popover_shown {
    self.position_popover_overlay(node)
  }
}

///|
fn focusable_responder(node : UIKitNode) -> @UIKit.UIResponder {
  match node.field {
    Some(tf) if node.kind == TextField || node.kind == SearchField =>
      tf.as_uiresponder()
    _ =>
      match node.button {
        Some(btn) => btn.as_uiresponder()
        None =>
          match node.switch_ {
            Some(sw) => sw.as_uiresponder()
            None =>
              match node.segmented {
                Some(seg) => seg.as_uiresponder()
                None =>
                  match node.slider {
                    Some(sl) => sl.as_uiresponder()
                    None => node.view.as_uiresponder()
                  }
              }
          }
      }
  }
}

///|
fn UIKitSurface::set_window_title(self : UIKitSurface, title : String) -> Unit {
  self.window_title = title
}

///|
fn perform_uikit_haptic(arg : String) -> Unit {
  let pattern = match arg {
    "alignment" => "selection"
    "impact" => "medium"
    "level" | "level_change" => "light"
    "generic" | "" => "soft"
    other => other
  }
  if !@UIKit.perform_haptic(pattern) {
    ignore(@UIKit.perform_haptic("soft"))
  }
}

///|
fn UIKitSurface::run_host_effect(
  self : UIKitSurface,
  kind : String,
  target : Int32?,
  arg : String,
) -> String {
  match kind {
    "window_title" => {
      self.set_window_title(arg)
      "ok"
    }
    "copy_clipboard" => {
      self.last_clipboard = arg
      @UIKit.set_clipboard_text(arg)
      "ok"
    }
    "native_focus" =>
      match target {
        Some(id) =>
          match self.nodes.get(id) {
            Some(node) => {
              let ok = focusable_responder(node).become_first_responder()
              if ok {
                self.focused_node = Some(id)
                "true"
              } else {
                "false"
              }
            }
            None => "false"
          }
        None => "false"
      }
    "native_blur" =>
      match target {
        Some(id) =>
          match self.nodes.get(id) {
            Some(node) => {
              let ok = focusable_responder(node).resign_first_responder()
              if self.focused_node == Some(id) {
                self.focused_node = None
              }
              if ok {
                "true"
              } else {
                "false"
              }
            }
            None => "false"
          }
        None => "false"
      }
    "set_selection" =>
      match target {
        Some(id) =>
          match self.nodes.get(id) {
            Some(node) =>
              match node.field {
                Some(tf) => {
                  let parts : Array[StringView] = []
                  for p in arg.split(",") {
                    parts.push(p)
                  }
                  if parts.length() == 2 {
                    match
                      (
                        @UiHostCore.parse_double_wire(parts[0]),
                        @UiHostCore.parse_double_wire(parts[1]),
                      ) {
                      (Some(s), Some(e)) => {
                        let start = s.to_int().max(0)
                        let end = e.to_int().max(start)
                        ignore(tf.as_uiresponder().become_first_responder())
                        tf.set_selection_range(start, end - start)
                        "true"
                      }
                      _ => "false"
                    }
                  } else {
                    "false"
                  }
                }
                None => "false"
              }
            None => "false"
          }
        None => "false"
      }
    "clear_text" =>
      match target {
        Some(id) =>
          match self.nodes.get(id) {
            Some(node) =>
              match node.field {
                Some(tf) => {
                  node.applying.val = true
                  node.last_text_value = ""
                  tf.set_text(Some(@Foundation.NSString::of("")))
                  node.applying.val = false
                  self.emit_event(id, Edit(""))
                  "true"
                }
                None => "false"
              }
            None => "false"
          }
        None => "false"
      }
    "dismiss_keyboard" => {
      ignore(self.window.as_uiview().dismiss_keyboard())
      self.focused_node = None
      "true"
    }
    "open_url" =>
      if arg.is_empty() || !is_uikit_available() {
        "false"
      } else {
        match
          (
            @UIKit.UIApplication::shared_application(),
            @Foundation.NSURL::url_with_string(arg),
          ) {
          (Some(app), Some(url)) => {
            app.open_url_options(url, @Foundation.NSDictionary::new(), fn(_) {
              ()
            })
            "true"
          }
          _ => "false"
        }
      }
    "native_share" => {
      self.last_shared = arg
      match self.share_handler {
        Some(cb) => if cb(arg) { "true" } else { "false" }
        None => "true"
      }
    }
    "native_vibrate" => {
      self.vibrate_count += 1
      perform_uikit_haptic(arg)
      "true"
    }
    "status_bar_style" => {
      match @UiHostCore.StatusBarStyle::from_token(arg) {
        Some(s) => {
          self.status_bar_style = s
          match self.device_hub {
            Some(h) => h.set_status_bar_style(s)
            None => ()
          }
        }
        None => ()
      }
      "true"
    }
    "accessibility_announce" => {
      if is_uikit_available() &&
        @UIKit.ui_accessibility_post_notification_available() {
        // UIAccessibilityAnnouncementNotification = 1008
        @UIKit.ui_accessibility_post_notification(
          1008U,
          Some(@Foundation.NSString::of(arg).as_object()),
        ) catch {
          _ => ()
        }
      }
      "true"
    }
    "back_exit" => "true"
    _ => ""
  }
}
