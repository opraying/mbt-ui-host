///|
/// Float `panel` next to its trigger: the wrap's own button when it shows one,
/// else the element right before the wrap (`[trigger, popover]`). Reads
/// `data-side` / `data-align` / `data-offset`, flips when the side has no room
/// and slides along the edge to stay in the viewport. Runs once per microtask,
/// after the panel's children are in.
extern "js" fn place_popover_panel_js(
  wrap : @JsRuntime.Any,
  panel : @JsRuntime.Any,
) -> Unit =
  #|(wrap, panel) => {
  #|  if (!panel || panel.__uinPlacing || typeof panel.getBoundingClientRect !== "function") return;
  #|  panel.__uinPlacing = true;
  #|  queueMicrotask(() => {
  #|    panel.__uinPlacing = false;
  #|    if (!panel.isConnected || panel.hasAttribute("hidden")) return;
  #|    const own = wrap.firstElementChild;
  #|    const trigger = own && own !== panel && own.offsetHeight > 0 ? own : wrap.previousElementSibling || wrap;
  #|    const t = trigger.getBoundingClientRect(), o = wrap.getBoundingClientRect();
  #|    if (panel.hasAttribute("data-grow-to-anchor")) panel.style.minWidth = t.width + "px";
  #|    const w = panel.offsetWidth, h = panel.offsetHeight, m = 8;
  #|    const raw = parseFloat(panel.getAttribute("data-offset"));
  #|    const gap = Number.isFinite(raw) ? raw : 4;
  #|    const align = panel.getAttribute("data-align") || "start";
  #|    const view = wrap.ownerDocument.documentElement, vw = view.clientWidth, vh = view.clientHeight;
  #|    const room = { bottom: vh - t.bottom, top: t.top, right: vw - t.right, left: t.left };
  #|    const flip = { bottom: "top", top: "bottom", right: "left", left: "right" };
  #|    let side = panel.getAttribute("data-side");
  #|    if (!(side in flip)) side = "bottom";
  #|    const across = side === "left" || side === "right";
  #|    const need = (across ? w : h) + gap + m;
  #|    if (room[side] < need && room[flip[side]] > room[side]) side = flip[side];
  #|    const along = (a, b, size) => align === "center" ? (a + b - size) / 2 : align === "end" ? b - size : a;
  #|    const keep = (v, size, max) => Math.max(m, Math.min(v, max - size - m));
  #|    const x = across ? (side === "left" ? t.left - w - gap : t.right + gap) : keep(along(t.left, t.right, w), w, vw);
  #|    const y = across ? keep(along(t.top, t.bottom, h), h, vh) : side === "top" ? t.top - h - gap : t.bottom + gap;
  #|    panel.style.left = (x - o.left) + "px";
  #|    panel.style.top = (y - o.top) + "px";
  #|  });
  #|}
