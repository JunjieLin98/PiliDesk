#ifndef RUNNER_PILIDESK_LAUNCH_POLICY_H_
#define RUNNER_PILIDESK_LAUNCH_POLICY_H_

#include <windows.h>

#include <optional>
#include <string>
#include <vector>

// Keep explicit DLL directories supported for legitimate plugin loaders but
// remove the caller's working directory and PATH from default dynamic lookup.
// Statically imported modules load before wWinMain; see the linker policy.
inline bool PiliDeskConfigureDllSearch() {
  return ::SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_DEFAULT_DIRS) != FALSE;
}

inline std::optional<std::wstring> PiliDeskApplicationDataDirectory() {
  for (DWORD size = MAX_PATH; size <= 32768u;) {
    std::vector<wchar_t> buffer(size);
    const DWORD written = ::GetModuleFileNameW(nullptr, buffer.data(), size);
    if (written == 0) {
      return std::nullopt;
    }
    if (written < size) {
      const std::wstring executable(buffer.data(), written);
      const auto separator = executable.find_last_of(L"\\/");
      if (separator == std::wstring::npos) {
        return std::nullopt;
      }
      return executable.substr(0, separator + 1) + L"data";
    }
    if (size == 32768u) {
      break;
    }
    size = size > 16384u ? 32768u : size * 2;
  }
  return std::nullopt;
}

#endif  // RUNNER_PILIDESK_LAUNCH_POLICY_H_
