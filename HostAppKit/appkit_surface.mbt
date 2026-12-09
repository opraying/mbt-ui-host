///|
/// Pure-MoonBit macOS AppKit host driver (`AppKitSurface`) implementing
/// `UiNativeReconciler.HostOps[Int32]` with pure frame-driven `opraying/taffy`
/// positioning (`engine_layout = true`) across all 22 `NativeKind`s and 49
/// `NativeProp`s, plus E2E inspection helpers and TCC-free Retina PNG capture.

///|
priv struct AppKitRichRun {
  text : String
  font : @AppKit.NSFont
  color : @AppKit.NSColor?
  bg_color : @AppKit.NSColor?
  decoration : Int32
  letter_spacing : Double
  text_transform : Int32
}

///|
priv struct AppKitNode {
  id : Int32
  kind : @UiHostCore.NativeKind
  view : @AppKit.NSView
  content_view : @AppKit.NSView
  mut scroll_view : @AppKit.NSScrollView?
  mut clip_view : @AppKit.NSClipView?
  mut field : @AppKit.NSTextField?
  mut button : @AppKit.NSButton?
  mut switch_ : @AppKit.NSSwitch?
  mut image_view : @AppKit.NSImageView?
  mut segmented : @AppKit.NSSegmentedControl?
  mut slider : @AppKit.NSSlider?
  mut progress : @AppKit.NSProgressIndicator?
  mut popover : @AppKit.NSPopover?
  mut backdrop_view : @AppKit.NSView?
  mut border_box : @AppKit.NSBox?
  mut surface_token : @UiHostCore.SurfaceToken
  mut corner_radius : Double
  mut corner_curve : @TailwindTokens.CornerCurve
  mut has_border : Bool
  mut insets : @UiHostCore.Insets
  mut wrap_mode : @UiHostCore.WrapMode
  mut popover_width : Double
  mut popover_height : Double
  mut want_open : Bool
  mut items : Array[(String, String)]
  mut selected_id : String
  mut text_role : @UiHostCore.TextRole
  mut font_size : Double
  mut font_weight : @UiHostCore.FontWeight?
  mut color : @UiHostCore.ColorToken
  mut button_variant : String
  mut button_title : String
  mut button_symbol : String
  mut last_text_value : String
  mut slider_min : Double
  mut slider_max : Double
  mut slider_step : Double
  mut last_frame : @Taffy.Rect
  mut disabled : Bool
  mut opacity : Double
  mut translate_x : Double
  mut translate_y : Double
  mut scale_x : Double
  mut scale_y : Double
  mut rotate_deg : Double
  mut clips_to_bounds : Bool
  mut image_fit : @UiHostCore.ImageFit
  mut loaded_image : @AppKit.NSImage?
  mut cover_layer : @QuartzCore.CALayer?
  mut border_sides_spec : @TailwindTokens.BorderSides?
  mut border_layers : FixedArray[@QuartzCore.CALayer?]?
  mut shadows_spec : Array[@TailwindTokens.BoxShadowSpec]
  mut inset_shadow_layer : @QuartzCore.CALayer?
  mut outer_shadow_layer : @QuartzCore.CALayer?
  mut outline_spec : @TailwindTokens.OutlineSpec?
  mut outline_layer : @QuartzCore.CAShapeLayer?
  mut border_dash_layer : @QuartzCore.CAShapeLayer?
  mut gradient_spec : @TailwindTokens.GradientSpec?
  mut gradient_layer : @QuartzCore.CAGradientLayer?
  mut paint_spec : @FabricStyle.BackgroundPaint?
  mut paint_layers : Array[@QuartzCore.CALayer]
  mut paint_tiled : Bool
  mut paint_scroll_sub : @Objc2Runtime.Subscription?
  mut hit_passthrough : Bool
  mut has_backdrop_blur : Bool
  /// `(blur px, saturate)` the current `backdrop_view` was built with.
  mut backdrop_amounts : (Double, Double)
  mut image_intrinsic_w : Double
  mut image_intrinsic_h : Double
  mut parent_id : Int32
  children : Array[Int32]
  mut testid : String
  props : Map[String, @UiHostCore.HostProp]
  mut listener : ((@UiHostCore.HostEvent) -> Unit)?
  applying : Ref[Bool]
  subs : Array[@Objc2Runtime.Subscription]
  field_subs : Array[@Objc2Runtime.Subscription]
  menu_subs : Array[@Objc2Runtime.Subscription]
  mut popover_prev_responder : @AppKit.NSResponder?
  mut popover_prev_focused_node : Int32?
  mut secure_field : Bool
  mut hover_enabled : Bool
  mut tracked_states : UInt32
  mut hover_sub : @Objc2Runtime.Subscription?
  mut visuals_applied : Bool
  /// CSS typography resolved from `FabricStyle.TextVisuals` (`0.0` / `0` = unset).
  mut text_line_height : Double
  mut text_letter_spacing : Double
  mut text_max_lines : Int32
  mut text_decoration : Int32
  /// CSS `text-transform`: `0` none, `1` uppercase, `2` lowercase, `3` capitalize.
  mut text_transform : Int32
  /// CSS `text-shadow` layers (first on top). Layer 0 is an `NSShadow` text
  /// attribute, layer 1 the label layer's own `CALayer` shadow; more are dropped.
  mut text_shadows : Array[@FabricStyle.TextShadow]
  mut label_layer_shadow : Bool
  /// Line-box height actually applied by `sync_label_text` (`0.0` = natural font metrics).
  mut text_eff_line_height : Double
  mut placeholder_text : String
  mut placeholder_color : @TailwindTokens.RgbaColor?
  /// `Label` / `Paragraph` state. The node's own view draws the text (display-only
  /// `NSView::static_text`); `field` is only set for a selectable label.
  mut label_text : String
  /// Displayed copy of `label_text` after `text-transform`.
  mut label_shown : String
  mut label_font : @AppKit.NSFont?
  mut label_color : @AppKit.NSColor?
  mut label_align : @AppKit.NSTextAlignment
  mut label_attr : @Foundation.NSAttributedString?
  mut label_dirty : Bool
  /// Memoized `(constraint, width, height)` measurements of `label_attr`.
  label_measures : Array[(Double, Double, Double)]
  rich_runs : Array[AppKitRichRun]
  mut rich_raw : String
}

///|
#derive(Eq, Hash)
priv struct AppKitFontKey {
  size_bits : Int64
  weight : Int32
  family : String
  italic : Bool
}

///|
/// Live macOS AppKit host surface driving an `NSWindow` for `opraying/ui-native`.
pub struct AppKitSurface {
  priv window : @AppKit.NSWindow?
  priv headless_width : Double
  priv headless_height : Double
  priv root_view : @AppKit.NSView
  priv nodes : Map[Int32, AppKitNode]
  priv by_testid : Map[String, Int32]
  priv next_node_id : Ref[Int32]
  priv mut window_title : String
  priv mut last_clipboard : String
  priv mut last_shared : String
  priv mut last_announcement : String
  priv mut vibrate_count : Int32
  priv mut focused_node : Int32?
  priv mut flush_cb : (() -> Unit)?
  priv mut flush_waker : @Objc2Runtime.MainLoopWaker?
  priv mut frame_cb : ((Double) -> Unit)?
  priv mut frame_sub : @Objc2Runtime.Subscription?
  priv mut occluded : Bool
  priv font_cache : Map[AppKitFontKey, @AppKit.NSFont]
  priv custom_views : Map[String, @UiHostCore.HostCustomViewSpec[Int32]]
  priv mut motion_ops : @UiHostCore.HostMotionOps[Int32]?
  priv mut share_handler : ((String) -> Bool)?
  priv mut device_hub : @UiHostCore.HostDeviceHub?
  priv window_subs : Array[@Objc2Runtime.Subscription]
  priv pending_attaches : Array[(Int32, Int32)]
  priv pending_scrolls : Array[(Int32, Double, Double)]
  priv pending_reveals : Array[(Int32, Double)]
  priv mut closed : Bool
}

///|
fn make_base_node(
  id : Int32,
  kind : @UiHostCore.NativeKind,
  view : @AppKit.NSView,
  content_view? : @AppKit.NSView,
) -> AppKitNode {
  {
    id,
    kind,
    view,
    content_view: content_view.unwrap_or(view),
    scroll_view: None,
    clip_view: None,
    field: None,
    button: None,
    switch_: None,
    image_view: None,
    segmented: None,
    slider: None,
    progress: None,
    popover: None,
    backdrop_view: None,
    border_box: None,
    surface_token: None,
    corner_radius: 0.0,
    corner_curve: Circular,
    has_border: false,
    insets: @UiHostCore.Insets::zero(),
    wrap_mode: NoWrap,
    popover_width: 290.0,
    popover_height: 200.0,
    want_open: false,
    items: [],
    selected_id: "",
    text_role: Body,
    font_size: 0.0,
    font_weight: None,
    color: Primary,
    button_variant: "",
    button_title: "",
    button_symbol: "",
    last_text_value: "",
    slider_min: 0.0,
    slider_max: 1.0,
    slider_step: 0.0,
    last_frame: @Taffy.Rect::new(x=0.0, y=0.0, w=0.0, h=0.0),
    disabled: false,
    opacity: 1.0,
    translate_x: 0.0,
    translate_y: 0.0,
    scale_x: 1.0,
    scale_y: 1.0,
    rotate_deg: 0.0,
    clips_to_bounds: false,
    image_fit: Contain,
    loaded_image: None,
    cover_layer: None,
    border_sides_spec: None,
    border_layers: None,
    shadows_spec: [],
    inset_shadow_layer: None,
    outer_shadow_layer: None,
    outline_spec: None,
    outline_layer: None,
    border_dash_layer: None,
    gradient_spec: None,
    gradient_layer: None,
    paint_spec: None,
    paint_layers: [],
    paint_tiled: false,
    paint_scroll_sub: None,
    hit_passthrough: false,
    has_backdrop_blur: false,
    backdrop_amounts: (0.0, 1.0),
    image_intrinsic_w: 0.0,
    image_intrinsic_h: 0.0,
    parent_id: -1,
    children: [],
    testid: "",
    props: Map([]),
    listener: None,
    applying: { val: false, },
    subs: [],
    field_subs: [],
    menu_subs: [],
    popover_prev_responder: None,
    popover_prev_focused_node: None,
    secure_field: false,
    hover_enabled: false,
    tracked_states: 0U,
    hover_sub: None,
    visuals_applied: false,
    text_line_height: 0.0,
    text_letter_spacing: 0.0,
    text_max_lines: 0,
    text_decoration: 0,
    text_transform: 0,
    text_shadows: [],
    label_layer_shadow: false,
    text_eff_line_height: 0.0,
    placeholder_text: "",
    placeholder_color: None,
    label_text: "",
    label_shown: "",
    label_font: None,
    label_color: None,
    label_align: @AppKit.NSTextAlignment::left(),
    label_attr: None,
    label_dirty: false,
    label_measures: [],
    rich_runs: [],
    rich_raw: "",
  }
}

///|
/// Create a new `AppKitSurface` attached to `window`'s content view.
pub fn AppKitSurface::new(window : @AppKit.NSWindow) -> AppKitSurface {
  let content = match window.content_view() {
    Some(cv) => cv
    None => {
      let v = @AppKit.NSView::with_frame(
        @CoreFoundation.CGRect::new(0.0, 0.0, 1280.0, 800.0),
      )
      window.set_view(view=v)
      v
    }
  }
  content.set_wants_layer(true)
  let root_view = make_flipped_container_view()
  content.add_subview(root_view)
  root_view.set_wants_layer(true)
  root_view.fill_superview()
  // Without an initial first responder AppKit focuses the first text field
  // (select-all highlight included) when the window is first shown. The root
  // container refuses first responder, so nothing is focused until the user
  // or the app asks, like a web page.
  window.set_initial_first_responder(Some(root_view))
  let b = content.bounds()

  let root_base = make_base_node(0, Root, root_view)
  let root_node : AppKitNode = {
    ..root_base,
    last_frame: @Taffy.Rect::new(
      x=b.origin.x,
      y=b.origin.y,
      w=b.size.width,
      h=b.size.height,
    ),
    testid: "root",
  }
  let nodes : Map[Int32, AppKitNode] = Map([])
  nodes[0] = root_node
  {
    window: Some(window),
    headless_width: b.size.width,
    headless_height: b.size.height,
    root_view,
    nodes,
    by_testid: Map([]),
    next_node_id: { val: 1, },
    window_title: window.title(),
    last_clipboard: "",
    last_shared: "",
    last_announcement: "",
    vibrate_count: 0,
    focused_node: None,
    flush_cb: None,
    flush_waker: None,
    frame_cb: None,
    frame_sub: None,
    occluded: false,
    font_cache: Map([]),
    custom_views: Map([]),
    motion_ops: None,
    share_handler: None,
    device_hub: None,
    window_subs: [],
    pending_attaches: [],
    pending_scrolls: [],
    pending_reveals: [],
    closed: false,
  }
}

///|
/// Create a headless `AppKitSurface` backed by a standalone flipped `NSView`
/// of size `(width, height)` with no `NSWindow` required.
pub fn AppKitSurface::new_headless(
  width~ : Double = 1280.0,
  height~ : Double = 800.0,
) -> AppKitSurface {
  let w = if width > 0.0 { width } else { 1280.0 }
  let h = if height > 0.0 { height } else { 800.0 }
  let root_view = make_flipped_container_view()
  root_view.set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
  root_view.set_wants_layer(true)
  let root_base = make_base_node(0, Root, root_view)
  let root_node : AppKitNode = {
    ..root_base,
    last_frame: @Taffy.Rect::new(x=0.0, y=0.0, w~, h~),
    testid: "root",
  }
  let nodes : Map[Int32, AppKitNode] = Map([])
  nodes[0] = root_node
  {
    window: None,
    headless_width: w,
    headless_height: h,
    root_view,
    nodes,
    by_testid: Map([]),
    next_node_id: { val: 1, },
    window_title: "",
    last_clipboard: "",
    last_shared: "",
    last_announcement: "",
    vibrate_count: 0,
    focused_node: None,
    flush_cb: None,
    flush_waker: None,
    frame_cb: None,
    frame_sub: None,
    occluded: false,
    font_cache: Map([]),
    custom_views: Map([]),
    motion_ops: None,
    share_handler: None,
    device_hub: None,
    window_subs: [],
    pending_attaches: [],
    pending_scrolls: [],
    pending_reveals: [],
    closed: false,
  }
}

///|
/// Return `true` when `self` was constructed via `AppKitSurface::new_headless`
/// without an underlying `NSWindow`.
pub fn AppKitSurface::is_headless(self : AppKitSurface) -> Bool {
  self.window is None
}

///|
/// Attach an optional compositor/Core Animation `MotionOps[Int32]` backend to `self`
/// (call inside `mount_window(..., setup=fn(surface) { ... })` before root mount).
pub fn AppKitSurface::set_motion_ops(
  self : AppKitSurface,
  motion : @UiHostCore.HostMotionOps[Int32]?,
) -> Unit {
  self.motion_ops = motion
}

///|
/// Return the root flipped `NSView` container hosting all top-level nodes on `self`.
pub fn AppKitSurface::root_nsview(self : AppKitSurface) -> @AppKit.NSView {
  self.root_view
}

///|
/// Return the surface target `NSView` (where background, corner radius, and border
/// visuals are applied) for `node_id`, if it exists.
pub fn AppKitSurface::surface_view_of(
  self : AppKitSurface,
  node_id : Int32,
) -> @AppKit.NSView? {
  match self.nodes.get(node_id) {
    Some(n) => Some(surface_target_view(n))
    None => None
  }
}

///|
/// Register a custom native view implementation (`define_view`) for `NativeKind::Custom(name)`.
pub fn AppKitSurface::define_view(
  self : AppKitSurface,
  name : String,
  spec : @UiHostCore.HostCustomViewSpec[Int32],
) -> Unit {
  self.custom_views[name] = spec
}

///|
/// Register an externally constructed `NSView` with `self` and return its host
/// node id (for use inside `CustomViewSpec::create` with `define_view`).
///
/// The registered node uses kind `Custom("external")` and automatically wires
/// `PointerMove` and `Hover` mouse-tracking events only (not `PointerDown`,
/// `PointerUp`, or `Press`; use `create_custom_view` or `dispatch_event` if
/// click/drag events are needed).
pub fn AppKitSurface::register_view(
  self : AppKitSurface,
  view : @AppKit.NSView,
) -> Int32 {
  let id = self.next_node_id.val
  self.next_node_id.val = id + 1
  let node = make_base_node(id, Custom("external"), view)
  let weak_view = @Objc2Runtime.WeakRef::new(view)
  let track_sub = view.on_mouse_tracking(
    on_moved=fn(ev) {
      guard weak_view.get() is Some(v) else { return }
      let pt = v.convert_point_from_view(ev.location_in_window())
      self.emit_event(id, PointerMove(pt.x, pt.y, ev.timestamp()))
    },
    on_entered=fn(_) { self.emit_event(id, Hover(true)) },
    on_exited=fn(_) { self.emit_event(id, Hover(false)) },
  )
  node.subs.push(track_sub)
  self.nodes[id] = node
  id
}

///|
/// Create and register a flipped, pointer-interactive `NSView` for use inside
/// `CustomViewSpec::create`, automatically forwarding `PointerDown`,
/// `PointerMove`, `PointerUp`, `Hover`, and `Press` events to the reconciler
/// and `CustomViewSpec::on_event`.
pub fn AppKitSurface::create_custom_view(
  self : AppKitSurface,
  name~ : String = "external",
) -> (Int32, @AppKit.NSView) {
  let id = self.next_node_id.val
  self.next_node_id.val = id + 1
  let (view, sub) = make_interactive_flipped_view(fn(ev) {
    self.emit_event(id, ev)
  })
  let node = make_base_node(id, Custom(name), view)
  node.subs.push(sub)
  self.nodes[id] = node
  (id, view)
}

///|
/// Programmatically dispatch a `NativeEvent` on `node_id` (useful for custom
/// `NSView` subclasses and headless pointer/interaction tests).
pub fn AppKitSurface::dispatch_event(
  self : AppKitSurface,
  node_id : Int32,
  event : @UiHostCore.HostEvent,
) -> Unit {
  self.emit_event(node_id, event)
}

///|
/// Register an optional custom share callback (e.g. for headless tests instead of presenting `NSSharingServicePicker`).
pub fn AppKitSurface::set_share_handler(
  self : AppKitSurface,
  handler : ((String) -> Bool)?,
) -> Unit {
  self.share_handler = handler
}

///|
/// Return the last text/JSON payload passed to `share` on this surface.
pub fn AppKitSurface::last_shared(self : AppKitSurface) -> String {
  self.last_shared
}

///|
/// Return the number of `vibrate` / haptic invocations performed on this surface.
pub fn AppKitSurface::vibrate_count(self : AppKitSurface) -> Int32 {
  self.vibrate_count
}

///|
/// Return `true` when `node_id`'s view is registered as a native macOS window
/// drag region (`window_drag=true`).
pub fn AppKitSurface::is_window_drag(
  self : AppKitSurface,
  node_id : Int32,
) -> Bool {
  match self.nodes.get(node_id) {
    Some(n) => is_view_window_drag(n.view)
    None => false
  }
}

///|
/// Return the last accessibility announcement dispatched via `announce_accessibility`.
pub fn AppKitSurface::last_announcement(self : AppKitSurface) -> String {
  self.last_announcement
}

///|
/// Return `true` when the surface is currently paused due to window occlusion
/// or miniaturization.
pub fn AppKitSurface::is_occluded(self : AppKitSurface) -> Bool {
  self.occluded
}

///|
/// Release cached `NSFont` and memoized text measurement tables to reclaim
/// memory while idle or occluded.
pub fn AppKitSurface::trim_caches(self : AppKitSurface) -> Unit {
  self.font_cache.clear()
  for _, node in self.nodes {
    node.label_measures.clear()
  }
}

///|
/// Return the underlying `NSWindow` managed by `self` (aborts if headless).
pub fn AppKitSurface::window(self : AppKitSurface) -> @AppKit.NSWindow {
  match self.window {
    Some(win) => win
    None => abort("AppKitSurface::window: headless surface has no NSWindow")
  }
}

///|
fn AppKitSurface::add_window_sub(
  self : AppKitSurface,
  sub : @Objc2Runtime.Subscription,
) -> Unit {
  self.window_subs.push(sub)
}

///|
fn AppKitSurface::sync_root_frame(self : AppKitSurface) -> Unit {
  guard self.window is Some(win) else { return }
  match (win.content_view(), self.nodes.get(0)) {
    (Some(cv), Some(root_node)) => {
      let b = cv.bounds()
      root_node.view.set_frame(b)
      root_node.last_frame = @Taffy.Rect::new(
        x=b.origin.x,
        y=b.origin.y,
        w=b.size.width,
        h=b.size.height,
      )
    }
    _ => ()
  }
}

///|
fn AppKitSurface::emit_event(
  self : AppKitSurface,
  node_id : Int32,
  event : @UiHostCore.HostEvent,
) -> Unit {
  if self.closed {
    return
  }
  match self.nodes.get(node_id) {
    Some(node) =>
      match node.listener {
        Some(cb) => cb(event)
        None => ()
      }
    None => ()
  }
}

///|
/// Return `true` when the surface's root view is currently resolving a Dark Aqua
/// effective appearance.
pub fn AppKitSurface::is_dark_mode(self : AppKitSurface) -> Bool {
  self.root_view.is_dark_mode()
}

///|
/// Override the window's effective `NSAppearance` (`None` = System,
/// `Some(false)` = Light Aqua, `Some(true)` = Dark Aqua).
pub fn AppKitSurface::set_appearance(
  self : AppKitSurface,
  dark : Bool?,
) -> Unit {
  let ap : @AppKit.NSAppearance? = match dark {
    None => None
    Some(false) =>
      @AppKit.NSAppearance::appearance_named("NSAppearanceNameAqua")
    Some(true) =>
      @AppKit.NSAppearance::appearance_named("NSAppearanceNameDarkAqua")
  }
  match self.window {
    Some(win) => {
      win.as_nsappearancecustomization().set_appearance(ap)
      if win.is_visible() {
        self.root_view.set_needs_display(true)
        win.display_if_needed()
      }
    }
    None => {
      self.root_view.as_nsappearancecustomization().set_appearance(ap)
      self.root_view.set_needs_display(true)
    }
  }
  self.sync_device_hub()
}

///|
/// Attach a `@UiHostCore.HostDeviceHub` to this AppKit surface so viewport dimensions,
/// desktop safe-area insets (`Insets::zero()`), appearance, window-active state,
/// and reduce-motion accessibility stay synchronized.
pub fn AppKitSurface::attach_device_hub(
  self : AppKitSurface,
  hub : @UiHostCore.HostDeviceHub,
) -> Unit {
  self.device_hub = Some(hub)
  self.sync_device_hub()
}

///|
fn AppKitSurface::sync_device_hub(self : AppKitSurface) -> Unit {
  guard self.device_hub is Some(hub) else { return }
  let (w, h, scale) = self.viewport_size()
  hub.set_dimensions({ width: w, height: h, scale, })
  hub.set_safe_area(@UiHostCore.Insets::zero())
  hub.set_color_scheme(if self.is_dark_mode() { Dark } else { Light })
  let active = match self.window {
    Some(win) => win.is_key_window()
    None => true
  }
  hub.set_window_active(active)
  hub.set_accessibility({
    ..hub.state().accessibility,
    reduce_motion: @AppKit.is_reduce_motion_enabled(),
  })
}

///|
fn AppKitSurface::pause_display_link_keeping_cb(self : AppKitSurface) -> Unit {
  match self.frame_sub {
    Some(sub) => {
      self.frame_sub = None
      sub.cancel()
    }
    None => ()
  }
}

///|
fn AppKitSurface::stop_display_frame(self : AppKitSurface) -> Unit {
  self.frame_cb = None
  self.pause_display_link_keeping_cb()
}

///|
fn AppKitSurface::apply_occlusion(
  self : AppKitSurface,
  is_occluded : Bool,
) -> Unit {
  if self.closed {
    return
  }
  if is_occluded {
    self.occluded = true
    self.pause_display_link_keeping_cb()
    self.trim_caches()
  } else if self.occluded {
    self.occluded = false
    match self.frame_cb {
      Some(cb) => self.schedule_frame(cb)
      None => ()
    }
  }
}

///|
fn AppKitSurface::handle_occlusion_change(self : AppKitSurface) -> Unit {
  guard self.window is Some(win) else { return }
  let visible = win
    .occlusion_state()
    .contains(@AppKit.NSWindowOcclusionState::visible()) &&
    !win.is_miniaturized()
  self.apply_occlusion(!visible)
}

///|
fn AppKitSurface::schedule_frame(
  self : AppKitSurface,
  frame_cb : (Double) -> Unit,
) -> Unit {
  if self.closed {
    return
  }
  self.frame_cb = Some(frame_cb)
  let miniaturized = match self.window {
    Some(win) => win.is_miniaturized()
    None => false
  }
  if self.occluded || miniaturized {
    return
  }
  match self.frame_sub {
    Some(sub) if sub.is_active() => ()
    _ => {
      let range = @QuartzCore.CAFrameRateRange::new(60.0, 120.0, 120.0)
      let sub = self.root_view.on_display_frame(
        fn(ts_ms) {
          if self.closed {
            self.stop_display_frame()
            return
          }
          match self.frame_cb {
            Some(cb) => {
              self.frame_cb = None
              cb(ts_ms)
              if self.frame_cb is None {
                self.stop_display_frame()
              }
            }
            None => self.stop_display_frame()
          }
        },
        preferred_frame_rate_range=range,
      )
      if sub.is_active() {
        self.frame_sub = Some(sub)
      }
    }
  }
}

///|
fn AppKitSurface::schedule_flush(
  self : AppKitSurface,
  flush_cb : () -> Unit,
) -> Unit {
  if self.closed {
    return
  }
  self.flush_cb = Some(flush_cb)
  let waker = match self.flush_waker {
    Some(w) if w.is_active() => w
    _ => {
      let w = @Objc2Runtime.MainLoopWaker::new(fn() {
        let pending = self.flush_cb
        self.flush_cb = None
        if !self.closed {
          match pending {
            Some(cb) => cb()
            None => ()
          }
        }
      })
      self.flush_waker = Some(w)
      w
    }
  }
  waker.wake()
}

///|
fn AppKitSurface::commit(self : AppKitSurface) -> Unit {
  if self.closed {
    return
  }
  flush_pending_label_syncs()
  self.flush_pending_attaches()
  self.flush_pending_scrolls()
  // Open any popovers requested open after layout_popover_subpass has sized them.
  for _, node in self.nodes {
    if node.kind == Popover && node.want_open {
      self.try_open_popover(node)
    }
  }
}

///|
fn AppKitSurface::attach_text_field_callbacks(
  self : AppKitSurface,
  id : Int32,
  node : AppKitNode,
  tf : @AppKit.NSTextField,
) -> Unit {
  let applying = node.applying
  node.field_subs.push(
    tf.on_committed_change(fn(_, txt) {
      if !applying.val {
        match self.nodes.get(id) {
          Some(n) => n.last_text_value = txt
          None => ()
        }
        self.emit_event(id, Edit(txt))
      }
    }),
  )
  node.field_subs.push(
    tf.on_submit(fn(txt) {
      if !applying.val {
        let changed = match self.nodes.get(id) {
          Some(n) =>
            if n.last_text_value != txt {
              n.last_text_value = txt
              true
            } else {
              false
            }
          None => false
        }
        if changed {
          self.emit_event(id, Edit(txt))
        }
        self.emit_event(id, KeyDown("Enter"))
      }
    }),
  )
  self.attach_field_focus_notifications(id, node, tf)
}

///|
fn AppKitSurface::attach_field_focus_notifications(
  self : AppKitSurface,
  id : Int32,
  node : AppKitNode,
  tf : @AppKit.NSTextField,
) -> Unit {
  match @AppKit.ns_control_text_did_begin_editing_notification() {
    Some(name) =>
      node.field_subs.push(
        @Foundation.NSNotificationCenter::default_center().on_notification(
          name,
          object=tf.as_nsobject(),
          fn(_) {
            if self.focused_node != Some(id) {
              match self.focused_node {
                Some(prev) => self.emit_event(prev, Focus(false))
                None => ()
              }
              self.focused_node = Some(id)
              self.emit_event(id, Focus(true))
            }
          },
        ),
      )
    None => ()
  }
  match @AppKit.ns_control_text_did_end_editing_notification() {
    Some(name) =>
      node.field_subs.push(
        @Foundation.NSNotificationCenter::default_center().on_notification(
          name,
          object=tf.as_nsobject(),
          fn(_) {
            if self.focused_node == Some(id) {
              self.focused_node = None
              self.emit_event(id, Focus(false))
            }
          },
        ),
      )
    None => ()
  }
}

///|
fn AppKitSurface::sync_hover_tracking(
  self : AppKitSurface,
  node : AppKitNode,
) -> Unit {
  let want = node.hover_enabled ||
    (node.tracked_states & @UiHostCore.TRACKED_STATE_HOVERED) != 0U
  if !want {
    match node.hover_sub {
      Some(sub) => {
        sub.cancel()
        node.hover_sub = None
      }
      None => ()
    }
    return
  }
  if node.hover_sub is Some(_) {
    return
  }
  let node_id = node.id
  let sub = node.view.on_mouse_tracking(
    on_entered=fn(_) { self.emit_event(node_id, Hover(true)) },
    on_exited=fn(_) { self.emit_event(node_id, Hover(false)) },
  )
  node.hover_sub = Some(sub)
}

///|
fn AppKitSurface::set_tracked_states(
  self : AppKitSurface,
  node_id : Int32,
  mask : UInt32,
) -> Unit {
  match self.nodes.get(node_id) {
    Some(node) =>
      if node.tracked_states != mask {
        node.tracked_states = mask
        self.sync_hover_tracking(node)
      }
    None => ()
  }
}

///|
/// Tear down all live AppKit widgets, cancel subscriptions, and invalidate pending timers.
pub fn AppKitSurface::close(self : AppKitSurface) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  self.flush_cb = None
  match self.flush_waker {
    Some(w) => {
      self.flush_waker = None
      w.close()
    }
    None => ()
  }
  self.stop_display_frame()
  match self.window {
    Some(win) => clear_traffic_light_baseline(win)
    None => ()
  }
  self.trim_caches()
  for sub in self.window_subs {
    sub.cancel()
  }
  self.window_subs.clear()
  self.pending_attaches.clear()
  let ids : Array[Int32] = []
  for id, _ in self.nodes {
    if id != 0 {
      ids.push(id)
    }
  }
  for id in ids {
    self.destroy_node(id)
  }
  match self.nodes.get(0) {
    Some(root) => {
      root.children.clear()
      root.view.remove_from_superview()
    }
    None => ()
  }
  self.by_testid.clear()
  self.focused_node = None
}
