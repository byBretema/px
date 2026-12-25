# Logger: px_log_* macros, PX_PRE_LOG_TAG prefix.

set(PX_PRE_LOG_TAG "" CACHE STRING "Prefix for framework log messages")

macro(__px_log_msg level)
  if(PX_PRE_LOG_TAG)
    message(${level} "${PX_PRE_LOG_TAG} " ${ARGN})
  else()
    message(${level} ${ARGN})
  endif()
endmacro()

macro(px_log_ln)
  message("")
endmacro()

macro(px_log_status)
  __px_log_msg(STATUS ${ARGN})
endmacro()
# Behaviour gates: <out> is ON for a project written for a px older than
# <version> (x.y, the release that changed the behaviour), which keeps the old
# one. Off without px_pre_project(). Read in the project's directories,
# deferred calls there too (nested px projects: each its own).
macro(__px_compat_before version out)
  set(${out} OFF)
  if(DEFINED __px_compat AND __px_compat VERSION_LESS ${version})
    set(${out} ON)
  endif()
endmacro()

# A CMake warning, whose call stack starts at the project's own call. Raised
# at the end of configure (px's deferred calls set __px_deferred), the stack
# would show only px's files: a plain line instead.
macro(px_log_warning)
  if(__px_deferred)
    __px_log_msg(NOTICE "px warning: " ${ARGN})
  else()
    __px_log_msg(WARNING ${ARGN})
  endif()
endmacro()

# A warning every configure repeats on purpose (a nudge): in full on a build
# dir's first configure and when its text changes, else one line, <short>.
function(__px_log_warning_once key short)
  string(SHA1 hash "${ARGN}")
  if(DEFINED CACHE{__px_warned_${key}} AND "$CACHE{__px_warned_${key}}" STREQUAL hash)
    __px_log_msg(NOTICE "px warning: ${short} (in full after --fresh)")
    return()
  endif()
  set(__px_warned_${key} ${hash} CACHE INTERNAL "")
  px_log_warning(${ARGN})
endfunction()
# Where a px call of the caller's file is, for messages of px's deferred
# calls (their stack no longer holds it): <file>:<line> of the first line
# starting with one of <regexes> (the call's start, px_make_lib\\(core), else
# <file>. CMAKE_CURRENT_LIST_LINE would be the line inside px's function.
function(__px_call_site out)
  set(file "${CMAKE_CURRENT_LIST_FILE}")
  set(site "${file}")
  if(EXISTS "${file}")
    file(READ "${file}" text)
    foreach(regex IN LISTS ARGN)
      string(REGEX MATCH "(^|\n)[ \t]*${regex}" call "${text}")
      if(call STREQUAL "")
        continue()
      endif()
      string(FIND "${text}" "${call}" pos)
      string(SUBSTRING "${text}" 0 ${pos} before)
      string(REGEX REPLACE "[^\n]" "" newlines "${before}")
      string(LENGTH "${newlines}" line)
      if(call MATCHES "^\n")
        math(EXPR line "${line} + 2")
      else()
        set(line 1)
      endif()
      set(site "${file}:${line}")
      break()
    endforeach()
  endif()
  set(${out} "${site}" PARENT_SCOPE)
endfunction()

macro(px_log_error)
  __px_log_msg(SEND_ERROR ${ARGN})
endmacro()
macro(px_log_fatal)
  __px_log_msg(FATAL_ERROR ${ARGN})
endmacro()

macro(px_log_header)
  px_log_ln()
  message("[ ${ARGN} ]")
  px_log_ln()
endmacro()

# Around project(): its checks' lines hidden. Restored as it was, unset
# included, so --log-level still decides.
macro(__px_log_level_to level)
  if(DEFINED CMAKE_MESSAGE_LOG_LEVEL)
    set(__px_saved_log_level "${CMAKE_MESSAGE_LOG_LEVEL}")
  else()
    set(__px_saved_log_level "<unset>")
  endif()
  set(CMAKE_MESSAGE_LOG_LEVEL "${level}")
endmacro()

macro(__px_log_level_restore)
  if(__px_saved_log_level STREQUAL "<unset>")
    unset(CMAKE_MESSAGE_LOG_LEVEL)
  elseif(DEFINED __px_saved_log_level)
    set(CMAKE_MESSAGE_LOG_LEVEL "${__px_saved_log_level}")
  endif()
  unset(__px_saved_log_level)
endmacro()


