#include "presentation.h"

#include <initguid.h>
#include <powersetting.h>

#include <utility>

namespace pilidesk {
namespace {

constexpr UINT kHelp = 0x1E20;  // Application system menu IDs below SC_SIZE.
constexpr wchar_t kTitle[] = L"PiliDesk · 画面显示帮助";

// The confirmed failure left the entire visible Flutter client pure white.
// Check only our foreground child. Keep no colors, image or window data.
// Inconclusive results, including an occluding popup, never trigger help.
Sample CheckClient(HWND window, HWND view) {
  RECT r{};
  if (!IsWindowVisible(view) || IsIconic(window) ||
      GetForegroundWindow() != window || !IsChild(window, view) ||
      !GetClientRect(view, &r) || r.right < 160 || r.bottom < 120) {
    return Sample::kUnknown;
  }
  HDC dc = GetDC(view);
  if (!dc) return Sample::kUnknown;
  Sample sample = Sample::kWhite;
  constexpr int points[][2] = {{10, 3}, {50, 3}, {90, 3}, {8, 18},
                               {75, 25}, {52, 50}, {12, 65}, {84, 91}};
  for (const auto& point : points) {
    int x = r.right * point[0] / 100;
    int y = r.bottom * point[1] / 100;
    POINT p{x, y};
    if (!ClientToScreen(view, &p) || WindowFromPoint(p) != view ||
        GetForegroundWindow() != window) {
      sample = Sample::kUnknown;
      break;
    }
    COLORREF pixel = GetPixel(dc, x, y);
    if (pixel != RGB(255, 255, 255)) {
      sample = pixel == CLR_INVALID ? Sample::kUnknown : Sample::kOther;
      break;
    }
  }
  ReleaseDC(view, dc);
  return sample;
}
}  // namespace

void Presentation::Start(HWND window, HWND view, Diagnostics diagnostics,
                         std::function<void()> redraw) {
  window_ = window;
  view_ = view;
  diagnostics_ = std::move(diagnostics);
  redraw_ = std::move(redraw);
  if (HMENU menu = GetSystemMenu(window_, FALSE)) {
    InsertMenuW(menu, SC_CLOSE, MF_BYCOMMAND | MF_STRING, kHelp,
                L"画面空白？显示帮助(&H)");
  }
  display_ = RegisterPowerSettingNotification(
      window_, &GUID_SESSION_DISPLAY_STATUS, DEVICE_NOTIFY_WINDOW_HANDLE);
  SetTimer(window_, timer(), 5500, nullptr);
}

void Presentation::Stop() {
  if (display_) UnregisterPowerSettingNotification(display_);
  display_ = nullptr;
  if (window_) KillTimer(window_, timer());
  window_ = nullptr;
  view_ = nullptr;
}

void Presentation::Offer() {
  if (!window_ || showing_) return;
  KillTimer(window_, timer());
  showing_ = true;
  std::wstring detail = diagnostics_("help");
  const std::wstring message =
      L"如果窗口仍然空白，可先降低其他应用的图形负载，再点“重试”刷新画面。\n\n"
      L"重试只请求重绘一次，保留当前页面和播放进度。点“取消”可以继续使用，"
      L"稍后可右键单击标题栏，选择“画面空白？显示帮助”。" + detail;
  int choice = MessageBoxW(window_, message.c_str(), kTitle,
                           MB_RETRYCANCEL | MB_ICONINFORMATION);
  showing_ = false;
  if (window_ && choice == IDRETRY) {
    diagnostics_("redraw");
    watch_.RedrawRequested();
    redraw_();
    if (window_ && watch_.active()) SetTimer(window_, timer(), 2600, nullptr);
  }
}

bool Presentation::Handle(UINT message, WPARAM param, LPARAM data) {
  if (!window_) return false;
  if (message == WM_POWERBROADCAST && param == PBT_POWERSETTINGCHANGE && data) {
    auto* setting = reinterpret_cast<const POWERBROADCAST_SETTING*>(data);
    if (IsEqualGUID(setting->PowerSetting, GUID_SESSION_DISPLAY_STATUS) &&
        setting->DataLength == sizeof(DWORD)) {
      DWORD state;
      memcpy(&state, setting->Data, sizeof(state));
      if (watch_.SetDisplay(state != 0)) {
        SetTimer(window_, timer(), 5500, nullptr);
      } else if (!state) {
        KillTimer(window_, timer());
      }
    }
    return false;  // Let Flutter and power-aware plugins receive the broadcast.
  }
  if (message == WM_SYSCOMMAND && (param & 0xFFF0) == kHelp) {
    Offer();
    return true;
  }
  if (message != WM_TIMER || param != timer()) return false;
  KillTimer(window_, timer());
  if (showing_ || !watch_.active()) return true;
  auto sample = CheckClient(window_, view_);
  diagnostics_(sample == Sample::kWhite ? "white" :
               sample == Sample::kOther ? "nonwhite" : "inconclusive");
  switch (watch_.Observe(sample)) {
    case Action::kSample:
      SetTimer(window_, timer(), 2600, nullptr);
      break;
    case Action::kOffer:
      Offer();
      break;
    case Action::kExplain:
      showing_ = true;
      MessageBoxW(window_, L"窗口仍可能是空白的。请先保存未发送的内容，"
          L"待图形负载降低后手动重新打开 PiliDesk。应用不会自动退出或重复重试。",
          kTitle, MB_OK | MB_ICONINFORMATION);
      showing_ = false;
      break;
    case Action::kStop:
      break;
  }
  return true;
}

}  // namespace pilidesk
