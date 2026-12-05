# cmake -D BACKEND=llvm|gcovr|opencppcoverage -D TOOLS=<paths> -D DIRS=<source dirs>
#   -D BUILD=<build dir> -D CONFIG=<config> -D OUT=<report dir> -P <px>/utils/coverage_report.cmake
# Run by the `coverage` target (configs/coverage.cmake): the tests from fresh
# counters, then a summary of DIRS and an HTML report in OUT/html/.

cmake_minimum_required(VERSION 3.28)

file(REMOVE_RECURSE "${OUT}/html" "${OUT}/profraw")
file(MAKE_DIRECTORY "${OUT}/html")

# Cobertura's rates (0.8571) as a percentage (85%): math() is integer only.
function(__px_percent out rate)
  string(REGEX MATCH "^([0-9]+)(\\.([0-9]*))?" _ "${rate}")
  string(SUBSTRING "${CMAKE_MATCH_3}00" 0 2 fraction)
  math(EXPR percent "${CMAKE_MATCH_1} * 100 + 1${fraction} - 100")
  set(${out} "${percent}%" PARENT_SCOPE)
endfunction()

set(ctest "${CMAKE_CTEST_COMMAND}" --test-dir "${BUILD}" -C "${CONFIG}" --output-on-failure)

if(BACKEND STREQUAL "llvm")
  list(GET TOOLS 0 profdata)
  list(GET TOOLS 1 llvm_cov)
  # %m: one file per binary, merged across processes; %p: per process.
  set(ENV{LLVM_PROFILE_FILE} "${OUT}/profraw/%m-%p.profraw")
  execute_process(COMMAND ${ctest} RESULT_VARIABLE failed)
  file(GLOB raw "${OUT}/profraw/*.profraw")
  if(NOT raw)
    message(FATAL_ERROR "no coverage data: no test ran")
  endif()
  execute_process(COMMAND "${profdata}" merge -sparse ${raw} -o "${OUT}/coverage.profdata"
    COMMAND_ERROR_IS_FATAL ANY)
  file(STRINGS "${OUT}/objects-${CONFIG}.txt" objects)
  set(args "")
  foreach(object IN LISTS objects)
    if(args)
      list(APPEND args -object)
    endif()
    list(APPEND args "${object}")
  endforeach()
  list(APPEND args "-instr-profile=${OUT}/coverage.profdata")
  execute_process(COMMAND "${llvm_cov}" report ${args} -show-region-summary=false ${DIRS}
    COMMAND_ERROR_IS_FATAL ANY)
  execute_process(COMMAND "${llvm_cov}" show ${args} -format=html "-output-dir=${OUT}/html" ${DIRS}
    COMMAND_ERROR_IS_FATAL ANY)

elseif(BACKEND STREQUAL "gcovr")
  list(GET TOOLS 0 gcovr)
  list(GET TOOLS 1 gcov)
  # Counters add up across runs.
  file(GLOB_RECURSE stale "${BUILD}/*.gcda")
  if(stale)
    file(REMOVE ${stale})
  endif()
  execute_process(COMMAND ${ctest} RESULT_VARIABLE failed)
  set(filters "")
  foreach(dir IN LISTS DIRS)
    string(REGEX REPLACE "([][.+*?()^$|{}\\])" "\\\\\\1" dir "${dir}")
    list(APPEND filters --filter "${dir}/")
  endforeach()
  # Its root must hold every source: the dirs' common parent.
  list(GET DIRS 0 root)
  foreach(dir IN LISTS DIRS)
    cmake_path(IS_PREFIX root "${dir}" NORMALIZE inside)
    while(NOT inside)
      cmake_path(GET root PARENT_PATH root)
      cmake_path(IS_PREFIX root "${dir}" NORMALIZE inside)
    endwhile()
  endforeach()
  # 8.x keeps a line per template instance: one line, as before, from 8.4.
  execute_process(COMMAND "${gcovr}" --version OUTPUT_VARIABLE version)
  string(REGEX MATCH "[0-9]+\\.[0-9]+" version "${version}")
  if(version VERSION_GREATER_EQUAL 8.4)
    list(APPEND filters --merge-lines)
  endif()
  execute_process(COMMAND "${gcovr}" --root "${root}" --gcov-executable "${gcov}" ${filters}
      --txt --print-summary --html-details "${OUT}/html/index.html" "${BUILD}"
    WORKING_DIRECTORY "${BUILD}" COMMAND_ERROR_IS_FATAL ANY)

elseif(BACKEND STREQUAL "opencppcoverage")
  set(sources "")
  foreach(dir IN LISTS DIRS)
    # No trailing separator: a '\' before the list's ';' would escape it.
    file(TO_NATIVE_PATH "${dir}" dir)
    list(APPEND sources --sources "${dir}")
  endforeach()
  file(TO_NATIVE_PATH "${OUT}" out)
  execute_process(COMMAND "${TOOLS}" --quiet --cover_children ${sources}
      "--export_type=html:${out}\\html" "--export_type=cobertura:${out}\\coverage.xml" -- ${ctest}
    RESULT_VARIABLE failed)
  # It prints no summary: its Cobertura report's line rates.
  file(READ "${OUT}/coverage.xml" xml)
  string(REGEX MATCHALL "<class [^>]*>" classes "${xml}")
  foreach(class IN LISTS classes)
    string(REGEX REPLACE ".* filename=\"([^\"]*)\".* line-rate=\"([^\"]*)\".*" "\\1;\\2" class "${class}")
    list(GET class 0 file)
    list(GET class 1 rate)
    __px_percent(rate "${rate}")
    message("${rate} lines  ${file}")
  endforeach()
  string(REGEX MATCH "<coverage[^>]* line-rate=\"([^\"]*)\"" _ "${xml}")
  __px_percent(rate "${CMAKE_MATCH_1}")
  message("${rate} lines  TOTAL")

else()
  message(FATAL_ERROR "BACKEND: llvm, gcovr or opencppcoverage, not '${BACKEND}'")
endif()

message("HTML report: ${OUT}/html/index.html")
if(failed)
  message(FATAL_ERROR "tests failed: the report covers what ran")
endif()
