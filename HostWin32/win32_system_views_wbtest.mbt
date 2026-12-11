///|
test "Win32 system views: pure prop mapping helpers (host-safe)" {
  assert_eq(win32_password_char(true), 0x25CFUL)
  assert_eq(win32_password_char(false), 0UL)
  assert_eq(win32_date_format("date"), "yyyy'-'MM'-'dd")
  assert_eq(win32_date_format("time"), "HH':'mm")
  assert_eq(win32_date_format("datetime"), "yyyy'-'MM'-'dd HH':'mm")
  // 2026-03-05T14:07Z -> wYear, wMonth, wDayOfWeek (ignored), wDay, ...
  assert_eq(win32_systemtime_words(1772719620000.0), [
    2026, 3, 0, 5, 14, 7, 0, 0,
  ])
  // COLORREF is 0x00bbggrr.
  assert_eq(win32_colorref_to_hex(0x00FF840AU), "#0a84ff")
  assert_eq(win32_hex_to_colorref("#0A84FF"), Some(0x00FF840AU))
  assert_eq(win32_hex_to_colorref("bogus"), None)
  assert_eq(win32_color_caption("#0a84ff"), "\u{25A0} #0a84ff")
}
