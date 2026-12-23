///|
/// A window whose text view has the keyboard and "ni" still being composed.
fn composing_window() -> (@AppKit.NSWindow, @AppKit.NSTextView) {
  let window = @AppKit.NSWindow::create_secondary(200.0, 100.0)
  window.set_released_when_closed(false)
  let text = @AppKit.NSTextView::init_with_frame(
    @AppKit.NSTextView::alloc(),
    @CoreFoundation.CGRect::new(0.0, 0.0, 200.0, 50.0),
  )
  window.content_view().unwrap().add_subview(text.as_nsview())
  ignore(window.make_first_responder(Some(text.as_nsresponder())))
  text
  .as_nstextinputclient()
  .set_marked_text(
    @Foundation.NSAttributedString::new_with_string("ni").as_nsobject(),
    selected_range=@Foundation.NSRange::new(2, 0),
    replacement_range=@Foundation.NSRange::new(0x7fffffffffffffffUL, 0),
  )
  (window, text)
}

///|
test "a press elsewhere takes the word the input method works on" {
  let (window, text) = composing_window()
  let told : Array[String] = []
  let sub = text.on_committed_text_changed(fn(_, s) { told.push(s) })
  assert_true(text.has_marked_text())
  assert_true(commit_marked_text(window, window.content_view()))
  assert_false(text.has_marked_text())
  assert_eq(text.as_nstext().string(), "ni")
  assert_eq(told, ["ni"])
  assert_false(commit_marked_text(window, window.content_view()))
  sub.cancel()
}

///|
test "a press in the text leaves the word to the input method" {
  let (window, text) = composing_window()
  assert_false(commit_marked_text(window, Some(text.as_nsview())))
  assert_true(text.has_marked_text())
}
