# cmake -D TEMPLATE=<dir> -D PX_DIR=<dir> -D WORK=<dir> -P msvc_env.cmake
# Windows: Ninja with cl from a shell without VS's compiler environment
# (INCLUDE, LIB, VS and SDK dirs on PATH all dropped here): px takes it from
# vcvarsall at configure, and the build, run later from that same plain
# environment, still finds headers and libraries.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
find_program(ninja ninja REQUIRED)

foreach(name INCLUDE LIB LIBPATH EXTERNAL_INCLUDE VSCMD_VER VCINSTALLDIR VCToolsInstallDir VSINSTALLDIR
    WindowsSdkDir UniversalCRTSdkDir DevEnvDir CC CXX)
  unset(ENV{${name}})
endforeach()
set(path "$ENV{PATH}")
set(kept "")
foreach(dir IN LISTS path)
  string(TOLOWER "${dir}" lower)
  if(NOT lower MATCHES "microsoft visual studio|windows kits|\\\\llvm|/llvm")
    list(APPEND kept "${dir}")
  endif()
endforeach()
set(ENV{PATH} "${kept}")

set(src "${WORK}/project")
file(COPY "${TEMPLATE}/" DESTINATION "${src}")
file(WRITE "${src}/projects/CMakeLists.txt" "add_subdirectory(util)\nadd_subdirectory(app)\n")
file(WRITE "${src}/projects/util/CMakeLists.txt" "px_make_lib(util SHARED)\n")
file(WRITE "${src}/projects/util/util.hpp"
  "#pragma once\n#include <string>\n#include \"myproj/util/export.hpp\"\nMYPROJ_UTIL_API std::string util_value();\n")
file(WRITE "${src}/projects/util/util.cpp"
  "#include \"util.hpp\"\n#include <windows.h>\nstd::string util_value() { return GetCurrentProcessId() ? \"42\" : \"\"; }\n")
file(WRITE "${src}/projects/app/CMakeLists.txt" "px_make_exe(app DEPS myproj::util)\n")
file(WRITE "${src}/projects/app/main.cpp"
  "#include \"myproj/util/util.hpp\"\nint main() { return util_value() == \"42\" ? 0 : 1; }\n")
file(WRITE "${src}/tests/CMakeLists.txt" "")
set(build "${src}/.build/debug")

function(run what)
  execute_process(COMMAND ${ARGN} OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if(rc)
    message(FATAL_ERROR "${what} failed:\n${out}")
  endif()
  set(out "${out}" PARENT_SCOPE)
endfunction()

foreach(round first again)
  run("configure (${round})" "${CMAKE_COMMAND}" -S "${src}" -B "${build}" -G Ninja
    -D "CMAKE_MAKE_PROGRAM=${ninja}" -D CMAKE_BUILD_TYPE=Debug -D CMAKE_C_COMPILER=cl -D CMAKE_CXX_COMPILER=cl
    -D "PX_DIR=${PX_DIR}" -D "PX_DEPS_DIR=${WORK}/deps" -D PX_DEPS_LOCK=)
  if(NOT out MATCHES "Compiler environment -> vcvarsall [a-z0-9]+ \\(")
    message(FATAL_ERROR "configure (${round}) didn't take vcvarsall's environment:\n${out}")
  endif()
  run("build (${round})" "${CMAKE_COMMAND}" --build "${build}")
  run("app (${round})" "${build}/bin/app.exe")
  # A source edit: rebuilt by Ninja alone, from this plain environment.
  file(APPEND "${src}/projects/util/util.cpp" "// ${round}\n")
endforeach()
run("build (edited)" "${CMAKE_COMMAND}" --build "${build}")
# clang-cl, off PATH too: VS's own, where that component is installed.
file(GLOB llvm "$ENV{ProgramFiles}/Microsoft Visual Studio/*/*/VC/Tools/Llvm/x64/bin/clang-cl.exe")
if(llvm)
  run("configure (clang-cl)" "${CMAKE_COMMAND}" -S "${src}" -B "${build}-clang" -G Ninja
    -D "CMAKE_MAKE_PROGRAM=${ninja}" -D CMAKE_BUILD_TYPE=Debug -D CMAKE_C_COMPILER=clang-cl -D CMAKE_CXX_COMPILER=clang-cl
    -D "PX_DIR=${PX_DIR}" -D "PX_DEPS_DIR=${WORK}/deps" -D PX_DEPS_LOCK=)
  run("build (clang-cl)" "${CMAKE_COMMAND}" --build "${build}-clang")
  run("app (clang-cl)" "${build}-clang/bin/app.exe")
endif()
message(STATUS "msvc_env: built and ran without VS's environment")
