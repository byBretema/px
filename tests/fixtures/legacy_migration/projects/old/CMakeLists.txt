# Plain CMake, as the project had it before px; px adds it as it is.
# Writes into the source tree (px_add_legacy WRITES_SOURCES).
configure_file(version.h.in "${CMAKE_CURRENT_SOURCE_DIR}/include/oldcore/version.h")

add_library(oldcore STATIC core.cpp)
target_include_directories(oldcore PUBLIC
  "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>" "$<INSTALL_INTERFACE:include>")

# No export macros: built with the compiler's default visibility.
add_library(oldshared SHARED shared.cpp)
set_target_properties(oldshared PROPERTIES WINDOWS_EXPORT_ALL_SYMBOLS ON)
# fmt::fmt is px's dep (cmake/deps.cmake): linked through px's wrapper.
target_link_libraries(oldshared PUBLIC oldcore PRIVATE fmt::fmt)

add_executable(oldtool tool.cpp)
target_link_libraries(oldtool PRIVATE oldshared)

install(DIRECTORY include/ DESTINATION include)
