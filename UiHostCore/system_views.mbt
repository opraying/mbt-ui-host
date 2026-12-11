///|
/// Shared vocabulary for the OS-native "system extended views" emitted by
/// `opraying/ui-kit` `UiKitSystem` as `"ui:custom:<name>"` (`text_area`,
/// `radio`, `stepper`, `date_picker`, `color_well`, `glass_view`), plus the
/// pure wire helpers every backend (native mapping or portable fallback)
/// uses so app code sees one event shape everywhere. See
/// `docs/system-views.md` for the per-backend support matrix.

///|
/// Names of the 6 system extended views, in matrix order.
pub fn system_view_names() -> Array[String] {
  ["text_area", "radio", "stepper", "date_picker", "color_well", "glass_view"]
}

///|
/// Return `true` when `name` is one of `system_view_names()`.
pub fn is_system_view(name : String) -> Bool {
  match name {
    "text_area"
    | "radio"
    | "stepper"
    | "date_picker"
    | "color_well"
    | "glass_view" => true
    _ => false
  }
}

///|
/// Map the `date_picker` `dateModeCode` wire number to its `dateMode` name
/// (`1` = `"time"`, `2` = `"datetime"`, anything else = `"date"`).
pub fn date_mode_from_code(code : Double) -> String {
  if code == 1.0 {
    "time"
  } else if code == 2.0 {
    "datetime"
  } else {
    "date"
  }
}

///|
const MS_PER_DAY : Double = 86400000.0

///|
fn days_from_civil(y0 : Int64, m : Int64, d : Int64) -> Int64 {
  let y = if m <= 2L { y0 - 1L } else { y0 }
  let era = (if y >= 0L { y } else { y - 399L }) / 400L
  let yoe = y - era * 400L
  let mp = if m > 2L { m - 3L } else { m + 9L }
  let doy = (153L * mp + 2L) / 5L + d - 1L
  let doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
  era * 146097L + doe - 719468L
}

///|
fn civil_from_days(z0 : Int64) -> (Int64, Int64, Int64) {
  let z = z0 + 719468L
  let era = (if z >= 0L { z } else { z - 146096L }) / 146097L
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = doy - (153L * mp + 2L) / 5L + 1L
  let m = if mp < 10L { mp + 3L } else { mp - 9L }
  let y = yoe + era * 400L + (if m <= 2L { 1L } else { 0L })
  (y, m, d)
}

///|
fn pad_wire_num(v : Int64, width : Int32) -> String {
  let s = v.abs().to_string()
  let sb = StringBuilder()
  if v < 0L {
    sb.write_char('-')
  }
  for _ in s.length()..<width {
    sb.write_char('0')
  }
  sb.write_string(s)
  sb.to_string()
}

///|
/// Format an epoch-milliseconds `date_picker` value as the HTML input wire
/// value for `mode` (UTC): `"YYYY-MM-DD"` (`date`), `"HH:MM"` (`time`), or
/// `"YYYY-MM-DDTHH:MM"` (`datetime`).
pub fn format_date_wire(epoch_ms : Double, mode : String) -> String {
  let day = (epoch_ms / MS_PER_DAY).floor()
  let rem_min = ((epoch_ms - day * MS_PER_DAY) / 60000.0).floor().to_int64()
  let (y, m, d) = civil_from_days(day.to_int64())
  let date = "\{pad_wire_num(y, 4)}-\{pad_wire_num(m, 2)}-\{pad_wire_num(d, 2)}"
  let time = "\{pad_wire_num(rem_min / 60L, 2)}:\{pad_wire_num(rem_min % 60L, 2)}"
  match mode {
    "time" => time
    "datetime" => "\{date}T\{time}"
    _ => date
  }
}

///|
fn parse_wire_digits(cs : ArrayView[Char]) -> Int64? {
  if cs.is_empty() {
    return None
  }
  let mut v = 0L
  for c in cs {
    if c < '0' || c > '9' {
      return None
    }
    v = v * 10L + (c.to_int() - '0'.to_int()).to_int64()
  }
  Some(v)
}

///|
fn parse_wire_ymd(cs : ArrayView[Char]) -> Int64? {
  guard cs.length() == 10 && cs[4] == '-' && cs[7] == '-' else { return None }
  guard parse_wire_digits(cs[0:4]) is Some(y) &&
    parse_wire_digits(cs[5:7]) is Some(m) &&
    parse_wire_digits(cs[8:10]) is Some(d) else {
    return None
  }
  guard m >= 1L && m <= 12L && d >= 1L && d <= 31L else { return None }
  let days = days_from_civil(y, m, d)
  // Reject impossible dates (e.g. 2026-02-30) by round-tripping.
  guard civil_from_days(days) == (y, m, d) else { return None }
  Some(days)
}

///|
fn parse_wire_hm(cs : ArrayView[Char]) -> Int64? {
  // "HH:MM" with an optional ":SS" (seconds are accepted and dropped).
  guard (cs.length() == 5 || cs.length() == 8) && cs[2] == ':' else {
    return None
  }
  guard parse_wire_digits(cs[0:2]) is Some(h) &&
    parse_wire_digits(cs[3:5]) is Some(mi) else {
    return None
  }
  if cs.length() == 8 {
    guard cs[5] == ':' && parse_wire_digits(cs[6:8]) is Some(s) && s < 60L else {
      return None
    }
  }
  guard h < 24L && mi < 60L else { return None }
  Some(h * 60L + mi)
}

///|
/// Parse a `format_date_wire` value for `mode` back to epoch milliseconds
/// (UTC). `date` keeps `base_ms`'s time of day and `time` keeps its day,
/// matching `NSDatePicker` element masks. Returns `None` for invalid input
/// (bad shape, out-of-range fields, impossible dates such as `2026-02-30`).
/// `datetime` accepts a `'T'` or `' '` separator.
pub fn parse_date_wire(
  text : String,
  mode : String,
  base_ms~ : Double = 0.0,
) -> Double? {
  let cs = text.trim().to_owned().to_array()
  let base_day = (base_ms / MS_PER_DAY).floor()
  let base_tod = base_ms - base_day * MS_PER_DAY
  match mode {
    "time" =>
      parse_wire_hm(cs[:]).map(fn(min) {
        base_day * MS_PER_DAY + min.to_double() * 60000.0
      })
    "datetime" => {
      guard cs.length() >= 16 && (cs[10] == 'T' || cs[10] == ' ') else {
        return None
      }
      match (parse_wire_ymd(cs[0:10]), parse_wire_hm(cs[11:])) {
        (Some(days), Some(min)) =>
          Some(days.to_double() * MS_PER_DAY + min.to_double() * 60000.0)
        _ => None
      }
    }
    _ =>
      parse_wire_ymd(cs[:]).map(fn(days) {
        days.to_double() * MS_PER_DAY + base_tod
      })
  }
}

///|
fn is_hex_digit(c : Char) -> Bool {
  (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
}

///|
/// Normalize a user/wire hex color (`"#rgb"`, `"#rrggbb"`, `"#rrggbbaa"`,
/// with or without `'#'`) to the lowercase `"#rrggbb"` shape every
/// `color_well` emits in `ChangeStr` (AppKit's `NSColorWell` shape; alpha is
/// dropped). Returns `None` for anything else.
pub fn normalize_hex_color(raw : String) -> String? {
  let trimmed = raw.trim().to_owned()
  let body = match trimmed.strip_prefix("#") {
    Some(rest) => rest.to_owned()
    None => trimmed
  }
  let cs = body.to_array()
  guard cs.length() == 3 || cs.length() == 6 || cs.length() == 8 else {
    return None
  }
  for c in cs {
    if !is_hex_digit(c) {
      return None
    }
  }
  let sb = StringBuilder()
  sb.write_char('#')
  if cs.length() == 3 {
    for c in cs {
      sb.write_char(c)
      sb.write_char(c)
    }
  } else {
    for i in 0..<6 {
      sb.write_char(cs[i])
    }
  }
  Some(sb.to_string().to_lower())
}
