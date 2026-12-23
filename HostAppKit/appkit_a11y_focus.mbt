///|
/// AppKit keyboard navigation (`nextKeyView` loop) and `NSAccessibility` wiring
/// (ARIA roles, labels, states, wrapper-container transparency, and derived
/// labels for composite `RowButton` views).

///|
fn accessibility_target_view(node : AppKitNode) -> @AppKit.NSView {
  match node.kind {
    TextField =>
      match node.field {
        Some(tf) => tf.as_nsview()
        None => node.view
      }
    Switch =>
      match node.switch_ {
        Some(sw) => sw.as_nsview()
        None => node.view
      }
    Image =>
      match node.image_view {
        Some(iv) => iv.as_nsview()
        None => node.view
      }
    _ => node.view
  }
}

///|
fn map_aria_role_to_appkit(role : String) -> (String?, String?, Bool) {
  match role {
    "button" =>
      (
        Some(@AppKit.ns_accessibility_button_role().unwrap_or("AXButton")),
        None,
        true,
      )
    "checkbox" =>
      (
        Some(@AppKit.ns_accessibility_check_box_role().unwrap_or("AXCheckBox")),
        None,
        true,
      )
    "radio" =>
      (
        Some(
          @AppKit.ns_accessibility_radio_button_role().unwrap_or(
            "AXRadioButton",
          ),
        ),
        None,
        true,
      )
    "switch" =>
      (
        Some(@AppKit.ns_accessibility_check_box_role().unwrap_or("AXCheckBox")),
        @AppKit.ns_accessibility_switch_subrole(),
        true,
      )
    "textbox" =>
      (
        Some(
          @AppKit.ns_accessibility_text_field_role().unwrap_or("AXTextField"),
        ),
        None,
        true,
      )
    "searchbox" =>
      (
        Some(
          @AppKit.ns_accessibility_text_field_role().unwrap_or("AXTextField"),
        ),
        @AppKit.ns_accessibility_search_field_subrole(),
        true,
      )
    "combobox" =>
      (
        Some(@AppKit.ns_accessibility_combo_box_role().unwrap_or("AXComboBox")),
        None,
        true,
      )
    "listbox" =>
      (
        Some(@AppKit.ns_accessibility_list_role().unwrap_or("AXList")),
        None,
        false,
      )
    "option" =>
      (
        Some(@AppKit.ns_accessibility_menu_item_role().unwrap_or("AXMenuItem")),
        None,
        true,
      )
    "dialog" =>
      (
        Some(@AppKit.ns_accessibility_group_role().unwrap_or("AXGroup")),
        @AppKit.ns_accessibility_dialog_subrole(),
        false,
      )
    "tab" =>
      (
        Some(
          @AppKit.ns_accessibility_radio_button_role().unwrap_or(
            "AXRadioButton",
          ),
        ),
        @AppKit.ns_accessibility_tab_button_subrole(),
        true,
      )
    "tablist" =>
      (
        Some(@AppKit.ns_accessibility_tab_group_role().unwrap_or("AXTabGroup")),
        None,
        false,
      )
    "tabpanel" =>
      (
        Some(@AppKit.ns_accessibility_group_role().unwrap_or("AXGroup")),
        None,
        false,
      )
    "heading" =>
      (
        Some(@AppKit.ns_accessibility_heading_role().unwrap_or("AXHeading")),
        None,
        true,
      )
    "region" | "navigation" | "main" | "listitem" =>
      (
        Some(@AppKit.ns_accessibility_group_role().unwrap_or("AXGroup")),
        None,
        false,
      )
    "list" =>
      (
        Some(@AppKit.ns_accessibility_list_role().unwrap_or("AXList")),
        None,
        false,
      )
    "separator" =>
      (
        Some(@AppKit.ns_accessibility_splitter_role().unwrap_or("AXSplitter")),
        None,
        true,
      )
    "progressbar" =>
      (
        Some(
          @AppKit.ns_accessibility_progress_indicator_role().unwrap_or(
            "AXProgressIndicator",
          ),
        ),
        None,
        true,
      )
    "slider" =>
      (
        Some(@AppKit.ns_accessibility_slider_role().unwrap_or("AXSlider")),
        None,
        true,
      )
    "radiogroup" =>
      (
        Some(
          @AppKit.ns_accessibility_radio_group_role().unwrap_or("AXRadioGroup"),
        ),
        None,
        false,
      )
    "img" =>
      (
        Some(@AppKit.ns_accessibility_image_role().unwrap_or("AXImage")),
        None,
        true,
      )
    "link" =>
      (
        Some(@AppKit.ns_accessibility_link_role().unwrap_or("AXLink")),
        None,
        true,
      )
    "toolbar" =>
      (
        Some(@AppKit.ns_accessibility_toolbar_role().unwrap_or("AXToolbar")),
        None,
        false,
      )
    "menu" =>
      (
        Some(@AppKit.ns_accessibility_menu_role().unwrap_or("AXMenu")),
        None,
        false,
      )
    "menuitem" =>
      (
        Some(@AppKit.ns_accessibility_menu_item_role().unwrap_or("AXMenuItem")),
        None,
        true,
      )
    "grid" =>
      (
        Some(@AppKit.ns_accessibility_grid_role().unwrap_or("AXGrid")),
        None,
        false,
      )
    "table" =>
      (
        Some(@AppKit.ns_accessibility_table_role().unwrap_or("AXTable")),
        None,
        false,
      )
    _ => (None, None, false)
  }
}

///|
fn is_native_control_kind(kind : @UiHostCore.NativeKind) -> Bool {
  match kind {
    TextField
    | SearchField
    | Button
    | Checkbox
    | Switch
    | Slider
    | Segmented
    | MenuButton
    | Popover
    | Progress
    | Icon
    | Image
    | Label
    | Paragraph => true
    // Custom views (`define_view`) are real AppKit controls that own their
    // accessibility (e.g. NSSwitch title -> accessibility label); the ARIA
    // pass must not reset what the view itself set.
    Custom(_) => true
    _ => false
  }
}

///|
fn AppKitSurface::mark_row_button_ax_dirty(
  self : AppKitSurface,
  node_id : Int32,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if !node.ax_dirty {
    node.ax_dirty = true
    self.dirty_ax_buttons.push(node_id)
  }
}

///|
fn AppKitSurface::mark_ancestor_row_button_ax_dirty(
  self : AppKitSurface,
  start_id : Int32,
) -> Unit {
  let mut cur_id = start_id
  for _ in 0..<64 {
    guard self.nodes.get(cur_id) is Some(n) else { return }
    if n.kind == RowButton && n.aria_label.is_empty() {
      self.mark_row_button_ax_dirty(n.id)
      return
    }
    if n.parent_id < 0 || n.parent_id == cur_id {
      return
    }
    cur_id = n.parent_id
  }
}

///|
fn AppKitSurface::collect_descendant_ax_text(
  self : AppKitSurface,
  node_id : Int32,
  parts : Array[String],
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if node.view.is_hidden() {
    return
  }
  match node.kind {
    Label | Paragraph => {
      let s = if !node.label_shown.is_empty() {
        node.label_shown
      } else {
        node.label_text
      }
      let trimmed = s.trim()
      if !trimmed.is_empty() {
        parts.push(trimmed.to_owned())
      }
    }
    Button | Checkbox | MenuButton | Popover => {
      let trimmed = node.button_title.trim()
      if !trimmed.is_empty() {
        parts.push(trimmed.to_owned())
      }
    }
    Icon | Image => {
      let trimmed = node.aria_label.trim()
      if !trimmed.is_empty() {
        parts.push(trimmed.to_owned())
      }
    }
    _ =>
      for cid in node.logical_children {
        self.collect_descendant_ax_text(cid, parts)
      }
  }
}

///|
fn AppKitSurface::sync_row_button_derived_ax_label(
  self : AppKitSurface,
  node : AppKitNode,
) -> Unit {
  if node.kind != RowButton || !node.aria_label.is_empty() {
    return
  }
  let parts : Array[String] = []
  for cid in node.logical_children {
    self.collect_descendant_ax_text(cid, parts)
  }
  let buf = StringBuilder()
  for i in 0..<parts.length() {
    if i > 0 {
      buf.write_string(" ")
    }
    buf.write_string(parts[i])
  }
  let derived = buf.to_string()
  if derived != node.derived_ax_label {
    node.derived_ax_label = derived
    let ax = @AppKit.NSAccessibility::from_object(node.view.as_object())
    let ns_opt = if derived.is_empty() {
      None
    } else {
      Some(@Foundation.NSString::of(derived))
    }
    ax.set_accessibility_label(ns_opt)
    ax.set_accessibility_title(ns_opt)
  }
}

///|
fn AppKitSurface::flush_dirty_ax_buttons(self : AppKitSurface) -> Unit {
  if self.dirty_ax_buttons.is_empty() {
    return
  }
  let dirty = self.dirty_ax_buttons.copy()
  self.dirty_ax_buttons.clear()
  for id in dirty {
    match self.nodes.get(id) {
      Some(node) => {
        node.ax_dirty = false
        self.sync_row_button_derived_ax_label(node)
      }
      None => ()
    }
  }
}

///|
fn AppKitSurface::sync_node_accessibility(
  self : AppKitSurface,
  node : AppKitNode,
) -> Unit {
  // Keep wrapper host containers non-accessibility-elements so inner native
  // controls (`NSTextField`, `NSSwitch`, `NSImageView`) remain cleanly visible.
  match node.kind {
    TextField | Switch | Image =>
      @AppKit.NSAccessibility::from_object(node.view.as_object()).set_accessibility_element(
        false,
      )
    _ => ()
  }
  let target = accessibility_target_view(node)
  let ax = @AppKit.NSAccessibility::from_object(target.as_object())
  if !node.aria_role.is_empty() {
    let (role_opt, subrole_opt, is_leaf) = map_aria_role_to_appkit(
      node.aria_role,
    )
    match role_opt {
      Some(r) => {
        ax.set_accessibility_role(Some(@Foundation.NSString::of(r)))
        ax.set_accessibility_subrole(
          subrole_opt.map(fn(sr) { @Foundation.NSString::of(sr) }),
        )
        if !is_native_control_kind(node.kind) {
          ax.set_accessibility_element(is_leaf)
        }
      }
      None => ()
    }
  } else if node.kind == RowButton {
    ax.set_accessibility_element(true)
    ax.set_accessibility_role(
      Some(
        @Foundation.NSString::of(
          @AppKit.ns_accessibility_button_role().unwrap_or("AXButton"),
        ),
      ),
    )
    ax.set_accessibility_subrole(None)
  } else if !is_native_control_kind(node.kind) {
    ax.set_accessibility_element(false)
    ax.set_accessibility_role(None)
    ax.set_accessibility_subrole(None)
  }
  if !node.aria_label.is_empty() {
    let ns = @Foundation.NSString::of(node.aria_label)
    ax.set_accessibility_label(Some(ns))
    if node.kind == RowButton {
      ax.set_accessibility_title(Some(ns))
    }
  } else if node.kind == RowButton {
    node.derived_ax_label = ""
    ax.set_accessibility_label(None)
    ax.set_accessibility_title(None)
    self.mark_row_button_ax_dirty(node.id)
  } else if !is_native_control_kind(node.kind) {
    ax.set_accessibility_label(None)
  }
  let on = if node.aria_checked.is_empty() {
    node.aria_pressed
  } else {
    node.aria_checked
  }
  match on {
    "true" =>
      ax.set_accessibility_value(
        Some(@Foundation.NSNumber::number_with_int(1).as_nsobject()),
      )
    "false" =>
      ax.set_accessibility_value(
        Some(@Foundation.NSNumber::number_with_int(0).as_nsobject()),
      )
    "mixed" =>
      ax.set_accessibility_value(
        Some(@Foundation.NSNumber::number_with_int(2).as_nsobject()),
      )
    _ =>
      if !is_native_control_kind(node.kind) {
        ax.set_accessibility_value(None)
      }
  }
  match node.aria_selected {
    "true" => ax.set_accessibility_selected(true)
    "false" => ax.set_accessibility_selected(false)
    _ =>
      if !is_native_control_kind(node.kind) {
        ax.set_accessibility_selected(false)
      }
  }
  ax.set_accessibility_enabled(!node.disabled)
}

///|
fn is_native_key_view_kind(kind : @UiHostCore.NativeKind) -> Bool {
  match kind {
    TextField
    | SearchField
    | Button
    | Checkbox
    | Switch
    | Slider
    | Segmented
    | MenuButton
    | Popover
    | RowButton
    | Link => true
    _ => false
  }
}

///|
/// Drawn (non-NSControl) views in the Tab loop, by view address. AppKit asks
/// them for focus and tells them about it through the container / interactive
/// view classes (`view_accepts_input_focus`, `dispatch_view_input_focus`).
priv struct KeyFocusView {
  takes_click : Bool
  changed : (Bool) -> Unit
}

///|
let key_focus_views : Map[Int64, KeyFocusView] = Map([])

///|
fn current_event_is(ty : @AppKit.NSEventType) -> Bool {
  match @AppKit.NSApplication::shared_application().current_event() {
    Some(ev) => ev.type_() == ty
    None => false
  }
}

///|
/// A list, tree or table that moves its own selection with the arrow keys: one
/// stop in the Tab loop, its rows are none.
fn AppKitSurface::is_key_list(
  self : AppKitSurface,
  id : Int32,
  node : AppKitNode,
) -> Bool {
  node.aria_role is ("tree" | "table" | "listbox" | "grid" | "menu") &&
  self.node_handles_key(id)
}

///|
/// A control that is a value the keys change: like a text field it takes the
/// keyboard when it is pressed, where a button leaves it with what had it.
fn AppKitSurface::is_key_value(
  self : AppKitSurface,
  id : Int32,
  node : AppKitNode,
) -> Bool {
  node.kind == RowButton &&
  node.aria_role is ("spinbutton" | "slider" | "separator") &&
  self.node_handles_key(id)
}

///|
/// `role="application"` with a key handler (a board, a drawing, a field that
/// records a shortcut): a press gives it the keyboard, and then every key is its
/// own but Tab.
fn AppKitSurface::is_key_area(
  self : AppKitSurface,
  id : Int32,
  node : AppKitNode,
) -> Bool {
  node.aria_role == "application" && self.node_handles_key(id)
}

///|
/// Something an app draws and makes a stop itself with `tabIndex`: a view of its
/// own that is no button, list or area. With a key handler it also takes the
/// keyboard when it is pressed.
fn AppKitSurface::is_own_stop(
  self : AppKitSurface,
  id : Int32,
  node : AppKitNode,
) -> Bool {
  node.tab_index_focusable &&
  !is_native_key_view_kind(node.kind) &&
  !self.is_key_list(id, node) &&
  !self.is_key_area(id, node)
}

///|
/// Whether `id` is `outer` or somewhere in it.
fn AppKitSurface::is_within(
  self : AppKitSurface,
  id : Int32,
  outer : Int32,
) -> Bool {
  let mut cur = id
  while cur != outer {
    guard self.nodes.get(cur) is Some(n) && n.parent_id != cur else {
      return false
    }
    cur = n.parent_id
  }
  true
}

///|
/// Draw the focus of what got it without keys, now that keys are used
/// (CSS `:focus-visible` does the same). A list shows its selection instead.
fn AppKitSurface::show_quiet_focus(self : AppKitSurface) -> Unit {
  guard self.quiet_focus is Some(id) else { return }
  if self.focused_node == Some(id) && self.nodes.get(id) is Some(node) {
    if self.is_key_list(id, node) {
      return
    }
    self.show_focus(id, node)
  }
  self.quiet_focus = None
}

///|
/// Tell that a node has the focus and that it shows, with the ring of its skin
/// or else the system's. The skin may have it on a part: the thumb of a slider.
fn AppKitSurface::show_focus(
  self : AppKitSurface,
  id : Int32,
  node : AppKitNode,
) -> Unit {
  let ringed : Array[Int32] = []
  self.newly_ringed = Some(ringed)
  self.emit_event(id, Focus(true))
  self.newly_ringed = None
  let styled = node.aria_role == "spinbutton" ||
    ringed.iter().any(fn(r) { self.is_within(r, id) })
  node.view.set_focus_ring_type(
    if styled {
      @AppKit.NSFocusRingType::none()
    } else {
      @AppKit.NSFocusRingType::default()
    },
  )
}

///|
fn AppKitSurface::key_focus_changed(
  self : AppKitSurface,
  id : Int32,
  focused : Bool,
) -> Unit {
  if !focused {
    if self.focused_node == Some(id) {
      self.focused_node = None
      self.quiet_focus = None
      self.emit_event(id, Focus(false))
    }
    return
  }
  if self.focused_node == Some(id) {
    return
  }
  self.quiet_focus = None
  if self.focused_node is Some(prev) {
    self.focused_node = None
    self.emit_event(prev, Focus(false))
  }
  guard self.nodes.get(id) is Some(node) else { return }
  self.focused_node = Some(id)
  // Focus reached without keys is not shown (CSS `:focus-visible`), but in a
  // field that is typed in.
  if self.by_key || node.aria_role == "spinbutton" {
    self.show_focus(id, node)
    // Of a list, the row the arrows start from matters, not its outer edge.
    let target = if self.is_key_list(id, node) {
      self.selected_row(id).unwrap_or(id)
    } else {
      id
    }
    ignore(self.reveal_node(target, None))
  } else {
    self.quiet_focus = Some(id)
    node.view.set_focus_ring_type(@AppKit.NSFocusRingType::none())
    self.emit_event(id, @UiHostCore.HostEvent::quiet_focus())
  }
}

///|
fn AppKitSurface::selected_row(self : AppKitSurface, list_id : Int32) -> Int32? {
  let stack = [list_id]
  while stack.pop() is Some(id) {
    guard self.nodes.get(id) is Some(n) else { continue }
    if n.aria_selected == "true" && !n.is_hidden {
      return Some(id)
    }
    for i = n.children.length() - 1; i >= 0; i = i - 1 {
      stack.push(n.children[i])
    }
  }
  None
}

///|
fn AppKitSurface::join_key_focus(
  self : AppKitSurface,
  id : Int32,
  node : AppKitNode,
) -> Unit {
  let list = self.is_key_list(id, node)
  let value = self.is_key_value(id, node)
  let area = self.is_key_area(id, node)
  let own = self.is_own_stop(id, node)
  if node.key_focus || !(list || area || own || node.kind is (RowButton | Link)) {
    return
  }
  node.key_focus = true
  if list || area || own {
    ensure_callback_container_class(node.view)
  }
  key_focus_views[node.view.as_object().raw_ptr().addr()] = {
    takes_click: list || value || area || (own && self.node_handles_key(id)),
    changed: fn(on) { self.key_focus_changed(id, on) },
  }
  // Buttons follow the system's "Keyboard navigation" setting, lists and fields
  // are always reachable.
  let reachable = list ||
    area ||
    (value && node.aria_role == "spinbutton") ||
    @AppKit.NSApplication::shared_application().is_full_keyboard_access_enabled()
  if !node.tab_index_override {
    ignore(node.view.set_can_become_key_view(Some(reachable)))
  }
}

///|
fn AppKitSurface::leave_key_focus(
  self : AppKitSurface,
  id : Int32,
  node : AppKitNode,
) -> Unit {
  if !node.key_focus {
    return
  }
  node.key_focus = false
  key_focus_views.remove(node.view.as_object().raw_ptr().addr())
  if self.focused_node == Some(id) {
    self.focused_node = None
  }
  if !node.tab_index_override {
    ignore(
      node.view.set_can_become_key_view(
        if node.disabled {
          Some(false)
        } else {
          None
        },
      ),
    )
  }
}

///|
/// Where the Tab loop starts: the front-most open dialog keeps Tab inside.
fn AppKitSurface::key_view_root(self : AppKitSurface) -> Int32 {
  for i = self.top_layer_ids.length() - 1; i >= 0; i = i - 1 {
    let id = self.top_layer_ids[i]
    if self.nodes.get(id) is Some(n) &&
      !n.is_hidden &&
      self.first_key_handler(id) is Some(_) {
      return id
    }
  }
  0
}

///|
fn AppKitSurface::collect_key_view_candidates(
  self : AppKitSurface,
  node_id : Int32,
  positive : Array[(Int32, Int32, Int32)],
  normal : Array[Int32],
  dom_counter : Ref[Int32],
  rows_join~ : Bool,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  if node_id != 0 && node.is_hidden {
    return
  }
  if node_id != 0 && !node.disabled {
    let excluded_by_tab = match node.tab_index_val {
      Some(ti) => ti < 0
      None => false
    }
    if !excluded_by_tab {
      let eligible = node.tab_index_focusable ||
        (rows_join && self.is_key_list(node_id, node)) ||
        self.is_key_area(node_id, node) ||
        (match node.kind {
          RowButton | Link =>
            rows_join &&
            (
              node.handled_events &
              (
                @HostDriverCore.HOST_HANDLES_PRESS |
                @HostDriverCore.HOST_HANDLES_KEY
              )
            ) !=
            0U
          // Without a trigger of its own a popover has nothing to focus.
          Popover => node.last_h > 0.0
          kind => is_native_key_view_kind(kind)
        })
      if eligible {
        let fv = focusable_view(node)
        if !fv.is_hidden() && fv.superview() is Some(_) {
          let dom_idx = dom_counter.val
          dom_counter.val = dom_idx + 1
          match node.tab_index_val {
            Some(ti) if ti > 0 => positive.push((ti, dom_idx, node_id))
            _ => normal.push(node_id)
          }
        }
      }
    }
  }
  // Rows of a key list, and content in a popover's own window, are no stops.
  let rows_join = rows_join &&
    node.kind != Popover &&
    !self.is_key_list(node_id, node)
  for cid in node.logical_children {
    self.collect_key_view_candidates(
      cid,
      positive,
      normal,
      dom_counter,
      rows_join~,
    )
  }
}

///|
fn AppKitSurface::rebuild_key_view_loop(self : AppKitSurface) -> Unit {
  self.key_view_loop_dirty = false
  // Clear only previously linked key-view members (O(K), not O(all_nodes)).
  for old_id in self.key_view_loop_members {
    match self.nodes.get(old_id) {
      Some(old_node) =>
        if old_node.has_key_view_link {
          focusable_view(old_node).set_next_key_view(None)
          old_node.has_key_view_link = false
        }
      None => ()
    }
  }
  let old_members = self.key_view_loop_members.copy()
  self.key_view_loop_members.clear()
  let positive : Array[(Int32, Int32, Int32)] = []
  let normal : Array[Int32] = []
  let dom_counter : Ref[Int32] = { val: 0, }
  self.collect_key_view_candidates(
    self.key_view_root(),
    positive,
    normal,
    dom_counter,
    rows_join=true,
  )
  if positive.length() > 16 {
    positive.sort_by(fn(a, b) {
      let c = a.0.compare(b.0)
      if c != 0 {
        c
      } else {
        a.1.compare(b.1)
      }
    })
  } else {
    // Stable insertion sort ascending by positive tab_index (preserving DOM order on ties).
    for i in 1..<positive.length() {
      let cur = positive[i]
      let mut j = i
      while j > 0 && positive[j - 1].0 > cur.0 {
        positive[j] = positive[j - 1]
        j -= 1
      }
      positive[j] = cur
    }
  }
  let ordered : Array[Int32] = Array(
    capacity=positive.length() + normal.length(),
  )
  for entry in positive {
    ordered.push(entry.2)
  }
  for id in normal {
    ordered.push(id)
  }
  let joined : Map[Int32, Unit] = Map([])
  for id in ordered {
    self.key_view_loop_members.push(id)
    joined[id] = ()
    if self.nodes.get(id) is Some(node) {
      self.join_key_focus(id, node)
    }
  }
  for id in old_members {
    if !joined.contains(id) && self.nodes.get(id) is Some(node) {
      self.leave_key_focus(id, node)
    }
  }
  // Tab with nothing focused starts at the first stop.
  self.root_view.set_next_key_view(
    match ordered.get(0) {
      Some(first) => self.nodes.get(first).map(focusable_view)
      None => None
    },
  )
  let n = ordered.length()
  if n == 1 {
    match self.nodes.get(ordered[0]) {
      Some(only) =>
        if only.has_key_view_link {
          focusable_view(only).set_next_key_view(None)
          only.has_key_view_link = false
        }
      None => ()
    }
  } else if n >= 2 {
    for i in 0..<n {
      let next_i = (i + 1) % n
      match (self.nodes.get(ordered[i]), self.nodes.get(ordered[next_i])) {
        (Some(cur_n), Some(next_n)) => {
          focusable_view(cur_n).set_next_key_view(Some(focusable_view(next_n)))
          cur_n.has_key_view_link = true
        }
        _ => ()
      }
    }
  }
}
