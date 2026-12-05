#include "flutter_window.h"

#include <optional>
#include <shellapi.h>
#include "resource.h"

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             const std::filesystem::path& state_dir)
    : dark_icon_file_(state_dir / L"desktop-icon-black"), project_(project) {}

FlutterWindow::~FlutterWindow() {}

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
  std::error_code read_error;
  dark_icon_ = std::filesystem::is_regular_file(dark_icon_file_, read_error);
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "cn.clovertap/desktop", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name()=="ready") {
      dart_ready_=true; result->Success(flutter::EncodableValue(queued_pair_)); queued_pair_=false;
    } else if (call.method_name() == "getDarkIcon") {
      result->Success(flutter::EncodableValue(dark_icon_));
    } else if (call.method_name() == "setDarkIcon") {
      const auto* value = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      if (!value) {
        result->Error("argument", "Expected a boolean");
        return;
      }
      // Like desktop-theme-minimal, the preference belongs to this state directory.
      std::error_code error;
      if (*value) {
        std::filesystem::create_directories(dark_icon_file_.parent_path(), error);
        if (!error) {
          HANDLE file = CreateFileW(dark_icon_file_.c_str(), GENERIC_WRITE, FILE_SHARE_READ,
                                    nullptr, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
          if (file != INVALID_HANDLE_VALUE) CloseHandle(file);
          else error.assign(static_cast<int>(GetLastError()), std::system_category());
        }
      } else {
        std::filesystem::remove(dark_icon_file_, error);
      }
      if (error) {
        result->Error("icon_preference", "Could not save the icon preference");
        return;
      }
      dark_icon_ = *value;
      UpdateWindowIcons();
      UpdateTray(NIM_MODIFY);
      result->Success();
    } else if (call.method_name()=="hide") {
      ShowWindow(GetHandle(),SW_HIDE); result->Success();
    } else if (call.method_name()=="exit") {
      result->Success(); PostMessageW(GetHandle(),WM_APP+94,0,0);
    } else if (call.method_name()=="open") {
      const auto* arg=call.arguments();
      const auto* text=arg ? std::get_if<std::string>(arg) : nullptr;
      if(!text || text->rfind("https://",0)!=0) {result->Success(flutter::EncodableValue(false)); return;}
      int len=MultiByteToWideChar(CP_UTF8,0,text->c_str(),-1,nullptr,0);
      std::wstring wide(static_cast<size_t>(len),L'\0');
      MultiByteToWideChar(CP_UTF8,0,text->c_str(),-1,wide.data(),len);
      result->Success(flutter::EncodableValue(reinterpret_cast<INT_PTR>(ShellExecuteW(GetHandle(),L"open",wide.c_str(),nullptr,nullptr,SW_SHOWNORMAL))>32));
    } else result->NotImplemented();
  });
  UpdateWindowIcons();
  UpdateTray(NIM_ADD);
  auto signal_name=L"Local\\CloverTap.Flutter.Pair."+std::to_wstring(GetCurrentProcessId());
  pair_signal_=CreateEventW(nullptr,FALSE,FALSE,signal_name.c_str());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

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
  if(pair_signal_) {CloseHandle(pair_signal_);pair_signal_=nullptr;}
  NOTIFYICONDATAW n{}; n.cbSize=sizeof(n); n.hWnd=GetHandle(); n.uID=1;
  Shell_NotifyIconW(NIM_DELETE,&n);
  channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

HICON FlutterWindow::LoadAppIcon(bool small_icon) const {
  const auto resource = MAKEINTRESOURCEW(dark_icon_ ? IDI_APP_ICON_BLACK : IDI_APP_ICON);
  return static_cast<HICON>(LoadImageW(
      GetModuleHandleW(nullptr), resource, IMAGE_ICON,
      GetSystemMetrics(small_icon ? SM_CXSMICON : SM_CXICON),
      GetSystemMetrics(small_icon ? SM_CYSMICON : SM_CYICON), LR_SHARED));
}

void FlutterWindow::UpdateWindowIcons() {
  SendMessageW(GetHandle(), WM_SETICON, ICON_BIG, reinterpret_cast<LPARAM>(LoadAppIcon(false)));
  SendMessageW(GetHandle(), WM_SETICON, ICON_SMALL, reinterpret_cast<LPARAM>(LoadAppIcon(true)));
}

void FlutterWindow::UpdateTray(DWORD operation) {
  NOTIFYICONDATAW n{}; n.cbSize=sizeof(n); n.hWnd=GetHandle(); n.uID=1;
  n.uFlags=NIF_ICON|NIF_MESSAGE|NIF_TIP; n.uCallbackMessage=WM_APP+91;
  n.hIcon=LoadAppIcon(true);
  wcscpy_s(n.szTip,L"三叶窗 · CloverTap");
  Shell_NotifyIconW(operation,&n);
}
void FlutterWindow::Restore(bool pair) {
  ShowWindow(GetHandle(),SW_RESTORE); SetForegroundWindow(GetHandle());
  if(pair) {
    if(pair_signal_ && SetEvent(pair_signal_)) return;
    if(dart_ready_) channel_->InvokeMethod("pair",nullptr);
    else queued_pair_=true;
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  static const UINT taskbar=RegisterWindowMessageW(L"TaskbarCreated");
  if(message==taskbar) {UpdateTray(NIM_ADD); return 0;}
  if(message==WM_CLOSE || (message==WM_SYSCOMMAND && (wparam&0xfff0)==SC_MINIMIZE)) {ShowWindow(hwnd,SW_HIDE); return 0;}
  if(message==WM_APP+90) {Restore(wparam!=0); return 0;}
  if(message==WM_APP+94) {DestroyWindow(hwnd); return 0;}
  if(message==WM_APP+91) {
    if(lparam==WM_LBUTTONDBLCLK) Restore(false);
    if(lparam==WM_RBUTTONUP) {
      HMENU menu=CreatePopupMenu(); AppendMenuW(menu,MF_STRING,1,L"打开三叶窗");
      AppendMenuW(menu,MF_STRING,2,L"远程配对"); AppendMenuW(menu,MF_SEPARATOR,0,nullptr);
      AppendMenuW(menu,MF_STRING,3,L"退出三叶窗");
      POINT p{}; GetCursorPos(&p); SetForegroundWindow(hwnd);
      int selected=TrackPopupMenu(menu,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,hwnd,nullptr);
      DestroyMenu(menu);
      if(selected==1 || selected==2) Restore(selected==2);
      if(selected==3) DestroyWindow(hwnd);
    }
    return 0;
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
