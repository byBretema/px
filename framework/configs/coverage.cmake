# Test coverage (PX_ENABLE_COVERAGE) of own targets, with each compiler's
# best tool: Clang's source-based llvm-cov (also AppleClang, clang-cl), GCC's
# gcov data through gcovr, MSVC's PDBs through OpenCppCoverage. The
# `coverage` target (top level, with px_setup_testing()) runs ctest and reports
# on px_make_exe / px_make_lib dirs: utils/coverage_report.cmake.

include_guard(DIRECTORY)

set(__px_cov_backend "")
set(__px_cov_tools "")
set(__px_cov_compile "")
set(__px_cov_link "")

if(PX_ENABLE_COVERAGE)
  # A tool from the compiler's own toolchain first: versions must match
  # (profile data and gcov formats change between releases).
  file(REAL_PATH "${CMAKE_CXX_COMPILER}" __cov_real)
  cmake_path(GET __cov_real PARENT_PATH __cov_real_dir)
  cmake_path(GET CMAKE_CXX_COMPILER PARENT_PATH __cov_dir)
  string(REGEX MATCH "^[0-9]+" __cov_major "${CMAKE_CXX_COMPILER_VERSION}")

  if(CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    set(__px_cov_backend llvm)
    foreach(__cov_tool llvm-profdata llvm-cov)
      unset(__cov_path)
      if(CMAKE_CXX_COMPILER_ID STREQUAL "AppleClang")
        execute_process(COMMAND xcrun -f ${__cov_tool} OUTPUT_VARIABLE __cov_path
          OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
      else()
        find_program(__cov_path NAMES ${__cov_tool}-${__cov_major} ${__cov_tool}
          HINTS "${__cov_dir}" "${__cov_real_dir}" NO_CACHE)
      endif()
      if(NOT __cov_path)
        px_log_fatal("PX_ENABLE_COVERAGE: ${__cov_tool} not found (LLVM's tools, same version as Clang ${CMAKE_CXX_COMPILER_VERSION})")
      endif()
      list(APPEND __px_cov_tools "${__cov_path}")
    endforeach()
    set(__px_cov_compile -fprofile-instr-generate -fcoverage-mapping)
    if(MSVC)
      __px_clang_cl_runtime(__px_cov_link -fprofile-instr-generate)
    else()
      set(__px_cov_link -fprofile-instr-generate)
    endif()
  elseif(CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    set(__px_cov_backend gcovr)
    find_program(__cov_gcovr gcovr NO_CACHE)
    find_program(__cov_gcov NAMES gcov-${__cov_major} gcov HINTS "${__cov_dir}" "${__cov_real_dir}" NO_CACHE)
    if(NOT __cov_gcovr OR NOT __cov_gcov)
      px_log_fatal("PX_ENABLE_COVERAGE: GCC needs gcovr (pip install gcovr) and its gcov")
    endif()
    set(__px_cov_tools "${__cov_gcovr}" "${__cov_gcov}")
    set(__px_cov_compile --coverage)
    set(__px_cov_link --coverage)
  elseif(MSVC)
    set(__px_cov_backend opencppcoverage)
    find_program(__cov_occ OpenCppCoverage HINTS "$ENV{ProgramFiles}/OpenCppCoverage" NO_CACHE)
    if(NOT __cov_occ)
      px_log_fatal("PX_ENABLE_COVERAGE: MSVC needs OpenCppCoverage (choco install opencppcoverage)")
    endif()
    set(__px_cov_tools "${__cov_occ}")
  else()
    px_log_fatal("PX_ENABLE_COVERAGE: no coverage tool for ${CMAKE_CXX_COMPILER_ID}")
  endif()
  list(GET __px_cov_tools -1 __cov_tool)
  px_log_status("Coverage         -> on (${__px_cov_backend}: ${__cov_tool})")
endif()


function(__px_setup_coverage project_name)

  if(NOT PX_ENABLE_COVERAGE)
    return()
  endif()

  # Libs: their objects need the profile runtime, as with sanitizers.
  get_target_property(type ${project_name} TYPE)
  set(scope PUBLIC)
  if(type STREQUAL "EXECUTABLE")
    set(scope PRIVATE)
  endif()
  target_compile_options(${project_name} PRIVATE ${__px_cov_compile})
  target_link_options(${project_name} ${scope} ${__px_cov_link})
  # OpenCppCoverage reads PDBs: in every config, embedded (/Z7: ccache).
  if(__px_cov_backend STREQUAL "opencppcoverage")
    target_link_options(${project_name} PRIVATE /DEBUG)
    if(NOT CMAKE_MSVC_DEBUG_INFORMATION_FORMAT OR __px_msvc_debug_format)
      set_target_properties(${project_name} PROPERTIES MSVC_DEBUG_INFORMATION_FORMAT Embedded)
    endif()
  endif()
  set_property(GLOBAL APPEND PROPERTY __px_coverage_targets ${project_name})

endfunction()


# Reported: px_make_exe / px_make_lib targets' dirs, so tests count as runners.
function(__px_coverage_reported target)
  if(PX_ENABLE_COVERAGE)
    set_property(GLOBAL APPEND PROPERTY __px_coverage_reported ${target})
  endif()
endfunction()


# Deferred to the end of the top-level dir: every target exists by then.
function(__px_coverage_target)
  set(__px_deferred ON)

  get_property(targets GLOBAL PROPERTY __px_coverage_targets)
  get_property(reported GLOBAL PROPERTY __px_coverage_reported)
  set(dirs "")
  foreach(target IN LISTS reported)
    get_target_property(excluded ${target} EXCLUDE_FROM_ALL)
    if(NOT excluded)
      get_target_property(dir ${target} SOURCE_DIR)
      list(APPEND dirs "${dir}")
    endif()
  endforeach()
  set(built "")
  set(objects "")
  foreach(target IN LISTS targets)
    get_target_property(excluded ${target} EXCLUDE_FROM_ALL)
    if(excluded)
      continue()
    endif()
    list(APPEND built ${target})
    # llvm-cov reads the coverage mapping from the linked binaries.
    get_target_property(type ${target} TYPE)
    if(type MATCHES "^(EXECUTABLE|SHARED_LIBRARY|MODULE_LIBRARY)$")
      list(APPEND objects "$<TARGET_FILE:${target}>")
    endif()
  endforeach()

  set(out "${CMAKE_BINARY_DIR}/coverage")
  list(JOIN objects "\n" objects)
  file(GENERATE OUTPUT "${out}/objects-$<CONFIG>.txt" CONTENT "${objects}\n")

  add_custom_target(coverage
    COMMAND "${CMAKE_COMMAND}" -D BACKEND=${__px_cov_backend} "-D TOOLS=${__px_cov_tools}" "-D DIRS=${dirs}"
      "-D BUILD=${CMAKE_BINARY_DIR}" -D CONFIG=$<CONFIG> "-D OUT=${out}"
      -P "${__px_base_dir}/utils/coverage_report.cmake"
    USES_TERMINAL VERBATIM)
  if(built)
    add_dependencies(coverage ${built})
  endif()

endfunction()
