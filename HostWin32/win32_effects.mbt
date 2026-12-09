// ---------------------------------------------------------------------------
// Host effects
// ---------------------------------------------------------------------------

///|
fn Win32Surface::set_window_title(self : Win32Surface, title : String) -> Unit {
  self.window.set_title(title) catch {
    _ => ()
  }
}

///|
#inline(never)
fn Win32Surface::effect_focus_node(
  self : Win32Surface,
  id : Int32,
  node : Win32Node,
) -> String {
  match node.widget {
    WTextField(c) | WSearchField(c) | WButton(c) | WMenuButton(c) =>
      c.set_focus()
    _ => win32_focus_hwnd(node.outer_hwnd())
  }
  self.focused_node = Some(id)
  "true"
}

///|
#inline(never)
fn win32_effect_set_selection(node : Win32Node, arg : String) -> String {
  let parts : Array[StringView] = []
  for p in arg.split(",") {
    parts.push(p)
  }
  if parts.length() != 2 {
    return "false"
  }
  match
    (
      @UiHostCore.parse_double_wire(parts[0]),
      @UiHostCore.parse_double_wire(parts[1]),
    ) {
    (Some(s), Some(e)) => {
      let start = s.to_int().max(0)
      let end = e.to_int().max(start)
      match node.widget {
        WTextField(c) | WSearchField(c) => {
          c.set_selection(start, end)
          "true"
        }
        _ => "false"
      }
    }
    _ => "false"
  }
}

///|
#inline(never)
fn win32_effect_clear_text(node : Win32Node) -> String {
  match node.widget {
    WTextField(c) | WSearchField(c) => {
      let prev = node.syncing
      node.syncing = true
      node.text = ""
      c.set_text("") catch {
        _ => ()
      }
      node.syncing = prev
      node.emit(Edit(""))
      "true"
    }
    _ => "false"
  }
}

///|
fn Win32Surface::run_host_effect(
  self : Win32Surface,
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
      @Winuser.clipboard_set_text(arg) catch {
        _ => ()
      }
      "ok"
    }
    "open_url" =>
      if arg.is_empty() {
        "false"
      } else {
        let mut ok = true
        @Shellapi.shell_execute_checked(
          arg,
          hwnd=self.window.hwnd(),
          operation="open",
        ) catch {
          _ => ok = false
        }
        if ok {
          "true"
        } else {
          "false"
        }
      }
    "native_alert" => {
      let mut title = arg
      let mut body = ""
      let parts : Array[StringView] = []
      for p in arg.split("\n") {
        parts.push(p)
      }
      if parts.length() >= 2 {
        title = parts[0].to_owned()
        body = parts[1].to_owned()
      }
      let _ = @Winuser.message_box(
        body,
        title,
        style=@Winuser.MB_OK,
        owner=self.window.hwnd(),
      ) catch {
        _ => 0
      }
      "ok"
    }
    "native_focus" =>
      match target {
        Some(id) =>
          match self.nodes.get(id) {
            Some(node) if !node.disposed => self.effect_focus_node(id, node)
            _ => "false"
          }
        None => "false"
      }
    "native_blur" => {
      win32_focus_hwnd(self.window.hwnd())
      self.focused_node = None
      "true"
    }
    "set_selection" =>
      match target {
        Some(id) =>
          match self.nodes.get(id) {
            Some(node) if !node.disposed =>
              win32_effect_set_selection(node, arg)
            _ => "false"
          }
        None => "false"
      }
    "clear_text" =>
      match target {
        Some(id) =>
          match self.nodes.get(id) {
            Some(node) if !node.disposed => win32_effect_clear_text(node)
            _ => "false"
          }
        None => "false"
      }
    "dismiss_keyboard" => {
      win32_focus_hwnd(self.window.hwnd())
      self.focused_node = None
      "true"
    }
    "native_share" => {
      self.last_shared = arg
      match self.share_handler {
        Some(cb) => if cb(arg) { "true" } else { "false" }
        None => {
          @Winuser.clipboard_set_text(arg) catch {
            _ => ()
          }
          "true"
        }
      }
    }
    "native_vibrate" => {
      self.vibrate_count += 1
      @Winuser.message_beep(0U) catch {
        _ => ()
      }
      "true"
    }
    "status_bar_style" | "accessibility_announce" | "back_exit" => "true"
    _ => ""
  }
}
