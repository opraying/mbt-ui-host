///|
/// WinUI 3 mappings for the system extended views, limited to the XAML
/// classes opraying/win32 0.1.18 binds: `ui:custom:text_area` is a
/// `TextBox` with `AcceptsReturn` and wrapping, `radio` a `RadioButton`
/// (activated by class name, driven through `IToggleButton` /
/// `IButtonBase`). `stepper`, `date_picker`, `color_well` and
/// `glass_view` render through the portable `UiHostSession` fallback, and
/// `__secure` is ignored: `NumberBox`, `CalendarDatePicker` / `TimePicker`,
/// `ColorPicker`, `PasswordBox` and `AcrylicBrush` / `DesktopAcrylicBackdrop`
/// have no bindings yet (see `docs/system-views.md`).
///
/// `IRadioButton` exposes no `GroupName`, so XAML groups sibling radios
/// with an empty group name; a click can uncheck a sibling the app still
/// marks `checked` until the app re-renders it.

///|
/// XAML `TextWrapping.Wrap`.
const WINUI3_TEXT_WRAP : Int32 = 2

///|
/// `IButtonBase.Click` event vtable slot (also used by `Button`).
const WINUI3_CLICK_SLOT : Int32 = 14

///|
fn WinUI3Surface::make_winui3_text_area_spec(
  self : WinUI3Surface,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  @UiHostCore.HostCustomViewSpec::make(
    create=fn() {
      // A `TextField` node already wires `TextChanged` to `Edit` and the
      // host's `Value` / `Placeholder` handling; make it multi-line.
      let id = self.create_node(TextField)
      match self.nodes.get(id) {
        Some({ widget: WTextBox(tb), .. }) => {
          tb.set_accepts_return(true) catch {
            _ => ()
          }
          tb.set_text_wrapping(WINUI3_TEXT_WRAP) catch {
            _ => ()
          }
        }
        _ => ()
      }
      id
    },
    measure_leaf=fn(_id, aw, ah) {
      let w = match aw {
        Some(v) if v > 0.0 => v.min(240.0).max(120.0)
        _ => 240.0
      }
      let h = match ah {
        Some(v) if v > 0.0 => v.min(96.0).max(60.0)
        _ => 96.0
      }
      (w, h)
    },
    should_recycle=fn(_id) { false },
  )
}

///|
fn WinUI3Surface::make_winui3_radio_spec(
  self : WinUI3Surface,
) -> @UiHostCore.HostCustomViewSpec[Int32] {
  let checked : Map[Int32, Bool] = Map([])
  @UiHostCore.HostCustomViewSpec::make(
    create=fn() {
      let id = self.next_id
      self.next_id = id + 1
      try {
        let raw = @Roapi.ro_activate_instance(
          "Microsoft.UI.Xaml.Controls.RadioButton",
        )
        let ctrl = @Microsoft_UI_Xaml_Controls.IControl::query(raw)
        let cc = @Microsoft_UI_Xaml_Controls.IContentControl::query(raw)
        let tb = @Microsoft_UI_Xaml_Controls_Primitives.IToggleButton::query(
          raw,
        )
        let bb = @Microsoft_UI_Xaml_Controls_Primitives.IButtonBase::query(raw)
        ctrl.set_font_size(13.0)
        // `WCheckbox` gives the node the host's `Title` (content) and
        // `Checked` (`IsChecked`) handling.
        self.insert_built_node(
          id,
          Custom("radio"),
          WCheckbox(cc, tb),
          @Microsoft_UI_Xaml.IUIElement::query(raw),
          @Microsoft_UI_Xaml.IFrameworkElement::query(raw),
        )
        // `Click` only fires for user input; `checked` stays controlled, so
        // restore it and report the press.
        let cb_id = register_event_cb(fn() {
          match self.box_bool(checked.get(id).unwrap_or(false)) {
            Some(b) => tb.set_is_checked(b) catch { _ => () }
            None => ()
          }
          self.emit_event(id, Press)
        })
        ignore(c_subscribe_event(bb.as_com().raw(), WINUI3_CLICK_SLOT, cb_id))
        match self.nodes.get(id) {
          Some(node) => node.event_cb_ids.push(cb_id)
          None => ()
        }
      } catch {
        _ => ()
      }
      id
    },
    set_prop=fn(id, prop) {
      match prop {
        Checked(b) => checked[id] = b
        _ => ()
      }
    },
    measure_leaf=fn(id, aw, ah) { self.measure_leaf(id, aw, ah) },
    destroy=fn(id) { checked.remove(id) },
    should_recycle=fn(_id) { false },
  )
}

///|
/// Register the bound WinUI 3 system extended views on `self` (called by
/// `WinUI3Surface::new`). Names already defined are left untouched, so a
/// host `define_view` (before or after) always wins.
fn WinUI3Surface::register_system_views(self : WinUI3Surface) -> Unit {
  if !self.custom_views.contains("text_area") {
    self.custom_views["text_area"] = self.make_winui3_text_area_spec()
  }
  if !self.custom_views.contains("radio") {
    self.custom_views["radio"] = self.make_winui3_radio_spec()
  }
}
