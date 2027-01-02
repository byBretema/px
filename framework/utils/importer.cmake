#-------------------------------------------------------------------------------
# biga_import_dependency(<ns>::<target>... <source> TAG <ref> [INCLUDE_DIR <dir>] [...])
#
#   Several names: targets of the one repo, the rest is for each of them. Another import
#   of it can leave out TAG, SOURCE_SUBDIR, SUBMODULES, PATCH, OPTIONS and BUILD_TYPE: the first
#   one's, which wins (warned if it asks for others).
#
#   <source>         REPOSITORY <url> | GITHUB <org/repo> | GITLAB <org/repo>
#                    | BITBUCKET <org/repo> | CODEBERG <org/repo>
#   TAG              tag, branch or commit
#   SOURCE_SUBDIR    where its CMakeLists.txt is, when it isn't at the repo root (as
#                    FetchContent's)
#   INCLUDE_DIR      include dir, relative to the repo root; default: those its
#                    target declares (needed without a target, or with several
#                    when biga installs its headers)
#   OPTIONS          KEY=VALUE cache entries for the dep's own CMake; CMAKE_*: variables
#                    of its directory only
#   DEFINES          macros for biga targets using the dep; the dep's own build
#                    never sees them (ABI switches go in OPTIONS)
#   PATCH            .patch/.diff files or CMake scripts (BIGA_DEP_SOURCE_DIR:
#                    the checkout), applied in order; see cmake/biga/patches/README.md
#   SUBMODULES       OFF, or the submodule paths to fetch; default: all of them
#                    (as FetchContent), recursive, shallow
#   BUILD_TYPE       overrides BIGA_DEPS_BUILD_TYPE (empty: the project's)
#   COMPILERS        minimum versions, <CMAKE_CXX_COMPILER_ID>=<version>
#   PACKAGE          find_package name, when it isn't <ns>
#   COMPONENTS       the components the project's package asks it for, when its
#                    package needs them named (zlib's static)
#   INSTALL_HEADERS  biga installs the INCLUDE_DIR headers instead of the dep's own
#                    install rules; automatic for header-only targets linking
#                    nothing but the system's libraries. With dirs or files in it, only those (Eigen,
#                    whose INCLUDE_DIR is its whole repo)
#   CACHE OFF        with BIGA_DEPS_CACHE: built in the project, as without it, its
#                    sources in BIGA_DEPS_DIR (to edit or debug them, or when it
#                    can't be built apart)
#   DEV              for tests/, examples/ and benchmarks/ only: skipped when the project is
#                    inside another one; targets/ can't use it
#   DUPLICATE_OK     a copy in each shared lib linking it is fine (no state to
#                    share): no end-of-configure warning about it
#
# BIGA_DEPS_MIRROR (or $BIGA_DEPS_MIRROR): <url prefix>=<mirror prefix> pairs; a
# dep whose URL starts with a prefix is fetched from the mirror, the first
# match, but keeps its URL everywhere else (deps dir, stamp, deps.lock), so
# a mirror on or off changes no checkout.
#
# Installing: deps' install rules are often off as a subproject; turn them on
# in OPTIONS (they only run when an installed target needs the dep). Without
# usable rules, generate fails with "requires target <x> that is not in any
# export set": turn them on, or keep the dep in PRIVATE_DEPS of a SHARED lib.
#
# cmake/biga/deps.lock (BIGA_DEPS_LOCK, empty: none): the commit each dep's URL@TAG
# resolved to, written on configure. A dep whose URL@TAG matches its line is
# fetched at that commit, so a moved tag or branch doesn't change the build.
# `biga update` moves one: a line only dropped keeps sources already in BIGA_DEPS_DIR.
# BIGA_DEPS_LOCKED: a dep that has no line there stops configure, and the file isn't
# written. biga's commands that edit deps.cmake pass __BIGA_RELOCK, to write it.
#-------------------------------------------------------------------------------

include(FetchContent)
include("${CMAKE_CURRENT_LIST_DIR}/dep_cache.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/deps_graph.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/dep_store.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/vendor.cmake")
find_package(Git QUIET REQUIRED)

# Sources are shared across build dirs (BIGA_DEPS_DIR); build trees are not.
set(FETCHCONTENT_BASE_DIR "${CMAKE_BINARY_DIR}/_deps")
set(FETCHCONTENT_QUIET ON)

# The git of a dep's own FetchContent too.
if(BIGA_DEPS_OFFLINE AND NOT "$ENV{GIT_ALLOW_PROTOCOL}" STREQUAL "file")
  set(ENV{GIT_ALLOW_PROTOCOL} file)
  biga_log_status("Offline (BIGA_DEPS_OFFLINE): what a dependency fetches with git while it configures fails too")
endif()

get_property(__shared_said GLOBAL PROPERTY __biga_deps_shared_said)
if(NOT __shared_said AND NOT BIGA_DEPS_SHARED STREQUAL "" AND DEFINED CACHE{BUILD_SHARED_LIBS})
  if((BIGA_DEPS_SHARED AND NOT "$CACHE{BUILD_SHARED_LIBS}") OR ("$CACHE{BUILD_SHARED_LIBS}" AND NOT BIGA_DEPS_SHARED))
    biga_log_status("BUILD_SHARED_LIBS=$CACHE{BUILD_SHARED_LIBS} isn't for the dependencies: BIGA_DEPS_SHARED=${BIGA_DEPS_SHARED}")
  endif()
  set_property(GLOBAL PROPERTY __biga_deps_shared_said ON)
endif()

# Deps are shared and the first import wins, so only the outermost biga
# project's lock is read, and written only when it's the top-level project.
get_property(__lock_set GLOBAL PROPERTY __biga_lock SET)
if(NOT __lock_set)
  if(NOT DEFINED BIGA_DEPS_LOCK)
    set(BIGA_DEPS_LOCK "${PROJECT_SOURCE_DIR}/cmake/biga/deps.lock")
  endif()
  set(__lock_lines "")
  if(BIGA_DEPS_LOCK AND EXISTS "${BIGA_DEPS_LOCK}")
    # A pull that changes it reconfigures (the build fetches the new commits).
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${BIGA_DEPS_LOCK}")
    file(STRINGS "${BIGA_DEPS_LOCK}" __lock_lines REGEX "^[^#]")
    # No format line: written before formats (0.1.x), the same as 1.
    list(FILTER __lock_lines EXCLUDE REGEX "^format ")
    file(STRINGS "${BIGA_DEPS_LOCK}" __lock_format REGEX "^format ")
    if(__lock_format AND NOT __lock_format STREQUAL "format 1")
      biga_log_fatal("${BIGA_DEPS_LOCK}: '${__lock_format}' is from a newer biga, which this one (${BIGA_VERSION}) can't read")
    endif()
  endif()
  set_property(GLOBAL PROPERTY __biga_lock "${__lock_lines}")
  set_property(GLOBAL PROPERTY __biga_lock_out "")
  if(BIGA_DEPS_LOCK AND PROJECT_IS_TOP_LEVEL)
    set_property(GLOBAL PROPERTY __biga_lock_written ON)
    cmake_language(DEFER CALL __biga_write_lock "${BIGA_DEPS_LOCK}")
  endif()
endif()


function(biga_import_dependency)
  __biga_store_outer()
  __biga_split_names(__biga_names __biga_args biga_import_dependency "${ARGV}")
  foreach(__biga_name IN LISTS __biga_names)
    __biga_import_one(${__biga_name})
  endforeach()
endfunction()


# The names before the first keyword: the first argument, and those after it with
# a ::, so a misspelt keyword isn't one. As text: a list command would split an
# argument that has a "\;".
function(__biga_split_names out_names out_args call arguments)
  if(NOT arguments MATCHES "^([^;]+)(;.*)?$")
    biga_log_fatal("${call}(): needs a name, <ns>::<target>")
  endif()
  set(names "")
  set(name "${CMAKE_MATCH_1}")
  while(NOT name STREQUAL "")
    list(APPEND names "${name}")
    string(LENGTH "${name};" length)
    string(SUBSTRING "${arguments};" ${length} -1 arguments)
    string(REGEX REPLACE ";$" "" arguments "${arguments}")
    set(name "")
    if(arguments MATCHES "^([A-Za-z0-9_.+-]+::[A-Za-z0-9_.:+-]+)(;|$)")
      set(name "${CMAKE_MATCH_1}")
    endif()
  endwhile()
  list(REMOVE_DUPLICATES names)
  set(${out_names} "${names}" PARENT_SCOPE)
  set(${out_args} "${arguments}" PARENT_SCOPE)
endfunction()


# One name of a biga_import_dependency, its __biga_args.
function(__biga_import_one qualified)
  cmake_parse_arguments(ARG "DUPLICATE_OK;DEV"
    "REPOSITORY;GITHUB;GITLAB;BITBUCKET;CODEBERG;TAG;SOURCE_SUBDIR;INCLUDE_DIR;BUILD_TYPE;PACKAGE;CACHE"
    "OPTIONS;DEFINES;COMPILERS;PATCH;SUBMODULES;INSTALL_HEADERS;COMPONENTS" ${__biga_args})
  if("COMPONENTS" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    biga_log_fatal("biga_import_dependency(${qualified}): COMPONENTS needs names, those of its find_package")
  endif()
  set(install_headers OFF)
  if("INSTALL_HEADERS" IN_LIST __biga_args)
    set(install_headers ON)
  endif()
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    biga_log_fatal("biga_import_dependency(${qualified}): unknown arguments '${ARG_UNPARSED_ARGUMENTS}'")
  endif()

  string(REPLACE "::" ";" parts "${qualified}")
  list(LENGTH parts len)
  if(NOT len EQUAL 2)
    biga_log_fatal("biga_import_dependency: first arg must be ns::target, got '${qualified}'")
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
    biga_log_fatal("biga_import_dependency(${qualified}): one source only, got ${sources}")
  endif()
  if(NOT url)
    biga_log_fatal("biga_import_dependency(${qualified}): needs a source (REPOSITORY, GITHUB, GITLAB, BITBUCKET or CODEBERG), and its TAG")
  endif()
  if(ARG_DEV)
    __biga_dev_dep(skip ${qualified})
    if(skip)
      return()
    endif()
  endif()
  # What a later import of the repo leaves out is as in its first one.
  __biga_repo_id(fetch_id "${url}")
  get_property(first GLOBAL PROPERTY __biga_first_${fetch_id})
  if(first)
    if("${ARG_TAG}" STREQUAL "")
      get_property(first_dev GLOBAL PROPERTY __biga_first_dev_${fetch_id})
      if(first_dev AND NOT ARG_DEV)
        biga_log_fatal("biga_import_dependency(${qualified}): needs a TAG, as ${first}, the first import of its repo, is DEV: "
          "it isn't there when ${PROJECT_NAME} is inside another project. Or put this import first")
      endif()
    endif()
    foreach(key TAG SOURCE_SUBDIR SUBMODULES PATCH OPTIONS BUILD_TYPE)
      get_property(given GLOBAL PROPERTY __biga_first_${key}_${fetch_id} SET)
      if(given AND "${ARG_${key}}" STREQUAL "")
        get_property(ARG_${key} GLOBAL PROPERTY __biga_first_${key}_${fetch_id})
      endif()
    endforeach()
  elseif("${ARG_TAG}" STREQUAL "")
    biga_log_fatal("biga_import_dependency(${qualified}): needs TAG, the version (only a later import of the same repo can leave it out)")
  else()
    set_property(GLOBAL PROPERTY __biga_first_${fetch_id} ${qualified})
    set_property(GLOBAL PROPERTY __biga_first_dev_${fetch_id} ${ARG_DEV})
    foreach(key TAG SOURCE_SUBDIR SUBMODULES PATCH OPTIONS BUILD_TYPE)
      if(DEFINED ARG_${key})
        set_property(GLOBAL PROPERTY __biga_first_${key}_${fetch_id} "${ARG_${key}}")
      endif()
    endforeach()
  endif()
  set(patches "${ARG_PATCH}")
  if("SOURCE_SUBDIR" IN_LIST ARG_KEYWORDS_MISSING_VALUES OR NOT "${ARG_SOURCE_SUBDIR}" STREQUAL "")
    __biga_subdir_patch(subdir_patch ${qualified} "${ARG_SOURCE_SUBDIR}")
    list(APPEND ARG_PATCH ${subdir_patch})
  endif()
  # Cache entries for the dep's own configure: an if() there sees the text,
  # not the value; target_* calls passing it on still evaluate it.
  if(ARG_OPTIONS MATCHES "\\$<")
    biga_log_warning("biga_import_dependency(${qualified}): OPTIONS hold a generator expression, which "
      "the dep's CMake gets unevaluated: fine if it only passes the value to target_* calls, "
      "wrong in an if(). For a condition, compute a plain variable first, e.g. "
      "if(<cond>) set(x ON) endif(), then OPTIONS NAME=\${x}")
  endif()

  __biga_check_compilers("biga_import_dependency(${qualified})" ${ARG_COMPILERS})
  if(DEFINED ARG_SUBMODULES AND "${ARG_SUBMODULES}" STREQUAL "")
    biga_log_fatal("biga_import_dependency(${qualified}): SUBMODULES needs OFF or the submodule paths")
  endif()
  if("OFF" IN_LIST ARG_SUBMODULES AND NOT ARG_SUBMODULES STREQUAL "OFF")
    biga_log_fatal("biga_import_dependency(${qualified}): SUBMODULES takes OFF or paths, not both")
  endif()

  if("CACHE" IN_LIST ARG_KEYWORDS_MISSING_VALUES OR (DEFINED ARG_CACHE AND NOT ARG_CACHE MATCHES "^(ON|OFF)$"))
    biga_log_fatal("biga_import_dependency(${qualified}): CACHE takes ON or OFF, got '${ARG_CACHE}'")
  endif()

  set(src "${BIGA_DEPS_DIR}/${fetch_id}-src")

  set(build_type "${BIGA_DEPS_BUILD_TYPE}")
  if(DEFINED ARG_BUILD_TYPE)
    set(build_type "${ARG_BUILD_TYPE}")
  endif()
  if(__biga_multi_config)
    set(build_type "")
  endif()
  # A repo is configured once (its first import): a later import of it (another
  # of its targets, a nested biga project's) can't change its OPTIONS or build type.
  get_property(configured GLOBAL PROPERTY __biga_configured_${fetch_id} SET)
  if(NOT configured AND NOT PROJECT_IS_TOP_LEVEL)
    __biga_use_parents(used ${qualified} ${ns} ${name} ${ARG_PACKAGE} "${ARG_TAG}" "${ARG_DEFINES}" "${ARG_PATCH}")
    if(used)
      __biga_dep_ask_components(${qualified} ${ARG_COMPONENTS})
      return()
    endif()
  endif()
  if(configured)
    set(asked "")
    if(DEFINED ARG_BUILD_TYPE AND NOT __biga_multi_config)
      set(asked "${build_type}")
    endif()
    __biga_check_reimport(${qualified} ${fetch_id} "${ARG_OPTIONS}" "${asked}")
    get_property(build_type GLOBAL PROPERTY __biga_build_type_${fetch_id})
    set(ARG_OPTIONS "")
  else()
    __biga_warn_fetched_before(${qualified} ${fetch_id})
    __biga_check_locked(${qualified} "${url}" "${ARG_TAG}")
    __biga_check_vendored(${qualified} "${url}" "${ARG_TAG}" "${ARG_SUBMODULES}" ${fetch_id})
    __biga_source_stamp(source "${url}" "${ARG_TAG}" "${ARG_SUBMODULES}" "")
    set_property(GLOBAL PROPERTY __biga_vendor_what_${fetch_id} "${source}")
    set_property(GLOBAL PROPERTY __biga_vendor_source_${fetch_id} "${url}@${ARG_TAG}")
    set_property(GLOBAL PROPERTY __biga_configured_${fetch_id} ${qualified})
    set_property(GLOBAL PROPERTY __biga_tag_${fetch_id} "${ARG_TAG}")
    set_property(GLOBAL PROPERTY __biga_patches_${fetch_id} "${patches}")
    set_property(GLOBAL PROPERTY __biga_importer_${fetch_id} "${PROJECT_NAME}")
    set_property(GLOBAL PROPERTY __biga_options_${fetch_id} "${ARG_OPTIONS}")
    set_property(GLOBAL PROPERTY __biga_build_type_${fetch_id} "${build_type}")
  endif()
  set(own_options "${ARG_OPTIONS}")
  if(NOT configured AND NOT BIGA_DEPS_SHARED STREQUAL "" AND NOT ARG_OPTIONS MATCHES "(^|;)BUILD_SHARED_LIBS=")
    list(PREPEND ARG_OPTIONS "BUILD_SHARED_LIBS=${BIGA_DEPS_SHARED}")
  endif()

  # For the deps after it that search for it.
  string(TOLOWER "${ns}|${ARG_PACKAGE}" packages)
  set_property(GLOBAL APPEND PROPERTY __biga_import_packages "${qualified}|${fetch_id}|${packages}")

  set(shared_was "")
  set(shared_cached OFF)
  if(DEFINED CACHE{BUILD_SHARED_LIBS})
    set(shared_was "$CACHE{BUILD_SHARED_LIBS}")
    set(shared_cached ON)
  endif()
  __biga_warn_plain_shared("${shared_cached}" "${shared_was}")

  # Built apart, once per machine (dep_store.cmake); what can't be goes on here.
  if(BIGA_DEPS_CACHE AND NOT qualified STREQUAL "biga_add::biga_add")
    __biga_store_import(stored)
    if(stored)
      __biga_dep_ask_components(${qualified} ${ARG_COMPONENTS})
      return()
    endif()
  endif()

  # BUILD_SHARED_LIBS is each dep's own: its OPTIONS value or its default
  # (an option() declaring it ON), never one an earlier dep left in the
  # cache, so import order can't turn deps shared or static (restored below).
  # BUILD_TESTING too: a dep's include(CTest) turns it ON for every later dep.
  set(testing_cached OFF)
  set(testing_was "")
  if(DEFINED CACHE{BUILD_TESTING})
    set(testing_was "$CACHE{BUILD_TESTING}")
    set(testing_cached ON)
  endif()
  get_cmake_property(cache_before CACHE_VARIABLES)
  __biga_set_options(${ARG_OPTIONS})

  __biga_sync_source(status ${qualified} ${ns} "${url}" "${ARG_TAG}" "${ARG_PATCH}" "${ARG_SUBMODULES}"
    ${fetch_id} "${src}")
  if(patches)
    string(APPEND status "  (patched)")
  endif()
  if(NOT configured)
    __biga_dep_cache_stamp(cache_stamp ${fetch_id} ${ARG_OPTIONS})
    __biga_restore_dep_cache(${fetch_id} ${cache_stamp})
    set(__biga_dep_before_${fetch_id} "${cache_stamp};${cache_before}" CACHE INTERNAL "")
    # Put back below, or by the next configure if this one stops in the dep.
    set(__biga_shared_before "${shared_cached};${shared_was};${testing_cached};${testing_was}" CACHE INTERNAL "")
  endif()

  if(own_options AND NOT EXISTS "${src}/CMakeLists.txt")
    biga_log_warning("biga_import_dependency(${qualified}): no CMakeLists.txt, OPTIONS are ignored (use DEFINES for macros)")
  endif()
  if(qualified STREQUAL "biga_add::biga_add")
    __biga_probe_fetched("${src}" "$ENV{__BIGA_PROBE_OUT}")
  endif()
  set_property(GLOBAL PROPERTY __biga_repo_of_${qualified} ${fetch_id})
  if(NOT configured)
    __biga_share_imports(${qualified} ${fetch_id} "${src}")
    set_property(GLOBAL APPEND PROPERTY __biga_dep_ids ${fetch_id})
  endif()
  if(NOT configured)
    set(searched_known OFF)
    if("$CACHE{__biga_searched_${fetch_id}}" STREQUAL cache_stamp)
      set(searched_known ON)
    endif()
    __biga_say_searched(${qualified} ${fetch_id} "${src}" ${searched_known})
  endif()
  __biga_build_dep(${qualified} ${fetch_id} "${src}" "${build_type}" ${ARG_OPTIONS})
  if(NOT configured)
    set(__biga_searched_${fetch_id} "${cache_stamp}" CACHE INTERNAL "")
    __biga_shared_sources(${fetch_id} "${src}")
  endif()
  if(NOT configured AND ARG_OPTIONS AND EXISTS "${src}/CMakeLists.txt")
    __biga_check_options(${qualified} ${fetch_id} "${src}" "${ARG_TAG}" ${ARG_OPTIONS})
  endif()
  if(NOT configured)
    __biga_record_dep_cache(${fetch_id} ${cache_stamp} "${cache_before}")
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
  unset(__biga_shared_before CACHE)

  if(qualified STREQUAL "biga_add::biga_add")
    __biga_probe_dep("${src}" "$ENV{__BIGA_PROBE_OUT}")
  endif()

  __biga_add_dependency(real ${qualified} ${ns} ${name} ${ARG_PACKAGE}
    "${src}" "${${fetch_id}_BINARY_DIR}" "${ARG_INCLUDE_DIR}" "${ARG_DEFINES}" "${build_type}" ${install_headers} ${ARG_INSTALL_HEADERS})
  if(NOT real)
    string(APPEND status "  (headers only)")
  elseif(NOT real STREQUAL qualified)
    string(APPEND status "  (target ${real})")
  endif()
  __biga_dep_wrapper(wrapper ${qualified})
  __biga_dep_objects(objects ${wrapper})
  if(objects)
    string(APPEND status "  (loose objects, in each target with it in its DEPS)")
  endif()
  if("${ARG_INCLUDE_DIR}" STREQUAL "")
    get_target_property(include_dir ${wrapper} __biga_dep_include_dir)
    get_property(several TARGET ${wrapper} PROPERTY __biga_dep_include_dirs)
    list(LENGTH several count)
    get_property(generated TARGET ${wrapper} PROPERTY __biga_dep_include_generated)
    if(generated)
      string(APPEND status "  (its target's include dirs, in its build dir)")
    elseif(count)
      string(APPEND status "  (its target's include dirs: ${count})")
    else()
      string(APPEND status "  (include dir ${include_dir})")
    endif()
  endif()
  get_property(here GLOBAL PROPERTY __biga_store_here_${fetch_id})
  if(here AND NOT configured)
    string(APPEND status "  (built here, not in the cache: ${here})")
  endif()
  biga_log_status("${status}")
  # A copy in each shared lib is fine (stateless): no duplicate warning.
  if(ARG_DUPLICATE_OK)
    __biga_dep_wrapper(wrapper ${qualified})
    set_property(TARGET ${wrapper} PROPERTY __biga_duplicate_ok ON)
  endif()
  __biga_dep_ask_components(${qualified} ${ARG_COMPONENTS})
endfunction()


# SOURCE_SUBDIR, as a patch, the last one: a CMakeLists.txt at the root of the checkout
# that adds the one there. So all that reads a dep's sources finds it.
function(__biga_subdir_patch out qualified subdir)
  string(REGEX REPLACE "/+$" "" subdir "${subdir}")
  if(NOT subdir MATCHES "^[A-Za-z0-9_+-][A-Za-z0-9_.+-]*(/[A-Za-z0-9_+-][A-Za-z0-9_.+-]*)*$")
    biga_log_fatal("biga_import_dependency(${qualified}): SOURCE_SUBDIR is a directory of the repo, relative to its root, "
      "got '${subdir}'")
  endif()
  string(REPLACE "/" "_" name "${subdir}")
  set(file "${CMAKE_BINARY_DIR}/biga_source_subdir/${name}.cmake")
  set(text "if(NOT EXISTS \"\${BIGA_DEP_SOURCE_DIR}/${subdir}/CMakeLists.txt\")
  file(GLOB_RECURSE files RELATIVE \"\${BIGA_DEP_SOURCE_DIR}\" \"\${BIGA_DEP_SOURCE_DIR}/CMakeLists.txt\")
  list(JOIN files \", \" files)
  biga_log_fatal(\"SOURCE_SUBDIR ${subdir}: the dep has no ${subdir}/CMakeLists.txt. It has: \${files}\")
endif()
file(WRITE \"\${BIGA_DEP_SOURCE_DIR}/CMakeLists.txt\" \"# biga_import_dependency(SOURCE_SUBDIR)
cmake_minimum_required(VERSION 3.28)
project(biga_source_subdir NONE)
add_subdirectory(${subdir})
\")
")
  set(was "")
  if(EXISTS "${file}")
    file(READ "${file}" was)
  endif()
  if(NOT was STREQUAL text)
    file(WRITE "${file}" "${text}")
  endif()
  set(${out} "${file}" PARENT_SCOPE)
endfunction()


# The target of a dep that is an OBJECT library, else empty. CMake gives its objects
# only to who links it directly, not through biga's wrapper: __biga_link_objects does.
function(__biga_dep_objects out wrapper)
  set(${out} "" PARENT_SCOPE)
  get_target_property(real ${wrapper} __biga_dep_target)
  if(real AND TARGET "${real}")
    get_target_property(aliased ${real} ALIASED_TARGET)
    if(aliased)
      set(real ${aliased})
    endif()
    get_target_property(type ${real} TYPE)
    get_target_property(imported ${real} IMPORTED)
    if(type STREQUAL "OBJECT_LIBRARY" AND NOT imported)
      set(${out} ${real} PARENT_SCOPE)
    endif()
  endif()
endfunction()


# For the find_dependency of the project's package (export.cmake).
function(__biga_dep_ask_components qualified)
  __biga_dep_wrapper(wrapper ${qualified})
  if(ARGN AND TARGET ${wrapper})
    get_target_property(components ${wrapper} __biga_dep_components)
    if(NOT components)
      set(components "")
    endif()
    list(APPEND components ${ARGN})
    list(REMOVE_DUPLICATES components)
    set_property(TARGET ${wrapper} PROPERTY __biga_dep_components ${components})
  endif()
endfunction()


# biga_dep_source_dir(<ns>::<target> <out>): the dep's checkout (patched), e.g.
# for internal headers outside its INCLUDE_DIR:
#   biga_dep_source_dir(assimp::assimp assimp_src)
#   target_include_directories(<target> SYSTEM PRIVATE "${assimp_src}/code")
function(biga_dep_source_dir qualified out)
  __biga_dep_wrapper(wrapper ${qualified})
  if(NOT TARGET ${wrapper})
    biga_log_fatal("biga_dep_source_dir(${qualified}): not imported with biga_import_dependency (yet: cmake/biga/deps.cmake runs first)")
  endif()
  get_target_property(src ${wrapper} __biga_dep_source)
  if(NOT src)
    biga_log_fatal("biga_dep_source_dir(${qualified}): it is the parent project's (${CMAKE_PROJECT_NAME}), whose sources biga doesn't know")
  endif()
  set(${out} "${src}" PARENT_SCOPE)
endfunction()


#-------------------------------------------------------------------------------
# biga_import_prebuilt(<ns>::<target> DIR <dir> [INCLUDE_DIR <dir>] [LIB <file>]
#                    [DLL <file>] [DEFINES ...] [OPTIONAL])
#
#   DIR          the library's root, relative to the project's dir or absolute
#   INCLUDE_DIR  include dir, relative to DIR (default include): the root the
#                SDK's docs include from (<sl/Camera.hpp>); code including its
#                subdirs flatly ("Camera.hpp") is fixed, not given more dirs
#   LIB          the library, relative to DIR (.so, .dylib, .a, .lib; with DLL,
#                its import .lib); none: headers only
#   DLL          Windows: the DLL, relative to DIR
#   DEFINES      macros for biga targets using it
#   OPTIONAL     DIR missing: skipped, no target (if(TARGET <ns>::<target>)); DEPS leave it out
#
# For libraries that can't be fetched and built (binary-only SDKs). A shared
# one's DLL is copied next to the exes and shared libs linking it (Windows),
# and its runtime file installed with them. Its headers and link file are not:
# keep it out of installed libs' DEPS (PRIVATE_DEPS of a SHARED lib, or exes).
#-------------------------------------------------------------------------------

function(biga_import_prebuilt qualified)
  cmake_parse_arguments(ARG "OPTIONAL" "DIR;INCLUDE_DIR;LIB;DLL" "DEFINES" ${ARGN})
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    biga_log_fatal("biga_import_prebuilt(${qualified}): unknown arguments '${ARG_UNPARSED_ARGUMENTS}'")
  endif()
  if(NOT qualified MATCHES "^[^:]+::[^:]+$")
    biga_log_fatal("biga_import_prebuilt: first arg must be ns::target, got '${qualified}'")
  endif()
  if(NOT ARG_DIR)
    biga_log_fatal("biga_import_prebuilt(${qualified}): needs DIR")
  endif()
  if(NOT DEFINED ARG_INCLUDE_DIR)
    set(ARG_INCLUDE_DIR include)
  endif()
  cmake_path(ABSOLUTE_PATH ARG_DIR BASE_DIRECTORY "${PROJECT_SOURCE_DIR}" NORMALIZE)

  # Nested biga projects share it: the first import wins.
  if(TARGET ${qualified})
    biga_log_status("Already imported -> ${qualified}")
    return()
  endif()
  if(NOT IS_DIRECTORY "${ARG_DIR}")
    if(ARG_OPTIONAL)
      biga_log_status("Not found, OPTIONAL -> ${qualified} (${ARG_DIR})")
      set_property(GLOBAL PROPERTY __biga_optional_${qualified} ON)
      return()
    endif()
    biga_log_fatal("biga_import_prebuilt(${qualified}): DIR ${ARG_DIR} not found")
  endif()
  foreach(file IN ITEMS "${ARG_INCLUDE_DIR}" "${ARG_LIB}" "${ARG_DLL}")
    if(NOT file STREQUAL "" AND NOT EXISTS "${ARG_DIR}/${file}")
      biga_log_fatal("biga_import_prebuilt(${qualified}): ${ARG_DIR}/${file} not found")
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
    # Linked by its path, a program looks for one without a SONAME there, also once installed.
    if(ARG_LIB MATCHES "\\.so(\\.[0-9.]+)?$" AND CMAKE_READELF)
      execute_process(COMMAND "${CMAKE_READELF}" -d "${ARG_DIR}/${ARG_LIB}" OUTPUT_VARIABLE dynamic ERROR_QUIET RESULT_VARIABLE rc)
      if(rc EQUAL 0 AND dynamic MATCHES "\\(?(NEEDED|SYMTAB)" AND NOT dynamic MATCHES "SONAME")
        set_target_properties(${qualified} PROPERTIES IMPORTED_NO_SONAME ON)
      endif()
    endif()
  endif()
  set_property(TARGET ${qualified} PROPERTY __biga_prebuilt ON)
  set_property(TARGET ${qualified} PROPERTY __biga_prebuilt_dir "${ARG_DIR}")
  set_property(GLOBAL APPEND PROPERTY __biga_tree_system ${qualified})
  biga_log_status("Prebuilt -> ${qualified} (${ARG_DIR})")
endfunction()


#-------------------------------------------------------------------------------
# biga_find_dependency(<package target> [PACKAGE <name>] [VERSION <min>]
#                    [COMPONENTS ...] [COMPILERS ...] [OPTIONAL] [DEV])
# biga_find_dependency(<ns>::<name> LIBRARY <names>... HEADER <header>
#                    [INCLUDE_DIR <dirs>...] [COMPILERS ...] [OPTIONAL] [DEV])
#
#   <package target>  the package's own target (Qt6::Widgets, Threads::Threads,
#                     or without :: as glfw), linked by that name in DEPS
#   PACKAGE           find_package name, when it isn't the target's namespace
#                     (or its name, without ::)
#   VERSION           minimum version
#   COMPONENTS        find_package components (Qt6: Widgets)
#   COMPILERS         minimum versions, <CMAKE_CXX_COMPILER_ID>=<version>
#   OPTIONAL          not found: skipped, no target (if(TARGET <it>)); DEPS leave it out
#   DEV               as biga_import_dependency's
#   LIBRARY           for a library without a CMake package (or whose find module
#                     makes no target): its file's name, without lib and extension
#                     (usb-1.0); several: the first there is
#   HEADER            what the code writes in its #include (libusb.h)
#   INCLUDE_DIR       where that starts, if not in include/ itself (libusb-1.0)
#
# A system (or vcpkg/Conan) package: found with find_package in the calling
# directory's scope, so its variables and functions are there as after a
# plain find_package. Installing a lib whose interface links it adds its
# find_dependency(<name> <VERSION> COMPONENTS ...) to the lib's package
# config. Not fetched, so none of biga_import_dependency's patches, lock,
# flags, BUILD_TYPE or install bundling: the machine provides it, and those
# installing your package install it too.
#-------------------------------------------------------------------------------

# Several names: the rest is for each.
macro(biga_find_dependency)
  __biga_split_names(__biga_find_names __biga_find_rest biga_find_dependency "${ARGN}")
  foreach(__biga_find_name IN LISTS __biga_find_names)
    __biga_find_one(${__biga_find_name} ${__biga_find_rest})
  endforeach()
  unset(__biga_find_names)
  unset(__biga_find_rest)
  unset(__biga_find_name)
endmacro()


macro(__biga_find_one)
  __biga_find_dependency_args(__biga_find_args ${ARGN})
  if(__biga_find_args)
    get_directory_property(__biga_find_before IMPORTED_TARGETS)
    set(__biga_find_had OFF)
    if(TARGET ${ARGV0})
      set(__biga_find_had ON)
    endif()
    if(NOT __biga_find_args_found)
      find_package(${__biga_find_args})
      __biga_remember_found(${__biga_find_args})
    endif()
    __biga_register_system(${ARGN})
  endif()
  unset(__biga_find_args)
  unset(__biga_find_args_found)
  unset(__biga_find_before)
  unset(__biga_find_had)
endmacro()


#-------------------------------------------------------------------------------
# biga_runtime_files(<files or dirs>... [DESTINATION <subdir>])
# biga_runtime_files(GENERATED <path> OUTPUT_VARIABLE <var>)
#
# Files the app loads at run time that nothing links (Qt's OpenSSL, plugins,
# data): copied into the runtime output dir (bin/, bin/<config>/ with
# multi-config generators) at build, when changed, and
# installed into bin/ if the dir's target is: not a test's, a NO_INSTALL
# target's, nor those of tests/, examples/ and benchmarks/ without a target of the dir's
# (__biga_install_runtime). A dir goes as a whole (bin/<dir>/), its files tracked
# at configure: an added file needs no reconfigure by hand. In another project,
# installed only with <project>_INSTALL ON, as biga_setup_export.
# DESTINATION: into bin/<subdir>/ instead (fonts/, a dir as bin/<subdir>/<dir>/).
# GENERATED: a file a build step writes (a compiled shader). <var> is the
# path for that step's add_custom_command(OUTPUT), which must be in the same
# CMakeLists.txt (configure stops without it): bin/<path> itself, or with
# multi-config generators a plain path biga copies to bin/<config>/<path>;
# installed to bin/<path>.
# Both forms are built with the dir's target (so `biga run <it>` has them), or
# with `all` in a dir without one (deps.cmake).
#-------------------------------------------------------------------------------

function(biga_runtime_files)
  if(NOT ARGN)
    biga_log_fatal("biga_runtime_files: needs files")
  endif()
  if("GENERATED" IN_LIST ARGN)
    __biga_runtime_generated(${ARGN})
    set(${__biga_out} "${${__biga_out}}" PARENT_SCOPE)
    return()
  endif()
  cmake_parse_arguments(ARG "" "DESTINATION" "" ${ARGN})
  if("DESTINATION" IN_LIST ARG_KEYWORDS_MISSING_VALUES OR NOT ARG_UNPARSED_ARGUMENTS)
    biga_log_fatal("biga_runtime_files(<files or dirs>... [DESTINATION <subdir>]), got '${ARGN}'")
  endif()
  set(dest "${CMAKE_INSTALL_BINDIR}")
  set(prefix "")
  __biga_runtime_dir(runtime)
  if(DEFINED ARG_DESTINATION)
    if(IS_ABSOLUTE "${ARG_DESTINATION}" OR ARG_DESTINATION MATCHES "(^|/)\\.\\.(/|$)")
      biga_log_fatal("biga_runtime_files: DESTINATION takes a dir in the exes' dir (fonts), got '${ARG_DESTINATION}'")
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
  set(shared "")
  __biga_runtime_target(runtime_target)
  foreach(path IN LISTS ARG_UNPARSED_ARGUMENTS)
    cmake_path(ABSOLUTE_PATH path BASE_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}" NORMALIZE)
    if(NOT EXISTS "${path}")
      biga_log_fatal("biga_runtime_files: no such file or dir: ${path}")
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
      # Two targets may need one file: one rule copies it.
      get_property(copied GLOBAL PROPERTY "__biga_runtime_copy_${output}")
      if(copied)
        list(GET copied 0 from)
        if(NOT from STREQUAL "${base}/${rel}")
          biga_log_fatal("biga_runtime_files: ${from} and ${base}/${rel} would both be ${output}: "
            "a DESTINATION sets them apart")
        endif()
        list(GET copied 1 by)
        list(APPEND shared ${by})
        continue()
      endif()
      set_property(GLOBAL PROPERTY "__biga_runtime_copy_${output}" "${base}/${rel}" ${runtime_target})
      add_custom_command(OUTPUT "${output}" DEPENDS "${base}/${rel}"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different "${base}/${rel}" "${output}" VERBATIM)
      list(APPEND outputs "${output}")
    endforeach()
  endforeach()
  list(REMOVE_DUPLICATES shared)
  list(REMOVE_ITEM shared ${runtime_target})
  __biga_defer_attach(${runtime_target} "${outputs}" "${shared}")
  # PROGRAMS: executable bits kept for tools; harmless on the rest.
  __biga_installs_all(installs)
  if(installs)
    __biga_defer_install_runtime("${dest}" "${files}" "${dirs}")
  endif()
  list(JOIN names ", " names)
  biga_log_status("Runtime files -> ${names}")
endfunction()


# At the end of the caller's dir, when its target is known.
function(__biga_defer_install_runtime dest files dirs)
  cmake_language(EVAL CODE "cmake_language(DEFER CALL __biga_install_runtime [[${dest}]] [[${files}]] [[${dirs}]])")
endfunction()


# What a target that isn't installed loads isn't either: a test's data, and
# maybe its private keys.
function(__biga_install_runtime dest files dirs)
  set(__biga_deferred ON)
  get_directory_property(target __biga_target)
  get_directory_property(of_tests __biga_not_installed)
  if(of_tests)
    return()
  elseif(target)
    get_target_property(no_install ${target} __biga_no_install)
    if(no_install)
      return()
    endif()
  else()
    file(RELATIVE_PATH rel "${PROJECT_SOURCE_DIR}" "${CMAKE_CURRENT_SOURCE_DIR}")
    if(rel MATCHES "^(tests|examples|benchmarks)(/|$)")
      return()
    endif()
  endif()
  if(files)
    install(PROGRAMS ${files} DESTINATION "${dest}" COMPONENT Runtime)
  endif()
  if(dirs)
    install(DIRECTORY ${dirs} DESTINATION "${dest}" USE_SOURCE_PERMISSIONS COMPONENT Runtime)
  endif()
endfunction()


# Right away after the dir's biga_make_*, else deferred to the end of the
# caller's dir: its biga_make_* may come after.
function(__biga_defer_attach runtime_target files others)
  get_directory_property(target __biga_target)
  if(target)
    __biga_attach_runtime(${runtime_target} "${files}" "${others}")
  else()
    cmake_language(EVAL CODE "cmake_language(DEFER CALL __biga_attach_runtime ${runtime_target} [[${files}]] [[${others}]])")
  endif()
endfunction()


function(__biga_runtime_target out)
  get_property(count GLOBAL PROPERTY __biga_runtime_files_n)
  if(count STREQUAL "")
    set(count 0)
  endif()
  math(EXPR next "${count} + 1")
  set_property(GLOBAL PROPERTY __biga_runtime_files_n ${next})
  set(${out} __biga_runtime_files_${count} PARENT_SCOPE)
endfunction()


# A target of their own: custom command outputs belong to a target of their
# directory. The dir's target (one per dir) depends on it; without one (or a
# header-only one), `all` builds it. others: such targets, of the calls that copy
# the files both name.
function(__biga_attach_runtime runtime_target files others)
  set(__biga_deferred ON)
  get_directory_property(target __biga_target)
  if(target)
    get_target_property(type ${target} TYPE)
  endif()
  if(target AND NOT type STREQUAL "INTERFACE_LIBRARY")
    add_custom_target(${runtime_target} DEPENDS ${files})
    add_dependencies(${target} ${runtime_target})
  else()
    add_custom_target(${runtime_target} ALL DEPENDS ${files})
  endif()
  if(others)
    add_dependencies(${runtime_target} ${others})
  endif()
endfunction()


# biga_runtime_files(GENERATED ...). Sets __biga_out (the var's name) and the var
# in the caller, biga_runtime_files, which passes it on.
macro(__biga_runtime_generated)
  cmake_parse_arguments(__biga_gen "" "GENERATED;OUTPUT_VARIABLE" "" ${ARGN})
  if(__biga_gen_UNPARSED_ARGUMENTS OR NOT __biga_gen_GENERATED OR NOT __biga_gen_OUTPUT_VARIABLE)
    biga_log_fatal("biga_runtime_files(GENERATED <path in the exes' dir> OUTPUT_VARIABLE <var>), got '${ARGN}'")
  endif()
  if(IS_ABSOLUTE "${__biga_gen_GENERATED}" OR __biga_gen_GENERATED MATCHES "(^|/)\\.\\.(/|$)")
    biga_log_fatal("biga_runtime_files: GENERATED takes a path in the exes' dir (shaders/blit.spv), got '${__biga_gen_GENERATED}'")
  endif()
  __biga_runtime_dir(__biga_dir)
  set(__biga_file "${__biga_dir}/${__biga_gen_GENERATED}")
  set(__biga_written "${__biga_file}")
  # Per config (bin/$<CONFIG>/): the step writes one plain path, which a
  # missing step can be checked on at configure, and biga copies it per config.
  if(__biga_file MATCHES "\\$<")
    set(__biga_written "${CMAKE_CURRENT_BINARY_DIR}/biga_runtime/${__biga_gen_GENERATED}")
    add_custom_command(OUTPUT "${__biga_file}" DEPENDS "${__biga_written}"
      COMMAND ${CMAKE_COMMAND} -E copy_if_different "${__biga_written}" "${__biga_file}" VERBATIM)
  endif()
  # Ninja makes the dir a step writes in, make doesn't.
  cmake_path(GET __biga_written PARENT_PATH __biga_sub)
  if(NOT __biga_sub MATCHES "\\$<")
    file(MAKE_DIRECTORY "${__biga_sub}")
  endif()
  __biga_installs_all(__biga_installs)
  if(__biga_installs)
    cmake_path(GET __biga_gen_GENERATED PARENT_PATH __biga_sub)
    __biga_defer_install_runtime("${CMAKE_INSTALL_BINDIR}/${__biga_sub}" "${__biga_written}" "")
  endif()
  # Deferred: the step's add_custom_command and the dir's biga_make_* may come
  # after this call.
  __biga_call_site(__biga_site "biga_runtime_files\\([^)]*GENERATED[ \t\n]+${__biga_gen_GENERATED}" "biga_runtime_files\\(")
  cmake_language(EVAL CODE "cmake_language(DEFER CALL __biga_attach_generated
    [[${__biga_written}]] [[${__biga_file}]] [[${__biga_gen_OUTPUT_VARIABLE}]] [[${__biga_site}]])")
  biga_log_status("Runtime files -> ${__biga_gen_GENERATED} (generated)")
  set(__biga_out ${__biga_gen_OUTPUT_VARIABLE})
  set(${__biga_out} "${__biga_written}")
endmacro()


# End of the caller's dir: a rule must write the file.
function(__biga_attach_generated written file var site)
  set(__biga_deferred ON)
  get_source_file_property(generated "${written}" GENERATED)
  if(NOT generated)
    biga_log_fatal("biga_runtime_files(GENERATED) at ${site}: nothing writes ${written}. Add the step "
      "that does, an add_custom_command whose OUTPUT is the path in ${var}, to "
      "${CMAKE_CURRENT_SOURCE_DIR}/CMakeLists.txt")
  endif()
  __biga_runtime_target(runtime_target)
  __biga_attach_runtime(${runtime_target} "${file}" "")
endfunction()


# The exes' dir: multi-config generators put them in a per-config subdir of
# it (unless it holds a generator expression itself).
function(__biga_runtime_dir out)
  set(dir "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}")
  if(__biga_multi_config AND NOT dir MATCHES "\\$<")
    string(APPEND dir "/$<CONFIG>")
  endif()
  set(${out} "${dir}" PARENT_SCOPE)
endfunction()


# A plain BUILD_SHARED_LIBS (set() without CACHE) wins over the cache entry
# in every dep's scope: it reaches all deps imported after it, and hides their
# OPTIONS BUILD_SHARED_LIBS=... Found by a probe value in the cache (a plain
# variable still reads its own), then the entry put back. Once per configure.
function(__biga_warn_plain_shared cached was)
  get_property(warned GLOBAL PROPERTY __biga_plain_shared_warned)
  if(warned OR NOT DEFINED BUILD_SHARED_LIBS)
    return()
  endif()
  set(BUILD_SHARED_LIBS __biga_probe CACHE STRING "" FORCE)
  set(plain "${BUILD_SHARED_LIBS}")
  if(cached)
    set(BUILD_SHARED_LIBS "${was}" CACHE BOOL "Build shared libraries" FORCE)
  else()
    unset(BUILD_SHARED_LIBS CACHE)
  endif()
  if(NOT plain STREQUAL "__biga_probe")
    set_property(GLOBAL PROPERTY __biga_plain_shared_warned ON)
    biga_log_warning("BUILD_SHARED_LIBS is set as a plain variable (${plain}, set() without CACHE): "
      "it reaches every dep imported after it, and hides their OPTIONS BUILD_SHARED_LIBS=... "
      "Drop it: give each dep its own OPTIONS BUILD_SHARED_LIBS=..., or BIGA_DEPS_SHARED for all (docs/dependencies.md, \"Shared or static\")")
  endif()
endfunction()


# biga wrapper target of the imported dep `qualified`.
function(__biga_dep_wrapper out qualified)
  string(REPLACE "::" "_" id "${qualified}")
  set(${out} __biga_dep_${id} PARENT_SCOPE)
endfunction()


#-------------------------------------------------------------------------------
# Internals
#-------------------------------------------------------------------------------

# A later import of a configured repo: OPTIONS or a BUILD_TYPE (`build_type`,
# empty: none given) other than its first import's would be silently
# ignored, so warned (the same ones, from nested biga projects importing one
# dep each, are fine).
function(__biga_check_reimport qualified fetch_id options build_type)
  get_property(first GLOBAL PROPERTY __biga_configured_${fetch_id})
  get_property(first_options GLOBAL PROPERTY __biga_options_${fetch_id})
  get_property(first_build_type GLOBAL PROPERTY __biga_build_type_${fetch_id})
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
    biga_log_warning("biga_import_dependency(${qualified}): its repo is already configured, by the "
      "import of ${first}, so this one's ${ignored} can't apply. Give them to that first import.")
  endif()
endfunction()


# A DEV dep, for tests, examples and tools: skipped when the project is inside
# another one, which doesn't build them. What the project's own targets may use
# is checked at both (__biga_check_dev): its author would never see the failure.
function(__biga_dev_dep out dep)
  set(${out} OFF PARENT_SCOPE)
  if(PROJECT_IS_TOP_LEVEL)
    set_property(GLOBAL APPEND PROPERTY __biga_dev_${PROJECT_NAME} ${dep})
    return()
  endif()
  set_property(GLOBAL APPEND PROPERTY __biga_dev_skipped_${PROJECT_NAME} ${dep})
  biga_log_status("Not needed here, DEV -> ${dep}")
  set(${out} ON PARENT_SCOPE)
endfunction()


function(__biga_check_dev target dep)
  get_property(skipped GLOBAL PROPERTY __biga_dev_skipped_${PROJECT_NAME})
  if(dep IN_LIST skipped)
    biga_log_fatal("${target} uses ${dep}, which ${PROJECT_NAME}'s cmake/biga/deps.cmake has as DEV: not there when "
      "${PROJECT_NAME} is inside another project. Remove DEV, or add the target only if(PROJECT_IS_TOP_LEVEL)")
  endif()
  get_property(dev GLOBAL PROPERTY __biga_dev_${PROJECT_NAME})
  if(dep IN_LIST dev)
    set(own_targets "${PROJECT_SOURCE_DIR}/targets")
    cmake_path(IS_PREFIX own_targets "${CMAKE_CURRENT_SOURCE_DIR}" NORMALIZE inside)
    if(inside)
      biga_log_fatal("${target} uses ${dep}, which is DEV in cmake/biga/deps.cmake: only for tests/, examples/ and benchmarks/. Projects "
        "that use this one build targets/ without it: remove DEV")
    endif()
  endif()
endfunction()


# biga_find_dependency's find_package arguments; empty when the target is
# already there (a parent biga project found it), or it's DEV and not needed.
# <out>_found: that same search was made here and gave the target too. Searching
# again runs the find module again, and many make their targets without looking
# if they are there.
function(__biga_find_dependency_args out target)
  cmake_parse_arguments(ARG "OPTIONAL;DEV" "PACKAGE;VERSION;HEADER" "COMPONENTS;COMPILERS;LIBRARY;INCLUDE_DIR" ${ARGN})
  set(${out} "" PARENT_SCOPE)
  set(${out}_found OFF PARENT_SCOPE)
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    biga_log_fatal("biga_find_dependency(${target}): unknown arguments '${ARG_UNPARSED_ARGUMENTS}'")
  endif()
  if(NOT target MATCHES "^([^:$<>]+)(::[^:$<>]+)*$")
    biga_log_fatal("biga_find_dependency: first arg must be the package's target (ns::name), got '${target}'")
  endif()
  set(package ${CMAKE_MATCH_1})
  if(ARG_PACKAGE)
    set(package ${ARG_PACKAGE})
  endif()
  if(ARG_DEV)
    __biga_dev_dep(skip ${target})
    if(skip)
      return()
    endif()
  endif()
  __biga_check_compilers("biga_find_dependency(${target})" ${ARG_COMPILERS})
  get_property(seen GLOBAL PROPERTY __biga_system_${target} SET)
  if(TARGET ${target} AND seen)
    biga_log_status("Already found -> ${target}")
    return()
  endif()
  if("LIBRARY" IN_LIST ARGN OR "HEADER" IN_LIST ARGN OR "INCLUDE_DIR" IN_LIST ARGN)
    if(ARG_PACKAGE OR ARG_VERSION OR ARG_COMPONENTS)
      biga_log_fatal("biga_find_dependency(${target}): PACKAGE, VERSION and COMPONENTS are for a CMake package, "
        "LIBRARY and HEADER for a library without one: its file doesn't tell its version")
    endif()
    list(LENGTH __biga_find_names names)
    if(names GREATER 1)
      biga_log_fatal("biga_find_dependency(${target}): LIBRARY and HEADER are of one library: a call for each name")
    endif()
    __biga_find_library(${target} "${ARG_LIBRARY}" "${ARG_HEADER}" "${ARG_INCLUDE_DIR}" "${ARG_OPTIONAL}")
    return()
  endif()
  set(args ${package} ${ARG_VERSION} QUIET)
  if(ARG_COMPONENTS)
    list(APPEND args COMPONENTS ${ARG_COMPONENTS})
  endif()
  set(${out} ${args} PARENT_SCOPE)
  # The variables may be gone: found in a function.
  string(TOUPPER "${package}" upper)
  get_property(before DIRECTORY PROPERTY __biga_found_${package})
  if(TARGET ${target} AND before STREQUAL "${args}" AND (${package}_FOUND OR ${upper}_FOUND))
    set(${out}_found ON PARENT_SCOPE)
  endif()
endfunction()


# biga_find_dependency(LIBRARY HEADER INCLUDE_DIR): the target, of the file and the
# dir found. Looked for in every configure: no cache entry keeps an old answer.
function(__biga_find_library target names header dirs optional)
  set(call "biga_find_dependency(${target})")
  if(names STREQUAL "" OR header STREQUAL "")
    biga_log_fatal("${call}: LIBRARY <its file's name, without lib and extension> and HEADER <what your #include says>, both")
  endif()
  foreach(path IN LISTS header dirs)
    if(IS_ABSOLUTE "${path}" OR path MATCHES "(^|/)\\.\\.(/|$)")
      biga_log_fatal("${call}: '${path}': HEADER and INCLUDE_DIR are paths in include/ (${header}); to look in another "
        "place, CMAKE_PREFIX_PATH, e.g. in a user preset")
    endif()
  endforeach()
  unset(library)
  unset(include)
  find_library(library NAMES ${names} NO_CACHE)
  find_path(include NAMES "${header}" PATH_SUFFIXES ${dirs} NO_CACHE)
  if(NOT library OR NOT include)
    set(missing "")
    if(NOT library)
      list(JOIN names " or " text)
      list(APPEND missing "library file ${text}")
    endif()
    if(NOT include)
      set(text "header ${header}")
      if(dirs)
        list(JOIN dirs " or " in)
        string(APPEND text " (in ${in})")
      endif()
      list(APPEND missing "${text}")
    endif()
    list(JOIN missing " and no " missing)
    if(optional)
      biga_log_status("Not found, OPTIONAL -> ${target} (no ${missing})")
      set_property(GLOBAL PROPERTY __biga_optional_${target} ON)
      return()
    endif()
    # There, in a dir of its own: what INCLUDE_DIR is for.
    set(hint "")
    if(library AND NOT include)
      set(places "")
      cmake_path(CONVERT "$ENV{CMAKE_PREFIX_PATH}" TO_CMAKE_PATH_LIST environment)
      foreach(prefix IN LISTS CMAKE_PREFIX_PATH environment CMAKE_SYSTEM_PREFIX_PATH)
        file(GLOB found RELATIVE "${prefix}/include" "${prefix}/include/*/${header}")
        foreach(each IN LISTS found)
          string(REGEX REPLACE "/.*" "" each "${each}")
          list(APPEND places "INCLUDE_DIR ${each}")
        endforeach()
      endforeach()
      list(REMOVE_DUPLICATES places)
      list(JOIN places " or " places)
      if(places)
        set(hint " There is one with ${places}.")
      endif()
    endif()
    biga_log_fatal("${call}: no ${missing} found.${hint} Install it, with its development files, or point "
      "CMAKE_PREFIX_PATH at it, e.g. with a user preset (docs/dependencies.md)")
  endif()
  add_library(${target} INTERFACE IMPORTED)
  set_target_properties(${target} PROPERTIES
    INTERFACE_LINK_LIBRARIES "${library}" INTERFACE_INCLUDE_DIRECTORIES "${include}")
  set_property(GLOBAL APPEND PROPERTY __biga_dep_names ${target})
  set_property(GLOBAL PROPERTY __biga_system_${target} "${target}||")
  # For who installs a lib that has it in its interface.
  set(code "if(NOT TARGET ${target})
  unset(__biga_library)
  unset(__biga_include)
  find_library(__biga_library NAMES ${names} NO_CACHE)
  find_path(__biga_include NAMES \"${header}\" PATH_SUFFIXES ${dirs} NO_CACHE)
  if(NOT __biga_library OR NOT __biga_include)
    set(\${CMAKE_FIND_PACKAGE_NAME}_FOUND FALSE)
    set(\${CMAKE_FIND_PACKAGE_NAME}_NOT_FOUND_MESSAGE \"it needs ${target}: a library file (${names}) and the header ${header}\")
    return()
  endif()
  add_library(${target} INTERFACE IMPORTED)
  set_target_properties(${target} PROPERTIES
    INTERFACE_LINK_LIBRARIES \"\${__biga_library}\" INTERFACE_INCLUDE_DIRECTORIES \"\${__biga_include}\")
  unset(__biga_library)
  unset(__biga_include)
endif()
")
  string(REPLACE ";" " " code "${code}")
  set_property(GLOBAL PROPERTY __biga_system_library_${target} "${code}")
  biga_log_status("System -> ${target} (${library}, ${include})")
endfunction()


# By directory, as the targets and variables of a find_package.
function(__biga_remember_found package)
  set_property(DIRECTORY PROPERTY __biga_found_${package} "${ARGV}")
endfunction()


# After biga_find_dependency's find_package, in its scope (<package>_FOUND,
# _VERSION, _DIR, _CONSIDERED_*). The installed config's find_dependency is
# keyed by the target (__biga_system_<target>, alias resolved).
function(__biga_register_system target)
  cmake_parse_arguments(ARG "OPTIONAL;DEV" "PACKAGE;VERSION" "COMPONENTS;COMPILERS" ${ARGN})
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

  # A find module may make its target without having found anything
  # (<x>_LIBRARY-NOTFOUND in it). One that sets neither name says nothing.
  string(TOUPPER "${package}" upper)
  set(missing OFF)
  if((DEFINED ${package}_FOUND AND NOT ${package}_FOUND) AND NOT ${upper}_FOUND)
    set(missing ON)
  endif()
  # There before looking (a parent's), and not what a find module left: used.
  get_property(left GLOBAL PROPERTY __biga_find_left_${target})
  if(missing AND __biga_find_had AND NOT left)
    set(missing OFF)
    get_target_property(real ${target} ALIASED_TARGET)
    if(NOT real)
      set(real ${target})
    endif()
    get_target_property(dep ${real} __biga_dep_name)
    if(NOT dep)
      __biga_wrapper_of(dep ${real})
    endif()
    if(dep) # an import, that whoever has it installs
      biga_log_status("Parent's copy -> ${target} (${CMAKE_PROJECT_NAME} has it, and ${request} isn't in the system)")
      return()
    endif()
  endif()
  if(NOT TARGET ${target} OR missing)
    if(NOT missing AND ${package}_FOUND)
      get_directory_property(imported IMPORTED_TARGETS)
      # A find module: what it made, not what was there.
      if(NOT ${package}_DIR AND __biga_find_before)
        list(REMOVE_ITEM imported ${__biga_find_before})
      endif()
      __biga_module_library(library ${package})
      if(NOT imported AND NOT "${library}" STREQUAL "")
        biga_log_fatal("biga_find_dependency(${target}): ${request} found, but its find module only sets variables, it makes "
          "no target. Have biga look for the library itself, with the header your code includes: "
          "biga_find_dependency(${target} LIBRARY ${library} HEADER <header>)")
      endif()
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
      biga_log_fatal("biga_find_dependency(${target}): ${request} found (${${package}_DIR}), but it has "
        "no ${target}. ${which}: ${imported}. Missing COMPONENTS?")
    endif()
    if(ARG_OPTIONAL)
      biga_log_status("Not found, OPTIONAL -> ${target} (${request})")
      set_property(GLOBAL PROPERTY __biga_optional_${target} ON)
      if(TARGET ${target})
        set_property(GLOBAL PROPERTY __biga_find_left_${target} ON)
        biga_log_warning("biga_find_dependency(${target}): ${package} wasn't found, but its find module makes ${target} "
          "all the same: check if(${package}_FOUND), not if(TARGET ${target})")
      endif()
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
    biga_log_fatal("biga_find_dependency(${target}): ${request} not found.${considered} Install it, or "
      "point CMAKE_PREFIX_PATH (or ${package}_DIR) at it, e.g. with a user preset; vcpkg and "
      "Conan: their toolchain file (docs/dependencies.md)")
  endif()

  # Its targets are those of the version loaded first; a second find_package only
  # changes the variables.
  if(NOT "${${package}_VERSION}" STREQUAL "")
    get_property(loaded DIRECTORY PROPERTY __biga_loaded_${package})
    if(loaded AND NOT loaded VERSION_EQUAL "${${package}_VERSION}")
      # Else the next configure finds this one first, and works here only.
      unset(${package}_DIR CACHE)
      biga_log_fatal("biga_find_dependency(${target}): ${request} is ${${package}_VERSION} here, but ${package} ${loaded} "
        "is loaded by a biga_find_dependency before. Give that one the same VERSION")
    endif()
    set_property(DIRECTORY PROPERTY __biga_loaded_${package} "${${package}_VERSION}")
  endif()

  get_target_property(real ${target} ALIASED_TARGET)
  if(NOT real)
    set(real ${target})
  endif()
  string(REPLACE ";" "," components "${ARG_COMPONENTS}")
  set_property(GLOBAL PROPERTY __biga_system_${real} "${package}|${ARG_VERSION}|${components}")
  set_property(GLOBAL APPEND PROPERTY __biga_dep_names ${target})
  set_property(GLOBAL PROPERTY __biga_system_${target} "${package}|${ARG_VERSION}|${components}")
  set_property(GLOBAL PROPERTY __biga_system_version_${target} "${${package}_VERSION}")
  set(found "${package}")
  if(DEFINED ${package}_VERSION AND NOT "${${package}_VERSION}" STREQUAL "")
    string(APPEND found " ${${package}_VERSION}")
  endif()
  if(${package}_DIR)
    string(APPEND found ", ${${package}_DIR}")
  endif()
  biga_log_status("System -> ${target} (${found})")
  __biga_find_module_files(modules ${package})
  set_property(GLOBAL PROPERTY __biga_find_modules_${package} "${modules}")
  __biga_check_build_type(${real} ${target} ${package} "${${package}_DIR}")
endfunction()


# The library a find module that makes no target left in a variable, as its file's
# name: only for a message, as these variables have no fixed names.
function(__biga_module_library out package)
  set(${out} "" PARENT_SCOPE)
  string(TOUPPER "${package}" upper)
  foreach(name ${package} ${upper})
    foreach(var LIBRARY LIBRARIES)
      foreach(file IN LISTS ${name}_${var})
        if(IS_ABSOLUTE "${file}")
          cmake_path(GET file FILENAME file)
          string(REGEX REPLACE "\\.(so|a|dylib|tbd|lib|dll\\.a|framework)([.][0-9.]+)?$" "" file "${file}")
          if(NOT WIN32)
            string(REGEX REPLACE "^lib" "" file "${file}")
          endif()
          set(${out} "${file}" PARENT_SCOPE)
          return()
        endif()
      endforeach()
    endforeach()
  endforeach()
endfunction()


# A package installed for other build types only: its include dirs are each
# behind a $<CONFIG:...>, none this build's, so it gives nothing: a header not
# found or, with another copy in the system's dirs, undefined symbols. Conan's
# are so. Any other expression in them, or a multi-config generator: nothing said.
# Nor of a target with a file: CMake takes the build type it has, $<CONFIG> too.
function(__biga_check_build_type real target package dir)
  get_target_property(dirs ${real} INTERFACE_INCLUDE_DIRECTORIES)
  get_target_property(type ${real} TYPE)
  get_target_property(configs ${real} IMPORTED_CONFIGURATIONS)
  if(__biga_multi_config OR NOT CMAKE_BUILD_TYPE OR configs OR NOT type STREQUAL "INTERFACE_LIBRARY")
    return()
  endif()
  if(NOT dirs)
    # One for all of a package's (openssl::openssl): as the first of those.
    get_target_property(links ${real} INTERFACE_LINK_LIBRARIES)
    string(REGEX MATCHALL "([A-Za-z0-9_.+-]+::)+[A-Za-z0-9_.+-]+" links "${links}")
    foreach(link IN LISTS links)
      if(TARGET ${link} AND NOT link IN_LIST ARGN)
        get_target_property(dirs ${link} INTERFACE_INCLUDE_DIRECTORIES)
        if(dirs)
          __biga_check_build_type(${link} ${target} ${package} "${dir}" ${ARGN} ${real})
          return()
        endif()
      endif()
    endforeach()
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
  # One line, which `biga add --system` shows from the configure log.
  __biga_log_msg(NOTICE "biga: maybe: ${target}${dir} is installed for ${types}, not for ${CMAKE_BUILD_TYPE}, this build's type: "
    "the build gets neither its headers nor its libraries. If ${package} comes from Conan: conan install again, with -s build_type=${CMAKE_BUILD_TYPE}")
endfunction()


# `call`: the call, for messages (biga_import_dependency(fmt::fmt)).
function(__biga_check_compilers call)
  foreach(floor IN LISTS ARGN)
    if(NOT floor MATCHES "^([A-Za-z]+)=([0-9.]+)$")
      biga_log_fatal("${call}: COMPILERS must be ID=VERSION, got: ${floor}")
    endif()
    if(CMAKE_MATCH_1 STREQUAL CMAKE_CXX_COMPILER_ID AND CMAKE_CXX_COMPILER_VERSION VERSION_LESS CMAKE_MATCH_2)
      biga_log_fatal("${call}: needs ${CMAKE_MATCH_1} ${CMAKE_MATCH_2}+, found ${CMAKE_CXX_COMPILER_VERSION}")
    endif()
  endforeach()
endfunction()


# CACHE FORCE: the only way to override the dep's own cache entries before its
# add_subdirectory (CMAKE_ARGS doesn't apply there). Not CMAKE_* (__biga_build_dep).
function(__biga_set_options)
  foreach(opt IN LISTS ARGN)
    if(NOT opt MATCHES "^([^=]+)=(.*)$")
      biga_log_fatal("biga_import_dependency: OPTIONS must be KEY=VALUE, got: ${opt}")
    endif()
    # CMAKE_* would reach every later dep and own target: __biga_build_dep's.
    string(FIND "${opt}" "CMAKE_" at)
    if(NOT at EQUAL 0)
      set(${CMAKE_MATCH_1} "${CMAKE_MATCH_2}" CACHE STRING "" FORCE)
    endif()
  endforeach()
endfunction()


# What a dep's sources are: <url>@<tag> [submodules:...] [patch:<hashes>].
function(__biga_source_stamp out url tag submodules patch)
  # The URL, not just fetch_id: that drops the host (github vs gitlab org/repo).
  set(stamp "${url}@${tag}")
  # Only when set: stamps from before SUBMODULES stay valid (the default's
  # missing submodules are fetched into the checkout below).
  if(NOT "${submodules}" STREQUAL "") # OFF too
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
  set(${out} "${stamp}" PARENT_SCOPE)
endfunction()


# Whether its repo is imported already; warned when that import is another version.
function(__biga_seen_before out qualified fetch_id stamp tag)
  # Nested biga projects: a second TAG would swap sources under the first build.
  set(${out} OFF PARENT_SCOPE)
  get_property(seen GLOBAL PROPERTY __biga_fetched_${fetch_id})
  if(seen)
    if(NOT seen STREQUAL stamp)
      get_property(first GLOBAL PROPERTY __biga_importer_${fetch_id})
      get_property(first_tag GLOBAL PROPERTY __biga_tag_${fetch_id})
      if(first STREQUAL PROJECT_NAME)
        biga_log_warning("biga_import_dependency(${qualified}): already imported as ${seen}, ignoring ${stamp}")
      else()
        # A nested biga project's messages are hidden, as any dep's: at the end.
        if(tag STREQUAL first_tag)
          set(tag "")
        endif()
        set_property(GLOBAL APPEND PROPERTY __biga_ignored_imports
          "${PROJECT_SOURCE_DIR}|${PROJECT_NAME}|${qualified}|${fetch_id}|${tag}|${seen}|${stamp}")
      endif()
    endif()
    set(${out} ON PARENT_SCOPE)
  endif()
endfunction()


# Makes `src` hold `url`@`tag` + `patch`, fetching only when its stamp differs.
# `submodules`: empty (all), OFF or paths.
function(__biga_sync_source out qualified ns url tag patch submodules fetch_id src)
  __biga_source_stamp(stamp "${url}" "${tag}" "${submodules}" "${patch}")
  __biga_seen_before(seen ${qualified} ${fetch_id} "${stamp}" "${tag}")
  if(seen)
    set(${out} "Already imported -> ${qualified}" PARENT_SCOPE)
    return()
  endif()
  set_property(GLOBAL PROPERTY __biga_fetched_${fetch_id} "${stamp}")
  __biga_locked_commit(locked "${url}@${tag}")

  # Build dirs configured at once share BIGA_DEPS_DIR.
  if(NOT IS_DIRECTORY "${BIGA_DEPS_DIR}")
    # Made by biga: ignored by git, whatever repo it lands in (a plain parent's
    # has no .deps/ in its .gitignore). As in cmake/biga/internal/biga.cmake and biga's CLI.
    file(WRITE "${BIGA_DEPS_DIR}/.gitignore" "*\n")
  endif()
  file(LOCK "${BIGA_DEPS_DIR}/${fetch_id}.lock" GUARD FUNCTION TIMEOUT 600 RESULT_VARIABLE lock_rc)
  if(NOT lock_rc EQUAL 0)
    biga_log_fatal("biga_import_dependency(${qualified}): cannot lock ${fetch_id}: ${lock_rc}")
  endif()

  # Stamp file: the stamp, then the fetched commit.
  set(stamp_file "${BIGA_DEPS_DIR}/${fetch_id}.stamp")
  set(old "")
  set(commit "")
  if(EXISTS "${stamp_file}" AND IS_DIRECTORY "${src}")
    file(STRINGS "${stamp_file}" old_lines)
    list(POP_FRONT old_lines old commit)
  endif()
  if(old STREQUAL stamp AND commit AND (NOT locked OR commit STREQUAL locked))
    __biga_warn_if_dirty("${src}" ${qualified} ${fetch_id})
    __biga_lock_record(${qualified} "${url}@${tag}" ${commit})
    set(status "Fetched already -> ${qualified}")
    # A checkout from a biga that fetched no submodules gets them now.
    if("${submodules}" STREQUAL "" AND EXISTS "${src}/.gitmodules")
      __biga_submodules_missing(missing "${src}")
      if(missing)
        __biga_fetch_submodules(${qualified} "${url}" "" "${src}" OFF)
        set(status "Submodules fetched -> ${qualified}")
      endif()
    endif()
    __biga_submodules_note(note "${src}")
    set(${out} "${status}${note}" PARENT_SCOPE)
    return()
  endif()

  set(ref "${tag}")
  if(locked)
    set(ref ${locked})
  endif()
  __biga_check_clean("${src}" ${ns} ${fetch_id} "${patch}")
  __biga_fetch_source(new_commit ${qualified} "${url}" "${ref}" "${tag}" "${patch}" "${submodules}"
    ${fetch_id} "${src}")
  file(WRITE "${stamp_file}" "${stamp}\n${new_commit}\n")
  file(REMOVE "${BIGA_DEPS_DIR}/${fetch_id}.own")
  set_property(GLOBAL PROPERTY __biga_fresh_${fetch_id} ON)
  __biga_lock_record(${qualified} "${url}@${tag}" ${new_commit})
  if(old STREQUAL stamp AND commit)
    set(status "Updated (${commit} => ${new_commit}, deps.lock) -> ${qualified}")
  elseif(old)
    set(status "Updated (${old} => ${stamp}) -> ${qualified}")
  else()
    set(status "From fetch -> ${qualified}")
  endif()
  __biga_mirror_url(fetch_url "${url}")
  get_property(vendored GLOBAL PROPERTY __biga_from_vendor_${fetch_id})
  if(vendored)
    string(APPEND status "  (cmake/biga/vendor/)")
  elseif(NOT fetch_url STREQUAL url)
    string(APPEND status "  (mirror: ${fetch_url})")
  endif()
  __biga_submodules_note(note "${src}")
  set(${out} "${status}${note}" PARENT_SCOPE)
endfunction()


# The commit deps.lock holds for `source` (URL@TAG), or empty.
function(__biga_locked_commit out source)
  get_property(lines GLOBAL PROPERTY __biga_lock)
  foreach(line IN LISTS lines)
    if(line MATCHES "^[^ ]+ (.+) ([^ ]+)$" AND CMAKE_MATCH_1 STREQUAL source)
      set(${out} ${CMAKE_MATCH_2} PARENT_SCOPE)
      return()
    endif()
  endforeach()
  set(${out} "" PARENT_SCOPE)
endfunction()


function(__biga_check_locked qualified url tag)
  if(NOT BIGA_DEPS_LOCKED OR DEFINED ENV{__BIGA_RELOCK})
    return()
  endif()
  __biga_locked_commit(commit "${url}@${tag}")
  if(NOT commit)
    if(NOT BIGA_DEPS_LOCK)
      biga_log_fatal("biga_import_dependency(${qualified}): BIGA_DEPS_LOCKED (--locked) needs the lock file, and "
        "BIGA_DEPS_LOCK is empty, which turns it off")
    endif()
    file(RELATIVE_PATH lock "${CMAKE_SOURCE_DIR}" "${BIGA_DEPS_LOCK}")
    biga_log_fatal("biga_import_dependency(${qualified}): ${url}@${tag} isn't in ${lock}, and "
      "BIGA_DEPS_LOCKED (--locked) doesn't let configure add it. Configure without it, "
      "`biga config --no-locked`, and commit ${lock}.")
  endif()
endfunction()


function(__biga_lock_record qualified source commit)
  set_property(GLOBAL APPEND PROPERTY __biga_lock_out "${qualified} ${source} ${commit}")
endfunction()


# Can the import `call`, whose name has variables, be the one of `name`? What each
# variable would hold is a word of `text` (the foreach's list): one taken out of
# it isn't imported any more.
function(__biga_name_made_of out call name text)
  set(${out} OFF PARENT_SCOPE)
  string(REGEX REPLACE "^[^(]*\\([ \t\r\n]*\"?([^ \t\r\n\"]*).*$" "\\1" pattern "${call}")
  string(REGEX MATCHALL "[$]{[^}]*}" vars "${pattern}")
  string(REGEX REPLACE "[$]{[^}]*}" "@" pattern "${pattern}")
  string(REGEX REPLACE "([.+*?^$()|\\])" "\\\\\\1" pattern "${pattern}")
  string(REPLACE "@" "(.+)" pattern "${pattern}")
  if(NOT name MATCHES "^${pattern}$")
    return()
  endif()
  list(LENGTH vars count)
  set(values "")
  foreach(i RANGE 1 ${count})
    list(APPEND values "${CMAKE_MATCH_${i}}")
  endforeach()
  foreach(value IN LISTS values)
    string(REGEX REPLACE "([.+*?^$()|\\])" "\\\\\\1" value "${value}")
    if(NOT text MATCHES "(^|[ \t\r\n\"(])${value}([ \t\r\n\")]|$)")
      return()
    endif()
  endforeach()
  set(${out} ON PARENT_SCOPE)
endfunction()


# Deferred to the end of the top-level configure: nested biga projects import
# their deps after the parent's deps.cmake. Rewritten only when it changes.
function(__biga_write_lock file)
  set(__biga_deferred ON)
  if(BIGA_DEPS_LOCKED AND NOT DEFINED ENV{__BIGA_RELOCK})
    return()
  endif()
  get_property(lines GLOBAL PROPERTY __biga_lock_out)
  if(NOT lines AND NOT EXISTS "${file}")
    return()
  endif()
  # Those of another system (if(WIN32)): not imported here, and deps.cmake or another
  # .cmake file of cmake/, of this project or one inside it, still has them (with that TAG, or one in a
  # variable, unknown here).
  set(text "")
  get_property(dirs GLOBAL PROPERTY __biga_deps_dirs)
  set(root_text "")
  foreach(dir IN LISTS dirs)
    file(GLOB files "${dir}/cmake/biga/*.cmake" "${dir}/cmake/*.cmake")
    foreach(each IN LISTS files)
      file(READ "${each}" more)
      string(APPEND text "\n${more}")
    endforeach()
    if(EXISTS "${dir}/CMakeLists.txt")
      file(READ "${dir}/CMakeLists.txt" more)
      string(APPEND root_text "\n${more}")
    endif()
  endforeach()
  string(REGEX REPLACE "(^|\n)[ \t]*#[^\n]*" "\\1" text "${text}")
  string(REGEX REPLACE "[][;]" " " text "${text}")
  string(REGEX REPLACE "(^|\n)[ \t]*#[^\n]*" "\\1" root_text "${root_text}")
  string(REGEX REPLACE "[][;]" " " root_text "${root_text}")
  # A name with variables, of a foreach: Vorbis::${lib}.
  string(REGEX MATCHALL "biga_import_dependency[ \t]*\\([ \t\r\n]*[^ \t\r\n()]*[$]{[^ \t\r\n()]*[ \t\r\n][^()]*" made "${text}")
  get_property(was GLOBAL PROPERTY __biga_lock)
  foreach(line IN LISTS was)
    if(NOT line MATCHES "^([^ ]+) .+@([^@]+) [0-9a-f]+$")
      continue()
    endif()
    set(tag "${CMAKE_MATCH_2}")
    set(import "${CMAKE_MATCH_1}")
    string(REGEX REPLACE "([.+*?^$()|\\])" "\\\\\\1" name "${import}")
    string(REGEX REPLACE "([.+*?^$()|\\])" "\\\\\\1" tag "${tag}")
    set(imported ${lines})
    list(FILTER imported INCLUDE REGEX "^${name} ")
    if(imported)
      continue()
    endif()
    set(tag_of "TAG[ \t\r\n]+\"?(${tag}|[^ \t\r\n\"]*[$]{[^ \t\r\n]*)\"?([ \t\r\n)]|$)")
    if(text MATCHES "biga_import_dependency[ \t]*\\([ \t\r\n]*\"?${name}\"?[ \t\r\n][^()]*${tag_of}")
      list(APPEND lines "${line}")
      continue()
    endif()
    foreach(call IN LISTS made)
      if(call MATCHES "${tag_of}")
        __biga_name_made_of(made_of "${call}" "${import}" "${text}\n${root_text}")
        if(made_of)
          list(APPEND lines "${line}")
          break()
        endif()
      endif()
    endforeach()
  endforeach()
  list(SORT lines)
  list(JOIN lines "\n" lines)
  string(CONCAT content
    "# The commit each dep's URL@TAG resolved to, written by biga: commit it.\n"
    "# `biga update <dependency>` moves one to a newer release, or its branch's last commit.\n"
    "format 1\n"
    "${lines}\n")
  set(old "")
  if(EXISTS "${file}")
    file(READ "${file}" old)
  endif()
  if(NOT old STREQUAL content)
    # biga_post_project() forbids source writes after it; this is the one biga makes.
    set(CMAKE_DISABLE_SOURCE_CHANGES OFF)
    file(WRITE "${file}" "${content}")
  endif()
endfunction()


# EXCLUDE_FROM_ALL: deps build only when linked, and their install rules run
# only when biga_setup_export adds them.
# OPTIONS the dep never reads (GLM_INSTALL for GLM_BUILD_INSTALL): warned, with
# those it declares that look like it. By its files' text, those of the deps it
# fetches, and CMake's find modules (OPENSSL_USE_STATIC_LIBS). One made of
# variables (${PROJECT_NAME}_INSTALL) counts as any name with that end or start.
function(__biga_check_options qualified fetch_id src tag)
  set(names "")
  foreach(opt IN LISTS ARGN)
    string(REGEX REPLACE "=.*" "" name "${opt}")
    if(name MATCHES "^[A-Za-z0-9_]+$" AND NOT name MATCHES "^(CMAKE|BIGA|CPACK|FETCHCONTENT)_|^BUILD_(SHARED_LIBS|TESTING)$")
      list(APPEND names "${name}")
    endif()
  endforeach()
  # Read once for each set of them that is right.
  set(key "${tag}|${names}")
  if(NOT names OR "$CACHE{__biga_options_read_${fetch_id}}" STREQUAL key)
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
    set(__biga_options_read_${fetch_id} "${key}" CACHE INTERNAL "")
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
    # The fewest words of its own first: GLM_INSTALL is nearer than GLM_BUILD_INSTALL_DOCS.
    set(ordered "")
    foreach(option IN LISTS near)
      string(REGEX MATCHALL "_" others "${option}")
      list(LENGTH others length)
      math(EXPR length "1000 + ${length}")
      list(APPEND ordered "${length} ${option}")
    endforeach()
    list(SORT ordered)
    list(TRANSFORM ordered REPLACE "^[0-9]+ " "")
    set(near ${ordered})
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
    biga_log_warning("biga_import_dependency(${qualified}): OPTIONS ${name} does nothing, the dep's CMake never reads it.${hint}")
  endforeach()
endfunction()


function(__biga_build_dep qualified fetch_id src build_type)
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
  # Its OPTIONS named CMAKE_*: variables of its directory, which its targets read
  # at generate too (CMAKE_CXX_FLAGS), and nobody else's. CMP0126: its own
  # set(... CACHE) of one doesn't drop it.
  foreach(option IN LISTS ARGN)
    if(option MATCHES "^(CMAKE_[^=]+)=(.*)$")
      set(${CMAKE_MATCH_1} "${CMAKE_MATCH_2}")
      set(CMAKE_POLICY_DEFAULT_CMP0126 NEW)
    endif()
  endforeach()

  # Its rules run whole in one of biga's components (__biga_install_dep_script):
  # unnamed ones would only add an empty "Unspecified" package to CPack's.
  set(CMAKE_INSTALL_DEFAULT_COMPONENT_NAME Development)

  get_cmake_property(cached CACHE_VARIABLES)
  foreach(var IN LISTS cached)
    set(__biga_was_${var} "$CACHE{${var}}")
  endforeach()
  foreach(rule COMPILE LINK CUSTOM)
    get_property(__biga_launch_${rule} GLOBAL PROPERTY RULE_LAUNCH_${rule})
  endforeach()

  # Its configure says only its errors, unless BIGA_DEPS_WARNINGS (CMake's own
  # deprecation notes about its CMakeLists.txt aren't message()s: they stay).
  if(BIGA_DEPS_WARNINGS)
    __biga_log_level_to(NOTICE)
  else()
    __biga_log_level_to(ERROR)
  endif()
  # Its tests stay out of the project's ctest, also when it calls
  # enable_testing() or include(CTest) itself.
  set(__biga_project_include "${CMAKE_PROJECT_INCLUDE}")
  set(CMAKE_PROJECT_INCLUDE "${__biga_base_dir}/utils/dep_project.cmake")
  get_cmake_property(components_before COMPONENTS)
  __biga_make_available(${fetch_id})
  # Not the project's packages (configs/package.cmake).
  get_cmake_property(components COMPONENTS)
  list(REMOVE_ITEM components ${components_before})
  set_property(GLOBAL APPEND PROPERTY __biga_dep_components ${components})
  # One an earlier configure wrote stays, and ctest reads it.
  file(REMOVE "${${fetch_id}_BINARY_DIR}/CTestTestfile.cmake")
  __biga_record_own_changes("${src}" ${fetch_id})
  __biga_log_level_restore()
  __biga_quiet_dep("${${fetch_id}_SOURCE_DIR}")

  __biga_guard_cache(${qualified} ${ARGN})
  __biga_guard_launchers(${qualified})
  set(${fetch_id}_BINARY_DIR "${${fetch_id}_BINARY_DIR}" PARENT_SCOPE)
endfunction()


# Its add_subdirectory() would see the variables of the functions around it: libpng
# 1.6.44 has DEPENDS "${source}", which it never sets. They go, or back to the value
# the import's caller has (__biga_outer). Not CPM_<name>_SOURCE: biga's, for the dep.
function(__biga_make_available)
  set(__biga_fetch_id "${ARGV0}")
  get_cmake_property(__biga_vars VARIABLES)
  list(FILTER __biga_vars EXCLUDE REGEX "^(CMAKE_|BIGA_|biga_|_|PROJECT_|CPACK_|CTEST_|CPM_|FETCHCONTENT_|GIT_|Git_|BUILD_TESTING$|BUILD_SHARED_LIBS$|ARG[CNV][0-9]*$)|_(SOURCE_DIR|BINARY_DIR|IS_TOP_LEVEL|ORIG_HEAD)$|[^A-Za-z0-9_]")
  foreach(__biga_var IN LISTS __biga_vars)
    if(DEFINED CACHE{${__biga_var}} AND "${${__biga_var}}" STREQUAL "$CACHE{${__biga_var}}")
      continue() # the entry, maybe just set by its OPTIONS
    endif()
    if(NOT __biga_var IN_LIST __biga_outer)
      unset(${__biga_var})
    elseif(NOT "${${__biga_var}}" STREQUAL "${__biga_outer_${__biga_var}}")
      if(DEFINED CACHE{${__biga_var}} AND "${__biga_outer_${__biga_var}}" STREQUAL "$CACHE{${__biga_var}}")
        unset(${__biga_var})
      else()
        set(${__biga_var} "${__biga_outer_${__biga_var}}")
      endif()
    endif()
  endforeach()
  FetchContent_MakeAvailable(${__biga_fetch_id})
  foreach(__biga_var SOURCE_DIR BINARY_DIR POPULATED)
    set(${__biga_fetch_id}_${__biga_var} "${${__biga_fetch_id}_${__biga_var}}" PARENT_SCOPE)
  endforeach()
endfunction()


# The dep's compiled targets, after its add:
# - out of compile_commands.json: deps' sources would be indexed by clangd
#   too, and their headers resolve through own targets' flags anyway. On the
#   targets, as a dep's CMake (a biga project's biga_post_project) can turn the
#   variable back on.
# - no compiler warnings (BIGA_DEPS_WARNINGS shows them): not the project's to
#   fix. -isystem only covers its headers in own targets. MSVC lets a later
#   /W4 override /w, with a D9025 per file that no flag silences: the dep's
#   own warning levels go first.
function(__biga_quiet_dep dir)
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
      set_property(GLOBAL APPEND PROPERTY __biga_dep_exes ${target})
    endif()
    # MSVC's STL annotates containers under ASan and the linker refuses to
    # mix annotated objects with plain ones (LNK2038 'annotate_string'):
    # deps build without ASan, so annotated without it (their calls go to
    # the STL's no-op defaults), and own code keeps its container checks.
    if(MSVC AND BIGA_ENABLE_ASAN)
      target_compile_definitions(${target} PRIVATE _ANNOTATE_STRING _ANNOTATE_VECTOR _ANNOTATE_OPTIONAL)
    endif()
    if(BIGA_DEPS_WARNINGS)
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
    __biga_quiet_dep("${subdir}")
  endforeach()
endfunction()


# Cache entries outlive the dep's directory and reach every target, later
# configures too: libwebm's CACHE FORCE of CMAKE_CXX_FLAGS gave the whole
# project -std=c++11. Ones it changed (__biga_was_<var>, from the caller) are
# restored, new CMAKE_* ones own targets would read are removed: its own
# targets then build without them too, but for those a target copies when
# it's made. Skipped: STATIC entries, INTERNAL ones own targets don't read
# (CMake's and the dep's bookkeeping), and find results (were *-NOTFOUND).
function(__biga_guard_cache qualified)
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
    if(DEFINED __biga_was_${var})
      if("$CACHE{${var}}" STREQUAL "${__biga_was_${var}}")
        continue()
      endif()
      set(was "${__biga_was_${var}}")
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
  # Its own default for one that OPTIONS gives it: it has that value.
  foreach(option IN LISTS ARGN)
    if(option MATCHES "^(CMAKE_[^=]+)=")
      list(REMOVE_ITEM touched "${CMAKE_MATCH_1}")
    endif()
  endforeach()
  if(touched)
    list(JOIN touched ", " touched)
    biga_log_warning("biga_import_dependency(${qualified}): its CMake set cache entries that would reach "
      "every target, so biga undid them (its own targets may build without them too): ${touched}. "
      "If it needs them, set them in a PATCH of its own CMakeLists.txt, without CACHE.")
  endif()
endfunction()


# RULE_LAUNCH_* are global: assimp's ccache there would run for every target,
# against BIGA_COMPILER_CACHE=none and on top of biga's own launcher. What it
# changed (__biga_launch_<rule>, from the caller) is restored, for its own targets
# too: CMAKE_<LANG>_COMPILER_LAUNCHER still reaches them. No warning for a
# compiler cache, which biga picks itself.
function(__biga_guard_launchers qualified)
  set(dropped "")
  foreach(rule COMPILE LINK CUSTOM)
    get_property(now GLOBAL PROPERTY RULE_LAUNCH_${rule})
    if("${now}" STREQUAL "${__biga_launch_${rule}}")
      continue()
    endif()
    set_property(GLOBAL PROPERTY RULE_LAUNCH_${rule} "${__biga_launch_${rule}}")
    if(NOT "${now}" MATCHES "^(.*[/\\\\])?s?ccache(\\.exe)?([ ;]|$)")
      list(APPEND dropped "RULE_LAUNCH_${rule} '${now}'")
    endif()
  endforeach()
  if(dropped)
    list(JOIN dropped ", " dropped)
    biga_log_warning("biga_import_dependency(${qualified}): its CMake set global launchers that would run for "
      "every target, so biga undid them (its own targets build without them too): ${dropped}. "
      "If you need them, set CMAKE_<LANG>_COMPILER_LAUNCHER for the whole project.")
  endif()
endfunction()


# INCLUDE_DIR left out: the one dir of the dep's checkout its target has in
# its build interface, or, when it has none, the first target it links that
# has (glm::glm's glm-header-only). None: fatal, asking for it. Several, or only ones in
# its build dir (_generated: pcre2 makes its header at configure): empty, as linking
# the target brings them all.
function(__biga_dep_include_dir out qualified real src bin)
  set(dirs "")
  set(generated "")
  if(real)
    file(REAL_PATH "${src}" root)
    # LINK_ONLY: a STATIC lib's private links, whose headers aren't its own.
    __biga_link_closure(targets INTERFACE_LINK_LIBRARIES "(INSTALL_INTERFACE|LINK_ONLY)" ${real})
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
        if(NOT IS_ABSOLUTE "${dir}")
          continue()
        endif()
        cmake_path(IS_PREFIX bin "${dir}" NORMALIZE made)
        if(bin AND made) # there, or at build
          cmake_path(RELATIVE_PATH dir BASE_DIRECTORY "${bin}")
          list(APPEND generated "${dir}")
          continue()
        elseif(NOT IS_DIRECTORY "${dir}")
          continue()
        endif()
        file(REAL_PATH "${dir}" dir)
        cmake_path(IS_PREFIX root "${dir}" NORMALIZE own)
        if(own)
          cmake_path(RELATIVE_PATH dir BASE_DIRECTORY "${root}")
          list(APPEND dirs "${dir}")
        endif()
      endforeach()
      if(dirs OR generated)
        break()
      endif()
    endforeach()
    list(REMOVE_DUPLICATES dirs)
    list(REMOVE_DUPLICATES generated)
  endif()
  set(${out}_several "" PARENT_SCOPE)
  set(${out}_generated "" PARENT_SCOPE)
  list(LENGTH dirs count)
  if(count GREATER 1)
    set(${out}_several "${dirs}" PARENT_SCOPE)
    set(dirs "")
  elseif(count EQUAL 0 AND generated)
    set(${out}_generated "${generated}" PARENT_SCOPE)
  elseif(count EQUAL 0)
    set(why "the dep has no target to take it from")
    if(real)
      set(why "its target ${real} declares no include dir in the dep's checkout")
    endif()
    biga_log_fatal("biga_import_dependency(${qualified}): couldn't infer INCLUDE_DIR, ${why}. "
      "Set it, relative to the repo root (\".\" is the root).")
  endif()
  set(${out} "${dirs}" PARENT_SCOPE)
endfunction()


# Wrapper target (__biga_dep_wrapper) for biga_make_* DEPS: INCLUDE_DIR include, DEFINES and
# the dep's own target, if any (`out`: its name, empty for headers only).
# __biga_dep_* properties tell biga_setup_export how to install it.
function(__biga_add_dependency out qualified ns name package src bin subdir defines build_type install_headers)
  __biga_dep_wrapper(wrapper ${qualified})
  if(TARGET ${wrapper})
    get_target_property(linked ${wrapper} __biga_dep_target)
    set(${out} "${linked}" PARENT_SCOPE)
    return()
  endif()

  __biga_dep_target(real ${qualified} ${ns} ${name} ${package} "${src}")
  set(${out} "${real}" PARENT_SCOPE)
  # A lib of a nested biga project: it brings its include dirs, and the project
  # its package (__biga_install_nested_package).
  set(nested "")
  if(real)
    get_target_property(aliased ${real} ALIASED_TARGET)
    if(NOT aliased)
      set(aliased ${real})
    endif()
    get_property(projects GLOBAL PROPERTY __biga_nested_projects)
    foreach(project IN LISTS projects)
      get_property(own GLOBAL PROPERTY __biga_export_${project})
      if(aliased IN_LIST own)
        set(nested ${project})
      endif()
    endforeach()
  endif()
  set(own_dirs OFF)
  set(subdir_several "")
  set(subdir_generated "")
  if("${subdir}" STREQUAL "" AND nested)
    set(own_dirs ON)
    set(subdir .)
  elseif("${subdir}" STREQUAL "")
    __biga_dep_include_dir(subdir ${qualified} "${real}" "${src}" "${bin}")
    if(subdir_several OR subdir_generated)
      set(own_dirs ON)
      set(subdir .)
    endif()
  elseif(NOT IS_DIRECTORY "${src}/${subdir}")
    # Its own target may still bring the right dirs.
    set(why "biga_import_dependency(${qualified}): no INCLUDE_DIR ${subdir} in the dep's sources (${src})")
    if(real)
      biga_log_warning("${why}")
    else()
      biga_log_fatal("${why}")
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
      biga_log_fatal("biga_import_dependency(${qualified}): INSTALL_HEADERS takes dirs or files in its INCLUDE_DIR (${headers}), got '${item}'")
    endif()
  endforeach()
  string(REPLACE "__biga_" "" export_name ${wrapper})
  add_library(${wrapper} INTERFACE)
  set_target_properties(${wrapper} PROPERTIES
    __biga_dep_target "${real}"
    EXPORT_NAME ${export_name}
    __biga_dep_name ${qualified}
    __biga_dep_source "${src}"
    __biga_dep_include_dir "${subdir}"
    __biga_dep_include_dirs "${subdir_several}"
    __biga_dep_include_generated "${subdir_generated}"
    __biga_dep_headers "${headers}"
    __biga_dep_headers_only "${ARGN}"
    __biga_dep_package "${package}"
    __biga_dep_bin "${bin}")
  # SYSTEM: FetchContent's SYSTEM doesn't cover a target in our directory.
  if(NOT own_dirs)
    target_include_directories(${wrapper} SYSTEM INTERFACE "$<BUILD_INTERFACE:${headers}>")
  endif()
  target_compile_definitions(${wrapper} INTERFACE ${defines})

  # A header-only dep linking nothing, or the system's libraries by name only
  # (shell32, dl), needs nothing from its own package:
  # biga installs its headers, so its install rules (often off as a
  # subproject: "not in any export set" at generate) don't matter. Its
  # compile requirements go along.
  if(real AND NOT install_headers)
    get_target_property(aliased ${real} ALIASED_TARGET)
    if(NOT aliased)
      set(aliased ${real})
    endif()
    get_target_property(type ${aliased} TYPE)
    get_target_property(links ${aliased} INTERFACE_LINK_LIBRARIES)
    set(system_headers "${headers}")
    if(subdir_several) # any, as if it had been given: only the links count
      list(GET subdir_several 0 first)
      file(REAL_PATH "${src}/${first}" system_headers)
    endif()
    __biga_system_links(system ${aliased} "${src}" "${bin}" "${system_headers}" "${links}")
    if(type STREQUAL "INTERFACE_LIBRARY" AND system AND NOT nested AND NOT subdir_generated)
      set(install_headers ON)
      set_target_properties(${wrapper} PROPERTIES __biga_dep_headers_auto ON)
      foreach(prop INTERFACE_COMPILE_DEFINITIONS INTERFACE_COMPILE_OPTIONS INTERFACE_COMPILE_FEATURES INTERFACE_LINK_LIBRARIES INTERFACE_LINK_OPTIONS)
        get_target_property(value ${aliased} ${prop})
        if(value AND NOT (prop STREQUAL "INTERFACE_LINK_OPTIONS" AND value MATCHES "BUILD_INTERFACE"))
          set_property(TARGET ${wrapper} APPEND PROPERTY ${prop} "$<INSTALL_INTERFACE:${value}>")
        endif()
      endforeach()
    endif()
  endif()

  if(install_headers AND subdir_several)
    list(JOIN subdir_several ", " several)
    biga_log_fatal("biga_import_dependency(${qualified}): biga installs its headers, and its target ${real} declares several "
      "include dirs (${several}): set INCLUDE_DIR, the one to install, relative to the repo root (\".\" is the root).")
  endif()

  if(install_headers AND subdir_generated)
    list(JOIN subdir_generated ", " generated)
    biga_log_fatal("biga_import_dependency(${qualified}): INSTALL_HEADERS can't install the headers of its target ${real}: they "
      "are made in its build directory (${generated}). Use its own install rules: an OPTIONS of it may turn them on")
  endif()

  if(real AND NOT install_headers)
    target_link_libraries(${wrapper} INTERFACE ${real})
    set(real ${aliased})
    __biga_package_version(version "${bin}" ${package})
    set_target_properties(${wrapper} PROPERTIES
      __biga_dep_real ${real}
      __biga_dep_package "${package}"
      __biga_dep_version "${version}"
      __biga_dep_type ${type}
      __biga_dep_install_script "${bin}/cmake_install.cmake"
      __biga_dep_build_type "${build_type}")
    if(nested)
      get_property(version GLOBAL PROPERTY __biga_nested_${nested})
      string(REGEX REPLACE "\\|.*" "" version "${version}")
      set_target_properties(${wrapper} PROPERTIES
        __biga_dep_nested ${nested}
        __biga_dep_package ${nested}
        __biga_dep_version "${version}")
    endif()
    set_property(GLOBAL PROPERTY __biga_dep_of_${real} ${wrapper})
  else()
    if(real)
      target_link_libraries(${wrapper} INTERFACE $<BUILD_INTERFACE:${real}>)
      get_target_property(aliased ${real} ALIASED_TARGET)
      if(NOT aliased)
        set(aliased ${real})
      endif()
      get_target_property(type ${aliased} TYPE)
      set_target_properties(${wrapper} PROPERTIES __biga_dep_headers_of ${type})
    endif()
    target_include_directories(${wrapper} SYSTEM INTERFACE
      "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>")
  endif()

  set_property(GLOBAL APPEND PROPERTY __biga_dep_names ${qualified})
  if(NOT TARGET ${qualified})
    add_library(${qualified} ALIAS ${wrapper})
  endif()
endfunction()


# Whether links, target's INTERFACE_LINK_LIBRARIES, are libraries of the system by
# name only, or none: no target, no path. $<...> around them is fine. With some,
# also that biga's install of `headers`, its include dir, is all of it: no other one,
# no sources, no header made in its build dir, nothing for the build tree only.
function(__biga_system_links out target src bin headers links)
  set(${out} OFF PARENT_SCOPE)
  if(links)
    if(links MATCHES "::|/|\\\\|TARGET_|@")
      return()
    endif()
    # Its find_package's targets (glfw) are only seen in its own directories.
    set(there "")
    get_target_property(dir ${target} SOURCE_DIR)
    cmake_path(IS_PREFIX src "${dir}" NORMALIZE inside)
    while(inside)
      get_property(imported DIRECTORY "${dir}" PROPERTY IMPORTED_TARGETS)
      list(APPEND there ${imported})
      get_property(dir DIRECTORY "${dir}" PROPERTY PARENT_DIRECTORY)
      cmake_path(IS_PREFIX src "${dir}" NORMALIZE inside)
    endwhile()
    string(REGEX MATCHALL "[A-Za-z0-9_.+-]+" words "${links}")
    foreach(word IN LISTS words)
      if(TARGET ${word} OR word IN_LIST there)
        return()
      endif()
    endforeach()
    get_target_property(sources ${target} INTERFACE_SOURCES)
    get_target_property(link_dirs ${target} INTERFACE_LINK_DIRECTORIES)
    get_target_property(dirs ${target} INTERFACE_INCLUDE_DIRECTORIES)
    string(FIND "${dirs}" "${bin}" made)
    get_target_property(link_options ${target} INTERFACE_LINK_OPTIONS)
    get_target_property(options ${target} INTERFACE_COMPILE_OPTIONS)
    get_target_property(defines ${target} INTERFACE_COMPILE_DEFINITIONS)
    if(sources OR link_dirs OR (bin AND NOT made EQUAL -1) OR "${links};${link_options};${options};${defines}" MATCHES "BUILD_INTERFACE")
      return()
    endif()
    string(REGEX REPLACE "[$]<[A-Z_]+:|>" ";" dirs "${dirs}")
    foreach(dir IN LISTS dirs)
      if(IS_ABSOLUTE "${dir}" AND IS_DIRECTORY "${dir}")
        file(REAL_PATH "${dir}" dir)
        file(REAL_PATH "${src}" root)
        cmake_path(IS_PREFIX root "${dir}" NORMALIZE inside)
        if(inside AND NOT dir STREQUAL headers)
          return()
        endif()
      endif()
    endforeach()
  endif()
  set(${out} ON PARENT_SCOPE)
endfunction()


# `biga add`, before it writes the import: the dep in $ENV{__BIGA_PROBE_DEP}
# ("<keyword>;<repo>;<tag>") configured after the project's own, for its targets.
function(__biga_probe_new_dep)
  if(NOT "$ENV{__BIGA_PROBE_SYSTEM}" STREQUAL "" AND PROJECT_IS_TOP_LEVEL)
    __biga_probe_system(ON)
  endif()
  if(NOT "$ENV{__BIGA_PROBE_DEP}" STREQUAL "" AND PROJECT_IS_TOP_LEVEL)
    set(dep "$ENV{__BIGA_PROBE_DEP}")
    list(GET dep 0 keyword)
    list(GET dep 1 repo)
    list(GET dep 2 tag)
    set(options "")
    if(NOT "$ENV{__BIGA_PROBE_OPTIONS}" STREQUAL "")
      set(options OPTIONS $ENV{__BIGA_PROBE_OPTIONS})
    endif()
    set(subdir "")
    if(NOT "$ENV{__BIGA_PROBE_SUBDIR}" STREQUAL "")
      set(subdir SOURCE_SUBDIR "$ENV{__BIGA_PROBE_SUBDIR}")
    endif()
    biga_import_dependency(biga_add::biga_add ${keyword} "${repo}" TAG "${tag}" ${subdir} ${options})
  endif()
endfunction()


# What the dep defines, in `out`, one per line: "target <ns>::<name>" for each
# library target, by its own ALIAS (<ns>::<ns> first) or <project>::<target>,
# those with one first; "alias <ns>::<name>" for its other names; "headers
# <include dir>" for a dep without CMake. Then configure stops: the import has
# no name yet.
# biga add --system: what find_package gets for each <package>[::<target>][@<min>],
# in lines "<key> <value>", then stops. Each in a directory of its own, before
# deps.cmake: imported targets are per directory, and one another package or
# component brought would hide what this one needs. Only what isn't found so is
# looked for again after deps.cmake (last), which may set where to look.
function(__biga_probe_system last)
  set(specs "$ENV{__BIGA_PROBE_SYSTEM}")
  set(dir "${CMAKE_BINARY_DIR}/biga_probe")
  set(index 0)
  set(lines "")
  set(missing OFF)
  foreach(spec IN LISTS specs)
    math(EXPR index "${index} + 1")
    get_property(result GLOBAL PROPERTY __biga_probe_${index})
    if(NOT result MATCHES "\nfound ")
      file(WRITE "${dir}/${index}/CMakeLists.txt" "__biga_probe_package(${index} [[${spec}]])\n")
      add_subdirectory("${dir}/${index}" "${dir}/${index}/build${last}")
      get_property(result GLOBAL PROPERTY __biga_probe_${index})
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
  file(WRITE "$ENV{__BIGA_PROBE_OUT}" "${lines}")
  biga_log_fatal("biga add: packages listed")
endfunction()


# Who defines each imported target of a directory: CMAKE_FIND_PACKAGE_NAME, which
# CMake sets while a find_package runs, watched. What is new since its last
# change is of the package it named, also in one that finds another, or itself.
function(__biga_probe_watch variable access value)
  get_property(package GLOBAL PROPERTY __biga_probe_for)
  if(access STREQUAL "READ_ACCESS" OR package STREQUAL "")
    return()
  endif()
  get_property(targets DIRECTORY PROPERTY IMPORTED_TARGETS)
  get_property(known DIRECTORY PROPERTY __biga_probe_known)
  get_property(finding GLOBAL PROPERTY __biga_probe_finding)
  set_property(DIRECTORY PROPERTY __biga_probe_known "${targets}")
  if(known)
    list(REMOVE_ITEM targets ${known})
  endif()
  if(NOT finding STREQUAL "" AND NOT finding STREQUAL package)
    set_property(GLOBAL APPEND PROPERTY __biga_probe_used ${targets})
  endif()
  if(access STREQUAL "REMOVED_ACCESS")
    set(value "")
  endif()
  set_property(GLOBAL PROPERTY __biga_probe_finding "${value}")
endfunction()


# The libraries a package's files make with their name as text: IMPORTED_TARGETS
# has no aliases, nor those that aren't imported. <out>_own: those in a file named
# after it (Conan's packages share a dir).
function(__biga_probe_written out package)
  set(names "")
  set(own "")
  string(TOLOWER "${package}" prefix)
  if(${package}_DIR)
    file(GLOB files "${${package}_DIR}/*.cmake")
    foreach(file IN LISTS files)
      cmake_path(GET file FILENAME file_name)
      string(TOLOWER "${file_name}" file_name)
      string(FIND "${file_name}" "${prefix}" at)
      file(READ "${file}" text)
      string(REPLACE ";" " " text "${text}")
      string(REGEX MATCHALL "(^|\n)[ \t]*[Aa][Dd][Dd]_[Ll][Ii][Bb][Rr][Aa][Rr][Yy][ \t]*\\([ \t\r\n]*\"?[A-Za-z0-9_.+:-]+[ \t\r\n\"]" calls "${text}")
      foreach(call IN LISTS calls)
        string(REGEX MATCH "([A-Za-z0-9_.+:-]+)[ \t\r\n\"]$" call "${call}")
        list(APPEND names "${CMAKE_MATCH_1}")
        if(at EQUAL 0)
          list(APPEND own "${CMAKE_MATCH_1}")
        endif()
      endforeach()
    endforeach()
  endif()
  set(${out} "${names}" PARENT_SCOPE)
  set(${out}_own "${own}" PARENT_SCOPE)
endfunction()


# A component is named as its target (Qt6::Widgets), tried when the target
# isn't there without.
function(__biga_probe_package index spec)
  string(REGEX MATCH "^([^:@]+)(::([^@]+))?(@(.+))?$" match "${spec}")
  set(package "${CMAKE_MATCH_1}")
  set(target "${CMAKE_MATCH_3}")
  set(min "${CMAKE_MATCH_5}")
  set(lines "package ${package}\n")
  set(dir "$CACHE{${package}_DIR}")
  set_property(GLOBAL PROPERTY __biga_probe_for "${package}")
  set_property(GLOBAL PROPERTY __biga_probe_used "")
  set_property(GLOBAL PROPERTY __biga_probe_finding "")
  get_property(watched GLOBAL PROPERTY __biga_probe_watched)
  if(NOT watched)
    set_property(GLOBAL PROPERTY __biga_probe_watched ON)
    variable_watch(CMAKE_FIND_PACKAGE_NAME __biga_probe_watch)
  endif()
  find_package(${package} ${min} QUIET)
  set(found "${${package}_FOUND}")
  # Found so, without components.
  get_property(targets DIRECTORY PROPERTY IMPORTED_TARGETS)
  set(wanted "$ENV{__BIGA_PROBE_TARGET}")
  __biga_probe_written(others ${package})
  set(plain "")
  # Those there before that came without a component: in this command, or if no
  # line of the package in deps.cmake has one.
  get_property(before GLOBAL PROPERTY __biga_probe_plain_${package})
  set_property(GLOBAL APPEND PROPERTY __biga_probe_plain_${package} ${targets})
  get_property(declared GLOBAL PROPERTY __biga_dep_names)
  set(without "")
  foreach(name IN LISTS declared)
    get_property(system GLOBAL PROPERTY __biga_system_${name})
    string(FIND "${system}" "${package}|" at)
    if(at EQUAL 0 AND NOT without STREQUAL "OFF")
      set(without OFF)
      if(system MATCHES "[|]$")
        set(without ON)
      endif()
    endif()
  endforeach()
  foreach(name IN LISTS targets others wanted ITEMS "${package}::${target}")
    if(TARGET "${name}")
      get_target_property(real ${name} ALIASED_TARGET)
      if(NOT real)
        set(real ${name})
      endif()
      # An imported one that isn't of this directory was there before, maybe by
      # its component.
      get_target_property(imported ${real} IMPORTED)
      if(NOT imported OR real IN_LIST targets OR real IN_LIST before OR without)
        list(APPEND plain ${name})
        string(APPEND lines "plain ${name}\n")
      endif()
    endif()
  endforeach()
  if(target AND NOT "${package}::${target}" IN_LIST plain)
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
  __biga_probe_watch("" MODIFIED_ACCESS "")
  get_property(used GLOBAL PROPERTY __biga_probe_used)
  __biga_probe_written(others ${package})
  foreach(name IN LISTS others wanted)
    if(NOT TARGET "${name}" OR name IN_LIST targets)
      continue()
    endif()
    get_target_property(real ${name} ALIASED_TARGET)
    get_target_property(imported ${name} IMPORTED)
    if(NOT real AND NOT imported AND NOT name IN_LIST others)
      # The project's own, or a dep's: not made here.
      get_target_property(made ${name} SOURCE_DIR)
      if(NOT made STREQUAL CMAKE_CURRENT_SOURCE_DIR)
        continue()
      endif()
    endif()
    if(real AND real IN_LIST used AND NOT name IN_LIST others_own)
      list(APPEND used ${name})
    elseif(NOT real AND imported AND NOT name STREQUAL wanted)
      # Of a package beside it in the same dir (Conan's), or found by the project.
      list(APPEND used ${name})
    endif()
    list(APPEND targets ${name})
  endforeach()
  foreach(name IN LISTS used)
    string(APPEND lines "used ${name}\n")
  endforeach()
  if(target AND TARGET ${package}::${target})
    list(PREPEND targets ${package}::${target})
    list(REMOVE_DUPLICATES targets)
  endif()
  foreach(name IN LISTS targets)
    get_target_property(type ${name} TYPE)
    if(NOT type STREQUAL "EXECUTABLE")
      string(APPEND lines "target ${name}\n")
      # Nothing in it here (OpenSSL::applink off Windows): listed last.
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
    endif()
  endforeach()
  # Its components, when it needs one named, or for --all: the packages beside it named after it
  # (Qt6WidgetsConfig.cmake, boost_thread-config.cmake) that give a library.
  if(found AND ${package}_DIR AND (NOT TARGET ${package}::${target} OR NOT "$ENV{__BIGA_PROBE_ALL}" STREQUAL ""))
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
  set_property(GLOBAL PROPERTY __biga_probe_for "")
  # As it was: another version's dir would be used by the lines before, here only.
  if(dir)
    set(${package}_DIR "${dir}" CACHE PATH "" FORCE)
  else()
    unset(${package}_DIR CACHE)
  endif()
  set_property(GLOBAL PROPERTY __biga_probe_${index} "${lines}")
endfunction()


# For a dep that then doesn't configure: that it is fetched, and the names its
# files give (biga add --keep). __biga_probe_dep writes over it.
function(__biga_probe_fetched src out)
  set(lines "fetched\n")
  file(GLOB files "${src}/CMakeLists.txt" "${src}/src/CMakeLists.txt" "${src}/lib/CMakeLists.txt")
  foreach(file IN LISTS files)
    __biga_file_aliases(names "${src}" "${file}")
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
# there. One set to several, or a loop's, isn't replaced. Not its programs'
# (curl's CURL::curl): add_executable.
function(__biga_file_aliases out src file)
  set(names "")
  file(READ "${file}" text)
  string(REGEX REPLACE "[Aa][Dd][Dd]_[Ee][Xx][Ee][Cc][Uu][Tt][Aa][Bb][Ll][Ee][ \t]*\\([^()]*\\)" "" text "${text}")
  string(REPLACE ";" " " text "${text}")
  string(REGEX MATCHALL "[^\r\n]*::[^ \r\n]+[ \t]+ALIAS[^\r\n]*" lines "${text}")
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
      string(REGEX MATCHALL "(foreach|unset)[ \t]*\\([ \t]*[A-Za-z0-9_]+" found "${text}")
      foreach(call IN LISTS found)
        string(REGEX REPLACE "^.*[( \t]" "" call "${call}")
        set(many_${call} ON)
      endforeach()
    endforeach()
    foreach(line IN LISTS sets)
      if(line MATCHES "\\([ \t]*([A-Za-z0-9_]+)[ \t]+\"?([A-Za-z0-9_.+-]+)")
        if(DEFINED var_${CMAKE_MATCH_1} AND NOT var_${CMAKE_MATCH_1} STREQUAL CMAKE_MATCH_2)
          set(many_${CMAKE_MATCH_1} ON)
        endif()
        set(var_${CMAKE_MATCH_1} "${CMAKE_MATCH_2}")
      endif()
    endforeach()
  endif()
  foreach(line IN LISTS lines)
    if(NOT line MATCHES "(^|[^A-Za-z0-9_.+{}$:-])([A-Za-z0-9_.+{}$-]+::[A-Za-z0-9_.+{}$-]+)\"?[ \t]+ALIAS")
      continue()
    endif()
    set(name "${CMAKE_MATCH_2}")
    list(APPEND names "${name}")
    string(REGEX MATCHALL "[$]{[A-Za-z0-9_]+}" used "${name}")
    foreach(ref IN LISTS used)
      string(REGEX REPLACE "[{}$]" "" var "${ref}")
      if(DEFINED var_${var} AND NOT many_${var})
        string(REPLACE "${ref}" "${var_${var}}" name "${name}")
      endif()
    endforeach()
    list(APPEND names "${name}")
  endforeach()
  list(REMOVE_DUPLICATES names)
  set(${out} "${names}" PARENT_SCOPE)
endfunction()


function(__biga_probe_dep src out)
  if(NOT EXISTS "${src}/CMakeLists.txt")
    set(dir .)
    if(IS_DIRECTORY "${src}/include")
      set(dir include)
    endif()
    # Where its CMake may be: not that of its tests or examples, nor one inside another.
    set(subdirs "")
    file(GLOB_RECURSE files RELATIVE "${src}" "${src}/CMakeLists.txt")
    list(SORT files)
    foreach(file IN LISTS files)
      cmake_path(GET file PARENT_PATH subdir)
      string(TOLOWER "/${subdir}/" lower)
      file(STRINGS "${src}/${file}" project REGEX "^[ \t]*[Pp][Rr][Oo][Jj][Ee][Cc][Tt][ \t]*\\(")
      if(NOT project OR lower MATCHES "/[^/]*(test|example|sample|demo|doc|bench|fuzz|third_party|3rdparty|external|contrib)[^/]*/")
        continue()
      endif()
      set(inside OFF)
      foreach(other IN LISTS subdirs)
        cmake_path(IS_PREFIX other "${subdir}" inside)
        if(inside)
          break()
        endif()
      endforeach()
      if(NOT inside)
        list(APPEND subdirs "${subdir}")
      endif()
    endforeach()
    set(lines "headers ${dir}\n")
    foreach(subdir IN LISTS subdirs)
      string(APPEND lines "subdir ${subdir}\n")
    endforeach()
    file(WRITE "${out}" "${lines}")
    biga_log_fatal("biga add: the dep has no CMakeLists.txt")
  endif()
  get_directory_property(project DIRECTORY "${src}" DEFINITION PROJECT_NAME)
  __biga_dep_libraries(libs "${src}")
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
    __biga_file_aliases(written "${src}" "${file}")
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
      # A name biga_import_dependency takes: project("Mbed TLS").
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
  biga_log_fatal("biga add: targets listed")
endfunction()


# A project inside another whose parent has the dep already (add_subdirectory,
# FetchContent, find_package): that one is used, as a second copy would clash by
# name. The parent installs it, or not.
function(__biga_use_parents out qualified ns name package tag defines patch)
  set(${out} OFF PARENT_SCOPE)
  __biga_dep_wrapper(wrapper ${qualified})
  set(candidates ${qualified})
  string(TOLOWER "${ns}" lower_ns)
  string(TOLOWER "${name}" lower_name)
  if(lower_ns STREQUAL lower_name) # glfw::glfw: glfw. Not box2d::core: core may be anyone's
    list(APPEND candidates ${name})
  endif()
  set(real "")
  foreach(candidate IN LISTS candidates)
    if(TARGET ${candidate} AND NOT real)
      set(real ${candidate})
    endif()
  endforeach()
  if(TARGET ${wrapper} OR NOT real)
    return()
  endif()
  get_target_property(aliased ${real} ALIASED_TARGET)
  if(NOT aliased)
    set(aliased ${real})
  endif()
  get_target_property(imported ${aliased} IMPORTED)
  set(version "")
  set(source "")
  set(bin "")
  if(imported)
    set(version "${${package}_VERSION}")
  else()
    get_target_property(dir ${aliased} SOURCE_DIR)
    get_directory_property(source DIRECTORY "${dir}" DEFINITION PROJECT_SOURCE_DIR)
    if(source STREQUAL CMAKE_SOURCE_DIR) # made by the parent itself
      set(source "")
    else()
      get_directory_property(version DIRECTORY "${dir}" DEFINITION PROJECT_VERSION)
      get_directory_property(bin DIRECTORY "${dir}" DEFINITION PROJECT_BINARY_DIR)
      if(NOT version)
        __biga_package_version(version "${bin}" ${package})
      endif()
    endif()
  endif()

  string(REPLACE "__biga_" "" export_name ${wrapper})
  add_library(${wrapper} INTERFACE)
  set_target_properties(${wrapper} PROPERTIES
    EXPORT_NAME ${export_name}
    __biga_dep_target "${real}"
    __biga_dep_name ${qualified}
    __biga_dep_package "${package}"
    __biga_dep_version "${version}"
    __biga_dep_source "${source}"
    __biga_dep_bin "${bin}"
    __biga_dep_parents ON)
  target_link_libraries(${wrapper} INTERFACE ${real})
  target_compile_definitions(${wrapper} INTERFACE ${defines})
  # Its headers' warnings aren't this project's.
  target_include_directories(${wrapper} SYSTEM INTERFACE
    "$<BUILD_INTERFACE:$<TARGET_PROPERTY:${real},INTERFACE_INCLUDE_DIRECTORIES>>")
  if(NOT TARGET ${qualified})
    add_library(${qualified} ALIAS ${wrapper})
  endif()
  if(version)
    string(PREPEND version " ")
  endif()
  biga_log_status("Parent's copy -> ${qualified}${version} (${CMAKE_PROJECT_NAME} has it, and ${PROJECT_NAME}'s import is ${tag})")
  if(patch)
    biga_log_warning("biga_import_dependency(${qualified}): ${CMAKE_PROJECT_NAME} has this dependency already, and it is used "
      "without ${PROJECT_NAME}'s PATCH: apply it to that copy if ${PROJECT_NAME} needs it")
  endif()
  set(${out} ON PARENT_SCOPE)
endfunction()


# The dep's target behind <ns>::<name>: the first of these names that the dep
# itself defines (under `src`; an ALIAS by where its target is), so another
# dep's or project's `core` is never taken for box2d::core. None while the
# dep has CMake: headers only, warned with its library targets.
function(__biga_dep_target out qualified ns name package src)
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
      get_target_property(type ${aliased} TYPE)
      get_target_property(exports ${aliased} ENABLE_EXPORTS)
      if(type STREQUAL "EXECUTABLE" AND NOT exports)
        __biga_dep_libraries(libs "${src}")
        list(JOIN libs ", " libs)
        biga_log_warning("biga_import_dependency(${qualified}): ${candidate} is a program of the dep, not a library: "
          "a target that uses it links whatever library of that name the system has. Its library targets: ${libs}")
      endif()
      set(${out} ${candidate} PARENT_SCOPE)
      return()
    endif()
  endforeach()
  if(NOT EXISTS "${src}/CMakeLists.txt")
    return()
  endif()
  __biga_dep_libraries(libs "${src}")
  list(JOIN candidates ", " candidates)
  if(libs)
    list(JOIN libs ", " libs)
  else()
    set(libs "none")
  endif()
  biga_log_warning("biga_import_dependency(${qualified}): the dep defines none of ${candidates}, "
    "so only its headers are used (no library linked). Its library targets: ${libs}. "
    "Name the import after the one to link (<ns>::<that target>; with PACKAGE <name> "
    "for <name>::<name>).")
endfunction()


# The library targets defined in `dir` and its subdirs (no aliases: CMake
# doesn't list them). IMPORTED ones too if GLOBAL: function2 is one as a
# subproject.
function(__biga_dep_libraries out dir)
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
    __biga_dep_libraries(sub "${subdir}")
    list(APPEND libs ${sub})
  endforeach()
  set(${out} ${libs} PARENT_SCOPE)
endfunction()


# From the dep's generated version file: fmt's project() has no VERSION.
function(__biga_package_version out bin package)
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
# biga-base, so `git diff biga-base` yields a patch.
function(__biga_fetch_source out qualified url ref tag patch submodules fetch_id dir)
  set(tmp "${dir}.tmp")
  file(REMOVE_RECURSE "${tmp}")
  # In the cache already (BIGA_DEPS_CACHE), of this same import.
  get_property(copy GLOBAL PROPERTY __biga_store_copy_${fetch_id})
  if(copy MATCHES "^.*\\|(.*)\\|([0-9a-f]+)$")
    set(commit "${CMAKE_MATCH_2}")
    file(COPY "${CMAKE_MATCH_1}/" DESTINATION "${tmp}")
    __biga_writable("${tmp}" ON)
    file(REMOVE_RECURSE "${dir}")
    file(RENAME "${tmp}" "${dir}")
    set(${out} ${commit} PARENT_SCOPE)
    return()
  endif()
  file(MAKE_DIRECTORY "${tmp}")
  __biga_git("${tmp}" init -q)
  __biga_mirror_url(fetch_url "${url}")
  __biga_git("${tmp}" remote add origin "${fetch_url}")
  __biga_vendored(vendored vendored_commit stale "${url}" "${tag}" "${submodules}" ${fetch_id})
  set_property(GLOBAL PROPERTY __biga_from_vendor_${fetch_id} "${vendored}")
  if(vendored)
    __biga_checkout_vendored("${vendored}" "${tmp}")
  else()
    __biga_fetch_ref(checkout ${qualified} "${fetch_url}" "${ref}" "${tag}" "${tmp}")
    __biga_git("${tmp}" checkout -q ${checkout})
    if(NOT submodules STREQUAL "OFF")
      __biga_fetch_submodules(${qualified} "${url}" "${submodules}" "${tmp}" ON)
    endif()
  endif()
  __biga_git("${tmp}" tag biga-base)
  execute_process(COMMAND "${GIT_EXECUTABLE}" rev-parse HEAD
    WORKING_DIRECTORY "${tmp}"
    OUTPUT_VARIABLE commit
    OUTPUT_STRIP_TRAILING_WHITESPACE)
  if(vendored)
    set(commit ${vendored_commit})
  endif()

  __biga_apply_patches("${tmp}" "${patch}" ${fetch_id})

  file(REMOVE_RECURSE "${dir}")
  file(RENAME "${tmp}" "${dir}")
  set(${out} ${commit} PARENT_SCOPE)
endfunction()


# Committed, so the patched checkout counts as clean; a patch may edit submodule
# files: committed there first (the superproject records it).
function(__biga_apply_patches dir patch fetch_id)
  set(names "")
  foreach(patch_file IN LISTS patch)
    if(patch_file MATCHES "\\.(patch|diff)$")
      __biga_git("${dir}" apply --whitespace=nowarn "${patch_file}")
    else()
      __biga_patch_script("${patch_file}" "${dir}" ${fetch_id})
    endif()
    cmake_path(GET patch_file FILENAME name)
    list(APPEND names ${name})
  endforeach()
  if(patch)
    list(JOIN names ", " names)
    __biga_commit_submodules("${dir}" "${dir}" "biga: ${names}")
    __biga_git("${dir}" add -A)
    __biga_git("${dir}" -c user.name=biga -c user.email=biga@localhost
      commit -q --allow-empty -m "biga: ${names}")
  endif()
endfunction()


# `url` from its mirror (BIGA_DEPS_MIRROR, else $BIGA_DEPS_MIRROR), or as is.
function(__biga_mirror_url out url)
  set(mirrors "${BIGA_DEPS_MIRROR}")
  if("${mirrors}" STREQUAL "")
    set(mirrors "$ENV{BIGA_DEPS_MIRROR}")
  endif()
  set(${out} "${url}" PARENT_SCOPE)
  foreach(pair IN LISTS mirrors)
    if(NOT pair MATCHES "^([^=]+)=(.+)$")
      biga_log_fatal("BIGA_DEPS_MIRROR: '${pair}' isn't <url prefix>=<mirror prefix>")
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
function(__biga_fetch_submodules qualified url paths dir fresh)
  if(NOT EXISTS "${dir}/.gitmodules")
    if(paths)
      if(fresh)
        file(REMOVE_RECURSE "${dir}")
      endif()
      biga_log_fatal("biga_import_dependency(${qualified}): SUBMODULES ${paths}, but ${url} has no submodules")
    endif()
    return()
  endif()
  set(config "")
  set(mirrors "${BIGA_DEPS_MIRROR}")
  if("${mirrors}" STREQUAL "")
    set(mirrors "$ENV{BIGA_DEPS_MIRROR}")
  endif()
  foreach(pair IN LISTS mirrors)
    if(pair MATCHES "^([^=]+)=(.+)$")
      list(APPEND config -c "url.${CMAKE_MATCH_2}.insteadOf=${CMAKE_MATCH_1}")
      if(CMAKE_MATCH_2 MATCHES "^(file:|[/\\.]|[A-Za-z]:[/\\])") # git refuses a submodule from the disk
        list(APPEND config -c protocol.file.allow=always)
      endif()
    endif()
  endforeach()
  __biga_git_config(own)
  set(git ${CMAKE_COMMAND} -E env GIT_TERMINAL_PROMPT=0 "${GIT_EXECUTABLE}" ${own} ${config})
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
    biga_log_fatal("biga_import_dependency(${qualified}): fetching the submodules of ${url} failed "
      "(SUBMODULES OFF skips them, SUBMODULES <paths> fetches only those)\n  git said:\n${err}")
  endif()
endfunction()


# Whether a default (all) checkout lacks some submodule: `-` in git's status.
function(__biga_submodules_missing out dir)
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
function(__biga_submodules_note out dir)
  set(${out} "" PARENT_SCOPE)
  if(NOT EXISTS "${dir}/.gitmodules")
    return()
  endif()
  execute_process(COMMAND "${GIT_EXECUTABLE}" submodule status --recursive
    WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE lines
    ERROR_QUIET)
  if(lines STREQUAL "") # from cmake/biga/vendor/: its files, if any, are in the commit
    return()
  endif()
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
function(__biga_commit_submodules root dir message)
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
    __biga_commit_submodules("${root}" "${dir}/${path}" "${message}")
    __biga_git("${root}" -C "${dir}/${path}" add -A)
    execute_process(COMMAND "${GIT_EXECUTABLE}" diff --cached --quiet
      WORKING_DIRECTORY "${dir}/${path}"
      RESULT_VARIABLE changed)
    if(changed)
      __biga_git("${root}" -C "${dir}/${path}" -c user.name=biga -c user.email=biga@localhost
        commit -q -m "${message}")
    endif()
  endforeach()
endfunction()


# A .cmake PATCH, in a scope of its own: what it sets can't reach the fetch
# (__biga_fetch_source's tmp, names, commit), nor the next script.
function(__biga_patch_script file dir fetch_id)
  set(BIGA_DEP_SOURCE_DIR "${dir}")
  set(${fetch_id}_SOURCE_DIR "${dir}")
  include("${file}")
endfunction()


# GIT_TERMINAL_PROMPT=0: a wrong GitHub URL asks for credentials, hanging
# configure. ls-remote tells an unreachable repo from a missing ref.
# A deps.lock commit (`ref` != `tag`) a server refuses to send by SHA
# (uploadpack.allowReachableSHA1InWant off, protocol v0): fetched through
# its TAG, shallow when the TAG still is that commit, else the TAG's whole
# history, which must hold it. `out`: what to check out.
function(__biga_fetch_ref out qualified url ref tag dir)
  __biga_mirror_url(from "${url}")
  __biga_offline(offline "${from}")
  if(offline)
    file(REMOVE_RECURSE "${dir}")
    biga_log_fatal("biga_import_dependency(${qualified}): the sources of ${url}@${tag} aren't here, and "
      "BIGA_DEPS_OFFLINE (--offline) doesn't let configure fetch them. Configure once with "
      "the network, `biga config --no-offline`.")
  endif()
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
      biga_log_fatal("biga_import_dependency(${qualified}): deps.lock's commit ${ref} for ${url}@${tag} "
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
  biga_log_fatal("biga_import_dependency(${qualified}): ${why}\n  git said:\n${err}")
endfunction()


# The user's git config is for their commits, not for the ones in a dep's checkout:
# no signing (it would need a key of biga's, or ask for a passphrase), no hooks.
function(__biga_git_config out)
  set(${out} -c commit.gpgsign=false -c tag.gpgsign=false -c core.hooksPath=/dev/null PARENT_SCOPE)
endfunction()


# Whether BIGA_DEPS_OFFLINE leaves <url> out of reach: not one of this machine.
function(__biga_offline out url)
  set(${out} OFF PARENT_SCOPE)
  if(BIGA_DEPS_OFFLINE AND NOT url MATCHES "^(file:|[/\\.]|[A-Za-z]:[/\\])")
    set(${out} ON PARENT_SCOPE)
  endif()
endfunction()


# On failure deletes `dir` (always a .tmp checkout).
function(__biga_git dir)
  __biga_git_config(config)
  execute_process(COMMAND "${GIT_EXECUTABLE}" ${config} ${ARGN}
    WORKING_DIRECTORY "${dir}"
    RESULT_VARIABLE rc
    ERROR_VARIABLE err)
  if(NOT rc EQUAL 0)
    file(REMOVE_RECURSE "${dir}")
    string(JOIN " " cmd ${ARGN})
    biga_log_fatal("biga_import_dependency: `git ${cmd}` failed in ${dir}\n${err}")
  endif()
endfunction()


# Some deps change their own sources when configured (zlib renames its zconf.h):
# not the user's edits. What the first configure of a checkout left, hashed, in
# <deps>/<id>.own; only exactly that counts as the dep's.
function(__biga_record_own_changes dir fetch_id)
  get_property(fresh GLOBAL PROPERTY __biga_fresh_${fetch_id})
  if(fresh)
    __biga_changes_hash(hash "${dir}")
    if(hash)
      file(WRITE "${BIGA_DEPS_DIR}/${fetch_id}.own" "${hash}\n")
    endif()
  endif()
endfunction()


function(__biga_only_own_changes out dir fetch_id)
  set(own OFF)
  if(EXISTS "${BIGA_DEPS_DIR}/${fetch_id}.own")
    file(STRINGS "${BIGA_DEPS_DIR}/${fetch_id}.own" was)
    __biga_changes_hash(hash "${dir}")
    if(hash AND hash STREQUAL was)
      set(own ON)
    endif()
  endif()
  set(${out} ${own} PARENT_SCOPE)
endfunction()


# Which files changed and what they hold now. Empty: none did.
function(__biga_changes_hash out dir)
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
function(__biga_warn_if_dirty dir qualified fetch_id)
  execute_process(COMMAND "${GIT_EXECUTABLE}" status --porcelain --untracked-files=no
    WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE changes
    OUTPUT_STRIP_TRAILING_WHITESPACE)
  if(changes)
    __biga_only_own_changes(own "${dir}" ${fetch_id})
    if(own)
      return()
    endif()
    string(REGEX REPLACE "([^\n]+)" "    \\1" changes "${changes}")
    biga_log_warning("biga_import_dependency(${qualified}): sources in ${dir} differ from the fetched commit:\n${changes}")
  endif()
endfunction()


# The edits of a checkout are in one of the patches already: written from them
# (cmake/biga/patches/README.md).
function(__biga_saved_as_patch out dir patches)
  set(${out} OFF PARENT_SCOPE)
  if(NOT patches)
    return()
  endif()
  # New files that no diff has, of its submodules too.
  execute_process(COMMAND "${GIT_EXECUTABLE}" status --porcelain --untracked-files=normal WORKING_DIRECTORY "${dir}" OUTPUT_VARIABLE changes)
  if(EXISTS "${dir}/.gitmodules")
    execute_process(COMMAND "${GIT_EXECUTABLE}" submodule foreach -q --recursive "git status --porcelain --untracked-files=normal"
      WORKING_DIRECTORY "${dir}" OUTPUT_VARIABLE more ERROR_QUIET)
    string(APPEND changes "\n${more}")
  endif()
  if("\n${changes}" MATCHES "\n\\?\\?")
    return()
  endif()
  __biga_base_tag(base "${dir}")
  foreach(args "--binary" "--binary;--submodule=diff")
    execute_process(COMMAND "${GIT_EXECUTABLE}" diff ${args} ${base} WORKING_DIRECTORY "${dir}"
      OUTPUT_VARIABLE edits ERROR_QUIET)
    if(edits MATCHES "\n[+]Subproject commit [0-9a-f]+-dirty")
      continue() # says that a submodule has edits, not which
    endif()
    foreach(patch IN LISTS patches)
      file(READ "${patch}" text)
      string(REPLACE "\r" "" text "${text}")
      string(REPLACE "\r" "" edits "${edits}")
      if(NOT edits STREQUAL "" AND text STREQUAL edits)
        set(${out} ON PARENT_SCOPE)
      endif()
    endforeach()
  endforeach()
endfunction()


# Edits in .deps/ of a dep that comes from the cache: not in what is built.
function(__biga_warn_unused_edits dir qualified fetch_id patches)
  if(NOT IS_DIRECTORY "${dir}/.git")
    return()
  endif()
  execute_process(COMMAND "${GIT_EXECUTABLE}" status --porcelain --untracked-files=no WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE changes OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
  if(NOT changes)
    return()
  endif()
  __biga_only_own_changes(own "${dir}" ${fetch_id})
  __biga_saved_as_patch(saved "${dir}" "${patches}")
  if(NOT own AND NOT saved)
    string(REGEX REPLACE "([^\n]+)" "    \\1" changes "${changes}")
    biga_log_warning("biga_import_dependency(${qualified}): the changes in ${dir} aren't used, as it's built once per "
      "machine from other sources. Add CACHE OFF to its import to build these:\n${changes}")
  endif()
endfunction()


# The tag of a checkout's upstream commit, HEAD without it.
function(__biga_base_tag out dir)
  set(${out} HEAD PARENT_SCOPE)
  execute_process(COMMAND "${GIT_EXECUTABLE}" rev-parse -q --verify biga-base WORKING_DIRECTORY "${dir}"
    RESULT_VARIABLE missing OUTPUT_QUIET)
  if(NOT missing)
    set(${out} biga-base PARENT_SCOPE)
  endif()
endfunction()


# Commits in a checkout that biga didn't make, a line each.
function(__biga_user_commits out dir)
  __biga_base_tag(base "${dir}")
  execute_process(COMMAND "${GIT_EXECUTABLE}" log --no-show-signature "--format=%ae commit %h: %s" ${base}..HEAD
    WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE commits ERROR_QUIET)
  string(REGEX REPLACE "(^|\n)biga@localhost [^\n]*" "\\1" commits "${commits}")
  string(REGEX REPLACE "\n\n+" "\n" commits "${commits}")
  string(REGEX REPLACE "(^|\n)[^ \n]+ commit" "\\1commit" commits "${commits}")
  string(REGEX REPLACE "^\n+" "" commits "${commits}")
  set(${out} "${commits}" PARENT_SCOPE)
endfunction()


function(__biga_check_clean dir ns fetch_id patches)
  if(NOT IS_DIRECTORY "${dir}")
    return()
  endif()
  # Without its own .git, `git status` would walk up into the parent repo.
  if(NOT IS_DIRECTORY "${dir}/.git")
    biga_log_fatal("biga_import_dependency: ${dir} is not a git checkout, delete it to re-fetch.")
  endif()
  # Whatever the user's git config hides from it.
  execute_process(COMMAND "${GIT_EXECUTABLE}" status --porcelain --untracked-files=normal --ignore-submodules=none
    WORKING_DIRECTORY "${dir}"
    OUTPUT_VARIABLE changes)
  __biga_user_commits(commits "${dir}")
  if(NOT changes AND NOT commits)
    return()
  endif()
  __biga_only_own_changes(own "${dir}" ${fetch_id})
  __biga_saved_as_patch(saved "${dir}" "${patches}")
  if(saved OR (own AND NOT commits))
    return()
  endif()
  string(APPEND changes "${commits}")

  __biga_base_tag(base "${dir}")
  set(patch_file "${PROJECT_SOURCE_DIR}/cmake/biga/patches/${ns}.patch")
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
  biga_log_fatal("biga_import_dependency: local changes in ${dir} would be lost by re-fetch.\n"
    "${changes}"
    "  Keep them as a patch (full diff from upstream, includes the current PATCH files):\n"
    "    git -C \"${dir}\" add -A\n"
    ${diff}
    "  and point this dep's PATCH at it alone in cmake/biga/deps.cmake (it replaces the current ones).\n"
    "  Then (or to discard them) remove the checkout:\n"
    "    cmake -E rm -rf \"${dir}\"")
endfunction()
