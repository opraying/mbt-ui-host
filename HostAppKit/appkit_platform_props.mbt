///|
/// `macos={…}` platform props of `UiKitSystem` / `verx/native` buttons
/// (wire names from `@UiKitSpec.native_platform_props`).

///|
/// `"command+shift"` -> the `NSEventModifierFlags` mask (unknown names are
/// ignored; `cmd` / `alt` / `ctrl` aliases accepted).
fn appkit_key_modifier_mask(
  raw : String,
) -> @Objc2Runtime.Bitflags[@AppKit.NSEventModifierFlags] {
  let mut bits = 0L
  for part in raw.split("+") {
    let flag = match part.trim().to_owned().to_lower() {
      "command" | "cmd" => @AppKit.NSEventModifierFlags::command().bits()
      "shift" => @AppKit.NSEventModifierFlags::shift().bits()
      "option" | "alt" => @AppKit.NSEventModifierFlags::option().bits()
      "control" | "ctrl" => @AppKit.NSEventModifierFlags::control().bits()
      _ => 0L
    }
    bits = bits | flag
  }
  @Objc2Runtime.Bitflags::new(bits)
}

///|
/// Apply a `macos*` button prop; `false` when `key` is not one.
fn apply_macos_button_prop(
  btn : @AppKit.NSButton,
  key : String,
  raw : String,
) -> Bool {
  match key {
    "macosKeyEquivalent" => {
      btn.set_key_equivalent(@Foundation.NSString::of(raw))
      true
    }
    "macosKeyModifiers" => {
      btn.set_key_equivalent_modifier_mask(appkit_key_modifier_mask(raw))
      true
    }
    _ => false
  }
}
