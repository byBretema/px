include_guard(DIRECTORY)

px_import_dependency(fmt::fmt
  GITHUB      fmtlib/fmt
  TAG         11.1.4
  INCLUDE_DIR include
  OPTIONS     FMT_INSTALL=ON
              FMT_TEST=OFF
              FMT_DOC=OFF
              FMT_DEBUG_POSTFIX=
              BUILD_SHARED_LIBS=OFF
)

px_import_dependency(utfcpp::utfcpp
  GITHUB      nemtrif/utfcpp
  TAG         v4.0.6
  PACKAGE     utf8cpp
  PATCH       ${CMAKE_CURRENT_LIST_DIR}/patches/utfcpp.cmake
              ${CMAKE_CURRENT_LIST_DIR}/patches/utfcpp_cache.cmake
)

# Install rules off: hdr exposes it, and px installs its headers itself
# (header-only, links nothing), so generate must not need its export set.
# No INCLUDE_DIR, as utfcpp: its target's own.
px_import_dependency(argparse::argparse
  GITHUB      p-ranav/argparse
  TAG         v3.2
  PATCH       ${CMAKE_CURRENT_LIST_DIR}/patches/argparse.patch
  OPTIONS     ARGPARSE_INSTALL=OFF
)

# A system package: stat links it (LINK_ONLY in its interface), so the
# installed config must find it again for consume_* (no Threads::Threads
# otherwise).
px_find_dependency(Threads::Threads)

# fmt's BUILD_SHARED_LIBS=OFF and utfcpp's option(BUILD_SHARED_LIBS ON)
# (utfcpp_cache.cmake) were theirs alone: nothing reaches later deps.
if(DEFINED CACHE{BUILD_SHARED_LIBS})
  px_log_fatal("BUILD_SHARED_LIBS left in the cache by a dep: $CACHE{BUILD_SHARED_LIBS}")
endif()
