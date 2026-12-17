///|
/// `UiPlatform` idiom from an Android `Configuration`: the UI mode type
/// (TV, watch, VR headset) first, then the tablet breakpoint
/// (`smallestScreenWidthDp >= 600`, Android's large-screen class).
fn platform_idiom_of_android(
  ui_mode : Int32,
  smallest_width_dp : Int32,
) -> @UiPlatform.Idiom {
  let ty = ui_mode & @AndroidContentRes.Configuration_UI_MODE_TYPE_MASK
  if ty == @AndroidContentRes.Configuration_UI_MODE_TYPE_TELEVISION {
    Tv
  } else if ty == @AndroidContentRes.Configuration_UI_MODE_TYPE_WATCH {
    Watch
  } else if ty == @AndroidContentRes.Configuration_UI_MODE_TYPE_VR_HEADSET {
    Vision
  } else if smallest_width_dp >= 600 {
    Pad
  } else {
    Phone
  }
}

///|
/// Refine `UiPlatform` with what only the activity knows (the device
/// idiom); the C detection already supplies the OS and API level.
fn refine_platform_info(activity : @AndroidApp.Activity) -> Unit {
  match activity.resources().configuration() {
    Some(cfg) =>
      @UiPlatform.set_info({
        ..@UiPlatform.current(),
        idiom: platform_idiom_of_android(
          cfg.get_ui_mode(),
          cfg.get_smallest_screen_width_dp(),
        ),
      })
    None => ()
  }
}
