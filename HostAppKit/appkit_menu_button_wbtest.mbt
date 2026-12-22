///|
/// A menu button that names one of its items marks that item; one that holds
/// actions marks none.
test "menu button: the item named by the title is the choice" {
  let surface = AppKitSurface::new_headless(width=200.0, height=100.0)
  let id = surface.create_node(MenuButton)
  surface.set_prop(id, Title("A5"))
  surface.set_prop(id, Items([("a4", "A4"), ("a5", "A5")]))
  let node = surface.nodes.get(id).unwrap()
  assert_eq(menu_button_choice(node), "a5")
  surface.set_prop(id, Title("Actions"))
  assert_eq(menu_button_choice(node), "")
  node.selected_id = "a4"
  assert_eq(menu_button_choice(node), "a4")
  surface.close()
}
