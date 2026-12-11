///|
/// Native HTML mappings for the 6 system extended views
/// (`ui:custom:text_area`, `radio`, `stepper`, `date_picker`, `color_well`,
/// `glass_view`). Props and events keep `HostAppKit/appkit_system_views.mbt`'s
/// wire shape (`Edit`, `Press`, `ChangeNum`, `ChangeNum(epoch_ms)`,
/// `ChangeStr("#rrggbb")`). Every `DomNativeSurface` registers them; a
/// host-supplied `define_view` (before or after) always wins.

///|
priv struct DomSystemView {
  input : @Dom.Element
  label : @Dom.Element?
  mut emit : ((@UiHostCore.HostEvent) -> Unit)?
  mut disabled : Bool
  mut checked : Bool
  mut num : Double
  mut min : Double
  mut max : Double
  mut date_mode : String
  mut syncing : Bool
}

///|
fn new_dom_system_view(
  input : @Dom.Element,
  label? : @Dom.Element,
) -> DomSystemView {
  {
    input,
    label,
    emit: None,
    disabled: false,
    checked: false,
    num: 0.0,
    min: -1.0e300,
    max: 1.0e300,
    date_mode: "date",
    syncing: false,
  }
}

///|
fn DomSystemView::fire(
  self : DomSystemView,
  ev : @UiHostCore.HostEvent,
) -> Unit {
  if self.syncing || self.disabled {
    return
  }
  match self.emit {
    Some(f) => f(ev)
    None => ()
  }
}

///|
fn dom_input_value(el : @Dom.Element) -> String {
  let v = el.as_any().get_prop("value")
  if @JsRuntime.is_nullish(v) {
    ""
  } else {
    v.to_string()
  }
}

///|
fn DomSystemView::write_value(self : DomSystemView, v : String) -> Unit {
  if dom_input_value(self.input) == v {
    return
  }
  let prev = self.syncing
  self.syncing = true
  self.input.as_any().set_prop("value", @JsRuntime.any(v))
  self.syncing = prev
}

///|
fn DomSystemView::set_disabled(self : DomSystemView, b : Bool) -> Unit {
  self.disabled = b
  self.input.as_any().set_prop("disabled", @JsRuntime.any(b))
  if b {
    set_attr_safe(self.input, "disabled", "")
  } else {
    remove_attr_safe(self.input, "disabled")
  }
}

///|
/// HTML `<input type>` for a `date_picker` `dateMode`.
fn dom_date_input_type(mode : String) -> String {
  match mode {
    "time" => "time"
    "datetime" => "datetime-local"
    _ => "date"
  }
}

///|
fn DomSystemView::sync_date(self : DomSystemView) -> Unit {
  set_attr_safe(self.input, "type", dom_date_input_type(self.date_mode))
  self.write_value(@UiHostCore.format_date_wire(self.num, self.date_mode))
}

///|
/// Build a `HostCustomViewSpec` whose `create` registers `build()`'s outer
/// element, wires `listen` (subscriptions are owned by the DOM node so
/// `destroy_node` / `close` cancel them) and routes `set_prop` to `apply`.
fn DomNativeSurface::system_view_spec(
  self : DomNativeSurface,
  build : () -> (@Dom.Element, DomSystemView),
  listen : (DomSystemView) -> Array[@JsRuntime.Subscription],
  apply : (DomSystemView, @UiHostCore.HostProp) -> Unit,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  let states : Map[Int32, DomSystemView] = Map([])
  @UiHostCore.HostCustomViewSpec::make(
    create=fn() {
      let (outer, st) = build()
      let id = self.register_view(outer)
      match self.nodes.get(id) {
        Some(node) => node.subs.push_iter(listen(st).iter())
        None => ()
      }
      states[id] = st
      id
    },
    attach=fn(id, emit) {
      match states.get(id) {
        Some(st) => st.emit = Some(emit)
        None => ()
      }
    },
    set_prop=fn(id, prop) {
      guard states.get(id) is Some(st) else { return }
      match prop {
        Disabled(b) => st.set_disabled(b)
        _ => apply(st, prop)
      }
    },
    destroy=fn(id) {
      match states.get(id) {
        Some(st) => {
          st.emit = None
          states.remove(id)
        }
        None => ()
      }
    },
  )
}

///|
fn DomNativeSurface::make_dom_text_area_spec(
  self : DomNativeSurface,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.system_view_spec(
    fn() {
      let ta = create_el_or_abort(self.doc, "textarea")
      ta.set_class_name("uin-input uin-text-area")
      set_attr_safe(ta, "role", "textbox")
      set_attr_safe(ta, "aria-multiline", "true")
      (ta, new_dom_system_view(ta))
    },
    fn(st) {
      [
        st.input.on("input", fn(_ev) {
          st.fire(Edit(dom_input_value(st.input)))
        }),
      ]
    },
    fn(st, prop) {
      match prop {
        Value(s) => st.write_value(s)
        Placeholder(s) =>
          if s.is_empty() {
            remove_attr_safe(st.input, "placeholder")
          } else {
            set_attr_safe(st.input, "placeholder", s)
          }
        _ => ()
      }
    },
  )
}

///|
fn DomNativeSurface::make_dom_radio_spec(
  self : DomNativeSurface,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.system_view_spec(
    fn() {
      let lbl = create_el_or_abort(self.doc, "label")
      lbl.set_class_name("uin-radio")
      let inp = create_el_or_abort(self.doc, "input")
      set_attr_safe(inp, "type", "radio")
      let text = create_el_or_abort(self.doc, "span")
      ignore(lbl.append_child(inp.as_node())) catch {
        _ => ()
      }
      ignore(lbl.append_child(text.as_node())) catch {
        _ => ()
      }
      (lbl, new_dom_system_view(inp, label=text))
    },
    fn(st) {
      [
        st.input.on("click", fn(_ev) {
          // Controlled: the app owns `checked`; revert the browser's local
          // toggle and report the click as `Press` (AppKit NSButton radio).
          st.input.as_any().set_prop("checked", @JsRuntime.any(st.checked))
          st.fire(Press)
        }),
      ]
    },
    fn(st, prop) {
      match prop {
        Title(t) =>
          match st.label {
            Some(span) => span.set_text_content(t)
            None => ()
          }
        Checked(b) => {
          st.checked = b
          st.input.as_any().set_prop("checked", @JsRuntime.any(b))
          set_attr_safe(
            st.input,
            "aria-checked",
            if b {
              "true"
            } else {
              "false"
            },
          )
        }
        _ => ()
      }
    },
  )
}

///|
fn DomNativeSurface::make_dom_stepper_spec(
  self : DomNativeSurface,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.system_view_spec(
    fn() {
      let inp = create_el_or_abort(self.doc, "input")
      inp.set_class_name("uin-input uin-stepper")
      set_attr_safe(inp, "type", "number")
      set_attr_safe(inp, "role", "spinbutton")
      set_attr_safe(inp, "min", "0")
      set_attr_safe(inp, "max", "100")
      set_attr_safe(inp, "step", "1")
      let st = new_dom_system_view(inp)
      st.min = 0.0
      st.max = 100.0
      (inp, st)
    },
    fn(st) {
      [
        st.input.on("input", fn(_ev) {
          let raw = st.input.as_any().get_prop("valueAsNumber")
          if @JsRuntime.is_nullish(raw) {
            return
          }
          let v : Double = @JsRuntime.from_any(raw)
          if v != v {
            return // NaN: empty / partial input
          }
          let clamped = v.max(st.min).min(st.max)
          if clamped != st.num {
            st.num = clamped
            st.fire(ChangeNum(clamped))
          }
        }),
      ]
    },
    fn(st, prop) {
      match prop {
        NumValue(v) => {
          st.num = v
          st.write_value(v.to_string())
        }
        Min(v) => {
          st.min = v
          set_attr_safe(st.input, "min", v.to_string())
        }
        Max(v) => {
          st.max = v
          set_attr_safe(st.input, "max", v.to_string())
        }
        Step(v) => if v > 0.0 { set_attr_safe(st.input, "step", v.to_string()) }
        _ => ()
      }
    },
  )
}

///|
fn DomNativeSurface::make_dom_date_picker_spec(
  self : DomNativeSurface,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.system_view_spec(
    fn() {
      let inp = create_el_or_abort(self.doc, "input")
      inp.set_class_name("uin-input uin-date-picker")
      let st = new_dom_system_view(inp)
      st.sync_date()
      (inp, st)
    },
    fn(st) {
      [
        st.input.on("change", fn(_ev) {
          match
            @UiHostCore.parse_date_wire(
              dom_input_value(st.input),
              st.date_mode,
              base_ms=st.num,
            ) {
            Some(ms) => {
              st.num = ms
              st.fire(ChangeNum(ms))
            }
            None => ()
          }
        }),
      ]
    },
    fn(st, prop) {
      match prop {
        NumValue(ms) => {
          st.num = ms
          st.sync_date()
        }
        CustomProp("dateMode", Str(mode)) => {
          st.date_mode = mode
          st.sync_date()
        }
        CustomProp("dateModeCode", Num(code)) => {
          st.date_mode = @UiHostCore.date_mode_from_code(code)
          st.sync_date()
        }
        _ => ()
      }
    },
  )
}

///|
fn DomNativeSurface::make_dom_color_well_spec(
  self : DomNativeSurface,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.system_view_spec(
    fn() {
      let inp = create_el_or_abort(self.doc, "input")
      inp.set_class_name("uin-color-well")
      set_attr_safe(inp, "type", "color")
      (inp, new_dom_system_view(inp))
    },
    fn(st) {
      [
        st.input.on("input", fn(_ev) {
          match @UiHostCore.normalize_hex_color(dom_input_value(st.input)) {
            Some(hex) => st.fire(ChangeStr(hex))
            None => ()
          }
        }),
      ]
    },
    fn(st, prop) {
      match prop {
        Value(raw) =>
          match @UiHostCore.normalize_hex_color(raw) {
            Some(hex) => st.write_value(hex)
            None => ()
          }
        _ => ()
      }
    },
  )
}

///|
fn DomNativeSurface::make_dom_glass_view_spec(
  self : DomNativeSurface,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  self.system_view_spec(
    fn() {
      let el = create_el_or_abort(self.doc, "div")
      el.set_class_name("uin-vstack uin-glass")
      (el, new_dom_system_view(el))
    },
    fn(_) { [] },
    fn(st, prop) {
      match prop {
        CustomProp("material", Str(mat)) =>
          if mat == "clear" {
            add_class(st.input, "uin-glass-clear")
          } else {
            remove_class(st.input, "uin-glass-clear")
          }
        _ => ()
      }
    },
  )
}

///|
/// Register the 6 system extended views on `self` (called by
/// `DomNativeSurface::new`). Names already defined are left untouched.
pub fn DomNativeSurface::register_system_views(self : DomNativeSurface) -> Unit {
  let specs : Array[(String, () -> @UiHostCore.HostCustomViewSpec[Int32])] = [
    ("text_area", fn() { self.make_dom_text_area_spec() }),
    ("radio", fn() { self.make_dom_radio_spec() }),
    ("stepper", fn() { self.make_dom_stepper_spec() }),
    ("date_picker", fn() { self.make_dom_date_picker_spec() }),
    ("color_well", fn() { self.make_dom_color_well_spec() }),
    ("glass_view", fn() { self.make_dom_glass_view_spec() }),
  ]
  for entry in specs {
    if !self.custom_views.contains(entry.0) {
      self.custom_views[entry.0] = (entry.1)()
    }
  }
}
