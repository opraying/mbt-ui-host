///|
test "HostDom register_default_plugins drives canvas and gpu views together" {
  let bundle = make_mock_canvas_dom_js()
  let doc : @Dom.Document = @JsRuntime.from_any(bundle.get_prop("doc"))
  let container : @Dom.Element = @JsRuntime.from_any(
    bundle.get_prop("container"),
  )
  let surface = DomNativeSurface::new(doc, container)
  let session = @UiHost.UiHostSession::new(
    surface.host_ops(),
    use_engine_layout=false,
  )
  register_default_plugins(surface, session)

  let events : Array[String] = []
  let _ = session.add_global_event_sink(fn(id, ev) {
    match ev {
      Custom(name, args) => events.push("\{id}:\{name}:\{args.length()}")
      _ => ()
    }
  })

  let batch = @UiCanvas.DrawBatchBuilder::new()
  batch.fill_rect(0.0, 0.0, 40.0, 20.0, 0.2, 0.6, 0.9, a=1.0)

  session.begin_batch()
  let root = session.root_node().id
  let canvas = session.create_node(Custom("canvas"))
  session.set_raw_prop(canvas, "width", Num(40.0))
  session.set_raw_prop(canvas, "height", Num(20.0))
  session.set_raw_prop(canvas, "scale", Num(1.0))
  session.set_raw_prop(canvas, "batch", Bytes(batch.to_bytes()))
  session.set_node_events(canvas, true)
  session.insert_before(root, canvas)

  let gpu = session.create_node(Custom("gpu"))
  session.set_raw_prop(gpu, "width", Num(240.0))
  session.set_raw_prop(gpu, "height", Num(160.0))
  session.set_raw_prop(gpu, "scale", Num(1.0))
  session.set_node_events(gpu, true)
  session.insert_before(root, gpu)
  session.end_batch()

  assert_true(events.contains("\{canvas}:rendered:3"))
  assert_true(events.contains("\{gpu}:ready:3"))
  assert_true(events.contains("\{gpu}:resize:5"))

  match session.run_op("gpu:info") {
    Ok(Str(s)) => {
      assert_true(s.contains("dom-webgpu"))
      assert_true(s.contains("\"nodes\":1"))
    }
    _ => fail("unexpected gpu:info")
  }
  match session.run_op("surface_info", target_id=gpu) {
    Ok(Str(s)) => {
      assert_true(s.contains("\"pixelWidth\":240"))
      assert_true(s.contains("\"pixelHeight\":160"))
    }
    _ => fail("unexpected surface_info")
  }
  assert_eq(
    session.run_op("configure", target_id=gpu, arg=Str("rgba8unorm")),
    Ok(Str("rgba8unorm")),
  )
  assert_eq(session.run_op("clear", target_id=gpu), Ok(Bool(true)))

  session.dispose()
  surface.close()
}

///|
test "HostDom register_gpu_view fires surface lifecycle callbacks with element and handle" {
  let bundle = make_mock_canvas_dom_js()
  let doc : @Dom.Document = @JsRuntime.from_any(bundle.get_prop("doc"))
  let container : @Dom.Element = @JsRuntime.from_any(
    bundle.get_prop("container"),
  )
  let surface = DomNativeSurface::new(doc, container)
  let session = @UiHost.UiHostSession::new(
    surface.host_ops(),
    use_engine_layout=false,
  )
  let lifecycle : Array[String] = []
  register_gpu_view(
    surface,
    session,
    on_surface_ready=fn(ev) {
      lifecycle.push(
        "ready:\{ev.host_node_id}:\{ev.handle}:\{ev.pixel_width}x\{ev.pixel_height}",
      )
    },
    on_surface_resize=fn(ev) {
      lifecycle.push(
        "resize:\{ev.host_node_id}:\{ev.handle}:\{ev.pixel_width}x\{ev.pixel_height}",
      )
    },
    on_surface_destroy=fn(id, handle) {
      lifecycle.push("destroy:\{id}:\{handle}")
    },
  )

  session.begin_batch()
  let root = session.root_node().id
  let gpu = session.create_node(Custom("gpu"))
  session.set_raw_prop(gpu, "width", Num(120.0))
  session.set_raw_prop(gpu, "height", Num(80.0))
  session.set_raw_prop(gpu, "scale", Num(1.0))
  session.set_raw_prop(gpu, "handle", Num(7.0))
  session.insert_before(root, gpu)
  session.end_batch()

  let live_gpu = session.get_node(gpu).unwrap().node
  session.dispose()
  surface.close()

  assert_eq(lifecycle, [
    "ready:\{live_gpu}:7:120x80",
    "resize:\{live_gpu}:7:120x80",
    "destroy:\{live_gpu}:7",
  ])
}

///|
extern "js" fn enable_mock_hydration_dom_js(
  doc : @JsRuntime.Any,
  el : @JsRuntime.Any,
) -> Unit =
  #|(doc, el) => {
  #|  const wire = (n) => {
  #|    if (!n) return;
  #|    n.nodeType = 1;
  #|    if (!Object.getOwnPropertyDescriptor(n, "childNodes")) {
  #|      Object.defineProperty(n, "childNodes", { get: () => n.children });
  #|    }
  #|    if (typeof n.replaceChild !== "function") {
  #|      n.replaceChild = (next, prev) => {
  #|        const i = n.children.indexOf(prev);
  #|        if (i >= 0) {
  #|          next.parentNode = n;
  #|          prev.parentNode = null;
  #|          n.children[i] = next;
  #|        } else {
  #|          n.appendChild(next);
  #|        }
  #|        return prev;
  #|      };
  #|    }
  #|    if (Array.isArray(n.children)) {
  #|      for (const c of n.children) wire(c);
  #|    }
  #|  };
  #|  if (doc && typeof doc.createElement === "function" && !doc.__wiredHydrate) {
  #|    const origCreate = doc.createElement.bind(doc);
  #|    doc.createElement = (tag) => {
  #|      const created = origCreate(tag);
  #|      wire(created);
  #|      return created;
  #|    };
  #|    doc.__wiredHydrate = true;
  #|  }
  #|  wire(el);
  #|}

///|
test "HostDom hydration reconciles SSR gpu canvas into single live canvas element" {
  let bundle = make_mock_canvas_dom_js()
  let doc : @Dom.Document = @JsRuntime.from_any(bundle.get_prop("doc"))
  let container : @Dom.Element = @JsRuntime.from_any(
    bundle.get_prop("container"),
  )
  enable_mock_hydration_dom_js(doc.as_any(), container.as_any())
  let ssr_canvas = create_el_or_abort(doc, "canvas")
  ssr_canvas.set_class_name("uin-custom")
  set_attr_safe(ssr_canvas, "data-gpu-surface", "true")
  ignore(container.append_child(ssr_canvas.as_node())) catch {
    _ => ()
  }
  let (surface, session) = hydrate_session(doc, container, fn(s, sess) {
    register_gpu_view(s, sess)
    let gpu = sess.create_node(Custom("gpu"))
    sess.set_raw_prop(gpu, "width", Num(160.0))
    sess.set_raw_prop(gpu, "height", Num(90.0))
    sess.insert_before(0, gpu)
  })
  let kids = dom_child_elements_raw_js(container.as_any())
  assert_eq(kids.length(), 1)
  assert_eq(dom_tag_lower_js(kids[0].as_any()), "canvas")
  assert_eq(kids[0].get_attribute("data-gpu-surface"), Some("true"))
  session.dispose()
  surface.close()
}
