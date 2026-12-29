#ifndef PILIDESK_PRESENTATION_H_
#define PILIDESK_PRESENTATION_H_

#include <windows.h>
#include <functional>
#include <string>

#include "presentation_watch.h"

namespace pilidesk {

// Platform-thread only. The native system menu stays available even when
// Dart input and rendering are inaccessible. No capture or background polling.
class Presentation {
 public:
  using Diagnostics = std::function<std::wstring(const char*)>;
  void Start(HWND window, HWND view, Diagnostics diagnostics,
             std::function<void()> redraw);
  bool Handle(UINT message, WPARAM param, LPARAM data);
  void Stop();

 private:
  void Offer();
  UINT_PTR timer() const { return reinterpret_cast<UINT_PTR>(this); }

  HPOWERNOTIFY display_ = nullptr;
  HWND window_ = nullptr;
  HWND view_ = nullptr;
  bool showing_ = false;
  PresentationWatch watch_;
  Diagnostics diagnostics_;
  std::function<void()> redraw_;
};

}  // namespace pilidesk
#endif
