# cmake -D PX=<px> -D TEMPLATE=<dir> -D DIR=<dir> -P clean_readonly.cmake
# px clean --deps removes a deps dir holding read-only files, as git's
# objects are (Windows can't delete those as they are).
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${DIR}")
file(COPY "${TEMPLATE}/" DESTINATION "${DIR}")
set(pack "${DIR}/.deps/dep-src/.git/objects/pack/pack-1.pack")
file(WRITE "${pack}" "x")
file(CHMOD "${pack}" PERMISSIONS OWNER_READ GROUP_READ WORLD_READ)
execute_process(COMMAND "${PX}" clean --deps WORKING_DIRECTORY "${DIR}"
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc OR EXISTS "${DIR}/.deps")
  message(FATAL_ERROR "px clean --deps left .deps (exit ${rc}):\n${out}")
endif()
message(STATUS "px clean --deps removed read-only files")
