# cmake -D OUT=<dir> -D REPO=<px checkout> -D PX_REPO=<px_repo.cmake's repo>
#       -D DEPS=<deps dir> -P template_compat.cmake
# A project made from the latest released template this px must keep working
# with (same major; same minor while 0.x), upgraded by its own `just upgrade`
# to this checkout (PX_REPO, tagged v<PX_VERSION>), then driven by its own
# justfile against the checkout's framework/: what a project upgrading px
# runs into. Before the first such release (with cmake/px/), the project
# comes from PX_REPO, its cmake/px/ marked older so the upgrade still runs.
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
  if(version VERSION_GREATER latest AND version VERSION_LESS_EQUAL PX_VERSION)
    set(latest ${version})
  endif()
endforeach()

function(run)
  message("template_compat: ${ARGN}")
  execute_process(COMMAND ${ARGN} WORKING_DIRECTORY "${dir}" COMMAND_ERROR_IS_FATAL ANY)
endfunction()

set(dir "${OUT}/compat")
set(made_from "")
if(latest)
  file(REMOVE_RECURSE "${dir}")
  file(MAKE_DIRECTORY "${dir}")
  run(${CMAKE_COMMAND} -D PX_GIT_TAG=v${latest} -P "${REPO}/new.cmake")
  if(EXISTS "${dir}/cmake/px/px.cmake")
    set(made_from v${latest})
  endif()
endif()
if(NOT made_from)
  file(REMOVE_RECURSE "${dir}")
  file(MAKE_DIRECTORY "${dir}")
  run(${CMAKE_COMMAND} -D "PX_GIT_REPOSITORY=${PX_REPO}" -P "${REPO}/new.cmake")
  file(READ "${dir}/cmake/px/px.cmake" loader)
  string(REGEX REPLACE "\nset\\(__px_version [^)]*\\)" "\nset(__px_version ${major}.0.0)" loader "${loader}")
  file(WRITE "${dir}/cmake/px/px.cmake" "${loader}")
  set(made_from "this checkout, marked ${major}.0.0")
endif()
message("template_compat: project from the template of ${made_from}")

set(ENV{PX_DIR} "${REPO}/framework")
set(ENV{PX_DEPS_DIR} "${DEPS}")
set(ENV{PX_GIT_REPOSITORY} "${PX_REPO}")
run(just upgrade ${PX_VERSION})
file(STRINGS "${dir}/cmake/px/px.cmake" line REGEX "^set\\(__px_version ")
if(NOT line STREQUAL "set(__px_version ${PX_VERSION})")
  message(FATAL_ERROR "just upgrade left cmake/px/px.cmake at '${line}', not ${PX_VERSION}")
endif()
# format_check: template_compat_format, as CI's compiler jobs lack the pinned clang-format.
foreach(args "add_lib util STATIC" "add_exe app" "build" "run app" "strict=true build" "test" "list all")
  separate_arguments(args)
  run(just ${args})
endforeach()
