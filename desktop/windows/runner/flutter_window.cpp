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
constexpr char kWindowChannel[] = "pomecode/window";
constexpr wchar_t kPreferencesKey[] = L"Software\\PomeCode";
constexpr const char* kAppearanceNames[] = {"light", "dark", "system"};
constexpr const char* kLanguageNames[] = {"en", "vi"};
constexpr const char* kControlNames[] = {"lights", "windows"};
constexpr const char* kMaterialNames[] = {"acrylic", "solid"};

struct Preference {
  const wchar_t* key;
  const char* get;
  const char* set;
  const char* event;
  UINT message;
  const char* const* values;
  size_t count;
};

const Preference kPreferences[] = {
    {L"Appearance", "getAppearance", "setAppearance", "appearanceChanged",
     RegisterWindowMessageW(L"PomeCode.AppearanceChanged"), kAppearanceNames, ARRAYSIZE(kAppearanceNames)},
    {L"Language", "getLanguage", "setLanguage", "languageChanged",
     RegisterWindowMessageW(L"PomeCode.LanguageChanged"), kLanguageNames, ARRAYSIZE(kLanguageNames)},
    {L"WindowControls", "getWindowControls", "setWindowControls", "windowControlsChanged",
     RegisterWindowMessageW(L"PomeCode.WindowControlsChanged"), kControlNames, ARRAYSIZE(kControlNames)},
    {L"Material", "getMaterial", "setMaterial", "materialChanged",
     RegisterWindowMessageW(L"PomeCode.MaterialChanged"), kMaterialNames, ARRAYSIZE(kMaterialNames)},
    {L"AcrylicTransparency", "getTransparency", "setTransparency", "transparencyChanged",
     RegisterWindowMessageW(L"PomeCode.TransparencyChanged"), nullptr, 101},
    {L"PanelOpacity", "getPanelOpacity", "setPanelOpacity", "panelOpacityChanged",
     RegisterWindowMessageW(L"PomeCode.PanelOpacityChanged"), nullptr, 101},
};

flutter::EncodableValue ReadPreference(const Preference& pref) {
  DWORD value = 0;
  DWORD size = sizeof(value);
  if (RegGetValueW(HKEY_CURRENT_USER, kPreferencesKey, pref.key,
                   RRF_RT_REG_DWORD, nullptr, &value, &size) != ERROR_SUCCESS ||
      value >= pref.count) {
    return pref.values ? flutter::EncodableValue(pref.values[0]) : flutter::EncodableValue();
  }
  return pref.values ? flutter::EncodableValue(pref.values[value])
                     : flutter::EncodableValue(static_cast<int32_t>(value));
}

std::optional<DWORD> PreferenceValue(const Preference& pref,
                                     const flutter::EncodableValue* argument) {
  if (!argument) return std::nullopt;
  if (!pref.values) {
    const auto* number = std::get_if<int32_t>(argument);
    if (number && *number >= 0 && static_cast<DWORD>(*number) < pref.count) {
      return static_cast<DWORD>(*number);
    }
  } else if (const auto* name = std::get_if<std::string>(argument)) {
    for (DWORD i = 0; i < pref.count; ++i) {
      if (*name == pref.values[i]) return i;
    }
  }
  return std::nullopt;
}

LSTATUS SavePreference(const wchar_t* name, DWORD value) {
  HKEY key;
  LSTATUS status = RegCreateKeyExW(HKEY_CURRENT_USER, kPreferencesKey, 0,
                                  nullptr, 0, KEY_SET_VALUE, nullptr, &key,
                                  nullptr);
  if (status == ERROR_SUCCESS) {
    status = RegSetValueExW(key, name, 0, REG_DWORD,
                           reinterpret_cast<const BYTE*>(&value), sizeof(value));
    RegCloseKey(key);
  }
  return status;
}

void ChoosePath(HWND owner, const std::string* title, bool save_log,
                flutter::MethodResult<flutter::EncodableValue>& result) {
  Microsoft::WRL::ComPtr<IFileDialog> dialog;
  const CLSID& dialog_class = save_log ? CLSID_FileSaveDialog : CLSID_FileOpenDialog;
  HRESULT status = ::CoCreateInstance(dialog_class, nullptr,
                                      CLSCTX_INPROC_SERVER,
                                      IID_PPV_ARGS(dialog.GetAddressOf()));
  FILEOPENDIALOGOPTIONS options = 0;
  if (SUCCEEDED(status)) status = dialog->GetOptions(&options);
  if (SUCCEEDED(status)) {
    options |= FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST | FOS_NOCHANGEDIR;
    options |= save_log ? FOS_OVERWRITEPROMPT : FOS_PICKFOLDERS;
    status = dialog->SetOptions(options);
  }
  if (SUCCEEDED(status) && save_log) {
    const COMDLG_FILTERSPEC log_files[] = {{L"*.log", L"*.log"}};
    status = dialog->SetFileTypes(ARRAYSIZE(log_files), log_files);
    if (SUCCEEDED(status)) status = dialog->SetDefaultExtension(L"log");
    if (SUCCEEDED(status)) status = dialog->SetFileName(L"pomecode-build.log");
  }
  if (SUCCEEDED(status) && title && !title->empty()) {
    const int size = MultiByteToWideChar(CP_UTF8, 0, title->c_str(), -1, nullptr, 0);
    if (size > 0) {
      std::wstring label(size, L'\0');
      MultiByteToWideChar(CP_UTF8, 0, title->c_str(), -1, label.data(), size);
      status = dialog->SetTitle(label.c_str());
    }
  }
  if (SUCCEEDED(status)) status = dialog->Show(owner);
  if (status == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
    result.Success();
    return;
  }
  Microsoft::WRL::ComPtr<IShellItem> item;
  if (SUCCEEDED(status)) status = dialog->GetResult(item.GetAddressOf());
  PWSTR path = nullptr;
  if (SUCCEEDED(status)) {
    status = item->GetDisplayName(SIGDN_FILESYSPATH, &path);
  }
  if (FAILED(status)) {
    if (save_log) {
      result.Error("log_picker", "Could not choose a build log path.");
    } else {
      result.Error("folder_picker", "Could not choose a project folder.");
    }
    return;
  }
  auto utf8 = Utf8FromUtf16(path);
  ::CoTaskMemFree(path);
  if (utf8.empty()) {
    if (save_log) {
      result.Error("log_path", "Could not read the build log path.");
    } else {
      result.Error("folder_path", "Could not read the folder path.");
    }
    return;
  }
  result.Success(flutter::EncodableValue(utf8));
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             bool simulator_window)
    : simulator_window_(simulator_window), project_(project) {}

FlutterWindow::~FlutterWindow() {}

void FlutterWindow::SendWindowEvent(const char* event,
                                    flutter::EncodableValue value) {
  if (!flutter_controller_) return;
  flutter::MethodChannel<flutter::EncodableValue> channel(
      flutter_controller_->engine()->messenger(), kWindowChannel,
      &flutter::StandardMethodCodec::GetInstance());
  channel.InvokeMethod(
      event, std::make_unique<flutter::EncodableValue>(std::move(value)));
}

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
        if (call.method_name() == "choose" || call.method_name() == "saveLog") {
          ChoosePath(GetHandle(), std::get_if<std::string>(call.arguments()),
                     call.method_name() == "saveLog", *result);
        } else {
          result->NotImplemented();
        }
      });

  flutter::MethodChannel<flutter::EncodableValue> window(
      flutter_controller_->engine()->messenger(), kWindowChannel,
      &flutter::StandardMethodCodec::GetInstance());
  window.SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    if ((method == "dragLauncher" || method == "dragWorkspace") && !simulator_window_) {
      const HWND window = GetHandle();
      const HWND content = flutter_controller_->view()->GetNativeWindow();
      POINT cursor;
      const int button = GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
      if (((GetWindowLongPtr(window, GWL_STYLE) & WS_MAXIMIZEBOX) != 0) ==
              (method == "dragWorkspace") &&
          (GetAsyncKeyState(button) & 0x8000) && GetCursorPos(&cursor)) {
        // Windows consumes the release during its modal move loop. End the
        // Flutter mouse sequence before handing the held button to the caption.
        POINT client = cursor;
        ScreenToClient(content, &client);
        SendMessage(content, WM_LBUTTONUP, 0, MAKELPARAM(client.x, client.y));
        ReleaseCapture();
        SendMessage(window, WM_NCLBUTTONDOWN, HTCAPTION,
                    MAKELPARAM(cursor.x, cursor.y));
      }
      result->Success();
      return;
    }
    if (method == "getAppVersion") {
      result->Success(flutter::EncodableValue(std::string(FLUTTER_VERSION)));
      return;
    }
    if (method == "setLauncherMode" && !simulator_window_) {
      const auto* launcher = std::get_if<bool>(call.arguments());
      if (launcher && *launcher) SetFullscreen(false);
      SyncCaptionButtons();
      if (!launcher || !SetLauncherMode(*launcher)) {
        result->Error("launcher_mode", "Could not switch the window mode.");
      } else {
        result->Success();
      }
      return;
    }
    if (method == "configureBackdrop") {
      const auto* args = std::get_if<flutter::EncodableList>(call.arguments());
      if (!args || args->size() != 2 || !std::holds_alternative<bool>((*args)[0]) ||
          !std::holds_alternative<bool>((*args)[1])) {
        result->Error("backdrop", "Expected dark mode and acrylic flags.");
        return;
      }
      result->Success(flutter::EncodableValue(ConfigureBackdrop(
          std::get<bool>((*args)[0]), std::get<bool>((*args)[1]))));
      return;
    }
    for (const auto& pref : kPreferences) {
      if (method == pref.get) {
        result->Success(ReadPreference(pref));
        return;
      }
      if (method != pref.set) continue;
      const auto value = PreferenceValue(pref, call.arguments());
      if (!value) {
        result->Error("preferences", "Unknown preference value.");
      } else if (SavePreference(pref.key, *value) == ERROR_SUCCESS) {
        result->Success();
        PostToPomeCodeWindows(pref.message);
      } else {
        result->Error("preferences", "Could not save the preference.");
      }
      return;
    }
    if (method == "toggleFullscreen" && !simulator_window_) {
      if (GetPropW(GetHandle(), L"PomeWorkspaceToolbar") && SetFullscreen(!fullscreen_)) {
        result->Success();
      } else {
        result->Error("fullscreen", "Could not switch the window mode.");
      }
      return;
    }
    WPARAM command;
    if (method == "minimize") {
      command = SC_MINIMIZE;
    } else if (method == "toggleMaximize") {
      command = IsZoomed(GetHandle()) ? SC_RESTORE : SC_MAXIMIZE;
    } else if (method == "close") {
      command = SC_CLOSE;
    } else {
      result->NotImplemented();
      return;
    }
    PostMessage(GetHandle(), WM_SYSCOMMAND, command, 0);
    result->Success();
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

// Only reserve a native Snap Layouts hit target when the matching button is drawn.
void FlutterWindow::SyncCaptionButtons() {
  if (simulator_window_) return;
  for (const auto& pref : kPreferences) {
    if (pref.values != kControlNames) continue;
    if (std::get<std::string>(ReadPreference(pref)) == "windows" && !fullscreen_) {
      SetPropW(GetHandle(), L"PomeWindowsButtons", reinterpret_cast<HANDLE>(1));
    } else {
      RemovePropW(GetHandle(), L"PomeWindowsButtons");
    }
    break;
  }
}

bool FlutterWindow::SetFullscreen(bool enabled) {
  if (enabled == fullscreen_) return true;
  const HWND window = GetHandle();
  constexpr UINT flags = SWP_NOOWNERZORDER | SWP_FRAMECHANGED | SWP_NOZORDER;
  if (enabled) {
    MONITORINFO monitor{};
    monitor.cbSize = sizeof(monitor);
    saved_placement_.length = sizeof(saved_placement_);
    if (!GetWindowPlacement(window, &saved_placement_) ||
        !GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST),
                        &monitor)) return false;
    if (IsZoomed(window)) ShowWindow(window, SW_RESTORE);
    saved_style_ = GetWindowLongPtr(window, GWL_STYLE);
    const RECT& bounds = monitor.rcMonitor;
    fullscreen_ = true;
    SetWindowLongPtr(window, GWL_STYLE, (saved_style_ & ~WS_OVERLAPPEDWINDOW) | WS_POPUP);
    if (!SetWindowPos(window, nullptr, bounds.left, bounds.top,
                      bounds.right - bounds.left, bounds.bottom - bounds.top, flags)) {
      SetFullscreen(false);
      return false;
    }
  } else {
    fullscreen_ = false;
    SetWindowLongPtr(window, GWL_STYLE, saved_style_);
    SetWindowPos(window, nullptr, 0, 0, 0, 0, flags | SWP_NOMOVE | SWP_NOSIZE);
    SetWindowPlacement(window, &saved_placement_);
  }
  SyncCaptionButtons();
  SendWindowEvent("fullscreenChanged", flutter::EncodableValue(fullscreen_));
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
  for (const auto& pref : kPreferences) {
    if (pref.message != 0 && message == pref.message) {
      if (pref.values == kControlNames) {
        SetFullscreen(false);
        SyncCaptionButtons();
      }
      SendWindowEvent(pref.event, ReadPreference(pref));
      return 0;
    }
  }
  if (fullscreen_ && message == WM_NCCALCSIZE) return 0;
  if (fullscreen_ && message == WM_SYSCOMMAND &&
      ((wparam & 0xfff0) == SC_MAXIMIZE || (wparam & 0xfff0) == SC_MOVE ||
       (wparam & 0xfff0) == SC_SIZE)) return 0;
  if (message == WM_SIZE && wparam != SIZE_MINIMIZED) {
    const bool maximized = wparam == SIZE_MAXIMIZED;
    if (maximized != maximized_) {
      maximized_ = maximized;
      SendWindowEvent("maximizedChanged", flutter::EncodableValue(maximized));
    }
  }
  if (message == WM_NCMOUSEMOVE || message == WM_NCMOUSELEAVE) {
    const bool hovered = message == WM_NCMOUSEMOVE && wparam == HTMAXBUTTON;
    if (hovered != maximize_hovered_) {
      maximize_hovered_ = hovered;
      if (hovered) {
        TRACKMOUSEEVENT tracking = {sizeof(tracking), TME_LEAVE | TME_NONCLIENT,
                                    hwnd, 0};
        TrackMouseEvent(&tracking);
      }
      SendWindowEvent("maximizeHovered", flutter::EncodableValue(hovered));
    }
  }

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
