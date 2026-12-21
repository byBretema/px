# ccache (PX_USE_CCACHE), a default: a compiler launcher the project, the
# toolchain, -D or the environment (CMAKE_<LANG>_COMPILER_LAUNCHER) set wins,
# per language (sccache, distcc). ccache keeps its own cache dir and config
# (CCACHE_DIR, ccache.conf), so worktrees and clones of a project share it:
# paths under the top source dir are hashed relative to it (base_dir, unless
# ccache's config sets one) and mapped to "." in debug info (own targets and
# deps), so an object built in one worktree is a hit in another. Debuggers
# then find sources relative to their working directory (the worktree root).
# Not with coverage, whose tools read those paths. Settings on ccache's
# command line need ccache 4.8+.

set(__ccache_langs "")
set(__ccache_user "")
set(__ccache_inherited "")
foreach(__lang C CXX)
  if(DEFINED CMAKE_${__lang}_COMPILER_LAUNCHER AND NOT "${CMAKE_${__lang}_COMPILER_LAUNCHER}" STREQUAL "")
    # A parent px project's ccache (__px_ccache_launcher inherited) is kept:
    # one cache, one config for the whole tree.
    if("${CMAKE_${__lang}_COMPILER_LAUNCHER}" STREQUAL "${__px_ccache_launcher}")
      list(APPEND __ccache_inherited ${__lang})
    else()
      list(JOIN CMAKE_${__lang}_COMPILER_LAUNCHER " " __launcher)
      list(APPEND __ccache_user "${__lang}: ${__launcher}")
    endif()
  else()
    list(APPEND __ccache_langs ${__lang})
  endif()
endforeach()
list(JOIN __ccache_user ", " __ccache_user)
if(__ccache_inherited)
  list(JOIN __ccache_inherited ", " __ccache_inherited)
  px_log_status("ccache: the parent px project's for ${__ccache_inherited}")
endif()

# Clang's PCH timestamp (scaffolding.cmake) matters to any ccache in front of C++.
set(__px_ccache OFF)
if(CMAKE_CXX_COMPILER_LAUNCHER MATCHES "ccache")
  set(__px_ccache ON)
endif()

if(__ccache_user)
  px_log_status("Launcher: set by the project or environment (${__ccache_user})")
endif()
if(PX_USE_CCACHE AND __ccache_langs)
  # NO_CACHE: px keeps no cache entries of its own (an old one dropped).
  unset(__ccache_found CACHE)
  find_program(__ccache_found ccache NO_CACHE)
  if(__ccache_found)
    set(__ccache_args "")
    set(__ccache_dir "$ENV{CCACHE_DIR}")
    if(NOT __ccache_dir)
      set(__ccache_dir "ccache's own")
    endif()
    execute_process(COMMAND "${__ccache_found}" --version OUTPUT_VARIABLE __ccache_version ERROR_QUIET)
    string(REGEX MATCH "[0-9]+\\.[0-9]+(\\.[0-9]+)?" __ccache_version "${__ccache_version}")
    set(__ccache_shared "")
    if(__ccache_version VERSION_LESS 4.8)
      set(__ccache_shared ", ccache ${__ccache_version}: worktrees miss each other's objects (4.8+ shares them)")
    elseif(PX_ENABLE_COVERAGE)
      set(__ccache_shared ", absolute paths for coverage: worktrees miss each other's objects")
    else()
      execute_process(COMMAND "${__ccache_found}" --get-config base_dir
        OUTPUT_VARIABLE __ccache_base OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
      if(__ccache_base STREQUAL "")
        set(__ccache_base "${CMAKE_SOURCE_DIR}")
        list(APPEND __ccache_args "base_dir=${__ccache_base}")
      endif()
      if(NOT MSVC)
        add_compile_options("$<$<COMPILE_LANGUAGE:C,CXX,OBJC,OBJCXX>:-fdebug-prefix-map=${CMAKE_SOURCE_DIR}=.>")
      endif()
      set(__ccache_shared ", worktrees share it: base_dir ${__ccache_base}")
    endif()
    if(PX_USE_PCH AND __ccache_version VERSION_GREATER_EQUAL 4.8)
      list(APPEND __ccache_args "sloppiness=pch_defines,time_macros,include_file_mtime,include_file_ctime")
    endif()
    set(__px_ccache_launcher "${__ccache_found}" ${__ccache_args})
    foreach(__lang IN LISTS __ccache_langs)
      set(CMAKE_${__lang}_COMPILER_LAUNCHER ${__px_ccache_launcher})
    endforeach()
    if("CXX" IN_LIST __ccache_langs)
      set(__px_ccache ON)
    endif()
    list(JOIN __ccache_langs ", " __ccache_langs)
    px_log_status("ccache: enabled for ${__ccache_langs} (${__ccache_found}, cache dir: ${__ccache_dir})${__ccache_shared}")
  else()
    px_log_status("ccache: not found")
  endif()
endif()
