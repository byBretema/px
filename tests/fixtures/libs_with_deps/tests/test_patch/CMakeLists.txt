px_make_test(test_patch DEPS utfcpp::utfcpp argparse::argparse)

# The dep's whole (patched) checkout, past its INCLUDE_DIR.
px_dep_source_dir(utfcpp::utfcpp utfcpp_src)
if(NOT EXISTS "${utfcpp_src}/CMakeLists.txt")
  message(FATAL_ERROR "px_dep_source_dir(utfcpp::utfcpp): '${utfcpp_src}'")
endif()
