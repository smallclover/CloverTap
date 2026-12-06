#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>
#include <array>
#include <string>
#include <filesystem>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  FlutterWindow(const flutter::DartProject& project, const std::filesystem::path& state_dir);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  void UpdateTray(DWORD operation);
  void UpdateWindowIcons();
  HICON LoadAppIcon(bool small_icon) const;
  bool dark_icon_ = false;
  const std::filesystem::path dark_icon_file_;
  const std::filesystem::path language_file_;
  std::array<std::wstring, 4> labels_{L"CloverTap", L"Open CloverTap", L"Pair a phone", L"Quit CloverTap"};
  void Restore(bool pair);
  bool dart_ready_ = false;
  bool queued_pair_ = false;
  HANDLE pair_signal_ = nullptr;
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
