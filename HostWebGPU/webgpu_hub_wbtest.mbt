///|
test "srgb preferred surface formats are configured as their UNORM twin" {
  assert_eq(hub_surface_format(BGRA8UnormSrgb), BGRA8Unorm)
  assert_eq(hub_surface_format(RGBA8UnormSrgb), RGBA8Unorm)
  assert_eq(hub_surface_format(BGRA8Unorm), BGRA8Unorm)
  assert_eq(hub_surface_format(RGBA16Float), RGBA16Float)
}
