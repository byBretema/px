# User options.

option(PX_USE_CCACHE           "Enable ccache build caching"       ON )
option(PX_USE_MOLD             "Use mold linker"                   ON )
option(PX_USE_COMPILE_COMMANDS "compile_commands.json at the root" ON )
option(PX_USE_CLANG_TIDY       "clang-tidy on own targets"         OFF)

option(PX_ENABLE_ASAN  "Enable address sanitizer"             OFF)
option(PX_ENABLE_UBSAN "Enable undefined behaviour sanitizer" OFF)
option(PX_ENABLE_TSAN  "Enable thread sanitizer"              OFF)
option(PX_ENABLE_MSAN  "Enable memory sanitizer (Clang)"      OFF)
option(PX_ENABLE_LSAN  "Enable leak sanitizer"                OFF)

option(PX_ENABLE_COVERAGE "Test coverage of own targets (coverage target)" OFF)

option(PX_ENABLE_HARDENING      "Abort on memory bugs (fortify, stack protector, ...)" ON )
option(PX_ENABLE_STL_ASSERTIONS "Standard library bounds checks beyond Debug"         OFF)

option(PX_WARNINGS_AS_ERRORS "Treat compiler warnings as errors" OFF)
set(PX_WARNINGS strict CACHE STRING "Warnings of own targets: strict (px's set) or baseline (-Wall -Wextra -Wpedantic; /W4)")
set_property(CACHE PX_WARNINGS PROPERTY STRINGS strict baseline)
option(PX_USE_LTO     "LTO in Release and RelWithDebInfo" ON )


set(PX_DEPS_DIR        "$ENV{PX_DEPS_DIR}" CACHE PATH   "Where dependency sources are fetched")
set(PX_DEPS_BUILD_TYPE "Release"        CACHE STRING "Build type of dependencies (single-config generators only)")

if(NOT PX_DEPS_DIR)
  set(PX_DEPS_DIR "${CMAKE_SOURCE_DIR}/.deps" CACHE PATH "" FORCE)
endif()


set_property(CACHE PX_DEPS_BUILD_TYPE PROPERTY STRINGS Debug Release RelWithDebInfo MinSizeRel)

# Checks requested (-D, or px's --strict/--asan/...). They stay in the cache
# until set again; sanitizers.cmake rejects bad combinations.
set(__checks "")
foreach(__check ASAN UBSAN TSAN MSAN LSAN)
  if(PX_ENABLE_${__check})
    string(TOLOWER ${__check} __check)
    list(APPEND __checks ${__check})
  endif()
endforeach()
if(NOT __checks)
  set(__checks none)
endif()
list(JOIN __checks ", " __checks)
px_log_status("Sanitizers       -> ${__checks}")
if(NOT PX_WARNINGS MATCHES "^(strict|baseline)$")
  px_log_fatal("PX_WARNINGS: strict or baseline, got '${PX_WARNINGS}'")
endif()
if(PX_WARNINGS_AS_ERRORS)
  px_log_status("Warnings         -> ${PX_WARNINGS}, as errors (PX_WARNINGS_AS_ERRORS)")
else()
  px_log_status("Warnings         -> ${PX_WARNINGS}")
endif()
# CLANG_TIDY (env): a specific binary, as CLANG_FORMAT for formatting.
set(__clang_tidy "")
if(PX_USE_CLANG_TIDY)
  set(__clang_tidy "$ENV{CLANG_TIDY}")
  if(NOT __clang_tidy)
    find_program(__clang_tidy_found clang-tidy)
    set(__clang_tidy "${__clang_tidy_found}")
  endif()
  if(NOT __clang_tidy)
    px_log_fatal("PX_USE_CLANG_TIDY: clang-tidy not found (install it, or point CLANG_TIDY at it)")
  endif()
  px_log_status("clang-tidy       -> on (${__clang_tidy})")
endif()
if(NOT PX_ENABLE_HARDENING)
  px_log_status("Hardening        -> off")
elseif(PX_ENABLE_STL_ASSERTIONS)
  px_log_status("Hardening        -> on, STL assertions in every config")
else()
  px_log_status("Hardening        -> on, STL assertions in Debug")
endif()
