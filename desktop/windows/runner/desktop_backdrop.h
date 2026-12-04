#ifndef RUNNER_DESKTOP_BACKDROP_H_
#define RUNNER_DESKTOP_BACKDROP_H_

#include <windows.h>
#include <winrt/Windows.System.h>
#include <winrt/Windows.UI.Composition.Desktop.h>

// Matches the launcher outline in appearance.dart, in logical pixels.
constexpr int kLauncherCornerRadius = 20;

bool SetRoundedWindowRegion(HWND window, int width, int height, int radius);

// Flutter's HWND paints into the application's redirection bitmap. A separate
// non-interactive surface lets DWM blur only what is behind that bitmap.
class DesktopBackdrop {
 public:
  ~DesktopBackdrop();
  bool Enable(HWND window, bool launcher);
  void Disable();
  void Sync(bool launcher);

 private:
  winrt::Windows::System::DispatcherQueueController queue_{nullptr};
  winrt::Windows::UI::Composition::Desktop::DesktopWindowTarget target_{
      nullptr};
  HWND app_ = nullptr;
  HWND glass_ = nullptr;
  HWND previous_owner_ = nullptr;
  bool syncing_ = false;
  SIZE shape_size_{};
  int corner_radius_ = -1;
};

#endif  // RUNNER_DESKTOP_BACKDROP_H_
