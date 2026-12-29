#pragma once

#include <string_view>

namespace pilidesk {
inline wchar_t LowerAscii(wchar_t c) noexcept {
  return c >= L'A' && c <= L'Z' ? static_cast<wchar_t>(c + (L'a' - L'A')) : c;
}
inline bool StartsAscii(std::wstring_view value, std::wstring_view prefix) noexcept {
  if (value.size() < prefix.size()) return false;
  for (std::size_t i = 0; i < prefix.size(); ++i) {
    if (LowerAscii(value[i]) != LowerAscii(prefix[i])) return false;
  }
  return true;
}
inline bool IsWebViewNavigationAllowed(std::wstring_view uri, bool main_frame) noexcept {
  // WebView2 supplies its canonical navigation URI. Prevent external/local
  // schemes before the Dart/CDP request callback, which only sees network
  // document requests. Do not reinterpret ambiguous backslashes or userinfo.
  for (wchar_t c : uri) {
    if (c <= 0x1f || c == 0x7f || c == L'\\') return false;
  }
  std::size_t prefix = 0;
  if (StartsAscii(uri, L"https://")) prefix = 8;
  else if (StartsAscii(uri, L"http://")) prefix = 7;
  if (prefix != 0) {
    const auto tail = uri.substr(prefix);
    const auto authority = tail.substr(0, tail.find_first_of(L"/?#"));
    return !authority.empty() && authority.front() != L':' &&
        authority.find_first_of(L"@ ") == std::wstring_view::npos;
  }
  if (uri.size() == 11 && StartsAscii(uri, L"about:blank")) return true;
  return !main_frame &&
      (StartsAscii(uri, L"data:") || StartsAscii(uri, L"blob:"));
}
inline bool IsTrustedNoteDocument(std::wstring_view uri) noexcept {
  constexpr std::wstring_view origin = L"https://www.bilibili.com/";
  if (!IsWebViewNavigationAllowed(uri, true) || !StartsAscii(uri, origin)) return false;
  auto path = uri.substr(origin.size() - 1);
  constexpr std::wstring_view note = L"/h5/note-app";
  if (path.substr(0, note.size()) != note) return false;
  return path.size() == note.size() || path[note.size()] == L'/' ||
      path[note.size()] == L'?' || path[note.size()] == L'#';
}
}  // namespace pilidesk
