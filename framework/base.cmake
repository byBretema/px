# px entry point: px_pre_project() / px_post_project() around project().

include_guard(DIRECTORY)
include(${CMAKE_CURRENT_LIST_DIR}/utils/logger.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/version.cmake)
string(REGEX MATCH "^[0-9]+\\.[0-9]+" __px_major_minor "${PX_VERSION}")

# Not cache: a nested px project needs its own.
set(__px_base_dir ${CMAKE_CURRENT_LIST_DIR})


# PX_VERSION x.y: the px the project was written for. Directory-scoped
# (__px_compat), so nested px projects keep their own. From 1.0, px keeps the
# behaviour of that release where a later one changed it (__px_compat_before);
# in 0.x changes apply directly.
macro(px_pre_project)

  __px_log_level_to(NOTICE)

  cmake_parse_arguments(__px_pre "" "PX_VERSION" "" ${ARGN})
  if(__px_pre_UNPARSED_ARGUMENTS)
    list(JOIN __px_pre_UNPARSED_ARGUMENTS " " __px_pre_UNPARSED_ARGUMENTS)
    px_log_fatal("px_pre_project(): unknown arguments '${__px_pre_UNPARSED_ARGUMENTS}'")
  endif()
  if(NOT __px_pre_PX_VERSION MATCHES "^[0-9]+\\.[0-9]+$")
    px_log_fatal("px_pre_project(PX_VERSION <major>.<minor>): the px this project was written for, e.g. ${__px_major_minor}; got '${__px_pre_PX_VERSION}'")
  endif()
  if(__px_pre_PX_VERSION VERSION_GREATER "${__px_major_minor}")
    px_log_fatal("px_pre_project(PX_VERSION ${__px_pre_PX_VERSION}): written for a newer px than this one (${PX_VERSION})")
  endif()
  set(__px_compat ${__px_pre_PX_VERSION})
  unset(__px_pre_PX_VERSION)
  unset(__px_pre_UNPARSED_ARGUMENTS)
  unset(__px_pre_KEYWORDS_MISSING_VALUES)

  if(CMAKE_SOURCE_DIR STREQUAL CMAKE_BINARY_DIR)
    message(FATAL_ERROR "In-source builds are forbidden. Use -B build")
  endif()

  set(__pre_project_done ON)

  # Before project() finds the compiler.
  include(${__px_base_dir}/configs/msvc_env.cmake)
  __px_msvc_env()

  include(${__px_base_dir}/utils/dep_cache.cmake)
  __px_stash_dep_caches()

  # For px (the CLI): preset, build dir, px dir. Before project():
  # PROJECT_IS_TOP_LEVEL isn't set yet.
  if(PX_ACTIVE_PRESET AND CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
    file(WRITE "${CMAKE_SOURCE_DIR}/.build/active_preset" "${PX_ACTIVE_PRESET}\n${CMAKE_BINARY_DIR}\n${__px_base_dir}\n")
  endif()

endmacro()


macro(px_post_project)

  __px_log_level_restore()
  # What px sets from here on and its later calls don't read is dropped at the end.
  get_cmake_property(__px_vars_before VARIABLES)

  if(NOT __pre_project_done)
    px_log_warning("Missing 'px_pre_project()' call.")
  endif()
  unset(__pre_project_done)

  # Inherited from a parent px project; would block dep fetches. Set again at the end.
  unset(CMAKE_DISABLE_SOURCE_CHANGES)

  include(${__px_base_dir}/utils/scaffolding.cmake)

  get_property(__px_multi_config GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
  # No build type (plain cmake -B build): profile's, optimised with debug
  # info. Top level only: a parent's choice, even none, is its own.
  set(__px_build_type_chosen OFF)
  if(NOT __px_multi_config AND NOT CMAKE_BUILD_TYPE AND PROJECT_IS_TOP_LEVEL)
    set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "" FORCE)
    set(__px_build_type_chosen ON)
  endif()

  px_log_ln()
  px_log_status("px      -> ${PX_VERSION} (${__px_base_dir})")
  px_log_status("Project -> ${PROJECT_NAME}")
  if(DEFINED __px_compat AND __px_compat VERSION_LESS __px_major_minor)
    px_log_status("Compat  -> written for px ${__px_compat}: the CHANGELOG lists what changed since "
      "(px_pre_project(PX_VERSION ${__px_major_minor}) once adapted)")
  endif()

  if(__px_multi_config)
    string(JOIN "/" __build_type ${CMAKE_CONFIGURATION_TYPES})
    set(__build_type "multi-config: ${__build_type}")
  else()
    set(__build_type "${CMAKE_BUILD_TYPE}")
    if(__px_build_type_chosen)
      string(APPEND __build_type ": none given, profile's")
    endif()
  endif()
  if(PX_ACTIVE_PRESET)
    px_log_status("Preset  -> ${PX_ACTIVE_PRESET} (${__build_type}, ${CMAKE_BINARY_DIR})")
  else()
    px_log_status("Preset  -> none (${__build_type})")
  endif()

  # Before deps, so they inherit it.
  px_log_header("Toolchain")

  px_log_status("Compiler for C++ -> ${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION} (${CMAKE_CXX_COMPILER})")
  px_log_status("Compiler for C   -> ${CMAKE_C_COMPILER_ID} ${CMAKE_C_COMPILER_VERSION} (${CMAKE_C_COMPILER})")
  if(__px_msvc_env_used)
    px_log_status("Compiler environment -> vcvarsall ${__px_msvc_env_arch} (${__px_msvc_env_vcvarsall}), baked into the build")
  endif()
  # Objective-C++/C sources are globbed on Apple only (utils/sources.cmake):
  # their languages, when the project has some. File scope only, so here.
  if(APPLE)
    file(GLOB_RECURSE __objcxx "${PROJECT_SOURCE_DIR}/projects/*.mm" "${PROJECT_SOURCE_DIR}/tests/*.mm")
    file(GLOB_RECURSE __objc "${PROJECT_SOURCE_DIR}/projects/*.m" "${PROJECT_SOURCE_DIR}/tests/*.m")
    if(__objcxx)
      enable_language(OBJCXX)
      px_log_status("Compiler for Objective-C++ -> ${CMAKE_OBJCXX_COMPILER_ID} ${CMAKE_OBJCXX_COMPILER_VERSION}")
    endif()
    if(__objc)
      enable_language(OBJC)
      px_log_status("Compiler for Objective-C   -> ${CMAKE_OBJC_COMPILER_ID} ${CMAKE_OBJC_COMPILER_VERSION}")
    endif()
  endif()

  include(${__px_base_dir}/configs/compiler.cmake)
  include(${__px_base_dir}/configs/options.cmake)
  include(${__px_base_dir}/configs/compile_commands.cmake)

  px_log_ln()
  include(${__px_base_dir}/configs/cache.cmake)
  include(${__px_base_dir}/configs/linker.cmake)
  include(${__px_base_dir}/configs/global.cmake)

  px_log_header("Dependencies")

  include(${__px_base_dir}/utils/importer.cmake)
  if(PX_DEPS_WARNINGS)
    px_log_status("Warnings and messages of deps -> shown (PX_DEPS_WARNINGS)")
  else()
    px_log_status("Warnings and messages of deps -> hidden, errors shown (px build --deps-warnings, or -D PX_DEPS_WARNINGS=ON, shows them)")
  endif()
  if(__px_multi_config)
    px_log_status("Build type of deps -> each config's")
  elseif(PX_DEPS_BUILD_TYPE)
    px_log_status("Build type of deps -> ${PX_DEPS_BUILD_TYPE} (PX_DEPS_BUILD_TYPE)")
  else()
    px_log_status("Build type of deps -> the project's (${CMAKE_BUILD_TYPE}; -D PX_DEPS_BUILD_TYPE=Release for faster deps)")
  endif()
  get_cmake_property(__px_vars_before_deps VARIABLES)
  if(NOT "$ENV{__PX_PROBE_SYSTEM}" STREQUAL "" AND PROJECT_IS_TOP_LEVEL)
    __px_probe_system(OFF)
  endif()
  include(${PROJECT_SOURCE_DIR}/cmake/deps.cmake OPTIONAL)
  get_cmake_property(__px_vars_after_deps VARIABLES)
  __px_probe_new_dep()

  __px_vendor_target()

  # After deps: own targets only.
  include(${__px_base_dir}/configs/defaults.cmake)
  include(${__px_base_dir}/configs/warnings.cmake)
  include(${__px_base_dir}/configs/sanitizers.cmake)
  include(${__px_base_dir}/configs/hardening.cmake)
  include(${__px_base_dir}/configs/coverage.cmake)

  # Generated files in a globbed target dir would be compiled.
  set(CMAKE_DISABLE_SOURCE_CHANGES ON)

  # Made here, so it exists in a project without targets too (the template's CI).
  if(NOT TARGET verify_headers)
    add_custom_target(verify_headers)
  endif()

  # Testing on for every dir added from here (projects/, legacy dirs, tests/),
  # not for deps' (added above): their add_test()s stay out of ctest.
  if(PROJECT_IS_TOP_LEVEL)
    enable_testing()
  endif()

  __px_drop_temporaries()

endmacro()


# State px's later calls (px_make_*, px_setup_export, deferred ones) and a
# nested px project read: kept in the project's directory scope, inherited
# by its subdirs. Every other __ variable px_post_project() set is dropped,
# but not those the project's cmake/deps.cmake set.
set(__px_state
  __px_multi_config __px_cxx_std __px_header_exts __px_source_exts __px_inline_ext_regex __px_module_exts
  __px_origin __px_default_rpath __px_lto __px_thinlto_cache __px_ccache __px_cache_launcher __px_linker_flag __px_msvc_debug_format
  __px_clang_tidy __px_cov_backend __px_cov_compile __px_cov_link __px_cov_tools
  __px_hardening_compile __px_hardening_link __px_stl_assertions __px_san_clang_cl __px_san_flags
  __px_san_link_options __px_san_asan_dll)

function(__px_drop_temporaries)
  get_cmake_property(now VARIABLES)
  set(by_deps ${__px_vars_after_deps})
  if(__px_vars_before_deps)
    list(REMOVE_ITEM by_deps ${__px_vars_before_deps})
  endif()
  list(FILTER now INCLUDE REGEX "^__[a-z]")
  foreach(list IN ITEMS __px_vars_before by_deps __px_state)
    if(${list})
      list(REMOVE_ITEM now ${${list}})
    endif()
  endforeach()
  foreach(var IN LISTS now)
    unset(${var} PARENT_SCOPE)
  endforeach()
  foreach(var __px_vars_before __px_vars_before_deps __px_vars_after_deps)
    unset(${var} PARENT_SCOPE)
  endforeach()
endfunction()
