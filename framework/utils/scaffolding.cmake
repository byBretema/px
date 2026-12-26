# Targets: one per directory, its whole tree globbed.
#
#   px_make_exe(<name> [DEPS ...] [EXCLUDE ...] [LTO ON|OFF] [PCH <headers>] [NO_INSTALL] [GUI])
#   px_make_lib(<name> SHARED|STATIC|HEADER_ONLY|MODULE [DEPS ...] [PRIVATE_DEPS ...] [EXCLUDE ...]
#               [LTO ON|OFF] [PCH <headers>] [NO_INSTALL | INSTALL] [VERSION <x.y.z>|OFF]
#               [LEGACY_INCLUDES [<subdirs>... | **]] [DUPLICATE_OK])
#   px_make_test(<name> [DEPS ...] [INTERNALS_OF <libs>] [EXCLUDE ...] [LTO ON|OFF] [PCH <headers>])
#   px_make_tests([DEPS ...] [EXCLUDE ...] [LTO ON|OFF] [PCH <headers>])
#
# DEPS: used by public headers (libs) or at all (exes); PRIVATE_DEPS: by lib
# sources only, and left out of a SHARED lib's installed package. A dep
# prefixed windows:, linux:, macos: or unix: (not Windows) links on that OS
# only (windows:winmm); $<COMPILE_ONLY:ns::t> and $<LINK_ONLY:ns::t> keep
# px's wrapper of an imported dep (its INCLUDE_DIR, DEFINES). EXCLUDE:
# globs relative to the target dir (win32/*.cpp, *_mac.cpp) left out of it,
# headers too; a dir leaves out its whole tree. LTO: this target's own, over
# its kind's default (on, but off for STATIC libs, whose LTO archive links
# only with the same compiler; installed ones can't have it); PX_USE_LTO is
# the whole project's switch, and wins. NO_INSTALL: left out of
# px_setup_export's install rules (internal tools); a lib only NO_INSTALL
# targets link (tests aside) is left out too, unless INSTALL. Every target includes
# PX_GENERATED_DIR (<project build>/px_generated), for configure_file outputs.
# VERSION (SHARED): its file's version and soname, the project's by default;
# OFF: none (libx.so only).
# DUPLICATE_OK (STATIC): a copy in each shared lib linking it is fine, no
# end-of-configure warning about it (__px_check_duplicate_archives).
# MODULE: a plugin, loaded at run time (dlopen, QPluginLoader), never linked:
# its file is <name> (no project prefix: loaders find it by name), built in
# the exes' dir and installed to bin/ (a subdir of it, set as its
# LIBRARY_OUTPUT_DIRECTORY, kept), never exported; on macOS also into each GUI
# exe's bundle, Contents/PlugIns/<that subdir>. DEPS only; export.hpp marks
# the symbols its loader looks up.
# PCH (compiled targets): headers precompiled for its sources (relative to
# its dir, or <system> ones), PRIVATE; only with PX_USE_PCH (off: sources
# must build without them) and never under clang-tidy.
# PX_TARGET, set in the caller's scope: the real target name, for target_*
# calls (prefixed when nested, so a plain name breaks as a subproject).
# px_make_tests (tests/CMakeLists.txt, as Cargo's tests/): each source file
# directly in the dir is a test of its own, test_<stem> (a stem starting with
# test_ kept), all linking DEPS. common/ (without a CMakeLists.txt) is shared:
# its sources compiled once and linked by each, its headers included as
# "common/<path>"; <project>::tests_common, for the DEPS of px_make_test
# dirs. Subdirs with a CMakeLists.txt stay px_make_test dirs.
# INTERNALS_OF (px_make_test; the project's SHARED libs, not also in DEPS):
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

include_guard(DIRECTORY)
include(${CMAKE_CURRENT_LIST_DIR}/logger.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/sources.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/export.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/legacy.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/cxx_modules.cmake)


# Target names are global: prefixed when nested, and always for libs. The
# <project>::<name> alias names either kind anywhere a target is taken
# (custom command COMMAND/DEPENDS, generator expressions), nested too; a lib's
# is also its installed name.
function(px_make_exe name)
  set(target ${name})
  if(NOT PROJECT_IS_TOP_LEVEL)
    set(target ${PROJECT_NAME}_${name})
  endif()
  __px_make_target(${target} EXE ${ARGN})
  add_executable(${PROJECT_NAME}::${name} ALIAS ${target})
  __px_coverage_reported(${target})
  __px_register_export(${target})
  set(PX_TARGET ${target} PARENT_SCOPE)
endfunction()


function(px_make_lib name kind)
  if(NOT kind MATCHES "^(SHARED|STATIC|HEADER_ONLY|MODULE)$")
    px_log_fatal("px_make_lib(${name}): type must be SHARED, STATIC, HEADER_ONLY or MODULE, got '${kind}'")
  endif()
  set(target ${PROJECT_NAME}_${name})
  # DUPLICATE_OK: a STATIC lib whose copy in each shared lib is fine.
  set(duplicate_ok OFF)
  if("DUPLICATE_OK" IN_LIST ARGN)
    if(NOT kind STREQUAL "STATIC")
      px_log_fatal("px_make_lib(${name}): DUPLICATE_OK is for STATIC libs (a ${kind} lib isn't copied into others)")
    endif()
    list(REMOVE_ITEM ARGN DUPLICATE_OK)
    set(duplicate_ok ON)
  endif()
  # VERSION: a SHARED lib's own, in place of the project's.
  set(version "")
  list(FIND ARGN VERSION at)
  if(NOT at EQUAL -1)
    if(NOT kind STREQUAL "SHARED")
      px_log_fatal("px_make_lib(${name}): VERSION is for SHARED libs (a ${kind} lib's file has none)")
    endif()
    list(REMOVE_AT ARGN ${at})
    list(LENGTH ARGN count)
    if(at LESS count)
      list(GET ARGN ${at} version)
      list(REMOVE_AT ARGN ${at})
    endif()
    if(NOT version MATCHES "^(OFF|[0-9]+(\\.[0-9]+(\\.[0-9]+)?)?)$")
      px_log_fatal("px_make_lib(${name}): VERSION <x[.y[.z]]> or VERSION OFF, got '${version}'")
    endif()
  endif()
  __px_make_target(${target} ${kind} ${ARGN})
  set_target_properties(${target} PROPERTIES __px_label "${PROJECT_NAME}::${name}" __px_duplicate_ok ${duplicate_ok})
  __px_coverage_reported(${target})
  # Linking the alias of a MODULE fails with CMake's own clear error.
  add_library(${PROJECT_NAME}::${name} ALIAS ${target})
  set_target_properties(${target} PROPERTIES EXPORT_NAME ${name})
  if(kind STREQUAL "SHARED")
    __px_set_soversion(${target} "${version}")
  endif()
  if(kind STREQUAL "MODULE")
    __px_module(${target} ${name})
  else()
    __px_lib_headers(${target} ${name} ${kind})
  endif()
  __px_register_export(${target})
  set(PX_TARGET ${target} PARENT_SCOPE)
endfunction()


function(px_make_test name)
  if("NO_INSTALL" IN_LIST ARGN OR "INSTALL" IN_LIST ARGN)
    px_log_fatal("px_make_test(${name}): tests are never installed (no NO_INSTALL or INSTALL)")
  endif()
  cmake_parse_arguments(ARG "" "" "INTERNALS_OF" ${ARGN})
  # INTERNALS_OF ends at the next keyword, which only __px_make_target knows.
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
    px_log_fatal("px_make_test(${name}): INTERNALS_OF needs libs (${PROJECT_NAME}::<lib>)")
  endif()
  __px_make_target(${name} EXE ${ARG_UNPARSED_ARGUMENTS} ${ARG_INTERNALS_OF})
  if(internals)
    foreach(lib IN LISTS internals)
      __px_link_internals(${name} ${lib})
    endforeach()
    # At the end: tests_common, or links added later, can bring the lib too.
    cmake_language(EVAL CODE
      "cmake_language(DEFER DIRECTORY [[${PROJECT_SOURCE_DIR}]] CALL __px_check_internals [[${name}]] [[${internals}]])")
  endif()
  add_test(NAME ${name} COMMAND ${name})
  set_property(GLOBAL APPEND PROPERTY __px_tests_${PROJECT_NAME} ${name})
  set(PX_TARGET ${name} PARENT_SCOPE)
endfunction()


function(px_make_tests)
  cmake_parse_arguments(ARG "" "LTO" "DEPS;EXCLUDE;PCH" ${ARGN})
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    px_log_fatal("px_make_tests: unknown arguments '${ARG_UNPARSED_ARGUMENTS}' (DEPS, EXCLUDE, LTO, PCH)")
  endif()
  set(options "")
  if(DEFINED ARG_LTO OR "LTO" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    set(options LTO "${ARG_LTO}")
  endif()

  # One glob each (top level, common/), filtered, as in __px_make_target.
  file(GLOB top LIST_DIRECTORIES false CONFIGURE_DEPENDS "${dir}/*")
  __px_filter_exts(tests INCLUDE "${__px_source_exts}" ${top})
  set(common_files "")
  if(IS_DIRECTORY "${dir}/common" AND NOT EXISTS "${dir}/common/CMakeLists.txt")
    file(GLOB_RECURSE common_files CONFIGURE_DEPENDS "${dir}/common/*")
    __px_filter_exts(common_files INCLUDE "${__px_source_exts};${__px_header_exts};${__px_module_exts}" ${common_files})
  endif()
  # Module units are imported, not one test each: common/ holds them.
  __px_filter_exts(stray INCLUDE "${__px_module_exts}" ${top})
  if(stray)
    list(JOIN stray ", " stray)
    px_log_fatal("px_make_tests: C++20 module units go in ${dir}/common/ (a lib each test links), got ${stray}")
  endif()
  # Top-level headers go with each test (or common): AUTOMOC scans sources only.
  __px_filter_exts(headers INCLUDE "${__px_header_exts}" ${top})
  foreach(glob IN LISTS ARG_EXCLUDE)
    set(pattern "${dir}/${glob}")
    if(IS_DIRECTORY "${pattern}")
      string(APPEND pattern "/*")
    endif()
    file(GLOB_RECURSE excluded "${pattern}")
    if(NOT excluded)
      px_log_warning("${dir}: EXCLUDE ${glob} matches no file")
      continue()
    endif()
    foreach(var tests common_files headers)
      if(${var})
        list(REMOVE_ITEM ${var} ${excluded})
      endif()
    endforeach()
  endforeach()

  set(common "")
  # Another dir's px_make_tests has the name: one of its own.
  set(common_name ${PROJECT_NAME}_tests_common)
  if(TARGET ${common_name})
    file(RELATIVE_PATH rel "${PROJECT_SOURCE_DIR}" "${dir}")
    string(MAKE_C_IDENTIFIER "${rel}" rel)
    string(APPEND common_name _${rel})
  endif()
  __px_filter_exts(common_sources INCLUDE "${__px_source_exts};${__px_module_exts}" ${common_files})
  if(common_sources)
    set(common ${common_name})
    __px_make_target(${common} STATIC DEPS ${ARG_DEPS} ${options} PCH ${ARG_PCH}
      __SOURCES ${common_files} ${headers})
    set(headers "")
  else()
    list(APPEND headers ${common_files})
    if(common_files)
      set(common ${common_name})
      add_library(${common} INTERFACE)
      __px_link_deps(${common} INTERFACE ${ARG_DEPS})
    endif()
  endif()
  if(common)
    if(NOT TARGET ${PROJECT_NAME}::tests_common)
      add_library(${PROJECT_NAME}::tests_common ALIAS ${common})
    endif()
    __px_filter_exts(common_headers INCLUDE "${__px_header_exts}" ${common_files})
    __px_tests_common_headers(${common} ${common_headers})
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
    __px_make_target(${name} EXE DEPS ${ARG_DEPS} ${common} ${options} PCH ${pch} __SOURCES ${file} ${headers})
    add_test(NAME ${name} COMMAND ${name})
    set_property(GLOBAL APPEND PROPERTY __px_tests_${PROJECT_NAME} ${name})
    list(APPEND names ${name})
    # One PCH for all: the first test's, reused (same flags, same deps).
    if(pch AND PX_USE_PCH AND NOT PX_USE_CLANG_TIDY)
      set(first ${name})
      set(pch "")
    elseif(first)
      target_precompile_headers(${name} REUSE_FROM ${first})
    endif()
  endforeach()
  if(names)
    list(JOIN names ", " names)
    px_log_status("One-file tests -> ${names}")
  endif()
endfunction()


# Macro: enable_testing() must run in the caller's scope.
macro(px_setup_testing)
  px_log_header("Testing enabled")
  enable_testing()
  if(PX_ENABLE_COVERAGE)
    cmake_language(DEFER CALL __px_coverage_target)
  endif()
endmacro()


#-------------------------------------------------------------------------------
# Internals
#-------------------------------------------------------------------------------

# "common/<path>" for targets linking tests_common: stubs, as a lib's, since
# tests/ on their include path would reach every other test's files.
function(__px_tests_common_headers target)
  set(root "${CMAKE_CURRENT_BINARY_DIR}/px_include")
  set(outputs "")
  foreach(header IN LISTS ARGN)
    file(RELATIVE_PATH rel "${CMAKE_CURRENT_SOURCE_DIR}" "${header}")
    list(APPEND outputs "${root}/${rel}")
    __px_write_include("${root}/${rel}" "${header}")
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


# px_make_test(INTERNALS_OF): the lib's objects, what it links, its headers;
# its API macro emptied (a DLL's functions would be imported ones). Its private
# definitions and include dirs too: its internal headers may depend on them (a
# member under #ifdef gives the test another layout).
function(__px_link_internals test lib)
  set(call "px_make_test(${test}): INTERNALS_OF ${lib}")
  set(target "")
  if(TARGET ${lib})
    get_target_property(target ${lib} ALIASED_TARGET)
  endif()
  if(target)
    get_target_property(export_header ${target} __px_export_header)
    get_target_property(type ${target} TYPE)
  endif()
  if(NOT target OR NOT export_header)
    px_log_fatal("${call}: not a compiled lib made by px_make_lib before this call (<project>::<lib>)")
  endif()
  if(NOT type STREQUAL "SHARED_LIBRARY")
    px_log_fatal("${call}: for SHARED libs (a STATIC lib's code is all reachable: list it in DEPS)")
  endif()
  target_link_libraries(${test} PRIVATE "$<COMPILE_ONLY:${target}>" "$<TARGET_OBJECTS:${target}>"
    "$<TARGET_PROPERTY:${target},LINK_LIBRARIES>")
  string(MAKE_C_IDENTIFIER "${target}" id)
  string(TOUPPER "${id}" id)
  target_compile_definitions(${test} PRIVATE ${id}_STATIC_DEFINE "$<TARGET_PROPERTY:${target},COMPILE_DEFINITIONS>")
  target_include_directories(${test} PRIVATE "$<TARGET_PROPERTY:${target},INCLUDE_DIRECTORIES>")
endfunction()


# The lib linked as well (by the test, its DEPS, another INTERNALS_OF lib):
# a second copy of its statics.
function(__px_check_internals test libs)
  # The generator expressions __px_link_internals added name the libs, but
  # link none of them.
  set(skip "(INSTALL_INTERFACE|COMPILE_ONLY|TARGET_OBJECTS|TARGET_PROPERTY)")
  __px_link_closure(linked "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" ${skip} ${test})
  foreach(lib IN LISTS libs)
    get_target_property(target ${lib} ALIASED_TARGET)
    __px_link_closure(by_lib "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" ${skip} ${target})
    list(REMOVE_ITEM by_lib ${target})
    list(APPEND linked ${by_lib})
  endforeach()
  foreach(lib IN LISTS libs)
    get_target_property(target ${lib} ALIASED_TARGET)
    if(target IN_LIST linked)
      px_log_fatal("px_make_test(${test}): INTERNALS_OF ${lib}: the test links ${lib} too, itself or through "
        "its DEPS or another INTERNALS_OF lib: two copies of its statics")
    endif()
  endforeach()
endfunction()


function(__px_make_target target kind)
  # __SOURCES (px_make_tests): these files, not the dir's tree.
  cmake_parse_arguments(ARG "NO_INSTALL;INSTALL;GUI" "LTO" "DEPS;PRIVATE_DEPS;EXCLUDE;LEGACY_INCLUDES;PCH;__SOURCES" ${ARGN})
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    px_log_fatal("${dir}: unknown arguments '${ARG_UNPARSED_ARGUMENTS}' (DEPS, PRIVATE_DEPS, EXCLUDE, LTO, PCH, NO_INSTALL, INSTALL, GUI, LEGACY_INCLUDES)")
  endif()
  if(ARG_INSTALL AND kind STREQUAL "EXE")
    px_log_fatal("${dir}: INSTALL is for libs (an exe is installed unless NO_INSTALL)")
  endif()
  if(ARG_INSTALL AND ARG_NO_INSTALL)
    px_log_fatal("${dir}: INSTALL or NO_INSTALL, not both")
  endif()
  if(DEFINED ARG_LTO OR "LTO" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    if(NOT ARG_LTO MATCHES "^(ON|OFF)$")
      px_log_fatal("${dir}: LTO ON or LTO OFF, got '${ARG_LTO}'")
    endif()
    if(kind STREQUAL "HEADER_ONLY")
      px_log_fatal("${dir}: LTO is for compiled targets (a header-only lib compiles nothing)")
    endif()
  endif()
  if((ARG_PCH OR "PCH" IN_LIST ARG_KEYWORDS_MISSING_VALUES) AND kind STREQUAL "HEADER_ONLY")
    px_log_fatal("${dir}: PCH is for compiled targets (a header-only lib compiles nothing)")
  endif()
  if(ARG_GUI AND NOT kind STREQUAL "EXE")
    px_log_fatal("${dir}: GUI is for exes")
  endif()
  if(kind STREQUAL "MODULE" AND (ARG_PRIVATE_DEPS OR ARG_LEGACY_INCLUDES OR "LEGACY_INCLUDES" IN_LIST ARG_KEYWORDS_MISSING_VALUES))
    px_log_fatal("${dir}: a MODULE has no consumers: DEPS only (no PRIVATE_DEPS, LEGACY_INCLUDES)")
  endif()
  set(legacy "")
  if(ARG_LEGACY_INCLUDES OR "LEGACY_INCLUDES" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    if(kind STREQUAL "EXE")
      px_log_fatal("${dir}: LEGACY_INCLUDES is for libs (an exe's own dir is already included)")
    endif()
    set(legacy . ${ARG_LEGACY_INCLUDES})
  endif()

  if(DEFINED ARG___SOURCES)
    __px_filter_exts(sources INCLUDE "${__px_source_exts}" ${ARG___SOURCES})
    __px_filter_exts(modules INCLUDE "${__px_module_exts}" ${ARG___SOURCES})
    __px_filter_exts(headers EXCLUDE "${__px_source_exts};${__px_module_exts}" ${ARG___SOURCES})
    set(nested "")
    set(ARG_EXCLUDE "")
  else()
    # One glob of the whole tree, filtered: a build re-checks one pattern
    # (any file added or removed in the dir reconfigures, compiling nothing).
    file(GLOB_RECURSE all CONFIGURE_DEPENDS "${dir}/*")
    __px_filter_exts(sources INCLUDE "${__px_source_exts}" ${all})
    __px_filter_exts(headers INCLUDE "${__px_header_exts}" ${all})
    __px_filter_exts(modules INCLUDE "${__px_module_exts}" ${all})
    set(nested ${all})
    list(FILTER nested INCLUDE REGEX "/CMakeLists\\.txt$")
    list(REMOVE_ITEM nested "${dir}/CMakeLists.txt")
    # Icon, version info: Windows binaries only, ignored elsewhere.
    if(WIN32 AND kind MATCHES "^(EXE|SHARED|MODULE)$")
      __px_filter_exts(rc INCLUDE rc ${all})
      list(APPEND sources ${rc})
    endif()
  endif()
  # A bundle's icon: macOS only, as .rc files on Windows.
  set(icons "")
  if(APPLE AND ARG_GUI)
    __px_filter_exts(icons INCLUDE icns ${all})
  endif()
  foreach(glob IN LISTS ARG_EXCLUDE)
    set(pattern "${dir}/${glob}")
    if(IS_DIRECTORY "${pattern}")
      string(APPEND pattern "/*")
    endif()
    file(GLOB_RECURSE excluded "${pattern}")
    if(NOT excluded)
      px_log_warning("${dir}: EXCLUDE ${glob} matches no file")
      continue()
    endif()
    list(REMOVE_ITEM icons ${excluded})
    list(REMOVE_ITEM sources ${excluded})
    list(REMOVE_ITEM headers ${excluded})
    list(REMOVE_ITEM modules ${excluded})
    list(REMOVE_ITEM nested ${excluded})
  endforeach()
  if(nested)
    px_log_fatal("one target per directory: move nested target(s) out of ${dir}, or EXCLUDE their dirs: ${nested}")
  endif()
  if(modules)
    __px_check_cxx_modules("${dir}" ${kind} "${modules}")
  endif()

  # Headers are sources too: AUTOMOC scans only sources, IDEs list them.
  if(kind STREQUAL "EXE")
    set(scope PRIVATE)
    add_executable(${target} ${sources} ${headers})
    target_include_directories(${target} PRIVATE "$<BUILD_INTERFACE:${dir}>")
    if(ARG_GUI)
      # px run finds a bundle's binary: <build>/exe/<name> is its TARGET_FILE.
      set_target_properties(${target} PROPERTIES WIN32_EXECUTABLE ON MACOSX_BUNDLE ON)
      if(APPLE)
        __px_bundle_info(${target} "${icons}")
      endif()
      # The GUI subsystem's default entry calls WinMain.
      if(MSVC)
        target_link_options(${target} PRIVATE /ENTRY:mainCRTStartup)
      endif()
    endif()
    __px_write_exe_path(${target})
  elseif(kind STREQUAL "HEADER_ONLY")
    if(sources OR ARG_PRIVATE_DEPS)
      px_log_fatal("header-only lib in ${dir}: no sources or PRIVATE_DEPS allowed, got ${sources} ${ARG_PRIVATE_DEPS}")
    endif()
    set(scope INTERFACE)
    add_library(${target} INTERFACE ${headers})
    __px_check_moc_headers(${target} "${headers}")
  else()
    set(scope PUBLIC)
    if(kind STREQUAL "MODULE")
      set(scope PRIVATE)
    endif()
    add_library(${target} ${kind} ${sources} ${headers})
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
    __px_verify_deps(verify_deps ${target} ${short} "${headers};${modules}" "${ARG_DEPS}" "${ARG_PRIVATE_DEPS}")
  endif()
  __px_verify_includes(${target} "${verify_deps}" ${sources} ${headers} ${modules})
  # Every target px made (tests too), for __px_cxx_modules.
  set_property(GLOBAL APPEND PROPERTY __px_made_${PROJECT_NAME} ${target})
  # The dir's one target, for px_runtime_files(GENERATED).
  if(NOT DEFINED ARG___SOURCES)
    set_property(DIRECTORY PROPERTY __px_target ${target})
  endif()
  set_property(TARGET ${target} PROPERTY __px_no_install ${ARG_NO_INSTALL})
  set_property(TARGET ${target} PROPERTY __px_install ${ARG_INSTALL})
  if(NOT kind STREQUAL "HEADER_ONLY")
    __px_set_lto(${target} ${kind} "${ARG_LTO}")
  endif()
  if(NOT kind STREQUAL "EXE")
    set_property(TARGET ${target} PROPERTY __px_headers ${headers})
    set_property(TARGET ${target} PROPERTY __px_legacy_includes ${legacy})
  endif()

  target_compile_features(${target} ${scope} ${__px_cxx_std})
  target_include_directories(${target} ${scope} "$<BUILD_INTERFACE:${PX_GENERATED_DIR}>")
  __px_link_deps(${target} ${scope} ${ARG_DEPS})
  # For messages of the summary and px_setup_export, after this call's stack.
  string(REGEX REPLACE "^${PROJECT_NAME}_" "" short "${target}")
  __px_call_site(site "px_make_[a-z]+\\([ \t\n]*(${short}|${target})[ \t\n)]" "px_make_tests\\(")
  set_target_properties(${target} PROPERTIES __px_call_site "${site}")
  if(scope STREQUAL "INTERFACE")
    return()
  endif()
  __px_link_deps(${target} PRIVATE ${ARG_PRIVATE_DEPS})
  get_property(compile_commands GLOBAL PROPERTY __px_compile_commands)
  if(compile_commands)
    add_dependencies(${target} ${compile_commands})
  endif()
  # The build's only: an installed lib's C++20 modules are built again by
  # its consumers, with the include dirs its export records.
  target_include_directories(${target} PRIVATE "$<BUILD_INTERFACE:${dir}>")
  __px_setup_warnings(${target})
  __px_setup_sanitizers(${target})
  __px_setup_hardening(${target})
  __px_setup_coverage(${target})
  if(ARG_PCH AND PX_USE_PCH AND NOT PX_USE_CLANG_TIDY)
    target_precompile_headers(${target} PRIVATE ${ARG_PCH})
    # ccache can't hash Clang's PCH timestamp: every compile would miss.
    if(__px_ccache AND CMAKE_CXX_COMPILER_ID MATCHES "Clang" AND NOT CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC")
      target_compile_options(${target} PRIVATE "SHELL:-Xclang -fno-pch-timestamp")
    endif()
  endif()
  if(WIN32 AND kind MATCHES "^(EXE|SHARED|MODULE)$")
    __px_copy_runtime_dlls(${target})
  endif()

  # A MODULE may use symbols of the exe loading it: no --no-undefined.
  if(kind STREQUAL "SHARED")
    __px_no_undefined(${target})
  endif()
  if(kind MATCHES "^(SHARED|MODULE)$")
    __px_hide_static_deps(${target})
  endif()
endfunction()


# vendor/ (code copied in): a target of its own, <project>::vendor, linked
# by the targets that list it (DEPS, PRIVATE_DEPS), its dir a SYSTEM include
# (third-party: not px's warnings). Build tree only: an installed lib must
# keep it private (px_setup_export checks).
function(__px_vendor_target)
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
# (px_import_prebuilt, find_package targets with a DLL location) next to it.
# Built ones land in bin/ already; copied too when the target's dir differs.
function(__px_copy_runtime_dlls target)
  set(dlls "$<TARGET_RUNTIME_DLLS:${target}>")
  add_custom_command(TARGET ${target} POST_BUILD
    COMMAND "$<$<BOOL:${dlls}>:${CMAKE_COMMAND};-E;copy_if_different;${dlls};$<TARGET_FILE_DIR:${target}>>"
    COMMAND_EXPAND_LISTS VERBATIM)
endfunction()


# On or off on every own target, never left to the directory variables: a
# project setting those gets a warning, as px_make_* ignores them. LTO
# objects (GCC GIMPLE, LLVM bitcode) in an installed archive link only with
# the same compiler's LTO: STATIC libs go without.
function(__px_set_lto target kind request)
  if(request STREQUAL "")
    set(request ON)
    if(kind STREQUAL "STATIC")
      set(request OFF)
    endif()
  endif()
  set_property(TARGET ${target} PROPERTY __px_lto ${request})
  set(lto OFF)
  if(request AND __px_lto)
    set(lto ON)
  endif()
  set_target_properties(${target} PROPERTIES INTERPROCEDURAL_OPTIMIZATION OFF
    INTERPROCEDURAL_OPTIMIZATION_RELEASE ${lto} INTERPROCEDURAL_OPTIMIZATION_RELWITHDEBINFO ${lto})
  if(lto AND NOT kind STREQUAL "STATIC")
    __px_lto_cache(${target})
  endif()
  get_property(warned GLOBAL PROPERTY __px_lto_vars_warned)
  if(warned)
    return()
  endif()
  # px sets the plain one OFF.
  foreach(suffix "" _RELEASE _RELWITHDEBINFO)
    if(CMAKE_INTERPROCEDURAL_OPTIMIZATION${suffix} OR (suffix AND DEFINED CMAKE_INTERPROCEDURAL_OPTIMIZATION${suffix}))
      set_property(GLOBAL PROPERTY __px_lto_vars_warned ON)
      px_log_warning("CMAKE_INTERPROCEDURAL_OPTIMIZATION${suffix} is set, but px targets ignore it: "
        "px_make_* turns LTO on or off itself. Use PX_USE_LTO (px build --no-lto) for the "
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
function(__px_lto_cache target)
  set(dir "${CMAKE_BINARY_DIR}/CMakeFiles/px_lto")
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
  elseif(__px_thinlto_cache)
    set(flags "${__px_thinlto_cache}${dir}")
  endif()
  if(flags)
    target_link_options(${target} PRIVATE "$<$<CONFIG:Release,RelWithDebInfo>:${flags}>")
  endif()
endfunction()


# LTO objects linked by an LTO OFF target (a STATIC lib's, a SHARED one's
# through INTERNALS_OF): its link has no -flto, so Clang loads no LTO plugin
# and wild, mold and bfd refuse the bitcode, naming no fix. GCC always loads
# its plugin: the target gets the LTO it turned off.
function(__px_check_lto project)
  if(NOT __px_lto)
    return()
  endif()
  get_property(targets GLOBAL PROPERTY __px_made_${project})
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
    __px_link_closure(libs INTERFACE_LINK_LIBRARIES ${skip} ${links})
    set(found "")
    foreach(lib IN LISTS libs objects)
      get_target_property(type ${lib} TYPE)
      get_target_property(lto ${lib} INTERPROCEDURAL_OPTIMIZATION_RELEASE)
      if(lto AND (type STREQUAL "STATIC_LIBRARY" OR lib IN_LIST objects))
        __px_target_label(label ${lib})
        list(APPEND found ${label})
      endif()
    endforeach()
    if(found)
      list(REMOVE_DUPLICATES found)
      list(JOIN found ", " found)
      get_target_property(site ${target} __px_call_site)
      list(APPEND lines "${target} (${site}) links ${found}")
    endif()
  endforeach()
  if(NOT lines)
    return()
  endif()
  list(JOIN lines " / " lines)
  __px_log_warning_once(lto_mixed "LTO OFF targets link libs built with LTO: ${lines}"
    "LTO OFF targets link libs built with LTO: ${lines}. Clang fails their link with wild, mold or bfd, "
    "GCC gives them LTO anyway. Use one setting for both: drop LTO OFF there, or set LTO OFF on the lib "
    "(docs/targets.md).")
endfunction()


# AUTOMOC never runs on an INTERFACE library: a Q_OBJECT class in a
# header-only lib gets no metaobject (undefined staticMetaObject at link).
function(__px_check_moc_headers target headers)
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
    __px_log_warning_once(moc_${target} "${target}: header-only, with Q_OBJECT, Q_GADGET or Q_NAMESPACE in ${found}"
      "${target}: header-only, but with Q_OBJECT, Q_GADGET or Q_NAMESPACE in ${found}, "
      "and AUTOMOC never runs on a header-only (INTERFACE) lib: only a target listing them in its "
      "own sources gets their meta-objects, each its own copy (signals and qobject_cast compare "
      "them). Make it SHARED, so one lib owns the moc output (STATIC would copy it into every "
      "shared lib linking it).")
  endif()
endfunction()


# Through the px wrapper even when the dep owns the ns::target name, also
# inside $<COMPILE_ONLY:> and $<LINK_ONLY:>. An OS prefix (windows:winmm)
# links on that OS only.
function(__px_link_deps target scope)
  foreach(dep IN LISTS ARGN)
    set(os "")
    # linux:${CMAKE_DL_LIBS} where it's empty: nothing to link.
    if(dep MATCHES "^(windows|linux|macos|unix):$")
      continue()
    elseif(dep MATCHES "^(windows|linux|macos|unix):([^:].*)$")
      set(os ${CMAKE_MATCH_1})
      set(dep "${CMAKE_MATCH_2}")
    endif()
    set(wrap "")
    if(dep MATCHES "^\\$<(COMPILE_ONLY|LINK_ONLY):([^<>$]+)>$")
      set(wrap ${CMAKE_MATCH_1})
      set(dep "${CMAKE_MATCH_2}")
    endif()
    __px_dep_wrapper(wrapper ${dep})
    if(TARGET ${wrapper})
      set(dep ${wrapper})
    elseif(NOT TARGET "${dep}" AND dep MATCHES "^[A-Za-z0-9_.+-]+$")
      # DEPS ZLIB: a library file for the linker, which fails much later.
      get_property(names GLOBAL PROPERTY __px_dep_names)
      if(TARGET ${PROJECT_NAME}::${dep})
        list(APPEND names ${PROJECT_NAME}::${dep})
      endif()
      list(REMOVE_DUPLICATES names)
      list(FILTER names INCLUDE REGEX "^${dep}::|::${dep}$")
      if(names)
        list(JOIN names " or " names)
        px_log_warning("${target}: DEPS ${dep} is a library file of the system for the linker, not a target. "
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
    elseif(os STREQUAL "macos")
      set(dep "$<$<PLATFORM_ID:Darwin>:${dep}>")
    elseif(os STREQUAL "unix")
      set(dep "$<$<NOT:$<PLATFORM_ID:Windows>>:${dep}>")
    endif()
    target_link_libraries(${target} ${scope} "${dep}")
  endforeach()
endfunction()


# A lib's headers are included as "<project>/<lib>/<path in its dir>", unique
# across projects as installed (include/<project>/<lib>/). One-line stubs under
# <bin>/px_include forward to the sources, so the tree needs no such dirs and a
# target sees only the libs it links. Compiled libs also get export.hpp there:
# <PROJECT>_<LIB>_API marks what they export (symbols are hidden by default,
# and MSVC DLLs export nothing unmarked); empty for STATIC.
function(__px_lib_headers target name kind)
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  set(root "${CMAKE_CURRENT_BINARY_DIR}/px_include")
  set(prefix "${PROJECT_NAME}/${name}")
  # A lib without headers: an empty list unsets the property.
  get_property(headers TARGET ${target} PROPERTY __px_headers)
  get_target_property(legacy ${target} __px_legacy_includes)
  set(scope PUBLIC)
  if(kind STREQUAL "HEADER_ONLY")
    set(scope INTERFACE)
  endif()

  set(outputs "")
  foreach(header IN LISTS headers)
    file(RELATIVE_PATH rel "${dir}" "${header}")
    if(rel STREQUAL "export.hpp" AND NOT kind STREQUAL "HEADER_ONLY")
      px_log_fatal("${header}: export.hpp is the name of the lib's generated export header")
    endif()
    list(APPEND outputs "${root}/${prefix}/${rel}")
    __px_write_include("${root}/${prefix}/${rel}" "${header}")
  endforeach()
  __px_legacy_includes(${target} ${name} ${scope} "${legacy}" "${headers}")

  if(NOT kind STREQUAL "HEADER_ONLY")
    include(GenerateExportHeader)
    string(MAKE_C_IDENTIFIER "${PROJECT_NAME}_${name}" id)
    string(TOUPPER "${id}" id)
    set(export_header "${root}/${prefix}/export.hpp")
    generate_export_header(${target} BASE_NAME ${id} EXPORT_MACRO_NAME ${id}_API EXPORT_FILE_NAME "${export_header}")
    list(APPEND outputs "${export_header}")
    set_property(TARGET ${target} PROPERTY __px_export_header "${export_header}")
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
  set_property(TARGET ${target} PROPERTY __px_include_prefix "${prefix}")

  # Each public header compiled on its own (target verify_headers); also gives
  # header-only libs compile_commands entries (clangd flags).
  set(checks "")
  foreach(output IN LISTS outputs)
    if(output MATCHES "\\.(${__px_inline_ext_regex})$")
      continue()
    endif()
    file(RELATIVE_PATH rel "${root}" "${output}")
    set(check "${CMAKE_CURRENT_BINARY_DIR}/px_verify/${rel}.cpp")
    __px_write_include("${check}" "${rel}")
    list(APPEND checks "${check}")
  endforeach()
  if(checks)
    add_library(${target}_verify_headers OBJECT EXCLUDE_FROM_ALL ${checks})
    target_link_libraries(${target}_verify_headers PRIVATE ${target})
    __px_is_dep(is_dep)
    if(NOT is_dep)
      add_dependencies(verify_headers ${target}_verify_headers)
      # What it says of a missing include (PRIVATE_DEPS), before the compiler.
      if(TARGET ${target}_verify_includes)
        add_dependencies(${target}_verify_headers ${target}_verify_includes)
      endif()
    endif()
  endif()
endfunction()


# A generated file that only includes `path`. With a BOM if that isn't ASCII:
# cl without /utf-8 (deps, plain CMake targets, <target>_verify_headers) reads
# the path in the ANSI code page.
function(__px_write_include file path)
  set(bom "")
  if(path MATCHES "[^ -~]")
    string(ASCII 239 187 191 bom)
  endif()
  file(CONFIGURE OUTPUT "${file}" CONTENT "${bom}#include \"${path}\"\n" @ONLY)
endfunction()


# For verify_headers, a lib's public headers and its deps' include dirs
# (check_includes.cmake: which belong in DEPS, which in PRIVATE_DEPS), one a
# line. `out`: that file, written at generate, when the dirs are known.
function(__px_verify_deps out target name headers public private)
  set(${out} "" PARENT_SCOPE)
  if(NOT headers MATCHES "[^;]" OR NOT (public OR private))
    return()
  endif()
  set(lines "name|${name}\n")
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
      __px_dep_wrapper(link ${dep})
      if(NOT TARGET ${link})
        set(link ${dep})
      endif()
      string(APPEND lines "$<$<TARGET_EXISTS:${link}>:${kind}|${dep}|"
        "$<JOIN:$<TARGET_PROPERTY:${link},INTERFACE_INCLUDE_DIRECTORIES>,|>>\n")
    endforeach()
  endforeach()
  set(file "${CMAKE_CURRENT_BINARY_DIR}/px_verify/${target}.$<CONFIG>.deps")
  file(GENERATE OUTPUT "${file}" CONTENT "${lines}")
  set(${out} "${file}" PARENT_SCOPE)
endfunction()


# verify_headers, for every kind of target: no ../ include out of its dir
# (utils/check_includes.cmake). Only the globbed files: another target's .cpp
# added with target_sources isn't its own.
# deps: __px_verify_deps' file, or empty.
function(__px_verify_includes target deps)
  __px_is_dep(is_dep)
  if(is_dep OR NOT ARGN)
    return()
  endif()
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  set(list "${CMAKE_CURRENT_BINARY_DIR}/px_verify/${target}.files")
  set(stamp "${CMAKE_CURRENT_BINARY_DIR}/px_verify/${target}.stamp")
  list(JOIN ARGN "\n" files)
  file(CONFIGURE OUTPUT "${list}" CONTENT "${files}\n" @ONLY)
  set(script "${__px_base_dir}/utils/check_includes.cmake")
  add_custom_command(OUTPUT "${stamp}"
    COMMAND ${CMAKE_COMMAND} -D "FILES=${list}" -D "DIR=${dir}" -D "PROJECT=${PROJECT_NAME}" -D "DEPS=${deps}"
      -D "STAMP=${stamp}" -P "${script}"
    DEPENDS ${ARGN} "${list}" ${deps} "${script}" COMMENT "Checking the includes of ${target}" VERBATIM)
  add_custom_target(${target}_verify_includes DEPENDS "${stamp}")
  add_dependencies(verify_headers ${target}_verify_includes)
endfunction()


# The current dir is a fetched px project's: not the user's code to fix.
function(__px_is_dep out)
  cmake_path(IS_PREFIX PX_DEPS_DIR "${CMAKE_CURRENT_SOURCE_DIR}" NORMALIZE is_dep)
  set(${out} ${is_dep} PARENT_SCOPE)
endfunction()


# A MODULE's own export.hpp, as a compiled lib's ("<project>/<name>/export.hpp",
# <PROJECT>_<NAME>_API), for its sources only: nothing includes its headers.
# Built next to the exes, where loaders look, unless the project moves it.
function(__px_module target name)
  set(root "${CMAKE_CURRENT_BINARY_DIR}/px_include")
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
function(__px_module_subdir target out)
  set(rel "")
  get_target_property(dir ${target} LIBRARY_OUTPUT_DIRECTORY)
  # Multi-config: per config (__px_module_config_dir).
  string(REPLACE "/$<CONFIG>" "" dir "${dir}")
  if(dir AND CMAKE_RUNTIME_OUTPUT_DIRECTORY AND NOT dir MATCHES "\\$<")
    file(RELATIVE_PATH rel "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}" "${dir}")
    if(rel MATCHES "^\\.\\.")
      set(rel "")
    endif()
  endif()
  set(${out} "${rel}" PARENT_SCOPE)
endfunction()


# The project's GUI exes: .app bundles on macOS.
function(__px_bundles out)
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
function(__px_bundle_info target icons)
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
  # As px_make_exe got it: nested, the target has the project's prefix.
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
      px_log_fatal("${CMAKE_CURRENT_SOURCE_DIR}: several .icns files (${icons}): name the app's ${name}.icns, or EXCLUDE the others")
    endif()
  endif()
  cmake_path(GET icon FILENAME icon)
  set_target_properties(${target} PROPERTIES MACOSX_BUNDLE_ICON_FILE "${icon}")
endfunction()


function(__px_bundle_name exe out)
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
function(__px_bundle_modules project)
  set(__px_deferred ON)
  get_property(targets GLOBAL PROPERTY __px_export_${project})
  __px_bundles(bundles ${targets})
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
      __px_module_subdir(${target} rel)
      set(dest "$<TARGET_BUNDLE_CONTENT_DIR:${exe}>/PlugIns/${rel}")
      set(stamp "${CMAKE_CURRENT_BINARY_DIR}/px_bundle/$<CONFIG>/${exe}/${target}.stamp")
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
      add_custom_target(__px_bundle_${exe}_plugins ALL DEPENDS ${stamps})
    endif()
  endforeach()
endfunction()


# LEGACY_INCLUDES: "<name>/<path>" through stubs of their own (as px_include,
# without the project), and the lib's dir and listed subdirs: build only, and
# only for targets linking it. Off: the stubs go.
function(__px_legacy_includes target name scope legacy headers)
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  set(root "${CMAKE_CURRENT_BINARY_DIR}/px_include_legacy")
  if(NOT legacy)
    file(REMOVE_RECURSE "${root}")
    return()
  endif()
  set(outputs "")
  foreach(header IN LISTS headers)
    file(RELATIVE_PATH rel "${dir}" "${header}")
    list(APPEND outputs "${root}/${name}/${rel}")
    __px_write_include("${root}/${name}/${rel}" "${header}")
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
      px_log_fatal("px_make_lib(${name}): LEGACY_INCLUDES ${sub}: no such dir in ${dir}")
    endif()
    list(APPEND dirs "${path}")
  endforeach()
  target_include_directories(${target} ${scope} "$<BUILD_INTERFACE:${dirs}>")
endfunction()


# End of configure (deferred from px_post_project): each lib's file, which
# code loading it by name needs; visibility, when shared libs could disagree
# on an inline function's static locals; one nudge for all LEGACY_INCLUDES.
# add_test() in a px_make_* target's dir (not px's own tests): px tests go
# in tests/. Legacy dirs keep theirs.
function(__px_stray_tests project)
  get_property(made GLOBAL PROPERTY __px_made_${project})
  get_property(px_tests GLOBAL PROPERTY __px_tests_${project})
  set(dirs "")
  foreach(target IN LISTS made)
    if(NOT target IN_LIST px_tests)
      get_target_property(dir ${target} SOURCE_DIR)
      list(APPEND dirs "${dir}")
    endif()
  endforeach()
  list(REMOVE_DUPLICATES dirs)
  foreach(dir IN LISTS dirs)
    get_property(tests DIRECTORY "${dir}" PROPERTY TESTS)
    list(REMOVE_ITEM tests ${px_tests})
    if(tests)
      cmake_path(RELATIVE_PATH dir BASE_DIRECTORY "${PROJECT_SOURCE_DIR}")
      list(JOIN tests ", " tests)
      string(MAKE_C_IDENTIFIER "${project}_${dir}" key)
      __px_log_warning_once(stray_tests_${key} "add_test() in ${dir} (${tests})"
        "add_test() in ${dir} (${tests}): px tests go in tests/ (px_make_test, px_make_tests), "
        "a plain CMake dir's stay with it through px_add_legacy")
    endif()
  endforeach()
endfunction()


# Every exe goes to one bin/, where a dep's tests or tools may be named as
# another dep's, or as one of the project's: two rules for one file, which
# Ninja refuses. The project's keeps its place, then the first dep's; the
# others go to their own build dir.
function(__px_split_dep_exes)
  # All of the project's (px_add_legacy's too): dirs of deps are left out.
  # A nested project's deps are walked again with it: once each.
  __px_dep_all_targets(own "${CMAKE_CURRENT_SOURCE_DIR}")
  get_property(deps GLOBAL PROPERTY __px_dep_exes)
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


function(__px_targets_summary project)
  set(__px_deferred ON)
  __px_split_dep_exes()
  __px_cxx_modules(${project})
  __px_stray_tests(${project})
  __px_check_lto(${project})
  __px_write_target_list(${project})
  get_property(targets GLOBAL PROPERTY __px_export_${project})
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
      __px_lib_file(file ${target} ${type})
    endif()
    if(type STREQUAL "MODULE_LIBRARY")
      __px_module_config_dir(${target})
      __px_check_module_file(${target} "${file}")
      string(APPEND file " (module)")
    endif()
    get_target_property(legacy_kind ${target} __px_legacy)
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
    list(APPEND lines "${project}::${name} -> ${file}")
    get_target_property(dirs ${target} __px_legacy_includes)
    if(dirs)
      list(APPEND legacy ${name})
      get_target_property(site ${target} __px_call_site)
      list(APPEND legacy_sites "${name} (${site})")
    endif()
  endforeach()
  if(NOT lines)
    __px_check_duplicate_archives(${project})
    __px_legacy_summary(${project})
    return()
  endif()

  px_log_header("Libraries")
  foreach(line IN LISTS lines)
    px_log_status("${line}")
  endforeach()
  # MSVC has no visibility: DLLs export only what is marked.
  if(shared GREATER 1 AND NOT MSVC)
    list(REMOVE_DUPLICATES visibility)
    if(visibility STREQUAL "hidden, inlines hidden")
      px_log_status("Visibility -> hidden, inline functions too: each shared lib has its own copy of an "
        "inline function's static locals (a singleton defined in a header). Define such a function "
        "in one lib's .cpp, exported (docs/targets.md)")
    else()
      list(JOIN visibility " / " visibility)
      px_log_status("Visibility -> set by the project: ${visibility}")
    endif()
  endif()
  __px_check_duplicate_archives(${project})
  if(legacy)
    list(JOIN legacy ", " legacy)
    list(JOIN legacy_sites ", " legacy_sites)
    __px_log_warning_once(legacy_includes "LEGACY_INCLUDES on ${legacy}"
      "LEGACY_INCLUDES on ${legacy_sites}: targets linking them can include their headers as "
      "\"<lib>/<path>\" and \"<path>\", names other libs can shadow, which installed headers don't "
      "have. Move to \"${project}/<lib>/<path>\" and drop it.")
  endif()
  __px_legacy_summary(${project})
endfunction()


# Every configure, in full: how much of the project px doesn't cover yet.
function(__px_legacy_summary project)
  get_property(dirs GLOBAL PROPERTY __px_legacy_dirs_${project})
  if(NOT dirs)
    return()
  endif()
  __px_legacy_order(order ${project})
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
  px_log_ln()
  px_log_status("Legacy -> ${dir_count} ${dir_word}, ${target_count} ${target_word} outside px "
    "(px migrate-check, px list for the order to convert them in)")
endfunction()


# <build>/px_targets.txt, read by `px list`: what this configure really
# made, one "<exe|lib|test> <name> [<lib kind>]" per line. Top level only.
function(__px_write_target_list project)
  if(NOT project STREQUAL CMAKE_PROJECT_NAME)
    return()
  endif()
  get_property(targets GLOBAL PROPERTY __px_export_${project})
  get_property(tests GLOBAL PROPERTY __px_tests_${project})
  set(out "")
  foreach(target IN LISTS targets)
    get_target_property(legacy ${target} __px_legacy)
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
    string(APPEND out "test ${test}\n")
  endforeach()
  # In conversion order: legacy <name> <kind> <dir>.
  __px_legacy_order(order ${project})
  foreach(target IN LISTS order)
    get_target_property(kind ${target} __px_legacy)
    get_target_property(dir ${target} __px_legacy_dir)
    string(APPEND out "legacy ${target} ${kind} ${dir}\n")
  endforeach()
  file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/px_targets.txt" CONTENT "${out}")
endfunction()


# Multi-config generators append the config to a plain output dir: a module
# in bin/plugins would land in bin/plugins/Debug, off the exes' bin/Debug.
function(__px_module_config_dir target)
  get_target_property(dir ${target} LIBRARY_OUTPUT_DIRECTORY)
  __px_module_subdir(${target} rel)
  if(__px_multi_config AND rel AND NOT dir MATCHES "\\$<" AND NOT CMAKE_RUNTIME_OUTPUT_DIRECTORY MATCHES "\\$<")
    set_target_properties(${target} PROPERTIES LIBRARY_OUTPUT_DIRECTORY "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/$<CONFIG>/${rel}")
  endif()
endfunction()


# Modules drop the project prefix, so two projects' modules of one name
# (nested px projects) would overwrite each other's file.
function(__px_check_module_file target file)
  get_target_property(dir ${target} LIBRARY_OUTPUT_DIRECTORY)
  set(key "${dir}/${file}")
  get_property(owner GLOBAL PROPERTY "__px_module_file_${key}")
  if(owner)
    get_target_property(site ${target} __px_call_site)
    get_target_property(owner_site ${owner} __px_call_site)
    px_log_fatal("${target} (${site}) and ${owner} (${owner_site}) both build ${key}: "
      "rename one, or set its OUTPUT_NAME")
  endif()
  set_property(GLOBAL PROPERTY "__px_module_file_${key}" ${target})
endfunction()


# The file name a compiled lib builds to, from the properties CMake names it
# by (a plugin's PREFIX ""). Per-config names (OUTPUT_NAME_<CONFIG>) aren't
# followed.
function(__px_lib_file out target type)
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
  set(${out} "${PREFIX}${name}${SUFFIX}" PARENT_SCOPE)
endfunction()


# For `px run`. Multi-config: the config `cmake --build` builds by default.
function(__px_write_exe_path name)
  set(condition 1)
  if(__px_multi_config)
    set(default "${CMAKE_DEFAULT_BUILD_TYPE}")
    if(NOT default)
      list(GET CMAKE_CONFIGURATION_TYPES 0 default)
    endif()
    set(condition "$<CONFIG:${default}>")
  endif()
  file(GENERATE OUTPUT "${CMAKE_BINARY_DIR}/exe/${name}" CONTENT "$<TARGET_FILE:${name}>" CONDITION ${condition})
endfunction()


# A SHARED lib's version, the project's or px_make_lib(VERSION)'s: libx.so ->
# libx.so.1 -> libx.so.1.2.3 (libx.1.dylib; a DLL's name stays). What links it
# asks for libx.so.1, so an incompatible release installs beside it and is
# never loaded in its place. In 0.x a minor may break: libx.so.0.2. None with
# VERSION OFF, or without either version.
function(__px_set_soversion target version)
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
function(__px_no_undefined target)
  if(WIN32 OR APPLE OR PX_ENABLE_COVERAGE)
    return()
  endif()
  foreach(check ASAN UBSAN TSAN MSAN LSAN)
    if(PX_ENABLE_${check})
      return()
    endif()
  endforeach()
  target_link_options(${target} PRIVATE "LINKER:--no-undefined")
endfunction()


# Static deps' symbols (fmt) stay private to the shared lib, so they can't
# clash with a consumer's copies. MSVC DLLs export only dllexport'd ones.
# ELF: one flag, right away. ld64 has no --exclude-libs: one option per
# archive, deferred to the end of configure so links added after px_make_lib
# count (EVAL: DEFER would expand ${target} only when the call runs).
function(__px_hide_static_deps target)
  if(MSVC)
    return()
  endif()
  if(NOT APPLE)
    target_link_options(${target} PRIVATE "LINKER:--exclude-libs,ALL")
    return()
  endif()
  cmake_language(EVAL CODE
    "cmake_language(DEFER DIRECTORY [[${CMAKE_SOURCE_DIR}]] CALL __px_load_hidden [[${target}]])")
endfunction()


# ld64 resolves from an archive's first copy, and these options precede the
# link libraries.
function(__px_load_hidden target)
  set(__px_deferred ON)
  __px_link_closure(linked "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" INSTALL_INTERFACE ${target})
  foreach(dep IN LISTS linked)
    get_target_property(type ${dep} TYPE)
    get_target_property(imported ${dep} IMPORTED)
    if(type STREQUAL "STATIC_LIBRARY" AND NOT imported)
      target_link_options(${target} PRIVATE "LINKER:-load_hidden,$<TARGET_FILE:${dep}>")
    endif()
  endforeach()
endfunction()


# Static archives copied into several shared libs of the build's px projects:
# each lib gets its own copy of their globals (registries, singletons), as
# each hides them (__px_hide_static_deps). Not walked past a shared lib, which
# holds its own copies, nor into a DUPLICATE_OK dep or lib. Run by the
# outermost px project, whose summary comes last (nested ones share its deps).
function(__px_check_duplicate_archives project)
  get_property(projects GLOBAL PROPERTY __px_projects)
  list(GET projects 0 outermost)
  if(NOT project STREQUAL outermost)
    return()
  endif()
  set(targets "")
  foreach(each IN LISTS projects)
    get_property(each_targets GLOBAL PROPERTY __px_export_${each})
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
  set(archives "")
  foreach(root IN LISTS roots)
    __px_static_archives_in(found ${root})
    foreach(archive IN LISTS found)
      if(NOT archive IN_LIST archives)
        list(APPEND archives ${archive})
      endif()
      list(APPEND __in_${archive} ${root})
    endforeach()
  endforeach()
  set(lines "")
  foreach(archive IN LISTS archives)
    list(LENGTH __in_${archive} count)
    if(count LESS 2)
      continue()
    endif()
    __px_target_label(label ${archive})
    set(libs "")
    foreach(lib IN LISTS __in_${archive})
      __px_target_label(lib_label ${lib})
      list(APPEND libs ${lib_label})
    endforeach()
    list(JOIN libs ", " libs)
    list(APPEND lines "${label} (in ${libs})")
  endforeach()
  if(NOT lines)
    return()
  endif()
  list(JOIN lines ", " lines)
  __px_log_warning_once(duplicate_archives "static libs copied into several shared libs: ${lines}"
    "Static libs copied into several shared libs, each with its own copy of their globals "
    "(registries, singletons, a logger's sinks): ${lines}. One copy for all: make it SHARED "
    "(a dep: OPTIONS BUILD_SHARED_LIBS=ON, an own lib: px_make_lib(<name> SHARED)). No state to share: "
    "DUPLICATE_OK on its px_import_dependency or px_make_lib (docs/targets.md).")
endfunction()

# STATIC_LIBRARY targets linked into `root` (a shared lib or exe): its links,
# then theirs, not past a shared lib or a DUPLICATE_OK target.
function(__px_static_archives_in out root)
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
    get_target_property(ok ${item} __px_duplicate_ok)
    if(ok)
      continue()
    endif()
    get_target_property(type ${item} TYPE)
    if(type MATCHES "^(SHARED|MODULE)_LIBRARY$" OR type STREQUAL "EXECUTABLE")
      continue()
    endif()
    if(type STREQUAL "STATIC_LIBRARY")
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
function(__px_target_label out target)
  get_target_property(label ${target} __px_label)
  if(NOT label)
    get_property(wrapper GLOBAL PROPERTY __px_dep_of_${target})
    if(wrapper)
      get_target_property(label ${wrapper} __px_dep_name)
    else()
      set(label ${target})
    endif()
  endif()
  set(${out} "${label}" PARENT_SCOPE)
endfunction()


# Targets reachable from ARGN through `props`, imported ones not walked.
# Genexes: `$<skip:...>` (BUILD_ or INSTALL_INTERFACE) is dropped, then any
# word naming a target counts ($<LINK_ONLY:x>, both $<CONFIG> branches).
function(__px_link_closure out props skip)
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
    if(imported)
      continue()
    endif()
    foreach(prop IN LISTS props)
      get_target_property(value ${item} ${prop})
      if(value)
        string(REGEX REPLACE "\\$<${skip}:[^>]*>" "" value "${value}")
        string(REGEX MATCHALL "[A-Za-z0-9_.+-]+(::[A-Za-z0-9_.+-]+)*" words "${value}")
        list(APPEND queue ${words})
      endif()
    endforeach()
  endwhile()
  set(${out} ${found} PARENT_SCOPE)
endfunction()
