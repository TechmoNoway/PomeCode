#include "win32_window.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <flutter_windows.h>
#include <windowsx.h>

#include <algorithm>

#include "resource.h"
#include "desktop_backdrop.h"

namespace {

constexpr const wchar_t kWindowClassName[] = L"POMECODE_WIN32_WINDOW";

// Keep these in sync with the Flutter title bar in desktop_window.dart.
constexpr int kTitleBarHeight = 42;
constexpr int kCaptionButtonWidth = 44;
constexpr int kCaptionButtonCount = 4;

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

int ResizeBorder(UINT dpi) {
  return GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) +
         GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
}

LRESULT CaptionHitTest(HWND window, LPARAM position) {
  POINT point = {GET_X_LPARAM(position), GET_Y_LPARAM(position)};
  ScreenToClient(window, &point);
  RECT client;
  GetClientRect(window, &client);
  const UINT dpi = GetDpiForWindow(window);
  const double scale = dpi / 96.0;
  if (point.x < 0 || point.x >= client.right || point.y < 0 ||
      point.y >= Scale(kTitleBarHeight, scale)) {
    return HTCLIENT;
  }

  const int from_right = client.right - point.x;
  const int border = ResizeBorder(dpi);
  if (!IsZoomed(window) && point.y < border) {
    if (point.x < border) return HTTOPLEFT;
    if (from_right <= border) return HTTOPRIGHT;
    return HTTOP;
  }
  if (from_right > Scale(kCaptionButtonWidth * kCaptionButtonCount, scale)) {
    return HTCAPTION;
  }
  if (from_right > Scale(kCaptionButtonWidth, scale) &&
      from_right <= Scale(kCaptionButtonWidth * 2, scale)) {
    return HTMAXBUTTON;
  }
  return HTCLIENT;
}

LRESULT CALLBACK ContentHitTest(HWND content, UINT message, WPARAM wparam,
                                LPARAM lparam, UINT_PTR subclass,
                                DWORD_PTR parent) {
  // Let the parent handle the invisible resize border and draggable caption.
  if (message == WM_NCHITTEST &&
      CaptionHitTest(reinterpret_cast<HWND>(parent), lparam) != HTCLIENT) {
    return HTTRANSPARENT;
  }
  if (message == WM_NCDESTROY) {
    RemoveWindowSubclass(content, ContentHitTest, subclass);
  }
  return DefSubclassProc(content, message, wparam, lparam);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  const POINT target_point = {static_cast<LONG>(origin.x),
                              static_cast<LONG>(origin.y)};
  HMONITOR monitor = MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
  UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  double scale_factor = dpi / 96.0;

  HWND window = CreateWindowEx(
      WS_EX_APPWINDOW, window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
      Scale(origin.x, scale_factor), Scale(origin.y, scale_factor),
      Scale(size.width, scale_factor), Scale(size.height, scale_factor),
      nullptr, nullptr, GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  // WM_NCCALCSIZE puts Flutter's opaque title bar over the caption. Keeping
  // WS_CAPTION lets DWM composite the top resize border with per-pixel alpha.
  return OnCreate();
}

bool Win32Window::ConfigureBackdrop(bool dark, bool acrylic) {
  // Use the public DWM attribute values so older Windows SDKs still build.
  constexpr DWORD kSystemBackdropType = 38;
  constexpr DWORD kImmersiveDarkMode = 20;
  const BOOL dark_frame = dark;
  DwmSetWindowAttribute(window_handle_, kImmersiveDarkMode, &dark_frame,
                        sizeof(dark_frame));
  if (acrylic) {
    if (!backdrop_) backdrop_ = std::make_unique<DesktopBackdrop>();
    if (backdrop_->Enable(window_handle_)) return true;
  } else if (backdrop_) {
    backdrop_->Disable();
  }
  const MARGINS margins = acrylic ? MARGINS{-1, -1, -1, -1} : MARGINS{};
  if (FAILED(DwmExtendFrameIntoClientArea(window_handle_, &margins))) return false;
  const int type = acrylic ? 3 : 1;  // DWMSBT_TRANSIENTWINDOW / DWMSBT_NONE
  return SUCCEEDED(DwmSetWindowAttribute(window_handle_, kSystemBackdropType,
                                         &type, sizeof(type))) && acrylic;
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_, SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_WINDOWPOSCHANGED: {
      const LRESULT result = DefWindowProc(hwnd, message, wparam, lparam);
      if (backdrop_) backdrop_->Sync();
      return result;
    }
    case WM_NCCALCSIZE: {
      RECT& client = wparam
                         ? reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam)->rgrc[0]
                         : *reinterpret_cast<RECT*>(lparam);
      const LONG window_top = client.top;
      const LRESULT result = DefWindowProc(hwnd, message, wparam, lparam);
      // Keep native side and bottom borders. The app draws the top frame.
      client.top =
          window_top + (IsZoomed(hwnd) ? ResizeBorder(GetDpiForWindow(hwnd)) : 0);
      return result;
    }

    case WM_NCHITTEST: {
      const LRESULT caption = CaptionHitTest(hwnd, lparam);
      if (caption != HTCLIENT) return caption;
      break;
    }

    case WM_NCLBUTTONDOWN:
      if (wparam == HTMAXBUTTON) {
        maximize_pressed_ = true;
        SetCapture(hwnd);
        return 0;
      }
      break;

    case WM_LBUTTONUP:
    case WM_NCLBUTTONUP:
      if (maximize_pressed_) {
        maximize_pressed_ = false;
        ReleaseCapture();
        POINT cursor = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
        if (message == WM_LBUTTONUP) ClientToScreen(hwnd, &cursor);
        if (CaptionHitTest(hwnd, MAKELPARAM(cursor.x, cursor.y)) == HTMAXBUTTON) {
          PostMessage(hwnd, WM_SYSCOMMAND,
                      IsZoomed(hwnd) ? SC_RESTORE : SC_MAXIMIZE, 0);
        }
        return 0;
      }
      break;

    case WM_CAPTURECHANGED:
      maximize_pressed_ = false;
      break;

    case WM_GETMINMAXINFO: {
      const LRESULT result = DefWindowProc(hwnd, message, wparam, lparam);
      auto* limits = reinterpret_cast<MINMAXINFO*>(lparam);
      const double scale = GetDpiForWindow(hwnd) / 96.0;
      limits->ptMinTrackSize.x = std::max(limits->ptMinTrackSize.x,
                                         static_cast<LONG>(Scale(300, scale)));
      limits->ptMinTrackSize.y = std::max(limits->ptMinTrackSize.y,
                                         static_cast<LONG>(Scale(280, scale)));
      return result;
    }

    case WM_DESTROY:
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  backdrop_.reset();
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  SetWindowSubclass(content, ContentHitTest, 0,
                    reinterpret_cast<DWORD_PTR>(window_handle_));
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

void Win32Window::PostToPomeCodeWindows(UINT message) {
  if (message == 0) return;
  HWND window = nullptr;
  while ((window = FindWindowExW(nullptr, window, kWindowClassName, nullptr))) {
    PostMessage(window, message, 0, 0);
  }
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}
