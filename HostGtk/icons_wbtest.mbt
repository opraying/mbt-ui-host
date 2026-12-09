///|
test "gtk_sf_symbol_icons and gtk_gdk_key_names are strictly sorted" {
  for i in 1..<gtk_sf_symbol_icons.length() {
    assert_true(gtk_sf_symbol_icons[i - 1].0 < gtk_sf_symbol_icons[i].0)
  }
  for i in 1..<gtk_gdk_key_names.length() {
    assert_true(gtk_gdk_key_names[i - 1].0 < gtk_gdk_key_names[i].0)
  }
  assert_eq(sf_symbol_to_icon_name(""), "")
  assert_eq(sf_symbol_to_icon_name("plus"), "list-add-symbolic")
  assert_eq(sf_symbol_to_icon_name("magnifyingglass"), "system-search-symbolic")
  assert_eq(
    sf_symbol_to_icon_name("custom-icon-symbolic"),
    "custom-icon-symbolic",
  )
}
