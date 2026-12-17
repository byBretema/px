# FILE must come back when only TARGET is built (-D BIN= FILE= TARGET=): it
# is one of its sources, not only of `all`.
file(REMOVE "${FILE}")
execute_process(COMMAND "${CMAKE_COMMAND}" --build "${BIN}" --target "${TARGET}" RESULT_VARIABLE rc)
if(rc OR NOT EXISTS "${FILE}")
  message(FATAL_ERROR "building ${TARGET} didn't write ${FILE}")
endif()
