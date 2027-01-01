#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <shobjidl.h>
#include <shlobj.h>
#include <windows.h>

#include <algorithm>
#include <string>
#include <vector>

#include "../shared/beta_maintenance_gate.h"
#include "Velopack.h"
#include "flutter_window.h"
#include "single_instance.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  std::vector<std::string> command_line_arguments = GetCommandLineArguments();
#if BSL_MARKET_TRIAL && !defined(BSL_LOCAL_BETA)
  PWSTR local = nullptr;
  if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, KF_FLAG_DEFAULT, nullptr,
                                  &local)) || !local) return EXIT_FAILURE;
  const std::wstring trial = std::wstring(local) + L"\\BSL Lantern 9 Trial 20261222";
  CoTaskMemFree(local);
  if (!SetEnvironmentVariableW(L"BSL_DOCUMENTS_DIR", (trial + L"\\Data").c_str()) ||
      !SetEnvironmentVariableW(L"LOCALAPPDATA", (trial + L"\\Local").c_str()) ||
      !SetEnvironmentVariableW(L"APPDATA", (trial + L"\\Roaming").c_str())) {
    return EXIT_FAILURE;
  }
#endif
  // An inherited browser-profile override must not redirect this application.
  // Each embedded surface chooses its
  // own isolated profile; this changes only the current process environment.
  ::SetEnvironmentVariableW(L"WEBVIEW2_USER_DATA_FOLDER", nullptr);
  const bool reference_mode =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                "--reference") != command_line_arguments.end();

  // Keep Velopack's install/update hooks ahead of ordinary UI routing.
  // Reference helpers are independent and never claim the primary window.
  if (!reference_mode && !BSL_MARKET_TRIAL) {
    vpkc_app_set_auto_apply_on_startup(false);
    vpkc_app_run(nullptr);
  }
#if defined(BSL_LOCAL_BETA)
  bsl::windows::SingleInstance single_instance(
      bsl::windows::SingleInstance::kLocalBetaIdentity);
#elif BSL_MARKET_TRIAL
  bsl::windows::SingleInstance single_instance(L"BlackSpiritLife.MarketTrial.v13");
#else
  bsl::windows::SingleInstance single_instance;
#endif
  if (!reference_mode) {
    const auto result = single_instance.AcquireOrActivate();
    if (result == bsl::windows::SingleInstance::Result::forwarded) {
      return EXIT_SUCCESS;
    }
    if (result != bsl::windows::SingleInstance::Result::primary) {
      MessageBoxW(nullptr,
                  L"Black Spirit Life is still opening or closing. Try again in a moment.",
                  L"Black Spirit Life", MB_OK | MB_ICONINFORMATION);
      return EXIT_FAILURE;
    }
    // Resolve Windows' redirected Documents folder, never USERPROFILE guessing
    // or an inherited override. Every compatible build uses this same root.
#if !BSL_MARKET_TRIAL || defined(BSL_LOCAL_BETA)
    PWSTR documents = nullptr;
    if (FAILED(SHGetKnownFolderPath(FOLDERID_Documents, KF_FLAG_DEFAULT, nullptr,
                                  &documents)) || documents == nullptr) {
      MessageBoxW(nullptr, L"Your Documents folder could not be found. No saved data was opened.",
                  L"Black Spirit Life", MB_OK | MB_ICONERROR);
      return EXIT_FAILURE;
    }
    const BOOL set = SetEnvironmentVariableW(L"BSL_DOCUMENTS_DIR", documents);
    CoTaskMemFree(documents);
    if (!set) return EXIT_FAILURE;
#endif
  }

  bsl::windows::BetaMaintenanceGate startup_gate;
  if (!reference_mode) {
    // Velopack lifecycle hooks and the maintenance gate belong to the primary
    // application only. The standalone-compatible Minigame Helper is an
    // independent child process and never owns or updates application files.
    std::wstring maintenance_error;
    if (!startup_gate.TryAcquire(&maintenance_error)) {
      MessageBoxW(nullptr, maintenance_error.c_str(), L"Black Spirit Life",
                  MB_OK | MB_ICONINFORMATION);
      return EXIT_FAILURE;
    }
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  if (reference_mode) {
    ::SetCurrentProcessExplicitAppUserModelID(
        L"BlackSpiritLife.BdoGatheringCompanion");
  }

  flutter::DartProject project(L"data");
  // The resource map composites a large tiled surface, route network, and
  // retained marker layers. Prefer a discrete/high-performance GPU when one
  // exists; Flutter safely falls back on single-GPU and integrated systems.
  project.set_gpu_preference(flutter::GpuPreference::HighPerformancePreference);

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, reference_mode);
  Win32Window::Point origin(10, 10);
  // Keep the established 75:47 desktop composition while giving the map and
  // planner a little more room on first launch. The 1200x752 resize floor in
  // flutter_window.cpp remains unchanged for smaller displays.
  Win32Window::Size size(reference_mode ? 540 : 1575,
                         reference_mode ? 620 : 987);
#if defined(BSL_LOCAL_BETA)
  constexpr auto title = L"Black Spirit Life - Beta";
#elif BSL_MARKET_TRIAL
  constexpr auto title = L"Black Spirit Life - Lantern 9 Trial";
#else
  constexpr auto title = L"Black Spirit Life";
#endif
  if (!window.Create(reference_mode ? L"Minigame Helper" : title,
                     origin, size, reference_mode)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);
  if (!reference_mode && !single_instance.AttachWindow(window.GetHandle())) {
    return EXIT_FAILURE;
  }
  // The process is now visible with its final executable path. Releasing the
  // startup gate lets maintenance acquire it and then reliably discover this
  // running planner before Velopack is allowed to replace application files.
  if (!reference_mode) startup_gate.Release();

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
