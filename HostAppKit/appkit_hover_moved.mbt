///|
/// Where `view` lies in its window: left, bottom, right, top.
fn window_box(view : @AppKit.NSView) -> (Double, Double, Double, Double) {
  let size = view.bounds().size
  let a = view.convert_point_to_view(@CoreFoundation.CGPoint::new(0.0, 0.0))
  let b = view.convert_point_to_view(
    @CoreFoundation.CGPoint::new(size.width, size.height),
  )
  (a.x.min(b.x), a.y.min(b.y), a.x.max(b.x), a.y.max(b.y))
}

///|
/// The pointer came over `id`.
fn AppKitSurface::note_hovered(self : AppKitSurface, id : Int32) -> Unit {
  self.hovered_nodes[id] = true
  if self.nodes.get(id) is Some(n) {
    self.hover_boxes[id] = window_box(n.view)
  }
}

///|
/// AppKit tells nobody when a view is moved from under a pointer that rests: a
/// row that changed its place stayed lit for good. After a layout, those that
/// moved are asked again. `pointer` is in the window's coordinates.
fn AppKitSurface::leave_moved_hovers(
  self : AppKitSurface,
  pointer : () -> @CoreFoundation.CGPoint,
) -> Unit {
  if self.hovered_nodes.is_empty() {
    return
  }
  let left : Array[Int32] = []
  for id, _ in self.hovered_nodes {
    guard self.nodes.get(id) is Some(n) && n.view.window() is Some(_) else {
      continue
    }
    let now = window_box(n.view)
    let before = self.hover_boxes.get(id)
    self.hover_boxes[id] = now
    if before is Some(b) && b != now {
      let at = pointer()
      let (x0, y0, x1, y1) = now
      if at.x < x0 || at.x > x1 || at.y < y0 || at.y > y1 {
        left.push(id)
      }
    }
  }
  for id in left {
    self.leave_hovered(id)
  }
  if !left.is_empty() {
    self.hover_stale = true
  }
}

///|
fn AppKitSurface::leave_hovered(self : AppKitSurface, id : Int32) -> Unit {
  self.hovered_nodes.remove(id)
  self.hover_boxes.remove(id)
  if self.nodes.get(id) is Some(n) && n.is_hovered {
    n.is_hovered = false
    if !n.visuals_applied && n.hover_surface != None {
      apply_surface_and_chrome(n)
    }
    self.emit_event(id, Hover(false))
  }
}

///|
/// What is at `at`, in the coordinates of `win`.
fn view_at(
  win : @AppKit.NSWindow,
  at : @CoreFoundation.CGPoint,
) -> @AppKit.NSView? {
  guard win.content_view() is Some(top) else { return None }
  top.hit_test(
    match top.superview() {
      Some(sv) => sv.convert_point_from_view(at)
      None => at
    },
  )
}

///|
/// The pointer rests and what is under it is another: a list was scrolled, a row
/// removed, a dialog opened over a button. Nobody tells, so what is hovered is
/// found anew, as a browser does.
fn AppKitSurface::hover_at_rest(self : AppKitSurface) -> Unit {
  self.hover_stale = false
  guard !self.closed &&
    self.active_live_scrolls == 0 &&
    @AppKit.NSEvent::pressed_mouse_buttons() == 0UL &&
    self.window is Some(own) else {
    return
  }
  let wins = [own]
  for id in self.open_popovers {
    if self.nodes.get(id) is Some(n) &&
      n.popover is Some({ panel: Some(p), .. }) {
      wins.push(p.as_nswindow())
    }
  }
  // In front of all others, the ones of other apps included.
  let front = @AppKit.NSWindow::window_number_at_point(
    @AppKit.NSEvent::mouse_location(),
    below_window_with_window_number=0L,
  )
  for win in wins {
    if win.window_number() == front {
      self.hover_only(
        win,
        view_at(win, win.mouse_location_outside_of_event_stream()),
      )
      return
    }
  }
}

///|
/// Of the views in `win` those around `hit` are hovered, and no other.
fn AppKitSurface::hover_only(
  self : AppKitSurface,
  win : @AppKit.NSWindow,
  hit : @AppKit.NSView?,
) -> Unit {
  let around : Map[Int64, Bool] = Map([])
  let mut cur = hit
  while cur is Some(v) {
    around[v.as_object().raw_ptr().addr()] = true
    cur = v.superview()
  }
  let is_around = fn(n : AppKitNode) {
    around.contains(n.view.as_object().raw_ptr().addr())
  }
  let left = self.hovered_nodes
    .keys()
    .filter(fn(id) {
      self.nodes.get(id) is Some(n) &&
      n.view.window() is Some(w) &&
      same_window(w, win) &&
      !is_around(n)
    })
    .collect()
  let entered : Array[Int32] = []
  self.nodes.each(fn(id, n) {
    if (n.hover_sub is Some(_) || n.kind is Custom(_)) &&
      !n.disabled &&
      !n.is_hovered &&
      is_around(n) {
      entered.push(id)
    }
  })
  for id in left {
    self.leave_hovered(id)
  }
  for id in entered {
    if self.nodes.get(id) is Some(n) && !n.is_hovered {
      n.is_hovered = true
      self.note_hovered(id)
      if n.hover_surface != None && !n.visuals_applied {
        apply_surface_and_chrome(n)
      }
      self.emit_event(id, Hover(true))
    }
  }
}
