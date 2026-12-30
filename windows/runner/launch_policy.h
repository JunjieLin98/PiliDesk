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

inline std::optional<std::wstring> PiliDeskExecutableDirectory() {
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
      return executable.substr(0, separator + 1);
    }
    if (size == 32768u) {
      break;
    }
    size = size > 16384u ? 32768u : size * 2;
  }
  return std::nullopt;
}

inline std::optional<std::wstring> PiliDeskApplicationDataDirectory() {
  auto directory = PiliDeskExecutableDirectory();
  if (directory) {
    *directory += L"data";
  }
  return directory;
}

// Flutter's Windows manifest marks the bare name cnativeapi.dll as absolute.
// With restricted search, the first altered-search lookup can fail with
// ERROR_INVALID_PARAMETER. Resolve the exact app-local file before Dart runs,
// with no CWD or PATH fallback, including for its dependencies.
inline bool PiliDeskPreloadWindowApi() {
  const auto directory = PiliDeskExecutableDirectory();
  if (!directory) {
    return false;
  }
  constexpr wchar_t name[] = L"cnativeapi.dll";
  const auto path = *directory + name;
  const HMODULE module = ::LoadLibraryExW(
      path.c_str(), nullptr,
      LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (!module) {
    return false;
  }
  if (::GetModuleHandleW(name) != module ||
      !::GetProcAddress(module, "native_window_manager_get_current")) {
    ::FreeLibrary(module);
    ::SetLastError(ERROR_INVALID_DLL);
    return false;
  }
  // Keep this reference for the process lifetime, including Dart teardown.
  return true;
}

#endif  // RUNNER_PILIDESK_LAUNCH_POLICY_H_
