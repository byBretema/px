# cmake -D PX=<px> -D PYTHON=<python> -D TEMPLATE=<dir> -D PX_DIR=<dir> -D WORK=<dir> -P add.cmake
# `px add`, from local git repos, and `px link`.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
set(src "${WORK}/project")
file(COPY "${TEMPLATE}/" DESTINATION "${src}")
set(ENV{PX_DIR} "${PX_DIR}")
set(ENV{PX_DEPS_DIR} "${WORK}/deps")
file(READ "${src}/cmake/deps.cmake" untouched)
find_program(git git REQUIRED)

function(repo name)
  foreach(args "init -q" "add -A" "-c user.name=px -c user.email=px@localhost commit -q -m dep" ${ARGN})
    separate_arguments(args UNIX_COMMAND "${args}")
    execute_process(COMMAND ${git} ${args} WORKING_DIRECTORY "${WORK}/${name}" COMMAND_ERROR_IS_FATAL ANY)
  endforeach()
endfunction()

function(check what expected_rc regex rc out)
  string(REGEX REPLACE "[ \r\n]+" " " out "${out}")
  if(NOT rc EQUAL expected_rc OR NOT out MATCHES "${regex}")
    message(FATAL_ERROR "${what}: exit ${rc}, expected ${expected_rc} and '${regex}':\n${out}")
  endif()
endfunction()

function(px expected_rc regex)
  execute_process(COMMAND "${PX}" ${ARGN} WORKING_DIRECTORY "${src}" INPUT_FILE "${WORK}/empty"
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  check("px ${ARGN}" ${expected_rc} "${regex}" "${rc}" "${out}")
endfunction()

# On a terminal, giving `answers` (add_ask.py). Not on Windows.
function(px_asked answers regex)
  if(PYTHON)
    execute_process(COMMAND "${PYTHON}" "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/add_ask.py" "${src}" ${answers} -- "${PX}" ${ARGN}
      OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
    check("px ${ARGN} (${answers})" 0 "${regex}" "${rc}" "${out}")
  endif()
endfunction()

# The CMakeLists.txt of a target, whole.
function(expect_list file expected)
  file(READ "${src}/${file}" now)
  if(NOT now STREQUAL expected)
    message(FATAL_ERROR "${file}: expected\n${expected}got\n${now}")
  endif()
endfunction()

function(expect_untouched what)
  file(READ "${src}/cmake/deps.cmake" now)
  if(NOT now STREQUAL untouched)
    message(FATAL_ERROR "${what}: cmake/deps.cmake changed:\n${now}")
  endif()
endfunction()

file(WRITE "${WORK}/empty" "")
file(WRITE "${WORK}/one/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)
project(one LANGUAGES CXX)
add_library(one INTERFACE)
target_include_directories(one INTERFACE \"\${CMAKE_CURRENT_SOURCE_DIR}/include\")
add_library(one::one ALIAS one)
")
file(WRITE "${WORK}/one/include/one.hpp" "inline int one() { return 1; }\n")
repo(one "tag v1.9.0" "tag v1.10.0" "tag v2.0.0-rc1" "tag nightly")
# Several libraries, named unlike the repo.
file(WRITE "${WORK}/many/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)
project(Suite LANGUAGES CXX)
foreach(lib core_shared extra)
  add_library(\${lib} INTERFACE)
  target_include_directories(\${lib} INTERFACE \"\${CMAKE_CURRENT_SOURCE_DIR}/include\")
endforeach()
add_library(Suite::Core ALIAS core_shared)
")
file(WRITE "${WORK}/many/include/many.hpp" "")
repo(many "tag 1.0")
file(WRITE "${WORK}/plain/plain.hpp" "")
repo(plain "branch -M trunk")
file(WRITE "${WORK}/broken/CMakeLists.txt" "message(FATAL_ERROR \"needs a thing\")\n")
repo(broken "tag 1.0")

set(url "file://${WORK}")
if(NOT WORK MATCHES "^/")
  set(url "file:///${WORK}")
endif()

px(1 "one of Suite::Core Suite::extra" add "${url}/many")
px(1 "did you mean Suite::Core.*one of" add "${url}/many" --target Suite::Cora)
px(1 "has no zzz: --target" add "${url}/many" --target zzz)
px(1 "needs a thing.*declare it by hand with OPTIONS" add "${url}/broken")
px(1 "no release tag in .*branches: trunk" add "${url}/plain")
px(1 "no tag or branch '1.9.1'.*did you mean v1.9.0" add "${url}/one@1.9.1")
px(1 "got 'one'" add one)
expect_untouched("refused adds")
px(1 "no dependency to link" link)
# The template's tests are a target already: the second question, left as it is.
px_asked("down;enter" "several libraries. Which one.*Added Suite::extra 1.0.*Who uses Suite::extra.*px link Suite::extra"
  add "${url}/many")
file(WRITE "${src}/cmake/deps.cmake" "${untouched}")
px_asked("y;enter" "Did you mean Suite::Core.*Added Suite::Core" add "${url}/many" --target Suite::Cora)
file(WRITE "${src}/cmake/deps.cmake" "${untouched}")

px(0 "Added one::one v1.10.0 .*DEPS one::one" add "${url}/one")
px(1 "already in cmake/deps.cmake" add "${url}/one@1.9.0")
px(0 "Added Suite::Core 1.0" add "${url}/many" --target suite::core)
px(0 "Added plain::plain trunk .*headers only" add "${url}/plain@trunk")
px(0 "" new app)
px(0 "" new util --lib)

# px link: by name, only what isn't there; other targets' text kept.
px(1 "without a terminal: px link" link)
px(1 "without a terminal: px link" link one)
px(1 "no dependency 'onne': did you mean one::one" link onne app)
px(1 "no target 'ap': did you mean app" link one ap)
px(0 "app: DEPS one::one.*util: DEPS one::one" link one app util)
px(0 "nothing to change" link one::one app)
px(0 "app: DEPS myproj::util" link util app)
px(1 "no target 'util'" link util util)
expect_list(projects/app/CMakeLists.txt "px_make_exe(app DEPS one::one myproj::util)\n")
px(0 "util: PRIVATE_DEPS one::one" link one util --private)
expect_list(projects/util/CMakeLists.txt "px_make_lib(util SHARED PRIVATE_DEPS one::one)\n")
px(0 "util: one::one removed" link one util --remove)
expect_list(projects/util/CMakeLists.txt "px_make_lib(util SHARED)\n")
px(0 "tests: DEPS one::one" link one tests)
px(0 "tests: one::one removed" link one tests --remove)

# A project that no longer configures: the files are put back.
file(READ "${src}/cmake/deps.cmake" deps)
file(APPEND "${src}/cmake/deps.cmake" "px_find_dependency(Nope::nope OPTIONAL)\n")
px(1 "Nope::nope.*as they were" link nope util)
expect_list(projects/util/CMakeLists.txt "px_make_lib(util SHARED)\n")
file(WRITE "${src}/cmake/deps.cmake" "${deps}")

# Laid out in lines, with comments, and what isn't edited.
set(before "px_make_lib(util SHARED
  DEPS
    one::one  # the (first) one
    # px_make_lib(util
    Suite::Core
  VERSION 2 # keep
)
")
file(WRITE "${src}/projects/util/CMakeLists.txt" "${before}")
px(0 "util: DEPS plain::plain" link plain util)
string(REPLACE "    Suite::Core\n" "    Suite::Core\n    plain::plain\n" after "${before}")
expect_list(projects/util/CMakeLists.txt "${after}")
px(0 "util: PRIVATE_DEPS plain::plain" link plain util --private)
string(REPLACE "# keep\n" "# keep\n  PRIVATE_DEPS plain::plain\n" after "${before}")
expect_list(projects/util/CMakeLists.txt "${after}")
px(0 "util: plain::plain removed" link plain util --remove)
expect_list(projects/util/CMakeLists.txt "${before}")
file(WRITE "${src}/projects/util/CMakeLists.txt" "if(ON)\n  px_make_lib(util SHARED)\nendif()\n")
px(1 "util: it's in an if.*projects/util/CMakeLists.txt:2 by hand: DEPS one::one" link one util)
file(WRITE "${src}/projects/util/CMakeLists.txt" "px_make_lib(util SHARED)\n")

# The questions. Rows: one, Suite, plain, util; then app, util, tests.
file(WRITE "${src}/projects/app/CMakeLists.txt" "px_make_exe(app DEPS one::one)\n")
if(PYTHON)
  px_asked("down down;space down space;down" "Which dependency.*Who uses plain::plain.*Where does util.*PRIVATE_DEPS plain::plain" link)
  expect_list(projects/app/CMakeLists.txt "px_make_exe(app DEPS one::one plain::plain)\n")
  expect_list(projects/util/CMakeLists.txt "px_make_lib(util SHARED PRIVATE_DEPS plain::plain)\n")
  # Unmarked: removed.
  px_asked("space" "app: plain::plain removed" link plain)
  expect_list(projects/app/CMakeLists.txt "px_make_exe(app DEPS one::one)\n")
  expect_list(projects/util/CMakeLists.txt "px_make_lib(util SHARED PRIVATE_DEPS plain::plain)\n")
endif()
px(0 "app: DEPS Suite::Core" link core app)
px(0 "app: DEPS plain::plain" link plain app)
file(WRITE "${src}/projects/app/main.cpp" "#include <many.hpp>\n#include <one.hpp>\n#include <plain.hpp>\nint main() { return one() - 1; }\n")
px(0 "RUN" run app)
message(STATUS "px add, px link: checked")
