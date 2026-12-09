#ifdef _MSC_VER
// Automatically embed the ComCtl32 v6 Side-by-Side assembly dependency so
// Win32 buttons, checkboxes, edits (including EM_SETCUEBANNER), and progress
// bars render with modern Windows 10/11 Visual Styles instead of Win95 chrome.
#pragma comment(linker, "/manifestdependency:\"type='win32' name='Microsoft.Windows.Common-Controls' version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'\"")
#endif
