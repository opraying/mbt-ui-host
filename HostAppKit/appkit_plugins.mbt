///|
/// Default AppKit horizontal plugin bundle: installs both the 2D Canvas plugin
/// (`ui:custom:canvas`) and the `CAMetalLayer` GPU Surface plugin (`ui:custom:gpu`)
/// on the given `AppKitSurface` + `UiHostSession`.
pub fn register_default_plugins(
  surface : AppKitSurface,
  session : @UiHost.UiHostSession[Int32],
) -> Unit {
  register_canvas_view(surface, session)
  ignore(register_gpu_view(surface, session))
}
