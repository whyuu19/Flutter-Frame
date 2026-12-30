cmake_minimum_required(VERSION 3.22.1)
project(flutter_frame_native_renderer LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

add_library(flutter_frame_cpu_core STATIC
  cpu_reference_renderer.cpp
)
set_target_properties(flutter_frame_cpu_core PROPERTIES
  POSITION_INDEPENDENT_CODE ON
)
target_compile_options(flutter_frame_cpu_core PRIVATE
  -Wall -Wextra -Wpedantic
)

if(ANDROID)
  add_library(flutter_frame_renderer SHARED
    native_renderer_jni.cpp
    gles_renderer.cpp
  )
  target_compile_options(flutter_frame_renderer PRIVATE
    -Wall -Wextra -Wpedantic
  )
  target_link_libraries(flutter_frame_renderer PRIVATE
    flutter_frame_cpu_core
    android
    EGL
    GLESv3
    log
  )
endif()

option(FLUTTER_FRAME_BUILD_NATIVE_TESTS
  "Build host-side tests for renderer and resource ownership" OFF)
if(FLUTTER_FRAME_BUILD_NATIVE_TESTS)
  if(ANDROID)
    message(FATAL_ERROR "Host renderer tests must be built with a host C++ toolchain.")
  endif()
  enable_testing()
  add_executable(cpu_reference_renderer_test
    tests/cpu_reference_renderer_test.cpp
  )
  target_link_libraries(cpu_reference_renderer_test PRIVATE
    flutter_frame_cpu_core
  )
  add_test(NAME cpu_reference_renderer_test
    COMMAND cpu_reference_renderer_test
  )

  add_executable(gpu_resource_manager_test
    tests/gpu_resource_manager_test.cpp
  )
  add_test(NAME gpu_resource_manager_test
    COMMAND gpu_resource_manager_test
  )
endif()
