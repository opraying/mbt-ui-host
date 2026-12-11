///|
test "gtk_color_scheme_for reads prefer-dark and dark theme variants" {
  assert_eq(
    gtk_color_scheme_for(prefer_dark=false, theme_name="Adwaita"),
    Light,
  )
  assert_eq(gtk_color_scheme_for(prefer_dark=true, theme_name="Adwaita"), Dark)
  assert_eq(
    gtk_color_scheme_for(prefer_dark=false, theme_name="Adwaita-dark"),
    Dark,
  )
  assert_eq(
    gtk_color_scheme_for(prefer_dark=false, theme_name="Default:dark"),
    Dark,
  )
  assert_eq(gtk_color_scheme_for(prefer_dark=false, theme_name=""), Light)
}

///|
test "gtk_theme_is_high_contrast detects HighContrast themes" {
  assert_true(gtk_theme_is_high_contrast("HighContrast"))
  assert_true(gtk_theme_is_high_contrast("HighContrastInverse"))
  assert_false(gtk_theme_is_high_contrast("Adwaita"))
}

///|
test "gtk_layout_direction_for and gtk_app_state_for map GTK state" {
  assert_eq(gtk_layout_direction_for(@Gtk.TextDirection::Rtl), Rtl)
  assert_eq(gtk_layout_direction_for(@Gtk.TextDirection::Ltr), Ltr)
  assert_eq(gtk_layout_direction_for(@Gtk.TextDirection::None), Ltr)
  assert_eq(
    gtk_app_state_for(visible=true, suspended=false, active=true),
    Active,
  )
  assert_eq(
    gtk_app_state_for(visible=true, suspended=false, active=false),
    Inactive,
  )
  assert_eq(
    gtk_app_state_for(visible=true, suspended=true, active=false),
    Background,
  )
  assert_eq(
    gtk_app_state_for(visible=false, suspended=false, active=true),
    Background,
  )
}
