#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "simulator_video.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  FlutterWindow(const flutter::DartProject& project, bool simulator_window);
  virtual ~FlutterWindow();
  void ForwardSimulatorCharacter(wchar_t character);

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SendWindowEvent(const char* event, flutter::EncodableValue value);

  bool SetFullscreen(bool enabled);
  void SyncCaptionButtons();
  bool fullscreen_ = false;
  WINDOWPLACEMENT saved_placement_{};
  LONG_PTR saved_style_ = 0;
  bool maximized_ = false;
  bool maximize_hovered_ = false;
  const bool simulator_window_;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<SimulatorVideo> simulator_video_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
