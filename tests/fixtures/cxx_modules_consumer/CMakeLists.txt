# A plain CMake project importing cxx_modules' installed modules
# (cxx_modules_consume, CMake 3.29+): CMake builds their module files from the
# installed interface units.
cmake_minimum_required(VERSION 3.28)
project(cxx_modules_consumer CXX)
# Module files are built per importer, and a compiler refuses one built with
# other language options: px builds without GNU extensions (-std=c++23).
set(CMAKE_CXX_EXTENSIONS OFF)
find_package(myproj REQUIRED CONFIG)
add_executable(consumer main.cpp)
target_link_libraries(consumer PRIVATE myproj::shapes)
target_compile_features(consumer PRIVATE cxx_std_23)
enable_testing()
add_test(NAME consumer COMMAND consumer)
