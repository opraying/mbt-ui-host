///|
test "android text field props: every declared android wire is applied" {
  let declared = @UiHostCore.native_platform_prop_wires_for("android")
  assert_true(declared.length() > 0)
  for key in declared {
    assert_true(is_android_text_field_prop(key), msg=key)
  }
  assert_false(is_android_text_field_prop("androidUnknown"))
  assert_false(is_android_text_field_prop("iosKeyboardType"))
}

///|
test "android ime actions and autofill hint parsing" {
  assert_eq(
    android_ime_action("next"),
    Some(@AndroidViewInputmethod.EditorInfo_IME_ACTION_NEXT),
  )
  assert_eq(
    android_ime_action("send"),
    Some(@AndroidViewInputmethod.EditorInfo_IME_ACTION_SEND),
  )
  assert_eq(android_ime_action("bogus"), None)
  assert_eq(android_autofill_hint_list(" username , password,, "), [
    "username", "password",
  ])
  assert_eq(android_autofill_hint_list(""), [])
}
