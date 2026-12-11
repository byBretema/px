# cmake -D "EXE_FILE=<build>/exe/<name>" -P run_exe.cmake
# Runs the exe px run would: the path px_make_exe wrote (a macOS bundle's
# binary, for GUI exes). Fails with its exit code.
cmake_minimum_required(VERSION 3.28)
file(READ "${EXE_FILE}" exe)
execute_process(COMMAND "${exe}" RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
  message(FATAL_ERROR "${exe}: ${rc}")
endif()
