/// - **Overlay**: c-procedural — Fabric dual-mode style cascade, Tailwind v4 layout/visual resolution, transition tracking, and visual patch emission for `UiHost`.

///|
fn clamp_safe_area_insets(
  insets : @UiHostCore.Insets,
) -> (Double, Double, Double, Double) {
  (
    if insets.top > 0.0 {
      insets.top
    } else {
      0.0
    },
    if insets.right > 0.0 {
      insets.right
    } else {
      0.0
    },
    if insets.bottom > 0.0 {
      insets.bottom
    } else {
      0.0
    },
    if insets.left > 0.0 {
      insets.left
    } else {
      0.0
    },
  )
}

///|
fn node_view_motion_transition(
  props : Map[String, @UiHostCore.HostProp],
) -> (@UiHostCore.AnimTransition?, Bool) {
  let tr = match props.get("custom:__motion_transition") {
    Some(CustomProp(_, Str(raw))) => @UiHostCore.AnimTransition::decode(raw)
    _ => None
  }
  let layout = match props.get("custom:__motion_layout") {
    Some(CustomProp(_, Bool(b))) => b
    _ => tr is Some(_)
  }
  (tr, layout)
}

///|
fn node_presence_enter_spec(
  props : Map[String, @UiHostCore.HostProp],
) -> (@UiHostCore.PresenceEffect, @UiHostCore.AnimTransition?)? {
  match props.get("custom:__presence_enter") {
    Some(CustomProp(_, Str(raw))) =>
      match @UiHostCore.PresenceEffect::decode(raw) {
        Some(None) | None => None
        Some(fx) => {
          let tr = match props.get("custom:__presence_transition") {
            Some(CustomProp(_, Str(tr_raw))) =>
              @UiHostCore.AnimTransition::decode(tr_raw)
            _ => None
          }
          Some((fx, tr))
        }
      }
    _ => None
  }
}

///|
fn node_presence_exit_spec(
  props : Map[String, @UiHostCore.HostProp],
) -> (@UiHostCore.PresenceEffect, @UiHostCore.AnimTransition?)? {
  match props.get("custom:__presence_exit") {
    Some(CustomProp(_, Str(raw))) =>
      match @UiHostCore.PresenceEffect::decode(raw) {
        Some(None) | None => None
        Some(fx) => {
          let tr = match props.get("custom:__presence_transition") {
            Some(CustomProp(_, Str(tr_raw))) =>
              @UiHostCore.AnimTransition::decode(tr_raw)
            _ => None
          }
          Some((fx, tr))
        }
      }
    _ => None
  }
}

///|
fn node_matched_geometry_spec(
  props : Map[String, @UiHostCore.HostProp],
) -> (String, @UiHostCore.AnimTransition?)? {
  match props.get("custom:__matched_geometry") {
    Some(CustomProp(_, Str(gid))) if !gid.is_empty() => {
      let tr = match props.get("custom:__matched_transition") {
        Some(CustomProp(_, Str(tr_raw))) =>
          @UiHostCore.AnimTransition::decode(tr_raw)
        _ => None
      }
      Some((gid, tr))
    }
    _ => None
  }
}

///|
fn tailwind_visuals_transition(
  vis : @FabricStyle.NodeVisuals,
) -> @UiHostCore.AnimTransition? {
  match vis.transition_property {
    Some("none") => return Some(Immediate)
    _ => ()
  }
  guard vis.transition is Some(spec) else { return None }
  let delay_ms = if spec.delay_ms > 0.0 { spec.delay_ms } else { 0.0 }
  match spec.spring {
    Some((k, c, m)) =>
      if spec.duration_ms > 0.0 {
        Some(
          Timing(
            duration_ms=spec.duration_ms,
            easing=Spring(stiffness=k, damping=c, mass=m),
            delay_ms~,
          ),
        )
      } else {
        Some(Spring(stiffness=k, damping=c, mass=m, velocity=0.0))
      }
    None => {
      let dur = if spec.duration_ms > 0.0 { spec.duration_ms } else { 150.0 }
      let easing : @UiHostCore.Easing = match
        @FabricStyle.TimingFn::parse(vis.transition_timing) {
        Linear => Linear
        Bezier(x1, y1, x2, y2) => CubicBezier(x1, y1, x2, y2)
        Default => EaseOut
      }
      Some(Timing(duration_ms=dur, easing~, delay_ms~))
    }
  }
}

///|
fn resolve_effective_visual_transition(
  props : Map[String, @UiHostCore.HostProp],
  vis : @FabricStyle.NodeVisuals,
  tx_anim : @UiHostCore.AnimTransition?,
  reduce_motion : Bool,
  pan_tracking : Bool,
) -> @UiHostCore.AnimTransition? {
  if reduce_motion || pan_tracking {
    return None
  }
  let (view_tr, _) = node_view_motion_transition(props)
  match view_tr {
    Some(Immediate) => None
    Some(tr) => Some(tr)
    None =>
      match tailwind_visuals_transition(vis) {
        Some(Immediate) => None
        Some(tr) => Some(tr)
        None =>
          match tx_anim {
            Some(Immediate) | None => None
            Some(tr) => Some(tr)
          }
      }
  }
}

///|
priv struct StyleState {
  engine : @FabricStyle.StyleEngine
  scoped_engines : Map[String, (@FabricStyle.StyleEngine, Bool?)]
  transitions : @FabricStyle.TransitionTracker
  mut dark : Bool
  mut window_active : Bool
  mut reduce_motion : Bool
  mut rtl : Bool
  mut safe_area : (Double, Double, Double, Double)
  mut dirty : Bool
  mut patches_applied : Int32
  mut pending_tx_anim : @UiHostCore.AnimTransition?
  mut active_pan_id : Int32?
}

///|
fn StyleState::new(
  design? : @TailwindTokens.DesignSystemSpec,
  dark~ : Bool = false,
  window_active~ : Bool = true,
  reduce_motion~ : Bool = false,
  rtl~ : Bool = false,
  safe_area~ : (Double, Double, Double, Double) = (0.0, 0.0, 0.0, 0.0),
) -> StyleState {
  {
    engine: @FabricStyle.StyleEngine::new(design?),
    scoped_engines: Map([]),
    transitions: @FabricStyle.TransitionTracker::new(),
    dark,
    window_active,
    reduce_motion,
    rtl,
    safe_area,
    dirty: false,
    patches_applied: 0,
    pending_tx_anim: None,
    active_pan_id: None,
  }
}

///|
fn default_chrome_for_kind(
  _kind : @UiHostCore.NativeKind,
  _props : Map[String, @UiHostCore.HostProp],
) -> @FabricStyle.ChromeMode {
  Styled
}

///|
fn default_row_for_kind(
  kind : @UiHostCore.NativeKind,
  props : Map[String, @UiHostCore.HostProp],
) -> Bool {
  match kind {
    HStack => true
    RowButton =>
      !(props.get("custom:__box_col") is Some(CustomProp(_, Str("1"))))
    Scroll =>
      match props.get("horizontal") {
        Some(Horizontal(true)) => true
        _ => false
      }
    _ => false
  }
}

///|
fn map_font_weight_num(w : @UiHostCore.FontWeight) -> Int32 {
  match w {
    Regular => 400
    Medium => 500
    Semibold => 600
    Bold => 700
  }
}

///|
fn map_align_to_tw(a : @UiHostCore.Align) -> @TailwindTokens.AlignItems {
  match a {
    Start => FlexStart
    Center => Center
    End => FlexEnd
    Stretch => Stretch
  }
}

///|
fn map_justify_to_tw(j : @UiHostCore.Justify) -> @TailwindTokens.JustifyContent {
  match j {
    Start => FlexStart
    Center => Center
    End => FlexEnd
    SpaceBetween => SpaceBetween
    SpaceAround => SpaceAround
    SpaceEvenly => SpaceEvenly
  }
}

///|
fn map_wrap_to_tw(w : @UiHostCore.WrapMode) -> @TailwindTokens.FlexWrap {
  match w {
    NoWrap => NoWrap
    Wrap => Wrap
  }
}

///|
fn base_patch_from_legacy_props(
  kind : @UiHostCore.NativeKind,
  props : Map[String, @UiHostCore.HostProp],
) -> @FabricStyle.StylePatch? {
  let mut has_any = false
  let mut width : @FabricStyle.PropOverride[@TailwindTokens.CssLength] = Unchanged
  let mut height : @FabricStyle.PropOverride[@TailwindTokens.CssLength] = Unchanged
  let mut min_width : @FabricStyle.PropOverride[@TailwindTokens.CssLength] = Unchanged
  let mut max_width : @FabricStyle.PropOverride[@TailwindTokens.CssLength] = Unchanged
  let mut min_height : @FabricStyle.PropOverride[@TailwindTokens.CssLength] = Unchanged
  let mut max_height : @FabricStyle.PropOverride[@TailwindTokens.CssLength] = Unchanged
  let mut padding : @FabricStyle.PropOverride[@Taffy.Edges] = Unchanged
  let mut gap_row : @FabricStyle.PropOverride[Double] = Unchanged
  let mut gap_col : @FabricStyle.PropOverride[Double] = Unchanged
  let mut flex_grow : @FabricStyle.PropOverride[Double] = Unchanged
  let mut flex_shrink : @FabricStyle.PropOverride[Double] = Unchanged
  let mut align_items : @FabricStyle.PropOverride[@TailwindTokens.AlignItems] = Unchanged
  let mut justify_content : @FabricStyle.PropOverride[
    @TailwindTokens.JustifyContent,
  ] = Unchanged
  let mut flex_wrap : @FabricStyle.PropOverride[@TailwindTokens.FlexWrap] = Unchanged
  let mut corner_radius : @FabricStyle.PropOverride[Double] = Unchanged
  let mut opacity : @FabricStyle.PropOverride[Double] = Unchanged
  let mut font_size : @FabricStyle.PropOverride[Double] = Unchanged
  let mut font_weight : @FabricStyle.PropOverride[Int32] = Unchanged
  let mut transform : @FabricStyle.PropOverride[@FabricStyle.Transform2D] = Unchanged
  if props.get("width") is Some(Width(v)) && v > 0.0 {
    width = Override(Points(v))
    has_any = true
  }
  if props.get("height") is Some(Height(v)) && v > 0.0 {
    height = Override(Points(v))
    has_any = true
  }
  if props.get("min_width") is Some(MinWidth(v)) && v > 0.0 {
    min_width = Override(Points(v))
    has_any = true
  }
  if props.get("max_width") is Some(MaxWidth(v)) && v > 0.0 {
    max_width = Override(Points(v))
    has_any = true
  }
  if props.get("min_height") is Some(MinHeight(v)) && v > 0.0 {
    min_height = Override(Points(v))
    has_any = true
  }
  if props.get("max_height") is Some(MaxHeight(v)) && v > 0.0 {
    max_height = Override(Points(v))
    has_any = true
  }
  if props.get("padding") is Some(Padding(ins)) {
    padding = Override({
      top: ins.top,
      right: ins.right,
      bottom: ins.bottom,
      left: ins.left,
    })
    has_any = true
  }
  if props.get("spacing") is Some(Spacing(v)) {
    gap_row = Override(v)
    gap_col = Override(v)
    has_any = true
  }
  if props.get("row_gap") is Some(RowGap(v)) {
    gap_row = Override(v)
    has_any = true
  }
  if props.get("column_gap") is Some(ColumnGap(v)) {
    gap_col = Override(v)
    has_any = true
  }
  match props.get("flex_grow") {
    Some(FlexGrow(v)) => {
      flex_grow = Override(v)
      has_any = true
    }
    _ =>
      if props.get("grow") is Some(Grow(true)) {
        flex_grow = Override(1.0)
        has_any = true
      }
  }
  if props.get("flex_shrink") is Some(FlexShrink(v)) {
    flex_shrink = Override(v)
    has_any = true
  }
  if props.get("align") is Some(Align(a)) {
    align_items = Override(map_align_to_tw(a))
    has_any = true
  } else if kind == RowButton &&
    !(props.get("custom:__box_col") is Some(CustomProp(_, Str("1")))) {
    align_items = match props.get("fill_cross") {
      Some(FillCross(true)) => Override(Stretch)
      _ => Override(Center)
    }
    has_any = true
  } else if (kind == VStack || kind == HStack) &&
    props.get("fill_cross") is Some(FillCross(false)) {
    align_items = Override(FlexStart)
    has_any = true
  }
  if props.get("justify") is Some(Justify(j)) {
    justify_content = Override(map_justify_to_tw(j))
    has_any = true
  }
  if props.get("wrap") is Some(Wrap(w)) {
    flex_wrap = Override(map_wrap_to_tw(w))
    has_any = true
  }
  if props.get("corner_radius") is Some(CornerRadius(r)) && r > 0.0 {
    corner_radius = Override(r)
    has_any = true
  }
  if props.get("opacity") is Some(Opacity(op)) {
    opacity = Override(op)
    has_any = true
  }
  if props.get("font_size") is Some(FontSize(sz)) && sz > 0.0 {
    font_size = Override(sz)
    has_any = true
  }
  if props.get("font_weight") is Some(FontWeight(w)) {
    font_weight = Override(map_font_weight_num(w))
    has_any = true
  }
  let mut has_tr = false
  let mut tx = 0.0
  let mut ty = 0.0
  let mut sx = 1.0
  let mut sy = 1.0
  if props.get("translate_x") is Some(TranslateX(v)) {
    tx = v
    has_tr = true
  }
  if props.get("translate_y") is Some(TranslateY(v)) {
    ty = v
    has_tr = true
  }
  if props.get("scale_x") is Some(ScaleX(v)) {
    sx = v
    has_tr = true
  }
  if props.get("scale_y") is Some(ScaleY(v)) {
    sy = v
    has_tr = true
  }
  if has_tr {
    transform = Override({ tx, ty, sx, sy, rotate_deg: 0.0, })
    has_any = true
  }
  if !has_any {
    return None
  }
  Some({
    ..@FabricStyle.StylePatch::empty(),
    width,
    height,
    min_width,
    max_width,
    min_height,
    max_height,
    padding,
    gap_row,
    gap_col,
    flex_grow,
    flex_shrink,
    align_items,
    justify_content,
    flex_wrap,
    corner_radius,
    opacity,
    font_size,
    font_weight,
    transform,
  })
}

///|
fn[Node] collect_focus_within(
  nodes : Array[HostNode[Node]],
  out : Map[Int32, Bool],
) -> Bool {
  let mut any = false
  for live in nodes {
    if live.disposed {
      continue
    }
    let child_has = if !live.children.is_empty() {
      collect_focus_within(live.children, out)
    } else {
      false
    }
    if live.focused || child_has {
      out[live.id] = true
      any = true
    }
  }
  any
}

///|
fn[Node] node_state_mask(
  live : HostNode[Node],
  window_active : Bool,
  focus_within : Bool,
) -> UInt32 {
  let mut mask : UInt32 = 0U
  if live.hovered {
    mask = mask | @Tailwind.TW_STATE_HOVERED
  }
  if live.pressed {
    mask = mask | @Tailwind.TW_STATE_PRESSED
  }
  if live.focused {
    mask = mask | @Tailwind.TW_STATE_FOCUSED
  }
  if live.focus_visible {
    mask = mask | @Tailwind.TW_STATE_FOCUS_VISIBLE
  }
  if live.focused || focus_within {
    mask = mask | @Tailwind.TW_STATE_FOCUS_WITHIN
  }
  match live.props.get("disabled") {
    Some(Disabled(true)) => mask = mask | @Tailwind.TW_STATE_DISABLED
    _ => ()
  }
  match live.props.get("checked") {
    Some(Checked(true)) => mask = mask | @Tailwind.TW_STATE_CHECKED
    _ => ()
  }
  match live.props.get("selected") {
    Some(Selected(s)) if !s.is_empty() =>
      mask = mask | @Tailwind.TW_STATE_SELECTED
    _ =>
      match live.props.get("surface") {
        Some(Surface(SelectedRow)) => mask = mask | @Tailwind.TW_STATE_SELECTED
        _ => ()
      }
  }
  match live.data_state {
    "checked" => mask = mask | @Tailwind.TW_STATE_CHECKED
    "selected" | "active" => mask = mask | @Tailwind.TW_STATE_SELECTED
    "disabled" => mask = mask | @Tailwind.TW_STATE_DISABLED
    "open" =>
      mask = mask | @Tailwind.TW_STATE_OPEN | @Tailwind.TW_STATE_EXPANDED
    "indeterminate" => mask = mask | @Tailwind.TW_STATE_INDETERMINATE
    "invalid" => mask = mask | @Tailwind.TW_STATE_INVALID
    _ => ()
  }
  if !window_active {
    mask = mask | @FabricStyle.STATE_WINDOW_INACTIVE
  }
  mask
}

///|
fn is_style_trigger_prop(key : String) -> Bool {
  match key {
    "class"
    | "chrome"
    | "disabled"
    | "checked"
    | "selected"
    | "surface"
    | "variant"
    | "padding"
    | "spacing"
    | "row_gap"
    | "column_gap"
    | "width"
    | "height"
    | "min_width"
    | "max_width"
    | "min_height"
    | "max_height"
    | "grow"
    | "flex_grow"
    | "flex_shrink"
    | "align"
    | "justify"
    | "wrap"
    | "corner_radius"
    | "opacity"
    | "font_size"
    | "font_weight"
    | "translate_x"
    | "translate_y"
    | "scale_x"
    | "scale_y" => true
    _ => false
  }
}

///|
fn inherited_has_text_overrides(
  inherited : @FabricStyle.InheritedContext,
) -> Bool {
  inherited.text_color.a() > 0 ||
  inherited.font_size > 0.0 ||
  inherited.font_weight > 0 ||
  inherited.italic ||
  inherited.font_family is Some(_) ||
  inherited.line_height > 0.0 ||
  inherited.line_height_ratio > 0.0 ||
  inherited.letter_spacing != 0.0 ||
  inherited.text_align != 0 ||
  inherited.text_transform != 0
}

///|
fn taffy_geometry_equal(
  a : @Taffy.LayoutStyle?,
  b : @Taffy.LayoutStyle?,
) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(sa), Some(sb)) => @FabricStyle.layout_geometry_equal(sa, sb)
    _ => false
  }
}

///|
fn[Node] resolve_single_styled_node(
  host : @UiHostCore.HostOps[Node],
  style_state : StyleState,
  node_engine : @FabricStyle.StyleEngine,
  node_scope : String?,
  mark_needs_layout : (() -> Unit)?,
  ensure_listener : (HostNode[Node]) -> Unit,
  live : HostNode[Node],
  node_inherited : @FabricStyle.InheritedContext,
  pos_mask : UInt32,
  focus_within : Bool,
) -> (Bool, @FabricStyle.InheritedContext) {
  let mut layout_changed = false
  live.last_node_inherited = Some(node_inherited)
  live.last_pos_mask = pos_mask
  live.last_scope = node_scope
  let self_styled = !live.class_name.is_empty() ||
    live.chrome_override is Some(_)
  let data_attrs : Map[String, String]? = if live.data_state.is_empty() {
    None
  } else {
    Some(Map([("state", live.data_state)]))
  }
  let resolved = node_engine.resolve(
    class_str=live.class_name,
    base_patch?=base_patch_from_legacy_props(live.kind, live.props),
    inherited=node_inherited,
    states=node_state_mask(live, style_state.window_active, focus_within),
    position=pos_mask,
    data_attrs?,
    default_chrome=default_chrome_for_kind(live.kind, live.props),
    chrome_override?=live.chrome_override,
    default_row=default_row_for_kind(live.kind, live.props),
  )
  live.last_child_inherited = Some(resolved.child_inherited)
  if live.tracked_states != resolved.tracked_states {
    live.tracked_states = resolved.tracked_states
    (host.set_tracked_states)(live.node, resolved.tracked_states)
    ensure_listener(live)
  }
  let prev_visuals = live.committed_visuals
  // Tailwind `hidden` lowers to `LayoutDisplay::DisplayNone` (layout only), while
  // native hosts hide views via `NodeVisuals.view.hidden`; mirror it so
  // `display: none` subtrees do not keep painting at their stale frames.
  let resolved_visuals : @FabricStyle.NodeVisuals = if resolved.layout.display ==
    @Taffy.LayoutDisplay::DisplayNone &&
    !resolved.visuals.view.hidden {
    { ..resolved.visuals, view: { ..resolved.visuals.view, hidden: true, }, }
  } else {
    resolved.visuals
  }
  let pan_tracking = style_state.active_pan_id == Some(live.id)
  let (effective_visuals, vpatch, vchanged, delegated_tr) = match host.motion {
    Some(_) => {
      style_state.transitions.remove_node(live.id)
      let target_vis = resolved_visuals
      let (vp, vc) = @FabricStyle.diff_visuals(prev_visuals, target_vis)
      let tr = match prev_visuals {
        Some(_) if vc =>
          resolve_effective_visual_transition(
            live.props,
            target_vis,
            style_state.pending_tx_anim,
            style_state.reduce_motion,
            pan_tracking,
          )
        _ => None
      }
      (target_vis, vp, vc, tr)
    }
    None => {
      let target_vis = match
        (
          prev_visuals,
          resolve_effective_visual_transition(
            live.props,
            resolved_visuals,
            style_state.pending_tx_anim,
            style_state.reduce_motion,
            pan_tracking,
          ),
        ) {
        (Some(_), Some(tr)) if resolved_visuals.transition is None =>
          match tr {
            Immediate => resolved_visuals
            Timing(duration_ms~, delay_ms~, easing~) => {
              let spec : @TailwindTokens.TransitionSpec = match easing {
                Spring(stiffness~, damping~, mass~) =>
                  {
                    duration_ms,
                    delay_ms,
                    spring: Some((stiffness, damping, mass)),
                  }
                _ => { duration_ms, delay_ms, spring: None, }
              }
              {
                ..resolved_visuals,
                transition: Some(spec),
                transition_property: Some("all"),
              }
            }
            Spring(stiffness~, damping~, mass~, ..) => {
              let spec : @TailwindTokens.TransitionSpec = {
                duration_ms: 0.0,
                delay_ms: 0.0,
                spring: Some((stiffness, damping, mass)),
              }
              {
                ..resolved_visuals,
                transition: Some(spec),
                transition_property: Some("all"),
              }
            }
          }
        _ => resolved_visuals
      }
      let eff = style_state.transitions.sync_target(
        live.id,
        prev_visuals,
        target_vis,
        reduce_motion=style_state.reduce_motion || pan_tracking,
      )
      let (vp, vc) = @FabricStyle.diff_visuals(prev_visuals, eff)
      (eff, vp, vc, None)
    }
  }
  if vchanged {
    live.committed_visuals = Some(effective_visuals)
    style_state.patches_applied += 1
    (host.apply_visuals)(live.node, effective_visuals, vpatch)
    match (host.motion, prev_visuals, delegated_tr) {
      (Some(m), Some(prev_vis), Some(tr)) =>
        (m.animate_visuals)(live.node, prev_vis, effective_visuals, vpatch, tr)
      _ => ()
    }
  }
  let visual_only = if !vchanged {
    true
  } else {
    match prev_visuals {
      Some(_) => vpatch.is_visual_only_from(prev_visuals)
      None => {
        let baseline : @FabricStyle.NodeVisuals = {
          ..@FabricStyle.NodeVisuals::default(),
          chrome_mode: default_chrome_for_kind(live.kind, live.props),
        }
        let (init_patch, init_changed) = @FabricStyle.diff_visuals(
          Some(baseline),
          effective_visuals,
        )
        !init_changed || init_patch.is_visual_only_from(Some(baseline))
      }
    }
  }
  let next_layout : @Taffy.LayoutStyle? = if self_styled {
    Some(resolved.layout)
  } else {
    None
  }
  let geom_changed = if live.resolved_layout != next_layout {
    let gc = !taffy_geometry_equal(live.resolved_layout, next_layout)
    live.resolved_layout = next_layout
    if gc || !host.engine_layout {
      (host.apply_layout)(live.node, next_layout)
    }
    gc
  } else {
    false
  }
  if geom_changed || !visual_only {
    live.style_dirty = true
    if !visual_only {
      live.content_dirty = true
    }
    layout_changed = true
    match mark_needs_layout {
      Some(f) => f()
      None => ()
    }
  }
  match live.props.get("custom:__rich_runs") {
    Some(CustomProp(_, Str(raw))) if !raw.is_empty() => {
      let decoded = @UiHostCore.decode_rich_runs(raw)
      let out : Array[@UiHostCore.ResolvedRichRun] = []
      let cur_states = node_state_mask(
        live,
        style_state.window_active,
        focus_within,
      )
      for r in decoded {
        let run_res = node_engine.resolve(
          class_str=r.class,
          inherited=resolved.child_inherited,
          states=cur_states,
          position=0U,
          default_chrome=Styled,
          default_row=false,
        )
        let fg = if run_res.visuals.text.color_explicit {
          run_res.visuals.text.color
        } else {
          @TailwindTokens.RgbaColor::transparent()
        }
        let bg = run_res.visuals.view.background
        let deco = if run_res.visuals.text.text_decoration != 0 {
          run_res.visuals.text.text_decoration
        } else {
          resolved.visuals.text.text_decoration
        }
        out.push({
          text: r.text,
          font_size: run_res.visuals.text.font_size,
          font_weight: run_res.visuals.text.font_weight,
          italic: run_res.visuals.text.italic,
          font_family: run_res.visuals.text.font_family.unwrap_or(""),
          fg_r: fg.r(),
          fg_g: fg.g(),
          fg_b: fg.b(),
          fg_a: fg.a(),
          bg_r: bg.r(),
          bg_g: bg.g(),
          bg_b: bg.b(),
          bg_a: bg.a(),
          decoration: deco,
          letter_spacing: run_res.visuals.text.letter_spacing,
          text_transform: run_res.visuals.text.text_transform,
        })
      }
      let encoded = @UiHostCore.encode_resolved_rich_runs(out)
      if encoded != live.last_rich_resolved {
        live.last_rich_resolved = encoded
        (host.set_prop)(live.node, CustomProp("__rich_resolved", Str(encoded)))
        live.content_dirty = true
        live.style_dirty = true
        layout_changed = true
        match mark_needs_layout {
          Some(f) => f()
          None => ()
        }
      }
    }
    _ =>
      if !live.last_rich_resolved.is_empty() {
        live.last_rich_resolved = ""
        (host.set_prop)(live.node, CustomProp("__rich_resolved", Str("")))
        live.content_dirty = true
        live.style_dirty = true
        layout_changed = true
        match mark_needs_layout {
          Some(f) => f()
          None => ()
        }
      }
  }
  (layout_changed, resolved.child_inherited)
}

///|
fn[Node] resolve_style_subtree(
  host : @UiHostCore.HostOps[Node],
  style_state : StyleState,
  active_engine : @FabricStyle.StyleEngine,
  active_scope : String?,
  mark_needs_layout : (() -> Unit)?,
  ensure_listener : (HostNode[Node]) -> Unit,
  nodes : Array[HostNode[Node]],
  inherited : @FabricStyle.InheritedContext,
  ancestor_styled : Bool,
  focus_within_ids : Map[Int32, Bool],
) -> Bool {
  let mut layout_changed = false
  let count = nodes.length()
  let has_inherited_text = ancestor_styled &&
    inherited_has_text_overrides(inherited)
  for idx in 0..<count {
    let live = nodes[idx]
    if live.disposed {
      continue
    }
    let (node_engine, node_inherited, node_scope) = match live.theme_scope {
      Some(scope) =>
        match style_state.scoped_engines.get(scope) {
          Some((scoped_eng, dark_opt)) => {
            let eff_inh = match dark_opt {
              Some(d) => { ..inherited, dark: d, }
              None => inherited
            }
            (scoped_eng, eff_inh, Some(scope))
          }
          None => (active_engine, inherited, active_scope)
        }
      None => (active_engine, inherited, active_scope)
    }
    let has_rich = live.props.get("custom:__rich_runs")
      is Some(CustomProp(_, Str(raw_rich))) &&
      !raw_rich.is_empty()
    let self_styled = !live.class_name.is_empty() ||
      live.chrome_override is Some(_) ||
      has_rich ||
      !live.last_rich_resolved.is_empty()
    let apply_inherited_label = !self_styled &&
      has_inherited_text &&
      (live.kind == Label || live.kind == Paragraph)
    if !self_styled && !apply_inherited_label {
      live.last_node_inherited = None
      live.last_child_inherited = None
      live.last_scope = node_scope
      let mut reset_affects_layout = false
      if live.committed_visuals is Some(prev_vis) {
        style_state.transitions.remove_node(live.id)
        let reset_vis : @FabricStyle.NodeVisuals = {
          ..@FabricStyle.NodeVisuals::default(),
          chrome_mode: default_chrome_for_kind(live.kind, live.props),
        }
        let (vpatch, vchanged) = @FabricStyle.diff_visuals(
          Some(prev_vis),
          reset_vis,
        )
        if vchanged {
          reset_affects_layout = !vpatch.is_visual_only_from(Some(prev_vis))
          style_state.patches_applied += 1
          (host.apply_visuals)(live.node, reset_vis, vpatch)
        }
        live.committed_visuals = None
      }
      if live.resolved_layout is Some(_) {
        live.resolved_layout = None
        (host.apply_layout)(live.node, None)
        if !host.engine_layout {
          for k, prop in live.props {
            if k != "class" && k != "chrome" && is_layout_style_prop(k) {
              (host.set_prop)(live.node, prop)
            }
          }
        }
        live.style_dirty = true
        if reset_affects_layout {
          live.content_dirty = true
        }
        layout_changed = true
        match mark_needs_layout {
          Some(f) => f()
          None => ()
        }
      } else if reset_affects_layout {
        live.style_dirty = true
        live.content_dirty = true
        layout_changed = true
        match mark_needs_layout {
          Some(f) => f()
          None => ()
        }
      }
      if live.tracked_states != 0U {
        live.tracked_states = 0U
        (host.set_tracked_states)(live.node, 0U)
        ensure_listener(live)
      }
      if !live.children.is_empty() {
        if resolve_style_subtree(
            host,
            style_state,
            node_engine,
            node_scope,
            mark_needs_layout,
            ensure_listener,
            live.children,
            node_inherited,
            ancestor_styled,
            focus_within_ids,
          ) {
          layout_changed = true
        }
      }
      continue
    }
    let mut pos_mask : UInt32 = 0U
    if idx == 0 {
      pos_mask = pos_mask | @Tailwind.TW_POS_FIRST
    }
    if idx + 1 == count {
      pos_mask = pos_mask | @Tailwind.TW_POS_LAST
    }
    if count == 1 {
      pos_mask = pos_mask | @Tailwind.TW_POS_ONLY
    }
    if idx % 2 == 0 {
      pos_mask = pos_mask | @Tailwind.TW_POS_ODD
    } else {
      pos_mask = pos_mask | @Tailwind.TW_POS_EVEN
    }
    let (node_layout_changed, child_inherited) = resolve_single_styled_node(
      host,
      style_state,
      node_engine,
      node_scope,
      mark_needs_layout,
      ensure_listener,
      live,
      node_inherited,
      pos_mask,
      focus_within_ids.get(live.id).unwrap_or(false),
    )
    if node_layout_changed {
      layout_changed = true
    }
    if !live.children.is_empty() {
      if resolve_style_subtree(
          host,
          style_state,
          node_engine,
          node_scope,
          mark_needs_layout,
          ensure_listener,
          live.children,
          child_inherited,
          true,
          focus_within_ids,
        ) {
        layout_changed = true
      }
    }
  }
  layout_changed
}

///|
fn[Node] run_targeted_style_pass(
  host : @UiHostCore.HostOps[Node],
  style_state : StyleState,
  mark_needs_layout : (() -> Unit)?,
  ensure_listener : (HostNode[Node]) -> Unit,
  live : HostNode[Node],
) -> Bool {
  if live.disposed {
    return false
  }
  guard live.last_node_inherited is Some(node_inherited) else { return false }
  let has_rich = live.props.get("custom:__rich_runs")
    is Some(CustomProp(_, Str(raw_rich))) &&
    !raw_rich.is_empty()
  let self_styled = !live.class_name.is_empty() ||
    live.chrome_override is Some(_) ||
    has_rich ||
    !live.last_rich_resolved.is_empty()
  let apply_inherited_label = !self_styled &&
    inherited_has_text_overrides(node_inherited) &&
    (live.kind == Label || live.kind == Paragraph)
  if !self_styled && !apply_inherited_label {
    return false
  }
  let node_engine = match live.last_scope {
    Some(scope) =>
      match style_state.scoped_engines.get(scope) {
        Some((scoped_eng, _)) => scoped_eng
        None => style_state.engine
      }
    None => style_state.engine
  }
  let prev_child_inherited = live.last_child_inherited
  let (layout_changed, child_inherited) = resolve_single_styled_node(
    host,
    style_state,
    node_engine,
    live.last_scope,
    mark_needs_layout,
    ensure_listener,
    live,
    node_inherited,
    live.last_pos_mask,
    live.focused,
  )
  let mut any_layout_changed = layout_changed
  if !live.children.is_empty() && prev_child_inherited != Some(child_inherited) {
    if resolve_style_subtree(
        host,
        style_state,
        node_engine,
        live.last_scope,
        mark_needs_layout,
        ensure_listener,
        live.children,
        child_inherited,
        true,
        Map([]),
      ) {
      any_layout_changed = true
    }
  }
  any_layout_changed
}

///|
fn[Node] run_style_pass(
  host : @UiHostCore.HostOps[Node],
  style_state : StyleState,
  mark_needs_layout : (() -> Unit)?,
  ensure_listener : (HostNode[Node]) -> Unit,
  root_children : Array[HostNode[Node]],
) -> Bool {
  if !style_state.dirty {
    return false
  }
  style_state.dirty = false
  let (vw, vh, _scale) = (host.viewport_size)()
  let base_inherited : @FabricStyle.InheritedContext = {
    ..@FabricStyle.InheritedContext::default(),
    dark: style_state.dark,
    window_active: style_state.window_active,
    reduce_motion: style_state.reduce_motion,
    rtl: style_state.rtl,
    viewport_w: vw,
    viewport_h: vh,
    container_w: vw,
    safe_area: style_state.safe_area,
  }
  let focus_within_ids : Map[Int32, Bool] = Map([])
  ignore(collect_focus_within(root_children, focus_within_ids))
  resolve_style_subtree(
    host,
    style_state,
    style_state.engine,
    None,
    mark_needs_layout,
    ensure_listener,
    root_children,
    base_inherited,
    false,
    focus_within_ids,
  )
}

///|
fn[Node] step_style_transitions(
  host : @UiHostCore.HostOps[Node],
  style_state : StyleState,
  nodes_by_id : Map[Int32, HostNode[Node]],
  dt_ms : Double,
) -> Bool {
  if !style_state.transitions.has_active() {
    return false
  }
  let updates = style_state.transitions.step(dt_ms)
  for pair in updates {
    let (id, next_vis) = pair
    match nodes_by_id.get(id) {
      Some(live) if !live.disposed => {
        let (patch, changed) = @FabricStyle.diff_visuals(
          live.committed_visuals,
          next_vis,
        )
        if changed {
          live.committed_visuals = Some(next_vis)
          style_state.patches_applied += 1
          (host.apply_visuals)(live.node, next_vis, patch)
        }
      }
      _ => ()
    }
  }
  style_state.transitions.has_active()
}
