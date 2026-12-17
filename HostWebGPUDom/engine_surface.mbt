///|
const WEBGPU_DOM_ENGINE_SURFACE_BASE : Int32 = 0x50000000

///|
/// Shared-device DOM `<canvas>` surface handle acquired by external GPU engines
/// (Three.js, Cocos2D, TypeGPU) onto `WebGpuDomHub`'s single page-wide device.
pub struct DomEngineSurfaceHandle {
  priv exec : @browser.WebGpuExecutor
  priv context : @gpu.GpuContext
  priv device : @gpu.GpuDevice
  priv canvas : @gpu.GpuCanvasContext
  priv element : @Dom.Element
  priv surface_id : Int32
  priv format : @gpu.TextureFormat
  priv mut px_w : UInt32
  priv mut px_h : UInt32
  priv mut released : Bool
}

///|
pub fn WebGpuDomHub::executor(self : WebGpuDomHub) -> @browser.WebGpuExecutor {
  self.exec
}

///|
pub fn WebGpuDomHub::device(self : WebGpuDomHub) -> @gpu.GpuDevice {
  self.device
}

///|
/// Acquire a configured WebGPU `GpuCanvasContext` on `WebGpuDomHub`'s shared
/// browser device for `DomCanvas(key)`.
///
/// The surface is configured with a non-sRGB format by default (the
/// WebGPU `getPreferredCanvasFormat()` contract): engines such as Cocos2D,
/// Three.js and TypeGPU write display-encoded (sRGB) values themselves, so
/// an sRGB swapchain would encode them twice and lift every dark tone.
/// Pass `preserve_srgb=true` only for an engine that outputs linear values
/// and relies on the hardware encode.
pub fn WebGpuDomHub::acquire_engine_surface(
  self : WebGpuDomHub,
  node_id : Int32,
  surface : @UiGpu.GpuNativeSurface,
  px_w : Int32,
  px_h : Int32,
  preserve_srgb~ : Bool = false,
) -> Result[DomEngineSurfaceHandle, String] {
  guard surface is DomCanvas(key) else {
    return Err("acquire_engine_surface: needs a DOM canvas surface")
  }
  if px_w <= 0 || px_h <= 0 {
    return Err("acquire_engine_surface: zero-size surface")
  }
  guard @HostDom.dom_canvas_element(key) is Some(el) else {
    return Err("acquire_engine_surface: canvas \{key} is gone")
  }
  let surface_id = WEBGPU_DOM_ENGINE_SURFACE_BASE + node_id
  let w_u = px_w.reinterpret_as_uint()
  let h_u = px_h.reinterpret_as_uint()
  try {
    let raw = hub_canvas_webgpu_context_js(el.as_any(), px_w, px_h)
    guard @jsgpu.GPUCanvasContext::cast(raw) is Some(ctx) else {
      raise @gpu.GpuError::GpuError(
        "canvas has no WebGPU context (bound to Canvas 2D?)",
      )
    }
    self.exec.register_surface_context(surface_id, ctx)
    let preferred = self.device.preferred_surface_format(surface_id)
    let format = if preserve_srgb {
      preferred
    } else {
      dom_hub_surface_format(preferred)
    }
    let canvas = self.device.get_canvas_context(
      surface_id,
      width=w_u,
      height=h_u,
      format~,
      usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
    )
    canvas.set_preserve_drawing_buffer(false)
    canvas.set_alpha_opaque(false)
    canvas.configure(
      width=w_u,
      height=h_u,
      format~,
      usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
    )
    Ok({
      exec: self.exec,
      context: self.context,
      device: self.device,
      canvas,
      element: el,
      surface_id,
      format,
      px_w: w_u,
      px_h: h_u,
      released: false,
    })
  } catch {
    e => Err("acquire_engine_surface failed: \{e.message()}")
  }
}

///|
pub fn DomEngineSurfaceHandle::device(
  self : DomEngineSurfaceHandle,
) -> @gpu.GpuDevice {
  self.device
}

///|
pub fn DomEngineSurfaceHandle::canvas_context(
  self : DomEngineSurfaceHandle,
) -> @gpu.GpuCanvasContext {
  self.canvas
}

///|
pub fn DomEngineSurfaceHandle::canvas_element(
  self : DomEngineSurfaceHandle,
) -> @Dom.Element {
  self.element
}

///|
pub fn DomEngineSurfaceHandle::format(
  self : DomEngineSurfaceHandle,
) -> @gpu.TextureFormat {
  self.format
}

///|
pub fn DomEngineSurfaceHandle::pixel_size(
  self : DomEngineSurfaceHandle,
) -> (UInt32, UInt32) {
  (self.px_w, self.px_h)
}

///|
pub fn DomEngineSurfaceHandle::resize(
  self : DomEngineSurfaceHandle,
  px_w : Int32,
  px_h : Int32,
) -> Result[Unit, String] {
  if self.released {
    return Err("dom engine surface already released")
  }
  if px_w <= 0 || px_h <= 0 {
    return Err("dom engine surface resize: zero-size surface")
  }
  let w_u = px_w.reinterpret_as_uint()
  let h_u = px_h.reinterpret_as_uint()
  try {
    hub_canvas_resize_js(self.element.as_any(), px_w, px_h)
    self.canvas.configure(
      width=w_u,
      height=h_u,
      format=self.format,
      usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
    )
    self.px_w = w_u
    self.px_h = h_u
    Ok(())
  } catch {
    e => Err("dom engine surface resize failed: \{e.message()}")
  }
}

///|
pub fn DomEngineSurfaceHandle::present(
  self : DomEngineSurfaceHandle,
) -> Result[Unit, String] {
  if self.released {
    return Err("dom engine surface already released")
  }
  self.context.present_frame()
  Ok(())
}

///|
pub fn DomEngineSurfaceHandle::release(self : DomEngineSurfaceHandle) -> Unit {
  if self.released {
    return
  }
  self.released = true
  self.canvas.unconfigure()
  self.exec.unregister_surface_context(self.surface_id)
}
