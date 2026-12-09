///|
test "win32_sf_symbol_segoe is strictly sorted and resolves every entry" {
  for i in 1..<win32_sf_symbol_segoe.length() {
    assert_true(win32_sf_symbol_segoe[i - 1].0 < win32_sf_symbol_segoe[i].0)
  }
  for item in win32_sf_symbol_segoe {
    assert_eq(sf_symbol_to_segoe_pair(item.0), (item.1, item.2))
  }
  assert_eq(sf_symbol_to_segoe_pair(""), ("", ""))
  assert_eq(
    sf_symbol_to_segoe_pair("unknown.icon"),
    ("unknown.icon", "unknown.icon"),
  )
}
