#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

#include <cstdio>
#include <cstring>
#include <dxgi1_4.h>
#include <wrl/client.h>

namespace {

// Opt in for a local, redirected QA run. Never persist window pixels, paths,
// identifiers, account state or diagnostics in ordinary sessions.
bool TraceEnabled() {
  wchar_t value[2]{};
  return GetEnvironmentVariableW(L"PILIDESK_DXGI_TRACE", value, 2) == 1 &&
         value[0] == L'1' &&
         GetFileType(GetStdHandle(STD_ERROR_HANDLE)) == FILE_TYPE_DISK;
}

std::wstring GraphicsInfo(flutter::FlutterEngine* engine, HWND window,
                          const char* event) {
  const bool help = std::strcmp(event, "help") == 0;
  const bool trace = TraceEnabled();
  if (!help && !trace) return {};
  Microsoft::WRL::ComPtr<IDXGIAdapter> adapter;
  Microsoft::WRL::ComPtr<IDXGIAdapter3> dxgi;
  const bool found = engine->GetGraphicsAdapter(adapter.GetAddressOf());
  const HRESULT qi = found && adapter ? adapter.As(&dxgi) : E_NOINTERFACE;
  DXGI_QUERY_VIDEO_MEMORY_INFO local{}, shared{};
  const HRESULT local_hr = SUCCEEDED(qi)
      ? dxgi->QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &local)
      : qi;
  const HRESULT shared_hr = SUCCEEDED(qi)
      ? dxgi->QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_NON_LOCAL, &shared)
      : qi;
  if (trace) {
    RECT rect{};
    GetClientRect(window, &rect);
    char line[480]{};
    const int length = sprintf_s(
        line, "PiliDeskDXGI event=%s tick=%llu client=%ldx%ld adapter=%d "
              "qi=%08lx local_hr=%08lx usage=%llu budget=%llu "
              "nonlocal_hr=%08lx shared=%llu shared_budget=%llu\r\n",
        event, GetTickCount64(), rect.right, rect.bottom, found ? 1 : 0,
        static_cast<unsigned long>(qi), static_cast<unsigned long>(local_hr),
        local.CurrentUsage, local.Budget, static_cast<unsigned long>(shared_hr),
        shared.CurrentUsage, shared.Budget);
    DWORD written = 0;
    if (length > 0) WriteFile(GetStdHandle(STD_ERROR_HANDLE), line,
                               static_cast<DWORD>(length), &written, nullptr);
  }
  if (!help || FAILED(local_hr)) return {};
  constexpr UINT64 mib = 1024 * 1024;
  return L"\n\n本进程本地图形内存占用 / 预算（MiB）：" +
         std::to_wstring(local.CurrentUsage / mib) + L" / " +
         std::to_wstring(local.Budget / mib);
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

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

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  auto* engine = flutter_controller_->engine();
  const auto window = GetHandle();
  presentation_.Start(
      window, flutter_controller_->view()->GetNativeWindow(),
      [engine, window](const char* event) {
        return GraphicsInfo(engine, window, event);
      },
      [this]() { flutter_controller_->ForceRedraw(); });
  if (TraceEnabled()) {
    trace_sizes_remaining_ = 8;
    GraphicsInfo(engine, window, "created");
    engine->SetNextFrameCallback([engine, window]() {
      GraphicsInfo(engine, window, "frame_callback");
    });
  }

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  presentation_.Stop();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (presentation_.Handle(message, wparam, lparam)) return 0;
  if (message == WM_SIZE && flutter_controller_ && trace_sizes_remaining_ > 0) {
    --trace_sizes_remaining_;
    GraphicsInfo(flutter_controller_->engine(), hwnd, "resize");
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
      if (flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
