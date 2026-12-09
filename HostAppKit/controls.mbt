///|
/// Pure-MoonBit macOS AppKit widget helpers: flipped frame-driven containers,
/// flipped scroll clip views, passthrough hairline borders, semantic
/// color/font/alignment resolvers, and Light/Dark-aware button & symbol styling.

///|
let passthrough_box_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
let interactive_view_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
priv struct InteractiveMouseState {
  handler : (@UiHostCore.HostEvent) -> Unit
  mut down_xy : (Double, Double)?
  mut dragged : Bool
  mut cancelled : Bool
}

///|
let interactive_view_handlers : Map[Int64, InteractiveMouseState] = Map([])

///|
fn cancel_all_interactive_presses() -> Unit {
  for _, st in interactive_view_handlers {
    if st.down_xy is Some(_) && !st.cancelled {
      st.cancelled = true
      st.down_xy = None
      if !st.dragged {
        (st.handler)(PressOut)
      }
      (st.handler)(PointerCancel)
    }
  }
}

///|
fn dispatch_interactive_mouse(
  view : @AppKit.NSView,
  ev : @AppKit.NSEvent,
  phase : Int32,
) -> Bool {
  let key = view.as_object().raw_ptr().addr()
  guard interactive_view_handlers.get(key) is Some(st) else { return false }
  let pt = view.convert_point_from_view(ev.location_in_window())
  let t = ev.timestamp()
  match phase {
    0 => {
      st.down_xy = Some((pt.x, pt.y))
      st.dragged = false
      st.cancelled = false
      (st.handler)(PressIn)
      (st.handler)(PointerDown(pt.x, pt.y, t))
    }
    1 => {
      match st.down_xy {
        Some((dx0, dy0)) =>
          if !st.dragged &&
            ((pt.x - dx0).abs() > 8.0 || (pt.y - dy0).abs() > 8.0) {
            st.dragged = true
            (st.handler)(PressOut)
          }
        None => ()
      }
      (st.handler)(PointerMove(pt.x, pt.y, t))
    }
    _ => {
      let had_down = st.down_xy is Some(_)
      let was_dragged = st.dragged
      let was_cancelled = st.cancelled
      st.down_xy = None
      st.dragged = false
      st.cancelled = false
      (st.handler)(PointerUp(pt.x, pt.y, t))
      if had_down && !was_dragged && !was_cancelled {
        (st.handler)(PressOut)
        let b = view.bounds()
        if pt.x >= b.origin.x &&
          pt.x <= b.origin.x + b.size.width &&
          pt.y >= b.origin.y &&
          pt.y <= b.origin.y + b.size.height {
          (st.handler)(Press)
        }
      }
    }
  }
  true
}

///|
fn make_interactive_flipped_view(
  on_event : (@UiHostCore.HostEvent) -> Unit,
  track_pointer~ : Bool = true,
  role_button~ : Bool = false,
) -> (@AppKit.NSView, @Objc2Runtime.Subscription) {
  let decl = match interactive_view_decl.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "MbtUiAppKitInteractiveView_\{@Objc2Runtime.image_id()}",
          @AppKit.NSView::static_class(),
        )
        .with_const_bool("isFlipped", true)
        .with_const_bool("mouseDownCanMoveWindow", false)
        |> @AppKit.NSView::on_accepts_first_mouse(fn(_v, _ev) { true })
        |> @AppKit.NSResponder::on_mouse_down(fn(r, ev) {
          if !dispatch_interactive_mouse(
              @AppKit.NSView::from_object(r.as_object()),
              ev,
              0,
            ) {
            if interactive_view_decl.val is Some(cls) {
              cls.call_super_void_id(
                r.as_object(),
                "mouseDown:",
                Some(ev.as_object()),
              )
            }
          }
        })
        |> @AppKit.NSResponder::on_mouse_dragged(fn(r, ev) {
          if !dispatch_interactive_mouse(
              @AppKit.NSView::from_object(r.as_object()),
              ev,
              1,
            ) {
            if interactive_view_decl.val is Some(cls) {
              cls.call_super_void_id(
                r.as_object(),
                "mouseDragged:",
                Some(ev.as_object()),
              )
            }
          }
        })
        |> @AppKit.NSResponder::on_mouse_up(fn(r, ev) {
          if !dispatch_interactive_mouse(
              @AppKit.NSView::from_object(r.as_object()),
              ev,
              2,
            ) {
            if interactive_view_decl.val is Some(cls) {
              cls.call_super_void_id(
                r.as_object(),
                "mouseUp:",
                Some(ev.as_object()),
              )
            }
          }
        })
      interactive_view_decl.val = Some(d)
      d
    }
  }
  let view = match decl.instance() {
    Some(obj) => @AppKit.NSView::from_object(obj)
    None => make_flipped_container_view()
  }
  view.set_translates_autoresizing_mask_into_constraints(true)
  let key = view.as_object().raw_ptr().addr()
  interactive_view_handlers[key] = {
    handler: on_event,
    down_xy: None,
    dragged: false,
    cancelled: false,
  }
  if role_button {
    let ax = @AppKit.NSAccessibility::from_object(view.as_object())
    ax.set_accessibility_element(true)
    ax.set_accessibility_role(
      Some(
        @Foundation.NSString::of(
          @AppKit.ns_accessibility_button_role().unwrap_or("AXButton"),
        ),
      ),
    )
  }
  // A plain pressable row needs no tracking area (hover tracking is attached
  // on demand by `sync_hover_tracking`); custom views get pointer moves.
  let track_sub = if track_pointer {
    let weak_view = @Objc2Runtime.WeakRef::new(view)
    view.on_mouse_tracking(
      on_moved=fn(ev) {
        guard weak_view.get() is Some(v) else { return }
        let pt = v.convert_point_from_view(ev.location_in_window())
        on_event(PointerMove(pt.x, pt.y, ev.timestamp()))
      },
      on_entered=fn(_) { on_event(Hover(true)) },
      on_exited=fn(_) { on_event(Hover(false)) },
    )
  } else {
    @Objc2Runtime.Subscription::empty()
  }
  let cleaned = Ref(false)
  let dealloc_slot : Ref[@Objc2Runtime.Subscription?] = { val: None, }
  let cleanup = fn() {
    if !cleaned.val {
      cleaned.val = true
      track_sub.cancel()
      interactive_view_handlers.remove(key)
      match dealloc_slot.val {
        Some(d) => {
          dealloc_slot.val = None
          d.cancel()
        }
        None => ()
      }
    }
  }
  dealloc_slot.val = Some(
    @Objc2Runtime.on_dealloc(view.as_object(), fn() { cleanup() }),
  )
  let sub = @Objc2Runtime.Subscription::with_active(cleanup, fn() {
    !cleaned.val
  })
  (view, sub)
}

///|
let flipped_container_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
let window_drag_views : Map[Int64, Bool] = Map([])

///|
fn set_view_window_drag(view : @AppKit.NSView, enabled : Bool) -> Unit {
  let key = view.as_object().raw_ptr().addr()
  if enabled {
    window_drag_views[key] = true
  } else {
    window_drag_views.remove(key)
  }
}

///|
fn is_view_window_drag(view : @AppKit.NSView) -> Bool {
  window_drag_views.contains(view.as_object().raw_ptr().addr())
}

///|
fn handle_window_drag_event(
  view : @AppKit.NSView,
  ev : @AppKit.NSEvent,
) -> Bool {
  let key = view.as_object().raw_ptr().addr()
  if !window_drag_views.contains(key) {
    return false
  }
  guard view.window() is Some(win) else { return false }
  if ev.click_count() >= 2L {
    match
      @Foundation.NSUserDefaults::standard_user_defaults().string_for_key(
        "AppleActionOnDoubleClick",
      ) {
      Some("Minimize") => win.miniaturize()
      _ => win.zoom()
    }
  } else {
    win.perform_window_drag_with_event(ev)
  }
  true
}

///|
fn make_flipped_container_view() -> @AppKit.NSView {
  let decl = match flipped_container_decl.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "MbtUiAppKitContainerView_\{@Objc2Runtime.image_id()}",
          @AppKit.NSView::static_class(),
        ).with_const_bool("isFlipped", true)
        |> @AppKit.NSResponder::on_mouse_down(fn(r, ev) {
          let view = @AppKit.NSView::from_object(r.as_object())
          if !handle_window_drag_event(view, ev) {
            if flipped_container_decl.val is Some(cls) {
              cls.call_super_void_id(
                r.as_object(),
                "mouseDown:",
                Some(ev.as_object()),
              )
            }
          }
        })
      flipped_container_decl.val = Some(d)
      d
    }
  }
  let v = match decl.instance() {
    Some(obj) => @AppKit.NSView::from_object(obj)
    None =>
      @AppKit.NSView::flipped_with_frame(
        @CoreFoundation.CGRect::new(0.0, 0.0, 0.0, 0.0),
      )
  }
  v.set_translates_autoresizing_mask_into_constraints(true)
  v
}

///|
fn make_flipped_clip_view() -> @AppKit.NSClipView {
  @AppKit.NSClipView::flipped()
}

///|
fn make_passthrough_border_box(corner_radius : Double) -> @AppKit.NSBox {
  let decl = match passthrough_box_decl.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "MbtUiAppKitBorderBox_\{@Objc2Runtime.image_id()}",
          @AppKit.NSBox::static_class(),
        )
        |> @AppKit.NSView::on_hit_test(fn(_me, _pt) { None })
      passthrough_box_decl.val = Some(d)
      d
    }
  }
  let bx = match decl.instance() {
    Some(obj) => @AppKit.NSBox::from_object(obj)
    None => @AppKit.NSBox::new()
  }
  bx.set_box_type(@AppKit.NSBoxType::custom())
  bx.set_border_width(1.0)
  bx.set_border_color(@AppKit.NSColor::separator_color())
  bx.set_fill_color(@AppKit.NSColor::clear_color())
  bx.set_corner_radius(corner_radius)
  bx.as_nsview().set_translates_autoresizing_mask_into_constraints(true)
  bx
}

///|
fn resolve_color(color : @UiHostCore.ColorToken) -> @AppKit.NSColor {
  match color {
    Primary => @AppKit.NSColor::label_color()
    Secondary => @AppKit.NSColor::secondary_label_color()
    Tertiary => @AppKit.NSColor::tertiary_label_color()
    Accent => @AppKit.NSColor::control_accent_color()
    Blue => @AppKit.NSColor::system_blue_color()
    Green => @AppKit.NSColor::system_green_color()
    Orange => @AppKit.NSColor::system_orange_color()
    Teal => @AppKit.NSColor::system_teal_color()
    Purple => @AppKit.NSColor::system_purple_color()
    Pink => @AppKit.NSColor::system_pink_color()
    Danger => @AppKit.NSColor::system_red_color()
  }
}

///|
fn font_weight_raw(weight : @UiHostCore.FontWeight) -> Double {
  match weight {
    Regular => 0.0
    Medium => 0.23
    Semibold => 0.30
    Bold => 0.40
  }
}

///|
fn resolve_font(
  role : @UiHostCore.TextRole,
  explicit_size : Double,
  explicit_weight : @UiHostCore.FontWeight?,
) -> @AppKit.NSFont {
  let sz = if explicit_size > 0.0 {
    explicit_size
  } else {
    role.default_font_size()
  }
  let weight = explicit_weight.unwrap_or(role.default_weight())
  let w = font_weight_raw(weight)
  if role == Mono {
    @AppKit.NSFont::monospaced_system_font_of_size(sz, weight=w)
  } else if w == 0.0 {
    @AppKit.NSFont::system_font_of_size(sz)
  } else {
    @AppKit.NSFont::system_font_of_size_weight(sz, w)
  }
}

///|
/// `NSTextAlignment` raw values differ by ABI: arm64 macOS uses the iOS numbering
/// (center = 1, right = 2) while x86_64 macOS keeps the classic one (right = 1,
/// center = 2).
let appkit_text_alignment_ios_values : Ref[Int32] = { val: -1, }

///|
fn appkit_text_alignment_uses_ios_values() -> Bool {
  if appkit_text_alignment_ios_values.val < 0 {
    // NSBundleExecutableArchitectureARM64 = 0x0100000c
    let arch = @AppKit.NSRunningApplication::current_application().executable_architecture()
    appkit_text_alignment_ios_values.val = if arch == 0x0100000cL {
      1
    } else {
      0
    }
  }
  appkit_text_alignment_ios_values.val == 1
}

///|
fn appkit_text_alignment_center() -> @AppKit.NSTextAlignment {
  @AppKit.NSTextAlignment(
    if appkit_text_alignment_uses_ios_values() {
      1L
    } else {
      2L
    },
  )
}

///|
fn appkit_text_alignment_right() -> @AppKit.NSTextAlignment {
  @AppKit.NSTextAlignment(
    if appkit_text_alignment_uses_ios_values() {
      2L
    } else {
      1L
    },
  )
}

///|
fn resolve_text_alignment(align : @UiHostCore.Align) -> @AppKit.NSTextAlignment {
  match align {
    Start => @AppKit.NSTextAlignment::left()
    Center => appkit_text_alignment_center()
    End => appkit_text_alignment_right()
    Stretch => @AppKit.NSTextAlignment::justified()
  }
}

///|
fn is_filled_button_variant(variant : String) -> Bool {
  match variant {
    "accent" | "primary" | "danger" | "destructive" => true
    _ => false
  }
}

///|
fn configure_button_variant(
  btn : @AppKit.NSButton,
  variant : String,
  is_menu~ : Bool = false,
) -> Unit {
  btn.set_bezel_color(None)
  match variant {
    "plain" | "ghost" | "borderless" => btn.set_bordered(false)
    "glass" => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::glass())
    }
    "capsule" | "pill" => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::accessory_bar_action())
    }
    "accent" | "primary" => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::push())
      btn.set_bezel_color(Some(@AppKit.NSColor::control_accent_color()))
    }
    "danger" | "destructive" => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::push())
      btn.set_bezel_color(Some(@AppKit.NSColor::system_red_color()))
    }
    "toolbar" | "textured" => {
      btn.set_bordered(true)
      btn.set_bezel_style(@AppKit.NSBezelStyle::toolbar())
    }
    _ => {
      btn.set_bordered(true)
      if is_menu {
        btn.set_bezel_style(@AppKit.NSBezelStyle::toolbar())
      } else {
        btn.set_bezel_style(@AppKit.NSBezelStyle::push())
      }
    }
  }
}

///|
fn configure_button_symbol(
  btn : @AppKit.NSButton,
  symbol : String,
  has_title : Bool,
) -> Unit {
  if symbol.is_empty() {
    btn.set_image(None)
    btn.set_image_position(@AppKit.NSCellImagePosition::no_image())
    return
  }
  match @AppKit.NSImage::image_with_system_symbol_name(symbol) {
    Some(img) => {
      img.set_template(true)
      btn.set_image(Some(img))
      if has_title {
        btn.set_image_position(@AppKit.NSCellImagePosition::image_leading())
        btn.set_image_hugs_title(true)
      } else {
        btn.set_image_position(@AppKit.NSCellImagePosition::image_only())
      }
    }
    None => ()
  }
}

///|
fn insert_backdrop_behind(
  parent : @AppKit.NSView,
  backdrop : @AppKit.NSView,
) -> Unit {
  backdrop.set_translates_autoresizing_mask_into_constraints(true)
  backdrop.set_frame(parent.bounds())
  let subs = parent.subviews()
  match subs.get_as(0) {
    Some(first) =>
      parent.add_subview_positioned(
        backdrop,
        @AppKit.NSWindowOrderingMode::below(),
        relative_to=first,
      )
    None => parent.add_subview(backdrop)
  }
}

///|
fn snap_slider_value(
  raw : Double,
  min_val : Double,
  max_val : Double,
  step : Double,
) -> Double {
  let clamped = if raw < min_val {
    min_val
  } else if raw > max_val {
    max_val
  } else {
    raw
  }
  if step <= 0.0 {
    return clamped
  }
  let steps = ((clamped - min_val) / step + 0.5).floor()
  let snapped = min_val + steps * step
  if snapped < min_val {
    min_val
  } else if snapped > max_val {
    max_val
  } else {
    snapped
  }
}
