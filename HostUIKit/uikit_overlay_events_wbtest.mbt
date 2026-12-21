///|
/// Pure Escape-target resolver shared by `UIKitSurface` and host-safe tests.
fn resolve_uikit_overlay_escape_target(
  top_layer_ids : Array[Int32],
  focused_node : Int32?,
  is_hidden~ : (Int32) -> Bool,
  is_attached~ : (Int32) -> Bool,
  parent_of~ : (Int32) -> Int32,
  children_of~ : (Int32) -> Array[Int32],
  handles_key~ : (Int32) -> Bool,
  is_text_input~ : (Int32) -> Bool,
) -> Int32? {
  let node_within = fn(id : Int32, ancestor_id : Int32) -> Bool {
    let mut cur = id
    let mut guard_steps = 0
    while guard_steps < 4096 {
      if cur == ancestor_id {
        return true
      }
      let pid = parent_of(cur)
      if pid == cur || pid < 0 {
        return false
      }
      cur = pid
      guard_steps += 1
    }
    false
  }
  let first_key_handler = fn(root_id : Int32) -> Int32? {
    let stack = [root_id]
    while stack.pop() is Some(id) {
      if is_hidden(id) {
        continue
      }
      if handles_key(id) {
        return Some(id)
      }
      let kids = children_of(id)
      for i = kids.length() - 1; i >= 0; i = i - 1 {
        stack.push(kids[i])
      }
    }
    None
  }
  for i = top_layer_ids.length() - 1; i >= 0; i = i - 1 {
    let root_id = top_layer_ids[i]
    if is_hidden(root_id) || !is_attached(root_id) {
      continue
    }
    match focused_node {
      Some(fid) if node_within(fid, root_id) => {
        let mut cur = fid
        while true {
          if !is_text_input(cur) && handles_key(cur) {
            return Some(cur)
          }
          if cur == root_id {
            break
          }
          let pid = parent_of(cur)
          if pid < 0 || pid == cur {
            break
          }
          cur = pid
        }
      }
      _ => ()
    }
    match first_key_handler(root_id) {
      Some(id) => return Some(id)
      None => ()
    }
  }
  None
}

///|
test "uikit overlay events: host-safe kinds, press gating, and Escape routing" {
  assert_true(is_plain_container_kind(Root))
  assert_true(is_plain_container_kind(VStack))
  assert_true(is_plain_container_kind(HStack))
  assert_true(is_plain_container_kind(ZStack))
  assert_true(is_plain_container_kind(Grid))
  assert_true(is_plain_container_kind(Spacer))
  assert_true(is_plain_container_kind(Image))
  assert_false(is_plain_container_kind(Button))
  assert_false(is_plain_container_kind(RowButton))
  assert_false(is_plain_container_kind(TextField))
  assert_false(is_plain_container_kind(Custom("external")))

  assert_true(uikit_overlay_accepts_press(false, false, Auto))
  assert_true(uikit_overlay_accepts_press(false, false, BoxOnly))
  assert_false(uikit_overlay_accepts_press(false, false, BoxNone))
  assert_false(uikit_overlay_accepts_press(false, false, None_))
  assert_false(uikit_overlay_accepts_press(true, false, Auto))
  assert_false(uikit_overlay_accepts_press(false, true, Auto))

  let parent_map : Map[Int32, Int32] = Map([
    (1, 0),
    (2, 1),
    (3, 2),
    (4, 3),
    (5, 0),
    (6, 5),
  ])
  let children_map : Map[Int32, Array[Int32]] = Map([
    (0, [1, 5]),
    (1, [2]),
    (2, [3]),
    (3, [4]),
    (5, [6]),
  ])
  let hidden_set : Map[Int32, Bool] = Map([])
  let attached_set : Map[Int32, Bool] = Map([(1, true), (5, true)])
  let key_set : Map[Int32, Bool] = Map([(2, true), (6, true)])
  let text_set : Map[Int32, Bool] = Map([(4, true)])
  let resolve = fn(top : Array[Int32], focus : Int32?) {
    resolve_uikit_overlay_escape_target(
      top,
      focus,
      is_hidden=fn(id) { hidden_set.get(id).unwrap_or(false) },
      is_attached=fn(id) { attached_set.get(id).unwrap_or(false) },
      parent_of=fn(id) { parent_map.get(id).unwrap_or(-1) },
      children_of=fn(id) { children_map.get(id).unwrap_or([]) },
      handles_key=fn(id) { key_set.get(id).unwrap_or(false) },
      is_text_input=fn(id) { text_set.get(id).unwrap_or(false) },
    )
  }
  assert_eq(resolve([], None), None)
  assert_eq(resolve([1], None), Some(2))
  assert_eq(resolve([1, 5], None), Some(6))
  hidden_set[5] = true
  assert_eq(resolve([1, 5], None), Some(2))
  hidden_set.remove(5)
  attached_set[5] = false
  assert_eq(resolve([1, 5], None), Some(2))
  key_set[3] = true
  key_set[4] = true
  assert_eq(resolve([1], Some(4)), Some(3))
  assert_eq(resolve([1], Some(3)), Some(3))

  if is_uikit_available() {
    let (surface, root_view) = uikit_make_test_surface()
    let host_ops = surface.host_ops()
    assert_false((host_ops.set_top_layer)(0, true))
    assert_false((host_ops.set_top_layer)(999, true))
    let v1 = @UIKit.UIView::new_with_frame(
      @CoreFoundation.CGRect::new(0.0, 0.0, 100.0, 100.0),
    )
    let n1 = make_base_node(1, VStack, v1)
    n1.parent_id = 0
    surface.nodes.set(1, n1)
    root_view.add_subview(v1)
    assert_true((host_ops.set_top_layer)(1, true))
    assert_true(n1.top_layer)
    assert_eq(surface.top_layer_ids, [1])
    assert_true((host_ops.set_top_layer)(1, true))
    assert_true((host_ops.set_top_layer)(1, false))
    assert_false(n1.top_layer)
    assert_eq(surface.top_layer_ids, [])
    assert_true((host_ops.set_top_layer)(1, true))
    surface.detach_node(1)
    assert_false(n1.top_layer)
    assert_eq(surface.top_layer_ids, [])
  }
}

///|
fn uikit_make_test_surface() -> (UIKitSurface, @UIKit.UIView) {
  let root_view = @UIKit.UIView::new_with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, 400.0, 600.0),
  )
  let win = @UIKit.UIWindow::new_with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, 400.0, 600.0),
  )
  let root_node = make_base_node(0, Root, root_view)
  let nodes = UIKitNodeTable::new()
  nodes.set(0, root_node)
  let surface : UIKitSurface = {
    window: win,
    root_view,
    nodes,
    by_testid: Map([]),
    next_node_id: { val: 1, },
    free_node_ids: [],
    window_title: "",
    last_clipboard: "",
    last_shared: "",
    vibrate_count: 0,
    status_bar_style: Default,
    last_system_dark: None,
    focused_node: None,
    flush_cb: None,
    flush_waker: None,
    frame_cb: None,
    frame_sub: None,
    font_cache: Map([]),
    custom_views: Map([]),
    motion_ops: None,
    share_handler: None,
    device_hub: None,
    env_listeners: [],
    style_sub_attached: false,
    window_subs: [],
    pending_scrolls: [],
    top_layer_ids: [],
    open_popovers: [],
    display_scale_val: 0.0,
    text_measure_hot: Map([]),
    text_measure_warm: Map([]),
    closed: false,
  }
  (surface, root_view)
}
