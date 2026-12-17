///|
/// `android={…}` platform props of `UiKitSystem` / `verx/native` text
/// fields (wire names from `@UiKitSpec.native_platform_props`).

///|
/// `EditorInfo.IME_ACTION_*` for an `AndroidImeAction` wire value.
fn android_ime_action(name : String) -> Int32? {
  match name {
    "done" => Some(@AndroidViewInputmethod.EditorInfo_IME_ACTION_DONE)
    "next" => Some(@AndroidViewInputmethod.EditorInfo_IME_ACTION_NEXT)
    "search" => Some(@AndroidViewInputmethod.EditorInfo_IME_ACTION_SEARCH)
    "go" => Some(@AndroidViewInputmethod.EditorInfo_IME_ACTION_GO)
    "send" => Some(@AndroidViewInputmethod.EditorInfo_IME_ACTION_SEND)
    _ => None
  }
}

///|
/// `"username, password"` -> `["username", "password"]` (blank parts dropped).
fn android_autofill_hint_list(raw : String) -> Array[String] {
  let out : Array[String] = []
  for part in raw.split(",") {
    let h = part.trim().to_owned()
    if !h.is_empty() {
      out.push(h)
    }
  }
  out
}

///|
/// Whether `key` is an `android*` text field prop this backend applies.
fn is_android_text_field_prop(key : String) -> Bool {
  key == "androidAutofillHints" || key == "androidImeAction"
}

///|
/// Apply an `android*` text field prop; `false` when `key` is not one.
fn apply_android_text_field_prop(
  et : @AndroidWidget.EditText,
  key : String,
  raw : String,
) -> Bool {
  match key {
    "androidAutofillHints" => {
      let hints = android_autofill_hint_list(raw)
      if hints.is_empty() {
        et.set_autofill_hints(None)
      } else {
        let arr : Array[@JavaLang.JString?] = hints.map(fn(h) {
          @JniRuntime.jstring(h).map(@JavaLang.JString::from_jobject)
        })
        et.set_autofill_hints(@JniRuntime.JObjectArray::from_array(arr[:]))
      }
      true
    }
    "androidImeAction" => {
      match android_ime_action(raw) {
        Some(a) => et.set_ime_options(a)
        None => ()
      }
      true
    }
    _ => false
  }
}
