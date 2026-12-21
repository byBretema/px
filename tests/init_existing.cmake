# cmake -D PX=<px> -D DIR=<dir> -P init_existing.cmake
# px init --force over a plain CMake project: its .gitignore gets px's lines,
# its CMakePresets.json includes px's, its CMakeLists.txt stays its own (no
# "Next: px run", which would fail).
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${DIR}")
file(WRITE "${DIR}/.gitignore" "build/\n*.o\n.cache")
file(WRITE "${DIR}/CMakePresets.json"
  "{\"version\": 3, \"configurePresets\": [{\"name\": \"mine\", \"generator\": \"Ninja\", \"binaryDir\": \"b\"}]}\n")
file(WRITE "${DIR}/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)\nproject(old)\n")
execute_process(COMMAND "${PX}" init --force WORKING_DIRECTORY "${DIR}"
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc OR NOT out MATCHES "Added px v[^\n]*Its CMakeLists.txt is its own" OR out MATCHES "px run|kept the dir's own CMakeLists")
  message(FATAL_ERROR "px init --force:\n${out}")
endif()
file(READ "${DIR}/.gitignore" ignore)
# Its own .cache (no slash) counts: not added again.
if(NOT ignore MATCHES "^build/\n\\*\\.o\n\\.cache\n\n# px \\(px init\\)\n\\.build/\n\\.install/\n\\.deps/\n/compile_commands")
  message(FATAL_ERROR ".gitignore:\n${ignore}")
endif()
execute_process(COMMAND "${CMAKE_COMMAND}" --list-presets WORKING_DIRECTORY "${DIR}" OUTPUT_VARIABLE presets)
if(NOT presets MATCHES "\"mine\"" OR NOT presets MATCHES "\"debug\"")
  message(FATAL_ERROR "presets:\n${presets}")
endif()
# Again: nothing more to add.
execute_process(COMMAND "${PX}" init --force WORKING_DIRECTORY "${DIR}" OUTPUT_VARIABLE out ERROR_VARIABLE out)
if(out MATCHES "added to .gitignore|includes cmake/px")
  message(FATAL_ERROR "second px init --force changed them again:\n${out}")
endif()
message(STATUS "px init --force merged an existing project")
