cmake_minimum_required(VERSION 3.28)

include(cmake/px/px.cmake)

px_pre_project(PX_VERSION 0.12)
project(myproj VERSION 0.1.0 DESCRIPTION "")
px_post_project()

px_log_header("Sub Projects")
add_subdirectory(projects)

# Tests are skipped when used as a subproject.
if(PROJECT_IS_TOP_LEVEL)
  px_setup_testing()
  add_subdirectory(tests)
endif()

px_setup_export()

px_log_header("Done!")
