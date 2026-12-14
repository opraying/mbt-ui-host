///|
test "HDB1 DrawBatchBuilder encodes and decodes all 19 opcodes round-trip" {
  let b = @UiCanvas.DrawBatchBuilder::new()
  b.save()
  b.translate(10.0, 20.0)
  b.scale(1.5, 2.0)
  b.rotate(0.5)
  b.set_alpha(0.75)
  b.clip_rect(0.0, 0.0, 120.0, 80.0)
  b.clip_round_rect(2.0, 4.0, 100.0, 60.0, 8.0, 8.0)
  b.clear_rect(1.0, 2.0, 10.0, 12.0)
  b.fill_rect(4.0, 6.0, 40.0, 24.0, 1.0, 0.25, 0.5, a=0.8)
  b.stroke_rect(8.0, 10.0, 30.0, 20.0, 2.0, 0.1, 0.2, 0.3, a=0.9)
  b.fill_round_rect(12.0, 14.0, 28.0, 18.0, 4.0, 5.0, 0.5, 0.6, 0.7)
  b.stroke_round_rect(
    16.0,
    18.0,
    26.0,
    16.0,
    3.0,
    3.0,
    1.5,
    0.9,
    0.8,
    0.7,
    a=0.6,
  )
  b.draw_line(1.0, 2.0, 50.0, 60.0, 3.0, 0.2, 0.8, 0.4)
  b.fill_circle(40.0, 40.0, 12.0, 0.0, 1.0, 0.0)
  b.stroke_circle(40.0, 40.0, 14.0, 2.0, 1.0, 0.0, 1.0)
  b.draw_arc(
    60.0,
    40.0,
    10.0,
    0.0,
    3.14,
    2.0,
    0.3,
    0.4,
    0.9,
    stroke=true,
    counterclockwise=true,
  )
  b.draw_text(
    "Hello 汉字",
    12.0,
    32.0,
    16.0,
    1.0,
    1.0,
    1.0,
    a=1.0,
    font_weight=700,
  )
  let px = Bytes::makei(16, fn(i) { if i % 4 == 3 { b'\xFF' } else { b'\x80' } })
  assert_true(
    b.draw_bitmap_rgba(
      4.0,
      4.0,
      2.0,
      2.0,
      2,
      2,
      px,
      alpha=0.5,
      premultiplied=false,
    ),
  )
  b.restore()

  assert_eq(b.len(), 19)
  let wire = b.to_bytes()
  assert_true(@UiCanvas.draw_batch_is_hdb1(wire))

  let decoded = match @UiCanvas.draw_batch_decode(wire) {
    Some(xs) => xs
    None => fail("expected valid HDB1 decode")
  }
  assert_eq(decoded.length(), 19)
  assert_eq(decoded[0], @UiCanvas.DrawBatchCmd::Save)
  assert_eq(decoded[18], @UiCanvas.DrawBatchCmd::Restore)
  match decoded[16] {
    DrawText(text, _, _, _, weight, _, _, _, _, _) => {
      assert_eq(text, "Hello 汉字")
      assert_eq(weight, 700)
    }
    _ => fail("expected DrawText at index 16")
  }
  match decoded[17] {
    DrawBitmapRgba(_, _, _, _, iw, ih, data, _, premul) => {
      assert_eq(iw, 2)
      assert_eq(ih, 2)
      assert_eq(data.length(), 16)
      assert_eq(premul, false)
    }
    _ => fail("expected DrawBitmapRgba at index 17")
  }

  // Truncation & invalid opcode rejection
  let truncated = Bytes::makei(wire.length() - 3, fn(i) { wire[i] })
  assert_eq(@UiCanvas.draw_batch_decode(truncated), None)
  assert_eq(@UiCanvas.draw_batch_decode(b"BAD!1234"), None)
}
