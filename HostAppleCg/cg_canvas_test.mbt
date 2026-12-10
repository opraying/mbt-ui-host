///|
test "HostAppleCg rasterizes HDB1 draw batches into premultiplied sRGB RGBA8 pixels" {
  let b = @UiCanvas.DrawBatchBuilder::new()
  b.fill_rect(0.0, 0.0, 32.0, 24.0, 1.0, 0.0, 0.0, a=1.0)
  b.fill_circle(16.0, 12.0, 5.0, 0.0, 1.0, 0.0, a=1.0)
  let bytes = b.to_bytes()
  match @HostAppleCg.render_hdb1_to_rgba(32, 24, bytes) {
    Some((ops, rgba)) => {
      assert_eq(ops, 4)
      assert_eq(rgba.length(), 32 * 24 * 4)
      // Corner pixel is red
      assert_true(rgba[0].to_int() > 200 && rgba[1].to_int() < 40)
      // Center pixel is green
      let center = (12 * 32 + 16) * 4
      assert_true(rgba[center + 1].to_int() > 200 && rgba[center].to_int() < 40)
    }
    None => fail("expected rasterized RGBA bytes")
  }
  match @HostAppleCg.render_hdb1_to_cg_image(32, 24, bytes) {
    Some((ops, cg)) => {
      assert_eq(ops, 4)
      cg.release()
    }
    None => fail("expected CGImage")
  }
}
