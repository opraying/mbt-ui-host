///|
fn[Node] UiHostSession::vp_breakpoint_node_count(
  self : UiHostSession[Node],
) -> Int32 {
  self.viewport_dep_counts().0
}

///|
fn[Node] UiHostSession::vp_unit_node_count(self : UiHostSession[Node]) -> Int32 {
  self.viewport_dep_counts().1
}

///|
fn make_wb_style_host() -> (
  @UiHostCore.HostOps[Int32],
  Map[Int32, @FabricStyle.NodeVisuals],
  Ref[Int32],
) {
  let next_id : Ref[Int32] = Ref(1)
  let visuals : Map[Int32, @FabricStyle.NodeVisuals] = Map([])
  let patch_count : Ref[Int32] = Ref(0)
  let ops : @UiHostCore.HostOps[Int32] = @UiHostCore.HostOps::make(
    root_node=fn() { 0 },
    create_node=fn(_kind) {
      let id = next_id.val
      next_id.val += 1
      id
    },
    insert_before=fn(_p, _c, _a) { () },
    detach_node=fn(_c) { () },
    destroy_node=fn(id) { visuals.remove(id) },
    set_prop=fn(_id, _prop) { () },
    set_listener=fn(_id, _cb) { () },
    run_host_effect=fn(_k, _t, _a) { "" },
    set_window_title=fn(_t) { () },
    apply_visuals=fn(id, vis, _patch) {
      visuals[id] = vis
      patch_count.val += 1
    },
    viewport_size=fn() { (640.0, 480.0, 1.0) },
  )
  (ops, visuals, patch_count)
}

///|
test "G-01 keep_alive warm unpark: O(1) fast path skips unchanged nested descendants for styled and unstyled wrappers" {
  let base_design = @TailwindTokens.cupertino_glass_design_system().extend_spec(
    name="wb-warm-base",
    tokens_patch={
      ..@TailwindTokens.DesignTokensPatch::empty(),
      light: Some(
        Map([("primary", @TailwindTokens.rgba_u32(0, 122, 255, a=255))]),
      ),
      radii: Some(Map([("md", 8.0)])),
    },
  )
  let rose_design = base_design.extend_spec(name="wb-warm-rose", tokens_patch={
    ..@TailwindTokens.DesignTokensPatch::empty(),
    light: Some(
      Map([("primary", @TailwindTokens.rgba_u32(225, 29, 72, a=255))]),
    ),
    radii: Some(Map([("md", 0.0)])),
  })

  let (ops, visuals, patch_count) = make_wb_style_host()
  let session = UiHostSession::new(ops, design=base_design)

  session.begin_batch()
  let root_col = session.create_node(VStack)
  session.set_class(root_col, "flex flex-col w-full h-full")
  session.insert_before(session.root_id(), root_col)

  // Styled keep_alive tab root with 20 cards x 20 buttons inside
  let tab_b = session.create_node(VStack)
  session.set_class(tab_b, "flex flex-col")
  let panel_b = session.create_node(VStack)
  session.set_class(panel_b, "flex flex-col gap-2")
  session.insert_before(root_col, tab_b)
  session.insert_before(tab_b, panel_b)

  let cards : Array[Int32] = []
  let buttons : Array[Int32] = []
  for _i in 0..<20 {
    let card = session.create_node(VStack)
    session.set_class(card, "flex flex-row p-2 bg-white rounded-md")
    let btn = session.create_node(RowButton)
    session.set_class(btn, "h-8 w-[100px] bg-primary rounded-md")
    session.insert_before(panel_b, card)
    session.insert_before(card, btn)
    cards.push(card)
    buttons.push(btn)
  }

  // Unstyled keep_alive wrapper with 10 nested labels inside
  let tab_c = session.create_node(VStack)
  let panel_c = session.create_node(VStack)
  session.set_class(panel_c, "flex flex-col")
  session.insert_before(root_col, tab_c)
  session.insert_before(tab_c, panel_c)
  let labels_c : Array[Int32] = []
  for i in 0..<10 {
    let lbl = session.create_node(Label)
    session.set_prop(lbl, Text("Item \{i}"))
    session.set_class(lbl, "text-sm bg-primary")
    session.insert_before(panel_c, lbl)
    labels_c.push(lbl)
  }
  session.end_batch()

  let epoch0 = session.style_epoch()
  assert_eq(session.get_node(tab_b).unwrap().last_style_epoch, epoch0)
  assert_eq(session.get_node(panel_b).unwrap().last_style_epoch, epoch0)
  assert_eq(session.get_node(buttons[0]).unwrap().last_style_epoch, epoch0)
  assert_eq(session.get_node(tab_c).unwrap().last_style_epoch, epoch0)
  assert_eq(session.get_node(labels_c[0]).unwrap().last_style_epoch, epoch0)

  // Park both tabs and flush with NO global theme/token/viewport change
  session.begin_batch()
  session.detach_node(tab_b)
  session.detach_node(tab_c)
  session.end_batch()
  assert_eq(session.style_epoch(), epoch0)

  // Stamp sentinel `last_pos_mask` on every nested descendant inside both tabs.
  // Any call to `resolve_single_styled_node` (or unstyled resolution) overwrites
  // `last_pos_mask` with the real positional bitmask, so retaining `0x5A5AU`
  // proves G-01 skipped the subtree in O(1).
  let sentinel : UInt32 = 0x5A5AU
  session.get_node(tab_b).unwrap().last_pos_mask = sentinel
  session.get_node(panel_b).unwrap().last_pos_mask = sentinel
  for id in cards {
    session.get_node(id).unwrap().last_pos_mask = sentinel
  }
  for id in buttons {
    session.get_node(id).unwrap().last_pos_mask = sentinel
  }
  session.get_node(panel_c).unwrap().last_pos_mask = sentinel
  for id in labels_c {
    session.get_node(id).unwrap().last_pos_mask = sentinel
  }
  patch_count.val = 0

  // Warm unpark: epoch unchanged -> O(1) fast path skips ALL nested descendants!
  session.begin_batch()
  session.insert_before(root_col, tab_b)
  session.insert_before(root_col, tab_c)
  session.end_batch()

  assert_eq(session.style_epoch(), epoch0)
  assert_eq(patch_count.val, 0)
  // Tab B root itself resolved (O(1)), while panel_b + 20 cards + 20 buttons were skipped
  assert_true(session.get_node(tab_b).unwrap().last_pos_mask != sentinel)
  assert_eq(session.get_node(panel_b).unwrap().last_pos_mask, sentinel)
  for id in cards {
    assert_eq(session.get_node(id).unwrap().last_pos_mask, sentinel)
  }
  for id in buttons {
    assert_eq(session.get_node(id).unwrap().last_pos_mask, sentinel)
  }
  // Unstyled wrapper Tab C also preserved O(1) skip for panel_c + 10 labels
  assert_eq(session.get_node(panel_c).unwrap().last_pos_mask, sentinel)
  for id in labels_c {
    assert_eq(session.get_node(id).unwrap().last_pos_mask, sentinel)
  }

  // Now park Tab B, bump theme epoch, and unpark Tab B -> ALL nested descendants MUST restyle!
  session.begin_batch()
  session.detach_node(tab_b)
  session.end_batch()
  session.set_design_system(rose_design)
  let epoch1 = session.style_epoch()
  assert_eq(epoch1, epoch0 + 1UL)
  assert_eq(session.get_node(tab_b).unwrap().last_style_epoch, epoch0)

  session.begin_batch()
  session.insert_before(root_col, tab_b)
  session.end_batch()

  assert_eq(session.get_node(tab_b).unwrap().last_style_epoch, epoch1)
  assert_eq(session.get_node(panel_b).unwrap().last_style_epoch, epoch1)
  assert_true(session.get_node(panel_b).unwrap().last_pos_mask != sentinel)
  for id in cards {
    let n = session.get_node(id).unwrap()
    assert_eq(n.last_style_epoch, epoch1)
    assert_true(n.last_pos_mask != sentinel)
  }
  for id in buttons {
    let n = session.get_node(id).unwrap()
    assert_eq(n.last_style_epoch, epoch1)
    assert_true(n.last_pos_mask != sentinel)
    let vis = visuals.get(n.node).unwrap()
    assert_eq(vis.view.background.r(), 225)
    assert_eq(vis.view.background.g(), 29)
    assert_eq(vis.view.background.b(), 72)
  }

  session.dispose()
}

///|
test "G-01 keep_alive nested double-park: epoch advances independently per unparked subtree" {
  let base_design = @TailwindTokens.cupertino_glass_design_system().extend_spec(
    name="wb-dp-base",
    tokens_patch={
      ..@TailwindTokens.DesignTokensPatch::empty(),
      light: Some(
        Map([("primary", @TailwindTokens.rgba_u32(0, 122, 255, a=255))]),
      ),
    },
  )
  let updated_design = base_design.extend_spec(name="wb-dp-rose", tokens_patch={
    ..@TailwindTokens.DesignTokensPatch::empty(),
    light: Some(
      Map([("primary", @TailwindTokens.rgba_u32(225, 29, 72, a=255))]),
    ),
  })

  let (ops, visuals, _patch_count) = make_wb_style_host()
  let session = UiHostSession::new(ops, design=base_design)

  session.begin_batch()
  let root_col = session.create_node(VStack)
  session.set_class(root_col, "flex flex-col")
  let tab_b = session.create_node(VStack)
  session.set_class(tab_b, "flex flex-col")
  let panel = session.create_node(VStack)
  session.set_class(panel, "flex flex-col")
  let sibling_wrap = session.create_node(VStack)
  session.set_class(sibling_wrap, "flex flex-col")
  let sibling_leaf = session.create_node(RowButton)
  session.set_class(sibling_leaf, "bg-primary")
  let sub_panel_c = session.create_node(VStack)
  session.set_class(sub_panel_c, "flex flex-col")
  let deep_leaf = session.create_node(RowButton)
  session.set_class(deep_leaf, "bg-primary")

  session.insert_before(session.root_id(), root_col)
  session.insert_before(root_col, tab_b)
  session.insert_before(tab_b, panel)
  session.insert_before(panel, sibling_wrap)
  session.insert_before(sibling_wrap, sibling_leaf)
  session.insert_before(panel, sub_panel_c)
  session.insert_before(sub_panel_c, deep_leaf)
  session.end_batch()

  let epoch0 = session.style_epoch()

  // Double-park: detach inner sub_panel_c, then detach outer tab_b
  session.begin_batch()
  session.detach_node(sub_panel_c)
  session.end_batch()
  session.begin_batch()
  session.detach_node(tab_b)
  session.end_batch()

  // Update theme -> epoch1 while both parked
  session.set_design_system(updated_design)
  let epoch1 = session.style_epoch()
  assert_eq(epoch1, epoch0 + 1UL)

  // Unpark outer tab_b -> tab_b + sibling_leaf reach epoch1; still-parked sub_panel_c stays epoch0
  session.begin_batch()
  session.insert_before(root_col, tab_b)
  session.end_batch()
  assert_eq(session.get_node(tab_b).unwrap().last_style_epoch, epoch1)
  assert_eq(session.get_node(sibling_leaf).unwrap().last_style_epoch, epoch1)
  assert_eq(session.get_node(sub_panel_c).unwrap().last_style_epoch, epoch0)
  assert_eq(session.get_node(deep_leaf).unwrap().last_style_epoch, epoch0)

  // Stamp sentinel on already-updated sibling_leaf before unparking sub_panel_c
  let sentinel : UInt32 = 0x5A5AU
  session.get_node(sibling_leaf).unwrap().last_pos_mask = sentinel

  // Unpark inner sub_panel_c -> sub_panel_c + deep_leaf advance to epoch1 & get new accent,
  // while clean sibling_leaf stays untouched (G-01 O(1) skip)!
  session.begin_batch()
  session.insert_before(panel, sub_panel_c)
  session.end_batch()

  assert_eq(session.get_node(sub_panel_c).unwrap().last_style_epoch, epoch1)
  assert_eq(session.get_node(deep_leaf).unwrap().last_style_epoch, epoch1)
  let deep_vis = visuals.get(session.get_node(deep_leaf).unwrap().node).unwrap()
  assert_eq(deep_vis.view.background.r(), 225)
  assert_eq(deep_vis.view.background.g(), 29)
  assert_eq(deep_vis.view.background.b(), 72)
  assert_eq(session.get_node(sibling_leaf).unwrap().last_pos_mask, sentinel)

  session.dispose()
}
