/// - **Overlay**: c-procedural — Persistent `@Taffy.LayoutTree` incremental layout engine, sub-layout passes for `Scroll`/`Popover`, cumulative device-pixel rounding, and frame diffing.

///|
priv struct FrameAnim[Node] {
  live : HostNode[Node]
  from : @Taffy.Rect
  to : @Taffy.Rect
  mut elapsed_ms : Double
  duration_ms : Double
  easing : @UiHostCore.Easing
}

///|
priv struct LayoutEngine[Node] {
  tree : @Taffy.LayoutTree
  root_id : @Taffy.NodeId
  node_by_layout : Map[@Taffy.NodeId, HostNode[Node]]
  mut needs_layout : Bool
  /// Drop every container's layout cache on the next pass: the tree was last
  /// computed for something other than the viewport (`measure_content_size`),
  /// or the caller forces a relayout for a change Taffy was not told about.
  mut caches_poisoned : Bool
  mut children_dirty : Bool
  mut last_vw : Double
  mut last_vh : Double
  mut last_scale : Double
  mut last_safe_insets : @UiHostCore.Insets
  mut pending_layout_anim : @UiHostCore.LayoutAnimationConfig?
  mut pending_tx_anim : @UiHostCore.AnimTransition?
  mut reduce_motion : Bool
  mut active_pan_id : Int32?
  matched_exits : Map[String, @Taffy.Rect]
  active_frame_anims : Map[Int32, FrameAnim[Node]]
  pending_layout_reports : Array[(HostNode[Node], @Taffy.Rect)]
  mut layout_pass_count : Int32
}

///|
fn[Node] LayoutEngine::new(
  host : @UiHostCore.HostOps[Node],
) -> LayoutEngine[Node] {
  let tree = @Taffy.LayoutTree::new()
  let (vw, vh, scale) = (host.viewport_size)()
  let safe = (host.titlebar_safe_insets)()
  let root_style : @Taffy.LayoutStyle = {
    ..@Taffy.LayoutStyle::default(),
    display: Flex,
    flex_direction: Column,
    align_items: Stretch,
    width: Length(vw),
    height: Length(vh),
  }
  let root_id = tree.new_leaf(root_style)
  {
    tree,
    root_id,
    node_by_layout: Map([]),
    needs_layout: true,
    caches_poisoned: true,
    children_dirty: true,
    last_vw: vw,
    last_vh: vh,
    last_scale: scale,
    last_safe_insets: safe,
    pending_layout_anim: None,
    pending_tx_anim: None,
    reduce_motion: false,
    active_pan_id: None,
    matched_exits: Map([]),
    active_frame_anims: Map([]),
    pending_layout_reports: [],
    layout_pass_count: 0,
  }
}

///|
fn[Node] resolve_node_frame_transition(
  engine : LayoutEngine[Node],
  live : HostNode[Node],
  layout_anim : @UiHostCore.LayoutAnimationConfig?,
) -> @UiHostCore.AnimTransition? {
  if engine.reduce_motion || engine.active_pan_id == Some(live.id) {
    return None
  }
  let (view_tr, view_layout) = node_view_motion_transition(live.props)
  match view_tr {
    Some(Immediate) => None
    Some(tr) if view_layout => Some(tr)
    _ => {
      match live.committed_visuals {
        Some(vis) if vis.transition_layout =>
          match tailwind_visuals_transition(vis) {
            Some(Immediate) => return None
            Some(tr) => return Some(tr)
            None => ()
          }
        _ => ()
      }
      match engine.pending_tx_anim {
        Some(Immediate) => None
        Some(tr) => Some(tr)
        None =>
          match layout_anim {
            Some(cfg) if cfg.duration_ms > 0.0 => Some(cfg.to_transition())
            _ => None
          }
      }
    }
  }
}

///|
fn[Node] apply_node_frame(
  host : @UiHostCore.HostOps[Node],
  live : HostNode[Node],
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Unit {
  (host.set_frame)(live.node, x, y, w, h)
  match live.kind {
    Custom(name) =>
      match host.custom_views.get(name) {
        Some(spec) => (spec.set_frame)(live.node, x, y, w, h)
        None => ()
      }
    _ => ()
  }
}

///|
fn[Node] sample_frame_anim(
  anim : FrameAnim[Node],
  scale : Double,
) -> @Taffy.Rect {
  if anim.duration_ms <= 0.0 || anim.elapsed_ms >= anim.duration_ms {
    return anim.to
  }
  let t = anim.easing.eval(anim.elapsed_ms / anim.duration_ms)
  @Taffy.Rect::new(
    x=@Taffy.round_points_to_device(
      anim.from.x + (anim.to.x - anim.from.x) * t,
      scale,
    ),
    y=@Taffy.round_points_to_device(
      anim.from.y + (anim.to.y - anim.from.y) * t,
      scale,
    ),
    w=@Taffy.round_points_to_device(
      anim.from.w + (anim.to.w - anim.from.w) * t,
      scale,
    ),
    h=@Taffy.round_points_to_device(
      anim.from.h + (anim.to.h - anim.from.h) * t,
      scale,
    ),
  )
}

///|
fn[Node] step_frame_animations(
  host : @UiHostCore.HostOps[Node],
  engine : LayoutEngine[Node],
  dt_ms : Double,
) -> Bool {
  if engine.active_frame_anims.is_empty() {
    return false
  }
  let scale = engine.last_scale
  let done_ids : Array[Int32] = []
  for id, anim in engine.active_frame_anims {
    if anim.live.disposed {
      done_ids.push(id)
      continue
    }
    anim.elapsed_ms += dt_ms
    if anim.duration_ms <= 0.0 || anim.elapsed_ms >= anim.duration_ms {
      apply_node_frame(
        host,
        anim.live,
        anim.to.x,
        anim.to.y,
        anim.to.w,
        anim.to.h,
      )
      done_ids.push(id)
    } else {
      let t = anim.easing.eval(anim.elapsed_ms / anim.duration_ms)
      let x = @Taffy.round_points_to_device(
        anim.from.x + (anim.to.x - anim.from.x) * t,
        scale,
      )
      let y = @Taffy.round_points_to_device(
        anim.from.y + (anim.to.y - anim.from.y) * t,
        scale,
      )
      let w = @Taffy.round_points_to_device(
        anim.from.w + (anim.to.w - anim.from.w) * t,
        scale,
      )
      let h = @Taffy.round_points_to_device(
        anim.from.h + (anim.to.h - anim.from.h) * t,
        scale,
      )
      apply_node_frame(host, anim.live, x, y, w, h)
    }
  }
  for id in done_ids {
    engine.active_frame_anims.remove(id)
  }
  !engine.active_frame_anims.is_empty()
}

///|
fn is_layout_style_prop(key : String) -> Bool {
  match key {
    "padding"
    | "spacing"
    | "grow"
    | "flex_grow"
    | "flex_shrink"
    | "fill_cross"
    | "align"
    | "justify"
    | "wrap"
    | "width"
    | "height"
    | "min_width"
    | "max_width"
    | "min_height"
    | "max_height"
    | "vertical"
    | "horizontal"
    | "sticky"
    | "grid_columns"
    | "grid_rows"
    | "row_gap"
    | "column_gap"
    | "titlebar_safe_area"
    | "anchor_width"
    | "open"
    | "chrome" => true
    _ => false
  }
}

///|
fn is_layout_content_prop(key : String) -> Bool {
  match key {
    "text"
    | "title"
    | "value"
    | "placeholder"
    | "symbol"
    | "image_source"
    | "image_fit"
    | "checked"
    | "items"
    | "text_role"
    | "font_size"
    | "font_weight"
    | "custom:__rich_runs"
    | "custom:__rich_resolved"
    | "chrome" => true
    _ => false
  }
}

///|
fn[Node] leaf_context_text(live : HostNode[Node]) -> String {
  match live.props.get("text") {
    Some(Text(s)) => s
    _ =>
      match live.props.get("title") {
        Some(Title(s)) => s
        _ =>
          match live.props.get("value") {
            Some(Value(s)) => s
            _ =>
              match live.props.get("placeholder") {
                Some(Placeholder(s)) => s
                _ =>
                  match live.props.get("symbol") {
                    Some(Symbol(s)) => s
                    _ => ""
                  }
              }
          }
      }
  }
}

///|
fn[Node] attach_layout_node(
  engine : LayoutEngine[Node],
  live : HostNode[Node],
) -> Unit {
  let lid = if live.kind.is_container() && live.kind != Popover {
    engine.tree.new_leaf(@Taffy.LayoutStyle::default())
  } else {
    engine.tree.new_leaf_with_context(
      @Taffy.LayoutStyle::default(),
      @Taffy.LeafContext::new(text=leaf_context_text(live)),
    )
  }
  live.layout_id = Some(lid)
  engine.node_by_layout[lid] = live
  if live.kind == Scroll || live.kind == Popover {
    let sub_id = engine.tree.new_leaf(@Taffy.LayoutStyle::default())
    live.sub_layout_id = Some(sub_id)
  }
  live.style_dirty = true
  live.content_dirty = true
  engine.needs_layout = true
}

///|
fn[Node] detach_layout_node(
  engine : LayoutEngine[Node],
  live : HostNode[Node],
) -> Unit {
  engine.active_frame_anims.remove(live.id)
  match live.sub_layout_id {
    Some(sid) => {
      engine.tree.remove(sid)
      live.sub_layout_id = None
    }
    None => ()
  }
  match live.layout_id {
    Some(lid) => {
      engine.node_by_layout.remove(lid)
      engine.tree.remove(lid)
      live.layout_id = None
    }
    None => ()
  }
  live.last_frame = None
  live.last_scroll_size = None
  live.last_popover_size = None
  engine.children_dirty = true
  engine.needs_layout = true
}

///|
fn[Node] sync_layout_children(
  engine : LayoutEngine[Node],
  parent_lid : @Taffy.NodeId,
  children : Array[HostNode[Node]],
) -> Unit {
  let next_ids : Array[@Taffy.NodeId] = Array(capacity=children.length())
  for c in children {
    match c.layout_id {
      Some(cid) => next_ids.push(cid)
      None => ()
    }
  }
  let prev_ids = engine.tree.children(parent_lid)
  let mut same = prev_ids.length() == next_ids.length()
  if same {
    for i in 0..<next_ids.length() {
      if prev_ids[i] != next_ids[i] {
        same = false
        break
      }
    }
  }
  if !same {
    engine.tree.set_children(parent_lid, next_ids)
    engine.needs_layout = true
  }
}

///|
fn map_grid_tracks(
  tracks : Array[@UiHostCore.GridTrack],
) -> Array[@Taffy.GridTrackSize] {
  let out : Array[@Taffy.GridTrackSize] = Array(capacity=tracks.length())
  for t in tracks {
    match t {
      Px(v) => out.push(@Taffy.GridTrackSize::length(v))
      Fr(v) => out.push(@Taffy.GridTrackSize::fr(v))
      Percent(v) => out.push(@Taffy.GridTrackSize::percent(v))
      Auto => out.push(@Taffy.GridTrackSize::auto())
      MinMaxPxFr(min_px, max_fr) =>
        out.push(@Taffy.GridTrackSize::minmax(Length(min_px), Fr(max_fr)))
    }
  }
  out
}

///|
/// Lower a node without a pre-resolved Fabric `class`/`chrome` style through
/// `base_patch_from_legacy_props` + `@FabricStyle.to_taffy_style` so there is
/// only ONE Taffy lowering pipeline across styled and unstyled nodes.
fn[Node] fabric_base_layout(live : HostNode[Node]) -> @Taffy.LayoutStyle {
  let props = live.props
  let base = @FabricStyle.to_taffy_style(
    @Tailwind.ResolvedStyle::default(),
    base_patch?=base_patch_from_legacy_props(live.kind, props),
    default_row=default_row_for_kind(live.kind, props),
  )
  let mut display = base.display
  let mut width = base.width
  let mut height = base.height
  let mut flex_grow = base.flex_grow
  let mut align_self = base.align_self
  let mut align_content = base.align_content
  let mut grid_template_columns = base.grid_template_columns
  let mut grid_template_rows = base.grid_template_rows
  if live.kind == Popover {
    width = match props.get("anchor_width") {
      Some(AnchorWidth(v)) => Length(v)
      _ => Auto
    }
    height = Auto
  } else {
    if props.get("width") is Some(Width(v)) {
      width = Length(v)
    } else if live.kind.is_container() && props.contains("max_width") {
      width = Percent(1.0)
    }
    if props.get("height") is Some(Height(v)) {
      height = Length(v)
    }
  }
  if live.kind == Spacer &&
    !props.contains("flex_grow") &&
    !props.contains("grow") {
    flex_grow = 1.0
  }
  if live.kind == Grid {
    display = Grid
    grid_template_columns = match props.get("grid_columns") {
      Some(GridColumns(cols)) => map_grid_tracks(cols)
      _ => []
    }
    grid_template_rows = match props.get("grid_rows") {
      Some(GridRows(rows)) => map_grid_tracks(rows)
      _ => []
    }
    align_content = base.justify_content
  } else if live.kind == Divider {
    let is_vert = props.get("vertical") is Some(Vertical(true))
    if is_vert {
      if !props.contains("width") {
        width = Length(1.0)
      }
    } else if !props.contains("height") {
      height = Length(1.0)
    }
    align_self = Some(Stretch)
  }
  let min_width = if base.min_width == Auto {
    @Taffy.Dimension::Length(0.0)
  } else {
    base.min_width
  }
  let min_height = if base.min_height == Auto {
    @Taffy.Dimension::Length(0.0)
  } else {
    base.min_height
  }
  {
    ..base,
    display,
    width,
    height,
    min_width,
    min_height,
    flex_grow,
    align_self,
    align_content,
    grid_template_columns,
    grid_template_rows,
  }
}

///|
fn[Node] build_layout_style(
  live : HostNode[Node],
  parent_kind : @UiHostCore.NativeKind,
  parent_is_row : Bool,
  parent_align : @UiHostCore.Align,
  parent_pad : @Taffy.Edges,
  parent_main_definite : Bool,
  safe_insets : @UiHostCore.Insets,
) -> @Taffy.LayoutStyle {
  let base_style = match live.resolved_layout {
    Some(fabric_style) => fabric_style
    None => {
      let st = fabric_base_layout(live)
      let props = live.props
      let has_explicit_main = if parent_is_row {
        if live.kind == Popover {
          props.contains("anchor_width")
        } else {
          props.contains("width")
        }
      } else {
        live.kind != Popover && props.contains("height")
      }
      let flex_basis : @Taffy.Dimension = if st.flex_grow > 0.0 &&
        !has_explicit_main &&
        parent_main_definite &&
        parent_kind != Scroll &&
        parent_kind != Grid &&
        parent_kind != ZStack &&
        live.kind != Spacer {
        Length(0.0)
      } else {
        st.flex_basis
      }
      let flex_shrink : Double = match props.get("flex_shrink") {
        Some(FlexShrink(v)) => v
        _ =>
          if live.kind == Spacer || live.kind == Divider {
            0.0
          } else if st.flex_grow > 0.0 && parent_main_definite {
            1.0
          } else {
            0.0
          }
      }
      { ..st, flex_basis, flex_shrink, }
    }
  }
  let use_safe = live.props.get("titlebar_safe_area")
    is Some(TitlebarSafeArea(true))
  let mut need_copy = false
  let mut padding = base_style.padding
  if live.kind == Scroll || live.kind == Popover {
    padding = @Taffy.Edges::zero()
    need_copy = true
  } else if use_safe {
    padding = {
      top: base_style.padding.top + safe_insets.top,
      right: base_style.padding.right + safe_insets.right,
      bottom: base_style.padding.bottom + safe_insets.bottom,
      left: base_style.padding.left + safe_insets.left,
    }
    need_copy = true
  }
  let mut position = base_style.position
  let mut inset = base_style.inset
  if parent_kind == ZStack && base_style.position != Absolute {
    inset = match parent_align {
      Stretch =>
        {
          top: Length(parent_pad.top),
          right: Length(parent_pad.right),
          bottom: Length(parent_pad.bottom),
          left: Length(parent_pad.left),
        }
      Start | Center =>
        {
          top: Length(parent_pad.top),
          right: Auto,
          bottom: Auto,
          left: Length(parent_pad.left),
        }
      End =>
        {
          top: Auto,
          right: Length(parent_pad.right),
          bottom: Length(parent_pad.bottom),
          left: Auto,
        }
    }
    position = Absolute
    need_copy = true
  }
  if need_copy {
    { ..base_style, padding, position, inset, }
  } else {
    base_style
  }
}

///|
#inline(never)
fn resolved_layout_container_info(
  rl : @Taffy.LayoutStyle,
  use_safe : Bool,
  safe_insets : @UiHostCore.Insets,
) -> (Bool, Bool, Bool, @UiHostCore.Align, @Taffy.Edges) {
  let has_w = rl.width != Auto || rl.max_width != Auto
  let has_h = rl.height != Auto
  let is_row = rl.flex_direction == Row || rl.flex_direction == RowReverse
  let align : @UiHostCore.Align = match rl.align_items {
    FlexStart | Start => Start
    Center => Center
    FlexEnd | End => End
    _ => Stretch
  }
  let pad : @Taffy.Edges = if use_safe {
    {
      top: rl.padding.top + safe_insets.top,
      right: rl.padding.right + safe_insets.right,
      bottom: rl.padding.bottom + safe_insets.bottom,
      left: rl.padding.left + safe_insets.left,
    }
  } else {
    rl.padding
  }
  (has_w, has_h, is_row, align, pad)
}

///|
#inline(never)
fn[Node] sync_style_node(
  engine : LayoutEngine[Node],
  live : HostNode[Node],
  parent_kind : @UiHostCore.NativeKind,
  parent_is_row : Bool,
  parent_align : @UiHostCore.Align,
  parent_pad : @Taffy.Edges,
  parent_w_def : Bool,
  parent_h_def : Bool,
  parent_main_def : Bool,
  safe_insets : @UiHostCore.Insets,
  safe_changed : Bool,
  ancestor_changed : Bool,
) -> Unit {
  match live.layout_id {
    Some(lid) => {
      let needs_style_update = live.style_dirty ||
        ancestor_changed ||
        (safe_changed && live.props.contains("titlebar_safe_area"))
      if needs_style_update {
        let style = build_layout_style(
          live, parent_kind, parent_is_row, parent_align, parent_pad, parent_main_def,
          safe_insets,
        )
        engine.tree.set_style(lid, style)
        live.style_dirty = false
      }
      if live.content_dirty {
        if !live.kind.is_container() || live.kind == Popover {
          engine.tree.set_node_context(
            lid,
            Some(@Taffy.LeafContext::new(text=leaf_context_text(live))),
          )
        }
        live.content_dirty = false
      }
      if live.kind.is_container() {
        let cur_style = engine.tree.style(lid)
        let use_safe = live.props.get("titlebar_safe_area")
          is Some(TitlebarSafeArea(true))
        let (rl_w, rl_h, base_is_row, my_align, my_pad) = match
          live.resolved_layout {
          Some(rl) => resolved_layout_container_info(rl, use_safe, safe_insets)
          None => resolved_layout_container_info(cur_style, false, safe_insets)
        }
        let my_is_row = if live.kind == Scroll && live.resolved_layout is None {
          live.props.get("horizontal") is Some(Horizontal(true))
        } else {
          base_is_row
        }
        let has_w = live.props.contains("width") ||
          live.props.contains("max_width") ||
          rl_w
        let has_h = live.props.contains("height") || rl_h
        let has_grow = cur_style.flex_grow > 0.0
        let stretches_cross = parent_align == Stretch
        let my_w_def = if live.kind == Scroll {
          let horiz = match live.props.get("horizontal") {
            Some(Horizontal(true)) => true
            _ => false
          }
          !horiz && (has_w || parent_w_def)
        } else if live.kind == Popover {
          has_w
        } else if parent_is_row {
          has_w || (has_grow && parent_w_def)
        } else {
          has_w || (stretches_cross && parent_w_def)
        }
        let my_h_def = if live.kind == Scroll {
          let horiz = match live.props.get("horizontal") {
            Some(Horizontal(true)) => true
            _ => false
          }
          horiz && (has_h || parent_h_def)
        } else if live.kind == Popover {
          false
        } else if parent_is_row {
          has_h || (stretches_cross && parent_h_def)
        } else {
          has_h || (has_grow && parent_h_def)
        }
        sync_styles_tree(
          engine,
          live.children,
          live.kind,
          my_is_row,
          my_align,
          my_pad,
          my_w_def,
          my_h_def,
          safe_insets,
          safe_changed,
          needs_style_update,
        )
      }
    }
    None => ()
  }
}

///|
fn[Node] sync_styles_tree(
  engine : LayoutEngine[Node],
  nodes : Array[HostNode[Node]],
  parent_kind : @UiHostCore.NativeKind,
  parent_is_row : Bool,
  parent_align : @UiHostCore.Align,
  parent_pad : @Taffy.Edges,
  parent_w_def : Bool,
  parent_h_def : Bool,
  safe_insets : @UiHostCore.Insets,
  safe_changed : Bool,
  ancestor_changed : Bool,
) -> Unit {
  let parent_main_def = if parent_is_row { parent_w_def } else { parent_h_def }
  for live in nodes {
    sync_style_node(
      engine, live, parent_kind, parent_is_row, parent_align, parent_pad, parent_w_def,
      parent_h_def, parent_main_def, safe_insets, safe_changed, ancestor_changed,
    )
  }
}

///|
fn clamp_axis(val : Double, min_v : Double?, max_v : Double?) -> Double {
  let mut out = val
  match max_v {
    Some(hi) => if out > hi { out = hi }
    None => ()
  }
  match min_v {
    Some(lo) => if out < lo { out = lo }
    None => ()
  }
  if out < 0.0 {
    0.0
  } else {
    out
  }
}

///|
#inline(never)
fn[Node] measure_live_node(
  host : @UiHostCore.HostOps[Node],
  live : HostNode[Node],
  parent_w : Double?,
  parent_h : Double?,
  min_w : Double?,
  max_w : Double?,
  min_h : Double?,
  max_h : Double?,
  pad_w : Double,
  pad_h : Double,
  known_or_styled_w : Double?,
  known_or_styled_h : Double?,
) -> @Taffy.LayoutOutput {
  match live.kind {
    Spacer => {
      let w = match known_or_styled_w {
        Some(v) => v
        None => 0.0
      }
      let h = match known_or_styled_h {
        Some(v) => v
        None => 0.0
      }
      @Taffy.LayoutOutput::new(
        width=clamp_axis(w, min_w, max_w),
        height=clamp_axis(h, min_h, max_h),
      )
    }
    Divider => {
      let w = match known_or_styled_w {
        Some(v) => v
        None => 1.0
      }
      let h = match known_or_styled_h {
        Some(v) => v
        None => 1.0
      }
      @Taffy.LayoutOutput::new(
        width=clamp_axis(w, min_w, max_w),
        height=clamp_axis(h, min_h, max_h),
      )
    }
    Scroll => {
      let w = match known_or_styled_w {
        Some(v) => v
        None =>
          match parent_w {
            Some(v) => v
            None =>
              match max_w {
                Some(mw) => mw
                None => pad_w
              }
          }
      }
      let h = match known_or_styled_h {
        Some(v) => v
        None =>
          match parent_h {
            Some(v) => v
            None =>
              match max_h {
                Some(mh) => mh
                None => pad_h
              }
          }
      }
      @Taffy.LayoutOutput::new(
        width=clamp_axis(w, min_w, max_w),
        height=clamp_axis(h, min_h, max_h),
      )
    }
    RefreshControl => {
      let is_refreshing = match live.props.get("checked") {
        Some(Checked(true)) => true
        _ => false
      }
      let w = match known_or_styled_w {
        Some(v) => v
        None =>
          match parent_w {
            Some(v) => v
            None => 0.0
          }
      }
      let h = match known_or_styled_h {
        Some(v) => v
        None => if is_refreshing { 36.0 } else { 0.0 }
      }
      @Taffy.LayoutOutput::new(
        width=clamp_axis(w, min_w, max_w),
        height=clamp_axis(h, min_h, max_h),
      )
    }
    Custom(name) => {
      let (mw, mh) = match host.custom_views.get(name) {
        Some(spec) if live.children.is_empty() =>
          (spec.measure_leaf)(live.node, parent_w, parent_h)
        _ => (pad_w, pad_h)
      }
      let w = match known_or_styled_w {
        Some(v) => v
        None => mw
      }
      let h = match known_or_styled_h {
        Some(v) => v
        None => mh
      }
      @Taffy.LayoutOutput::new(
        width=clamp_axis(w, min_w, max_w),
        height=clamp_axis(h, min_h, max_h),
      )
    }
    VStack | HStack | ZStack | Grid | RowButton | Root => {
      let w = match known_or_styled_w {
        Some(v) => v
        None => pad_w
      }
      let h = match known_or_styled_h {
        Some(v) => v
        None => pad_h
      }
      @Taffy.LayoutOutput::new(
        width=clamp_axis(w, min_w, max_w),
        height=clamp_axis(h, min_h, max_h),
      )
    }
    _ => {
      let raw_avail_w : Double? = match known_or_styled_w {
        Some(v) => Some(v)
        None => parent_w
      }
      let eff_avail_w : Double? = match (raw_avail_w, max_w) {
        (Some(a), Some(m)) => Some(if a < m { a } else { m })
        (Some(a), None) => Some(a)
        (None, Some(m)) => Some(m)
        (None, None) => None
      }
      let raw_avail_h : Double? = match known_or_styled_h {
        Some(v) => Some(v)
        None => parent_h
      }
      let eff_avail_h : Double? = match (raw_avail_h, max_h) {
        (Some(a), Some(m)) => Some(if a < m { a } else { m })
        (Some(a), None) => Some(a)
        (None, Some(m)) => Some(m)
        (None, None) => None
      }
      let (mw, mh) = (host.measure_leaf)(live.node, eff_avail_w, eff_avail_h)
      let w = match known_or_styled_w {
        Some(v) => v
        None => mw
      }
      let h = match known_or_styled_h {
        Some(v) => v
        None => mh
      }
      @Taffy.LayoutOutput::new(
        width=clamp_axis(w, min_w, max_w),
        height=clamp_axis(h, min_h, max_h),
      ).with_first_baseline((host.leaf_baseline)(live.node))
    }
  }
}

///|
fn[Node] make_measure_fn(
  host : @UiHostCore.HostOps[Node],
  engine : LayoutEngine[Node],
) -> (
  @Taffy.LayoutInput,
  @Taffy.NodeId,
  @Taffy.LeafContext?,
  @Taffy.LayoutStyle,
) -> @Taffy.LayoutOutput {
  fn(
    input : @Taffy.LayoutInput,
    lid : @Taffy.NodeId,
    _ctx : @Taffy.LeafContext?,
    style : @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput {
    let parent_w = @Taffy.flex_available_definite(input.available.width)
    let parent_h = @Taffy.flex_available_definite(input.available.height)
    let styled_w = @Taffy.flex_resolve_dimension(style.width, parent_w)
    let styled_h = @Taffy.flex_resolve_dimension(style.height, parent_h)
    let min_w = @Taffy.flex_resolve_dimension(style.min_width, parent_w)
    let max_w = @Taffy.flex_resolve_dimension(style.max_width, parent_w)
    let min_h = @Taffy.flex_resolve_dimension(style.min_height, parent_h)
    let max_h = @Taffy.flex_resolve_dimension(style.max_height, parent_h)
    let pad_w = style.padding.horizontal()
    let pad_h = style.padding.vertical()
    let known_or_styled_w : Double? = match input.known_width {
      Some(v) => Some(v)
      None => styled_w
    }
    let known_or_styled_h : Double? = match input.known_height {
      Some(v) => Some(v)
      None => styled_h
    }
    match engine.node_by_layout.get(lid) {
      None => {
        let w = match known_or_styled_w {
          Some(v) => v
          None => pad_w
        }
        let h = match known_or_styled_h {
          Some(v) => v
          None => pad_h
        }
        @Taffy.LayoutOutput::new(
          width=clamp_axis(w, min_w, max_w),
          height=clamp_axis(h, min_h, max_h),
        )
      }
      Some(live) =>
        measure_live_node(
          host, live, parent_w, parent_h, min_w, max_w, min_h, max_h, pad_w, pad_h,
          known_or_styled_w, known_or_styled_h,
        )
    }
  }
}

///|
#inline(never)
fn[Node] post_adjust_grid_child(
  engine : LayoutEngine[Node],
  child : HostNode[Node],
  measure_fn : (
    @Taffy.LayoutInput,
    @Taffy.NodeId,
    @Taffy.LeafContext?,
    @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput,
) -> Unit {
  match child.layout_id {
    Some(cid) =>
      if child.kind.is_container() &&
        child.kind != Scroll &&
        child.kind != Popover &&
        !child.children.is_empty() {
        let cell = engine.tree.unrounded_layout(cid)
        engine.tree.cache_clear(cid)
        ignore(
          engine.tree.compute_child_layout(
            cid,
            @Taffy.LayoutInput::perform_layout_known(
              @Taffy.SizeSpace::definite(width=cell.width, height=cell.height),
              Some(cell.width),
              Some(cell.height),
            ),
            measure_fn,
          ),
        )
        let laid = engine.tree.unrounded_layout(cid)
        engine.tree.set_unrounded_layout(cid, { ..laid, x: cell.x, y: cell.y, })
      }
    None => ()
  }
}

///|
#inline(never)
fn[Node] post_adjust_node(
  engine : LayoutEngine[Node],
  live : HostNode[Node],
  measure_fn : (
    @Taffy.LayoutInput,
    @Taffy.NodeId,
    @Taffy.LeafContext?,
    @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput,
) -> Unit {
  match live.layout_id {
    Some(lid) => {
      if live.kind == Grid {
        // Re-layout container children inside Grid cells using the real host measurer.
        for child in live.children {
          post_adjust_grid_child(engine, child, measure_fn)
        }
      } else if live.kind == ZStack {
        match live.props.get("align") {
          Some(Align(Center)) => {
            let zbox = engine.tree.unrounded_layout(lid)
            let pad = engine.tree.style(lid).padding
            let inner_w = (zbox.width - pad.horizontal()).max(0.0)
            let inner_h = (zbox.height - pad.vertical()).max(0.0)
            for child in live.children {
              match child.layout_id {
                Some(cid) => {
                  let cb = engine.tree.unrounded_layout(cid)
                  engine.tree.set_unrounded_layout(cid, {
                    ..cb,
                    x: pad.left + (inner_w - cb.width) / 2.0,
                    y: pad.top + (inner_h - cb.height) / 2.0,
                  })
                }
                None => ()
              }
            }
          }
          _ => ()
        }
      }
      if live.kind != Scroll && live.kind != Popover {
        post_adjust_tree(engine, live.children, measure_fn)
      }
    }
    None => ()
  }
}

///|
fn[Node] post_adjust_tree(
  engine : LayoutEngine[Node],
  nodes : Array[HostNode[Node]],
  measure_fn : (
    @Taffy.LayoutInput,
    @Taffy.NodeId,
    @Taffy.LeafContext?,
    @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput,
) -> Unit {
  for live in nodes {
    post_adjust_node(engine, live, measure_fn)
  }
}

///|
fn[Node] apply_rounded_frames(
  host : @UiHostCore.HostOps[Node],
  engine : LayoutEngine[Node],
  nodes : Array[HostNode[Node]],
  rounded : Map[@Taffy.NodeId, @Taffy.LayoutBox],
  parent_abs_x : Double,
  parent_abs_y : Double,
  vw : Double,
  vh : Double,
  scale : Double,
  safe_insets : @UiHostCore.Insets,
  layout_anim : @UiHostCore.LayoutAnimationConfig?,
  measure_fn : (
    @Taffy.LayoutInput,
    @Taffy.NodeId,
    @Taffy.LeafContext?,
    @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput,
) -> Unit {
  for live in nodes {
    match live.layout_id {
      Some(lid) =>
        match rounded.get(lid) {
          Some(box_) => {
            let next_frame = @Taffy.Rect::new(
              x=box_.x,
              y=box_.y,
              w=box_.width,
              h=box_.height,
            )
            live.natural_frame = Some(next_frame)
            if live.has_events && live.last_reported_layout != Some(next_frame) {
              live.last_reported_layout = Some(next_frame)
              engine.pending_layout_reports.push((live, next_frame))
            }
            if live.last_frame != Some(next_frame) {
              let is_first_frame = live.last_frame is None
              let mut prev_frame = match
                engine.active_frame_anims.get(live.id) {
                Some(existing) => Some(sample_frame_anim(existing, scale))
                None => live.last_frame
              }
              let mut matched_tr : @UiHostCore.AnimTransition? = None
              if is_first_frame && !engine.reduce_motion {
                match node_matched_geometry_spec(live.props) {
                  Some((gid, mtr_opt)) =>
                    match engine.matched_exits.get(gid) {
                      Some(root_rect) => {
                        engine.matched_exits.remove(gid)
                        prev_frame = Some(
                          @Taffy.Rect::new(
                            x=root_rect.x - parent_abs_x,
                            y=root_rect.y - parent_abs_y,
                            w=root_rect.w,
                            h=root_rect.h,
                          ),
                        )
                        let fallback_tr = resolve_node_frame_transition(
                          engine, live, layout_anim,
                        ).unwrap_or(
                          @UiHostCore.anim_timing(
                            duration_ms=200.0,
                            easing=EaseOut,
                          ),
                        )
                        matched_tr = Some(mtr_opt.unwrap_or(fallback_tr))
                      }
                      None => ()
                    }
                  None => ()
                }
              }
              live.last_frame = Some(next_frame)
              let is_tiny_delta = match prev_frame {
                Some(from) =>
                  if matched_tr is Some(_) {
                    from == next_frame
                  } else {
                    (next_frame.x - from.x).abs() <= 4.0 &&
                    (next_frame.y - from.y).abs() <= 4.0 &&
                    next_frame.w == from.w &&
                    next_frame.h == from.h
                  }
                None => true
              }
              let eff_tr = match matched_tr {
                Some(tr) => Some(tr)
                None => resolve_node_frame_transition(engine, live, layout_anim)
              }
              match (host.motion, eff_tr, prev_frame) {
                (Some(m), Some(tr), Some(from)) if !is_tiny_delta => {
                  engine.active_frame_anims.remove(live.id)
                  apply_node_frame(
                    host,
                    live,
                    next_frame.x,
                    next_frame.y,
                    next_frame.w,
                    next_frame.h,
                  )
                  (m.animate_frame)(live.node, from, next_frame, tr)
                }
                (None, Some(tr), Some(from)) if !is_tiny_delta =>
                  match tr.to_layout_config() {
                    Some(cfg) if cfg.duration_ms > 0.0 =>
                      engine.active_frame_anims[live.id] = {
                        live,
                        from,
                        to: next_frame,
                        elapsed_ms: 0.0,
                        duration_ms: cfg.duration_ms,
                        easing: cfg.easing,
                      }
                    _ => {
                      engine.active_frame_anims.remove(live.id)
                      apply_node_frame(
                        host,
                        live,
                        next_frame.x,
                        next_frame.y,
                        next_frame.w,
                        next_frame.h,
                      )
                    }
                  }
                _ => {
                  engine.active_frame_anims.remove(live.id)
                  apply_node_frame(
                    host,
                    live,
                    next_frame.x,
                    next_frame.y,
                    next_frame.w,
                    next_frame.h,
                  )
                  if is_first_frame &&
                    matched_tr is None &&
                    !engine.reduce_motion {
                    match (host.motion, node_presence_enter_spec(live.props)) {
                      (Some(m), Some((fx, ptr_opt))) => {
                        let enter_tr = ptr_opt.unwrap_or(
                          resolve_node_frame_transition(
                            engine, live, layout_anim,
                          ).unwrap_or(
                            @UiHostCore.anim_timing(
                              duration_ms=200.0,
                              easing=EaseOut,
                            ),
                          ),
                        )
                        (m.animate_presence_enter)(live.node, fx, enter_tr)
                      }
                      _ => ()
                    }
                  }
                }
              }
            }
            let abs_x = parent_abs_x + box_.x
            let abs_y = parent_abs_y + box_.y
            if live.kind == Scroll {
              layout_scroll_subpass(
                host,
                engine,
                live,
                box_.width,
                box_.height,
                abs_x,
                abs_y,
                vw,
                vh,
                scale,
                safe_insets,
                layout_anim,
                measure_fn,
              )
            } else if live.kind == Popover {
              layout_popover_subpass(
                host,
                engine,
                live,
                @Taffy.Rect::new(x=abs_x, y=abs_y, w=box_.width, h=box_.height),
                vw,
                vh,
                scale,
                safe_insets,
                layout_anim,
                measure_fn,
              )
            } else if live.kind.is_container() {
              apply_rounded_frames(
                host,
                engine,
                live.children,
                rounded,
                abs_x,
                abs_y,
                vw,
                vh,
                scale,
                safe_insets,
                layout_anim,
                measure_fn,
              )
            }
          }
          None => ()
        }
      None => ()
    }
  }
}

///|
/// Pin direct `Sticky(true)` section-header children of a `Scroll` container to the
/// viewport start edge (with smooth push-off when the next sticky header approaches)
/// and raise pinned headers to the top of the scroll container's z-order.
fn[Node] apply_scroll_sticky_headers(
  host : @UiHostCore.HostOps[Node],
  scroll_live : HostNode[Node],
  scale : Double,
) -> Unit {
  if scroll_live.kind != Scroll || scroll_live.disposed {
    return
  }
  let horizontal = match scroll_live.props.get("horizontal") {
    Some(Horizontal(true)) => true
    _ => false
  }
  let sticky_items : Array[(HostNode[Node], @Taffy.Rect)] = []
  for child in scroll_live.children {
    match (child.props.get("sticky"), child.natural_frame) {
      (Some(Sticky(true)), Some(nat)) => sticky_items.push((child, nat))
      _ => ()
    }
  }
  if sticky_items.is_empty() {
    return
  }
  let scroll_pos = if horizontal {
    scroll_live.scroll_offset_x.max(0.0)
  } else {
    scroll_live.scroll_offset_y.max(0.0)
  }
  let count = sticky_items.length()
  for i in 0..<count {
    let (child, nat) = sticky_items[i]
    let (nat_start, nat_size) = if horizontal {
      (nat.x, nat.w)
    } else {
      (nat.y, nat.h)
    }
    let next_nat_pos : Double? = if i + 1 < count {
      let next_nat = sticky_items[i + 1].1
      Some(if horizontal { next_nat.x } else { next_nat.y })
    } else {
      None
    }
    let desired = if scroll_pos > nat_start {
      let clamped = match next_nat_pos {
        Some(n) => scroll_pos.min(n - nat_size)
        None => scroll_pos
      }
      @Taffy.round_points_to_device(clamped.max(nat_start), scale)
    } else {
      nat_start
    }
    let next_rect = if horizontal {
      @Taffy.Rect::new(x=desired, y=nat.y, w=nat.w, h=nat.h)
    } else {
      @Taffy.Rect::new(x=nat.x, y=desired, w=nat.w, h=nat.h)
    }
    if child.last_frame != Some(next_rect) {
      child.last_frame = Some(next_rect)
      apply_node_frame(
        host,
        child,
        next_rect.x,
        next_rect.y,
        next_rect.w,
        next_rect.h,
      )
    }
    if desired > nat_start {
      (host.bring_to_front)(scroll_live.node, child.node)
    }
  }
}

///|
fn[Node] layout_scroll_subpass(
  host : @UiHostCore.HostOps[Node],
  engine : LayoutEngine[Node],
  live : HostNode[Node],
  inner_w : Double,
  inner_h : Double,
  abs_x : Double,
  abs_y : Double,
  vw : Double,
  vh : Double,
  scale : Double,
  safe_insets : @UiHostCore.Insets,
  layout_anim : @UiHostCore.LayoutAnimationConfig?,
  measure_fn : (
    @Taffy.LayoutInput,
    @Taffy.NodeId,
    @Taffy.LeafContext?,
    @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput,
) -> Unit {
  match live.sub_layout_id {
    None => ()
    Some(sub_lid) => {
      let horizontal = match live.props.get("horizontal") {
        Some(Horizontal(true)) => true
        _ =>
          match live.resolved_layout {
            Some(rl) =>
              rl.flex_direction == Row || rl.flex_direction == RowReverse
            None => false
          }
      }
      let rl = match live.resolved_layout {
        Some(s) => s
        None => fabric_base_layout(live)
      }
      let use_safe = live.props.get("titlebar_safe_area")
        is Some(TitlebarSafeArea(true))
      let pad : @Taffy.Edges = if use_safe {
        {
          top: rl.padding.top + safe_insets.top,
          right: rl.padding.right + safe_insets.right,
          bottom: rl.padding.bottom + safe_insets.bottom,
          left: rl.padding.left + safe_insets.left,
        }
      } else {
        rl.padding
      }
      let doc_style : @Taffy.LayoutStyle = {
        ..rl,
        display: if rl.display == DisplayNone {
          Flex
        } else {
          rl.display
        },
        flex_direction: if horizontal {
          if rl.flex_direction == RowReverse {
            RowReverse
          } else {
            Row
          }
        } else if rl.flex_direction == ColumnReverse {
          ColumnReverse
        } else {
          Column
        },
        width: if horizontal {
          Auto
        } else {
          Length(inner_w)
        },
        height: if horizontal {
          Length(inner_h)
        } else {
          Auto
        },
        padding: pad,
        margin: @Taffy.Edges::zero(),
        position: Relative,
      }
      engine.tree.set_style(sub_lid, doc_style)
      let avail : @Taffy.SizeSpace = if horizontal {
        { width: MaxContent, height: Definite(inner_h), }
      } else {
        { width: Definite(inner_w), height: MaxContent, }
      }
      ignore(
        engine.tree.compute_layout_with_measure(sub_lid, avail, measure_fn),
      )
      post_adjust_tree(engine, live.children, measure_fn)
      let sub_rounded = engine.tree.round_tree_cumulative(sub_lid, scale)
      apply_rounded_frames(
        host,
        engine,
        live.children,
        sub_rounded,
        abs_x,
        abs_y,
        vw,
        vh,
        scale,
        safe_insets,
        layout_anim,
        measure_fn,
      )
      apply_scroll_sticky_headers(host, live, scale)
      let sub_box = match sub_rounded.get(sub_lid) {
        Some(b) => b
        None => engine.tree.unrounded_layout(sub_lid)
      }
      let doc_w = if horizontal {
        inner_w.max(sub_box.width)
      } else {
        sub_box.width
      }
      let doc_h = inner_h.max(sub_box.height)
      if live.last_scroll_size != Some((doc_w, doc_h)) {
        live.last_scroll_size = Some((doc_w, doc_h))
        (host.set_scroll_content_size)(live.node, doc_w, doc_h)
      }
    }
  }
}

///|
fn[Node] layout_popover_subpass(
  host : @UiHostCore.HostOps[Node],
  engine : LayoutEngine[Node],
  live : HostNode[Node],
  anchor_rect : @Taffy.Rect,
  vw : Double,
  vh : Double,
  scale : Double,
  safe_insets : @UiHostCore.Insets,
  layout_anim : @UiHostCore.LayoutAnimationConfig?,
  measure_fn : (
    @Taffy.LayoutInput,
    @Taffy.NodeId,
    @Taffy.LeafContext?,
    @Taffy.LayoutStyle,
  ) -> @Taffy.LayoutOutput,
) -> Unit {
  let is_open = match live.props.get("open") {
    Some(Open(true)) => true
    _ => false
  }
  if !is_open {
    live.last_popover_size = None
    return
  }
  match live.sub_layout_id {
    None => ()
    Some(sub_lid) => {
      let explicit_w : Double? = match live.props.get("width") {
        Some(Width(w)) => Some(w)
        _ =>
          match live.resolved_layout {
            Some(rl) =>
              match rl.width {
                Length(w) => Some(w)
                _ => None
              }
            None => None
          }
      }
      let explicit_h : Double? = match live.props.get("height") {
        Some(Height(h)) => Some(h)
        _ =>
          match live.resolved_layout {
            Some(rl) =>
              match rl.height {
                Length(h) => Some(h)
                _ => None
              }
            None => None
          }
      }
      let rl = match live.resolved_layout {
        Some(s) => s
        None => fabric_base_layout(live)
      }
      let use_safe = live.props.get("titlebar_safe_area")
        is Some(TitlebarSafeArea(true))
      let pad : @Taffy.Edges = if use_safe {
        {
          top: rl.padding.top + safe_insets.top,
          right: rl.padding.right + safe_insets.right,
          bottom: rl.padding.bottom + safe_insets.bottom,
          left: rl.padding.left + safe_insets.left,
        }
      } else {
        rl.padding
      }
      let pop_style : @Taffy.LayoutStyle = {
        ..rl,
        display: if rl.display == DisplayNone {
          Flex
        } else {
          rl.display
        },
        width: match explicit_w {
          Some(w) => Length(w)
          None => Auto
        },
        height: match explicit_h {
          Some(h) => Length(h)
          None => Auto
        },
        padding: pad,
        margin: @Taffy.Edges::zero(),
        position: Relative,
      }
      engine.tree.set_style(sub_lid, pop_style)
      let avail : @Taffy.SizeSpace = {
        width: match explicit_w {
          Some(w) => Definite(w)
          None => MaxContent
        },
        height: MaxContent,
      }
      ignore(
        engine.tree.compute_layout_with_measure(sub_lid, avail, measure_fn),
      )
      post_adjust_tree(engine, live.children, measure_fn)
      let nat_box = engine.tree.unrounded_layout(sub_lid)
      let natural_w = match explicit_w {
        Some(w) => w
        None => nat_box.width
      }
      let natural_h = match explicit_h {
        Some(h) => h
        None => nat_box.height
      }
      let viewport_rect = @Taffy.Rect::new(x=0.0, y=0.0, w=vw, h=vh)
      let cfg : @TaffyVirtual.OverlayConfig = {
        ..@TaffyVirtual.OverlayConfig::default(),
        placement: OverlayBottom,
        align: OverlayAlignStart,
        offset: 4.0,
        margin: 8.0,
      }
      let placed = @TaffyVirtual.overlay_place_fitted(
        anchor_rect,
        natural_w~,
        natural_h~,
        viewport_rect,
        cfg,
        rtl=false,
      )
      let placed_w = @Taffy.round_points_to_device(
        natural_w.min(placed.available_w).max(0.0),
        scale,
      )
      let placed_h = @Taffy.round_points_to_device(
        natural_h.min(placed.available_h).max(0.0),
        scale,
      )
      if placed_w < natural_w || placed_h < natural_h {
        engine.tree.set_style(sub_lid, {
          ..pop_style,
          width: Length(placed_w),
          height: Length(placed_h),
        })
        ignore(
          engine.tree.compute_layout_with_measure(
            sub_lid,
            @Taffy.SizeSpace::definite(width=placed_w, height=placed_h),
            measure_fn,
          ),
        )
        post_adjust_tree(engine, live.children, measure_fn)
      }
      let sub_rounded = engine.tree.round_tree_cumulative(sub_lid, scale)
      apply_rounded_frames(
        host,
        engine,
        live.children,
        sub_rounded,
        placed.origin_x,
        placed.origin_y,
        vw,
        vh,
        scale,
        safe_insets,
        layout_anim,
        measure_fn,
      )
      if live.last_popover_size != Some((placed_w, placed_h)) {
        live.last_popover_size = Some((placed_w, placed_h))
        (host.set_popover_frame)(live.node, placed_w, placed_h)
      }
    }
  }
}

///|
fn[Node] run_layout_pass(
  host : @UiHostCore.HostOps[Node],
  engine : LayoutEngine[Node],
  live_children : Array[HostNode[Node]],
  force~ : Bool = false,
) -> Bool {
  let (vw, vh, scale) = (host.viewport_size)()
  let safe_insets = (host.titlebar_safe_insets)()
  let viewport_changed = vw != engine.last_vw ||
    vh != engine.last_vh ||
    scale != engine.last_scale
  let safe_changed = safe_insets != engine.last_safe_insets
  let scale_changed = scale != engine.last_scale
  if !force && !engine.needs_layout && !viewport_changed && !safe_changed {
    return false
  }
  engine.layout_pass_count += 1
  engine.last_vw = vw
  engine.last_vh = vh
  engine.last_scale = scale
  engine.last_safe_insets = safe_insets
  engine.needs_layout = false
  let layout_anim = engine.pending_layout_anim
  engine.pending_layout_anim = None
  let root_style : @Taffy.LayoutStyle = {
    ..@Taffy.LayoutStyle::default(),
    display: Flex,
    flex_direction: Column,
    align_items: Stretch,
    width: Length(vw),
    height: Length(vh),
  }
  engine.tree.set_style(engine.root_id, root_style)
  engine.tree.cache_clear(engine.root_id)
  // Incremental by default: `set_style` / `set_children` / `set_node_context`
  // already invalidate exactly the dirty paths (style, child list, text and
  // text-metric changes all arrive as `style_dirty` / `content_dirty`), so an
  // unchanged subtree answers from its cache. A forced relayout, a scale or
  // safe-area change, or a preceding content measurement still clears all.
  if force || safe_changed || scale_changed || engine.caches_poisoned {
    engine.caches_poisoned = false
    for lid, live in engine.node_by_layout {
      if live.kind.is_container() {
        engine.tree.cache_clear(lid)
        match live.sub_layout_id {
          Some(sid) => engine.tree.cache_clear(sid)
          None => ()
        }
      }
    }
  }
  sync_styles_tree(
    engine,
    live_children,
    Root,
    false,
    Stretch,
    @Taffy.Edges::zero(),
    true,
    true,
    safe_insets,
    safe_changed,
    false,
  )
  let measure_fn = make_measure_fn(host, engine)
  ignore(
    engine.tree.compute_layout_with_measure(
      engine.root_id,
      @Taffy.SizeSpace::definite(width=vw, height=vh),
      measure_fn,
    ),
  )
  post_adjust_tree(engine, live_children, measure_fn)
  let rounded = engine.tree.round_tree_cumulative(engine.root_id, scale)
  apply_rounded_frames(
    host, engine, live_children, rounded, 0.0, 0.0, vw, vh, scale, safe_insets, layout_anim,
    measure_fn,
  )
  engine.pending_tx_anim = None
  engine.matched_exits.clear()
  !engine.active_frame_anims.is_empty()
}

///|
fn[Node] measure_content_size(
  host : @UiHostCore.HostOps[Node],
  engine : LayoutEngine[Node],
  live_children : Array[HostNode[Node]],
  max_width : Double,
  max_height : Double?,
) -> (Double, Double) {
  let safe_insets = (host.titlebar_safe_insets)()
  let safe_changed = safe_insets != engine.last_safe_insets
  let root_style : @Taffy.LayoutStyle = {
    ..@Taffy.LayoutStyle::default(),
    display: Flex,
    flex_direction: Column,
    align_items: Stretch,
    width: Auto,
    max_width: Length(max_width),
    height: Auto,
    max_height: match max_height {
      Some(mh) => Length(mh)
      None => Auto
    },
  }
  engine.tree.set_style(engine.root_id, root_style)
  engine.tree.cache_clear(engine.root_id)
  for lid, live in engine.node_by_layout {
    if live.kind.is_container() {
      engine.tree.cache_clear(lid)
      match live.sub_layout_id {
        Some(sid) => engine.tree.cache_clear(sid)
        None => ()
      }
    }
  }
  sync_styles_tree(
    engine,
    live_children,
    Root,
    false,
    Stretch,
    @Taffy.Edges::zero(),
    true,
    false,
    safe_insets,
    safe_changed,
    true,
  )
  let measure_fn = make_measure_fn(host, engine)
  let avail : @Taffy.SizeSpace = {
    width: MaxContent,
    height: match max_height {
      Some(mh) => Definite(mh)
      None => MaxContent
    },
  }
  let box_ = engine.tree.compute_layout_with_measure(
    engine.root_id,
    avail,
    measure_fn,
  )
  post_adjust_tree(engine, live_children, measure_fn)
  for _lid, live in engine.node_by_layout {
    live.style_dirty = true
  }
  engine.needs_layout = true
  engine.caches_poisoned = true
  (box_.width.ceil(), box_.height.ceil())
}

///|
/// Layout-engine abstraction injected into `mount_root_with_driver`.
/// Hosts using browser/host-native layout (e.g., `UiNativeDom` via
/// `mount_root_host_layout`) pass `None`, allowing dead-code elimination to
/// omit `LayoutEngine` and the `@Taffy` layout solvers entirely.
priv struct LayoutDriver[Node] {
  has_active_anims : () -> Bool
  step_frame_anims : (Double) -> Bool
  mark_needs_layout : () -> Unit
  mark_children_dirty : () -> Unit
  mark_prop_dirty : (HostNode[Node], String) -> Unit
  attach_node : (HostNode[Node]) -> Unit
  detach_node : (HostNode[Node]) -> Unit
  apply_sticky_headers : (HostNode[Node]) -> Unit
  run_relayout : (HostNode[Node]) -> Bool
  sync_and_layout : (HostNode[Node]) -> Bool
  drain_layout_reports : () -> Array[(HostNode[Node], @Taffy.Rect)]
  set_pending_anim : (@UiHostCore.LayoutAnimationConfig) -> Unit
  set_pending_tx_anim : (@UiHostCore.AnimTransition?) -> Unit
  set_motion_context : (Bool, Int32?) -> Unit
  record_matched_exit : (String, @Taffy.Rect) -> Unit
  measure_content : (Array[HostNode[Node]], Double, Double?) -> (Double, Double)
  layout_pass_count : () -> Int32
  dispose : () -> Unit
}

///|
fn[Node] sync_all_layout_children(
  eng : LayoutEngine[Node],
  root_live : HostNode[Node],
) -> Unit {
  sync_layout_children(eng, eng.root_id, root_live.children)
  fn walk(nodes : Array[HostNode[Node]]) {
    for live in nodes {
      if live.kind.is_container() {
        let parent_lid = if live.kind == Scroll || live.kind == Popover {
          live.sub_layout_id
        } else {
          live.layout_id
        }
        match parent_lid {
          Some(pid) => sync_layout_children(eng, pid, live.children)
          None => ()
        }
        walk(live.children)
      }
    }
  }
  walk(root_live.children)
}

///|
fn[Node] make_taffy_layout_driver(
  host : @UiHostCore.HostOps[Node],
) -> LayoutDriver[Node] {
  let eng = LayoutEngine::new(host)
  {
    has_active_anims: fn() { !eng.active_frame_anims.is_empty() },
    step_frame_anims: fn(dt_ms) { step_frame_animations(host, eng, dt_ms) },
    mark_needs_layout: fn() { eng.needs_layout = true },
    mark_children_dirty: fn() { eng.children_dirty = true },
    mark_prop_dirty: fn(live, k) {
      if is_layout_style_prop(k) {
        live.style_dirty = true
        eng.needs_layout = true
      }
      if is_layout_content_prop(k) {
        live.content_dirty = true
        eng.needs_layout = true
      }
    },
    attach_node: fn(live) { attach_layout_node(eng, live) },
    detach_node: fn(live) { detach_layout_node(eng, live) },
    apply_sticky_headers: fn(live) {
      apply_scroll_sticky_headers(host, live, eng.last_scale)
    },
    run_relayout: fn(root_live) {
      run_layout_pass(host, eng, root_live.children, force=true)
    },
    sync_and_layout: fn(root_live) {
      if eng.children_dirty {
        eng.children_dirty = false
        sync_all_layout_children(eng, root_live)
      }
      run_layout_pass(host, eng, root_live.children)
    },
    drain_layout_reports: fn() {
      if eng.pending_layout_reports.is_empty() {
        []
      } else {
        let reports = eng.pending_layout_reports.copy()
        eng.pending_layout_reports.clear()
        reports
      }
    },
    set_pending_anim: fn(cfg) { eng.pending_layout_anim = Some(cfg) },
    set_pending_tx_anim: fn(tr) { eng.pending_tx_anim = tr },
    set_motion_context: fn(rm, pan_id) {
      eng.reduce_motion = rm
      eng.active_pan_id = pan_id
    },
    record_matched_exit: fn(gid, rect) { eng.matched_exits[gid] = rect },
    measure_content: fn(children, max_width, max_height) {
      measure_content_size(host, eng, children, max_width, max_height)
    },
    layout_pass_count: fn() { eng.layout_pass_count },
    dispose: fn() {
      eng.active_frame_anims.clear()
      eng.node_by_layout.clear()
      eng.tree.remove(eng.root_id)
    },
  }
}
