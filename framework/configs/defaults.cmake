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
  get_property(__ipo_langs GLOBAL PROPERTY ENABLED_LANGUAGES)
  list(FILTER __ipo_langs INCLUDE REGEX "^(C|CXX|CUDA|Fortran)$")
  # C++'s answer holds for the C compiler of the same toolchain.
  foreach(__lang C CXX)
    get_filename_component(__ipo_${__lang} "${CMAKE_${__lang}_COMPILER}" DIRECTORY)
    string(APPEND __ipo_${__lang} " ${CMAKE_${__lang}_COMPILER_ID} ${CMAKE_${__lang}_COMPILER_VERSION} ${CMAKE_${__lang}_FLAGS}")
  endforeach()
  if(__ipo_C STREQUAL __ipo_CXX)
    list(REMOVE_ITEM __ipo_langs C)
  endif()
  check_ipo_supported(RESULT __ipo_supported OUTPUT __ipo_error LANGUAGES ${__ipo_langs})
  if(__ipo_supported)
    set(__px_lto ON)
    # Clang's linkers spell the ThinLTO cache dir their own way
    # (__px_lto_cache): lld and mold, LLVM's plugin (wild, bfd), Apple's,
    # lld-link. Tried by linking, once per compiler and linker: the project
    # may have set any.
    set(__px_thinlto_cache "")
    if(CMAKE_CXX_COMPILER_ID MATCHES "^(Apple)?Clang$")
      set(__flags "LINKER:--thinlto-cache-dir=" "LINKER:-plugin-opt=cache-dir=")
      if(APPLE)
        set(__flags "LINKER:-cache_path_lto,")
      elseif(MSVC)
        set(__flags "LINKER:/lldltocache:")
      endif()
      include(CheckLinkerFlag)
      string(MD5 __key "${CMAKE_CXX_COMPILER};${CMAKE_CXX_COMPILER_VERSION};${CMAKE_EXE_LINKER_FLAGS};${CMAKE_LINKER_TYPE}")
      set(CMAKE_REQUIRED_FLAGS "-flto=thin")
      foreach(__flag IN LISTS __flags)
        string(MAKE_C_IDENTIFIER "__px_${__flag}${__key}" __var)
        check_linker_flag(CXX "${__flag}px_lto" ${__var})
        if(${__var})
          set(__px_thinlto_cache "${__flag}")
          break()
        endif()
      endforeach()
      unset(CMAKE_REQUIRED_FLAGS)
    endif()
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
