cmake_minimum_required(VERSION 3.28)
# Laid over the template (tests/prepare.cmake): cmake/px.cmake is its loader.
include(cmake/px.cmake)

px_pre_project()
project(lib VERSION 1.2.3)
px_post_project()

add_subdirectory(projects)
if(PROJECT_IS_TOP_LEVEL)
  px_setup_testing()
  add_subdirectory(tests)
endif()

px_setup_export()
