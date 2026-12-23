# A dep whose targets are named neither <ns>::<name> nor <name>
# (api_misuse CASE=target_*).
cmake_minimum_required(VERSION 3.28)
project(mydep NONE)
add_library(mydep_core INTERFACE)
add_library(mydep_extra INTERFACE)
target_include_directories(mydep_extra INTERFACE a "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/b>")
# As a STATIC lib's PRIVATE link: mydep_bundled's include dir isn't its own.
add_library(mydep_bundled INTERFACE)
target_include_directories(mydep_bundled INTERFACE a)
add_library(mydep_plain INTERFACE)
target_link_libraries(mydep_plain INTERFACE "$<LINK_ONLY:mydep_bundled>")
# Not GLOBAL: doesn't exist outside this dir.
add_library(mydep_system INTERFACE IMPORTED)
