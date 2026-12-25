# cmake -D PX=<px> -D TEMPLATE=<dir> -D PX_DIR=<dir> -D WORK=<dir> -P run_only_exe.cmake
# `px run` without a name runs the only exe, names them when there are several
# (one made since the last configure too), and says so with none. A build of
# one target after a preset switch updates the root compile_commands.json.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
file(COPY "${TEMPLATE}/" DESTINATION "${WORK}")
set(ENV{PX_DIR} "${PX_DIR}")
set(ENV{PX_DEPS_DIR} "${WORK}/deps")

function(px expected_rc regex)
  execute_process(COMMAND "${PX}" ${ARGN} WORKING_DIRECTORY "${WORK}"
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if(NOT rc EQUAL expected_rc OR NOT out MATCHES "${regex}")
    message(FATAL_ERROR "px ${ARGN}: exit ${rc}, expected ${expected_rc} and '${regex}':\n${out}")
  endif()
endfunction()

function(compile_commands_of preset)
  file(READ "${WORK}/compile_commands.json" json)
  if(NOT json MATCHES "\\.build[/\\\\]+${preset}")
    message(FATAL_ERROR "the root compile_commands.json isn't ${preset}'s:\n${json}")
  endif()
endfunction()

px(1 "no executable to run" run)
px(0 "" new one)
px(0 "RUN" run)
compile_commands_of(debug)
px(0 "RUN" run one --release)
compile_commands_of(release)
px(0 "RUN" run --preset debug)
compile_commands_of(debug)
px(0 "" new two)
px(1 "several executables, px run <name>: one, two" run)
px(0 "RUN" run two)
file(REMOVE_RECURSE "${WORK}/projects/two")
file(WRITE "${WORK}/projects/CMakeLists.txt" "add_subdirectory(one)\n")
px(0 "RUN" run)
message(STATUS "px run without a name: checked")
