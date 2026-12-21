# User options.

# A project's plain set() of one before px_post_project() is its default: it
# seeds the cache on a build dir's first configure, then goes, so -D and px's
# flags (which write the cache) win. Left in place it would hide them: a
# normal variable shadows the cache entry of its name. A later change of the
# default (the project's, or px's own) reaches a build dir still holding the
# old one; a value set by -D or a flag stays, warned once.
#
# A nested px project (a parent px project configured first) shares the
# parent's cache: its options are the tree's. Its own default neither seeds
# nor moves them (each would undo the other every configure); one that
# differs is logged.
macro(__px_option name type default doc)
  set(__px_default "${default}")
  if(__px_nested_options AND DEFINED CACHE{${name}})
    if(DEFINED ${name} AND NOT "${${name}}" STREQUAL "$CACHE{${name}}")
      list(APPEND __px_nested_differ "${name} ${${name}}")
    endif()
    unset(${name})
  elseif(DEFINED CACHE{${name}})
    # A probe in the cache: a normal variable still reads its own (CMP0126).
    set(__px_cached "$CACHE{${name}}")
    set(${name} __px_probe CACHE ${type} "${doc}" FORCE)
    # A PATH entry given untyped (-D PX_DEPS_DIR=...) makes the probe absolute.
    if(NOT "${${name}}" MATCHES "(^|/)__px_probe$")
      set(__px_default "${${name}}")
    endif()
    set(${name} "${__px_cached}" CACHE ${type} "${doc}" FORCE)
    __px_follow_default(${name} ${type} "${doc}")
  elseif(DEFINED ${name})
    set(__px_default "${${name}}")
  endif()
  if(NOT (__px_nested_options AND DEFINED CACHE{${name}}))
    set(__px_default_${name} "${__px_default}" CACHE INTERNAL "")
    unset(${name})
    set(${name} "${__px_default}" CACHE ${type} "${doc}")
  endif()
  set_property(GLOBAL APPEND PROPERTY __px_options ${name})
endmacro()

# Build dirs made before px tracked defaults have no __px_default_<name>:
# their values stay. A value still on the old default follows the new one, a
# value set by -D or a px flag stays: both listed in one warning
# (__px_report_option_changes).
macro(__px_follow_default name type doc)
  set(__px_last "$CACHE{__px_default_${name}}")
  if(DEFINED CACHE{__px_default_${name}} AND NOT __px_default STREQUAL __px_last
      AND NOT __px_cached STREQUAL __px_default)
    if(__px_cached STREQUAL __px_last)
      set(${name} "${__px_default}" CACHE ${type} "${doc}" FORCE)
      set_property(GLOBAL APPEND PROPERTY __px_option_changes
        "${name} -> '${__px_default}' (its default changed from '${__px_last}': followed)")
    else()
      set_property(GLOBAL APPEND PROPERTY __px_option_changes
        "${name} -> '${__px_cached}' (yours, kept: its default is now '${__px_default}': -D ${name}=${__px_default} follows it)")
    endif()
  endif()
endmacro()

# One warning for every option whose default changed since this build dir's
# last configure: a px upgrade (named) or the project's set() before
# px_post_project(). Once: the next configure finds the new defaults.
function(__px_report_option_changes)
  set(last "$CACHE{__px_configured_version}")
  set(__px_configured_version ${PX_VERSION} CACHE INTERNAL "")
  get_property(changes GLOBAL PROPERTY __px_option_changes)
  set_property(GLOBAL PROPERTY __px_option_changes "")
  if(NOT changes)
    return()
  endif()
  if(last AND NOT last STREQUAL PX_VERSION)
    set(text "px ${last} -> ${PX_VERSION}, option defaults changed for this build dir:")
  else()
    set(text "Option defaults changed for this build dir (px's, or the project's set() before px_post_project()):")
  endif()
  foreach(change IN LISTS changes)
    string(APPEND text "\n  ${change}")
  endforeach()
  px_log_warning("${text}")
endfunction()

# End of configure: a set() after px_post_project() came too late. Most
# options are read during it; PX_WARNINGS* per target, so the set() would
# win over -D and px's flags for the targets made after it.
function(__px_late_options)
  set(__px_deferred ON)
  get_property(names GLOBAL PROPERTY __px_options)
  list(REMOVE_DUPLICATES names)
  set(late "")
  foreach(name IN LISTS names)
    if(DEFINED ${name} AND NOT "${${name}}" STREQUAL "$CACHE{${name}}")
      list(APPEND late ${name})
    endif()
  endforeach()
  if(late)
    list(JOIN late ", " late)
    px_log_warning("${CMAKE_CURRENT_SOURCE_DIR}/CMakeLists.txt sets ${late} after px_post_project(): "
      "set it before, as the project's default (-D and px's flags then win)")
  endif()
endfunction()
cmake_language(DEFER CALL __px_late_options)

get_property(__px_nested_options GLOBAL PROPERTY __px_projects)
set(__px_nested_differ "")

__px_option(PX_USE_COMPILE_COMMANDS BOOL ON  "compile_commands.json at the root")
__px_option(PX_USE_CLANG_TIDY       BOOL OFF "clang-tidy on own targets")
__px_option(PX_USE_PCH              BOOL OFF "Precompiled headers of targets with PCH (cold builds: CI)")

__px_option(PX_ENABLE_ASAN  BOOL OFF "Enable address sanitizer")
__px_option(PX_ENABLE_UBSAN BOOL OFF "Enable undefined behaviour sanitizer")
__px_option(PX_ENABLE_TSAN  BOOL OFF "Enable thread sanitizer")
__px_option(PX_ENABLE_MSAN  BOOL OFF "Enable memory sanitizer (Clang)")
__px_option(PX_ENABLE_LSAN  BOOL OFF "Enable leak sanitizer")

__px_option(PX_ENABLE_COVERAGE BOOL OFF "Test coverage of own targets (coverage target)")

__px_option(PX_ENABLE_HARDENING      BOOL ON  "Abort on memory bugs (fortify, stack protector, ...)")
__px_option(PX_ENABLE_STL_ASSERTIONS BOOL OFF "Standard library bounds checks beyond Debug")

__px_option(PX_WARNINGS_AS_ERRORS BOOL OFF "Treat compiler warnings as errors")
__px_option(PX_WARNINGS STRING strict "Warnings of own targets: strict (px's set) or baseline (-Wall -Wextra -Wpedantic; /W4)")
set_property(CACHE PX_WARNINGS PROPERTY STRINGS strict baseline)
__px_option(PX_USE_LTO BOOL ON "LTO in Release and RelWithDebInfo")
__px_option(PX_LINKER STRING auto "Linker when the project or toolchain sets none: auto (wild, mold, lld, else the compiler's), default (the compiler's), wild, mold or lld")
set_property(CACHE PX_LINKER PROPERTY STRINGS auto default wild mold lld)
__px_option(PX_COMPILER_CACHE STRING auto "Compiler cache when the project or toolchain sets no launcher: auto (sccache with its remote storage set, else ccache, sccache, else none), ccache, sccache or none")
set_property(CACHE PX_COMPILER_CACHE PROPERTY STRINGS auto ccache sccache none)


# Empty: $PX_DEPS_DIR, else .deps; read once, as the build dir's first value.
__px_option(PX_DEPS_DIR        PATH   ""                "Where dependency sources are fetched")
# Empty: the project's own build type.
__px_option(PX_DEPS_BUILD_TYPE STRING ""                "Build type of dependencies, empty: the project's (single-config generators only)")
__px_option(PX_DEPS_WARNINGS   BOOL   OFF               "Deps' own warnings and messages: compiler (hidden: -w, /w) and configure (errors only)")
# Empty: $PX_DEPS_MIRROR. Read at each fetch, so a mirror is no part of a
# dep's identity (stamp, deps.lock).
__px_option(PX_DEPS_MIRROR     STRING ""                "Fetch deps from mirrors: <url prefix>=<mirror prefix>;... (https://github.com/=https://git.corp/github/)")

if(NOT PX_DEPS_DIR AND NOT "$ENV{PX_DEPS_DIR}" STREQUAL "")
  set(PX_DEPS_DIR "$ENV{PX_DEPS_DIR}" CACHE PATH "" FORCE)
elseif(NOT PX_DEPS_DIR)
  set(PX_DEPS_DIR "${CMAKE_SOURCE_DIR}/.deps" CACHE PATH "" FORCE)
endif()


set_property(CACHE PX_DEPS_BUILD_TYPE PROPERTY STRINGS Debug Release RelWithDebInfo MinSizeRel)
if(__px_nested_options)
  if(__px_nested_differ)
    list(JOIN __px_nested_differ ", " __px_nested_differ)
    px_log_status("Options -> the parent px project's, not this one's defaults (${__px_nested_differ})")
  endif()
else()
  __px_report_option_changes()
endif()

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
set(__px_clang_tidy "")
if(PX_USE_CLANG_TIDY)
  set(__px_clang_tidy "$ENV{CLANG_TIDY}")
  if(NOT __px_clang_tidy)
    unset(__clang_tidy_found CACHE)
    # Clang's own release first (clang-tidy-18 for Clang 18: the same
    # parser as the compiler); AppleClang's numbers aren't LLVM's.
    set(__tidy_major "")
    if(CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
      string(REGEX MATCH "^[0-9]+" __tidy_major "${CMAKE_CXX_COMPILER_VERSION}")
    endif()
    include(${__px_base_dir}/utils/llvm_tools.cmake)
    __px_find_llvm_tool(__px_clang_tidy clang-tidy "${__tidy_major}")
  endif()
  if(NOT __px_clang_tidy)
    px_log_fatal("PX_USE_CLANG_TIDY: clang-tidy not found (clang-tidy, clang-tidy-<n>): install it, or point CLANG_TIDY at it")
  endif()
  px_log_status("clang-tidy       -> on (${__px_clang_tidy})")
endif()
if(PX_USE_PCH AND PX_USE_CLANG_TIDY)
  px_log_status("PCH              -> off while clang-tidy runs (it can't read GCC's)")
elseif(PX_USE_PCH)
  px_log_status("PCH              -> on (targets with PCH)")
endif()
if(NOT PX_ENABLE_HARDENING)
  px_log_status("Hardening        -> off")
elseif(PX_ENABLE_STL_ASSERTIONS)
  px_log_status("Hardening        -> on, STL assertions in every config")
else()
  px_log_status("Hardening        -> on, STL assertions in Debug")
endif()
