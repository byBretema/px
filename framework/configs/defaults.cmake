# Defaults for own targets (included after deps).

set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(CMAKE_CXX_VISIBILITY_PRESET hidden)
set(CMAKE_VISIBILITY_INLINES_HIDDEN ON)

# No CMAKE_DEBUG_POSTFIX: a dep may build as another type (PX_DEPS_BUILD_TYPE, BUILD_TYPE), so names would mismatch.

# LTO in Release and RelWithDebInfo: px_make_* sets it on or off on each own
# target, so targets others make (Qt's resource objects) never inherit it.
set(__px_lto OFF)
if(PX_USE_LTO AND (__px_multi_config OR CMAKE_BUILD_TYPE MATCHES "^(Release|RelWithDebInfo)$"))
  include(CheckIPOSupported)
  check_ipo_supported(RESULT __ipo_supported OUTPUT __ipo_error)
  if(__ipo_supported)
    set(__px_lto ON)
  else()
    message(WARNING "IPO/LTO requested but not supported: ${__ipo_error}")
  endif()
endif()

# C++20 module scanning costs a step per source: own targets scan only when
# they have module units or link a lib that exports some (__px_cxx_modules,
# at the end of configure). A project's own setting wins.
if(NOT DEFINED CMAKE_CXX_SCAN_FOR_MODULES)
  set(CMAKE_CXX_SCAN_FOR_MODULES OFF)
endif()

# Every px project of the build, outermost first (__px_check_duplicate_archives).
set_property(GLOBAL APPEND PROPERTY __px_projects ${PROJECT_NAME})
cmake_language(EVAL CODE "cmake_language(DEFER CALL __px_targets_summary [[${PROJECT_NAME}]])")
if(APPLE)
  cmake_language(EVAL CODE "cmake_language(DEFER CALL __px_bundle_modules [[${PROJECT_NAME}]])")
endif()

# Generated headers (configure_file, file(CONFIGURE)): the source tree is
# read-only after px_post_project(), and every own target includes this.
set(PX_GENERATED_DIR "${PROJECT_BINARY_DIR}/px_generated")

# Relocatable installs. Windows needs none: DLLs install next to exes.
if(NOT DEFINED CMAKE_INSTALL_RPATH)
  if(APPLE)
    set(__px_origin "@loader_path")
  else()
    set(__px_origin "$ORIGIN")
  endif()
  file(RELATIVE_PATH __bin_to_lib "/${CMAKE_INSTALL_BINDIR}" "/${CMAKE_INSTALL_LIBDIR}")
  set(CMAKE_INSTALL_RPATH "${__px_origin}/${__bin_to_lib}" "${__px_origin}")
  set(__px_default_rpath ON)
endif()
