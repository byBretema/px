# A binary-only library as a vendor ships it (include/, lib/), installed by the
# driver for app_prebuilt's px_import_prebuilt.
cmake_minimum_required(VERSION 3.28)
project(prebuilt_sdk CXX)
add_library(sdk STATIC sdk.cpp)
target_include_directories(sdk PRIVATE include)
install(TARGETS sdk ARCHIVE DESTINATION lib)
install(DIRECTORY include/ DESTINATION include)
