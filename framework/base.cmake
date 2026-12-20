# px entry point: px_pre_project() / px_post_project() around project().

include_guard(DIRECTORY)
include(${CMAKE_CURRENT_LIST_DIR}/utils/logger.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/version.cmake)
string(REGEX MATCH "^[0-9]+\\.[0-9]+" __px_major_minor "${PX_VERSION}")

# Not cache: a nested px project needs its own.
set(__base_dir ${CMAKE_CURRENT_LIST_DIR})


# PX_VERSION x.y: the px the project was written for. Directory-scoped
# (__px_compat), so nested px projects keep their own: px keeps the behaviour
# of that release where a later one changed it (__px_compat_before), down to
# PX_COMPAT_OLDEST; an older one gets PX_COMPAT_OLDEST's.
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

  if(CMAKE_SOURCE_DIR STREQUAL CMAKE_BINARY_DIR)
    message(FATAL_ERROR "In-source builds are forbidden. Use -B build")
  endif()

  set(__pre_project_done ON)

  # For px (the CLI): preset, build dir, px dir. Before project():
  # PROJECT_IS_TOP_LEVEL isn't set yet.
  if(PX_ACTIVE_PRESET AND CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
    file(WRITE "${CMAKE_SOURCE_DIR}/.build/active_preset" "${PX_ACTIVE_PRESET}\n${CMAKE_BINARY_DIR}\n${__base_dir}\n")
  endif()

endmacro()


macro(px_post_project)

  __px_log_level_restore()

  if(NOT __pre_project_done)
    px_log_warning("Missing 'px_pre_project()' call.")
  endif()
  unset(__pre_project_done)

  # Inherited from a parent px project; would block dep fetches. Set again at the end.
  unset(CMAKE_DISABLE_SOURCE_CHANGES)

  include(${__base_dir}/utils/scaffolding.cmake)

  get_property(__multi_config GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
  if(NOT __multi_config AND NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "" FORCE)
  endif()

  px_log_ln()
  px_log_status("px      -> ${PX_VERSION} (${__base_dir})")
  px_log_status("Project -> ${PROJECT_NAME}")
  if(NOT DEFINED __px_compat)
  elseif(__px_compat VERSION_LESS PX_COMPAT_OLDEST)
    px_log_status("Compat  -> ${PX_COMPAT_OLDEST}'s behaviour, the oldest this px keeps (written for ${__px_compat}, "
      "px_pre_project(PX_VERSION ${__px_major_minor}) adopts this px's)")
  elseif(__px_compat VERSION_LESS __px_major_minor)
    px_log_status("Compat  -> ${__px_compat}'s behaviour, as written for (px_pre_project(PX_VERSION ${__px_major_minor}) adopts this px's)")
  endif()

  if(__multi_config)
    string(JOIN "/" __build_type ${CMAKE_CONFIGURATION_TYPES})
    set(__build_type "multi-config: ${__build_type}")
  else()
    set(__build_type "${CMAKE_BUILD_TYPE}")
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

  include(${__base_dir}/configs/compiler.cmake)
  include(${__base_dir}/configs/options.cmake)
  include(${__base_dir}/configs/compile_commands.cmake)

  px_log_ln()
  include(${__base_dir}/configs/cache.cmake)
  include(${__base_dir}/configs/linker.cmake)
  include(${__base_dir}/configs/global.cmake)

  px_log_header("Dependencies")

  include(${__base_dir}/utils/importer.cmake)
  __px_compat_before(0.10 __px_old)
  if(PX_DEPS_WARNINGS)
    px_log_status("Warnings and messages of deps -> shown (PX_DEPS_WARNINGS)")
  elseif(__px_old)
    px_log_status("Warnings of deps -> compiler ones hidden, configure ones shown (written for px ${__px_compat}, -D PX_DEPS_WARNINGS=ON shows them all)")
  else()
    px_log_status("Warnings and messages of deps -> hidden, errors shown (-D PX_DEPS_WARNINGS=ON shows them)")
  endif()
  include(${PROJECT_SOURCE_DIR}/cmake/deps.cmake OPTIONAL)

  # After deps: own targets only.
  include(${__base_dir}/configs/defaults.cmake)
  include(${__base_dir}/configs/warnings.cmake)
  include(${__base_dir}/configs/sanitizers.cmake)
  include(${__base_dir}/configs/hardening.cmake)
  include(${__base_dir}/configs/coverage.cmake)

  # Generated files in a globbed target dir would be compiled.
  set(CMAKE_DISABLE_SOURCE_CHANGES ON)

endmacro()
