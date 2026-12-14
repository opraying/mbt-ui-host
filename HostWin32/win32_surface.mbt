// ---------------------------------------------------------------------------
// Win32Surface
// ---------------------------------------------------------------------------

///|
/// Native Windows Desktop `HWND` / Common Controls host surface for
/// `opraying/ui-native`.
///
/// Maps all 25 `@UiHostCore.NativeKind` widgets and all `NativeProp`s onto real
/// Win32 `Window` / `Control` / Common Controls `HWND`s positioned in physical
/// pixels (`dpi_scale` from `GetDpiForWindow(hwnd) / 96.0`) by
/// `UiNativeReconciler`'s `@Taffy.LayoutTree` engine (`engine_layout = true`).
pub struct Win32Surface {
  priv window : @Winuser.Window
  priv mut next_id : Int32
  priv mut next_cmd_id : Int32
  priv nodes : Map[Int32, Win32Node]
  priv hwnd_to_node : Map[UInt64, Int32]
  priv cmd_to_node : Map[Int32, Int32]
  priv testids : Map[String, Int32]
  priv custom_views : Map[String, @UiHostCore.HostCustomViewSpec[Int32]]
  priv fonts : Map[String, @Wingdi.GdiObject]
  priv brushes : Map[UInt32, @Wingdi.GdiObject]
  priv subs : Array[@Win32Runtime.Subscription]
  priv mut flush_queue : Array[() -> Unit]
  priv mut flush_scheduled : Bool
  priv mut frame_queue : Array[(Double) -> Unit]
  priv mut frame_timer_active : Bool
  priv mut dpi_scale : Double
  priv mut dark_mode : Bool
  priv mut focused_node : Int32?
  priv mut pressed_node : Int32?
  priv mut active_pan_node : Int32?
  priv mut hovered_node : Int32?
  priv mut device_hub : @UiHostCore.HostDeviceHub?
  priv env_listeners : Array[(Bool, Bool) -> Unit]
  priv mut share_handler : ((String) -> Bool)?
  priv mut motion_ops : @UiHostCore.HostMotionOps[Int32]?
  // Overrides of animating nodes (`win32_presentation.mbt`).
  priv presentations : Map[Int32, Win32Presentation]
  priv mut relayout_cb : (() -> Unit)?
  priv mut last_clipboard : String
  priv mut last_shared : String
  priv mut vibrate_count : Int32
  priv mut closed : Bool
}

///|
/// Create a `Win32Surface` attached to an existing `@Winuser.Window`.
///
/// Initializes Windows Common Controls (`msctls_trackbar32`,
/// `msctls_progress32`), enables Per-Monitor V2 DPI awareness and DWM
/// immersive dark mode matching `@Winuser.system_is_dark_mode()`, and wires
/// resize, DPI, theme, scroll-wheel, keyboard, mouse/pan, and timer hooks.
pub fn Win32Surface::new(
  window : @Winuser.Window,
  device_hub? : @UiHostCore.HostDeviceHub,
) -> Win32Surface {
  ignore(@Winuser.set_process_dpi_awareness_per_monitor_v2())
  ignore(
    @Commctrl.init_common_controls(
      @Commctrl.ICC_BAR_CLASSES |
      @Commctrl.ICC_PROGRESS_CLASS |
      @Commctrl.ICC_STANDARD_CLASSES,
    ),
  )
  let dark = @Winuser.system_is_dark_mode()
  ignore(window.set_immersive_dark_mode(dark))
  let scale = window.dpi_scale() catch { _ => 1.0 }
  let root_hwnd = window.hwnd()
  let root_node = new_win32_node(0, Root, WRoot(root_hwnd))
  root_node.surface = Window
  let nodes : Map[Int32, Win32Node] = Map([])
  nodes[0] = root_node
  let hwnd_to_node : Map[UInt64, Int32] = Map([])
  if root_hwnd != 0UL {
    hwnd_to_node[root_hwnd] = 0
  }
  let surface : Win32Surface = {
    window,
    next_id: 1,
    next_cmd_id: 40000,
    nodes,
    hwnd_to_node,
    cmd_to_node: Map([]),
    testids: Map([]),
    custom_views: Map([]),
    fonts: Map([]),
    brushes: Map([]),
    subs: [],
    flush_queue: [],
    flush_scheduled: false,
    frame_queue: [],
    frame_timer_active: false,
    dpi_scale: if scale > 0.0 {
      scale
    } else {
      1.0
    },
    dark_mode: dark,
    focused_node: None,
    pressed_node: None,
    active_pan_node: None,
    hovered_node: None,
    device_hub,
    env_listeners: [],
    share_handler: None,
    motion_ops: None,
    presentations: Map([]),
    relayout_cb: None,
    last_clipboard: "",
    last_shared: "",
    vibrate_count: 0,
    closed: false,
  }
  surface.install_window_hooks()
  surface.register_system_views()
  match device_hub {
    Some(hub) => surface.seed_device_hub(hub)
    None => ()
  }
  surface
}

///|
/// Return the underlying `@Winuser.Window`.
pub fn Win32Surface::window(self : Win32Surface) -> @Winuser.Window {
  self.window
}

///|
/// Return the root node identifier (`0`).
pub fn Win32Surface::root_id(self : Win32Surface) -> Int32 {
  ignore(self)
  0
}

///|
/// Install or clear an optional `@UiHostCore.HostMotionOps[Int32]` capability
/// table (call inside `mount_window(..., setup=fn(surface) { ... })` before mount).
pub fn Win32Surface::set_motion_ops(
  self : Win32Surface,
  motion : @UiHostCore.HostMotionOps[Int32]?,
) -> Unit {
  self.motion_ops = motion
}

///|
/// Return whether DWM dark mode is currently active on this surface.
pub fn Win32Surface::is_dark_mode(self : Win32Surface) -> Bool {
  self.dark_mode
}

///|
/// Explicitly toggle DWM immersive dark mode and refresh semantic brushes.
pub fn Win32Surface::set_dark_mode(self : Win32Surface, dark : Bool) -> Bool {
  self.dark_mode = dark
  let ok = self.window.set_immersive_dark_mode(dark)
  self.clear_brushes()
  match self.device_hub {
    Some(hub) => hub.set_color_scheme(if dark { Dark } else { Light })
    None => ()
  }
  self.notify_env_change()
  self.window.invalidate(erase=true) catch {
    _ => ()
  }
  ok
}

///|
fn Win32Surface::notify_env_change(self : Win32Surface) -> Unit {
  if self.closed {
    return
  }
  let reduce = @Winuser.is_reduce_motion_enabled()
  for cb in self.env_listeners {
    cb(self.dark_mode, reduce)
  }
}

///|
/// Return whether `id` currently clips child visuals to its viewport bounds
/// (`Scroll` nodes always return `true` under both `Styled` and `System` chrome).
pub fn Win32Surface::node_clips_to_bounds(
  self : Win32Surface,
  id : Int32,
) -> Bool {
  match self.nodes.get(id) {
    Some(node) => node.clips_to_bounds
    None => false
  }
}

///|
/// Attach a `@UiHostCore.HostDeviceHub` to receive live Windows dark-mode,
/// viewport/DPI, accessibility (`reduce_motion`), UI-language layout direction,
/// window activation (`WindowActive`), and app lifecycle updates.
pub fn Win32Surface::attach_device_hub(
  self : Win32Surface,
  hub : @UiHostCore.HostDeviceHub,
) -> Unit {
  self.device_hub = Some(hub)
  self.seed_device_hub(hub)
}

///|
/// Register a custom native view implementation (`define_view`) for
/// `NativeKind::Custom(name)`.
pub fn Win32Surface::define_view(
  self : Win32Surface,
  name : String,
  spec : @UiHostCore.HostCustomViewSpec[Int32],
) -> Unit {
  self.custom_views[name] = spec
}

///|
pub fn Win32Surface::has_custom_view(
  self : Win32Surface,
  name : String,
) -> Bool {
  self.custom_views.contains(name)
}

///|
pub fn Win32Surface::custom_view_names(self : Win32Surface) -> Array[String] {
  let names = self.custom_views.keys().collect()
  names.sort_by(String::lexical_compare)
  names
}

///|
pub impl @UiHostCore.NativeViewHost for Win32Surface with fn define_view(
  self,
  name,
  spec,
) {
  self.define_view(name, spec)
}

///|
pub impl @UiHostCore.NativeViewHost for Win32Surface with fn has_custom_view(
  self,
  name,
) {
  self.has_custom_view(name)
}

///|
pub impl @UiHostCore.NativeViewHost for Win32Surface with fn custom_view_names(
  self,
) {
  self.custom_view_names()
}

///|
/// Register an optional share callback for `share` host effects on Windows.
pub fn Win32Surface::set_share_handler(
  self : Win32Surface,
  handler : ((String) -> Bool)?,
) -> Unit {
  self.share_handler = handler
}

///|
/// Look up a mounted node ID by its `testid` attribute.
pub fn Win32Surface::node_by_testid(
  self : Win32Surface,
  testid : String,
) -> Int32? {
  self.testids.get(testid)
}

///|
/// Return the Win32 `HWND` (`UInt64`) backing `id`, if any.
pub fn Win32Surface::hwnd_of(self : Win32Surface, id : Int32) -> UInt64? {
  match self.nodes.get(id) {
    Some(node) => {
      let h = node.outer_hwnd()
      if h != 0UL {
        Some(h)
      } else {
        None
      }
    }
    None => None
  }
}

///|
/// Return the last clipboard string written via `copy_clipboard`.
pub fn Win32Surface::last_clipboard(self : Win32Surface) -> String {
  self.last_clipboard
}

///|
/// Return the last share payload sent via `share`.
pub fn Win32Surface::last_shared(self : Win32Surface) -> String {
  self.last_shared
}

///|
/// Return the number of `vibrate` host effects triggered.
pub fn Win32Surface::vibrate_count(self : Win32Surface) -> Int32 {
  self.vibrate_count
}

///|
/// Dispose all window hooks, child `HWND`s, timers, and cached GDI resources.
/// Idempotent.
pub fn Win32Surface::close(self : Win32Surface) -> Unit {
  if self.closed {
    return
  }
  self.cancel_active_pointer()
  self.closed = true
  self.relayout_cb = None
  self.env_listeners.clear()
  if self.frame_timer_active {
    self.frame_timer_active = false
    self.window.kill_timer(W32_FRAME_TIMER_ID) catch {
      _ => ()
    }
  }
  for sub in self.subs {
    sub.cancel()
  }
  self.subs.clear()
  let ids : Array[Int32] = []
  for id, _ in self.nodes {
    if id != 0 {
      ids.push(id)
    }
  }
  for id in ids {
    self.destroy_node(id)
  }
  self.nodes.clear()
  self.hwnd_to_node.clear()
  self.cmd_to_node.clear()
  self.testids.clear()
  self.clear_brushes()
  for _, font in self.fonts {
    font.close() catch {
      _ => ()
    }
  }
  self.fonts.clear()
}

///|
fn Win32Surface::clear_brushes(self : Win32Surface) -> Unit {
  for _, brush in self.brushes {
    brush.close() catch {
      _ => ()
    }
  }
  self.brushes.clear()
}

///|
fn Win32Surface::sync_device_hub(
  self : Win32Surface,
  hub : @UiHostCore.HostDeviceHub,
) -> Unit {
  let (vw, vh, scale) = self.viewport_size()
  hub.set_color_scheme(if self.dark_mode { Dark } else { Light })
  hub.set_dimensions({ width: vw, height: vh, scale, })
  hub.set_safe_area(@UiHostCore.Insets::zero())
  hub.set_accessibility({
    ..@UiHostCore.AccessibilityState::default(),
    reduce_motion: @Winuser.is_reduce_motion_enabled(),
  })
  hub.set_layout_direction(
    win32_layout_direction_for_langid(@Winnls.user_default_ui_language()),
  )
}

///|
/// Full first sync for a newly attached hub: everything `sync_device_hub`
/// covers plus the initial window activation (afterwards `WM_ACTIVATE` owns it).
fn Win32Surface::seed_device_hub(
  self : Win32Surface,
  hub : @UiHostCore.HostDeviceHub,
) -> Unit {
  self.sync_device_hub(hub)
  let hwnd = self.window.hwnd()
  hub.set_window_active(hwnd != 0UL && @Winuser.foreground_window() == hwnd)
}

///|
/// Map a Windows UI-language `LANGID` (`GetUserDefaultUILanguage`) onto the
/// reading direction: Arabic-script and Hebrew-script UI languages are `Rtl`.
fn win32_layout_direction_for_langid(
  langid : UInt16,
) -> @UiHostCore.LayoutDirection {
  let primary = langid.to_int() & 0x3FF
  let sub = langid.to_int() >> 10
  match primary {
    // ARABIC, HEBREW, URDU, PERSIAN, SYRIAC, PASHTO, DIVEHI, UIGHUR, CENTRAL_KURDISH
    0x01 | 0x0D | 0x20 | 0x29 | 0x5A | 0x63 | 0x65 | 0x80 | 0x92 => Rtl
    // PUNJABI / SINDHI: only the Pakistan (Arabic-script) sublanguage is RTL.
    0x46 | 0x59 if sub == 0x02 => Rtl
    _ => Ltr
  }
}

///|
/// Map a `WM_ACTIVATE` `wParam` onto hub changes: the low word is
/// `WA_INACTIVE` (0) / `WA_ACTIVE` (1) / `WA_CLICKACTIVE` (2).
fn win32_activate_device_changes(
  wparam : UInt64,
) -> Array[@UiHostCore.DeviceChange] {
  let active = (wparam & 0xFFFFUL) != 0UL
  [AppState(if active { Active } else { Inactive }), WindowActive(active)]
}

///|
fn Win32Surface::get_or_create_brush(
  self : Win32Surface,
  colorref : UInt32,
) -> UInt64 {
  match self.brushes.get(colorref) {
    Some(b) => b.raw()
    None => {
      let created : @Wingdi.GdiObject? = Some(
        @Wingdi.GdiObject::solid_brush(colorref),
      ) catch {
        _ => None
      }
      match created {
        Some(b) => {
          self.brushes[colorref] = b
          b.raw()
        }
        None => 0UL
      }
    }
  }
}

///|
fn Win32Surface::get_or_create_font(
  self : Win32Surface,
  face : String,
  size_dp : Double,
  weight : @UiHostCore.FontWeight,
) -> UInt64 {
  let px_h = dpi_scale_px(size_dp, self.dpi_scale).max(8)
  let w_int = win32_font_weight(weight)
  let key = "\{face}:\{px_h}:\{w_int}"
  match self.fonts.get(key) {
    Some(f) => f.raw()
    None => {
      let created : @Wingdi.GdiObject? = Some(
        @Wingdi.GdiObject::font(
          face,
          -px_h,
          weight=w_int,
          quality=@Wingdi.CLEARTYPE_QUALITY,
        ),
      ) catch {
        _ => None
      }
      match created {
        Some(f) => {
          self.fonts[key] = f
          f.raw()
        }
        None => 0UL
      }
    }
  }
}

///|
fn Win32Surface::apply_node_font(self : Win32Surface, node : Win32Node) -> Unit {
  let hwnd = node.outer_hwnd()
  if hwnd == 0UL {
    return
  }
  let face = match node.widget {
    WIcon(_) => "Segoe UI Symbol"
    _ =>
      match node.text_role {
        Mono => "Cascadia Mono"
        _ => "Segoe UI"
      }
  }
  let hfont = self.get_or_create_font(face, node.font_size, node.font_weight)
  if hfont != 0UL {
    ignore(win32_send_msg(hwnd, W32_WM_SETFONT, hfont, 1L))
  }
}

///|
fn Win32Surface::effective_surface(
  self : Win32Surface,
  node : Win32Node,
) -> @UiHostCore.SurfaceToken {
  ignore(self)
  if node.pressed && node.pressed_surface != None {
    node.pressed_surface
  } else if node.hovered && node.hover_surface != None {
    node.hover_surface
  } else {
    node.surface
  }
}

///|
fn Win32Surface::install_window_hooks(self : Win32Surface) -> Unit {
  // 1. Coalesced dirty-flush dispatch via WM_APP + 1
  self.subs.push(
    self.window.on_message(W32_WM_FLUSH, fn(_wp, _lp) {
      self.drain_flush_queue()
      Some(0L)
    }),
  )
  // 2. WM_COMMAND for Checkbox, Switch, and clickable RowButton
  self.subs.push(
    self.window.on_message(@Winuser.WM_COMMAND, fn(wp, lp) {
      let cmd_id = (wp & 0xFFFFUL).to_int()
      let notify = ((wp >> 16) & 0xFFFFUL).to_int()
      if notify == 0 {
        match self.cmd_to_node.get(cmd_id) {
          Some(node_id) =>
            match self.nodes.get(node_id) {
              Some(node) if !node.disposed =>
                match node.widget {
                  WCheckbox(h, _) | WSwitch(h, _) => {
                    let st = win32_send_msg(h, W32_BM_GETCHECK, 0UL, 0L)
                    let is_checked = st != 0L
                    node.checked = is_checked
                    node.emit(ChangeBool(is_checked))
                    return Some(0L)
                  }
                  WRowButton(_, _) => {
                    if !node.disabled {
                      node.emit(PressIn)
                      node.emit(Press)
                      node.emit(PressOut)
                    }
                    return Some(0L)
                  }
                  _ => ()
                }
              _ => ()
            }
          None => ()
        }
      }
      ignore(lp)
      None
    }),
  )
  // 3. WM_HSCROLL for Slider (msctls_trackbar32)
  self.subs.push(
    self.window.on_message(@Winuser.WM_HSCROLL, fn(_wp, lp) {
      if lp != 0UL {
        match self.hwnd_to_node.get(lp) {
          Some(node_id) =>
            match self.nodes.get(node_id) {
              Some(node) if !node.disposed && !node.syncing =>
                match node.widget {
                  WSlider(h) => {
                    let pos = win32_send_msg(h, W32_TBM_GETPOS, 0UL, 0L).to_int()
                    let frac = clamp_double(
                      pos.to_double() / W32_SLIDER_STEPS.to_double(),
                      0.0,
                      1.0,
                    )
                    let raw = node.min_val +
                      frac * (node.max_val - node.min_val)
                    let val = if node.step_val > 0.0 {
                      let k = ((raw - node.min_val) / node.step_val).round()
                      clamp_double(
                        node.min_val + k * node.step_val,
                        node.min_val,
                        node.max_val,
                      )
                    } else {
                      clamp_double(raw, node.min_val, node.max_val)
                    }
                    node.num_val = val
                    node.emit(ChangeNum(val))
                    return Some(0L)
                  }
                  _ => ()
                }
              _ => ()
            }
          None => ()
        }
      }
      None
    }),
  )
  // 4. WM_CTLCOLORSTATIC / WM_CTLCOLORBTN for semantic Light/Dark surfaces & text colors
  let color_handler : (UInt64, UInt64) -> Int64? = fn(wp, lp) {
    let hdc = wp
    let ctrl_hwnd = lp
    match self.hwnd_to_node.get(ctrl_hwnd) {
      Some(node_id) =>
        match self.nodes.get(node_id) {
          Some(node) if !node.disposed => {
            let fg = match node.visual_text_color {
              Some(tc) if tc.a() > 0 => @Wingdi.rgb(tc.r(), tc.g(), tc.b())
              _ =>
                match node.visual_tint_color {
                  Some(tc) if tc.a() > 0 => @Wingdi.rgb(tc.r(), tc.g(), tc.b())
                  _ =>
                    win32_color_token_colorref(node.color, dark=self.dark_mode)
                }
            }
            ignore(@Wingdi.text_color(hdc, fg))
            ignore(
              @Wingdi.bk_mode(hdc, @Wingdi.TRANSPARENT.reinterpret_as_int()),
            )
            let bg = match (node.chrome_mode, node.visual_bg) {
              (Styled, Some(vbg)) if vbg.a() > 0 =>
                @Wingdi.rgb(vbg.r(), vbg.g(), vbg.b())
              _ => {
                let surf = self.effective_surface(node)
                match win32_surface_colorref(surf, dark=self.dark_mode) {
                  Some(c) => c
                  None =>
                    win32_surface_colorref(Window, dark=self.dark_mode).unwrap_or(
                      @Wingdi.rgb(243, 243, 243),
                    )
                }
              }
            }
            let hbrush = self.get_or_create_brush(bg)
            if hbrush != 0UL {
              return Some(hbrush.reinterpret_as_int64())
            }
          }
          _ => ()
        }
      None => ()
    }
    None
  }
  self.subs.push(self.window.on_message(W32_WM_CTLCOLORSTATIC, color_handler))
  self.subs.push(self.window.on_message(W32_WM_CTLCOLORBTN, color_handler))
  // 5. Resize & DPI changes -> relayout + DeviceHub dimensions sync
  self.subs.push(
    self.window.on_resize(fn(_w, _h) {
      if self.closed {
        return
      }
      self.trigger_relayout()
      match self.device_hub {
        Some(hub) => self.sync_device_hub(hub)
        None => ()
      }
    }),
  )
  self.subs.push(
    self.window.on_dpi_changed(fn(new_dpi, _rect) {
      if self.closed {
        return
      }
      if new_dpi > 0 {
        self.dpi_scale = new_dpi.to_double() / 96.0
      }
      self.trigger_relayout()
      match self.device_hub {
        Some(hub) => self.sync_device_hub(hub)
        None => ()
      }
    }),
  )
  // 6. System setting / theme change -> DWM immersive dark mode + DeviceHub sync
  self.subs.push(
    self.window.on_setting_change(fn() {
      if self.closed {
        return
      }
      let dark = @Winuser.system_is_dark_mode()
      if dark != self.dark_mode {
        ignore(self.set_dark_mode(dark))
      }
      match self.device_hub {
        Some(hub) => self.sync_device_hub(hub)
        None => ()
      }
      self.notify_env_change()
    }),
  )
  // 7. WM_ACTIVATE -> AppLifecycleState + WindowActive sync & cancel active pointer on deactivate
  self.subs.push(
    self.window.on_message(@Winuser.WM_ACTIVATE, fn(wp, _lp) {
      let active = (wp & 0xFFFFUL) != 0UL
      if !active {
        self.cancel_active_pointer()
      }
      match self.device_hub {
        Some(hub) => hub.apply_all(win32_activate_device_changes(wp))
        None => ()
      }
      None
    }),
  )
  // 7b. WM_CANCELMODE (0x001F) -> cancel active press & pan gesture
  self.subs.push(
    self.window.on_message(0x001FU, fn(_wp, _lp) {
      self.cancel_active_pointer()
      None
    }),
  )
  // 8. Mouse wheel -> deepest Scroll container dispatch
  self.subs.push(
    self.window.on_mouse_wheel(fn(delta, sx, sy) {
      if self.closed {
        return
      }
      let (cx, cy) = win32_screen_to_client_pt(self.window.hwnd(), sx, sy)
      let dp_x = px_to_dp(cx, self.dpi_scale)
      let dp_y = px_to_dp(cy, self.dpi_scale)
      self.handle_mouse_wheel(dp_x, dp_y, delta)
    }),
  )
  // 9. Mouse down / move / up -> Pan gesture recognition + Hover + Pressable
  self.subs.push(
    self.window.on_mouse_down(fn(btn, x, y) {
      if self.closed || btn != @Winuser.MOUSE_BUTTON_LEFT {
        return false
      }
      let dp_x = px_to_dp(x, self.dpi_scale)
      let dp_y = px_to_dp(y, self.dpi_scale)
      self.handle_pointer_down(dp_x, dp_y, @Win32Runtime.monotonic_ms())
    }),
  )
  self.subs.push(
    self.window.on_mouse_move(fn(x, y) {
      if self.closed {
        return
      }
      let dp_x = px_to_dp(x, self.dpi_scale)
      let dp_y = px_to_dp(y, self.dpi_scale)
      self.handle_pointer_move(dp_x, dp_y, @Win32Runtime.monotonic_ms())
    }),
  )
  self.subs.push(
    self.window.on_mouse_up(fn(btn, x, y) {
      if self.closed || btn != @Winuser.MOUSE_BUTTON_LEFT {
        return false
      }
      let dp_x = px_to_dp(x, self.dpi_scale)
      let dp_y = px_to_dp(y, self.dpi_scale)
      self.handle_pointer_up(dp_x, dp_y, @Win32Runtime.monotonic_ms())
    }),
  )
  // 10. KeyDown -> Escape dismisses open Popover, otherwise forward to focused node
  self.subs.push(
    self.window.on_key_down(fn(vk, _lp) {
      if self.closed {
        return false
      }
      let key = normalize_win32_vk(vk)
      if key.is_empty() {
        return false
      }
      if key == "Escape" {
        for _, node in self.nodes {
          if !node.disposed && node.popover_open {
            node.emit(Dismiss)
            return true
          }
        }
      }
      match self.focused_node {
        Some(fid) =>
          match self.nodes.get(fid) {
            Some(node) if !node.disposed => {
              node.emit(KeyDown(key))
              true
            }
            _ => false
          }
        None => false
      }
    }),
  )
}

///|
fn Win32Surface::trigger_relayout(self : Win32Surface) -> Unit {
  match self.relayout_cb {
    Some(cb) => cb()
    None => ()
  }
}

///|
fn Win32Surface::drain_flush_queue(self : Win32Surface) -> Unit {
  self.flush_scheduled = false
  if self.closed {
    self.flush_queue.clear()
    return
  }
  let queue = self.flush_queue
  self.flush_queue = []
  for cb in queue {
    if !self.closed {
      cb()
    }
  }
}

///|
fn Win32Surface::schedule_flush(
  self : Win32Surface,
  flush_cb : () -> Unit,
) -> Unit {
  if self.closed {
    return
  }
  self.flush_queue.push(flush_cb)
  if !self.flush_scheduled {
    self.flush_scheduled = true
    self.window.post_message(W32_WM_FLUSH) catch {
      _ => @Win32Runtime.dispatch_main(fn() { self.drain_flush_queue() })
    }
  }
}

///|
fn Win32Surface::drain_frame_queue(self : Win32Surface) -> Unit {
  self.frame_timer_active = false
  self.window.kill_timer(W32_FRAME_TIMER_ID) catch {
    _ => ()
  }
  if self.closed {
    self.frame_queue.clear()
    return
  }
  let queue = self.frame_queue
  self.frame_queue = []
  let now_ms = @Win32Runtime.monotonic_ms()
  for cb in queue {
    if !self.closed {
      cb(now_ms)
    }
  }
}

///|
fn Win32Surface::schedule_frame(
  self : Win32Surface,
  frame_cb : (Double) -> Unit,
) -> Unit {
  if self.closed {
    return
  }
  self.frame_queue.push(frame_cb)
  if !self.frame_timer_active {
    self.frame_timer_active = true
    self.window.set_timer(W32_FRAME_TIMER_ID, 16U, on_tick=fn() {
      self.drain_frame_queue()
    }) catch {
      _ => {
        let sub = @Win32Runtime.on_timeout(
          16,
          fn() { self.drain_frame_queue() },
          once=true,
        )
        self.subs.push(sub)
      }
    }
  }
}
