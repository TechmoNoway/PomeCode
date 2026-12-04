#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  const bool simulator_window = !command_line_arguments.empty() &&
                                command_line_arguments[0] == "--simulator-window";
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, simulator_window);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(simulator_window ? 460 : 1060,
                        simulator_window ? 810 : 720);
  const wchar_t* title = simulator_window ? L"PomeCode Simulator" : L"PomeCode";
  if (!window.Create(title, origin, size, !simulator_window)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    if (simulator_window && msg.wParam == VK_PACKET) {
      if (msg.message == WM_KEYDOWN) {
        // VK_PACKET carries text without a physical key for Flutter to map.
        ::TranslateMessage(&msg);
        MSG character;
        if (::PeekMessageW(&character, msg.hwnd, WM_CHAR, WM_CHAR, PM_REMOVE)) {
          window.ForwardSimulatorCharacter(static_cast<wchar_t>(character.wParam));
        }
        continue;
      }
      if (msg.message == WM_KEYUP) continue;
    }
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
