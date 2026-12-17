///|
test "UIKit idiom refines UiPlatform" {
  let ios = @UiPlatform.PlatformInfo::new(Ios)
  assert_eq(
    platform_info_with_uikit_idiom(ios, @UIKit.UIUserInterfaceIdiomPad).idiom,
    Pad,
  )
  assert_eq(
    platform_info_with_uikit_idiom(ios, @UIKit.UIUserInterfaceIdiomPhone).idiom,
    Phone,
  )
  let catalyst = @UiPlatform.PlatformInfo::new(Ios, catalyst=true)
  let mac_idiom = platform_info_with_uikit_idiom(
    catalyst,
    @UIKit.UIUserInterfaceIdiomMac,
  )
  assert_eq(mac_idiom.idiom, Mac)
  assert_true(mac_idiom.catalyst)
  // CarPlay / unspecified keep the detected idiom.
  assert_eq(
    platform_info_with_uikit_idiom(ios, @UIKit.UIUserInterfaceIdiomCarPlay),
    ios,
  )
  assert_eq(
    platform_info_with_uikit_idiom(ios, @UIKit.UIUserInterfaceIdiomUnspecified),
    ios,
  )
}
