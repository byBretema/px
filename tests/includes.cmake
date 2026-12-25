# cmake -D TEMPLATE=<dir> -D PX_DIR=<dir> -D WORK=<dir> -P includes.cmake
# verify_headers fails on a ../ include leaving its target's dir, in libs,
# exes and tests, naming file and line; ../ within the target and another
# target's .cpp in target_sources pass. A test's dir reaches tests/common/
# (headers only here) through <project>::tests_common. In a project without
# targets, verify_headers exists. Commented out includes and a fetched px
# project's don't count, and a second dir's px_make_tests has its own common/.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
set(src "${WORK}/projé")
file(COPY "${TEMPLATE}/" DESTINATION "${src}")
file(WRITE "${src}/projects/CMakeLists.txt" "add_subdirectory(util)\nadd_subdirectory(app)\n")
file(WRITE "${src}/projects/util/CMakeLists.txt" "px_make_lib(util STATIC)\n")
file(WRITE "${src}/projects/util/base.hpp" "#pragma once\n")
file(WRITE "${src}/projects/util/sub/up.hpp" "#pragma once\n#include \"../base.hpp\"\n")
file(WRITE "${src}/projects/util/util.cpp" "#include \"sub/up.hpp\"\n/*\n#include \"../app/main.cpp\"\n*/\nint util() { return 0; }\n")
# A px project in the deps dir, as an import adds it.
file(COPY "${TEMPLATE}/" DESTINATION "${src}/.deps/child-src")
file(READ "${src}/.deps/child-src/CMakeLists.txt" child)
string(REPLACE "project(myproj" "project(child" child "${child}")
file(WRITE "${src}/.deps/child-src/CMakeLists.txt" "${child}")
file(WRITE "${src}/.deps/child-src/projects/CMakeLists.txt" "add_subdirectory(low)\nadd_subdirectory(high)\n")
file(WRITE "${src}/.deps/child-src/projects/low/CMakeLists.txt" "px_make_lib(low HEADER_ONLY)\n")
file(WRITE "${src}/.deps/child-src/projects/low/low.hpp" "NotAType not_alone;\n")
file(WRITE "${src}/.deps/child-src/projects/high/CMakeLists.txt" "px_make_lib(high STATIC)\n")
file(WRITE "${src}/.deps/child-src/projects/high/high.cpp" "#include \"../low/low.hpp\"\n")
file(APPEND "${src}/projects/CMakeLists.txt" "add_subdirectory(../.deps/child-src child)\n")
file(WRITE "${src}/projects/app/CMakeLists.txt" "px_make_exe(app)\n")
file(WRITE "${src}/projects/app/main.cpp" "int main() { return 0; }\n")
file(WRITE "${src}/tests/CMakeLists.txt" "px_make_tests()\nadd_subdirectory(test_dir)\nadd_subdirectory(more)\n")
file(WRITE "${src}/tests/more/CMakeLists.txt" "px_make_tests()\n")
file(WRITE "${src}/tests/more/two.cpp" "#include \"common/other.hpp\"\nint main() { return 0; }\n")
file(WRITE "${src}/tests/more/common/other.hpp" "#pragma once\n")
file(WRITE "${src}/tests/one.cpp" "int main() { return 0; }\n")
file(WRITE "${src}/tests/common/shared.hpp" "#pragma once\n")
file(WRITE "${src}/tests/test_dir/CMakeLists.txt"
  "px_make_test(test_dir DEPS myproj::tests_common)\ntarget_sources(\${PX_TARGET} PRIVATE ../../projects/util/util.cpp)\n")
file(WRITE "${src}/tests/test_dir/main.cpp" "#include \"common/shared.hpp\"\nint main() { return 0; }\n")
set(build "${WORK}/build")
execute_process(COMMAND "${CMAKE_COMMAND}" -S "${src}" -B "${build}" -G Ninja
    -D CMAKE_BUILD_TYPE=Debug -D "PX_DIR=${PX_DIR}" -D PX_DEPS_LOCK=
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "configure failed:\n${out}")
endif()
execute_process(COMMAND "${CMAKE_COMMAND}" --build "${build}" --target test_dir test_one test_two
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "tests_common doesn't reach the tests:\n${out}")
endif()
function(verify)
  execute_process(COMMAND "${CMAKE_COMMAND}" --build "${build}" --target verify_headers -- -k 0 -d explain
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  set(out "${out}" PARENT_SCOPE)
  set(rc "${rc}" PARENT_SCOPE)
endfunction()
verify()
if(rc)
  message(FATAL_ERROR "verify_headers failed on includes that stay in:\n${out}")
endif()
# File times advance in ticks (4 ms on many kernels): an edit in the same one as
# the stamp isn't newer, and ninja takes the stamp as up to date.
execute_process(COMMAND "${CMAKE_COMMAND}" -E sleep 0.1)
file(WRITE "${src}/projects/util/sub/up.hpp" "#pragma once\n#include \"../base.hpp\"\n#include \"../../app/main.cpp\"\n")
file(WRITE "${src}/projects/app/main.cpp" "// ;[\n\n  #  include \"../util/base.hpp\" // [x\nint main() { return 0; }\n")
file(WRITE "${src}/tests/one.cpp" "#include \"../projects/util/base.hpp\"\nint main() { return 0; }\n")
file(WRITE "${src}/tests/test_dir/main.cpp" "#include \"../../projects/util/base.hpp\"\n#include \"../common/shared.hpp\"\nint main() { return 0; }\n")
verify()
foreach(hit "util/sub/up.hpp:3: \"../../app/main.cpp\"" "app/main.cpp:3: \"../util/base.hpp\""
    "tests/one.cpp:1: \"../projects/util/base.hpp\"" "test_dir/main.cpp:1: \"../../projects/util/base.hpp\""
    "test_dir/main.cpp:2: \"../common/shared.hpp\"")
  string(FIND "${out}" "${hit}" at)
  if(at EQUAL -1 OR NOT rc)
    set(times "")
    file(GLOB_RECURSE files "${src}/projects/*pp" "${src}/tests/*pp" "${build}/*.stamp")
    foreach(file IN LISTS files)
      file(TIMESTAMP "${file}" time "%H:%M:%S.%f" UTC)
      string(APPEND times "  ${time} ${file}\n")
    endforeach()
    message(FATAL_ERROR "verify_headers missed ${hit}:\n${out}\nfile times:\n${times}")
  endif()
endforeach()
if(out MATCHES "up\\.hpp:2:")
  message(FATAL_ERROR "an include within the target was reported:\n${out}")
endif()
execute_process(COMMAND "${CMAKE_COMMAND}" -S "${TEMPLATE}" -B "${WORK}/empty" -G Ninja
  -D "PX_DIR=${PX_DIR}" -D PX_DEPS_LOCK= -D PX_USE_COMPILE_COMMANDS=OFF OUTPUT_QUIET ERROR_QUIET)
execute_process(COMMAND "${CMAKE_COMMAND}" --build "${WORK}/empty" --target verify_headers
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
if(rc)
  message(FATAL_ERROR "verify_headers in an empty project:\n${out}")
endif()
message(STATUS "../ includes leaving their target: caught")
