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

///|
test "words being composed are told, and a value set meanwhile waits for their end" {
  for kind in [@UiHostCore.NativeKind::TextField, SearchField] {
    let win = make_vibrant_window(
      title="composing",
      width=300.0,
      height=200.0,
      fit_screen=false,
    )
    let (surface, session) = mount_session(win)
    let told : Array[String] = []
    session.begin_batch()
    let field = session.create_node(kind)
    session.set_prop(field, TestId("field"))
    session.set_class(field, "w-[200px] h-[32px]")
    session.set_event_listener(
      field,
      Some(fn(ev) { if ev is Edit(s) { told.push(s) } }),
    )
    session.insert_before(session.root_node().id, field)
    session.end_batch()
    let node = surface.nodes
      .get(surface.node_by_testid("field").unwrap())
      .unwrap()
    assert_true(focus_key_stop(node, win))
    let tf = node.field.unwrap()
    let editor = @AppKit.NSTextView::cast(
      tf.as_nscontrol().current_editor().unwrap(),
    ).unwrap()
    let compose = fn(s : String) {
      editor
      .as_nstextinputclient()
      .set_marked_text(
        @Foundation.NSAttributedString::new_with_string(s).as_nsobject(),
        selected_range=@Foundation.NSRange::new(s.length().to_uint64(), 0),
        replacement_range=@Foundation.NSRange::new(0x7fffffffffffffffUL, 0),
      )
      surface.tell_composed_text()
    }
    compose("n")
    compose("ni")
    assert_eq(told, ["n", "ni"])
    session.set_prop(field, Value("other"))
    session.set_class(field, "w-[220px] h-[32px] text-red-500")
    session.flush()
    assert_true(tf.has_marked_text())
    assert_eq(tf.text(), "ni")
    assert_true(commit_marked_text(win, None))
    assert_eq(tf.text(), "ni")
    assert_eq(told, ["n", "ni", "ni"])
    win.close()
  }
}
