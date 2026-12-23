///|
let sideways_scroll_decl : Ref[@Objc2Runtime.ClassDecl?] = { val: None, }

///|
/// The view whose swipe goes to the views around it until the fingers lift and
/// the momentum ends.
let wheel_given_away : Ref[Int64?] = { val: None, }

///|
/// Whether a wheel event is for the views around a view that only scrolls
/// sideways. A swipe keeps the way it began with.
fn wheel_goes_past(view_key : Int64, ev : @AppKit.NSEvent) -> Bool {
  let phase = ev.phase()
  let momentum = ev.momentum_phase()
  let upright = ev.scrolling_delta_y().abs() > ev.scrolling_delta_x().abs()
  if phase.is_empty() && momentum.is_empty() {
    // A wheel with notches: each event by itself.
    return upright
  }
  if phase.contains(@AppKit.NSEventPhase::began()) {
    wheel_given_away.val = if upright { Some(view_key) } else { None }
  }
  wheel_given_away.val == Some(view_key)
}

///|
/// NSScrollView keeps every wheel event, also those along an axis it does not
/// scroll. A strip that scrolls sideways would stop the page it is in. Only
/// such strips get this class: overriding `scrollWheel:` costs a scroll view
/// its responsive scrolling.
fn sideways_scroll_class() -> @Objc2Runtime.Class? {
  let decl = match sideways_scroll_decl.val {
    Some(d) => d
    None => {
      let d = @Objc2Runtime.ClassDecl::deriving(
          "MbtUiAppKitSidewaysScrollView_\{@Objc2Runtime.image_id()}",
          @AppKit.NSScrollView::static_class(),
        )
        |> @AppKit.NSResponder::on_scroll_wheel(fn(r, ev) {
          let key = r.as_object().raw_ptr().addr()
          if wheel_goes_past(key, ev) {
            if r.next_responder() is Some(next) {
              next.scroll_wheel(ev)
            }
          } else if sideways_scroll_decl.val is Some(cls) {
            cls.call_super_void_id(
              r.as_object(),
              "scrollWheel:",
              Some(ev.as_object()),
            )
          }
        })
      sideways_scroll_decl.val = Some(d)
      d
    }
  }
  decl.register()
}

///|
fn set_scroll_direction(sv : @AppKit.NSScrollView, horizontal : Bool) -> Unit {
  sv.set_scroll_axes(horizontal~, vertical=!horizontal)
  let cls = if horizontal {
    sideways_scroll_class()
  } else {
    @AppKit.NSScrollView::static_class()
  }
  if cls is Some(c) {
    ignore(@Objc2Runtime.object_set_class(sv.as_object(), c))
  }
}
