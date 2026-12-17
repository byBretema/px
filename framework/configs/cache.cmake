# ccache (PX_USE_CCACHE).

if(PX_USE_CCACHE)
  find_program(__ccache_found ccache)
  if(__ccache_found)
    set(__ccache_dir "$ENV{CCACHE_DIR}")
    if(NOT __ccache_dir)
      set(__ccache_dir "${CMAKE_SOURCE_DIR}/.cache/ccache")
    endif()
    px_log_status("ccache: enabled (${__ccache_found}, cache_dir=${__ccache_dir})")
    file(MAKE_DIRECTORY "${__ccache_dir}")
    # On the command line: ENV{} set here doesn't reach the build.
    set(__ccache_args "cache_dir=${__ccache_dir}")
    # A PCH is force-included, its defines and time macros unhashed, and
    # built just before the compiles using it ("include file too new").
    if(PX_USE_PCH)
      list(APPEND __ccache_args "sloppiness=pch_defines,time_macros,include_file_mtime,include_file_ctime")
    endif()
    set(CMAKE_CXX_COMPILER_LAUNCHER "${__ccache_found}" ${__ccache_args})
    set(CMAKE_C_COMPILER_LAUNCHER "${__ccache_found}" ${__ccache_args})
    set(__px_ccache ON)
  else()
    px_log_status("ccache: not found")
  endif()
endif()
