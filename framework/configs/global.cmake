# Settings that also reach deps (included before them).

include(GNUInstallDirs)

# Static deps linkable into shared libs.
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# No LTO but on own targets, which px_make_* sets per target. Defined, so deps
# that turn their own on while it isn't (SVT-AV1) don't: a STATIC dep would be
# an LTO archive. Targets others make in own dirs (Qt's BIG_RESOURCES objects)
# get it off too.
if(NOT DEFINED CMAKE_INTERPROCEDURAL_OPTIMIZATION)
  set(CMAKE_INTERPROCEDURAL_OPTIMIZATION OFF)
endif()

# DLLs next to exes on Windows. The project's or a parent's choice wins, each
# on its own.
set(__out_dirs "")
foreach(__kind_dir "RUNTIME=bin=exes and DLLs" "LIBRARY=lib=shared libs" "ARCHIVE=lib=static libs")
  string(REPLACE "=" ";" __kind_dir "${__kind_dir}")
  list(GET __kind_dir 0 __kind)
  list(GET __kind_dir 1 __dir)
  list(GET __kind_dir 2 __what)
  set(__by "")
  if(CMAKE_${__kind}_OUTPUT_DIRECTORY)
    set(__by " (set before px_post_project)")
  else()
    set(CMAKE_${__kind}_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/${__dir}")
  endif()
  file(RELATIVE_PATH __dir "${CMAKE_BINARY_DIR}" "${CMAKE_${__kind}_OUTPUT_DIRECTORY}")
  if(__dir MATCHES "^\\.\\.")
    set(__dir "${CMAKE_${__kind}_OUTPUT_DIRECTORY}")
  endif()
  list(APPEND __out_dirs "${__what} -> ${__dir}/${__by}")
endforeach()
list(JOIN __out_dirs ", " __out_dirs)
px_log_status("Output dirs: ${__out_dirs}")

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
