# flutter_inappwebview_windows 0bfa46df. Patch a private build copy only.
# No compositor, dispatcher or D3D device for clients that never embed a page.
function(pilidesk_webview)
  set(plugin flutter_inappwebview_windows_plugin)
  get_target_property(dir ${plugin} SOURCE_DIR)
  get_target_property(sources ${plugin} SOURCES)
  set(input "${dir}/in_app_webview/in_app_webview_manager.cpp")
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${input}")
  file(READ "${input}" source)
  string(REPLACE "\r\n" "\n" source "${source}")
  string(SHA256 original "${source}")
  if(NOT original STREQUAL "bf4f6f8041841af9923d20b08c3782159a3c7f5cc9e8fdb6ac8dbea57ac5b02d")
    message(FATAL_ERROR "Review WebView graphics lifetime before updating the plugin")
  endif()

  # Use the original STA/WinRT setup on the platform thread at first use.
  string(FIND "${source}" "    if (!rohelper_)" begin)
  string(FIND "${source}" "    windowClass_.lpszClassName" end)
  math(EXPR size "${end}-${begin}")
  string(SUBSTRING "${source}" ${begin} ${size} setup)
  string(REPLACE "${setup}" "" source "${source}")
  string(REPLACE "valid_ = graphics_context_->IsValid();"
    "valid_ = graphics_context_->IsValid() && compositor_ != nullptr;" setup "${setup}")
  string(REPLACE "      if (isSupported()) {" "      auto ensureGraphics = [this]() {
${setup}      };
      ensureGraphics();
      if (isSupported()) {" source "${source}")
  string(REPLACE "ABI::Windows::Graphics::Capture::IGraphicsCaptureSessionStatics*"
    "winrt::com_ptr<ABI::Windows::Graphics::Capture::IGraphicsCaptureSessionStatics>" source "${source}")
  string(REPLACE "(void**)&capture_session_statics" "capture_session_statics.put_void()" source "${source}")

  # PiliDesk uses a single Flutter engine. Drop the static COM objects after
  # the last view and before CoUninitialize, never in CRT static destructors.
  string(REPLACE "    UnregisterClass(windowClass_.lpszClassName, nullptr);"
    [=[    valid_ = false;
    compositor_ = nullptr;
    graphics_context_.reset();
    dispatcher_queue_controller_ = nullptr;
    rohelper_.reset();
    UnregisterClass(windowClass_.lpszClassName, nullptr);]=] source "${source}")
  string(SHA256 patched "${source}")
  if(NOT patched STREQUAL "3007c94680215c22f622134b38b95dc5be63322e08866809270ea204553e5587")
    message(FATAL_ERROR "Unexpected WebView patch output ${patched}")
  endif()
  set(output "${CMAKE_CURRENT_BINARY_DIR}/pilidesk_webview_manager.cpp")
  if(EXISTS "${output}")
    file(SHA256 "${output}" previous)
  endif()
  if(NOT previous STREQUAL patched)
    file(WRITE "${output}" "${source}")
  endif()
  list(FILTER sources EXCLUDE REGEX "(^|/)in_app_webview_manager[.]cpp$")
  set_property(TARGET ${plugin} PROPERTY SOURCES "${sources};${output}")
  target_include_directories(${plugin} PRIVATE "${dir}/in_app_webview")
  # WIL still checks HRESULTs and records line numbers, but not __FILE__.
  target_compile_definitions(${plugin} PRIVATE "$<$<CONFIG:Release>:RESULT_DIAGNOSTICS_LEVEL=2>")
endfunction()
pilidesk_webview()
