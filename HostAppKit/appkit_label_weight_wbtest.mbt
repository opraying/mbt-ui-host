///|
test "a label that keeps its size still draws its new weight" {
  let surface = AppKitSurface::new_headless(width=320.0, height=240.0)
  let id = surface.create_node(Label)
  surface.insert_before(0, id, None)
  let node = surface.nodes.get(id).unwrap()
  node.label_text = "Sheet"
  node.last_w = 100.0
  node.last_h = 18.0
  sync_label_text(node)
  surface.commit()
  assert_false(node.label_unplaced)
  // Measured before the commit, as a flexible label is, with the same result.
  sync_label_text(node)
  flush_label_text(node)
  assert_true(node.label_unplaced)
  surface.commit()
  assert_false(node.label_unplaced)
}
