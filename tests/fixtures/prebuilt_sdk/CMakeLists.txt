# Binary-only libraries as a vendor ships them (include/, lib/, bin/), a static
# one and a shared one, installed by the driver for app_prebuilt's
# px_import_prebuilt.
cmake_minimum_required(VERSION 3.28)
project(prebuilt_sdk CXX)
add_library(sdk STATIC sdk.cpp)
target_include_directories(sdk PRIVATE include)
add_library(dyn SHARED dyn.cpp)
target_include_directories(dyn PRIVATE include)
target_compile_definitions(dyn PRIVATE DYN_BUILDING)
# Versioned: the app links libdyn.so, but needs libdyn.so.1 at run time.
set_target_properties(dyn PROPERTIES VERSION 1.2.3 SOVERSION 1)
install(TARGETS sdk dyn ARCHIVE DESTINATION lib LIBRARY DESTINATION lib RUNTIME DESTINATION bin)
install(DIRECTORY include/ DESTINATION include)
