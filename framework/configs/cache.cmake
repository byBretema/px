# Compiler cache (PX_COMPILER_CACHE), a default: a compiler launcher the
# project, the toolchain, -D or the environment (CMAKE_<LANG>_COMPILER_LAUNCHER)
# set wins, per language (distcc, a wrapper). auto takes sccache when its
# remote storage is set in the environment (CI, a team cache), else the first
# of ccache, sccache found, else none; a name asks for that one (not found:
# configure stops). On Windows auto takes none under a path with non-ASCII
# characters: ccache crashes on them (before 4.12; later ones still do on long
# commands or with base_dir), sccache can drop them from /showIncludes, and
# Ninja then misses header edits.
#
# Each keeps its own cache dir and config (CCACHE_DIR, ccache.conf; SCCACHE_*).
# px sets no path settings: sharing objects across worktrees takes relative
# paths in diagnostics, __FILE__ and debug info, the user's choice (ccache's
# base_dir and hash_dir, sccache's SCCACHE_BASEDIRS; docs/configuration.md).

set(__cache_choice "${PX_COMPILER_CACHE}")
# PX_USE_CCACHE (before 0.10): OFF still means none, with a warning.
if(DEFINED PX_USE_CCACHE)
  if(NOT PX_USE_CCACHE AND __cache_choice STREQUAL "auto")
    set(__cache_choice none)
  endif()
  px_log_warning("PX_USE_CCACHE is gone: PX_COMPILER_CACHE=auto|ccache|sccache|none (taken as ${__cache_choice})")
  unset(PX_USE_CCACHE CACHE)
  unset(PX_USE_CCACHE)
endif()
if(NOT __cache_choice MATCHES "^(auto|ccache|sccache|none)$")
  px_log_fatal("PX_COMPILER_CACHE: auto, ccache, sccache or none, got '${PX_COMPILER_CACHE}'")
endif()

# Windows: the first of the build's paths that isn't ASCII, if any.
set(__non_ascii "")
if(CMAKE_HOST_WIN32)
  foreach(__path "${CMAKE_SOURCE_DIR}" "${CMAKE_BINARY_DIR}" "${PX_DEPS_DIR}")
    if(__path MATCHES "[^ -~]")
      set(__non_ascii "${__path}")
      break()
    endif()
  endforeach()
endif()

set(__cache_langs "")
set(__cache_user "")
set(__cache_inherited "")
foreach(__lang C CXX)
  if(DEFINED CMAKE_${__lang}_COMPILER_LAUNCHER AND NOT "${CMAKE_${__lang}_COMPILER_LAUNCHER}" STREQUAL "")
    # A parent px project's cache (__px_cache_launcher inherited) is kept:
    # one cache, one config for the whole tree.
    if("${CMAKE_${__lang}_COMPILER_LAUNCHER}" STREQUAL "${__px_cache_launcher}")
      list(APPEND __cache_inherited ${__lang})
    else()
      list(JOIN CMAKE_${__lang}_COMPILER_LAUNCHER " " __launcher)
      list(APPEND __cache_user "${__lang}: ${__launcher}")
    endif()
  else()
    list(APPEND __cache_langs ${__lang})
  endif()
endforeach()
list(JOIN __cache_user ", " __cache_user)
if(__cache_inherited)
  list(JOIN __cache_inherited ", " __cache_inherited)
  px_log_status("Compiler cache -> the parent px project's for ${__cache_inherited}")
endif()

# Clang's PCH timestamp (scaffolding.cmake) matters to any cache in front of C++.
set(__px_ccache OFF)
if(CMAKE_CXX_COMPILER_LAUNCHER MATCHES "s?ccache")
  set(__px_ccache ON)
endif()

if(__cache_user)
  px_log_status("Launcher: set by the project or environment (${__cache_user})")
  if(NOT __cache_choice MATCHES "^(auto|none)$" AND NOT __cache_langs)
    px_log_warning("PX_COMPILER_CACHE=${__cache_choice} is ignored: the compiler launcher is set (${__cache_user})")
  endif()
endif()
if(__cache_langs AND NOT __cache_choice STREQUAL "none")
  # sccache's remote storage, set for CI or a team: sccache first.
  set(__cache_remote "")
  foreach(__var SCCACHE_BUCKET SCCACHE_GCS_BUCKET SCCACHE_AZURE_CONNECTION_STRING SCCACHE_REDIS
      SCCACHE_REDIS_ENDPOINT SCCACHE_MEMCACHED SCCACHE_MEMCACHED_ENDPOINT SCCACHE_WEBDAV_ENDPOINT
      SCCACHE_GHA_ENABLED SCCACHE_OSS_BUCKET SCCACHE_COS_BUCKET)
    if(NOT "$ENV{${__var}}" STREQUAL "" AND NOT "$ENV{${__var}}" MATCHES "^(0|false|off|no)$")
      set(__cache_remote ${__var})
      break()
    endif()
  endforeach()
  if(__cache_choice STREQUAL "auto")
    set(__cache_candidates ccache sccache)
    if(__cache_remote)
      set(__cache_candidates sccache ccache)
    endif()
  else()
    set(__cache_candidates ${__cache_choice})
  endif()
  set(__cache "")
  set(__cache_none "ccache, sccache: not found")
  if(__non_ascii AND __cache_choice STREQUAL "auto")
    set(__cache_candidates "")
    set(__cache_none "unsafe with the non-ASCII characters of ${__non_ascii}: PX_COMPILER_CACHE=ccache or sccache takes it anyway")
  endif()
  foreach(__name IN LISTS __cache_candidates)
    unset(__cache_found)
    find_program(__cache_found ${__name} NO_CACHE)
    if(__cache_found AND CMAKE_HOST_WIN32 AND __cache_choice STREQUAL "auto")
      # ccache before 4.11 crashes on any call under a non-ASCII user dir.
      execute_process(COMMAND "${__cache_found}" --version RESULT_VARIABLE __cache_rc OUTPUT_QUIET ERROR_QUIET)
      if(NOT __cache_rc EQUAL 0)
        set(__cache_none "${__cache_found} --version fails: ${__cache_rc}")
        continue()
      endif()
    endif()
    if(__cache_found)
      set(__cache ${__name})
      break()
    endif()
  endforeach()
  if(NOT __cache AND NOT __cache_choice STREQUAL "auto")
    px_log_fatal("PX_COMPILER_CACHE=${__cache_choice}: not found. Install it, or PX_COMPILER_CACHE=auto (ccache, "
      "sccache, else none) or none")
  endif()

  set(__cache_args "")
  set(__cache_note "")
  if(__cache STREQUAL "ccache")
    set(__cache_dir "$ENV{CCACHE_DIR}")
    if(NOT __cache_dir)
      set(__cache_dir "ccache's own")
    endif()
    execute_process(COMMAND "${__cache_found}" --version OUTPUT_VARIABLE __cache_version ERROR_QUIET)
    string(REGEX MATCH "[0-9]+\\.[0-9]+(\\.[0-9]+)?" __cache_version "${__cache_version}")
    execute_process(COMMAND "${__cache_found}" --get-config base_dir
      OUTPUT_VARIABLE __cache_base OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
    if(NOT __cache_base STREQUAL "")
      set(__cache_note ", base_dir ${__cache_base} (ccache's config)")
    endif()
    if(PX_USE_PCH AND __cache_version VERSION_GREATER_EQUAL 4.8)
      list(APPEND __cache_args "sloppiness=pch_defines,time_macros,include_file_mtime,include_file_ctime")
    endif()
  elseif(__cache STREQUAL "sccache")
    set(__cache_dir "local, $ENV{SCCACHE_DIR}")
    if("$ENV{SCCACHE_DIR}" STREQUAL "")
      set(__cache_dir "local, sccache's own")
    endif()
    if(__cache_remote)
      set(__cache_dir "remote, ${__cache_remote}")
    endif()
    if(NOT "$ENV{SCCACHE_BASEDIRS}" STREQUAL "")
      set(__cache_note ", SCCACHE_BASEDIRS $ENV{SCCACHE_BASEDIRS}")
    endif()
  endif()

  if(__cache AND MSVC AND NOT DEFINED CMAKE_MSVC_DEBUG_INFORMATION_FORMAT)
    # /Zi (CMake's default) writes one PDB shared by every compile, which no
    # cache can store: debug info in each object instead (/Z7), deps too
    # (those with policy CMP0141, CMake 3.25+). The linker still writes the
    # exe's PDB.
    set(CMAKE_MSVC_DEBUG_INFORMATION_FORMAT "$<$<CONFIG:Debug,RelWithDebInfo>:Embedded>")
    # px's, not the project's: sanitizers and coverage still set theirs.
    set(__px_msvc_debug_format ON)
    string(APPEND __cache_note ", debug info in the objects (/Z7)")
  endif()
  if(__cache)
    set(__px_cache_launcher "${__cache_found}" ${__cache_args})
    foreach(__lang IN LISTS __cache_langs)
      set(CMAKE_${__lang}_COMPILER_LAUNCHER ${__px_cache_launcher})
    endforeach()
    if("CXX" IN_LIST __cache_langs)
      set(__px_ccache ON)
    endif()
    list(JOIN __cache_langs ", " __cache_langs)
    px_log_status("Compiler cache -> ${__cache} for ${__cache_langs} (${__cache_found}, cache: ${__cache_dir})${__cache_note}")
  else()
    px_log_status("Compiler cache -> none (${__cache_none})")
  endif()
elseif(__cache_langs)
  px_log_status("Compiler cache -> none (PX_COMPILER_CACHE)")
endif()

# clang-cl under Ninja: newer CMake asks for a gcc depfile (-clang:-MD
# -clang:-MF), which ccache doesn't write on a hit, so Ninja forgets the
# object's headers and later header edits rebuild nothing. /showIncludes
# (cl's, and clang-cl's before CMake 3.29) comes back with the cached output.
if(CMAKE_GENERATOR MATCHES "Ninja")
  foreach(__lang C CXX)
    set(__launcher "")
    if(CMAKE_${__lang}_COMPILER_LAUNCHER)
      list(GET CMAKE_${__lang}_COMPILER_LAUNCHER 0 __launcher)
    endif()
    if(__launcher MATCHES "(^|[/\\\\])ccache(\\.exe)?$" AND CMAKE_${__lang}_COMPILER_ID STREQUAL "Clang"
        AND CMAKE_${__lang}_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC")
      set(CMAKE_DEPFILE_FLAGS_${__lang} "/showIncludes")
      set(CMAKE_${__lang}_DEPFILE_FORMAT msvc)
    endif()
  endforeach()
endif()

# cl prints the headers it read in the console's code page, Ninja takes them as
# UTF-8. px's commands switch the console (utf8_console), plain cmake doesn't.
if(__non_ascii AND CMAKE_GENERATOR MATCHES "Ninja" AND CMAKE_CXX_COMPILER_ID STREQUAL "MSVC"
    AND CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
  execute_process(COMMAND chcp.com OUTPUT_VARIABLE __code_page ERROR_QUIET)
  # The text around the number is translated.
  if(__code_page MATCHES "([0-9]+)" AND NOT CMAKE_MATCH_1 EQUAL 65001)
    px_log_warning("Non-ASCII path (${__non_ascii}) and a console in code page ${CMAKE_MATCH_1}, not UTF-8: "
      "Ninja will rebuild unchanged files each time. Run `chcp 65001` before cmake, or build with `px build`.")
  endif()
endif()
