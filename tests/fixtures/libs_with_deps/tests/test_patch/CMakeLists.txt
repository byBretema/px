# $<COMPILE_ONLY:>/$<LINK_ONLY:> go through the px wrapper too: utf8.h is
# only on its INCLUDE_DIR. An OS prefix links on that OS only: the other
# OS's lib doesn't exist.
if(WIN32)
  set(other_os linux)
else()
  set(other_os windows)
endif()
px_make_test(test_patch DEPS "$<COMPILE_ONLY:utfcpp::utfcpp>" argparse::argparse
  PRIVATE_DEPS "$<LINK_ONLY:fmt::fmt>" windows:ws2_32 unix:m linux:${CMAKE_DL_LIBS} ${other_os}:px_no_such_lib)

# The dep's whole (patched) checkout, past its INCLUDE_DIR.
px_dep_source_dir(utfcpp::utfcpp utfcpp_src)
if(NOT EXISTS "${utfcpp_src}/CMakeLists.txt")
  message(FATAL_ERROR "px_dep_source_dir(utfcpp::utfcpp): '${utfcpp_src}'")
endif()
