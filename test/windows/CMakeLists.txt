cmake_minimum_required(VERSION 3.14)
project(PiliDeskNativeTests LANGUAGES CXX)
enable_testing()
add_executable(presentation_watch_test presentation_watch_test.cpp)
target_include_directories(presentation_watch_test PRIVATE ../../windows/runner)
target_compile_features(presentation_watch_test PRIVATE cxx_std_17)
if(MSVC)
  target_compile_options(presentation_watch_test PRIVATE /UNDEBUG)
else()
  target_compile_options(presentation_watch_test PRIVATE -UNDEBUG)
endif()
add_test(NAME presentation_watch COMMAND presentation_watch_test)

add_executable(webview_navigation_test webview_navigation_test.cpp)
target_include_directories(webview_navigation_test PRIVATE ../../windows/runner)
target_compile_features(webview_navigation_test PRIVATE cxx_std_17)
if(MSVC)
  target_compile_options(webview_navigation_test PRIVATE /UNDEBUG)
else()
  target_compile_options(webview_navigation_test PRIVATE -UNDEBUG)
endif()
add_test(NAME webview_navigation COMMAND webview_navigation_test)

# Headless native proof that default CWD DLL lookup is removed and the data
# directory remains anchored to the executable. The DLL is a benign fixture.
add_library(pilidesk_search_fixture SHARED launch_policy_fixture.cpp)
set_target_properties(pilidesk_search_fixture PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/untrusted"
  MSVC_RUNTIME_LIBRARY MultiThreaded$<$<CONFIG:Debug>:Debug>)
# Test-only app-local DLL. No production assets or SDK hooks are invoked.
add_library(pilidesk_window_api_fixture SHARED launch_policy_fixture.cpp)
target_compile_definitions(pilidesk_window_api_fixture PRIVATE PILIDESK_WINDOW_API_FIXTURE)
set_target_properties(pilidesk_window_api_fixture PROPERTIES
  OUTPUT_NAME cnativeapi PREFIX ""
  MSVC_RUNTIME_LIBRARY MultiThreaded$<$<CONFIG:Debug>:Debug>)
add_executable(launch_policy_test launch_policy_test.cpp)
target_include_directories(launch_policy_test PRIVATE ../../windows/runner)
target_compile_features(launch_policy_test PRIVATE cxx_std_17)
if(MSVC)
  target_compile_options(launch_policy_test PRIVATE /UNDEBUG)
  target_link_options(launch_policy_test PRIVATE "/DEPENDENTLOADFLAG:0xA00")
else()
  target_compile_options(launch_policy_test PRIVATE -UNDEBUG)
endif()
add_dependencies(launch_policy_test pilidesk_search_fixture pilidesk_window_api_fixture)
add_test(NAME launch_policy COMMAND launch_policy_test $<TARGET_FILE:pilidesk_search_fixture>)
