# Targets: one per directory, its whole tree globbed.
#
#   biga_make_exe(<name> [DEPS ...] [EXCLUDE ...] [LTO ON|OFF] [PCH <headers>] [NO_INSTALL] [GUI])
#   biga_make_lib(<name> SHARED|STATIC|HEADER_ONLY|MODULE [DEPS ...] [PRIVATE_DEPS ...] [EXCLUDE ...]
#               [LTO ON|OFF] [PCH <headers>] [NO_INSTALL | INSTALL] [VERSION <x.y.z>|OFF]
#               [LEGACY_INCLUDES [<subdirs>... | **]] [DUPLICATE_OK] [UNDEFINED_OK]
#               [EXPORTS OWN|ALL] [PRIVATE_HEADERS <globs>...] [INCLUDE_PREFIX <path>])
#   biga_make_test(<name> [DEPS ...] [INTERNALS_OF <libs>] [EXCLUDE ...] [LTO ON|OFF] [PCH <headers>]
#                [LAUNCHER ...] [ARGS ... | NO_CTEST])
#   biga_make_manual_test(<name> <as biga_make_test's, but LAUNCHER, ARGS and NO_CTEST>)
#   biga_make_tests([DEPS ...] [EXCLUDE ...] [LTO ON|OFF] [PCH <headers>])
#   (EXCLUDE's take ONLY_WINDOWS, ONLY_LINUX, ONLY_BSD, ONLY_MACOS and ONLY_UNIX <globs>... too)
#   biga_make_examples([DEPS ...])
#   biga_make_benchmarks([DEPS ...])
#
# DEPS: used by public headers (libs) or at all (exes); PRIVATE_DEPS: by lib
# sources only, and left out of a SHARED lib's installed package. A dep
# prefixed windows:, linux:, bsd:, macos: or unix: (not Windows) links on that OS
# only (windows:winmm); $<COMPILE_ONLY:ns::t> and $<LINK_ONLY:ns::t> keep
# biga's wrapper of an imported dep (its INCLUDE_DIR, DEFINES). EXCLUDE:
# globs relative to the target dir (win32/*.cpp, *_mac.cpp) left out of it,
# headers too; a dir leaves out its whole tree. ONLY_<system>: the same globs, for
# files that are only that system's, left out on the others (UNIX: all but Windows;
# in several: each of them); a file in none is every system's. LTO: this target's own, over
# its kind's default (on, but off for STATIC libs, whose LTO archive links
# only with the same compiler; installed ones can't have it); BIGA_USE_LTO is
# the whole project's switch, and wins. NO_INSTALL: left out of
# biga_setup_export's install rules (internal tools); a lib only NO_INSTALL
# targets link (tests aside) is left out too, unless INSTALL. Every target includes
# BIGA_GENERATED_DIR (<project build>/biga_generated), for configure_file outputs.
# VERSION (SHARED; nothing in a STATIC): its file's version and soname, the project's by default;
# OFF: none (libx.so only).
# DUPLICATE_OK (STATIC): a copy in each shared lib linking it is fine, no
# end-of-configure warning about it (__biga_check_duplicate_archives).
# MODULE: a plugin, loaded at run time (dlopen, QPluginLoader), never linked:
# its file is <name> (no project prefix: loaders find it by name), built in
# the exes' dir and installed to bin/ (a subdir of it, set as its
# LIBRARY_OUTPUT_DIRECTORY, kept), never exported; on macOS also into each GUI
# exe's bundle, Contents/PlugIns/<that subdir>. DEPS only; export.hpp marks
# the symbols its loader looks up. A symbol nothing it links has is an error, as in
# a SHARED one; UNDEFINED_OK: its loader has them (Python's modules).
# A SHARED lib whose own output dir is a subdir of the exes' (bin/plugins) is installed
# there too, not in lib/ (__biga_own_subdir).
# PCH (compiled targets): headers precompiled for its sources (relative to
# its dir, or <system> ones), PRIVATE; only with BIGA_USE_PCH (off: sources
# must build without them) and never under clang-tidy.
# BIGA_TARGET, set in the caller's scope: the real target name, for target_*
# calls (prefixed when nested, so a plain name breaks as a subproject).
# biga_make_tests (tests/CMakeLists.txt, as Cargo's tests/): each source file
# directly in the dir is a test of its own, test_<stem> (a stem starting with
# test_ kept), all linking DEPS. common/ (without a CMakeLists.txt) is shared:
# its sources compiled once and linked by each, its headers included as
# "common/<path>"; <project>::tests_common, for the DEPS of biga_make_test
# dirs. Subdirs with a CMakeLists.txt stay biga_make_test dirs.
# INTERNALS_OF (biga_make_test; the project's SHARED libs, not also in DEPS):
# the lib's object files in the test in place of the lib, so it can call what
# the lib doesn't export, with one copy of its statics.
# GUI (exes): no console window on Windows (main() still the entry point), an
# .app bundle on macOS; nothing on Linux. The bundle's icon is the dir's .icns
# (several: <name>.icns), its Info.plist the dir's own (CMake's
# ${MACOSX_BUNDLE_*} filled in) or CMake's, with the project's version; the
# rest are target properties (MACOSX_BUNDLE_GUI_IDENTIFIER).
# LEGACY_INCLUDES (libs, for code being migrated; warns): its headers also as
# "<name>/<path>" and "<path>" (also relative to each listed subdir, or with **
# to every dir holding a header), still only for targets linking it.
# EXPORTS (SHARED, STATIC; code with users of its own): OWN, the code has its
# export macro: no export.hpp nor its definition, symbols hidden as always.
# ALL: every symbol exported, no export.hpp.
# PRIVATE_HEADERS (SHARED, STATIC; globs as EXCLUDE's): the project's targets
# include them as any other, but they aren't installed, nor compiled on their own
# by verify_headers, which fails if a public header includes one. Generated ones
# too: those in BIGA_GENERATED_DIR under the lib's include path are its headers.
# INCLUDE_PREFIX (libs; for code being migrated whose users can't change their
# includes): its headers are "<path>/<path in its dir>", in place of
# "<project>/<name>/...", installed too; ".": only the path in its dir (its export.hpp
# stays in "<project>/<name>/"). Refused where nobody outside sees it
# (NO_INSTALL, NO_PACKAGE).
# ARGS (biga_make_test): the test program's arguments, up to the next keyword.
# LAUNCHER (biga_make_test): a program, and its arguments, that starts the test one
# (dbus-run-session --), up to the next keyword.
# NO_CTEST (biga_make_test): no add_test() of biga's, for a CMakeLists.txt that has
# its own: catch_discover_tests(<name>), one ctest entry a test case.
# biga_make_manual_test: a test ctest can't run by itself, as it needs a server or
# a person: built with the others, and run by hand.

include_guard(DIRECTORY)
include(${CMAKE_CURRENT_LIST_DIR}/logger.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/sources.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/export.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/licenses.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/doc.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/legacy.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/cxx_modules.cmake)


# Target names are global: prefixed when nested, and always for libs. The
# <project>::<name> alias names either kind anywhere a target is taken
# (custom command COMMAND/DEPENDS, generator expressions), nested too; a lib's
# is also its installed name.
function(biga_make_exe name)
  set(target ${name})
  if(NOT PROJECT_IS_TOP_LEVEL)
    set(target ${PROJECT_NAME}_${name})
  endif()
  __biga_make_target(${target} EXE ${ARGN})
  add_executable(${PROJECT_NAME}::${name} ALIAS ${target})
  set_target_properties(${target} PROPERTIES EXPORT_NAME ${name})
  __biga_coverage_reported(${target})
  # An example or benchmark of several files (biga_make_examples has the others):
  # the libs it uses are still a library project's.
  file(RELATIVE_PATH rel "${PROJECT_SOURCE_DIR}" "${CMAKE_CURRENT_SOURCE_DIR}")
  if("NO_INSTALL" IN_LIST ARGN AND rel MATCHES "^(example|benchmark)s/")
    __biga_program_kind(${target} ${CMAKE_MATCH_1})
  else()
    __biga_register_export(${target})
  endif()
  set(BIGA_TARGET ${target} PARENT_SCOPE)
endfunction()


function(biga_make_lib name kind)
  if(NOT kind MATCHES "^(SHARED|STATIC|HEADER_ONLY|MODULE)$")
    biga_log_fatal("biga_make_lib(${name}): type must be SHARED, STATIC, HEADER_ONLY or MODULE, got '${kind}'")
  endif()
  set(target ${PROJECT_NAME}_${name})
  # DUPLICATE_OK: a STATIC lib whose copy in each shared lib is fine.
  set(duplicate_ok OFF)
  if("DUPLICATE_OK" IN_LIST ARGN)
    if(NOT kind STREQUAL "STATIC")
      biga_log_fatal("biga_make_lib(${name}): DUPLICATE_OK is for STATIC libs (a ${kind} lib isn't copied into others)")
    endif()
    list(REMOVE_ITEM ARGN DUPLICATE_OK)
    set(duplicate_ok ON)
  endif()
  # VERSION: a SHARED lib's own, in place of the project's.
  set(version "")
  list(FIND ARGN VERSION at)
  if(NOT at EQUAL -1)
    # STATIC: the kind may be the project's option, and the file has none to get wrong.
    if(NOT kind MATCHES "^(SHARED|STATIC)$")
      biga_log_fatal("biga_make_lib(${name}): VERSION is for SHARED libs (a ${kind} lib's file has none)")
    endif()
    list(REMOVE_AT ARGN ${at})
    list(LENGTH ARGN count)
    if(at LESS count)
      list(GET ARGN ${at} version)
      list(REMOVE_AT ARGN ${at})
    endif()
    if(NOT version MATCHES "^(OFF|[0-9]+(\\.[0-9]+(\\.[0-9]+)?)?)$")
      biga_log_fatal("biga_make_lib(${name}): VERSION <x[.y[.z]]> or VERSION OFF, got '${version}'")
    endif()
  endif()
  set(compiled OFF)
  if(kind MATCHES "^(SHARED|STATIC)$")
    set(compiled ON)
  endif()
  __biga_make_target(${target} ${kind} ${ARGN})
  set_target_properties(${target} PROPERTIES __biga_label "${PROJECT_NAME}::${name}" __biga_duplicate_ok ${duplicate_ok}
    __biga_compiled_lib ${compiled})
  __biga_coverage_reported(${target})
  # Linking the alias of a MODULE fails with CMake's own clear error.
  add_library(${PROJECT_NAME}::${name} ALIAS ${target})
  set_target_properties(${target} PROPERTIES EXPORT_NAME ${name})
  if(kind STREQUAL "SHARED")
    __biga_set_soversion(${target} "${version}")
  endif()
  if(kind STREQUAL "MODULE")
    __biga_module(${target} ${name})
  else()
    __biga_lib_headers(${target} ${name} ${kind})
  endif()
  __biga_register_export(${target})
  set(BIGA_TARGET ${target} PARENT_SCOPE)
endfunction()


function(biga_make_manual_test name)
  foreach(keyword LAUNCHER ARGS NO_CTEST)
    if(keyword IN_LIST ARGN)
      biga_log_fatal("biga_make_manual_test(${name}): ${keyword} is for ctest, which doesn't run it. "
        "Its arguments go in the command: biga run ${name} -- <arguments>")
    endif()
  endforeach()
  biga_make_test(${name} __MANUAL ${ARGN})
  set(BIGA_TARGET ${name} PARENT_SCOPE)
endfunction()


function(biga_make_test name)
  if("NO_INSTALL" IN_LIST ARGN OR "INSTALL" IN_LIST ARGN)
    biga_log_fatal("${name}: tests are never installed (no NO_INSTALL or INSTALL)")
  endif()
  # ARGS and LAUNCHER end at the next keyword too, whatever their values are.
  set(args "")
  set(launcher "")
  set(manual OFF)
  list(FIND ARGN __MANUAL at)
  if(at EQUAL 0)
    set(manual ON)
    list(POP_FRONT ARGN)
  endif()
  set(no_ctest OFF)
  set(taking "")
  set(rest "")
  foreach(arg IN LISTS ARGN)
    if(arg STREQUAL "ARGS")
      set(taking args)
      continue()
    elseif(arg STREQUAL "LAUNCHER")
      set(taking launcher)
      continue()
    elseif(arg MATCHES "^(DEPS|INTERNALS_OF|EXCLUDE|ONLY_(WINDOWS|LINUX|BSD|MACOS|UNIX)|LTO|PCH|GUI|PRIVATE_DEPS|NO_CTEST)$")
      set(taking "")
    endif()
    if(arg STREQUAL "NO_CTEST")
      set(no_ctest ON)
      continue()
    endif()
    if(taking)
      list(APPEND ${taking} "${arg}")
    else()
      list(APPEND rest "${arg}")
    endif()
  endforeach()
  if("ARGS" IN_LIST ARGN AND args STREQUAL "")
    biga_log_fatal("biga_make_test(${name}): ARGS needs the program's arguments")
  endif()
  if("LAUNCHER" IN_LIST ARGN AND launcher STREQUAL "")
    biga_log_fatal("biga_make_test(${name}): LAUNCHER needs the program that starts the test, and its arguments")
  endif()
  if(no_ctest AND launcher)
    biga_log_fatal("biga_make_test(${name}): LAUNCHER is for biga's add_test(), which NO_CTEST leaves out: put it in yours")
  endif()
  if(no_ctest AND "ARGS" IN_LIST ARGN)
    biga_log_fatal("biga_make_test(${name}): ARGS is for biga's add_test(), which NO_CTEST leaves out: give them to yours")
  endif()
  cmake_parse_arguments(ARG "" "" "INTERNALS_OF" ${rest})
  # INTERNALS_OF ends at the next keyword, which only __biga_make_target knows.
  set(internals "")
  while(ARG_INTERNALS_OF)
    list(GET ARG_INTERNALS_OF 0 lib)
    if(NOT lib MATCHES "::")
      break()
    endif()
    list(POP_FRONT ARG_INTERNALS_OF)
    list(APPEND internals ${lib})
  endwhile()
  if("INTERNALS_OF" IN_LIST ARGN AND NOT internals)
    biga_log_fatal("biga_make_test(${name}): INTERNALS_OF needs libs (${PROJECT_NAME}::<lib>)")
  endif()
  __biga_make_target(${name} EXE ${ARG_UNPARSED_ARGUMENTS} ${ARG_INTERNALS_OF})
  set_property(DIRECTORY PROPERTY __biga_not_installed ON)
  if(internals)
    foreach(lib IN LISTS internals)
      __biga_link_internals(${name} ${lib})
    endforeach()
    # At the end: tests_common, or links added later, can bring the lib too.
    cmake_language(EVAL CODE
      "cmake_language(DEFER DIRECTORY [[${PROJECT_SOURCE_DIR}]] CALL __biga_check_internals [[${name}]] [[${internals}]])")
  endif()
  if(manual)
    set_property(GLOBAL APPEND PROPERTY __biga_tests_manual ${name})
  elseif(no_ctest)
    set_property(GLOBAL APPEND PROPERTY __biga_tests_no_ctest ${name})
    cmake_language(EVAL CODE "cmake_language(DEFER DIRECTORY [[${PROJECT_SOURCE_DIR}]] CALL __biga_check_no_ctest [[${name}]])")
  elseif(launcher)
    add_test(NAME ${name} COMMAND ${launcher} "$<TARGET_FILE:${name}>" ${args})
  else()
    add_test(NAME ${name} COMMAND ${name} ${args})
  endif()
  set_property(GLOBAL APPEND PROPERTY __biga_tests_${PROJECT_NAME} ${name})
  set(BIGA_TARGET ${name} PARENT_SCOPE)
endfunction()


# PRIVATE_HEADERS that match no file of the lib's dir: a generated header, which
# configure_file() may write after biga_make_lib(), or the build.
function(__biga_check_private_globs target)
  get_target_property(dir ${target} SOURCE_DIR)
  get_target_property(generated_dir ${target} __biga_generated_dir)
  get_property(globs TARGET ${target} PROPERTY __biga_unmatched_globs)
  foreach(glob IN LISTS globs)
    __biga_glob_pattern(pattern "${generated_dir}" "${glob}")
    get_property(generated SOURCE "${pattern}" DIRECTORY "${dir}" PROPERTY GENERATED)
    file(GLOB_RECURSE found "${pattern}")
    if(NOT found AND NOT generated)
      biga_log_warning("${dir}: PRIVATE_HEADERS ${glob} matches no file")
    endif()
  endforeach()
endfunction()


# catch_discover_tests() and gtest_discover_tests() leave a file for ctest.
function(__biga_check_no_ctest test)
  get_target_property(dir ${test} SOURCE_DIR)
  get_property(tests DIRECTORY "${dir}" PROPERTY TESTS)
  get_property(files DIRECTORY "${dir}" PROPERTY TEST_INCLUDE_FILES)
  if(NOT tests AND NOT files)
    biga_log_warning("biga_make_test(${test} NO_CTEST): ctest never runs it: its CMakeLists.txt has no add_test(), "
      "catch_discover_tests(${test}) or gtest_discover_tests(${test})")
  endif()
endfunction()


function(biga_make_tests)
  cmake_parse_arguments(ARG "" "LTO" "DEPS;EXCLUDE;PCH;ONLY_WINDOWS;ONLY_LINUX;ONLY_BSD;ONLY_MACOS;ONLY_UNIX" ${ARGN})
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    biga_log_fatal("biga_make_tests: unknown arguments '${ARG_UNPARSED_ARGUMENTS}' (DEPS, EXCLUDE, ONLY_<system>, LTO, PCH)")
  endif()
  set(options "")
  if(DEFINED ARG_LTO OR "LTO" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    set(options LTO "${ARG_LTO}")
  endif()

  # Its biga_runtime_files neither.
  set_property(DIRECTORY PROPERTY __biga_not_installed ON)

  # One glob each (top level, common/), filtered, as in __biga_make_target.
  file(GLOB top LIST_DIRECTORIES false CONFIGURE_DEPENDS "${dir}/*")
  __biga_filter_exts(tests INCLUDE "${__biga_source_exts}" ${top})
  set(common_files "")
  if(IS_DIRECTORY "${dir}/common" AND NOT EXISTS "${dir}/common/CMakeLists.txt")
    file(GLOB_RECURSE common_files CONFIGURE_DEPENDS "${dir}/common/*")
    __biga_filter_exts(common_files INCLUDE "${__biga_source_exts};${__biga_header_exts};${__biga_module_exts}" ${common_files})
  endif()
  # Module units are imported, not one test each: common/ holds them.
  __biga_filter_exts(stray INCLUDE "${__biga_module_exts}" ${top})
  if(stray)
    list(JOIN stray ", " stray)
    biga_log_fatal("biga_make_tests: C++20 module units go in ${dir}/common/ (a lib each test links), got ${stray}")
  endif()
  # Top-level headers go with each test (or common): AUTOMOC scans sources only. But
  # one named as a test (its Q_OBJECT class) only with that one, which defines what
  # moc's code calls; AUTOMOC finds it beside its source.
  __biga_filter_exts(headers INCLUDE "${__biga_header_exts}" ${top})
  set(own_headers "")
  set(stems "")
  foreach(file IN LISTS tests)
    cmake_path(GET file STEM stem)
    list(APPEND stems "${stem}")
  endforeach()
  foreach(file IN LISTS headers)
    cmake_path(GET file STEM stem)
    if(stem IN_LIST stems)
      list(REMOVE_ITEM headers "${file}")
      list(APPEND own_headers "${file}")
    endif()
  endforeach()
  foreach(glob IN LISTS ARG_EXCLUDE)
    __biga_glob_pattern(pattern "${dir}" "${glob}")
    file(GLOB_RECURSE excluded "${pattern}")
    if(NOT excluded)
      biga_log_warning("${dir}: EXCLUDE ${glob} matches no file")
      continue()
    endif()
    foreach(var tests common_files headers own_headers)
      if(${var})
        list(REMOVE_ITEM ${var} ${excluded})
      endif()
    endforeach()
  endforeach()
  __biga_only_elsewhere(elsewhere)
  foreach(var tests common_files headers own_headers)
    if(${var} AND elsewhere)
      list(REMOVE_ITEM ${var} ${elsewhere})
    endif()
  endforeach()

  set(common "")
  # Another dir's biga_make_tests has the name: one of its own.
  set(common_name ${PROJECT_NAME}_tests_common)
  if(TARGET ${common_name})
    file(RELATIVE_PATH rel "${PROJECT_SOURCE_DIR}" "${dir}")
    string(MAKE_C_IDENTIFIER "${rel}" rel)
    string(APPEND common_name _${rel})
  endif()
  __biga_filter_exts(common_sources INCLUDE "${__biga_source_exts};${__biga_module_exts}" ${common_files})
  if(common_sources)
    set(common ${common_name})
    __biga_make_target(${common} STATIC DEPS ${ARG_DEPS} ${options} PCH ${ARG_PCH}
      __SOURCES ${common_files} ${headers})
    set_property(TARGET ${common} PROPERTY __biga_tests_common ON)
    set(headers "")
  else()
    list(APPEND headers ${common_files})
    if(common_files)
      set(common ${common_name})
      add_library(${common} INTERFACE)
      __biga_link_deps(${common} INTERFACE ${ARG_DEPS})
    endif()
  endif()
  if(common)
    if(NOT TARGET ${PROJECT_NAME}::tests_common)
      add_library(${PROJECT_NAME}::tests_common ALIAS ${common})
    endif()
    __biga_filter_exts(common_headers INCLUDE "${__biga_header_exts}" ${common_files})
    __biga_tests_common_headers(${common} ${common_headers})
  endif()

  set(names "")
  set(pch ${ARG_PCH})
  set(first "")
  foreach(file IN LISTS tests)
    cmake_path(GET file STEM stem)
    set(name test_${stem})
    if(stem MATCHES "^test_")
      set(name ${stem})
    endif()
    set(own "")
    foreach(header IN LISTS own_headers)
      cmake_path(GET header STEM header_stem)
      if(header_stem STREQUAL stem)
        list(APPEND own "${header}")
      endif()
    endforeach()
    __biga_make_target(${name} EXE DEPS ${ARG_DEPS} ${common} ${options} PCH ${pch} __SOURCES ${file} ${own} ${headers})
    add_test(NAME ${name} COMMAND ${name})
    set_property(GLOBAL APPEND PROPERTY __biga_tests_${PROJECT_NAME} ${name})
    list(APPEND names ${name})
    # One PCH for all: the first test's, reused (same flags, same deps).
    if(pch AND BIGA_USE_PCH AND NOT BIGA_USE_CLANG_TIDY)
      set(first ${name})
      set(pch "")
    elseif(first)
      target_precompile_headers(${name} REUSE_FROM ${first})
    endif()
  endforeach()
  if(names)
    list(JOIN names ", " names)
    biga_log_status("One-file tests -> ${names}")
  endif()
endfunction()


# examples/CMakeLists.txt, as Cargo's examples/: each source file there is a
# program of its own, <name>, linking DEPS; never installed. Headers there are for
# all of them. One with more files: a dir with biga_make_exe(<name> NO_INSTALL).
function(biga_make_examples)
  __biga_make_programs(example Examples ${ARGN})
endfunction()


# The same for benchmarks/CMakeLists.txt: `biga run` says when one is a debug build.
function(biga_make_benchmarks)
  __biga_make_programs(benchmark Benchmarks ${ARGN})
endfunction()


# A program for each source file of the dir, of a kind biga list and biga tree name.
function(__biga_make_programs kind title)
  cmake_parse_arguments(ARG "" "" "DEPS" ${ARGN})
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    biga_log_fatal("biga_make_${kind}s: unknown arguments '${ARG_UNPARSED_ARGUMENTS}' (DEPS)")
  endif()
  set_property(DIRECTORY PROPERTY __biga_not_installed ON)
  file(GLOB files LIST_DIRECTORIES false CONFIGURE_DEPENDS "${dir}/*")
  __biga_filter_exts(sources INCLUDE "${__biga_source_exts}" ${files})
  __biga_filter_exts(headers INCLUDE "${__biga_header_exts}" ${files})
  set(names "")
  foreach(file IN LISTS sources)
    cmake_path(GET file STEM name)
    if(TARGET ${name})
      biga_log_fatal("biga_make_${kind}s: ${file} makes the program ${name}, and there's already a target with that name")
    endif()
    __biga_make_target(${name} EXE DEPS ${ARG_DEPS} __SOURCES ${file} ${headers})
    __biga_program_kind(${name} ${kind})
    list(APPEND names ${name})
  endforeach()
  if(names)
    list(JOIN names ", " names)
    biga_log_status("${title} -> ${names}")
  endif()
endfunction()


# One of the project's examples or benchmarks: in biga_targets.txt and the tree as that.
function(__biga_program_kind target kind)
  set_property(TARGET ${target} PROPERTY __biga_kind ${kind})
  set_property(GLOBAL APPEND PROPERTY __biga_programs_${PROJECT_NAME} ${target})
endfunction()


# Macro: enable_testing() must run in the caller's scope.
macro(biga_setup_testing)
  biga_log_header("Tests")
  enable_testing()
  if(BIGA_ENABLE_COVERAGE)
    cmake_language(DEFER CALL __biga_coverage_target)
  endif()
endmacro()


#-------------------------------------------------------------------------------
# Internals
#-------------------------------------------------------------------------------

# "common/<path>" for targets linking tests_common: stubs, as a lib's, since
# tests/ on their include path would reach every other test's files.
function(__biga_tests_common_headers target)
  set(root "${CMAKE_CURRENT_BINARY_DIR}/biga_include")
  set(outputs "")
  foreach(header IN LISTS ARGN)
    file(RELATIVE_PATH rel "${CMAKE_CURRENT_SOURCE_DIR}" "${header}")
    list(APPEND outputs "${root}/${rel}")
    __biga_write_include("${root}/${rel}" "${header}")
  endforeach()
  file(GLOB_RECURSE stale "${root}/*")
  if(outputs)
    list(REMOVE_ITEM stale ${outputs})
  endif()
  if(stale)
    file(REMOVE ${stale})
  endif()
  target_include_directories(${target} INTERFACE "${root}")
endfunction()


# biga_make_test(INTERNALS_OF): the lib's objects, what it links, its headers;
# its API macro emptied (a DLL's functions would be imported ones). Its private
# definitions and include dirs too: its internal headers may depend on them (a
# member under #ifdef gives the test another layout).
function(__biga_link_internals test lib)
  set(call "biga_make_test(${test}): INTERNALS_OF ${lib}")
  set(target "")
  if(TARGET ${lib})
    get_target_property(target ${lib} ALIASED_TARGET)
  endif()
  if(target)
    get_target_property(compiled ${target} __biga_compiled_lib)
    get_target_property(type ${target} TYPE)
  endif()
  if(NOT target OR NOT compiled)
    biga_log_fatal("${call}: not a compiled lib made by biga_make_lib before this call (<project>::<lib>)")
  endif()
  if(NOT type STREQUAL "SHARED_LIBRARY")
    biga_log_fatal("${call}: for SHARED libs (a STATIC lib's code is all reachable: list it in DEPS)")
  endif()
  target_link_libraries(${test} PRIVATE "$<COMPILE_ONLY:${target}>" "$<TARGET_OBJECTS:${target}>"
    # Evaluated again: CMake takes the property as text, with a prefixed dep's
    # condition (windows:, linux:) in it.
    "$<GENEX_EVAL:$<TARGET_PROPERTY:${target},LINK_LIBRARIES>>")
  string(MAKE_C_IDENTIFIER "${target}" id)
  string(TOUPPER "${id}" id)
  target_compile_definitions(${test} PRIVATE ${id}_STATIC_DEFINE "$<TARGET_PROPERTY:${target},COMPILE_DEFINITIONS>")
  target_include_directories(${test} PRIVATE "$<TARGET_PROPERTY:${target},INCLUDE_DIRECTORIES>")
endfunction()


# The lib linked as well (by the test, its DEPS, another INTERNALS_OF lib):
# a second copy of its statics.
function(__biga_check_internals test libs)
  # The generator expressions __biga_link_internals added name the libs, but
  # link none of them.
  set(skip "(INSTALL_INTERFACE|COMPILE_ONLY|TARGET_OBJECTS|TARGET_PROPERTY)")
  __biga_link_closure(linked "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" ${skip} ${test})
  foreach(lib IN LISTS libs)
    get_target_property(target ${lib} ALIASED_TARGET)
    __biga_link_closure(by_lib "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" ${skip} ${target})
    list(REMOVE_ITEM by_lib ${target})
    list(APPEND linked ${by_lib})
  endforeach()
  foreach(lib IN LISTS libs)
    get_target_property(target ${lib} ALIASED_TARGET)
    if(target IN_LIST linked)
      biga_log_fatal("biga_make_test(${test}): INTERNALS_OF ${lib}: the test links ${lib} too, itself or through "
        "its DEPS or another INTERNALS_OF lib: two copies of its statics")
    endif()
  endforeach()
endfunction()


# The files of `dir` that the caller's ONLY_<system> (ARG_ONLY_*) give to other systems.
function(__biga_only_elsewhere out)
  set(here "")
  set(elsewhere "")
  foreach(system WINDOWS LINUX BSD MACOS UNIX)
    set(into elsewhere)
    if((system STREQUAL "WINDOWS" AND WIN32) OR (system STREQUAL "UNIX" AND NOT WIN32)
       OR (system STREQUAL "LINUX" AND CMAKE_SYSTEM_NAME STREQUAL "Linux")
       OR (system STREQUAL "BSD" AND CMAKE_SYSTEM_NAME MATCHES "^(FreeBSD|OpenBSD|NetBSD|DragonFly)$")
       OR (system STREQUAL "MACOS" AND CMAKE_SYSTEM_NAME STREQUAL "Darwin"))
      set(into here)
    endif()
    foreach(glob IN LISTS ARG_ONLY_${system})
      __biga_glob_pattern(pattern "${dir}" "${glob}")
      file(GLOB_RECURSE found "${pattern}")
      if(NOT found)
        biga_log_warning("${dir}: ONLY_${system} ${glob} matches no file")
      endif()
      list(APPEND ${into} ${found})
    endforeach()
  endforeach()
  if(here AND elsewhere)
    list(REMOVE_ITEM elsewhere ${here})
  endif()
  set(${out} "${elsewhere}" PARENT_SCOPE)
endfunction()


function(__biga_make_target target kind)
  # __SOURCES (biga_make_tests): these files, not the dir's tree.
  cmake_parse_arguments(ARG "NO_INSTALL;INSTALL;GUI;UNDEFINED_OK" "LTO;EXPORTS;INCLUDE_PREFIX"
    "DEPS;PRIVATE_DEPS;EXCLUDE;ONLY_WINDOWS;ONLY_LINUX;ONLY_BSD;ONLY_MACOS;ONLY_UNIX;LEGACY_INCLUDES;PCH;PRIVATE_HEADERS;__SOURCES" ${ARGN})
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    biga_log_fatal("${dir}: unknown arguments '${ARG_UNPARSED_ARGUMENTS}' (DEPS, PRIVATE_DEPS, EXCLUDE, ONLY_WINDOWS, ONLY_LINUX, ONLY_BSD, ONLY_MACOS, ONLY_UNIX, LTO, PCH, NO_INSTALL, INSTALL, GUI, LEGACY_INCLUDES, EXPORTS, PRIVATE_HEADERS, INCLUDE_PREFIX, UNDEFINED_OK)")
  endif()
  if(ARG_UNDEFINED_OK AND NOT kind STREQUAL "MODULE")
    biga_log_fatal("${dir}: UNDEFINED_OK is for MODULE libs, whose loader may have the symbols they use")
  endif()
  if(ARG_INSTALL AND kind STREQUAL "EXE")
    biga_log_fatal("${dir}: INSTALL is for libs (an exe is installed unless NO_INSTALL)")
  endif()
  if(ARG_INSTALL AND ARG_NO_INSTALL)
    biga_log_fatal("${dir}: INSTALL or NO_INSTALL, not both")
  endif()
  if(DEFINED ARG_LTO OR "LTO" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    if(NOT ARG_LTO MATCHES "^(ON|OFF)$")
      biga_log_fatal("${dir}: LTO ON or LTO OFF, got '${ARG_LTO}'")
    endif()
    if(kind STREQUAL "HEADER_ONLY")
      biga_log_fatal("${dir}: LTO is for compiled targets (a header-only lib compiles nothing)")
    endif()
  endif()
  if((ARG_PCH OR "PCH" IN_LIST ARG_KEYWORDS_MISSING_VALUES) AND kind STREQUAL "HEADER_ONLY")
    biga_log_fatal("${dir}: PCH is for compiled targets (a header-only lib compiles nothing)")
  endif()
  if(DEFINED ARG_EXPORTS OR "EXPORTS" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    if(NOT kind MATCHES "^(SHARED|STATIC)$")
      if(kind STREQUAL "MODULE")
        biga_log_fatal("${dir}: a MODULE needs no EXPORTS, leave it out: the code's own export macro works as it is, with "
          "its DEFINE_SYMBOL if it has one")
      endif()
      biga_log_fatal("${dir}: EXPORTS is for SHARED and STATIC libs")
    elseif(NOT ARG_EXPORTS MATCHES "^(OWN|ALL)$")
      biga_log_fatal("${dir}: EXPORTS OWN (the code has its own export macro) or EXPORTS ALL (no macro: every symbol), "
        "got '${ARG_EXPORTS}'")
    endif()
  endif()
  if((ARG_PRIVATE_HEADERS OR "PRIVATE_HEADERS" IN_LIST ARG_KEYWORDS_MISSING_VALUES) AND NOT kind MATCHES "^(SHARED|STATIC)$")
    biga_log_fatal("${dir}: PRIVATE_HEADERS is for SHARED and STATIC libs (a header-only one's users need all of them)")
  endif()
  if(DEFINED ARG_INCLUDE_PREFIX OR "INCLUDE_PREFIX" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    if(NOT kind MATCHES "^(SHARED|STATIC|HEADER_ONLY)$")
      biga_log_fatal("${dir}: INCLUDE_PREFIX is for libs")
    elseif(NOT ARG_INCLUDE_PREFIX MATCHES "^[.]$|^[A-Za-z0-9_+-][A-Za-z0-9_.+-]*(/[A-Za-z0-9_+-][A-Za-z0-9_.+-]*)*$")
      biga_log_fatal("${dir}: INCLUDE_PREFIX is a path like foo or foo/bar, what its users write before the header's, or . for nothing, "
        "got '${ARG_INCLUDE_PREFIX}'")
    elseif(ARG_NO_INSTALL)
      biga_log_fatal("${dir}: INCLUDE_PREFIX keeps the includes of an installed lib's users: a NO_INSTALL one has none. "
        "Include its headers as ${PROJECT_NAME}/<name>/<path>")
    endif()
  endif()
  if(ARG_GUI AND NOT kind STREQUAL "EXE")
    biga_log_fatal("${dir}: GUI is for exes")
  endif()
  if(kind STREQUAL "MODULE" AND (ARG_PRIVATE_DEPS OR ARG_LEGACY_INCLUDES OR "LEGACY_INCLUDES" IN_LIST ARG_KEYWORDS_MISSING_VALUES))
    biga_log_fatal("${dir}: a MODULE has no consumers: DEPS only (no PRIVATE_DEPS, LEGACY_INCLUDES)")
  endif()
  set(legacy "")
  if(ARG_LEGACY_INCLUDES OR "LEGACY_INCLUDES" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    if(kind STREQUAL "EXE")
      biga_log_fatal("${dir}: LEGACY_INCLUDES is for libs (an exe's own dir is already included)")
    endif()
    set(legacy . ${ARG_LEGACY_INCLUDES})
  endif()

  if(DEFINED ARG___SOURCES)
    __biga_filter_exts(sources INCLUDE "${__biga_source_exts}" ${ARG___SOURCES})
    __biga_filter_exts(modules INCLUDE "${__biga_module_exts}" ${ARG___SOURCES})
    __biga_filter_exts(headers EXCLUDE "${__biga_source_exts};${__biga_module_exts}" ${ARG___SOURCES})
    set(nested "")
    set(ARG_EXCLUDE "")
    foreach(system WINDOWS LINUX BSD MACOS UNIX)
      set(ARG_ONLY_${system} "")
    endforeach()
  else()
    # One glob of the whole tree, filtered: a build re-checks one pattern
    # (any file added or removed in the dir reconfigures, compiling nothing).
    file(GLOB_RECURSE all CONFIGURE_DEPENDS "${dir}/*")
    __biga_filter_exts(sources INCLUDE "${__biga_source_exts}" ${all})
    __biga_filter_exts(headers INCLUDE "${__biga_header_exts}" ${all})
    __biga_filter_exts(modules INCLUDE "${__biga_module_exts}" ${all})
    set(nested ${all})
    list(FILTER nested INCLUDE REGEX "/CMakeLists\\.txt$")
    list(REMOVE_ITEM nested "${dir}/CMakeLists.txt")
    # Assembly the project doesn't compile: said at the end, as it may add it by hand.
    __biga_asm_sources(asm asm_left ${all})
    list(APPEND sources ${asm})
    # Icon, version info: Windows binaries only, ignored elsewhere.
    if(WIN32 AND kind MATCHES "^(EXE|SHARED|MODULE)$")
      __biga_filter_exts(rc INCLUDE rc ${all})
      list(APPEND sources ${rc})
    endif()
    # Qt's resources, where there is Qt (Core's target: found by this project).
    if(NOT kind STREQUAL "HEADER_ONLY" AND (TARGET Qt6::Core OR TARGET Qt5::Core))
      __biga_filter_exts(resources INCLUDE qrc ${all})
    endif()
  endif()
  # A bundle's icon: macOS only, as .rc files on Windows.
  set(icons "")
  if(APPLE AND ARG_GUI)
    __biga_filter_exts(icons INCLUDE icns ${all})
  endif()
  foreach(glob IN LISTS ARG_EXCLUDE)
    __biga_glob_pattern(pattern "${dir}" "${glob}")
    file(GLOB_RECURSE excluded "${pattern}")
    if(NOT excluded)
      biga_log_warning("${dir}: EXCLUDE ${glob} matches no file")
      continue()
    endif()
    list(REMOVE_ITEM icons ${excluded})
    list(REMOVE_ITEM resources ${excluded})
    list(REMOVE_ITEM asm_left ${excluded})
    list(REMOVE_ITEM sources ${excluded})
    list(REMOVE_ITEM headers ${excluded})
    list(REMOVE_ITEM modules ${excluded})
    list(REMOVE_ITEM nested ${excluded})
  endforeach()
  __biga_only_elsewhere(elsewhere)
  if(elsewhere)
    foreach(var icons resources asm_left sources headers modules nested)
      list(REMOVE_ITEM ${var} ${elsewhere})
    endforeach()
  endif()
  if(nested)
    biga_log_fatal("one target per directory: move nested target(s) out of ${dir}, or EXCLUDE their dirs: ${nested}")
  endif()
  if(modules)
    __biga_check_cxx_modules("${dir}" ${kind} "${modules}")
  endif()
  set(private_headers "")
  set(unmatched "")
  foreach(glob IN LISTS ARG_PRIVATE_HEADERS)
    __biga_glob_pattern(pattern "${dir}" "${glob}")
    file(GLOB_RECURSE found "${pattern}")
    foreach(header IN LISTS found)
      if(header IN_LIST headers)
        list(APPEND private_headers "${header}")
      endif()
    endforeach()
    # On disk: those of another system may be in EXCLUDE.
    if(NOT found)
      list(APPEND unmatched "${glob}") # a generated one, maybe not there yet
    endif()
  endforeach()
  list(REMOVE_DUPLICATES private_headers)
  set(public_headers ${headers})
  if(private_headers)
    list(REMOVE_ITEM public_headers ${private_headers})
  endif()

  __biga_check_resources(resources ${resources})

  # Headers are sources too: AUTOMOC scans only sources, IDEs list them.
  if(kind STREQUAL "EXE")
    set(scope PRIVATE)
    add_executable(${target} ${sources} ${headers} ${resources})
    target_include_directories(${target} PRIVATE "$<BUILD_INTERFACE:${dir}>")
    if(ARG_GUI)
      # biga run finds a bundle's binary: <build>/exe/<name> is its TARGET_FILE.
      set_target_properties(${target} PROPERTIES WIN32_EXECUTABLE ON MACOSX_BUNDLE ON)
      if(APPLE)
        __biga_bundle_info(${target} "${icons}")
      endif()
      # The GUI subsystem's default entry calls WinMain.
      if(MSVC)
        target_link_options(${target} PRIVATE /ENTRY:mainCRTStartup)
      endif()
    endif()
    __biga_write_exe_path(${target})
  elseif(kind STREQUAL "HEADER_ONLY")
    if(sources OR ARG_PRIVATE_DEPS)
      biga_log_fatal("header-only lib in ${dir}: no sources or PRIVATE_DEPS allowed, got ${sources} ${ARG_PRIVATE_DEPS}")
    endif()
    set(scope INTERFACE)
    add_library(${target} INTERFACE ${headers})
    __biga_check_moc_headers(${target} "${headers}")
  else()
    set(scope PUBLIC)
    if(kind STREQUAL "MODULE")
      set(scope PRIVATE)
    endif()
    add_library(${target} ${kind} ${sources} ${headers} ${resources})
  endif()
  if(resources)
    set_target_properties(${target} PROPERTIES AUTORCC ON)
  endif()
  # Interface units: a file set (their import order is scanned), a lib's
  # PUBLIC so consumers import them, installed with its headers.
  if(modules)
    set(module_scope ${scope})
    if(kind STREQUAL "MODULE")
      set(module_scope PRIVATE)
    endif()
    target_sources(${target} ${module_scope} FILE_SET CXX_MODULES BASE_DIRS "${dir}" FILES ${modules})
    set_property(TARGET ${target} PROPERTY CXX_SCAN_FOR_MODULES ON)
  endif()
  set(verify_deps "")
  if(kind MATCHES "^(SHARED|STATIC)$" AND NOT DEFINED ARG___SOURCES)
    string(REGEX REPLACE "^${PROJECT_NAME}_" "" short "${target}")
    set(prefix "${PROJECT_NAME}/${short}")
    if(ARG_INCLUDE_PREFIX)
      set(prefix "${ARG_INCLUDE_PREFIX}")
    endif()
    set(generated "")
    foreach(glob IN LISTS ARG_PRIVATE_HEADERS)
      if(prefix STREQUAL ".")
        string(APPEND generated "generated|${BIGA_GENERATED_DIR}|${glob}\n")
      else()
        string(APPEND generated "generated|${BIGA_GENERATED_DIR}|${prefix}/${glob}\n")
      endif()
    endforeach()
    __biga_verify_deps(verify_deps ${target} ${short} "${public_headers};${modules}" "${private_headers}" "${generated}"
      "${ARG_DEPS}" "${ARG_PRIVATE_DEPS}")
  endif()
  __biga_verify_includes(${target} "${verify_deps}" ${sources} ${headers} ${modules})
  # Every target biga made (tests too), for __biga_cxx_modules.
  set_property(GLOBAL APPEND PROPERTY __biga_made_${PROJECT_NAME} ${target})
  # The dir's one target, for biga_runtime_files(GENERATED).
  if(NOT DEFINED ARG___SOURCES)
    get_property(other DIRECTORY PROPERTY __biga_target)
    if(other AND NOT kind STREQUAL "EXE")
      get_target_property(type ${other} TYPE)
      if(NOT type STREQUAL "EXECUTABLE")
        biga_log_fatal("${dir} has two libraries, ${other} and ${target}, and every file there would be of both: "
          "a directory for each. To keep a library's old names as well, see \"One library with many names\" in docs/migrating.md")
      endif()
    endif()
    set_property(DIRECTORY PROPERTY __biga_target ${target})
  endif()
  set_property(TARGET ${target} PROPERTY __biga_asm_left ${asm_left})
  set_property(TARGET ${target} PROPERTY __biga_no_install ${ARG_NO_INSTALL})
  set_property(TARGET ${target} PROPERTY __biga_install ${ARG_INSTALL})
  if(NOT kind STREQUAL "HEADER_ONLY")
    __biga_set_lto(${target} ${kind} "${ARG_LTO}")
  endif()
  if(NOT kind STREQUAL "EXE")
    set_property(TARGET ${target} PROPERTY __biga_headers ${headers})
    set_property(TARGET ${target} PROPERTY __biga_private_headers ${private_headers})
    set_property(TARGET ${target} PROPERTY __biga_private_globs ${ARG_PRIVATE_HEADERS})
    if(unmatched)
      set_property(TARGET ${target} PROPERTY __biga_unmatched_globs ${unmatched})
      cmake_language(EVAL CODE "cmake_language(DEFER DIRECTORY [[${PROJECT_SOURCE_DIR}]] CALL __biga_check_private_globs [[${target}]])")
    endif()
    set_property(TARGET ${target} PROPERTY __biga_own_prefix "${ARG_INCLUDE_PREFIX}")
    set_property(TARGET ${target} PROPERTY __biga_exports "${ARG_EXPORTS}")
    set_property(TARGET ${target} PROPERTY __biga_legacy_includes ${legacy})
  endif()

  target_compile_features(${target} ${scope} ${__biga_cxx_std})
  target_include_directories(${target} ${scope} "$<BUILD_INTERFACE:${BIGA_GENERATED_DIR}>")
  __biga_link_deps(${target} ${scope} ${ARG_DEPS})
  # For messages of the summary and biga_setup_export, after this call's stack.
  string(REGEX REPLACE "^${PROJECT_NAME}_" "" short "${target}")
  __biga_call_site(site "biga_make_[a-z]+\\([ \t\n]*(${short}|${target})[ \t\n)]" "biga_make_(tests|examples|benchmarks)\\(")
  set_target_properties(${target} PROPERTIES __biga_call_site "${site}")
  if(scope STREQUAL "INTERFACE")
    return()
  endif()
  # As a feature alone it is a minimum: the compiler's default, if newer. A dep
  # that needs a newer one still raises it.
  get_target_property(standard ${target} CXX_STANDARD)
  if(NOT standard)
    string(REGEX REPLACE "^cxx_std_" "" standard "${__biga_cxx_std}")
    set_target_properties(${target} PROPERTIES CXX_STANDARD ${standard})
  endif()
  if(ARG_EXPORTS STREQUAL "ALL")
    set_target_properties(${target} PROPERTIES C_VISIBILITY_PRESET default CXX_VISIBILITY_PRESET default
      VISIBILITY_INLINES_HIDDEN OFF WINDOWS_EXPORT_ALL_SYMBOLS ON)
  endif()
  __biga_link_deps(${target} PRIVATE ${ARG_PRIVATE_DEPS})
  get_property(compile_commands GLOBAL PROPERTY __biga_compile_commands)
  if(compile_commands)
    add_dependencies(${target} ${compile_commands})
  endif()
  __biga_store_date_uses(${target})
  # The build's only: an installed lib's C++20 modules are built again by
  # its consumers, with the include dirs its export records.
  target_include_directories(${target} PRIVATE "$<BUILD_INTERFACE:${dir}>")
  __biga_setup_warnings(${target})
  __biga_setup_sanitizers(${target})
  __biga_setup_hardening(${target})
  __biga_setup_coverage(${target})
  if(ARG_PCH AND BIGA_USE_PCH AND NOT BIGA_USE_CLANG_TIDY)
    # With C files too, CMake would make it for C as well: a C++ header fails there.
    set(c_files ${sources})
    list(FILTER c_files INCLUDE REGEX "\\.[cm]$")
    if(c_files)
      set(pch "")
      foreach(header IN LISTS ARG_PCH)
        if(NOT header MATCHES "^([<\"]|\\$<)")
          cmake_path(ABSOLUTE_PATH header BASE_DIRECTORY "${dir}" NORMALIZE)
        endif()
        if(NOT header MATCHES "^\\$<")
          string(REPLACE ">" "$<ANGLE-R>" header "${header}")
          set(header "$<$<COMPILE_LANGUAGE:CXX,OBJCXX>:${header}>")
        endif()
        list(APPEND pch "${header}")
      endforeach()
      set(ARG_PCH ${pch})
    endif()
    target_precompile_headers(${target} PRIVATE ${ARG_PCH})
    # ccache can't hash Clang's PCH timestamp: every compile would miss.
    if(__biga_ccache AND CMAKE_CXX_COMPILER_ID MATCHES "Clang" AND NOT CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC")
      target_compile_options(${target} PRIVATE "SHELL:-Xclang -fno-pch-timestamp")
    endif()
  endif()
  if(WIN32 AND kind MATCHES "^(EXE|SHARED|MODULE)$")
    __biga_copy_runtime_dlls(${target})
  endif()

  if(ARG_UNDEFINED_OK)
    if(APPLE)
      target_link_options(${target} PRIVATE "LINKER:-undefined,dynamic_lookup")
    endif()
  elseif(kind MATCHES "^(SHARED|MODULE)$")
    __biga_no_undefined(${target})
  endif()
  if(kind MATCHES "^(SHARED|MODULE)$")
    __biga_hide_static_deps(${target})
  endif()
endfunction()


# vendor/ (code copied in): a target of its own, <project>::vendor, linked
# by the targets that list it (DEPS, PRIVATE_DEPS), its dir a SYSTEM include
# (third-party: not biga's warnings). Build tree only: an installed lib must
# keep it private (biga_setup_export checks).
function(__biga_vendor_target)
  set(dir "${PROJECT_SOURCE_DIR}/vendor")
  if(NOT IS_DIRECTORY "${dir}" OR TARGET ${PROJECT_NAME}_vendor)
    return()
  endif()
  add_library(${PROJECT_NAME}_vendor INTERFACE)
  target_include_directories(${PROJECT_NAME}_vendor SYSTEM INTERFACE "$<BUILD_INTERFACE:${dir}>")
  set_target_properties(${PROJECT_NAME}_vendor PROPERTIES EXPORT_NAME vendor)
  add_library(${PROJECT_NAME}::vendor ALIAS ${PROJECT_NAME}_vendor)
endfunction()


# Windows has no RPATH: the DLLs of the SHARED imported targets it links
# (biga_import_prebuilt, find_package targets with a DLL location) next to it.
# Built ones land in bin/ already; copied too when the target's dir differs.
function(__biga_copy_runtime_dlls target)
  set(dlls "$<TARGET_RUNTIME_DLLS:${target}>")
  add_custom_command(TARGET ${target} POST_BUILD
    COMMAND "$<$<BOOL:${dlls}>:${CMAKE_COMMAND};-P;${CMAKE_CURRENT_FUNCTION_LIST_DIR}/copy_dlls.cmake;${CMAKE_BINARY_DIR}/CMakeFiles/biga_dlls.lock;$<TARGET_FILE_DIR:${target}>;${dlls}>"
    COMMAND_EXPAND_LISTS VERBATIM)
endfunction()


# On or off on every own target, never left to the directory variables: a
# project setting those gets a warning, as biga_make_* ignores them. LTO
# objects (GCC GIMPLE, LLVM bitcode) in an installed archive link only with
# the same compiler's LTO: STATIC libs go without.
function(__biga_set_lto target kind request)
  if(request STREQUAL "")
    set(request ON)
    if(kind STREQUAL "STATIC")
      set(request OFF)
    endif()
  endif()
  set_property(TARGET ${target} PROPERTY __biga_lto ${request})
  set(lto OFF)
  if(request AND __biga_lto)
    set(lto ON)
  endif()
  set_target_properties(${target} PROPERTIES INTERPROCEDURAL_OPTIMIZATION OFF
    INTERPROCEDURAL_OPTIMIZATION_RELEASE ${lto} INTERPROCEDURAL_OPTIMIZATION_RELWITHDEBINFO ${lto})
  if(lto AND NOT kind STREQUAL "STATIC")
    __biga_lto_cache(${target})
  endif()
  get_property(warned GLOBAL PROPERTY __biga_lto_vars_warned)
  if(warned)
    return()
  endif()
  # biga sets the plain one OFF.
  foreach(suffix "" _RELEASE _RELWITHDEBINFO)
    if(CMAKE_INTERPROCEDURAL_OPTIMIZATION${suffix} OR (suffix AND DEFINED CMAKE_INTERPROCEDURAL_OPTIMIZATION${suffix}))
      set_property(GLOBAL PROPERTY __biga_lto_vars_warned ON)
      biga_log_warning("CMAKE_INTERPROCEDURAL_OPTIMIZATION${suffix} is set, but biga targets ignore it: "
        "biga_make_* turns LTO on or off itself. Use BIGA_USE_LTO (biga build --no-lto) for the "
        "whole project, LTO ON|OFF for one target.")
      return()
    endif()
  endforeach()
endfunction()


# The link keeps the machine code of each part it optimized, and an edit
# optimizes again only the parts it changed: the output is the same. GCC 15
# and 16 (lto_cache_check.cmake reads the cache's undocumented files: look at
# gcc/lto-ltrans-cache.cc and run the lto_cache test before allowing another):
# parts looked up by content, flags included but not the compiler (hence its
# version in the path); one dir per target, which must exist, holding about
# the last link's parts (512: GCC's most per link). Clang: ThinLTO's own
# cache, pruned after a week.
function(__biga_lto_cache target)
  set(dir "${CMAKE_BINARY_DIR}/CMakeFiles/biga_lto")
  # GCC writes the path unquoted in a makefile, LINKER: splits it at commas.
  string(REGEX REPLACE "^[A-Za-z]:/" "/" path "${dir}")
  if(path MATCHES "[^A-Za-z0-9_./+@-]")
    return()
  endif()
  set(flags "")
  if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND CMAKE_CXX_COMPILER_VERSION MATCHES "^1[56]\\." AND NOT WIN32)
    string(APPEND dir "/${CMAKE_CXX_COMPILER_VERSION}/${target}")
    file(MAKE_DIRECTORY "${dir}/Release" "${dir}/RelWithDebInfo")
    set(flags "-flto-incremental=${dir}/$<CONFIG>" "-flto-incremental-cache-size=512")
    add_custom_command(TARGET ${target} PRE_LINK VERBATIM
      COMMAND "${CMAKE_COMMAND}" -P "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/lto_cache_check.cmake" "${dir}/$<CONFIG>")
    # Its index: a clean build optimizes all again (a compiler updated in place).
    set_property(TARGET ${target} APPEND PROPERTY ADDITIONAL_CLEAN_FILES "${dir}/$<CONFIG>/cachedata")
  elseif(__biga_thinlto_cache)
    set(flags "${__biga_thinlto_cache}${dir}")
  endif()
  if(flags)
    target_link_options(${target} PRIVATE "$<$<CONFIG:Release,RelWithDebInfo>:${flags}>")
  endif()
endfunction()


# The objects of the OBJECT library deps that each target links, itself or through a
# HEADER_ONLY lib: CMake's own rule, that biga's wrapper of the dep breaks (nothing
# says so in a MODULE). At the end, for links added after biga_make_*. A test
# with INTERNALS_OF a lib needs those of the lib too.
function(__biga_link_objects project)
  get_property(targets GLOBAL PROPERTY __biga_made_${project})
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    if(type STREQUAL "INTERFACE_LIBRARY")
      continue()
    endif()
    get_target_property(queue ${target} LINK_LIBRARIES)
    get_target_property(has ${target} SOURCES)
    set(seen "")
    while(queue)
      list(POP_FRONT queue link)
      if(link IN_LIST seen)
        continue()
      endif()
      list(APPEND seen "${link}")
      if(link MATCHES "^\\$<TARGET_OBJECTS:(.+)>$")
        get_target_property(more ${CMAKE_MATCH_1} LINK_LIBRARIES)
        if(more)
          list(APPEND queue ${more})
        endif()
        continue()
      elseif(link MATCHES "INSTALL_INTERFACE|COMPILE_ONLY|TARGET_PROPERTY")
        continue()
      endif()
      # One a system: $<$<PLATFORM_ID:Linux>:name>.
      string(REGEX MATCHALL "[A-Za-z0-9_.+-]+(::[A-Za-z0-9_.+-]+)*" words "${link}")
      foreach(word IN LISTS words)
        if(NOT TARGET ${word})
          continue()
        endif()
        get_target_property(item ${word} ALIASED_TARGET)
        if(NOT item)
          set(item ${word})
        endif()
        __biga_dep_objects(objects ${item})
        if(objects)
          # With the link's condition: linux:x windows:x are two. CMake takes a
          # file listed twice once.
          set(source "$<TARGET_OBJECTS:${objects}>")
          if(NOT source IN_LIST has AND NOT objects IN_LIST queue AND NOT objects IN_LIST seen)
            string(REPLACE "${word}" "${source}" source "${link}")
            if(NOT source IN_LIST has)
              list(APPEND has "${source}")
              target_sources(${target} PRIVATE "${source}")
            endif()
          endif()
          continue()
        endif()
        get_target_property(type ${item} TYPE)
        get_target_property(own ${item} __biga_label)
        if(type STREQUAL "INTERFACE_LIBRARY" AND own)
          get_target_property(more ${item} INTERFACE_LINK_LIBRARIES)
          if(more)
            list(APPEND queue ${more})
          endif()
        endif()
      endforeach()
    endwhile()
  endforeach()
endfunction()


# LTO objects linked by an LTO OFF target (a STATIC lib's, a SHARED one's
# through INTERNALS_OF): its link has no -flto, so Clang loads no LTO plugin
# and wild, mold and bfd refuse the bitcode, naming no fix. GCC always loads
# its plugin: the target gets the LTO it turned off.
function(__biga_check_lto project)
  if(NOT __biga_lto)
    return()
  endif()
  get_property(targets GLOBAL PROPERTY __biga_made_${project})
  set(lines "")
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    get_target_property(lto ${target} INTERPROCEDURAL_OPTIMIZATION_RELEASE)
    get_target_property(links ${target} LINK_LIBRARIES)
    if(lto OR NOT links OR NOT type MATCHES "^(EXECUTABLE|SHARED_LIBRARY|MODULE_LIBRARY)$")
      continue()
    endif()
    string(REGEX MATCHALL "\\$<TARGET_OBJECTS:[^>]*>" objects "${links}")
    list(TRANSFORM objects REPLACE "^.*:([^:>]+)>$" "\\1")
    set(skip "(INSTALL_INTERFACE|COMPILE_ONLY|TARGET_OBJECTS|TARGET_PROPERTY)")
    string(REGEX REPLACE "\\$<${skip}:[^>]*>" "" links "${links}")
    string(REGEX MATCHALL "[A-Za-z0-9_.+-]+(::[A-Za-z0-9_.+-]+)*" links "${links}")
    __biga_link_closure(libs INTERFACE_LINK_LIBRARIES ${skip} ${links})
    set(found "")
    foreach(lib IN LISTS libs objects)
      get_target_property(type ${lib} TYPE)
      get_target_property(lto ${lib} INTERPROCEDURAL_OPTIMIZATION_RELEASE)
      if(lto AND (type STREQUAL "STATIC_LIBRARY" OR lib IN_LIST objects))
        __biga_target_label(label ${lib})
        list(APPEND found ${label})
      endif()
    endforeach()
    if(found)
      list(REMOVE_DUPLICATES found)
      list(JOIN found ", " found)
      get_target_property(site ${target} __biga_call_site)
      list(APPEND lines "${target} (${site}) links ${found}")
    endif()
  endforeach()
  if(NOT lines)
    return()
  endif()
  list(JOIN lines " / " lines)
  __biga_log_warning_once(lto_mixed "LTO OFF targets link libs built with LTO: ${lines}"
    "LTO OFF targets link libs built with LTO: ${lines}. Clang fails their link with wild, mold or bfd, "
    "GCC gives them LTO anyway. Use one setting for both: drop LTO OFF there, or set LTO OFF on the lib "
    "(docs/targets.md).")
endfunction()


# The assembly files of ARGN: those to compile, and those left. CMake ignores one whose
# language the project doesn't enable, without a word. MSVC's cl reads no .S. An .asm is
# MASM's or NASM's: the project adds it, after enabling the one it is for.
function(__biga_asm_sources out out_left)
  __biga_filter_exts(compiled INCLUDE "${__biga_asm_exts}" ${ARGN})
  __biga_filter_exts(left INCLUDE asm ${ARGN})
  get_property(languages GLOBAL PROPERTY ENABLED_LANGUAGES)
  if(NOT ASM IN_LIST languages OR CMAKE_ASM_COMPILER_ID STREQUAL "MSVC")
    list(APPEND left ${compiled})
    set(compiled "")
  endif()
  set(${out} "${compiled}" PARENT_SCOPE)
  set(${out_left} "${left}" PARENT_SCOPE)
endfunction()


# At the end of configure: the assembly files no target compiles.
function(__biga_check_asm project)
  __biga_is_dep(is_dep)
  if(is_dep)
    return()
  endif()
  get_property(targets GLOBAL PROPERTY __biga_made_${project})
  get_property(languages GLOBAL PROPERTY ENABLED_LANGUAGES)
  foreach(target IN LISTS targets)
    get_property(left TARGET ${target} PROPERTY __biga_asm_left)
    if(NOT left)
      continue()
    endif()
    get_target_property(dir ${target} SOURCE_DIR)
    get_target_property(sources ${target} SOURCES)
    foreach(source IN LISTS sources)
      cmake_path(ABSOLUTE_PATH source BASE_DIRECTORY "${dir}" NORMALIZE)
      list(REMOVE_ITEM left "${source}")
    endforeach()
    __biga_filter_exts(masm INCLUDE asm ${left})
    list(REMOVE_ITEM left ${masm} "")
    foreach(kind left masm)
      list(LENGTH ${kind} count)
      if(NOT count)
        continue()
      endif()
      list(GET ${kind} 0 first)
      cmake_path(RELATIVE_PATH first BASE_DIRECTORY "${dir}")
      set(more "")
      if(count GREATER 1)
        math(EXPR count "${count} - 1")
        set(more " and ${count} more")
      endif()
      if(kind STREQUAL "masm")
        set(how "enable_language(ASM_MASM), or ASM_NASM, and target_sources(\${BIGA_TARGET} PRIVATE ${first}) after the call")
      elseif(ASM IN_LIST languages) # MSVC
        set(how "Visual Studio's compiler can't: it needs them as .asm, or clang-cl")
      else()
        set(how "add ASM to the LANGUAGES of project() (LANGUAGES C CXX ASM)")
      endif()
      get_target_property(site ${target} __biga_call_site)
      __biga_log_warning_once(${kind}_${target} "${target}: ${first}${more} not compiled"
        "${target} (${site}): ${first}${more} not compiled. To compile them: ${how}. If this target doesn't use them: EXCLUDE")
    endforeach()
  endforeach()
endfunction()


# `out`: the .qrc of ARGN that can be compiled. One that lists a file that isn't
# there (made by the build: translations) stops the build, so it's left out.
function(__biga_check_resources out)
  set(ready "")
  foreach(qrc IN LISTS ARGN)
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${qrc}")
    file(READ "${qrc}" text)
    string(FIND "${text}" "<!--" begin)
    while(NOT begin EQUAL -1)
      string(SUBSTRING "${text}" 0 ${begin} before)
      string(SUBSTRING "${text}" ${begin} -1 text)
      string(FIND "${text}" "-->" end)
      if(end EQUAL -1)
        set(text "${before}")
        break()
      endif()
      math(EXPR end "${end} + 3")
      string(SUBSTRING "${text}" ${end} -1 text)
      string(PREPEND text "${before}")
      string(FIND "${text}" "<!--" begin)
    endwhile()
    # A list's own characters, in a file's name or around it.
    string(REGEX REPLACE "[][;]" "?" text "${text}")
    string(REGEX MATCHALL "<file[^>]*>[^<]*</file>" entries "${text}")
    cmake_path(GET qrc PARENT_PATH dir)
    set(missing "")
    foreach(entry IN LISTS entries)
      string(REGEX REPLACE "^<file[^>]*>(.*)</file>$" "\\1" file "${entry}")
      string(STRIP "${file}" file)
      cmake_path(ABSOLUTE_PATH file BASE_DIRECTORY "${dir}" OUTPUT_VARIABLE path)
      if(NOT file MATCHES "[?&]" AND NOT EXISTS "${path}")
        list(APPEND missing "${file}")
      endif()
    endforeach()
    if(missing)
      cmake_path(RELATIVE_PATH qrc BASE_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}" OUTPUT_VARIABLE name)
      list(GET missing 0 first)
      biga_log_warning("${name} isn't compiled: it lists ${first}, which isn't there. If the build makes it, add the "
        ".qrc yourself after biga_make_* (qt_add_resources), and EXCLUDE it here (docs/targets.md)")
    else()
      list(APPEND ready "${qrc}")
    endif()
  endforeach()
  set(${out} ${ready} PARENT_SCOPE)
endfunction()


# AUTOMOC never runs on an INTERFACE library: a Q_OBJECT class in a
# header-only lib gets no metaobject (undefined staticMetaObject at link).
function(__biga_check_moc_headers target headers)
  set(found "")
  foreach(header IN LISTS headers)
    file(STRINGS "${header}" hits REGEX "^[ \t]*Q_(OBJECT|GADGET|NAMESPACE)([^A-Za-z0-9_]|$)" LIMIT_COUNT 1)
    if(hits)
      cmake_path(GET header FILENAME file)
      list(APPEND found ${file})
    endif()
  endforeach()
  if(found)
    list(JOIN found ", " found)
    __biga_log_warning_once(moc_${target} "${target}: header-only, with Q_OBJECT, Q_GADGET or Q_NAMESPACE in ${found}"
      "${target}: header-only, but with Q_OBJECT, Q_GADGET or Q_NAMESPACE in ${found}, "
      "and AUTOMOC never runs on a header-only (INTERFACE) lib: only a target listing them in its "
      "own sources gets their meta-objects, each its own copy (signals and qobject_cast compare "
      "them). Make it SHARED, so one lib owns the moc output (STATIC would copy it into every "
      "shared lib linking it).")
  endif()
endfunction()


# Through the biga wrapper even when the dep owns the ns::target name, also
# inside $<COMPILE_ONLY:> and $<LINK_ONLY:>. An OS prefix (windows:winmm)
# links on that OS only.
function(__biga_link_deps target scope)
  foreach(dep IN LISTS ARGN)
    set(os "")
    # linux:${CMAKE_DL_LIBS} where it's empty: nothing to link.
    if(dep MATCHES "^(windows|linux|bsd|macos|unix):$")
      continue()
    elseif(dep MATCHES "^(windows|linux|bsd|macos|unix):([^:].*)$")
      set(os ${CMAKE_MATCH_1})
      set(dep "${CMAKE_MATCH_2}")
    endif()
    set(wrap "")
    if(dep MATCHES "^\\$<(COMPILE_ONLY|LINK_ONLY):([^<>$]+)>$")
      set(wrap ${CMAKE_MATCH_1})
      set(dep "${CMAKE_MATCH_2}")
    endif()
    __biga_check_dev(${target} "${dep}")
    __biga_left_out(left_out "${dep}")
    if(left_out)
      set_property(GLOBAL APPEND PROPERTY __biga_deps_left_out "${dep}")
      set_property(GLOBAL APPEND PROPERTY "__biga_deps_left_out_${dep}" ${target})
      continue()
    endif()
    __biga_dep_wrapper(wrapper ${dep})
    if(TARGET ${wrapper})
      set(dep ${wrapper})
    elseif(dep MATCHES "^[^$<>]+::[^$<>]+$" AND NOT TARGET "${dep}") # maybe a later one
      # Another system's: its import is often inside if(WIN32).
      if((os STREQUAL "windows" AND NOT WIN32) OR (os STREQUAL "linux" AND NOT LINUX) OR (os STREQUAL "macos" AND NOT APPLE)
          OR (os STREQUAL "bsd" AND NOT BSD) OR (os STREQUAL "unix" AND NOT UNIX))
        continue()
      endif()
      set_property(GLOBAL APPEND PROPERTY __biga_deps_unmet "${target}|${dep}|${CMAKE_CURRENT_SOURCE_DIR}")
    elseif(NOT TARGET "${dep}" AND dep MATCHES "^[A-Za-z0-9_.+-]+$")
      # DEPS ZLIB: a library file for the linker, which fails much later.
      get_property(names GLOBAL PROPERTY __biga_dep_names)
      if(TARGET ${PROJECT_NAME}::${dep})
        list(APPEND names ${PROJECT_NAME}::${dep})
      endif()
      list(REMOVE_DUPLICATES names)
      list(FILTER names INCLUDE REGEX "^${dep}::|::${dep}$")
      if(names)
        list(JOIN names " or " names)
        biga_log_warning("${target}: DEPS ${dep} is a library file of the system for the linker, not a target. "
          "Did you mean ${names}?")
      endif()
    endif()
    if(wrap)
      set(dep "$<${wrap}:${dep}>")
    endif()
    if(os STREQUAL "windows")
      set(dep "$<$<PLATFORM_ID:Windows>:${dep}>")
    elseif(os STREQUAL "linux")
      set(dep "$<$<PLATFORM_ID:Linux>:${dep}>")
    elseif(os STREQUAL "bsd")
      set(dep "$<$<PLATFORM_ID:FreeBSD,OpenBSD,NetBSD,DragonFly>:${dep}>")
    elseif(os STREQUAL "macos")
      set(dep "$<$<PLATFORM_ID:Darwin>:${dep}>")
    elseif(os STREQUAL "unix")
      set(dep "$<$<NOT:$<PLATFORM_ID:Windows>>:${dep}>")
    endif()
    target_link_libraries(${target} ${scope} "${dep}")
  endforeach()
endfunction()


# One declared OPTIONAL that wasn't found: no target, or one its find module made all
# the same. Not if the project made another by that name, or a later call found it.
function(__biga_left_out out dep)
  set(${out} OFF PARENT_SCOPE)
  get_property(optional GLOBAL PROPERTY "__biga_optional_${dep}")
  if(NOT optional)
    return()
  endif()
  get_property(found GLOBAL PROPERTY "__biga_system_${dep}" SET)
  get_property(made GLOBAL PROPERTY "__biga_find_left_${dep}")
  if(NOT found AND (made OR NOT TARGET "${dep}"))
    set(${out} ON PARENT_SCOPE)
  endif()
endfunction()


# A lib's headers are included as "<project>/<lib>/<path in its dir>", unique
# across projects as installed (include/<project>/<lib>/). One-line stubs under
# <bin>/biga_include forward to the sources, so the tree needs no such dirs and a
# target sees only the libs it links. Compiled libs also get export.hpp there:
# <PROJECT>_<LIB>_API marks what they export (symbols are hidden by default,
# and MSVC DLLs export nothing unmarked); empty for STATIC.
function(__biga_lib_headers target name kind)
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  set(root "${CMAKE_CURRENT_BINARY_DIR}/biga_include")
  get_target_property(prefix ${target} __biga_own_prefix)
  if(NOT prefix)
    set(prefix "${PROJECT_NAME}/${name}")
  endif()
  set(before "${prefix}/")
  # INCLUDE_PREFIX .: every lib's <export.hpp> would be the same one.
  set(export_prefix "${prefix}")
  if(prefix STREQUAL ".")
    set(before "")
    set(export_prefix "${PROJECT_NAME}/${name}")
  endif()
  # A lib without headers: an empty list unsets the property.
  get_property(headers TARGET ${target} PROPERTY __biga_headers)
  get_property(private_headers TARGET ${target} PROPERTY __biga_private_headers)
  get_target_property(legacy ${target} __biga_legacy_includes)
  get_target_property(exports ${target} __biga_exports)
  set(scope PUBLIC)
  if(kind STREQUAL "HEADER_ONLY")
    set(scope INTERFACE)
  endif()

  set(generates_export ON)
  if(kind STREQUAL "HEADER_ONLY" OR exports)
    set(generates_export OFF)
  endif()

  set(outputs "")
  set(private_outputs "")
  foreach(header IN LISTS headers)
    file(RELATIVE_PATH rel "${dir}" "${header}")
    # Export.hpp too: the same file on Windows and macOS.
    string(TOLOWER "${rel}" lower)
    if("${before}${lower}" STREQUAL "${export_prefix}/export.hpp" AND generates_export)
      biga_log_fatal("${header}: export.hpp is the name of the lib's generated export header (Windows and macOS don't "
        "tell Export.hpp from it). If this one defines the code's own export macro, keep it with EXPORTS OWN")
    endif()
    list(APPEND outputs "${root}/${before}${rel}")
    if(header IN_LIST private_headers)
      list(APPEND private_outputs "${root}/${before}${rel}")
    endif()
    __biga_write_include("${root}/${before}${rel}" "${header}")
    __biga_claim_include("${before}${rel}" ${target})
  endforeach()
  __biga_legacy_includes(${target} ${name} ${scope} "${legacy}" "${headers}")

  if(generates_export)
    __biga_claim_include("${export_prefix}/export.hpp" ${target})
    include(GenerateExportHeader)
    string(MAKE_C_IDENTIFIER "${PROJECT_NAME}_${name}" id)
    string(TOUPPER "${id}" id)
    set(export_header "${root}/${export_prefix}/export.hpp")
    set_property(TARGET ${target} PROPERTY __biga_export_prefix "${export_prefix}")
    generate_export_header(${target} BASE_NAME ${id} EXPORT_MACRO_NAME ${id}_API EXPORT_FILE_NAME "${export_header}")
    list(APPEND outputs "${export_header}")
    set_property(TARGET ${target} PROPERTY __biga_export_header "${export_header}")
    if(kind STREQUAL "STATIC")
      target_compile_definitions(${target} PUBLIC ${id}_STATIC_DEFINE)
    endif()
  endif()

  # A deleted header's stub would still be found, pointing nowhere.
  file(GLOB_RECURSE stale "${root}/*")
  if(outputs)
    list(REMOVE_ITEM stale ${outputs})
  endif()
  if(stale)
    file(REMOVE ${stale})
  endif()

  target_include_directories(${target} ${scope} "$<BUILD_INTERFACE:${root}>")
  set_property(TARGET ${target} PROPERTY __biga_include_prefix "${prefix}")
  string(REGEX REPLACE "/$" "" generated_dir "${BIGA_GENERATED_DIR}/${before}")
  set_property(TARGET ${target} PROPERTY __biga_generated_dir "${generated_dir}")
  set_property(TARGET ${target} PROPERTY __biga_doc_dir "${dir}")

  # Each public header compiled on its own (target verify_headers); also gives
  # header-only libs compile_commands entries (clangd flags).
  set(checks "")
  foreach(output IN LISTS outputs)
    if(output IN_LIST private_outputs OR output MATCHES "${__biga_inline_ext_regex}")
      continue()
    endif()
    file(RELATIVE_PATH rel "${root}" "${output}")
    set(check "${CMAKE_CURRENT_BINARY_DIR}/biga_verify/${rel}.cpp")
    __biga_write_include("${check}" "${rel}")
    list(APPEND checks "${check}")
  endforeach()
  if(checks)
    add_library(${target}_verify_headers OBJECT EXCLUDE_FROM_ALL ${checks})
    target_link_libraries(${target}_verify_headers PRIVATE ${target})
    get_target_property(standard ${target} CXX_STANDARD)
    if(standard)
      set_target_properties(${target}_verify_headers PROPERTIES CXX_STANDARD ${standard})
    endif()
    __biga_is_dep(is_dep)
    if(NOT is_dep)
      list(LENGTH checks count)
      if(generates_export)
        math(EXPR count "${count} - 1")
      endif()
      set_property(TARGET ${target} PROPERTY __biga_verified ${count})
      add_dependencies(verify_headers ${target}_verify_headers)
      # What it says of a missing include (PRIVATE_DEPS), before the compiler.
      if(TARGET ${target}_verify_includes)
        add_dependencies(${target}_verify_headers ${target}_verify_includes)
      endif()
    endif()
  endif()
endfunction()


# Two libs with a header at one include path: only INCLUDE_PREFIX can do it, and
# one of them would never be found.
function(__biga_claim_include path target)
  string(TOLOWER "${path}" path)
  get_property(owner GLOBAL PROPERTY "__biga_include_of_${path}")
  if(owner AND NOT owner STREQUAL target)
    get_target_property(site ${target} __biga_call_site)
    get_target_property(owner_site ${owner} __biga_call_site)
    biga_log_fatal("${target} (${site}) and ${owner} (${owner_site}) both have the header ${path}: "
      "another INCLUDE_PREFIX for one of them, or none")
  endif()
  set_property(GLOBAL PROPERTY "__biga_include_of_${path}" ${target})
endfunction()


# What verify_headers prints at its end (<build>/biga_verify.txt): how many public
# headers of each lib it compiled, and those of the project it can't know:
# in an include dir added by hand.
function(__biga_write_verified project)
  if(NOT TARGET verify_headers)
    return()
  endif()
  get_property(targets GLOBAL PROPERTY __biga_export_${project})
  get_property(text GLOBAL PROPERTY __biga_verified_text)
  foreach(target IN LISTS targets)
    get_target_property(label ${target} __biga_label)
    get_target_property(type ${target} TYPE)
    get_target_property(source ${target} SOURCE_DIR)
    cmake_path(IS_PREFIX BIGA_DEPS_DIR "${source}" NORMALIZE is_dep)
    if(NOT label OR is_dep OR type STREQUAL "MODULE_LIBRARY")
      continue()
    endif()
    get_target_property(count ${target} __biga_verified)
    if(NOT count)
      set(count 0)
    endif()
    string(APPEND text "biga: ${label}: public headers checked: ${count}\n")
    get_property(dirs TARGET ${target} PROPERTY INTERFACE_INCLUDE_DIRECTORIES)
    foreach(dir IN LISTS dirs)
      string(REGEX REPLACE "^\\$<BUILD_INTERFACE:(.*)>$" "\\1" dir "${dir}")
      cmake_path(IS_PREFIX CMAKE_BINARY_DIR "${dir}" NORMALIZE built)
      cmake_path(IS_PREFIX PROJECT_SOURCE_DIR "${dir}" NORMALIZE own)
      if(built OR NOT own OR NOT IS_DIRECTORY "${dir}")
        continue()
      endif()
      __biga_ext_patterns(patterns "${dir}" ${__biga_header_exts})
      file(GLOB_RECURSE more ${patterns})
      list(LENGTH more count)
      if(count)
        cmake_path(RELATIVE_PATH dir BASE_DIRECTORY "${PROJECT_SOURCE_DIR}")
        string(APPEND text "biga: ${label}: NOT checked: ${count} headers in ${dir}/, an include directory added by hand. "
          "Headers in the library's own directory are checked\n")
      endif()
    endforeach()
  endforeach()
  set_property(GLOBAL PROPERTY __biga_verified_text "${text}")
  file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/biga_verify.txt" CONTENT "${text}" @ONLY)
endfunction()


# A generated file that only includes `path`. With a BOM if that isn't ASCII:
# cl without /utf-8 (deps, plain CMake targets, <target>_verify_headers) reads
# the path in the ANSI code page.
function(__biga_write_include file path)
  set(bom "")
  if(path MATCHES "[^ -~]")
    string(ASCII 239 187 191 bom)
  endif()
  file(CONFIGURE OUTPUT "${file}" CONTENT "${bom}#include \"${path}\"\n" @ONLY)
endfunction()


# For verify_headers, a lib's public headers and its deps' include dirs
# (check_includes.cmake: which belong in DEPS, which in PRIVATE_DEPS), one a
# line. `out`: that file, written at generate, when the dirs are known.
# private_headers: PRIVATE_HEADERS, which no public one can include.
# generated: a "generated|" line for each of its globs, for generated headers.
function(__biga_verify_deps out target name headers private_headers generated public private)
  set(${out} "" PARENT_SCOPE)
  if(NOT headers MATCHES "[^;]" OR NOT (public OR private OR generated))
    return()
  endif()
  set(lines "name|${name}\nroot|${CMAKE_CURRENT_BINARY_DIR}/biga_include\ngenerated_dir|${BIGA_GENERATED_DIR}\n")
  # Whose each generated header is: its own, then below the deps'.
  string(APPEND lines "made|${PROJECT_NAME}::${name}|$<TARGET_PROPERTY:${target},__biga_generated_dir>|"
    "$<JOIN:$<FILTER:$<TARGET_PROPERTY:${target},SOURCES>,INCLUDE,/biga_generated/>,|>\n")
  set(implicit ${CMAKE_C_IMPLICIT_INCLUDE_DIRECTORIES} ${CMAKE_CXX_IMPLICIT_INCLUDE_DIRECTORIES})
  list(REMOVE_DUPLICATES implicit)
  foreach(dir IN LISTS implicit)
    string(APPEND lines "implicit|${dir}\n")
  endforeach()
  string(APPEND lines "${generated}")
  foreach(header IN LISTS private_headers)
    string(APPEND lines "hidden|${header}\n")
  endforeach()
  foreach(header IN LISTS headers)
    if(header)
      string(APPEND lines "header|${header}\n")
    endif()
  endforeach()
  foreach(kind public private)
    foreach(dep IN LISTS ${kind})
      # Not an OS' or a genex: not the same everywhere.
      if(NOT dep MATCHES "^[A-Za-z0-9_.+-]+(::[A-Za-z0-9_.+-]+)?$")
        continue()
      endif()
      __biga_dep_wrapper(link ${dep})
      if(NOT TARGET ${link})
        set(link ${dep})
      endif()
      string(APPEND lines "$<$<TARGET_EXISTS:${link}>:${kind}|${dep}|"
        "$<JOIN:$<TARGET_PROPERTY:${link},INTERFACE_INCLUDE_DIRECTORIES>,|>>\n")
      if(dep MATCHES "^${PROJECT_NAME}::")
        string(APPEND lines "$<$<TARGET_EXISTS:${link}>:made|${dep}|$<TARGET_PROPERTY:${link},__biga_generated_dir>|"
          "$<JOIN:$<FILTER:$<TARGET_PROPERTY:${link},SOURCES>,INCLUDE,/biga_generated/>,|>>\n")
      endif()
    endforeach()
  endforeach()
  set(file "${CMAKE_CURRENT_BINARY_DIR}/biga_verify/${target}.$<CONFIG>.deps")
  file(GENERATE OUTPUT "${file}" CONTENT "${lines}")
  set(${out} "${file}" PARENT_SCOPE)
endfunction()


# verify_headers, for every kind of target: no ../ include out of its dir
# (utils/check_includes.cmake). Only the globbed files: another target's .cpp
# added with target_sources isn't its own.
# deps: __biga_verify_deps' file, or empty.
function(__biga_verify_includes target deps)
  __biga_is_dep(is_dep)
  if(is_dep OR NOT ARGN)
    return()
  endif()
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  set(list "${CMAKE_CURRENT_BINARY_DIR}/biga_verify/${target}.files")
  set(stamp "${CMAKE_CURRENT_BINARY_DIR}/biga_verify/${target}.stamp")
  list(JOIN ARGN "\n" files)
  file(CONFIGURE OUTPUT "${list}" CONTENT "${files}\n" @ONLY)
  set(script "${__biga_base_dir}/utils/check_includes.cmake")
  add_custom_command(OUTPUT "${stamp}"
    COMMAND ${CMAKE_COMMAND} -D "FILES=${list}" -D "DIR=${dir}" -D "PROJECT=${PROJECT_NAME}" -D "DEPS=${deps}"
      -D "STAMP=${stamp}" -P "${script}"
    DEPENDS ${ARGN} "${list}" ${deps} "${script}" COMMENT "Checking the includes of ${target}" VERBATIM)
  add_custom_target(${target}_verify_includes DEPENDS "${stamp}")
  add_dependencies(verify_headers ${target}_verify_includes)
endfunction()


# The current dir is a fetched biga project's: not the user's code to fix.
function(__biga_is_dep out)
  cmake_path(IS_PREFIX BIGA_DEPS_DIR "${CMAKE_CURRENT_SOURCE_DIR}" NORMALIZE is_dep)
  set(${out} ${is_dep} PARENT_SCOPE)
endfunction()


# A MODULE's own export.hpp, as a compiled lib's ("<project>/<name>/export.hpp",
# <PROJECT>_<NAME>_API), for its sources only: nothing includes its headers.
# Built next to the exes, where loaders look, unless the project moves it.
function(__biga_module target name)
  set(root "${CMAKE_CURRENT_BINARY_DIR}/biga_include")
  string(MAKE_C_IDENTIFIER "${PROJECT_NAME}_${name}" id)
  string(TOUPPER "${id}" id)
  include(GenerateExportHeader)
  generate_export_header(${target} BASE_NAME ${id} EXPORT_MACRO_NAME ${id}_API
    EXPORT_FILE_NAME "${root}/${PROJECT_NAME}/${name}/export.hpp")
  target_include_directories(${target} PRIVATE "${root}")
  set_target_properties(${target} PROPERTIES OUTPUT_NAME ${name})
  if(CMAKE_RUNTIME_OUTPUT_DIRECTORY)
    set_target_properties(${target} PROPERTIES LIBRARY_OUTPUT_DIRECTORY "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}")
  endif()
endfunction()


# Its dir relative to the exes' ("" when there or outside it: bin/ itself).
function(__biga_module_subdir target out)
  set(rel "")
  get_target_property(type ${target} TYPE)
  set(artifact LIBRARY)
  if(WIN32 AND type STREQUAL "SHARED_LIBRARY") # a DLL
    set(artifact RUNTIME)
  endif()
  get_target_property(dir ${target} ${artifact}_OUTPUT_DIRECTORY)
  # Multi-config: per config (__biga_module_config_dir).
  string(REPLACE "/$<CONFIG>" "" dir "${dir}")
  # As CMake reads a relative one.
  if(dir AND NOT dir MATCHES "^\\$<")
    get_target_property(binary_dir ${target} BINARY_DIR)
    cmake_path(ABSOLUTE_PATH dir BASE_DIRECTORY "${binary_dir}" NORMALIZE)
  endif()
  if(dir AND CMAKE_RUNTIME_OUTPUT_DIRECTORY AND NOT dir MATCHES "\\$<")
    file(RELATIVE_PATH rel "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}" "${dir}")
    if(rel MATCHES "^\\.\\.")
      set(rel "")
    endif()
  endif()
  set(${out} "${rel}" PARENT_SCOPE)
endfunction()


# A SHARED lib's, when that dir is its own and not where the project puts every lib:
# bin/<out>/ is where it's installed. Empty: lib/, as any.
function(__biga_own_subdir target out)
  set(${out} "" PARENT_SCOPE)
  get_target_property(type ${target} TYPE)
  get_target_property(site ${target} __biga_call_site)
  if(NOT type STREQUAL "SHARED_LIBRARY" OR NOT site)
    return()
  endif()
  if(NOT WIN32)
    get_target_property(dir ${target} LIBRARY_OUTPUT_DIRECTORY)
    foreach(all IN ITEMS "${CMAKE_LIBRARY_OUTPUT_DIRECTORY}" "${CMAKE_BINARY_DIR}/lib")
      if(dir STREQUAL all)
        return()
      endif()
    endforeach()
  endif()
  __biga_module_subdir(${target} rel)
  set(${out} "${rel}" PARENT_SCOPE)
endfunction()


# The project's GUI exes: .app bundles on macOS.
function(__biga_bundles out)
  set(found "")
  foreach(target IN LISTS ARGN)
    get_target_property(type ${target} TYPE)
    get_target_property(bundle ${target} MACOSX_BUNDLE)
    if(type STREQUAL "EXECUTABLE" AND bundle)
      list(APPEND found ${target})
    endif()
  endforeach()
  set(${out} ${found} PARENT_SCOPE)
endfunction()


# A GUI exe's Info.plist values and icon (its .icns, copied to Resources).
# A MACOSX_BUNDLE_* variable of the project wins: CMake fills the plist from
# it where the target property is unset.
function(__biga_bundle_info target icons)
  set(MACOSX_BUNDLE_BUNDLE_NAME_default ${target})
  set(MACOSX_BUNDLE_BUNDLE_VERSION_default "${PROJECT_VERSION}")
  set(MACOSX_BUNDLE_SHORT_VERSION_STRING_default "${PROJECT_VERSION}")
  foreach(prop MACOSX_BUNDLE_BUNDLE_NAME MACOSX_BUNDLE_BUNDLE_VERSION MACOSX_BUNDLE_SHORT_VERSION_STRING)
    if(NOT DEFINED ${prop} AND NOT "${${prop}_default}" STREQUAL "")
      set_target_properties(${target} PROPERTIES ${prop} "${${prop}_default}")
    endif()
  endforeach()
  if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/Info.plist")
    set_target_properties(${target} PROPERTIES MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Info.plist")
  endif()
  if(NOT icons)
    return()
  endif()
  # All of them go in the bundle: the others can be its document types'.
  target_sources(${target} PRIVATE ${icons})
  set_source_files_properties(${icons} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
  if(DEFINED MACOSX_BUNDLE_ICON_FILE)
    return()
  endif()
  # As biga_make_exe got it: nested, the target has the project's prefix.
  set(name ${target})
  if(NOT PROJECT_IS_TOP_LEVEL)
    string(REGEX REPLACE "^${PROJECT_NAME}_" "" name "${target}")
  endif()
  set(icon "${icons}")
  list(LENGTH icons count)
  if(count GREATER 1)
    list(FILTER icon INCLUDE REGEX "/${name}\\.icns$")
    list(LENGTH icon count)
    if(NOT count EQUAL 1)
      list(JOIN icons ", " icons)
      biga_log_fatal("${CMAKE_CURRENT_SOURCE_DIR}: several .icns files (${icons}): name the app's ${name}.icns, or EXCLUDE the others")
    endif()
  endif()
  cmake_path(GET icon FILENAME icon)
  set_target_properties(${target} PROPERTIES MACOSX_BUNDLE_ICON_FILE "${icon}")
endfunction()


function(__biga_bundle_name exe out)
  get_target_property(name ${exe} OUTPUT_NAME)
  if(NOT name)
    set(name ${exe})
  endif()
  set(${out} "${name}.app" PARENT_SCOPE)
endfunction()


# macOS (deferred, end of the project's configure): a bundle loads plugins
# from Contents/PlugIns, so each MODULE is also copied there in every GUI
# exe's bundle, at the subdir it has in bin/ (bin/plugins/x.so is
# <app>.app/Contents/PlugIns/plugins/x.so). Off macOS, GUI exes are plain.
function(__biga_bundle_modules project)
  set(__biga_deferred ON)
  get_property(targets GLOBAL PROPERTY __biga_export_${project})
  __biga_bundles(bundles ${targets})
  if(NOT bundles)
    return()
  endif()
  # Steps of this dir: a POST_BUILD on the module or the exe must be added in
  # the dir that made it. Stamped, so a build with nothing new copies
  # nothing; built by `all`, after the module and the exe (the command names
  # the exe: a target-level dependency, so the exe can't depend on it).
  foreach(exe IN LISTS bundles)
    set(stamps "")
    foreach(target IN LISTS targets)
      get_target_property(type ${target} TYPE)
      if(NOT type STREQUAL "MODULE_LIBRARY")
        continue()
      endif()
      __biga_module_subdir(${target} rel)
      set(dest "$<TARGET_BUNDLE_CONTENT_DIR:${exe}>/PlugIns/${rel}")
      set(stamp "${CMAKE_CURRENT_BINARY_DIR}/biga_bundle/$<CONFIG>/${exe}/${target}.stamp")
      # The file as well: under Ninja Multi-Config cross-config builds the
      # target name resolves to the build file's config, not the stamp's.
      add_custom_command(OUTPUT "${stamp}" DEPENDS ${target} "$<TARGET_FILE:${target}>"
        COMMAND ${CMAKE_COMMAND} -E make_directory "${dest}"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different "$<TARGET_FILE:${target}>" "${dest}"
        COMMAND ${CMAKE_COMMAND} -E touch "${stamp}"
        VERBATIM)
      list(APPEND stamps "${stamp}")
    endforeach()
    if(stamps)
      add_custom_target(__biga_bundle_${exe}_plugins ALL DEPENDS ${stamps})
    endif()
  endforeach()
endfunction()


# LEGACY_INCLUDES: "<name>/<path>" through stubs of their own (as biga_include,
# without the project), and the lib's dir and listed subdirs: build only, and
# only for targets linking it. Off: the stubs go.
function(__biga_legacy_includes target name scope legacy headers)
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  set(root "${CMAKE_CURRENT_BINARY_DIR}/biga_include_legacy")
  if(NOT legacy)
    file(REMOVE_RECURSE "${root}")
    return()
  endif()
  set(outputs "")
  foreach(header IN LISTS headers)
    file(RELATIVE_PATH rel "${dir}" "${header}")
    list(APPEND outputs "${root}/${name}/${rel}")
    __biga_write_include("${root}/${name}/${rel}" "${header}")
  endforeach()
  file(GLOB_RECURSE stale "${root}/*")
  if(outputs)
    list(REMOVE_ITEM stale ${outputs})
  endif()
  if(stale)
    file(REMOVE ${stale})
  endif()

  # **: every dir holding one of its headers.
  if("**" IN_LIST legacy)
    list(REMOVE_ITEM legacy "**")
    foreach(header IN LISTS headers)
      cmake_path(GET header PARENT_PATH parent)
      list(APPEND legacy "${parent}")
    endforeach()
    list(REMOVE_DUPLICATES legacy)
  endif()
  set(dirs "${root}")
  foreach(sub IN LISTS legacy)
    cmake_path(ABSOLUTE_PATH sub BASE_DIRECTORY "${dir}" NORMALIZE OUTPUT_VARIABLE path)
    if(NOT IS_DIRECTORY "${path}")
      biga_log_fatal("biga_make_lib(${name}): LEGACY_INCLUDES ${sub}: no such dir in ${dir}")
    endif()
    list(APPEND dirs "${path}")
  endforeach()
  target_include_directories(${target} ${scope} "$<BUILD_INTERFACE:${dirs}>")
endfunction()


# End of configure (deferred from biga_post_project): each lib's file, which
# code loading it by name needs; visibility, when shared libs could disagree
# on an inline function's static locals; one nudge for all LEGACY_INCLUDES.
# add_test() in a biga_make_* target's dir (not biga's own tests): biga tests go
# in tests/. Legacy dirs keep theirs.
function(__biga_stray_tests project)
  get_property(made GLOBAL PROPERTY __biga_made_${project})
  get_property(biga_tests GLOBAL PROPERTY __biga_tests_${project})
  set(dirs "")
  foreach(target IN LISTS made)
    get_target_property(common ${target} __biga_tests_common) # biga_make_tests' lib, in tests/ too
    if(NOT target IN_LIST biga_tests AND NOT common)
      get_target_property(dir ${target} SOURCE_DIR)
      list(APPEND dirs "${dir}")
    endif()
  endforeach()
  list(REMOVE_DUPLICATES dirs)
  foreach(dir IN LISTS dirs)
    get_property(tests DIRECTORY "${dir}" PROPERTY TESTS)
    list(REMOVE_ITEM tests ${biga_tests})
    if(tests)
      cmake_path(RELATIVE_PATH dir BASE_DIRECTORY "${PROJECT_SOURCE_DIR}")
      list(JOIN tests ", " tests)
      string(MAKE_C_IDENTIFIER "${project}_${dir}" key)
      __biga_log_warning_once(stray_tests_${key} "add_test() in ${dir} (${tests})"
        "add_test() in ${dir} (${tests}): biga tests go in tests/ (biga_make_test, biga_make_tests), "
        "a plain CMake dir's stay with it through biga_add_legacy")
    endif()
  endforeach()
endfunction()


# Every exe goes to one bin/, where a dep's tests or tools may be named as
# another dep's, or as one of the project's: two rules for one file, which
# Ninja refuses. The project's keeps its place, then the first dep's; the
# others go to their own build dir.
function(__biga_split_dep_exes)
  # All of the project's (biga_add_legacy's too): dirs of deps are left out.
  # A nested project's deps are walked again with it: once each.
  __biga_dep_all_targets(own "${CMAKE_CURRENT_SOURCE_DIR}")
  get_property(deps GLOBAL PROPERTY __biga_dep_exes)
  if(deps)
    list(REMOVE_DUPLICATES deps)
    list(REMOVE_ITEM own ${deps})
  endif()
  set(taken "")
  foreach(target IN LISTS own deps)
    get_target_property(type ${target} TYPE)
    if(NOT type STREQUAL "EXECUTABLE")
      continue()
    endif()
    get_target_property(dir ${target} RUNTIME_OUTPUT_DIRECTORY)
    set(name "")
    string(TOUPPER "${CMAKE_BUILD_TYPE}" config)
    foreach(property RUNTIME_OUTPUT_NAME_${config} OUTPUT_NAME_${config} RUNTIME_OUTPUT_NAME OUTPUT_NAME)
      get_target_property(name ${target} ${property})
      if(name)
        break()
      endif()
    endforeach()
    if(NOT name)
      set(name ${target})
    endif()
    # Lower case: one file on Windows and macOS.
    string(TOLOWER "${dir}/${name}" file)
    if(dir AND file IN_LIST taken AND NOT target IN_LIST own)
      get_target_property(dir ${target} BINARY_DIR)
      set_target_properties(${target} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${dir}")
    else()
      list(APPEND taken "${file}")
    endif()
  endforeach()
endfunction()


function(__biga_targets_summary project)
  set(__biga_deferred ON)
  __biga_unmet_deps(${project})
  __biga_split_dep_exes()
  __biga_cxx_modules(${project})
  __biga_stray_tests(${project})
  __biga_check_asm(${project})
  __biga_link_objects(${project})
  __biga_check_lto(${project})
  __biga_write_target_list(${project})
  __biga_write_tree(${project})
  __biga_write_verified(${project})
  __biga_doc_targets(${project})
  get_property(targets GLOBAL PROPERTY __biga_export_${project})
  set(lines "")
  set(shared 0)
  set(visibility "")
  set(legacy "")
  set(legacy_sites "")
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    if(type STREQUAL "EXECUTABLE")
      continue()
    endif()
    get_target_property(name ${target} EXPORT_NAME)
    if(type STREQUAL "INTERFACE_LIBRARY")
      set(file "header-only")
    else()
      __biga_lib_file(file ${target} ${type})
    endif()
    if(type STREQUAL "MODULE_LIBRARY")
      __biga_module_config_dir(${target})
      __biga_check_module_file(${target} "${file}")
      string(APPEND file " (module)")
    endif()
    __biga_own_subdir(${target} subdir)
    if(subdir)
      __biga_module_config_dir(${target})
      string(APPEND file ", installed in ${CMAKE_INSTALL_BINDIR}/${subdir}/, as its output directory")
    endif()
    get_target_property(legacy_kind ${target} __biga_legacy)
    if(type STREQUAL "SHARED_LIBRARY" AND NOT legacy_kind)
      math(EXPR shared "${shared} + 1")
      # Unset reads NOTFOUND, booleans as 1/ON/TRUE: print words.
      get_property(preset TARGET ${target} PROPERTY CXX_VISIBILITY_PRESET)
      get_property(inlines TARGET ${target} PROPERTY VISIBILITY_INLINES_HIDDEN)
      if(NOT preset)
        set(preset "default")
      endif()
      if(inlines)
        list(APPEND visibility "${preset}, inlines hidden")
      else()
        list(APPEND visibility "${preset}, inlines visible")
      endif()
    endif()
    if(legacy_kind)
      string(APPEND file " (legacy)")
    endif()
    get_target_property(own_prefix ${target} __biga_own_prefix)
    if(own_prefix)
      if(own_prefix STREQUAL ".")
        string(APPEND file ", headers included as <path> (INCLUDE_PREFIX .)")
      else()
        string(APPEND file ", headers included as ${own_prefix}/<path> (INCLUDE_PREFIX)")
      endif()
    endif()
    list(APPEND lines "${project}::${name} -> ${file}")
    get_target_property(dirs ${target} __biga_legacy_includes)
    if(dirs)
      list(APPEND legacy ${name})
      get_target_property(site ${target} __biga_call_site)
      list(APPEND legacy_sites "${name} (${site})")
    endif()
  endforeach()
  if(NOT lines)
    __biga_check_duplicate_archives(${project})
    __biga_legacy_summary(${project})
    return()
  endif()

  biga_log_header("Libraries")
  foreach(line IN LISTS lines)
    biga_log_status("${line}")
  endforeach()
  # MSVC has no visibility: DLLs export only what is marked.
  if(shared GREATER 1 AND NOT MSVC)
    list(REMOVE_DUPLICATES visibility)
    if(visibility STREQUAL "hidden, inlines hidden")
      __biga_log_default("Visibility -> hidden, inline functions too: each shared lib has its own copy of an "
        "inline function's static locals (a singleton defined in a header). Define such a function "
        "in one lib's .cpp, exported (docs/targets.md)")
    else()
      list(JOIN visibility " / " visibility)
      biga_log_status("Visibility -> set by the project: ${visibility}")
    endif()
  endif()
  __biga_check_duplicate_archives(${project})
  if(legacy)
    list(JOIN legacy ", " legacy)
    list(JOIN legacy_sites ", " legacy_sites)
    __biga_log_warning_once(legacy_includes "LEGACY_INCLUDES on ${legacy}"
      "LEGACY_INCLUDES on ${legacy_sites}: targets linking them can include their headers as "
      "\"<lib>/<path>\" and \"<path>\", names other libs can shadow, which installed headers don't "
      "have. Move to \"${project}/<lib>/<path>\" and drop it.")
  endif()
  __biga_legacy_summary(${project})
endfunction()


# Every configure, in full: how much of the project biga doesn't cover yet.
function(__biga_legacy_summary project)
  get_property(dirs GLOBAL PROPERTY __biga_legacy_dirs_${project})
  if(NOT dirs)
    return()
  endif()
  __biga_legacy_order(order ${project})
  list(LENGTH dirs dir_count)
  list(LENGTH order target_count)
  set(dir_word dirs)
  if(dir_count EQUAL 1)
    set(dir_word dir)
  endif()
  set(target_word targets)
  if(target_count EQUAL 1)
    set(target_word target)
  endif()
  biga_log_status("Legacy -> ${dir_count} ${dir_word}, ${target_count} ${target_word} outside biga "
    "(biga migrate-check, biga list for the order to convert them in)")
endfunction()


# DEPS that name no target, with the nearest name: CMake's own error, after this one,
# has none. A warning, as an alias of a package found in a subdirectory is only seen there.
function(__biga_unmet_deps project)
  if(NOT project STREQUAL CMAKE_PROJECT_NAME)
    return()
  endif()
  get_property(optionals GLOBAL PROPERTY __biga_deps_left_out)
  list(REMOVE_DUPLICATES optionals)
  foreach(dep IN LISTS optionals)
    get_property(targets GLOBAL PROPERTY "__biga_deps_left_out_${dep}")
    list(REMOVE_DUPLICATES targets)
    list(JOIN targets ", " targets)
    __biga_left_out(still "${dep}")
    if(still)
      biga_log_status("Without ${dep} (OPTIONAL, not found) -> ${targets}")
    else()
      biga_log_warning("${dep} is OPTIONAL and wasn't found, so DEPS left it out of ${targets}, and a later directory "
        "made it. Make it before them, in cmake/biga/deps.cmake or an earlier add_subdirectory()")
    endif()
  endforeach()
  get_property(unmet GLOBAL PROPERTY __biga_deps_unmet)
  foreach(line IN LISTS unmet)
    string(REGEX MATCH "^([^|]*)\\|([^|]*)\\|(.*)$" line "${line}")
    set(target "${CMAKE_MATCH_1}")
    set(dep "${CMAKE_MATCH_2}")
    set(dir "${CMAKE_MATCH_3}")
    set(there OFF)
    if(TARGET "${dep}")
      set(there ON)
    endif()
    set(at "${dir}")
    while(at AND NOT there)
      get_property(imported DIRECTORY "${at}" PROPERTY IMPORTED_TARGETS)
      if(dep IN_LIST imported)
        set(there ON)
      endif()
      get_property(at DIRECTORY "${at}" PROPERTY PARENT_DIRECTORY)
    endwhile()
    if(there)
      continue()
    endif()
    get_property(names GLOBAL PROPERTY __biga_dep_names)
    get_property(targets GLOBAL PROPERTY __biga_export_${project})
    foreach(other IN LISTS targets)
      get_target_property(type ${other} TYPE)
      if(NOT type STREQUAL "EXECUTABLE" AND NOT other STREQUAL target)
        get_target_property(name ${other} EXPORT_NAME)
        list(APPEND names "${project}::${name}")
      endif()
    endforeach()
    __biga_nearest(near "${dep}" ${names})
    if(near)
      set(hint "Did you mean ${near}?")
    elseif(dep MATCHES "^${project}::")
      set(hint "`biga list` has the project's libraries.")
    else()
      set(hint "Is it in cmake/biga/deps.cmake? `biga add <org>/<repo>` puts it there.")
    endif()
    file(RELATIVE_PATH dir "${CMAKE_SOURCE_DIR}" "${dir}")
    biga_log_warning("${dir}/CMakeLists.txt: DEPS ${dep}: there's no such target. ${hint}")
  endforeach()
endfunction()


# The one of ARGN a few typos away from <name> at most; empty if none.
function(__biga_nearest out name)
  set(${out} "" PARENT_SCOPE)
  string(TOLOWER "${name}" a)
  string(LENGTH "${a}" n)
  math(EXPR best "${n} / 4 + 1")
  foreach(other IN LISTS ARGN)
    string(TOLOWER "${other}" b)
    string(LENGTH "${b}" m)
    math(EXPR apart "${n} - ${m}")
    if(apart GREATER_EQUAL best OR apart LESS_EQUAL -${best})
      continue()
    endif()
    # Levenshtein's distance, a row at a time.
    set(row "")
    foreach(j RANGE ${m})
      list(APPEND row ${j})
    endforeach()
    foreach(i RANGE 1 ${n})
      math(EXPR at "${i} - 1")
      string(SUBSTRING "${a}" ${at} 1 char)
      list(GET row 0 diagonal)
      set(left ${i})
      set(next ${i})
      foreach(j RANGE 1 ${m})
        math(EXPR at "${j} - 1")
        string(SUBSTRING "${b}" ${at} 1 against)
        list(GET row ${j} up)
        set(cost ${diagonal})
        if(NOT char STREQUAL against)
          foreach(option ${up} ${left})
            if(option LESS cost)
              set(cost ${option})
            endif()
          endforeach()
          math(EXPR cost "${cost} + 1")
        endif()
        list(APPEND next ${cost})
        set(diagonal ${up})
        set(left ${cost})
      endforeach()
      set(row ${next})
    endforeach()
    if(left LESS best)
      set(best ${left})
      set(${out} "${other}" PARENT_SCOPE)
    endif()
  endforeach()
endfunction()


# <build>/biga_targets.txt, read by `biga list`: what this configure really
# made, one "<exe|lib|test|manual> <name> [<lib kind>]" per line. Top level only.
function(__biga_write_target_list project)
  if(NOT project STREQUAL CMAKE_PROJECT_NAME)
    return()
  endif()
  get_property(targets GLOBAL PROPERTY __biga_export_${project})
  get_property(tests GLOBAL PROPERTY __biga_tests_${project})
  get_property(no_ctest GLOBAL PROPERTY __biga_tests_no_ctest)
  get_property(manual GLOBAL PROPERTY __biga_tests_manual)
  set(out "")
  foreach(target IN LISTS targets)
    get_target_property(legacy ${target} __biga_legacy)
    if(legacy)
      continue()
    endif()
    get_target_property(type ${target} TYPE)
    if(type STREQUAL "EXECUTABLE")
      string(APPEND out "exe ${target}\n")
    else()
      get_target_property(name ${target} EXPORT_NAME)
      string(REGEX REPLACE "_LIBRARY$" "" type "${type}")
      string(REPLACE "INTERFACE" "HEADER_ONLY" type "${type}")
      string(APPEND out "lib ${name} ${type} ${target}\n")
    endif()
  endforeach()
  foreach(test IN LISTS tests)
    # biga test <name>: not a name ctest knows, so by its program.
    if(test IN_LIST no_ctest)
      string(APPEND out "test ${test} no_ctest\n")
    elseif(test IN_LIST manual)
      string(APPEND out "manual ${test}\n")
    else()
      string(APPEND out "test ${test}\n")
    endif()
  endforeach()
  get_property(programs GLOBAL PROPERTY __biga_programs_${project})
  foreach(program IN LISTS programs)
    get_target_property(kind ${program} __biga_kind)
    string(APPEND out "${kind} ${program}\n")
  endforeach()
  # In conversion order: legacy <name> <kind> <dir>.
  __biga_legacy_order(order ${project})
  foreach(target IN LISTS order)
    get_target_property(kind ${target} __biga_legacy)
    get_target_property(dir ${target} __biga_legacy_dir)
    string(APPEND out "legacy ${target} ${kind} ${dir}\n")
  endforeach()
  file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/biga_targets.txt" CONTENT "${out}")
endfunction()


# Multi-config generators append the config to a plain output dir: a module
# in bin/plugins would land in bin/plugins/Debug, off the exes' bin/Debug.
function(__biga_module_config_dir target)
  get_target_property(type ${target} TYPE)
  set(artifact LIBRARY)
  if(WIN32 AND type STREQUAL "SHARED_LIBRARY")
    set(artifact RUNTIME)
  endif()
  get_target_property(dir ${target} ${artifact}_OUTPUT_DIRECTORY)
  __biga_module_subdir(${target} rel)
  if(__biga_multi_config AND rel AND NOT dir MATCHES "\\$<" AND NOT CMAKE_RUNTIME_OUTPUT_DIRECTORY MATCHES "\\$<")
    set_target_properties(${target} PROPERTIES ${artifact}_OUTPUT_DIRECTORY "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/$<CONFIG>/${rel}")
  endif()
endfunction()


# Modules drop the project prefix, so two projects' modules of one name
# (nested biga projects) would overwrite each other's file.
function(__biga_check_module_file target file)
  get_target_property(dir ${target} LIBRARY_OUTPUT_DIRECTORY)
  set(key "${dir}/${file}")
  get_property(owner GLOBAL PROPERTY "__biga_module_file_${key}")
  if(owner)
    get_target_property(site ${target} __biga_call_site)
    get_target_property(owner_site ${owner} __biga_call_site)
    biga_log_fatal("${target} (${site}) and ${owner} (${owner_site}) both build ${key}: "
      "rename one, or set its OUTPUT_NAME")
  endif()
  set_property(GLOBAL PROPERTY "__biga_module_file_${key}" ${target})
endfunction()


# The file name a compiled lib builds to, from the properties CMake names it
# by (a plugin's PREFIX ""). Per-config names (OUTPUT_NAME_<CONFIG>) aren't
# followed.
function(__biga_lib_file out target type)
  if(type STREQUAL "STATIC_LIBRARY")
    set(vars CMAKE_STATIC_LIBRARY)
    set(artifact ARCHIVE)
  elseif(type STREQUAL "MODULE_LIBRARY")
    # A library artifact on every platform, DLLs included.
    set(vars CMAKE_SHARED_MODULE)
    set(artifact LIBRARY)
  else()
    set(vars CMAKE_SHARED_LIBRARY)
    set(artifact LIBRARY)
    # A DLL is a runtime artifact.
    if(WIN32)
      set(artifact RUNTIME)
    endif()
  endif()
  set(name ${target})
  foreach(prop ${artifact}_OUTPUT_NAME OUTPUT_NAME)
    get_target_property(value ${target} ${prop})
    if(value)
      set(name "${value}")
      break()
    endif()
  endforeach()
  foreach(part PREFIX SUFFIX)
    get_property(is_set TARGET ${target} PROPERTY ${part} SET)
    if(is_set)
      get_target_property(${part} ${target} ${part})
    else()
      set(${part} "${${vars}_${part}}")
    endif()
  endforeach()
  set(postfix "")
  if(CMAKE_BUILD_TYPE AND NOT __biga_multi_config)
    string(TOUPPER "${CMAKE_BUILD_TYPE}" config)
    get_property(postfix TARGET ${target} PROPERTY ${config}_POSTFIX)
  endif()
  set(${out} "${PREFIX}${name}${postfix}${SUFFIX}" PARENT_SCOPE)
endfunction()


# For `biga run`. Multi-config: the config `cmake --build` builds by default.
function(__biga_write_exe_path name)
  set(condition 1)
  if(__biga_multi_config)
    set(default "${CMAKE_DEFAULT_BUILD_TYPE}")
    if(NOT default)
      list(GET CMAKE_CONFIGURATION_TYPES 0 default)
    endif()
    set(condition "$<CONFIG:${default}>")
  endif()
  file(GENERATE OUTPUT "${CMAKE_BINARY_DIR}/exe/${name}" CONTENT "$<TARGET_FILE:${name}>" CONDITION ${condition})
endfunction()


# A SHARED lib's version, the project's or biga_make_lib(VERSION)'s: libx.so ->
# libx.so.1 -> libx.so.1.2.3 (libx.1.dylib; a DLL's name stays). What links it
# asks for libx.so.1, so an incompatible release installs beside it and is
# never loaded in its place. In 0.x a minor may break: libx.so.0.2. None with
# VERSION OFF, or without either version.
function(__biga_set_soversion target version)
  if(version STREQUAL "")
    set(version "${PROJECT_VERSION}")
  endif()
  if(NOT version MATCHES "^([0-9]+)(\\.([0-9]+))?")
    return()
  endif()
  set(soversion "${CMAKE_MATCH_1}")
  if(soversion EQUAL 0 AND CMAKE_MATCH_2)
    string(APPEND soversion "${CMAKE_MATCH_2}")
  endif()
  set_target_properties(${target} PROPERTIES VERSION "${version}" SOVERSION "${soversion}")
endfunction()


# A symbol a SHARED lib uses that nothing it links exports (hidden in another
# lib, a missing DEPS entry) fails its link, naming the symbol, instead of the
# first program that loads it. ELF only: ld64 and link.exe fail by default.
# Sanitizers and coverage leave their runtimes to the exe: off with them.
function(__biga_no_undefined target)
  if(WIN32 OR APPLE OR BIGA_ENABLE_COVERAGE)
    return()
  endif()
  foreach(check ASAN UBSAN TSAN MSAN LSAN)
    if(BIGA_ENABLE_${check})
      return()
    endif()
  endforeach()
  target_link_options(${target} PRIVATE "LINKER:--no-undefined")
endfunction()


# Static deps' symbols (fmt) stay private to the shared lib, so they can't
# clash with a consumer's copies. MSVC DLLs export only dllexport'd ones.
# ELF: one flag, right away. ld64 has no --exclude-libs: one option per
# archive, deferred to the end of configure so links added after biga_make_lib
# count (EVAL: DEFER would expand ${target} only when the call runs).
function(__biga_hide_static_deps target)
  if(MSVC)
    return()
  endif()
  if(NOT APPLE)
    target_link_options(${target} PRIVATE "LINKER:--exclude-libs,ALL")
    return()
  endif()
  cmake_language(EVAL CODE
    "cmake_language(DEFER DIRECTORY [[${CMAKE_SOURCE_DIR}]] CALL __biga_load_hidden [[${target}]])")
endfunction()


# ld64 resolves from an archive's first copy, and these options precede the
# link libraries.
function(__biga_load_hidden target)
  set(__biga_deferred ON)
  __biga_link_closure(linked "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" INSTALL_INTERFACE ${target})
  foreach(dep IN LISTS linked)
    get_target_property(type ${dep} TYPE)
    get_target_property(imported ${dep} IMPORTED)
    if(type STREQUAL "STATIC_LIBRARY" AND NOT imported)
      target_link_options(${target} PRIVATE "LINKER:-load_hidden,$<TARGET_FILE:${dep}>")
    endif()
  endforeach()
endfunction()


# Static archives copied into several shared libs of the build's biga projects:
# each lib gets its own copy of their globals (registries, singletons), as
# each hides them (__biga_hide_static_deps). Not walked past a shared lib, which
# holds its own copies. DUPLICATE_OK ones (__biga_duplicate_ok_targets) aren't
# listed, whoever links them; what they link is still walked. Run by the
# outermost biga project, whose summary comes last (nested ones share its deps).
function(__biga_check_duplicate_archives project)
  get_property(projects GLOBAL PROPERTY __biga_projects)
  list(GET projects 0 outermost)
  if(NOT project STREQUAL outermost)
    return()
  endif()
  set(targets "")
  foreach(each IN LISTS projects)
    get_property(each_targets GLOBAL PROPERTY __biga_export_${each})
    list(APPEND targets ${each_targets})
  endforeach()
  list(REMOVE_DUPLICATES targets)
  set(roots "")
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    if(type MATCHES "^(SHARED|MODULE)_LIBRARY$")
      list(APPEND roots ${target})
    endif()
  endforeach()
  list(LENGTH roots count)
  if(count LESS 2)
    return()
  endif()
  __biga_duplicate_ok_targets(fine)
  set(archives "")
  foreach(root IN LISTS roots)
    __biga_static_archives_in(found ${root})
    list(REMOVE_ITEM found ${fine})
    foreach(archive IN LISTS found)
      if(NOT archive IN_LIST archives)
        list(APPEND archives ${archive})
      endif()
      list(APPEND __in_${archive} ${root})
    endforeach()
  endforeach()
  set(lines "")
  set(full "")
  set(cut OFF)
  foreach(archive IN LISTS archives)
    list(LENGTH __in_${archive} count)
    if(count LESS 2)
      continue()
    endif()
    __biga_target_label(label ${archive})
    set(libs "")
    foreach(lib IN LISTS __in_${archive})
      __biga_target_label(lib_label ${lib})
      list(APPEND libs ${lib_label})
    endforeach()
    list(JOIN libs ", " all)
    string(APPEND full "\n  ${label} (in ${all})")
    if(count GREATER 4)
      list(SUBLIST libs 0 3 libs)
      math(EXPR more "${count} - 3")
      list(JOIN libs ", " libs)
      string(APPEND libs " and ${more} more")
      set(cut ON)
    else()
      set(libs "${all}")
    endif()
    list(APPEND lines "${label} (in ${libs})")
  endforeach()
  if(NOT lines)
    return()
  endif()
  # A line each, and not all of a long list: that is for the verbose log.
  list(LENGTH lines total)
  if(total GREATER 10)
    list(SUBLIST lines 0 10 lines)
    math(EXPR more "${total} - 10")
    list(APPEND lines "and ${more} more")
    set(cut ON)
  endif()
  if(cut)
    list(APPEND lines "all of them: configure with --log-level=VERBOSE")
    message(VERBOSE "Static libs copied into several shared libs:${full}")
  endif()
  list(JOIN lines "\n  " lines)
  __biga_log_warning_once(duplicate_archives "${total} static libs copied into several shared libs"
    "Static libs copied into several shared libs, each with its own copy of their globals "
    "(registries, singletons, a logger's sinks):\n  ${lines}\nOne copy for all: make it SHARED "
    "(a dep: OPTIONS BUILD_SHARED_LIBS=ON, an own lib: biga_make_lib(<name> SHARED)). If each can have its own: "
    "DUPLICATE_OK on its biga_import_dependency or biga_make_lib (docs/targets.md).")
endfunction()

# The targets DUPLICATE_OK is for: an own lib, only itself; a dep, the target it
# names and those of its own repo that this one links (libwolv::libwolv is only
# links), not the rest of the repo: absl::strings says nothing of absl::flags.
function(__biga_duplicate_ok_targets out)
  set(fine "")
  get_property(projects GLOBAL PROPERTY __biga_projects)
  foreach(project IN LISTS projects)
    get_property(targets GLOBAL PROPERTY __biga_export_${project})
    foreach(target IN LISTS targets)
      get_target_property(ok ${target} __biga_duplicate_ok)
      if(ok)
        list(APPEND fine ${target})
      endif()
    endforeach()
  endforeach()
  get_property(names GLOBAL PROPERTY __biga_dep_names)
  list(REMOVE_DUPLICATES names)
  foreach(name IN LISTS names)
    __biga_dep_wrapper(wrapper ${name})
    set(ok OFF)
    if(TARGET ${wrapper})
      get_target_property(ok ${wrapper} __biga_duplicate_ok)
    endif()
    if(NOT ok)
      continue()
    endif()
    get_target_property(real ${wrapper} __biga_dep_target)
    set(stored "")
    if(TARGET "${real}")
      get_target_property(aliased ${real} ALIASED_TARGET)
      if(aliased)
        set(real ${aliased})
      endif()
      get_target_property(stored ${real} __biga_store_id)
    endif()
    get_target_property(src ${wrapper} __biga_dep_source)
    if(src)
      file(REAL_PATH "${src}" src)
    endif()
    __biga_link_closure(linked INTERFACE_LINK_LIBRARIES INSTALL_INTERFACE ${wrapper})
    foreach(target IN LISTS linked)
      set(same OFF)
      if(target STREQUAL "${real}")
        set(same ON)
      elseif(stored) # from the deps cache
        get_target_property(id ${target} __biga_store_id)
        if(id STREQUAL stored)
          set(same ON)
        endif()
      elseif(src)
        get_target_property(dir ${target} SOURCE_DIR)
        file(REAL_PATH "${dir}" dir)
        cmake_path(IS_PREFIX src "${dir}" same)
      endif()
      if(same)
        list(APPEND fine ${target})
      endif()
    endforeach()
  endforeach()
  set(${out} ${fine} PARENT_SCOPE)
endfunction()

# STATIC_LIBRARY targets linked into `root` (a shared lib or exe): its links,
# then theirs, not past a shared lib.
function(__biga_static_archives_in out root)
  set(found "")
  set(seen "")
  get_target_property(value ${root} LINK_LIBRARIES)
  set(queue "")
  if(value)
    string(REGEX REPLACE "\\$<INSTALL_INTERFACE:[^>]*>" "" value "${value}")
    string(REGEX MATCHALL "[A-Za-z0-9_.+-]+(::[A-Za-z0-9_.+-]+)*" queue "${value}")
  endif()
  while(queue)
    list(POP_FRONT queue item)
    if(NOT TARGET ${item})
      continue()
    endif()
    get_target_property(aliased ${item} ALIASED_TARGET)
    if(aliased)
      set(item ${aliased})
    endif()
    if(item IN_LIST seen)
      continue()
    endif()
    list(APPEND seen ${item})
    get_target_property(type ${item} TYPE)
    if(type MATCHES "^(SHARED|MODULE)_LIBRARY$" OR type STREQUAL "EXECUTABLE")
      continue()
    endif()
    if(type MATCHES "^(STATIC|OBJECT)_LIBRARY$")
      list(APPEND found ${item})
    endif()
    get_target_property(value ${item} INTERFACE_LINK_LIBRARIES)
    if(value)
      string(REGEX REPLACE "\\$<INSTALL_INTERFACE:[^>]*>" "" value "${value}")
      string(REGEX MATCHALL "[A-Za-z0-9_.+-]+(::[A-Za-z0-9_.+-]+)*" words "${value}")
      list(APPEND queue ${words})
    endif()
  endwhile()
  set(${out} ${found} PARENT_SCOPE)
endfunction()

# How a target is named to the user: an own lib's <project>::<name>, an
# imported dep's ns::target, else its target name.
function(__biga_target_label out target)
  get_target_property(label ${target} __biga_label)
  if(NOT label)
    get_property(wrapper GLOBAL PROPERTY __biga_dep_of_${target})
    if(wrapper)
      get_target_property(label ${wrapper} __biga_dep_name)
    else()
      set(label ${target})
    endif()
  endif()
  set(${out} "${label}" PARENT_SCOPE)
endfunction()


# Targets reachable from ARGN through `props`; imported ones, but cached deps', not walked.
# Genexes: `$<skip:...>` (BUILD_ or INSTALL_INTERFACE) is dropped, then any
# word naming a target counts ($<LINK_ONLY:x>, both $<CONFIG> branches).
function(__biga_link_closure out props skip)
  # $<LINK_ONLY:$<COMPILE_ONLY:x>> (a STATIC lib's PRIVATE_DEPS): nobody gets x.
  set(nothing "\\$<LINK_ONLY:\\$<COMPILE_ONLY:[^>]*>>")
  set(found "")
  set(queue ${ARGN})
  while(queue)
    list(POP_FRONT queue item)
    if(NOT TARGET ${item})
      continue()
    endif()
    get_target_property(aliased ${item} ALIASED_TARGET)
    if(aliased)
      set(item ${aliased})
    endif()
    if(item IN_LIST found)
      continue()
    endif()
    list(APPEND found ${item})
    get_target_property(imported ${item} IMPORTED)
    get_target_property(stored ${item} __biga_store_id) # a cached dep's
    if(imported AND NOT stored)
      continue()
    endif()
    set(all_props ${props})
    if(stored)
      # What a shared one links and its users don't: its runtime files.
      get_target_property(configs ${item} IMPORTED_CONFIGURATIONS)
      if(configs AND "LINK_LIBRARIES" IN_LIST props)
        list(TRANSFORM configs PREPEND IMPORTED_LINK_DEPENDENT_LIBRARIES_)
        list(APPEND all_props ${configs})
      endif()
    endif()
    foreach(prop IN LISTS all_props)
      get_target_property(value ${item} ${prop})
      if(value)
        string(REGEX REPLACE "${nothing}" "" value "${value}")
        string(REGEX REPLACE "\\$<${skip}:[^>]*>" "" value "${value}")
        string(REGEX MATCHALL "[A-Za-z0-9_.+-]+(::[A-Za-z0-9_.+-]+)*" words "${value}")
        list(APPEND queue ${words})
      endif()
    endforeach()
  endwhile()
  set(${out} ${found} PARENT_SCOPE)
endfunction()


# How `from` reaches `to` in its closure, for a message: "a -> b -> c".
function(__biga_link_path out from to props skip)
  set(path ${from})
  while(NOT from STREQUAL to)
    set(next "")
    foreach(prop IN LISTS props)
      get_target_property(value ${from} ${prop})
      string(REGEX REPLACE "\\$<(${skip}|LINK_ONLY:\\$<COMPILE_ONLY):[^>]*>" "" value "${value}")
      string(REGEX MATCHALL "[A-Za-z0-9_.+-]+(::[A-Za-z0-9_.+-]+)*" words "${value}")
      foreach(word IN LISTS words)
        if(next OR NOT TARGET ${word})
          continue()
        endif()
        get_target_property(aliased ${word} ALIASED_TARGET)
        if(aliased)
          set(word ${aliased})
        endif()
        __biga_link_closure(closure "${props}" "${skip}" ${word})
        if(to IN_LIST closure AND NOT word IN_LIST path)
          set(next ${word})
        endif()
      endforeach()
    endforeach()
    if(NOT next)
      set(next ${to}) # only through a loop
    endif()
    list(APPEND path ${next})
    set(from ${next})
  endwhile()
  list(JOIN path " -> " path)
  set(${out} "${path}" PARENT_SCOPE)
endfunction()
