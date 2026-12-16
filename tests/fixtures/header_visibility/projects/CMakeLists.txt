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
  message(FATAL_ERROR "linked: LTO OFF left INTERPROCEDURAL_OPTIMIZATION_RELEASE ${lto}")
endif()
# STATIC libs: off by default, LTO ON follows the project's switch. The
# requests too: in Debug the project's switch is off, hiding them.
get_target_property(lto myproj_a INTERPROCEDURAL_OPTIMIZATION_RELEASE)
get_target_property(lto_on myproj_noheaders INTERPROCEDURAL_OPTIMIZATION_RELEASE)
if(NOT lto STREQUAL "OFF" OR NOT lto_on STREQUAL "${__px_lto}")
  message(FATAL_ERROR "STATIC LTO: a ${lto} (want OFF), noheaders ${lto_on} (want ${__px_lto})")
endif()
foreach(target_want linked:OFF myproj_a:OFF myproj_noheaders:ON legacy:ON)
  string(REPLACE ":" ";" target_want ${target_want})
  list(GET target_want 0 target)
  list(GET target_want 1 want)
  get_target_property(request ${target} __px_lto)
  if(NOT request STREQUAL want)
    message(FATAL_ERROR "${target}: LTO request ${request}, want ${want}")
  endif()
endforeach()
# LTO is set on or off on each own target. The directory variable is OFF, and
# defined: deps that turn their own LTO on when it isn't (SVT-AV1) don't, nor
# get targets others make here (Qt's resource objects).
get_target_property(lto legacy INTERPROCEDURAL_OPTIMIZATION_RELEASE)
if(lto MATCHES "NOTFOUND$" OR DEFINED CMAKE_INTERPROCEDURAL_OPTIMIZATION_RELEASE
    OR NOT DEFINED CMAKE_INTERPROCEDURAL_OPTIMIZATION OR CMAKE_INTERPROCEDURAL_OPTIMIZATION)
  message(FATAL_ERROR "legacy: LTO not set on the target (${lto}), or the directory variables not OFF")
endif()
