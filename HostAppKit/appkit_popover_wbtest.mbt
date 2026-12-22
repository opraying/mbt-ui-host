///|
/// Screen rects are y-up: "below" is a smaller y.
test "popover origin follows placement, align and offset on screen" {
  let area = @CoreFoundation.CGRect::new(0.0, 0.0, 1000.0, 800.0)
  let anchor = @CoreFoundation.CGRect::new(400.0, 500.0, 100.0, 36.0)
  let at = fn(
    placement : @TaffyVirtual.OverlaySide,
    align : @UiHostCore.Align,
    offset : Double,
  ) {
    popover_screen_origin(
      anchor,
      area,
      w=200.0,
      h=120.0,
      placement~,
      align~,
      offset~,
    )
  }
  assert_eq(at(OverlayBottom, Start, 4.0), (400.0, 376.0))
  assert_eq(at(OverlayBottom, End, 4.0), (300.0, 376.0))
  assert_eq(at(OverlayBottom, Center, 0.0), (350.0, 380.0))
  assert_eq(at(OverlayTop, Start, 6.0), (400.0, 542.0))
}

///|
test "popover flips up when there is no room below its trigger" {
  let area = @CoreFoundation.CGRect::new(0.0, 0.0, 1000.0, 800.0)
  let low = @CoreFoundation.CGRect::new(400.0, 40.0, 100.0, 36.0)
  let (_, y) = popover_screen_origin(
    low,
    area,
    w=200.0,
    h=120.0,
    placement=OverlayBottom,
    align=Start,
    offset=4.0,
  )
  assert_eq(y, 80.0)
}

///|
test "the popover window's transparent margin stops at the trigger" {
  let anchor = @CoreFoundation.CGRect::new(400.0, 500.0, 100.0, 36.0)
  let at = fn(x, y) {
    let b = popover_bleed(
      anchor,
      @CoreFoundation.CGRect::new(x, y, 200.0, 120.0),
    )
    [b.left, b.right, b.top, b.bottom]
  }
  assert_eq(at(400.0, 376.0), [48.0, 48.0, 4.0, 48.0])
  assert_eq(at(400.0, 542.0), [48.0, 48.0, 48.0, 6.0])
  assert_eq(at(504.0, 460.0), [4.0, 48.0, 48.0, 48.0])
  assert_eq(at(196.0, 460.0), [48.0, 4.0, 48.0, 48.0])
}
