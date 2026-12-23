///|
/// The floating layer behind `ui:popover` on AppKit: a transparent, borderless
/// child panel. It decides where the content floats, what closes it and where
/// focus goes, and draws nothing: no arrow, material, border, radius or
/// padding. The panel look belongs to the content (a skin's `popover.panel`)
/// or to an explicit `surface` on the node, as on every other host.
///
/// A window rather than a view, so a list near the window edge is not clipped.

///|
/// Transparent margin around the content, so its own shadow is not cut off at
/// the panel's edge.
const POPOVER_BLEED : Double = 48.0

///|
priv struct PopoverLayer {
  /// Holds the node's content view inside the panel's margin (`popover_bleed`).
  holder : @AppKit.NSView
  mut panel : @AppKit.NSPanel?
  mut shown : Bool
}

///|
fn PopoverLayer::new(content : @AppKit.NSView) -> PopoverLayer {
  let holder = make_flipped_container_view()
  holder.set_wants_layer(true)
  holder.add_subview(content)
  { holder, panel: None, shown: false, }
}

///|
fn PopoverLayer::is_shown(self : PopoverLayer) -> Bool {
  self.shown
}

///|
/// The panel, made on first open. It can take the keyboard (an input inside),
/// but only when a view that needs it is clicked: picking an option leaves
/// focus in the main window.
fn PopoverLayer::ensure_panel(self : PopoverLayer) -> @AppKit.NSPanel? {
  if self.panel is Some(p) {
    return Some(p)
  }
  let made = @Objc2Runtime.ClassDecl::deriving(
      "UinPopoverPanel",
      @AppKit.NSPanel::static_class(),
    )
    .with_const_bool("canBecomeKeyWindow", true)
    .with_const_bool("canBecomeMainWindow", false)
    .instance_with(fn(o) {
      Some(
        @AppKit.NSPanel::from_object(o)
        .init_with_content_rect(
          @CoreFoundation.CGRect::new(0.0, 0.0, 1.0, 1.0),
          style_mask=@AppKit.NSWindowStyleMask::borderless() |
            @AppKit.NSWindowStyleMask::nonactivating_panel(),
          backing=@AppKit.NSBackingStoreBuffered,
          defer_=true,
        )
        .as_object(),
      )
    })
  guard made is Some(obj) else { return None }
  let panel = @AppKit.NSPanel::from_object(obj)
  let win = panel.as_nswindow()
  win.set_released_when_closed(false)
  win.set_opaque(false)
  win.set_background_color(@AppKit.NSColor::clear_color())
  win.set_has_shadow(false)
  win.set_hides_on_deactivate(false)
  win.set_animation_behavior(@AppKit.NSWindowAnimationBehavior::none())
  panel.set_becomes_key_only_if_needed(true)
  let root = make_flipped_container_view()
  root.set_wants_layer(true)
  root.add_subview(self.holder)
  win.set_content_view(Some(root))
  self.panel = Some(panel)
  Some(panel)
}

///|
/// Screen rects are y-up, `overlay_place_fitted` is y-down.
fn flip_screen_rect(r : @CoreFoundation.CGRect) -> @Taffy.Rect {
  @Taffy.Rect::new(
    x=r.origin.x,
    y=-(r.origin.y + r.size.height),
    w=r.size.width,
    h=r.size.height,
  )
}

///|
/// Bottom-left screen origin of a `w` x `h` panel next to `anchor`. Flips to
/// the other side and slides along the edge to stay inside `area`, with the
/// same rules as the layout engine.
fn popover_screen_origin(
  anchor : @CoreFoundation.CGRect,
  area : @CoreFoundation.CGRect,
  w~ : Double,
  h~ : Double,
  placement~ : @TaffyVirtual.OverlaySide,
  align~ : @UiHostCore.Align,
  offset~ : Double,
) -> (Double, Double) {
  let placed = @TaffyVirtual.overlay_place_fitted(
    flip_screen_rect(anchor),
    natural_w=w,
    natural_h=h,
    flip_screen_rect(area),
    {
      ..@TaffyVirtual.OverlayConfig::default(),
      placement,
      align: match align {
        Center => OverlayAlignCenter
        End => OverlayAlignEnd
        _ => OverlayAlignStart
      },
      offset,
      margin: 8.0,
    },
    rtl=false,
  )
  (placed.origin_x, -(placed.origin_y + h))
}

///|
priv struct PopoverBleed {
  left : Double
  right : Double
  top : Double
  bottom : Double
}

///|
/// The transparent margin on each side of `panel` (screen rects, y-up). Toward
/// the anchor it stops at the anchor: even a transparent window keeps hover from
/// what is under it, and the pointer has to reach the trigger and its neighbours.
fn popover_bleed(
  anchor : @CoreFoundation.CGRect,
  panel : @CoreFoundation.CGRect,
) -> PopoverBleed {
  let full : PopoverBleed = {
    left: POPOVER_BLEED,
    right: POPOVER_BLEED,
    top: POPOVER_BLEED,
    bottom: POPOVER_BLEED,
  }
  let below = anchor.origin.y - (panel.origin.y + panel.size.height)
  let above = panel.origin.y - (anchor.origin.y + anchor.size.height)
  let right_of = panel.origin.x - (anchor.origin.x + anchor.size.width)
  let left_of = anchor.origin.x - (panel.origin.x + panel.size.width)
  if below >= 0.0 {
    { ..full, top: below.min(POPOVER_BLEED), }
  } else if above >= 0.0 {
    { ..full, bottom: above.min(POPOVER_BLEED), }
  } else if right_of >= 0.0 {
    { ..full, left: right_of.min(POPOVER_BLEED), }
  } else if left_of >= 0.0 {
    { ..full, right: left_of.min(POPOVER_BLEED), }
  } else {
    full
  }
}

///|
/// `rect` of `view` in window coordinates as it is seen: AppKit converts by the
/// frames alone, which leaves out the transforms of the layers above.
fn view_rect_in_window(
  view : @AppKit.NSView,
  rect : @CoreFoundation.CGRect,
) -> @CoreFoundation.CGRect {
  // Window to view does know them. It is affine: three points give it.
  let at = fn(x, y) {
    view.convert_layer_point_from_view(@CoreFoundation.CGPoint::new(x, y))
  }
  let o = at(0.0, 0.0)
  let px = at(1.0, 0.0)
  let py = at(0.0, 1.0)
  let a = px.x - o.x
  let b = px.y - o.y
  let c = py.x - o.x
  let d = py.y - o.y
  let det = a * d - b * c
  if det.abs() < 1.0e-6 {
    return view.convert_rect_to_view(rect)
  }
  let to_window = fn(x : Double, y : Double) {
    let vx = x - o.x
    let vy = y - o.y
    ((d * vx - c * vy) / det, (a * vy - b * vx) / det)
  }
  let (x0, y0) = to_window(rect.origin.x, rect.origin.y)
  let (x1, y1) = to_window(
    rect.origin.x + rect.size.width,
    rect.origin.y + rect.size.height,
  )
  @CoreFoundation.CGRect::new(
    x0.min(x1),
    y0.min(y1),
    (x1 - x0).abs(),
    (y1 - y0).abs(),
  )
}

///|
/// The view a popover opens from: its own trigger button when it has one, else
/// the sibling right before it (`[trigger, popover]`, how ui-kit composes it).
fn AppKitSurface::popover_anchor(
  self : AppKitSurface,
  node : AppKitNode,
) -> @AppKit.NSView {
  if node.last_h > 0.0 {
    return node.view
  }
  guard self.nodes.get(node.parent_id) is Some(parent) else { return node.view }
  let mut prev : @AppKit.NSView? = None
  for id in parent.children {
    if id == node.id {
      break
    }
    if self.nodes.get(id) is Some(n) &&
      n.kind != Popover &&
      !n.is_hidden &&
      n.last_h > 0.0 {
      prev = Some(n.view)
    }
  }
  prev.unwrap_or(node.view)
}

///|
fn AppKitSurface::place_popover(
  self : AppKitSurface,
  node : AppKitNode,
  layer : PopoverLayer,
  parent : @AppKit.NSWindow,
) -> Unit {
  guard layer.panel is Some(panel) else { return }
  let win = panel.as_nswindow()
  let w = node.popover_width.max(1.0)
  let h = node.popover_height.max(1.0)
  let view = self.popover_anchor(node)
  let from = if node.popover_at_x >= 0.0 && node.popover_at_y >= 0.0 {
    @CoreFoundation.CGRect::new(node.popover_at_x, node.popover_at_y, 0.0, 0.0)
  } else {
    view.bounds()
  }
  let anchor = parent.convert_rect_to_screen(view_rect_in_window(view, from))
  let area = match parent.screen() {
    Some(s) => s.visible_frame()
    None => parent.frame()
  }
  let (x, y) = popover_screen_origin(
    anchor,
    area,
    w~,
    h~,
    placement=node.popover_placement,
    align=node.popover_align,
    offset=node.popover_offset,
  )
  let bleed = popover_bleed(anchor, @CoreFoundation.CGRect::new(x, y, w, h))
  let frame = @CoreFoundation.CGRect::new(
    x - bleed.left,
    y - bleed.bottom,
    w + bleed.left + bleed.right,
    h + bleed.top + bleed.bottom,
  )
  let cur = win.frame()
  if cur.origin.x != frame.origin.x ||
    cur.origin.y != frame.origin.y ||
    cur.size.width != frame.size.width ||
    cur.size.height != frame.size.height {
    layer.holder.set_frame(
      @CoreFoundation.CGRect::new(bleed.left, bleed.top, w, h),
    )
    win.set_frame(frame, display=true)
  }
}

///|
/// A blur inside the panel has only the panel's own (empty) backing to sample.
/// Point it at what is behind the panel: the app's window.
fn AppKitSurface::retarget_popover_backdrops(
  self : AppKitSurface,
  root_id : Int32,
) -> Unit {
  let stack = [root_id]
  while stack.pop() is Some(id) {
    guard self.nodes.get(id) is Some(n) else { continue }
    if n.backdrop_view is Some(bv) {
      match @AppKit.NSVisualEffectView::static_class() {
        Some(cls) if @Foundation.nsobject_is_kind_of(bv.as_object(), cls) =>
          @AppKit.NSVisualEffectView::from_object(bv.as_object()).set_blending_mode(
            @AppKit.NSVisualEffectBlendingMode::behind_window(),
          )
        _ => {
          let (w, h) = node_layout_size(n)
          let vev = @AppKit.make_visual_effect_view(
            @CoreFoundation.CGRect::new(0.0, 0.0, w, h),
            material=@AppKit.NSVisualEffectMaterial::popover(),
            blending_mode=@AppKit.NSVisualEffectBlendingMode::behind_window(),
            passthrough_hit_test=true,
          )
          vev.set_corner_radius(
            clamp_appkit_corner_radius(n.corner_radius, w, h),
          )
          bv.remove_from_superview()
          insert_backdrop_behind(surface_target_view(n), vev)
          n.backdrop_view = Some(vev)
        }
      }
    }
    for c in n.children {
      stack.push(c)
    }
  }
}

///|
/// Open `node`'s layer, or move it back to its anchor when already open.
fn AppKitSurface::try_open_popover(
  self : AppKitSurface,
  node : AppKitNode,
) -> Unit {
  guard node.popover is Some(layer) else { return }
  guard node.view.window() is Some(parent) else { return }
  if layer.shown && !self.open_popovers.contains(node.id) {
    // Reopened while it was on its way out: start over.
    self.hide_popover(node)
  }
  if !layer.shown {
    guard layer.ensure_panel() is Some(panel) else { return }
    let win = panel.as_nswindow()
    node.popover_prev_responder = match self.window {
      Some(w) => w.first_responder()
      None => None
    }
    node.popover_prev_focused_node = self.focused_node
    win
    .as_nsappearancecustomization()
    .set_appearance(
      Some(parent.as_nsappearancecustomization().effective_appearance()),
    )
    // An explicit system surface has no shadow of its own to draw.
    win.set_has_shadow(effective_surface_token(node) == Popover)
    // A hint is only there to be read: the pointer goes through it.
    win.set_ignores_mouse_events(node.popover_hint)
    self.place_popover(node, layer, parent)
    self.retarget_popover_backdrops(node.id)
    parent.add_child_window(win, ordered=@AppKit.NSWindowOrderingMode::above())
    layer.shown = true
    self.open_popovers.push(node.id)
  } else {
    self.place_popover(node, layer, parent)
  }
}

///|
/// Keep open layers on their anchors while a scroll moves them.
fn AppKitSurface::reposition_popovers(self : AppKitSurface) -> Unit {
  for id in self.open_popovers {
    if self.nodes.get(id) is Some(n) &&
      n.popover is Some(layer) &&
      n.view.window() is Some(parent) {
      self.place_popover(n, layer, parent)
    }
  }
}

///|
/// Take the layer off screen. The keyboard goes back to the parent window when
/// the panel had it.
fn AppKitSurface::hide_popover(self : AppKitSurface, node : AppKitNode) -> Unit {
  self.open_popovers.retain(fn(id) { id != node.id })
  guard node.popover is Some(layer) && layer.shown else { return }
  layer.shown = false
  guard layer.panel is Some(panel) else { return }
  let win = panel.as_nswindow()
  let had_key = win.is_key_window()
  let parent = win.parent_window()
  if parent is Some(p) {
    p.remove_child_window(win)
  }
  win.order_out()
  if had_key && parent is Some(p) {
    p.make_key_window()
  }
}

///|
/// Closed for the user, still on screen: it takes no more input and the
/// keyboard goes back, while the content may animate out.
fn AppKitSurface::release_popover(
  self : AppKitSurface,
  node : AppKitNode,
) -> Unit {
  node.want_open = false
  let was_open = self.open_popovers.contains(node.id)
  self.open_popovers.retain(fn(id) { id != node.id })
  guard was_open && node.popover is Some({ panel: Some(panel), .. }) else {
    return
  }
  let win = panel.as_nswindow()
  win.set_ignores_mouse_events(true)
  if win.is_key_window() && win.parent_window() is Some(p) {
    p.make_key_window()
  }
  self.restore_popover_focus(node)
}

///|
/// The user closed it (outside click, Escape, leaving the app).
fn AppKitSurface::dismiss_popover(self : AppKitSurface, id : Int32) -> Unit {
  guard self.nodes.get(id) is Some(node) else {
    self.open_popovers.retain(fn(x) { x != id })
    return
  }
  self.release_popover(node)
  if !node.popover_hint {
    // The trigger press that closes a menu must not reopen it. A hint's
    // trigger is a plain button: its press has to go through.
    self.note_popover_dismiss_click(id)
  }
  self.emit_event(id, Dismiss)
  // The app normally removes the node now, and the session plays its exit. An
  // app that keeps it mounted still gets it off screen.
  ignore(
    @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
      0.1,
      false,
      block=fn(_) {
        // Ids are reused: make sure it is still the same node.
        if self.nodes.get(id) is Some(n) &&
          physical_equal(n, node) &&
          !n.popover_leaving &&
          !n.want_open {
          self.hide_popover(n)
        }
      },
    ),
  )
}

///|
/// The window whose keyboard `node` needs: a field in a popover types into the
/// panel of the popover, everything else is served by the main window.
fn AppKitSurface::window_of_field(
  self : AppKitSurface,
  node : AppKitNode,
) -> @AppKit.NSWindow? {
  match node.view.window() {
    Some(win) if node.kind == TextField || node.kind == SearchField => Some(win)
    _ => self.window
  }
}

///|
fn same_window(a : @AppKit.NSWindow, b : @AppKit.NSWindow) -> Bool {
  a.as_object().raw_ptr().addr() == b.as_object().raw_ptr().addr()
}

///|
/// Whether a mouse-down belongs to `layer`: on its content, or in a window
/// opened from it (a menu or list inside the popover).
fn popover_owns_click(
  layer : PopoverLayer,
  ev : @AppKit.NSEvent,
  in_bleed~ : Bool,
) -> Bool {
  guard layer.panel is Some(panel) else { return false }
  let win = panel.as_nswindow()
  guard ev.window() is Some(hit) else { return false }
  if same_window(hit, win) {
    // The bleed around the content is not part of the popover.
    let pt = layer.holder.convert_layer_point_from_view(ev.location_in_window())
    return point_in_view_bounds(layer.holder, pt)
  }
  if in_bleed {
    // On the transparent edge of another layer: only what is under it counts.
    let pt = win.convert_point_from_screen(
      hit.convert_point_to_screen(ev.location_in_window()),
    )
    return point_in_view_bounds(
      layer.holder,
      layer.holder.convert_layer_point_from_view(pt),
    )
  }
  let mut cur = hit.parent_window()
  while cur is Some(w) {
    if same_window(w, win) {
      return true
    }
    cur = w.parent_window()
  }
  false
}

///|
/// Whether a mouse-down hit the window of an open popover beside its content.
fn AppKitSurface::click_in_popover_bleed(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  guard ev.window() is Some(hit) else { return false }
  self.open_popovers
  .iter()
  .any(fn(id) {
    self.nodes.get(id) is Some(n) &&
    n.popover is Some(layer) &&
    layer.panel is Some(p) &&
    same_window(p.as_nswindow(), hit) &&
    !point_in_view_bounds(
      layer.holder,
      layer.holder.convert_layer_point_from_view(ev.location_in_window()),
    )
  })
}

///|
fn AppKitSurface::owns_popover_window(
  self : AppKitSurface,
  win : @AppKit.NSWindow,
) -> Bool {
  self.open_popovers
  .iter()
  .any(fn(id) {
    self.nodes.get(id) is Some(n) &&
    n.popover is Some({ panel: Some(p), .. }) &&
    same_window(p.as_nswindow(), win)
  })
}

///|
/// Tab went from `from` to a control elsewhere: what hung from the control it
/// left (the suggestions of an input) closes.
fn AppKitSurface::close_popovers_left_by_focus(
  self : AppKitSurface,
  from : Int32?,
) -> Unit {
  guard from is Some(from) && self.focused_node is Some(now) && now != from else {
    return
  }
  while self.open_popovers.last() is Some(id) &&
        self.nodes.get(id) is Some(pop) &&
        !pop.popover_hint &&
        self.node_within(from, pop.parent_id) &&
        !self.node_within(now, pop.parent_id) {
    self.dismiss_popover(id)
  }
}

///|
/// Escape closes the front-most open popover before anything under it.
fn AppKitSurface::dismiss_top_popover(self : AppKitSurface) -> Bool {
  guard self.open_popovers.last() is Some(id) else { return false }
  self.dismiss_popover(id)
  true
}

///|
fn AppKitSurface::view_under(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> @AppKit.NSView? {
  guard !self.closed &&
    ev.window() is Some(win) &&
    win.content_view() is Some(top) else {
    return None
  }
  let at = match top.superview() {
    Some(sv) => sv.convert_point_from_view(ev.location_in_window())
    None => ev.location_in_window()
  }
  top.hit_test(at)
}

///|
/// A secondary click (right button, or Control and the left one) goes to the
/// innermost node under it that listens for `contextmenu`. An input keeps its
/// own menu unless it listens itself. Returns `true` when delivered.
fn AppKitSurface::route_context_menu(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  let secondary = ev.type_() == @AppKit.NSEventType::right_mouse_down() ||
    (
      ev.type_() == @AppKit.NSEventType::left_mouse_down() &&
      ev.modifier_flags().contains(@AppKit.NSEventModifierFlags::control())
    )
  guard secondary && self.view_under(ev) is Some(hit) else { return false }
  let mut found : AppKitNode? = None
  self.nodes.each(fn(_, n) {
    let listens = (n.handled_events & @HostDriverCore.HOST_HANDLES_CONTEXT_MENU) !=
      0U
    if (listens || n.kind is (TextField | SearchField)) &&
      hit.is_descendant_of(n.view) &&
      (found is None || (found is Some(f) && n.view.is_descendant_of(f.view))) {
      found = Some(n)
    }
  })
  guard found is Some(n) &&
    !n.disabled &&
    (n.handled_events & @HostDriverCore.HOST_HANDLES_CONTEXT_MENU) != 0U else {
    return false
  }
  // The arrow keys go on from the row it was for.
  self.note_key_scope(n.id)
  let p = n.view.convert_point_from_view(ev.location_in_window())
  self.emit_event(
    n.id,
    Custom("contextmenu", [Num(p.x.max(0.0)), Num(p.y.max(0.0))]),
  )
  true
}

///|
/// Control+Return, the Mac's key for it, opens the context menu of what has the
/// keyboard: the selected row of a list, else the focused control.
fn AppKitSurface::route_context_menu_key(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Bool {
  let flags = ev.modifier_flags()
  guard ev.key_code() is (36 | 76) &&
    flags.contains(@AppKit.NSEventModifierFlags::control()) &&
    !flags.intersects(
      @AppKit.NSEventModifierFlags::command() |
      @AppKit.NSEventModifierFlags::option() |
      @AppKit.NSEventModifierFlags::shift(),
    ) &&
    self.open_popovers.is_empty() else {
    return false
  }
  guard self.context_menu_node() is Some(id) && self.nodes.get(id) is Some(n) else {
    return false
  }
  ignore(self.reveal_node(id, None))
  let (w, h) = node_layout_size(n)
  self.emit_event(id, Custom("contextmenu", [Num((w / 2.0).min(24.0)), Num(h)]))
  true
}

///|
/// The innermost node with a context menu around what has the keyboard. An
/// input keeps its own.
fn AppKitSurface::context_menu_node(self : AppKitSurface) -> Int32? {
  let scope = match self.key_scope {
    Some(list) if self.focused_node is None || self.focused_node == Some(list) =>
      Some(list)
    _ => self.focused_node
  }
  guard scope is Some(scope) else { return None }
  let mut cur = self.selected_row(scope).unwrap_or(scope)
  while self.nodes.get(cur) is Some(n) {
    if n.disabled || n.kind is (TextField | SearchField) {
      return None
    }
    if (n.handled_events & @HostDriverCore.HOST_HANDLES_CONTEXT_MENU) != 0U {
      return Some(cur)
    }
    if n.parent_id == cur {
      return None
    }
    cur = n.parent_id
  }
  None
}

///|
/// The text input under a mouse-down, when it listens for presses. A field takes
/// its clicks for itself and never reports them.
fn AppKitSurface::pressed_input(
  self : AppKitSurface,
  ev : @AppKit.NSEvent,
) -> Int32? {
  guard self.view_under(ev) is Some(hit) else { return None }
  let mut found : Int32? = None
  self.nodes.each(fn(id, n) {
    if n.kind is (TextField | SearchField) &&
      !n.disabled &&
      (n.handled_events & @HostDriverCore.HOST_HANDLES_PRESS) != 0U &&
      hit.is_descendant_of(n.view) {
      found = Some(id)
    }
  })
  found
}

///|
/// Whether a mouse-down outside `node` leaves it open: in the input it hangs
/// from (the caret moves, the suggestions stay), or on the row of a menu that
/// opened it as a submenu.
fn AppKitSurface::keeps_popover(
  self : AppKitSurface,
  node : AppKitNode,
  ev : @AppKit.NSEvent,
) -> Bool {
  if self.pressed_input(ev) is Some(id) && self.node_within(id, node.parent_id) {
    return true
  }
  guard node.view.window() is Some(win) &&
    self.owns_popover_window(win) &&
    ev.window() is Some(hit) &&
    same_window(hit, win) else {
    return false
  }
  let anchor = self.popover_anchor(node)
  point_in_view_bounds(
    anchor,
    anchor.convert_layer_point_from_view(ev.location_in_window()),
  )
}

///|
/// Light dismiss: a mouse-down outside closes open popovers, innermost first,
/// and still reaches what was clicked. So does leaving the app.
fn AppKitSurface::bind_popover_dismiss(self : AppKitSurface) -> Unit {
  let mask = @AppKit.NSEventMask::left_mouse_down() |
    @AppKit.NSEventMask::right_mouse_down()
  self.add_window_sub(
    @AppKit.NSEvent::on_local_events(mask, fn(ev) {
      self.by_key = false
      // The keyboard may be in another window than the press: a list that
      // hangs from an input.
      if !self.closed &&
        @AppKit.NSApplication::shared_application().key_window() is Some(key) &&
        (
          (self.window is Some(own) && same_window(own, key)) ||
          self.owns_popover_window(key)
        ) {
        ignore(commit_marked_text(key, self.view_under(ev)))
      }
      let in_bleed = self.click_in_popover_bleed(ev)
      while !self.closed && self.open_popovers.last() is Some(id) {
        if self.nodes.get(id) is Some(n) &&
          n.popover is Some(layer) &&
          (
            popover_owns_click(layer, ev, in_bleed~) ||
            self.keeps_popover(n, ev)
          ) {
          break
        }
        self.dismiss_popover(id)
      }
      if ev.window() is Some(own) &&
        self.window is Some(win) &&
        same_window(own, win) {
        self.pressed_node = match self.view_under(ev) {
          Some(hit) => self.node_around(hit)
          None => None
        }
      }
      self.drop_focus_for_press(ev)
      if self.pressed_node is Some(pressed) {
        self.leave_list_for_pane(pressed)
      }
      if self.route_context_menu(ev) {
        return None
      }
      if ev.type_() == @AppKit.NSEventType::left_mouse_down() &&
        self.pressed_input(ev) is Some(id) {
        self.emit_event(id, Press)
      }
      if ev.type_() == @AppKit.NSEventType::left_mouse_down() &&
        self.pressed_area(ev) is Some(id) &&
        self.focused_node != Some(id) &&
        self.nodes.get(id) is Some(area) &&
        self.window is Some(win) {
        ignore(win.make_first_responder(Some(area.view.as_nsresponder())))
      }
      Some(ev)
    }),
  )
  let resign = @AppKit.ns_application_did_resign_active_notification().unwrap_or(
    "NSApplicationDidResignActiveNotification",
  )
  self.add_window_sub(
    @Foundation.NSNotificationCenter::default_center().on_notification(resign, fn(
      _,
    ) {
      while !self.closed && self.dismiss_top_popover() {

      }
    }),
  )
}
