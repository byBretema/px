# cmake -D PX=<px> -D TEMPLATE=<dir> -D PX_DIR=<dir> -D WORK=<dir> -P compiler_flags.cmake
# px config --clang / --gcc: a <preset>-<compiler> preset in
# CMakeUserPresets.json, made once, plain cmake's too; kept by later commands;
# from one compiler to another on the same base preset. A preset with a fixed
# build dir isn't shared, an unknown one writes nothing. --deps-warnings.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
file(COPY "${TEMPLATE}/" DESTINATION "${WORK}")
file(WRITE "${WORK}/projects/app/CMakeLists.txt" "px_make_exe(app)\n")
file(WRITE "${WORK}/projects/app/main.cpp" "int main() { return 0; }\n")
file(WRITE "${WORK}/projects/CMakeLists.txt" "add_subdirectory(app)\n")
set(ENV{PX_DIR} "${PX_DIR}")
function(expect regex)
  execute_process(COMMAND ${ARGN} WORKING_DIRECTORY "${WORK}"
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if(rc OR NOT out MATCHES "${regex}")
    message(FATAL_ERROR "${ARGN}: no '${regex}' in\n${out}")
  endif()
  set(out "${out}" PARENT_SCOPE)
endfunction()
expect("preset debug-clang \\(clang.*Preset  -> debug-clang \\(Debug.*C\\+\\+ -> Clang" "${PX}" config --clang)
# No flag: the last configured preset, its compiler too.
expect("deps -> shown.*" "${PX}" build --deps-warnings)
expect("\\* debug-clang" "${PX}" list)
expect("preset release-gcc \\(g.*Preset  -> release-gcc \\(Release.*C\\+\\+ -> GNU" "${PX}" config --release --gcc)
expect("Preset  -> release-clang \\(Release" "${PX}" config --clang)
expect("Preset  -> debug-clang" "${PX}" config --preset debug --clang)
if(out MATCHES "px: preset")
  message(FATAL_ERROR "debug-clang written twice:\n${out}")
endif()
expect("" "${CMAKE_COMMAND}" --build --preset debug-clang)
file(READ "${WORK}/CMakeUserPresets.json" before)
execute_process(COMMAND "${PX}" config --preset relase --clang WORKING_DIRECTORY "${WORK}"
  OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
file(READ "${WORK}/CMakeUserPresets.json" after)
if(NOT rc OR NOT out MATCHES "no configure preset 'relase'" OR NOT before STREQUAL after)
  message(FATAL_ERROR "--preset relase --clang:\n${out}")
endif()
string(JSON own SET "${before}" configurePresets 99
  [[{"name": "own", "inherits": "debug", "binaryDir": "${sourceDir}/.build/fixed"}]])
file(WRITE "${WORK}/CMakeUserPresets.json" "${own}")
file(REMOVE "${WORK}/.build/active_preset")
expect("C\\+\\+ -> GNU" "${CMAKE_COMMAND}" -E env CC=gcc CXX=g++ "${PX}" config --preset own)
expect("C\\+\\+ -> Clang" "${PX}" config --preset own --clang)
message(STATUS "compiler flags: a preset each")
