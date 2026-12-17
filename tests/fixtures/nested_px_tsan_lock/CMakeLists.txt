cmake_minimum_required(VERSION 3.28)
# Laid over the template (tests/prepare.cmake) next to the libs_with_deps
# copy, which it nests.
include(cmake/px/px.cmake)

px_pre_project(PX_VERSION 0.1)
project(nest)
px_post_project()

add_subdirectory(../libs_with_deps lib)
add_subdirectory(projects)
px_setup_testing()
add_subdirectory(tests)

if(NOT TARGET lib_tool)
  px_log_fatal("the nested project's exe should be named lib_tool")
endif()
get_target_property(marked lib_tool px_fixture_marked)
if(NOT marked)
  px_log_fatal("PX_TARGET should name the nested exe lib_tool")
endif()
