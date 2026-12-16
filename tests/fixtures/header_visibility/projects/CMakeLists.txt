# A target includes only the headers of libs it links: unlinked doesn't link
# a, so "myproj/a/a.hpp" isn't found (EXCLUDE_FROM_ALL: `px build unlinked`
# shows it). The driver deletes a/old.hpp: its stub must go.
# hidden_user calls a symbol hidden doesn't export: its own link must fail.
# linked includes a generated header (PX_GENERATED_DIR); legacy, a's headers
# through its LEGACY_INCLUDES. noheaders is a lib without headers.
file(CONFIGURE OUTPUT "${PX_GENERATED_DIR}/myproj/version.hpp"
  CONTENT "#define MYPROJ_VERSION_MAJOR @PROJECT_VERSION_MAJOR@\n" @ONLY)
add_subdirectory(a)
add_subdirectory(linked)
add_subdirectory(legacy)
add_subdirectory(unlinked)
add_subdirectory(hidden)
add_subdirectory(hidden_user)
add_subdirectory(noheaders)

# Lib headers are target sources (AUTOMOC, IDEs), EXCLUDEd ones aren't.
get_target_property(sources myproj_a SOURCES)
if(NOT sources MATCHES "/a\\.hpp(;|$)" OR sources MATCHES "other_os")
  message(FATAL_ERROR "myproj_a sources: ${sources}")
endif()
get_target_property(lto linked INTERPROCEDURAL_OPTIMIZATION_RELEASE)
if(NOT lto STREQUAL "OFF")
  message(FATAL_ERROR "linked: NO_LTO left INTERPROCEDURAL_OPTIMIZATION_RELEASE ${lto}")
endif()
# LTO is set on or off on each own target, never through the directory
# variables other targets (Qt's resource objects) would inherit.
get_target_property(lto legacy INTERPROCEDURAL_OPTIMIZATION_RELEASE)
if(lto MATCHES "NOTFOUND$" OR DEFINED CMAKE_INTERPROCEDURAL_OPTIMIZATION_RELEASE)
  message(FATAL_ERROR "legacy: LTO not set on the target (${lto}), or set for the directory")
endif()
