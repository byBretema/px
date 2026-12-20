cmake_minimum_required(VERSION 3.28)
# Laid over the template (tests/prepare.cmake): cmake/px/px.cmake is its loader.
include(cmake/px/px.cmake)

px_pre_project(PX_VERSION 0.10)
project(lib VERSION 1.2.3)
px_post_project()

add_subdirectory(projects)
if(PROJECT_IS_TOP_LEVEL)
  px_setup_testing()
  add_subdirectory(tests)
endif()

px_setup_export()
