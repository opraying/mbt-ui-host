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
}
