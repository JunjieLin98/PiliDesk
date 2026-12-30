#include <windows.h>

#include <cassert>
#include <cstdio>
#include <filesystem>
#include <string>

#include "launch_policy.h"

int wmain(int argc, wchar_t** argv) {
  assert(argc == 2);
  const std::filesystem::path fixture = argv[1];
  const auto before = PiliDeskApplicationDataDirectory();
  assert(before && std::filesystem::path(*before).is_absolute());
  assert(std::filesystem::path(*before).filename() == L"data");
  const auto original = std::filesystem::current_path();
  std::filesystem::current_path(fixture.parent_path());
  assert(PiliDeskApplicationDataDirectory() == before);

  // Harmless test DLL exists only in a different current directory. Prove
  // default lookup actually sees it before enabling the production policy.
  HMODULE raw = ::LoadLibraryW(fixture.filename().c_str());
  assert(raw);
  assert(::FreeLibrary(raw));
  assert(!::GetModuleHandleW(fixture.filename().c_str()));
  assert(PiliDeskConfigureDllSearch());
  assert(!::LoadLibraryW(fixture.filename().c_str()));
  // Explicit trusted absolute paths remain usable, unlike default CWD lookup.
  HMODULE explicit_load = ::LoadLibraryW(fixture.c_str());
  assert(explicit_load);
  assert(::FreeLibrary(explicit_load));

  // Flutter's native-assets manifest describes the bare cnativeapi.dll as
  // absolute. An uncached altered-search lookup can fail with Win32 error 87.
  // Require a retained module even on hosts where bare lookup happens to work.
  assert(PiliDeskPreloadWindowApi());
  assert(!::LoadLibraryW(fixture.filename().c_str()));
  const auto pinned = ::GetModuleHandleW(L"cnativeapi.dll");
  const auto ffi = ::LoadLibraryExW(L"cnativeapi.dll", nullptr,
                                   LOAD_WITH_ALTERED_SEARCH_PATH);
  if (!ffi) {
    const auto error = ::GetLastError();
    std::fprintf(stderr, "Native asset lookup failed: %lu\n", error);
    return 2;
  }
  if (!pinned || ffi != pinned) {
    std::fprintf(stderr, "Native asset was not bound before Dart startup\n");
    return 3;
  }
  assert(::GetProcAddress(ffi, "native_window_manager_get_current"));
  const auto expected =
      std::filesystem::path(*before).parent_path() / L"cnativeapi.dll";
  assert(::GetModuleHandleW(expected.c_str()) == pinned);
  assert(::FreeLibrary(ffi));
  assert(::GetModuleHandleW(L"cnativeapi.dll") == pinned);
  std::filesystem::current_path(original);
  return 0;
}
