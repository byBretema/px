# cmake -D TEMPLATE=<dir> -D PX_DIR=<dir> -D WORK=<dir> -P install_components.cmake
# `cmake --install --component`: Runtime has what runs, Development the rest,
# together a plain install, none in both; a dep (whose rules name no
# component) is whole in Runtime when SHARED, else in Development. A SHARED
# lib's soname is the project's major, <major>.<minor> in 0.x.
cmake_minimum_required(VERSION 3.28)
find_package(Git REQUIRED)
file(REMOVE_RECURSE "${WORK}")
set(src "${WORK}/project")
set(build "${WORK}/build")

function(run)
  execute_process(COMMAND ${ARGN} OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if(rc)
    list(JOIN ARGN " " cmd)
    message(FATAL_ERROR "${cmd}: ${rc}\n${out}")
  endif()
  set(out "${out}" PARENT_SCOPE)
endfunction()

set(dep "${WORK}/dep")
file(WRITE "${dep}/CMakeLists.txt" "cmake_minimum_required(VERSION 3.28)
project(dep VERSION 1.0 LANGUAGES CXX)
add_library(dep dep.cpp)
add_library(dep::dep ALIAS dep)
target_include_directories(dep PUBLIC \"$<BUILD_INTERFACE:\${CMAKE_CURRENT_SOURCE_DIR}/include>\" $<INSTALL_INTERFACE:include>)
install(TARGETS dep EXPORT dep-targets)
install(EXPORT dep-targets NAMESPACE dep:: FILE depConfig.cmake DESTINATION lib/cmake/dep)
install(DIRECTORY include/ DESTINATION include)
")
file(WRITE "${dep}/include/dep/dep.hpp" "#pragma once\nint dep_value();\n")
file(WRITE "${dep}/dep.cpp" "#include <dep/dep.hpp>\nint dep_value() { return 42; }\n")
set(git "${GIT_EXECUTABLE}" -C "${dep}" -c user.name=px -c user.email=px@example.invalid -c commit.gpgsign=false)
run(${git} init -q)
run(${git} add -A)
run(${git} commit -q -m dep)
run(${git} tag v1)

file(COPY "${TEMPLATE}/" DESTINATION "${src}")
file(WRITE "${src}/cmake/deps.cmake"
  "px_import_dependency(dep::dep REPOSITORY \"file://${dep}\" TAG v1 INCLUDE_DIR include OPTIONS BUILD_SHARED_LIBS=\${DEP_SHARED})\n")
file(WRITE "${src}/projects/CMakeLists.txt" "add_subdirectory(util)\nadd_subdirectory(st)\nadd_subdirectory(plug)\nadd_subdirectory(app)\n")
file(WRITE "${src}/projects/util/CMakeLists.txt" "px_make_lib(util SHARED DEPS dep::dep)\n")
file(WRITE "${src}/projects/util/util.hpp"
  "#pragma once\n#include \"myproj/util/export.hpp\"\nMYPROJ_UTIL_API int util_value();\n")
file(WRITE "${src}/projects/util/util.cpp"
  "#include \"util.hpp\"\n#include <dep/dep.hpp>\nint util_value() { return dep_value(); }\n")
file(WRITE "${src}/projects/st/CMakeLists.txt" "px_make_lib(st STATIC)\n")
file(WRITE "${src}/projects/st/st.hpp" "#pragma once\nint st_value();\n")
file(WRITE "${src}/projects/st/st.cpp" "#include \"st.hpp\"\nint st_value() { return 0; }\n")
file(WRITE "${src}/projects/plug/CMakeLists.txt" "px_make_lib(plug MODULE)\n")
file(WRITE "${src}/projects/plug/plug.cpp" "extern \"C\" int plug();\nextern \"C\" int plug() { return 0; }\n")
file(WRITE "${src}/projects/app/CMakeLists.txt" "px_make_exe(app DEPS myproj::util myproj::st)\npx_runtime_files(data.txt)\n")
file(WRITE "${src}/projects/app/data.txt" "data\n")
file(WRITE "${src}/projects/app/main.cpp" "#include \"myproj/st/st.hpp\"\n#include \"myproj/util/util.hpp\"\n"
  "int main() { return util_value() == 42 ? st_value() : 1; }\n")
file(WRITE "${src}/tests/CMakeLists.txt" "")
file(READ "${src}/CMakeLists.txt" root)

function(configure version shared)
  string(REGEX REPLACE "project\\(myproj VERSION [0-9.]+" "project(myproj VERSION ${version}" text "${root}")
  # Seen by CPack, a component a package each: no empty third one.
  string(APPEND text "get_cmake_property(components COMPONENTS)\nmessage(STATUS \"components: \${components}\")\n")
  file(WRITE "${src}/CMakeLists.txt" "${text}")
  run("${CMAKE_COMMAND}" -S "${src}" -B "${build}" -G Ninja -D CMAKE_BUILD_TYPE=Debug -D CMAKE_INSTALL_LIBDIR=lib
    -D "PX_DIR=${PX_DIR}" -D "PX_DEPS_DIR=${WORK}/deps" -D PX_DEPS_LOCK= -D DEP_SHARED=${shared})
  if(NOT out MATCHES "components: Development;Runtime\n")
    message(FATAL_ERROR "expected only the components Development and Runtime:\n${out}")
  endif()
  run("${CMAKE_COMMAND}" --build "${build}")
endfunction()

# <var>: the files a component (or all) installs, sorted.
function(installed var component)
  set(prefix "${WORK}/install_${component}")
  file(REMOVE_RECURSE "${prefix}")
  set(args "")
  if(NOT component STREQUAL "all")
    set(args --component ${component})
  endif()
  run("${CMAKE_COMMAND}" --install "${build}" --prefix "${prefix}" ${args})
  file(GLOB_RECURSE files LIST_DIRECTORIES false RELATIVE "${prefix}" "${prefix}/*")
  list(SORT files)
  set(${var} "${files}" PARENT_SCOPE)
endfunction()

function(expect_equal what got)
  set(expected ${ARGN})
  list(SORT expected)
  if(NOT "${got}" STREQUAL "${expected}")
    message(FATAL_ERROR "${what}:\n  got      ${got}\n  expected ${expected}")
  endif()
endfunction()

set(own_runtime bin/app bin/data.txt bin/libplug.so)
set(own_dev include/myproj/st/export.hpp include/myproj/st/st.hpp include/myproj/util/export.hpp include/myproj/util/util.hpp
  lib/cmake/myproj/myproj-targets-debug.cmake lib/cmake/myproj/myproj-targets.cmake
  lib/cmake/myproj/myprojConfig.cmake lib/cmake/myproj/myprojConfigVersion.cmake lib/libmyproj_st.a lib/libmyproj_util.so)
set(dep_files include/dep/dep.hpp lib/cmake/dep/depConfig.cmake lib/cmake/dep/depConfig-debug.cmake)

configure(0.2.5 OFF)
set(runtime ${own_runtime} lib/libmyproj_util.so.0.2 lib/libmyproj_util.so.0.2.5)
set(dev ${own_dev} ${dep_files} lib/libdep.a)
installed(files Runtime)
expect_equal("Runtime, dep STATIC" "${files}" ${runtime})
run("${WORK}/install_Runtime/bin/app")
installed(files Development)
expect_equal("Development, dep STATIC" "${files}" ${dev})
installed(files all)
expect_equal("a plain install" "${files}" ${runtime} ${dev})

configure(3.1.0 ON)
installed(files Runtime)
expect_equal("Runtime, dep SHARED" "${files}" ${own_runtime} ${dep_files} lib/libdep.so
  lib/libmyproj_util.so.3 lib/libmyproj_util.so.3.1.0)
run("${WORK}/install_Runtime/bin/app")
installed(files Development)
expect_equal("Development, dep SHARED" "${files}" ${own_dev})

# px_make_lib(VERSION): the lib's own, or none.
file(WRITE "${src}/projects/util/CMakeLists.txt" "px_make_lib(util SHARED VERSION 5.0.1 DEPS dep::dep)\n")
configure(3.1.0 OFF)
installed(files Runtime)
expect_equal("VERSION 5.0.1" "${files}" ${own_runtime} lib/libmyproj_util.so.5 lib/libmyproj_util.so.5.0.1)
file(WRITE "${src}/projects/util/CMakeLists.txt" "px_make_lib(util SHARED DEPS dep::dep VERSION OFF)\n")
configure(3.1.0 OFF)
installed(files Runtime)
expect_equal("VERSION OFF" "${files}" ${own_runtime} lib/libmyproj_util.so)
run("${WORK}/install_Runtime/bin/app")

# The deps dir px made ignores itself, whatever the repo's .gitignore.
file(READ "${WORK}/deps/.gitignore" ignored)
if(NOT ignored STREQUAL "*\n")
  message(FATAL_ERROR "deps/.gitignore: '${ignored}'")
endif()
message(STATUS "install components: all cases passed")
