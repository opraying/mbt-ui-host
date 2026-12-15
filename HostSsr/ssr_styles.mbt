///|
/// Portable base theme stylesheet (`@layer uin-base`) mirroring `HostDom/styles.mbt`
/// for isomorphic Server-Side Rendering (`native + js`, zero JS/FFI dependencies).
const SSR_BASE_CSS_HEAD : String =
  #|:root {
  #|  --uin-font-sans: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Inter", "Segoe UI", Roboto, sans-serif;
  #|  --uin-font-mono: ui-monospace, "SF Mono", Menlo, Consolas, monospace;
  #|  --uin-bg-window: #f5f5f7;
  #|  --uin-bg-sidebar: rgba(242, 242, 247, 0.88);
  #|  --uin-bg-toolbar: rgba(255, 255, 255, 0.82);
  #|  --uin-bg-card: #ffffff;
  #|  --uin-bg-subtle: rgba(0, 0, 0, 0.04);
  #|  --uin-bg-selected: rgba(0, 122, 255, 0.14);
  #|  --uin-bg-banner: rgba(0, 122, 255, 0.10);
  #|  --uin-bg-popover: #ffffff;
  #|  --uin-fg-primary: #1d1d1f;
  #|  --uin-fg-secondary: #6e6e73;
  #|  --uin-fg-tertiary: #8e8e93;
  #|  --uin-accent: #007aff;
  #|  --uin-blue: #007aff;
  #|  --uin-green: #28a745;
  #|  --uin-orange: #ff9500;
  #|  --uin-teal: #30b0c7;
  #|  --uin-purple: #af52de;
  #|  --uin-pink: #ff2d55;
  #|  --uin-danger: #ff3b30;
  #|  --uin-border: rgba(0, 0, 0, 0.12);
  #|  --uin-control-bg: #ffffff;
  #|  --uin-control-hover: rgba(0, 0, 0, 0.05);
  #|  --uin-shadow-card: 0 1px 2px rgba(0, 0, 0, 0.06);
  #|  --uin-shadow-popover: 0 10px 30px rgba(0, 0, 0, 0.16), 0 1px 4px rgba(0, 0, 0, 0.08);
  #|}

///|
const SSR_DARK_THEME_VARS : String =
  #|  --uin-bg-window: #1c1c1e;
  #|  --uin-bg-sidebar: rgba(36, 36, 38, 0.92);
  #|  --uin-bg-toolbar: rgba(44, 44, 46, 0.86);
  #|  --uin-bg-card: #2c2c2e;
  #|  --uin-bg-subtle: rgba(255, 255, 255, 0.06);
  #|  --uin-bg-selected: rgba(10, 132, 255, 0.24);
  #|  --uin-bg-banner: rgba(10, 132, 255, 0.18);
  #|  --uin-bg-popover: #2c2c2e;
  #|  --uin-fg-primary: #f5f5f7;
  #|  --uin-fg-secondary: #aeaeb2;
  #|  --uin-fg-tertiary: #8e8e93;
  #|  --uin-accent: #0a84ff;
  #|  --uin-blue: #0a84ff;
  #|  --uin-green: #30d158;
  #|  --uin-orange: #ff9f0a;
  #|  --uin-teal: #40c8e0;
  #|  --uin-purple: #bf5af2;
  #|  --uin-pink: #ff375f;
  #|  --uin-danger: #ff453a;
  #|  --uin-border: rgba(255, 255, 255, 0.14);
  #|  --uin-control-bg: #3a3a3c;
  #|  --uin-control-hover: rgba(255, 255, 255, 0.08);
  #|  --uin-shadow-card: 0 1px 3px rgba(0, 0, 0, 0.35);
  #|  --uin-shadow-popover: 0 12px 32px rgba(0, 0, 0, 0.50), 0 1px 4px rgba(0, 0, 0, 0.30);

///|
const SSR_BASE_CSS_BODY : String =
  #|html, body { font-family: var(--font-sans, var(--uin-font-sans)); -webkit-font-smoothing: antialiased; -moz-osx-font-smoothing: grayscale; text-rendering: optimizeLegibility; box-sizing: border-box; }
  #|*, *::before, *::after { box-sizing: border-box; }
  #|.uin-root { font-family: var(--font-sans, var(--uin-font-sans)); font-size: 13px; line-height: 1.4; -webkit-font-smoothing: antialiased; -moz-osx-font-smoothing: grayscale; text-rendering: optimizeLegibility; color: var(--uin-fg-primary); background: var(--uin-bg-window); box-sizing: border-box; display: flex; flex-direction: column; }
  #|.uin-root *, .uin-root *::before, .uin-root *::after { box-sizing: border-box; }
  #|.uin-vstack { display: flex; flex-direction: column; min-width: 0; min-height: 0; }
  #|.uin-hstack { display: flex; flex-direction: row; align-items: center; min-width: 0; min-height: 0; }
  #|p.uin-hstack { display: block; margin: 0; white-space: pre-wrap; word-break: break-word; }
  #|.uin-zstack { position: relative; display: grid; min-width: 0; min-height: 0; }
  #|.uin-zstack > * { grid-area: 1 / 1; }
  #|.uin-grid { display: grid; min-width: 0; min-height: 0; }
  #|.uin-scroll { display: flex; flex-direction: column; overflow-y: auto; overflow-x: hidden; min-width: 0; min-height: 0; }
  #|.uin-scroll-horizontal { flex-direction: row; overflow-x: auto; overflow-y: hidden; }
  #|.uin-spacer { flex: 1 1 auto; pointer-events: none; }
  #|.uin-divider { border: 0; margin: 0; align-self: stretch; background: var(--uin-border); height: 1px; width: auto; flex-shrink: 0; }
  #|.uin-divider-vertical { width: 1px; height: auto; }
  #|.uin-label { display: inline-block; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; flex-shrink: 0; }
  #|.uin-paragraph { margin: 0; white-space: pre-wrap; word-break: break-word; flex-shrink: 0; }
  #|.uin-link { color: var(--uin-accent); text-decoration: none; cursor: pointer; display: inline-flex; flex-direction: row; align-items: center; }
  #|.uin-link:hover { text-decoration: underline; }
  #|.uin-heading { margin: 0; font-weight: 700; line-height: 1.25; color: var(--uin-fg-primary); }
  #|.uin-h1 { font-size: 2rem; }
  #|.uin-h2 { font-size: 1.5rem; }
  #|.uin-h3 { font-size: 1.25rem; }
  #|.uin-h4 { font-size: 1.125rem; }
  #|.uin-h5 { font-size: 1rem; }
  #|.uin-h6 { font-size: 0.875rem; }
  #|.uin-form { display: flex; flex-direction: column; min-width: 0; min-height: 0; margin: 0; }
  #|.uin-button { display: inline-flex; align-items: center; justify-content: center; gap: 6px; padding: 5px 12px; border-radius: 7px; border: 1px solid var(--uin-border); background: var(--uin-control-bg); color: var(--uin-fg-primary); font: inherit; font-weight: 500; cursor: pointer; }
  #|.uin-row-button { display: flex; flex-direction: row; align-items: center; width: 100%; border: 0; background: transparent; color: inherit; font: inherit; text-align: left; padding: 6px 8px; border-radius: 7px; cursor: pointer; }
  #|.uin-hstack > .uin-row-button, .flex-row > .uin-row-button, .flex-row-reverse > .uin-row-button, .uin-grid > .uin-row-button, .grid > .uin-row-button { width: auto; }
  #|.uin-input { font: inherit; color: var(--uin-fg-primary); background: var(--uin-control-bg); border: 1px solid var(--uin-border); border-radius: 7px; padding: 5px 10px; min-width: 0; outline: none; }
  #|.uin-text-area { width: 240px; height: 96px; min-height: 60px; resize: vertical; line-height: 1.4; }
  #|.uin-popover-panel[hidden], .uin-menu-popup[hidden] { display: none; }

///|
/// Base `@layer uin-base` CSS stylesheet string matching `HostDom/styles.mbt`.
pub fn ssr_base_theme_css() -> String {
  SSR_BASE_CSS_HEAD +
  "\n@media (prefers-color-scheme: dark) {\n  :root:not([data-uin-theme=\"light\"]):not([data-theme=\"light\"]) {\n" +
  SSR_DARK_THEME_VARS +
  "\n  }\n}\n[data-uin-theme=\"dark\"], .dark {\n" +
  SSR_DARK_THEME_VARS +
  "\n}\n@layer uin-base {\n" +
  SSR_BASE_CSS_BODY +
  "\n}\n"
}

///|
fn ssr_surface_class(tok : @UiHostCore.SurfaceToken) -> String? {
  match tok {
    None => Option::None
    Window => Some("uin-surface-window")
    Sidebar => Some("uin-surface-sidebar")
    Toolbar => Some("uin-surface-toolbar")
    Card => Some("uin-surface-card")
    SubtleCard => Some("uin-surface-subtle-card")
    SelectedRow => Some("uin-surface-selected-row")
    Banner => Some("uin-surface-banner")
    Popover => Some("uin-surface-popover")
  }
}

///|
fn ssr_role_class(role : @UiHostCore.TextRole) -> String {
  match role {
    HeroTitle => "uin-role-hero-title"
    Title => "uin-role-title"
    SectionHeader => "uin-role-section-header"
    Body => "uin-role-body"
    Caption => "uin-role-caption"
    Mono => "uin-role-mono"
  }
}

///|
fn ssr_color_class(c : @UiHostCore.ColorToken) -> String {
  match c {
    Primary => "uin-color-primary"
    Secondary => "uin-color-secondary"
    Tertiary => "uin-color-tertiary"
    Accent => "uin-color-accent"
    Blue => "uin-color-blue"
    Green => "uin-color-green"
    Orange => "uin-color-orange"
    Teal => "uin-color-teal"
    Purple => "uin-color-purple"
    Pink => "uin-color-pink"
    Danger => "uin-color-danger"
  }
}

///|
fn ssr_variant_class(variant : String) -> String? {
  match variant {
    "accent" | "primary" | "suggested" => Some("uin-button-accent")
    "danger" | "destructive" => Some("uin-button-danger")
    "plain" | "ghost" | "flat" | "borderless" => Some("uin-button-plain")
    _ => Option::None
  }
}

///|
fn ssr_font_weight_css(w : @UiHostCore.FontWeight) -> String {
  match w {
    Regular => "400"
    Medium => "500"
    Semibold => "600"
    Bold => "700"
  }
}

///|
fn ssr_align_css(a : @UiHostCore.Align) -> String {
  match a {
    Start => "flex-start"
    Center => "center"
    End => "flex-end"
    Stretch => "stretch"
  }
}

///|
fn ssr_justify_css(j : @UiHostCore.Justify) -> String {
  match j {
    Start => "flex-start"
    Center => "center"
    End => "flex-end"
    SpaceBetween => "space-between"
    SpaceAround => "space-around"
    SpaceEvenly => "space-evenly"
  }
}

///|
fn ssr_px(v : Double) -> String {
  "\{v}px"
}
