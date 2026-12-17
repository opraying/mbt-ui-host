///|
/// `UiPlatform` idiom for a raw `UIUserInterfaceIdiom`.
fn platform_idiom_of_uikit(raw : Int64) -> @UiPlatform.Idiom? {
  if raw == @UIKit.UIUserInterfaceIdiomPhone {
    Some(Phone)
  } else if raw == @UIKit.UIUserInterfaceIdiomPad {
    Some(Pad)
  } else if raw == @UIKit.UIUserInterfaceIdiomMac {
    Some(Mac)
  } else if raw == @UIKit.UIUserInterfaceIdiomTV {
    Some(Tv)
  } else if raw == @UIKit.UIUserInterfaceIdiomVision {
    Some(Vision)
  } else {
    None
  }
}

///|
/// `info` with the idiom UIKit reports (the C detection cannot tell an iPad
/// from an iPhone at compile time).
fn platform_info_with_uikit_idiom(
  info : @UiPlatform.PlatformInfo,
  raw_idiom : Int64,
) -> @UiPlatform.PlatformInfo {
  match platform_idiom_of_uikit(raw_idiom) {
    Some(idiom) => { ..info, idiom, }
    None => info
  }
}

///|
/// Refine `UiPlatform` with what only UIKit knows, once at start-up: the
/// device idiom (iPhone / iPad / Mac Catalyst "Optimize for Mac" / tvOS /
/// visionOS). Without a `UIDevice` (not running on UIKit) it does nothing.
fn init {
  match @UIKit.UIDevice::current() {
    Some(dev) =>
      @UiPlatform.set_info(
        platform_info_with_uikit_idiom(
          @UiPlatform.current(),
          dev.user_interface_idiom().0,
        ),
      )
    None => ()
  }
}
