///|
test "text area: runs, a change in place that Undo takes back, selection" {
  let win = make_vibrant_window(
    title="text area",
    width=400.0,
    height=300.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  session.begin_batch()
  let ta = session.create_node(Custom("text_area"))
  let seen : Array[String] = []
  session.set_event_listener(
    ta,
    Some(fn(ev) {
      match ev {
        Custom("select", [Str(s)]) => seen.push("select " + s)
        Edit(s) => seen.push("edit " + s)
        _ => ()
      }
    }),
  )
  session.set_prop(ta, TestId("ta"))
  session.set_class(ta, "w-[300px] h-[100px]")
  session.set_prop(ta, CustomProp("bare", Bool(true)))
  session.set_prop(ta, CustomProp("text_runs", Str("0,5,b,20,#ff0000")))
  session.set_prop(ta, Value("Title\nbody"))
  session.insert_before(session.root_node().id, ta)
  session.end_batch()
  let sv = @AppKit.NSScrollView::from_object(
    surface.view_of(surface.node_by_testid("ta").unwrap()).unwrap().as_object(),
  )
  let tv = @AppKit.NSTextView::from_object(
    sv.document_view().unwrap().as_object(),
  )
  let size_at = fn(i : Int32) {
    let (attrs, _) = tv
      .text_storage()
      .unwrap()
      .as_nsattributedstring()
      .attributes_at_index_effective_range(i.to_uint64())
    @AppKit.NSFont::from_object(
      attrs.object_for_key(get_attr_keys().font).unwrap().as_object(),
    ).point_size()
  }
  assert_eq(size_at(0), 20.0)
  assert_eq(size_at(6), 13.0)
  // The user selects "body"; the view puts stars around it and keeps it selected.
  assert_true(win.make_first_responder(Some(tv.as_nsresponder())))
  tv.set_selection_range(6, 4)
  assert_eq(seen, ["select 6,10"])
  session.begin_batch()
  session.set_prop(ta, CustomProp("selection", Str("8,12")))
  session.set_prop(ta, Value("Title\n**body**"))
  session.end_batch()
  assert_eq(tv.selection_range(), (8, 4))
  assert_eq(seen, ["select 6,10"])
  assert_eq(size_at(0), 20.0)
  let undo = tv.as_nsresponder().undo_manager().unwrap()
  assert_true(undo.can_undo())
  undo.undo()
  assert_eq(tv.as_nstext().string(), "Title\nbody")
  assert_true(seen.contains("edit Title\nbody"))
  // What the view asks for in the middle does not move the caret behind it.
  tv.set_selection_range(10, 0)
  session.begin_batch()
  session.set_prop(ta, Value("A Title\nbody"))
  session.end_batch()
  assert_eq(tv.selection_range(), (12, 0))
}
