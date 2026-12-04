#include "desktop_backdrop.h"

#include <DispatcherQueue.h>
#include <initguid.h>
#include <d2d1effects.h>
#include <dwmapi.h>
#include <windows.graphics.effects.interop.h>
#include <windows.ui.composition.interop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Effects.h>
#include <winrt/Windows.UI.Composition.h>
#include <winrt/Windows.UI.ViewManagement.h>

namespace {
namespace effects = winrt::Windows::Graphics::Effects;
namespace abi_effects = ABI::Windows::Graphics::Effects;

// Let DWM use the premultiplied alpha already present in Flutter's pixels.
// The empty blur region leaves the actual Gaussian blur to the compositor.
bool EnableAlpha(HWND window) {
  HRGN region = CreateRectRgn(-1, -1, 0, 0);
  if (!region) return false;
  DWM_BLURBEHIND alpha{};
  alpha.dwFlags = DWM_BB_ENABLE | DWM_BB_BLURREGION;
  alpha.fEnable = TRUE;
  alpha.hRgnBlur = region;
  const HRESULT result = DwmEnableBlurBehindWindow(window, &alpha);
  DeleteObject(region);
  return SUCCEEDED(result);
}

// Describe a fixed Gaussian blur to the Windows compositor using Direct2D's
// effect metadata. The source is sampled by DWM for every desktop frame.
struct Frost : winrt::implements<Frost, effects::IGraphicsEffect,
                                 effects::IGraphicsEffectSource,
                                 abi_effects::IGraphicsEffectD2D1Interop> {
  explicit Frost(effects::IGraphicsEffectSource source)
      : source_(std::move(source)) {}
  winrt::hstring Name() const { return name_; }
  void Name(winrt::hstring const& value) { name_ = value; }
  HRESULT STDMETHODCALLTYPE GetEffectId(GUID* id) noexcept override {
    *id = CLSID_D2D1GaussianBlur;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetNamedPropertyMapping(
      LPCWSTR, UINT*,
      abi_effects::GRAPHICS_EFFECT_PROPERTY_MAPPING*) noexcept override {
    return E_INVALIDARG;
  }
  HRESULT STDMETHODCALLTYPE GetPropertyCount(UINT* count) noexcept override {
    *count = 3;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetProperty(
      UINT index,
      ABI::Windows::Foundation::IPropertyValue** out) noexcept override {
    using winrt::Windows::Foundation::PropertyValue;
    *out = nullptr;
    try {
      winrt::Windows::Foundation::IInspectable value{nullptr};
      switch (index) {
        case D2D1_GAUSSIANBLUR_PROP_STANDARD_DEVIATION:
          value = PropertyValue::CreateSingle(30.0f);
          break;
        case D2D1_GAUSSIANBLUR_PROP_OPTIMIZATION:
          value = PropertyValue::CreateUInt32(
              D2D1_GAUSSIANBLUR_OPTIMIZATION_BALANCED);
          break;
        case D2D1_GAUSSIANBLUR_PROP_BORDER_MODE:
          value = PropertyValue::CreateUInt32(D2D1_BORDER_MODE_HARD);
          break;
        default:
          return E_INVALIDARG;
      }
      return winrt::get_unknown(value)->QueryInterface(IID_PPV_ARGS(out));
    } catch (...) {
      return winrt::to_hresult();
    }
  }
  HRESULT STDMETHODCALLTYPE GetSource(
      UINT index, abi_effects::IGraphicsEffectSource** out) noexcept override {
    *out = nullptr;
    if (index != 0) return E_INVALIDARG;
    winrt::copy_to_abi(source_, *reinterpret_cast<void**>(out));
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE GetSourceCount(UINT* count) noexcept override {
    *count = 1;
    return S_OK;
  }

 private:
  effects::IGraphicsEffectSource source_;
  winrt::hstring name_;
};
}  // namespace

bool SetRoundedWindowRegion(HWND window, int width, int height, int radius) {
  HRGN shape = nullptr;
  if (radius > 0) {
    shape = CreateRoundRectRgn(0, 0, width + 1, height + 1, radius * 2, radius * 2);
    if (!shape) return false;
  }
  if (SetWindowRgn(window, shape, TRUE)) return true;
  if (shape) DeleteObject(shape);
  return false;
}

bool DesktopBackdrop::Enable(HWND window, bool launcher) {
  try {
    if (!winrt::Windows::UI::ViewManagement::UISettings()
             .AdvancedEffectsEnabled() ||
        winrt::Windows::UI::ViewManagement::AccessibilitySettings()
            .HighContrast()) {
      Disable();
      return false;
    }
    if (target_) return true;
    if (!winrt::Windows::System::DispatcherQueue::GetForCurrentThread()) {
      const DispatcherQueueOptions options{sizeof(DispatcherQueueOptions),
                                           DQTYPE_THREAD_CURRENT,
                                           DQTAT_COM_NONE};
      winrt::check_hresult(CreateDispatcherQueueController(
          options, reinterpret_cast<PDISPATCHERQUEUECONTROLLER*>(
                       winrt::put_abi(queue_))));
    }
    using namespace winrt::Windows::UI::Composition;
    namespace interop = ABI::Windows::UI::Composition::Desktop;
    Compositor compositor;
    app_ = window;
    glass_ =
        CreateWindowExW(WS_EX_NOREDIRECTIONBITMAP | WS_EX_TOOLWINDOW |
                            WS_EX_NOACTIVATE | WS_EX_TRANSPARENT,
                        L"STATIC", L"", WS_POPUP | WS_DISABLED, 0, 0, 0, 0,
                        nullptr, nullptr, GetModuleHandle(nullptr), nullptr);
    if (!glass_ || !EnableAlpha(glass_) || !EnableAlpha(app_)) {
      Disable();
      return false;
    }
    Desktop::DesktopWindowTarget target{nullptr};
    winrt::check_hresult(
        compositor.as<interop::ICompositorDesktopInterop>()
            ->CreateDesktopWindowTarget(
                glass_, FALSE,
                reinterpret_cast<interop::IDesktopWindowTarget**>(
                    winrt::put_abi(target))));
    auto glass = compositor.CreateSpriteVisual();
    glass.RelativeSizeAdjustment({1.0f, 1.0f});
    CompositionEffectSourceParameter desktop{L"Desktop"};
    auto frost = compositor.CreateEffectFactory(winrt::make<Frost>(desktop))
                     .CreateBrush();
    frost.SetSourceParameter(L"Desktop", compositor.CreateBackdropBrush());
    glass.Brush(frost);
    target.Root(glass);
    target_ = std::move(target);
    // Keep both surfaces together in the z-order and on virtual desktops.
    // The app remains the taskbar window; the glass never receives input.
    previous_owner_ = GetWindow(app_, GW_OWNER);
    SetLastError(ERROR_SUCCESS);
    if (!SetWindowLongPtr(app_, GWLP_HWNDPARENT,
                          reinterpret_cast<LONG_PTR>(glass_)) &&
        GetLastError() != ERROR_SUCCESS) {
      Disable();
      return false;
    }
    Sync(launcher);
    return true;
  } catch (const winrt::hresult_error&) {
    Disable();
    return false;
  }
}

DesktopBackdrop::~DesktopBackdrop() { Disable(); }

void DesktopBackdrop::Disable() {
  target_ = nullptr;
  if (glass_ && IsWindow(app_) && GetWindow(app_, GW_OWNER) == glass_) {
    SetWindowLongPtr(app_, GWLP_HWNDPARENT,
                     reinterpret_cast<LONG_PTR>(previous_owner_));
  }
  if (IsWindow(app_)) {
    DWM_BLURBEHIND alpha{};
    alpha.dwFlags = DWM_BB_ENABLE;
    DwmEnableBlurBehindWindow(app_, &alpha);
  }
  if (glass_) DestroyWindow(glass_);
  glass_ = nullptr;
  app_ = nullptr;
  corner_radius_ = -1;
}

void DesktopBackdrop::Sync(bool launcher) {
  if (!target_ || !glass_ || syncing_) return;
  syncing_ = true;
  if (!IsWindowVisible(app_) || IsIconic(app_)) {
    if (IsWindowVisible(glass_)) ShowWindow(glass_, SW_HIDE);
    syncing_ = false;
    return;
  }
  RECT area;
  GetClientRect(app_, &area);
  POINT top{};
  ClientToScreen(app_, &top);
  const int radius = IsZoomed(app_) ? 0 : MulDiv(launcher ? kLauncherCornerRadius : 8, GetDpiForWindow(app_), 96);
  if (shape_size_.cx != area.right || shape_size_.cy != area.bottom ||
      radius != corner_radius_) {
    if (SetRoundedWindowRegion(glass_, area.right, area.bottom, radius)) {
      shape_size_ = {area.right, area.bottom};
      corner_radius_ = radius;
    }
  }
  SetWindowPos(glass_, app_, top.x, top.y, area.right, area.bottom,
               SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_SHOWWINDOW);
  syncing_ = false;
}
