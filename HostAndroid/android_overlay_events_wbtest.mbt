///|
test "android overlay events: plain container kinds and press gating" {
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

  assert_true(android_overlay_accepts_press(false, false, Auto))
  assert_true(android_overlay_accepts_press(false, false, BoxOnly))
  assert_false(android_overlay_accepts_press(false, false, BoxNone))
  assert_false(android_overlay_accepts_press(false, false, None_))
  assert_false(android_overlay_accepts_press(true, false, Auto))
  assert_false(android_overlay_accepts_press(false, true, Auto))
}

///|
test "android overlay events: Escape routing picks front-most handler and skips text inputs" {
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
    resolve_android_overlay_escape_target(
      top,
      focus,
      is_hidden=fn(id) { hidden_set.get(id).unwrap_or(false) },
      is_attached=fn(id) { attached_set.get(id).unwrap_or(false) },
      parent_of=fn(id) { parent_map.get(id) },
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
  // Focus inside overlay prefers nearest non-text key handler above focus.
  key_set[3] = true
  key_set[4] = true
  assert_eq(resolve([1], Some(4)), Some(3))
  assert_eq(resolve([1], Some(3)), Some(3))
}
