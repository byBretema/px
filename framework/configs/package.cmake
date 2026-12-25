# CPack over px_setup_export's install rules: targets package, package_source.
if(NOT CPACK_GENERATOR)
  if(WIN32)
    set(CPACK_GENERATOR ZIP)
  else()
    set(CPACK_GENERATOR TGZ)
  endif()
endif()
# The project's own CPACK_* (set before px_setup_export) win.
if(NOT DEFINED CPACK_SOURCE_GENERATOR)
  set(CPACK_SOURCE_GENERATOR "${CPACK_GENERATOR}")
endif()
if(NOT DEFINED CPACK_PACKAGE_DIRECTORY)
  set(CPACK_PACKAGE_DIRECTORY "${CMAKE_BINARY_DIR}/packages")
endif()

# Regexes below need no double escaping.
set(CPACK_VERBATIM_VARIABLES ON)

# px's dirs anywhere (dot dirs are never sources), build/ and
# compile_commands.json at the root only (projects/build/ may be source).
if(NOT DEFINED CPACK_SOURCE_IGNORE_FILES)
  string(REGEX REPLACE "([][+.*()^$?|\\{}])" "\\\\\\1" __root "${CMAKE_SOURCE_DIR}")
  set(CPACK_SOURCE_IGNORE_FILES
    "/\\.git(/|$)"  # a dir, or a file in git worktrees
    "/\\.build/" "/\\.install/"
    "/\\.deps/"
    "/\\.cache/"
    "^${__root}/build/"
    "^${__root}/compile_commands\\.json$"
    "/\\.claude/")
endif()

# One package of everything, unless the project asks for one per component
# (CPACK_DEB_COMPONENT_INSTALL, CPACK_RPM_COMPONENT_INSTALL,
# CPACK_ARCHIVE_COMPONENT_INSTALL): Development's then needs Runtime's.
get_cmake_property(__components COMPONENTS)
# Not those only deps' rules name (fmt's fmt_core): these run in px's, so each
# would be an empty package. One the project's files name too stays.
get_property(__dep_components GLOBAL PROPERTY __px_dep_components)
if(__dep_components AND NOT DEFINED CPACK_COMPONENTS_ALL)
  list(REMOVE_DUPLICATES __dep_components)
  __px_own_cmake_text(__own_text "${PROJECT_SOURCE_DIR}")
  foreach(__component IN LISTS __dep_components)
    string(FIND "${__own_text}" "${__component}" __pos)
    if(__pos EQUAL -1 AND NOT __component MATCHES "^(Runtime|Development)$")
      list(REMOVE_ITEM __components "${__component}")
    endif()
  endforeach()
  set(CPACK_COMPONENTS_ALL ${__components})
endif()
if("Runtime" IN_LIST __components AND "Development" IN_LIST __components)
  if(NOT DEFINED CPACK_COMPONENT_DEVELOPMENT_DEPENDS)
    set(CPACK_COMPONENT_DEVELOPMENT_DEPENDS Runtime)
  endif()
  if(NOT DEFINED CPACK_DEBIAN_ENABLE_COMPONENT_DEPENDS)
    set(CPACK_DEBIAN_ENABLE_COMPONENT_DEPENDS ON)
  endif()
endif()

include(CPack)
