///|
fn fuzz_xorshift32(state : Ref[UInt]) -> UInt {
  let mut x = state.val
  x = x ^ (x << 13)
  x = x ^ (x >> 17)
  x = x ^ (x << 5)
  state.val = x
  x
}

///|
let fuzz_kinds : Array[@UiHostCore.NativeKind] = [
  VStack,
  HStack,
  ZStack,
  Grid,
  Spacer,
  Label,
  Paragraph,
  Button,
  RowButton,
  TextField,
  SearchField,
  Checkbox,
  Switch,
  Slider,
  Segmented,
  MenuButton,
  Popover,
  Scroll,
  Image,
]

///|
test "fuzz: deterministic PRNG 2500-op widget churn & recycle invariants" {
  let surface = AppKitSurface::new_headless(width=1280.0, height=800.0)
  let rng : Ref[UInt] = { val: 0x13579BDFU }
  let live_ids : Array[Int32] = []
  let recycled : Array[Array[Int32]] = []
  for _i = 0; _i < fuzz_kinds.length(); _i = _i + 1 {
    recycled.push([])
  }
  let default_vis = @FabricStyle.NodeVisuals::default()
  let empty_patch = @FabricStyle.VisualPatch::empty()
  let styled_vis : @FabricStyle.NodeVisuals = {
    ..default_vis,
    view: {
      ..default_vis.view,
      background: @TailwindTokens.RgbaColor::from_u32(0x336699FFU),
      opacity: 0.85,
      clips: true,
      corner_radii: Some(
        @TailwindTokens.CornerRadiiSpec::all(6.0, curve=Continuous),
      ),
      border_sides: Some(
        @TailwindTokens.BorderSides::uniform(1.0, 0x224466FFU),
      ),
    },
  }
  let sys_vis : @FabricStyle.NodeVisuals = {
    ..default_vis,
    chrome_mode: System(@FabricStyle.SystemChromeSpec::new(Switch)),
  }

  let mut rss_epoch1 : UInt64 = 0UL
  let mut rss_epoch3 : UInt64 = 0UL

  for step = 0; step < 2500; step = step + 1 {
    if step % 100 == 0 {
      @Objc2Runtime.autoreleasepool(fn() {
        surface.commit()
      })
    }
    if step == 800 {
      rss_epoch1 = @Objc2Runtime.rss_bytes()
    }
    let op = (fuzz_xorshift32(rng) % 10U).reinterpret_as_int()
    if op < 4 || live_ids.length() < 20 {
      // Create or reuse recycled node
      let kind_idx = (fuzz_xorshift32(rng) % fuzz_kinds.length().reinterpret_as_uint()).reinterpret_as_int()
      let kind = fuzz_kinds[kind_idx]
      let id = if !recycled[kind_idx].is_empty() {
        let rid = recycled[kind_idx].pop().unwrap()
        surface.on_reuse_recycled(kind, rid)
        rid
      } else {
        surface.create_node(kind)
      }
      live_ids.push(id)
      // Attach to root or a random container
      let parent_id = if live_ids.length() > 3 && (fuzz_xorshift32(rng) % 2U) == 0U {
        let pidx = (fuzz_xorshift32(rng) % live_ids.length().reinterpret_as_uint()).reinterpret_as_int()
        let cand = live_ids[pidx]
        match surface.nodes.get(cand) {
          Some(pn) if cand != id &&
            (
              pn.kind == VStack ||
              pn.kind == HStack ||
              pn.kind == ZStack ||
              pn.kind == Grid ||
              pn.kind == Scroll
            ) => cand
          _ => 0
        }
      } else {
        0
      }
      surface.insert_before(parent_id, id, None)
      surface.set_prop(id, TestId("fuzz-\{step}"))
      surface.set_prop(id, Text("Item \{step}"))
      if kind == Segmented || kind == MenuButton {
        surface.set_prop(id, Items([("a", "Alpha"), ("b", "Beta")]))
        surface.set_prop(id, Selected("a"))
      }
      surface.apply_visuals(id, default_vis, empty_patch)
      surface.set_frame(id, 4.0, 4.0, 120.0, 28.0)
    } else if op < 7 {
      // Mutate props / visuals / measure / frame on an existing node
      let idx = (fuzz_xorshift32(rng) % live_ids.length().reinterpret_as_uint()).reinterpret_as_int()
      let id = live_ids[idx]
      let mut_op = (fuzz_xorshift32(rng) % 6U).reinterpret_as_int()
      match mut_op {
        0 => {
          surface.set_prop(id, Text("Updated \{step}"))
          surface.set_prop(id, ClassName("text-sm font-medium"))
          surface.set_prop(id, Disabled(step % 2 == 0))
        }
        1 => {
          let vis = match step % 3 {
            0 => default_vis
            1 => styled_vis
            _ => sys_vis
          }
          surface.apply_visuals(id, vis, empty_patch)
        }
        2 => {
          let avail : Double? = if step % 2 == 0 { Some(100.0) } else { None }
          let sz = surface.measure_leaf(id, avail, None)
          assert_true(sz.0.is_finite() && sz.1.is_finite())
          assert_true(sz.0 >= 0.0 && sz.1 >= 0.0)
        }
        3 => {
          let w = ((fuzz_xorshift32(rng) % 200U).to_double() + 10.0)
          let h = ((fuzz_xorshift32(rng) % 80U).to_double() + 10.0)
          surface.set_frame(id, 8.0, 8.0, w, h)
        }
        4 => {
          surface.set_prop(id, Opacity(0.75))
          surface.set_prop(
            id,
            Padding(
              @UiHostCore.Insets::make(
                top=4.0,
                right=6.0,
                bottom=4.0,
                left=6.0,
              ),
            ),
          )
        }
        _ => {
          surface.set_prop(id, Checked(step % 2 == 0))
          surface.set_prop(id, NumValue(0.5))
          surface.set_prop(id, Placeholder("Search..."))
        }
      }
    } else {
      // Recycle or destroy a random node
      let idx = (fuzz_xorshift32(rng) % live_ids.length().reinterpret_as_uint()).reinterpret_as_int()
      let id = live_ids.remove(idx)
      match surface.nodes.get(id) {
        Some(n) => {
          let kind = n.kind
          // Detach children first so live_ids stays consistent
          let child_ids = n.logical_children.copy()
          for cid in child_ids {
            surface.detach_node(cid)
            surface.insert_before(0, cid, None)
          }
          if surface.should_recycle(kind, id) &&
            (fuzz_xorshift32(rng) % 2U) == 0U {
            surface.detach_node(id)
            surface.prepare_for_recycle(kind, id)
            let mut kidx = 0
            for i = 0; i < fuzz_kinds.length(); i = i + 1 {
              if fuzz_kinds[i] == kind {
                kidx = i
                break
              }
            }
            recycled[kidx].push(id)
          } else {
            surface.destroy_node(id)
          }
        }
        None => ()
      }
    }
  }

  surface.commit()
  rss_epoch3 = @Objc2Runtime.rss_bytes()

  // Destroy all remaining live and recycled nodes
  for id in live_ids {
    surface.destroy_node(id)
  }
  for pool in recycled {
    for id in pool {
      surface.destroy_node(id)
    }
  }
  surface.commit()

  assert_eq(surface.nodes.length(), 1)
  assert_eq(surface.by_testid.length(), 0)
  assert_eq(surface.hovered_nodes.length(), 0)
  assert_eq(surface.pending_attaches.length(), 0)
  assert_eq(surface.pending_scrolls.length(), 0)
  assert_eq(surface.pending_reveals.length(), 0)
  assert_eq(overflow_hit_views.length(), 0)
  assert_eq(pan_container_handlers.length(), 0)
  let rss_delta = rss_epoch3.reinterpret_as_int64() - rss_epoch1.reinterpret_as_int64()
  println(
    "FUZZ_HOSTAPPKIT 2500 ops ok: rss_epoch1=\{rss_epoch1} rss_epoch3=\{rss_epoch3} delta=\{rss_delta}B",
  )
  surface.close()
}
