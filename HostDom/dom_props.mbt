///|
fn DomNativeSurface::rebuild_segmented(
  self : DomNativeSurface,
  node : DomNode,
  wrap : @Dom.Element,
  buttons : Array[(String, @Dom.Element)],
  items : Array[(String, String)],
) -> Unit {
  for sub in node.item_subs {
    sub.cancel()
  }
  node.item_subs.clear()
  buttons.clear()
  wrap.set_text_content("")
  for pair in items {
    let item_id = pair.0
    let item_label = pair.1
    let btn = create_el_or_abort(self.doc, "button")
    btn.set_class_name("uin-segmented-item")
    set_attr_safe(btn, "type", "button")
    set_attr_safe(btn, "role", "radio")
    set_attr_safe(
      btn,
      "aria-checked",
      if item_id == node.selected {
        "true"
      } else {
        "false"
      },
    )
    btn.set_text_content(item_label)
    node.item_subs.push(
      btn.on("click", fn(_ev) { node.emit(ChangeStr(item_id)) }),
    )
    ignore(wrap.append_child(btn.as_node())) catch {
      _ => ()
    }
    buttons.push((item_id, btn))
  }
}

///|
fn DomNativeSurface::rebuild_menu_items(
  self : DomNativeSurface,
  node : DomNode,
  trigger : @Dom.Element,
  popup : @Dom.Element,
  items : Array[(String, String)],
) -> Unit {
  for sub in node.item_subs {
    sub.cancel()
  }
  node.item_subs.clear()
  popup.set_text_content("")
  for pair in items {
    let item_id = pair.0
    let item_label = pair.1
    let btn = create_el_or_abort(self.doc, "button")
    btn.set_class_name("uin-menu-item")
    set_attr_safe(btn, "type", "button")
    set_attr_safe(btn, "role", "menuitem")
    btn.set_text_content(item_label)
    node.item_subs.push(
      btn.on("click", fn(_ev) {
        node.menu_open = false
        set_attr_safe(popup, "hidden", "")
        set_attr_safe(trigger, "aria-expanded", "false")
        clear_dismiss_subs(node)
        node.emit(ChangeStr(item_id))
      }),
    )
    ignore(popup.append_child(btn.as_node())) catch {
      _ => ()
    }
  }
}

///|
fn DomNativeSurface::set_prop(
  self : DomNativeSurface,
  id : Int32,
  prop : @UiHostCore.HostProp,
) -> Unit {
  let node = match self.nodes.get(id) {
    Some(n) => n
    None => return
  }
  let outer = node.outer_el()
  match prop {
    Padding(insets) => {
      let target = match node.widget {
        DPopover(_, _, panel) => panel
        _ => outer
      }
      set_style(
        target,
        "padding",
        "\{insets.top}px \{insets.right}px \{insets.bottom}px \{insets.left}px",
      )
    }
    Spacing(sp) => set_style(node.child_host_el(), "gap", px(sp))
    Grow(g) =>
      if g {
        set_style(outer, "flex", "1 1 0%")
      } else {
        set_style(outer, "flex", "0 0 auto")
      }
    FlexGrow(v) => set_style(outer, "flexGrow", v.to_string())
    FlexShrink(v) => set_style(outer, "flexShrink", v.to_string())
    FillCross(fc) =>
      set_style(outer, "alignItems", if fc { "stretch" } else { "flex-start" })
    Align(a) =>
      match node.widget {
        DText(el) => {
          let ta = match a {
            Start | Stretch => "left"
            Center => "center"
            End => "right"
          }
          set_style(el, "textAlign", ta)
        }
        _ => {
          let css_align = match a {
            Start => "flex-start"
            Center => "center"
            End => "flex-end"
            Stretch => "stretch"
          }
          set_style(outer, "alignItems", css_align)
        }
      }
    Justify(j) =>
      set_style(node.child_host_el(), "justifyContent", dom_justify_css(j))
    Wrap(w) => set_style(node.child_host_el(), "flexWrap", dom_wrap_css(w))
    Width(w) => {
      let target = match node.widget {
        DPopover(_, _, panel) => panel
        _ => outer
      }
      set_style(target, "width", if w > 0.0 { px(w) } else { "" })
    }
    Height(h) => {
      let target = match node.widget {
        DPopover(_, _, panel) => panel
        _ => outer
      }
      set_style(target, "height", if h > 0.0 { px(h) } else { "" })
    }
    MinWidth(mw) =>
      set_style(outer, "minWidth", if mw > 0.0 { px(mw) } else { "" })
    MaxWidth(mw) => {
      let target = match node.widget {
        DPopover(_, _, panel) => panel
        _ => outer
      }
      set_style(target, "maxWidth", if mw > 0.0 { px(mw) } else { "" })
    }
    MinHeight(mh) =>
      set_style(outer, "minHeight", if mh > 0.0 { px(mh) } else { "" })
    MaxHeight(mh) => {
      let target = match node.widget {
        DPopover(_, _, panel) => panel
        _ => outer
      }
      set_style(target, "maxHeight", if mh > 0.0 { px(mh) } else { "" })
    }
    GridColumns(tracks) =>
      set_style(
        node.child_host_el(),
        "gridTemplateColumns",
        dom_grid_tracks_css(tracks),
      )
    GridRows(tracks) =>
      set_style(
        node.child_host_el(),
        "gridTemplateRows",
        dom_grid_tracks_css(tracks),
      )
    RowGap(g) =>
      set_style(
        node.child_host_el(),
        "rowGap",
        if g > 0.0 {
          px(g)
        } else {
          ""
        },
      )
    ColumnGap(g) =>
      set_style(
        node.child_host_el(),
        "columnGap",
        if g > 0.0 {
          px(g)
        } else {
          ""
        },
      )
    TitlebarSafeArea(_) => ()
    Vertical(v) =>
      match node.widget {
        DDivider(el) => {
          set_attr_safe(
            el,
            "aria-orientation",
            if v {
              "vertical"
            } else {
              "horizontal"
            },
          )
          if v {
            add_class(el, "uin-divider-vertical")
          } else {
            remove_class(el, "uin-divider-vertical")
          }
        }
        _ => ()
      }
    Horizontal(h) =>
      if node.kind == Scroll {
        if h {
          add_class(outer, "uin-scroll-horizontal")
        } else {
          remove_class(outer, "uin-scroll-horizontal")
        }
      }
    Surface(tok) => {
      let target = match node.widget {
        DPopover(_, _, panel) => panel
        _ => outer
      }
      node.surface_class = replace_dom_class(
        target,
        node.surface_class,
        dom_surface_class(tok),
      )
    }
    CornerRadius(r) => {
      let target = match node.widget {
        DPopover(_, _, panel) => panel
        _ => outer
      }
      set_style(target, "borderRadius", if r > 0.0 { px(r) } else { "" })
    }
    Border(flag) =>
      if flag {
        add_class(outer, "uin-border")
      } else {
        remove_class(outer, "uin-border")
      }
    Variant(v) => {
      let target = match node.widget {
        DPopover(_, btn, _) | DMenuButton(_, btn, _) => btn
        _ => outer
      }
      node.variant_class = replace_dom_class(
        target,
        node.variant_class,
        dom_variant_class(v),
      )
    }
    TextRole(r) =>
      node.role_class = replace_dom_class(
        outer,
        node.role_class,
        Some(dom_role_class(r)),
      )
    FontSize(sz) =>
      set_style(outer, "fontSize", if sz > 0.0 { px(sz) } else { "" })
    FontWeight(w) => set_style(outer, "fontWeight", dom_font_weight_css(w))
    Color(c) =>
      node.color_class = replace_dom_class(
        outer,
        node.color_class,
        Some(dom_color_class(c)),
      )
    Selectable(sel) =>
      set_style(outer, "userSelect", if sel { "text" } else { "none" })
    Text(t) =>
      match node.widget {
        DText(el) => el.set_text_content(t)
        _ => ()
      }
    Title(t) => {
      node.title = t
      match node.widget {
        DButton(btn) | DPopover(_, btn, _) | DMenuButton(_, btn, _) =>
          render_button_label(self.doc, btn, node.title, node.symbol)
        DCheckbox(_, _, span) | DSwitch(_, _, span) => span.set_text_content(t)
        _ => ()
      }
    }
    Value(v) =>
      match node.widget {
        DInput(inp) => {
          let prev = node.syncing
          node.syncing = true
          let cur_any = inp.as_any().get_prop("value")
          let cur = if @JsRuntime.is_nullish(cur_any) {
            ""
          } else {
            cur_any.to_string()
          }
          if cur != v {
            inp.as_any().set_prop("value", @JsRuntime.any(v))
          }
          node.syncing = prev
        }
        _ => ()
      }
    NumValue(v) => {
      node.num_val = v
      match node.widget {
        DSlider(inp) => {
          let prev = node.syncing
          node.syncing = true
          inp.as_any().set_prop("value", @JsRuntime.any(v.to_string()))
          set_attr_safe(inp, "aria-valuenow", v.to_string())
          node.syncing = prev
        }
        DProgress(el) => sync_dom_progress(node, el)
        _ => ()
      }
    }
    Checked(b) => {
      let prev = node.syncing
      node.syncing = true
      match node.widget {
        DCheckbox(_, inp, _) | DSwitch(_, inp, _) => {
          inp.as_any().set_prop("checked", @JsRuntime.any(b))
          set_attr_safe(inp, "aria-checked", if b { "true" } else { "false" })
        }
        DRowButton(btn) => {
          set_attr_safe(btn, "aria-selected", if b { "true" } else { "false" })
          if b {
            add_class(btn, "uin-row-button-selected")
          } else {
            remove_class(btn, "uin-row-button-selected")
          }
        }
        _ => ()
      }
      node.syncing = prev
    }
    Selected(sel) => {
      node.selected = sel
      match node.widget {
        DSegmented(_, buttons) =>
          for pair in buttons {
            set_attr_safe(
              pair.1,
              "aria-checked",
              if pair.0 == sel {
                "true"
              } else {
                "false"
              },
            )
          }
        _ => ()
      }
    }
    Min(v) => {
      node.min_val = v
      match node.widget {
        DSlider(inp) => {
          set_attr_safe(inp, "min", v.to_string())
          set_attr_safe(inp, "aria-valuemin", v.to_string())
        }
        DProgress(el) => sync_dom_progress(node, el)
        _ => ()
      }
    }
    Max(v) => {
      node.max_val = v
      match node.widget {
        DSlider(inp) => {
          set_attr_safe(inp, "max", v.to_string())
          set_attr_safe(inp, "aria-valuemax", v.to_string())
        }
        DProgress(el) => sync_dom_progress(node, el)
        _ => ()
      }
    }
    Step(v) =>
      match node.widget {
        DSlider(inp) =>
          set_attr_safe(
            inp,
            "step",
            if v > 0.0 {
              v.to_string()
            } else {
              "any"
            },
          )
        _ => ()
      }
    Indeterminate(ind) => {
      node.indeterminate = ind
      match node.widget {
        DProgress(el) => sync_dom_progress(node, el)
        _ => ()
      }
    }
    Placeholder(ph) =>
      match node.widget {
        DInput(inp) =>
          if ph.is_empty() {
            remove_attr_safe(inp, "placeholder")
          } else {
            set_attr_safe(inp, "placeholder", ph)
          }
        _ => ()
      }
    Symbol(sym) => {
      node.symbol = sym
      match node.widget {
        DIcon(el) => {
          set_attr_safe(el, "data-symbol", sym)
          set_attr_safe(el, "aria-label", sym)
          el.set_text_content(sf_symbol_to_glyph(sym))
        }
        DButton(btn) | DPopover(_, btn, _) | DMenuButton(_, btn, _) =>
          render_button_label(self.doc, btn, node.title, node.symbol)
        _ => ()
      }
    }
    Items(items) =>
      match node.widget {
        DSegmented(wrap, buttons) =>
          self.rebuild_segmented(node, wrap, buttons, items)
        DMenuButton(_, trigger, popup) =>
          self.rebuild_menu_items(node, trigger, popup, items)
        _ => ()
      }
    Open(is_open) =>
      match node.widget {
        DPopover(wrap, btn, panel) =>
          if is_open {
            remove_attr_safe(panel, "hidden")
            set_attr_safe(btn, "aria-expanded", "true")
            install_outside_dismiss(self.doc, node, wrap, fn() {
              node.emit(Dismiss)
            })
          } else {
            set_attr_safe(panel, "hidden", "")
            set_attr_safe(btn, "aria-expanded", "false")
            clear_dismiss_subs(node)
          }
        _ => ()
      }
    AnchorWidth(w) =>
      match node.widget {
        DPopover(_, btn, _) =>
          set_style(btn, "width", if w > 0.0 { px(w) } else { "" })
        _ => ()
      }
    Disabled(d) => {
      let target = node.focus_el()
      target.as_any().set_prop("disabled", @JsRuntime.any(d))
      if d {
        set_attr_safe(target, "disabled", "")
        set_attr_safe(outer, "aria-disabled", "true")
      } else {
        remove_attr_safe(target, "disabled")
        remove_attr_safe(outer, "aria-disabled")
      }
    }
    TestId(tid) => {
      if !node.testid.is_empty() {
        match self.testids.get(node.testid) {
          Some(existing) if existing == id => self.testids.remove(node.testid)
          _ => ()
        }
      }
      node.testid = tid
      if !tid.is_empty() {
        self.testids[tid] = id
        set_attr_safe(outer, "data-testid", tid)
      } else {
        remove_attr_safe(outer, "data-testid")
      }
    }
    Tooltip(tip) =>
      if tip.is_empty() {
        remove_attr_safe(outer, "title")
      } else {
        set_attr_safe(outer, "title", tip)
      }
    Opacity(op) => set_style(outer, "opacity", op.to_string())
    TranslateX(tx) => set_style(outer, "transform", "translateX(\{tx}px)")
    TranslateY(ty) => set_style(outer, "transform", "translateY(\{ty}px)")
    ScaleX(sx) => set_style(outer, "transform", "scaleX(\{sx})")
    ScaleY(sy) => set_style(outer, "transform", "scaleY(\{sy})")
    ImageSource(src) =>
      match src {
        FilePath(p) => set_attr_safe(outer, "src", p)
        Symbol(s) => {
          let glyph = sf_symbol_to_glyph(s)
          set_attr_safe(outer, "alt", s)
          set_attr_safe(
            outer,
            "src",
            "data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><text x='12' y='18' text-anchor='middle' font-size='18'>\{glyph}</text></svg>",
          )
        }
        RawBytes(_) => ()
      }
    ImageFit(fit) => {
      let css = match fit {
        Contain => "contain"
        Cover => "cover"
        Fill => "fill"
        Center => "none"
      }
      set_style(outer, "object-fit", css)
    }
    Sticky(b) =>
      if b {
        set_style(outer, "position", "sticky")
        set_style(outer, "top", "0px")
        set_style(outer, "z-index", "2")
      } else {
        set_style(outer, "position", "")
        set_style(outer, "top", "")
        set_style(outer, "z-index", "")
      }
    ScrollOffsetX(x) => outer.as_any().set_prop("scrollLeft", @JsRuntime.any(x))
    ScrollOffsetY(y) => outer.as_any().set_prop("scrollTop", @JsRuntime.any(y))
    HoverEnabled(en) => {
      node.hover_enabled = en
      self.sync_tracked_listeners(node)
    }
    PanEnabled(en) => {
      node.pan_enabled = en
      set_style(outer, "touchAction", if en { "none" } else { "" })
      self.sync_tracked_listeners(node)
    }
    PanThreshold(th) => node.pan_threshold = th
    CustomProp("__secure", Bool(secure)) =>
      // `UiKitSystem.secure_field`: a TextField carrying `__secure`.
      match node.widget {
        DInput(inp) =>
          set_attr_safe(
            inp,
            "type",
            if secure {
              "password"
            } else if node.kind == SearchField {
              "search"
            } else {
              "text"
            },
          )
        _ => ()
      }
    CustomProp("cursor", Str(raw)) =>
      set_style(
        outer,
        "cursor",
        match @UiHostCore.parse_cursor_mode(raw) {
          Some(cm) => cm.to_css()
          None => ""
        },
      )
    CustomProp("zoom_enabled", Bool(en)) => {
      node.zoom_enabled = en
      self.sync_tracked_listeners(node)
    }
    CustomProp("input_enabled", Bool(en)) => {
      node.input_enabled = en
      // Focusable for keys; drags and pinches stay with the node.
      if en {
        set_attr_safe(outer, "tabindex", "0")
        set_style(outer, "touchAction", "none")
        set_style(outer, "outline", "none")
      } else {
        remove_attr_safe(outer, "tabindex")
        set_style(outer, "touchAction", "")
      }
      self.sync_tracked_listeners(node)
    }
    CustomProp("input_wheel", Str(raw)) => {
      node.input_wheel = @UiHostCore.WheelCapture::from_token(raw).unwrap_or(
        Horizontal,
      )
      match node.input {
        Some(s) => s.set_wheel_capture(node.input_wheel)
        None => ()
      }
    }
    PanAxis(_)
    | PanCapture(_)
    | PanCancelable(_)
    | PressedSurface(_)
    | HoverSurface(_)
    | PressedOpacity(_)
    | ClassName(_)
    | Chrome(_)
    | CustomProp(_, _) => ()
  }
}

///|
fn DomNativeSurface::set_listener(
  self : DomNativeSurface,
  id : Int32,
  listener : ((@UiHostCore.HostEvent) -> Unit)?,
) -> Unit {
  match self.nodes.get(id) {
    Some(node) => node.listener = listener
    None => ()
  }
}
