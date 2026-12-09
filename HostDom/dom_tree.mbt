///|
fn DomNativeSurface::create_node(
  self : DomNativeSurface,
  kind : @UiHostCore.NativeKind,
) -> Int32 {
  let id = self.next_id
  self.next_id += 1
  let widget : DomWidgetKind = match kind {
    Root | VStack => {
      let el = create_el_or_abort(self.doc, "div")
      el.set_class_name("uin-vstack")
      DContainer(el)
    }
    HStack => {
      let el = create_el_or_abort(self.doc, "div")
      el.set_class_name("uin-hstack")
      DContainer(el)
    }
    ZStack => {
      let el = create_el_or_abort(self.doc, "div")
      el.set_class_name("uin-zstack")
      DContainer(el)
    }
    Grid => {
      let el = create_el_or_abort(self.doc, "div")
      el.set_class_name("uin-grid")
      set_style(el, "display", "grid")
      DContainer(el)
    }
    Scroll => {
      let el = create_el_or_abort(self.doc, "div")
      el.set_class_name("uin-scroll")
      DContainer(el)
    }
    Spacer => {
      let el = create_el_or_abort(self.doc, "div")
      el.set_class_name("uin-spacer")
      set_attr_safe(el, "aria-hidden", "true")
      DContainer(el)
    }
    Divider => {
      let el = create_el_or_abort(self.doc, "hr")
      el.set_class_name("uin-divider")
      set_attr_safe(el, "role", "separator")
      set_attr_safe(el, "aria-orientation", "horizontal")
      DDivider(el)
    }
    Popover => {
      let wrap = create_el_or_abort(self.doc, "div")
      wrap.set_class_name("uin-popover-wrap")
      let btn = create_el_or_abort(self.doc, "button")
      btn.set_class_name("uin-button uin-popover-trigger")
      set_attr_safe(btn, "type", "button")
      set_attr_safe(btn, "aria-haspopup", "dialog")
      set_attr_safe(btn, "aria-expanded", "false")
      let panel = create_el_or_abort(self.doc, "div")
      panel.set_class_name("uin-popover-panel")
      set_attr_safe(panel, "role", "dialog")
      set_attr_safe(panel, "hidden", "")
      ignore(wrap.append_child(btn.as_node())) catch {
        _ => ()
      }
      ignore(wrap.append_child(panel.as_node())) catch {
        _ => ()
      }
      DPopover(wrap, btn, panel)
    }
    Label => {
      let el = create_el_or_abort(self.doc, "span")
      el.set_class_name("uin-label")
      DText(el)
    }
    Paragraph => {
      let el = create_el_or_abort(self.doc, "p")
      el.set_class_name("uin-paragraph")
      DText(el)
    }
    Icon => {
      let el = create_el_or_abort(self.doc, "span")
      el.set_class_name("uin-icon")
      set_attr_safe(el, "role", "img")
      DIcon(el)
    }
    Image => {
      let el = create_el_or_abort(self.doc, "img")
      el.set_class_name("uin-image")
      DIcon(el)
    }
    RefreshControl => {
      let el = create_el_or_abort(self.doc, "div")
      el.set_class_name("uin-refresh-control")
      DContainer(el)
    }
    Custom(_) => {
      let el = create_el_or_abort(self.doc, "div")
      el.set_class_name("uin-custom")
      DContainer(el)
    }
    Button => {
      let el = create_el_or_abort(self.doc, "button")
      el.set_class_name("uin-button")
      set_attr_safe(el, "type", "button")
      DButton(el)
    }
    RowButton => {
      let el = create_el_or_abort(self.doc, "button")
      el.set_class_name("uin-row-button")
      set_attr_safe(el, "type", "button")
      DRowButton(el)
    }
    Checkbox => {
      let lbl = create_el_or_abort(self.doc, "label")
      lbl.set_class_name("uin-checkbox")
      let inp = create_el_or_abort(self.doc, "input")
      set_attr_safe(inp, "type", "checkbox")
      let text = create_el_or_abort(self.doc, "span")
      ignore(lbl.append_child(inp.as_node())) catch {
        _ => ()
      }
      ignore(lbl.append_child(text.as_node())) catch {
        _ => ()
      }
      DCheckbox(lbl, inp, text)
    }
    Switch => {
      let lbl = create_el_or_abort(self.doc, "label")
      lbl.set_class_name("uin-switch")
      let inp = create_el_or_abort(self.doc, "input")
      set_attr_safe(inp, "type", "checkbox")
      set_attr_safe(inp, "role", "switch")
      let text = create_el_or_abort(self.doc, "span")
      ignore(lbl.append_child(inp.as_node())) catch {
        _ => ()
      }
      ignore(lbl.append_child(text.as_node())) catch {
        _ => ()
      }
      DSwitch(lbl, inp, text)
    }
    Segmented => {
      let el = create_el_or_abort(self.doc, "div")
      el.set_class_name("uin-segmented")
      set_attr_safe(el, "role", "radiogroup")
      DSegmented(el, [])
    }
    MenuButton => {
      let wrap = create_el_or_abort(self.doc, "div")
      wrap.set_class_name("uin-menu-wrap")
      let btn = create_el_or_abort(self.doc, "button")
      btn.set_class_name("uin-button uin-menu-trigger")
      set_attr_safe(btn, "type", "button")
      set_attr_safe(btn, "aria-haspopup", "menu")
      set_attr_safe(btn, "aria-expanded", "false")
      let popup = create_el_or_abort(self.doc, "div")
      popup.set_class_name("uin-menu-popup")
      set_attr_safe(popup, "role", "menu")
      set_attr_safe(popup, "hidden", "")
      ignore(wrap.append_child(btn.as_node())) catch {
        _ => ()
      }
      ignore(wrap.append_child(popup.as_node())) catch {
        _ => ()
      }
      DMenuButton(wrap, btn, popup)
    }
    SearchField => {
      let el = create_el_or_abort(self.doc, "input")
      el.set_class_name("uin-input uin-search-field")
      set_attr_safe(el, "type", "search")
      set_attr_safe(el, "role", "searchbox")
      DInput(el)
    }
    TextField => {
      let el = create_el_or_abort(self.doc, "input")
      el.set_class_name("uin-input uin-text-field")
      set_attr_safe(el, "type", "text")
      set_attr_safe(el, "role", "textbox")
      DInput(el)
    }
    Slider => {
      let el = create_el_or_abort(self.doc, "input")
      el.set_class_name("uin-slider")
      set_attr_safe(el, "type", "range")
      set_attr_safe(el, "min", "0")
      set_attr_safe(el, "max", "1")
      set_attr_safe(el, "step", "any")
      DSlider(el)
    }
    Progress => {
      let el = create_el_or_abort(self.doc, "progress")
      el.set_class_name("uin-progress")
      set_attr_safe(el, "max", "1")
      set_attr_safe(el, "value", "0")
      DProgress(el)
    }
  }
  let node = new_dom_node(kind, widget)
  // Wire semantic DOM events once; handlers consult `node.listener` & `node.syncing`.
  match widget {
    DContainer(el) =>
      if kind == Scroll {
        node.subs.push(
          el.on("scroll", fn(_ev) {
            let sx_any = el.as_any().get_prop("scrollLeft")
            let sy_any = el.as_any().get_prop("scrollTop")
            let sx : Double = if @JsRuntime.is_nullish(sx_any) {
              0.0
            } else {
              @JsRuntime.from_any(sx_any)
            }
            let sy : Double = if @JsRuntime.is_nullish(sy_any) {
              0.0
            } else {
              @JsRuntime.from_any(sy_any)
            }
            node.emit(Scroll(sx, sy))
          }),
        )
      }
    DButton(btn) | DRowButton(btn) =>
      node.subs.push(
        btn.on("click", fn(_ev) {
          if node.suppress_next_click {
            node.suppress_next_click = false
          } else {
            node.emit(Press)
          }
        }),
      )
    DPopover(_, btn, _) =>
      node.subs.push(
        btn.on("click", fn(_ev) {
          if node.suppress_next_click {
            node.suppress_next_click = false
          } else {
            node.emit(Press)
          }
        }),
      )
    DCheckbox(_, inp, _) | DSwitch(_, inp, _) =>
      node.subs.push(
        inp.on("change", fn(_ev) {
          let checked : Bool = @JsRuntime.from_any(
            inp.as_any().get_prop("checked"),
          )
          node.emit(ChangeBool(checked))
        }),
      )
    DMenuButton(wrap, btn, popup) =>
      node.subs.push(
        btn.on("click", fn(_ev) {
          if node.disposed {
            return
          }
          node.menu_open = !node.menu_open
          if node.menu_open {
            remove_attr_safe(popup, "hidden")
            set_attr_safe(btn, "aria-expanded", "true")
            install_outside_dismiss(self.doc, node, wrap, fn() {
              node.menu_open = false
              set_attr_safe(popup, "hidden", "")
              set_attr_safe(btn, "aria-expanded", "false")
              clear_dismiss_subs(node)
            })
          } else {
            set_attr_safe(popup, "hidden", "")
            set_attr_safe(btn, "aria-expanded", "false")
            clear_dismiss_subs(node)
          }
        }),
      )
    DInput(inp) => {
      node.subs.push(
        inp.on("input", fn(_ev) {
          let v_any = inp.as_any().get_prop("value")
          let v = if @JsRuntime.is_nullish(v_any) {
            ""
          } else {
            v_any.to_string()
          }
          node.emit(Edit(v))
        }),
      )
      node.subs.push(inp.on("focus", fn(_ev) { node.emit(Focus(true)) }))
      node.subs.push(inp.on("blur", fn(_ev) { node.emit(Focus(false)) }))
      node.subs.push(
        inp.on("keydown", fn(ev) {
          let k_any = @JsRuntime.any(ev).get_prop("key")
          let k = if @JsRuntime.is_nullish(k_any) {
            ""
          } else {
            k_any.to_string()
          }
          if !k.is_empty() {
            node.emit(KeyDown(k))
          }
        }),
      )
    }
    DSlider(inp) =>
      node.subs.push(
        inp.on("input", fn(_ev) {
          let v_any = inp.as_any().get_prop("valueAsNumber")
          let v : Double = if @JsRuntime.is_nullish(v_any) {
            0.0
          } else {
            @JsRuntime.from_any(v_any)
          }
          node.emit(ChangeNum(v))
        }),
      )
    _ => ()
  }
  self.nodes[id] = node
  id
}

///|
fn DomNativeSurface::insert_before(
  self : DomNativeSurface,
  parent_id : Int32,
  child_id : Int32,
  anchor : Int32?,
) -> Unit {
  let parent_host = match self.nodes.get(parent_id) {
    Some(p) => p.child_host_el()
    None => return
  }
  let child_el = match self.nodes.get(child_id) {
    Some(c) => c.outer_el()
    None => return
  }
  match anchor {
    Some(aid) =>
      match self.nodes.get(aid) {
        Some(a) =>
          ignore(
            parent_host.insert_before(
              child_el.as_node(),
              a.outer_el().as_node(),
            ),
          ) catch {
            _ =>
              ignore(parent_host.append_child(child_el.as_node())) catch {
                _ => ()
              }
          }
        None =>
          ignore(parent_host.append_child(child_el.as_node())) catch {
            _ => ()
          }
      }
    None =>
      ignore(parent_host.append_child(child_el.as_node())) catch {
        _ => ()
      }
  }
}

///|
fn DomNativeSurface::detach_node(
  self : DomNativeSurface,
  child_id : Int32,
) -> Unit {
  match self.nodes.get(child_id) {
    Some(node) => node.outer_el().remove() catch { _ => () }
    None => ()
  }
}

///|
fn DomNativeSurface::destroy_node(self : DomNativeSurface, id : Int32) -> Unit {
  if id == 0 {
    return
  }
  self.detach_node(id)
  let node = match self.nodes.get(id) {
    Some(n) => n
    None => return
  }
  node.disposed = true
  node.listener = None
  for sub in node.subs {
    sub.cancel()
  }
  node.subs.clear()
  for sub in node.tracked_subs {
    sub.cancel()
  }
  node.tracked_subs.clear()
  for sub in node.item_subs {
    sub.cancel()
  }
  node.item_subs.clear()
  clear_dismiss_subs(node)
  if !node.testid.is_empty() {
    match self.testids.get(node.testid) {
      Some(existing) if existing == id => self.testids.remove(node.testid)
      _ => ()
    }
  }
  self.nodes.remove(id)
}
