# Misused px calls must stop configure, or warn where noted, naming the problem
# (-D CASE=<case>).
cmake_minimum_required(VERSION 3.28)

find_package(px REQUIRED CONFIG PATHS "${CMAKE_CURRENT_LIST_DIR}/../../../framework" NO_DEFAULT_PATH)
px_pre_project(PX_VERSION 0.2)
project(api_misuse CXX)
px_post_project()

if(CASE STREQUAL "make_unknown")
  px_make_exe(app DEP fmt::fmt)
elseif(CASE STREQUAL "import_unknown")
  px_import_dependency(fmt::fmt GITHUB fmtlib/fmt TAG 11.1.4 INCLUDE_DIR include OPTION FMT_TEST=OFF)
elseif(CASE STREQUAL "import_two_sources")
  px_import_dependency(fmt::fmt GITHUB fmtlib/fmt REPOSITORY https://example.com/fmt.git TAG 11.1.4 INCLUDE_DIR include)
elseif(CASE STREQUAL "export_unknown")
  px_setup_export(DEPS Qt6)
elseif(CASE STREQUAL "source_dir_unknown")
  px_dep_source_dir(fmt::fmt fmt_src)
elseif(CASE STREQUAL "import_missing")
  px_import_dependency(fmt::fmt GITHUB fmtlib/fmt TAG 11.1.4)
elseif(CASE STREQUAL "import_genex_option")
  # A warning: fmt never reads it.
  px_import_dependency(fmt::fmt GITHUB fmtlib/fmt TAG 11.1.4 INCLUDE_DIR include OPTIONS FMT_TEST=OFF "FMT_PX_UNUSED=$<BOOL:1>")
elseif(CASE STREQUAL "export_header")
  add_subdirectory(export_header)
elseif(CASE STREQUAL "no_install_needed")
  add_subdirectory(no_install_tool)
  add_subdirectory(no_install_app)
  px_setup_export()
elseif(CASE STREQUAL "moc_header_only")
  # A warning, not an error: configure goes on.
  add_subdirectory(moc_header_only)
endif()
