#-------------------------------------------------------------------------------
# px_import_dependency(<ns>::<target> <source> TAG <ref> [INCLUDE_DIR <dir>] [...])
#
#   <source>         REPOSITORY <url> | GITHUB <org/repo> | GITLAB <org/repo>
#                    | BITBUCKET <org/repo> | CODEBERG <org/repo>
#   TAG              tag, branch or commit
#   INCLUDE_DIR      include dir, relative to the repo root; default: the one its
#                    target declares (needed without a target, or with several)
#   OPTIONS          KEY=VALUE cache entries for the dep's own CMake
#   DEFINES          macros for px targets using the dep; the dep's own build
#                    never sees them (ABI switches go in OPTIONS)
#   PATCH            .patch/.diff files or CMake scripts (PX_DEP_SOURCE_DIR:
#                    the checkout), applied in order; see cmake/patches/README.md
#   SUBMODULES       OFF, or the submodule paths to fetch; default: all of them
#                    (as FetchContent), recursive, shallow
#   BUILD_TYPE       overrides PX_DEPS_BUILD_TYPE (empty: the project's)
#   COMPILERS        minimum versions, <CMAKE_CXX_COMPILER_ID>=<version>
#   PACKAGE          find_package name, when it isn't <ns>
#   INSTALL_HEADERS  px installs the INCLUDE_DIR headers instead of the dep's own
#                    install rules; automatic for header-only targets linking
#                    nothing. With dirs or files in it, only those (Eigen,
#                    whose INCLUDE_DIR is its whole repo)
#   DUPLICATE_OK     a copy in each shared lib linking it is fine (no state to
#                    share): no end-of-configure warning about it
#
# PX_DEPS_MIRROR (or $PX_DEPS_MIRROR): <url prefix>=<mirror prefix> pairs; a
# dep whose URL starts with a prefix is fetched from the mirror, the first
# match, but keeps its URL everywhere else (deps dir, stamp, deps.lock), so
# a mirror on or off changes no checkout.
#
# Installing: deps' install rules are often off as a subproject; turn them on
# in OPTIONS (they only run when an installed target needs the dep). Without
# usable rules, generate fails with "requires target <x> that is not in any
# export set": turn them on, or keep the dep in PRIVATE_DEPS of a SHARED lib.
#
# cmake/deps.lock (PX_DEPS_LOCK, empty: none): the commit each dep's URL@TAG
# resolved to, written on configure. A dep whose URL@TAG matches its line is
# fetched at that commit, so a moved tag or branch doesn't change the build.
# `px update` moves one: a line only dropped keeps sources already in PX_DEPS_DIR.
#-------------------------------------------------------------------------------

include(FetchContent)
include("${CMAKE_CURRENT_LIST_DIR}/dep_cache.cmake")
find_package(Git REQUIRED)

# Sources are shared across build dirs (PX_DEPS_DIR); build trees are not.
set(FETCHCONTENT_BASE_DIR "${CMAKE_BINARY_DIR}/_deps")
set(FETCHCONTENT_QUIET ON)

# Deps are shared and the first import wins, so only the outermost px
# project's lock is read, and written only when it's the top-level project.
get_property(__lock_set GLOBAL PROPERTY __px_lock SET)
if(NOT __lock_set)
  if(NOT DEFINED PX_DEPS_LOCK)
    set(PX_DEPS_LOCK "${PROJECT_SOURCE_DIR}/cmake/deps.lock")
  endif()
  set(__lock_lines "")
  if(PX_DEPS_LOCK AND EXISTS "${PX_DEPS_LOCK}")
    # A pull that changes it reconfigures (the build fetches the new commits).
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${PX_DEPS_LOCK}")
    file(STRINGS "${PX_DEPS_LOCK}" __lock_lines REGEX "^[^#]")
    # No format line: written before formats (0.1.x), the same as 1.
    list(FILTER __lock_lines EXCLUDE REGEX "^format ")
    file(STRINGS "${PX_DEPS_LOCK}" __lock_format REGEX "^format ")
    if(__lock_format AND NOT __lock_format STREQUAL "format 1")
      px_log_fatal("${PX_DEPS_LOCK}: '${__lock_format}' is from a newer px, which this one (${PX_VERSION}) can't read")
    endif()
  endif()
  set_property(GLOBAL PROPERTY __px_lock "${__lock_lines}")
  set_property(GLOBAL PROPERTY __px_lock_out "")
  if(PX_DEPS_LOCK AND PROJECT_IS_TOP_LEVEL)
    cmake_language(DEFER CALL __px_write_lock "${PX_DEPS_LOCK}")
  endif()
endif()


function(px_import_dependency qualified)
  cmake_parse_arguments(ARG "DUPLICATE_OK"
    "REPOSITORY;GITHUB;GITLAB;BITBUCKET;CODEBERG;TAG;INCLUDE_DIR;BUILD_TYPE;PACKAGE"
    "OPTIONS;DEFINES;COMPILERS;PATCH;SUBMODULES;INSTALL_HEADERS" ${ARGN})
  set(install_headers OFF)
  if("INSTALL_HEADERS" IN_LIST ARGN)
    set(install_headers ON)
  endif()
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    px_log_fatal("px_import_dependency(${qualified}): unknown arguments '${ARG_UNPARSED_ARGUMENTS}'")
  endif()

  string(REPLACE "::" ";" parts "${qualified}")
  list(LENGTH parts len)
  if(NOT len EQUAL 2)
    px_log_fatal("px_import_dependency: first arg must be ns::target, got '${qualified}'")
  endif()
  list(GET parts 0 ns)
  list(GET parts 1 name)
  if(NOT ARG_PACKAGE)
    set(ARG_PACKAGE ${ns})
  endif()

  set(url "${ARG_REPOSITORY}")
  set(sources "")
  if(ARG_REPOSITORY)
    set(sources REPOSITORY)
  endif()
  foreach(host github.com gitlab.com bitbucket.org codeberg.org)
    string(REGEX REPLACE "\\..*" "" key "${host}")
    string(TOUPPER "${key}" key)
    if(ARG_${key})
      set(url "https://${host}/${ARG_${key}}.git")
      list(APPEND sources ${key})
    endif()
  endforeach()
  list(LENGTH sources len)
  if(len GREATER 1)
    px_log_fatal("px_import_dependency(${qualified}): one source only, got ${sources}")
  endif()
  set(missing "")
  if(NOT url)
    list(APPEND missing "a source (REPOSITORY, GITHUB, GITLAB, BITBUCKET or CODEBERG)")
  endif()
  if("${ARG_TAG}" STREQUAL "")
    list(APPEND missing TAG)
  endif()
  if(missing)
    list(JOIN missing ", " missing)
    px_log_fatal("px_import_dependency(${qualified}): needs ${missing}")
  endif()
  # Cache entries for the dep's own configure: an if() there sees the text,
  # not the value; target_* calls passing it on still evaluate it.
  if(ARG_OPTIONS MATCHES "\\$<")
    px_log_warning("px_import_dependency(${qualified}): OPTIONS hold a generator expression, which "
      "the dep's CMake gets unevaluated: fine if it only passes the value to target_* calls, "
      "wrong in an if(). For a condition, compute a plain variable first, e.g. "
      "if(<cond>) set(x ON) endif(), then OPTIONS NAME=\${x}")
  endif()

  __px_check_compilers("px_import_dependency(${qualified})" ${ARG_COMPILERS})
  if(DEFINED ARG_SUBMODULES AND "${ARG_SUBMODULES}" STREQUAL "")
    px_log_fatal("px_import_dependency(${qualified}): SUBMODULES needs OFF or the submodule paths")
  endif()
  if("OFF" IN_LIST ARG_SUBMODULES AND NOT ARG_SUBMODULES STREQUAL "OFF")
    px_log_fatal("px_import_dependency(${qualified}): SUBMODULES takes OFF or paths, not both")
  endif()

  string(REGEX REPLACE "^https?://[^/]+/|\\.git$" "" fetch_id "${url}")
  # Also ':' and '\' (D:/repo, git@host:org/repo): not allowed in Windows names.
  string(REGEX REPLACE "[/:\\\\]" "_" fetch_id "${fetch_id}")
  string(TOLOWER "${fetch_id}" fetch_id)
  set(src "${PX_DEPS_DIR}/${fetch_id}-src")

  set(build_type "${PX_DEPS_BUILD_TYPE}")
  if(DEFINED ARG_BUILD_TYPE)
    set(build_type "${ARG_BUILD_TYPE}")
  endif()
  if(__px_multi_config)
    set(build_type "")
  endif()
  # A repo is configured once (its first import): a later import of it (another
  # of its targets, a nested px project's) can't change its OPTIONS or build type.
  get_property(configured GLOBAL PROPERTY __px_configured_${fetch_id} SET)
  if(configured)
    set(asked "")
    if(DEFINED ARG_BUILD_TYPE AND NOT __px_multi_config)
      set(asked "${build_type}")
    endif()
    __px_check_reimport(${qualified} ${fetch_id} "${ARG_OPTIONS}" "${asked}")
    get_property(build_type GLOBAL PROPERTY __px_build_type_${fetch_id})
    set(ARG_OPTIONS "")
  else()
    set_property(GLOBAL PROPERTY __px_configured_${fetch_id} ${qualified})
    set_property(GLOBAL PROPERTY __px_options_${fetch_id} "${ARG_OPTIONS}")
    set_property(GLOBAL PROPERTY __px_build_type_${fetch_id} "${build_type}")
  endif()

  # BUILD_SHARED_LIBS is each dep's own: its OPTIONS value or its default
  # (an option() declaring it ON), never one an earlier dep left in the
  # cache, so import order can't turn deps shared or static.
  set(shared_was "")
  if(DEFINED CACHE{BUILD_SHARED_LIBS})
    set(shared_was "$CACHE{BUILD_SHARED_LIBS}")
    set(shared_cached ON)
  endif()
  __px_warn_plain_shared("${shared_cached}" "${shared_was}")
  # BUILD_TESTING too: a dep's include(CTest) turns it ON for every later dep.
  set(testing_cached OFF)
  if(DEFINED CACHE{BUILD_TESTING})
    set(testing_was "$CACHE{BUILD_TESTING}")
    set(testing_cached ON)
  endif()
  get_cmake_property(cache_before CACHE_VARIABLES)
  __px_set_options(${ARG_OPTIONS})

  __px_sync_source(status ${qualified} ${ns} "${url}" "${ARG_TAG}" "${ARG_PATCH}" "${ARG_SUBMODULES}"
    ${fetch_id} "${src}")
  if(ARG_PATCH)
    string(APPEND status "  (patched)")
  endif()
  if(NOT configured)
    __px_dep_cache_stamp(cache_stamp ${fetch_id} ${ARG_OPTIONS})
    __px_restore_dep_cache(${fetch_id} ${cache_stamp})
    set(__px_dep_before_${fetch_id} "${cache_stamp};${cache_before}" CACHE INTERNAL "")
  endif()

  if(ARG_OPTIONS AND NOT EXISTS "${src}/CMakeLists.txt")
    px_log_warning("px_import_dependency(${qualified}): no CMakeLists.txt, OPTIONS are ignored (use DEFINES for macros)")
  endif()
  if(qualified STREQUAL "px_add::px_add")
    __px_probe_fetched("${src}" "$ENV{__PX_PROBE_OUT}")
  endif()
  __px_build_dep(${qualified} ${fetch_id} "${src}" "${build_type}")
  if(NOT configured AND ARG_OPTIONS AND EXISTS "${src}/CMakeLists.txt")
    __px_check_options(${qualified} ${fetch_id} "${src}" "${ARG_TAG}" ${ARG_OPTIONS})
  endif()
  if(NOT configured)
    __px_record_dep_cache(${fetch_id} ${cache_stamp} "${cache_before}")
  endif()
  if(shared_cached)
    set(BUILD_SHARED_LIBS "${shared_was}" CACHE BOOL "Build shared libraries" FORCE)
  else()
    unset(BUILD_SHARED_LIBS CACHE)
  endif()
  if(testing_cached)
    set(BUILD_TESTING "${testing_was}" CACHE BOOL "Build the testing tree." FORCE)
  else()
    unset(BUILD_TESTING CACHE)
  endif()

  if(qualified STREQUAL "px_add::px_add")
    __px_probe_dep("${src}" "$ENV{__PX_PROBE_OUT}")
  endif()

  __px_add_dependency(real ${qualified} ${ns} ${name} ${ARG_PACKAGE}
    "${src}" "${${fetch_id}_BINARY_DIR}" "${ARG_INCLUDE_DIR}" "${ARG_DEFINES}" "${build_type}" ${install_headers} ${ARG_INSTALL_HEADERS})
  if(NOT real)
    string(APPEND status "  (headers only)")
  elseif(NOT real STREQUAL qualified)
    string(APPEND status "  (target ${real})")
  endif()
  if("${ARG_INCLUDE_DIR}" STREQUAL "")
    __px_dep_wrapper(wrapper ${qualified})
    get_target_property(include_dir ${wrapper} __px_dep_include_dir)
    string(APPEND status "  (include dir ${include_dir})")
  endif()
  px_log_status("${status}")
  # A copy in each shared lib is fine (stateless): no duplicate warning.
  if(ARG_DUPLICATE_OK)
    __px_dep_wrapper(wrapper ${qualified})
    set_property(TARGET ${wrapper} PROPERTY __px_duplicate_ok ON)
  endif()
endfunction()


# px_dep_source_dir(<ns>::<target> <out>): the dep's checkout (patched), e.g.
# for internal headers outside its INCLUDE_DIR:
#   px_dep_source_dir(assimp::assimp assimp_src)
#   target_include_directories(<target> SYSTEM PRIVATE "${assimp_src}/code")
function(px_dep_source_dir qualified out)
  __px_dep_wrapper(wrapper ${qualified})
  if(NOT TARGET ${wrapper})
    px_log_fatal("px_dep_source_dir(${qualified}): not imported with px_import_dependency (yet: cmake/deps.cmake runs first)")
  endif()
  get_target_property(src ${wrapper} __px_dep_source)
  set(${out} "${src}" PARENT_SCOPE)
endfunction()


#-------------------------------------------------------------------------------
# px_import_prebuilt(<ns>::<target> DIR <dir> [INCLUDE_DIR <dir>] [LIB <file>]
#                    [DLL <file>] [DEFINES ...] [OPTIONAL])
#
#   DIR          the library's root, relative to the project's dir or absolute
#   INCLUDE_DIR  include dir, relative to DIR (default include): the root the
#                SDK's docs include from (<sl/Camera.hpp>); code including its
#                subdirs flatly ("Camera.hpp") is fixed, not given more dirs
#   LIB          the library, relative to DIR (.so, .dylib, .a, .lib; with DLL,
#                its import .lib); none: headers only
#   DLL          Windows: the DLL, relative to DIR
#   DEFINES      macros for px targets using it
#   OPTIONAL     DIR missing: skipped, no target (if(TARGET <ns>::<target>))
#
# For libraries that can't be fetched and built (binary-only SDKs). A shared
# one's DLL is copied next to the exes and shared libs linking it (Windows),
# and its runtime file installed with them. Its headers and link file are not:
# keep it out of installed libs' DEPS (PRIVATE_DEPS of a SHARED lib, or exes).
#-------------------------------------------------------------------------------

function(px_import_prebuilt qualified)
  cmake_parse_arguments(ARG "OPTIONAL" "DIR;INCLUDE_DIR;LIB;DLL" "DEFINES" ${ARGN})
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    px_log_fatal("px_import_prebuilt(${qualified}): unknown arguments '${ARG_UNPARSED_ARGUMENTS}'")
  endif()
  if(NOT qualified MATCHES "^[^:]+::[^:]+$")
    px_log_fatal("px_import_prebuilt: first arg must be ns::target, got '${qualified}'")
  endif()
  if(NOT ARG_DIR)
    px_log_fatal("px_import_prebuilt(${qualified}): needs DIR")
  endif()
  if(NOT DEFINED ARG_INCLUDE_DIR)
    set(ARG_INCLUDE_DIR include)
  endif()
  cmake_path(ABSOLUTE_PATH ARG_DIR BASE_DIRECTORY "${PROJECT_SOURCE_DIR}" NORMALIZE)

  # Nested px projects share it: the first import wins.
  if(TARGET ${qualified})
    px_log_status("Already imported -> ${qualified}")
    return()
  endif()
  if(NOT IS_DIRECTORY "${ARG_DIR}")
    if(ARG_OPTIONAL)
      px_log_status("Not found, OPTIONAL -> ${qualified} (${ARG_DIR})")
      return()
    endif()
    px_log_fatal("px_import_prebuilt(${qualified}): DIR ${ARG_DIR} not found")
  endif()
  foreach(file IN ITEMS "${ARG_INCLUDE_DIR}" "${ARG_LIB}" "${ARG_DLL}")
    if(NOT file STREQUAL "" AND NOT EXISTS "${ARG_DIR}/${file}")
      px_log_fatal("px_import_prebuilt(${qualified}): ${ARG_DIR}/${file} not found")
    endif()
  endforeach()

  if(ARG_DLL OR ARG_LIB MATCHES "\\.(so(\\.[0-9.]+)?|dylib)$")
    add_library(${qualified} SHARED IMPORTED GLOBAL)
  elseif(ARG_LIB)
    add_library(${qualified} STATIC IMPORTED GLOBAL)
  else()
    add_library(${qualified} INTERFACE IMPORTED GLOBAL)
  endif()
  set_target_properties(${qualified} PROPERTIES
    INTERFACE_INCLUDE_DIRECTORIES "${ARG_DIR}/${ARG_INCLUDE_DIR}"
    INTERFACE_COMPILE_DEFINITIONS "${ARG_DEFINES}")
  if(ARG_DLL)
    set_target_properties(${qualified} PROPERTIES
      IMPORTED_IMPLIB "${ARG_DIR}/${ARG_LIB}" IMPORTED_LOCATION "${ARG_DIR}/${ARG_DLL}")
  elseif(ARG_LIB)
    set_target_properties(${qualified} PROPERTIES IMPORTED_LOCATION "${ARG_DIR}/${ARG_LIB}")
  endif()
  set_property(TARGET ${qualified} PROPERTY __px_prebuilt ON)
  px_log_status("Prebuilt -> ${qualified} (${ARG_DIR})")
endfunction()


#-------------------------------------------------------------------------------
# px_find_dependency(<package target> [PACKAGE <name>] [VERSION <min>]
#                    [COMPONENTS ...] [COMPILERS ...] [OPTIONAL])
#
#   <package target>  the package's own target (Qt6::Widgets, Threads::Threads,
#                     or without :: as glfw), linked by that name in DEPS
#   PACKAGE           find_package name, when it isn't the target's namespace
#                     (or its name, without ::)
#   VERSION           minimum version
#   COMPONENTS        find_package components (Qt6: Widgets)
#   COMPILERS         minimum versions, <CMAKE_CXX_COMPILER_ID>=<version>
#   OPTIONAL          not found: skipped, no target (if(TARGET <it>))
#
# A system (or vcpkg/Conan) package: found with find_package in the calling
# directory's scope, so its variables and functions are there as after a
# plain find_package. Installing a lib whose interface links it adds its
# find_dependency(<name> <VERSION> COMPONENTS ...) to the lib's package
# config. Not fetched, so none of px_import_dependency's patches, lock,
# flags, BUILD_TYPE or install bundling: the machine provides it, and those
# installing your package install it too.
#-------------------------------------------------------------------------------

macro(px_find_dependency)
  __px_find_dependency_args(__px_find_args ${ARGN})
  if(__px_find_args)
    find_package(${__px_find_args})
    __px_register_system(${ARGN})
  endif()
  unset(__px_find_args)
endmacro()


#-------------------------------------------------------------------------------
# px_runtime_files(<files or dirs>... [DESTINATION <subdir>])
# px_runtime_files(GENERATED <path> OUTPUT_VARIABLE <var>)
#
# Files the app loads at run time that nothing links (Qt's OpenSSL, plugins,
# data): copied into the runtime output dir (bin/, bin/<config>/ with
# multi-config generators) at build, when changed, and
# installed into bin/. A dir goes as a whole (bin/<dir>/), its files tracked
# at configure: an added file needs no reconfigure by hand. Top-level project
# only for install, as px_setup_export.
# DESTINATION: into bin/<subdir>/ instead (fonts/, a dir as bin/<subdir>/<dir>/).
# GENERATED: a file a build step writes (a compiled shader). <var> is the
# path for that step's add_custom_command(OUTPUT), which must be in the same
# CMakeLists.txt (configure stops without it): bin/<path> itself, or with
# multi-config generators a plain path px copies to bin/<config>/<path>;
# installed to bin/<path>.
# Both forms are built with the dir's target (so `px run <it>` has them), or
# with `all` in a dir without one (deps.cmake).
#-------------------------------------------------------------------------------

function(px_runtime_files)
  if(NOT ARGN)
    px_log_fatal("px_runtime_files: needs files")
  endif()
  if("GENERATED" IN_LIST ARGN)
    __px_runtime_generated(${ARGN})
    set(${__px_out} "${${__px_out}}" PARENT_SCOPE)
    return()
  endif()
  cmake_parse_arguments(ARG "" "DESTINATION" "" ${ARGN})
  if("DESTINATION" IN_LIST ARG_KEYWORDS_MISSING_VALUES OR NOT ARG_UNPARSED_ARGUMENTS)
    px_log_fatal("px_runtime_files(<files or dirs>... [DESTINATION <subdir>]), got '${ARGN}'")
  endif()
  set(dest "${CMAKE_INSTALL_BINDIR}")
  set(prefix "")
  __px_runtime_dir(runtime)
  if(DEFINED ARG_DESTINATION)
    if(IS_ABSOLUTE "${ARG_DESTINATION}" OR ARG_DESTINATION MATCHES "(^|/)\\.\\.(/|$)")
      px_log_fatal("px_runtime_files: DESTINATION takes a dir in the exes' dir (fonts), got '${ARG_DESTINATION}'")
    endif()
    cmake_path(NORMAL_PATH ARG_DESTINATION)
    string(REGEX REPLACE "/+$" "" ARG_DESTINATION "${ARG_DESTINATION}")
    set(runtime "${runtime}/${ARG_DESTINATION}")
    set(dest "${dest}/${ARG_DESTINATION}")
    set(prefix "${ARG_DESTINATION}/")
  endif()
  set(files "")
  set(dirs "")
  set(names "")
  set(outputs "")
  foreach(path IN LISTS ARG_UNPARSED_ARGUMENTS)
    cmake_path(ABSOLUTE_PATH path BASE_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}" NORMALIZE)
    if(NOT EXISTS "${path}")
      px_log_fatal("px_runtime_files: no such file or dir: ${path}")
    endif()
    cmake_path(GET path FILENAME name)
    if(IS_DIRECTORY "${path}")
      list(APPEND dirs "${path}")
      list(APPEND names "${prefix}${name}/")
      file(GLOB_RECURSE copies CONFIGURE_DEPENDS RELATIVE "${path}" "${path}/*")
      set(base "${path}")
      set(out_base "${runtime}/${name}")
    else()
      list(APPEND files "${path}")
      list(APPEND names "${prefix}${name}")
      set(copies "${name}")
      cmake_path(GET path PARENT_PATH base)
      set(out_base "${runtime}")
    endif()
    foreach(rel IN LISTS copies)
      set(output "${out_base}/${rel}")
      add_custom_command(OUTPUT "${output}" DEPENDS "${base}/${rel}"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different "${base}/${rel}" "${output}" VERBATIM)
      list(APPEND outputs "${output}")
    endforeach()
  endforeach()
  __px_defer_attach("${outputs}")
  # PROGRAMS: executable bits kept for tools; harmless on the rest.
  if(PROJECT_IS_TOP_LEVEL)
    if(files)
      install(PROGRAMS ${files} DESTINATION ${dest} COMPONENT Runtime)
    endif()
    if(dirs)
      install(DIRECTORY ${dirs} DESTINATION ${dest} USE_SOURCE_PERMISSIONS COMPONENT Runtime)
    endif()
  endif()
  list(JOIN names ", " names)
  px_log_status("Runtime files -> ${names}")
endfunction()


# Right away after the dir's px_make_*, else deferred to the end of the
# caller's dir: its px_make_* may come after.
function(__px_defer_attach files)
  get_directory_property(target __px_target)
  if(target)
    __px_attach_runtime("${files}")
  else()
    cmake_language(EVAL CODE "cmake_language(DEFER CALL __px_attach_runtime [[${files}]])")
  endif()
endfunction()


# A target of their own: custom command outputs belong to a target of their
# directory. The dir's target (one per dir) depends on it; without one (or a
# header-only one), `all` builds it.
function(__px_attach_runtime files)
  set(__px_deferred ON)
  get_property(count GLOBAL PROPERTY __px_runtime_files_n)
  if(count STREQUAL "")
    set(count 0)
  endif()
  math(EXPR next "${count} + 1")
  set_property(GLOBAL PROPERTY __px_runtime_files_n ${next})
  set(runtime_target __px_runtime_files_${count})
  get_directory_property(target __px_target)
  if(target)
    get_target_property(type ${target} TYPE)
  endif()
  if(target AND NOT type STREQUAL "INTERFACE_LIBRARY")
    add_custom_target(${runtime_target} DEPENDS ${files})
    add_dependencies(${target} ${runtime_target})
  else()
    add_custom_target(${runtime_target} ALL DEPENDS ${files})
  endif()
endfunction()


# px_runtime_files(GENERATED ...). Sets __px_out (the var's name) and the var
# in the caller, px_runtime_files, which passes it on.
macro(__px_runtime_generated)
  cmake_parse_arguments(__px_gen "" "GENERATED;OUTPUT_VARIABLE" "" ${ARGN})
  if(__px_gen_UNPARSED_ARGUMENTS OR NOT __px_gen_GENERATED OR NOT __px_gen_OUTPUT_VARIABLE)
    px_log_fatal("px_runtime_files(GENERATED <path in the exes' dir> OUTPUT_VARIABLE <var>), got '${ARGN}'")
  endif()
  if(IS_ABSOLUTE "${__px_gen_GENERATED}" OR __px_gen_GENERATED MATCHES "(^|/)\\.\\.(/|$)")
    px_log_fatal("px_runtime_files: GENERATED takes a path in the exes' dir (shaders/blit.spv), got '${__px_gen_GENERATED}'")
  endif()
  __px_runtime_dir(__px_dir)
  set(__px_file "${__px_dir}/${__px_gen_GENERATED}")
  set(__px_written "${__px_file}")
  # Per config (bin/$<CONFIG>/): the step writes one plain path, which a
  # missing step can be checked on at configure, and px copies it per config.
  if(__px_file MATCHES "\\$<")
    set(__px_written "${CMAKE_CURRENT_BINARY_DIR}/px_runtime/${__px_gen_GENERATED}")
    add_custom_command(OUTPUT "${__px_file}" DEPENDS "${__px_written}"
      COMMAND ${CMAKE_COMMAND} -E copy_if_different "${__px_written}" "${__px_file}" VERBATIM)
  endif()
  if(PROJECT_IS_TOP_LEVEL)
    cmake_path(GET __px_gen_GENERATED PARENT_PATH __px_sub)
    install(FILES "${__px_written}" DESTINATION "${CMAKE_INSTALL_BINDIR}/${__px_sub}" COMPONENT Runtime)
  endif()
  # Deferred: the step's add_custom_command and the dir's px_make_* may come
  # after this call.
  __px_call_site(__px_site "px_runtime_files\\([^)]*GENERATED[ \t\n]+${__px_gen_GENERATED}" "px_runtime_files\\(")
  cmake_language(EVAL CODE "cmake_language(DEFER CALL __px_attach_generated
    [[${__px_written}]] [[${__px_file}]] [[${__px_gen_OUTPUT_VARIABLE}]] [[${__px_site}]])")
  px_log_status("Runtime files -> ${__px_gen_GENERATED} (generated)")
  set(__px_out ${__px_gen_OUTPUT_VARIABLE})
  set(${__px_out} "${__px_written}")
endmacro()


# End of the caller's dir: a rule must write the file.
function(__px_attach_generated written file var site)
  set(__px_deferred ON)
  get_source_file_property(generated "${written}" GENERATED)
  if(NOT generated)
    px_log_fatal("px_runtime_files(GENERATED) at ${site}: nothing writes ${written}. Add the step "
      "that does, an add_custom_command whose OUTPUT is the path in ${var}, to "
      "${CMAKE_CURRENT_SOURCE_DIR}/CMakeLists.txt")
  endif()
  __px_attach_runtime("${file}")
endfunction()


# The exes' dir: multi-config generators put them in a per-config subdir of
# it (unless it holds a generator expression itself).
function(__px_runtime_dir out)
  set(dir "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}")
  if(__px_multi_config AND NOT dir MATCHES "\\$<")
    string(APPEND dir "/$<CONFIG>")
  endif()
  set(${out} "${dir}" PARENT_SCOPE)
endfunction()


# A plain BUILD_SHARED_LIBS (set() without CACHE) wins over the cache entry
# in every dep's scope: it reaches all deps imported after it, and hides their
# OPTIONS BUILD_SHARED_LIBS=... Found by a probe value in the cache (a plain
# variable still reads its own), then the entry put back. Once per configure.
function(__px_warn_plain_shared cached was)
  get_property(warned GLOBAL PROPERTY __px_plain_shared_warned)
  if(warned OR NOT DEFINED BUILD_SHARED_LIBS)
    return()
  endif()
  set(BUILD_SHARED_LIBS __px_probe CACHE STRING "" FORCE)
  set(plain "${BUILD_SHARED_LIBS}")
  if(cached)
    set(BUILD_SHARED_LIBS "${was}" CACHE BOOL "Build shared libraries" FORCE)
  else()
    unset(BUILD_SHARED_LIBS CACHE)
  endif()
  if(NOT plain STREQUAL "__px_probe")
    set_property(GLOBAL PROPERTY __px_plain_shared_warned ON)
    px_log_warning("BUILD_SHARED_LIBS is set as a plain variable (${plain}, set() without CACHE): "
      "it reaches every dep imported after it, and hides their OPTIONS BUILD_SHARED_LIBS=... "
      "Drop it: give each dep its own OPTIONS BUILD_SHARED_LIBS=..., or -D BUILD_SHARED_LIBS=... for all")
  endif()
endfunction()


# px wrapper target of the imported dep `qualified`.
function(__px_dep_wrapper out qualified)
  string(REPLACE "::" "_" id "${qualified}")
  set(${out} __px_dep_${id} PARENT_SCOPE)
endfunction()


#-------------------------------------------------------------------------------
# Internals
#-------------------------------------------------------------------------------

# A later import of a configured repo: OPTIONS or a BUILD_TYPE (`build_type`,
# empty: none given) other than its first import's would be silently
# ignored, so warned (the same ones, from nested px projects importing one
# dep each, are fine).
function(__px_check_reimport qualified fetch_id options build_type)
  get_property(first GLOBAL PROPERTY __px_configured_${fetch_id})
  get_property(first_options GLOBAL PROPERTY __px_options_${fetch_id})
  get_property(first_build_type GLOBAL PROPERTY __px_build_type_${fetch_id})
  set(ignored "")
  set(extra "${options}")
  if(first_options)
    list(REMOVE_ITEM extra ${first_options})
  endif()
  if(extra)
    list(JOIN extra " " extra)
    list(APPEND ignored "OPTIONS ${extra}")
  endif()
  if(build_type AND NOT build_type STREQUAL first_build_type)
    if(first_build_type STREQUAL "")
      set(first_build_type "the project's")
    endif()
    list(APPEND ignored "BUILD_TYPE '${build_type}' (it builds as ${first_build_type})")
  endif()
  if(ignored)
    list(JOIN ignored ", " ignored)
    px_log_warning("px_import_dependency(${qualified}): its repo is already configured, by the "
      "import of ${first}, so this one's ${ignored} can't apply. Give them to that first import.")
  endif()
endfunction()


# px_find_dependency's find_package arguments; empty when the target is
# already there (a parent px project found it).
function(__px_find_dependency_args out target)
  cmake_parse_arguments(ARG "OPTIONAL" "PACKAGE;VERSION" "COMPONENTS;COMPILERS" ${ARGN})
  set(${out} "" PARENT_SCOPE)
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    px_log_fatal("px_find_dependency(${target}): unknown arguments '${ARG_UNPARSED_ARGUMENTS}'")
  endif()
  if(NOT target MATCHES "^([^:$<>]+)(::[^:$<>]+)?$")
    px_log_fatal("px_find_dependency: first arg must be the package's target (ns::name), got '${target}'")
  endif()
  set(package ${CMAKE_MATCH_1})
  if(ARG_PACKAGE)
    set(package ${ARG_PACKAGE})
  endif()
  __px_check_compilers("px_find_dependency(${target})" ${ARG_COMPILERS})
  get_property(seen GLOBAL PROPERTY __px_system_${target} SET)
  if(TARGET ${target} AND seen)
    px_log_status("Already found -> ${target}")
    return()
  endif()
  set(args ${package} ${ARG_VERSION} QUIET)
  if(ARG_COMPONENTS)
    list(APPEND args COMPONENTS ${ARG_COMPONENTS})
  endif()
  set(${out} ${args} PARENT_SCOPE)
endfunction()


# After px_find_dependency's find_package, in its scope (<package>_FOUND,
# _VERSION, _DIR, _CONSIDERED_*). The installed config's find_dependency is
# keyed by the target (__px_system_<target>, alias resolved).
function(__px_register_system target)
  cmake_parse_arguments(ARG "OPTIONAL" "PACKAGE;VERSION" "COMPONENTS;COMPILERS" ${ARGN})
  string(REGEX REPLACE "::.*" "" ns "${target}")
  set(package ${ns})
  if(ARG_PACKAGE)
    set(package ${ARG_PACKAGE})
  endif()
  set(request "${package}")
  if(ARG_VERSION)
    string(APPEND request " ${ARG_VERSION}+")
  endif()
  if(ARG_COMPONENTS)
    list(JOIN ARG_COMPONENTS " " components)
    string(APPEND request " (${components})")
  endif()

  if(NOT TARGET ${target})
    if(${package}_FOUND)
      get_directory_property(imported IMPORTED_TARGETS)
      # Its own, else all: they may have another name (glfw3's glfw).
      set(of_ns ${imported})
      list(FILTER of_ns INCLUDE REGEX "^${ns}::")
      set(which "Its targets")
      if(of_ns)
        set(imported ${of_ns})
        set(which "Its ${ns}:: targets")
      endif()
      list(JOIN imported ", " imported)
      if(NOT imported)
        set(imported "none")
      endif()
      px_log_fatal("px_find_dependency(${target}): ${request} found (${${package}_DIR}), but it has "
        "no ${target}. ${which}: ${imported}. Missing COMPONENTS?")
    endif()
    if(ARG_OPTIONAL)
      px_log_status("Not found, OPTIONAL -> ${target} (${request})")
      return()
    endif()
    set(considered "")
    if(${package}_CONSIDERED_VERSIONS)
      set(versions ${${package}_CONSIDERED_VERSIONS})
      list(REMOVE_DUPLICATES versions)
      list(JOIN versions ", " versions)
      list(JOIN ${package}_CONSIDERED_CONFIGS ", " configs)
      set(considered " Found only ${versions} (${configs}).")
    endif()
    px_log_fatal("px_find_dependency(${target}): ${request} not found.${considered} Install it, or "
      "point CMAKE_PREFIX_PATH (or ${package}_DIR) at it, e.g. with a user preset; vcpkg and "
      "Conan: their toolchain file (docs/dependencies.md)")
  endif()

  # Its targets are those of the version loaded first; a second find_package only
  # changes the variables.
  if(NOT "${${package}_VERSION}" STREQUAL "")
    get_property(loaded DIRECTORY PROPERTY __px_loaded_${package})
    if(loaded AND NOT loaded VERSION_EQUAL "${${package}_VERSION}")
      # Else the next configure finds this one first, and works here only.
      unset(${package}_DIR CACHE)
      px_log_fatal("px_find_dependency(${target}): ${request} is ${${package}_VERSION} here, but ${package} ${loaded} "
        "is loaded by a px_find_dependency before. Give that one the same VERSION")
    endif()
    set_property(DIRECTORY PROPERTY __px_loaded_${package} "${${package}_VERSION}")
  endif()

  get_target_property(real ${target} ALIASED_TARGET)
  if(NOT real)
    set(real ${target})
  endif()
  string(REPLACE ";" "," components "${ARG_COMPONENTS}")
  set_property(GLOBAL PROPERTY __px_system_${real} "${package}|${ARG_VERSION}|${components}")
  set_property(GLOBAL APPEND PROPERTY __px_dep_names ${target})
  set_property(GLOBAL PROPERTY __px_system_${target} "${package}|${ARG_VERSION}|${components}")
  set(found "${package}")
  if(DEFINED ${package}_VERSION AND NOT "${${package}_VERSION}" STREQUAL "")
    string(APPEND found " ${${package}_VERSION}")
  endif()
  if(${package}_DIR)
    string(APPEND found ", ${${package}_DIR}")
  endif()
  px_log_status("System -> ${target} (${found})")
  __px_check_build_type(${real} ${target} ${package} "${${package}_DIR}")
endfunction()


# A package installed for other build types only: its include dirs are each
# behind a $<CONFIG:...>, none this build's, so it gives nothing: a header not
# found or, with another copy in the system's dirs, undefined symbols. Conan's
# are so. Any other expression in them, or a multi-config generator: nothing said.
# Nor of a target with a file: CMake takes the build type it has, $<CONFIG> too.
function(__px_check_build_type real target package dir)
  get_target_property(dirs ${real} INTERFACE_INCLUDE_DIRECTORIES)
  get_target_property(type ${real} TYPE)
  if(__px_multi_config OR NOT CMAKE_BUILD_TYPE OR NOT dirs OR NOT type STREQUAL "INTERFACE_LIBRARY")
    return()
  endif()
  set(one "\\$<\\$<CONFIG:([^<>]*)>:[^<>]*>")
  string(REGEX REPLACE "${one}" "" left "${dirs}")
  string(REPLACE ";" "" left "${left}")
  if(NOT left STREQUAL "")
    return()
  endif()
  string(REGEX MATCHALL "CONFIG:[^<>]*" types "${dirs}")
  list(TRANSFORM types REPLACE "CONFIG:" "")
  string(REPLACE "," ";" types "${types}")
  list(REMOVE_DUPLICATES types)
  # Those it stands for too: CMAKE_MAP_IMPORTED_CONFIG_<type>.
  string(TOUPPER "${CMAKE_BUILD_TYPE}" wanted)
  get_target_property(mapped ${real} MAP_IMPORTED_CONFIG_${wanted})
  if(mapped)
    string(TOUPPER "${mapped}" mapped)
    list(APPEND wanted ${mapped})
  endif()
  foreach(type IN LISTS types)
    string(TOUPPER "${type}" upper)
    if(upper IN_LIST wanted)
      return()
    endif()
  endforeach()
  list(JOIN types ", " types)
  if(dir)
    set(dir " (${dir})")
  endif()
  # One line, which `px add --system` shows from the configure log.
  __px_log_msg(NOTICE "px: maybe: ${target}${dir} is installed for ${types}, not for ${CMAKE_BUILD_TYPE}, this build's type: "
    "the build gets neither its headers nor its libraries. If ${package} comes from Conan: conan install again, with -s build_type=${CMAKE_BUILD_TYPE}")
endfunction()


# `call`: the call, for messages (px_import_dependency(fmt::fmt)).
function(__px_check_compilers call)
  foreach(floor IN LISTS ARGN)
    if(NOT floor MATCHES "^([A-Za-z]+)=([0-9.]+)$")
      px_log_fatal("${call}: COMPILERS must be ID=VERSION, got: ${floor}")
    endif()
    if(CMAKE_MATCH_1 STREQUAL CMAKE_CXX_COMPILER_ID AND CMAKE_CXX_COMPILER_VERSION VERSION_LESS CMAKE_MATCH_2)
      px_log_fatal("${call}: needs ${CMAKE_MATCH_1} ${CMAKE_MATCH_2}+, found ${CMAKE_CXX_COMPILER_VERSION}")
    endif()
  endforeach()
endfunction()


# CACHE FORCE: the only way to override the dep's own cache entries before its
# add_subdirectory (CMAKE_ARGS doesn't apply there).
function(__px_set_options)
  foreach(opt IN LISTS ARGN)
    if(NOT opt MATCHES "^([^=]+)=(.*)$")
      px_log_fatal("px_import_dependency: OPTIONS must be KEY=VALUE, got: ${opt}")
    endif()
    set(${CMAKE_MATCH_1} "${CMAKE_MATCH_2}" CACHE STRING "" FORCE)
  endforeach()
endfunction()


# Makes `src` hold `url`@`tag` + `patch`, fetching only when its stamp differs.
# `submodules`: empty (all), OFF or paths.
function(__px_sync_source out qualified ns url tag patch submodules fetch_id src)
  # The URL, not just fetch_id: that drops the host (github vs gitlab org/repo).
  set(stamp "${url}@${tag}")
  # Only when set: stamps from before SUBMODULES stay valid (the default's
  # missing submodules are fetched into the checkout below).
  if(submodules)
    list(JOIN submodules "," joined)
    string(APPEND stamp " submodules:${joined}")
  endif()
  if(patch)
    # An edited patch reconfigures, which re-fetches and applies it.
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${patch})
    set(hashes "")
    foreach(patch_file IN LISTS patch)
      file(SHA1 "${patch_file}" hash)
      list(APPEND hashes ${hash})
    endforeach()
    list(JOIN hashes "," hashes)
    string(APPEND stamp " patch:${hashes}")
  endif()

  # Nested px projects: a second TAG would swap sources under the first build.
  get_property(seen GLOBAL PROPERTY __px_fetched_${fetch_id})
  if(seen)
    if(NOT seen STREQUAL stamp)
      px_log_warning("px_import_dependency(${qualified}): already imported as ${seen}, ignoring ${stamp}")
    endif()
    set(${out} "Already imported -> ${qualified}" PARENT_SCOPE)
    return()
  endif()
  set_property(GLOBAL PROPERTY __px_fetched_${fetch_id} "${stamp}")
  __px_locked_commit(locked "${url}@${tag}")

  # Build dirs configured at once share PX_DEPS_DIR.
  if(NOT IS_DIRECTORY "${PX_DEPS_DIR}")
    # Made by px: ignored by git, whatever repo it lands in (a plain parent's
    # has no .deps/ in its .gitignore). As in cmake/px/px.cmake and px's CLI.
    file(WRITE "${PX_DEPS_DIR}/.gitignore" "*\n")
  endif()
  file(LOCK "${PX_DEPS_DIR}/${fetch_id}.lock" GUARD FUNCTION TIMEOUT 600 RESULT_VARIABLE lock_rc)
  if(NOT lock_rc EQUAL 0)
    px_log_fatal("px_import_dependency(${qualified}): cannot lock ${fetch_id}: ${lock_rc}")
  endif()

  # Stamp file: the stamp, then the fetched commit.
  set(stamp_file "${PX_DEPS_DIR}/${fetch_id}.stamp")
  set(old "")
  set(commit "")
  if(EXISTS "${stamp_file}" AND IS_DIRECTORY "${src}")
    file(STRINGS "${stamp_file}" old_lines)
    list(POP_FRONT old_lines old commit)
  endif()
  if(old STREQUAL stamp AND commit AND (NOT locked OR commit STREQUAL locked))
    __px_warn_if_dirty("${src}" ${qualified} ${fetch_id})
    __px_lock_record(${qualified} "${url}@${tag}" ${commit})
    set(status "From cache -> ${qualified}")
    # A checkout from a px that fetched no submodules gets them now.
    if(NOT submodules AND EXISTS "${src}/.gitmodules")
      __px_submodules_missing(missing "${src}")
      if(missing)
        __px_fetch_submodules(${qualified} "${url}" "" "${src}" OFF)
        set(status "Submodules fetched -> ${qualified}")
      endif()
    endif()
    __px_submodules_note(note "${src}")
    set(${out} "${status}${note}" PARENT_SCOPE)
    return()
  endif()

  set(ref "${tag}")
  if(locked)
    set(ref ${locked})
  endif()
  __px_check_clean("${src}" ${ns} ${fetch_id})
  __px_fetch_source(new_commit ${qualified} "${url}" "${ref}" "${tag}" "${patch}" "${submodules}"
    ${fetch_id} "${src}")
  file(WRITE "${stamp_file}" "${stamp}\n${new_commit}\n")
  file(REMOVE "${PX_DEPS_DIR}/${fetch_id}.own")
  set_property(GLOBAL PROPERTY __px_fresh_${fetch_id} ON)
  __px_lock_record(${qualified} "${url}@${tag}" ${new_commit})
  if(old STREQUAL stamp AND commit)
    set(status "Updated (${commit} => ${new_commit}, deps.lock) -> ${qualified}")
  elseif(old)
    set(status "Updated (${old} => ${stamp}) -> ${qualified}")
  else()
    set(status "From fetch -> ${qualified}")
  endif()
  __px_mirror_url(fetch_url "${url}")
  if(NOT fetch_url STREQUAL url)
    string(APPEND status "  (mirror: ${fetch_url})")
  endif()
  __px_submodules_note(note "${src}")
  set(${out} "${status}${note}" PARENT_SCOPE)
endfunction()


# The commit deps.lock holds for `source` (URL@TAG), or empty.
function(__px_locked_commit out source)
  get_property(lines GLOBAL PROPERTY __px_lock)
  foreach(line IN LISTS lines)
    string(REPLACE " " ";" fields "${line}")
    list(LENGTH fields len)
    if(len EQUAL 3)
      list(GET fields 1 locked_source)
      if(locked_source STREQUAL source)
        list(GET fields 2 commit)
        set(${out} ${commit} PARENT_SCOPE)
        return()
      endif()
    endif()
  endforeach()
  set(${out} "" PARENT_SCOPE)
endfunction()


function(__px_lock_record qualified source commit)
  set_property(GLOBAL APPEND PROPERTY __px_lock_out "${qualified} ${source} ${commit}")
endfunction()


# Deferred to the end of the top-level configure: nested px projects import
# their deps after the parent's deps.cmake. Rewritten only when it changes.
function(__px_write_lock file)
  set(__px_deferred ON)
  get_property(lines GLOBAL PROPERTY __px_lock_out)
  if(NOT lines AND NOT EXISTS "${file}")
    return()
  endif()
  list(SORT lines)
  list(JOIN lines "\n" lines)
  string(CONCAT content
    "# The commit each dep's URL@TAG resolved to, written by px: commit it.\n"
    "# `px update <dependency>` moves one to a newer release, or its branch's last commit.\n"
    "format 1\n"
    "${lines}\n")
  set(old "")
  if(EXISTS "${file}")
    file(READ "${file}" old)
  endif()
  if(NOT old STREQUAL content)
    # px_post_project() forbids source writes after it; this is the one px makes.
    set(CMAKE_DISABLE_SOURCE_CHANGES OFF)
    file(WRITE "${file}" "${content}")
  endif()
endfunction()


# EXCLUDE_FROM_ALL: deps build only when linked, and their install rules run
# only when px_setup_export adds them.
# OPTIONS the dep never reads (GLM_INSTALL for GLM_BUILD_INSTALL): warned, with
# those it declares that look like it. By its files' text, those of the deps it
# fetches, and CMake's find modules (OPENSSL_USE_STATIC_LIBS). One made of
# variables (${PROJECT_NAME}_INSTALL) counts as any name with that end or start.
function(__px_check_options qualified fetch_id src tag)
  set(names "")
  foreach(opt IN LISTS ARGN)
    string(REGEX REPLACE "=.*" "" name "${opt}")
    if(name MATCHES "^[A-Za-z0-9_]+$" AND NOT name MATCHES "^(CMAKE|PX|CPACK|FETCHCONTENT)_|^BUILD_(SHARED_LIBS|TESTING)$")
      list(APPEND names "${name}")
    endif()
  endforeach()
  # Read once for each set of them that is right.
  set(key "${tag}|${names}")
  if(NOT names OR "$CACHE{__px_options_read_${fetch_id}}" STREQUAL key)
    return()
  endif()
  set(unread ${names})
  set(declared "")
  file(GLOB_RECURSE files "${src}/CMakeLists.txt" "${src}/*.cmake" "${src}/*.cmake.in"
    "${CMAKE_BINARY_DIR}/_deps/*-src/CMakeLists.txt" "${CMAKE_BINARY_DIR}/_deps/*-src/*.cmake")
  file(GLOB modules "${CMAKE_ROOT}/Modules/Find*.cmake")
  foreach(file IN LISTS files modules)
    if(NOT unread)
      break()
    endif()
    file(READ "${file}" text)
    string(REGEX REPLACE "(^|\n)[ \t]*#[^\n]*" "\\1" text "${text}")
    # Not list syntax.
    string(REGEX REPLACE "[][;]" " " text "${text}")
    set(left "")
    foreach(name IN LISTS unread)
      if(NOT text MATCHES "(^|[^A-Za-z0-9_])${name}([^A-Za-z0-9_]|$)")
        list(APPEND left "${name}")
      endif()
    endforeach()
    set(unread ${left})
    if(NOT file IN_LIST modules)
      string(REGEX MATCHALL "[A-Za-z0-9_]*\\\${[A-Za-z0-9_]+}[A-Za-z0-9_]*" made "${text}")
      list(REMOVE_DUPLICATES made)
      foreach(item IN LISTS made)
        string(REGEX MATCH "^([A-Za-z0-9_]*)\\\${[^}]*}(.*)$" item "${item}")
        set(start "${CMAKE_MATCH_1}")
        set(end "${CMAKE_MATCH_2}")
        # An affix that says something: FOO_, _INSTALL.
        if(start MATCHES "[A-Za-z0-9]_$" OR end MATCHES "^_[A-Za-z0-9]")
          list(FILTER unread EXCLUDE REGEX "^${start}.+${end}$")
        endif()
      endforeach()
      string(REGEX MATCHALL "(option|OPTION|cmake_dependent_option|CMAKE_DEPENDENT_OPTION)[ \t]*\\([ \t\n]*[A-Za-z0-9_]+|(set|SET)[ \t]*\\([ \t]*[A-Za-z0-9_]+[^()\n]* CACHE " calls "${text}")
      foreach(call IN LISTS calls)
        string(REGEX REPLACE "^[^(]*\\([ \t\n]*([A-Za-z0-9_]+).*$" "\\1" call "${call}")
        list(APPEND declared "${call}")
      endforeach()
    endif()
  endforeach()
  if(NOT unread)
    set(__px_options_read_${fetch_id} "${key}" CACHE INTERNAL "")
    return()
  endif()
  list(REMOVE_DUPLICATES declared)
  foreach(name IN LISTS unread)
    string(TOUPPER "${name}" words)
    string(REPLACE "_" ";" words "${words}")
    set(best 0)
    set(near "")
    foreach(option IN LISTS declared)
      string(TOUPPER "${option}" others)
      string(REPLACE "_" ";" others "${others}")
      set(score 0)
      foreach(word IN LISTS words)
        if(word IN_LIST others)
          math(EXPR score "${score} + 1")
        endif()
      endforeach()
      if(score GREATER best)
        set(best ${score})
        set(near "${option}")
      elseif(score GREATER 0 AND score EQUAL best)
        list(APPEND near "${option}")
      endif()
    endforeach()
    list(LENGTH near count)
    list(SUBLIST near 0 8 near)
    list(JOIN near ", " near)
    if(count GREATER 8)
      string(APPEND near "...")
    endif()
    set(hint "")
    if(near)
      set(hint " Did you mean ${near}?")
    endif()
    px_log_warning("px_import_dependency(${qualified}): OPTIONS ${name} does nothing, the dep's CMake never reads it.${hint}")
  endforeach()
endfunction()


function(__px_build_dep qualified fetch_id src build_type)
  string(TOUPPER "${fetch_id}" upper_id)
  set(FETCHCONTENT_SOURCE_DIR_${upper_id} "${src}")
  FetchContent_Declare(${fetch_id} SOURCE_DIR "${src}" SYSTEM EXCLUDE_FROM_ALL)

  # Plain set(), not CACHE FORCE: the directory var set by project() would
  # shadow it, and forcing the cache can loop reconfigures.
  if(build_type)
    # MSVC links only objects of one CRT: an optimized dep of a Debug project
    # keeps the debug CRT, which its own config would swap for the release one.
    if(MSVC OR CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC")
      set(crt "${CMAKE_MSVC_RUNTIME_LIBRARY}")
      if(NOT crt)
        set(crt "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
      endif()
      string(TOLOWER "${CMAKE_BUILD_TYPE}" project_type)
      set(is_debug 0)
      if(project_type STREQUAL "debug")
        set(is_debug 1)
      endif()
      string(REPLACE "$<CONFIG:Debug>" "$<BOOL:${is_debug}>" CMAKE_MSVC_RUNTIME_LIBRARY "${crt}")
      # Deps below cmake_minimum_required(3.15) would ignore it otherwise.
      set(CMAKE_POLICY_DEFAULT_CMP0091 NEW)
    endif()
    set(CMAKE_BUILD_TYPE "${build_type}")
  endif()
  # CMake 4 rejects cmake_minimum_required() below 3.5.
  set(CMAKE_POLICY_VERSION_MINIMUM 3.10)

  # Its rules run whole in one of px's components (__px_install_dep_script):
  # unnamed ones would only add an empty "Unspecified" package to CPack's.
  set(CMAKE_INSTALL_DEFAULT_COMPONENT_NAME Development)

  get_cmake_property(cached CACHE_VARIABLES)
  foreach(var IN LISTS cached)
    set(__px_was_${var} "$CACHE{${var}}")
  endforeach()
  foreach(rule COMPILE LINK CUSTOM)
    get_property(__px_launch_${rule} GLOBAL PROPERTY RULE_LAUNCH_${rule})
  endforeach()

  # Its configure says only its errors, unless PX_DEPS_WARNINGS (CMake's own
  # deprecation notes about its CMakeLists.txt aren't message()s: they stay).
  if(PX_DEPS_WARNINGS)
    __px_log_level_to(NOTICE)
  else()
    __px_log_level_to(ERROR)
  endif()
  # Its tests stay out of the project's ctest, also when it calls
  # enable_testing() or include(CTest) itself.
  set(__px_project_include "${CMAKE_PROJECT_INCLUDE}")
  set(CMAKE_PROJECT_INCLUDE "${__px_base_dir}/utils/dep_project.cmake")
  get_cmake_property(components_before COMPONENTS)
  FetchContent_MakeAvailable(${fetch_id})
  # Not the project's packages (configs/package.cmake).
  get_cmake_property(components COMPONENTS)
  list(REMOVE_ITEM components ${components_before})
  set_property(GLOBAL APPEND PROPERTY __px_dep_components ${components})
  # One an earlier configure wrote stays, and ctest reads it.
  file(REMOVE "${${fetch_id}_BINARY_DIR}/CTestTestfile.cmake")
  __px_record_own_changes("${src}" ${fetch_id})
  __px_log_level_restore()
  __px_quiet_dep("${${fetch_id}_SOURCE_DIR}")

  __px_guard_cache(${qualified})
  __px_guard_launchers(${qualified})
  set(${fetch_id}_BINARY_DIR "${${fetch_id}_BINARY_DIR}" PARENT_SCOPE)
endfunction()


# The dep's compiled targets, after its add:
# - out of compile_commands.json: deps' sources would be indexed by clangd
#   too, and their headers resolve through own targets' flags anyway. On the
#   targets, as a dep's CMake (a px project's px_post_project) can turn the
#   variable back on.
# - no compiler warnings (PX_DEPS_WARNINGS shows them): not the project's to
#   fix. -isystem only covers its headers in own targets. MSVC lets a later
#   /W4 override /w, with a D9025 per file that no flag silences: the dep's
#   own warning levels go first.
function(__px_quiet_dep dir)
  # No CMakeLists.txt: FetchContent added no directory (header-only deps).
  if(NOT EXISTS "${dir}/CMakeLists.txt")
    return()
  endif()
  get_property(targets DIRECTORY "${dir}" PROPERTY BUILDSYSTEM_TARGETS)
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    if(type MATCHES "^(INTERFACE_LIBRARY|UTILITY)$")
      continue()
    endif()
    set_target_properties(${target} PROPERTIES EXPORT_COMPILE_COMMANDS OFF)
    if(type STREQUAL "EXECUTABLE")
      set_property(GLOBAL APPEND PROPERTY __px_dep_exes ${target})
    endif()
    # MSVC's STL annotates containers under ASan and the linker refuses to
    # mix annotated objects with plain ones (LNK2038 'annotate_string'):
    # deps build without ASan, so annotated without it (their calls go to
    # the STL's no-op defaults), and own code keeps its container checks.
    if(MSVC AND PX_ENABLE_ASAN)
      target_compile_definitions(${target} PRIVATE _ANNOTATE_STRING _ANNOTATE_VECTOR _ANNOTATE_OPTIONAL)
    endif()
    if(PX_DEPS_WARNINGS)
      continue()
    endif()
    if(MSVC)
      get_target_property(options ${target} COMPILE_OPTIONS)
      if(options)
        # Delimiters kept; again until none is left (adjacent ones share one).
        set(before "")
        while(NOT options STREQUAL before)
          set(before "${options}")
          string(REGEX REPLACE "(^|[;:, ])[-/](W[0-4]|Wall|WX)([;>, ]|$)" "\\1\\3" options "${options}")
        endwhile()
        # Leftover blanks: an empty item, or "$<...: >" passing " " as a flag.
        string(REGEX REPLACE " +([;>]|$)" "\\1" options "${options}")
        list(REMOVE_ITEM options "")
        set_target_properties(${target} PROPERTIES COMPILE_OPTIONS "${options}")
      endif()
      target_compile_options(${target} PRIVATE "$<$<COMPILE_LANGUAGE:C,CXX>:/w>")
    else()
      # Not to other languages: NASM's -w takes the next argument.
      target_compile_options(${target} PRIVATE "$<$<COMPILE_LANGUAGE:C,CXX,OBJC,OBJCXX,ASM>:-w>")
    endif()
  endforeach()
  get_property(subdirs DIRECTORY "${dir}" PROPERTY SUBDIRECTORIES)
  foreach(subdir IN LISTS subdirs)
    __px_quiet_dep("${subdir}")
  endforeach()
endfunction()


# Cache entries outlive the dep's directory and reach every target, later
# configures too: libwebm's CACHE FORCE of CMAKE_CXX_FLAGS gave the whole
# project -std=c++11. Ones it changed (__px_was_<var>, from the caller) are
# restored, new CMAKE_* ones own targets would read are removed: its own
# targets then build without them too, but for those a target copies when
# it's made. Skipped: STATIC entries, INTERNAL ones own targets don't read
# (CMake's and the dep's bookkeeping), and find results (were *-NOTFOUND).
function(__px_guard_cache qualified)
  set(own_target_vars
    "CMAKE_(C|CXX)_(STANDARD|STANDARD_REQUIRED|EXTENSIONS|VISIBILITY_PRESET|CLANG_TIDY|CPPCHECK|CPPLINT|INCLUDE_WHAT_YOU_USE|COMPILER_LAUNCHER|LINKER_LAUNCHER)"
    "CMAKE_VISIBILITY_INLINES_HIDDEN" "CMAKE_[A-Z_]*POSTFIX" "CMAKE_INTERPROCEDURAL_OPTIMIZATION(_[A-Z]+)?"
    "CMAKE_POSITION_INDEPENDENT_CODE" "CMAKE_(RUNTIME|LIBRARY|ARCHIVE)_OUTPUT_DIRECTORY(_[A-Z]+)?"
    "CMAKE_MSVC_RUNTIME_LIBRARY" "CMAKE_COMPILE_WARNING_AS_ERROR" "CMAKE_CXX_SCAN_FOR_MODULES"
    "CMAKE_UNITY_BUILD(_BATCH_SIZE)?" "CMAKE_LINKER_TYPE" "CMAKE_LINK_WHAT_YOU_USE" "CMAKE_AUTO(MOC|UIC|RCC)"
    "CMAKE_(INSTALL_RPATH(_USE_LINK_PATH)?|BUILD_RPATH|BUILD_WITH_INSTALL_RPATH|SKIP_(BUILD_|INSTALL_)?RPATH)"
    "CMAKE_JOB_POOL_(COMPILE|LINK)")
  list(JOIN own_target_vars "|" own_target_vars)
  get_cmake_property(now CACHE_VARIABLES)
  set(touched "")
  # Most entries are unchanged: their value is compared first, the type only
  # read for the rest: half the cost with thousands of entries (30 deps, 5000
  # entries: 0.7 s instead of 1.5 s).
  foreach(var IN LISTS now)
    if(DEFINED __px_was_${var})
      if("$CACHE{${var}}" STREQUAL "${__px_was_${var}}")
        continue()
      endif()
      set(was "${__px_was_${var}}")
      if(was MATCHES "-NOTFOUND$")
        continue()
      endif()
      get_property(type CACHE ${var} PROPERTY TYPE)
      if(NOT type STREQUAL "STATIC" AND (NOT type STREQUAL "INTERNAL" OR var MATCHES "^(${own_target_vars})$"))
        get_property(help CACHE ${var} PROPERTY HELPSTRING)
        if(type STREQUAL "UNINITIALIZED")
          set(type STRING)
        endif()
        set(${var} "${was}" CACHE ${type} "${help}" FORCE)
        list(APPEND touched ${var})
      endif()
    elseif(var MATCHES "^(${own_target_vars})$")
      get_property(type CACHE ${var} PROPERTY TYPE)
      if(type STREQUAL "STATIC")
        continue()
      endif()
      # An empty one (assimp's CMAKE_DEBUG_POSTFIX "") changes no target:
      # removed without a warning the project couldn't act on.
      if(NOT "$CACHE{${var}}" STREQUAL "")
        list(APPEND touched ${var})
      endif()
      unset(${var} CACHE)
    elseif(var MATCHES "^CPACK_")
      # Its package's settings (spdlog's CPACK_GENERATOR), not the project's.
      # No warning: they change nothing it builds.
      unset(${var} CACHE)
    endif()
  endforeach()
  if(touched)
    list(JOIN touched ", " touched)
    px_log_warning("px_import_dependency(${qualified}): its CMake set cache entries that would reach "
      "every target, so px undid them (its own targets may build without them too): ${touched}. "
      "If it needs them, set them in a PATCH of its own CMakeLists.txt, without CACHE.")
  endif()
endfunction()


# RULE_LAUNCH_* are global: assimp's ccache there would run for every target,
# against PX_COMPILER_CACHE=none and on top of px's own launcher. What it
# changed (__px_launch_<rule>, from the caller) is restored, for its own targets
# too: CMAKE_<LANG>_COMPILER_LAUNCHER still reaches them. No warning for a
# compiler cache, which px picks itself.
function(__px_guard_launchers qualified)
  set(dropped "")
  foreach(rule COMPILE LINK CUSTOM)
    get_property(now GLOBAL PROPERTY RULE_LAUNCH_${rule})
    if("${now}" STREQUAL "${__px_launch_${rule}}")
      continue()
    endif()
    set_property(GLOBAL PROPERTY RULE_LAUNCH_${rule} "${__px_launch_${rule}}")
    if(NOT "${now}" MATCHES "^(.*[/\\\\])?s?ccache(\\.exe)?([ ;]|$)")
      list(APPEND dropped "RULE_LAUNCH_${rule} '${now}'")
    endif()
  endforeach()
  if(dropped)
    list(JOIN dropped ", " dropped)
    px_log_warning("px_import_dependency(${qualified}): its CMake set global launchers that would run for "
      "every target, so px undid them (its own targets build without them too): ${dropped}. "
      "If you need them, set CMAKE_<LANG>_COMPILER_LAUNCHER for the whole project.")
  endif()
endfunction()


# INCLUDE_DIR left out: the one dir of the dep's checkout its target has in
# its build interface, or, when it has none, the first target it links that
# has (glm::glm's glm-header-only). None or several: fatal, asking for it.
function(__px_dep_include_dir out qualified real src)
  set(dirs "")
  if(real)
    file(REAL_PATH "${src}" root)
    # LINK_ONLY: a STATIC lib's private links, whose headers aren't its own.
    __px_link_closure(targets INTERFACE_LINK_LIBRARIES "(INSTALL_INTERFACE|LINK_ONLY)" ${real})
    foreach(target IN LISTS targets)
      get_target_property(value ${target} INTERFACE_INCLUDE_DIRECTORIES)
      if(NOT value)
        continue()
      endif()
      string(REGEX REPLACE "\\$<INSTALL_INTERFACE:([^<>]|\\$<[^<>]*>)*>" "" value "${value}")
      # googletest's dirs, one $<BUILD_INTERFACE:> with them all.
      string(REPLACE "$<SEMICOLON>" ";" value "${value}")
      string(REGEX REPLACE "\\$<BUILD_INTERFACE:|>" "" value "${value}")
      foreach(dir IN LISTS value)
        if(NOT IS_ABSOLUTE "${dir}" OR NOT IS_DIRECTORY "${dir}")
          continue()
        endif()
        file(REAL_PATH "${dir}" dir)
        cmake_path(IS_PREFIX root "${dir}" NORMALIZE own)
        if(own)
          cmake_path(RELATIVE_PATH dir BASE_DIRECTORY "${root}")
          list(APPEND dirs "${dir}")
        endif()
      endforeach()
      if(dirs)
        break()
      endif()
    endforeach()
    list(REMOVE_DUPLICATES dirs)
  endif()
  list(LENGTH dirs count)
  if(NOT count EQUAL 1)
    if(NOT real)
      set(why "the dep has no target to take it from")
    elseif(count EQUAL 0)
      set(why "its target ${real} declares no include dir in the dep's checkout")
    else()
      list(JOIN dirs ", " dirs)
      set(why "its target ${real} declares several (${dirs})")
    endif()
    px_log_fatal("px_import_dependency(${qualified}): couldn't infer INCLUDE_DIR, ${why}. "
      "Set it, relative to the repo root (\".\" is the root).")
  endif()
  set(${out} "${dirs}" PARENT_SCOPE)
endfunction()


# Wrapper target (__px_dep_wrapper) for px_make_* DEPS: INCLUDE_DIR include, DEFINES and
# the dep's own target, if any (`out`: its name, empty for headers only).
# __px_dep_* properties tell px_setup_export how to install it.
function(__px_add_dependency out qualified ns name package src bin subdir defines build_type install_headers)
  __px_dep_wrapper(wrapper ${qualified})
  if(TARGET ${wrapper})
    get_target_property(linked ${wrapper} __px_dep_target)
    set(${out} "${linked}" PARENT_SCOPE)
    return()
  endif()

  __px_dep_target(real ${qualified} ${ns} ${name} ${package} "${src}")
  set(${out} "${real}" PARENT_SCOPE)
  # A lib of a nested px project: it brings its include dirs, and the project
  # its package (__px_install_nested_package).
  set(nested "")
  if(real)
    get_target_property(aliased ${real} ALIASED_TARGET)
    if(NOT aliased)
      set(aliased ${real})
    endif()
    get_property(projects GLOBAL PROPERTY __px_nested_projects)
    foreach(project IN LISTS projects)
      get_property(own GLOBAL PROPERTY __px_export_${project})
      if(aliased IN_LIST own)
        set(nested ${project})
      endif()
    endforeach()
  endif()
  set(own_dirs OFF)
  if("${subdir}" STREQUAL "" AND nested)
    set(own_dirs ON)
    set(subdir .)
  elseif("${subdir}" STREQUAL "")
    __px_dep_include_dir(subdir ${qualified} "${real}" "${src}")
  elseif(NOT IS_DIRECTORY "${src}/${subdir}")
    # Its own target may still bring the right dirs.
    set(why "px_import_dependency(${qualified}): no INCLUDE_DIR ${subdir} in the dep's sources (${src})")
    if(real)
      px_log_warning("${why}")
    else()
      px_log_fatal("${why}")
    endif()
  endif()

  # REAL_PATH: a symlinked include dir (asio) would install as the link.
  file(REAL_PATH "${src}/${subdir}" headers)
  foreach(item IN LISTS ARGN)
    # Listed, not EXISTS: that takes another case on Windows and macOS.
    set(there OFF)
    if(NOT IS_ABSOLUTE "${item}" AND NOT item MATCHES "(^|/)\\.\\.?(/|$)")
      string(REGEX REPLACE "/+$" "" path "${headers}/${item}")
      cmake_path(GET path PARENT_PATH parent)
      cmake_path(GET path FILENAME name)
      file(GLOB names RELATIVE "${parent}" "${parent}/*")
      if(name IN_LIST names)
        set(there ON)
      endif()
    endif()
    if(NOT there)
      px_log_fatal("px_import_dependency(${qualified}): INSTALL_HEADERS takes dirs or files in its INCLUDE_DIR (${headers}), got '${item}'")
    endif()
  endforeach()
  string(REPLACE "__px_" "" export_name ${wrapper})
  add_library(${wrapper} INTERFACE)
  set_target_properties(${wrapper} PROPERTIES
    __px_dep_target "${real}"
    EXPORT_NAME ${export_name}
    __px_dep_name ${qualified}
    __px_dep_source "${src}"
    __px_dep_include_dir "${subdir}"
    __px_dep_headers "${headers}"
    __px_dep_headers_only "${ARGN}")
  # SYSTEM: FetchContent's SYSTEM doesn't cover a target in our directory.
  if(NOT own_dirs)
    target_include_directories(${wrapper} SYSTEM INTERFACE "$<BUILD_INTERFACE:${headers}>")
  endif()
  target_compile_definitions(${wrapper} INTERFACE ${defines})

  # A header-only dep linking nothing needs nothing from its own package:
  # px installs its headers, so its install rules (often off as a
  # subproject: "not in any export set" at generate) don't matter. Its
  # compile requirements go along.
  if(real AND NOT install_headers)
    get_target_property(aliased ${real} ALIASED_TARGET)
    if(NOT aliased)
      set(aliased ${real})
    endif()
    get_target_property(type ${aliased} TYPE)
    get_target_property(links ${aliased} INTERFACE_LINK_LIBRARIES)
    if(type STREQUAL "INTERFACE_LIBRARY" AND NOT links AND NOT nested)
      set(install_headers ON)
      set_target_properties(${wrapper} PROPERTIES __px_dep_headers_auto ON)
      foreach(prop INTERFACE_COMPILE_DEFINITIONS INTERFACE_COMPILE_OPTIONS INTERFACE_COMPILE_FEATURES)
        get_target_property(value ${aliased} ${prop})
        if(value)
          set_property(TARGET ${wrapper} APPEND PROPERTY ${prop} "$<INSTALL_INTERFACE:${value}>")
        endif()
      endforeach()
    endif()
  endif()

  if(real AND NOT install_headers)
    target_link_libraries(${wrapper} INTERFACE ${real})
    set(real ${aliased})
    __px_package_version(version "${bin}" ${package})
    set_target_properties(${wrapper} PROPERTIES
      __px_dep_real ${real}
      __px_dep_package "${package}"
      __px_dep_version "${version}"
      __px_dep_type ${type}
      __px_dep_install_script "${bin}/cmake_install.cmake"
      __px_dep_build_type "${build_type}")
    if(nested)
      get_property(version GLOBAL PROPERTY __px_nested_${nested})
      string(REGEX REPLACE "\\|.*" "" version "${version}")
      set_target_properties(${wrapper} PROPERTIES
        __px_dep_nested ${nested}
        __px_dep_package ${nested}
        __px_dep_version "${version}")
    endif()
    set_property(GLOBAL PROPERTY __px_dep_of_${real} ${wrapper})
  else()
    if(real)
      target_link_libraries(${wrapper} INTERFACE $<BUILD_INTERFACE:${real}>)
      get_target_property(aliased ${real} ALIASED_TARGET)
      if(NOT aliased)
        set(aliased ${real})
      endif()
      get_target_property(type ${aliased} TYPE)
      set_target_properties(${wrapper} PROPERTIES __px_dep_headers_of ${type})
    endif()
    target_include_directories(${wrapper} SYSTEM INTERFACE
      "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")
  endif()

  set_property(GLOBAL APPEND PROPERTY __px_dep_names ${qualified})
  if(NOT TARGET ${qualified})
    add_library(${qualified} ALIAS ${wrapper})
  endif()
endfunction()


# `px add`, before it writes the import: the dep in $ENV{__PX_PROBE_DEP}
# ("<keyword>;<repo>;<tag>") configured after the project's own, for its targets.
function(__px_probe_new_dep)
  if(NOT "$ENV{__PX_PROBE_SYSTEM}" STREQUAL "" AND PROJECT_IS_TOP_LEVEL)
    __px_probe_system(ON)
  endif()
  if(NOT "$ENV{__PX_PROBE_DEP}" STREQUAL "" AND PROJECT_IS_TOP_LEVEL)
    set(dep "$ENV{__PX_PROBE_DEP}")
    list(GET dep 0 keyword)
    list(GET dep 1 repo)
    list(GET dep 2 tag)
    px_import_dependency(px_add::px_add ${keyword} "${repo}" TAG "${tag}")
  endif()
endfunction()


# What the dep defines, in `out`, one per line: "target <ns>::<name>" for each
# library target, by its own ALIAS (<ns>::<ns> first) or <project>::<target>,
# those with one first; "alias <ns>::<name>" for its other names; "headers
# <include dir>" for a dep without CMake. Then configure stops: the import has
# no name yet.
# px add --system: what find_package gets for each <package>[::<target>][@<min>],
# in lines "<key> <value>", then stops. Each in a directory of its own, before
# deps.cmake: imported targets are per directory, and one another package or
# component brought would hide what this one needs. Only what isn't found so is
# looked for again after deps.cmake (last), which may set where to look.
function(__px_probe_system last)
  set(specs "$ENV{__PX_PROBE_SYSTEM}")
  set(dir "${CMAKE_BINARY_DIR}/px_probe")
  set(index 0)
  set(lines "")
  set(missing OFF)
  foreach(spec IN LISTS specs)
    math(EXPR index "${index} + 1")
    get_property(result GLOBAL PROPERTY __px_probe_${index})
    if(NOT result MATCHES "\nfound ")
      file(WRITE "${dir}/${index}/CMakeLists.txt" "__px_probe_package(${index} [[${spec}]])\n")
      add_subdirectory("${dir}/${index}" "${dir}/${index}/build${last}")
      get_property(result GLOBAL PROPERTY __px_probe_${index})
    endif()
    if(NOT result MATCHES "\nfound ")
      set(missing ON)
    endif()
    string(APPEND lines "${result}")
  endforeach()
  file(REMOVE_RECURSE "${dir}")
  if(missing AND NOT last)
    return()
  endif()
  # The names find_package knows here, for a misspelt one.
  set(dirs "")
  cmake_path(CONVERT "$ENV{CMAKE_PREFIX_PATH}" TO_CMAKE_PATH_LIST environment)
  foreach(prefix IN LISTS CMAKE_PREFIX_PATH environment CMAKE_SYSTEM_PREFIX_PATH)
    list(APPEND dirs "${prefix}/lib*/cmake/*" "${prefix}/lib/*/cmake/*" "${prefix}/share/*" "${prefix}/share/cmake/*")
  endforeach()
  # Conan's: in the prefix itself.
  list(APPEND dirs ${CMAKE_PREFIX_PATH})
  list(TRANSFORM dirs APPEND "/*[Cc]onfig.cmake")
  file(GLOB files ${dirs} "${CMAKE_ROOT}/Modules/Find*.cmake")
  foreach(dir IN LISTS CMAKE_MODULE_PATH)
    file(GLOB more "${dir}/Find*.cmake")
    list(APPEND files ${more})
  endforeach()
  foreach(file IN LISTS files)
    cmake_path(GET file FILENAME name)
    # <name>-config.cmake is found for any case of its name.
    set(key known)
    if(name MATCHES "-config\\.cmake$")
      set(key any_case)
    endif()
    string(REGEX REPLACE "^Find(.+)\\.cmake$" "\\1" name "${name}")
    string(REGEX REPLACE "(Config|-config)\\.cmake$" "" name "${name}")
    string(APPEND lines "${key} ${name}\n")
  endforeach()
  file(WRITE "$ENV{__PX_PROBE_OUT}" "${lines}")
  px_log_fatal("px add: packages listed")
endfunction()


# A component is named as its target (Qt6::Widgets), tried when the target
# isn't there without.
function(__px_probe_package index spec)
  string(REGEX MATCH "^([^:@]+)(::([^@]+))?(@(.+))?$" match "${spec}")
  set(package "${CMAKE_MATCH_1}")
  set(target "${CMAKE_MATCH_3}")
  set(min "${CMAKE_MATCH_5}")
  set(lines "package ${package}\n")
  set(dir "$CACHE{${package}_DIR}")
  find_package(${package} ${min} QUIET)
  set(found "${${package}_FOUND}")
  # Found so, without components.
  get_property(targets DIRECTORY PROPERTY IMPORTED_TARGETS)
  foreach(name IN LISTS targets)
    string(APPEND lines "plain ${name}\n")
  endforeach()
  if(target AND NOT "${package}::${target}" IN_LIST targets)
    find_package(${package} ${min} QUIET COMPONENTS ${target})
    if(${package}_FOUND AND TARGET ${package}::${target})
      set(found ON)
    endif()
  endif()
  if(found)
    string(APPEND lines "found ${${package}_VERSION}\n")
  elseif(${package}_NOT_FOUND_MESSAGE OR (NOT min AND ${package}_CONSIDERED_CONFIGS))
    list(JOIN ${package}_CONSIDERED_CONFIGS ", " configs)
    string(REGEX REPLACE "[ \t\r\n]+" " " reason "${${package}_NOT_FOUND_MESSAGE}")
    string(APPEND lines "refused ${configs}: ${reason}\n")
  elseif(min)
    # There, but older than asked for. Find modules name it in several ways.
    string(TOUPPER "${package}" upper)
    foreach(var ${package}_CONSIDERED_VERSIONS ${package}_VERSION ${package}_VERSION_STRING ${upper}_VERSION ${upper}_VERSION_STRING)
      if(${var})
        set(versions ${${var}})
        list(REMOVE_DUPLICATES versions)
        list(JOIN versions ", " versions)
        string(APPEND lines "other ${versions}\n")
        break()
      endif()
    endforeach()
  endif()
  get_property(targets DIRECTORY PROPERTY IMPORTED_TARGETS)
  if(target AND TARGET ${package}::${target})
    list(PREPEND targets ${package}::${target})
    list(REMOVE_DUPLICATES targets)
  endif()
  foreach(name IN LISTS targets)
    get_target_property(type ${name} TYPE)
    if(NOT type STREQUAL "EXECUTABLE")
      string(APPEND lines "target ${name}\n")
      # Nothing in it here (OpenSSL::applink off Windows): not offered.
      set(holds OFF)
      foreach(prop LINK_LIBRARIES INCLUDE_DIRECTORIES COMPILE_DEFINITIONS COMPILE_OPTIONS COMPILE_FEATURES
          LINK_OPTIONS LINK_DIRECTORIES SOURCES PRECOMPILE_HEADERS HEADER_SETS)
        get_target_property(value ${name} INTERFACE_${prop})
        if(value)
          set(holds ON)
          break()
        endif()
      endforeach()
      if(type STREQUAL "INTERFACE_LIBRARY" AND NOT holds)
        string(APPEND lines "empty ${name}\n")
      endif()
      # Behind one of another namespace: a piece of it, or a package it uses
      # (flat: CONAN_LIB::flat_RELEASE; not Crypto, of OpenSSL::SSL).
      string(REGEX MATCH "^.*::" namespace "${name}")
      get_target_property(value ${name} INTERFACE_LINK_LIBRARIES)
      string(REGEX MATCHALL "([A-Za-z0-9_.+-]+::)*[A-Za-z0-9_.+-]+" words "${value}")
      foreach(word IN LISTS words)
        string(REGEX MATCH "^.*::" other "${word}")
        if(word IN_LIST targets AND NOT other STREQUAL namespace)
          string(APPEND lines "inner ${word}\n")
        endif()
      endforeach()
    endif()
  endforeach()
  # Its components, when it needs one named, or for --all: the packages beside it named after it
  # (Qt6WidgetsConfig.cmake, boost_thread-config.cmake) that give a library.
  if(found AND ${package}_DIR AND (NOT TARGET ${package}::${target} OR NOT "$ENV{__PX_PROBE_ALL}" STREQUAL ""))
    cmake_path(GET ${package}_DIR PARENT_PATH beside)
    file(GLOB files "${beside}/*/*Config.cmake" "${beside}/*/*-config.cmake")
    set(parts "")
    foreach(file IN LISTS files)
      cmake_path(GET file FILENAME name)
      cmake_path(GET file PARENT_PATH part_dir)
      string(REGEX REPLACE "(Config|-config)\\.cmake$" "" name "${name}")
      string(TOLOWER "${name}" lower)
      string(TOLOWER "${package}" prefix)
      string(FIND "${lower}" "${prefix}" pos)
      string(LENGTH "${prefix}" length)
      if(pos EQUAL 0 AND NOT lower STREQUAL prefix)
        string(SUBSTRING "${name}" ${length} -1 name)
        string(REGEX REPLACE "^[_-]" "" name "${name}")
        list(APPEND parts "${name}")
        set(dir_${name} "${part_dir}")
      endif()
    endforeach()
    if(parts)
      find_package(${package} ${min} QUIET OPTIONAL_COMPONENTS ${parts})
      foreach(name IN LISTS parts)
        # A plugin's config may be in a library's dir (Qt6Gui): not a component.
        if(NOT TARGET ${package}::${name})
          continue()
        endif()
        get_target_property(type ${package}::${name} TYPE)
        if(NOT type MATCHES "^(STATIC|SHARED|INTERFACE|UNKNOWN)_LIBRARY$")
          continue()
        endif()
        string(APPEND lines "part ${package}::${name}\n")
        # Others it defines (Qt6::GuiPrivate, in Gui): as CMake writes exports.
        file(GLOB exports "${dir_${name}}/*.cmake")
        foreach(file IN LISTS exports)
          file(STRINGS "${file}" added REGEX "^[ \t]*add_library\\(${package}::[^ $]+ ")
          foreach(line IN LISTS added)
            string(REGEX MATCH "${package}::[^ ]+" line "${line}")
            if(TARGET ${line})
              get_target_property(type ${line} TYPE)
              if(type MATCHES "^(STATIC|SHARED|INTERFACE|UNKNOWN)_LIBRARY$")
                string(APPEND lines "in ${line} ${name}\n")
              endif()
            endif()
          endforeach()
        endforeach()
      endforeach()
    endif()
  endif()
  # As it was: another version's dir would be used by the lines before, here only.
  if(dir)
    set(${package}_DIR "${dir}" CACHE PATH "" FORCE)
  else()
    unset(${package}_DIR CACHE)
  endif()
  set_property(GLOBAL PROPERTY __px_probe_${index} "${lines}")
endfunction()


# For a dep that then doesn't configure: that it is fetched, and the names its
# files give (px add --keep). __px_probe_dep writes over it.
function(__px_probe_fetched src out)
  set(lines "fetched\n")
  file(GLOB files "${src}/CMakeLists.txt" "${src}/src/CMakeLists.txt" "${src}/lib/CMakeLists.txt")
  foreach(file IN LISTS files)
    __px_file_aliases(names "${src}" "${file}")
    foreach(name IN LISTS names)
      if(NOT name MATCHES "[$]")
        string(APPEND lines "guess ${name}\n")
      endif()
    endforeach()
  endforeach()
  file(WRITE "${out}" "${lines}")
endfunction()


# The <ns>::<name> aliases a dep's file makes, as written, with the variables
# that it or the root file sets to plain text (curl's ${PROJECT_NAME}::${LIB_NAME})
# replaced. Those with a variable also as they are: it may have another value
# there (a loop's, one set twice).
function(__px_file_aliases out src file)
  set(names "")
  file(STRINGS "${file}" lines REGEX "::[^ ]+[ \t]+ALIAS([ \t]|$)")
  set(sets "")
  if(lines MATCHES "[$]{")
    foreach(from "${src}/CMakeLists.txt" "${file}")
      if(NOT EXISTS "${from}")
        continue()
      endif()
      file(READ "${from}" text)
      string(REGEX MATCHALL "(^|\n)[ \t]*set[ \t]*\\([ \t]*[A-Za-z0-9_]+[ \t]+\"?[A-Za-z0-9_.+-]+\"?[ \t]*\\)" found "${text}")
      list(APPEND sets ${found})
      if(text MATCHES "(^|\n)[ \t]*project[ \t]*\\([ \t\r\n]*\"?([A-Za-z0-9_.+-]+)")
        set(var_PROJECT_NAME "${CMAKE_MATCH_2}")
      endif()
    endforeach()
    foreach(line IN LISTS sets)
      if(line MATCHES "\\([ \t]*([A-Za-z0-9_]+)[ \t]+\"?([A-Za-z0-9_.+-]+)")
        set(var_${CMAKE_MATCH_1} "${CMAKE_MATCH_2}")
      endif()
    endforeach()
  endif()
  foreach(line IN LISTS lines)
    if(NOT line MATCHES "([A-Za-z0-9_.+{}$-]+::[A-Za-z0-9_.+{}$-]+)\"?[ \t]+ALIAS")
      continue()
    endif()
    set(name "${CMAKE_MATCH_1}")
    list(APPEND names "${name}")
    string(REGEX MATCHALL "[$]{[A-Za-z0-9_]+}" used "${name}")
    foreach(ref IN LISTS used)
      string(REGEX REPLACE "[{}$]" "" var "${ref}")
      if(DEFINED var_${var})
        string(REPLACE "${ref}" "${var_${var}}" name "${name}")
      endif()
    endforeach()
    list(APPEND names "${name}")
  endforeach()
  list(REMOVE_DUPLICATES names)
  set(${out} "${names}" PARENT_SCOPE)
endfunction()


function(__px_probe_dep src out)
  if(NOT EXISTS "${src}/CMakeLists.txt")
    set(dir .)
    if(IS_DIRECTORY "${src}/include")
      set(dir include)
    endif()
    file(WRITE "${out}" "headers ${dir}\n")
    px_log_fatal("px add: the dep has no CMakeLists.txt")
  endif()
  get_directory_property(project DIRECTORY "${src}" DEFINITION PROJECT_NAME)
  __px_dep_libraries(libs "${src}")
  # CMake lists no aliases: those written out in its files, and the usual
  # <project>::<target>, <project>::<project>, where they are targets.
  set(names "${project}::${project}")
  foreach(lib IN LISTS libs)
    list(APPEND names "${project}::${lib}" "${lib}::${lib}")
  endforeach()
  # Also <namespace>::<target> with the namespaces its files name, for aliases
  # made in a loop (MbedTLS::${target}).
  file(GLOB_RECURSE files "${src}/CMakeLists.txt" "${src}/*.cmake")
  set(namespaces "")
  foreach(file IN LISTS files)
    __px_file_aliases(written "${src}" "${file}")
    foreach(name IN LISTS written)
      if(NOT name MATCHES "[$]")
        list(APPEND names "${name}")
      elseif(name MATCHES "^([A-Za-z0-9_.+-]+)::")
        list(APPEND namespaces "${CMAKE_MATCH_1}")
      endif()
    endforeach()
    file(STRINGS "${file}" lines REGEX "NAMESPACE[ \t]")
    foreach(line IN LISTS lines)
      if(line MATCHES "NAMESPACE[ \t]+\"?([A-Za-z0-9_.+-]+)::")
        list(APPEND namespaces "${CMAKE_MATCH_1}")
      endif()
    endforeach()
  endforeach()
  list(REMOVE_DUPLICATES namespaces)
  foreach(namespace IN LISTS namespaces)
    foreach(lib IN LISTS libs)
      list(APPEND names "${namespace}::${lib}")
      # absl::strings for absl_strings.
      if(lib MATCHES "^${namespace}[_-](.+)$")
        list(APPEND names "${namespace}::${CMAKE_MATCH_1}")
      endif()
    endforeach()
  endforeach()
  list(REMOVE_DUPLICATES names)
  set(aliases "")
  foreach(name IN LISTS names)
    if(NOT TARGET "${name}")
      continue()
    endif()
    get_target_property(real "${name}" ALIASED_TARGET)
    if(NOT real IN_LIST libs)
      continue()
    endif()
    list(APPEND aliases "${name}")
    if(NOT DEFINED alias_${real} OR (name MATCHES "^(.+)::(.+)$" AND CMAKE_MATCH_1 STREQUAL CMAKE_MATCH_2))
      set(alias_${real} "${name}")
    endif()
  endforeach()
  set(aliased "")
  set(plain "")
  set(others "")
  foreach(lib IN LISTS libs)
    if(DEFINED alias_${lib})
      string(APPEND aliased "target ${alias_${lib}}\n")
    else()
      # The project() it is made in: googletest's repo has gtest and gmock.
      get_target_property(dir ${lib} SOURCE_DIR)
      get_directory_property(own DIRECTORY "${dir}" DEFINITION PROJECT_NAME)
      # A name px_import_dependency takes: project("Mbed TLS").
      string(REGEX REPLACE "[^A-Za-z0-9_.+-]" "" own "${own}")
      string(APPEND plain "target ${own}::${lib}\n")
    endif()
  endforeach()
  foreach(name IN LISTS aliases)
    get_target_property(real "${name}" ALIASED_TARGET)
    if(NOT name STREQUAL alias_${real})
      string(APPEND others "alias ${name}\n")
    endif()
  endforeach()
  file(WRITE "${out}" "${aliased}${plain}${others}")
  px_log_fatal("px add: targets listed")
endfunction()


# The dep's target behind <ns>::<name>: the first of these names that the dep
# itself defines (under `src`; an ALIAS by where its target is), so another
# dep's or project's `core` is never taken for box2d::core. None while the
# dep has CMake: headers only, warned with its library targets.
function(__px_dep_target out qualified ns name package src)
  set(candidates ${qualified} ${name} ${ns}_${name} ${package}::${package} ${package})
  list(REMOVE_DUPLICATES candidates)
  set(${out} "" PARENT_SCOPE)
  foreach(candidate IN LISTS candidates)
    if(NOT TARGET ${candidate})
      continue()
    endif()
    get_target_property(aliased ${candidate} ALIASED_TARGET)
    if(NOT aliased)
      set(aliased ${candidate})
    endif()
    get_target_property(dir ${aliased} SOURCE_DIR)
    cmake_path(IS_PREFIX src "${dir}" NORMALIZE own)
    if(own)
      set(${out} ${candidate} PARENT_SCOPE)
      return()
    endif()
  endforeach()
  if(NOT EXISTS "${src}/CMakeLists.txt")
    return()
  endif()
  __px_dep_libraries(libs "${src}")
  list(JOIN candidates ", " candidates)
  if(libs)
    list(JOIN libs ", " libs)
  else()
    set(libs "none")
  endif()
  px_log_warning("px_import_dependency(${qualified}): the dep defines none of ${candidates}, "
    "so only its headers are used (no library linked). Its library targets: ${libs}. "
    "Name the import after the one to link (<ns>::<that target>; with PACKAGE <name> "
    "for <name>::<name>).")
endfunction()


# The library targets defined in `dir` and its subdirs (no aliases: CMake
# doesn't list them). IMPORTED ones too if GLOBAL: function2 is one as a
# subproject.
function(__px_dep_libraries out dir)
  set(libs "")
  get_property(targets DIRECTORY "${dir}" PROPERTY BUILDSYSTEM_TARGETS)
  get_property(imported DIRECTORY "${dir}" PROPERTY IMPORTED_TARGETS)
  foreach(target IN LISTS imported)
    # One that isn't GLOBAL doesn't exist outside its dir.
    if(NOT TARGET ${target})
      continue()
    endif()
    get_target_property(global ${target} IMPORTED_GLOBAL)
    if(global)
      list(APPEND targets ${target})
    endif()
  endforeach()
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    if(type MATCHES "_LIBRARY$")
      list(APPEND libs ${target})
    endif()
  endforeach()
  get_property(subdirs DIRECTORY "${dir}" PROPERTY SUBDIRECTORIES)
  foreach(subdir IN LISTS subdirs)
    __px_dep_libraries(sub "${subdir}")
    list(APPEND libs ${sub})
  endforeach()
  set(${out} ${libs} PARENT_SCOPE)
endfunction()


# From the dep's generated version file: fmt's project() has no VERSION.
function(__px_package_version out bin package)
  string(TOLOWER "${package}" lower)
  set(names "${package}ConfigVersion.cmake" "${package}Config-version.cmake" "${lower}-config-version.cmake")
  file(GLOB_RECURSE candidates "${bin}/*ersion.cmake")
  set(version "")
  foreach(file IN LISTS candidates)
    cmake_path(GET file FILENAME filename)
    if(filename IN_LIST names)
      file(STRINGS "${file}" line REGEX "set\\(PACKAGE_VERSION \"[0-9]" LIMIT_COUNT 1)
      string(REGEX MATCH "\"([0-9][^\"]*)\"" match "${line}")
      set(version "${CMAKE_MATCH_1}")
      break()
    endif()
  endforeach()
  set(${out} "${version}" PARENT_SCOPE)
endfunction()


# Built in `dir`.tmp and swapped in when complete: a failed fetch never leaves
# a half-made `dir`. `git fetch <ref>` takes tags, branches and SHAs alike
# (`ref`: the TAG, or its deps.lock commit). The upstream commit is tagged
# px-base, so `git diff px-base` yields a patch.
function(__px_fetch_source out qualified url ref tag patch submodules fetch_id dir)
  set(tmp "${dir}.tmp")
  file(REMOVE_RECURSE "${tmp}")
  file(MAKE_DIRECTORY "${tmp}")
  __px_git("${tmp}" init -q)
  __px_mirror_url(fetch_url "${url}")
  __px_git("${tmp}" remote add origin "${fetch_url}")
  __px_fetch_ref(checkout ${qualified} "${fetch_url}" "${ref}" "${tag}" "${tmp}")
  __px_git("${tmp}" checkout -q ${checkout})
  if(NOT submodules STREQUAL "OFF")
    __px_fetch_submodules(${qualified} "${url}" "${submodules}" "${tmp}" ON)
  endif()
  __px_git("${tmp}" tag px-base)
  execute_process(COMMAND "${GIT_EXECUTABLE}" rev-parse HEAD
    WORKING_DIRECTORY "${tmp}"
    OUTPUT_VARIABLE commit
    OUTPUT_STRIP_TRAILING_WHITESPACE)

  set(names "")
  foreach(patch_file IN LISTS patch)
    if(patch_file MATCHES "\\.(patch|diff)$")
      __px_git("${tmp}" apply --whitespace=nowarn "${patch_file}")
    else()
      __px_patch_script("${patch_file}" "${tmp}" ${fetch_id})
    endif()
    cmake_path(GET patch_file FILENAME name)
    list(APPEND names ${name})
  endforeach()
  if(patch)
    # Committed, so the patched checkout counts as clean; a patch may edit
    # submodule files: committed there first (the superproject records it).
    list(JOIN names ", " names)
    __px_commit_submodules("${tmp}" "${tmp}" "px: ${names}")
    __px_git("${tmp}" add -A)
    __px_git("${tmp}" -c user.name=px -c user.email=px@localhost
      commit -q --allow-empty -m "px: ${names}")
  endif()

  file(REMOVE_RECURSE "${dir}")
  file(RENAME "${tmp}" "${dir}")
  set(${out} ${commit} PARENT_SCOPE)
endfunction()


# `url` from its mirror (PX_DEPS_MIRROR, else $PX_DEPS_MIRROR), or as is.
function(__px_mirror_url out url)
  set(mirrors "${PX_DEPS_MIRROR}")
  if("${mirrors}" STREQUAL "")
    set(mirrors "$ENV{PX_DEPS_MIRROR}")
  endif()
  set(${out} "${url}" PARENT_SCOPE)
  foreach(pair IN LISTS mirrors)
    if(NOT pair MATCHES "^([^=]+)=(.+)$")
      px_log_fatal("PX_DEPS_MIRROR: '${pair}' isn't <url prefix>=<mirror prefix>")
    endif()
    string(LENGTH "${CMAKE_MATCH_1}" length)
    string(SUBSTRING "${url}" 0 ${length} start)
    if(start STREQUAL CMAKE_MATCH_1)
      string(SUBSTRING "${url}" ${length} -1 rest)
      set(${out} "${CMAKE_MATCH_2}${rest}" PARENT_SCOPE)
      return()
    endif()
  endforeach()
endfunction()


# git submodule update, recursive: shallow, then (a server refusing to send
# a submodule's commit by SHA) whole. `paths` empty: every submodule. The
# mirrors apply to submodule URLs too (url.<mirror>.insteadOf); relative ones
# resolve against the dep's remote, the mirror already. `fresh`: `dir` is the
# .tmp checkout, deleted on failure; else the cached one, kept.
function(__px_fetch_submodules qualified url paths dir fresh)
  if(NOT EXISTS "${dir}/.gitmodules")
    if(paths)
      if(fresh)
        file(REMOVE_RECURSE "${dir}")
      endif()
      px_log_fatal("px_import_dependency(${qualified}): SUBMODULES ${paths}, but ${url} has no submodules")
    endif()
    return()
  endif()
  set(config "")
  set(mirrors "${PX_DEPS_MIRROR}")
  if("${mirrors}" STREQUAL "")
    set(mirrors "$ENV{PX_DEPS_MIRROR}")
  endif()
  foreach(pair IN LISTS mirrors)
    if(pair MATCHES "^([^=]+)=(.+)$")
      list(APPEND config -c "url.${CMAKE_MATCH_2}.insteadOf=${CMAKE_MATCH_1}")
    endif()
  endforeach()
  set(git ${CMAKE_COMMAND} -E env GIT_TERMINAL_PROMPT=0 "${GIT_EXECUTABLE}" ${config})
  set(update submodule update --init --recursive --jobs 8)
  if(paths)
    list(PREPEND paths --)
  endif()
  execute_process(COMMAND ${git} ${update} --depth 1 ${paths}
    WORKING_DIRECTORY "${dir}"
    RESULT_VARIABLE rc
    OUTPUT_QUIET ERROR_QUIET)
  if(NOT rc EQUAL 0)
    execute_process(COMMAND ${git} ${update} ${paths}
      WORKING_DIRECTORY "${dir}"
      RESULT_VARIABLE rc
      OUTPUT_QUIET
      ERROR_VARIABLE err)
  endif()
  if(NOT rc EQUAL 0)
    if(fresh)
      file(REMOVE_RECURSE "${dir}")
    endif()
    string(STRIP "${err}" err)
    string(REGEX REPLACE "([^\n]+)" "    \\1" err "${err}")
    px_log_fatal("px_import_dependency(${qualified}): fetching the submodules of ${url} failed "
      "(SUBMODULES OFF skips them, SUBMODULES <paths> fetches only those)\n  git said:\n${err}")
  endif()
endfunction()


# Whether a default (all) checkout lacks some submodule: `-` in git's status.
function(__px_submodules_missing out dir)
  execute_process(COMMAND "${GIT_EXECUTABLE}" submodule status --recursive
    WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE lines
    ERROR_QUIET)
  set(${out} OFF PARENT_SCOPE)
  if(lines MATCHES "(^|\n)-")
    set(${out} ON PARENT_SCOPE)
  endif()
endfunction()


# "  (submodules: N)", the checked out ones, nested included; empty for none.
function(__px_submodules_note out dir)
  set(${out} "" PARENT_SCOPE)
  if(NOT EXISTS "${dir}/.gitmodules")
    return()
  endif()
  execute_process(COMMAND "${GIT_EXECUTABLE}" submodule status --recursive
    WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE lines
    ERROR_QUIET)
  string(REGEX MATCHALL "(^|\n)[ +U]" checked_out "${lines}")
  list(LENGTH checked_out count)
  if(count)
    set(${out} "  (submodules: ${count})" PARENT_SCOPE)
  else()
    set(${out} "  (submodules: off)" PARENT_SCOPE)
  endif()
endfunction()


# Innermost first, so each parent records its submodules' new commits
# (foreach --recursive runs parents first). Only changed ones get a commit.
function(__px_commit_submodules root dir message)
  if(NOT EXISTS "${dir}/.gitmodules")
    return()
  endif()
  execute_process(COMMAND "${GIT_EXECUTABLE}" submodule status
    WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE lines
    ERROR_QUIET)
  string(REGEX MATCHALL "(^|\n)[ +][0-9a-f]+ [^\n]+" entries "${lines}")
  foreach(entry IN LISTS entries)
    # " <sha> <path> (<describe>)": paths with spaces kept.
    string(REGEX REPLACE "^\n?[ +][0-9a-f]+ (.+) \\([^)]*\\)$" "\\1" path "${entry}")
    __px_commit_submodules("${root}" "${dir}/${path}" "${message}")
    __px_git("${root}" -C "${dir}/${path}" add -A)
    execute_process(COMMAND "${GIT_EXECUTABLE}" diff --cached --quiet
      WORKING_DIRECTORY "${dir}/${path}"
      RESULT_VARIABLE changed)
    if(changed)
      __px_git("${root}" -C "${dir}/${path}" -c user.name=px -c user.email=px@localhost
        commit -q -m "${message}")
    endif()
  endforeach()
endfunction()


# A .cmake PATCH, in a scope of its own: what it sets can't reach the fetch
# (__px_fetch_source's tmp, names, commit), nor the next script.
function(__px_patch_script file dir fetch_id)
  set(PX_DEP_SOURCE_DIR "${dir}")
  set(${fetch_id}_SOURCE_DIR "${dir}")
  include("${file}")
endfunction()


# GIT_TERMINAL_PROMPT=0: a wrong GitHub URL asks for credentials, hanging
# configure. ls-remote tells an unreachable repo from a missing ref.
# A deps.lock commit (`ref` != `tag`) a server refuses to send by SHA
# (uploadpack.allowReachableSHA1InWant off, protocol v0): fetched through
# its TAG, shallow when the TAG still is that commit, else the TAG's whole
# history, which must hold it. `out`: what to check out.
function(__px_fetch_ref out qualified url ref tag dir)
  set(git ${CMAKE_COMMAND} -E env GIT_TERMINAL_PROMPT=0 "${GIT_EXECUTABLE}")
  execute_process(COMMAND ${git} fetch -q --depth 1 origin "${ref}"
    WORKING_DIRECTORY "${dir}"
    RESULT_VARIABLE rc
    ERROR_VARIABLE err)
  if(rc EQUAL 0)
    set(${out} FETCH_HEAD PARENT_SCOPE)
    return()
  endif()

  if(NOT ref STREQUAL tag)
    execute_process(COMMAND ${git} fetch -q --depth 1 origin "${tag}"
      WORKING_DIRECTORY "${dir}"
      RESULT_VARIABLE tag_rc
      ERROR_QUIET)
    if(tag_rc EQUAL 0)
      execute_process(COMMAND "${GIT_EXECUTABLE}" rev-parse "FETCH_HEAD^{commit}"
        WORKING_DIRECTORY "${dir}"
        OUTPUT_VARIABLE tag_commit
        OUTPUT_STRIP_TRAILING_WHITESPACE
        ERROR_QUIET)
      if(tag_commit STREQUAL ref)
        set(${out} FETCH_HEAD PARENT_SCOPE)
        return()
      endif()
      execute_process(COMMAND ${git} fetch -q --unshallow origin "${tag}"
        WORKING_DIRECTORY "${dir}"
        RESULT_VARIABLE deep_rc
        ERROR_QUIET)
      execute_process(COMMAND "${GIT_EXECUTABLE}" cat-file -e "${ref}^{commit}"
        WORKING_DIRECTORY "${dir}"
        RESULT_VARIABLE has_rc
        OUTPUT_QUIET ERROR_QUIET)
      if(deep_rc EQUAL 0 AND has_rc EQUAL 0)
        set(${out} ${ref} PARENT_SCOPE)
        return()
      endif()
      file(REMOVE_RECURSE "${dir}")
      px_log_fatal("px_import_dependency(${qualified}): deps.lock's commit ${ref} for ${url}@${tag} "
        "isn't in ${tag}'s history (the tag was moved), and the server won't send it by commit, so "
        "the lock is stale: drop its line from deps.lock to lock ${tag}'s current commit.")
    endif()
  endif()
  file(REMOVE_RECURSE "${dir}")

  execute_process(COMMAND ${git} ls-remote -q "${url}" HEAD
    RESULT_VARIABLE unreachable
    OUTPUT_QUIET ERROR_QUIET)
  if(unreachable)
    set(why "cannot reach ${url}: check the URL/repo name and the network (private repos need git credentials)")
  else()
    set(why "'${ref}' not found in ${url}: check the TAG, or its commit in deps.lock")
  endif()
  string(STRIP "${err}" err)
  string(REGEX REPLACE "([^\n]+)" "    \\1" err "${err}")
  px_log_fatal("px_import_dependency(${qualified}): ${why}\n  git said:\n${err}")
endfunction()


# On failure deletes `dir` (always a .tmp checkout).
function(__px_git dir)
  execute_process(COMMAND "${GIT_EXECUTABLE}" ${ARGN}
    WORKING_DIRECTORY "${dir}"
    RESULT_VARIABLE rc
    ERROR_VARIABLE err)
  if(NOT rc EQUAL 0)
    file(REMOVE_RECURSE "${dir}")
    string(JOIN " " cmd ${ARGN})
    px_log_fatal("px_import_dependency: `git ${cmd}` failed in ${dir}\n${err}")
  endif()
endfunction()


# Some deps change their own sources when configured (zlib renames its zconf.h):
# not the user's edits. What the first configure of a checkout left, hashed, in
# <deps>/<id>.own; only exactly that counts as the dep's.
function(__px_record_own_changes dir fetch_id)
  get_property(fresh GLOBAL PROPERTY __px_fresh_${fetch_id})
  if(fresh)
    __px_changes_hash(hash "${dir}")
    if(hash)
      file(WRITE "${PX_DEPS_DIR}/${fetch_id}.own" "${hash}\n")
    endif()
  endif()
endfunction()


function(__px_only_own_changes out dir fetch_id)
  set(own OFF)
  if(EXISTS "${PX_DEPS_DIR}/${fetch_id}.own")
    file(STRINGS "${PX_DEPS_DIR}/${fetch_id}.own" was)
    __px_changes_hash(hash "${dir}")
    if(hash AND hash STREQUAL was)
      set(own ON)
    endif()
  endif()
  set(${out} ${own} PARENT_SCOPE)
endfunction()


# Which files changed and what they hold now. Empty: none did.
function(__px_changes_hash out dir)
  set(${out} "" PARENT_SCOPE)
  execute_process(COMMAND "${GIT_EXECUTABLE}" -c core.quotePath=off status --porcelain --untracked-files=all --no-renames
    WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE changes)
  if(NOT changes)
    return()
  endif()
  set(all "${changes}")
  # Not list syntax in names.
  string(REGEX MATCHALL "[^\n]+" lines "${changes}")
  foreach(line IN LISTS lines)
    string(SUBSTRING "${line}" 3 -1 file)
    if(EXISTS "${dir}/${file}" AND NOT IS_DIRECTORY "${dir}/${file}")
      file(SHA1 "${dir}/${file}" hash)
      string(APPEND all "${hash}\n")
    elseif(IS_DIRECTORY "${dir}/${file}") # a submodule
      execute_process(COMMAND "${GIT_EXECUTABLE}" diff HEAD
        WORKING_DIRECTORY "${dir}/${file}"
        OUTPUT_VARIABLE diff)
      string(APPEND all "${diff}\n")
    endif()
  endforeach()
  string(SHA1 hash "${all}")
  set(${out} ${hash} PARENT_SCOPE)
endfunction()


# Warning only: editing a dep to debug it is legit. Untracked files skipped:
# harmless to builds, and the slow part of `git status`.
function(__px_warn_if_dirty dir qualified fetch_id)
  execute_process(COMMAND "${GIT_EXECUTABLE}" status --porcelain --untracked-files=no
    WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE changes
    OUTPUT_STRIP_TRAILING_WHITESPACE)
  if(changes)
    __px_only_own_changes(own "${dir}" ${fetch_id})
    if(own)
      return()
    endif()
    string(REGEX REPLACE "([^\n]+)" "    \\1" changes "${changes}")
    px_log_warning("px_import_dependency(${qualified}): sources in ${dir} differ from the fetched commit:\n${changes}")
  endif()
endfunction()


function(__px_check_clean dir ns fetch_id)
  if(NOT IS_DIRECTORY "${dir}")
    return()
  endif()
  # Without its own .git, `git status` would walk up into the parent repo.
  if(NOT IS_DIRECTORY "${dir}/.git")
    px_log_fatal("px_import_dependency: ${dir} is not a git checkout, delete it to re-fetch.")
  endif()
  execute_process(COMMAND "${GIT_EXECUTABLE}" status --porcelain
    WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE changes)
  if(NOT changes)
    return()
  endif()
  __px_only_own_changes(own "${dir}" ${fetch_id})
  if(own)
    return()
  endif()

  # Checkouts older than px-base: diff against HEAD.
  execute_process(COMMAND "${GIT_EXECUTABLE}" rev-parse -q --verify px-base
    WORKING_DIRECTORY "${dir}"
    RESULT_VARIABLE no_base
    OUTPUT_QUIET)
  set(base px-base)
  if(no_base)
    set(base HEAD)
  endif()
  set(patch_file "${PROJECT_SOURCE_DIR}/cmake/patches/${ns}.patch")
  # Edits in submodules: staged there too, and their diffs inlined (git apply
  # takes them, the patch then needs the submodules).
  set(diff "    git -C \"${dir}\" diff --cached --binary ${base} > \"${patch_file}\"\n")
  if(EXISTS "${dir}/.gitmodules")
    set(diff
      "    git -C \"${dir}\" submodule foreach --recursive git add -A\n"
      "    git -C \"${dir}\" diff --binary --submodule=diff ${base} > \"${patch_file}\"\n")
  endif()
  # message() prints indented lines verbatim and rewraps the rest.
  string(REGEX REPLACE "([^\n]+)\n" "    \\1\n" changes "${changes}")
  px_log_fatal("px_import_dependency: local changes in ${dir} would be lost by re-fetch.\n"
    "${changes}"
    "  Keep them as a patch (full diff from upstream, includes the current PATCH files):\n"
    "    git -C \"${dir}\" add -A\n"
    ${diff}
    "  and point this dep's PATCH at it alone in cmake/deps.cmake (it replaces the current ones).\n"
    "  Then (or to discard them) remove the checkout:\n"
    "    cmake -E rm -rf \"${dir}\"")
endfunction()
