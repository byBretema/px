# Settings that also reach deps (included before them).

include(GNUInstallDirs)

# Static deps linkable into shared libs.
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# DLLs next to exes on Windows. The project's or a parent's choice wins, each
# on its own.
foreach(__kind_dir RUNTIME=bin LIBRARY=lib ARCHIVE=lib)
  string(REPLACE "=" ";" __kind_dir "${__kind_dir}")
  list(GET __kind_dir 0 __kind)
  list(GET __kind_dir 1 __dir)
  if(NOT CMAKE_${__kind}_OUTPUT_DIRECTORY)
    set(CMAKE_${__kind}_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/${__dir}")
  endif()
endforeach()

# Clang's ASan on Windows rejects the debug CRT (/MDd, /MTd), and every
# object must use the same CRT: the release one for the whole tree, deps too.
if(PX_ENABLE_ASAN AND CMAKE_CXX_COMPILER_ID STREQUAL "Clang" AND CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC")
  if(NOT CMAKE_MSVC_RUNTIME_LIBRARY OR CMAKE_MSVC_RUNTIME_LIBRARY MATCHES "DLL")
    set(CMAKE_MSVC_RUNTIME_LIBRARY MultiThreadedDLL)
  else()
    set(CMAKE_MSVC_RUNTIME_LIBRARY MultiThreaded)
  endif()
  px_log_status("CRT              -> ${CMAKE_MSVC_RUNTIME_LIBRARY} (Clang ASan rejects the debug CRT)")
endif()
