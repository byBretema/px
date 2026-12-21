# cmake -D TEMPLATE=<dir> -D PX_DIR=<dir> -D WORK=<dir> -D CCACHE=<exe> -P ccache_worktrees.cmake
# Two copies of one project (worktrees) at different paths, Debug (-g), one
# ccache dir, set up as docs/configuration.md says (px sets no path
# settings): ccache's base_dir over both, each worktree's own prefix map. The
# second copy's build compiles nothing ccache missed.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
set(ENV{CCACHE_DIR} "${WORK}/ccache")
set(ENV{CCACHE_BASEDIR} "${WORK}")
foreach(tree wt_one wt_two)
  file(COPY "${TEMPLATE}/" DESTINATION "${WORK}/${tree}")
  file(WRITE "${WORK}/${tree}/projects/CMakeLists.txt" "add_subdirectory(util)\nadd_subdirectory(app)\n")
  file(WRITE "${WORK}/${tree}/projects/util/CMakeLists.txt" "px_make_lib(util STATIC)\n")
  file(WRITE "${WORK}/${tree}/projects/util/util.hpp" "#pragma once\nint util_value();\n")
  file(WRITE "${WORK}/${tree}/projects/util/util.cpp" "#include \"util.hpp\"\nint util_value() { return 42; }\n")
  file(WRITE "${WORK}/${tree}/projects/app/CMakeLists.txt" "px_make_exe(app DEPS myproj::util)\n")
  file(WRITE "${WORK}/${tree}/projects/app/main.cpp"
    "#include \"myproj/util/util.hpp\"\n#include <cstdio>\nint main() { std::printf(\"%s %d\\n\", __FILE__, util_value()); }\n")
  file(WRITE "${WORK}/${tree}/tests/CMakeLists.txt" "")
endforeach()
foreach(tree wt_one wt_two)
  execute_process(COMMAND "${CMAKE_COMMAND}" -S "${WORK}/${tree}" -B "${WORK}/${tree}/.build/debug" -G Ninja
      -D CMAKE_BUILD_TYPE=Debug -D "PX_DIR=${PX_DIR}"
      -D "CMAKE_C_FLAGS=-fdebug-prefix-map=${WORK}/${tree}=." -D "CMAKE_CXX_FLAGS=-fdebug-prefix-map=${WORK}/${tree}=." -D "PX_DEPS_DIR=${WORK}/deps" -D PX_DEPS_LOCK=
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if(rc)
    message(FATAL_ERROR "${tree} configure failed:\n${out}")
  endif()
  if(tree STREQUAL "wt_one")
    string(REGEX MATCH "Compiler cache -> [^\n]*" line "${out}")
    message(STATUS "${line}")
  endif()
  execute_process(COMMAND "${CCACHE}" --zero-stats OUTPUT_QUIET)
  execute_process(COMMAND "${CMAKE_COMMAND}" --build "${WORK}/${tree}/.build/debug"
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if(rc)
    message(FATAL_ERROR "${tree} build failed:\n${out}")
  endif()
endforeach()
execute_process(COMMAND "${CCACHE}" --print-stats OUTPUT_VARIABLE stats)
string(REGEX MATCH "(^|\n)direct_cache_hit\t([0-9]+)" _ "${stats}")
set(direct "${CMAKE_MATCH_2}")
string(REGEX MATCH "(^|\n)preprocessed_cache_hit\t([0-9]+)" _ "${stats}")
set(preprocessed "${CMAKE_MATCH_2}")
string(REGEX MATCH "(^|\n)cache_miss\t([0-9]+)" _ "${stats}")
set(missed "${CMAKE_MATCH_2}")
math(EXPR hits "${direct} + ${preprocessed}")
if(NOT missed EQUAL 0 OR hits EQUAL 0)
  message(FATAL_ERROR "the second worktree's build: ${hits} hits, ${missed} misses (expected all hits)")
endif()
message(STATUS "worktrees share ccache: ${hits} hits, 0 misses")
