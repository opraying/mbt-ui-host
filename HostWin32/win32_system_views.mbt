///|
/// Native Win32 mappings for the system extended views (`ui:custom:text_area`
/// an `ES_MULTILINE` `EDIT`, `radio` a `BS_RADIOBUTTON`, `stepper` an
/// up-down control (`msctls_updown32`) with a buddy `EDIT`, `date_picker`
/// a date-time picker (`SysDateTimePick32`), `color_well` a push button
/// opening `ChooseColorW`). Props and events keep
/// `HostAppKit/appkit_system_views.mbt`'s wire shape (see
/// `docs/system-views.md`). `glass_view` has no Win32 material and renders
/// through the portable `UiHostSession` fallback.
///
/// `radio` uses the non-auto `BS_RADIOBUTTON` style on purpose: an
/// `BS_AUTORADIOBUTTON` checks itself and unchecks its group on click, but
/// the wire `checked` prop is controlled by the app, so the button only
/// reports `Press` and `checked` drives `BM_SETCHECK`.

// Control styles and messages that opraying/win32 0.1.18 (Commctrl /
// Winuser) does not export; values from commctrl.h / winuser.h, kept local
// like the other `W32_*` constants of this backend.

///|
const W32_WM_NOTIFY : UInt32 = 0x004EU

///|
const W32_BS_PUSHBUTTON : UInt32 = 0x0000U

///|
const W32_BS_CHECKBOX : UInt32 = 0x0002U

///|
const W32_BS_RADIOBUTTON : UInt32 = 0x0004U

///|
const W32_BN_CLICKED : Int32 = 0

///|
const W32_EN_KILLFOCUS : Int32 = 0x0200

///|
const W32_ES_AUTOHSCROLL : UInt32 = 0x0080U

///|
const W32_EM_SETPASSWORDCHAR : UInt32 = 0x00CCU

///|
const W32_UDS_ALIGNRIGHT : UInt32 = 0x0004U

///|
const W32_UDS_ARROWKEYS : UInt32 = 0x0020U

///|
const W32_UDS_NOTHOUSANDS : UInt32 = 0x0080U

///|
const W32_UDM_SETBUDDY : UInt32 = 0x0469U // WM_USER + 105

///|
const W32_UDM_SETRANGE32 : UInt32 = 0x046FU // WM_USER + 111

///|
const W32_UDM_SETPOS32 : UInt32 = 0x0471U // WM_USER + 113

///|
const W32_UDM_GETPOS32 : UInt32 = 0x0472U // WM_USER + 114

///|
const W32_DTS_SHORTDATEFORMAT : UInt32 = 0x0000U

///|
const W32_DTM_SETSYSTEMTIME : UInt32 = 0x1002U // DTM_FIRST + 2

///|
const W32_DTM_SETFORMATW : UInt32 = 0x1032U // DTM_FIRST + 50

///|
const W32_GDT_VALID : UInt64 = 0UL

///|
const W32_DTN_DATETIMECHANGE : UInt32 = 0xFFFFFD09U // DTN_FIRST2 - 6

///|
const W32_CC_RGBINIT : UInt32 = 0x0001U

///|
const W32_CC_FULLOPEN : UInt32 = 0x0002U

///|
priv struct Win32SystemViewState {
  mut id : Int32
  mut hwnd : UInt64
  mut buddy : UInt64
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
  mut disabled : Bool
  mut applying : Bool
  mut checked : Bool
  mut controlled : Bool
  mut text : String
  mut title : String
  mut num : Double
  mut min : Double
  mut max : Double
  mut step : Double
  mut date_mode : String
}

///|
fn new_win32_system_view_state() -> Win32SystemViewState {
  {
    id: -1,
    hwnd: 0UL,
    buddy: 0UL,
    emit: None,
    disabled: false,
    applying: false,
    checked: false,
    controlled: false,
    text: "",
    title: "",
    num: 0.0,
    min: 0.0,
    max: 100.0,
    step: 1.0,
    date_mode: "date",
  }
}

///|
fn Win32SystemViewState::fire(
  self : Win32SystemViewState,
  ev : @UiHostCore.HostEvent,
) -> Unit {
  if self.applying || self.disabled {
    return
  }
  match self.emit {
    Some(f) => f(ev)
    None => ()
  }
}

///|
/// `EM_SETPASSWORDCHAR` wParam for `__secure`: U+25CF BLACK CIRCLE (the
/// `ES_PASSWORD` default) or `0` to show the text again.
fn win32_password_char(secure : Bool) -> UInt64 {
  if secure {
    0x25CFUL
  } else {
    0UL
  }
}

///|
/// `DTM_SETFORMATW` format string for a `date_picker` `dateMode`.
fn win32_date_format(mode : String) -> String {
  match mode {
    "time" => "HH':'mm"
    "datetime" => "yyyy'-'MM'-'dd HH':'mm"
    _ => "yyyy'-'MM'-'dd"
  }
}

///|
/// The 8 `SYSTEMTIME` words (UTC wall clock) for an epoch-ms value.
fn win32_systemtime_words(epoch_ms : Double) -> Array[Int32] {
  let (y, m, d, h, mi) = @UiHostCore.date_wire_fields(epoch_ms)
  [y, m, 0, d, h, mi, 0, 0]
}

///|
/// `COLORREF` (`0x00bbggrr`) to the `"#rrggbb"` `color_well` wire value.
fn win32_colorref_to_hex(c : UInt32) -> String {
  @UiHostCore.hex_color_from_channels(
    (c & 0xFFU).reinterpret_as_int(),
    ((c >> 8) & 0xFFU).reinterpret_as_int(),
    ((c >> 16) & 0xFFU).reinterpret_as_int(),
  )
}

///|
/// A `color_well` hex value to a `COLORREF`.
fn win32_hex_to_colorref(raw : String) -> UInt32? {
  match @UiHostCore.hex_color_channels(raw) {
    Some((r, g, b)) =>
      Some(
        r.reinterpret_as_uint() |
        (g.reinterpret_as_uint() << 8) |
        (b.reinterpret_as_uint() << 16),
      )
    None => None
  }
}

///|
fn win32_color_caption(hex : String) -> String {
  "\u{25A0} \{hex}"
}

///|
fn Win32Surface::register_system_node(
  self : Win32Surface,
  name : String,
  widget : Win32WidgetKind,
) -> Int32 {
  let id = self.next_id
  self.next_id = id + 1
  let node = new_win32_node(id, Custom(name), widget)
  self.nodes[id] = node
  self.register_hwnd(node.outer_hwnd(), id)
  self.apply_node_font(node)
  id
}

///|
fn Win32Surface::win32_system_view_spec(
  self : Win32Surface,
  handlers : Map[UInt64, (UInt32, UInt32, UInt64) -> Bool],
  build : (Win32SystemViewState) -> Unit,
  apply : (Win32SystemViewState, @UiHostCore.HostProp) -> Unit,
  measure : (Win32SystemViewState, Double?, Double?) -> (Double, Double),
  set_frame? : (Win32SystemViewState) -> Unit,
  run_command? : (Win32SystemViewState, String, @UiHostCore.HostPropValue) -> Result[
    @UiHostCore.HostPropValue,
    String,
  ],
  controlled_props~ : Array[String] = [],
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  ignore(self)
  let states : Map[Int32, Win32SystemViewState] = Map([])
  @UiHostCore.HostCustomViewSpec::make(
    create=fn() {
      let st = new_win32_system_view_state()
      build(st)
      states[st.id] = st
      st.id
    },
    attach=fn(id, emit) {
      match states.get(id) {
        Some(st) => st.emit = Some(emit)
        None => ()
      }
    },
    set_prop=fn(id, prop) {
      guard states.get(id) is Some(st) else { return }
      st.applying = true
      apply(st, prop)
      st.applying = false
    },
    measure_leaf=fn(id, aw, ah) {
      match states.get(id) {
        Some(st) => measure(st, aw, ah)
        None => (0.0, 0.0)
      }
    },
    set_frame=fn(id, _x, _y, _w, _h) {
      match (states.get(id), set_frame) {
        (Some(st), Some(f)) => f(st)
        _ => ()
      }
    },
    run_command?=run_command.map(fn(cmd_fn) {
      fn(id, name, arg) {
        match states.get(id) {
          Some(st) => cmd_fn(st, name, arg)
          None => Err("system_view: unknown view id \{id}")
        }
      }
    }),
    destroy=fn(id) {
      guard states.get(id) is Some(st) else { return }
      handlers.remove(st.hwnd)
      if st.buddy != 0UL {
        handlers.remove(st.buddy)
        win32_destroy_hwnd(st.buddy)
        st.buddy = 0UL
      }
      st.emit = None
      states.remove(id)
    },
    should_recycle=fn(_id) { false },
    controlled_props~,
  )
}

///|
fn Win32Surface::make_win32_text_area_spec(
  self : Win32Surface,
  handlers : Map[UInt64, (UInt32, UInt32, UInt64) -> Bool],
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.win32_system_view_spec(
    handlers,
    fn(st) {
      let ctrl : @Winuser.Control? = Some(
        self.window.add_edit(text="", multiline=true, on_change=fn(s) {
          match self.nodes.get(st.id) {
            // Host-side `Value` writes (`syncing`) are not user edits.
            Some(n) if n.syncing => st.text = s
            _ =>
              if s != st.text {
                st.text = s
                st.fire(Edit(s))
              }
          }
        }),
      ) catch {
        _ => None
      }
      let widget = match ctrl {
        Some(c) => {
          st.hwnd = c.hwnd()
          WTextField(c)
        }
        None => WPanel(0UL)
      }
      // `WTextField` gives the node the host's `Value` / `Placeholder` /
      // `Disabled` / font handling; this spec only owns the event shape.
      st.id = self.register_system_node("text_area", widget)
    },
    fn(st, prop) {
      match prop {
        Value(s) => st.text = s
        Disabled(b) => st.disabled = b
        _ => ()
      }
    },
    fn(_st, aw, ah) {
      let w = match aw {
        Some(v) if v > 0.0 => v.min(240.0).max(120.0)
        _ => 240.0
      }
      let h = match ah {
        Some(v) if v > 0.0 => v.min(96.0).max(60.0)
        _ => 96.0
      }
      (w, h)
    },
  )
}

///|
fn Win32Surface::make_win32_radio_spec(
  self : Win32Surface,
  handlers : Map[UInt64, (UInt32, UInt32, UInt64) -> Bool],
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.win32_system_view_spec(
    handlers,
    fn(st) {
      let cmd_id = self.alloc_cmd_id()
      let h = win32_create_child_hwnd(
        0U,
        "BUTTON",
        "",
        @Winuser.WS_CHILD |
        @Winuser.WS_VISIBLE |
        @Winuser.WS_TABSTOP |
        W32_BS_RADIOBUTTON,
        0,
        0,
        120,
        24,
        self.window.hwnd(),
        cmd_id,
      )
      st.hwnd = h
      st.id = self.register_system_node("radio", WSystem(h, cmd_id))
      handlers[h] = fn(msg, code, _lp) {
        if msg == @Winuser.WM_COMMAND &&
          code.reinterpret_as_int() == W32_BN_CLICKED {
          st.fire(Press)
          true
        } else {
          false
        }
      }
    },
    fn(st, prop) {
      match prop {
        Title(t) => {
          st.title = t
          @Winuser.set_window_text(st.hwnd, t) catch {
            _ => ()
          }
        }
        Checked(b) =>
          ignore(
            win32_send_msg(
              st.hwnd,
              W32_BM_SETCHECK,
              if b {
                W32_BST_CHECKED
              } else {
                W32_BST_UNCHECKED
              },
              0L,
            ),
          )
        Disabled(b) => st.disabled = b
        _ => ()
      }
    },
    fn(st, _aw, _ah) {
      let (tw, th) = self.measure_text_gdi_or_fallback(
        st.title,
        13.0,
        Regular,
        None,
        false,
      )
      (tw + 22.0, th.max(20.0))
    },
  )
}

///|
/// Push `num` / `min` / `max` / `step` into the up-down range and the buddy.
fn sync_win32_stepper(st : Win32SystemViewState) -> Unit {
  let hi = @UiHostCore.stepper_max_index(st.min, st.max, st.step)
  let pos = @UiHostCore.stepper_index_of(st.num, st.min, st.max, st.step)
  ignore(win32_send_msg(st.buddy, W32_UDM_SETRANGE32, 0UL, hi.to_int64()))
  ignore(win32_send_msg(st.buddy, W32_UDM_SETPOS32, 0UL, pos.to_int64()))
  @Winuser.set_window_text(st.hwnd, @UiHostCore.format_stepper_wire(st.num)) catch {
    _ => ()
  }
}

///|
fn commit_win32_stepper(st : Win32SystemViewState, v : Double) -> Unit {
  let prev = st.applying
  st.applying = true
  let changed = v != st.num
  st.num = v
  sync_win32_stepper(st)
  st.applying = prev
  if changed {
    st.fire(ChangeNum(v))
  }
}

///|
fn Win32Surface::make_win32_stepper_spec(
  self : Win32Surface,
  handlers : Map[UInt64, (UInt32, UInt32, UInt64) -> Bool],
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.win32_system_view_spec(
    handlers,
    fn(st) {
      let root = self.window.hwnd()
      let cmd_id = self.alloc_cmd_id()
      // The node's HWND is the buddy EDIT; the up-down rides on its right
      // edge (re-aligned by `UDM_SETBUDDY` after every frame).
      let edit_h = win32_create_child_hwnd(
        0U,
        "EDIT",
        "0",
        @Winuser.WS_CHILD |
        @Winuser.WS_VISIBLE |
        @Winuser.WS_TABSTOP |
        @Winuser.WS_BORDER |
        W32_ES_AUTOHSCROLL,
        0,
        0,
        96,
        24,
        root,
        cmd_id,
      )
      let ud = win32_create_child_hwnd(
        0U,
        "msctls_updown32",
        "",
        @Winuser.WS_CHILD |
        @Winuser.WS_VISIBLE |
        W32_UDS_ALIGNRIGHT |
        W32_UDS_ARROWKEYS |
        W32_UDS_NOTHOUSANDS,
        0,
        0,
        0,
        0,
        root,
        0,
      )
      st.hwnd = edit_h
      st.buddy = ud
      ignore(win32_send_msg(ud, W32_UDM_SETBUDDY, edit_h, 0L))
      st.id = self.register_system_node("stepper", WSystem(edit_h, cmd_id))
      sync_win32_stepper(st)
      // Up-down positions are integers: position `i` is `min + i * step`.
      handlers[ud] = fn(msg, _code, _lp) {
        if msg != @Winuser.WM_VSCROLL || st.applying {
          return false
        }
        let pos = win32_send_msg(ud, W32_UDM_GETPOS32, 0UL, 0L).to_int()
        commit_win32_stepper(
          st,
          @UiHostCore.stepper_value_at(pos, st.min, st.max, st.step),
        )
        true
      }
      // Typed values commit when the buddy loses focus (snapped and clamped).
      handlers[edit_h] = fn(msg, code, _lp) {
        if msg != @Winuser.WM_COMMAND ||
          code.reinterpret_as_int() != W32_EN_KILLFOCUS ||
          st.applying {
          return false
        }
        let typed = @Winuser.window_text(edit_h)
        let v = @string.parse_double(typed.trim()) catch { _ => st.num }
        let pos = @UiHostCore.stepper_index_of(v, st.min, st.max, st.step)
        commit_win32_stepper(
          st,
          @UiHostCore.stepper_value_at(pos, st.min, st.max, st.step),
        )
        true
      }
    },
    fn(st, prop) {
      match prop {
        NumValue(v) => {
          st.num = v
          sync_win32_stepper(st)
        }
        Min(v) => {
          st.min = v
          sync_win32_stepper(st)
        }
        Max(v) => {
          st.max = v
          sync_win32_stepper(st)
        }
        Step(v) =>
          if v > 0.0 {
            st.step = v
            sync_win32_stepper(st)
          }
        Disabled(b) => {
          st.disabled = b
          win32_enable_hwnd(st.buddy, !b)
        }
        _ => ()
      }
    },
    fn(_st, _aw, _ah) { (96.0, 24.0) },
    set_frame=fn(st) {
      // Follow the buddy into its container, then re-align the arrows.
      match self.nodes.get(st.id) {
        Some(node) =>
          match node.parent_id {
            Some(pid) =>
              match self.nodes.get(pid) {
                Some(parent) if parent.container_hwnd() != 0UL =>
                  win32_set_parent_hwnd(st.buddy, parent.container_hwnd())
                _ => ()
              }
            None => ()
          }
        None => ()
      }
      ignore(win32_send_msg(st.buddy, W32_UDM_SETBUDDY, st.hwnd, 0L))
    },
  )
}

///|
fn set_win32_date_format(h : UInt64, mode : String) -> Unit {
  @Win32Runtime.with_wide_cstr(win32_date_format(mode), fn(ptr) {
    ignore(
      win32_send_msg(h, W32_DTM_SETFORMATW, 0UL, ptr.reinterpret_as_int64()),
    )
  })
}

///|
fn set_win32_date_value(h : UInt64, epoch_ms : Double) -> Unit {
  let buf : FixedArray[Byte] = FixedArray::make(16, b'\x00')
  for i, w in win32_systemtime_words(epoch_ms) {
    @Win32Runtime.write_u16_le(buf, i * 2, w.to_uint16())
  }
  ignore(
    win32_send_msg(
      h,
      W32_DTM_SETSYSTEMTIME,
      W32_GDT_VALID,
      @Win32Runtime.fixed_bytes_ptr(buf).reinterpret_as_int64(),
    ),
  )
}

///|
fn Win32Surface::make_win32_date_picker_spec(
  self : Win32Surface,
  handlers : Map[UInt64, (UInt32, UInt32, UInt64) -> Bool],
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.win32_system_view_spec(
    handlers,
    fn(st) {
      let cmd_id = self.alloc_cmd_id()
      let h = win32_create_child_hwnd(
        0U,
        "SysDateTimePick32",
        "",
        @Winuser.WS_CHILD |
        @Winuser.WS_VISIBLE |
        @Winuser.WS_TABSTOP |
        W32_DTS_SHORTDATEFORMAT,
        0,
        0,
        120,
        24,
        self.window.hwnd(),
        cmd_id,
      )
      st.hwnd = h
      st.id = self.register_system_node("date_picker", WSystem(h, cmd_id))
      set_win32_date_format(h, st.date_mode)
      set_win32_date_value(h, st.num)
      // `NMDATETIMECHANGE` (x64): NMHDR (24 bytes), DWORD dwFlags @24,
      // SYSTEMTIME st @28 (UTC wall clock, like Dom and the fallback).
      handlers[h] = fn(msg, code, lp) {
        if msg != W32_WM_NOTIFY || code != W32_DTN_DATETIMECHANGE || st.applying {
          return false
        }
        let word = fn(off : Int32) {
          @Win32Runtime.ptr_read_u16(@Win32Runtime.ptr_offset(lp, off)).to_int()
        }
        if @Win32Runtime.ptr_read_u32(@Win32Runtime.ptr_offset(lp, 24)) == 0U {
          match
            @UiHostCore.date_from_wire_fields(
              word(28),
              word(30),
              word(34),
              word(36),
              word(38),
            ) {
            Some(ms) if ms != st.num => {
              st.num = ms
              st.fire(ChangeNum(ms))
            }
            _ => ()
          }
        }
        true
      }
    },
    fn(st, prop) {
      match prop {
        NumValue(ms) => {
          st.num = ms
          set_win32_date_value(st.hwnd, ms)
        }
        CustomProp("dateMode", Str(m)) => {
          st.date_mode = m
          set_win32_date_format(st.hwnd, m)
        }
        CustomProp("dateModeCode", Num(code)) => {
          st.date_mode = @UiHostCore.date_mode_from_code(code)
          set_win32_date_format(st.hwnd, st.date_mode)
        }
        Disabled(b) => st.disabled = b
        _ => ()
      }
    },
    fn(st, _aw, _ah) {
      match st.date_mode {
        "time" => (80.0, 24.0)
        "datetime" => (160.0, 24.0)
        _ => (120.0, 24.0)
      }
    },
  )
}

///|
/// Run the modal `ChooseColorW` dialog seeded with `hex`; returns the chosen
/// color, or `None` when cancelled.
fn Win32Surface::choose_win32_color(
  self : Win32Surface,
  hex : String,
) -> String? {
  let cust : FixedArray[Byte] = FixedArray::make(64, b'\x00')
  let cc : FixedArray[Byte] = FixedArray::make(
    @Commdlg.SIZEOF_CHOOSECOLORW,
    b'\x00',
  )
  @Win32Runtime.write_u32_le(
    cc,
    @Commdlg.OFF_CHOOSECOLORW_lStructSize,
    @Commdlg.SIZEOF_CHOOSECOLORW.reinterpret_as_uint(),
  )
  @Win32Runtime.write_u64_le(
    cc,
    @Commdlg.OFF_CHOOSECOLORW_hwndOwner,
    self.window.hwnd(),
  )
  @Win32Runtime.write_u32_le(
    cc,
    @Commdlg.OFF_CHOOSECOLORW_rgbResult,
    win32_hex_to_colorref(hex).unwrap_or(0U),
  )
  @Win32Runtime.write_u64_le(
    cc,
    @Commdlg.OFF_CHOOSECOLORW_lpCustColors,
    @Win32Runtime.fixed_bytes_ptr(cust),
  )
  @Win32Runtime.write_u32_le(
    cc,
    @Commdlg.OFF_CHOOSECOLORW_Flags,
    W32_CC_RGBINIT | W32_CC_FULLOPEN,
  )
  let bytes = Bytes::from_array(cc)
  let picked = match @Commdlg.try_choose_color_w(bytes) {
    Ok(_) =>
      Some(
        win32_colorref_to_hex(
          @Win32Runtime.read_u32_le(bytes, @Commdlg.OFF_CHOOSECOLORW_rgbResult),
        ),
      )
    Err(_) => None
  }
  ignore(cust)
  picked
}

///|
fn Win32Surface::make_win32_color_well_spec(
  self : Win32Surface,
  handlers : Map[UInt64, (UInt32, UInt32, UInt64) -> Bool],
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.win32_system_view_spec(
    handlers,
    fn(st) {
      st.text = "#000000"
      let cmd_id = self.alloc_cmd_id()
      let h = win32_create_child_hwnd(
        0U,
        "BUTTON",
        win32_color_caption(st.text),
        @Winuser.WS_CHILD |
        @Winuser.WS_VISIBLE |
        @Winuser.WS_TABSTOP |
        W32_BS_PUSHBUTTON,
        0,
        0,
        110,
        24,
        self.window.hwnd(),
        cmd_id,
      )
      st.hwnd = h
      st.id = self.register_system_node("color_well", WSystem(h, cmd_id))
      handlers[h] = fn(msg, code, _lp) {
        if msg != @Winuser.WM_COMMAND ||
          code.reinterpret_as_int() != W32_BN_CLICKED {
          return false
        }
        if !st.disabled {
          match self.choose_win32_color(st.text) {
            Some(hex) if hex != st.text => {
              st.text = hex
              @Winuser.set_window_text(h, win32_color_caption(hex)) catch {
                _ => ()
              }
              st.fire(ChangeStr(hex))
            }
            _ => ()
          }
        }
        true
      }
    },
    fn(st, prop) {
      match prop {
        Value(raw) =>
          match @UiHostCore.normalize_hex_color(raw) {
            Some(hex) => {
              st.text = hex
              @Winuser.set_window_text(st.hwnd, win32_color_caption(hex)) catch {
                _ => ()
              }
            }
            None => ()
          }
        Disabled(b) => st.disabled = b
        _ => ()
      }
    },
    fn(_st, _aw, _ah) { (110.0, 24.0) },
  )
}

///|
fn Win32Surface::make_win32_switch_spec(
  self : Win32Surface,
  handlers : Map[UInt64, (UInt32, UInt32, UInt64) -> Bool],
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  let set_check = fn(st : Win32SystemViewState, b : Bool) {
    st.checked = b
    ignore(
      win32_send_msg(
        st.hwnd,
        W32_BM_SETCHECK,
        if b {
          W32_BST_CHECKED
        } else {
          W32_BST_UNCHECKED
        },
        0L,
      ),
    )
  }
  self.win32_system_view_spec(
    handlers,
    fn(st) {
      let cmd_id = self.alloc_cmd_id()
      let h = win32_create_child_hwnd(
        0U,
        "BUTTON",
        "",
        @Winuser.WS_CHILD |
        @Winuser.WS_VISIBLE |
        @Winuser.WS_TABSTOP |
        W32_BS_CHECKBOX,
        0,
        0,
        80,
        24,
        self.window.hwnd(),
        cmd_id,
      )
      st.hwnd = h
      st.id = self.register_system_node("switch", WSystem(h, cmd_id))
      handlers[h] = fn(msg, code, _lp) {
        if msg == @Winuser.WM_COMMAND &&
          code.reinterpret_as_int() == W32_BN_CLICKED {
          if st.disabled {
            return true
          }
          let next = !st.checked
          if !st.controlled {
            set_check(st, next)
          }
          st.fire(ChangeBool(next))
          true
        } else {
          false
        }
      }
    },
    fn(st, prop) {
      match prop {
        Title(t) => {
          st.title = t
          @Winuser.set_window_text(st.hwnd, t) catch {
            _ => ()
          }
        }
        Checked(b) => {
          st.controlled = true
          set_check(st, b)
        }
        Disabled(b) => {
          st.disabled = b
          win32_enable_hwnd(st.hwnd, !b)
        }
        _ => ()
      }
    },
    fn(st, _aw, _ah) {
      let (tw, th) = self.measure_text_gdi_or_fallback(
        st.title,
        13.0,
        Regular,
        None,
        false,
      )
      if st.title.is_empty() {
        (44.0, 24.0)
      } else {
        (tw + 26.0, th.max(24.0))
      }
    },
    run_command=fn(st, name, arg) {
      match name {
        "get_checked" => Ok(Bool(st.checked))
        "set_checked" => {
          let b = match arg {
            Bool(v) => v
            _ => return Err("switch: set_checked expects a Bool argument")
          }
          if st.disabled {
            return Ok(Bool(st.checked))
          }
          if !st.controlled {
            set_check(st, b)
          }
          st.fire(ChangeBool(b))
          Ok(Bool(st.checked))
        }
        _ => Err("switch: unknown command \{name}")
      }
    },
    controlled_props=["checked"],
  )
}

///|
/// Register the Win32-native system extended views on `self` (called by
/// `Win32Surface::new` after the window hooks). Names already defined are
/// left untouched, so a host `define_view` (before or after) always wins.
/// `glass_view` is left to the portable `UiHostSession` fallback.
///
/// Control notifications are routed by source HWND: `WM_COMMAND` and
/// `WM_VSCROLL` carry it in `lParam`, `WM_NOTIFY` in `NMHDR.hwndFrom`.
fn Win32Surface::register_system_views(self : Win32Surface) -> Unit {
  // Per-HWND notification handlers: `(msg, notify_code, lparam) -> handled`.
  ignore(
    @Commctrl.init_common_controls(
      @Commctrl.ICC_DATE_CLASSES | @Commctrl.ICC_UPDOWN_CLASS,
    ),
  )
  let handlers : Map[UInt64, (UInt32, UInt32, UInt64) -> Bool] = Map([])
  let dispatch = fn(msg : UInt32, code : UInt32, src : UInt64, lp : UInt64) {
    match handlers.get(src) {
      Some(h) => if h(msg, code, lp) { Some(0L) } else { None }
      None => None
    }
  }
  self.subs.push(
    self.window.on_message(@Winuser.WM_COMMAND, fn(wp, lp) {
      dispatch(@Winuser.WM_COMMAND, ((wp >> 16) & 0xFFFFUL).to_uint(), lp, lp)
    }),
  )
  self.subs.push(
    self.window.on_message(@Winuser.WM_VSCROLL, fn(wp, lp) {
      dispatch(@Winuser.WM_VSCROLL, (wp & 0xFFFFUL).to_uint(), lp, lp)
    }),
  )
  self.subs.push(
    self.window.on_message(W32_WM_NOTIFY, fn(_wp, lp) {
      if lp == 0UL {
        return None
      }
      let src = @Win32Runtime.ptr_read_u64(lp)
      let code = @Win32Runtime.ptr_read_u32(@Win32Runtime.ptr_offset(lp, 16))
      dispatch(W32_WM_NOTIFY, code, src, lp)
    }),
  )
  let specs : Array[(String, () -> @UiHostCore.HostCustomViewSpec[Int32])] = [
    ("text_area", fn() { self.make_win32_text_area_spec(handlers) }),
    ("radio", fn() { self.make_win32_radio_spec(handlers) }),
    ("stepper", fn() { self.make_win32_stepper_spec(handlers) }),
    ("date_picker", fn() { self.make_win32_date_picker_spec(handlers) }),
    ("color_well", fn() { self.make_win32_color_well_spec(handlers) }),
    ("switch", fn() { self.make_win32_switch_spec(handlers) }),
    // No Win32 2D canvas renderer yet: a sized "unavailable" label.
    (
      @UiCanvas.CANVAS_VIEW_NAME,
      fn() {
        @UiCanvas.canvas_placeholder_spec(
          backend="win32",
          label="Canvas unavailable on Win32",
          create_label=fn(text) {
            let id = self.create_node(Label)
            self.set_prop(id, Text(text))
            id
          },
          destroy_node=fn(id) { self.destroy_node(id) },
        )
      },
    ),
  ]
  for entry in specs {
    if !self.custom_views.contains(entry.0) {
      self.custom_views[entry.0] = (entry.1)()
    }
  }
}
