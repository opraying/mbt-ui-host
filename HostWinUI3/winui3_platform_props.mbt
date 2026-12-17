///|
/// `windows={…}` platform props of `UiKitSystem` / `verx/native` buttons
/// (wire names from `@UiKitSpec.native_platform_props`).

///|
/// Whether `key` is a `windows*` button prop this backend applies.
fn is_windows_button_prop(key : String) -> Bool {
  key == "windowsAccessKey"
}

///|
/// Apply a `windows*` button prop; `false` when `key` is not one.
fn apply_windows_button_prop(
  ctrl : @Microsoft_UI_Xaml_Controls.IControl,
  key : String,
  raw : String,
) -> Bool {
  match key {
    "windowsAccessKey" => {
      @Microsoft_UI_Xaml.IUIElement::query(ctrl.as_com_ptr()).set_access_key(
        raw,
      ) catch {
        _ => ()
      }
      true
    }
    _ => false
  }
}
