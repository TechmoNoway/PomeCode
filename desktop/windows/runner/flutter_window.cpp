#include "flutter_window.h"

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {
void ChooseFolder(HWND owner,
                  flutter::MethodResult<flutter::EncodableValue>& result) {
  Microsoft::WRL::ComPtr<IFileOpenDialog> dialog;
  HRESULT status = ::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                      CLSCTX_INPROC_SERVER,
                                      IID_PPV_ARGS(dialog.GetAddressOf()));
  if (SUCCEEDED(status)) {
    status = dialog->SetOptions(FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM |
                                FOS_PATHMUSTEXIST | FOS_NOCHANGEDIR);
  }
  if (SUCCEEDED(status)) status = dialog->SetTitle(L"Choose a project folder");
  if (SUCCEEDED(status)) status = dialog->Show(owner);
  if (status == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
    result.Success();
    return;
  }
  Microsoft::WRL::ComPtr<IShellItem> folder;
  if (SUCCEEDED(status)) status = dialog->GetResult(folder.GetAddressOf());
  PWSTR path = nullptr;
  if (SUCCEEDED(status)) {
    status = folder->GetDisplayName(SIGDN_FILESYSPATH, &path);
  }
  if (FAILED(status)) {
    result.Error("folder_picker", "Could not choose a project folder.");
    return;
  }
  auto utf8 = Utf8FromUtf16(path);
  ::CoTaskMemFree(path);
  if (utf8.empty()) {
    result.Error("folder_path", "Could not read the folder path.");
    return;
  }
  result.Success(flutter::EncodableValue(utf8));
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::ForwardSimulatorCharacter(wchar_t character) {
  if (!flutter_controller_ || character < 32 || character > 126) return;
  flutter::MethodChannel<flutter::EncodableValue> input(
      flutter_controller_->engine()->messenger(), "pomecode/simulator_input",
      &flutter::StandardMethodCodec::GetInstance());
  input.InvokeMethod("text", std::make_unique<flutter::EncodableValue>(
      std::string(1, static_cast<char>(character))));
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  auto* registrar = flutter::PluginRegistrarManager::GetInstance()
      ->GetRegistrar<flutter::PluginRegistrarWindows>(
          flutter_controller_->engine()->GetRegistrarForPlugin("PomeSimulatorVideo"));
  simulator_video_ = std::make_unique<SimulatorVideo>(
      registrar->messenger(), registrar->texture_registrar());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  flutter::MethodChannel<flutter::EncodableValue> picker(
      flutter_controller_->engine()->messenger(), "pomecode/folder",
      &flutter::StandardMethodCodec::GetInstance());
  picker.SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() == "choose") {
          ChooseFolder(GetHandle(), *result);
        } else {
          result->NotImplemented();
        }
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  simulator_video_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
