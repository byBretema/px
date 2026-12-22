# cmake -D FILES=<list file> -D DIR=<target dir> -D PROJECT=<name> -D STAMP=<file> -P check_includes.cmake
# Fails on a quoted include with a .. that leaves DIR: another target's header
# reached around its DEPS, which links nothing and breaks when either moves.
# FILES: one a line.
# Run by verify_headers (__px_verify_includes).
cmake_minimum_required(VERSION 3.28)

file(STRINGS "${FILES}" files)
set(found "")
foreach(file IN LISTS files)
  file(READ "${file}" text)
  string(REGEX MATCHALL "(^|\n)[ \t]*#[ \t]*include[ \t]*\"[^\"\n]*\\.\\./[^\"\n]*\"" lines "${text}")
  foreach(line IN LISTS lines)
    string(REGEX MATCH "\"(.*)\"" _ "${line}")
    set(include "${CMAKE_MATCH_1}")
    cmake_path(GET file PARENT_PATH here)
    # As the compiler looks: from the file's dir, then the target's.
    foreach(base IN ITEMS "${here}" "${DIR}")
      cmake_path(ABSOLUTE_PATH include BASE_DIRECTORY "${base}" NORMALIZE OUTPUT_VARIABLE path)
      if(NOT EXISTS "${path}")
        continue()
      endif()
      cmake_path(IS_PREFIX DIR "${path}" NORMALIZE inside)
      if(NOT inside)
        string(FIND "${text}" "${line}" at)
        string(LENGTH "${line}" length)
        math(EXPR at "${at} + ${length}")
        string(SUBSTRING "${text}" 0 ${at} before)
        string(REGEX REPLACE "[^\n]" "" before "${before}")
        string(LENGTH "${before}" number)
        math(EXPR number "${number} + 1")
        string(APPEND found "\n  ${file}:${number}: \"${include}\"")
      endif()
      break()
    endforeach()
  endforeach()
endforeach()

if(found)
  message(FATAL_ERROR "Includes leaving ${DIR}:${found}\n"
    "A lib's header is \"${PROJECT}/<lib>/<path>\", for targets with ${PROJECT}::<lib> in DEPS; "
    "tests/common/'s is \"common/<path>\", with ${PROJECT}::tests_common.")
endif()
file(TOUCH "${STAMP}")
