// ---------------------------------------------------------------------------
// Node creation, tree mutations, and destruction
// ---------------------------------------------------------------------------

///|
fn Win32Surface::alloc_cmd_id(self : Win32Surface) -> Int32 {
  let id = self.next_cmd_id
  self.next_cmd_id = id + 1
  id
}

///|
fn Win32Surface::register_hwnd(
  self : Win32Surface,
  hwnd : UInt64,
  node_id : Int32,
) -> Unit {
  if hwnd != 0UL {
    self.hwnd_to_node[hwnd] = node_id
  }
}

///|
fn Win32Surface::create_node(
  self : Win32Surface,
  kind : @UiHostCore.NativeKind,
) -> Int32 {
  let id = self.next_id
  self.next_id = id + 1
  let root_hwnd = self.window.hwnd()
  let panel_style = @Winuser.WS_CHILD |
    @Winuser.WS_VISIBLE |
    @Winuser.WS_CLIPCHILDREN |
    @Winuser.WS_CLIPSIBLINGS
  let widget : Win32WidgetKind = match kind {
    Root | VStack | HStack | ZStack | Grid | Spacer => {
      let h = win32_create_child_hwnd(
        0U, "STATIC", "", panel_style, 0, 0, 0, 0, root_hwnd, 0,
      )
      WPanel(h)
    }
    Scroll => {
      let h = win32_create_child_hwnd(
        0U, "STATIC", "", panel_style, 0, 0, 0, 0, root_hwnd, 0,
      )
      WScroll(h)
    }
    Divider => {
      let h = win32_create_child_hwnd(
        0U,
        "STATIC",
        "",
        @Winuser.WS_CHILD | @Winuser.WS_VISIBLE | divider_etched_style(false),
        0,
        0,
        1,
        1,
        root_hwnd,
        0,
      )
      WDivider(h)
    }
    Popover => {
      let btn_opt : @Winuser.Control? = Some(
        self.window.add_button("", on_click=fn() {
          match self.nodes.get(id) {
            Some(n) => n.emit(Press)
            None => ()
          }
        }),
      ) catch {
        _ => None
      }
      let pop_hwnd = win32_create_child_hwnd(
        0U,
        "STATIC",
        "",
        @Winuser.WS_CHILD |
        @Winuser.WS_CLIPCHILDREN |
        @Winuser.WS_CLIPSIBLINGS |
        @Winuser.WS_BORDER,
        0,
        0,
        280,
        200,
        root_hwnd,
        0,
      )
      match btn_opt {
        Some(btn) => WPopover(btn, pop_hwnd)
        None => WPanel(pop_hwnd)
      }
    }
    Label => {
      let lbl_opt : @Winuser.Control? = Some(self.window.add_label("")) catch {
        _ => None
      }
      match lbl_opt {
        Some(lbl) => WLabel(lbl)
        None => WPanel(0UL)
      }
    }
    Paragraph => {
      let lbl_opt : @Winuser.Control? = Some(self.window.add_label("")) catch {
        _ => None
      }
      match lbl_opt {
        Some(lbl) => WParagraph(lbl)
        None => WPanel(0UL)
      }
    }
    Icon => {
      let lbl_opt : @Winuser.Control? = Some(self.window.add_label("")) catch {
        _ => None
      }
      match lbl_opt {
        Some(lbl) => WIcon(lbl)
        None => WPanel(0UL)
      }
    }
    Image => {
      let h = win32_create_child_hwnd(
        0U,
        "STATIC",
        "",
        @Winuser.WS_CHILD | @Winuser.WS_VISIBLE | @Winuser.WS_CLIPSIBLINGS,
        0,
        0,
        0,
        0,
        root_hwnd,
        0,
      )
      WImage(h)
    }
    Button => {
      let btn_opt : @Winuser.Control? = Some(
        self.window.add_button("", on_click=fn() {
          match self.nodes.get(id) {
            Some(n) if !n.disabled => n.emit(Press)
            _ => ()
          }
        }),
      ) catch {
        _ => None
      }
      match btn_opt {
        Some(btn) => WButton(btn)
        None => WPanel(0UL)
      }
    }
    RowButton => {
      let cmd_id = self.alloc_cmd_id()
      let h = win32_create_child_hwnd(
        0U,
        "STATIC",
        "",
        panel_style | W32_SS_NOTIFY,
        0,
        0,
        0,
        0,
        root_hwnd,
        cmd_id,
      )
      self.cmd_to_node[cmd_id] = id
      WRowButton(h, cmd_id)
    }
    Checkbox => {
      let cmd_id = self.alloc_cmd_id()
      let h = win32_create_child_hwnd(
        0U,
        "BUTTON",
        "",
        @Winuser.WS_CHILD |
        @Winuser.WS_VISIBLE |
        @Winuser.WS_TABSTOP |
        W32_BS_AUTOCHECKBOX,
        0,
        0,
        120,
        24,
        root_hwnd,
        cmd_id,
      )
      self.cmd_to_node[cmd_id] = id
      WCheckbox(h, cmd_id)
    }
    Switch => {
      let cmd_id = self.alloc_cmd_id()
      let h = win32_create_child_hwnd(
        0U,
        "BUTTON",
        "",
        @Winuser.WS_CHILD |
        @Winuser.WS_VISIBLE |
        @Winuser.WS_TABSTOP |
        W32_BS_AUTOCHECKBOX,
        0,
        0,
        80,
        24,
        root_hwnd,
        cmd_id,
      )
      self.cmd_to_node[cmd_id] = id
      WSwitch(h, cmd_id)
    }
    Segmented => {
      let h = win32_create_child_hwnd(
        0U, "STATIC", "", panel_style, 0, 0, 120, 28, root_hwnd, 0,
      )
      WSegmented(h, [])
    }
    MenuButton => {
      let btn_opt : @Winuser.Control? = Some(
        self.window.add_button("", on_click=fn() { self.open_menu_button(id) }),
      ) catch {
        _ => None
      }
      match btn_opt {
        Some(btn) => WMenuButton(btn)
        None => WPanel(0UL)
      }
    }
    TextField | SearchField => {
      let edit_opt : @Winuser.Control? = Some(
        self.window.add_edit(
          text="",
          on_change=fn(s) {
            match self.nodes.get(id) {
              Some(n) if !n.syncing => {
                n.text = s
                n.emit(Edit(s))
              }
              _ => ()
            }
          },
          on_submit=fn() {
            match self.nodes.get(id) {
              Some(n) => n.emit(KeyDown("Enter"))
              None => ()
            }
          },
          on_focus_change=fn(focused) {
            if focused {
              self.focused_node = Some(id)
            } else if self.focused_node == Some(id) {
              self.focused_node = None
            }
            match self.nodes.get(id) {
              Some(n) => n.emit(Focus(focused))
              None => ()
            }
          },
        ),
      ) catch {
        _ => None
      }
      match edit_opt {
        Some(ed) =>
          if kind == SearchField {
            WSearchField(ed)
          } else {
            WTextField(ed)
          }
        None => WPanel(0UL)
      }
    }
    Slider => {
      let h = win32_create_child_hwnd(
        0U,
        "msctls_trackbar32",
        "",
        @Winuser.WS_CHILD |
        @Winuser.WS_VISIBLE |
        @Winuser.WS_TABSTOP |
        W32_TBS_HORZ |
        W32_TBS_AUTOTICKS,
        0,
        0,
        160,
        28,
        root_hwnd,
        0,
      )
      ignore(win32_send_msg(h, W32_TBM_SETRANGEMIN, 0UL, 0L))
      ignore(
        win32_send_msg(h, W32_TBM_SETRANGEMAX, 1UL, W32_SLIDER_STEPS.to_int64()),
      )
      WSlider(h)
    }
    Progress => {
      let h = win32_create_child_hwnd(
        0U,
        "msctls_progress32",
        "",
        @Winuser.WS_CHILD | @Winuser.WS_VISIBLE | W32_PBS_SMOOTH,
        0,
        0,
        160,
        10,
        root_hwnd,
        0,
      )
      ignore(
        win32_send_msg(
          h,
          W32_PBM_SETRANGE32,
          0UL,
          W32_PROGRESS_STEPS.to_int64(),
        ),
      )
      WProgress(h)
    }
    RefreshControl => {
      let h = win32_create_child_hwnd(
        0U,
        "msctls_progress32",
        "",
        @Winuser.WS_CHILD |
        @Winuser.WS_VISIBLE |
        W32_PBS_SMOOTH |
        W32_PBS_MARQUEE,
        0,
        0,
        24,
        24,
        root_hwnd,
        0,
      )
      ignore(win32_send_msg(h, W32_PBM_SETMARQUEE, 1UL, 30L))
      WRefresh(h)
    }
    Custom(name) =>
      match self.custom_views.get(name) {
        Some(spec) => {
          let custom_id = (spec.create)()
          WCustom(name, custom_id)
        }
        None => WPanel(0UL)
      }
  }
  let node = new_win32_node(id, kind, widget)
  if kind == Paragraph {
    node.wrap = Wrap
  } else if kind == Icon {
    node.font_size = 16.0
  } else if kind == Popover {
    node.surface = Popover
  }
  self.nodes[id] = node
  self.register_hwnd(node.outer_hwnd(), id)
  match widget {
    WPopover(_, pop_hwnd) => self.register_hwnd(pop_hwnd, id)
    _ => ()
  }
  self.apply_node_font(node)
  id
}

///|
fn Win32Surface::open_menu_button(self : Win32Surface, id : Int32) -> Unit {
  let node = match self.nodes.get(id) {
    Some(n) if !n.disposed && !n.disabled => n
    _ => return
  }
  if node.items.is_empty() {
    return
  }
  let menu_items : Array[@Winuser.PopupMenuItem] = []
  for pair in node.items {
    let (item_id, item_label) = pair
    menu_items.push(
      @Winuser.PopupMenuItem::item(
        item_label,
        item_id,
        checked=item_id == node.selected,
      ),
    )
  }
  let (ox, oy) = self.node_screen_origin_dp(id)
  let px_x = dpi_scale_px(ox, self.dpi_scale)
  let px_y = dpi_scale_px(oy + node.frame_h, self.dpi_scale)
  let chosen : String? = self.window.popup_menu_tree(menu_items, px_x, px_y) catch {
    _ => None
  }
  match chosen {
    Some(choice) => {
      node.selected = choice
      node.emit(ChangeStr(choice))
    }
    None => ()
  }
}

///|
fn Win32Surface::insert_before(
  self : Win32Surface,
  parent_id : Int32,
  child_id : Int32,
  anchor_id : Int32?,
) -> Unit {
  let parent = match self.nodes.get(parent_id) {
    Some(p) => p
    None => return
  }
  let child = match self.nodes.get(child_id) {
    Some(c) => c
    None => return
  }
  self.detach_node(child_id)
  child.parent_id = Some(parent_id)
  let insert_idx = match anchor_id {
    Some(aid) =>
      match parent.children.search(aid) {
        Some(idx) => idx
        None => parent.children.length()
      }
    None => parent.children.length()
  }
  parent.children.insert(insert_idx, child_id)
  // Reparent child HWND into parent container HWND (for Scroll clipping & Popover overlays)
  let target_parent_hwnd = parent.container_hwnd()
  let child_hwnd = child.outer_hwnd()
  if target_parent_hwnd != 0UL && child_hwnd != 0UL {
    win32_set_parent_hwnd(child_hwnd, target_parent_hwnd)
  }
  self.apply_node_frame(child)
}

///|
fn Win32Surface::detach_node(self : Win32Surface, child_id : Int32) -> Unit {
  let child = match self.nodes.get(child_id) {
    Some(c) => c
    None => return
  }
  match child.parent_id {
    Some(pid) => {
      match self.nodes.get(pid) {
        Some(parent) =>
          match parent.children.search(child_id) {
            Some(idx) => ignore(parent.children.remove(idx))
            None => ()
          }
        None => ()
      }
      child.parent_id = None
    }
    None => ()
  }
}

///|
fn Win32Surface::destroy_node(self : Win32Surface, id : Int32) -> Unit {
  if id == 0 {
    return
  }
  let node = match self.nodes.get(id) {
    Some(n) => n
    None => return
  }
  node.disposed = true
  self.detach_node(id)
  if !node.testid.is_empty() {
    match self.testids.get(node.testid) {
      Some(tid_owner) if tid_owner == id => self.testids.remove(node.testid)
      _ => ()
    }
  }
  if self.focused_node == Some(id) {
    self.focused_node = None
  }
  if self.active_pan_node == Some(id) {
    self.active_pan_node = None
  }
  if self.hovered_node == Some(id) {
    self.hovered_node = None
  }
  match node.image_dc {
    Some(dc) => {
      dc.close() catch {
        _ => ()
      }
      node.image_dc = None
    }
    None => ()
  }
  let outer = node.outer_hwnd()
  if outer != 0UL {
    self.hwnd_to_node.remove(outer)
  }
  match node.widget {
    WRoot(_) => ()
    WPanel(h)
    | WScroll(h)
    | WDivider(h)
    | WImage(h)
    | WSlider(h)
    | WProgress(h)
    | WRefresh(h) => win32_destroy_hwnd(h)
    WRowButton(h, cmd_id)
    | WCheckbox(h, cmd_id)
    | WSwitch(h, cmd_id)
    | WSystem(h, cmd_id) => {
      self.cmd_to_node.remove(cmd_id)
      win32_destroy_hwnd(h)
    }
    WPopover(btn, pop_hwnd) => {
      self.hwnd_to_node.remove(pop_hwnd)
      btn.close()
      win32_destroy_hwnd(pop_hwnd)
    }
    WLabel(c)
    | WParagraph(c)
    | WIcon(c)
    | WButton(c)
    | WMenuButton(c)
    | WTextField(c)
    | WSearchField(c) => c.close()
    WSegmented(h, btns) => {
      for pair in btns {
        pair.1.close()
      }
      btns.clear()
      win32_destroy_hwnd(h)
    }
    WCustom(name, custom_id) =>
      match self.custom_views.get(name) {
        Some(spec) => (spec.destroy)(custom_id)
        None => ()
      }
  }
  self.nodes.remove(id)
}
