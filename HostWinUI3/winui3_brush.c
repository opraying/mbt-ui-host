/* Thin WinUI 3 helpers for:
 *   - Windows.UI.Color { A, R, G, B } for ISolidColorBrush::put_Color (slot 7)
 *   - Windows.UI.Text.FontWeight { Weight } for ITextBlock::put_FontWeight (slot 11)
 *   - Universal WinRT event delegate subscription (Click/Checked/Unchecked/Toggled/TextChanged/ValueChanged)
 *   - Win32 SetWindowPos helper for sizing a WinUI 3 HWND
 */
#include <moonbit.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef void (*winui3_event_dispatch_fn)(int32_t cb_id);
typedef void (*winui3_frame_dispatch_fn)(double now_ms);
static winui3_event_dispatch_fn g_event_dispatch = NULL;
static winui3_frame_dispatch_fn g_frame_dispatch = NULL;

void uin_winui3_set_event_dispatch(winui3_event_dispatch_fn fn) {
  g_event_dispatch = fn;
}

void uin_winui3_set_frame_dispatch(winui3_frame_dispatch_fn fn) {
  g_frame_dispatch = fn;
}

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

typedef struct { uint8_t A, R, G, B; } WinUiColor;
typedef struct { uint16_t Weight; } WinUiFontWeight;

void uin_winui3_scb_set_color(uint64_t scb_raw, uint8_t a, uint8_t r, uint8_t g, uint8_t b) {
  void *scb = (void *)(uintptr_t)scb_raw;
  if (!scb) return;
  /* ISolidColorBrush::put_Color is WinMD-verified vtable slot 7 */
  WinUiColor col = { a, r, g, b };
  typedef HRESULT (STDMETHODCALLTYPE *pfn_put_color)(void *, WinUiColor);
  ((pfn_put_color)(*(void ***)scb)[7])(scb, col);
}

void uin_winui3_textblock_set_font_weight(uint64_t tb_raw, uint16_t weight) {
  void *tb = (void *)(uintptr_t)tb_raw;
  if (!tb) return;
  /* ITextBlock::put_FontWeight is WinMD-verified vtable slot 11 */
  WinUiFontWeight fw = { weight };
  typedef HRESULT (STDMETHODCALLTYPE *pfn_put_fw)(void *, WinUiFontWeight);
  ((pfn_put_fw)(*(void ***)tb)[11])(tb, fw);
}

void uin_winui3_window_resize(uint64_t hwnd_u64, int32_t w, int32_t h) {
  HWND hwnd = (HWND)(uintptr_t)hwnd_u64;
  if (!hwnd) return;
  SetWindowPos(hwnd, NULL, 0, 0, w, h, SWP_NOMOVE | SWP_NOZORDER);
}

/* ---- Universal WinRT Event Delegate (IUnknown + IAgileObject + Invoke(sender, args)) ---- */
static const GUID kIidIUnknown    = {0x00000000, 0x0000, 0x0000, {0xC0,0x00,0x00,0x00,0x00,0x00,0x00,0x46}};
static const GUID kIidIAgileObject = {0x94EA2B94, 0xE9CC, 0x49E0, {0xC0,0xFF,0xEE,0x64,0xCA,0x8F,0x5B,0x90}};

typedef struct WinUiEventHandler {
  void **vtbl;
  volatile LONG ref;
  int32_t cb_id;
} WinUiEventHandler;

static HRESULT STDMETHODCALLTYPE eh_qi(void *self, const GUID *riid, void **ppv) {
  if (!ppv) return E_POINTER;
  if (memcmp(riid, &kIidIUnknown, sizeof(GUID)) == 0 ||
      memcmp(riid, &kIidIAgileObject, sizeof(GUID)) == 0) {
    WinUiEventHandler *h = (WinUiEventHandler *)self;
    InterlockedIncrement(&h->ref);
    *ppv = self;
    return S_OK;
  }
  *ppv = NULL;
  return E_NOINTERFACE;
}

static ULONG STDMETHODCALLTYPE eh_addref(void *self) {
  WinUiEventHandler *h = (WinUiEventHandler *)self;
  return (ULONG)InterlockedIncrement(&h->ref);
}

static ULONG STDMETHODCALLTYPE eh_release(void *self) {
  WinUiEventHandler *h = (WinUiEventHandler *)self;
  ULONG r = (ULONG)InterlockedDecrement(&h->ref);
  if (r == 0) free(h);
  return r;
}

static HRESULT STDMETHODCALLTYPE eh_invoke(void *self, void *sender, void *args) {
  (void)sender; (void)args;
  WinUiEventHandler *h = (WinUiEventHandler *)self;
  if (g_event_dispatch) g_event_dispatch(h->cb_id);
  return S_OK;
}

static void *kEhVtbl[4] = {
  (void *)eh_qi,
  (void *)eh_addref,
  (void *)eh_release,
  (void *)eh_invoke
};

int64_t uin_winui3_subscribe_event(uint64_t iface_raw, int32_t add_slot, int32_t cb_id) {
  void *iface = (void *)(uintptr_t)iface_raw;
  if (!iface || add_slot < 6) return 0;
  WinUiEventHandler *h = (WinUiEventHandler *)calloc(1, sizeof(WinUiEventHandler));
  if (!h) return 0;
  h->vtbl = kEhVtbl;
  h->ref = 1;
  h->cb_id = cb_id;
  int64_t token = 0;
  typedef HRESULT (STDMETHODCALLTYPE *pfn_add)(void *, void *, int64_t *);
  HRESULT hr = ((pfn_add)(*(void ***)iface)[add_slot])(iface, (void *)h, &token);
  eh_release(h);
  return SUCCEEDED(hr) ? token : 0;
}

static UINT_PTR g_frame_timer_id = 0;
static VOID CALLBACK frame_timer_cb(HWND h, UINT m, UINT_PTR id, DWORD t) {
  (void)h; (void)m; (void)t;
  KillTimer(NULL, id);
  if (g_frame_timer_id == id) g_frame_timer_id = 0;
  if (g_frame_dispatch) {
    g_frame_dispatch((double)GetTickCount64());
  }
}

void uin_winui3_request_frame(void) {
  if (g_frame_timer_id == 0) {
    g_frame_timer_id = SetTimer(NULL, 0, 16, frame_timer_cb);
  }
}
#else
void uin_winui3_scb_set_color(uint64_t scb_raw, uint8_t a, uint8_t r, uint8_t g, uint8_t b) {
  (void)scb_raw; (void)a; (void)r; (void)g; (void)b;
}
void uin_winui3_textblock_set_font_weight(uint64_t tb_raw, uint16_t weight) {
  (void)tb_raw; (void)weight;
}
void uin_winui3_window_resize(uint64_t hwnd_u64, int32_t w, int32_t h) {
  (void)hwnd_u64; (void)w; (void)h;
}
int64_t uin_winui3_subscribe_event(uint64_t iface_raw, int32_t add_slot, int32_t cb_id) {
  (void)iface_raw; (void)add_slot; (void)cb_id; return 0;
}
void uin_winui3_request_frame(void) {}
#endif
