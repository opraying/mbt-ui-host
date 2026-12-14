// ---------------------------------------------------------------------------
// Layout measurement, positioning, scroll, z-order, popover frames
// ---------------------------------------------------------------------------

///|
fn Win32Surface::viewport_size(self : Win32Surface) -> (Double, Double, Double) {
  let scale = self.window.dpi_scale() catch { _ => self.dpi_scale }
  if scale > 0.0 {
    self.dpi_scale = scale
  }
  let rc_opt : @Win32Runtime.Rect? = Some(self.window.client_rect()) catch {
    _ => None
  }
  match rc_opt {
    Some(rc) if rc.width() > 0 && rc.height() > 0 =>
      (
        px_to_dp(rc.width(), self.dpi_scale),
        px_to_dp(rc.height(), self.dpi_scale),
        self.dpi_scale,
      )
    _ => (1280.0, 820.0, self.dpi_scale)
  }
}

///|
fn Win32Surface::measure_text_gdi_or_fallback(
  self : Win32Surface,
  text : String,
  font_size : Double,
  weight : @UiHostCore.FontWeight,
  max_width : Double?,
  multiline : Bool,
) -> (Double, Double) {
  let (fw, fh) = measure_text_fallback(
    text, font_size, weight, max_width, multiline,
  )
  // On Windows, refine single-line/wrapped text extent using a GDI MemoryDC
  let dc_opt : @Wingdi.MemoryDC? = Some(@Wingdi.MemoryDC::new(1, 1)) catch {
    _ => None
  }
  match dc_opt {
    Some(dc) => {
      defer (dc.close() catch { _ => () })
      let font_px = dpi_scale_px(font_size, self.dpi_scale).max(8)
      let font_opt : @Wingdi.GdiObject? = Some(
        @Wingdi.GdiObject::font(
          "Segoe UI",
          -font_px,
          weight=win32_font_weight(weight),
          quality=@Wingdi.CLEARTYPE_QUALITY,
        ),
      ) catch {
        _ => None
      }
      let prev_obj = match font_opt {
        Some(f) => dc.select(f) catch { _ => 0UL }
        None => 0UL
      }
      defer (if prev_obj != 0UL { dc.restore(prev_obj) catch { _ => () } })
      defer (match font_opt {
        Some(f) => f.close() catch { _ => () }
        None => ()
      })
      if multiline {
        let max_px = match max_width {
          Some(mw) if mw > 0.0 => dpi_scale_px(mw, self.dpi_scale).max(1)
          _ => dpi_scale_px(fw.max(40.0), self.dpi_scale).max(1)
        }
        let rect = @Win32Runtime.Rect::new(0, 0, max_px, 0)
        let res : (Int32, @Win32Runtime.Rect)? = Some(
          dc.draw_text(
            text,
            rect,
            @Winuser.DT_CALCRECT | @Winuser.DT_WORDBREAK | @Winuser.DT_NOPREFIX,
          ),
        ) catch {
          _ => None
        }
        match res {
          Some((_, out_rc)) if out_rc.width() > 0 && out_rc.height() > 0 =>
            (
              px_to_dp(out_rc.width(), self.dpi_scale),
              px_to_dp(out_rc.height(), self.dpi_scale),
            )
          _ => (fw, fh)
        }
      } else {
        let ext_opt : (Int32, Int32)? = Some(dc.text_extent(text)) catch {
          _ => None
        }
        match ext_opt {
          Some((cx, cy)) if cx > 0 && cy > 0 => {
            let w = px_to_dp(cx, self.dpi_scale)
            let h = px_to_dp(cy, self.dpi_scale)
            let clamped_w = match max_width {
              Some(mw) if mw > 0.0 && w > mw => mw
              _ => w
            }
            (clamped_w, h)
          }
          _ => (fw, fh)
        }
      }
    }
    None => (fw, fh)
  }
}

///|
fn Win32Surface::measure_leaf(
  self : Win32Surface,
  id : Int32,
  avail_w : Double?,
  avail_h : Double?,
) -> (Double, Double) {
  let node = match self.nodes.get(id) {
    Some(n) if !n.disposed => n
    _ => return (0.0, 0.0)
  }
  match node.widget {
    WCustom(name, custom_id) =>
      match self.custom_views.get(name) {
        Some(spec) => (spec.measure_leaf)(custom_id, avail_w, avail_h)
        None => (0.0, 0.0)
      }
    WLabel(_) => {
      let inner_max = match avail_w {
        Some(aw) => Some((aw - node.leaf_pad_w).max(0.0))
        None => None
      }
      let (tw, th) = self.measure_text_gdi_or_fallback(
        node.text,
        node.font_size,
        node.font_weight,
        inner_max,
        node.wrap == Wrap,
      )
      (tw + node.leaf_pad_w, th + node.leaf_pad_h)
    }
    WParagraph(_) => {
      let inner_max = match avail_w {
        Some(aw) => Some((aw - node.leaf_pad_w).max(0.0))
        None => None
      }
      let (tw, th) = self.measure_text_gdi_or_fallback(
        node.text,
        node.font_size,
        node.font_weight,
        inner_max,
        true,
      )
      (tw + node.leaf_pad_w, th + node.leaf_pad_h)
    }
    WIcon(_) => {
      let sz = if node.font_size > 0.0 { node.font_size } else { 16.0 }
      (sz + node.leaf_pad_w, sz + node.leaf_pad_h)
    }
    WImage(_) =>
      match node.image_dims {
        Some((iw, ih)) => (iw.to_double(), ih.to_double())
        None => (32.0, 32.0)
      }
    WButton(_) | WMenuButton(_) => {
      let caption = format_button_caption(node.title, node.symbol)
      let (tw, th) = self.measure_text_gdi_or_fallback(
        caption,
        node.font_size,
        Medium,
        None,
        false,
      )
      ((tw + 20.0).max(28.0), (th + 10.0).max(26.0))
    }
    WPopover(_, _) => {
      let caption = format_button_caption(node.title, node.symbol)
      let (tw, th) = self.measure_text_gdi_or_fallback(
        caption,
        node.font_size,
        Medium,
        None,
        false,
      )
      let w = if node.anchor_w > 0.0 {
        node.anchor_w
      } else {
        (tw + 20.0).max(28.0)
      }
      (w, (th + 10.0).max(26.0))
    }
    WCheckbox(_, _) | WSwitch(_, _) => {
      let label = if !node.title.is_empty() { node.title } else { node.text }
      let (tw, th) = self.measure_text_gdi_or_fallback(
        label,
        node.font_size,
        node.font_weight,
        avail_w,
        false,
      )
      (tw + 26.0, th.max(22.0))
    }
    WSegmented(_, _) => {
      let mut max_seg = 48.0
      for pair in node.items {
        let (tw, _) = self.measure_text_gdi_or_fallback(
          "\u{25CF} \{pair.1}",
          node.font_size,
          Medium,
          None,
          false,
        )
        let seg = (tw + 24.0).max(48.0)
        if seg > max_seg {
          max_seg = seg
        }
      }
      let total_w = max_seg * node.items.length().to_double()
      (total_w.max(80.0), 28.0)
    }
    WTextField(_) | WSearchField(_) => (180.0, 28.0)
    WSlider(_) => (140.0, 28.0)
    WProgress(_) => (140.0, 8.0)
    WRefresh(_) => (24.0, 24.0)
    WDivider(_) => if node.vertical { (1.0, 16.0) } else { (16.0, 1.0) }
    _ => (0.0, 0.0)
  }
}

///|
fn Win32Surface::apply_node_frame(
  self : Win32Surface,
  node : Win32Node,
) -> Unit {
  let (scroll_x, scroll_y) = match node.parent_id {
    Some(pid) =>
      match self.nodes.get(pid) {
        Some(parent) =>
          match parent.widget {
            WScroll(_) => (parent.scroll_x, parent.scroll_y)
            _ => (0.0, 0.0)
          }
        None => (0.0, 0.0)
      }
    None => (0.0, 0.0)
  }
  let (w, h, translate_x, translate_y, scale_x, scale_y) = self.presented_frame(
    node,
  )
  let (px_x, px_y, px_w, px_h) = compute_win32_frame_px(
    x=node.frame_x,
    y=node.frame_y,
    w~,
    h~,
    translate_x~,
    translate_y~,
    scale_x~,
    scale_y~,
    scroll_x~,
    scroll_y~,
    dpi_scale=self.dpi_scale,
  )
  match node.widget {
    WRoot(_) | WCustom(_, _) => ()
    WLabel(c)
    | WParagraph(c)
    | WIcon(c)
    | WButton(c)
    | WMenuButton(c)
    | WTextField(c)
    | WSearchField(c) => c.set_bounds(px_x, px_y, px_w, px_h)
    WPopover(btn, _) => {
      btn.set_bounds(px_x, px_y, px_w, px_h)
      if node.popover_open {
        self.sync_popover_visibility(node)
      }
    }
    WSegmented(h, _) => {
      win32_move_hwnd(h, px_x, px_y, px_w, px_h)
      self.layout_segmented_buttons(node)
    }
    _ => win32_move_hwnd(node.outer_hwnd(), px_x, px_y, px_w, px_h)
  }
  if node.chrome_mode == Styled && node.corner_radius > 0.0 {
    self.sync_node_round_rgn(node)
  }
}

///|
fn Win32Surface::set_frame(
  self : Win32Surface,
  id : Int32,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Unit {
  let node = match self.nodes.get(id) {
    Some(n) if !n.disposed => n
    _ => return
  }
  node.frame_x = x
  node.frame_y = y
  node.frame_w = w
  node.frame_h = h
  self.apply_node_frame(node)
}

///|
fn Win32Surface::reposition_scroll_children(
  self : Win32Surface,
  scroll_node : Win32Node,
) -> Unit {
  for cid in scroll_node.children {
    match self.nodes.get(cid) {
      Some(child) if !child.disposed => self.apply_node_frame(child)
      _ => ()
    }
  }
}

///|
fn Win32Surface::set_scroll_content_size(
  self : Win32Surface,
  id : Int32,
  w : Double,
  h : Double,
) -> Unit {
  match self.nodes.get(id) {
    Some(node) if !node.disposed => {
      node.content_w = w.max(0.0)
      node.content_h = h.max(0.0)
      let nx = clamp_scroll_offset(node.scroll_x, node.content_w, node.frame_w)
      let ny = clamp_scroll_offset(node.scroll_y, node.content_h, node.frame_h)
      if nx != node.scroll_x || ny != node.scroll_y {
        node.scroll_x = nx
        node.scroll_y = ny
        self.reposition_scroll_children(node)
      }
    }
    _ => ()
  }
}

///|
fn Win32Surface::set_scroll_offset(
  self : Win32Surface,
  id : Int32,
  x : Double,
  y : Double,
) -> Unit {
  match self.nodes.get(id) {
    Some(node) if !node.disposed =>
      match node.widget {
        WScroll(_) => {
          let prev = node.syncing
          node.syncing = true
          node.scroll_x = clamp_scroll_offset(x, node.content_w, node.frame_w)
          node.scroll_y = clamp_scroll_offset(y, node.content_h, node.frame_h)
          self.reposition_scroll_children(node)
          node.syncing = prev
        }
        _ => ()
      }
    _ => ()
  }
}

///|
fn Win32Surface::bring_to_front(
  self : Win32Surface,
  parent_id : Int32,
  child_id : Int32,
) -> Unit {
  match (self.nodes.get(parent_id), self.nodes.get(child_id)) {
    (Some(parent), Some(child)) if !parent.disposed && !child.disposed => {
      match parent.children.search(child_id) {
        Some(idx) => {
          ignore(parent.children.remove(idx))
          parent.children.push(child_id)
        }
        None => ()
      }
      win32_bring_hwnd_to_front(child.outer_hwnd())
    }
    _ => ()
  }
}

///|
fn Win32Surface::set_popover_frame(
  self : Win32Surface,
  id : Int32,
  w : Double,
  h : Double,
) -> Unit {
  match self.nodes.get(id) {
    Some(node) if !node.disposed => {
      node.popover_w = w.max(0.0)
      node.popover_h = h.max(0.0)
      if node.popover_open {
        self.sync_popover_visibility(node)
      }
    }
    _ => ()
  }
}
