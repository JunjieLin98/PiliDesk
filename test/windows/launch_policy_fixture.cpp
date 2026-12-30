#ifdef PILIDESK_WINDOW_API_FIXTURE
extern "C" __declspec(dllexport) unsigned long long
native_window_manager_get_current() {
  return 0;
}
#else
extern "C" __declspec(dllexport) int PiliDeskSearchFixtureValue() {
  return 7;
}
#endif
