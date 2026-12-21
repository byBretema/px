# Plain CMake (legacy_interface): its include dir, a source-tree path, would be installed.
add_library(badlib STATIC bad.cpp)
target_include_directories(badlib PUBLIC include)
