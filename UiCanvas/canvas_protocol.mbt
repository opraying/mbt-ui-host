///|
/// Shared UIHost 2D Canvas extensibility protocol identifiers & JSON builders.

///|
pub const CANVAS_VIEW_NAME : String = "canvas"

///|
pub const CANVAS_OP_PREFIX : String = "canvas:"

///|
/// Compute the effective point size `(width, height)` for a canvas view.
/// Layout bounds take precedence once resolved; explicit `width`/`height`
/// props act as a fallback before or without layout.
pub fn canvas_effective_size(
  layout_w : Double,
  layout_h : Double,
  prop_w : Double,
  prop_h : Double,
) -> (Double, Double) {
  let w = if layout_w > 0.0 { layout_w } else { prop_w }
  let h = if layout_h > 0.0 { layout_h } else { prop_h }
  (if w > 0.0 { w } else { 0.0 }, if h > 0.0 { h } else { 0.0 })
}

///|
/// `(width, height)` in points from a canvas `"stats"` JSON
/// (`canvas_stats_json`): the size the host draws the view at. Every host
/// reports it, including hosts whose views have no UiHost layout frame
/// (the browser lays out DOM canvases), so callers that build a batch for
/// the view's size ask `stats` when `last_frame` is missing. `None` when
/// the JSON has no positive `width` / `height`.
pub fn canvas_stats_size(json : String) -> (Double, Double)? {
  let parsed = @json.parse(json) catch { _ => return None }
  guard parsed is Object(obj) else { return None }
  match (obj.get("width"), obj.get("height")) {
    (Some(Number(w, ..)), Some(Number(h, ..))) if w > 0.0 && h > 0.0 =>
      Some((w, h))
    _ => None
  }
}

///|
/// Format JSON stats returned by the canvas `"stats"` node command.
pub fn canvas_stats_json(
  backend : String,
  width : Double,
  height : Double,
  scale : Double,
  ops : Int32,
  renders : Int32,
) -> String {
  "{\"backend\":\"\{backend}\",\"width\":\{width},\"height\":\{height},\"scale\":\{scale},\"ops\":\{ops},\"renders\":\{renders}}"
}

///|
/// Format JSON metadata returned by the session-level `"canvas:info"` op.
pub fn canvas_info_json(backend : String, nodes : Int32) -> String {
  "{\"backend\":\"\{backend}\",\"view\":\"\{CANVAS_VIEW_NAME}\",\"nodes\":\{nodes}}"
}
