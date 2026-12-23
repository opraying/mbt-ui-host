///|
/// The rows of pixels with a red background and those with dark letters.
fn run_background_rows(filled : Bool) -> (Array[Int32], Array[Int32]) {
  let win = make_vibrant_window(
    title="run background",
    width=200.0,
    height=120.0,
    fit_screen=false,
  )
  let (surface, session) = mount_session(win)
  session.begin_batch()
  let text = session.create_node(Paragraph)
  session.set_prop(text, TestId("t"))
  session.set_class(text, "w-[120px] h-[40px] leading-[40px] text-[20px]")
  session.set_prop(
    text,
    CustomProp(
      "__rich_resolved",
      Str(
        @UiHostCore.encode_resolved_rich_runs([
          {
            text: "gÅg",
            font_size: 20.0,
            font_weight: 400,
            italic: false,
            font_family: "",
            fg_r: 0,
            fg_g: 0,
            fg_b: 0,
            fg_a: 255,
            bg_r: 255,
            bg_g: 0,
            bg_b: 0,
            bg_a: if filled {
              255
            } else {
              0
            },
            decoration: 0,
            letter_spacing: 0.0,
            text_transform: 0,
          },
        ]),
      ),
    ),
  )
  session.insert_before(session.root_node().id, text)
  session.end_batch()
  let view = surface.nodes.get(surface.node_by_testid("t").unwrap()).unwrap().view
  let bounds = view.bounds()
  let rep = view.bitmap_image_rep_for_caching_display_in_rect(bounds).unwrap()
  view.cache_display_in_rect(bounds, to_bitmap_image_rep=rep)
  let rows = (bounds.size.height * 2.0).to_int()
  let red : Array[Int32] = []
  let ink : Array[Int32] = []
  for y in 0..<rows {
    let mut is_red = false
    let mut is_ink = false
    for x in 0..<80 {
      if rep.color_at_x(x.to_int64(), y=y.to_int64()) is Some(c) &&
        c.alpha_component() > 0.9 {
        if c.red_component() > 0.8 {
          is_red = true
        } else if c.red_component() < 0.3 {
          is_ink = true
        }
      }
    }
    if is_red {
      red.push(y)
    }
    if is_ink {
      ink.push(y)
    }
  }
  (red, ink)
}

///|
test "rich text: the background of a run holds its letters and does not move them" {
  let (red, ink) = run_background_rows(true)
  assert_true(red[0] < ink[0])
  assert_true(red[red.length() - 1] > ink[ink.length() - 1])
  let (none, plain) = run_background_rows(false)
  assert_true(none.is_empty())
  // Half a point at most: smoothed edges are darker on a colour.
  assert_true((ink[0] - plain[0]).abs() <= 1)
  assert_true((ink[ink.length() - 1] - plain[plain.length() - 1]).abs() <= 1)
}
