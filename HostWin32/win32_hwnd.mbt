// ---------------------------------------------------------------------------
// Platform-guarded low-level Win32 HWND helpers (user32 / kernel32).
// All non-Windows targets compile clean no-op stubs so host `moon check` /
// `moon test` succeed on macOS and Linux with 0 warnings.
// ---------------------------------------------------------------------------

///|
#cfg(platform="windows")
extern "C" fn w32_get_module_handle_w(name : UInt64) -> UInt64 = "GetModuleHandleW"

///|
#cfg(platform="windows")
extern "C" fn w32_create_window_ex_w(
  ex_style : UInt32,
  class_name : UInt64,
  window_name : UInt64,
  style : UInt32,
  x : Int32,
  y : Int32,
  w : Int32,
  h : Int32,
  parent : UInt64,
  menu : UInt64,
  hinstance : UInt64,
  param : UInt64,
) -> UInt64 = "CreateWindowExW"

///|
#cfg(platform="windows")
extern "C" fn w32_destroy_window(hwnd : UInt64) -> Int32 = "DestroyWindow"

///|
#cfg(platform="windows")
extern "C" fn w32_move_window(
  hwnd : UInt64,
  x : Int32,
  y : Int32,
  w : Int32,
  h : Int32,
  repaint : Int32,
) -> Int32 = "MoveWindow"

///|
#cfg(platform="windows")
extern "C" fn w32_set_window_pos(
  hwnd : UInt64,
  hwnd_insert_after : UInt64,
  x : Int32,
  y : Int32,
  cx : Int32,
  cy : Int32,
  flags : UInt32,
) -> Int32 = "SetWindowPos"

///|
#cfg(platform="windows")
extern "C" fn w32_set_parent(child : UInt64, new_parent : UInt64) -> UInt64 = "SetParent"

///|
#cfg(platform="windows")
extern "C" fn w32_enable_window(hwnd : UInt64, enable : Int32) -> Int32 = "EnableWindow"

///|
#cfg(platform="windows")
extern "C" fn w32_set_focus(hwnd : UInt64) -> UInt64 = "SetFocus"

///|
#cfg(platform="windows")
extern "C" fn w32_send_message_w(
  hwnd : UInt64,
  msg : UInt32,
  wp : UInt64,
  lp : Int64,
) -> Int64 = "SendMessageW"

///|
#cfg(platform="windows")
extern "C" fn w32_invalidate_rect(
  hwnd : UInt64,
  rect : UInt64,
  erase : Int32,
) -> Int32 = "InvalidateRect"

///|
#cfg(platform="windows")
extern "C" fn w32_create_round_rect_rgn(
  x1 : Int32,
  y1 : Int32,
  x2 : Int32,
  y2 : Int32,
  cx : Int32,
  cy : Int32,
) -> UInt64 = "CreateRoundRectRgn"

///|
#cfg(platform="windows")
extern "C" fn w32_set_window_rgn(
  hwnd : UInt64,
  hrgn : UInt64,
  redraw : Int32,
) -> Int32 = "SetWindowRgn"

///|
#cfg(platform="windows")
extern "C" fn w32_delete_object(ho : UInt64) -> Int32 = "DeleteObject"

///|
#cfg(platform="windows")
extern "C" fn w32_get_window_long_ptr_w(hwnd : UInt64, index : Int32) -> Int64 = "GetWindowLongPtrW"

///|
#cfg(platform="windows")
extern "C" fn w32_set_window_long_ptr_w(
  hwnd : UInt64,
  index : Int32,
  new_val : Int64,
) -> Int64 = "SetWindowLongPtrW"

///|
#cfg(platform="windows")
#borrow(pt_buf)
extern "C" fn w32_screen_to_client(
  hwnd : UInt64,
  pt_buf : FixedArray[Byte],
) -> Int32 = "ScreenToClient"

///|
#cfg(platform="windows")
fn win32_create_child_hwnd(
  ex_style : UInt32,
  class_name : String,
  text : String,
  style : UInt32,
  x : Int32,
  y : Int32,
  w : Int32,
  h : Int32,
  parent : UInt64,
  cmd_id : Int32,
) -> UInt64 {
  if parent == 0UL {
    return 0UL
  }
  let hinst = w32_get_module_handle_w(0UL)
  @Win32Runtime.with_wide_cstr(class_name, fn(cls_ptr) {
    @Win32Runtime.with_wide_cstr(text, fn(txt_ptr) {
      w32_create_window_ex_w(
        ex_style,
        cls_ptr,
        txt_ptr,
        style,
        x,
        y,
        w,
        h,
        parent,
        cmd_id.to_uint64(),
        hinst,
        0UL,
      )
    })
  })
}

///|
#cfg(not(platform="windows"))
fn win32_create_child_hwnd(
  ex_style : UInt32,
  class_name : String,
  text : String,
  style : UInt32,
  x : Int32,
  y : Int32,
  w : Int32,
  h : Int32,
  parent : UInt64,
  cmd_id : Int32,
) -> UInt64 {
  ignore(ex_style)
  ignore(class_name)
  ignore(text)
  ignore(style)
  ignore(x)
  ignore(y)
  ignore(w)
  ignore(h)
  ignore(parent)
  ignore(cmd_id)
  0UL
}

///|
#cfg(platform="windows")
fn win32_destroy_hwnd(hwnd : UInt64) -> Unit {
  if hwnd != 0UL {
    ignore(w32_destroy_window(hwnd))
  }
}

///|
#cfg(not(platform="windows"))
fn win32_destroy_hwnd(hwnd : UInt64) -> Unit {
  ignore(hwnd)
}

///|
#cfg(platform="windows")
fn win32_move_hwnd(
  hwnd : UInt64,
  x : Int32,
  y : Int32,
  w : Int32,
  h : Int32,
) -> Unit {
  if hwnd != 0UL {
    ignore(w32_move_window(hwnd, x, y, w, h, 1))
  }
}

///|
#cfg(not(platform="windows"))
fn win32_move_hwnd(
  hwnd : UInt64,
  x : Int32,
  y : Int32,
  w : Int32,
  h : Int32,
) -> Unit {
  ignore(hwnd)
  ignore(x)
  ignore(y)
  ignore(w)
  ignore(h)
}

///|
#cfg(platform="windows")
fn win32_bring_hwnd_to_front(hwnd : UInt64) -> Unit {
  if hwnd != 0UL {
    // HWND_TOP = 0, SWP_NOSIZE (0x0001) | SWP_NOMOVE (0x0002) | SWP_NOACTIVATE (0x0010)
    ignore(w32_set_window_pos(hwnd, 0UL, 0, 0, 0, 0, 0x0013U))
  }
}

///|
#cfg(not(platform="windows"))
fn win32_bring_hwnd_to_front(hwnd : UInt64) -> Unit {
  ignore(hwnd)
}

///|
#cfg(platform="windows")
fn win32_set_parent_hwnd(child : UInt64, parent : UInt64) -> Unit {
  if child != 0UL && parent != 0UL {
    ignore(w32_set_parent(child, parent))
  }
}

///|
#cfg(not(platform="windows"))
fn win32_set_parent_hwnd(child : UInt64, parent : UInt64) -> Unit {
  ignore(child)
  ignore(parent)
}

///|
#cfg(platform="windows")
fn win32_enable_hwnd(hwnd : UInt64, enabled : Bool) -> Unit {
  if hwnd != 0UL {
    ignore(w32_enable_window(hwnd, if enabled { 1 } else { 0 }))
  }
}

///|
#cfg(not(platform="windows"))
fn win32_enable_hwnd(hwnd : UInt64, enabled : Bool) -> Unit {
  ignore(hwnd)
  ignore(enabled)
}

///|
#cfg(platform="windows")
fn win32_focus_hwnd(hwnd : UInt64) -> Unit {
  if hwnd != 0UL {
    ignore(w32_set_focus(hwnd))
  }
}

///|
#cfg(not(platform="windows"))
fn win32_focus_hwnd(hwnd : UInt64) -> Unit {
  ignore(hwnd)
}

///|
#cfg(platform="windows")
fn win32_send_msg(
  hwnd : UInt64,
  msg : UInt32,
  wp : UInt64,
  lp : Int64,
) -> Int64 {
  if hwnd != 0UL {
    w32_send_message_w(hwnd, msg, wp, lp)
  } else {
    0L
  }
}

///|
#cfg(not(platform="windows"))
fn win32_send_msg(
  hwnd : UInt64,
  msg : UInt32,
  wp : UInt64,
  lp : Int64,
) -> Int64 {
  ignore(hwnd)
  ignore(msg)
  ignore(wp)
  ignore(lp)
  0L
}

///|
#cfg(platform="windows")
fn win32_set_cue_banner(hwnd : UInt64, text : String) -> Unit {
  if hwnd != 0UL {
    // EM_SETCUEBANNER = 0x1501, wParam = TRUE (show even when focused)
    @Win32Runtime.with_wide_cstr(text, fn(ptr) {
      ignore(w32_send_message_w(hwnd, 0x1501U, 1UL, ptr.reinterpret_as_int64()))
    })
  }
}

///|
#cfg(not(platform="windows"))
fn win32_set_cue_banner(hwnd : UInt64, text : String) -> Unit {
  ignore(hwnd)
  ignore(text)
}

///|
#cfg(platform="windows")
fn win32_invalidate_hwnd(hwnd : UInt64) -> Unit {
  if hwnd != 0UL {
    ignore(w32_invalidate_rect(hwnd, 0UL, 1))
  }
}

///|
#cfg(not(platform="windows"))
fn win32_invalidate_hwnd(hwnd : UInt64) -> Unit {
  ignore(hwnd)
}

///|
#cfg(platform="windows")
fn win32_apply_round_rgn(
  hwnd : UInt64,
  w_px : Int32,
  h_px : Int32,
  radius_px : Int32,
) -> Unit {
  if hwnd == 0UL {
    return
  }
  if radius_px > 0 && w_px > 0 && h_px > 0 {
    let diam = radius_px * 2
    let hrgn = w32_create_round_rect_rgn(0, 0, w_px + 1, h_px + 1, diam, diam)
    if hrgn != 0UL {
      if w32_set_window_rgn(hwnd, hrgn, 1) == 0 {
        ignore(w32_delete_object(hrgn))
      }
    }
  } else {
    ignore(w32_set_window_rgn(hwnd, 0UL, 1))
  }
}

///|
#cfg(not(platform="windows"))
fn win32_apply_round_rgn(
  hwnd : UInt64,
  w_px : Int32,
  h_px : Int32,
  radius_px : Int32,
) -> Unit {
  ignore(hwnd)
  ignore(w_px)
  ignore(h_px)
  ignore(radius_px)
}

///|
#cfg(platform="windows")
fn win32_set_border_style(hwnd : UInt64, has_border : Bool) -> Unit {
  if hwnd == 0UL {
    return
  }
  // GWL_STYLE = -16, WS_BORDER = 0x00800000
  let cur = w32_get_window_long_ptr_w(hwnd, -16)
  let ws_border : Int64 = 0x0080_0000L
  let next = if has_border { cur | ws_border } else { cur & ws_border.lnot() }
  if next != cur {
    ignore(w32_set_window_long_ptr_w(hwnd, -16, next))
    // SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED
    ignore(w32_set_window_pos(hwnd, 0UL, 0, 0, 0, 0, 0x0037U))
  }
}

///|
#cfg(not(platform="windows"))
fn win32_set_border_style(hwnd : UInt64, has_border : Bool) -> Unit {
  ignore(hwnd)
  ignore(has_border)
}

///|
#cfg(platform="windows")
fn win32_screen_to_client_pt(
  hwnd : UInt64,
  sx : Int32,
  sy : Int32,
) -> (Int32, Int32) {
  if hwnd == 0UL {
    return (sx, sy)
  }
  let buf = FixedArray::make(8, b'\x00')
  @Win32Runtime.write_i32_le(buf, 0, sx)
  @Win32Runtime.write_i32_le(buf, 4, sy)
  ignore(w32_screen_to_client(hwnd, buf))
  let cx = @Win32Runtime.read_i32_le_fixed(buf, 0)
  let cy = @Win32Runtime.read_i32_le_fixed(buf, 4)
  @Win32Runtime.keep_alive_fixed(buf)
  (cx, cy)
}

///|
#cfg(not(platform="windows"))
fn win32_screen_to_client_pt(
  hwnd : UInt64,
  sx : Int32,
  sy : Int32,
) -> (Int32, Int32) {
  ignore(hwnd)
  (sx, sy)
}

// ---------------------------------------------------------------------------
// Win32 control style & message constants
// ---------------------------------------------------------------------------

///|
const W32_WM_SETFONT : UInt32 = 0x0030U

///|
const W32_WM_CTLCOLORBTN : UInt32 = 0x0135U

///|
const W32_WM_CTLCOLORSTATIC : UInt32 = 0x0138U

///|
const W32_WM_FLUSH : UInt32 = 0x8001U // WM_APP + 1

///|
const W32_FRAME_TIMER_ID : UInt64 = 0x5733_3201UL

///|
const W32_BS_AUTOCHECKBOX : UInt32 = 0x0003U

///|
const W32_BM_GETCHECK : UInt32 = 0x00F0U

///|
const W32_BM_SETCHECK : UInt32 = 0x00F1U

///|
const W32_BST_UNCHECKED : UInt64 = 0UL

///|
const W32_BST_CHECKED : UInt64 = 1UL

///|
const W32_SS_NOTIFY : UInt32 = 0x0100U

///|
const W32_SS_ETCHEDHORZ : UInt32 = 0x0010U

///|
const W32_SS_ETCHEDVERT : UInt32 = 0x0011U

///|
fn divider_etched_style(vertical : Bool) -> UInt32 {
  if vertical {
    W32_SS_ETCHEDVERT
  } else {
    W32_SS_ETCHEDHORZ
  }
}

///|
const W32_TBS_HORZ : UInt32 = 0x0000U

///|
const W32_TBS_AUTOTICKS : UInt32 = 0x0001U

///|
const W32_TBM_GETPOS : UInt32 = 0x0400U // WM_USER

///|
const W32_TBM_SETPOS : UInt32 = 0x0405U // WM_USER + 5

///|
const W32_TBM_SETRANGEMIN : UInt32 = 0x0407U // WM_USER + 7

///|
const W32_TBM_SETRANGEMAX : UInt32 = 0x0408U // WM_USER + 8

///|
const W32_PBS_SMOOTH : UInt32 = 0x01U

///|
const W32_PBS_MARQUEE : UInt32 = 0x08U

///|
const W32_PBM_SETPOS : UInt32 = 0x0402U // WM_USER + 2

///|
const W32_PBM_SETRANGE32 : UInt32 = 0x0406U // WM_USER + 6

///|
const W32_PBM_SETMARQUEE : UInt32 = 0x040AU // WM_USER + 10

///|
const W32_SLIDER_STEPS : Int32 = 1000

///|
const W32_PROGRESS_STEPS : Int32 = 1000
