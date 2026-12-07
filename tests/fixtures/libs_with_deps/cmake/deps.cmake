include_guard(DIRECTORY)

px_import_dependency(fmt::fmt
  GITHUB      fmtlib/fmt
  TAG         11.1.4
  INCLUDE_DIR include
  OPTIONS     FMT_INSTALL=ON
              FMT_TEST=OFF
              FMT_DOC=OFF
              FMT_DEBUG_POSTFIX=
)

px_import_dependency(utfcpp::utfcpp
  GITHUB      nemtrif/utfcpp
  TAG         v4.0.6
  INCLUDE_DIR source
  PACKAGE     utf8cpp
  PATCH       ${CMAKE_CURRENT_LIST_DIR}/patches/utfcpp.cmake
)

px_import_dependency(argparse::argparse
  GITHUB      p-ranav/argparse
  TAG         v3.2
  INCLUDE_DIR include
  PATCH       ${CMAKE_CURRENT_LIST_DIR}/patches/argparse.patch
  OPTIONS     ARGPARSE_INSTALL=ON
)
