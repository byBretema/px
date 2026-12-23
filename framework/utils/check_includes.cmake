# cmake -D FILES=<list file> -D DIR=<target dir> -D PROJECT=<name> -D STAMP=<file> -P check_includes.cmake
# Fails on a quoted include with a .. that leaves DIR: another target's header
# reached around its DEPS, which links nothing and breaks when either moves.
# FILES: one a line. Commented out ones don't count, #if 0 ones do.
# Run by verify_headers (__px_verify_includes).
cmake_minimum_required(VERSION 3.28)

# ENCODING: without it a non-ASCII character splits the line.
file(STRINGS "${FILES}" files ENCODING UTF-8)
set(found "")
foreach(file IN LISTS files)
  file(READ "${file}" text)
  string(REGEX MATCHALL "(^|\n)[ \t]*#[ \t]*include[ \t]*\"[^\"\n]*\\.\\./[^\"\n]*\"" lines "${text}")
  set(done 0)
  foreach(line IN LISTS lines)
    # Its own place: the same line can be there twice, once commented out.
    string(SUBSTRING "${text}" ${done} -1 rest)
    string(FIND "${rest}" "${line}" at)
    string(LENGTH "${line}" length)
    math(EXPR done "${done} + ${at} + ${length}")
    string(SUBSTRING "${text}" 0 ${done} before)
    string(FIND "${before}" "/*" open REVERSE)
    string(FIND "${before}" "*/" close REVERSE)
    if(open GREATER close)
      continue()
    endif()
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
