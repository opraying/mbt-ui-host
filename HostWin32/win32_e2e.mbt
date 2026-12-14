// ---------------------------------------------------------------------------
// E2E / Smoke test helpers (matching AppKitSurface conventions)
// ---------------------------------------------------------------------------

///|
#inline(never)
fn win32_node_visible_text(node : Win32Node) -> String {
  match node.widget {
    WLabel(_) | WParagraph(_) | WTextField(_) | WSearchField(_) => node.text
    WIcon(_) => sf_symbol_to_unicode_fallback(node.symbol)
    WButton(_) | WMenuButton(_) | WPopover(_, _) => node.title
    WCheckbox(_, _) | WSwitch(_, _) =>
      if !node.title.is_empty() {
        node.title
      } else {
        node.text
      }
    _ => node.text
  }
}

///|
/// Return the visible text or title of the widget matching `testid`.
pub fn Win32Surface::text_by_testid(
  self : Win32Surface,
  testid : String,
) -> String? {
  match self.testids.get(testid) {
    Some(id) =>
      match self.nodes.get(id) {
        Some(node) if !node.disposed => Some(win32_node_visible_text(node))
        _ => None
      }
    None => None
  }
}

///|
/// Return the last laid-out `@Taffy.Rect` frame (in `dp`) for `testid`.
pub fn Win32Surface::frame_by_testid(
  self : Win32Surface,
  testid : String,
) -> @Taffy.Rect? {
  match self.testids.get(testid) {
    Some(id) =>
      match self.nodes.get(id) {
        Some(node) if !node.disposed =>
          Some(
            @Taffy.Rect::new(
              x=node.frame_x,
              y=node.frame_y,
              w=node.frame_w,
              h=node.frame_h,
            ),
          )
        _ => None
      }
    None => None
  }
}

///|
fn Win32Surface::snapshot_node_json(self : Win32Surface, id : Int32) -> Json {
  match self.nodes.get(id) {
    Some(node) if !node.disposed => {
      let kids : Array[Json] = []
      for cid in node.children {
        kids.push(self.snapshot_node_json(cid))
      }
      Json::object({
        "id": Json::number(node.id.to_double()),
        "kind": Json::string(node.kind.tag()),
        "testid": Json::string(node.testid),
        "text": Json::string(node.text),
        "title": Json::string(node.title),
        "placeholder": Json::string(node.placeholder),
        "checked": Json::boolean(node.checked),
        "variant": Json::string(node.variant),
        "border": Json::boolean(node.border),
        "corner_radius": Json::number(node.corner_radius),
        "selectable": Json::boolean(node.selectable),
        "pressed_opacity": Json::number(node.pressed_opacity),
        "tooltip": Json::string(node.tooltip),
        "x": Json::number(node.frame_x),
        "y": Json::number(node.frame_y),
        "w": Json::number(node.frame_w),
        "h": Json::number(node.frame_h),
        "children": Json::array(kids),
      })
    }
    _ => Json::null()
  }
}

///|
/// Export a deterministic JSON tree snapshot of this Win32 surface for E2E tests.
pub fn Win32Surface::snapshot_json(self : Win32Surface) -> Json {
  self.snapshot_node_json(0)
}

///|
/// Programmatically click the button/row/popover matching `testid` and flush.
pub fn Win32Surface::click_testid(self : Win32Surface, testid : String) -> Bool {
  match self.testids.get(testid) {
    Some(id) =>
      match self.nodes.get(id) {
        Some(node) if !node.disposed && !node.disabled => {
          match node.widget {
            WButton(c) | WPopover(c, _) =>
              c.click() catch {
                _ => node.emit(Press)
              }
            WRowButton(_, _) => {
              node.emit(PressIn)
              node.emit(Press)
              node.emit(PressOut)
            }
            _ => node.emit(Press)
          }
          self.drain_flush_queue()
          true
        }
        _ => false
      }
    None => false
  }
}

///|
/// Programmatically edit a `TextField` or `SearchField` matching `testid`.
pub fn Win32Surface::edit_testid(
  self : Win32Surface,
  testid : String,
  value : String,
) -> Bool {
  match self.testids.get(testid) {
    Some(id) =>
      match self.nodes.get(id) {
        Some(node) if !node.disposed && !node.disabled => {
          node.text = value
          match node.widget {
            WTextField(c) | WSearchField(c) => {
              let prev = node.syncing
              node.syncing = true
              c.set_text(value) catch {
                _ => ()
              }
              node.syncing = prev
            }
            _ => ()
          }
          node.emit(Edit(value))
          self.drain_flush_queue()
          true
        }
        _ => false
      }
    None => false
  }
}

///|
/// Programmatically toggle a `Checkbox` or `Switch` matching `testid`.
pub fn Win32Surface::toggle_testid(
  self : Win32Surface,
  testid : String,
  checked : Bool,
) -> Bool {
  match self.testids.get(testid) {
    Some(id) =>
      match self.nodes.get(id) {
        Some(node) if !node.disposed && !node.disabled => {
          node.checked = checked
          match node.widget {
            WCheckbox(h, _) | WSwitch(h, _) => {
              let prev = node.syncing
              node.syncing = true
              ignore(
                win32_send_msg(
                  h,
                  W32_BM_SETCHECK,
                  if checked {
                    W32_BST_CHECKED
                  } else {
                    W32_BST_UNCHECKED
                  },
                  0L,
                ),
              )
              node.syncing = prev
            }
            _ => ()
          }
          node.emit(ChangeBool(checked))
          self.drain_flush_queue()
          true
        }
        _ => false
      }
    None => false
  }
}

///|
/// Programmatically select an option on a `Segmented` or `MenuButton` matching `testid`.
pub fn Win32Surface::select_testid(
  self : Win32Surface,
  testid : String,
  item_id : String,
) -> Bool {
  match self.testids.get(testid) {
    Some(id) =>
      match self.nodes.get(id) {
        Some(node) if !node.disposed && !node.disabled => {
          node.selected = item_id
          self.refresh_segmented_captions(node)
          node.emit(ChangeStr(item_id))
          self.drain_flush_queue()
          true
        }
        _ => false
      }
    None => false
  }
}

///|
/// Programmatically set the numeric value on a `Slider` matching `testid`.
pub fn Win32Surface::set_num_testid(
  self : Win32Surface,
  testid : String,
  value : Double,
) -> Bool {
  match self.testids.get(testid) {
    Some(id) =>
      match self.nodes.get(id) {
        Some(node) if !node.disposed && !node.disabled => {
          node.num_val = clamp_double(value, node.min_val, node.max_val)
          self.sync_slider_position(node)
          node.emit(ChangeNum(node.num_val))
          self.drain_flush_queue()
          true
        }
        _ => false
      }
    None => false
  }
}

///|
/// Programmatically scroll a `Scroll` container matching `testid`.
pub fn Win32Surface::scroll_testid(
  self : Win32Surface,
  testid : String,
  x : Double,
  y : Double,
) -> Bool {
  match self.testids.get(testid) {
    Some(id) =>
      match self.nodes.get(id) {
        Some(node) if !node.disposed => {
          node.scroll_x = clamp_scroll_offset(x, node.content_w, node.frame_w)
          node.scroll_y = clamp_scroll_offset(y, node.content_h, node.frame_h)
          self.reposition_scroll_children(node)
          node.emit(Scroll(node.scroll_x, node.scroll_y))
          self.drain_flush_queue()
          true
        }
        _ => false
      }
    None => false
  }
}

///|
/// Programmatically dismiss an open `Popover` matching `testid`.
pub fn Win32Surface::dismiss_testid(
  self : Win32Surface,
  testid : String,
) -> Bool {
  match self.testids.get(testid) {
    Some(id) =>
      match self.nodes.get(id) {
        Some(node) if !node.disposed => {
          node.emit(Dismiss)
          self.drain_flush_queue()
          true
        }
        _ => false
      }
    None => false
  }
}

// ---------------------------------------------------------------------------
// HostOps[Int32] & mount helpers
// ---------------------------------------------------------------------------

///|
pub let surface_slot : @UiHostCore.SurfaceSlot[Win32Surface] = @UiHostCore.SurfaceSlot::new(
  "win32",
)

///|
/// Build a `@UiHostCore.HostOps[Int32]` table backed by this Win32 surface.
pub fn Win32Surface::host_ops(
  self : Win32Surface,
) -> @UiHostCore.HostOps[Int32] {
  @UiHostCore.HostOps::make(
    root_node=fn() { 0 },
    create_node=fn(kind) { self.create_node(kind) },
    insert_before=fn(parent, child, anchor) {
      self.insert_before(parent, child, anchor)
    },
    detach_node=fn(child) { self.detach_node(child) },
    destroy_node=fn(id) { self.destroy_node(id) },
    set_prop=fn(id, prop) { self.set_prop(id, prop) },
    set_listener=fn(id, cb) { self.set_listener(id, cb) },
    run_host_effect=fn(kind, target, arg) {
      self.run_host_effect(kind, target, arg)
    },
    set_window_title=fn(title) { self.set_window_title(title) },
    schedule_flush=fn(flush_cb) { self.schedule_flush(flush_cb) },
    schedule_frame=fn(frame_cb) { self.schedule_frame(frame_cb) },
    commit=fn() {
      if !self.closed {
        self.window.invalidate(erase=false) catch {
          _ => ()
        }
      }
    },
    engine_layout=true,
    viewport_size=fn() { self.viewport_size() },
    titlebar_safe_insets=fn() { @UiHostCore.Insets::zero() },
    measure_leaf=fn(id, avail_w, avail_h) {
      self.measure_leaf(id, avail_w, avail_h)
    },
    set_frame=fn(id, x, y, w, h) { self.set_frame(id, x, y, w, h) },
    set_scroll_content_size=fn(id, w, h) {
      self.set_scroll_content_size(id, w, h)
    },
    set_scroll_offset=fn(id, x, y) { self.set_scroll_offset(id, x, y) },
    bring_to_front=fn(parent_id, child_id) {
      self.bring_to_front(parent_id, child_id)
    },
    set_popover_frame=fn(id, w, h) { self.set_popover_frame(id, w, h) },
    apply_visuals=fn(id, vis, patch) { self.apply_visuals(id, vis, patch) },
    set_tracked_states=fn(id, mask) { self.set_tracked_states(id, mask) },
    custom_views=self.custom_views,
    motion?=self.motion_ops,
    surface=surface_slot.pack(self),
  )
}

///|
/// Attach Win32 window environment listeners (dark mode, reduce motion, relayout).
pub fn bind_window_lifecycle(
  surface : Win32Surface,
  on_relayout~ : () -> Unit,
  on_dark_mode~ : (Bool) -> Unit,
  on_reduce_motion~ : (Bool) -> Unit,
) -> (Bool, Bool) {
  surface.env_listeners.push(fn(dark, reduce) {
    if !surface.closed {
      on_dark_mode(dark)
      on_reduce_motion(reduce)
    }
  })
  surface.relayout_cb = Some(on_relayout)
  (surface.is_dark_mode(), @Winuser.is_reduce_motion_enabled())
}

///|
/// Attach an imperative `UiHostSession[Int32]` onto a `@Winuser.Window`.
pub fn mount_session(
  window : @Winuser.Window,
  device_hub? : @UiHostCore.HostDeviceHub,
  design? : @TailwindTokens.DesignSystemSpec,
  setup? : (Win32Surface) -> Unit,
) -> (Win32Surface, @UiHost.UiHostSession[Int32]) {
  let surface = Win32Surface::new(window, device_hub?)
  match setup {
    Some(f) => f(surface)
    None => ()
  }
  let session = @UiHost.UiHostSession::new(
    surface.host_ops(),
    device?=device_hub,
    design?,
  )
  let (d, r) = bind_window_lifecycle(
    surface,
    on_relayout=fn() { session.relayout() },
    on_dark_mode=fn(v) { session.set_dark_mode(v) },
    on_reduce_motion=fn(v) { session.set_reduce_motion(v) },
  )
  session.set_dark_mode(d)
  session.set_reduce_motion(r)
  session.set_safe_area(@UiHostCore.Insets::zero())
  (surface, session)
}
