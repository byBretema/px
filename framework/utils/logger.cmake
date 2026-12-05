# Logger: px_log_* macros, PRE_LOG_TAG prefix.

set(PRE_LOG_TAG "" CACHE STRING "Prefix for framework log messages")

macro(__px_log_msg level)
  if(PRE_LOG_TAG)
    message(${level} "${PRE_LOG_TAG} " ${ARGN})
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
macro(px_log_warning)
  __px_log_msg(WARNING ${ARGN})
endmacro()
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

macro(__px_log_level_to_notice)
  if(DEFINED CMAKE_MESSAGE_LOG_LEVEL)
    set(__saved_log_level "${CMAKE_MESSAGE_LOG_LEVEL}")
  else()
    set(__saved_log_level "STATUS")
  endif()
  set(CMAKE_MESSAGE_LOG_LEVEL "NOTICE")
endmacro()

macro(__px_log_level_restore)
  if(DEFINED __saved_log_level)
    set(CMAKE_MESSAGE_LOG_LEVEL "${__saved_log_level}")
  endif()
  unset(__saved_log_level)
endmacro()


