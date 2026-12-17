///|
/// Shared-device surface handle acquired by external GPU engines (Three.js,
/// Cocos2D, TypeGPU) onto `WebGpuCanvasHub`'s single process-wide WebGPU device.
pub struct EngineSurfaceHandle {
  priv hub : WebGpuCanvasHub
  priv rt : @native.WgpuRuntime
  priv device : @gpu.GpuDevice
  priv mut canvas : @gpu.GpuCanvasContext
  priv surface_id : Int32
  priv node_id : Int32
  priv mut surface : @UiGpu.GpuNativeSurface
  priv mut format : @gpu.TextureFormat
  priv mut usage : UInt32
  priv mut px_w : UInt32
  priv mut px_h : UInt32
  priv mut released : Bool
}

///|
/// Ensure the hub's shared WebGPU device exists and return it.
pub fn WebGpuCanvasHub::device(
  self : WebGpuCanvasHub,
) -> Result[@gpu.GpuDevice, String] {
  match self.ensure_device() {
    Ok((_, dev)) => Ok(dev)
    Err(e) => Err(e)
  }
}

///|
fn WebGpuCanvasHub::bind_engine_surface(
  self : WebGpuCanvasHub,
  surface_id : Int32,
  node_id : Int32,
  surface : @UiGpu.GpuNativeSurface,
  px_w : Int32,
  px_h : Int32,
) -> Unit {
  match self.shared {
    Some(shared) =>
      (shared.bind)(surface_id, surface_source(surface), px_w, px_h, fn(
        w,
        h,
        rgba,
      ) {
        ignore(@UiGpu.deliver_gpu_readback(node_id, w, h, rgba))
      })
    None => {
      self.surfaces.sources[surface_id] = surface_source(surface)
      self.surfaces.sizes[surface_id] = (px_w, px_h)
    }
  }
}

///|
/// Acquire a configured `GpuCanvasContext` on `WebGpuCanvasHub`'s shared device
/// for an external GPU engine, using an isolated surface id namespace so it
/// never collides with HDB1 `present` slots.
///
/// The surface is configured with a non-sRGB format by default (the
/// WebGPU `getPreferredCanvasFormat()` contract): engines such as Cocos2D,
/// Three.js and TypeGPU write display-encoded (sRGB) values themselves, so
/// an sRGB swapchain would encode them twice and lift every dark tone.
/// Pass `preserve_srgb=true` only for an engine that outputs linear values
/// and relies on the hardware encode.
pub fn WebGpuCanvasHub::acquire_engine_surface(
  self : WebGpuCanvasHub,
  node_id : Int32,
  surface : @UiGpu.GpuNativeSurface,
  px_w : Int32,
  px_h : Int32,
  preserve_srgb~ : Bool = false,
) -> Result[EngineSurfaceHandle, String] {
  if px_w <= 0 || px_h <= 0 {
    return Err("acquire_engine_surface: zero-size surface")
  }
  let (rt, device) = match self.ensure_device() {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let surface_id = WEBGPU_ENGINE_SURFACE_BASE + node_id
  self.bind_engine_surface(surface_id, node_id, surface, px_w, px_h)
  let usage = if surface is Readback {
    @gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC
  } else {
    @gpu.TEXTURE_USAGE_RENDER_ATTACHMENT
  }
  let w_u = px_w.reinterpret_as_uint()
  let h_u = px_h.reinterpret_as_uint()
  try {
    let preferred = device.preferred_surface_format(surface_id)
    let format = if preserve_srgb {
      preferred
    } else {
      hub_surface_format(preferred)
    }
    let canvas = device.get_canvas_context(
      surface_id,
      width=w_u,
      height=h_u,
      format~,
      usage~,
    )
    canvas.set_preserve_drawing_buffer(false)
    canvas.set_alpha_opaque(false)
    canvas.configure(width=w_u, height=h_u, format~, usage~)
    Ok({
      hub: self,
      rt,
      device,
      canvas,
      surface_id,
      node_id,
      surface,
      format,
      usage,
      px_w: w_u,
      px_h: h_u,
      released: false,
    })
  } catch {
    e => Err("acquire_engine_surface failed: \{e.message()}")
  }
}

///|
pub fn EngineSurfaceHandle::device(
  self : EngineSurfaceHandle,
) -> @gpu.GpuDevice {
  self.device
}

///|
pub fn EngineSurfaceHandle::canvas_context(
  self : EngineSurfaceHandle,
) -> @gpu.GpuCanvasContext {
  self.canvas
}

///|
pub fn EngineSurfaceHandle::format(
  self : EngineSurfaceHandle,
) -> @gpu.TextureFormat {
  self.format
}

///|
pub fn EngineSurfaceHandle::pixel_size(
  self : EngineSurfaceHandle,
) -> (UInt32, UInt32) {
  (self.px_w, self.px_h)
}

///|
/// Resize the surface host entry BEFORE reconfiguring `canvas` so `WgpuExecutor`
/// never observes stale surface dimensions.
pub fn EngineSurfaceHandle::resize(
  self : EngineSurfaceHandle,
  px_w : Int32,
  px_h : Int32,
) -> Result[Unit, String] {
  if self.released {
    return Err("engine surface already released")
  }
  if px_w <= 0 || px_h <= 0 {
    return Err("engine surface resize: zero-size surface")
  }
  self.hub.bind_engine_surface(
    self.surface_id,
    self.node_id,
    self.surface,
    px_w,
    px_h,
  )
  let w_u = px_w.reinterpret_as_uint()
  let h_u = px_h.reinterpret_as_uint()
  try {
    self.canvas.configure(
      width=w_u,
      height=h_u,
      format=self.format,
      usage=self.usage,
    )
    self.px_w = w_u
    self.px_h = h_u
    Ok(())
  } catch {
    e => Err("engine surface resize failed: \{e.message()}")
  }
}

///|
pub fn EngineSurfaceHandle::present(
  self : EngineSurfaceHandle,
) -> Result[Unit, String] {
  if self.released {
    return Err("engine surface already released")
  }
  self.rt.present_region(self.canvas.region_handle())
  Ok(())
}

///|
/// Rebind this handle to a replacement native `surface` at `px_w` x `px_h`
/// on the existing shared device (e.g. after a surface loss/recreation).
/// `preserve_srgb` as in `WebGpuCanvasHub::acquire_engine_surface`.
pub fn EngineSurfaceHandle::rebind(
  self : EngineSurfaceHandle,
  surface : @UiGpu.GpuNativeSurface,
  px_w : Int32,
  px_h : Int32,
  preserve_srgb~ : Bool = false,
) -> Result[Unit, String] {
  if px_w <= 0 || px_h <= 0 {
    return Err("engine surface rebind: zero-size surface")
  }
  if !self.released {
    self.canvas.unconfigure()
  }
  self.surface = surface
  self.hub.bind_engine_surface(
    self.surface_id,
    self.node_id,
    surface,
    px_w,
    px_h,
  )
  let usage = if surface is Readback {
    @gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC
  } else {
    @gpu.TEXTURE_USAGE_RENDER_ATTACHMENT
  }
  let w_u = px_w.reinterpret_as_uint()
  let h_u = px_h.reinterpret_as_uint()
  try {
    let preferred = self.device.preferred_surface_format(self.surface_id)
    let format = if preserve_srgb {
      preferred
    } else {
      hub_surface_format(preferred)
    }
    let canvas = self.device.get_canvas_context(
      self.surface_id,
      width=w_u,
      height=h_u,
      format~,
      usage~,
    )
    canvas.set_preserve_drawing_buffer(false)
    canvas.set_alpha_opaque(false)
    canvas.configure(width=w_u, height=h_u, format~, usage~)
    self.canvas = canvas
    self.format = format
    self.usage = usage
    self.px_w = w_u
    self.px_h = h_u
    self.released = false
    Ok(())
  } catch {
    e => Err("engine surface rebind failed: \{e.message()}")
  }
}

///|
pub fn EngineSurfaceHandle::release(self : EngineSurfaceHandle) -> Unit {
  if self.released {
    return
  }
  self.released = true
  self.canvas.unconfigure()
  match self.hub.shared {
    Some(shared) => (shared.unbind)(self.surface_id)
    None => {
      self.hub.surfaces.sources.remove(self.surface_id)
      self.hub.surfaces.sizes.remove(self.surface_id)
    }
  }
}
