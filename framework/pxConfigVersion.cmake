# find_package(px <version>): the same major, at least <version>. In 0.x a
# minor bump may break: a request for this minor, or for one down to
# PX_COMPAT_OLDEST (whose behaviour this px keeps, gated on the project's
# px_pre_project(PX_VERSION)).
include("${CMAKE_CURRENT_LIST_DIR}/version.cmake")
set(PACKAGE_VERSION ${PX_VERSION})
string(REPLACE "." ";" parts "${PX_VERSION}")
list(GET parts 0 major)

set(PACKAGE_VERSION_COMPATIBLE FALSE)
if(NOT PACKAGE_FIND_VERSION)
  set(PACKAGE_VERSION_COMPATIBLE TRUE)
elseif(PACKAGE_FIND_VERSION VERSION_LESS_EQUAL PX_VERSION
       AND PACKAGE_FIND_VERSION_MAJOR EQUAL major
       AND (major GREATER 0
            OR "${PACKAGE_FIND_VERSION_MAJOR}.${PACKAGE_FIND_VERSION_MINOR}" VERSION_GREATER_EQUAL PX_COMPAT_OLDEST))
  set(PACKAGE_VERSION_COMPATIBLE TRUE)
endif()
# A range's upper end (find_package(px 0.10.0...<0.11)): the project's
# cmake/px/px.cmake asks an installed px for its own minor only.
if(PACKAGE_VERSION_COMPATIBLE AND PACKAGE_FIND_VERSION_RANGE)
  if((PACKAGE_FIND_VERSION_RANGE_MAX STREQUAL "EXCLUDE" AND PX_VERSION VERSION_GREATER_EQUAL PACKAGE_FIND_VERSION_MAX)
     OR (PACKAGE_FIND_VERSION_RANGE_MAX STREQUAL "INCLUDE" AND PX_VERSION VERSION_GREATER PACKAGE_FIND_VERSION_MAX))
    set(PACKAGE_VERSION_COMPATIBLE FALSE)
  endif()
endif()
if(PACKAGE_FIND_VERSION VERSION_EQUAL PX_VERSION)
  set(PACKAGE_VERSION_EXACT TRUE)
endif()
