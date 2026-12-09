///|
/// CSS `box-shadow` compositor for AppKit.
///
/// `CALayer` natively renders a single drop shadow that also shows through translucent
/// fills. CSS stacks any number of outer + inset layers (Tailwind `shadow-*` utilities
/// are two layers, `ring-*` is a zero-blur spread layer, design-system elevation
/// tokens mix all three) and never paints an outer shadow underneath its own box.
/// Every `BoxShadowSpec` therefore gets its own sublayer:
///
/// - outer layers live in a host masked to *outside* the border box (z = -3);
/// - inset layers live in a host clipped to the rounded border box (z = -1),
///   above the background / gradient and below child views.

///|
fn shadow_extent(s : @TailwindTokens.BoxShadowSpec) -> Double {
  s.dx.abs() + s.dy.abs() + s.blur * 2.0 + s.spread.abs()
}

///|
fn rounded_rect_cg_path(
  x : Double,
  y : Double,
  w : Double,
  h : Double,
  radius : Double,
) -> @Objc2Runtime.CFRetained[@CoreGraphics.CGPath]? {
  if w <= 0.0 || h <= 0.0 {
    return None
  }
  let r = clamp_appkit_corner_radius(radius, w, h)
  @CoreGraphics.cg_path_with_rounded_rect(
    @CoreFoundation.CGRect::new(x, y, w, h),
    r,
    r,
  )
}

///|
/// Even-odd "frame" path: `outer` rectangle with a rounded-rect hole.
fn knockout_cg_path(
  outer : @CoreFoundation.CGRect,
  hx : Double,
  hy : Double,
  hw : Double,
  hh : Double,
  radius : Double,
) -> @Objc2Runtime.CFRetained[@CoreGraphics.CGPath]? {
  guard @CoreGraphics.cg_path_mutable() is Some(mp) else { return None }
  mp.with_raw(fn(raw) {
    @CoreGraphics.cg_path_add_rect(Some(raw), None, outer)
    if hw > 0.0 && hh > 0.0 {
      let r = clamp_appkit_corner_radius(radius, hw, hh)
      @CoreGraphics.cg_path_add_rounded_rect(
        Some(raw),
        None,
        @CoreFoundation.CGRect::new(hx, hy, hw, hh),
        r,
        r,
      )
    }
  })
  Some(mp.cast_unchecked())
}

///|
fn remove_all_sublayers(host : @QuartzCore.CALayer) -> Unit {
  match host.sublayers() {
    Some(subs) => {
      let arr = subs.to_array()
      for l in arr {
        l.remove_from_superlayer()
      }
    }
    None => ()
  }
}

///|
fn ensure_shadow_host(
  parent : @QuartzCore.CALayer,
  existing : @QuartzCore.CALayer?,
  z : Double,
) -> @QuartzCore.CALayer {
  match existing {
    Some(l) => {
      if l.superlayer() != Some(parent) {
        parent.add_sublayer(l)
      }
      remove_all_sublayers(l)
      l
    }
    None => {
      let l = @QuartzCore.CALayer::layer()
      l.set_z_position(z)
      parent.add_sublayer(l)
      l
    }
  }
}

///|
fn sync_appkit_shadows(node : AppKitNode) -> Unit {
  if node.kind == Spacer {
    return
  }
  let mut has_outer = false
  let mut has_inset = false
  for s in node.shadows_spec {
    if s.is_visible() {
      if s.inset {
        has_inset = true
      } else {
        has_outer = true
      }
    }
  }
  if !has_outer &&
    !has_inset &&
    node.inset_shadow_layer is None &&
    node.outer_shadow_layer is None {
    return
  }
  let target = surface_target_view(node)
  let (fw, fh) = node_layout_size(node)
  guard target.ensure_layer() is Some(layer) else {
    clear_appkit_inset_shadow(node)
    return
  }
  if fw <= 0.0 || fh <= 0.0 || (!has_outer && !has_inset) {
    @QuartzCore.CATransaction::without_actions(fn() {
      clear_appkit_inset_shadow(node)
    })
    return
  }
  let eff_rad = clamp_appkit_corner_radius(node.corner_radius, fw, fh)
  // Sublayers share the view's coordinate system: y grows downwards when flipped.
  let y_sign = if target.is_flipped() { 1.0 } else { -1.0 }
  @QuartzCore.CATransaction::without_actions(fn() {
    // The layer's own single native shadow is no longer used.
    layer.set_shadow_opacity(0.0)
    layer.set_shadow_path(None)
    if has_outer {
      // `overflow-hidden` (masksToBounds) would clip the node's own outer shadow
      // together with its children. CSS clips only the content, so a clipping node
      // parks its shadow host in the parent's layer, right behind itself.
      let (host_parent, ox, oy, host_z, y_sign) = match target.superview() {
        Some(sv) if node_should_clip_bounds(node) =>
          match sv.ensure_layer() {
            Some(pl) => {
              let fr = target.frame()
              (
                pl,
                fr.origin.x,
                fr.origin.y,
                -0.25,
                if sv.is_flipped() {
                  1.0
                } else {
                  -1.0
                },
              )
            }
            None => (layer, 0.0, 0.0, -3.0, y_sign)
          }
        _ => (layer, 0.0, 0.0, -3.0, y_sign)
      }
      let host = ensure_shadow_host(
        host_parent,
        node.outer_shadow_layer,
        host_z,
      )
      node.outer_shadow_layer = Some(host)
      host.set_z_position(host_z)
      host.set_hidden(target.is_hidden())
      host.set_frame_rect(ox, oy, fw, fh)
      let mut margin = 8.0
      for s in node.shadows_spec {
        if !s.inset && s.is_visible() {
          margin = margin.max(shadow_extent(s) + 8.0)
        }
      }
      let mask = @QuartzCore.CAShapeLayer::layer()
      mask.as_calayer().set_frame_rect(0.0, 0.0, fw, fh)
      mask.set_fill_rule(
        @QuartzCore.k_ca_fill_rule_even_odd().unwrap_or("even-odd"),
      )
      match
        knockout_cg_path(
          @CoreFoundation.CGRect::new(
            -margin,
            -margin,
            fw + margin * 2.0,
            fh + margin * 2.0,
          ),
          0.0,
          0.0,
          fw,
          fh,
          eff_rad,
        ) {
        Some(p) => p.with_raw(fn(raw) { mask.set_path(Some(raw)) })
        None => ()
      }
      host.set_mask(Some(mask.as_calayer()))
      // CSS paints the first listed shadow on top: add in reverse order.
      let n = node.shadows_spec.length()
      for i in 0..<n {
        let s = node.shadows_spec[n - 1 - i]
        if s.inset || !s.is_visible() {
          continue
        }
        let sw = fw + s.spread * 2.0
        let sh = fh + s.spread * 2.0
        let sr = if eff_rad > 0.0 { (eff_rad + s.spread).max(0.0) } else { 0.0 }
        guard rounded_rect_cg_path(-s.spread, -s.spread, sw, sh, sr)
          is Some(path) else {
          continue
        }
        let c = @TailwindTokens.RgbaColor::from_u32(s.color)
        if s.blur <= 0.0 {
          // Zero-blur layers (`ring-*`, hard offset "sticker" shadows) are plain
          // fills: crisp edges instead of CoreAnimation's always-soft shadow pass.
          guard rounded_rect_cg_path(
              s.dx - s.spread,
              s.dy * y_sign - s.spread,
              sw,
              sh,
              sr,
            )
            is Some(solid) else {
            continue
          }
          let fl = @QuartzCore.CAShapeLayer::layer()
          fl.as_calayer().set_frame_rect(0.0, 0.0, fw, fh)
          solid.with_raw(fn(raw) { fl.set_path(Some(raw)) })
          match
            @CoreGraphics.cg_color_srgb(
              c.r().to_double() / 255.0,
              c.g().to_double() / 255.0,
              c.b().to_double() / 255.0,
              c.a().to_double() / 255.0,
            ) {
            Some(col) => col.with_raw(fn(raw) { fl.set_fill_color(Some(raw)) })
            None => ()
          }
          host.add_sublayer(fl.as_calayer())
          continue
        }
        let sl = @QuartzCore.CALayer::layer()
        sl.set_frame_rect(0.0, 0.0, fw, fh)
        sl.set_shadow(
          r=c.r().to_double() / 255.0,
          g=c.g().to_double() / 255.0,
          b=c.b().to_double() / 255.0,
          a=1.0,
          opacity=c.a().to_double() / 255.0,
          offset_x=s.dx,
          offset_y=s.dy * y_sign,
          radius=(s.blur * 0.5).max(0.0),
        )
        path.with_raw(fn(raw) { sl.set_shadow_path(Some(raw)) })
        host.add_sublayer(sl)
      }
    } else {
      match node.outer_shadow_layer {
        Some(l) => {
          l.remove_from_superlayer()
          node.outer_shadow_layer = None
        }
        None => ()
      }
    }
    if has_inset {
      let host = ensure_shadow_host(layer, node.inset_shadow_layer, -1.0)
      node.inset_shadow_layer = Some(host)
      host.set_frame_rect(0.0, 0.0, fw, fh)
      host.set_corner_radius(eff_rad)
      host.set_masks_to_bounds(true)
      apply_appkit_corner_curve(host, node.corner_curve)
      let n = node.shadows_spec.length()
      for i in 0..<n {
        let s = node.shadows_spec[n - 1 - i]
        if !s.inset || !s.is_visible() {
          continue
        }
        // The shadow-casting frame is parked off-layer (shifted left by `park`) so only
        // its shadow, offset back by `park`, is visible inside the clipped host.
        let ext = shadow_extent(s) + 8.0
        let park = fw + ext * 2.0 + 16.0
        let hw = fw - s.spread * 2.0
        let hh = fh - s.spread * 2.0
        let hr = (eff_rad - s.spread).max(0.0)
        guard knockout_cg_path(
            @CoreFoundation.CGRect::new(
              -ext - park,
              -ext,
              fw + ext * 2.0,
              fh + ext * 2.0,
            ),
            s.spread - park,
            s.spread,
            hw,
            hh,
            hr,
          )
          is Some(path) else {
          continue
        }
        let c = @TailwindTokens.RgbaColor::from_u32(s.color)
        let sl = @QuartzCore.CAShapeLayer::layer()
        sl.as_calayer().set_frame_rect(0.0, 0.0, fw, fh)
        sl.set_fill_rule(
          @QuartzCore.k_ca_fill_rule_even_odd().unwrap_or("even-odd"),
        )
        path.with_raw(fn(raw) { sl.set_path(Some(raw)) })
        sl
        .as_calayer()
        .set_shadow(
          r=c.r().to_double() / 255.0,
          g=c.g().to_double() / 255.0,
          b=c.b().to_double() / 255.0,
          a=1.0,
          opacity=c.a().to_double() / 255.0,
          offset_x=s.dx + park,
          offset_y=s.dy * y_sign,
          radius=(s.blur * 0.5).max(0.0),
        )
        host.add_sublayer(sl.as_calayer())
      }
    } else {
      match node.inset_shadow_layer {
        Some(l) => {
          l.remove_from_superlayer()
          node.inset_shadow_layer = None
        }
        None => ()
      }
    }
  })
}
