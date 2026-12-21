# A plain CMake project using legacy_migration's install (legacy_consume): its
# legacy libs come in its package as myproj::<name>, as its px ones do.
cmake_minimum_required(VERSION 3.28)
project(legacy_consumer CXX)
find_package(myproj REQUIRED CONFIG)
add_executable(consumer main.cpp)
target_link_libraries(consumer PRIVATE myproj::oldshared myproj::pxshared)
enable_testing()
add_test(NAME consumer COMMAND consumer)
