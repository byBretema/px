# Fails if a file named NAME is anywhere under DIR (-D DIR= NAME=).
file(GLOB_RECURSE found "${DIR}/*/${NAME}")
if(found)
  message(FATAL_ERROR "found ${found}")
endif()
