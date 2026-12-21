# px_add_legacy(<dir> [INSTALL] [WRITES_SOURCES])
#
# A dir of plain CMake (add_library, add_executable, its own include dirs),
# added as it is while a project moves to px a target at a time. Its targets
# get px's toolchain (compiler, ccache, the linker, PIC, output dirs) and can
# link px deps and px libs by their <ns>::<name> (a dep's name links px's
# wrapper: its INCLUDE_DIR and DEFINES), but none of px's warnings,
# sanitizers, hardening, visibility, standard or header layout: what px
# guarantees holds for px targets only. Each lib gets the alias
# <project>::<name>, so px targets link it as they will once it is converted.
# Every configure says how many there are (`Legacy ->`), and `px list` /
# `px migrate-check` the order to convert them in.
#
# INSTALL: its exes and libs join px_setup_export's install rules and package
# (else none of them is installed, and an installed px target linking one stops
# configure). Their interfaces must not point into the source or build tree:
# an include dir as $<BUILD_INTERFACE:...>, its headers installed by the dir
# (install(DIRECTORY|FILES)) with $<INSTALL_INTERFACE:include>, else configure
# stops. Leave the dir's own install(TARGETS) out: px installs them.
# WRITES_SOURCES: the dir's configure writes into the source tree
# (configure_file next to its sources): allowed for that dir only, warned
# every configure. Top-level project only: a project still holding legacy
# dirs isn't nested in another.

include_guard(DIRECTORY)


function(px_add_legacy dir)
  cmake_parse_arguments(ARG "INSTALL;WRITES_SOURCES" "" "" ${ARGN})
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    px_log_fatal("px_add_legacy(${dir}): unknown arguments '${ARG_UNPARSED_ARGUMENTS}' (INSTALL, WRITES_SOURCES)")
  endif()
  string(REGEX REPLACE "([][+.*()^$?|\\\\])" "\\\\\\1" escaped "${dir}")
  __px_call_site(site "px_add_legacy\\([ \t\n]*\"?${escaped}[\" \t\n)]")
  if(NOT PROJECT_IS_TOP_LEVEL)
    px_log_fatal("px_add_legacy(${dir}) (${site}): ${PROJECT_NAME} is nested in ${CMAKE_PROJECT_NAME}, and "
      "legacy dirs are for the top-level project only (their targets follow no px rule, nor the "
      "parent's): build ${PROJECT_NAME} on its own until they are px targets (px migrate-check)")
  endif()
  cmake_path(ABSOLUTE_PATH dir BASE_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}" NORMALIZE OUTPUT_VARIABLE src)
  if(NOT EXISTS "${src}/CMakeLists.txt")
    px_log_fatal("px_add_legacy(${dir}) (${site}): no ${src}/CMakeLists.txt")
  endif()

  # px's defaults for own targets: none of them reach legacy ones (function
  # scope). The toolchain's (PIC, output dirs, ccache, the linker) do.
  foreach(var CMAKE_CXX_VISIBILITY_PRESET CMAKE_C_VISIBILITY_PRESET CMAKE_VISIBILITY_INLINES_HIDDEN
      CMAKE_CXX_EXTENSIONS CMAKE_CXX_STANDARD_REQUIRED)
    unset(${var})
  endforeach()
  if(ARG_WRITES_SOURCES)
    set(CMAKE_DISABLE_SOURCE_CHANGES OFF)
    px_log_warning("px_add_legacy(${dir} WRITES_SOURCES): its configure may write into the source tree, "
      "where a px target's glob compiles what lands in its dir. Write generated files to the build dir "
      "(CMAKE_CURRENT_BINARY_DIR, or PX_GENERATED_DIR for px targets) and drop WRITES_SOURCES.")
  endif()
  add_subdirectory("${src}")

  __px_legacy_targets(targets "${src}")
  set(names "")
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    # Its objects go into what links it.
    if(type STREQUAL "OBJECT_LIBRARY")
      continue()
    endif()
    __px_legacy_link_wrappers(${target})
    string(REGEX REPLACE "^${PROJECT_NAME}_" "" name "${target}")
    if(type STREQUAL "EXECUTABLE")
      set(kind EXE)
    else()
      string(REGEX REPLACE "_LIBRARY$" "" kind "${type}")
      string(REPLACE "INTERFACE" "HEADER_ONLY" kind "${kind}")
      if(NOT TARGET ${PROJECT_NAME}::${name})
        add_library(${PROJECT_NAME}::${name} ALIAS ${target})
      endif()
      get_target_property(export_name ${target} EXPORT_NAME)
      if(NOT export_name)
        set_target_properties(${target} PROPERTIES EXPORT_NAME ${name})
      endif()
      set_target_properties(${target} PROPERTIES __px_label "${PROJECT_NAME}::${name}")
    endif()
    if(ARG_INSTALL)
      set(no_install "")
    else()
      set(no_install ON)
    endif()
    set_target_properties(${target} PROPERTIES __px_legacy "${kind}" __px_legacy_dir "${dir}"
      __px_call_site "${site}" __px_no_install "${no_install}" __px_install "${ARG_INSTALL}")
    __px_register_export(${target})
    list(APPEND names ${target})
  endforeach()
  set_property(GLOBAL APPEND PROPERTY __px_legacy_dirs_${PROJECT_NAME} "${dir}")
  if(names)
    list(JOIN names ", " names)
  else()
    set(names "no targets")
  endif()
  set(flags "")
  foreach(flag INSTALL WRITES_SOURCES)
    if(ARG_${flag})
      list(APPEND flags ${flag})
    endif()
  endforeach()
  if(flags)
    list(JOIN flags ", " flags)
    set(flags ", ${flags}")
  endif()
  px_log_status("Legacy ${dir} -> ${names} (plain CMake: no px warnings, checks, hardening or layout${flags})")
endfunction()


# The buildsystem targets defined in `dir` and its subdirs, but utility ones.
function(__px_legacy_targets out dir)
  set(found "")
  get_property(targets DIRECTORY "${dir}" PROPERTY BUILDSYSTEM_TARGETS)
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    if(type MATCHES "_LIBRARY$|^EXECUTABLE$")
      list(APPEND found ${target})
    endif()
  endforeach()
  get_property(subdirs DIRECTORY "${dir}" PROPERTY SUBDIRECTORIES)
  foreach(subdir IN LISTS subdirs)
    __px_legacy_targets(sub "${subdir}")
    list(APPEND found ${sub})
  endforeach()
  set(${out} ${found} PARENT_SCOPE)
endfunction()


# A px dep it links by name (fmt::fmt, which fmt itself defines) becomes px's
# wrapper of it, as for px targets: its INCLUDE_DIR, DEFINES, install rules.
function(__px_legacy_link_wrappers target)
  foreach(prop LINK_LIBRARIES INTERFACE_LINK_LIBRARIES)
    get_target_property(links ${target} ${prop})
    if(NOT links)
      continue()
    endif()
    set(changed OFF)
    set(out "")
    foreach(link IN LISTS links)
      if(link MATCHES "::" AND NOT link MATCHES "[$<>]")
        __px_dep_wrapper(wrapper ${link})
        if(TARGET ${wrapper})
          set(link ${wrapper})
          set(changed ON)
        endif()
      endif()
      list(APPEND out "${link}")
    endforeach()
    if(changed)
      set_property(TARGET ${target} PROPERTY ${prop} "${out}")
    endif()
  endforeach()
endfunction()


# At px_setup_export: an installed legacy target whose interface names a
# path in the source or build tree outside $<BUILD_INTERFACE:...> (CMake would
# refuse it at generate, without saying how to fix it).
function(__px_check_legacy_interfaces)
  foreach(target IN LISTS ARGN)
    get_target_property(kind ${target} __px_legacy)
    if(NOT kind OR kind STREQUAL "EXE")
      continue()
    endif()
    get_target_property(dirs ${target} INTERFACE_INCLUDE_DIRECTORIES)
    if(NOT dirs)
      continue()
    endif()
    string(REGEX REPLACE "\\$<BUILD_INTERFACE:[^>]*>" "" dirs "${dirs}")
    string(REGEX REPLACE "\\$<INSTALL_INTERFACE:[^>]*>" "" dirs "${dirs}")
    set(bad "")
    foreach(path IN LISTS dirs)
      if(NOT IS_ABSOLUTE "${path}")
        continue()
      endif()
      cmake_path(IS_PREFIX CMAKE_SOURCE_DIR "${path}" NORMALIZE in_source)
      cmake_path(IS_PREFIX CMAKE_BINARY_DIR "${path}" NORMALIZE in_build)
      if(in_source OR in_build)
        list(APPEND bad "${path}")
      endif()
    endforeach()
    if(bad)
      get_target_property(site ${target} __px_call_site)
      get_target_property(dir ${target} __px_legacy_dir)
      list(JOIN bad ", " bad)
      px_log_fatal("${target} (legacy ${dir} INSTALL, ${site}) is installed with include dirs in the "
        "source or build tree: ${bad}. An installed package can't point there. In its CMakeLists.txt: "
        "target_include_directories(${target} PUBLIC \"$<BUILD_INTERFACE:<dir>>\" \"$<INSTALL_INTERFACE:include>\") "
        "and install(DIRECTORY <dir>/ DESTINATION include FILES_MATCHING PATTERN \"*.h*\"), or convert it "
        "to a px lib (px_make_lib), whose headers px installs.")
    endif()
  endforeach()
endfunction()


# Conversion order: first the legacy targets no other legacy target links
# (exes, then libs only px targets or nothing link), so each conversion
# changes a target's own include paths before its consumers'. Cycles last.
function(__px_legacy_order out project)
  get_property(targets GLOBAL PROPERTY __px_export_${project})
  set(legacy "")
  set(px "")
  foreach(target IN LISTS targets)
    get_target_property(kind ${target} __px_legacy)
    if(kind)
      list(APPEND legacy ${target})
    else()
      list(APPEND px ${target})
    endif()
  endforeach()
  # Who links whom: each target's direct links, resolved through aliases.
  foreach(target IN LISTS targets)
    __px_link_closure(closure "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" INSTALL_INTERFACE ${target})
    list(REMOVE_ITEM closure ${target})
    set(__links_${target} ${closure})
  endforeach()
  set(order "")
  set(remaining ${legacy})
  while(remaining)
    set(round "")
    foreach(target IN LISTS remaining)
      set(linked OFF)
      foreach(other IN LISTS remaining)
        if(NOT other STREQUAL target AND target IN_LIST __links_${other})
          set(linked ON)
          break()
        endif()
      endforeach()
      if(NOT linked)
        list(APPEND round ${target})
      endif()
    endforeach()
    if(NOT round)
      set(round ${remaining})
    endif()
    # In a round: those fewer px targets link first, exes first of all.
    set(keyed "")
    foreach(target IN LISTS round)
      set(count 0)
      foreach(other IN LISTS px)
        if(target IN_LIST __links_${other})
          math(EXPR count "${count} + 1")
        endif()
      endforeach()
      get_target_property(kind ${target} __px_legacy)
      set(rank 1)
      if(kind STREQUAL "EXE")
        set(rank 0)
      endif()
      math(EXPR count "1000 + ${count}")
      list(APPEND keyed "${rank}${count}|${target}")
    endforeach()
    list(SORT keyed)
    foreach(item IN LISTS keyed)
      string(REGEX REPLACE "^[^|]*\\|" "" target "${item}")
      list(APPEND order ${target})
      list(REMOVE_ITEM remaining ${target})
    endforeach()
  endwhile()
  set(${out} ${order} PARENT_SCOPE)
endfunction()
