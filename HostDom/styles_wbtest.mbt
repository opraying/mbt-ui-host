///|
test "dom_sf_symbol_glyphs is strictly sorted and matches known entries" {
  for i in 1..<dom_sf_symbol_glyphs.length() {
    assert_true(dom_sf_symbol_glyphs[i - 1].0 < dom_sf_symbol_glyphs[i].0)
  }
  assert_eq(sf_symbol_to_glyph(""), "")
  assert_eq(sf_symbol_to_glyph("plus"), "+")
  assert_eq(sf_symbol_to_glyph("xmark.circle.fill"), "✕")
  assert_eq(sf_symbol_to_glyph("magnifyingglass"), "⌕")
  assert_eq(sf_symbol_to_glyph("unknown.symbol"), "•")
  let css = dom_theme_css()
  assert_true(css.contains("@media (prefers-color-scheme: dark)"))
  assert_true(css.contains("[data-uin-theme=\"dark\"]"))
  assert_true(css.contains(".uin-root"))
}
