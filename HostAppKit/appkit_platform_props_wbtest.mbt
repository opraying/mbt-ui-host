///|
test "macos platform props set NSButton keyEquivalent and modifier mask" {
  let btn = @AppKit.NSButton::button_with_title("Save")
  assert_true(apply_macos_button_prop(btn, "macosKeyEquivalent", "s"))
  assert_true(
    apply_macos_button_prop(btn, "macosKeyModifiers", "command+shift"),
  )
  assert_eq(btn.key_equivalent(), "s")
  let want = @AppKit.NSEventModifierFlags::command().bits() |
    @AppKit.NSEventModifierFlags::shift().bits()
  assert_eq(btn.key_equivalent_modifier_mask().bits(), want)
  // Return makes it the window's default button; no modifiers.
  assert_true(apply_macos_button_prop(btn, "macosKeyEquivalent", "\r"))
  assert_true(apply_macos_button_prop(btn, "macosKeyModifiers", ""))
  assert_eq(btn.key_equivalent(), "\r")
  assert_eq(btn.key_equivalent_modifier_mask().bits(), 0L)
  assert_false(apply_macos_button_prop(btn, "macosUnknown", "x"))
  assert_eq(
    appkit_key_modifier_mask("cmd + alt+ctrl").bits(),
    @AppKit.NSEventModifierFlags::command().bits() |
    @AppKit.NSEventModifierFlags::option().bits() |
    @AppKit.NSEventModifierFlags::control().bits(),
  )
}
