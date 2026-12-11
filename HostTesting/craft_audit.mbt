///|
/// Automated UI craft audit gates (`scroll_faults`, `unseen_press_faults`,
/// `unnamed_press_faults`, `light_audit`, `assert_ui_craft`) and same-frame
/// differential layout cache parity (`assert_layout_cache_parity`) for
/// `@UiHost.UiHostSession`.

///|
/// Category of UI craft defect detected by `HostTesting` audit gates.
#derive(Eq, Debug)
pub(all) enum UiCraftFaultKind {
  ScrollUnboundedAncestor
  UnseenPressZeroSize
  UnseenPressClipped
  UnnamedPress
  LayoutGeometry(@UiHost.LayoutAuditIssueKind)
}

///|
pub impl Show for UiCraftFaultKind with fn output(self, logger) {
  match self {
    ScrollUnboundedAncestor => logger.write_string("scroll_unbounded_ancestor")
    UnseenPressZeroSize => logger.write_string("unseen_press_zero_size")
    UnseenPressClipped => logger.write_string("unseen_press_clipped")
    UnnamedPress => logger.write_string("unnamed_press")
    LayoutGeometry(k) => {
      logger.write_string("layout_geometry:")
      Show::output(k, logger)
    }
  }
}

///|
/// Structured UI craft fault reported by `scroll_faults`, `unseen_press_faults`,
/// `unnamed_press_faults`, and `light_audit`.
#derive(Eq, Debug)
pub(all) struct UiCraftFault {
  kind : UiCraftFaultKind
  node_id : Int32
  ancestor_id : Int32
  node_kind : @UiHostCore.NativeKind
  testid : String
  detail : String
  rect : @Taffy.Rect
}

///|
pub impl Show for UiCraftFault with fn output(self, logger) {
  let label = if self.testid.is_empty() {
    "#\{self.node_id}"
  } else {
    "#\{self.node_id}(\{self.testid})"
  }
  logger.write_string(
    "[\{self.kind}] \{label} \{self.node_kind}: \{self.detail}",
  )
}

///|
/// Combined audit report returned by `light_audit` / `assert_ui_craft`.
#derive(Eq, Debug)
pub(all) struct UiCraftAuditReport {
  scroll_faults : Array[UiCraftFault]
  unseen_press_faults : Array[UiCraftFault]
  unnamed_press_faults : Array[UiCraftFault]
  layout_faults : Array[UiCraftFault]
  faults : Array[UiCraftFault]
}

///|
pub impl Show for UiCraftAuditReport with fn output(self, logger) {
  logger.write_string(self.format_summary())
}

///|
/// Return `true` when any UI craft fault was detected.
pub fn UiCraftAuditReport::has_faults(self : UiCraftAuditReport) -> Bool {
  !self.faults.is_empty()
}

///|
/// Return the total count of UI craft faults across all gates.
pub fn UiCraftAuditReport::fault_count(self : UiCraftAuditReport) -> Int32 {
  self.faults.length()
}

///|
/// Single-line summary of UI craft audit counts.
pub fn UiCraftAuditReport::format_summary(self : UiCraftAuditReport) -> String {
  "faults=\{self.faults.length()} scroll=\{self.scroll_faults.length()} unseen_press=\{self.unseen_press_faults.length()} unnamed_press=\{self.unnamed_press_faults.length()} layout=\{self.layout_faults.length()}"
}

///|
/// Single node rectangle mismatch between cached/incremental layout and fresh
/// full recomputation.
#derive(Eq, Debug)
pub(all) struct LayoutCacheDiff {
  node_id : Int32
  testid : String
  detail : String
  cached : @Taffy.Rect?
  fresh : @Taffy.Rect?
}

///|
pub impl Show for LayoutCacheDiff with fn output(self, logger) {
  let label = if self.testid.is_empty() {
    "#\{self.node_id}"
  } else {
    "#\{self.node_id}(\{self.testid})"
  }
  logger.write_string("layout_parity_diff \{label}: \{self.detail}")
}

///|
fn is_finite_num(v : Double) -> Bool {
  !v.is_nan() && !v.is_inf()
}

///|
fn[Node] host_node_testid_str(live : @UiHost.HostNode[Node]) -> String {
  match live.props.get("testid") {
    Some(TestId(tid)) => tid
    _ => ""
  }
}

///|
fn[Node] is_craft_node_hidden(live : @UiHost.HostNode[Node]) -> Bool {
  if live.disposed {
    return true
  }
  match live.committed_visuals {
    Some(vis) if vis.view.hidden => return true
    _ => ()
  }
  match live.resolved_layout {
    Some(rl) if rl.display == DisplayNone => return true
    _ => ()
  }
  false
}

///|
fn dim_is_bounded(dim : @Taffy.Dimension, parent_bounded : Bool) -> Bool {
  match dim {
    Length(v) => is_finite_num(v) && v >= 0.0
    Percent(p) => parent_bounded && is_finite_num(p)
    Stretch => parent_bounded
    Auto
    | Fr(_)
    | MinContent
    | MaxContent
    | FitContent(_)
    | FitContentPercent(_)
    | FitContentKeyword
    | Calc(_) => false
  }
}

///|
fn[Node] node_flex_grow(live : @UiHost.HostNode[Node]) -> Double {
  match live.resolved_layout {
    Some(rl) => rl.flex_grow
    None =>
      match live.props.get("flex_grow") {
        Some(FlexGrow(g)) => g
        _ =>
          match live.props.get("grow") {
            Some(Grow(true)) => 1.0
            _ => if live.kind == Spacer { 1.0 } else { 0.0 }
          }
      }
  }
}

///|
fn[Node] node_is_row_flex(live : @UiHost.HostNode[Node]) -> Bool {
  match live.resolved_layout {
    Some(rl) => rl.flex_direction == Row || rl.flex_direction == RowReverse
    None =>
      match live.kind {
        HStack | RowButton => true
        Scroll => live.props.get("horizontal") is Some(Horizontal(true))
        _ => false
      }
  }
}

///|
fn[Node] node_align_items(live : @UiHost.HostNode[Node]) -> @UiHostCore.Align {
  match live.resolved_layout {
    Some(rl) =>
      match rl.align_items {
        FlexStart | Start => Start
        Center => Center
        FlexEnd | End => End
        _ => Stretch
      }
    None =>
      match live.props.get("align") {
        Some(Align(a)) => a
        _ => Stretch
      }
  }
}

///|
fn[Node] node_eff_align_self(
  live : @UiHost.HostNode[Node],
  parent_align : @UiHostCore.Align,
) -> @UiHostCore.Align {
  match live.resolved_layout {
    Some(rl) =>
      match rl.align_self {
        Some(FlexStart | Start) => Start
        Some(Center) => Center
        Some(FlexEnd | End) => End
        Some(Stretch) => Stretch
        _ => parent_align
      }
    None => parent_align
  }
}

///|
fn[Node] node_bounded_axes(
  live : @UiHost.HostNode[Node],
  parent_kind : @UiHostCore.NativeKind,
  parent_is_row : Bool,
  parent_align : @UiHostCore.Align,
  parent_w_bounded : Bool,
  parent_h_bounded : Bool,
) -> (Bool, Bool) {
  let rl_opt = live.resolved_layout
  let has_prop_w = live.props.contains("width") ||
    live.props.contains("max_width")
  let has_prop_h = live.props.contains("height") ||
    live.props.contains("max_height")
  let (rl_w, rl_h, abs_w, abs_h) = match rl_opt {
    Some(rl) => {
      let rw = dim_is_bounded(rl.width, parent_w_bounded) ||
        dim_is_bounded(rl.max_width, parent_w_bounded)
      let rh = dim_is_bounded(rl.height, parent_h_bounded) ||
        dim_is_bounded(rl.max_height, parent_h_bounded)
      let aw = rl.position == Absolute &&
        rl.inset.left != Auto &&
        rl.inset.right != Auto &&
        parent_w_bounded
      let ah = rl.position == Absolute &&
        rl.inset.top != Auto &&
        rl.inset.bottom != Auto &&
        parent_h_bounded
      (rw, rh, aw, ah)
    }
    None => (false, false, false, false)
  }
  let grow = node_flex_grow(live)
  let self_align = node_eff_align_self(live, parent_align)
  let w_bounded = if live.kind == Popover {
    has_prop_w || rl_w || live.props.contains("anchor_width")
  } else if parent_kind == ZStack {
    has_prop_w || rl_w || abs_w || (self_align == Stretch && parent_w_bounded)
  } else if parent_is_row {
    has_prop_w || rl_w || abs_w || (grow > 0.0 && parent_w_bounded)
  } else {
    has_prop_w || rl_w || abs_w || (self_align == Stretch && parent_w_bounded)
  }
  let h_bounded = if live.kind == Popover {
    has_prop_h || rl_h
  } else if parent_kind == ZStack {
    has_prop_h || rl_h || abs_h || (self_align == Stretch && parent_h_bounded)
  } else if parent_is_row {
    has_prop_h || rl_h || abs_h || (self_align == Stretch && parent_h_bounded)
  } else {
    has_prop_h || rl_h || abs_h || (grow > 0.0 && parent_h_bounded)
  }
  (w_bounded, h_bounded)
}

///|
/// Check that every flex ancestor of every visible `Scroll` node has bounded
/// height (or bounded width for horizontal-only scrollables).
///
/// Unbounded flex ancestors cause `Scroll` containers to either expand to full
/// content height (disabling scrolling) or collapse to zero height.
pub fn[Node] scroll_faults(
  session : @UiHost.UiHostSession[Node],
) -> Array[UiCraftFault] {
  let faults : Array[UiCraftFault] = []
  let root = session.root_node()
  fn walk(
    nodes : Array[@UiHost.HostNode[Node]],
    parent_kind : @UiHostCore.NativeKind,
    parent_is_row : Bool,
    parent_align : @UiHostCore.Align,
    parent_w_bounded : Bool,
    parent_h_bounded : Bool,
    ancestors : Array[(@UiHost.HostNode[Node], Bool, Bool, Bool)],
  ) -> Unit {
    for live in nodes {
      if is_craft_node_hidden(live) {
        continue
      }
      if live.kind == Popover && !(live.props.get("open") is Some(Open(true))) {
        continue
      }
      let (w_bounded, h_bounded) = node_bounded_axes(
        live, parent_kind, parent_is_row, parent_align, parent_w_bounded, parent_h_bounded,
      )
      if live.kind == Scroll {
        let is_horiz = live.props.get("horizontal") is Some(Horizontal(true)) &&
          !(live.props.get("vertical") is Some(Vertical(true)))
        for entry in ancestors {
          let (anc, is_flex, anc_w_b, anc_h_b) = entry
          if !is_flex {
            continue
          }
          if !is_horiz && !anc_h_b {
            let anc_tid = host_node_testid_str(anc)
            let anc_label = if anc_tid.is_empty() {
              "#\{anc.id}"
            } else {
              "#\{anc.id}(\{anc_tid})"
            }
            faults.push({
              kind: ScrollUnboundedAncestor,
              node_id: live.id,
              ancestor_id: anc.id,
              node_kind: live.kind,
              testid: host_node_testid_str(live),
              detail: "vertical Scroll inside unbounded flex ancestor \{anc.kind} \{anc_label}",
              rect: live.last_frame.unwrap_or(
                @Taffy.Rect::new(x=0.0, y=0.0, w=0.0, h=0.0),
              ),
            })
          } else if is_horiz && !anc_w_b {
            let anc_tid = host_node_testid_str(anc)
            let anc_label = if anc_tid.is_empty() {
              "#\{anc.id}"
            } else {
              "#\{anc.id}(\{anc_tid})"
            }
            faults.push({
              kind: ScrollUnboundedAncestor,
              node_id: live.id,
              ancestor_id: anc.id,
              node_kind: live.kind,
              testid: host_node_testid_str(live),
              detail: "horizontal Scroll inside unbounded flex ancestor \{anc.kind} \{anc_label}",
              rect: live.last_frame.unwrap_or(
                @Taffy.Rect::new(x=0.0, y=0.0, w=0.0, h=0.0),
              ),
            })
          }
        }
      }
      if live.kind.is_container() && !live.children.is_empty() {
        let is_flex = match live.kind {
          VStack | HStack | ZStack | RowButton => true
          _ =>
            match live.resolved_layout {
              Some(rl) => rl.display == Flex
              None => false
            }
        }
        let next_anc = ancestors.copy()
        next_anc.push((live, is_flex, w_bounded, h_bounded))
        let my_is_row = node_is_row_flex(live)
        let my_align = node_align_items(live)
        let child_w_b = if live.kind == Scroll {
          let horiz = live.props.get("horizontal") is Some(Horizontal(true))
          !horiz && w_bounded
        } else {
          w_bounded
        }
        let child_h_b = if live.kind == Scroll {
          let horiz = live.props.get("horizontal") is Some(Horizontal(true))
          horiz && h_bounded
        } else {
          h_bounded
        }
        walk(
          live.children,
          live.kind,
          my_is_row,
          my_align,
          child_w_b,
          child_h_b,
          next_anc,
        )
      }
    }
  }
  walk(root.children, Root, false, Stretch, true, true, [])
  faults
}

///|
fn[Node] is_interactive_target(live : @UiHost.HostNode[Node]) -> Bool {
  match live.kind {
    Button
    | RowButton
    | Checkbox
    | Switch
    | Segmented
    | MenuButton
    | SearchField
    | TextField
    | Slider => true
    Custom(_) =>
      match live.props.get("custom:aria-role") {
        Some(CustomProp(_, Str(r))) =>
          match r {
            "button"
            | "link"
            | "checkbox"
            | "switch"
            | "menuitem"
            | "tab"
            | "slider"
            | "textbox"
            | "searchbox" => true
            _ => false
          }
        _ =>
          match live.props.get("custom:aria_role") {
            Some(CustomProp(_, Str(r))) =>
              match r {
                "button"
                | "link"
                | "checkbox"
                | "switch"
                | "menuitem"
                | "tab"
                | "slider"
                | "textbox"
                | "searchbox" => true
                _ => false
              }
            _ => false
          }
      }
    _ => live.has_events || live.event_listener is Some(_)
  }
}

///|
priv struct ClipBox {
  x0 : Double
  y0 : Double
  x1 : Double
  y1 : Double
}

///|
fn clip_box_intersect(a : ClipBox, b : ClipBox) -> ClipBox {
  let x0 = a.x0.max(b.x0)
  let y0 = a.y0.max(b.y0)
  let x1 = a.x1.min(b.x1)
  let y1 = a.y1.min(b.y1)
  { x0, y0, x1: x1.max(x0), y1: y1.max(y0), }
}

///|
fn clip_box_overlap(a : ClipBox, b : ClipBox) -> (Double, Double) {
  let w = (a.x1.min(b.x1) - a.x0.max(b.x0)).max(0.0)
  let h = (a.y1.min(b.y1) - a.y0.max(b.y0)).max(0.0)
  (w, h)
}

///|
fn[Node] session_viewport_size(
  session : @UiHost.UiHostSession[Node],
) -> (Double, Double) {
  let root = session.root_node()
  match session.frame_of_id(root.id) {
    Some(r) if r.w > 0.0 && r.h > 0.0 => (r.w, r.h)
    _ =>
      match root.last_frame {
        Some(r) if r.w > 0.0 && r.h > 0.0 => (r.w, r.h)
        _ => {
          let mut max_r = 0.0
          let mut max_b = 0.0
          for c in root.children {
            match c.last_frame {
              Some(r) => {
                max_r = max_r.max(r.x + r.w)
                max_b = max_b.max(r.y + r.h)
              }
              None => ()
            }
          }
          (max_r, max_b)
        }
      }
  }
}

///|
/// Detect visible clickable/interactive targets with zero size (`w <= 0` or
/// `h <= 0`) or completely clipped outside the viewport / overflow-hidden
/// ancestors at rest.
pub fn[Node] unseen_press_faults(
  session : @UiHost.UiHostSession[Node],
  min_visible_px~ : Double = 0.5,
) -> Array[UiCraftFault] {
  let faults : Array[UiCraftFault] = []
  let root = session.root_node()
  let (vp_w, vp_h) = session_viewport_size(session)
  let has_vp = vp_w > 0.0 && vp_h > 0.0
  let root_clip : ClipBox = { x0: 0.0, y0: 0.0, x1: vp_w, y1: vp_h, }
  fn walk(
    nodes : Array[@UiHost.HostNode[Node]],
    parent_id : Int32,
    parent_abs_x : Double,
    parent_abs_y : Double,
    clip : ClipBox,
  ) -> Unit {
    for live in nodes {
      if is_craft_node_hidden(live) {
        continue
      }
      if live.kind == Popover && !(live.props.get("open") is Some(Open(true))) {
        continue
      }
      let interactive = is_interactive_target(live)
      match live.last_frame {
        None =>
          if interactive {
            faults.push({
              kind: UnseenPressZeroSize,
              node_id: live.id,
              ancestor_id: parent_id,
              node_kind: live.kind,
              testid: host_node_testid_str(live),
              detail: "interactive \{live.kind} has no laid-out frame",
              rect: @Taffy.Rect::new(x=0.0, y=0.0, w=0.0, h=0.0),
            })
          }
        Some(rect) => {
          let abs_x = parent_abs_x + rect.x
          let abs_y = parent_abs_y + rect.y
          let abs_box : ClipBox = {
            x0: abs_x,
            y0: abs_y,
            x1: abs_x + rect.w.max(0.0),
            y1: abs_y + rect.h.max(0.0),
          }
          if interactive {
            if !is_finite_num(rect.w) ||
              !is_finite_num(rect.h) ||
              rect.w <= 0.0 ||
              rect.h <= 0.0 {
              faults.push({
                kind: UnseenPressZeroSize,
                node_id: live.id,
                ancestor_id: parent_id,
                node_kind: live.kind,
                testid: host_node_testid_str(live),
                detail: "interactive \{live.kind} has zero/non-positive size (\{rect.w}x\{rect.h})",
                rect,
              })
            } else if has_vp {
              let (vis_w, vis_h) = clip_box_overlap(abs_box, clip)
              if vis_w < min_visible_px || vis_h < min_visible_px {
                faults.push({
                  kind: UnseenPressClipped,
                  node_id: live.id,
                  ancestor_id: parent_id,
                  node_kind: live.kind,
                  testid: host_node_testid_str(live),
                  detail: "interactive \{live.kind} at (\{abs_box.x0}, \{abs_box.y0}, \{rect.w}, \{rect.h}) is clipped outside visible bounds (\{clip.x0}..\{clip.x1}, \{clip.y0}..\{clip.y1})",
                  rect,
                })
              }
            }
          }
          if live.kind.is_container() && !live.children.is_empty() {
            let clips_children = match live.committed_visuals {
              Some(vis) => vis.view.clips
              None => false
            }
            let next_clip = if live.kind == Scroll {
              let scroll_inter = clip_box_intersect(clip, abs_box)
              let scroll_has_area = scroll_inter.x1 > scroll_inter.x0 &&
                scroll_inter.y1 > scroll_inter.y0
              if !scroll_has_area {
                scroll_inter
              } else {
                let horiz = live.props.get("horizontal")
                  is Some(Horizontal(true))
                let (doc_w, doc_h) = live.last_scroll_size.unwrap_or(
                  (rect.w, rect.h),
                )
                // Items inside a visible Scroll are reachable along the scroll
                // axis up to `scroll_content_size`, while the cross axis stays
                // clipped to the visible Scroll viewport.
                if horiz {
                  {
                    x0: abs_x,
                    y0: scroll_inter.y0,
                    x1: abs_x + doc_w.max(rect.w),
                    y1: scroll_inter.y1,
                  }
                } else {
                  {
                    x0: scroll_inter.x0,
                    y0: abs_y,
                    x1: scroll_inter.x1,
                    y1: abs_y + doc_h.max(rect.h),
                  }
                }
              }
            } else if clips_children {
              clip_box_intersect(clip, abs_box)
            } else {
              clip
            }
            let child_origin_x = if live.kind == Scroll {
              abs_x - live.scroll_offset_x
            } else {
              abs_x
            }
            let child_origin_y = if live.kind == Scroll {
              abs_y - live.scroll_offset_y
            } else {
              abs_y
            }
            walk(
              live.children,
              live.id,
              child_origin_x,
              child_origin_y,
              next_clip,
            )
          }
        }
      }
    }
  }
  walk(root.children, root.id, 0.0, 0.0, root_clip)
  faults
}

///|
fn[Node] custom_str_prop(
  live : @UiHost.HostNode[Node],
  key : String,
) -> String? {
  match live.props.get(key) {
    Some(CustomProp(_, Str(s))) => {
      let trimmed = s.trim()
      if trimmed.is_empty() {
        None
      } else {
        Some(trimmed.to_owned())
      }
    }
    _ => None
  }
}

///|
fn[Node] node_has_accessible_label(live : @UiHost.HostNode[Node]) -> Bool {
  custom_str_prop(live, "custom:aria-label") is Some(_) ||
  custom_str_prop(live, "custom:aria_label") is Some(_) ||
  custom_str_prop(live, "custom:accessibility_label") is Some(_) ||
  custom_str_prop(live, "custom:accessibilityLabel") is Some(_) ||
  custom_str_prop(live, "custom:aria-labelledby") is Some(_)
}

///|
fn[Node] node_has_direct_visible_text(live : @UiHost.HostNode[Node]) -> Bool {
  match live.props.get("title") {
    Some(Title(s)) if !s.trim().is_empty() => return true
    _ => ()
  }
  match live.props.get("text") {
    Some(Text(s)) if !s.trim().is_empty() => return true
    _ => ()
  }
  match live.props.get("value") {
    Some(Value(s)) if !s.trim().is_empty() => return true
    _ => ()
  }
  match live.props.get("placeholder") {
    Some(Placeholder(s)) if !s.trim().is_empty() => return true
    _ => ()
  }
  match live.props.get("items") {
    Some(Items(pairs)) =>
      for pair in pairs {
        if !pair.1.trim().is_empty() {
          return true
        }
      }
    _ => ()
  }
  if !live.last_rich_resolved.trim().is_empty() {
    return true
  }
  match live.props.get("custom:__rich_runs") {
    Some(CustomProp(_, Str(raw))) if !raw.is_empty() => {
      for run in @UiHostCore.decode_rich_runs(raw) {
        if !run.text.trim().is_empty() {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn[Node] subtree_has_visible_text_or_label(
  live : @UiHost.HostNode[Node],
) -> Bool {
  if is_craft_node_hidden(live) {
    return false
  }
  if node_has_accessible_label(live) || node_has_direct_visible_text(live) {
    return true
  }
  for child in live.children {
    if subtree_has_visible_text_or_label(child) {
      return true
    }
  }
  false
}

///|
/// Detect visible interactive nodes missing both an accessible label
/// (`aria-label` / `aria_label` / `accessibility_label`) and visible text
/// (`Title`, `Text`, `Value`, `Placeholder`, `Items`, rich text, or descendant text).
pub fn[Node] unnamed_press_faults(
  session : @UiHost.UiHostSession[Node],
) -> Array[UiCraftFault] {
  let faults : Array[UiCraftFault] = []
  let root = session.root_node()
  fn walk(nodes : Array[@UiHost.HostNode[Node]], parent_id : Int32) -> Unit {
    for live in nodes {
      if is_craft_node_hidden(live) {
        continue
      }
      if live.kind == Popover && !(live.props.get("open") is Some(Open(true))) {
        continue
      }
      if is_interactive_target(live) {
        let named = node_has_accessible_label(live) ||
          node_has_direct_visible_text(live) ||
          subtree_has_visible_text_or_label(live)
        if !named {
          faults.push({
            kind: UnnamedPress,
            node_id: live.id,
            ancestor_id: parent_id,
            node_kind: live.kind,
            testid: host_node_testid_str(live),
            detail: "visible interactive \{live.kind} has neither accessible label nor visible text",
            rect: live.last_frame.unwrap_or(
              @Taffy.Rect::new(x=0.0, y=0.0, w=0.0, h=0.0),
            ),
          })
        }
      }
      if !live.children.is_empty() {
        walk(live.children, live.id)
      }
    }
  }
  walk(root.children, root.id)
  faults
}

///|
/// Compare current cached/incremental layout rects on `session` against a fresh
/// full recomputation from a throwaway `@Taffy.LayoutTree` on the exact same
/// `UiHostSession` tree. Returns all per-node rect mismatches (empty = parity).
pub fn[Node] layout_cache_parity_diffs(
  session : @UiHost.UiHostSession[Node],
  tolerance~ : Double = 0.0,
) -> Array[LayoutCacheDiff] {
  let tol = if is_finite_num(tolerance) && tolerance >= 0.0 {
    tolerance
  } else {
    0.0
  }
  let cached = session.snapshot_layout_rects()
  let fresh = session.compute_fresh_layout_rects()
  let diffs : Array[LayoutCacheDiff] = []
  for id, c_rect in cached {
    let tid = session.node_testid_of(id).unwrap_or("")
    match fresh.get(id) {
      None =>
        diffs.push({
          node_id: id,
          testid: tid,
          detail: "node present in cached layout but missing in fresh recomputation",
          cached: Some(c_rect),
          fresh: None,
        })
      Some(f_rect) =>
        if (c_rect.x - f_rect.x).abs() > tol ||
          (c_rect.y - f_rect.y).abs() > tol ||
          (c_rect.w - f_rect.w).abs() > tol ||
          (c_rect.h - f_rect.h).abs() > tol {
          diffs.push({
            node_id: id,
            testid: tid,
            detail: "cached (\{c_rect.x}, \{c_rect.y}, \{c_rect.w}, \{c_rect.h}) != fresh (\{f_rect.x}, \{f_rect.y}, \{f_rect.w}, \{f_rect.h})",
            cached: Some(c_rect),
            fresh: Some(f_rect),
          })
        }
    }
  }
  for id, f_rect in fresh {
    if !cached.contains(id) {
      let tid = session.node_testid_of(id).unwrap_or("")
      diffs.push({
        node_id: id,
        testid: tid,
        detail: "node present in fresh recomputation but missing in cached layout",
        cached: None,
        fresh: Some(f_rect),
      })
    }
  }
  diffs
}

///|
/// Assert exact same-frame differential parity between the session's
/// incremental/cached layout and a fresh full `@Taffy.LayoutTree` recomputation.
pub fn[Node] assert_layout_cache_parity(
  session : @UiHost.UiHostSession[Node],
  tolerance~ : Double = 0.0,
) -> Unit raise Failure {
  let diffs = layout_cache_parity_diffs(session, tolerance~)
  if !diffs.is_empty() {
    let buf = StringBuilder()
    buf.write_string("layout cache parity mismatch (\{diffs.length()} nodes):")
    for d in diffs {
      buf.write_string("\n  - \{d}")
    }
    fail(buf.to_string())
  }
}

///|
/// Run all UI craft audit gates (`scroll_faults`, `unseen_press_faults`,
/// `unnamed_press_faults`, and optionally `audit_layout_tree`) and return a
/// structured `UiCraftAuditReport`.
pub fn[Node] light_audit(
  session : @UiHost.UiHostSession[Node],
  include_layout_audit~ : Bool = true,
) -> UiCraftAuditReport {
  let s_faults = scroll_faults(session)
  let unseen = unseen_press_faults(session)
  let unnamed = unnamed_press_faults(session)
  let layout_faults : Array[UiCraftFault] = []
  if include_layout_audit {
    let report = session.audit_layout_tree()
    for issue in report.issues {
      layout_faults.push({
        kind: LayoutGeometry(issue.kind),
        node_id: issue.node_id,
        ancestor_id: issue.parent_id,
        node_kind: issue.node_kind,
        testid: issue.testid,
        detail: issue.detail,
        rect: issue.rect,
      })
    }
  }
  let faults : Array[UiCraftFault] = Array(
    capacity=s_faults.length() +
      unseen.length() +
      unnamed.length() +
      layout_faults.length(),
  )
  for f in s_faults {
    faults.push(f)
  }
  for f in unseen {
    faults.push(f)
  }
  for f in unnamed {
    faults.push(f)
  }
  for f in layout_faults {
    faults.push(f)
  }
  {
    scroll_faults: s_faults,
    unseen_press_faults: unseen,
    unnamed_press_faults: unnamed,
    layout_faults,
    faults,
  }
}

///|
/// Assert that `session` passes `light_audit` (and optionally
/// `assert_layout_cache_parity`), failing with the full fault list if any gate
/// fails.
pub fn[Node] assert_ui_craft(
  session : @UiHost.UiHostSession[Node],
  include_layout_audit~ : Bool = true,
  check_layout_parity~ : Bool = true,
  parity_tolerance~ : Double = 0.0,
) -> UiCraftAuditReport raise Failure {
  let report = light_audit(session, include_layout_audit~)
  if report.has_faults() {
    let buf = StringBuilder()
    buf.write_string("ui craft audit failed (\{report.format_summary()}):")
    for f in report.faults {
      buf.write_string("\n  - \{f}")
    }
    fail(buf.to_string())
  }
  if check_layout_parity {
    assert_layout_cache_parity(session, tolerance=parity_tolerance)
  }
  report
}
