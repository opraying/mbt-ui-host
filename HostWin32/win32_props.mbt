// ---------------------------------------------------------------------------
// Property application
// ---------------------------------------------------------------------------

///|
fn Win32Surface::sync_segmented_buttons(
  self : Win32Surface,
  node : Win32Node,
) -> Unit {
  let (container_hwnd, btns) = match node.widget {
    WSegmented(h, arr) => (h, arr)
    _ => return
  }
  for pair in btns {
    pair.1.close()
  }
  btns.clear()
  let node_id = node.id
  for item in node.items {
    let (item_id, item_label) = item
    let caption = if item_id == node.selected {
      "\u{25CF} \{item_label}"
    } else {
      item_label
    }
    let btn_opt : @Winuser.Control? = Some(
      self.window.add_button(caption, on_click=fn() {
        match self.nodes.get(node_id) {
          Some(n) if !n.disposed && !n.disabled => {
            n.selected = item_id
            self.refresh_segmented_captions(n)
            n.emit(ChangeStr(item_id))
          }
          _ => ()
        }
      }),
    ) catch {
      _ => None
    }
    match btn_opt {
      Some(btn) => {
        if container_hwnd != 0UL && btn.hwnd() != 0UL {
          win32_set_parent_hwnd(btn.hwnd(), container_hwnd)
        }
        btn.set_enabled(!node.disabled)
        btns.push((item_id, btn))
      }
      None => ()
    }
  }
  self.layout_segmented_buttons(node)
}

///|
fn Win32Surface::refresh_segmented_captions(
  self : Win32Surface,
  node : Win32Node,
) -> Unit {
  ignore(self)
  match node.widget {
    WSegmented(_, btns) => {
      let mut idx = 0
      for pair in btns {
        let (item_id, btn) = pair
        let label = if idx < node.items.length() {
          node.items[idx].1
        } else {
          item_id
        }
        let caption = if item_id == node.selected {
          "\u{25CF} \{label}"
        } else {
          label
        }
        btn.set_text(caption) catch {
          _ => ()
        }
        idx += 1
      }
    }
    _ => ()
  }
}

///|
fn Win32Surface::layout_segmented_buttons(
  self : Win32Surface,
  node : Win32Node,
) -> Unit {
  match node.widget {
    WSegmented(_, btns) => {
      let n = btns.length()
      if n == 0 {
        return
      }
      let total_w = dpi_scale_px(node.frame_w, self.dpi_scale).max(n)
      let total_h = dpi_scale_px(node.frame_h, self.dpi_scale).max(24)
      let seg_w = total_w / n
      let mut i = 0
      for pair in btns {
        let x = i * seg_w
        let w = if i == n - 1 { total_w - x } else { seg_w }
        pair.1.set_bounds(x, 0, w, total_h)
        i += 1
      }
    }
    _ => ()
  }
}

///|
fn Win32Surface::sync_slider_position(
  self : Win32Surface,
  node : Win32Node,
) -> Unit {
  ignore(self)
  match node.widget {
    WSlider(h) => {
      let span = node.max_val - node.min_val
      let frac = if span <= 0.0 {
        0.0
      } else {
        clamp_double((node.num_val - node.min_val) / span, 0.0, 1.0)
      }
      let pos = (frac * W32_SLIDER_STEPS.to_double()).round().to_int()
      let prev = node.syncing
      node.syncing = true
      ignore(win32_send_msg(h, W32_TBM_SETPOS, 1UL, pos.to_int64()))
      node.syncing = prev
    }
    _ => ()
  }
}

///|
fn Win32Surface::sync_progress_bar(
  self : Win32Surface,
  node : Win32Node,
) -> Unit {
  ignore(self)
  match node.widget {
    WProgress(h) =>
      if node.indeterminate {
        ignore(win32_send_msg(h, W32_PBM_SETMARQUEE, 1UL, 30L))
      } else {
        ignore(win32_send_msg(h, W32_PBM_SETMARQUEE, 0UL, 0L))
        let span = node.max_val - node.min_val
        let frac = if span <= 0.0 {
          0.0
        } else {
          clamp_double((node.num_val - node.min_val) / span, 0.0, 1.0)
        }
        let pos = (frac * W32_PROGRESS_STEPS.to_double()).round().to_int()
        ignore(win32_send_msg(h, W32_PBM_SETPOS, pos.to_uint64(), 0L))
      }
    _ => ()
  }
}

///|
fn Win32Surface::sync_popover_visibility(
  self : Win32Surface,
  node : Win32Node,
) -> Unit {
  match node.widget {
    WPopover(_, pop_hwnd) =>
      if node.popover_open {
        let (ox, oy) = self.node_screen_origin_dp(node.id)
        let (px_x, px_y, px_w, px_h) = compute_win32_frame_px(
          x=ox,
          y=oy + node.frame_h + 4.0,
          w=node.popover_w,
          h=node.popover_h,
          dpi_scale=self.dpi_scale,
        )
        win32_move_hwnd(pop_hwnd, px_x, px_y, px_w, px_h)
        ignore(@Winuser.show(pop_hwnd, @Winuser.SW_SHOW))
        win32_bring_hwnd_to_front(pop_hwnd)
      } else {
        ignore(@Winuser.show(pop_hwnd, @Winuser.SW_HIDE))
      }
    _ => ()
  }
}

///|
fn Win32Surface::set_prop(
  self : Win32Surface,
  id : Int32,
  prop : @UiHostCore.HostProp,
) -> Unit {
  guard self.nodes.get(id) is Some(node) && !node.disposed else { return }
  self.apply_prop_to_node(id, node, prop)
}

///|
#inline(never)
fn Win32Surface::apply_prop_to_node(
  self : Win32Surface,
  id : Int32,
  node : Win32Node,
  prop : @UiHostCore.HostProp,
) -> Unit {
  match node.widget {
    WCustom(name, custom_id) =>
      match self.custom_views.get(name) {
        Some(spec) => {
          (spec.set_prop)(custom_id, prop)
          return
        }
        None => return
      }
    _ => ()
  }
  match prop {
    // Layout props handled by Taffy engine; track padding for leaf measurement and scroll axis
    Padding(ins) => {
      node.leaf_pad_w = ins.left + ins.right
      node.leaf_pad_h = ins.top + ins.bottom
    }
    Vertical(v) => {
      node.vertical = v
      node.scroll_vertical = v
    }
    Horizontal(h) => {
      node.scroll_horizontal = h
      if h {
        node.scroll_vertical = false
      }
    }
    ScrollOffsetX(x) => self.set_scroll_offset(id, x, node.scroll_y)
    ScrollOffsetY(y) => self.set_scroll_offset(id, node.scroll_x, y)
    Spacing(_)
    | Grow(_)
    | FlexGrow(_)
    | FlexShrink(_)
    | FillCross(_)
    | Align(_)
    | Justify(_)
    | Width(_)
    | Height(_)
    | MinWidth(_)
    | MaxWidth(_)
    | MinHeight(_)
    | MaxHeight(_)
    | GridColumns(_)
    | GridRows(_)
    | RowGap(_)
    | ColumnGap(_)
    | TitlebarSafeArea(_)
    | Sticky(_) => ()
    Wrap(w) => node.wrap = w
    // Surface, chrome & animation transforms
    Surface(tok) => {
      node.surface = tok
      win32_invalidate_hwnd(node.outer_hwnd())
    }
    CornerRadius(r) => node.corner_radius = r
    Border(b) => {
      node.border = b
      win32_invalidate_hwnd(node.outer_hwnd())
    }
    Variant(v) => node.variant = v
    Opacity(op) => {
      node.opacity = clamp_double(op, 0.0, 1.0)
      let hwnd = node.outer_hwnd()
      if hwnd != 0UL {
        ignore(
          @Winuser.show(
            hwnd,
            if node.opacity <= 0.001 {
              @Winuser.SW_HIDE
            } else {
              @Winuser.SW_SHOW
            },
          ),
        )
      }
    }
    TranslateX(tx) => {
      node.translate_x = tx
      self.apply_node_frame(node)
    }
    TranslateY(ty) => {
      node.translate_y = ty
      self.apply_node_frame(node)
    }
    ScaleX(sx) => {
      node.scale_x = sx
      self.apply_node_frame(node)
    }
    ScaleY(sy) => {
      node.scale_y = sy
      self.apply_node_frame(node)
    }
    // Typography & color
    TextRole(role) => {
      node.text_role = role
      node.font_size = role.default_font_size()
      node.font_weight = role.default_weight()
      self.apply_node_font(node)
    }
    FontSize(sz) => {
      node.font_size = sz
      self.apply_node_font(node)
    }
    FontWeight(w) => {
      node.font_weight = w
      self.apply_node_font(node)
    }
    Color(c) => {
      node.color = c
      win32_invalidate_hwnd(node.outer_hwnd())
    }
    Selectable(sel) => node.selectable = sel
    // Content & controlled values
    Text(s) => {
      node.text = s
      match node.widget {
        WLabel(c) | WParagraph(c) => c.set_text(s) catch { _ => () }
        WCheckbox(h, _) | WSwitch(h, _) =>
          @Winuser.set_window_text(h, s) catch {
            _ => ()
          }
        _ => ()
      }
    }
    Title(t) => {
      node.title = t
      match node.widget {
        WButton(c) | WMenuButton(c) | WPopover(c, _) =>
          c.set_text(format_button_caption(node.title, node.symbol)) catch {
            _ => ()
          }
        WCheckbox(h, _) | WSwitch(h, _) =>
          @Winuser.set_window_text(h, t) catch {
            _ => ()
          }
        _ => ()
      }
    }
    Symbol(sym) => {
      node.symbol = sym
      match node.widget {
        WIcon(c) =>
          c.set_text(sf_symbol_to_unicode_fallback(sym)) catch {
            _ => ()
          }
        WButton(c) | WMenuButton(c) | WPopover(c, _) =>
          c.set_text(format_button_caption(node.title, node.symbol)) catch {
            _ => ()
          }
        _ => ()
      }
    }
    Value(v) => {
      node.text = v
      match node.widget {
        WTextField(c) | WSearchField(c) => {
          let current = c.text() catch { _ => "" }
          if current != v {
            let prev = node.syncing
            node.syncing = true
            c.set_text(v) catch {
              _ => ()
            }
            node.syncing = prev
          }
        }
        _ => ()
      }
    }
    Placeholder(p) => {
      node.placeholder = p
      match node.widget {
        WTextField(c) | WSearchField(c) => win32_set_cue_banner(c.hwnd(), p)
        _ => ()
      }
    }
    Checked(b) => {
      node.checked = b
      match node.widget {
        WCheckbox(h, _) | WSwitch(h, _) => {
          let prev = node.syncing
          node.syncing = true
          ignore(
            win32_send_msg(
              h,
              W32_BM_SETCHECK,
              if b {
                W32_BST_CHECKED
              } else {
                W32_BST_UNCHECKED
              },
              0L,
            ),
          )
          node.syncing = prev
        }
        WRowButton(_, _) => {
          if b && node.surface == None {
            node.surface = SelectedRow
          } else if !b && node.surface == SelectedRow {
            node.surface = None
          }
          win32_invalidate_hwnd(node.outer_hwnd())
        }
        _ => ()
      }
    }
    Selected(sel) => {
      node.selected = sel
      match node.widget {
        WSegmented(_, _) => self.refresh_segmented_captions(node)
        _ => ()
      }
    }
    Min(v) => {
      node.min_val = v
      self.sync_slider_position(node)
      self.sync_progress_bar(node)
    }
    Max(v) => {
      node.max_val = v
      self.sync_slider_position(node)
      self.sync_progress_bar(node)
    }
    Step(v) => node.step_val = v
    NumValue(v) => {
      node.num_val = v
      self.sync_slider_position(node)
      self.sync_progress_bar(node)
    }
    Indeterminate(ind) => {
      node.indeterminate = ind
      self.sync_progress_bar(node)
    }
    Items(arr) => {
      node.items = arr
      match node.widget {
        WSegmented(_, _) => self.sync_segmented_buttons(node)
        _ => ()
      }
    }
    Open(is_open) => {
      node.popover_open = is_open
      self.sync_popover_visibility(node)
    }
    AnchorWidth(aw) => node.anchor_w = aw
    ImageSource(src) =>
      match node.widget {
        WImage(h) => {
          match node.image_dc {
            Some(old_dc) => {
              old_dc.close() catch {
                _ => ()
              }
              node.image_dc = None
            }
            None => ()
          }
          match src {
            RawBytes(bytes) => {
              node.image_dims = parse_image_dimensions(bytes)
              match node.image_dims {
                Some((iw, ih)) => {
                  let dc_opt : @Wingdi.MemoryDC? = Some(
                    @Wingdi.MemoryDC::new(iw, ih),
                  ) catch {
                    _ => None
                  }
                  match dc_opt {
                    Some(dc) => {
                      dc.clear(
                        win32_surface_colorref(SubtleCard, dark=self.dark_mode).unwrap_or(
                          @Wingdi.rgb(220, 224, 230),
                        ),
                      ) catch {
                        _ => ()
                      }
                      node.image_dc = Some(dc)
                    }
                    None => ()
                  }
                }
                None => ()
              }
              win32_invalidate_hwnd(h)
            }
            FilePath(p) => {
              node.text = p
              win32_invalidate_hwnd(h)
            }
            Symbol(sym) => {
              node.symbol = sym
              @Winuser.set_window_text(h, sf_symbol_to_unicode_fallback(sym)) catch {
                _ => ()
              }
            }
          }
        }
        _ => ()
      }
    ImageFit(_) => ()
    // Gestures & Pressable states
    PanEnabled(en) => {
      node.pan_enabled = en
      if !en {
        node.pan_recognizer = None
      }
    }
    PanThreshold(th) => {
      node.pan_threshold = th
      node.pan_recognizer = None
    }
    PanAxis(ax) => {
      node.pan_axis = ax
      node.pan_recognizer = None
    }
    PanCapture(cap) => {
      node.pan_capture = cap
      node.pan_recognizer = None
    }
    PanCancelable(can) => {
      node.pan_cancelable = can
      node.pan_recognizer = None
    }
    HoverEnabled(en) => node.hover_enabled = en
    PressedSurface(s) => node.pressed_surface = s
    HoverSurface(s) => node.hover_surface = s
    PressedOpacity(op) => node.pressed_opacity = clamp_double(op, 0.0, 1.0)
    // State & metadata
    Disabled(dis) => {
      node.disabled = dis
      match node.widget {
        WButton(c)
        | WMenuButton(c)
        | WPopover(c, _)
        | WTextField(c)
        | WSearchField(c) => c.set_enabled(!dis)
        WSegmented(_, btns) =>
          for pair in btns {
            pair.1.set_enabled(!dis)
          }
        _ => win32_enable_hwnd(node.outer_hwnd(), !dis)
      }
    }
    TestId(tid) => {
      if !node.testid.is_empty() && node.testid != tid {
        match self.testids.get(node.testid) {
          Some(owner) if owner == id => self.testids.remove(node.testid)
          _ => ()
        }
      }
      node.testid = tid
      if !tid.is_empty() {
        self.testids[tid] = id
      }
    }
    Tooltip(tip) => node.tooltip = tip
    ClassName(_) | Chrome(_) => ()
    CustomProp(key, val) =>
      // `UiKitSystem.secure_field`: a TextField carrying `__secure`.
      if key == "__secure" && val is Bool(secure) {
        match node.widget {
          WTextField(c) => {
            ignore(
              win32_send_msg(
                c.hwnd(),
                W32_EM_SETPASSWORDCHAR,
                win32_password_char(secure),
                0L,
              ),
            )
            win32_invalidate_hwnd(c.hwnd())
          }
          _ => ()
        }
      }
  }
}

///|
fn win32_css_weight_to_font_weight(weight : Int32) -> @UiHostCore.FontWeight {
  if weight >= 700 {
    Bold
  } else if weight >= 600 {
    Semibold
  } else if weight >= 500 {
    Medium
  } else {
    Regular
  }
}

///|
fn win32_border_from_visuals(
  border_sides : @TailwindTokens.BorderSides?,
) -> (Double, @TailwindTokens.RgbaColor)? {
  match border_sides {
    Some(bs) => {
      let w = bs.top_width
        .max(bs.right_width)
        .max(bs.bottom_width)
        .max(bs.left_width)
      if w > 0.0 {
        let color_u32 = if bs.top_width > 0.0 {
          bs.top_color
        } else if bs.right_width > 0.0 {
          bs.right_color
        } else if bs.bottom_width > 0.0 {
          bs.bottom_color
        } else {
          bs.left_color
        }
        Some((w, @TailwindTokens.RgbaColor::from_u32(color_u32)))
      } else {
        None
      }
    }
    None => None
  }
}

///|
fn Win32Surface::sync_node_round_rgn(
  self : Win32Surface,
  node : Win32Node,
) -> Unit {
  let hwnd = node.outer_hwnd()
  if hwnd == 0UL {
    return
  }
  let radius_px = if node.chrome_mode == Styled && node.corner_radius > 0.0 {
    dpi_scale_px(node.corner_radius, self.dpi_scale)
  } else {
    0
  }
  let w_px = dpi_scale_px(node.frame_w * node.scale_x, self.dpi_scale)
  let h_px = dpi_scale_px(node.frame_h * node.scale_y, self.dpi_scale)
  win32_apply_round_rgn(hwnd, w_px, h_px, radius_px)
}

///|
fn Win32Surface::apply_visuals(
  self : Win32Surface,
  id : Int32,
  visuals : @FabricStyle.NodeVisuals,
  _patch : @FabricStyle.VisualPatch,
) -> Unit {
  guard self.nodes.get(id) is Some(node) else { return }
  self.apply_visuals_to_node(node, visuals)
}

///|
#inline(never)
fn Win32Surface::apply_visuals_to_node(
  self : Win32Surface,
  node : Win32Node,
  visuals : @FabricStyle.NodeVisuals,
) -> Unit {
  node.chrome_mode = visuals.chrome_mode
  node.hidden = visuals.view.hidden
  let op = clamp_double(visuals.view.opacity, 0.0, 1.0)
  node.opacity = op
  let hwnd = node.outer_hwnd()
  if hwnd != 0UL {
    ignore(
      @Winuser.show(
        hwnd,
        if node.hidden || node.opacity <= 0.001 {
          @Winuser.SW_HIDE
        } else {
          @Winuser.SW_SHOW
        },
      ),
    )
  }
  let tr = visuals.view.transform
  if node.translate_x != tr.tx ||
    node.translate_y != tr.ty ||
    node.scale_x != tr.sx ||
    node.scale_y != tr.sy {
    node.translate_x = tr.tx
    node.translate_y = tr.ty
    node.scale_x = tr.sx
    node.scale_y = tr.sy
    self.apply_node_frame(node)
  }
  match visuals.chrome_mode {
    Styled => {
      node.visual_bg = if visuals.view.background.a() > 0 {
        Some(visuals.view.background)
      } else {
        None
      }
      node.visual_tint_color = None
      let rad = match visuals.view.corner_radii {
        Some(cr) => cr.tl.max(0.0)
        None => 0.0
      }
      node.corner_radius = rad
      node.clips_to_bounds = node.kind == Scroll ||
        visuals.view.clips ||
        rad > 0.0
      match win32_border_from_visuals(visuals.view.border_sides) {
        Some((bw, _bc)) if bw > 0.0 => {
          node.border = true
          win32_set_border_style(hwnd, true)
        }
        _ => {
          node.border = false
          win32_set_border_style(hwnd, false)
        }
      }
      let mut font_changed = false
      if visuals.text.font_size > 0.0 &&
        node.font_size != visuals.text.font_size {
        node.font_size = visuals.text.font_size
        font_changed = true
      }
      if visuals.text.font_weight > 0 {
        let next_fw = win32_css_weight_to_font_weight(visuals.text.font_weight)
        if node.font_weight != next_fw {
          node.font_weight = next_fw
          font_changed = true
        }
      }
      node.visual_text_color = if visuals.text.color_explicit ||
        visuals.text.color.a() > 0 {
        Some(visuals.text.color)
      } else {
        None
      }
      if font_changed {
        self.apply_node_font(node)
      }
    }
    System(_) => {
      // Suppress styled container box fill/border so Win32 controls retain system chrome.
      node.visual_bg = None
      node.border = false
      node.corner_radius = 0.0
      node.clips_to_bounds = node.kind == Scroll || node.kind == Image
      win32_set_border_style(hwnd, false)
      match visuals.system {
        Some(sys) => {
          node.visual_tint_color = sys.tint_color
          node.visual_text_color = sys.text_color
          let mut font_changed = false
          if sys.font_size > 0.0 && node.font_size != sys.font_size {
            node.font_size = sys.font_size
            font_changed = true
          }
          if sys.font_weight > 0 {
            let next_fw = win32_css_weight_to_font_weight(sys.font_weight)
            if node.font_weight != next_fw {
              node.font_weight = next_fw
              font_changed = true
            }
          }
          if font_changed {
            self.apply_node_font(node)
          }
        }
        None => {
          node.visual_tint_color = None
          node.visual_text_color = None
        }
      }
    }
  }
  self.sync_node_round_rgn(node)
  win32_invalidate_hwnd(hwnd)
}

///|
fn Win32Surface::set_listener(
  self : Win32Surface,
  id : Int32,
  listener : ((@UiHostCore.HostEvent) -> Unit)?,
) -> Unit {
  match self.nodes.get(id) {
    Some(node) => node.listener = listener
    None => ()
  }
}
