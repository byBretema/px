# cmake -D OUT=<dir> -D REPO=<px checkout> -D DEPS=<deps dir> -D PX=<px CLI>
#       -P template_compat.cmake
# A project made from the latest released template this px must keep working
# with (same major; same minor while 0.x), upgraded by `px upgrade` (the
# checkout's CLI, so the checkout's template) and then driven by it against
# the checkout's framework/: what a project upgrading px runs into. Before
# the first such release (with cmake/px/), the project comes from `px init`,
# its cmake/px/ marked older so the upgrade still runs.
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
# Not PX_VERSION itself: on its own release tag there'd be nothing to upgrade.
set(latest "")
foreach(tag IN LISTS tags)
  string(REGEX REPLACE "refs/tags/v|\n" "" version "${tag}")
  if(version VERSION_GREATER latest AND version VERSION_LESS PX_VERSION)
    set(latest ${version})
  endif()
endforeach()

function(run)
  message("template_compat: ${ARGN}")
  execute_process(COMMAND ${ARGN} WORKING_DIRECTORY "${dir}" COMMAND_ERROR_IS_FATAL ANY)
endfunction()

set(dir "${OUT}/compat")
set(made_from "")
file(REMOVE_RECURSE "${dir}")
if(latest)
  set(release "${OUT}/compat_release")
  file(REMOVE_RECURSE "${release}")
  execute_process(COMMAND ${CMAKE_COMMAND} -E env GIT_TERMINAL_PROMPT=0
      git clone -q --depth 1 --branch v${latest} "${upstream}" "${release}"
    COMMAND_ERROR_IS_FATAL ANY)
  if(EXISTS "${release}/template/cmake/px/px.cmake")
    file(COPY "${release}/template/" DESTINATION "${dir}")
    set(made_from v${latest})
  endif()
  file(REMOVE_RECURSE "${release}")
endif()
if(NOT made_from)
  execute_process(COMMAND "${PX}" init compat WORKING_DIRECTORY "${OUT}" COMMAND_ERROR_IS_FATAL ANY)
  file(READ "${dir}/cmake/px/px.cmake" loader)
  string(REGEX REPLACE "\nset\\(__px_version [^)]*\\)" "\nset(__px_version ${major}.0.0)" loader "${loader}")
  file(WRITE "${dir}/cmake/px/px.cmake" "${loader}")
  set(made_from "this checkout, marked ${major}.0.0")
endif()
message("template_compat: project from the template of ${made_from}")

set(ENV{PX_DIR} "${REPO}/framework")
set(ENV{PX_DEPS_DIR} "${DEPS}")
file(STRINGS "${dir}/cmake/px/px.cmake" old_line REGEX "^set\\(__px_version ")
string(REGEX REPLACE "^set\\(__px_version ([^)]*)\\)$" "\\1" old_version "${old_line}")
run("${PX}" upgrade)
file(STRINGS "${dir}/cmake/px/px.cmake" line REGEX "^set\\(__px_version ")
if(NOT line STREQUAL "set(__px_version ${PX_VERSION})")
  message(FATAL_ERROR "px upgrade left cmake/px/px.cmake at '${line}', not ${PX_VERSION}")
endif()
# The replaced cmake/px/ is kept as it was, in cmake/px_<old>.bak/.
file(STRINGS "${dir}/cmake/px_${old_version}.bak/px.cmake" bak_line REGEX "^set\\(__px_version ")
if(NOT bak_line STREQUAL old_line)
  message(FATAL_ERROR "px upgrade kept no cmake/px_${old_version}.bak/px.cmake of '${old_line}' (got '${bak_line}')")
endif()
# The format check: template_compat_format, as CI's compiler jobs lack the pinned clang-format.
foreach(args "new util --static" "new app" "new geo --test" "build" "run app" "build --strict" "test" "list")
  separate_arguments(args)
  run("${PX}" ${args})
endforeach()
