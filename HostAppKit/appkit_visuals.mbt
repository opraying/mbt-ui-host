///|
fn surface_target_view(node : AppKitNode) -> @AppKit.NSView {
  if node.kind == Popover {
    node.content_view
  } else {
    node.view
  }
}

///|
fn clamp_appkit_corner_radius(raw : Double, w : Double, h : Double) -> Double {
  let r = if raw > 0.0 { raw } else { 0.0 }
  if r <= 0.0 {
    return 0.0
  }
  if w > 0.0 && h > 0.0 {
    r.min(w * 0.5).min(h * 0.5)
  } else if r >= 999.0 {
    0.0
  } else {
    r
  }
}

///|
fn node_layout_size(node : AppKitNode) -> (Double, Double) {
  if node.kind == Popover {
    (node.popover_width, node.popover_height)
  } else {
    (node.last_frame.w, node.last_frame.h)
  }
}

///|
fn node_has_outer_decoration(node : AppKitNode) -> Bool {
  match node.outline_spec {
    Some(o) if o.is_visible() => return true
    _ => ()
  }
  for s in node.shadows_spec {
    if !s.inset && s.is_visible() {
      return true
    }
  }
  false
}

///|
fn node_should_clip_bounds(node : AppKitNode) -> Bool {
  let must_clip = node.clips_to_bounds ||
    node.kind == Image ||
    node.kind == Scroll ||
    node.image_fit == Cover
  if must_clip {
    true
  } else {
    // CSS: `border-radius` alone never clips descendants (an absolutely
    // positioned accent bar or badge may sit on or outside the rounded edge);
    // only `overflow-hidden` and replaced content do.
    false
  }
}

///|
fn apply_appkit_corner_curve(
  layer : @QuartzCore.CALayer,
  curve : @TailwindTokens.CornerCurve,
) -> Unit {
  // A continuous (squircle) corner needs ~1.528x its radius of straight edge on each
  // side. Pills and near-pills (`rounded-full`, large radii on short boxes) cannot
  // provide that and CoreAnimation flattens them into a lozenge, so they stay
  // circular — exactly the capsule CSS draws.
  let b = layer.bounds()
  let short_side = b.size.width.min(b.size.height)
  let fits_continuous = short_side <= 0.0 ||
    layer.corner_radius() * 3.056 <= short_side
  let curve_name = match curve {
    Continuous if fits_continuous => @QuartzCore.k_ca_corner_curve_continuous()
    _ => @QuartzCore.k_ca_corner_curve_circular()
  }
  match curve_name {
    Some(name) => layer.set_corner_curve(name)
    None => ()
  }
}

///|
fn sync_appkit_corner_radius(node : AppKitNode, w : Double, h : Double) -> Unit {
  if node.kind == Spacer {
    return
  }
  if node.corner_radius <= 0.0 && !node_has_outer_decoration(node) {
    return
  }
  let eff = clamp_appkit_corner_radius(node.corner_radius, w, h)
  let target = surface_target_view(node)
  let clips = node_should_clip_bounds(node)
  target.set_corner_radius(eff, masks_to_bounds=clips)
  target.set_clips_to_bounds(clips)
  match target.layer() {
    Some(layer) => apply_appkit_corner_curve(layer, node.corner_curve)
    None => ()
  }
  match node.backdrop_view {
    Some(bv) => {
      bv.set_corner_radius(eff)
      match bv.layer() {
        Some(layer) => apply_appkit_corner_curve(layer, node.corner_curve)
        None => ()
      }
    }
    None => ()
  }
  match node.border_box {
    Some(bx) => bx.set_corner_radius(eff)
    None => ()
  }
}

///|
fn apply_surface_and_chrome(node : AppKitNode) -> Unit {
  if node.kind == Spacer {
    return
  }
  let target = surface_target_view(node)
  let (fw, fh) = node_layout_size(node)
  let eff_rad = clamp_appkit_corner_radius(node.corner_radius, fw, fh)
  match node.backdrop_view {
    Some(old_bv) => {
      old_bv.remove_from_superview()
      node.backdrop_view = None
    }
    None => ()
  }
  match node.surface_token {
    None | Window => target.set_background_rgba(0.0, 0.0, 0.0, 0.0)
    Sidebar => target.set_background_rgba(0.50, 0.52, 0.56, 0.06)
    Toolbar => target.set_background_rgba(0.50, 0.52, 0.56, 0.08)
    Card => {
      target.set_background_rgba(0.0, 0.0, 0.0, 0.0)
      let vev = @AppKit.make_visual_effect_view(
        target.bounds(),
        material=@AppKit.NSVisualEffectMaterial::content_background(),
        blending_mode=@AppKit.NSVisualEffectBlendingMode::within_window(),
        passthrough_hit_test=true,
      )
      if eff_rad > 0.0 {
        vev.set_corner_radius(eff_rad)
      }
      insert_backdrop_behind(target, vev)
      node.backdrop_view = Some(vev)
    }
    SelectedRow => target.set_background_rgba(0.50, 0.54, 0.62, 0.16)
    SubtleCard => target.set_background_rgba(0.50, 0.54, 0.62, 0.10)
    Banner => target.set_background_rgba(0.05, 0.48, 1.0, 0.11)
    Popover =>
      if node.kind == Popover {
        // NSPopover provides its own native translucent material.
        target.set_background_rgba(0.0, 0.0, 0.0, 0.0)
      } else {
        target.set_background_rgba(0.0, 0.0, 0.0, 0.0)
        let vev = @AppKit.make_visual_effect_view(
          target.bounds(),
          material=@AppKit.NSVisualEffectMaterial::popover(),
          blending_mode=@AppKit.NSVisualEffectBlendingMode::within_window(),
          passthrough_hit_test=true,
        )
        if eff_rad > 0.0 {
          vev.set_corner_radius(eff_rad)
        }
        insert_backdrop_behind(target, vev)
        node.backdrop_view = Some(vev)
      }
  }
  let chrome_clips = node.clips_to_bounds ||
    node.kind == Image ||
    node.kind == Scroll ||
    node.image_fit == Cover
  target.set_corner_radius(eff_rad, masks_to_bounds=chrome_clips)
  target.set_clips_to_bounds(chrome_clips)
  match target.layer() {
    Some(layer) => layer.set_masked_corners(all_ca_corners())
    None => ()
  }
  clear_appkit_border_layers(node)
  if node.has_border {
    match node.border_box {
      Some(bx) => {
        bx.set_corner_radius(eff_rad)
        bx.as_nsview().set_frame(target.bounds())
      }
      None => {
        let bx = make_passthrough_border_box(eff_rad)
        bx.as_nsview().set_frame(target.bounds())
        target.add_subview(bx.as_nsview())
        node.border_box = Some(bx)
      }
    }
  } else {
    match node.border_box {
      Some(bx) => {
        bx.as_nsview().remove_from_superview()
        node.border_box = None
      }
      None => ()
    }
  }
}

///|
fn rgba_to_nscolor(c : @TailwindTokens.RgbaColor) -> @AppKit.NSColor {
  @AppKit.NSColor::color_with_srgb_red(
    c.r().to_double() / 255.0,
    green=c.g().to_double() / 255.0,
    blue=c.b().to_double() / 255.0,
    alpha=c.a().to_double() / 255.0,
  )
}

///|
fn map_ns_control_size(sz : @FabricStyle.ControlSize) -> @AppKit.NSControlSize {
  match sz {
    Mini => @AppKit.NSControlSize::mini()
    Small => @AppKit.NSControlSize::small()
    Regular => @AppKit.NSControlSize::regular()
    Large => @AppKit.NSControlSize::large()
  }
}

///|
fn appkit_weight_from_css(w : Int32) -> Double {
  if w >= 700 {
    0.40
  } else if w >= 600 {
    0.30
  } else if w >= 500 {
    0.23
  } else if w > 0 && w <= 300 {
    -0.40
  } else {
    0.0
  }
}

///|
fn all_ca_corners() -> @Objc2Runtime.Bitflags[@QuartzCore.CACornerMask] {
  @QuartzCore.CACornerMask::layer_min_x_min_y_corner() |
  @QuartzCore.CACornerMask::layer_max_x_min_y_corner() |
  @QuartzCore.CACornerMask::layer_min_x_max_y_corner() |
  @QuartzCore.CACornerMask::layer_max_x_max_y_corner()
}

///|
fn clear_appkit_inset_shadow(node : AppKitNode) -> Unit {
  match node.inset_shadow_layer {
    Some(l) => {
      l.remove_from_superlayer()
      node.inset_shadow_layer = None
    }
    None => ()
  }
  match node.outer_shadow_layer {
    Some(l) => {
      l.remove_from_superlayer()
      node.outer_shadow_layer = None
    }
    None => ()
  }
}

///|
fn clear_appkit_outline(node : AppKitNode) -> Unit {
  match node.outline_layer {
    Some(l) => {
      l.as_calayer().remove_from_superlayer()
      node.outline_layer = None
    }
    None => ()
  }
}

///|
fn clear_appkit_gradient(node : AppKitNode) -> Unit {
  match node.gradient_layer {
    Some(l) => {
      l.as_calayer().remove_from_superlayer()
      node.gradient_layer = None
    }
    None => ()
  }
}

///|
fn sync_appkit_outline(node : AppKitNode) -> Unit {
  if node.kind == Spacer {
    clear_appkit_outline(node)
    return
  }
  let target = surface_target_view(node)
  let (fw, fh) = node_layout_size(node)
  match (node.outline_spec, target.ensure_layer()) {
    (Some(o), Some(parent_layer)) if o.is_visible() && fw > 0.0 && fh > 0.0 =>
      @QuartzCore.CATransaction::without_actions(fn() {
        let sl = match node.outline_layer {
          Some(existing) => {
            if existing.as_calayer().superlayer() != Some(parent_layer) {
              parent_layer.add_sublayer(existing.as_calayer())
            }
            existing
          }
          None => {
            let l = @QuartzCore.CAShapeLayer::layer()
            l.as_calayer().set_z_position(2.0)
            parent_layer.add_sublayer(l.as_calayer())
            node.outline_layer = Some(l)
            l
          }
        }
        sl.as_calayer().set_frame_rect(0.0, 0.0, fw, fh)
        sl.set_fill_color(None)
        sl.set_line_width(o.width)
        let c = @TailwindTokens.RgbaColor::from_u32(o.color)
        match
          @CoreGraphics.cg_color_srgb(
            c.r().to_double() / 255.0,
            c.g().to_double() / 255.0,
            c.b().to_double() / 255.0,
            c.a().to_double() / 255.0,
          ) {
          Some(cg_col) =>
            cg_col.with_raw(fn(raw) { sl.set_stroke_color(Some(raw)) })
          None => ()
        }
        let eff_rad = clamp_appkit_corner_radius(node.corner_radius, fw, fh)
        let outset = o.offset + o.width * 0.5
        let rw = (fw + outset * 2.0).max(0.0)
        let rh = (fh + outset * 2.0).max(0.0)
        let pr = if eff_rad > 0.0 {
          clamp_appkit_corner_radius((eff_rad + outset).max(0.0), rw, rh)
        } else {
          0.0
        }
        let rect = @CoreFoundation.CGRect::new(-outset, -outset, rw, rh)
        match @CoreGraphics.cg_path_with_rounded_rect(rect, pr, pr) {
          Some(p) => p.with_raw(fn(raw_p) { sl.set_path(Some(raw_p)) })
          None => sl.set_path(None)
        }
      })
    _ => clear_appkit_outline(node)
  }
}

///|
fn sync_appkit_gradient(node : AppKitNode) -> Unit {
  if node.kind == Spacer {
    clear_appkit_gradient(node)
    return
  }
  let target = surface_target_view(node)
  let (fw, fh) = node_layout_size(node)
  match (node.gradient_spec, target.ensure_layer()) {
    (Some(g), Some(parent_layer)) if fw > 0.0 && fh > 0.0 =>
      match g.to_linear() {
        Some(lin) if lin.stops.length() >= 2 => {
          let eff_rad = clamp_appkit_corner_radius(node.corner_radius, fw, fh)
          @QuartzCore.CATransaction::without_actions(fn() {
            let gl = match node.gradient_layer {
              Some(existing) => {
                if existing.as_calayer().superlayer() != Some(parent_layer) {
                  parent_layer.add_sublayer(existing.as_calayer())
                }
                existing
              }
              None => {
                let l = @QuartzCore.CAGradientLayer::layer()
                l.as_calayer().set_z_position(-0.5)
                parent_layer.add_sublayer(l.as_calayer())
                node.gradient_layer = Some(l)
                l
              }
            }
            let gl_layer = gl.as_calayer()
            gl_layer.set_frame_rect(0.0, 0.0, fw, fh)
            gl_layer.set_corner_radius(eff_rad)
            gl_layer.set_masks_to_bounds(eff_rad > 0.0)
            apply_appkit_corner_curve(gl_layer, node.corner_curve)
            let colors : Array[(Double, Double, Double, Double)] = []
            let locs : Array[Double] = []
            for st in lin.stops {
              let c = @TailwindTokens.RgbaColor::from_u32(st.color)
              colors.push(
                (
                  c.r().to_double() / 255.0,
                  c.g().to_double() / 255.0,
                  c.b().to_double() / 255.0,
                  c.a().to_double() / 255.0,
                ),
              )
              locs.push(st.position)
            }
            gl.set_colors_rgba(colors[:])
            gl.set_location_stops(locs[:])
            let angle_rad = lin.angle_deg * 3.141592653589793 / 180.0
            let dx = @math.sin(angle_rad)
            let cos_a = @math.cos(angle_rad)
            let dy = if target.is_flipped() { -cos_a } else { cos_a }
            gl.set_start_point(
              @CoreFoundation.CGPoint::new(0.5 - dx * 0.5, 0.5 - dy * 0.5),
            )
            gl.set_end_point(
              @CoreFoundation.CGPoint::new(0.5 + dx * 0.5, 0.5 + dy * 0.5),
            )
          })
        }
        _ => clear_appkit_gradient(node)
      }
    _ => clear_appkit_gradient(node)
  }
}

///|
fn resolve_corner_radii_and_mask(
  corner_radii : @TailwindTokens.CornerRadiiSpec?,
  flipped : Bool,
) -> (
  Double,
  @Objc2Runtime.Bitflags[@QuartzCore.CACornerMask],
  @TailwindTokens.CornerCurve,
) {
  let (tl, tr, br, bl, curve) = match corner_radii {
    Some(cr) if cr.curve != Square =>
      (cr.tl.max(0.0), cr.tr.max(0.0), cr.br.max(0.0), cr.bl.max(0.0), cr.curve)
    Some(cr) => (0.0, 0.0, 0.0, 0.0, cr.curve)
    _ => (0.0, 0.0, 0.0, 0.0, @TailwindTokens.CornerCurve::Circular)
  }
  let rad = tl.max(tr).max(br).max(bl)
  if rad <= 0.0 || (tl > 0.0 && tr > 0.0 && br > 0.0 && bl > 0.0) {
    return (rad, all_ca_corners(), curve)
  }
  let mut mask : @Objc2Runtime.Bitflags[@QuartzCore.CACornerMask] = @Objc2Runtime.Bitflags::empty()
  if flipped {
    if tl > 0.0 {
      mask = mask | @QuartzCore.CACornerMask::layer_min_x_min_y_corner()
    }
    if tr > 0.0 {
      mask = mask | @QuartzCore.CACornerMask::layer_max_x_min_y_corner()
    }
    if br > 0.0 {
      mask = mask | @QuartzCore.CACornerMask::layer_max_x_max_y_corner()
    }
    if bl > 0.0 {
      mask = mask | @QuartzCore.CACornerMask::layer_min_x_max_y_corner()
    }
  } else {
    if tl > 0.0 {
      mask = mask | @QuartzCore.CACornerMask::layer_min_x_max_y_corner()
    }
    if tr > 0.0 {
      mask = mask | @QuartzCore.CACornerMask::layer_max_x_max_y_corner()
    }
    if br > 0.0 {
      mask = mask | @QuartzCore.CACornerMask::layer_max_x_min_y_corner()
    }
    if bl > 0.0 {
      mask = mask | @QuartzCore.CACornerMask::layer_min_x_min_y_corner()
    }
  }
  (rad, mask, curve)
}

///|
fn clear_appkit_border_layers(node : AppKitNode) -> Unit {
  match node.border_layers {
    Some(arr) => {
      for i in 0..<4 {
        match arr[i] {
          Some(l) => {
            l.remove_from_superlayer()
            arr[i] = None
          }
          None => ()
        }
      }
      node.border_layers = None
    }
    None => ()
  }
  clear_appkit_dashed_border(node)
  node.border_sides_spec = None
}

///|
fn clear_appkit_dashed_border(node : AppKitNode) -> Unit {
  match node.border_dash_layer {
    Some(l) => {
      l.as_calayer().remove_from_superlayer()
      node.border_dash_layer = None
    }
    None => ()
  }
}

///|
/// `border-dashed` / `border-dotted`: one stroked `CAShapeLayer`. Dash metrics
/// follow Chromium (`3w 2w` below 3px, `2w 1w` from 3px; dots are `w w`).
fn sync_appkit_dashed_border(
  node : AppKitNode,
  bs : @TailwindTokens.BorderSides,
  parent_layer : @QuartzCore.CALayer,
  w : Double,
  h : Double,
  flipped : Bool,
) -> Unit {
  let widths = [bs.top_width, bs.right_width, bs.bottom_width, bs.left_width]
  let colors = [bs.top_color, bs.right_color, bs.bottom_color, bs.left_color]
  let mut lw = 0.0
  let mut color = 0U
  for i in 0..<4 {
    if widths[i] > lw && (colors[i] & 0xFFU) > 0U {
      lw = widths[i]
      color = colors[i]
    }
  }
  if lw <= 0.0 || w <= 0.0 || h <= 0.0 {
    clear_appkit_dashed_border(node)
    return
  }
  let all_sides = widths[0] > 0.0 &&
    widths[1] > 0.0 &&
    widths[2] > 0.0 &&
    widths[3] > 0.0
  @QuartzCore.CATransaction::without_actions(fn() {
    let sl = match node.border_dash_layer {
      Some(existing) => {
        if existing.as_calayer().superlayer() != Some(parent_layer) {
          parent_layer.add_sublayer(existing.as_calayer())
        }
        existing
      }
      None => {
        let l = @QuartzCore.CAShapeLayer::layer()
        l.as_calayer().set_z_position(1.0)
        parent_layer.add_sublayer(l.as_calayer())
        node.border_dash_layer = Some(l)
        l
      }
    }
    sl.as_calayer().set_frame_rect(0.0, 0.0, w, h)
    sl.set_fill_color(None)
    sl.set_line_width(lw)
    let c = @TailwindTokens.RgbaColor::from_u32(color)
    match
      @CoreGraphics.cg_color_srgb(
        c.r().to_double() / 255.0,
        c.g().to_double() / 255.0,
        c.b().to_double() / 255.0,
        c.a().to_double() / 255.0,
      ) {
      Some(cg_col) =>
        cg_col.with_raw(fn(raw) { sl.set_stroke_color(Some(raw)) })
      None => ()
    }
    let (dash, gap) = match bs.style {
      Dotted => (lw, lw)
      _ => if lw >= 3.0 { (lw * 2.0, lw) } else { (lw * 3.0, lw * 2.0) }
    }
    sl.set_line_dash_pattern(
      Some(
        @Foundation.NSArrayOf::from_nsarray(
          @Foundation.NSArray::from_objects([
            @Foundation.NSNumber::number_with_double(dash).as_nsobject(),
            @Foundation.NSNumber::number_with_double(gap).as_nsobject(),
          ]),
        ),
      ),
    )
    let half = lw * 0.5
    if all_sides {
      let rw = (w - lw).max(0.0)
      let rh = (h - lw).max(0.0)
      let eff = clamp_appkit_corner_radius(node.corner_radius, w, h)
      let pr = clamp_appkit_corner_radius((eff - half).max(0.0), rw, rh)
      match
        @CoreGraphics.cg_path_with_rounded_rect(
          @CoreFoundation.CGRect::new(half, half, rw, rh),
          pr,
          pr,
        ) {
        Some(p) => p.with_raw(fn(raw_p) { sl.set_path(Some(raw_p)) })
        None => sl.set_path(None)
      }
    } else {
      match @CoreGraphics.cg_path_mutable() {
        Some(mp) => {
          mp.with_raw(fn(raw) {
            let line = fn(x0 : Double, y0 : Double, x1 : Double, y1 : Double) {
              @CoreGraphics.cg_path_move_to_point(Some(raw), None, x0, y0)
              @CoreGraphics.cg_path_add_line_to_point(Some(raw), None, x1, y1)
            }
            let top_y = if flipped { half } else { h - half }
            let bot_y = if flipped { h - half } else { half }
            if widths[0] > 0.0 {
              line(0.0, top_y, w, top_y)
            }
            if widths[1] > 0.0 {
              line(w - half, 0.0, w - half, h)
            }
            if widths[2] > 0.0 {
              line(0.0, bot_y, w, bot_y)
            }
            if widths[3] > 0.0 {
              line(half, 0.0, half, h)
            }
          })
          let p : @Objc2Runtime.CFRetained[@CoreGraphics.CGPath] = mp.cast_unchecked()
          p.with_raw(fn(raw_p) { sl.set_path(Some(raw_p)) })
        }
        None => sl.set_path(None)
      }
    }
  })
}

///|
fn sync_appkit_border_edge(
  parent_layer : @QuartzCore.CALayer,
  slots : FixedArray[@QuartzCore.CALayer?],
  idx : Int32,
  width : Double,
  color_u32 : UInt32,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Unit {
  let visible = width > 0.0 && (color_u32 & 0xFFU) > 0U
  if !visible {
    match slots[idx] {
      Some(old) => {
        old.remove_from_superlayer()
        slots[idx] = None
      }
      None => ()
    }
    return
  }
  let edge = match slots[idx] {
    Some(existing) => {
      if existing.superlayer() != Some(parent_layer) {
        parent_layer.add_sublayer(existing)
      }
      existing
    }
    None => {
      let l = @QuartzCore.CALayer::layer()
      l.set_z_position(1.0)
      parent_layer.add_sublayer(l)
      slots[idx] = Some(l)
      l
    }
  }
  let c = @TailwindTokens.RgbaColor::from_u32(color_u32)
  edge.set_frame_rect(x, y, w.max(0.0), h.max(0.0))
  edge.set_background_rgba(
    c.r().to_double() / 255.0,
    c.g().to_double() / 255.0,
    c.b().to_double() / 255.0,
    c.a().to_double() / 255.0,
  )
}

///|
fn sync_appkit_border_layers(node : AppKitNode) -> Unit {
  guard node.border_sides_spec is Some(bs) else { return }
  let target = surface_target_view(node)
  guard target.ensure_layer() is Some(parent_layer) else { return }
  if bs.style is (Dashed | Dotted) {
    let (w, h) = if node.kind == Popover {
      (node.popover_width.max(0.0), node.popover_height.max(0.0))
    } else {
      (node.last_frame.w.max(0.0), node.last_frame.h.max(0.0))
    }
    sync_appkit_dashed_border(node, bs, parent_layer, w, h, target.is_flipped())
    return
  }
  clear_appkit_dashed_border(node)
  let slots = match node.border_layers {
    Some(arr) => arr
    None => {
      let arr : FixedArray[@QuartzCore.CALayer?] = FixedArray::make(4, None)
      node.border_layers = Some(arr)
      arr
    }
  }
  let (w, h) = if node.kind == Popover {
    (node.popover_width.max(0.0), node.popover_height.max(0.0))
  } else {
    (node.last_frame.w.max(0.0), node.last_frame.h.max(0.0))
  }
  let flipped = target.is_flipped()
  @QuartzCore.CATransaction::without_actions(fn() {
    let top_y = if flipped { 0.0 } else { (h - bs.top_width).max(0.0) }
    sync_appkit_border_edge(
      parent_layer,
      slots,
      0,
      bs.top_width,
      bs.top_color,
      0.0,
      top_y,
      w,
      bs.top_width,
    )
    sync_appkit_border_edge(
      parent_layer,
      slots,
      1,
      bs.right_width,
      bs.right_color,
      (w - bs.right_width).max(0.0),
      0.0,
      bs.right_width,
      h,
    )
    let bot_y = if flipped { (h - bs.bottom_width).max(0.0) } else { 0.0 }
    sync_appkit_border_edge(
      parent_layer,
      slots,
      2,
      bs.bottom_width,
      bs.bottom_color,
      0.0,
      bot_y,
      w,
      bs.bottom_width,
    )
    sync_appkit_border_edge(
      parent_layer,
      slots,
      3,
      bs.left_width,
      bs.left_color,
      0.0,
      0.0,
      bs.left_width,
      h,
    )
  })
}

///|
fn apply_appkit_border_sides(
  node : AppKitNode,
  border_sides : @TailwindTokens.BorderSides?,
) -> Unit {
  let target = surface_target_view(node)
  match border_sides {
    Some(bs) if bs.is_visible() => {
      let uniform = !(bs.style is (Dashed | Dotted)) &&
        bs.top_width > 0.0 &&
        (bs.top_color & 0xFFU) > 0U &&
        bs.top_width == bs.right_width &&
        bs.top_width == bs.bottom_width &&
        bs.top_width == bs.left_width &&
        bs.top_color == bs.right_color &&
        bs.top_color == bs.bottom_color &&
        bs.top_color == bs.left_color
      if uniform {
        clear_appkit_border_layers(node)
        node.has_border = true
        let bc = @TailwindTokens.RgbaColor::from_u32(bs.top_color)
        target.set_border_rgba(
          bc.r().to_double() / 255.0,
          bc.g().to_double() / 255.0,
          bc.b().to_double() / 255.0,
          bc.a().to_double() / 255.0,
          width=bs.top_width,
        )
      } else {
        target.set_border_rgba(0.0, 0.0, 0.0, 0.0, width=0.0)
        node.has_border = true
        if bs.style is (Dashed | Dotted) {
          // Solid edge layers of a previous style must not show through.
          let keep = node.border_dash_layer
          node.border_dash_layer = None
          clear_appkit_border_layers(node)
          node.border_dash_layer = keep
        }
        node.border_sides_spec = Some(bs.copy())
        sync_appkit_border_layers(node)
      }
    }
    _ => {
      clear_appkit_border_layers(node)
      node.has_border = false
      target.set_border_rgba(0.0, 0.0, 0.0, 0.0, width=0.0)
    }
  }
}

///|
fn sync_node_alpha(node : AppKitNode) -> Unit {
  let is_dimmed_disabled = node.disabled && node.kind == RowButton
  let factor = if is_dimmed_disabled { 0.45 } else { 1.0 }
  node.view.set_alpha_value(node.opacity * factor)
}

///|
fn AppKitSurface::resolve_cached_font(
  self : AppKitSurface,
  size : Double,
  weight : Int32,
  family : String?,
  italic : Bool,
) -> @AppKit.NSFont {
  let font_sz = if size > 0.0 { size } else { 13.0 }
  let key : AppKitFontKey = {
    size_bits: font_sz.reinterpret_as_int64(),
    weight,
    family: family.unwrap_or(""),
    italic,
  }
  match self.font_cache.get(key) {
    Some(cached) => cached
    None => {
      if self.font_cache.length() >= 256 {
        self.font_cache.clear()
      }
      let resolved = appkit_resolve_font_stack(
        font_sz,
        appkit_weight_from_css(weight),
        family,
        italic,
      )
      self.font_cache[key] = resolved
      resolved
    }
  }
}

///|
fn appkit_node_has_text_control(node : AppKitNode) -> Bool {
  appkit_node_is_label(node) ||
  node.field is Some(_) ||
  (node.button is Some(_) && node.kind != RowButton)
}

///|
fn AppKitSurface::apply_visuals(
  self : AppKitSurface,
  node_id : Int32,
  visuals : @FabricStyle.NodeVisuals,
  patch : @FabricStyle.VisualPatch,
) -> Unit {
  guard self.nodes.get(node_id) is Some(node) else { return }
  self.apply_visuals_on_node(node, visuals, patch)
}

///|
#inline(never)
fn AppKitSurface::apply_visuals_on_node(
  self : AppKitSurface,
  node : AppKitNode,
  visuals : @FabricStyle.NodeVisuals,
  patch : @FabricStyle.VisualPatch,
) -> Unit {
  let full = !node.visuals_applied || !(patch.chrome_mode is Keep)
  node.visuals_applied = true
  let target = surface_target_view(node)
  if full || !(patch.hidden is Keep) {
    node.view.set_hidden(visuals.view.hidden)
    match node.outer_shadow_layer {
      Some(host) => host.set_hidden(visuals.view.hidden)
      None => ()
    }
  }
  if full || !(patch.opacity is Keep) {
    let op = if visuals.view.opacity < 0.0 {
      0.0
    } else if visuals.view.opacity > 1.0 {
      1.0
    } else {
      visuals.view.opacity
    }
    node.opacity = op
    sync_node_alpha(node)
  }
  if full || !(patch.pointer_events is Keep) {
    // CSS `pointer-events: none`: the node (and its subtree) stops being a hit
    // target, so clicks and scrolls reach whatever is behind it.
    let pass = visuals.view.pointer_events is Some(None_)
    if pass != node.hit_passthrough && node.view.set_hit_test_passthrough(pass) {
      node.hit_passthrough = pass
    }
  }
  if full || !(patch.transform is Keep) {
    let tr = visuals.view.transform
    if node.translate_x != tr.tx ||
      node.translate_y != tr.ty ||
      node.scale_x != tr.sx ||
      node.scale_y != tr.sy ||
      node.rotate_deg != tr.rotate_deg {
      node.translate_x = tr.tx
      node.translate_y = tr.ty
      node.scale_x = tr.sx
      node.scale_y = tr.sy
      node.rotate_deg = tr.rotate_deg
      apply_node_transform(node)
    }
  }
  match visuals.chrome_mode {
    Styled => {
      if full {
        match node.button {
          Some(btn) if node.kind != RowButton && node.kind != Checkbox => {
            btn.set_bordered(false)
            btn.set_bezel_color(None)
          }
          _ => ()
        }
        match node.field {
          Some(tf) if node.kind == TextField || node.kind == SearchField => {
            tf.set_bezeled(false)
            tf.set_bordered(false)
            tf.set_draws_background(false)
            tf.set_background_color(Some(@AppKit.NSColor::clear_color()))
            tf.as_nsview().set_focus_ring_type(@AppKit.NSFocusRingType::none())
          }
          _ => ()
        }
        match node.backdrop_view {
          Some(old_bv) => {
            old_bv.remove_from_superview()
            node.backdrop_view = None
          }
          None => ()
        }
        node.has_backdrop_blur = false
        match node.border_box {
          Some(bx) => {
            bx.as_nsview().remove_from_superview()
            node.border_box = None
          }
          None => ()
        }
      }
      if full || !(patch.background is Keep) {
        let bg = visuals.view.background
        target.set_background_rgba(
          bg.r().to_double() / 255.0,
          bg.g().to_double() / 255.0,
          bg.b().to_double() / 255.0,
          bg.a().to_double() / 255.0,
        )
        // NSScrollView owns its layer's fill: a plain layer background is
        // dropped, so `bg-*` on a scroll container goes through the scroll
        // view's own background (painted behind the clip view, padding included).
        match node.scroll_view {
          Some(sv) => {
            sv.set_background_color(rgba_to_nscolor(bg))
            sv.set_draws_background(bg.a() > 0)
          }
          None => ()
        }
      }
      if full || !(patch.shadows is Keep) {
        node.shadows_spec = visuals.view.shadows.copy()
      }
      if full || !(patch.outline is Keep) {
        node.outline_spec = visuals.view.outline
      }
      if full || !(patch.gradient is Keep) {
        node.gradient_spec = visuals.view.gradient
      }
      let paint_changed = full || !(patch.background_paint is Keep)
      if paint_changed {
        node.paint_spec = visuals.view.background_paint
      }
      if full ||
        !(patch.corner_radii is Keep) ||
        !(patch.clips is Keep) ||
        !(patch.shadows is Keep) ||
        !(patch.outline is Keep) {
        let (rad, mask, curve) = resolve_corner_radii_and_mask(
          visuals.view.corner_radii,
          target.is_flipped(),
        )
        let (fw, fh) = node_layout_size(node)
        let eff_rad = clamp_appkit_corner_radius(rad, fw, fh)
        node.corner_radius = rad
        node.corner_curve = curve
        node.clips_to_bounds = visuals.view.clips
        let clips = node_should_clip_bounds(node)
        target.set_corner_radius(eff_rad, masks_to_bounds=clips)
        match target.layer() {
          Some(layer) => {
            layer.set_masked_corners(mask)
            apply_appkit_corner_curve(layer, curve)
          }
          None => ()
        }
        target.set_clips_to_bounds(clips)
        match node.backdrop_view {
          Some(bv) => {
            bv.set_corner_radius(eff_rad)
            match bv.layer() {
              Some(layer) => apply_appkit_corner_curve(layer, curve)
              None => ()
            }
          }
          None => ()
        }
      }
      if full || !(patch.backdrop_filter is Keep) {
        let amounts = backdrop_filter_amounts(visuals.view.backdrop_filter)
        if amounts is Some((blur, sat)) {
          // A changed amount rebuilds the backdrop (theme switches only).
          if node.has_backdrop_blur && node.backdrop_amounts != (blur, sat) {
            match node.backdrop_view {
              Some(old_bv) => {
                old_bv.remove_from_superview()
                node.backdrop_view = None
              }
              None => ()
            }
          }
          if node.backdrop_view is None {
            let eff_rad = clamp_appkit_corner_radius(
              node.corner_radius,
              node_layout_size(node).0,
              node_layout_size(node).1,
            )
            let bv = match
              make_backdrop_filter_view(target.bounds(), blur, sat) {
              Some(v) => v
              None =>
                @AppKit.make_visual_effect_view(
                  target.bounds(),
                  material=@AppKit.NSVisualEffectMaterial::popover(),
                  blending_mode=@AppKit.NSVisualEffectBlendingMode::within_window(),
                  passthrough_hit_test=true,
                )
            }
            bv.set_corner_radius(eff_rad)
            match bv.layer() {
              Some(layer) => apply_appkit_corner_curve(layer, node.corner_curve)
              None => ()
            }
            insert_backdrop_behind(target, bv)
            node.backdrop_view = Some(bv)
          }
          node.backdrop_amounts = (blur, sat)
          node.has_backdrop_blur = true
        } else if node.has_backdrop_blur {
          match node.backdrop_view {
            Some(old_bv) => {
              old_bv.remove_from_superview()
              node.backdrop_view = None
            }
            None => ()
          }
          node.has_backdrop_blur = false
        }
      }
      if full || !(patch.border_sides is Keep) {
        match node.border_box {
          Some(bx) => {
            bx.as_nsview().remove_from_superview()
            node.border_box = None
          }
          None => ()
        }
        apply_appkit_border_sides(node, visuals.view.border_sides)
      }
      if full ||
        !(patch.shadows is Keep) ||
        !(patch.corner_radii is Keep) ||
        !(patch.background is Keep) {
        sync_appkit_shadows(node)
      }
      if full || !(patch.outline is Keep) || !(patch.corner_radii is Keep) {
        sync_appkit_outline(node)
      }
      if full || !(patch.gradient is Keep) || !(patch.corner_radii is Keep) {
        sync_appkit_gradient(node)
      }
      if paint_changed || !(patch.corner_radii is Keep) {
        sync_appkit_paint(node, rebuild=paint_changed)
      }
      let has_text_ctl = appkit_node_has_text_control(node)
      let font_dirty = full ||
        !(patch.font_size is Keep) ||
        !(patch.font_weight is Keep) ||
        !(patch.font_family is Keep) ||
        !(patch.italic is Keep)
      if font_dirty && has_text_ctl {
        let ns_font = self.resolve_cached_font(
          visuals.text.font_size,
          visuals.text.font_weight,
          visuals.text.font_family,
          visuals.text.italic,
        )
        if appkit_node_is_label(node) {
          appkit_label_set_font(node, ns_font)
        } else {
          match node.field {
            Some(tf) => tf.as_nscontrol().set_font(Some(ns_font))
            None => ()
          }
        }
        match node.button {
          Some(btn) if node.kind != RowButton =>
            btn.as_nscontrol().set_font(Some(ns_font))
          _ => ()
        }
      }
      if (full || !(patch.text_color is Keep)) && has_text_ctl {
        let has_text_col = visuals.text.color_explicit ||
          visuals.text.color.a() > 0
        let text_col = if has_text_col {
          rgba_to_nscolor(visuals.text.color)
        } else {
          resolve_color(node.color)
        }
        if appkit_node_is_label(node) {
          appkit_label_set_color(node, text_col)
        } else {
          match node.field {
            Some(tf) => tf.set_text_color(Some(text_col))
            None => ()
          }
        }
        match node.button {
          Some(btn) if node.kind != RowButton =>
            if has_text_col {
              btn.set_content_tint_color(
                Some(rgba_to_nscolor(visuals.text.color)),
              )
            } else {
              btn.set_content_tint_color(None)
            }
          _ => ()
        }
      }
      if full || !(patch.text_align is Keep) {
        let align = match visuals.text.text_align {
          1 => appkit_text_alignment_center()
          2 => appkit_text_alignment_right()
          3 => @AppKit.NSTextAlignment::justified()
          _ => @AppKit.NSTextAlignment::left()
        }
        if appkit_node_is_label(node) {
          appkit_label_set_alignment(node, align)
        } else {
          match node.field {
            Some(tf) => tf.as_nscontrol().set_alignment(align)
            None => ()
          }
        }
      }
      if node.kind == TextField &&
        (full || font_dirty) &&
        (node.last_frame.w > 0.0 || node.last_frame.h > 0.0) {
        layout_text_child(node, node.last_frame.w, node.last_frame.h)
      }
      if node.kind == Label || node.kind == Paragraph {
        let text_dirty = font_dirty ||
          !(patch.text_color is Keep) ||
          !(patch.text_align is Keep) ||
          !(patch.line_height is Keep) ||
          !(patch.letter_spacing is Keep) ||
          !(patch.max_lines is Keep) ||
          !(patch.text_decoration is Keep) ||
          !(patch.text_transform is Keep) ||
          !(patch.text_shadows is Keep)
        if text_dirty {
          node.text_transform = visuals.text.text_transform
          node.text_shadows = visuals.text.text_shadows
          node.text_line_height = visuals.text.line_height
          node.text_letter_spacing = visuals.text.letter_spacing
          node.text_max_lines = visuals.text.max_lines
          node.text_decoration = visuals.text.text_decoration
          sync_label_text(node)
          if node.last_frame.w > 0.0 || node.last_frame.h > 0.0 {
            layout_text_child(node, node.last_frame.w, node.last_frame.h)
          }
        }
      } else if node.kind == TextField || node.kind == SearchField {
        if font_dirty ||
          !(patch.text_color is Keep) ||
          !(patch.placeholder_color is Keep) {
          node.placeholder_color = visuals.text.placeholder_color
          sync_field_placeholder(node)
        }
      }
    }
    System(_) => {
      if full {
        // Suppress conflicting outer box fills & borders so OS controls never get double bezels.
        target.set_background_rgba(0.0, 0.0, 0.0, 0.0)
        match node.field {
          Some(tf) if node.kind == TextField || node.kind == SearchField => {
            tf.set_bezeled(true)
            tf.set_draws_background(true)
            tf.set_background_color(None)
            tf
            .as_nsview()
            .set_focus_ring_type(@AppKit.NSFocusRingType::default())
          }
          _ => ()
        }
        node.corner_radius = 0.0
        node.corner_curve = Circular
        node.has_border = false
        node.clips_to_bounds = false
        node.shadows_spec = []
        node.outline_spec = None
        node.gradient_spec = None
        node.paint_spec = None
        node.has_backdrop_blur = false
        if node.text_line_height != 0.0 ||
          node.text_letter_spacing != 0.0 ||
          node.text_max_lines != 0 ||
          node.text_transform != 0 ||
          node.text_shadows.length() > 0 ||
          node.text_decoration != 0 {
          node.text_transform = 0
          node.text_shadows = []
          node.text_line_height = 0.0
          node.text_letter_spacing = 0.0
          node.text_max_lines = 0
          node.text_decoration = 0
          sync_label_text(node)
        }
        if node.placeholder_color is Some(_) {
          node.placeholder_color = None
          sync_field_placeholder(node)
        }
        clear_appkit_border_layers(node)
        clear_appkit_inset_shadow(node)
        clear_appkit_outline(node)
        clear_appkit_gradient(node)
        clear_appkit_paint(node)
        let sys_clips = node.kind == Image || node.kind == Scroll
        target.set_corner_radius(0.0, masks_to_bounds=sys_clips)
        match target.layer() {
          Some(layer) => {
            layer.set_masked_corners(all_ca_corners())
            apply_appkit_corner_curve(layer, Circular)
            layer.set_shadow_opacity(0.0)
            layer.set_shadow_path(None)
          }
          None => ()
        }
        target.set_clips_to_bounds(sys_clips)
        target.set_border_rgba(0.0, 0.0, 0.0, 0.0, width=0.0)
        match node.border_box {
          Some(bx) => {
            bx.as_nsview().remove_from_superview()
            node.border_box = None
          }
          None => ()
        }
        if node.kind == TextField &&
          (node.last_frame.w > 0.0 || node.last_frame.h > 0.0) {
          layout_text_child(node, node.last_frame.w, node.last_frame.h)
        }
      }
      if full || !(patch.system is Keep) {
        match visuals.system {
          Some(sys) => {
            let cs = map_ns_control_size(sys.control_size)
            let sys_font = self.resolve_cached_font(
              sys.font_size,
              sys.font_weight,
              sys.font_family,
              false,
            )
            match node.button {
              Some(btn) => {
                btn.as_nscontrol().set_control_size(cs)
                match sys.kind {
                  Button(bezel) if node.kind != Checkbox &&
                    node.kind != RowButton => {
                    btn.set_bezel_color(None)
                    match bezel {
                      Borderless => btn.set_bordered(false)
                      Glass => {
                        btn.set_bordered(true)
                        btn.set_bezel_style(@AppKit.NSBezelStyle::glass())
                      }
                      Capsule => {
                        btn.set_bordered(true)
                        btn.set_bezel_style(
                          @AppKit.NSBezelStyle::accessory_bar_action(),
                        )
                      }
                      Toolbar => {
                        btn.set_bordered(true)
                        btn.set_bezel_style(@AppKit.NSBezelStyle::toolbar())
                      }
                      AccentPush => {
                        btn.set_bordered(true)
                        btn.set_bezel_style(@AppKit.NSBezelStyle::push())
                        btn.set_bezel_color(
                          Some(@AppKit.NSColor::control_accent_color()),
                        )
                      }
                      DestructivePush => {
                        btn.set_bordered(true)
                        btn.set_bezel_style(@AppKit.NSBezelStyle::push())
                        btn.set_bezel_color(
                          Some(@AppKit.NSColor::system_red_color()),
                        )
                      }
                      Push => {
                        btn.set_bordered(true)
                        btn.set_bezel_style(@AppKit.NSBezelStyle::push())
                      }
                    }
                    match sys.tint_color {
                      Some(tc) => btn.set_bezel_color(Some(rgba_to_nscolor(tc)))
                      None => ()
                    }
                  }
                  _ => ()
                }
                btn.as_nscontrol().set_font(Some(sys_font))
                match sys.text_color {
                  Some(tc) =>
                    btn.set_content_tint_color(Some(rgba_to_nscolor(tc)))
                  None => btn.set_content_tint_color(None)
                }
              }
              None => ()
            }
            match node.switch_ {
              Some(sw) => sw.as_nscontrol().set_control_size(cs)
              None => ()
            }
            match node.segmented {
              Some(seg) => seg.as_nscontrol().set_control_size(cs)
              None => ()
            }
            match node.slider {
              Some(sl) => {
                sl.as_nscontrol().set_control_size(cs)
                match sys.tint_color {
                  Some(tc) => sl.set_track_fill_color(Some(rgba_to_nscolor(tc)))
                  None => sl.set_track_fill_color(None)
                }
              }
              None => ()
            }
            if appkit_node_is_label(node) {
              if sys.font_size > 0.0 {
                appkit_label_set_font(node, sys_font)
              }
              appkit_label_set_color(
                node,
                match sys.text_color {
                  Some(tc) => rgba_to_nscolor(tc)
                  None => @AppKit.NSColor::label_color()
                },
              )
              sync_label_text(node)
            }
            match node.field {
              Some(tf) if !appkit_node_is_label(node) => {
                if node.kind == SearchField || node.kind == TextField {
                  tf.as_nscontrol().set_control_size(cs)
                }
                if sys.font_size > 0.0 {
                  tf.as_nscontrol().set_font(Some(sys_font))
                }
                match sys.text_color {
                  Some(tc) => tf.set_text_color(Some(rgba_to_nscolor(tc)))
                  None =>
                    tf.set_text_color(Some(@AppKit.NSColor::label_color()))
                }
              }
              _ => ()
            }
          }
          None => ()
        }
      }
    }
  }
}
