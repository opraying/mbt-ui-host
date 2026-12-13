///|
/// Default Win32 horizontal plugin entrypoint. Classic Win32 does not bundle
/// native `ui:custom:canvas` / `gpu` / `webview` / `video` plugins yet, so this
/// stays an honest no-op (`session.has_native_view(...)` remains truthful and
/// callers fall back cleanly via `UiHostSession`).
pub fn register_default_plugins(
  _surface : Win32Surface,
  _session : @UiHost.UiHostSession[Int32],
) -> Unit {
  ()
}
