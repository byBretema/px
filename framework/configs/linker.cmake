# Linker (PX_LINKER), a default: the project's or toolchain's choice wins
# (CMAKE_LINKER_TYPE, -fuse-ld= or --ld-path= in the linker or compiler
# flags, LDFLAGS). Otherwise auto takes the first of wild, mold, lld that
# links here, else the compiler's own; a name asks for that one. ELF only:
# Windows and macOS keep the toolchain's. Each candidate is probed (once per
# compiler, cached): it must answer as itself, and link LTO objects next to
# plain ones when the build may use LTO (lld can't read GCC's, wild 0.10
# mislinks them with GCC's plugin). The flag goes to every link,
# deps' too. CMAKE_LINKER_TYPE (3.29+) would do the same; the floor is 3.28.

# The flag as written in the linker flags strings (the shell reads them): in
# double quotes when it holds a space (wild's -B dir in a build dir path, a
# --ld-path= program).
function(__px_linker_arg out flag)
  if(flag MATCHES "[ \t]")
    set(flag "\"${flag}\"")
  endif()
  set(${out} "${flag}" PARENT_SCOPE)
endfunction()

# Inherited from a parent px project (its flag in our linker flags): not the
# project's choice.
set(__linker_flags_text "${CMAKE_EXE_LINKER_FLAGS} ${CMAKE_SHARED_LINKER_FLAGS} ${CMAKE_MODULE_LINKER_FLAGS}")
set(__linker_inherited "")
if(__px_linker_flag)
  __px_linker_arg(__arg "${__px_linker_flag}")
  string(FIND "${__linker_flags_text}" "${__arg}" __at)
  if(NOT __at EQUAL -1)
    set(__linker_inherited "${__px_linker_flag}")
  endif()
endif()

set(__linker_user "")
if(NOT "${CMAKE_LINKER_TYPE}" STREQUAL "")
  set(__linker_user "CMAKE_LINKER_TYPE=${CMAKE_LINKER_TYPE}")
  if(CMAKE_VERSION VERSION_LESS 3.29)
    string(APPEND __linker_user ", which CMake ${CMAKE_VERSION} ignores (3.29+)")
  endif()
elseif(NOT __linker_inherited)
  foreach(__var CMAKE_EXE_LINKER_FLAGS CMAKE_SHARED_LINKER_FLAGS CMAKE_MODULE_LINKER_FLAGS CMAKE_CXX_FLAGS CMAKE_C_FLAGS)
    if(" ${${__var}}" MATCHES "[ ](-fuse-ld=[^ ]+|--ld-path=[^ ]+)")
      set(__linker_user "${CMAKE_MATCH_1} in ${__var}")
      break()
    endif()
  endforeach()
endif()

set(__linker_choice "${PX_LINKER}")
if(NOT __linker_choice MATCHES "^(auto|default|wild|mold|lld)$")
  px_log_fatal("PX_LINKER: auto, default, wild, mold or lld, got '${PX_LINKER}'")
endif()

# <name>'s flag for this compiler, or "" (why in <why>). Wild with GCC: the
# -B dir of an `ld` link to it, as wild documents, unless -fuse-ld=wild works.
function(__px_probe_linker name lto out why)
  set(${out} "" PARENT_SCOPE)
  set(program_names ${name})
  # Its --version line (GCC prints its own lines first).
  set(identity "(^|\n)${name} ")
  if(name STREQUAL "lld")
    set(program_names ld.lld)
    set(identity "LLD [0-9]")
  elseif(name STREQUAL "wild")
    set(identity "(^|\n)[Ww]ild ")
  endif()
  find_program(program NAMES ${program_names} NO_CACHE)
  if(NOT program)
    set(${why} "not found" PARENT_SCOPE)
    return()
  endif()
  # probe 2: the LTO link mixes standards.
  set(key "2;${CMAKE_CXX_COMPILER};${CMAKE_CXX_COMPILER_VERSION};${program};${lto}")
  if("$CACHE{__px_linker_probe_${name}}" MATCHES "^(.*)\\|(.*)\\|(.*)$" AND CMAKE_MATCH_1 STREQUAL key)
    set(flag "${CMAKE_MATCH_2}")
    set(reason "${CMAKE_MATCH_3}")
    # A -B dir's `ld` link (wild with GCC) is in the build dir: probed again if gone.
    if(NOT flag MATCHES "^-B(.*)/$" OR EXISTS "${CMAKE_MATCH_1}/ld")
      set(${out} "${flag}" PARENT_SCOPE)
      set(${why} "${reason}" PARENT_SCOPE)
      return()
    endif()
  endif()

  set(dir "${CMAKE_BINARY_DIR}/CMakeFiles/px_linker")
  file(MAKE_DIRECTORY "${dir}")
  file(WRITE "${dir}/probe.cpp" "int main() { return 0; }\n")
  if(CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    set(candidates "--ld-path=${program}")
    if(NOT name STREQUAL "wild")
      set(candidates "-fuse-ld=${name}")
    endif()
  else()
    set(candidates "-fuse-ld=${name}")
    if(name STREQUAL "wild")
      file(MAKE_DIRECTORY "${dir}/wild")
      file(REMOVE "${dir}/wild/ld")
      file(CREATE_LINK "${program}" "${dir}/wild/ld" RESULT linked SYMBOLIC)
      list(APPEND candidates "-B${dir}/wild/")
    endif()
  endif()
  separate_arguments(cxx_flags NATIVE_COMMAND "${CMAKE_CXX_FLAGS}")
  set(found "")
  set(reason "${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION} doesn't run it")
  foreach(flag IN LISTS candidates)
    execute_process(COMMAND "${CMAKE_CXX_COMPILER}" ${cxx_flags} ${flag} -Wl,--version probe.cpp -o probe
      WORKING_DIRECTORY "${dir}" RESULT_VARIABLE rc OUTPUT_VARIABLE said ERROR_VARIABLE said)
    if(NOT rc EQUAL 0 OR NOT said MATCHES "${identity}")
      continue()
    endif()
    if(lto)
      # LTO objects next to plain ones of another standard, as own targets and
      # deps link: both define and use std::string members (wild 0.10 with
      # GCC's plugin fails this, lld can't read GCC's LTO objects at all).
      file(WRITE "${dir}/lto_main.cpp" "#include <string>\nstd::string plain(const char*);\n"
        "int main(int argc, char** argv) { return (plain(argv[0]) + std::string(argc, 'x')).empty(); }\n")
      file(WRITE "${dir}/lto_plain.cpp" "#include <string>\n"
        "std::string plain(const char* s) { return std::string(s) + \"!\"; }\n")
      # A pipeline only to compile both at the same time.
      execute_process(
        COMMAND "${CMAKE_CXX_COMPILER}" ${cxx_flags} -std=c++17 -c lto_plain.cpp -o lto_plain.o
        COMMAND "${CMAKE_CXX_COMPILER}" ${cxx_flags} -std=c++20 -O2 -flto -c lto_main.cpp -o lto_main.o
        WORKING_DIRECTORY "${dir}" RESULTS_VARIABLE rc OUTPUT_QUIET ERROR_QUIET)
      if(rc STREQUAL "0;0")
        execute_process(COMMAND "${CMAKE_CXX_COMPILER}" ${cxx_flags} -std=c++20 -O2 -flto ${flag}
            lto_main.o lto_plain.o -o probe
          WORKING_DIRECTORY "${dir}" RESULT_VARIABLE rc OUTPUT_QUIET ERROR_QUIET)
      endif()
      if(NOT rc STREQUAL "0")
        set(reason "can't link ${CMAKE_CXX_COMPILER_ID}'s LTO objects with plain ones")
        continue()
      endif()
    endif()
    set(found "${flag}")
    set(reason "${program}")
    break()
  endforeach()
  set(__px_linker_probe_${name} "${key}|${found}|${reason}" CACHE INTERNAL "")
  set(${out} "${found}" PARENT_SCOPE)
  set(${why} "${reason}" PARENT_SCOPE)
endfunction()

set(__px_linker_flag "")
if(__linker_user)
  set(__linker_text "set by the project or toolchain (${__linker_user})")
  if(NOT __linker_choice MATCHES "^(auto|default)$")
    px_log_warning("PX_LINKER=${__linker_choice} is ignored: the linker is ${__linker_text}")
  endif()
elseif(__linker_inherited)
  set(__px_linker_flag "${__linker_inherited}")
  set(__linker_text "the parent px project's (${__linker_inherited})")
elseif(WIN32 OR APPLE)
  set(__linker_text "the toolchain's (px picks one on ELF platforms only)")
  if(NOT __linker_choice MATCHES "^(auto|default)$")
    px_log_warning("PX_LINKER=${__linker_choice} is ignored here: px picks the linker on ELF platforms only "
      "(Windows and macOS keep the toolchain's; CMAKE_LINKER_TYPE chooses another)")
  endif()
elseif(__linker_choice STREQUAL "default")
  set(__linker_text "the compiler's own (PX_LINKER=default)")
else()
  # Probed with LTO when the build may use it (multi-config: Release does).
  set(__linker_lto OFF)
  if(PX_USE_LTO AND (__px_multi_config OR CMAKE_BUILD_TYPE MATCHES "^(Release|RelWithDebInfo)$"))
    set(__linker_lto ON)
  endif()
  set(__linker_candidates wild mold lld)
  if(NOT __linker_choice STREQUAL "auto")
    set(__linker_candidates ${__linker_choice})
  endif()
  set(__linker_skipped "")
  foreach(__linker IN LISTS __linker_candidates)
    __px_probe_linker(${__linker} ${__linker_lto} __flag __why)
    if(__flag)
      set(__px_linker_flag "${__flag}")
      set(__linker_text "${__linker} (${__why})")
      break()
    endif()
    list(APPEND __linker_skipped "${__linker}: ${__why}")
  endforeach()
  list(JOIN __linker_skipped ", " __linker_skipped)
  if(NOT __px_linker_flag AND NOT __linker_choice STREQUAL "auto")
    px_log_fatal("PX_LINKER=${__linker_choice}: ${__linker_skipped}. PX_LINKER=auto takes the first that works, "
      "default the compiler's own.")
  elseif(NOT __px_linker_flag)
    set(__linker_text "the compiler's own (${__linker_skipped})")
  elseif(__linker_skipped)
    string(APPEND __linker_text ", over ${__linker_skipped}")
  endif()
  if(__px_linker_flag)
    # The strings, not add_link_options: try_compile checks (CheckLinkerFlag,
    # deps' own) link with it too.
    __px_linker_arg(__arg "${__px_linker_flag}")
    foreach(__kind EXE SHARED MODULE)
      string(APPEND CMAKE_${__kind}_LINKER_FLAGS " ${__arg}")
    endforeach()
  endif()
endif()
px_log_status("Linker           -> ${__linker_text}")
