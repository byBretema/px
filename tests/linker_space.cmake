# cmake -D TEMPLATE=<dir> -D PX_DIR=<dir> -D WORK=<dir> -P linker_space.cmake
# A project and its build dir under a path with a space: the linker px picks
# (wild's -B dir with GCC is in the build dir) still links an exe and a
# shared lib.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
set(src "${WORK}/with space")
file(COPY "${TEMPLATE}/" DESTINATION "${src}")
file(WRITE "${src}/projects/CMakeLists.txt" "add_subdirectory(util)\nadd_subdirectory(app)\n")
file(WRITE "${src}/projects/util/CMakeLists.txt" "px_make_lib(util SHARED)\n")
file(WRITE "${src}/projects/util/util.hpp"
  "#pragma once\n#include \"myproj/util/export.hpp\"\nMYPROJ_UTIL_API int util_value();\n")
file(WRITE "${src}/projects/util/util.cpp" "#include \"util.hpp\"\nint util_value() { return 42; }\n")
file(WRITE "${src}/projects/app/CMakeLists.txt" "px_make_exe(app DEPS myproj::util)\n")
file(WRITE "${src}/projects/app/main.cpp"
  "#include \"myproj/util/util.hpp\"\nint main() { return util_value() == 42 ? 0 : 1; }\n")
file(WRITE "${src}/tests/CMakeLists.txt" "")
set(build "${src}/.build/debug")
execute_process(COMMAND "${CMAKE_COMMAND}" -S "${src}" -B "${build}" -G Ninja
    -D CMAKE_BUILD_TYPE=Debug -D "PX_DIR=${PX_DIR}" -D "PX_DEPS_DIR=${WORK}/deps" -D PX_DEPS_LOCK=
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "configure failed:\n${out}")
endif()
string(REGEX MATCH "Linker +-> [^\n]*" line "${out}")
message(STATUS "${line}")
execute_process(COMMAND "${CMAKE_COMMAND}" --build "${build}"
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "build failed:\n${out}")
endif()
execute_process(COMMAND "${build}/bin/app" RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "app failed: ${rc}")
endif()
message(STATUS "linked under a path with a space")
