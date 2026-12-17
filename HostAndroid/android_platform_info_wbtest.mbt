///|
test "Android configuration refines the UiPlatform idiom" {
  let normal = 1 // Configuration.UI_MODE_TYPE_NORMAL
  assert_eq(platform_idiom_of_android(normal, 411), Phone)
  assert_eq(platform_idiom_of_android(normal, 600), Pad)
  assert_eq(platform_idiom_of_android(normal, 800), Pad)
  assert_eq(
    platform_idiom_of_android(
      @AndroidContentRes.Configuration_UI_MODE_TYPE_TELEVISION | 0x20,
      960,
    ),
    Tv,
  )
  assert_eq(
    platform_idiom_of_android(
      @AndroidContentRes.Configuration_UI_MODE_TYPE_WATCH,
      200,
    ),
    Watch,
  )
}
