# cmake -D OUT=<dir> -D REPO=<px checkout> -D DEPS=<deps dir> -P template_compat.cmake
# A project made from the latest released template this px must keep working
# with (same major; same minor while 0.x), driven by that template's own
# justfile against the checkout's framework/: what a project that upgrades
# px without recopying its justfile, presets and cmake/px.cmake runs into.
cmake_minimum_required(VERSION 3.28)

include("${REPO}/framework/version.cmake")
string(REPLACE "." ";" parts "${PX_VERSION}")
list(GET parts 0 major)
list(GET parts 1 minor)
set(prefix "v${major}\\.")
if(major EQUAL 0)
  string(APPEND prefix "${minor}\\.")
endif()

set(upstream https://github.com/byBretema/px.git)
execute_process(COMMAND ${CMAKE_COMMAND} -E env GIT_TERMINAL_PROMPT=0 git ls-remote --tags --refs "${upstream}" "v*"
  OUTPUT_VARIABLE refs COMMAND_ERROR_IS_FATAL ANY)
string(REGEX MATCHALL "refs/tags/${prefix}[0-9]+\n" tags "${refs}")
set(latest "")
foreach(tag IN LISTS tags)
  string(REGEX REPLACE "refs/tags/v|\n" "" version "${tag}")
  if(version VERSION_GREATER latest)
    set(latest ${version})
  endif()
endforeach()
if(NOT latest)
  message("template_compat: no release matches ${prefix} yet")
  return()
endif()

set(dir "${OUT}/compat")
file(REMOVE_RECURSE "${dir}")
file(MAKE_DIRECTORY "${dir}")
execute_process(COMMAND ${CMAKE_COMMAND} -D PX_GIT_TAG=v${latest} -P "${REPO}/new.cmake"
  WORKING_DIRECTORY "${dir}" COMMAND_ERROR_IS_FATAL ANY)

set(ENV{PX_DIR} "${REPO}/framework")
set(ENV{PX_DEPS_DIR} "${DEPS}")
foreach(args "add_lib util STATIC" "add_exe app" "build" "run app" "strict=true build" "test" "format_check" "list all")
  separate_arguments(args)
  message("template_compat (v${latest} template): just ${args}")
  execute_process(COMMAND just ${args} WORKING_DIRECTORY "${dir}" COMMAND_ERROR_IS_FATAL ANY)
endforeach()
