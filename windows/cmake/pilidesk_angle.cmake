# media_kit_video 42ad16c3, Windows only. Keep the upstream checkout pristine.
# This pbuffer is a render target. Flutter reads its separate shared D3D
# texture via CopyResource, never through an EGL texture sampler. Binding its
# back buffer for sampling can keep the resized pbuffer from becoming current.
function(pilidesk_fix_angle_surface)
  set(plugin media_kit_video_plugin)
  get_target_property(dir ${plugin} SOURCE_DIR)
  get_target_property(sources ${plugin} SOURCES)
  set(input "${dir}/angle_surface_manager.cc")
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${input}")
  file(READ "${input}" source)
  string(REPLACE "\r\n" "\n" source "${source}")
  string(SHA256 original "${source}")
  if(NOT original STREQUAL "04eadbea88ce1d825a732c8ea96f9557bb19c275330f4abf7836950e7efd2e2a")
    message(FATAL_ERROR "Review the pinned media_kit_video ANGLE surface patch before upgrading")
  endif()
  set(unbind "eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);")
  string(REPLACE "eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, context_);"
    "${unbind}" source "${source}")
  string(REPLACE "eglReleaseTexImage(display_, surface_, EGL_BACK_BUFFER);"
    "${unbind}" source "${source}")
  string(REPLACE "      EGL_TEXTURE_TARGET, EGL_TEXTURE_2D, EGL_TEXTURE_FORMAT, EGL_TEXTURE_RGBA,"
    "" source "${source}")
  string(REPLACE [=[  GLuint t;
  glGenTextures(1, &t);
  glBindTexture(GL_TEXTURE_2D, t);
  eglBindTexImage(display_, surface_, EGL_BACK_BUFFER);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
]=] "" source "${source}")
  string(SHA256 patched "${source}")
  if(NOT patched STREQUAL "f663d7d8e9be886014b9d2470cd8ad886511f44e7381d3395fd3b707ec77748b")
    message(FATAL_ERROR "Unexpected Windows ANGLE surface patch result")
  endif()
  set(output "${CMAKE_CURRENT_BINARY_DIR}/pilidesk_angle_surface.cc")
  set(previous "")
  if(EXISTS "${output}")
    file(READ "${output}" generated)
    string(REPLACE "\r\n" "\n" generated "${generated}")
    string(SHA256 previous "${generated}")
  endif()
  if(NOT previous STREQUAL patched)
    file(WRITE "${output}" "${source}")
  endif()
  list(FILTER sources EXCLUDE REGEX "(^|/)angle_surface_manager[.]cc$")
  set_property(TARGET ${plugin} PROPERTY SOURCES "${sources};${output}")
  target_include_directories(${plugin} PRIVATE "${dir}")
endfunction()
pilidesk_fix_angle_surface()
