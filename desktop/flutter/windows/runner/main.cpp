#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <shellapi.h>
#include <filesystem>
#include <algorithm>
#include <cwctype>

#include "flutter_window.h"
#include "utils.h"

std::wstring instance_key;
constexpr UINT kRestoreClover = WM_APP + 90;
static BOOL CALLBACK FindManager(HWND window, LPARAM data) {
  if (GetPropW(window, instance_key.c_str())) {
    *reinterpret_cast<HWND*>(data) = window;
    return FALSE;
  }
  return TRUE;
}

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

  int count = 0;
  LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &count);
  wchar_t local[32768]{};
  GetEnvironmentVariableW(L"LOCALAPPDATA", local, 32768);
  std::filesystem::path state = std::filesystem::path(local) / L"AgentMonitor";
  bool pair = false;
  for (int i=1; i<count; ++i) {
    if (wcscmp(argv[i], L"--state-dir")==0 && i+1<count) state=argv[++i];
    else if (wcscmp(argv[i],L"--pair")==0 || wcscmp(argv[i],L"--pair-remote")==0) pair=true;
  }
  LocalFree(argv);
  auto key=std::filesystem::absolute(state).lexically_normal().wstring();
  std::transform(key.begin(),key.end(),key.begin(),[](wchar_t c){return static_cast<wchar_t>(std::towlower(c));});
  unsigned long long hash=14695981039346656037ULL;
  for (auto c:key) {hash^=static_cast<unsigned int>(c); hash*=1099511628211ULL;}
  instance_key=L"CloverTap.Windows."+std::to_wstring(hash);
  HANDLE mutex=CreateMutexW(nullptr,FALSE,(L"Local\\"+instance_key).c_str());
  if (mutex && GetLastError()==ERROR_ALREADY_EXISTS) {
    HWND existing=nullptr;
    for(int i=0; i<60 && !existing; ++i) {EnumWindows(FindManager,reinterpret_cast<LPARAM>(&existing)); if(!existing) Sleep(75);}
    if(existing) {
      DWORD pid=0; GetWindowThreadProcessId(existing,&pid); AllowSetForegroundWindow(pid);
      PostMessageW(existing,kRestoreClover,pair ? 1 : 0,0);
    }
    CloseHandle(mutex); return EXIT_SUCCESS;
  }
  wchar_t exe[32768]{};
  GetModuleFileNameW(nullptr,exe,32768);
  flutter::DartProject project((std::filesystem::path(exe).parent_path()/L"data").wstring());

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, state);
  Win32Window::Point origin(64, 48);
  Win32Window::Size size(1120, 760);
  if (!window.Create(L"CloverTap", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);
  SetPropW(window.GetHandle(),instance_key.c_str(),reinterpret_cast<HANDLE>(1));

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if(mutex) CloseHandle(mutex);
  return EXIT_SUCCESS;
}
