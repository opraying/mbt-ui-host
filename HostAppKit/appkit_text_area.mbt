///|
/// `ui:custom:text_area`: an `NSTextView` in a scroll view, for text that is
/// more than a field. The system gives caret, selection, input methods, undo
/// and spelling; the view gives the text, how stretches of it look
/// (`text_runs`) and where the selection is (`selection`).

///|
/// How `len` UTF-16 units from `start` look.
priv struct TextAreaRun {
  start : Int32
  len : Int32
  bold : Bool
  italic : Bool
  mono : Bool
  underline : Bool
  strike : Bool
  size : Double
  color : @AppKit.NSColor?
  bg : @AppKit.NSColor?
}

///|
priv struct AppKitTextAreaState {
  scroll_view : @AppKit.NSScrollView
  text_view : @AppKit.NSTextView
  subs : Array[@Objc2Runtime.Subscription]
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
  // The view is setting something itself: what follows is not the user's doing.
  mut applying : Bool
  mut prop_w : Double
  mut prop_h : Double
  mut font_size : Double
  mut mono : Bool
  mut line_height : Double
  mut color : @AppKit.NSColor?
  mut runs : Array[TextAreaRun]
  // The selection asked for, until the user moves it.
  mut selection : (Int32, Int32)?
  mut told_selection : String
  // Keys the view wants instead of the text: `tab`, `shift+tab`, `cmd+b`.
  mut keys : Array[String]
  mut focused : Bool
  // The text as both sides know it.
  mut told_text : String
}

///|
/// `"start,len,flags,size,color,background"`, runs apart by `;`. Flags are the
/// letters `b i m u s`; what is left empty stays as the text around it.
fn parse_text_runs(wire : String) -> Array[TextAreaRun] {
  let out : Array[TextAreaRun] = []
  let color = fn(s : String) {
    if s.is_empty() {
      None
    } else {
      parse_hex_nscolor(s)
    }
  }
  for one in wire.split(";") {
    let f = one.split(",").map(fn(p) { p.to_owned() }).collect()
    guard f.length() >= 4 else { continue }
    guard @UiHostCore.parse_double_wire(f[0]) is Some(start) &&
      @UiHostCore.parse_double_wire(f[1]) is Some(len) &&
      len > 0.0 else {
      continue
    }
    out.push({
      start: start.to_int(),
      len: len.to_int(),
      bold: f[2].contains("b"),
      italic: f[2].contains("i"),
      mono: f[2].contains("m"),
      underline: f[2].contains("u"),
      strike: f[2].contains("s"),
      size: @UiHostCore.parse_double_wire(f[3]).unwrap_or(0.0),
      color: color(f.get(4).unwrap_or("")),
      bg: color(f.get(5).unwrap_or("")),
    })
  }
  out
}

///|
fn AppKitTextAreaState::font(
  self : AppKitTextAreaState,
  run : TextAreaRun?,
) -> @AppKit.NSFont {
  let (size, bold, italic, mono) = match run {
    Some(r) =>
      (
        if r.size > 0.0 {
          r.size
        } else {
          self.font_size
        },
        r.bold,
        r.italic,
        r.mono || self.mono,
      )
    None => (self.font_size, false, false, self.mono)
  }
  if mono {
    // The fixed font looks larger than the other at the same size.
    let size = if self.mono { size } else { size * 0.92 }
    @AppKit.NSFont::monospaced_system_font_of_size(
      size,
      weight=if bold { 0.3 } else { 0.0 },
    )
  } else {
    @AppKit.NSFont::resolve_styled(
      size~,
      weight=if bold { 0.3 } else { 0.0 },
      italic~,
    )
  }
}

///|
fn AppKitTextAreaState::attributes(
  self : AppKitTextAreaState,
  run : TextAreaRun?,
) -> @Foundation.NSDictionary {
  let ak = get_attr_keys()
  let font = self.font(run)
  let ps = @AppKit.NSMutableParagraphStyle::new()
  let line = match run {
    // A larger line keeps its own height.
    Some(r) if r.size > self.font_size =>
      self.line_height * r.size / self.font_size
    _ => self.line_height
  }
  if line > 0.0 {
    ps.set_minimum_line_height(line)
  }
  let keys = [ak.font, ak.paragraph_style, ak.foreground_color]
  let color = match run {
    Some({ color: Some(c), .. }) => c
    _ => self.color.unwrap_or(@AppKit.NSColor::text_color())
  }
  let vals = [font.as_nsobject(), ps.as_nsobject(), color.as_nsobject()]
  if line > 0.0 {
    // Extra height goes above and below the text, not all above it.
    let own = font.ascender() - font.descender() + font.leading()
    if line > own {
      keys.push(ak.baseline_offset)
      vals.push(
        @Foundation.NSNumber::number_with_double((line - own) / 2.0).as_nsobject(),
      )
    }
  }
  if run is Some(r) {
    if r.underline {
      keys.push(ak.underline)
      vals.push(get_ns_number_one())
    }
    if r.strike {
      keys.push(ak.strikethrough)
      vals.push(get_ns_number_one())
    }
    if r.bg is Some(bg) {
      keys.push(ak.background_color)
      vals.push(bg.as_nsobject())
    }
  }
  @Foundation.NSDictionary::from_objects(keys, vals)
}

///|
fn AppKitTextAreaState::restyle(self : AppKitTextAreaState) -> Unit {
  let tv = self.text_view
  guard !tv.has_marked_text() && tv.text_storage() is Some(storage) else {
    return
  }
  let base = self.attributes(None)
  let text = storage.as_nsmutableattributedstring()
  let total = tv.as_nstext().string().length()
  if total > 0 {
    text.begin_editing()
    text.set_attributes(
      Some(base),
      range=@Foundation.NSRange::new(0UL, total.to_uint64()),
    )
    for r in self.runs {
      let start = r.start.max(0).min(total)
      let len = r.len.min(total - start)
      if len > 0 {
        text.set_attributes(
          Some(self.attributes(Some(r))),
          range=@Foundation.NSRange::new(start.to_uint64(), len.to_uint64()),
        )
      }
    }
    text.end_editing()
  } else {
    tv.set_typing_attributes(base)
  }
}

///|
/// Puts `next` in place of the text by replacing only what differs, the way
/// typing would: the caret stays with its words, and Undo takes it back.
fn AppKitTextAreaState::replace_text(
  self : AppKitTextAreaState,
  next : String,
) -> Bool {
  let tv = self.text_view
  let old = tv.as_nstext().string()
  if tv.has_marked_text() || old == next {
    return false
  }
  let n = old.length()
  let m = next.length()
  let mut head = 0
  while head < n && head < m && old[head] == next[head] {
    head += 1
  }
  let mut tail = 0
  while tail < n - head &&
        tail < m - head &&
        old[n - 1 - tail] == next[m - 1 - tail] {
    tail += 1
  }
  // Not through the middle of a character of two units.
  let low = fn(s : String, i : Int32) {
    i > 0 && i < s.length() && s[i] >= 0xDC00 && s[i] < 0xE000
  }
  if low(old, head) || low(next, head) {
    head -= 1
  }
  if low(old, n - tail) || low(next, m - tail) {
    tail -= 1
  }
  let part = next[head:m - tail].to_owned()
  let range = @Foundation.NSRange::new(
    head.to_uint64(),
    (n - tail - head).to_uint64(),
  )
  let (at, len) = tv.selection_range()
  self.applying = true
  if n > 0 &&
    tv.should_change_text_in_range(
      range,
      replacement_string=@Foundation.NSString::of(part),
    ) {
    tv.as_nstext().replace_characters_in_range_with_string(range, part)
    tv.did_change_text()
  } else {
    tv.as_nstext().set_string(next)
  }
  let moved = fn(p : Int32) {
    if p <= head {
      p
    } else if p >= n - tail {
      p + m - n
    } else {
      m - tail
    }
  }
  let from = moved(at)
  tv.set_selection_range(from, moved(at + len) - from)
  self.applying = false
  true
}

///|
fn AppKitTextAreaState::apply_selection(self : AppKitTextAreaState) -> Unit {
  guard self.selection is Some((start, end)) else { return }
  let tv = self.text_view
  guard !tv.has_marked_text() && tv.selection_range() != (start, end - start) else {
    return
  }
  self.applying = true
  tv.set_selection_range(start, end - start)
  self.applying = false
}

///|
fn AppKitTextAreaState::send(
  self : AppKitTextAreaState,
  ev : @UiHostCore.HostEvent,
) -> Unit {
  if !self.applying && self.emit is Some(f) {
    f(ev)
  }
}

///|
fn AppKitTextAreaState::take_key(
  self : AppKitTextAreaState,
  ev : @AppKit.NSEvent,
) -> Bool {
  guard !self.keys.is_empty() else { return false }
  let flags = ev.modifier_flags()
  if flags.intersects(
      @AppKit.NSEventModifierFlags::option() |
      @AppKit.NSEventModifierFlags::control(),
    ) {
    return false
  }
  let name = if ev.key_code() == 48 {
    "tab"
  } else {
    match ev.characters_ignoring_modifiers() {
      Some(c) => c.to_lower()
      None => return false
    }
  }
  let name = if flags.contains(@AppKit.NSEventModifierFlags::shift()) {
    "shift+" + name
  } else {
    name
  }
  let name = if flags.contains(@AppKit.NSEventModifierFlags::command()) {
    "cmd+" + name
  } else {
    name
  }
  guard self.keys.contains(name) else { return false }
  self.send(Custom("text_key", [Str(name)]))
  true
}

///|
fn AppKitTextAreaState::tell_text(self : AppKitTextAreaState) -> Unit {
  let tv = self.text_view
  guard !self.applying && !tv.has_marked_text() else { return }
  let text = tv.as_nstext().string()
  if text != self.told_text {
    self.told_text = text
    self.selection = None
    self.send(Edit(text))
  }
  self.tell_selection()
}

///|
fn AppKitTextAreaState::tell_selection(self : AppKitTextAreaState) -> Unit {
  let tv = self.text_view
  guard !self.applying && !tv.has_marked_text() else { return }
  let (at, len) = tv.selection_range()
  let told = "\{at},\{at + len}"
  if told != self.told_selection {
    self.told_selection = told
    self.selection = None
    self.send(Custom("select", [Str(told)]))
  }
}

///|
fn AppKitTextAreaState::fit(
  self : AppKitTextAreaState,
  w : Double,
  h : Double,
) -> Unit {
  let text = self.text_view.as_nstext()
  // As high as the view at least, so that a press below the text is in it; and
  // free to grow, so that long text scrolls.
  text.set_min_size(@CoreFoundation.CGSize::new(0.0, h))
  text.set_max_size(@CoreFoundation.CGSize::new(1.0e7, 1.0e7))
  text.as_nsview().set_frame_size(@CoreFoundation.CGSize::new(w, h))
  if self.text_view.text_container() is Some(tc) {
    tc.set_container_size(@CoreFoundation.CGSize::new(w, 1.0e7))
  }
  text.size_to_fit()
}

///|
fn make_text_area_spec(
  surface : AppKitSurface,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  let states : Map[Int32, AppKitTextAreaState] = Map([])
  @UiHostCore.HostCustomViewSpec::make(
    create=fn() {
      let sv = @AppKit.NSScrollView::new()
      sv.set_has_vertical_scroller(true)
      sv.set_autohides_scrollers(true)
      sv.set_scroller_style(@AppKit.NSScrollerStyle::overlay())
      sv.set_border_type(@AppKit.NSBorderType::bezel_border())
      sv.set_draws_background(true)
      sv.set_automatically_adjusts_content_insets(false)
      let tv = @AppKit.NSTextView::new()
      tv.set_editable(true)
      tv.set_selectable(true)
      tv.set_rich_text(false)
      tv.set_allows_undo(true)
      tv.as_nstext().set_vertically_resizable(true)
      tv.as_nstext().set_horizontally_resizable(false)
      tv.as_nstext().set_font(Some(@AppKit.NSFont::system_font_of_size(13.0)))
      match tv.text_container() {
        Some(tc) => tc.set_width_tracks_text_view(true)
        None => ()
      }
      sv.set_document_view(Some(tv.as_nsview()))
      let id = surface.register_view(sv.as_nsview())
      let st : AppKitTextAreaState = {
        scroll_view: sv,
        text_view: tv,
        subs: [],
        emit: None,
        applying: false,
        prop_w: 0.0,
        prop_h: 0.0,
        font_size: 13.0,
        mono: false,
        line_height: 0.0,
        color: None,
        runs: [],
        selection: None,
        told_selection: "0,0",
        told_text: "",
        keys: [],
        focused: false,
      }
      st.subs.push(tv.on_committed_text_changed(fn(_, _) { st.tell_text() }))
      // Undo does not always tell of the change.
      for
        name in [
          @Foundation.ns_undo_manager_did_undo_change_notification(),
          @Foundation.ns_undo_manager_did_redo_change_notification(),
        ] {
        if name is Some(name) {
          st.subs.push(
            @Foundation.NSNotificationCenter::default_center().on_notification(
              name,
              fn(_) { st.tell_text() },
            ),
          )
        }
      }
      let changed = @AppKit.ns_text_view_did_change_selection_notification().unwrap_or(
        "NSTextViewDidChangeSelectionNotification",
      )
      st.subs.push(
        @Foundation.NSNotificationCenter::default_center().on_notification(
          changed,
          object=tv.as_nsobject(),
          fn(_) {
            // In the middle of typing the text view is not done yet: a view
            // that answered now would change the text under its hands. The
            // change of the text is told right after, and the selection then.
            if tv.as_nstext().string() == st.told_text {
              st.tell_selection()
            }
          },
        ),
      )
      st.subs.push(
        tv
        .as_nsview()
        .on_become_first_responder(fn(_) {
          surface.key_taker = Some(fn(ev) { st.take_key(ev) })
          if surface.focused_node is Some(prev) && prev != id {
            surface.emit_event(prev, Focus(false))
          }
          // The press may have made it the focused one already, without a word.
          surface.focused_node = Some(id)
          if !st.focused {
            st.focused = true
            st.send(Focus(true))
          }
        }),
      )
      st.subs.push(
        tv
        .as_nsview()
        .on_resign_first_responder(fn(_) {
          surface.key_taker = None
          if surface.focused_node == Some(id) {
            surface.focused_node = None
          }
          if st.focused {
            st.focused = false
            st.send(Focus(false))
          }
        }),
      )
      states[id] = st
      id
    },
    attach=fn(id, emit) {
      if states.get(id) is Some(st) {
        st.emit = Some(emit)
      }
    },
    measure_leaf=fn(id, avail_w, avail_h) {
      match states.get(id) {
        Some(st) => {
          let w = if st.prop_w > 0.0 {
            st.prop_w
          } else {
            match avail_w {
              Some(aw) if aw > 0.0 => aw.min(240.0).max(120.0)
              _ => 240.0
            }
          }
          let h = if st.prop_h > 0.0 {
            st.prop_h
          } else {
            match avail_h {
              Some(ah) if ah > 0.0 => ah.min(96.0).max(60.0)
              _ => 96.0
            }
          }
          (w, h)
        }
        None => (240.0, 96.0)
      }
    },
    set_prop=fn(id, prop) {
      guard states.get(id) is Some(st) else { return }
      let tv = st.text_view
      match prop {
        Value(s) => {
          st.told_text = s
          if st.replace_text(s) {
            st.restyle()
            st.apply_selection()
          }
        }
        Placeholder(s) =>
          tv
          .as_nsview()
          .as_nsaccessibility()
          .set_accessibility_placeholder_value(
            if s.is_empty() {
              None
            } else {
              Some(@Foundation.NSString::of(s))
            },
          )
        Disabled(b) => tv.set_editable(!b)
        CustomProp("nativeControlSize", Str(sz)) => {
          st.font_size = font_size_for_control_size(sz)
          st.restyle()
        }
        FontSize(n) | CustomProp("font_size", Num(n)) => {
          st.font_size = n
          st.restyle()
        }
        CustomProp("font_mono", Bool(b)) => {
          st.mono = b
          // Quotes and dashes stay as typed in code.
          tv.set_automatic_quote_substitution_enabled(!b)
          tv.set_automatic_dash_substitution_enabled(!b)
          tv.set_automatic_text_replacement_enabled(!b)
          tv.set_automatic_spelling_correction_enabled(!b)
          tv.set_continuous_spell_checking_enabled(false)
          st.restyle()
        }
        CustomProp("line_height", Num(n)) => {
          st.line_height = n
          st.restyle()
        }
        CustomProp("text_color", Str(hex)) => {
          st.color = parse_hex_nscolor(hex)
          tv.set_insertion_point_color(
            st.color.unwrap_or(@AppKit.NSColor::text_color()),
          )
          st.restyle()
        }
        CustomProp("text_runs", Str(wire)) => {
          st.runs = parse_text_runs(wire)
          st.restyle()
        }
        CustomProp("selection", Str(wire)) => {
          let parts = wire
            .split(",")
            .map(fn(p) {
              @UiHostCore.parse_double_wire(p.to_owned())
              .unwrap_or(-1.0)
              .to_int()
            })
            .collect()
          // What follows makes the same place asked for twice two requests.
          if parts is [a, b, ..] && a >= 0 && b >= a {
            st.selection = Some((a, b))
            st.told_selection = "\{a},\{b}"
            st.apply_selection()
          }
        }
        CustomProp("text_keys", Str(wire)) =>
          st.keys = wire.split(" ").map(fn(k) { k.to_owned() }).collect()
        // Only the text: the view draws frame, ground and margin.
        CustomProp("bare", Bool(b)) => {
          st.scroll_view.set_border_type(
            if b {
              @AppKit.NSBorderType::no_border()
            } else {
              @AppKit.NSBorderType::bezel_border()
            },
          )
          st.scroll_view.set_draws_background(!b)
          tv.set_draws_background(!b)
        }
        CustomProp("text_inset", Num(n)) => {
          tv.set_text_container_inset(@CoreFoundation.CGSize::new(n, n))
          if tv.text_container() is Some(tc) {
            tc.set_line_fragment_padding(0.0)
          }
        }
        Width(w) | CustomProp("width", Num(w)) => st.prop_w = w
        Height(h) | CustomProp("height", Num(h)) => st.prop_h = h
        _ => ()
      }
    },
    set_frame=fn(id, _x, _y, w, h) {
      if states.get(id) is Some(st) {
        st.fit(w.max(0.0), h.max(0.0))
      }
    },
    destroy=fn(id) {
      if states.get(id) is Some(st) {
        for sub in st.subs {
          sub.cancel()
        }
        st.emit = None
        states.remove(id)
      }
    },
  )
}
