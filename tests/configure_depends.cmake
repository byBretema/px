# cmake -D BUILD=<Ninja build dir> -D "FILES=<a;b>" -P configure_depends.cmake
# Each file is one the build re-runs CMake for (build.ninja's RERUN_CMAKE inputs).
cmake_minimum_required(VERSION 3.28)
file(READ "${BUILD}/build.ninja" ninja)
string(REGEX MATCH "\nbuild build\\.ninja[^\n]*(\\$\n[^\n]*)*" rerun "${ninja}")
foreach(file IN LISTS FILES)
  string(FIND "${rerun}" "${file}" at)
  if(at EQUAL -1)
    message(FATAL_ERROR "${file}: editing it doesn't reconfigure ${BUILD}")
  endif()
endforeach()
message(STATUS "reconfigures on: ${FILES}")
