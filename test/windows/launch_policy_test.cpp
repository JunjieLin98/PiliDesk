#include <windows.h>

#include <cassert>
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
  std::filesystem::current_path(original);
  return 0;
}
