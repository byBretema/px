# cmake -D OUT=<dir> [-D "NAMES=<name>;..."] -P prepare.cmake
# Lays each template project fixture (tests/fixtures/<name>/ with a projects/
# dir) over a copy of the template, into OUT/<name>/: a project as a user
# would have it, where the template's `just` works. Its .env points `just` at
# this checkout's px. NAMES empty or ALL: every one. nested_px_tsan_lock also
# brings the libs_with_deps copy it nests, and its lock repo.
# Run again, it refreshes the copies: changed files only, removed ones go.
cmake_minimum_required(VERSION 3.28)

cmake_path(GET CMAKE_CURRENT_LIST_DIR PARENT_PATH repo)
set(fixtures "${CMAKE_CURRENT_LIST_DIR}/fixtures")

file(GLOB entries RELATIVE "${fixtures}" "${fixtures}/*")
set(all "")
foreach(name IN LISTS entries)
  if(IS_DIRECTORY "${fixtures}/${name}/projects")
    list(APPEND all ${name})
  endif()
endforeach()

if(NOT NAMES OR NAMES STREQUAL "ALL")
  set(NAMES ${all})
endif()
if("nested_px_tsan_lock" IN_LIST NAMES)
  list(APPEND NAMES libs_with_deps)
endif()
list(REMOVE_DUPLICATES NAMES)

foreach(name IN LISTS NAMES)
  if(NOT name IN_LIST all)
    list(JOIN all ", " all)
    message(FATAL_ERROR "no template project fixture '${name}' (ALL, ${all})")
  endif()
  set(DEST "${OUT}/${name}")
  set(SOURCES "${repo}/template;${fixtures}/${name}")
  include("${CMAKE_CURRENT_LIST_DIR}/instantiate.cmake")

  # Files the last run copied that are gone from the sources now.
  set(manifest "${OUT}/.prepared/${name}")
  if(EXISTS "${manifest}")
    file(STRINGS "${manifest}" previous)
    list(REMOVE_ITEM previous ${instantiated})
    foreach(file IN LISTS previous)
      file(REMOVE "${DEST}/${file}")
    endforeach()
  endif()
  list(JOIN instantiated "\n" content)
  file(WRITE "${manifest}" "${content}\n")

  # Deps sources shared with the test driver, except template_example_project's:
  # it patches deps differently.
  set(env "PX_DIR=${repo}/framework\nCCACHE_DIR=${OUT}/ccache\n")
  if(NOT name STREQUAL "template_example_project")
    string(APPEND env "PX_DEPS_DIR=${repo}/tests/.deps\n")
  endif()
  file(CONFIGURE OUTPUT "${DEST}/.env" CONTENT "${env}" @ONLY)

  if(name STREQUAL "nested_px_tsan_lock")
    execute_process(COMMAND ${CMAKE_COMMAND} -D MODE=repo -D "DIR=${DEST}" -P "${CMAKE_CURRENT_LIST_DIR}/lock.cmake"
      COMMAND_ERROR_IS_FATAL ANY)
  endif()
  message(STATUS "${name}: ${DEST}")
endforeach()
