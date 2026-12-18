///|
/// Wraps `doc.createElement` so every `<a>` created afterwards records its
/// listeners; `fire` sends a synthetic click with a counting
/// `preventDefault` to the last link.
extern "js" fn dom_link_tap_js(doc : @JsRuntime.Any) -> @JsRuntime.Any =
  #|(doc) => {
  #|  const st = { on: new Map(), prevented: 0 };
  #|  const make = doc.createElement.bind(doc);
  #|  doc.createElement = (tag) => {
  #|    const el = make(tag);
  #|    if (String(tag).toLowerCase() === "a") {
  #|      st.on = new Map();
  #|      el.addEventListener = (k, fn) => { st.on.set(k, fn); };
  #|      el.removeEventListener = (k) => { st.on.delete(k); };
  #|      el.hasAttribute = (k) => el.getAttribute(k) !== null;
  #|    }
  #|    return el;
  #|  };
  #|  return {
  #|    fire: (ev) => {
  #|      const fn = st.on.get("click");
  #|      if (!fn) return false;
  #|      fn({ button: 0, ...ev, preventDefault: () => { st.prevented += 1; } });
  #|      return true;
  #|    },
  #|    prevented: () => st.prevented,
  #|  };
  #|}

///|
extern "js" fn dom_link_fire_js(tap : @JsRuntime.Any, ev : String) -> Bool =
  #|(tap, ev) => tap.fire(JSON.parse(ev))

///|
extern "js" fn dom_link_prevented_js(tap : @JsRuntime.Any) -> Int32 =
  #|(tap) => tap.prevented()

///|
/// Mounts one `ui:link` (href, optional target, optional app handler) and
/// returns (tap, presses).
fn mount_link(
  href : String,
  target~ : String = "",
  handled~ : Bool,
) -> (@JsRuntime.Any, Ref[Int32]) {
  let bundle = make_mock_canvas_dom_js()
  let doc : @Dom.Document = @JsRuntime.from_any(bundle.get_prop("doc"))
  let container : @Dom.Element = @JsRuntime.from_any(
    bundle.get_prop("container"),
  )
  let tap = dom_link_tap_js(bundle.get_prop("doc"))
  let surface = DomNativeSurface::new(doc, container)
  let session = @UiHost.UiHostSession::new(
    surface.host_ops(),
    use_engine_layout=false,
  )
  let presses : Ref[Int32] = Ref(0)
  let _ = session.add_global_event_sink(fn(_id, ev) {
    match ev {
      Press => presses.val += 1
      _ => ()
    }
  })
  session.begin_batch()
  let root = session.root_node().id
  let link = session.create_node(Link)
  session.set_raw_prop(link, "href", Str(href))
  if target != "" {
    session.set_raw_prop(link, "target", Str(target))
  }
  if handled {
    session.set_node_events(link, true)
  }
  session.insert_before(root, link)
  session.end_batch()
  (tap, presses)
}

///|
test "DOM link: a handled plain click goes to the app only" {
  for target in ["", "_blank"] {
    let (tap, presses) = mount_link(
      "https://example.com",
      target~,
      handled=true,
    )
    assert_true(dom_link_fire_js(tap, "{}"))
    assert_eq(presses.val, 1, msg="target=\{target}")
    assert_eq(dom_link_prevented_js(tap), 1, msg="target=\{target}")
  }
}

///|
test "DOM link: modified / middle clicks stay with the browser" {
  let (tap, presses) = mount_link("/docs", handled=true)
  assert_true(dom_link_fire_js(tap, "{\"metaKey\":true}"))
  assert_true(dom_link_fire_js(tap, "{\"button\":1}"))
  assert_eq(presses.val, 0)
  assert_eq(dom_link_prevented_js(tap), 0)
}

///|
test "DOM link: without a handler the browser follows href; dead links do nothing" {
  let (tap, _) = mount_link("/docs", handled=false)
  assert_true(dom_link_fire_js(tap, "{}"))
  assert_eq(dom_link_prevented_js(tap), 0)
  let (dead, _) = mount_link("#", handled=false)
  assert_true(dom_link_fire_js(dead, "{}"))
  assert_eq(dom_link_prevented_js(dead), 1)
}
