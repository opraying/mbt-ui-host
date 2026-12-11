// ---------------------------------------------------------------------------
// Widget & Node state
// ---------------------------------------------------------------------------

///|
priv enum Win32WidgetKind {
  WRoot(UInt64)
  WPanel(UInt64)
  WScroll(UInt64)
  WDivider(UInt64)
  WPopover(@Winuser.Control, UInt64)
  WLabel(@Winuser.Control)
  WParagraph(@Winuser.Control)
  WIcon(@Winuser.Control)
  WImage(UInt64)
  WButton(@Winuser.Control)
  WRowButton(UInt64, Int32)
  WCheckbox(UInt64, Int32)
  WSwitch(UInt64, Int32)
  WSegmented(UInt64, Array[(String, @Winuser.Control)])
  WMenuButton(@Winuser.Control)
  WTextField(@Winuser.Control)
  WSearchField(@Winuser.Control)
  WSlider(UInt64)
  WProgress(UInt64)
  WRefresh(UInt64)
  WCustom(String, Int32)
  /// A control owned by a system extended view spec
  /// (`win32_system_views.mbt`): HWND and command id.
  WSystem(UInt64, Int32)
}

///|
priv struct Win32Node {
  id : Int32
  kind : @UiHostCore.NativeKind
  widget : Win32WidgetKind
  mut parent_id : Int32?
  children : Array[Int32]
  mut listener : ((@UiHostCore.HostEvent) -> Unit)?
  mut syncing : Bool
  mut disposed : Bool
  // Layout frame (dp) & animation transforms (dp)
  mut frame_x : Double
  mut frame_y : Double
  mut frame_w : Double
  mut frame_h : Double
  mut translate_x : Double
  mut translate_y : Double
  mut scale_x : Double
  mut scale_y : Double
  mut opacity : Double
  mut leaf_pad_w : Double
  mut leaf_pad_h : Double
  // Scroll container state (dp)
  mut scroll_x : Double
  mut scroll_y : Double
  mut content_w : Double
  mut content_h : Double
  mut scroll_horizontal : Bool
  mut scroll_vertical : Bool
  // Typography & visual styling
  mut text : String
  mut title : String
  mut symbol : String
  mut placeholder : String
  mut selected : String
  mut checked : Bool
  mut disabled : Bool
  mut variant : String
  mut text_role : @UiHostCore.TextRole
  mut font_size : Double
  mut font_weight : @UiHostCore.FontWeight
  mut color : @UiHostCore.ColorToken
  mut surface : @UiHostCore.SurfaceToken
  mut pressed_surface : @UiHostCore.SurfaceToken
  mut hover_surface : @UiHostCore.SurfaceToken
  mut pressed_opacity : Double
  mut border : Bool
  mut corner_radius : Double
  mut clips_to_bounds : Bool
  mut chrome_mode : @FabricStyle.ChromeMode
  mut hidden : Bool
  mut visual_bg : @TailwindTokens.RgbaColor?
  mut visual_text_color : @TailwindTokens.RgbaColor?
  mut visual_tint_color : @TailwindTokens.RgbaColor?
  mut wrap : @UiHostCore.WrapMode
  mut selectable : Bool
  mut vertical : Bool
  // Numeric controls
  mut min_val : Double
  mut max_val : Double
  mut step_val : Double
  mut num_val : Double
  mut indeterminate : Bool
  // Menu / Segmented items
  mut items : Array[(String, String)]
  // Popover state
  mut popover_open : Bool
  mut popover_w : Double
  mut popover_h : Double
  mut anchor_w : Double
  // Image state
  mut image_dims : (Int32, Int32)?
  mut image_dc : @Wingdi.MemoryDC?
  // Gesture / Hover state
  mut pan_enabled : Bool
  mut pan_threshold : Double
  mut pan_axis : @UiHostCore.PanAxis
  mut pan_capture : Bool
  mut pan_cancelable : Bool
  mut pan_recognizer : @UiHostCore.PanRecognizer?
  mut hover_enabled : Bool
  mut hovered : Bool
  mut pressed : Bool
  mut tracked_states : UInt32
  // Testing metadata
  mut testid : String
  mut tooltip : String
}

///|
fn Win32Node::outer_hwnd(self : Win32Node) -> UInt64 {
  match self.widget {
    WRoot(h) => h
    WPanel(h) => h
    WScroll(h) => h
    WDivider(h) => h
    WPopover(btn, _) => btn.hwnd()
    WLabel(c) => c.hwnd()
    WParagraph(c) => c.hwnd()
    WIcon(c) => c.hwnd()
    WImage(h) => h
    WButton(c) => c.hwnd()
    WRowButton(h, _) => h
    WCheckbox(h, _) => h
    WSwitch(h, _) => h
    WSegmented(h, _) => h
    WMenuButton(c) => c.hwnd()
    WTextField(c) => c.hwnd()
    WSearchField(c) => c.hwnd()
    WSlider(h) => h
    WProgress(h) => h
    WRefresh(h) => h
    WCustom(_, _) => 0UL
    WSystem(h, _) => h
  }
}

///|
fn Win32Node::container_hwnd(self : Win32Node) -> UInt64 {
  match self.widget {
    WPopover(_, pop_hwnd) => pop_hwnd
    _ => self.outer_hwnd()
  }
}

///|
fn Win32Node::emit(self : Win32Node, ev : @UiHostCore.HostEvent) -> Unit {
  if self.disposed || self.syncing {
    return
  }
  match self.listener {
    Some(cb) => cb(ev)
    None => ()
  }
}

///|
fn new_win32_node(
  id : Int32,
  kind : @UiHostCore.NativeKind,
  widget : Win32WidgetKind,
) -> Win32Node {
  {
    id,
    kind,
    widget,
    parent_id: None,
    children: [],
    listener: None,
    syncing: false,
    disposed: false,
    frame_x: 0.0,
    frame_y: 0.0,
    frame_w: 0.0,
    frame_h: 0.0,
    translate_x: 0.0,
    translate_y: 0.0,
    scale_x: 1.0,
    scale_y: 1.0,
    opacity: 1.0,
    leaf_pad_w: 0.0,
    leaf_pad_h: 0.0,
    scroll_x: 0.0,
    scroll_y: 0.0,
    content_w: 0.0,
    content_h: 0.0,
    scroll_horizontal: false,
    scroll_vertical: true,
    text: "",
    title: "",
    symbol: "",
    placeholder: "",
    selected: "",
    checked: false,
    disabled: false,
    variant: "",
    text_role: Body,
    font_size: 13.0,
    font_weight: Regular,
    color: Primary,
    surface: None,
    pressed_surface: None,
    hover_surface: None,
    pressed_opacity: 1.0,
    border: false,
    corner_radius: 0.0,
    clips_to_bounds: kind == Scroll,
    chrome_mode: Styled,
    hidden: false,
    visual_bg: None,
    visual_text_color: None,
    visual_tint_color: None,
    wrap: NoWrap,
    selectable: false,
    vertical: false,
    min_val: 0.0,
    max_val: 1.0,
    step_val: 0.0,
    num_val: 0.0,
    indeterminate: false,
    items: [],
    popover_open: false,
    popover_w: 280.0,
    popover_h: 200.0,
    anchor_w: 0.0,
    image_dims: None,
    image_dc: None,
    pan_enabled: false,
    pan_threshold: 6.0,
    pan_axis: Any,
    pan_capture: false,
    pan_cancelable: true,
    pan_recognizer: None,
    hover_enabled: false,
    hovered: false,
    pressed: false,
    tracked_states: 0U,
    testid: "",
    tooltip: "",
  }
}

///|
fn clamp_double(v : Double, lo : Double, hi : Double) -> Double {
  if v < lo {
    lo
  } else if v > hi {
    hi
  } else {
    v
  }
}

///|
fn format_button_caption(title : String, symbol : String) -> String {
  let glyph = sf_symbol_to_unicode_fallback(symbol)
  if !glyph.is_empty() && !title.is_empty() {
    "\{glyph} \{title}"
  } else if !glyph.is_empty() {
    glyph
  } else {
    title
  }
}
