///|
test "windows button props: every declared windows wire is applied" {
  let declared = @UiHostCore.native_platform_prop_wires_for("windows")
  assert_true(declared.length() > 0)
  for key in declared {
    assert_true(is_windows_button_prop(key), msg=key)
  }
  assert_false(is_windows_button_prop("macosKeyEquivalent"))
}
